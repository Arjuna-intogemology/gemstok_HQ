import 'dart:convert';
import 'dart:io';

import '../settings/key_store.dart';

/// One blog = one table in the IntoGemology (websites) database. Same list as internal.gemstok.com/blog.html.
class BlogSite {
  const BlogSite(this.id, this.label, this.table, this.key, this.folder, this.site, this.postUrl, {this.dailyGem = false});
  final String id;
  final String label;
  final String table;
  final String key; // column that identifies a post for update / delete
  final String folder; // image folder inside the blog-images bucket
  final String site; // the blog page
  final String Function(String slug) postUrl;
  final bool dailyGem; // intoGEMOLOGY posts have a "daily gem" field

  /// The site's tabs. A fixed list = the site only has these tabs (intoGEMOLOGY: lower case, exactly these).
  /// Empty = the site makes a tab from every category used (gemstok.com, Quvlet, Gemmit) or has no tabs (ManiKVault).
  List<String> get fixedCategories => id == 'intogemology' ? const ['market', 'education', 'sourcing', 'trade'] : const [];
  bool get hasTabs => id != 'manikvault';

  static final all = [
    BlogSite('intogemology', 'intoGEMOLOGY', 'blogs', 'title', 'intogemology/', 'https://www.intogemology.com/dailygems.html',
        (s) => 'https://www.intogemology.com/dailygem-post.html?post=${Uri.encodeComponent(s)}',
        dailyGem: true),
    BlogSite('gemstok', 'gemstok.com', 'blogs_gemstok', 'id', 'gemstok/', 'https://gemstok.com/blog.html',
        (s) => 'https://gemstok.com/blog-post.html?slug=${Uri.encodeComponent(s)}'),
    BlogSite('manikvault', 'ManiKVault', 'blogs_manikvault', 'id', '', 'https://manikvault.com/blog.html',
        (s) => 'https://manikvault.com/post.html?slug=${Uri.encodeComponent(s)}'),
    BlogSite('quvlet', 'Quvlet', 'blogs_quvlet', 'id', 'quvlet/', 'https://quvlet.com/blog.html',
        (s) => 'https://quvlet.com/post.html?slug=${Uri.encodeComponent(s)}'),
    BlogSite('gemmit', 'Gemmit', 'blogs_gemmit', 'id', 'gemmit/', 'https://gemmit.app/blog.html',
        (s) => 'https://gemmit.app/post.html?slug=${Uri.encodeComponent(s)}'),
  ];
}

/// Writes blog posts the same way the site admin pages do: signs in as the blog admin (Supabase Auth,
/// e-mail + password from Settings → Other services → Blog admin), then reads / writes the blog tables
/// with THAT login. The database decides what's allowed (site_admins + is_site_admin()) — never service_role.
/// Only this one host, only the 5 blog tables + the blog-images bucket. The sign-in lasts in memory only and
/// is forgotten when HQ locks.
class BlogApi {
  static const host = 'gtlvlumpgbztpjtfnkdn.supabase.co';
  // public "anon" key — the same one the websites ship in their pages (not a secret)
  static const _anon =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imd0bHZsdW1wZ2J6dHBqdGZua2RuIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzM0NTMwMDcsImV4cCI6MjA4OTAyOTAwN30.WLxCSdNrd5KWrvUPKvvDEy2SXirkjhB4B0pGzbQS7AA';
  static const bucket = 'blog-images';
  static final _tables = {for (final b in BlogSite.all) b.table, 'blog_categories'};

  static String? _token;
  static DateTime? _until;
  static String? signedInAs;

  static void forget() {
    _token = null;
    _until = null;
    signedInAs = null;
  }

  static Future<String> _auth() async {
    if (_token != null && _until != null && DateTime.now().isBefore(_until!)) return _token!;
    final k = await KeyStore.serviceFields('blogadmin');
    final email = k['email'] ?? '', password = k['password'] ?? '';
    if (email.isEmpty || password.isEmpty) {
      throw const BlogError('Add the blog admin e-mail + password in Settings → Other services → Blog admin.');
    }
    final (code, body) = await _send('POST', Uri.https(host, '/auth/v1/token', {'grant_type': 'password'}),
        json: {'email': email, 'password': password}, withUser: false);
    if (code != 200) {
      throw BlogError(code == 400 ? 'Blog admin: wrong e-mail or password.' : 'Blog sign-in answered $code.');
    }
    final j = jsonDecode(body) as Map<String, dynamic>;
    _token = j['access_token'] as String;
    _until = DateTime.now().add(Duration(seconds: ((j['expires_in'] as num?)?.toInt() ?? 3600) - 120));
    signedInAs = email;
    return _token!;
  }

  /// Settings → Check: signs in, nothing else.
  static Future<String> check() async {
    forget();
    await _auth();
    return 'signed in as $signedInAs';
  }

  /// One retry when the connection itself fails (slow network / server busy) — the request never
  /// reached the server, so trying again can't double anything.
  static Future<(int, String)> _send(String method, Uri uri,
      {Object? json, List<int>? bytes, String? contentType, Map<String, String>? extra, bool withUser = true}) async {
    try {
      return await _send1(method, uri,
          json: json, bytes: bytes, contentType: contentType, extra: extra, withUser: withUser);
    } on SocketException {
      await Future<void>.delayed(const Duration(seconds: 2));
      try {
        return await _send1(method, uri,
            json: json, bytes: bytes, contentType: contentType, extra: extra, withUser: withUser);
      } on SocketException {
        throw const BlogError('Couldn\'t reach the IntoGemology server (no answer, tried twice). '
            'Check the internet and try again — nothing was changed.');
      }
    }
  }

  static Future<(int, String)> _send1(String method, Uri uri,
      {Object? json, List<int>? bytes, String? contentType, Map<String, String>? extra, bool withUser = true}) async {
    if (uri.host != host) throw const BlogError('HQ only writes blogs to the IntoGemology database.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
    try {
      final req = await client.openUrl(method, uri);
      req.headers.set('apikey', _anon);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${withUser ? await _auth() : _anon}');
      extra?.forEach(req.headers.set);
      if (json != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(json)));
      } else if (bytes != null) {
        req.headers.set(HttpHeaders.contentTypeHeader, contentType ?? 'application/octet-stream');
        req.add(bytes);
      }
      final res = await req.close().timeout(const Duration(seconds: 60));
      return (res.statusCode, await res.transform(utf8.decoder).join());
    } finally {
      client.close(force: true);
    }
  }

  static Uri _rest(String table, [Map<String, String>? q]) {
    if (!_tables.contains(table)) throw const BlogError('Not a blog table.');
    return Uri.https(host, '/rest/v1/$table', q);
  }

  static String _friendly(int code, String body) {
    if (body.contains('EntityTooLarge') || body.contains('"413"') || code == 413) {
      return 'Still too big for the blog-images storage limit, even after HQ made a smaller copy. '
          'Use a smaller picture, or raise the limit: Supabase → IntoGemology → Storage → blog-images → Edit bucket.';
    }
    if (RegExp('row-level security|permission denied|violates', caseSensitive: false).hasMatch(body) || code == 403) {
      return 'Not allowed — this login is not a blog admin in the database.';
    }
    if (body.contains('duplicate key')) return 'A post with that title or slug already exists.';
    return 'Answered $code: ${body.length > 200 ? body.substring(0, 200) : body}';
  }

  static List<Map<String, dynamic>> _rows(int code, String body, {bool mustChange = false}) {
    if (code < 200 || code > 299) throw BlogError(_friendly(code, body));
    final rows = [for (final r in jsonDecode(body) as List) Map<String, dynamic>.from(r as Map)];
    if (mustChange && rows.isEmpty) throw BlogError(_friendly(403, 'row-level security'));
    return rows;
  }

  /// All posts of a blog, drafts first, then newest published.
  // ---- tabs (blog_categories, Websites sql/2026-11-27_blog_categories) ----

  /// This blog's tabs, in order (hidden ones too — admins see all). null = the table isn't there yet.
  static Future<List<BlogTab>?> tabs(BlogSite b) async {
    final (code, body) = await _send('GET',
        _rest('blog_categories', {'select': '*', 'blog': 'eq.${b.id}', 'order': 'sort.asc,label.asc'}));
    if (code == 404 || body.contains('PGRST205') || body.contains('does not exist')) return null;
    return [for (final r in _rows(code, body)) BlogTab.fromJson(r)];
  }

  static Future<void> addTab(BlogSite b, BlogTab t) async {
    final (code, body) = await _send('POST', _rest('blog_categories'),
        json: {'blog': b.id, 'code': t.code, 'label': t.label, 'sort': t.sort, 'visible': t.visible},
        extra: {'Prefer': 'return=representation'});
    _rows(code, body, mustChange: true);
  }

  static Future<void> changeTab(BlogTab t) async {
    final (code, body) = await _send('PATCH', _rest('blog_categories', {'id': 'eq.${t.id}'}),
        json: {'label': t.label, 'sort': t.sort, 'visible': t.visible}, extra: {'Prefer': 'return=representation'});
    _rows(code, body, mustChange: true);
  }

  static Future<void> removeTab(BlogTab t) async {
    final (code, body) = await _send('DELETE', _rest('blog_categories', {'id': 'eq.${t.id}'}),
        extra: {'Prefer': 'return=representation'});
    _rows(code, body, mustChange: true);
  }

  /// "Market Watch!" → market-watch (what posts store; a–z 0–9 -)
  static String tabCode(String label) {
    final c = slugify(label).replaceAll(RegExp(r'^-+|-+$'), '');
    return c.length > 40 ? c.substring(0, 40) : c;
  }

  static Future<List<Map<String, dynamic>>> posts(BlogSite b) async {
    final (code, body) =
        await _send('GET', _rest(b.table, {'select': '*', 'order': 'published_at.desc.nullsfirst'}));
    return _rows(code, body);
  }

  static Future<Map<String, dynamic>> insert(BlogSite b, Map<String, dynamic> rec) async {
    final (code, body) =
        await _send('POST', _rest(b.table), json: rec, extra: {'Prefer': 'return=representation'});
    return _rows(code, body, mustChange: true).first;
  }

  static Future<Map<String, dynamic>> update(BlogSite b, Object keyValue, Map<String, dynamic> rec) async {
    final (code, body) = await _send('PATCH', _rest(b.table, {b.key: 'eq.$keyValue'}),
        json: rec, extra: {'Prefer': 'return=representation'});
    return _rows(code, body, mustChange: true).first;
  }

  static Future<void> delete(BlogSite b, Object keyValue) async {
    final (code, body) = await _send('DELETE', _rest(b.table, {b.key: 'eq.$keyValue'}),
        extra: {'Prefer': 'return=representation'});
    _rows(code, body, mustChange: true);
  }

  /// Uploads a picture to blog-images/<folder><time>-<name> and returns its public link.
  static Future<String> uploadImage(BlogSite b, File f) async {
    final name = f.uri.pathSegments.last.toLowerCase().replaceAll(RegExp(r'[^a-z0-9.]+'), '-');
    final path = '${b.folder}${DateTime.now().millisecondsSinceEpoch}-$name';
    final ext = name.split('.').last;
    final type = switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'heic' => 'image/heic',
      _ => 'image/jpeg',
    };
    final (code, body) = await _send('POST', Uri.https(host, '/storage/v1/object/$bucket/$path'),
        bytes: await f.readAsBytes(), contentType: type, extra: {'x-upsert': 'false'});
    if (code != 200) throw BlogError('Upload failed: ${_friendly(code, body)}');
    return 'https://$host/storage/v1/object/public/$bucket/$path';
  }

  /// Every picture already in blog-images (all 5 blogs' folders), newest first — for the Picture library
  /// and the duplicate check. Read-only.
  static Future<List<StoredPicture>> pictures() async {
    final out = <StoredPicture>[];
    final folders = {for (final b in BlogSite.all) b.folder};
    for (final f in folders) {
      final (code, body) = await _send('POST', Uri.https(host, '/storage/v1/object/list/$bucket'), json: {
        'prefix': f.replaceAll('/', ''),
        'limit': 1000,
        'offset': 0,
        'sortBy': {'column': 'created_at', 'order': 'desc'},
      });
      if (code != 200) throw BlogError('Picture list: ${_friendly(code, body)}');
      for (final r in jsonDecode(body) as List) {
        final m = Map<String, dynamic>.from(r as Map);
        if (m['id'] == null) continue; // a folder, not a file
        final meta = Map<String, dynamic>.from((m['metadata'] as Map?) ?? const {});
        final path = '$f${m['name']}';
        out.add(StoredPicture(
          path: path,
          url: 'https://$host/storage/v1/object/public/$bucket/$path',
          blogFolder: f,
          size: (meta['size'] as num?)?.toInt() ?? 0,
          etag: '${meta['eTag'] ?? ''}'.replaceAll('"', '').toLowerCase(),
          createdAt: DateTime.tryParse('${m['created_at']}'),
        ));
      }
    }
    out.sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
    return out;
  }

  /// Deletes one picture from blog-images (needs Websites sql/2026-11-27_blog_images_delete).
  /// Storage answers "OK" with an empty list when the rules say no — that's reported as not allowed.
  static Future<void> deletePicture(String path) async {
    final (code, body) = await _send('DELETE', Uri.https(host, '/storage/v1/object/$bucket'), json: {
      'prefixes': [path]
    });
    if (code != 200) throw BlogError('Delete failed: ${_friendly(code, body)}');
    final gone = jsonDecode(body);
    if (gone is! List || gone.isEmpty) {
      throw const BlogError('Not deleted — this login may not delete pictures yet '
          '(run Websites sql/2026-11-27_blog_images_delete).');
    }
  }

  /// Which posts (any of the 5 blogs, drafts too) use this picture — as featured image or inside the text.
  static Future<List<String>> postsUsing(String url) async {
    final out = <String>[];
    for (final b in BlogSite.all) {
      for (final p in await posts(b)) {
        if ('${p['featured_image'] ?? ''}' == url || '${p['content'] ?? ''}'.contains(url)) {
          out.add('${b.label}: "${p['title']}"');
        }
      }
    }
    return out;
  }

  /// Same rule as the site admin pages: lower case, keep a–z 0–9 spaces and dashes, spaces → dashes.
  static String slugify(String s) => s
      .toLowerCase()
      .trim()
      .replaceAll(RegExp(r'[^a-z0-9\s-]'), '')
      .replaceAll(RegExp(r'\s+'), '-')
      .replaceAll(RegExp(r'-+'), '-');
}

class BlogError implements Exception {
  const BlogError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One file in blog-images.
class StoredPicture {
  const StoredPicture(
      {required this.path, required this.url, required this.blogFolder, required this.size, required this.etag, this.createdAt});
  final String path; // e.g. intogemology/1795197693067-screenshot.jpg
  final String url; // public link
  final String blogFolder; // '' = ManiKVault (root), 'gemstok/', …
  final int size;
  final String etag; // the file's fingerprint (MD5 for normal uploads)
  final DateTime? createdAt;
}

/// One tab of a blog (a row of blog_categories).
class BlogTab {
  BlogTab({this.id = '', required this.code, required this.label, this.sort = 100, this.visible = true});
  final String id; // '' = new, not saved yet
  final String code; // what posts store in "category" — never changes
  String label;
  int sort;
  bool visible;

  static BlogTab fromJson(Map<String, dynamic> j) => BlogTab(
        id: '${j['id']}',
        code: '${j['code']}',
        label: '${j['label']}',
        sort: (j['sort'] as num?)?.toInt() ?? 100,
        visible: j['visible'] != false,
      );
}
