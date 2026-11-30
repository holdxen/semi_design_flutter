// 1:1 replay of editor/contrib/word_highlighter/browser/highlightDecorations.ts.
// Truth: tool/ts2dart/_batch555_truth.cjs -> batch555_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/word_highlighter/browser/highlight_decorations.dart'
    show
        HighlightDecorationsColors,
        ModelDecorationOptions,
        getHighlightDecorationOptions,
        getSelectionHighlightDecorationOptions;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch555_truth.json').readAsStringSync())
        as Map<String, dynamic>);

Map<String, Object?> _norm(ModelDecorationOptions o) => <String, Object?>{
      'description': o.description,
      'className': o.className,
      'stickiness': o.stickiness,
      if (o.overviewRuler != null) 'overviewRuler': o.overviewRuler,
      if (o.minimap != null) 'minimap': o.minimap,
    };

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('highlight options match real TS truth', () {
    expect(_norm(getHighlightDecorationOptions(2)), expected['write']);
    expect(_norm(getHighlightDecorationOptions(0)), expected['text']);
    expect(_norm(getHighlightDecorationOptions(1)), expected['read']);
    expect(_norm(getHighlightDecorationOptions(null)), expected['undefined']);
    expect(_norm(getSelectionHighlightDecorationOptions(false)),
        expected['selection']);
    expect(_norm(getSelectionHighlightDecorationOptions(true)),
        expected['selectionSemantic']);
  });

  test('color and option registration matches real TS truth', () {
    expect(HighlightDecorationsColors.registered, expected['colors']);
    expect(<String>[
      getHighlightDecorationOptions(2).description,
      getHighlightDecorationOptions(0).description,
      getSelectionHighlightDecorationOptions(false).description,
      getSelectionHighlightDecorationOptions(true).description,
      getHighlightDecorationOptions(1).description,
    ], expected['options']);
  });
}
