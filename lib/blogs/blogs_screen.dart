import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';

import '../actions/action_log.dart';
import '../app_theme.dart';
import '../widgets/dispose_later.dart';
import '../widgets/format.dart';
import '../widgets/screen_frame.dart';
import 'blog_api.dart';
import 'blog_drafts.dart';
import 'easy_text.dart';
import 'picture_library.dart';
import 'picture_shrink.dart';
import 'tabs_editor.dart';

/// Blogs: write, publish and remove posts on the 5 blogs (intoGEMOLOGY, gemstok.com, ManiKVault, Quvlet,
/// Gemmit) — the same thing internal.gemstok.com/blog.html does, from HQ.
/// Every change: a confirm screen that says exactly what happens → Touch ID → a line in the HQ action log.
class BlogsScreen extends StatefulWidget {
  const BlogsScreen({super.key});

  @override
  State<BlogsScreen> createState() => _BlogsScreenState();
}

class _BlogsScreenState extends State<BlogsScreen> {
  BlogSite _blog = BlogSite.all.first;
  List<Map<String, dynamic>>? _posts;
  String? _error;
  String? _info;
  bool _busy = false;

  // editor
  bool _editing = false;
  Map<String, dynamic>? _post; // null = new post
  final _title = TextEditingController();
  final _slug = TextEditingController();
  final _category = TextEditingController();
  final _dailyGem = TextEditingController();
  final _image = TextEditingController();
  final _content = TextEditingController();
  bool _published = true;
  String? _editorError;

  /// true = easy text (no HTML tags, HQ makes the HTML on save) · false = raw HTML (old posts it can't convert)
  bool _easy = true;
  String? _htmlOnly; // why this post stays in HTML mode
  final _contentFocus = FocusNode();

  // autosave on this Mac (BlogDrafts) — nothing is lost when HQ locks
  Timer? _autosave;
  DateTime? _autosavedAt;
  Map<String, dynamic>? _restore; // a newer unsaved copy found when opening a post
  List<Map<String, dynamic>> _drafts = []; // unsaved writing for this blog (list page)
  String? _picLine; // "3.4 MB · 2000×1333 → 310 KB · 1600×1067"

  List<BlogTab>? _tabs; // this blog's tabs from the database (null = table not there yet → old behaviour)

  List<TextEditingController> get _fields => [_title, _slug, _category, _dailyGem, _image, _content];

  @override
  void initState() {
    super.initState();
    for (final c in _fields) {
      c.addListener(_changed);
    }
    _load();
  }

  @override
  void dispose() {
    // a last save on the way out (HQ locking throws this screen away)
    if (_editing) {
      _autosave?.cancel();
      BlogDrafts.save(_blog.id, _key, _snapshot());
    }
    for (final c in _fields) {
      c.dispose();
    }
    _contentFocus.dispose();
    super.dispose();
  }

  String get _key => _post == null ? '' : '${_post![_blog.key]}';

  Map<String, dynamic> _snapshot() => {
        'title': _title.text,
        'slug': _slug.text,
        'category': _category.text,
        'daily_gem': _dailyGem.text,
        'image': _image.text,
        'content': _content.text,
        'easy': _easy,
        'published': _published,
      };

  /// Any typing → save to this Mac 2 seconds after the last key.
  void _changed() {
    if (!_editing) return;
    _autosave?.cancel();
    _autosave = Timer(const Duration(seconds: 2), () async {
      if (!_editing) return;
      final empty = _title.text.trim().isEmpty && _content.text.trim().isEmpty;
      if (empty) return;
      try {
        await BlogDrafts.save(_blog.id, _key, _snapshot());
        if (mounted) setState(() => _autosavedAt = DateTime.now());
      } catch (_) {}
    });
  }

  void _apply(Map<String, dynamic> d) {
    _title.text = '${d['title'] ?? ''}';
    _slug.text = '${d['slug'] ?? ''}';
    _category.text = '${d['category'] ?? ''}';
    _dailyGem.text = '${d['daily_gem'] ?? ''}';
    _image.text = '${d['image'] ?? ''}';
    _easy = d['easy'] != false;
    _content.text = '${d['content'] ?? ''}';
    _published = d['published'] == true;
  }

  Future<void> _loadTabs() async {
    try {
      final t = await BlogApi.tabs(_blog);
      if (mounted) setState(() => _tabs = t);
    } catch (_) {
      if (mounted) setState(() => _tabs = null);
    }
  }

  /// How many posts use each category code (case doesn't matter, like on the sites).
  Map<String, int> get _inUse {
    final m = <String, int>{};
    for (final p in _posts ?? const <Map<String, dynamic>>[]) {
      final c = '${p['category'] ?? ''}'.trim().toLowerCase();
      if (c.isNotEmpty) m[c] = (m[c] ?? 0) + 1;
    }
    return m;
  }

  /// Tabs… → edit a copy → one confirm + Touch ID saves every change.
  Future<void> _editTabs() async {
    final before = _tabs;
    if (before == null) {
      setState(() => _error = 'Tabs need the Websites SQL 2026-11-27_blog_categories first.');
      return;
    }
    final after = await TabsEditor.open(context, _blog, before, _inUse);
    if (after == null) return;
    final old = {for (final t in before) t.id: t};
    final added = after.where((t) => t.id.isEmpty).toList();
    final changed = after
        .where((t) => t.id.isNotEmpty)
        .where((t) => old[t.id] != null && (old[t.id]!.label != t.label || old[t.id]!.sort != t.sort || old[t.id]!.visible != t.visible))
        .toList();
    final keptIds = {for (final t in after) t.id};
    final removed = before.where((t) => !keptIds.contains(t.id)).toList();
    if (added.isEmpty && changed.isEmpty && removed.isEmpty) return;
    final done = await _guarded(
      'Save tabs',
      [
        'Tabs on ${_blog.label}, in this order: ${after.map((t) => t.visible ? t.label : '(${t.label} — hidden)').join(' · ')}.',
        if (added.isNotEmpty) 'New: ${added.map((t) => t.label).join(', ')}.',
        if (removed.isNotEmpty) 'Removed: ${removed.map((t) => t.label).join(', ')} (no posts use them).',
        'Shows on the site the next time the blog page opens.',
      ],
      'blog.tabs',
      {'blog': _blog.id, 'added': added.map((t) => t.code).toList(), 'changed': changed.length, 'removed': removed.map((t) => t.code).toList()},
      () async {
        for (final t in removed) {
          await BlogApi.removeTab(t);
        }
        for (final t in changed) {
          await BlogApi.changeTab(t);
        }
        for (final t in added) {
          await BlogApi.addTab(_blog, t);
        }
      },
    );
    if (done && mounted) setState(() => _info = 'Tabs saved.');
    _loadTabs();
  }

  Future<void> _loadDrafts() async {
    try {
      final d = await BlogDrafts.forBlog(_blog.id);
      if (mounted) setState(() => _drafts = d);
    } catch (_) {}
  }

  Future<void> _load() async {
    setState(() {
      _posts = null;
      _error = null;
    });
    try {
      final p = await BlogApi.posts(_blog);
      if (mounted) setState(() => _posts = p);
      _loadDrafts();
      _loadTabs();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _open(BlogSite b) {
    setState(() {
      _tabs = null;
      _blog = b;
      _editing = false;
      _info = null;
    });
    _load();
  }

  // ------------------------------------------------------------------ the guard every change goes through

  /// Confirm screen (what exactly happens) → Touch ID → run → action log. true = done.
  Future<bool> _guarded(String title, List<String> what, String action, Map<String, Object?> details,
      Future<void> Function() run) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: jost(18, weight: 600)),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final w in what)
              Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('• $w', style: jost(14))),
            const SizedBox(height: 6),
            Text('Touch ID comes next. This is written to the HQ action log.', style: jost(12, color: HqColors.muted)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continue')),
        ],
      ),
    );
    if (ok != true) return false;
    var touched = false;
    try {
      touched = await LocalAuthentication().authenticate(localizedReason: title.toLowerCase());
    } catch (_) {}
    if (!touched) {
      if (mounted) setState(() => _error = 'Touch ID not confirmed — nothing changed.');
      return false;
    }
    setState(() => _busy = true);
    try {
      await run();
      await ActionLog.write(action, details, ok: true);
      return true;
    } catch (e) {
      await ActionLog.write(action, details, ok: false, error: '$e');
      if (mounted) setState(() => _error = '$e');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------------ editor

  /// Open the editor. [draft] = open straight from an unsaved copy (the list's "Open").
  Future<void> _edit(Map<String, dynamic>? p, {Map<String, dynamic>? draft}) async {
    _editing = false; // no autosave while filling the fields
    _post = p;
    final html = '${p?['content'] ?? ''}';
    final easy = EasyText.fromHtml(html);
    _title.text = '${p?['title'] ?? ''}';
    _slug.text = '${p?['slug'] ?? ''}';
    _category.text = '${p?['category'] ?? ''}';
    _dailyGem.text = '${p?['daily_gem'] ?? ''}';
    _image.text = '${p?['featured_image'] ?? ''}';
    _easy = easy != null;
    _htmlOnly = easy == null ? 'This post has HTML that easy text can\'t hold safely (styles, tables, videos…), so it opens as HTML.' : null;
    _content.text = easy ?? html;
    _published = p == null ? false : p['published_at'] != null;
    _editorError = null;
    _info = null;
    _picLine = null;
    _autosavedAt = null;
    _restore = null;
    if (draft != null) {
      _apply(draft);
    } else {
      final saved = await BlogDrafts.load(_blog.id, p == null ? '' : '${p[_blog.key]}');
      if (saved != null && '${saved['content']}' != _content.text) _restore = saved;
    }
    if (!mounted) return;
    setState(() => _editing = true);
  }

  /// Leave the editor. The unsaved copy stays on the Mac (listed above the posts) unless you discard it.
  void _close() {
    _autosave?.cancel();
    if (_title.text.trim().isNotEmpty || _content.text.trim().isNotEmpty) {
      BlogDrafts.save(_blog.id, _key, _snapshot());
    }
    setState(() => _editing = false);
    _loadDrafts();
  }

  Future<void> _discardDraft(Map<String, dynamic> d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Throw away this unsaved writing?', style: jost(18, weight: 600)),
        content: Text('"${d['title']}" — saved on this Mac ${fmtDateTime(DateTime.tryParse('${d['saved_at']}'))}.\n'
            'A copy is kept in blog_drafts/done in case you change your mind.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Throw away')),
        ],
      ),
    );
    if (ok != true) return;
    await BlogDrafts.finish(_blog.id, '${d['key'] ?? ''}', why: 'discarded');
    _loadDrafts();
  }

  // ------------------------------------------------------------------ easy-text toolbar

  /// Puts [before]…[after] around the selected words (or a sample word when nothing is selected).
  void _wrap(String before, String after, String sample) {
    final t = _content.text;
    var sel = _content.selection;
    if (!sel.isValid) sel = TextSelection.collapsed(offset: t.length);
    final picked = sel.textInside(t);
    final inner = picked.isEmpty ? sample : picked;
    final next = sel.textBefore(t) + before + inner + after + sel.textAfter(t);
    _content.value = TextEditingValue(
      text: next,
      selection: TextSelection(baseOffset: sel.start + before.length, extentOffset: sel.start + before.length + inner.length),
    );
    _contentFocus.requestFocus();
  }

  /// Puts [prefix] at the start of every selected line (headings, lists, quotes).
  void _lines(String prefix, {bool numbered = false}) {
    final t = _content.text;
    var sel = _content.selection;
    if (!sel.isValid) sel = TextSelection.collapsed(offset: t.length);
    final start = t.lastIndexOf('\n', sel.start == 0 ? 0 : sel.start - 1) + 1;
    var end = t.indexOf('\n', sel.end);
    if (end < 0) end = t.length;
    var n = 0;
    final block = t
        .substring(start, end)
        .split('\n')
        .map((l) => (numbered ? '${++n}. ' : prefix) + l.replaceFirst(RegExp(r'^(#{1,3} |[-*] |\d+[.)] |> )'), ''))
        .join('\n');
    _content.value = TextEditingValue(
      text: t.substring(0, start) + block + t.substring(end),
      selection: TextSelection.collapsed(offset: start + block.length),
    );
    _contentFocus.requestFocus();
  }

  Future<void> _link() async {
    final c = TextEditingController(text: 'https://');
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Link', style: jost(18, weight: 600)),
        content: SizedBox(
            width: 420,
            child: TextField(controller: c, autofocus: true, onSubmitted: (v) => Navigator.pop(ctx, v.trim()))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add link')),
        ],
      ),
    );
    disposeLater([c]);
    if (url == null || url.isEmpty || url == 'https://') return;
    _wrap('[', ']($url)', 'words to click');
  }

  /// A picture inside the text, where the cursor is.
  Future<void> _inlinePicture() async {
    final at = _content.selection.isValid ? _content.selection.start : _content.text.length;
    final url = await _upload('a picture inside the text');
    if (url == null || !mounted) return;
    final t = _content.text;
    final pos = at.clamp(0, t.length);
    final add = '\n\n![]($url)\n\n';
    _content.value = TextEditingValue(
      text: t.substring(0, pos) + add + t.substring(pos),
      selection: TextSelection.collapsed(offset: pos + add.length),
    );
  }

  Future<void> _pickImage() async {
    final url = await _upload('the featured image');
    if (url != null && mounted) setState(() => _image.text = url);
  }

  /// Picture library first (reuse = no upload). "New picture" → web copy → duplicate check → confirm + Touch ID → upload.
  Future<String?> _upload(String forWhat) async {
    final pick = await PictureLibrary.open(context, _blog);
    if (pick == null) return null;
    if (pick != 'new') {
      if (mounted) setState(() => _picLine = 'Reused from the library — nothing uploaded.');
      return pick;
    }
    // the macOS file chooser, pictures only
    final r = await Process.run('osascript',
        ['-e', 'POSIX path of (choose file with prompt "Picture for the blog post" of type {"public.image"})']);
    final path = '${r.stdout}'.trim();
    if (r.exitCode != 0 || path.isEmpty) return null; // cancelled
    final original = File(path);
    ShrinkResult web;
    try {
      setState(() => _picLine = 'Making a web copy…');
      web = await PictureShrink.webCopy(original);
    } catch (e) {
      if (mounted) setState(() => _picLine = '$e');
      return null;
    }
    if (mounted) setState(() => _picLine = web.line);

    // already in storage? (same fingerprint) → use that one instead of a copy
    try {
      final fp = await fileFingerprint(web.file);
      if (fp != null) {
        final same = (await BlogApi.pictures()).where((p) => p.etag == fp).toList();
        if (same.isNotEmpty && mounted) {
          final use = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text('Already uploaded', style: jost(18, weight: 600)),
              content: Text('This picture is already in storage (${same.first.path}, '
                  '${fmtDate(same.first.createdAt)}). Use that one — no new copy?'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Upload a copy anyway')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Use the one already there')),
              ],
            ),
          );
          if (use == true) {
            if (mounted) setState(() => _picLine = 'Already in storage — reused, nothing uploaded.');
            return same.first.url;
          }
          if (use == null) return null;
        }
      }
    } catch (_) {} // the check is a help, not a gate

    String? url;
    final done = await _guarded(
      'Upload picture',
      ['Uploads ${original.uri.pathSegments.last} as $forWhat: ${web.line}.',
        'Goes to the shared blog-images storage (anyone with the link can see it). Your original file isn\'t changed.'],
      'blog.upload_image',
      {'blog': _blog.id, 'file': original.uri.pathSegments.last, 'size': web.line},
      () async => url = await BlogApi.uploadImage(_blog, web.file),
    );
    return done ? url : null;
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final slug = BlogApi.slugify(_slug.text.isEmpty ? title : _slug.text);
    if (title.isEmpty || slug.isEmpty) {
      setState(() => _editorError = 'Title and slug are required.');
      return;
    }
    final p = _post;
    final wasPublished = p?['published_at'] != null;
    final rec = <String, dynamic>{
      'title': title,
      'slug': slug,
      'category': _category.text.trim().isEmpty ? null : _category.text.trim(),
      'featured_image': _image.text.trim().isEmpty ? null : _image.text.trim(),
      'content': _easy ? EasyText.toHtml(_content.text) : _content.text,
      // keep the first publish date when an already-published post is edited
      'published_at': _published ? (p?['published_at'] ?? DateTime.now().toUtc().toIso8601String()) : null,
      if (_blog.dailyGem) 'daily_gem': _dailyGem.text.trim().isEmpty ? null : _dailyGem.text.trim(),
    };
    final what = <String>[
      if (p == null) 'Creates a new post on ${_blog.label}: "$title".' else 'Saves your changes to "$title" on ${_blog.label}.',
      if (_published && !wasPublished) 'PUBLISHES it now — it shows on ${_blog.site.replaceFirst('https://', '')} straight away.',
      if (_published && wasPublished) 'It stays published (first published ${fmtDate(DateTime.tryParse('${p!['published_at']}'))}).',
      if (!_published && wasPublished) 'UNPUBLISHES it — it disappears from the site (kept as a draft).',
      if (!_published && !wasPublished) 'Kept as a draft — not on the site.',
      'Link: /$slug',
    ];
    final done = await _guarded(
      p == null ? 'Create post' : 'Save post',
      what,
      p == null ? 'blog.create' : 'blog.update',
      {'blog': _blog.id, 'title': title, 'slug': slug, 'published': _published, if (p != null) 'key': '${p[_blog.key]}'},
      () async {
        if (p == null) {
          await BlogApi.insert(_blog, rec);
        } else {
          await BlogApi.update(_blog, p[_blog.key] as Object, rec);
        }
      },
    );
    if (done) {
      _autosave?.cancel();
      await BlogDrafts.finish(_blog.id, _key);
      if (p == null) await BlogDrafts.finish(_blog.id, ''); // a new post's copy
    }
    if (done && mounted) {
      setState(() {
        _editing = false;
        _info = p == null
            ? (_published ? 'Post created and published.' : 'Draft saved on the site (not published).')
            : 'Post saved.';
      });
      _load();
    }
  }

  /// Saved to the site's database but NOT published — only for posts that aren't live yet.
  Future<void> _saveDraft() async {
    setState(() => _published = false);
    await _save();
  }

  Future<void> _delete(Map<String, dynamic> p) async {
    final done = await _guarded(
      'Delete post',
      ['Deletes "${p['title']}" from ${_blog.label} for good — it can\'t be brought back from HQ.',
        if (p['published_at'] != null) 'It disappears from the site straight away.',
        'Its picture stays in storage.'],
      'blog.delete',
      {'blog': _blog.id, 'title': '${p['title']}', 'slug': '${p['slug']}', 'key': '${p[_blog.key]}'},
      () => BlogApi.delete(_blog, p[_blog.key] as Object),
    );
    if (done && mounted) {
      setState(() => _info = 'Post deleted.');
      _load();
    }
  }

  // ------------------------------------------------------------------ page

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(32), children: [
      Row(children: [
        Expanded(child: Text('Blogs', style: jost(26, weight: 600))),
        if (BlogApi.signedInAs != null)
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Text('as ${BlogApi.signedInAs}', style: jost(12, color: HqColors.muted)),
          ),
        OutlinedButton(onPressed: _busy ? null : _load, child: const Text('Refresh')),
      ]),
      const SizedBox(height: 4),
      Text('Write and publish on all 5 blogs. Same database and rules as the admin pages — every change asks for Touch ID.',
          style: jost(14, color: HqColors.muted)),
      const SizedBox(height: 16),
      Choice<String>(
        options: {for (final b in BlogSite.all) b.id: b.label},
        value: _blog.id,
        onChanged: (v) => _open(BlogSite.all.firstWhere((b) => b.id == v)),
      ),
      const SizedBox(height: 14),
      if (_error != null) NoteBox(color: HqColors.bad, text: _error!),
      if (_info != null) NoteBox(color: HqColors.good, text: _info!),
      if (_editing) _editor() else ...[
        Row(children: [
          Expanded(
            child: Text(_posts == null ? 'Loading…' : '${_posts!.length} ${_posts!.length == 1 ? 'post' : 'posts'}',
                style: jost(13, weight: 500, color: HqColors.muted)),
          ),
          TextButton(onPressed: () => Process.run('open', [_blog.site]), child: const Text('Open blog page')),
          if (_tabs != null) TextButton(onPressed: _busy ? null : _editTabs, child: Text('Tabs (${_tabs!.length})…')),
          const SizedBox(width: 8),
          FilledButton(onPressed: _busy ? null : () => _edit(null), child: const Text('+ New post')),
        ]),
        const SizedBox(height: 8),
        for (final d in _drafts) _draftRow(d),
        if (_posts != null && _posts!.isEmpty) Text('No posts yet.', style: jost(13, color: HqColors.muted)),
        for (final p in _posts ?? const <Map<String, dynamic>>[]) _postRow(p),
      ],
    ]);
  }

  /// Writing saved on this Mac but not on the site yet (after a lock, Cancel, a crash…).
  Widget _draftRow(Map<String, dynamic> d) {
    final key = '${d['key'] ?? ''}';
    final post = key.isEmpty ? null : (_posts ?? const []).where((p) => '${p[_blog.key]}' == key).firstOrNull;
    final title = '${d['title']}'.trim().isEmpty ? '(no title yet)' : '${d['title']}';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: HqColors.warn.withValues(alpha: 0.08),
        border: Border.all(color: HqColors.warn.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(children: [
        const Icon(Icons.edit_note, color: HqColors.warn),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Unsaved writing: $title · ${key.isEmpty ? 'new post' : 'changes to a post'} · '
            'kept on this Mac ${fmtDateTime(DateTime.tryParse('${d['saved_at']}'))}',
            style: jost(13),
          ),
        ),
        TextButton(
            onPressed: _busy || (key.isNotEmpty && post == null) ? null : () => _edit(post, draft: d),
            child: const Text('Open')),
        TextButton(onPressed: () => _discardDraft(d), child: const Text('Throw away')),
      ]),
    );
  }

  Widget _badge(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
        child: Text(t, style: jost(11, weight: 600, color: c)),
      );

  Widget _postRow(Map<String, dynamic> p) {
    final img = '${p['featured_image'] ?? ''}';
    final published = p['published_at'] != null;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: HqColors.surface,
        border: Border.all(color: HqColors.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            width: 112,
            height: 63,
            child: img.startsWith('http')
                ? Image.network(img, fit: BoxFit.cover, errorBuilder: (_, _, _) => Container(color: HqColors.line))
                : Container(color: HqColors.line),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${p['title']}', style: jost(15, weight: 600), maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              _badge(published ? 'Published' : 'Draft', published ? HqColors.good : HqColors.muted),
              if ('${p['category'] ?? ''}'.isNotEmpty) _badge('${p['category']}', HqColors.warn),
              if ('${p['daily_gem'] ?? ''}'.isNotEmpty) _badge('${p['daily_gem']}', HqColors.accent),
              Text('/${p['slug']}', style: jost(12, color: HqColors.muted)),
              if (published) Text(fmtDate(DateTime.tryParse('${p['published_at']}')), style: jost(12, color: HqColors.muted)),
            ]),
          ]),
        ),
        TextButton(onPressed: _busy ? null : () => _edit(p), child: const Text('Edit')),
        if (published)
          TextButton(onPressed: () => Process.run('open', [_blog.postUrl('${p['slug']}')]), child: const Text('View')),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: HqColors.bad),
          onPressed: _busy ? null : () => _delete(p),
          child: const Text('Delete'),
        ),
      ]),
    );
  }

  Widget _editor() {
    final img = _image.text.trim();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: HqColors.surface,
        border: Border.all(color: HqColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(_post == null ? 'New post — ${_blog.label}' : 'Edit post — ${_blog.label}',
                  style: jost(18, weight: 600))),
          Text(
            _autosavedAt == null ? 'Kept on this Mac as you type' : '✓ Kept on this Mac ${fmtTime(_autosavedAt!)}',
            style: jost(12, color: _autosavedAt == null ? HqColors.muted : HqColors.good),
          ),
        ]),
        if (_restore != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: HqColors.warn.withValues(alpha: 0.08),
              border: Border.all(color: HqColors.warn.withValues(alpha: 0.5)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(children: [
              Expanded(
                child: Text(
                    'There\'s newer unsaved writing for this post, kept on this Mac '
                    '${fmtDateTime(DateTime.tryParse('${_restore!['saved_at']}'))}.',
                    style: jost(13)),
              ),
              FilledButton(
                  onPressed: () => setState(() {
                        _apply(_restore!);
                        _restore = null;
                      }),
                  child: const Text('Bring it back')),
              const SizedBox(width: 8),
              TextButton(onPressed: () => setState(() => _restore = null), child: const Text('Not now')),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _title,
          decoration: const InputDecoration(labelText: 'Title'),
          onChanged: (v) {
            if (_post == null) _slug.text = BlogApi.slugify(v);
            setState(() {}); // preview title
          },
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TextField(controller: _slug, decoration: const InputDecoration(labelText: 'Slug (the link)'))),
          const SizedBox(width: 12),
          Expanded(child: _categoryPicker()),
          if (_blog.dailyGem) ...[
            const SizedBox(width: 12),
            Expanded(
                child: TextField(
                    controller: _dailyGem,
                    decoration: const InputDecoration(
                        labelText: 'Daily gem (the gem it\'s about)', hintText: 'e.g. Blue Sapphire — leave empty if none'))),
          ],
        ]),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: TextField(
              controller: _image,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Featured image link'),
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton(onPressed: _busy ? null : _pickImage, child: const Text('Upload picture…')),
        ]),
        if (_picLine != null) ...[
          const SizedBox(height: 6),
          Text('Picture: $_picLine', style: jost(12, color: HqColors.muted)),
        ],
        if (img.startsWith('http')) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(img,
                height: 140, fit: BoxFit.cover, errorBuilder: (_, _, _) => Text('Picture link doesn\'t load.', style: jost(12, color: HqColors.bad))),
          ),
        ],
        const SizedBox(height: 10),
        _toolbar(),
        const SizedBox(height: 8),
        SizedBox(
          height: 520,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: TextField(
                controller: _content,
                focusNode: _contentFocus,
                expands: true,
                maxLines: null,
                textAlignVertical: TextAlignVertical.top,
                style: _easy ? jost(15).copyWith(height: 1.5) : const TextStyle(fontFamily: 'Menlo', fontSize: 13),
                onChanged: (_) => setState(() {}), // live preview
                decoration: InputDecoration(
                  hintText: _easy
                      ? 'Just write. A blank line = new paragraph. Use the buttons above for headings, bold, lists, links and pictures.'
                      : 'HTML, as on the site: <p>…</p>, <h2>…</h2>, <img src="…">',
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            if (_easy) ...[
              const SizedBox(width: 14),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: HqColors.background,
                    border: Border.all(color: HqColors.line),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: SingleChildScrollView(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('PREVIEW', style: jost(11, weight: 600, color: HqColors.muted)),
                      const SizedBox(height: 8),
                      if (_title.text.trim().isNotEmpty) ...[
                        Text(_title.text, style: jost(26, weight: 600)),
                        const SizedBox(height: 12),
                      ],
                      EasyText.preview(_content.text),
                    ]),
                  ),
                ),
              ),
            ],
          ]),
        ),
        if (_htmlOnly != null) ...[
          const SizedBox(height: 6),
          Text(_htmlOnly!, style: jost(12, color: HqColors.warn)),
        ],
        const SizedBox(height: 10),
        Row(children: [
          Checkbox(value: _published, onChanged: (v) => setState(() => _published = v ?? false)),
          Text('Published (shows on the site)', style: jost(14)),
          const Spacer(),
          if (_editorError != null) Text(_editorError!, style: jost(13, color: HqColors.bad)),
          const SizedBox(width: 12),
          TextButton(onPressed: _close, child: const Text('Close')),
          const SizedBox(width: 8),
          if (_post == null || _post!['published_at'] == null) ...[
            OutlinedButton(onPressed: _busy ? null : _saveDraft, child: const Text('Save draft (not published)…')),
            const SizedBox(width: 8),
          ],
          FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_post == null ? (_published ? 'Publish…' : 'Save…') : 'Save…')),
        ]),
      ]),
    );
  }

  Widget _toolbar() {
    Widget b(String label, VoidCallback? on, {String? tip}) => Tooltip(
          message: tip ?? label,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), minimumSize: const Size(0, 36)),
            onPressed: on,
            child: Text(label),
          ),
        );
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (_easy) ...[
        b('Heading', () => _lines('## '), tip: 'Big heading (## at the line start)'),
        b('Small heading', () => _lines('### ')),
        b('B', () => _wrap('**', '**', 'bold words'), tip: 'Bold (**words**)'),
        b('I', () => _wrap('*', '*', 'italic words'), tip: 'Italic (*words*)'),
        b('• List', () => _lines('- ')),
        b('1. List', () => _lines('', numbered: true)),
        b('Quote', () => _lines('> ')),
        b('Link…', _link),
        b('Picture…', _busy ? null : _inlinePicture, tip: 'Upload a picture into the text where the cursor is'),
      ],
      const SizedBox(width: 8),
      TextButton(
        onPressed: () {
          if (_easy) {
            setState(() {
              _content.text = EasyText.toHtml(_content.text);
              _easy = false;
            });
          } else {
            final back = EasyText.fromHtml(_content.text);
            if (back == null) {
              setState(() => _htmlOnly = 'This HTML has things easy text can\'t hold safely, so it stays as HTML.');
            } else {
              setState(() {
                _content.text = back;
                _easy = true;
                _htmlOnly = null;
              });
            }
          }
        },
        child: Text(_easy ? 'Switch to HTML' : 'Switch to easy text'),
      ),
    ]);
  }

  /// Category = the site's tab. Picked from a list: intoGEMOLOGY's 4 fixed tabs, or the categories this blog
  /// already uses (+ "New category…" where the site makes tabs by itself).
  Widget _categoryPicker() {
    final tabs = _tabs;
    if (tabs != null) return _tabPicker(tabs);
    final fixed = _blog.fixedCategories;
    final used = <String>{
      for (final p in _posts ?? const <Map<String, dynamic>>[])
        if ('${p['category'] ?? ''}'.trim().isNotEmpty) '${p['category']}'.trim(),
    };
    final options = fixed.isNotEmpty ? fixed : (used.toList()..sort());
    final cur = _category.text.trim();
    final items = <String>{'', ...options, if (cur.isNotEmpty) cur}.toList();
    String label(String v) => v.isEmpty ? '— none —' : (fixed.isNotEmpty ? '${v[0].toUpperCase()}${v.substring(1)}' : v);
    return InputDecorator(
      decoration: InputDecoration(
        labelText: _blog.hasTabs ? 'Category (the tab it shows under)' : 'Category',
        helperText: fixed.isNotEmpty && cur.isNotEmpty && !fixed.contains(cur)
            ? '"$cur" isn\'t one of ${_blog.label}\'s tabs — the post won\'t show under any tab.'
            : null,
        helperStyle: jost(11, color: HqColors.warn),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isDense: true,
          isExpanded: true,
          value: cur,
          items: [
            for (final v in items) DropdownMenuItem(value: v, child: Text(label(v))),
            if (fixed.isEmpty) const DropdownMenuItem(value: '\u0000new', child: Text('New category…')),
          ],
          onChanged: (v) async {
            if (v == null) return;
            if (v != '\u0000new') {
              setState(() => _category.text = v);
              return;
            }
            final c = TextEditingController();
            final name = await showDialog<String>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text('New category', style: jost(18, weight: 600)),
                content: SizedBox(
                    width: 360,
                    child: TextField(
                        controller: c, autofocus: true, onSubmitted: (t) => Navigator.pop(ctx, t.trim()))),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add')),
                ],
              ),
            );
            disposeLater([c]);
            if (name != null && name.isNotEmpty && mounted) setState(() => _category.text = name);
          },
        ),
      ),
    );
  }

  /// Category from this blog's tabs (database). A post's old category that isn't a tab is shown with a warning.
  Widget _tabPicker(List<BlogTab> tabs) {
    final cur = _category.text.trim();
    final codes = {for (final t in tabs) t.code};
    final matched = codes.contains(cur.toLowerCase()) ? cur.toLowerCase() : cur;
    final items = <String>['', for (final t in tabs) t.code, if (matched.isNotEmpty && !codes.contains(matched)) matched];
    String label(String v) {
      if (v.isEmpty) return '— none —';
      final t = tabs.where((x) => x.code == v).firstOrNull;
      return t == null ? '$v (not a tab)' : (t.visible ? t.label : '${t.label} (hidden)');
    }

    return InputDecorator(
      decoration: InputDecoration(
        labelText: 'Category (the tab it shows under)',
        helperText: matched.isNotEmpty && !codes.contains(matched)
            ? '"$matched" isn\'t one of ${_blog.label}\'s tabs — pick one, or add it with Tabs…'
            : null,
        helperStyle: jost(11, color: HqColors.warn),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isDense: true,
          isExpanded: true,
          value: matched,
          items: [for (final v in items) DropdownMenuItem(value: v, child: Text(label(v)))],
          onChanged: (v) => setState(() => _category.text = v ?? ''),
        ),
      ),
    );
  }
}
