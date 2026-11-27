import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';

import '../actions/action_log.dart';

import '../app_theme.dart';
import '../widgets/format.dart';
import 'blog_api.dart';

/// The Picture library: everything already in blog-images. Pick one to reuse it (no upload),
/// or choose "New picture from my Mac…". Same pictures (same fingerprint) are marked "×2 copies".
/// Returns the picked link, 'new' for a new picture, or null (closed).
class PictureLibrary extends StatefulWidget {
  const PictureLibrary({super.key, required this.blog});
  final BlogSite blog;

  static Future<String?> open(BuildContext context, BlogSite blog) =>
      showDialog<String>(context: context, builder: (_) => PictureLibrary(blog: blog));

  @override
  State<PictureLibrary> createState() => _PictureLibraryState();
}

class _PictureLibraryState extends State<PictureLibrary> {
  List<StoredPicture>? _all;
  String? _error;
  bool _thisBlogOnly = true;
  String? _note;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    BlogApi.pictures().then((p) {
      if (mounted) setState(() => _all = p);
    }).catchError((Object e) {
      if (mounted) setState(() => _error = '$e');
    });
  }

  /// Delete a picture: refused while any post (drafts too) uses it → confirm → Touch ID → action log.
  Future<void> _delete(StoredPicture p) async {
    setState(() => _note = 'Checking which posts use it…');
    List<String> used;
    try {
      used = await BlogApi.postsUsing(p.url);
    } catch (e) {
      setState(() => _note = 'Couldn\'t check the posts: $e');
      return;
    }
    if (!mounted) return;
    if (used.isNotEmpty) {
      setState(() => _note = 'Not deleted — used by ${used.join(' · ')}. Change those posts first.');
      return;
    }
    setState(() => _note = null);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete this picture?', style: jost(18, weight: 600)),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.network(p.url, height: 160, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox())),
            const SizedBox(height: 8),
            Text('${p.path} · no post uses it. It\'s removed from storage for good — its link stops working.',
                style: jost(13)),
            const SizedBox(height: 6),
            Text('Touch ID comes next. This is written to the HQ action log.', style: jost(12, color: HqColors.muted)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: HqColors.bad),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    var touched = false;
    try {
      touched = await LocalAuthentication().authenticate(localizedReason: 'delete a blog picture');
    } catch (_) {}
    if (!touched) {
      setState(() => _note = 'Touch ID not confirmed — nothing deleted.');
      return;
    }
    try {
      await BlogApi.deletePicture(p.path);
      await ActionLog.write('blog.delete_image', {'path': p.path}, ok: true);
      if (mounted) setState(() => _note = 'Deleted ${p.path}.');
      _reload();
    } catch (e) {
      await ActionLog.write('blog.delete_image', {'path': p.path}, ok: false, error: '$e');
      if (mounted) setState(() => _note = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = _all ?? const <StoredPicture>[];
    final copies = <String, int>{};
    for (final p in all) {
      if (p.etag.isNotEmpty) copies[p.etag] = (copies[p.etag] ?? 0) + 1;
    }
    final shown = _thisBlogOnly ? all.where((p) => p.blogFolder == widget.blog.folder).toList() : all;
    return Dialog(
      insetPadding: const EdgeInsets.all(40),
      child: SizedBox(
        width: 980,
        height: 680,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('Picture library', style: jost(20, weight: 600))),
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, 'new'),
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('New picture from my Mac…'),
              ),
              const SizedBox(width: 8),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
            ]),
            const SizedBox(height: 4),
            Text('Click a picture to use it again — nothing is uploaded. Pictures already in storage (blog-images).',
                style: jost(13, color: HqColors.muted)),
            const SizedBox(height: 10),
            Row(children: [
              ChoiceChip(
                label: Text('${widget.blog.label} only'),
                selected: _thisBlogOnly,
                onSelected: (_) => setState(() => _thisBlogOnly = true),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text('All 5 blogs (${all.length})'),
                selected: !_thisBlogOnly,
                onSelected: (_) => setState(() => _thisBlogOnly = false),
              ),
            ]),
            if (_note != null) ...[
              const SizedBox(height: 8),
              Text(_note!, style: jost(13, color: HqColors.warn)),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: _error != null
                  ? Text(_error!, style: jost(13, color: HqColors.bad))
                  : _all == null
                      ? const Center(child: CircularProgressIndicator())
                      : shown.isEmpty
                          ? Text('No pictures here yet.', style: jost(13, color: HqColors.muted))
                          : GridView.builder(
                              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 210, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.92),
                              itemCount: shown.length,
                              itemBuilder: (_, i) => _tile(shown[i], copies[shown[i].etag] ?? 1),
                            ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _tile(StoredPicture p, int n) => InkWell(
        onTap: () => Navigator.pop(context, p.url),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          decoration: BoxDecoration(border: Border.all(color: HqColors.line), borderRadius: BorderRadius.circular(8)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Stack(fit: StackFit.expand, children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
                  child: Image.network(p.url,
                      fit: BoxFit.cover, errorBuilder: (_, _, _) => Container(color: HqColors.line)),
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: Material(
                    color: Colors.white.withValues(alpha: 0.9),
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: 'Delete picture',
                      iconSize: 18,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _delete(p),
                      icon: const Icon(Icons.delete_outline, color: HqColors.bad),
                    ),
                  ),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.path.split('/').last.replaceFirst(RegExp(r'^\d+-'), ''),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: jost(12)),
                Text(
                  '${fmtDate(p.createdAt)} · ${p.size > 0 ? _kb(p.size) : '?'}${n > 1 ? ' · ×$n copies' : ''}',
                  style: jost(11, color: n > 1 ? HqColors.warn : HqColors.muted),
                ),
              ]),
            ),
          ]),
        ),
      );

  static String _kb(int b) => b >= 1024 * 1024 ? '${(b / 1024 / 1024).toStringAsFixed(1)} MB' : '${(b / 1024).round()} KB';
}

/// The file's fingerprint (MD5), the same way storage records it — with macOS's own `md5`.
Future<String?> fileFingerprint(File f) async {
  try {
    return md5.convert(await f.readAsBytes()).toString(); // lower-case hex, same as storage's etag
  } catch (_) {
    return null;
  }
}
