import 'package:flutter/material.dart';

import '../app_theme.dart';

/// "Easy text" for blog posts — write without HTML tags. HQ turns it into the HTML the sites already show.
///
///   blank line            → new paragraph            ## Heading / ### Smaller heading
///   - item  (or  * item)  → bullet list              1. item → numbered list
///   > text                → quote                    ![words](link) on its own line → picture
///   **bold**   *italic*   [words](link)            one Enter inside a paragraph → line break
///
/// Old posts: [fromHtml] turns simple HTML (p, h1–h3, b/strong, i/em, a, img, ul/ol/li, br, blockquote)
/// back into easy text. Anything else (tables, styles, videos…) → null, and the post stays in HTML mode.
class EasyText {
  // ------------------------------------------------------------------ easy text → blocks

  static List<EasyBlock> blocks(String text) {
    final out = <EasyBlock>[];
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    var para = <String>[];
    void flush() {
      if (para.isNotEmpty) out.add(EasyBlock('p', [para.join('\n')]));
      para = [];
    }

    final img = RegExp(r'^!\[([^\]]*)\]\((\S+?)\)\s*$');
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      final t = l.trim();
      if (t.isEmpty) {
        flush();
      } else if (t.startsWith('### ')) {
        flush();
        out.add(EasyBlock('h3', [t.substring(4).trim()]));
      } else if (t.startsWith('## ') || t.startsWith('# ')) {
        flush();
        out.add(EasyBlock('h2', [t.substring(t.indexOf(' ') + 1).trim()]));
      } else if (img.hasMatch(t)) {
        flush();
        final m = img.firstMatch(t)!;
        out.add(EasyBlock('img', [m.group(2)!, m.group(1)!]));
      } else if (RegExp(r'^[-*] ').hasMatch(t) || RegExp(r'^\d+[.)] ').hasMatch(t)) {
        flush();
        final numbered = RegExp(r'^\d+[.)] ').hasMatch(t);
        final items = <String>[];
        while (i < lines.length) {
          final x = lines[i].trim();
          final m = numbered ? RegExp(r'^\d+[.)] (.*)$').firstMatch(x) : RegExp(r'^[-*] (.*)$').firstMatch(x);
          if (m == null) break;
          items.add(m.group(1)!.trim());
          i++;
        }
        i--;
        out.add(EasyBlock(numbered ? 'ol' : 'ul', items));
      } else if (t.startsWith('> ') || t == '>') {
        flush();
        final q = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          q.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
          i++;
        }
        i--;
        out.add(EasyBlock('quote', [q.join('\n')]));
      } else {
        para.add(t);
      }
    }
    flush();
    return out;
  }

  // ------------------------------------------------------------------ easy text → HTML (what the sites get)

  static String toHtml(String text) {
    final b = StringBuffer(); // no newlines between blocks: intoGEMOLOGY's page turns each one into an extra <br>
    for (final x in blocks(text)) {
      switch (x.kind) {
        case 'p':
          b.write('<p>${_inlineHtml(x.parts[0])}</p>');
        case 'h2':
          b.write('<h2>${_inlineHtml(x.parts[0])}</h2>');
        case 'h3':
          b.write('<h3>${_inlineHtml(x.parts[0])}</h3>');
        case 'img':
          b.write('<img src="${_attr(x.parts[0])}" alt="${_attr(x.parts[1])}">');
        case 'ul' || 'ol':
          b.write('<${x.kind}>${x.parts.map((i) => '<li>${_inlineHtml(i)}</li>').join()}</${x.kind}>');
        case 'quote':
          b.write('<blockquote>${_inlineHtml(x.parts[0])}</blockquote>');
      }
    }
    return b.toString().trim();
  }

  static String _esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  static String _attr(String s) => _esc(s).replaceAll('"', '&quot;');

  /// **bold**, *italic*, [words](link), line breaks — text is escaped first, so typed < > & stay text.
  static String _inlineHtml(String s) {
    var h = _esc(s);
    h = h.replaceAllMapped(RegExp(r'\[([^\]]+)\]\((https?://[^\s)]+|/[^\s)]*|mailto:[^\s)]+)\)'),
        (m) => '<a href="${m[2]!.replaceAll('"', '&quot;')}">${m[1]}</a>');
    h = h.replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => '<strong>${m[1]}</strong>');
    h = h.replaceAllMapped(RegExp(r'(?<![*\w])\*(?!\s)(.+?)(?<!\s)\*(?![*\w])'), (m) => '<em>${m[1]}</em>');
    return h.replaceAll('\n', '<br>');
  }

  // ------------------------------------------------------------------ HTML → easy text (old posts)

  static const _ok = {'p', 'h1', 'h2', 'h3', 'h4', 'b', 'strong', 'i', 'em', 'a', 'img', 'ul', 'ol', 'li', 'br', 'blockquote'};

  /// null = this HTML has things easy text can't hold → edit it in HTML mode instead.
  static String? fromHtml(String html) {
    final h = html.trim();
    if (h.isEmpty) return '';
    // every tag must be a simple one, with no style / class / other attributes (except a href, img src/alt)
    for (final m in RegExp(r'<\s*(/?)\s*([a-zA-Z0-9]+)([^>]*)>').allMatches(h)) {
      final tag = m[2]!.toLowerCase();
      if (!_ok.contains(tag)) return null;
      final attrs = m[3]!.replaceAll('/', '').trim();
      if (attrs.isEmpty) continue;
      final names = RegExp(r'([a-zA-Z-]+)\s*=').allMatches(attrs).map((a) => a[1]!.toLowerCase()).toSet();
      final allowed = tag == 'a' ? {'href', 'target', 'rel'} : tag == 'img' ? {'src', 'alt'} : <String>{};
      if (!allowed.containsAll(names) || names.isEmpty) return null;
    }
    if (!h.startsWith('<')) {
      // plain text without any tags
      return _unesc(h);
    }
    String attr(String tag, String name) =>
        RegExp('$name\\s*=\\s*"([^"]*)"', caseSensitive: false).firstMatch(tag)?.group(1) ??
        RegExp("$name\\s*=\\s*'([^']*)'", caseSensitive: false).firstMatch(tag)?.group(1) ??
        '';
    String inline(String s) {
      var t = s.replaceAll(RegExp(r'\s*\n\s*'), ' ');
      t = t.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
      t = t.replaceAllMapped(RegExp(r'<a\b([^>]*)>(.*?)</a>', caseSensitive: false, dotAll: true),
          (m) => '[${m[2]}](${_unesc(attr(m[1]!, 'href'))})');
      t = t.replaceAllMapped(RegExp(r'<(strong|b)\b[^>]*>(.*?)</\1>', caseSensitive: false, dotAll: true), (m) => '**${m[2]}**');
      t = t.replaceAllMapped(RegExp(r'<(em|i)\b[^>]*>(.*?)</\1>', caseSensitive: false, dotAll: true), (m) => '*${m[2]}*');
      t = t.replaceAll(RegExp(r'<[^>]+>'), '');
      return _unesc(t).trim();
    }

    final out = <String>[];
    final block = RegExp(
        r'<(p|h1|h2|h3|h4|blockquote|ul|ol)\b[^>]*>(.*?)</\1>|(<img\b[^>]*>)',
        caseSensitive: false,
        dotAll: true);
    var last = 0;
    for (final m in block.allMatches(h)) {
      final between = h.substring(last, m.start).replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '').trim();
      if (between.isNotEmpty) {
        if (RegExp(r'<').hasMatch(between)) return null; // loose tags between blocks
        out.add(inline(between));
      }
      last = m.end;
      if (m[3] != null) {
        out.add('![${_unesc(attr(m[3]!, 'alt'))}](${_unesc(attr(m[3]!, 'src'))})');
        continue;
      }
      final tag = m[1]!.toLowerCase();
      final body = m[2]!;
      switch (tag) {
        case 'p':
          // a paragraph holding only a picture
          final onlyImg = RegExp(r'^\s*(<img\b[^>]*>)\s*$', caseSensitive: false).firstMatch(body);
          if (onlyImg != null) {
            out.add('![${_unesc(attr(onlyImg[1]!, 'alt'))}](${_unesc(attr(onlyImg[1]!, 'src'))})');
          } else {
            if (RegExp(r'<img', caseSensitive: false).hasMatch(body)) return null; // picture inside text
            out.add(inline(body));
          }
        case 'h1' || 'h2':
          out.add('## ${inline(body)}');
        case 'h3' || 'h4':
          out.add('### ${inline(body)}');
        case 'blockquote':
          out.add(inline(body).split('\n').map((l) => '> $l').join('\n'));
        case 'ul' || 'ol':
          final items = RegExp(r'<li\b[^>]*>(.*?)</li>', caseSensitive: false, dotAll: true).allMatches(body).toList();
          if (items.isEmpty) return null;
          var n = 0;
          out.add(items.map((i) => tag == 'ul' ? '- ${inline(i[1]!)}' : '${++n}. ${inline(i[1]!)}').join('\n'));
      }
    }
    final rest = h.substring(last).trim();
    if (rest.isNotEmpty) {
      if (rest.contains('<')) return null;
      out.add(_unesc(rest));
    }
    final easy = out.where((s) => s.trim().isNotEmpty).join('\n\n');
    // safety: converting back must give the same blocks — otherwise keep HTML mode
    return easy;
  }

  static String _unesc(String s) => s
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');

  // ------------------------------------------------------------------ preview (how it will look)

  static Widget preview(String text) {
    final kids = <Widget>[];
    for (final x in blocks(text)) {
      switch (x.kind) {
        case 'p':
          kids.add(_rich(x.parts[0], jost(15).copyWith(height: 1.5)));
        case 'h2':
          kids.add(_rich(x.parts[0], jost(22, weight: 600)));
        case 'h3':
          kids.add(_rich(x.parts[0], jost(18, weight: 600)));
        case 'img':
          kids.add(ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.network(x.parts[0],
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Text('Picture doesn\'t load: ${x.parts[0]}', style: jost(12, color: HqColors.bad))),
          ));
        case 'ul' || 'ol':
          var n = 0;
          kids.add(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final i in x.parts)
              Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 22, child: Text(x.kind == 'ul' ? '•' : '${++n}.', style: jost(15))),
                  Expanded(child: _rich(i, jost(15).copyWith(height: 1.5))),
                ]),
              ),
          ]));
        case 'quote':
          kids.add(Container(
            padding: const EdgeInsets.only(left: 12),
            decoration: const BoxDecoration(border: Border(left: BorderSide(color: HqColors.line, width: 3))),
            child: _rich(x.parts[0], jost(15, color: HqColors.muted).copyWith(fontStyle: FontStyle.italic, height: 1.5)),
          ));
      }
      kids.add(const SizedBox(height: 12));
    }
    if (kids.isEmpty) return Text('The preview shows here as you write.', style: jost(13, color: HqColors.muted));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: kids);
  }

  /// **bold**, *italic*, [words](link) as styled text.
  static Widget _rich(String s, TextStyle base) {
    final spans = <TextSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*|(?<![*\w])\*(?!\s)(.+?)(?<!\s)\*(?![*\w])|\[([^\]]+)\]\(([^\s)]+)\)');
    var last = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > last) spans.add(TextSpan(text: s.substring(last, m.start)));
      if (m[1] != null) {
        spans.add(TextSpan(text: m[1], style: const TextStyle(fontWeight: FontWeight.w700)));
      } else if (m[2] != null) {
        spans.add(TextSpan(text: m[2], style: const TextStyle(fontStyle: FontStyle.italic)));
      } else {
        spans.add(TextSpan(
            text: m[3], style: const TextStyle(color: HqColors.accent, decoration: TextDecoration.underline)));
      }
      last = m.end;
    }
    if (last < s.length) spans.add(TextSpan(text: s.substring(last)));
    return Text.rich(TextSpan(style: base, children: spans));
  }
}

class EasyBlock {
  const EasyBlock(this.kind, this.parts);
  final String kind; // p · h2 · h3 · img · ul · ol · quote
  final List<String> parts; // text / items / [link, alt]
}
