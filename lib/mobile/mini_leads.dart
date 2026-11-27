import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../app_theme.dart';
import '../db/hq_data.dart';
import '../db/queries.dart';
import '../leads/lead_names_code.dart';
import '../widgets/format.dart';
import 'mini_guard.dart';
import 'mini_lock.dart';
import 'mini_store.dart';

/// Leads on the phone: each campaign link / QR → clicks (all time, 7 days) and who signed up through it.
/// Names come from Mac HQ (Leads → "Names to phone" → scan). Creating links stays on the Mac.
class MiniLeads extends StatefulWidget {
  const MiniLeads({super.key, required this.data});
  final HqData data;
  @override
  State<MiniLeads> createState() => _MiniLeadsState();
}

class _MiniLeadsState extends State<MiniLeads> {
  static const _queries = [Q.campaignVisits, Q.campaignSignups, Q.campaignPeople];
  Map<String, LeadName> _names = {};
  String? _open; // tag shown with its people
  String? _info;

  @override
  void initState() {
    super.initState();
    widget.data.use(_queries);
    _loadNames();
  }

  Future<void> _loadNames() async {
    final n = await MiniStore.leadNames();
    if (mounted) setState(() => _names = n);
  }

  Future<void> _scan() async {
    final code = await MiniLock.instance.whileAway(
        () async => Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const _ScanPage())));
    if (code == null) return;
    try {
      final names = LeadNamesCode.decode(code);
      await MiniStore.saveLeadNames(names);
      setState(() {
        _names = names;
        _info = 'Copied ${names.length} campaign names from the Mac.';
      });
    } catch (e) {
      setState(() => _info = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    return ListenableBuilder(
      listenable: d,
      builder: (context, _) {
        final visits = {for (final r in d.rows(Q.campaignVisits) ?? const <Map<String, dynamic>>[]) '${r['tag']}': r};
        final signups = {for (final r in d.rows(Q.campaignSignups) ?? const <Map<String, dynamic>>[]) '${r['tag']}': r['signups'] as int? ?? 0};
        final people = d.rows(Q.campaignPeople) ?? const <Map<String, dynamic>>[];
        final tags = {..._names.keys, ...visits.keys, ...signups.keys}.toList()
          ..sort((a, b) => ((visits[b]?['visits'] as int?) ?? 0).compareTo((visits[a]?['visits'] as int?) ?? 0));
        return RefreshIndicator(
          onRefresh: () => d.refresh(_queries),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (_info != null) MiniNote(_info!, color: HqColors.accent),
            if (d.isNotSet(Q.campaignSignups)) const MiniNote('Connect Gemstok and IntoGemology: Settings → Databases.'),
            if (_names.isEmpty)
              const MiniNote('No names yet — on the Mac: HQ → Leads → "Names to phone", then press the button below.'),
            OutlinedButton.icon(
              onPressed: _scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(_names.isEmpty ? 'Copy names from Mac' : 'Copy names from Mac again'),
            ),
            const SizedBox(height: 12),
            for (final t in tags)
              MiniCard(
                onTap: () => setState(() => _open = _open == t ? null : t),
                children: [
                  Row(children: [
                    Icon(_names[t]?.isPerson == true ? Icons.person_outline : Icons.place_outlined, size: 18, color: HqColors.muted),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_names[t]?.name ?? t, style: jost(15, weight: 600))),
                    Text('${fmtNum(signups[t] ?? 0)} joined', style: jost(13, weight: 600, color: HqColors.good)),
                  ]),
                  const SizedBox(height: 4),
                  Text(
                    [
                      'tag: $t',
                      if ((_names[t]?.where ?? '').isNotEmpty) _names[t]!.where,
                      '${fmtNum(visits[t]?['visits'] ?? 0)} clicks · 7 days: ${fmtNum(visits[t]?['visits_7d'] ?? 0)}',
                    ].join(' · '),
                    style: jost(12, color: HqColors.muted),
                  ),
                  if (_open == t) ...[
                    const Divider(),
                    if (people.where((p) => p['tag'] == t).isEmpty)
                      Text('Nobody signed up through this one yet.', style: jost(13, color: HqColors.muted)),
                    for (final p in people.where((p) => p['tag'] == t))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text('${p['name'] ?? '–'} · ${p['gsm'] ?? ''} · ${p['app'] ?? ''} · ${fmtDate(p['at'] as DateTime?)}',
                            style: jost(13)),
                      ),
                  ],
                ],
              ),
          ]),
        );
      },
    );
  }
}

/// Camera page: point at the QR on the Mac. Closes by itself on the first HQ lead code it sees.
class _ScanPage extends StatefulWidget {
  const _ScanPage();
  @override
  State<_ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<_ScanPage> {
  bool _done = false;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Scan the QR on the Mac')),
        body: MobileScanner(
          onDetect: (capture) {
            if (_done) return;
            for (final b in capture.barcodes) {
              final v = b.rawValue;
              if (v != null && v.startsWith(LeadNamesCode.prefix)) {
                _done = true;
                Navigator.pop(context, v);
                return;
              }
            }
          },
        ),
      );
}
