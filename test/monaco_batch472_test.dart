// 1:1 replay of editorMarkdownCodeBlockRenderer.ts getFontInfo behavior.
// Truth: tool/ts2dart/_batch472_truth.cjs -> batch472_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/config/font_info.dart'
    show FontInfo, FontInfoOptions;
import '../lib/src/monaco/editor/browser/widget/markdown_renderer/browser/editor_markdown_code_block_renderer.dart'
    show EditorMarkdownCodeBlockRenderer, IMarkdownRendererExtraOptions;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch472_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _EditorOptions {
  String get fontFamily => 'Consolas, monospace';
}

class _Config {
  Object getValue(String key) => _EditorOptions();
}

class _Languages {
  String? getLanguageIdByLanguageName(String alias) =>
      alias == 'js' ? 'javascript' : null;
}

class _FontInfoFake extends FontInfo {
  _FontInfoFake()
      : super(FontInfoOptions(
          pixelRatio: 1,
          fontFamily: 'Editor Font',
          fontWeight: '400',
          fontSize: 14,
          fontFeatureSettings: '',
          fontVariationSettings: '',
          lineHeight: 19,
          letterSpacing: 0,
          isMonospace: true,
          typicalHalfwidthCharacterWidth: 8,
          typicalFullwidthCharacterWidth: 16,
          canUseHalfwidthRightwardsArrow: true,
          spaceWidth: 8,
          middotWidth: 8,
          wsmiddotWidth: 8,
          maxDigitWidth: 8,
        ), true);
}

class _EditorFont {
  Object getOption(Object key) => _FontInfoFake();
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };
  final renderer = EditorMarkdownCodeBlockRenderer(_Config(), _Languages());

  test('getFontInfo matches the real TS results', () {
    final Map<String, Object?> actual = <String, Object?>{
      'font_noEditor': <String, Object?>{
        'fontFamily': renderer.getFontInfo(null).fontFamily,
      },
      'font_withEditor': <String, Object?>{
        'fontFamily': renderer.getFontInfo(_EditorFont()).fontFamily,
        'isMonospace': (renderer.getFontInfo(_EditorFont()) as FontInfo).isMonospace,
      },
    };
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
    // renderCodeBlock signature smoke check (options carrier is constructible)
    expect(IMarkdownRendererExtraOptions(context: null).context, isNull);
  });
}
