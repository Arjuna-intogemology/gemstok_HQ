import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../blogs/blog_api.dart';
import '../blogs/blog_drafts.dart';
import '../renewals/renewals_store.dart';
import '../shell/sections.dart';

/// Top of Today: one row of buttons to jump straight to what needs you
/// (only shown when there's something), then the pages you use most.
class NeedsYou extends StatefulWidget {
  const NeedsYou({super.key, required this.onOpen, this.reports, this.restores});
  final ValueChanged<HqSection> onOpen;
  final int? reports; // open reports (null = not connected)
  final int? restores; // pending restore requests
  @override
  State<NeedsYou> createState() => _NeedsYouState();
}

class _NeedsYouState extends State<NeedsYou> {
  int _renewals = 0;
  int _drafts = 0;

  @override
  void initState() {
    super.initState();
    RenewalStore.load().then((l) {
      if (mounted) {
        setState(() => _renewals = l.where((r) => r.daysLeft != null && r.daysLeft! <= RenewalStore.warnDays).length);
      }
    }).catchError((_) {});
    Future.wait([for (final b in BlogSite.all) BlogDrafts.forBlog(b.id)]).then((all) {
      if (mounted) setState(() => _drafts = all.fold(0, (n, l) => n + l.length));
    }).catchError((_) {});
  }

  Widget _chip(HqSection s, String text, {bool warn = false}) => ActionChip(
        avatar: Icon(s.icon, size: 16, color: warn ? HqColors.warn : HqColors.muted),
        label: Text(text, style: jost(13, weight: warn ? 600.0 : 450.0)),
        side: BorderSide(color: warn ? HqColors.warn : HqColors.line),
        backgroundColor: HqColors.surface,
        onPressed: () => widget.onOpen(s),
      );

  String _n(int n, String one, String many) => '$n ${n == 1 ? one : many}';

  @override
  Widget build(BuildContext context) {
    final rq = widget.restores ?? 0, rp = widget.reports ?? 0;
    final needs = [
      if (rq > 0) _chip(HqSection.restores, _n(rq, 'restore request waiting', 'restore requests waiting'), warn: true),
      if (rp > 0) _chip(HqSection.reports, _n(rp, 'report to look at', 'reports to look at'), warn: true),
      if (_renewals > 0) _chip(HqSection.renewals, _n(_renewals, 'renewal due soon', 'renewals due soon'), warn: true),
      if (_drafts > 0) _chip(HqSection.blogs, _n(_drafts, 'unsaved blog writing', 'unsaved blog writings'), warn: true),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(needs.isEmpty ? 'Nothing needs you right now ✓' : 'Needs you',
            style: jost(13, weight: 600, color: needs.isEmpty ? HqColors.good : HqColors.ink)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ...needs,
          _chip(HqSection.messages, 'Send a message'),
          _chip(HqSection.blogs, 'Write a post'),
          _chip(HqSection.people, 'Find a person'),
          _chip(HqSection.leads, 'Leads'),
        ]),
        const SizedBox(height: 6),
        Text('Tip: press ⌘K anywhere to jump to any page.', style: jost(11, color: HqColors.muted)),
      ]),
    );
  }
}
