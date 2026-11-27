import 'dart:convert';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

import 'web.dart';

/// Google Play (read-only): daily installs from Play's report files, and the last week's reviews.
/// Keys:
///   · a Google Cloud service account's JSON key (project gemstok-490000 → IAM → Service accounts →
///     new "gemstok-hq-reader" → Keys → Add key → JSON), invited in Play Console → Users and permissions
///     with only "View app information and download bulk reports"
///   · the reports bucket: Play Console → Download reports → Statistics → "Copy Cloud Storage URI"
///     (gs://pubsite_prod_rev_…)
///   · package names (default: ManiKVault + Gem Broker)
class GooglePlay {
  static Future<String> accessToken(Map<String, String> k) async {
    final sa = jsonDecode(k['service_account_json']!) as Map<String, dynamic>;
    final tokenUri = (sa['token_uri'] as String?) ?? 'https://oauth2.googleapis.com/token';
    final assertion = JWT(
      {
        'scope': 'https://www.googleapis.com/auth/devstorage.read_only '
            'https://www.googleapis.com/auth/androidpublisher',
        'aud': tokenUri,
      },
      issuer: sa['client_email'] as String,
    ).sign(RSAPrivateKey(sa['private_key'] as String), algorithm: JWTAlgorithm.RS256,
        expiresIn: const Duration(minutes: 50));
    final j = await Web.postForm('Google sign-in', Uri.parse(tokenUri), {
      'grant_type': 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      'assertion': assertion,
    }) as Map;
    return j['access_token'] as String;
  }

  static String bucketOf(String uriOrName) =>
      uriOrName.trim().replaceFirst('gs://', '').split('/').first;

  /// File names in the reports bucket under [prefix] (read-only) — shown when no install report was found,
  /// so you can see what Play actually put there.
  static Future<List<String>> listFiles(String token, String bucket, String prefix) async {
    final j = await Web.getJson(
        'Google Play reports (list)',
        Uri.https('storage.googleapis.com', '/storage/v1/b/$bucket/o', {'prefix': prefix, 'maxResults': '200'}),
        headers: {'Authorization': 'Bearer $token'}) as Map;
    return [for (final i in (j['items'] as List? ?? const [])) '${(i as Map)['name']}'];
  }

  /// Play's install report rows for one app and one month (YYYYMM). Empty if the file isn't there yet.
  static Future<List<Map<String, String>>> installs(String token, String bucket, String pkg, String yyyymm) async {
    final object = 'stats/installs/installs_${pkg}_${yyyymm}_overview.csv';
    List<int> bytes;
    try {
      bytes = await Web.getBytes(
          'Google Play reports',
          // pathSegments: the "/" inside the file name becomes %2F exactly once. (Uri.https with an already
          // encoded name turned %2F into %252F → Google answered 404 for every file → all zeros.)
          Uri(
              scheme: 'https',
              host: 'storage.googleapis.com',
              pathSegments: ['storage', 'v1', 'b', bucket, 'o', object],
              queryParameters: {'alt': 'media'}),
          headers: {'Authorization': 'Bearer $token'});
    } on WebError catch (e) {
      if (e.message.contains('404')) return [];
      rethrow;
    }
    final text = _decode(bytes);
    final lines = const LineSplitter().convert(text).where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return [];
    final head = _cells(lines.first);
    return [
      for (final l in lines.skip(1))
        {for (var i = 0; i < head.length; i++) head[i]: _cells(l).elementAtOrNull(i) ?? ''},
    ];
  }

  /// One CSV line → cells. Handles "quoted, values", doubled "" quotes and a leading byte-order mark,
  /// which Play's newer report files use (a BOM on "Date" made every row look date-less → all zeros).
  static List<String> _cells(String line) {
    final l = line.replaceFirst('\uFEFF', '');
    final out = <String>[];
    final cur = StringBuffer();
    var quoted = false;
    for (var i = 0; i < l.length; i++) {
      final c = l[i];
      if (c == '"') {
        if (quoted && i + 1 < l.length && l[i + 1] == '"') {
          cur.write('"');
          i++;
        } else {
          quoted = !quoted;
        }
      } else if (c == ',' && !quoted) {
        out.add(cur.toString().trim());
        cur.clear();
      } else {
        cur.write(c);
      }
    }
    out.add(cur.toString().trim());
    return out;
  }

  /// Play's CSV files are UTF-16 (little-endian, with a BOM).
  static String _decode(List<int> b) {
    if (b.length >= 2 && b[0] == 0xFF && b[1] == 0xFE) {
      final units = <int>[for (var i = 2; i + 1 < b.length; i += 2) b[i] | (b[i + 1] << 8)];
      return String.fromCharCodes(units);
    }
    if (b.length >= 2 && b[0] == 0xFE && b[1] == 0xFF) {
      final units = <int>[for (var i = 2; i + 1 < b.length; i += 2) (b[i] << 8) | b[i + 1]];
      return String.fromCharCodes(units);
    }
    return utf8.decode(b, allowMalformed: true); // a UTF-8 BOM is removed in _cells
  }

  /// Reviews with text from the last 7 days (that's all the Play API gives).
  static Future<List<Map<String, dynamic>>> reviews(String token, String pkg) async {
    final j = await Web.getJson(
        'Google Play reviews',
        Uri.https('androidpublisher.googleapis.com', '/androidpublisher/v3/applications/$pkg/reviews',
            {'maxResults': '20'}),
        headers: {'Authorization': 'Bearer $token'}) as Map;
    return [
      for (final r in (j['reviews'] as List? ?? const []))
        {
          'rating': r['comments']?[0]?['userComment']?['starRating'],
          'text': '${r['comments']?[0]?['userComment']?['text'] ?? ''}'.trim(),
          'seconds': int.tryParse('${r['comments']?[0]?['userComment']?['lastModified']?['seconds'] ?? ''}'),
        },
    ];
  }
}
