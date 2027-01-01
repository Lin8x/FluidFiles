import 'dart:io';

import 'package:fluidtransfer/files/git.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Git in folders, with the real Git on a repository in a temporary folder.
void main() {
  late Directory tmp;
  late GitRepo repo;
  Future<void> write(String name, String text) async {
    final f = File(p.join(repo.root, name));
    await f.parent.create(recursive: true);
    await f.writeAsString(text);
  }

  setUp(() async {
    tmp = await Directory(Directory.systemTemp.resolveSymbolicLinksSync()).createTemp('ff-git');
    repo = GitRepo(p.join(tmp.path, 'work'));
    await Directory(repo.root).create();
    await repo.run(['init', '-b', 'main']);
    await repo.run(['config', 'user.name', 'Sam Example']);
    await repo.run(['config', 'user.email', 'sam@example.com']);
    await write('a.txt', 'one\n');
    await write('old name.txt', 'a file that only gets another name\n');
    await repo.run(['add', '-A']);
    await repo.run(['commit', '-m', 'first']);
  });
  tearDown(() => tmp.delete(recursive: true));

  test('reads what git status prints', () {
    final s = GitState.parse(
      '# branch.oid 1\u0000# branch.head main\u0000# branch.upstream origin/main\u0000# branch.ab +2 -1\u0000'
      '1 .M N... 100644 100644 100644 a a with space.txt\u00002 R. N... 100644 100644 100644 a a R100 new.txt\u0000old.txt\u0000'
      'u UU N... 100644 100644 100644 100644 a a a both.txt\u0000? fresh/\u0000',
    );
    expect((s.branch, s.upstream, s.ahead, s.behind), ('main', 'origin/main', 2, 1));
    expect(s.changes, [
      (path: 'with space.txt', was: null, mark: GitMark.changed),
      (path: 'new.txt', was: 'old.txt', mark: GitMark.changed),
      (path: 'both.txt', was: null, mark: GitMark.conflict),
      (path: 'fresh/', was: null, mark: GitMark.added),
    ]);
  });

  test('marks files and the folders they are in, and finds the repository from inside', () async {
    await write('a.txt', 'two\n');
    await write('sub/deep/new [1].txt', 'x');
    final inside = p.join(repo.root, 'sub', 'deep');
    expect((await GitRepo.of(inside))?.root, repo.root);
    expect(await GitRepo.of(tmp.path), isNull);
    final m = GitWatch.marksOf(repo.root, await repo.status());
    expect(m[p.join(repo.root, 'a.txt')], GitMark.changed);
    expect(m[p.join(repo.root, 'sub')], GitMark.added);
  });

  test('commits what is ticked and leaves the rest', () async {
    await write('a.txt', 'two\n');
    await write('b [1].txt', 'new');
    await write('c.txt', 'not yet');
    await repo.run(['mv', 'old name.txt', 'new name.txt']);
    final s = await repo.status();
    await repo.commit([for (final x in s.changes) if (x.path != 'c.txt') x], 'Some changes');
    expect((await repo.status()).changes.map((x) => x.path), ['c.txt']);
    expect(await repo.run(['log', '-1', '--format=%s']), 'Some changes\n');
  });

  test('branches, and pushing for the first time', () async {
    final server = p.join(tmp.path, 'server.git');
    await repo.run(['init', '--bare', server]);
    await expectLater(repo.push(await repo.status()), throwsA(isA<GitError>()));
    await repo.run(['remote', 'add', 'origin', server]);
    await repo.switchTo('december', make: true);
    expect(await repo.branches(), ['december', 'main']);
    await repo.push(await repo.status());
    final s = await repo.status();
    expect((s.branch, s.upstream, s.ahead), ('december', 'origin/december', 0));
    expect(() => repo.switchTo('--orphan'), throwsA(isA<GitError>()));
  });

  test('a repository that would start programs is not read before someone agrees', () async {
    expect(await repo.startsPrograms(), isFalse);
    await repo.run(['config', 'filter.x.clean', 'touch started']);
    expect(await repo.startsPrograms(), isTrue);
  });
}
