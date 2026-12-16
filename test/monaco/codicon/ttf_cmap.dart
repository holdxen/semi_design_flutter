import 'dart:typed_data';

/// Minimal TrueType reader used by the codicon tests and data generator.
///
/// It only parses the tables needed to prove that every mapped code point has
/// a real glyph in `assets/fonts/codicon.ttf` (and to report font statistics).
/// This is intentionally independent of the production Dart mapping.
typedef TtfGlyphMap = Map<int, int>;

/// Parses the Unicode `cmap` subtables and returns `codePoint -> glyphId`.
///
/// Code points mapped to glyph 0 (`.notdef`) are omitted. Format 4 (BMP) and
/// format 12 (full Unicode) subtables are supported; the fonts used here carry
/// both, and the result is the union of all Unicode subtables.
TtfGlyphMap readTtfGlyphMap(Uint8List bytes) {
  final ByteData data = ByteData.sublistView(bytes);
  final int numTables = data.getUint16(4);
  int? cmapOffset;
  for (int i = 0; i < numTables; i++) {
    final int record = 12 + i * 16;
    final String tag = String.fromCharCodes(bytes.sublist(record, record + 4));
    if (tag == 'cmap') {
      cmapOffset = data.getUint32(record + 8);
      break;
    }
  }
  if (cmapOffset == null) {
    throw const FormatException('Font has no cmap table');
  }

  final int numSubtables = data.getUint16(cmapOffset + 2);
  final TtfGlyphMap glyphs = <int, int>{};
  for (int i = 0; i < numSubtables; i++) {
    final int subtable = cmapOffset + 4 + i * 8;
    final int platformId = data.getUint16(subtable);
    final int encodingId = data.getUint16(subtable + 2);
    final int offset = cmapOffset + data.getUint32(subtable + 4);
    final bool isUnicode =
        platformId == 0 ||
        (platformId == 3 && (encodingId == 1 || encodingId == 10));
    if (isUnicode) {
      _readSubtable(data, offset, glyphs);
    }
  }
  glyphs.remove(0);
  return glyphs;
}

/// Code points with a real glyph in the font, in sorted order.
Set<int> readTtfCodepoints(Uint8List bytes) =>
    readTtfGlyphMap(bytes).keys.toSet();

/// Number of glyphs declared by the `maxp` table (includes `.notdef`).
int readTtfNumGlyphs(Uint8List bytes) {
  final ByteData data = ByteData.sublistView(bytes);
  final int numTables = data.getUint16(4);
  for (int i = 0; i < numTables; i++) {
    final int record = 12 + i * 16;
    final String tag = String.fromCharCodes(bytes.sublist(record, record + 4));
    if (tag == 'maxp') {
      final int offset = data.getUint32(record + 8);
      return data.getUint16(offset + 4);
    }
  }
  throw const FormatException('Font has no maxp table');
}

void _readSubtable(ByteData data, int offset, TtfGlyphMap out) {
  final int format = data.getUint16(offset);
  if (format == 4) {
    final int segCountX2 = data.getUint16(offset + 6);
    final int segCount = segCountX2 ~/ 2;
    final int endCodes = offset + 14;
    final int startCodes = endCodes + segCountX2 + 2;
    final int idDeltas = startCodes + segCountX2;
    final int idRangeOffsets = idDeltas + segCountX2;
    for (int segment = 0; segment < segCount; segment++) {
      final int end = data.getUint16(endCodes + segment * 2);
      final int start = data.getUint16(startCodes + segment * 2);
      final int delta = data.getInt16(idDeltas + segment * 2);
      final int rangeOffset = data.getUint16(idRangeOffsets + segment * 2);
      for (
        int codePoint = start;
        codePoint <= end && codePoint != 0xFFFF;
        codePoint++
      ) {
        int glyph;
        if (rangeOffset == 0) {
          glyph = (codePoint + delta) & 0xFFFF;
        } else {
          final int glyphIndexAddress =
              idRangeOffsets +
              segment * 2 +
              rangeOffset +
              (codePoint - start) * 2;
          glyph = data.getUint16(glyphIndexAddress);
          if (glyph != 0) {
            glyph = (glyph + delta) & 0xFFFF;
          }
        }
        if (glyph != 0) {
          out[codePoint] = glyph;
        }
      }
    }
  } else if (format == 12) {
    final int numGroups = data.getUint32(offset + 12);
    for (int group = 0; group < numGroups; group++) {
      final int groupOffset = offset + 16 + group * 12;
      final int start = data.getUint32(groupOffset);
      final int end = data.getUint32(groupOffset + 4);
      final int startGlyph = data.getUint32(groupOffset + 8);
      for (int codePoint = start; codePoint <= end; codePoint++) {
        final int glyph = startGlyph + (codePoint - start);
        if (glyph != 0) {
          out[codePoint] = glyph;
        }
      }
    }
  }
}
