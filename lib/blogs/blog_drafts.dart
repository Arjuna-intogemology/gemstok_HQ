import 'dart:convert';
import 'dart:io';

/// Writing is saved on this Mac every few seconds while you type, so a lock (5 min idle, sleep),
/// a crash or a closed window never loses a post. One file per post you're writing:
///   ~/Library/Application Support/Gemstok HQ/blog_drafts/<blog>__<post key or "new">.json
/// When the post is saved to the site, its file is moved to blog_drafts/done/ (kept, never deleted).
class BlogDrafts {
  /// HQ Mini (phone) sets this to its own app folder at start. null = the Mac folder above.
  static String? baseOverride;
  static Directory get _dir => Directory(baseOverride != null
      ? '$baseOverride/blog_drafts'
      : '${Platform.environment['HOME']}/Library/Application Support/Gemstok HQ/blog_drafts');

  static String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
  static File _file(String blog, String key) => File('${_dir.path}/${_safe(blog)}__${_safe(key.isEmpty ? 'new' : key)}.json');

  static Future<void> save(String blog, String key, Map<String, dynamic> fields) async {
    final f = _file(blog, key);
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.saving');
    await tmp.writeAsString(jsonEncode({...fields, 'blog': blog, 'key': key, 'saved_at': DateTime.now().toIso8601String()}));
    await tmp.rename(f.path);
  }

  static Future<Map<String, dynamic>?> load(String blog, String key) async {
    final f = _file(blog, key);
    if (!await f.exists()) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map);
    } catch (_) {
      return null;
    }
  }

  /// Every unsaved draft for one blog (newest first) — shown above the post list.
  static Future<List<Map<String, dynamic>>> forBlog(String blog) async {
    if (!await _dir.exists()) return [];
    final out = <Map<String, dynamic>>[];
    await for (final e in _dir.list()) {
      if (e is! File || !e.path.endsWith('.json') || !e.uri.pathSegments.last.startsWith('${_safe(blog)}__')) continue;
      try {
        out.add(Map<String, dynamic>.from(jsonDecode(await e.readAsString()) as Map));
      } catch (_) {}
    }
    out.sort((a, b) => '${b['saved_at']}'.compareTo('${a['saved_at']}'));
    return out;
  }

  /// Saved to the site (or thrown away on purpose) → move out of the way, keep a copy.
  static Future<void> finish(String blog, String key, {String why = 'saved'}) async {
    final f = _file(blog, key);
    if (!await f.exists()) return;
    final done = Directory('${_dir.path}/done');
    await done.create(recursive: true);
    final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[^0-9T]'), '');
    await f.rename('${done.path}/${f.uri.pathSegments.last.replaceAll('.json', '')}__${why}_$stamp.json');
  }
}
