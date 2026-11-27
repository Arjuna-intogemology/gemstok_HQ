import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../leads/lead_names_code.dart';

/// HQ Mini's own small files, in the app's private folder on the phone (other apps can't read it,
/// and android:allowBackup="false" keeps it out of Google backups). No keys here — those are in the
/// phone's secure storage (KeyStore).
///   lead_names.json  — campaign names scanned from Mac HQ
///   alerts.json      — alerts on/off, last check, what was counted since when
///   messages_sent.json, blog_drafts/, actions.log
class MiniStore {
  static String? _base;

  static Future<String> base() async => _base ??= (await getApplicationSupportDirectory()).path;

  static Future<Map<String, dynamic>> read(String name) async {
    try {
      final f = File('${await base()}/$name');
      if (!await f.exists()) return {};
      return Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map);
    } catch (_) {
      return {};
    }
  }

  static Future<void> write(String name, Map<String, dynamic> data) async {
    final f = File('${await base()}/$name');
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.saving');
    await tmp.writeAsString(jsonEncode(data));
    await tmp.rename(f.path);
  }

  static Future<Map<String, LeadName>> leadNames() async {
    final j = await read('lead_names.json');
    final m = Map<String, dynamic>.from(j['names'] as Map? ?? const {});
    return {for (final e in m.entries) e.key: LeadName.fromJson(Map<String, dynamic>.from(e.value as Map))};
  }

  static Future<void> saveLeadNames(Map<String, LeadName> names) => write('lead_names.json', {
        'at': DateTime.now().toIso8601String(),
        'names': {for (final e in names.entries) e.key: e.value.toJson()},
      });
}
