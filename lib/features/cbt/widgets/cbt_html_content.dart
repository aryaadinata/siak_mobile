import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/api_endpoints.dart';

/// Renderer ringan untuk teks soal/opsi/pembahasan CBT berformat HTML.
/// Mendukung paragraf, baris baru, daftar, bold/italic/underline, entitas HTML,
/// serta gambar inline `<img src="...">` tanpa memungkinkan copy-paste teks.
class CbtHtmlContent extends StatelessWidget {
  final String html;
  final TextStyle? baseStyle;
  final double imageMaxHeight;

  const CbtHtmlContent({
    super.key,
    required this.html,
    this.baseStyle,
    this.imageMaxHeight = 220,
  });

  static String _decodeEntities(String input) {
    var out = input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&ndash;', '–')
        .replaceAll('&mdash;', '—')
        .replaceAll('&times;', '×')
        .replaceAll('&divide;', '÷')
        .replaceAll('&plusmn;', '±')
        .replaceAll('&deg;', '°')
        .replaceAll('&le;', '≤')
        .replaceAll('&ge;', '≥')
        .replaceAll('&ne;', '≠')
        .replaceAll('&sup2;', '²')
        .replaceAll('&sup3;', '³');
    out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1) ?? '');
      if (code == null) return m.group(0) ?? '';
      return String.fromCharCode(code);
    });
    return out;
  }

  static List<String> _extractImageUrls(String rawHtml) {
    final matches = RegExp(r'''<img[^>]+src=["']([^"']+)["']''', caseSensitive: false).allMatches(rawHtml);
    return matches
        .map((m) => (m.group(1) ?? '').trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static String _htmlToCleanText(String rawHtml) {
    var text = rawHtml
        .replaceAll(RegExp(r'<img[^>]*>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</(p|div|h[1-6]|tr)>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '• ')
        .replaceAll(RegExp(r'</li>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    text = _decodeEntities(text);
    text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final style = baseStyle ??
        GoogleFonts.plusJakartaSans(
          fontSize: 14,
          height: 1.55,
          color: const Color(0xFF1E293B),
          fontWeight: FontWeight.w500,
        );

    final inlineImages = _extractImageUrls(html);
    final plainText = _htmlToCleanText(html);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (plainText.isNotEmpty)
          Text(plainText, style: style),
        for (final rawImg in inlineImages) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: imageMaxHeight),
              child: Image.network(
                ApiEndpoints.resolveCbtMediaUrl(rawImg),
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.broken_image_outlined, size: 16, color: Color(0xFF64748B)),
                      SizedBox(width: 6),
                      Text('Gambar tidak dapat dimuat', style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
