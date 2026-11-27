import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../db/hq_data.dart';
import '../db/queries.dart';
import '../messages/team_messages.dart';
import '../widgets/format.dart';
import 'mini_guard.dart';
import 'mini_lock.dart';
import 'mini_store.dart';

/// Messages on the phone: as Gemstok Team (GSM-000001) to EVERYONE who uses one app, or all apps.
/// (Picking single people stays on the Mac.) Preview first → Send: what happens → fingerprint → action log.
class MiniMessages extends StatefulWidget {
  const MiniMessages({super.key, required this.data});
  final HqData data;
  @override
  State<MiniMessages> createState() => _MiniMessagesState();
}

class _MiniMessagesState extends State<MiniMessages> {
  final _text = TextEditingController();
  String _app = 'all';
  bool? _keySet;
  bool _busy = false;
  String? _error, _done, _preview, _previewFor;
  List<Map<String, dynamic>> _sent = [];

  Future<File> get _history async => File('${await MiniStore.base()}/messages_sent.json');

  @override
  void initState() {
    super.initState();
    widget.data.use(const [Q.appUsers]);
    TeamMessages.keySet().then((v) => mounted ? setState(() => _keySet = v) : null);
    _text.addListener(() {
      MiniLock.instance.activity(); // typing counts as "still here"
      setState(() {});
    });
    _loadHistory();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    try {
      final j = jsonDecode(await (await _history).readAsString()) as List;
      if (mounted) setState(() => _sent = [for (final e in j) Map<String, dynamic>.from(e as Map)]);
    } catch (_) {}
  }

  Future<void> _remember(Map<String, dynamic> e) async {
    _sent.insert(0, e);
    try {
      final f = await _history;
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(_sent.take(200).toList()));
    } catch (_) {}
  }

  /// Everyone who uses the chosen app (same rule as the Mac: sent as a member list, so other apps' users get nothing).
  List<String> get _ids {
    final chatApps = {for (final a in MessageApp.all) if (a.chat) a.id};
    return {
      for (final r in widget.data.rows(Q.appUsers) ?? const <Map<String, dynamic>>[])
        if (_app == 'all' ? chatApps.contains(r['app']) : r['app'] == _app) '${r['member_id']}',
    }.toList()
      ..sort();
  }

  String get _appLabel => _app == 'all' ? 'all apps' : MessageApp.all.firstWhere((a) => a.id == _app).label;
  String get _fingerprint => '$_app|${_ids.length}|${_text.text.trim()}';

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
    final ids = _ids;
    final who = 'everyone who uses $_appLabel (${ids.length})';
    String? sum;
    setState(() {
      _error = null;
      _done = null;
    });
    try {
      final ok = await miniGuarded(
        context,
        'Send as Gemstok Team',
        [
          'To: $who — preview said: $_preview',
          'From: Gemstok Team (GSM-000001), into each person\'s chat, with a push.',
          'It can\'t be taken back.',
        ],
        'messages.send',
        {'app': _app, 'to': 'everyone (${ids.length})', 'chars': text.length},
        () async {
          setState(() => _busy = true);
          sum = TeamMessages.summary(await TeamMessages.send(text, memberIds: ids, dryRun: false));
        },
        showText: text,
      );
      if (ok) {
        await _remember({'at': DateTime.now().toIso8601String(), 'to': who, 'text': text, 'result': sum});
        setState(() {
          _done = 'Sent: $sum';
          _text.clear();
          _preview = _previewFor = null;
        });
      }
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.data,
      builder: (context, _) {
        final loaded = widget.data.rows(Q.appUsers) != null;
        final fresh = _preview != null && _previewFor == _fingerprint;
        final canGo = _keySet == true && !_busy && loaded && _text.text.trim().isNotEmpty && _ids.isNotEmpty;
        return ListView(padding: const EdgeInsets.all(16), children: [
          Text('From Gemstok Team (GSM-000001) into people\'s chats, with a push. Replies: open the app signed in '
              'as gemstok.akj@gmail.com.', style: jost(13, color: HqColors.muted)),
          const SizedBox(height: 12),
          if (_keySet == false) const MiniNote('Add the broadcast key first: Settings (top right) → Keys.'),
          if (widget.data.isNotSet(Q.appUsers)) const MiniNote('Connect the Gemstok database: Settings → Databases.'),
          if (widget.data.error(Q.appUsers) != null)
            MiniNote('Couldn\'t load who uses which app: ${widget.data.error(Q.appUsers)}', color: HqColors.bad),
          if (_error != null) MiniNote(_error!, color: HqColors.bad),
          if (_done != null) MiniNote(_done!, color: HqColors.good),
          Wrap(spacing: 8, runSpacing: 8, children: [
            ChoiceChip(label: const Text('All apps'), selected: _app == 'all', onSelected: (_) => setState(() => _app = 'all')),
            for (final a in MessageApp.all)
              if (a.chat)
                ChoiceChip(label: Text(a.label), selected: _app == a.id, onSelected: (_) => setState(() => _app = a.id)),
          ]),
          const SizedBox(height: 8),
          Text(loaded ? 'To: everyone who uses $_appLabel — ${_ids.length} people' : 'Loading who uses which app…',
              style: jost(13, weight: 600)),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            minLines: 4,
            maxLines: 12,
            maxLength: TeamMessages.maxLength,
            decoration: const InputDecoration(hintText: 'Your message', border: OutlineInputBorder()),
          ),
          if (_preview != null)
            MiniNote(fresh ? 'Preview: $_preview' : 'Preview is for an older version — preview again.',
                color: fresh ? HqColors.accent : HqColors.warn),
          Row(children: [
            OutlinedButton(onPressed: canGo ? _dryRun : null, child: const Text('Preview (sends nothing)')),
            const SizedBox(width: 10),
            FilledButton(onPressed: canGo && fresh ? _send : null, child: const Text('Send')),
            if (_busy) const Padding(padding: EdgeInsets.only(left: 12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
          ]),
          const SizedBox(height: 24),
          if (_sent.isNotEmpty) Text('Sent from this phone', style: jost(15, weight: 600)),
          for (final e in _sent.take(20))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${e['text']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: jost(14)),
              subtitle: Text('${fmtDateTime(DateTime.tryParse('${e['at']}'))} · ${e['to']} · ${e['result']}',
                  style: jost(12, color: HqColors.muted)),
            ),
        ]);
      },
    );
  }
}
