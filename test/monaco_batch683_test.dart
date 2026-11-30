// 1:1 replay of indentGuides.ts: disabled rendering, indentation guides,
// active indentation, bracket guides and wrapping-based cutoff.
// Truth: _batch683_truth.cjs -> batch683_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/view_parts/indent_guides/indent_guides.dart'
    show IndentGuidesOverlay;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_guides.dart'
    show IndentGuide;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch683_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = _loadTruth();

Map<String, Object?> _loadTruth() {
  final Map<String, Object?> t = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    t[entry[0] as String] = entry[1];
  }
  return t;
}

class _WrappingInfo {
  _WrappingInfo(this.wrappingColumn);
  final int wrappingColumn;
}

class _FontInfo {
  int get spaceWidth => 7;
  int get typicalHalfwidthCharacterWidth => 7;
}

class _Guides {
  _Guides(this.indentation, this.bracketPairs, this.highlightActiveIndentation,
      this.bracketPairsHorizontal, this.highlightActiveBracketPair);
  final bool indentation;
  final Object? bracketPairs;
  final Object? highlightActiveIndentation;
  final Object? bracketPairsHorizontal;
  final Object? highlightActiveBracketPair;
}

class _VisibleRange {
  _VisibleRange(this.startLineNumber, this.endLineNumber);
  final int startLineNumber;
  final int endLineNumber;
}

class _Options {
  _Options(Map<String, Object?> values) : _values = values;
  final Map<String, Object?> _values;
  Object? get(String key) => _values[key];
}

class _Configuration {
  _Configuration(Map<String, Object?> values)
      : options = _Options(values);
  final _Options options;
}

class _ViewModel {
  _ViewModel({
    required this.indentGuides,
    required this.bracketGuides,
    required this.activeIndent,
    required this.indentSize,
  });
  final List<int> indentGuides;
  final List<List<IndentGuide>>? bracketGuides;
  final Map<String, int>? activeIndent;
  final int indentSize;

  int getLineCount() => 20;
  List<int> getLinesIndentGuides(int start, int end) => indentGuides;
  List<List<IndentGuide>>? getBracketGuidesInRangeByLine(int start, int end,
          Position? position, Map<String, Object?> options) =>
      bracketGuides;
  Map<String, int> getActiveIndentGuide(
          int lineNumber, int start, int end) =>
      activeIndent ?? <String, int>{
        'startLineNumber': 0,
        'endLineNumber': 0,
        'indent': 0,
      };
  _ModelOptions get model => _ModelOptions(indentSize);
}

class _IndentSize {
  _IndentSize(this.indentSize);
  final int indentSize;
}

class _ModelOptions {
  _ModelOptions(this.indentSize);
  final int indentSize;
  Object getOptions() => _IndentSize(indentSize);
}

class _Selection {
  _Selection(this.position);
  final Position position;
  Position getPosition() => position;
}

class _CursorEvent {
  _CursorEvent(this.selections);
  final List<Object?> selections;
}

class _Context {
  _Configuration get configuration => _Configuration(<String, Object?>{
        'wrappingInfo': _WrappingInfo(_wrappingColumn),
        'fontInfo': _FontInfo(),
        'guides': _Guides(
          _guides['indentation'] as bool,
          _guides['bracketPairs'],
          _guides['highlightActiveIndentation'],
          _guides['bracketPairsHorizontal'],
          _guides['highlightActiveBracketPair'],
        ),
      });
  _ViewModel get viewModel => _ViewModel(
        indentGuides: _indentGuides,
        bracketGuides: _bracketGuides,
        activeIndent: _activeIndent,
        indentSize: 4,
      );

  List<int> _indentGuides = <int>[];
  List<List<IndentGuide>>? _bracketGuides;
  Map<String, int>? _activeIndent;
  int _wrappingColumn = -1;
  Map<String, Object?> _guides = <String, Object?>{
    'indentation': true,
    'bracketPairs': false,
    'highlightActiveIndentation': false,
  };

  void addEventHandler(Object handler) {}
  void removeEventHandler(Object handler) {}
}

class _Range {
  _Range(this.left);
  final num left;
}

class _RenderContext {
  _RenderContext(this.start, this.end, this.scrollWidth);
  final int start;
  final int end;
  final num scrollWidth;
  Object get visibleRange => _VisibleRange(start, end);
  _Range? visibleRangeForPosition(Position position) =>
      _Range((position.column - 1) * 7);
}

List<String> render({
  List<int> indentGuides = const <int>[],
  List<List<IndentGuide>>? bracketGuides,
  Map<String, int>? activeIndent,
  int wrappingColumn = -1,
  Map<String, Object?>? guides,
  Position? cursor,
}) {
  final _Context context = _Context()
    .._indentGuides = indentGuides
    .._bracketGuides = bracketGuides
    .._activeIndent = activeIndent
    .._wrappingColumn = wrappingColumn
    .._guides = guides ?? <String, Object?>{
      'indentation': true,
      'bracketPairs': false,
      'highlightActiveIndentation': false,
    };
  final IndentGuidesOverlay overlay = IndentGuidesOverlay(context);
  if (cursor != null) {
    overlay.onCursorStateChanged(_CursorEvent(<Object?>[_Selection(cursor)]));
  }
  final _RenderContext ctx = _RenderContext(1, 5, 1000);
  overlay.prepareRender(ctx);
  final List<String> lines = <String>[];
  for (int line = 1; line <= 5; line++) {
    lines.add(overlay.render(1, line));
  }
  overlay.dispose();
  return lines;
}

void main() {
  test('disabled', () {
    expect(render(guides: <String, Object?>{
      'indentation': false,
      'bracketPairs': false,
    }), equals(_t['disabled']));
  });

  test('basic indentation guides', () {
    expect(render(indentGuides: <int>[1, 2, 1, 0, 1]), equals(_t['basicIndent']));
  });

  test('active indentation', () {
    expect(
        render(
            indentGuides: <int>[1, 2, 2, 2, 1],
            activeIndent: <String, int>{
              'startLineNumber': 2,
              'endLineNumber': 4,
              'indent': 2,
            },
            cursor: Position(3, 1)),
        equals(_t['activeIndent']));
  });

  test('bracket guides', () {
    expect(
        render(
            indentGuides: <int>[1, 1, 1, 1, 1],
            bracketGuides: <List<IndentGuide>>[
              <IndentGuide>[
                IndentGuide(9, -1, 'bracket', null, -1, -1),
              ],
              <IndentGuide>[],
              <IndentGuide>[],
              <IndentGuide>[],
              <IndentGuide>[],
              <IndentGuide>[],
            ],
            guides: <String, Object?>{
              'indentation': true,
              'bracketPairs': true,
              'highlightActiveIndentation': false,
              'bracketPairsHorizontal': false,
            }),
        equals(_t['bracketGuides']));
  });

  test('wrapping-based cutoff', () {
    expect(
        render(indentGuides: <int>[1, 2, 3, 4, 5], wrappingColumn: 2),
        equals(_t['maxIndentLeft']));
  });
}
