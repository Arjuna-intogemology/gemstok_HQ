import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';

import '../app_theme.dart';
import '../blogs/blog_api.dart';
import '../blogs/blog_drafts.dart';
import '../blogs/easy_text.dart';
import '../blogs/picture_library.dart' show fileFingerprint;
import '../widgets/format.dart';
import 'mini_guard.dart';
import 'mini_lock.dart';

/// Blogs on the phone: the 5 blogs, their posts and your unsaved writing; write / edit in easy text,
/// pictures from the gallery (shrunk to a WebP web copy first), tabs, publish. Deleting posts and editing
/// tabs stay on the Mac. Same login, same database rules (site_admins), same guard: what happens → fingerprint → log.
class MiniBlogs extends StatefulWidget {
  const MiniBlogs({super.key});
  @override
  State<MiniBlogs> createState() => _MiniBlogsState();
}

class _MiniBlogsState extends State<MiniBlogs> {
  BlogSite _blog = BlogSite.all.first;
  List<Map<String, dynamic>>? _posts;
  List<Map<String, dynamic>> _drafts = [];
  String? _error, _info;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _posts = null;
      _error = null;
    });
    try {
      final p = await BlogApi.posts(_blog);
      final d = await BlogDrafts.forBlog(_blog.id);
      if (mounted) {
        setState(() {
          _posts = p;
          _drafts = d;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _open(Map<String, dynamic>? post, {Map<String, dynamic>? draft}) async {
    final saved = await Navigator.push<String>(
        context, MaterialPageRoute(builder: (_) => _Editor(blog: _blog, post: post, draft: draft, posts: _posts ?? const [])));
    if (saved != null) setState(() => _info = saved);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _posts == null ? null : () => _open(null),
        icon: const Icon(Icons.add),
        label: const Text('New post'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: [
          DropdownButtonFormField<String>(
            initialValue: _blog.id,
            decoration: const InputDecoration(labelText: 'Blog', border: OutlineInputBorder()),
            items: [for (final b in BlogSite.all) DropdownMenuItem(value: b.id, child: Text(b.label))],
            onChanged: (v) {
              _blog = BlogSite.all.firstWhere((b) => b.id == v);
              _info = null;
              _load();
            },
          ),
          const SizedBox(height: 12),
          if (_error != null) MiniNote(_error!, color: HqColors.bad),
          if (_info != null) MiniNote(_info!, color: HqColors.good),
          for (final d in _drafts)
            MiniCard(onTap: () => _open(_postFor(d), draft: d), children: [
              Text('Unsaved: ${d['title'] ?? '(no title)'}', style: jost(14, weight: 600, color: HqColors.warn)),
              Text('saved on this phone ${fmtAgo(DateTime.tryParse('${d['saved_at']}'))} · tap to carry on',
                  style: jost(12, color: HqColors.muted)),
            ]),
          if (_posts == null && _error == null) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
          for (final p in _posts ?? const <Map<String, dynamic>>[])
            MiniCard(onTap: () => _open(p), children: [
              Row(children: [
                Expanded(child: Text('${p['title'] ?? ''}', style: jost(14, weight: 600))),
                Text(p['published_at'] == null ? 'draft' : 'live',
                    style: jost(12, weight: 600, color: p['published_at'] == null ? HqColors.muted : HqColors.good)),
              ]),
              Text(
                [
                  if ('${p['category'] ?? ''}'.isNotEmpty) '${p['category']}',
                  if (p['published_at'] != null) fmtDate(DateTime.tryParse('${p['published_at']}')),
                ].join(' · '),
                style: jost(12, color: HqColors.muted),
              ),
            ]),
        ]),
      ),
    );
  }

  /// The post an unsaved writing belongs to ('' key = a new post).
  Map<String, dynamic>? _postFor(Map<String, dynamic> d) {
    final key = '${d['key'] ?? ''}';
    if (key.isEmpty) return null;
    return (_posts ?? const <Map<String, dynamic>>[]).where((p) => '${p[_blog.key]}' == key).firstOrNull;
  }
}

// ================================================================== editor

class _Editor extends StatefulWidget {
  const _Editor({required this.blog, required this.post, required this.draft, required this.posts});
  final BlogSite blog;
  final Map<String, dynamic>? post;
  final Map<String, dynamic>? draft;
  final List<Map<String, dynamic>> posts;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final _title = TextEditingController(), _slug = TextEditingController(), _category = TextEditingController();
  final _dailyGem = TextEditingController(), _image = TextEditingController(), _content = TextEditingController();
  final _focus = FocusNode();
  bool _published = false, _preview = false, _busy = false;
  String? _htmlOnly, _error, _picLine;
  List<BlogTab>? _tabs;
  Timer? _autosave;
  Map<String, dynamic>? _restore; // an unsaved copy that differs from the post

  BlogSite get _b => widget.blog;
  String get _key => widget.post == null ? '' : '${widget.post![_b.key]}';
  List<TextEditingController> get _fields => [_title, _slug, _category, _dailyGem, _image, _content];

  @override
  void initState() {
    super.initState();
    final p = widget.post;
    final html = '${p?['content'] ?? ''}';
    final easy = EasyText.fromHtml(html);
    _htmlOnly = p != null && easy == null
        ? 'This post has HTML that easy text can\'t hold safely (styles, tables, videos…) — edit it on the Mac.'
        : null;
    _title.text = '${p?['title'] ?? ''}';
    _slug.text = '${p?['slug'] ?? ''}';
    _category.text = '${p?['category'] ?? ''}';
    _dailyGem.text = '${p?['daily_gem'] ?? ''}';
    _image.text = '${p?['featured_image'] ?? ''}';
    _content.text = easy ?? html;
    _published = p != null && p['published_at'] != null;
    if (widget.draft != null) {
      _apply(widget.draft!);
    } else {
      BlogDrafts.load(_b.id, _key).then((s) {
        if (s != null && '${s['content']}' != _content.text && mounted) setState(() => _restore = s);
      });
    }
    for (final c in _fields) {
      c.addListener(_changed);
    }
    BlogApi.tabs(_b).then((t) => mounted ? setState(() => _tabs = t) : null).catchError((_) => null);
  }

  void _apply(Map<String, dynamic> d) {
    _title.text = '${d['title'] ?? ''}';
    _slug.text = '${d['slug'] ?? ''}';
    _category.text = '${d['category'] ?? ''}';
    _dailyGem.text = '${d['daily_gem'] ?? ''}';
    _image.text = '${d['image'] ?? ''}';
    _content.text = '${d['content'] ?? ''}';
    _published = d['published'] == true;
  }

  Map<String, dynamic> _snapshot() => {
        'title': _title.text,
        'slug': _slug.text,
        'category': _category.text,
        'daily_gem': _dailyGem.text,
        'image': _image.text,
        'content': _content.text,
        'easy': true,
        'published': _published,
      };

  /// Any typing → saved on the phone 2 seconds after the last key (a lock never loses writing).
  void _changed() {
    MiniLock.instance.activity(); // typing counts as "still here" (the phone keyboard sends no touches to the app)
    if (_htmlOnly != null) return;
    _autosave?.cancel();
    _autosave = Timer(const Duration(seconds: 2), () {
      if (_title.text.trim().isEmpty && _content.text.trim().isEmpty) return;
      BlogDrafts.save(_b.id, _key, _snapshot()).catchError((_) {});
    });
  }

  @override
  void dispose() {
    _autosave?.cancel();
    if (_htmlOnly == null && (_title.text.trim().isNotEmpty || _content.text.trim().isNotEmpty)) {
      BlogDrafts.save(_b.id, _key, _snapshot()).catchError((_) {}); // last save on the way out (or when it locks)
    }
    for (final c in _fields) {
      c.dispose();
    }
    _focus.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- toolbar

  void _wrap(String before, String after, String sample) {
    final t = _content.text;
    var sel = _content.selection;
    if (!sel.isValid) sel = TextSelection.collapsed(offset: t.length);
    final inner = sel.textInside(t).isEmpty ? sample : sel.textInside(t);
    _content.value = TextEditingValue(
      text: sel.textBefore(t) + before + inner + after + sel.textAfter(t),
      selection: TextSelection(baseOffset: sel.start + before.length, extentOffset: sel.start + before.length + inner.length),
    );
    _focus.requestFocus();
  }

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
        text: t.substring(0, start) + block + t.substring(end), selection: TextSelection.collapsed(offset: start + block.length));
    _focus.requestFocus();
  }

  Future<void> _link() async {
    final c = TextEditingController(text: 'https://');
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Link'),
        content: TextField(controller: c, autofocus: true, keyboardType: TextInputType.url),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add link')),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
    if (url == null || url.isEmpty || url == 'https://') return;
    _wrap('[', ']($url)', 'words to click');
  }

  // ---------------------------------------------------------------- pictures

  /// Gallery → web copy (WebP, at most 1600 px) → already uploaded? → what happens + fingerprint → upload.
  Future<String?> _upload(String forWhat) async {
    final picked = await MiniLock.instance.whileAway(() => ImagePicker().pickImage(source: ImageSource.gallery));
    if (picked == null) return null;
    setState(() {
      _error = null;
      _picLine = 'Making a web copy…';
    });
    final File web;
    final String line;
    try {
      final bytes = await picked.readAsBytes();
      final img = await decodeImageFromList(bytes);
      final w = img.width, h = img.height;
      img.dispose();
      const max = 1600;
      final scale = (w > max || h > max) ? max / (w > h ? w : h) : 1.0;
      final base = picked.name.replaceAll(RegExp(r'\.[^.]+$'), '');
      final out = '${Directory.systemTemp.path}/$base.webp';
      final r = await FlutterImageCompress.compressAndGetFile(picked.path, out,
          minWidth: (w * scale).round(), minHeight: (h * scale).round(), quality: 80, format: CompressFormat.webp);
      if (r == null) throw Exception('The phone couldn\'t make a web copy of ${picked.name}.');
      web = File(r.path);
      final after = await web.length();
      line = '${_kb(bytes.length)} · $w×$h → ${_kb(after)} · ${(w * scale).round()}×${(h * scale).round()} WebP';
    } catch (e) {
      setState(() => _picLine = '$e');
      return null;
    }
    setState(() => _picLine = line);

    // already in storage (same fingerprint)? → use that one, no copy
    try {
      final fp = await fileFingerprint(web);
      final same = fp == null ? const <StoredPicture>[] : (await BlogApi.pictures()).where((p) => p.etag == fp).toList();
      if (same.isNotEmpty && mounted) {
        final use = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Already uploaded'),
            content: Text('This picture is already in storage (${fmtDate(same.first.createdAt)}). Use that one?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Upload a copy')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Use it')),
            ],
          ),
        );
        if (use == true) {
          setState(() => _picLine = 'Already in storage — reused, nothing uploaded.');
          return same.first.url;
        }
        if (use == null) return null;
      }
    } catch (_) {} // the check is a help, not a gate

    String? url;
    if (!mounted) return null;
    try {
      final done = await miniGuarded(
        context,
        'Upload picture',
        ['Uploads ${picked.name} as $forWhat: $line.', 'Goes to the shared blog-images storage (anyone with the link can see it).'],
        'blog.upload_image',
        {'blog': _b.id, 'file': picked.name, 'size': line},
        () async {
          setState(() => _busy = true);
          url = await BlogApi.uploadImage(_b, web);
        },
      );
      return done ? url : null;
    } catch (e) {
      setState(() => _error = '$e');
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _kb(int b) => b >= 1024 * 1024 ? '${(b / 1024 / 1024).toStringAsFixed(1)} MB' : '${(b / 1024).round()} KB';

  Future<void> _inlinePicture() async {
    final at = _content.selection.isValid ? _content.selection.start : _content.text.length;
    final url = await _upload('a picture inside the text');
    if (url == null || !mounted) return;
    final t = _content.text;
    final pos = at.clamp(0, t.length);
    final add = '\n\n![]($url)\n\n';
    _content.value = TextEditingValue(text: t.substring(0, pos) + add + t.substring(pos), selection: TextSelection.collapsed(offset: pos + add.length));
  }

  // ---------------------------------------------------------------- save

  Future<void> _save() async {
    final title = _title.text.trim();
    final slug = BlogApi.slugify(_slug.text.isEmpty ? title : _slug.text);
    if (title.isEmpty || slug.isEmpty) {
      setState(() => _error = 'A title is needed.');
      return;
    }
    final p = widget.post;
    final wasPublished = p?['published_at'] != null;
    final rec = <String, dynamic>{
      'title': title,
      'slug': slug,
      'category': _category.text.trim().isEmpty ? null : _category.text.trim(),
      'featured_image': _image.text.trim().isEmpty ? null : _image.text.trim(),
      'content': EasyText.toHtml(_content.text),
      'published_at': _published ? (p?['published_at'] ?? DateTime.now().toUtc().toIso8601String()) : null,
      if (_b.dailyGem) 'daily_gem': _dailyGem.text.trim().isEmpty ? null : _dailyGem.text.trim(),
    };
    final what = <String>[
      if (p == null) 'Creates a new post on ${_b.label}: "$title".' else 'Saves your changes to "$title" on ${_b.label}.',
      if (_published && !wasPublished) 'PUBLISHES it now — it shows on ${_b.site.replaceFirst('https://', '')} straight away.',
      if (_published && wasPublished) 'It stays published.',
      if (!_published && wasPublished) 'UNPUBLISHES it — it disappears from the site (kept as a draft).',
      if (!_published && !wasPublished) 'Kept as a draft — not on the site.',
      'Link: /$slug',
    ];
    setState(() => _error = null);
    try {
      final done = await miniGuarded(
        context,
        p == null ? 'Create post' : 'Save post',
        what,
        p == null ? 'blog.create' : 'blog.update',
        {'blog': _b.id, 'title': title, 'slug': slug, 'published': _published, if (p != null) 'key': _key},
        () async {
          setState(() => _busy = true);
          if (p == null) {
            await BlogApi.insert(_b, rec);
          } else {
            await BlogApi.update(_b, p[_b.key] as Object, rec);
          }
        },
      );
      if (!done || !mounted) return;
      _autosave?.cancel();
      for (final c in _fields) {
        c.removeListener(_changed);
      }
      await BlogDrafts.finish(_b.id, _key);
      if (p == null) await BlogDrafts.finish(_b.id, '');
      _title.clear(); // so dispose() doesn't save a copy again
      _content.clear();
      if (mounted) {
        Navigator.pop(context,
            p == null ? (_published ? 'Post created and published.' : 'Draft saved on the site (not published).') : 'Post saved.');
      }
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------------------------------------------------------- page

  Widget _categoryField() {
    final tabs = _tabs;
    final cur = _category.text.trim();
    final List<(String, String)> options; // (code, label)
    if (tabs != null) {
      options = [for (final t in tabs) (t.code, t.visible ? t.label : '${t.label} (hidden)')];
    } else if (_b.fixedCategories.isNotEmpty) {
      options = [for (final c in _b.fixedCategories) (c, '${c[0].toUpperCase()}${c.substring(1)}')];
    } else {
      final used = {for (final p in widget.posts) if ('${p['category'] ?? ''}'.trim().isNotEmpty) '${p['category']}'.trim()};
      options = [for (final c in used.toList()..sort()) (c, c)];
    }
    final codes = {for (final o in options) o.$1};
    final value = codes.contains(cur.toLowerCase()) ? cur.toLowerCase() : cur;
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: _b.hasTabs ? 'Tab (category)' : 'Category',
        helperText: value.isNotEmpty && !codes.contains(value) ? '"$value" isn\'t one of the tabs' : null,
      ),
      items: [
        const DropdownMenuItem(value: '', child: Text('— none —')),
        for (final o in options) DropdownMenuItem(value: o.$1, child: Text(o.$2)),
        if (value.isNotEmpty && !codes.contains(value)) DropdownMenuItem(value: value, child: Text('$value (not a tab)')),
      ],
      onChanged: (v) => setState(() => _category.text = v ?? ''),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locked = _htmlOnly != null;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: HqColors.background,
        title: Text(widget.post == null ? 'New post · ${_b.label}' : _b.label, style: jost(18, weight: 600)),
        actions: [
          if (!locked)
            IconButton(
              tooltip: _preview ? 'Write' : 'Preview',
              icon: Icon(_preview ? Icons.edit_outlined : Icons.visibility_outlined),
              onPressed: () => setState(() => _preview = !_preview),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (_htmlOnly != null) MiniNote(_htmlOnly!),
          if (_error != null) MiniNote(_error!, color: HqColors.bad),
          if (_restore != null)
            MiniNote('There\'s unsaved writing for this post from ${fmtAgo(DateTime.tryParse('${_restore!['saved_at']}'))}.'),
          if (_restore != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                  onPressed: () => setState(() {
                        _apply(_restore!);
                        _restore = null;
                      }),
                  child: const Text('Bring it back')),
            ),
          TextField(
            controller: _title,
            enabled: !locked,
            style: jost(18, weight: 600),
            decoration: const InputDecoration(labelText: 'Title'),
            onChanged: (v) {
              if (widget.post == null) _slug.text = BlogApi.slugify(v);
            },
          ),
          TextField(controller: _slug, enabled: !locked, decoration: const InputDecoration(labelText: 'Link (slug)')),
          if (!locked) _categoryField(),
          if (_b.dailyGem)
            TextField(controller: _dailyGem, enabled: !locked, decoration: const InputDecoration(labelText: 'Daily gem (optional)')),
          const SizedBox(height: 12),
          Row(children: [
            if (_image.text.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.network(_image.text, width: 72, height: 72, fit: BoxFit.cover,
                    errorBuilder: (context, error, stack) => const SizedBox(width: 72, height: 72, child: Icon(Icons.broken_image_outlined))),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Wrap(spacing: 8, children: [
                OutlinedButton.icon(
                  onPressed: locked || _busy
                      ? null
                      : () async {
                          final u = await _upload('the featured image');
                          if (u != null && mounted) setState(() => _image.text = u);
                        },
                  icon: const Icon(Icons.image_outlined, size: 18),
                  label: Text(_image.text.isEmpty ? 'Featured image' : 'Change image'),
                ),
                if (_image.text.isNotEmpty && !locked)
                  TextButton(onPressed: () => setState(() => _image.clear()), child: const Text('Remove')),
              ]),
            ),
          ]),
          if (_picLine != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_picLine!, style: jost(12, color: HqColors.muted))),
          const SizedBox(height: 12),
          if (!locked && !_preview)
            Wrap(spacing: 2, children: [
              IconButton(tooltip: 'Heading', icon: const Icon(Icons.title), onPressed: () => _lines('## ')),
              IconButton(tooltip: 'Bold', icon: const Icon(Icons.format_bold), onPressed: () => _wrap('**', '**', 'bold words')),
              IconButton(tooltip: 'Italic', icon: const Icon(Icons.format_italic), onPressed: () => _wrap('*', '*', 'words')),
              IconButton(tooltip: 'List', icon: const Icon(Icons.format_list_bulleted), onPressed: () => _lines('- ')),
              IconButton(tooltip: 'Numbered', icon: const Icon(Icons.format_list_numbered), onPressed: () => _lines('', numbered: true)),
              IconButton(tooltip: 'Quote', icon: const Icon(Icons.format_quote), onPressed: () => _lines('> ')),
              IconButton(tooltip: 'Link', icon: const Icon(Icons.link), onPressed: _link),
              IconButton(tooltip: 'Picture in the text', icon: const Icon(Icons.add_photo_alternate_outlined), onPressed: _busy ? null : _inlinePicture),
            ]),
          if (_preview && !locked)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: HqColors.surface, border: Border.all(color: HqColors.line), borderRadius: BorderRadius.circular(8)),
              child: EasyText.preview(_content.text),
            )
          else
            TextField(
              controller: _content,
              focusNode: _focus,
              enabled: !locked,
              minLines: 12,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'Write here. Blank line = new paragraph · ## heading · - list · **bold**',
              ),
            ),
          const SizedBox(height: 8),
          if (!locked)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _published,
              onChanged: (v) => setState(() => _published = v),
              title: Text(_published ? 'Published — on the site' : 'Not published — draft', style: jost(14, weight: 600)),
            ),
          if (!locked)
            FilledButton(onPressed: _busy ? null : _save, child: Text(widget.post == null ? 'Create post' : 'Save post')),
          if (!locked)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Your writing is kept on this phone every few seconds until you save it.',
                  textAlign: TextAlign.center, style: jost(11, color: HqColors.muted)),
            ),
        ]),
      ),
    );
  }
}
