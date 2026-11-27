import 'dart:convert';
import 'dart:io';

import 'campaign_store.dart';

/// Moves your campaign NAMES from Mac HQ to HQ Mini (the phone) by one QR code — no server, no cloud.
/// The QR holds: tag · name · where · place/person, gzip-packed. Starts with "HQL1:" so the phone
/// only accepts HQ lead codes. (Names stay off the database on purpose — see campaign_store.dart.)
class LeadNamesCode {
  static const prefix = 'HQL1:';
  static const maxChars = 2000; // what one QR still scans well from a laptop screen

  static String encode(List<Campaign> list) {
    final rows = [
      for (final c in list)
        if (!c.removed) [c.tag, c.name, c.where, c.kind]
    ];
    return prefix + base64Url.encode(gzip.encode(utf8.encode(jsonEncode(rows))));
  }

  /// tag → (name, where, kind). Throws FormatException if it isn't an HQ lead code.
  static Map<String, LeadName> decode(String code) {
    if (!code.startsWith(prefix)) throw const FormatException('That isn\'t an HQ lead-names QR.');
    final rows = jsonDecode(utf8.decode(gzip.decode(base64Url.decode(code.substring(prefix.length))))) as List;
    return {
      for (final List r in rows.cast<List>()) '${r[0]}': LeadName('${r[1]}', '${r[2]}', '${r[3]}'),
    };
  }
}

class LeadName {
  const LeadName(this.name, this.where, this.kind);
  final String name, where, kind;
  bool get isPerson => kind == 'person';
  Map<String, String> toJson() => {'name': name, 'where': where, 'kind': kind};
  static LeadName fromJson(Map<String, dynamic> j) => LeadName('${j['name']}', '${j['where'] ?? ''}', '${j['kind'] ?? 'place'}');
}
