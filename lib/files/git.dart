import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'programs.dart' show cleanEnvironment;

/// What Git says about a file.
enum GitMark {
  changed('M', 'Changed', 0xFFFF9F0A),
  added('A', 'New', 0xFF30D158),
  deleted('D', 'Deleted', 0xFF8E8E93),
  conflict('C', 'Conflict', 0xFFFF453A);

  final String letter, label;
  final int color;
  const GitMark(this.letter, this.label, this.color);
}

class GitError implements Exception {
  final String message;
  const GitError(this.message);
  @override
  String toString() => message;
}

/// One file that isn't committed. [path] is from the top of the repository, with slashes.
typedef GitChange = ({String path, String? was, GitMark mark});

/// What `git status` said about a repository.
class GitState {
  final String branch; // empty when no branch is checked out
  final String? upstream;
  final int ahead, behind;
  final List<GitChange> changes;
  const GitState({this.branch = '', this.upstream, this.ahead = 0, this.behind = 0, this.changes = const []});

  /// Reads `git status --porcelain=v2 --branch -z`.
  static GitState parse(String out) {
    var branch = '', ahead = 0, behind = 0;
    String? upstream;
    final changes = <GitChange>[], parts = out.split('\u0000');
    String after(String s, int n) {
      var at = 0;
      for (var i = 0; i < n; i++) {
        at = s.indexOf(' ', at) + 1;
        if (at == 0) return '';
      }
      return s.substring(at);
    }

    GitMark mark(String xy) => xy.contains('D') ? GitMark.deleted : xy.startsWith('A') ? GitMark.added : GitMark.changed;
    for (var i = 0; i < parts.length; i++) {
      final s = parts[i];
      if (s.startsWith('# branch.head ')) {
        branch = s.substring(14);
        if (branch == '(detached)') branch = '';
      } else if (s.startsWith('# branch.upstream ')) {
        upstream = s.substring(18);
      } else if (s.startsWith('# branch.ab ')) {
        final m = RegExp(r'\+(\d+) -(\d+)').firstMatch(s);
        ahead = int.parse(m?.group(1) ?? '0');
        behind = int.parse(m?.group(2) ?? '0');
      } else if (s.startsWith('1 ')) {
        changes.add((path: after(s, 8), was: null, mark: mark(s.substring(2, 4))));
      } else if (s.startsWith('2 ')) {
        changes.add((path: after(s, 9), was: i + 1 < parts.length ? parts[++i] : null, mark: GitMark.changed));
      } else if (s.startsWith('u ')) {
        changes.add((path: after(s, 10), was: null, mark: GitMark.conflict));
      } else if (s.startsWith('? ')) {
        changes.add((path: s.substring(2), was: null, mark: GitMark.added));
      }
    }
    return GitState(branch: branch, upstream: upstream, ahead: ahead, behind: behind, changes: changes);
  }
}

/// A repository on this computer, worked on with the Git that's installed.
class GitRepo {
  /// The folder that has `.git` in it.
  final String root;
  const GitRepo(this.root);

  static String? _git;
  static bool _looked = false;

  /// The installed Git, or null.
  static Future<String?> program() async {
    if (_looked) return _git;
    _looked = true;
    if (Platform.isAndroid || Platform.isIOS) return null;
    if (Platform.isMacOS) {
      // macOS' own `git` only offers to install Apple's developer tools when they aren't there,
      // so it's used only once they are. Programs started from the Dock don't have Homebrew's in reach.
      for (final f in const ['/opt/homebrew/bin/git', '/usr/local/bin/git']) {
        if (File(f).existsSync()) return _git = f;
      }
      final tools = await _try('xcode-select', ['-p']);
      if (tools == null || !File(p.join(tools.trim(), 'usr/bin/git')).existsSync()) return null;
      return _git = p.join(tools.trim(), 'usr/bin/git');
    }
    if (await _try('git', ['--version']) != null) return _git = 'git';
    if (Platform.isWindows) {
      for (final v in const ['ProgramFiles', 'LOCALAPPDATA']) {
        final base = Platform.environment[v];
        if (base == null) continue;
        final f = p.join(base, v == 'LOCALAPPDATA' ? r'Programs\Git' : 'Git', 'cmd', 'git.exe');
        if (File(f).existsSync()) return _git = f;
      }
    }
    return null;
  }

  static Future<String?> _try(String cmd, List<String> args) async {
    try {
      final r = await Process.run(cmd, args, environment: cleanEnvironment(), includeParentEnvironment: false);
      return r.exitCode == 0 ? '${r.stdout}' : null;
    } catch (_) {
      return null;
    }
  }

  /// The repository [dir] is in, or null.
  static Future<GitRepo?> of(String dir) async {
    for (var at = dir; ; at = p.dirname(at)) {
      if (p.basename(at) == '.git') return null; // inside Git's own files
      if (await FileSystemEntity.type(p.join(at, '.git')) != FileSystemEntityType.notFound) return GitRepo(at);
      if (p.dirname(at) == at) return null;
    }
  }

  /// Runs Git here. Throws [GitError] with what it said when it fails.
  Future<String> run(List<String> args, {String? input, Duration limit = const Duration(minutes: 5)}) async {
    final git = await program();
    if (git == null) throw const GitError('Git isn’t installed on this computer.');
    final Process pr;
    try {
      pr = await Process.start(
        git,
        ['-C', root, ...args],
        // It can't ask for a password or a message here: then it fails and says so.
        environment: {...cleanEnvironment(), 'GIT_TERMINAL_PROMPT': '0', 'GIT_EDITOR': 'true', 'GIT_MERGE_AUTOEDIT': 'no', 'LANGUAGE': 'en'},
        includeParentEnvironment: false,
      );
    } on ProcessException catch (e) {
      throw GitError(e.message);
    }
    final out = pr.stdout.transform(const Utf8Decoder(allowMalformed: true)).join(), err = pr.stderr.transform(const Utf8Decoder(allowMalformed: true)).join();
    pr.stdin.done.ignore();
    if (input != null) pr.stdin.add(utf8.encode(input));
    unawaited(pr.stdin.close().catchError((_) {}));
    var late = false;
    final code = await pr.exitCode.timeout(limit, onTimeout: () {
      late = true;
      pr.kill();
      return -1;
    });
    if (late) throw const GitError('Git took too long.');
    if (code == 0) return out;
    throw GitError(_why(await err, await out));
  }

  /// The line of Git's answer that says what's wrong.
  static String _why(String err, String out) {
    final all = '$err\n$out';
    if (all.contains('tell me who you are')) return 'Git doesn’t know your name yet. Set it once in a terminal with git config --global user.name and user.email.';
    if (all.contains('could not read Username') || all.contains('Permission denied (publickey')) return 'The server wants you to sign in. Do that once in a terminal, then try again.';
    if (all.contains('non-fast-forward') || all.contains('fetch first')) return 'The server has commits you don’t have yet. Pull first.';
    if (all.contains('divergent branches')) return 'Both sides have new commits. Choose how to join them once in a terminal, with git pull --rebase or git pull --no-rebase.';
    if (all.contains('CONFLICT')) return 'Both sides changed the same lines. The files marked Conflict need you to choose.';
    final l = [for (final x in LineSplitter.split(all)) if (x.trim().isNotEmpty && !x.startsWith('hint:')) x.trim()];
    final it = l.where((x) => x.startsWith('fatal:') || x.startsWith('error:')).firstOrNull ?? l.lastOrNull ?? 'Git couldn’t do that.';
    return it.replaceFirst(RegExp(r'^(fatal|error): '), '');
  }

  /// Whether the repository's own settings name programs that merely looking at it would start.
  /// A downloaded folder could bring such settings, so then the person is asked first.
  Future<bool> startsPrograms() async {
    final l = (await run(['config', '--list', '--show-scope', '--name-only', '-z'], limit: const Duration(seconds: 10))).split('\u0000');
    for (var i = 0; i + 1 < l.length; i += 2) {
      final key = l[i + 1].toLowerCase();
      if ((l[i] == 'local' || l[i] == 'worktree') && key.startsWith('filter.')) return true;
    }
    return false;
  }

  Future<GitState> status() async => GitState.parse(
    await run(['--no-optional-locks', '-c', 'core.fsmonitor=false', 'status', '--porcelain=v2', '--branch', '-z', '--untracked-files=normal', '--ignore-submodules=all'], limit: const Duration(seconds: 20)),
  );

  Future<List<String>> branches() async => [for (final x in LineSplitter.split(await run(['for-each-ref', '--format=%(refname:short)', 'refs/heads']))) if (x.isNotEmpty) x];

  Future<void> switchTo(String branch, {bool make = false}) {
    if (branch.startsWith('-')) throw const GitError('A branch can’t start with a dash.');
    return run(['switch', if (make) '-c', branch]);
  }

  /// Commits [files] and nothing else, or everything that's ready while a merge is being finished.
  Future<void> commit(List<GitChange> files, String message) async {
    final list = [for (final f in files) ...[f.path, ?f.was]].join('\u0000');
    const from = ['--pathspec-from-file=-', '--pathspec-file-nul'];
    // `commit` takes changed, renamed and deleted files itself. Only new ones and settled conflicts
    // have to be added first.
    final add = [for (final f in files) if (f.mark == GitMark.added || f.mark == GitMark.conflict) f.path].join('\u0000');
    if (add.isNotEmpty) await run(['--literal-pathspecs', 'add', '-A', ...from], input: add);
    final merging = (await run(['rev-parse', '--git-path', 'MERGE_HEAD'])).trim();
    if (await File(p.isAbsolute(merging) ? merging : p.join(root, merging)).exists()) {
      await run(['commit', '-m', message]);
    } else {
      await run(['--literal-pathspecs', 'commit', '-m', message, '--only', ...from], input: list);
    }
  }

  Future<void> pull() => run(['pull']);

  Future<void> push(GitState s) async {
    if (s.upstream != null) {
      await run(['push']);
      return;
    }
    final to = LineSplitter.split(await run(['remote'])).where((x) => x.isNotEmpty).toList();
    if (to.isEmpty) throw const GitError('This repository has no server to push to.');
    await run(['push', '-u', to.contains('origin') ? 'origin' : to.first, 'HEAD']);
  }
}

/// Keeps an eye on the repository the open folder is in.
class GitWatch extends ChangeNotifier {
  GitRepo? repo;
  GitState? state;

  /// The repository wants to start programs of its own: nothing is read before the person agrees.
  bool asks = false;
  Set<String> trusted = {};

  Map<String, GitMark> _marks = const {};
  String? _dir;
  StreamSubscription<FileSystemEvent>? _sub;
  Timer? _soon;
  int _gen = 0;
  bool _gone = false;

  GitMark? of(String path) => _marks[path];

  /// Looks at [dir] from now on; null when it's nothing Git could be in.
  Future<void> show(String? dir) async {
    if (dir == _dir) return;
    _dir = dir;
    final gen = ++_gen;
    final r = dir == null || await GitRepo.program() == null ? null : await GitRepo.of(dir).catchError((_) => null);
    if (gen != _gen || _gone) return;
    if (r?.root != repo?.root) {
      _sub?.cancel();
      _sub = null;
      repo = r;
      _clear();
      if (r != null) {
        final own = p.join(r.root, '.git');
        // Commits and switches made elsewhere, such as in a terminal.
        if (Directory(own).existsSync()) {
          _sub = Directory(own).watch().listen((e) {
            if (const {'HEAD', 'index', 'MERGE_HEAD', 'FETCH_HEAD'}.contains(p.basename(e.path))) again();
          }, onError: (_) {});
        }
      }
      notifyListeners();
    }
    if (r != null) again();
  }

  void _clear() {
    state = null;
    asks = false;
    _marks = const {};
  }

  /// Reads the state again, a moment from now.
  void again() {
    if (repo == null || _gone) return;
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 250), () => unawaited(read()));
  }

  Future<void> read() async {
    final r = repo;
    if (r == null) return;
    try {
      final stop = !trusted.contains(r.root) && await r.startsPrograms();
      final s = stop ? null : await r.status();
      if (r != repo || _gone) return;
      asks = stop;
      state = s;
      _marks = s == null ? const {} : marksOf(r.root, s);
    } on GitError {
      if (r != repo || _gone) return;
      _clear();
    }
    notifyListeners();
  }

  /// The mark of every changed file, and of the folders they're in.
  static Map<String, GitMark> marksOf(String root, GitState s) {
    final out = <String, GitMark>{};
    for (final x in s.changes) {
      final path = p.normalize(p.join(root, p.joinAll(p.posix.split(x.path))));
      out[path] = x.mark;
      for (var at = p.dirname(path); at.length > root.length; at = p.dirname(at)) {
        if (out[at] == GitMark.conflict) break;
        out[at] = x.mark == GitMark.conflict ? GitMark.conflict : GitMark.changed;
      }
    }
    return out;
  }

  @override
  void dispose() {
    _gone = true;
    _soon?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}
