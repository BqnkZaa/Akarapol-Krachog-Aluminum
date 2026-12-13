import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class PdfFontBundle {
  final pw.Font regular;
  final pw.Font bold;
  final Set<int> supportedRunes;

  const PdfFontBundle({
    required this.regular,
    required this.bold,
    this.supportedRunes = const <int>{},
  });

  pw.ThemeData get theme => pw.ThemeData.withFont(
        base: regular,
        bold: bold,
        italic: regular,
        boldItalic: bold,
      );

  /// Sanitizes user/dynamic text against the loaded font cmap so unsupported
  /// Unicode symbols or pasted emojis never render X-box placeholders or log
  /// missing-glyph warnings.
  String sanitize(String input) =>
      PdfFonts.sanitizeText(input, supportedRunes: supportedRunes);
}

class PdfFonts {
  PdfFonts._();

  static PdfFontBundle? _cached;

  static const Map<int, String> _symbolFallbacks = <int, String>{
    0x00A0: ' ', // NBSP
    0x2002: ' ', // EN SPACE
    0x2003: ' ', // EM SPACE
    0x2009: ' ', // THIN SPACE
    0x202F: ' ', // NARROW NBSP
    0x3000: ' ', // IDEOGRAPHIC SPACE
    0x2010: '-', // HYPHEN
    0x2011: '-', // NON-BREAKING HYPHEN
    0x2012: '-', // FIGURE DASH
    0x2013: '-', // EN DASH (used only if font lacks it)
    0x2014: '-', // EM DASH
    0x2015: '-', // HORIZONTAL BAR
    0x2212: '-', // MINUS SIGN
    0x2018: "'", // LEFT SINGLE QUOTE
    0x2019: "'", // RIGHT SINGLE QUOTE
    0x201C: '"', // LEFT DOUBLE QUOTE
    0x201D: '"', // RIGHT DOUBLE QUOTE
    0x2026: '...', // HORIZONTAL ELLIPSIS
    0x2190: '<-', // LEFT ARROW
    0x2192: '->', // RIGHT ARROW
    0x2194: '<->', // LEFT-RIGHT ARROW
    0x21D2: '=>', // RIGHTWARDS DOUBLE ARROW
    0x2260: '!=', // NOT EQUAL
    0x2264: '<=', // LESS-THAN OR EQUAL
    0x2265: '>=', // GREATER-THAN OR EQUAL
    0x2248: '~', // ALMOST EQUAL
    0x00B1: '+/-', // PLUS-MINUS
    0x00F7: '/', // DIVISION SIGN
    0x00B2: '2', // SUPERSCRIPT TWO
    0x00B3: '3', // SUPERSCRIPT THREE
    0x2713: '/', // CHECK MARK
    0x2714: '/', // HEAVY CHECK MARK
    0x2705: '[x]', // WHITE HEAVY CHECK MARK
    0x2611: '[x]', // BALLOT BOX WITH CHECK
    0x2610: '[ ]', // BALLOT BOX
    0x2715: 'x', // MULTIPLICATION X
    0x2716: 'x', // HEAVY MULTIPLICATION X
    0x2717: 'x', // BALLOT X
    0x2718: 'x', // HEAVY BALLOT X
    0x274C: 'x', // CROSS MARK
    0x2605: '*', // BLACK STAR
    0x2606: '*', // WHITE STAR
    0x2B50: '*', // WHITE MEDIUM STAR
    0x25AA: '•', // BLACK SMALL SQUARE
    0x25AB: '•', // WHITE SMALL SQUARE
    0x25B8: '-', // BLACK RIGHT-POINTING SMALL TRIANGLE
    0x25B9: '-', // WHITE RIGHT-POINTING SMALL TRIANGLE
    0x25C6: '•', // BLACK DIAMOND
    0x25C7: '•', // WHITE DIAMOND
    0x25CF: '•', // BLACK CIRCLE
    0x25CB: '•', // WHITE CIRCLE
    0x2023: '•', // TRIANGULAR BULLET
    0x2043: '-', // HYPHEN BULLET
  };

  static bool _isInvisibleControl(int rune) {
    if (rune == 0xFEFF ||
        rune == 0xFE0E ||
        rune == 0xFE0F ||
        rune == 0x200B ||
        rune == 0x200C ||
        rune == 0x200D ||
        rune == 0x2060 ||
        rune == 0x00AD) {
      return true;
    }
    if (rune < 0x20 && rune != 0x0A && rune != 0x0D && rune != 0x09) {
      return true;
    }
    return rune == 0x7F;
  }

  /// Replaces or drops runes unsupported by the active Sarabun TTF font so
  /// PDF rendering never draws X-box placeholders or logs font fallback errors.
  static String sanitizeText(String input, {Set<int>? supportedRunes}) {
    if (input.isEmpty) return input;
    final cmap = (supportedRunes != null && supportedRunes.isNotEmpty)
        ? supportedRunes
        : _cached?.supportedRunes;
    final buf = StringBuffer();
    for (final rune in input.runes) {
      if (rune == 0x0D) continue; // normalize CRLF / CR
      if (rune == 0x0A) {
        buf.write('\n');
        continue;
      }
      if (rune == 0x09) {
        buf.write('  ');
        continue;
      }
      if (_isInvisibleControl(rune)) continue;
      if (cmap != null && cmap.isNotEmpty) {
        if (cmap.contains(rune)) {
          buf.writeCharCode(rune);
          continue;
        }
        final fb = _symbolFallbacks[rune];
        if (fb != null) {
          for (final fbRune in fb.runes) {
            if (cmap.contains(fbRune)) {
              buf.writeCharCode(fbRune);
            } else {
              buf.write('-');
            }
          }
          continue;
        }
        // Unsupported symbol / emoji -> skip cleanly without X-box placeholder
        continue;
      } else {
        // Fallback when called without loaded cmap: allow ASCII + Thai + Latin-1
        final fb = _symbolFallbacks[rune];
        if (fb != null) {
          buf.write(fb);
        } else if ((rune >= 0x20 && rune <= 0x7E) ||
            (rune >= 0x0E00 && rune <= 0x0E7F) ||
            rune == 0x00B0 ||
            rune == 0x00B7 ||
            rune == 0x00D7 ||
            rune == 0x2013 ||
            rune == 0x2014 ||
            rune == 0x2022) {
          buf.writeCharCode(rune);
        }
      }
    }
    return buf.toString();
  }

  /// Splits multi-line and ultra-long single-line text into bounded line chunks
  /// suitable for top-level [pw.MultiPage] children, preventing zero-progress
  /// page-break loops or `Widget won't fit into the page` crashes.
  static List<String> splitLinesForMultiPage(
    String rawText, {
    Set<int>? supportedRunes,
    int maxCharsPerChunk = 450,
    bool preserveEmptyLines = false,
  }) {
    final sanitized = sanitizeText(rawText, supportedRunes: supportedRunes);
    if (sanitized.isEmpty) return const <String>[];

    final out = <String>[];
    final rawLines = sanitized.split('\n');
    for (final rawLine in rawLines) {
      if (rawLine.isEmpty) {
        if (preserveEmptyLines) out.add('');
        continue;
      }
      if (rawLine.length <= maxCharsPerChunk) {
        out.add(rawLine);
        continue;
      }
      var start = 0;
      while (start < rawLine.length) {
        var end = start + maxCharsPerChunk;
        if (end >= rawLine.length) {
          out.add(rawLine.substring(start));
          break;
        }
        // Prefer breaking on whitespace when present in the back half of chunk
        final lastSpace = rawLine.lastIndexOf(' ', end);
        if (lastSpace > start + (maxCharsPerChunk ~/ 2)) {
          end = lastSpace;
        }
        out.add(rawLine.substring(start, end).trimRight());
        start = end;
        while (start < rawLine.length && rawLine.codeUnitAt(start) == 0x20) {
          start++;
        }
      }
    }
    return out;
  }

  /// Fully validates image [bytes] through the exact PDF image decode pipeline
  /// (full PNG/non-JPEG pixel decode via `im.decodeImage` and JPEG header check)
  /// inside `try/catch` before returning a [pw.MemoryImage], preventing corrupt
  /// user images from crashing `doc.save()`.
  static pw.MemoryImage? tryDecodeMemoryImage(Uint8List bytes) {
    if (bytes.isEmpty) return null;
    try {
      final probeDoc = PdfDocument(compress: false);
      final decoded = PdfImage.file(probeDoc, bytes: bytes);
      if (decoded.width <= 0 || decoded.height <= 0) return null;
      final mem = pw.MemoryImage(bytes);
      if ((mem.width ?? 0) <= 0 || (mem.height ?? 0) <= 0) return null;
      return mem;
    } catch (_) {
      return null;
    }
  }

  /// Loads and validates a local file or Flutter bundled asset image cleanly.
  /// Strips leading `/` from `/assets/...` paths and slices [ByteData] safely
  /// with `(offsetInBytes, lengthInBytes)`.
  static Future<pw.MemoryImage?> loadSafeImage(String rawPath) async {
    var clean = rawPath.trim();
    if (clean.isEmpty) return null;
    if (clean.startsWith('/assets/')) {
      clean = clean.substring(1);
    }
    try {
      // 0. Base64 raster data URI (custom hardware / pattern / logo photo)
      if (clean.startsWith('data:image/') && clean.contains(';base64,')) {
        final b64 = clean.substring(clean.indexOf(';base64,') + 8);
        return tryDecodeMemoryImage(base64Decode(b64));
      }
      // 1. Direct filesystem file (custom user upload or headless test CWD)
      final file = File(clean);
      if (file.existsSync()) {
        return tryDecodeMemoryImage(file.readAsBytesSync());
      }
      // 2. Flutter bundled asset (Android / iOS / Web / widget tests)
      if (clean.startsWith('assets/')) {
        final bd = await rootBundle.load(clean);
        final bytes = bd.buffer.asUint8List(
          bd.offsetInBytes,
          bd.lengthInBytes,
        );
        return tryDecodeMemoryImage(bytes);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static Future<PdfFontBundle> load({String? testFontsDir}) async {
    if (_cached != null) return _cached!;

    final regBytes = _normalizeByteData(
      await _loadFontBytes(
        'assets/fonts/Sarabun-Regular.ttf',
        testFontsDir,
      ),
    );
    final boldBytes = _normalizeByteData(
      await _loadFontBytes(
        'assets/fonts/Sarabun-Bold.ttf',
        testFontsDir,
      ),
    );

    final supportedRunes = <int>{};
    try {
      final regParser = TtfParser(regBytes);
      final boldParser = TtfParser(boldBytes);
      for (final entry in regParser.charToGlyphIndexMap.entries) {
        if (entry.value != 0 &&
            (boldParser.charToGlyphIndexMap[entry.key] ?? 0) != 0) {
          supportedRunes.add(entry.key);
        }
      }
    } catch (_) {
      // Fall back to empty set (sanitizeText uses safe built-in range rules)
    }

    _cached = PdfFontBundle(
      regular: pw.Font.ttf(regBytes),
      bold: pw.Font.ttf(boldBytes),
      supportedRunes: Set<int>.unmodifiable(supportedRunes),
    );
    return _cached!;
  }

  static ByteData _normalizeByteData(ByteData data) {
    if (data.offsetInBytes == 0 &&
        data.lengthInBytes == data.buffer.lengthInBytes) {
      return data;
    }
    final copy = Uint8List.fromList(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    return ByteData.sublistView(copy);
  }

  static Future<ByteData> _loadFontBytes(
    String assetPath,
    String? testFontsDir,
  ) async {
    if (testFontsDir != null) {
      final fileName = assetPath.split('/').last;
      final bytes = await File('$testFontsDir/$fileName').readAsBytes();
      return ByteData.sublistView(bytes);
    }
    try {
      return await rootBundle.load(assetPath);
    } catch (_) {
      final localFile = File(assetPath);
      if (localFile.existsSync()) {
        final bytes = await localFile.readAsBytes();
        return ByteData.sublistView(bytes);
      }
      rethrow;
    }
  }
}
