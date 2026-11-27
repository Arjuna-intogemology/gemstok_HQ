import 'dart:io';

/// Makes a web copy of a picture before it's uploaded: at most [maxSide] px on the long side, saved as
/// **WebP** (quality 80) — smaller than JPEG at the same look, and keeps see-through backgrounds.
/// Resizing: macOS's own `sips`. WebP: Google's `cwebp` (one-time: `brew install webp`).
/// Without cwebp HQ falls back to JPEG and says so. The original file is never touched.
class PictureShrink {
  static const maxSide = 1600;

  /// Homebrew puts cwebp here (Apple-silicon Macs first). Apps opened from the Dock don't get the Terminal's PATH.
  static String? get cwebp {
    for (final p in ['/opt/homebrew/bin/cwebp', '/usr/local/bin/cwebp']) {
      if (File(p).existsSync()) return p;
    }
    return null;
  }

  /// Width × height in pixels (null if macOS can't read it).
  static Future<(int, int)?> size(File f) async {
    final r = await Process.run('sips', ['-g', 'pixelWidth', '-g', 'pixelHeight', f.path]);
    if (r.exitCode != 0) return null;
    final w = RegExp(r'pixelWidth:\s*(\d+)').firstMatch('${r.stdout}')?.group(1);
    final h = RegExp(r'pixelHeight:\s*(\d+)').firstMatch('${r.stdout}')?.group(1);
    return w == null || h == null ? null : (int.parse(w), int.parse(h));
  }

  /// The web copy (a new file in the Mac's temp folder). GIFs are kept as they are (they may move).
  static Future<ShrinkResult> webCopy(File original) async {
    final before = await original.length();
    final dims = await size(original);
    final name = original.uri.pathSegments.last;
    if (name.toLowerCase().endsWith('.gif')) {
      return ShrinkResult(original, before, before, dims, dims, shrunk: false);
    }
    final base = name.replaceAll(RegExp(r'\.[^.]+$'), '');
    final dir = await Directory.systemTemp.createTemp('hq_pic_');
    final big = dims != null && (dims.$1 > maxSide || dims.$2 > maxSide);

    // WebP: sips resizes into a PNG (no quality loss), cwebp makes the WebP
    final webp = cwebp;
    if (webp != null) {
      final png = File('${dir.path}/$base.png');
      final r1 = await Process.run('sips', ['-s', 'format', 'png', if (big) ...['-Z', '$maxSide'], original.path, '--out', png.path]);
      final out = File('${dir.path}/$base.webp');
      if (r1.exitCode == 0) {
        final r2 = await Process.run(webp, ['-quiet', '-q', '80', '-m', '6', png.path, '-o', out.path]);
        if (r2.exitCode == 0 && await out.exists()) {
          final after = await out.length();
          if (name.toLowerCase().endsWith('.webp') && after >= before) {
            return ShrinkResult(original, before, before, dims, dims, shrunk: false);
          }
          return ShrinkResult(out, before, after, dims, await size(png), shrunk: true, format: 'WebP');
        }
      }
      // fall through to JPEG if anything went wrong
    }

    final out = File('${dir.path}/$base.jpg');
    final args = <String>['-s', 'format', 'jpeg', '-s', 'formatOptions', '82'];
    if (big) args.addAll(['-Z', '$maxSide']);
    final r = await Process.run('sips', [...args, original.path, '--out', out.path]);
    if (r.exitCode != 0 || !await out.exists()) {
      throw Exception('macOS couldn\'t make a web copy of $name: ${r.stderr}'.trim());
    }
    final after = await out.length();
    // already small and a JPEG → the copy may be bigger; keep whichever is smaller
    final wasJpeg = RegExp(r'\.jpe?g$', caseSensitive: false).hasMatch(name);
    if (wasJpeg && after >= before) {
      return ShrinkResult(original, before, before, dims, dims, shrunk: false);
    }
    return ShrinkResult(out, before, after, dims, await size(out), shrunk: true,
        format: webp == null ? 'JPEG (install WebP: brew install webp)' : 'JPEG');
  }

  static String kb(int bytes) =>
      bytes >= 1024 * 1024 ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB' : '${(bytes / 1024).round()} KB';
}

class ShrinkResult {
  ShrinkResult(this.file, this.before, this.after, this.dimsBefore, this.dimsAfter,
      {required this.shrunk, this.format = ''});
  final String format; // WebP · JPEG
  final File file; // what gets uploaded
  final int before, after; // bytes
  final (int, int)? dimsBefore, dimsAfter;
  final bool shrunk;

  /// "3.4 MB · 2000×1333 → 310 KB · 1600×1067"
  String get line {
    String d((int, int)? x) => x == null ? '' : ' · ${x.$1}×${x.$2}';
    return shrunk
        ? '${PictureShrink.kb(before)}${d(dimsBefore)} → ${PictureShrink.kb(after)}${d(dimsAfter)} $format'
        : '${PictureShrink.kb(before)}${d(dimsBefore)} (kept as it is)';
  }
}
