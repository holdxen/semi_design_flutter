// 1:1 replay of editor/common/view_model/viewModelDecorations.ts.
// Truth: tool/ts2dart/_batch551_truth.cjs -> batch551_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/config/editor_options.dart'
    show IComputedEditorOptions;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/common/view_model/inline_decorations.dart'
    show IInlineModelDecoration, IViewDecorationsCollection, InlineDecoration;
import '../lib/src/monaco/editor/common/view_model.dart'
    show ViewModelDecoration;
import '../lib/src/monaco/editor/common/view_model/view_model_decorations.dart'
    show IViewModelLines, ViewModelDecorations;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch551_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Options implements IComputedEditorOptions {
  @override
  Object? get(Object id) => null;
}

class _Config {
  final IComputedEditorOptions options = _Options();
}

class _Lines implements IViewModelLines {
  @override
  List<IInlineModelDecoration> getDecorationsInRange(
    Range viewRange,
    int editorId,
    bool filterValidationDecorations,
    bool filterFontDecorations,
    bool onlyMinimapDecorations,
    bool onlyMarginDecorations,
  ) =>
      <IInlineModelDecoration>[];

  @override
  int getViewLineMinColumn(int lineNumber) => 1;

  @override
  int getViewLineMaxColumn(int lineNumber) => 10 + lineNumber;
}

class _Computer {
  _Computer(this.events);
  final List<Object?> events;
  IViewDecorationsCollection getDecorations(
    Range range,
    bool minimap,
    bool margin,
  ) {
    events.add(<Object?>['getDecorations', range.startLineNumber, minimap, margin]);
    return IViewDecorationsCollection(
        <ViewModelDecoration>[], <List<InlineDecoration>>[], <bool>[]);
  }
  void reset() => events.add('reset');
  void onModelDecorationsChanged() => events.add('onModelDecorationsChanged');
  void onLineMappingChanged() => events.add('onLineMappingChanged');
}

Object? _norm(Object? value) {
  if (value is IViewDecorationsCollection) {
    return <String, Object?>{
      'decorations': value.decorations,
      'inlineDecorations': value.inlineDecorations,
    };
  }
  if (value is List) return value.map(_norm).toList();
  return value;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('ViewModelDecorations matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final _Computer computer = _Computer(events);
    final ViewModelDecorations v = ViewModelDecorations(
      7,
      const <String, Object>{},
      _Config(),
      _Lines(),
      const <String, Object>{},
      computer,
    );

    expect(_norm(v.getMinimapDecorationsInRange(Range(1, 1, 1, 5))),
        expected['minimap']);

    events.clear();
    expect(_norm(v.getDecorationsViewportData(Range(2, 1, 2, 9)).decorations),
        expected['first']);
    expect(events, expected['cacheEvents']);

    events.clear();
    expect(_norm(v.getDecorationsViewportData(Range(2, 1, 2, 9)).decorations),
        expected['cached']);
    expect(events, expected['cachedEvents']);

    events.clear();
    v.onModelDecorationsChanged();
    expect(events, expected['modelChanged']);

    events.clear();
    v.onLineMappingChanged();
    expect(events, expected['mappingChanged']);

    events.clear();
    expect(_norm(v.getDecorationsOnLine(3, true, false)), expected['onLine']);
    expect(events, expected['onLineEvents']);

    events.clear();
    v.reset();
    expect(events, expected['reset']);

    events.clear();
    v.dispose();
    expect(events, expected['dispose']);
  });
}
