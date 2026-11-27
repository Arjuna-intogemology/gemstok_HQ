import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../blogs/blog_api.dart';
import '../blogs/blog_drafts.dart';
import '../db/hq_data.dart';
import '../db/queries.dart';
import '../widgets/format.dart';
import 'mini_guard.dart';

/// Today on the phone: what needs you (so you know when to go to the Mac), the day's numbers,
/// and the newest sign-ups. Same queries as Mac HQ → Today. Pull down to reload.
class MiniToday extends StatefulWidget {
  const MiniToday({super.key, required this.data, required this.onOpen});
  final HqData data;
  final ValueChanged<int> onOpen; // jump to another tab
  @override
  State<MiniToday> createState() => _MiniTodayState();
}

class _MiniTodayState extends State<MiniToday> {
  static const _queries = [Q.today, Q.mkvStones, Q.traderReports, Q.mkvStoneReports, Q.restoreRequests, Q.newestMembers];
  int _drafts = 0;

  @override
  void initState() {
    super.initState();
    widget.data.use(_queries);
    Future.wait([for (final b in BlogSite.all) BlogDrafts.forBlog(b.id)]).then((all) {
      if (mounted) setState(() => _drafts = all.fold(0, (n, l) => n + l.length));
    }).catchError((_) {});
  }

  Widget _number(String label, Object? value, String sub) => Expanded(
        child: MiniCard(children: [
          Text(label, style: jost(12, color: HqColors.muted)),
          const SizedBox(height: 4),
          Text(fmtNum(value), style: jost(26, weight: 600)),
          Text(sub, style: jost(11, color: HqColors.muted)),
        ]),
      );

  Widget _need(IconData icon, String text, {VoidCallback? onTap}) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: HqColors.warn),
        title: Text(text, style: jost(14, weight: 500)),
        trailing: onTap == null ? null : const Icon(Icons.chevron_right),
        onTap: onTap,
      );

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    return ListenableBuilder(
      listenable: d,
      builder: (context, _) {
        final row = d.rows(Q.today)?.firstOrNull;
        final stones = d.rows(Q.mkvStones)?.firstOrNull;
        final openReports = (d.rows(Q.traderReports) ?? const []).where((r) => r['status'] == 'open').length +
            (d.rows(Q.mkvStoneReports) ?? const []).where((r) => r['status'] == 'open').length;
        final pending = (d.rows(Q.restoreRequests) ?? const []).where((r) => r['status'] == 'pending').toList();
        final newest = (d.rows(Q.newestMembers) ?? const []).take(8).toList();
        final loading = _queries.any(d.isLoading);
        final notSet = d.isNotSet(Q.today);
        final err = d.error(Q.today);

        final needs = <Widget>[
          if (pending.isNotEmpty)
            _need(Icons.restore_outlined,
                '${pending.length} restore request${pending.length == 1 ? '' : 's'} waiting — approve on the Mac'),
          if (openReports > 0)
            _need(Icons.flag_outlined, '$openReports report${openReports == 1 ? '' : 's'} to look at — on the Mac'),
          if (_drafts > 0)
            _need(Icons.edit_note_outlined, '$_drafts unsaved blog writing${_drafts == 1 ? '' : 's'}',
                onTap: () => widget.onOpen(2)),
        ];

        return RefreshIndicator(
          onRefresh: () => d.refresh(_queries),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (notSet) const MiniNote('Connect the Gemstok database first: Settings (top right) → Databases.'),
            if (err != null) MiniNote('Couldn\'t load: $err', color: HqColors.bad),
            MiniCard(
              title: needs.isEmpty ? 'Nothing needs you right now ✓' : 'Needs you',
              children: needs.isEmpty
                  ? [Text(loading ? 'Loading…' : 'No restore requests or reports waiting.', style: jost(13, color: HqColors.muted))]
                  : needs,
            ),
            if (row != null) ...[
              Row(children: [
                _number('Sign-ups today', row['signups_today'], '7 days: ${fmtNum(row['signups_7d'])}'),
                const SizedBox(width: 10),
                _number('Active today', row['active_today'], '7 days: ${fmtNum(row['active_7d'])}'),
              ]),
              Row(children: [
                _number('Credits bought', row['credits_today'], '7 days: ${fmtNum(row['credits_7d'])}'),
                const SizedBox(width: 10),
                if (stones != null)
                  _number('Stones listed', stones['listed_today'], 'on market: ${fmtNum(stones['market_active'])}')
                else
                  _number('Stones listed', '–', 'connect ManiKVault data'),
              ]),
            ],
            if (newest.isNotEmpty)
              MiniCard(title: 'Newest sign-ups', children: [
                for (final m in newest)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Expanded(
                        child: Text('${m['name'] ?? m['username'] ?? '–'}  ·  ${m['gemstok_id'] ?? ''}',
                            overflow: TextOverflow.ellipsis, style: jost(14)),
                      ),
                      Text('${m['app'] ?? ''} · ${fmtAgo(m['created_at'] as DateTime?)}',
                          style: jost(12, color: HqColors.muted)),
                    ]),
                  ),
              ]),
            Text(
              d.loadedAt(Q.today) == null ? '' : 'Loaded ${fmtTime(d.loadedAt(Q.today)!)} · pull down to reload',
              textAlign: TextAlign.center,
              style: jost(11, color: HqColors.muted),
            ),
          ]),
        );
      },
    );
  }
}
