import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/in_use.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

/// Which programs have [path] open, with a way to close them. True to try again.
Future<bool> showInUse(BuildContext context, String path, {String? title, String why = 'It can’t be changed while a program has it open.'}) async =>
    await showFmDialog<bool>(
      context,
      width: 460,
      (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FmTitle(title ?? '“${p.basename(path)}” is in use', icon: Icons.lock_clock_rounded),
          Text(why, style: TextStyle(fontSize: 14, color: context.fm.mut)),
          InUseList(path, sayNone: true),
          FmButtons([
            FmBtn('Cancel', onTap: () => Navigator.of(context).pop(false)),
            FmBtn('Try again', primary: true, onTap: () => Navigator.of(context).pop(true)),
          ]),
        ],
      ),
    ) ??
    false;

/// The programs that have a file open, each with a button that asks it to close.
class InUseList extends StatefulWidget {
  final String path;
  final bool sayNone;
  const InUseList(this.path, {super.key, this.sayNone = false});
  @override
  State<InUseList> createState() => _InUseListState();
}

class _InUseListState extends State<InUseList> {
  late Future<List<FileUser>> _l = usersOf(widget.path);
  final _asked = <int, bool?>{};

  Future<void> _close(FileUser u) async {
    setState(() => _asked[u.pid] = null);
    final ok = await askToClose(u).catchError((_) => false);
    if (!mounted) return;
    setState(() {
      _asked[u.pid] = ok;
      if (ok) _l = usersOf(widget.path);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    Widget note(String t) => Padding(padding: const EdgeInsets.only(top: 10), child: Text(t, style: TextStyle(fontSize: 14, color: c.mut)));
    return FutureBuilder(
      future: _l,
      builder: (context, s) {
        final l = s.data;
        if (l == null) return widget.sayNone ? note('Looking for the program…') : const SizedBox.shrink();
        if (l.isEmpty) return widget.sayNone ? note(_asked.containsValue(true) ? 'Nothing has it open now.' : 'FluidFiles can’t see which program it is. It may belong to the system or to another user.') : const SizedBox.shrink();
        return Column(
          children: [
            const SizedBox(height: 6),
            for (final u in l.take(6))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Icon(Icons.apps_rounded, size: 22, color: c.mut),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(u.name.isEmpty ? 'A program' : u.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
                          if (_asked[u.pid] == false) Text('It didn’t close. It may be asking you something.', style: TextStyle(fontSize: 13, color: c.mut)),
                          if (!u.canClose) Text('Part of the system', style: TextStyle(fontSize: 13, color: c.mut)),
                        ],
                      ),
                    ),
                    if (u.canClose) FmBtn(_asked.containsKey(u.pid) && _asked[u.pid] == null ? 'Asking…' : 'Ask it to close', onTap: _asked.containsKey(u.pid) && _asked[u.pid] == null ? null : () => _close(u)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
