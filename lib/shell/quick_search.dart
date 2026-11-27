import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_theme.dart';
import 'sections.dart';

/// ⌘K: type a few letters → Enter opens the page. Finds page names, their hints and words for things
/// inside the pages ("zoho" → Renewals, "qr" → Leads, "tabs" → Blogs). ↑ ↓ to choose, Esc to close.
class QuickSearch extends StatefulWidget {
  const QuickSearch({super.key});

  static Future<HqSection?> open(BuildContext context) => showDialog<HqSection>(
        context: context,
        barrierColor: Colors.black26,
        builder: (_) => const QuickSearch(),
      );

  @override
  State<QuickSearch> createState() => _QuickSearchState();
}

class _QuickSearchState extends State<QuickSearch> {
  final _q = TextEditingController();
  int _at = 0;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  /// Best matches first: page name starts with it → name contains it → group / hint / inside words.
  List<HqSection> get _hits {
    final q = _q.text.trim().toLowerCase();
    final all = HqSection.values.where((s) => s.ready).toList();
    if (q.isEmpty) return all;
    int score(HqSection s) {
      final name = s.label.toLowerCase();
      if (name.startsWith(q)) return 0;
      if (name.contains(q)) return 1;
      if ((s.group ?? '').toLowerCase().startsWith(q)) return 2;
      if (s.words.split(' ').any((w) => w.startsWith(q))) return 3;
      if ('${s.about} ${s.words}'.toLowerCase().contains(q)) return 4;
      return 99;
    }

    final hits = all.where((s) => score(s) < 99).toList()..sort((a, b) => score(a).compareTo(score(b)));
    return hits;
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final n = _hits.length;
    if (e.logicalKey == LogicalKeyboardKey.arrowDown && n > 0) {
      setState(() => _at = (_at + 1) % n);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowUp && n > 0) {
      setState(() => _at = (_at - 1 + n) % n);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final hits = _hits;
    if (_at >= hits.length) _at = 0;
    return Align(
      alignment: const Alignment(0, -0.55),
      child: Material(
        color: HqColors.surface,
        elevation: 12,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 560,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Focus(
              onKeyEvent: _key,
              child: TextField(
                controller: _q,
                autofocus: true,
                style: jost(17),
                onChanged: (_) => setState(() => _at = 0),
                onSubmitted: (_) {
                  if (hits.isNotEmpty) Navigator.pop(context, hits[_at]);
                },
                decoration: const InputDecoration(
                  hintText: 'Go to…  (try "zoho", "qr", "restore", "domain")',
                  prefixIcon: Icon(Icons.search),
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 16),
                ),
              ),
            ),
            const Divider(height: 1),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: hits.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(18),
                      child: Text('Nothing found.', style: jost(13, color: HqColors.muted)),
                    )
                  : ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 6), children: [
                      for (var i = 0; i < hits.length; i++)
                        InkWell(
                          onTap: () => Navigator.pop(context, hits[i]),
                          child: Container(
                            color: i == _at ? HqColors.accent.withValues(alpha: 0.10) : null,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                            child: Row(children: [
                              Icon(hits[i].icon, size: 18, color: i == _at ? HqColors.accent : HqColors.muted),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(hits[i].label, style: jost(14, weight: 600)),
                                  Text(hits[i].about,
                                      maxLines: 1, overflow: TextOverflow.ellipsis, style: jost(12, color: HqColors.muted)),
                                ]),
                              ),
                              if (hits[i].group != null) Text(hits[i].group!, style: jost(11, color: HqColors.muted)),
                            ]),
                          ),
                        ),
                    ]),
            ),
          ]),
        ),
      ),
    );
  }
}
