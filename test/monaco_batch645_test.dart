// 1:1 replay of inspectTokens.ts pure helpers.
// Truth: tool/ts2dart/_batch645_truth.cjs -> batch645_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/color.dart'
    show Color, ColorFormatCSS, RGBA;
import 'package:semi_design_flutter/src/monaco/editor/standalone/browser/inspect_tokens/inspect_tokens.dart'
    show
        ILanguageIdCodec,
        decodeMetadata,
        fontStyleToString,
        renderTokenText,
        tokenTypeToString;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch645_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

class _Codec implements ILanguageIdCodec {
  @override
  int encodeLanguageId(String languageId) => 0;
  @override
  String decodeLanguageId(int languageId) => 'lang$languageId';
}

void main() {
  group('inspectTokens.ts (1:1 truth replay)', () {
    test('renderTokenText', () {
      for (final String name in <String>[
        'plain', 'tabs', 'spaces', 'mixed', 'empty', 'unicode'
      ]) {
        final String input = <String>[
          'abc', 'a\tb', 'a b', '\t x \t', '', 'é中'
        ][<String>['plain', 'tabs', 'spaces', 'mixed', 'empty', 'unicode'].indexOf(name)];
        expect(renderTokenText(input), _t['render:$name'], reason: name);
      }
    });

    test('tokenTypeToString', () {
      for (final String entry in <String>[
        'Other', 'Comment', 'String', 'RegEx', 'unknown'
      ]) {
        final int value = <int>[0, 1, 2, 3, 9][<String>[
          'Other', 'Comment', 'String', 'RegEx', 'unknown'
        ].indexOf(entry)];
        expect(tokenTypeToString(value), _t['tokType:$entry'], reason: entry);
      }
    });

    test('fontStyleToString', () {
      final Map<String, int> values = <String, int>{
        'none': 0,
        'italic': 1,
        'bold': 2,
        'underline': 4,
        'strikethrough': 8,
        'all': 15,
        'italic+bold': 3,
      };
      for (final String entry in values.keys) {
        expect(fontStyleToString(values[entry]!), _t['fontStyle:$entry'],
            reason: entry);
      }
    });

    test('decodeMetadata bit decoding', () {
      final List<Color?> colorMap = <Color?>[
        Color(RGBA(0, 0, 0)),
        Color(RGBA(255, 0, 0)),
        Color(RGBA(0, 255, 0)),
        Color(RGBA(0, 0, 255)),
      ];
      final int metadata = 2 | (1 << 8) | (2 << 11) | (1 << 15) | (2 << 24);
      final dynamic decoded = decodeMetadata(metadata, _Codec(), colorMap);
      expect(decoded.languageId, _t['decode:languageId']);
      expect(decoded.tokenType, _t['decode:tokenType']);
      expect(decoded.fontStyle, _t['decode:fontStyle']);
      expect(ColorFormatCSS.formatHex(decoded.foreground as Color).toUpperCase(),
          (_t['decode:foreground'] as String).toUpperCase());
      expect(ColorFormatCSS.formatHex(decoded.background as Color).toUpperCase(),
          (_t['decode:background'] as String).toUpperCase());
    });
  });
}
