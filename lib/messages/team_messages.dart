import 'dart:convert';
import 'dart:io';

import '../settings/key_store.dart';

/// Messages from the Gemstok team account (GSM-000001) — through the existing Chat function
/// `broadcast-team-message` (gemstok-backend/docs/runbooks/broadcast.md). The function itself puts
/// GSM-000001 as the sender, writes each person's chat with Gemstok Team and sends a push.
/// HQ only calls this ONE address, with the broadcast key from Settings (Keychain).
///   body: {"text": "...", "dry_run": true?, "member_ids": ["<uuid>", …]?}   (no member_ids = everyone)
///   answer: recipients · sent · pushes_delivered_to_fcm · failed  (dry run: who would get it, sends nothing)
class TeamMessages {
  static final _url = Uri.https('hnutebcsskpvechxbmxo.supabase.co', '/functions/v1/broadcast-team-message');
  static const maxLength = 2000; // the function's limit

  static Future<bool> keySet() async => (await KeyStore.serviceFields('broadcast'))['key']?.isNotEmpty == true;

  /// [memberIds] null = everyone. [dryRun] = sends nothing, answers who would get it.
  static Future<Map<String, dynamic>> send(String text, {List<String>? memberIds, required bool dryRun}) async {
    final key = (await KeyStore.serviceFields('broadcast'))['key'] ?? '';
    if (key.isEmpty) throw const MessageError('No broadcast key — Settings → Other services → Team messages.');
    if (text.trim().isEmpty) throw const MessageError('Write the message first.');
    if (text.length > maxLength) throw MessageError('Too long: ${text.length} of $maxLength characters.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(_url);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.add(utf8.encode(jsonEncode({
        'text': text.trim(),
        if (dryRun) 'dry_run': true,
        if (memberIds != null) 'member_ids': memberIds,
      })));
      final res = await req.close().timeout(const Duration(seconds: 120));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 401 || res.statusCode == 403) {
        throw const MessageError('The broadcast key was refused — check it in Settings → Other services.');
      }
      if (res.statusCode < 200 || res.statusCode > 299) {
        throw MessageError('Answered ${res.statusCode}: ${body.length > 240 ? '${body.substring(0, 240)}…' : body}');
      }
      final j = jsonDecode(body);
      return j is Map ? Map<String, dynamic>.from(j) : {'answer': j};
    } finally {
      client.close(force: true);
    }
  }

  /// "18 people · 18 sent · 11 pushes · 0 failed" from whatever the function answered.
  static String summary(Map<String, dynamic> r) {
    String n(Object? v) => v is List ? '${v.length}' : '${v ?? '–'}';
    final parts = <String>[
      if (r.containsKey('recipients')) '${n(r['recipients'])} people',
      if (r.containsKey('sent')) '${n(r['sent'])} sent',
      if (r.containsKey('pushes_delivered_to_fcm')) '${n(r['pushes_delivered_to_fcm'])} pushes',
      if (r.containsKey('failed')) '${n(r['failed'])} failed',
    ];
    return parts.isEmpty ? jsonEncode(r) : parts.join(' · ');
  }
}

/// The apps people can get a Gemstok Team message in. Add a new app here when it gets the Gemstok chat.
/// `chat: false` = the app has no chat screen yet (shown greyed out).
class MessageApp {
  const MessageApp(this.id, this.label, {this.chat = true});
  final String id; // login_history.app
  final String label;
  final bool chat;

  static const all = [
    MessageApp('manikvault', 'ManiKVault'),
    MessageApp('gem_broker', 'Gem Broker'),
    MessageApp('quvlet', 'Quvlet', chat: false),
    MessageApp('gemmit', 'Gemmit', chat: false),
  ];
}

class MessageError implements Exception {
  const MessageError(this.message);
  final String message;
  @override
  String toString() => message;
}
