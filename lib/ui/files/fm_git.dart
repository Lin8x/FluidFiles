import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/git.dart';
import '../layout.dart';
import 'controller.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

Future<void> showGit(BuildContext context, FmController ctl, GitWatch git) => showFmDialog<void>(context, width: 540, (_) => _Changes(ctl, git));
Future<void> showBranches(BuildContext context, FmController ctl, GitWatch git) => showFmDialog<void>(context, width: 420, (_) => _Branches(ctl, git));

/// A repository that names programs of its own to start: only after a yes.
Future<void> askGitTrust(BuildContext context, FmController ctl, GitWatch git) async {
  final root = git.repo?.root;
  if (root == null) return;
  final ok = await showFmDialog<bool>(
    context,
    width: 460,
    (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmTitle('Show changes in “${p.basename(root)}”?', icon: Icons.account_tree_rounded),
        Text(
          'This repository has settings that start other programs when Git looks at it. That’s normal for some projects, but only go on if you trust where this folder came from.',
          style: TextStyle(fontSize: 14, height: 1.4, color: context.fm.mut),
        ),
        FmButtons([
          FmBtn('Cancel', onTap: () => Navigator.of(context).pop()),
          FmBtn('I trust it', primary: true, onTap: () => Navigator.of(context).pop(true)),
        ]),
      ],
    ),
  );
  if (ok != true) return;
  git.trusted.add(root);
  ctl.prefs['gitTrust'] = git.trusted.toList();
  ctl.onPrefs?.call();
  await git.read();
}

class _Changes extends StatefulWidget {
  final FmController ctl;
  final GitWatch git;
  const _Changes(this.ctl, this.git);
  @override
  State<_Changes> createState() => _ChangesState();
}

class _ChangesState extends State<_Changes> {
  final message = TextEditingController();

  /// Files left out of this commit.
  final off = <String>{};
  String? busy, problem;
  late final repo = widget.git.repo!;

  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  Future<void> _do(String doing, Future<String> Function() work, {bool close = false}) async {
    setState(() {
      busy = doing;
      problem = null;
    });
    String? done;
    try {
      done = await work();
    } on GitError catch (e) {
      problem = e.message;
    }
    if (widget.git.repo == repo) await widget.git.read();
    widget.ctl.refresh();
    if (done != null) widget.ctl.say(done);
    if (!mounted) return;
    setState(() => busy = null);
    if (done != null && close) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.git,
    builder: (context, _) {
      final c = context.fm, s = widget.git.repo == repo ? widget.git.state ?? const GitState() : const GitState();
      final l = s.changes, picked = [for (final x in l) if (!off.contains(x.path)) x], n = picked.length;
      final branch = s.branch.isEmpty ? 'no branch' : s.branch, free = busy == null;
      final sides = [if (s.ahead > 0) '${s.ahead} to push', if (s.behind > 0) '${s.behind} to pull'].join(', ');
      String files(int n) => '$n file${n == 1 ? '' : 's'}';
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FmTitle('Changes in ${p.basename(repo.root)}', icon: Icons.account_tree_rounded),
          Text(
            '${l.isEmpty ? 'Everything is saved on $branch.' : '${files(l.length)} changed on $branch. Tick what belongs in this commit.'}${sides.isEmpty ? '' : ' $sides.'}',
            style: TextStyle(fontSize: 14, color: c.mut),
          ),
          if (l.isNotEmpty) ...[
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: context.fit.short ? 110 : 250),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: l.length,
                itemBuilder: (context, i) {
                  final x = l[i], on = !off.contains(x.path);
                  return Row(
                    children: [
                      Expanded(child: FmCheck(x.path, on, free ? (v) => setState(() => v ? off.remove(x.path) : off.add(x.path)) : (_) {})),
                      const SizedBox(width: 8),
                      Text(x.mark.label, style: TextStyle(fontSize: 13, color: Color(x.mark.color))),
                      const SizedBox(width: 10),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            FmField(message, label: 'What changed', hint: 'What changed', enabled: free, onChanged: (_) => setState(() {})),
          ],
          if (problem != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(problem!, style: TextStyle(fontSize: 14, color: c.err))),
          if (busy != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(busy!, style: TextStyle(fontSize: 14, color: c.mut))),
          FmButtons([
            FmBtn('Close', onTap: () => Navigator.of(context).pop()),
            FmBtn('Pull', onTap: free && s.upstream != null ? () => _do('Pulling…', () async {
              await repo.pull();
              return 'Pulled. ${s.branch} is up to date';
            }) : null),
            FmBtn('Push', onTap: free && s.branch.isNotEmpty && (s.ahead > 0 || s.upstream == null) ? () => _do('Pushing…', () async {
              await repo.push(s);
              return 'Pushed ${s.branch}';
            }) : null),
            if (l.isNotEmpty)
              FmBtn('Commit', primary: true, onTap: free && n > 0 && message.text.trim().isNotEmpty ? () => _do('Committing…', () async {
                await repo.commit(picked, message.text.trim());
                message.clear();
                return 'Committed ${files(n)} to $branch';
              }) : null),
          ]),
        ],
      );
    },
  );
}

class _Branches extends StatefulWidget {
  final FmController ctl;
  final GitWatch git;
  const _Branches(this.ctl, this.git);
  @override
  State<_Branches> createState() => _BranchesState();
}

class _BranchesState extends State<_Branches> {
  final name = TextEditingController();
  late final repo = widget.git.repo!;
  late final Future<List<String>> _all = repo.branches();
  String? problem;
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _to(String b, {bool make = false}) async {
    setState(() => busy = true);
    try {
      await repo.switchTo(b, make: make);
      widget.ctl.say(make ? 'Made the branch $b' : 'Switched to $b');
      if (widget.git.repo == repo) await widget.git.read();
      widget.ctl.refresh();
      if (mounted) Navigator.of(context).pop();
    } on GitError catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          problem = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm, now = widget.git.state?.branch, typed = name.text.trim();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FmTitle('Switch branch', icon: Icons.fork_right_rounded),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: context.fit.short ? 110 : 260),
          child: FutureBuilder(
            future: _all,
            builder: (context, s) => ListView(
              shrinkWrap: true,
              children: [
                if (s.hasError) Text('${s.error}', style: TextStyle(color: c.err)),
                for (final b in s.data ?? const <String>[])
                  InkWell(
                    onTap: busy || b == now ? null : () => _to(b),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                      child: Row(
                        children: [
                          Icon(b == now ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, size: 20, color: b == now ? c.acc : c.mut),
                          const SizedBox(width: 10),
                          Expanded(child: Text(b, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: c.ink))),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        FmField(name, label: 'New branch', hint: 'Name for a new branch', enabled: !busy, onChanged: (_) => setState(() {}), onSubmitted: (v) => v.trim().isEmpty ? null : _to(v.trim(), make: true)),
        if (problem != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(problem!, style: TextStyle(fontSize: 14, color: c.err))),
        FmButtons([
          FmBtn('Close', onTap: () => Navigator.of(context).pop()),
          FmBtn('New branch', primary: true, onTap: busy || typed.isEmpty ? null : () => _to(typed, make: true)),
        ]),
      ],
    );
  }
}
