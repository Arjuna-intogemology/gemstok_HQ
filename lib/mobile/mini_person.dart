import 'package:flutter/material.dart';
import 'package:postgres/postgres.dart';

import '../app_theme.dart';
import '../db/hq_db.dart';
import '../db/projects.dart';
import '../db/queries.dart';
import '../widgets/format.dart';
import 'mini_guard.dart';

/// Find a person on the phone: GSM ID or username → the basics + how many stones they have.
/// The full page (credits, purchases, sign-in, device…) stays on the Mac.
class MiniPerson extends StatefulWidget {
  const MiniPerson({super.key});
  @override
  State<MiniPerson> createState() => _MiniPersonState();
}

class _MiniPersonState extends State<MiniPerson> {
  final _q = TextEditingController();
  List<Map<String, dynamic>>? _found;
  final _stones = <String, String>{};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _q.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _found = null;
      _stones.clear();
    });
    final gsm = RegExp(r'^\d+$').hasMatch(q) ? 'GSM-${q.padLeft(6, '0')}' : q; // "17" → GSM-000017
    final user = q.startsWith('@') ? q.substring(1) : q;
    Connection? conn;
    try {
      conn = await HqDb.open(hqProjects.firstWhere((p) => p.id == 'gemstok'));
      _found = (await conn.execute(Q.personSql, parameters: [gsm, user])).map((r) => r.toColumnMap()).toList();
    } catch (e) {
      _error = '$e';
    } finally {
      await conn?.close();
    }
    // stones (ManiKVault data) — quietly skipped if that database isn't connected on the phone
    final ids = [for (final p in _found ?? const <Map<String, dynamic>>[]) '${p['member_id']}'];
    if (ids.isNotEmpty) {
      Connection? mkv;
      try {
        mkv = await HqDb.open(hqProjects.firstWhere((p) => p.id == 'mkv'));
        for (final id in ids) {
          final r = (await mkv.execute(Q.personStonesSql, parameters: [id])).first.toColumnMap();
          _stones[id] = '${r['stones']} stones · ${r['on_market']} on the Market · ${r['sold']} sold';
        }
      } catch (e) {
        for (final id in ids) {
          _stones[id] = 'stones: couldn\'t load ($e)';
        }
      } finally {
        await mkv?.close();
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _line(String label, Object? value) {
    final v = value is DateTime ? fmtDateTime(value) : '${value ?? ''}';
    if (v.isEmpty || v == 'null') return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 100, child: Text(label, style: jost(13, color: HqColors.muted))),
        Expanded(child: Text(v, style: jost(14))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      TextField(
        controller: _q,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _search(),
        decoration: InputDecoration(
          hintText: 'GSM-000017, 17 or username',
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _busy ? null : _search),
        ),
      ),
      const SizedBox(height: 12),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) MiniNote(_error!, color: HqColors.bad),
      if (_found != null && _found!.isEmpty) const MiniNote('Nobody with that GSM ID or username.'),
      for (final p in _found ?? const <Map<String, dynamic>>[])
        MiniCard(title: '${p['name'] ?? '–'}', children: [
          if (p['is_deleted'] == true) MiniNote('Deleted account (${fmtDate(p['deleted_at'] as DateTime?)})', color: HqColors.bad),
          _line('GSM ID', p['gemstok_id']),
          _line('Username', p['username'] == null ? null : '@${p['username']}'),
          _line('Joined', p['created_at']),
          _line('Joined in', p['signup_app']),
          _line('Apps used', p['apps']),
          _line('Last seen', p['last_seen_at'] == null ? null : '${fmtAgo(p['last_seen_at'] as DateTime?)} in ${p['last_seen_app'] ?? '?'}'),
          _line('Tier', '${p['tier'] ?? '–'}${p['verified'] == true ? ' · verified' : ''}'),
          _line('Roles', p['roles']),
          _line('Country', p['country']),
          _line('Stones', _stones['${p['member_id']}']),
          const SizedBox(height: 6),
          Text('More (credits, purchases, sign-in, device) on the Mac → Find a person.', style: jost(11, color: HqColors.muted)),
        ]),
    ]);
  }
}
