// 1:1 replay of tokenizationFontDecorationsProvider.ts.
// Truth: tool/ts2dart/_batch636_truth.cjs -> batch636_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Emitter;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/offset_range.dart'
    show OffsetRange;
import 'package:semi_design_flutter/src/monaco/editor/common/model/decoration_provider.dart'
    show LineFontChangingDecoration, LineHeightChangingDecoration;
import 'package:semi_design_flutter/src/monaco/editor/common/model/tokens/annotations.dart'
    show IAnnotationUpdate;
import 'package:semi_design_flutter/src/monaco/editor/common/model/tokens/tokenization_font_decorations_provider.dart'
    show
        FontTokenAnnotation,
        FontTokensChangedEventForProvider,
        FontTokensChangeForProvider,
        TextModelForProvider,
        TokenizationFontDecorationProvider,
        TokenizationTextModelPartForProvider;

const String _text = 'abcdefghij\nklmnopqrst';

class _Model implements TextModelForProvider {
  @override
  Position getPositionAt(int offset) {
    int line = 1;
    int column = 1;
    for (int i = 0; i < offset && i < _text.length; i++) {
      if (_text.codeUnitAt(i) == 10) {
        line++;
        column = 1;
      } else {
        column++;
      }
    }
    return Position(line, column);
  }

  @override
  int getOffsetAt(Position position) {
    final List<String> lines = _text.split('\n');
    int offset = 0;
    for (int line = 1; line < position.lineNumber; line++) {
      offset += lines[line - 1].length + 1;
    }
    return offset + position.column - 1;
  }

  @override
  int getLineMaxColumn(int lineNumber) => _text.split('\n')[lineNumber - 1].length + 1;

  @override
  int getLineCount() => 2;
}

class _Part implements TokenizationTextModelPartForProvider {
  final Emitter<FontTokensChangedEventForProvider> _emitter =
      Emitter<FontTokensChangedEventForProvider>();
  @override
  get onDidChangeFontTokens => _emitter.event;
  void fire(FontTokensChangedEventForProvider e) => _emitter.fire(e);
}

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch636_truth.json').readAsStringSync())
        as Map<String, dynamic>;

List<Object?> _t(int i) => (_truth['cases'] as List)[i] as List<Object?>;

Object? _canon(Object? value) {
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> e in value.entries)
        if (e.value != null) e.key as String: _canon(e.value),
    };
  }
  if (value is List) return value.map(_canon).toList();
  return value;
}

void main() {
  final _Model model = _Model();
  final _Part part = _Part();
  final TokenizationFontDecorationProvider provider =
      TokenizationFontDecorationProvider(model, part);
  final List<Object?> lineHeightEvents = <Object?>[];
  final List<Object?> fontEvents = <Object?>[];
  provider.onDidChangeLineHeight(
      (Set<LineHeightChangingDecoration> set) => lineHeightEvents.add(set
          .map((LineHeightChangingDecoration d) =>
              <Object?>[d.decorationId, d.lineNumber, d.lineHeight])
          .toList()
        ..sort((Object? a, Object? b) =>
            (a as List).first.toString().compareTo((b as List).first))));
  provider.onDidChangeFont((Set<LineFontChangingDecoration> set) =>
      fontEvents.add(set
          .map((LineFontChangingDecoration d) =>
              <Object?>[d.decorationId, d.lineNumber])
          .toList()
        ..sort((Object? a, Object? b) =>
            (a as List).first.toString().compareTo((b as List).first))));

  group('tokenizationFontDecorationsProvider.ts (1:1 truth replay)', () {
    test('fire', () {
      part.fire(FontTokensChangedEventForProvider(
        FontTokensChangeForProvider(<IAnnotationUpdate<Map<String, dynamic>>>[
          IAnnotationUpdate<Map<String, dynamic>>(
            OffsetRange(2, 5),
            <String, dynamic>{
              'fontFamily': 'mono',
              'fontSizeMultiplier': 0,
              'lineHeightMultiplier': 1.5,
            },
          ),
          IAnnotationUpdate<Map<String, dynamic>>(
            OffsetRange(12, 16),
            <String, dynamic>{
              'fontFamily': '',
              'fontSizeMultiplier': 1.2,
              'lineHeightMultiplier': 0,
            },
          ),
        ]),
      ));
      expect(jsonEncode(lineHeightEvents), jsonEncode(_t(0)[1]));
      expect(jsonEncode(fontEvents), jsonEncode(_t(0)[2]));
    });

    test('decorations', () {
      final Object? actual = provider
          .getDecorationsInRange(Range(1, 1, 2, 11))
          .map((Object? d) {
        final dynamic dec = d;
        return <String, Object?>{
          'id': dec.id,
          'range': <Object?>[
            dec.range.startLineNumber,
            dec.range.startColumn,
            dec.range.endLineNumber,
            dec.range.endColumn,
          ],
          'opts': _canon(dec.options),
        };
      }).toList();
      expect(jsonEncode(actual), jsonEncode(_canon(_t(1)[1])));
    });

    test('all', () {
      final Object? actual = provider.getAllDecorations().map((Object? d) {
        final dynamic dec = d;
        return <String, Object?>{
          'id': dec.id,
          'range': <Object?>[
            dec.range.startLineNumber,
            dec.range.startColumn,
            dec.range.endLineNumber,
            dec.range.endColumn,
          ],
        };
      }).toList();
      expect(jsonEncode(actual), jsonEncode(_t(2)[1]));
    });

    test('filtered', () {
      final Object? actual = provider
          .getDecorationsInRange(Range(1, 1, 2, 11), 0, false, true)
          .map((Object? d) => (d as dynamic).id)
          .toList();
      expect(jsonEncode(actual), jsonEncode(_t(3)[1]));
    });
  });
}
