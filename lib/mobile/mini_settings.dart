import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../blogs/blog_api.dart';
import '../db/hq_data.dart';
import '../db/hq_db.dart';
import '../db/projects.dart';
import '../settings/key_store.dart';
import '../widgets/format.dart';
import 'mini_alerts.dart';
import 'mini_guard.dart';

/// Settings on the phone. You type every key here yourself; they go straight into the phone's secure storage
/// (Android Keystore) and are never shown again — only "set / not set". Same rules as the Mac.
/// If the phone is ever lost: change the hq_reader passwords + broadcast key + blog admin password on the Mac.
class MiniSettings extends StatefulWidget {
  const MiniSettings({super.key, required this.data});
  final HqData data;
  @override
  State<MiniSettings> createState() => _MiniSettingsState();
}

class _MiniSettingsState extends State<MiniSettings> {
  /// The databases the phone reads (Today · Leads · Find a person · alerts).
  static const _ids = {
    'gemstok': 'Today, messages, leads, people, alerts',
    'mkv': 'stones + stone reports',
    'websites': 'lead clicks',
    'gemmit': 'post reports (alerts)',
  };
  final _set = <String, bool>{};
  final _check = <String, String>{};
  bool? _broadcast, _blog;
  bool _alertsOn = true;
  Map<String, dynamic> _last = {};
  String? _info;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    for (final id in _ids.keys) {
      _set[id] = await KeyStore.isSet(id);
    }
    _broadcast = (await KeyStore.serviceFields('broadcast'))['key']?.isNotEmpty == true;
    final b = await KeyStore.serviceFields('blogadmin');
    _blog = (b['email'] ?? '').isNotEmpty && (b['password'] ?? '').isNotEmpty;
    _alertsOn = await MiniAlerts.isOn();
    _last = await MiniAlerts.lastCheck();
    if (mounted) setState(() {});
  }

  HqProject _p(String id) => hqProjects.firstWhere((p) => p.id == id);

  /// One small form: the fields, Save. Secret fields are hidden while you type and never filled back in.
  Future<Map<String, String>?> _ask(String title, List<(String, String, bool)> fields, {String? help}) async {
    final c = [for (final _ in fields) TextEditingController()];
    final r = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: jost(18, weight: 600)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (help != null) Text(help, style: jost(12, color: HqColors.muted)),
            for (var i = 0; i < fields.length; i++)
              TextField(
                controller: c[i],
                obscureText: fields[i].$3,
                autocorrect: false,
                enableSuggestions: false, // the keyboard must not learn keys
                decoration: InputDecoration(labelText: fields[i].$2),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, {for (var i = 0; i < fields.length; i++) fields[i].$1: c[i].text.trim()}),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final x in c) {
        x.dispose();
      }
    });
    return r;
  }

  Future<void> _setDb(String id) async {
    final v = await _ask('${_p(id).name} — hq_reader', [('host', 'Pooler host (…pooler.supabase.com)', false), ('password', 'hq_reader password', true)],
        help: 'The same two things as Mac HQ → Settings for this database.');
    if (v == null) return;
    if (!KeyStore.poolerHost.hasMatch(v['host']!.toLowerCase()) || v['password']!.isEmpty) {
      setState(() => _info = 'Not saved: the host must end in .pooler.supabase.com and the password can\'t be empty.');
      return;
    }
    await KeyStore.save(id, host: v['host']!, password: v['password']!);
    widget.data.refreshAll();
    await _checkDb(id);
    await _reload();
  }

  Future<void> _checkDb(String id) async {
    setState(() => _check[id] = 'Checking…');
    final r = await HqDb.check(_p(id));
    if (mounted) setState(() => _check[id] = r.ok ? '✓ ${r.text}${r.verified ? '' : ' (SSL not verified)'}' : r.text);
  }

  Future<void> _remove(String label, Future<void> Function() remove) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove $label from this phone?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok == true) {
      await remove();
      await _reload();
    }
  }

  Widget _status(bool? set) => Text(set == true ? 'set' : 'not set',
      style: jost(12, weight: 600, color: set == true ? HqColors.good : HqColors.muted));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: HqColors.background, title: Text('Settings', style: jost(20, weight: 600))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (_info != null) MiniNote(_info!),
        MiniCard(title: 'Databases (read-only hq_reader)', children: [
          for (final e in _ids.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Row(children: [Expanded(child: Text(_p(e.key).name, style: jost(14, weight: 600))), _status(_set[e.key])]),
              subtitle: Text(_check[e.key] ?? e.value, style: jost(12, color: HqColors.muted)),
              onTap: () => _setDb(e.key),
              trailing: PopupMenuButton<String>(
                onSelected: (a) => a == 'check'
                    ? _checkDb(e.key)
                    : _remove(_p(e.key).name, () => KeyStore.remove(e.key)),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'check', child: Text('Check')),
                  PopupMenuItem(value: 'remove', child: Text('Remove')),
                ],
              ),
            ),
          Text('Tap one to type its host + password.', style: jost(11, color: HqColors.muted)),
        ]),
        MiniCard(title: 'Keys', children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Row(children: [Expanded(child: Text('Broadcast key (Messages)', style: jost(14, weight: 600))), _status(_broadcast)]),
            subtitle: Text('BROADCAST_ADMIN_KEY of the Chat project', style: jost(12, color: HqColors.muted)),
            onTap: () async {
              final v = await _ask('Broadcast key', [('key', 'Broadcast key', true)]);
              if (v != null && v['key']!.isNotEmpty) await KeyStore.saveServiceFields('broadcast', v);
              await _reload();
            },
            onLongPress: () => _remove('the broadcast key', () => KeyStore.removeService('broadcast')),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Row(children: [Expanded(child: Text('Blog admin (Blogs)', style: jost(14, weight: 600))), _status(_blog)]),
            subtitle: Text(_check['blog'] ?? 'Same login as the blog admin page', style: jost(12, color: HqColors.muted)),
            onTap: () async {
              final v = await _ask('Blog admin', [('email', 'Admin e-mail', false), ('password', 'Admin password', true)]);
              if (v == null) return;
              await KeyStore.saveServiceFields('blogadmin', v);
              setState(() => _check['blog'] = 'Checking…');
              try {
                _check['blog'] = '✓ ${await BlogApi.check()}';
              } catch (e) {
                _check['blog'] = '$e';
              }
              await _reload();
            },
            onLongPress: () => _remove('the blog admin login', () => KeyStore.removeService('blogadmin')),
          ),
          Text('Tap to type a key · press and hold to remove it.', style: jost(11, color: HqColors.muted)),
        ]),
        MiniCard(title: 'Alerts', children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _alertsOn,
            title: Text('New sign-ups, restore requests, reports', style: jost(14)),
            subtitle: Text('Checks about every 15 minutes, also when the app is closed. Counts only — no names.',
                style: jost(12, color: HqColors.muted)),
            onChanged: (v) async {
              await MiniAlerts.turn(v);
              await _reload();
            },
          ),
          Text(
            _last['checked_at'] == null
                ? 'Not checked yet.'
                : 'Last check: ${fmtDateTime(DateTime.tryParse('${_last['checked_at']}'))} — ${_last['result'] ?? ''}',
            style: jost(12, color: HqColors.muted),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () async {
              setState(() => _info = 'Checking…');
              final t = await MiniAlerts.checkNow();
              setState(() => _info = 'Check: $t');
              await _reload();
            },
            child: const Text('Check now'),
          ),
        ]),
        Text('If this phone is ever lost: on the Mac, change the hq_reader passwords, the broadcast key and the blog '
            'admin password. Then nothing on the phone works any more.', style: jost(12, color: HqColors.muted)),
      ]),
    );
  }
}
