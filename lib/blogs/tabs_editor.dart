import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../widgets/dispose_later.dart';
import 'blog_api.dart';

/// Edit one blog's tabs on a copy: rename, reorder (↑ ↓), show / hide, add, remove.
/// Nothing is saved here — the caller compares and saves with one confirm + Touch ID.
/// [inUse] = how many posts use each code (a tab in use can't be removed, only hidden).
class TabsEditor extends StatefulWidget {
  const TabsEditor({super.key, required this.blog, required this.tabs, required this.inUse});
  final BlogSite blog;
  final List<BlogTab> tabs;
  final Map<String, int> inUse;

  static Future<List<BlogTab>?> open(BuildContext context, BlogSite blog, List<BlogTab> tabs, Map<String, int> inUse) =>
      showDialog<List<BlogTab>>(context: context, builder: (_) => TabsEditor(blog: blog, tabs: tabs, inUse: inUse));

  @override
  State<TabsEditor> createState() => _TabsEditorState();
}

class _TabsEditorState extends State<TabsEditor> {
  late final List<BlogTab> _t = [
    for (final x in widget.tabs) BlogTab(id: x.id, code: x.code, label: x.label, sort: x.sort, visible: x.visible),
  ];
  final _new = TextEditingController();
  String? _err;

  @override
  void dispose() {
    disposeLater([_new]);
    super.dispose();
  }

  void _move(int i, int by) {
    final j = i + by;
    if (j < 0 || j >= _t.length) return;
    setState(() {
      final x = _t.removeAt(i);
      _t.insert(j, x);
    });
  }

  void _add() {
    final label = _new.text.trim();
    final code = BlogApi.tabCode(label);
    if (code.isEmpty) return setState(() => _err = 'Type a name with letters or numbers.');
    if (_t.any((x) => x.code == code)) return setState(() => _err = 'There is already a tab "$code".');
    setState(() {
      _t.add(BlogTab(code: code, label: label));
      _new.clear();
      _err = null;
    });
  }

  Future<void> _rename(BlogTab x) async {
    final c = TextEditingController(text: x.label);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Rename tab', style: jost(18, weight: 600)),
        content: SizedBox(
          width: 360,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: c, autofocus: true, onSubmitted: (t) => Navigator.pop(ctx, t.trim())),
            const SizedBox(height: 6),
            Text('Posts keep their code "${x.code}" — only the tab\'s name changes.', style: jost(12, color: HqColors.muted)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Rename')),
        ],
      ),
    );
    disposeLater([c]);
    if (v != null && v.isNotEmpty && v.length <= 40) setState(() => x.label = v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Tabs — ${widget.blog.label}', style: jost(18, weight: 600)),
      content: SizedBox(
        width: 560,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('The order here is the order on the site. Hidden tabs disappear from the site; their posts stay.',
              style: jost(12, color: HqColors.muted)),
          const SizedBox(height: 10),
          if (_t.isEmpty) Text('No tabs yet.', style: jost(13, color: HqColors.muted)),
          for (var i = 0; i < _t.length; i++)
            Row(children: [
              IconButton(onPressed: i == 0 ? null : () => _move(i, -1), icon: const Icon(Icons.arrow_upward, size: 16)),
              IconButton(
                  onPressed: i == _t.length - 1 ? null : () => _move(i, 1), icon: const Icon(Icons.arrow_downward, size: 16)),
              Expanded(
                child: InkWell(
                  onTap: () => _rename(_t[i]),
                  child: Text.rich(TextSpan(children: [
                    TextSpan(
                        text: _t[i].label,
                        style: jost(14, weight: 600, color: _t[i].visible ? HqColors.ink : HqColors.muted)),
                    TextSpan(
                        text: '  ${_t[i].code} · ${widget.inUse[_t[i].code] ?? 0} post(s)${_t[i].id.isEmpty ? ' · new' : ''}',
                        style: jost(12, color: HqColors.muted)),
                  ])),
                ),
              ),
              Switch(value: _t[i].visible, onChanged: (v) => setState(() => _t[i].visible = v)),
              IconButton(
                tooltip: (widget.inUse[_t[i].code] ?? 0) > 0 ? 'In use — hide it instead' : 'Remove',
                onPressed: (widget.inUse[_t[i].code] ?? 0) > 0 ? null : () => setState(() => _t.removeAt(i)),
                icon: const Icon(Icons.delete_outline, size: 18),
              ),
            ]),
          const Divider(),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _new,
                onSubmitted: (_) => _add(),
                decoration: const InputDecoration(labelText: 'New tab name', hintText: 'e.g. Investment'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: _add, child: const Text('Add')),
          ]),
          if (_err != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_err!, style: jost(12, color: HqColors.bad))),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            for (var i = 0; i < _t.length; i++) {
              _t[i].sort = (i + 1) * 10;
            }
            Navigator.pop(context, _t);
          },
          child: const Text('Save tabs…'),
        ),
      ],
    );
  }
}
