import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';

import '../actions/action_log.dart';
import '../app_theme.dart';
import '../db/hq_data.dart';
import '../db/queries.dart';
import '../widgets/format.dart';
import '../widgets/screen_frame.dart';
import 'team_messages.dart';

/// Messages from Gemstok Team (GSM-000001): to everyone, or to people you pick.
/// Preview first (sends nothing) → Send: confirm screen → Touch ID → action log.
/// Replies arrive in GSM-000001's chats — read them in the app signed in as gemstok.akj@gmail.com (HQ reads no chats).
class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key, required this.data});
  final HqData data;

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final _text = TextEditingController();
  final _search = TextEditingController();
  String _to = 'everyone'; // everyone · people
  String _app = 'all'; // 'all' = every app with chat, or one app from MessageApp.all
  final List<Map<String, dynamic>> _picked = []; // {id, gemstok_id, name}
  bool? _keySet;
  bool _busy = false;
  String? _error;
  String? _preview; // summary of the last dry run
  String? _previewFor; // what that preview was for (text + people) — Send needs a fresh preview
  String? _done;
  List<Map<String, dynamic>> _sent = [];

  static File get _historyFile =>
      File('${Platform.environment['HOME']}/Library/Application Support/Gemstok HQ/messages_sent.json');

  @override
  void initState() {
    super.initState();
    widget.data.use(const [Q.memberNames, Q.appUsers]);
    TeamMessages.keySet().then((v) => mounted ? setState(() => _keySet = v) : null);
    _loadHistory();
  }

  @override
  void dispose() {
    _text.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    try {
      final j = jsonDecode(await _historyFile.readAsString()) as List;
      if (mounted) setState(() => _sent = [for (final e in j) Map<String, dynamic>.from(e as Map)]);
    } catch (_) {}
  }

  Future<void> _remember(Map<String, dynamic> e) async {
    _sent.insert(0, e);
    try {
      await _historyFile.parent.create(recursive: true);
      await _historyFile.writeAsString(const JsonEncoder.withIndent('  ').convert(_sent.take(500).toList()));
    } catch (_) {}
  }

  /// Members who have opened [_app] (login_history).
  Set<String> get _appUserIds {
    final chatApps = {for (final a in MessageApp.all) if (a.chat) a.id};
    return {
      for (final r in widget.data.rows(Q.appUsers) ?? const <Map<String, dynamic>>[])
        if (_app == 'all' ? chatApps.contains(r['app']) : r['app'] == _app) '${r['member_id']}',
    };
  }

  /// How many of them are a guess (joined before app opens were recorded → counted as ManiKVault).
  int get _guessed => {
        for (final r in widget.data.rows(Q.appUsers) ?? const <Map<String, dynamic>>[])
          if (r['guessed'] == true && (_app == 'all' || r['app'] == _app)) '${r['member_id']}',
      }.length;

  MessageApp get _appInfo =>
      _app == 'all' ? const MessageApp('all', 'all apps') : MessageApp.all.firstWhere((a) => a.id == _app);

  /// Everyone = everyone who uses the chosen app (sent as a member list, so other apps' users get nothing).
  List<String>? get _ids => _to == 'everyone' ? (_appUserIds.toList()..sort()) : [for (final p in _picked) '${p['id']}'];
  String get _who => _to == 'everyone'
      ? 'everyone who uses ${_appInfo.label} (${_appUserIds.length})'
      : _picked.map((p) => '${p['name']} (${p['gemstok_id']})').join(', ');
  String get _fingerprint => '$_app|$_to|${_ids?.join(',')}|${_text.text.trim()}';

  Future<void> _dryRun() async {
    setState(() {
      _busy = true;
      _error = null;
      _done = null;
    });
    try {
      final r = await TeamMessages.send(_text.text, memberIds: _ids, dryRun: true);
      setState(() {
        _preview = TeamMessages.summary(r);
        _previewFor = _fingerprint;
      });
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Send as Gemstok Team?', style: jost(18, weight: 600)),
        content: SizedBox(
          width: 480,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('• To: $_who (preview: $_preview)', style: jost(14)),
            Text('• From: Gemstok Team (GSM-000001) — into each person\'s chat, with a push notification.', style: jost(14)),
            Text('• It can\'t be taken back. Chats clear themselves after 14 days (read) / 28 days (unread).', style: jost(14)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: HqColors.background, borderRadius: BorderRadius.circular(6)),
              child: Text(text, style: jost(14)),
            ),
            const SizedBox(height: 8),
            Text('Touch ID comes next. This is written to the HQ action log.', style: jost(12, color: HqColors.muted)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continue')),
        ],
      ),
    );
    if (ok != true) return;
    var touched = false;
    try {
      touched = await LocalAuthentication().authenticate(localizedReason: 'send a message as Gemstok Team');
    } catch (_) {}
    if (!touched) {
      setState(() => _error = 'Touch ID not confirmed — nothing was sent.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final details = {'app': _app, 'to': _to == 'everyone' ? 'everyone (${_ids?.length})' : _ids, 'chars': text.length};
    try {
      final r = await TeamMessages.send(text, memberIds: _ids, dryRun: false);
      final sum = TeamMessages.summary(r);
      await ActionLog.write('messages.send', {...details, 'result': sum}, ok: true);
      await _remember({'at': DateTime.now().toIso8601String(), 'to': _who, 'text': text, 'result': sum});
      setState(() {
        _done = 'Sent: $sum';
        _text.clear();
        _preview = null;
        _previewFor = null;
      });
    } catch (e) {
      await ActionLog.write('messages.send', details, ok: false, error: '$e');
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fresh = _preview != null && _previewFor == _fingerprint;
    final canGo = _keySet == true &&
        !_busy &&
        _appInfo.chat &&
        _text.text.trim().isNotEmpty &&
        (_to == 'everyone' ? _appUserIds.isNotEmpty : _picked.isNotEmpty);
    return ListView(padding: const EdgeInsets.all(32), children: [
      Text('Messages', style: jost(26, weight: 600)),
      const SizedBox(height: 4),
      Text('From Gemstok Team (GSM-000001) into people\'s chats, with a push. Replies come to GSM-000001 — read them '
          'in the app signed in with Google as gemstok.akj@gmail.com.',
          style: jost(14, color: HqColors.muted)),
      const SizedBox(height: 16),
      if (_keySet == false)
        const NoteBox(
          color: HqColors.warn,
          text: 'Add the broadcast key first: Settings → Other services → Team messages (same value as the Chat '
              'project\'s BROADCAST_ADMIN_KEY secret — in your Passwords app / ~/.zshrc).',
        ),
      if (_error != null) NoteBox(color: HqColors.bad, text: _error!),
      if (_done != null) NoteBox(color: HqColors.good, text: _done!),
      Text('App', style: jost(13, weight: 600, color: HqColors.muted)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 6, children: [
        ChoiceChip(
          label: const Text('All apps'),
          selected: _app == 'all',
          onSelected: (_) => setState(() {
            _app = 'all';
            _picked.clear();
          }),
        ),
        for (final a in MessageApp.all)
          ChoiceChip(
            label: Text(a.chat ? a.label : '${a.label} — no chat yet'),
            selected: _app == a.id,
            onSelected: a.chat
                ? (_) => setState(() {
                      _app = a.id;
                      _picked.clear(); // people are picked per app
                    })
                : null,
          ),
      ]),
      const SizedBox(height: 4),
      Text(
          '${_appUserIds.length} people use ${_appInfo.label}'
          '${_guessed > 0 ? ' ($_guessed of them joined before app opens were recorded — counted as ManiKVault)' : ''}. '
          'Only they get this message${_app == 'all' ? ' — once each, even if they use both apps' : ''}.',
          style: jost(12, color: HqColors.muted)),
      const SizedBox(height: 12),
      Choice<String>(
        options: {'everyone': 'Everyone on ${_appInfo.label}', 'people': 'Pick people'},
        value: _to,
        onChanged: (v) => setState(() => _to = v),
      ),
      if (_to == 'people') ...[const SizedBox(height: 12), _peoplePicker()],
      const SizedBox(height: 12),
      TextField(
        controller: _text,
        minLines: 5,
        maxLines: 12,
        maxLength: TeamMessages.maxLength,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: 'Message', alignLabelWithHint: true, border: OutlineInputBorder()),
      ),
      Row(children: [
        OutlinedButton(onPressed: canGo ? _dryRun : null, child: const Text('Preview (sends nothing)')),
        const SizedBox(width: 10),
        FilledButton(onPressed: canGo && fresh ? _send : null, child: const Text('Send…')),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            _busy
                ? 'Working…'
                : fresh
                    ? 'Preview: $_preview'
                    : _preview != null
                        ? 'Changed since the preview — preview again before sending.'
                        : 'Preview first: it shows how many people get it.',
            style: jost(13, color: fresh ? HqColors.ink : HqColors.muted),
          ),
        ),
      ]),
      const Heading('Sent from HQ'),
      if (_sent.isEmpty) Text('Nothing sent from HQ yet.', style: jost(13, color: HqColors.muted)),
      for (final e in _sent.take(30))
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${fmtDateTime(DateTime.tryParse('${e['at']}'))} · to ${e['to']} · ${e['result']}',
                style: jost(12, color: HqColors.muted)),
            Text('${e['text']}', style: jost(14)),
          ]),
        ),
    ]);
  }

  Widget _peoplePicker() {
    final all = widget.data.rows(Q.memberNames) ?? const <Map<String, dynamic>>[];
    final q = _search.text.trim().toLowerCase();
    final hits = q.length < 2
        ? const <Map<String, dynamic>>[]
        : all
            .where((m) => !_picked.any((p) => p['id'] == m['id']))
            .where((m) => _appUserIds.contains('${m['id']}')) // only people who use the chosen app
            .where((m) => '${m['name']} ${m['username'] ?? ''} ${m['gemstok_id']}'.toLowerCase().contains(q))
            .take(8)
            .toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final p in _picked)
          InputChip(
            label: Text('${p['name']} · ${p['gemstok_id']}'),
            onDeleted: () => setState(() => _picked.remove(p)),
          ),
      ]),
      const SizedBox(height: 8),
      SizedBox(
        width: 420,
        child: TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
              labelText: 'Search ${_appInfo.label} users: name, username or GSM ID',
              prefixIcon: const Icon(Icons.person_search, size: 18)),
        ),
      ),
      for (final m in hits)
        SizedBox(
          width: 420,
          child: ListTile(
            dense: true,
            title: Text('${m['name']}'),
            trailing: Text('${m['gemstok_id']}', style: jost(12, color: HqColors.muted)),
            onTap: () => setState(() {
              _picked.add(m);
              _search.clear();
            }),
          ),
        ),
    ]);
  }
}
