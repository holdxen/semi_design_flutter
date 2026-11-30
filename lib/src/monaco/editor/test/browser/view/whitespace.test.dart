// 1:1 replay of whitespace.test.ts.
// Truth: tool/ts2dart/_batch642_truth.cjs -> batch642_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:semi_design_flutter/src/monaco/editor/browser/view/rendering_context.dart'
    show HorizontalPosition, IViewLayoutForRenderingContext, IViewLines, RenderingContext;
import 'package:semi_design_flutter/src/monaco/editor/browser/view_parts/whitespace/whitespace.dart'
    show
        IWhitespaceConfiguration,
        IWhitespaceEditorOptions,
        IWhitespaceViewContext,
        WhitespaceOverlay;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model.dart'
    show Viewport;
import 'package:semi_design_flutter/src/monaco/editor/common/view_layout/view_lines_viewport_data.dart'
    show
        IPartialViewLinesViewportData,
        IViewModelForViewportData,
        ViewportData;
import 'package:semi_design_flutter/src/monaco/editor/common/view_event_handler.dart'
    show ViewEventHandler;

final List<Object?> _cases =
    ((jsonDecode(File('tool/ts2dart/batch642_truth.json').readAsStringSync())
            as Map<String, dynamic>)['cases'] as List)
        .cast<Object?>();
List<Object?> _c(int i) => (_cases[i] as List).cast<Object?>();

class _Options implements IWhitespaceEditorOptions {
  _Options(this._values);
  final Map<int, Object?> _values;
  @override
  Object? get(Object id) => _values[id as int];
}

class _Configuration implements IWhitespaceConfiguration {
  _Configuration(this.options);
  @override
  final IWhitespaceEditorOptions options;
  @override
  bool hasChanged(Object id) => false;
}

class _LineData {
  _LineData(this.content, this.minColumn, this.maxColumn,
      this.continuesWithWrappedLine);
  final String content;
  final int minColumn;
  final int maxColumn;
  final bool continuesWithWrappedLine;
}

class _Model implements IViewModelForViewportData {
  _Model(this._lines);
  final List<String> _lines;

  @override
  int getLineMinColumn(int lineNumber) => 1;
  @override
  int getLineMaxColumn(int lineNumber) =>
      (_lines[lineNumber - 1]).length + 1;
  @override
  Object getViewportViewLineRenderingData(Range visibleRange, int lineNumber) =>
      _lineData(lineNumber);
  Object getViewLineRenderingData(int lineNumber) => _lineData(lineNumber);
  @override
  bool getViewLineContinuesWithWrappedLine(int lineNumber) => false;
  @override
  List<Object> getDecorationsInViewport(Range visibleRange) => <Object>[];

  _LineData _lineData(int lineNumber) => _LineData(
      _lines[lineNumber - 1], 1, _lines[lineNumber - 1].length + 1, false);
}

class _Context implements IWhitespaceViewContext {
  _Context(this.configuration, this.viewModel);
  @override
  final IWhitespaceConfiguration configuration;
  @override
  final Object viewModel;
  @override
  Object get theme => _Theme();
  @override
  void addEventHandler(ViewEventHandler eventHandler) {}
  @override
  void removeEventHandler(ViewEventHandler eventHandler) {}
}

class _FontInfo {
  num get spaceWidth => 7;
  num get middotWidth => 7;
  num get wsmiddotWidth => 7;
  bool get canUseHalfwidthRightwardsArrow => false;
}

class _Theme {
  Object getColor(String id) => '[object Object]';
}

class _Layout implements IViewLayoutForRenderingContext {
  @override
  num getScrollWidth() => 0;
  @override
  num getScrollHeight() => 0;
  @override
  Viewport getCurrentViewport() => Viewport(0, 0, 0, 0);
  @override
  num getVerticalOffsetForLineNumber(int lineNumber, [bool? includeViewZones]) =>
      (lineNumber - 1) * 19;
  @override
  num getVerticalOffsetAfterLineNumber(int lineNumber,
          [bool? includeViewZones]) =>
      lineNumber * 19;
  @override
  num getLineHeightForLineNumber(int lineNumber) => 19;
}

class _ViewLines implements IViewLines {
  @override
  HorizontalPosition? visibleRangeForPosition(Position position, [bool? above]) =>
      HorizontalPosition(false, 0);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Map<String, Object?> _project(String html) => <String, Object?>{
      'svgs': RegExp(r'<svg').allMatches(html).length,
      'shapes': RegExp(r'<(?:path|circle|rect|line)\b')
          .allMatches(html.substring(
            0,
            html.contains('<svg') ? html.length : 0,
          ))
          .length,
      'paths': RegExp(r'<path\b').allMatches(html).length,
      'glyphs': RegExp(r'\bM\b').allMatches(html).length,
      'markers': RegExp(r'class="mwh"').allMatches(html).length,
      'inner': html.trim(),
    };

List<String> _render(List<String> lines,
    [Map<int, Object?> extra = const <int, Object?>{},
    List<Selection> selections = const <Selection>[]]) {
  final Map<int, Object?> values = <int, Object?>{
    EditorOption.lineHeight: 19,
    EditorOption.renderWhitespace: 'all',
    EditorOption.experimentalWhitespaceRendering: 'svg',
    EditorOption.fontInfo: _FontInfo(),
    EditorOption.stopRenderingLineAfter: -1,
    ...extra,
  };
  final _Model model = _Model(lines);
  final _Context context = _Context(
      _Configuration(_Options(values)), model);
  final WhitespaceOverlay overlay = WhitespaceOverlay(context);
  final ViewportData viewportData = ViewportData(
    selections,
    IPartialViewLinesViewportData(
      startLineNumber: 1,
      endLineNumber: lines.length,
      relativeVerticalOffset:
          List<num>.generate(lines.length, (int i) => i * 19),
      bigNumbersDelta: 0,
      lineHeight: 19,
    ),
    <Object>[],
    model,
  );
  overlay.onCursorStateChanged(<Object?, Object?>{'selections': selections});
  overlay.prepareRender(
      RenderingContext(_Layout(), viewportData, _ViewLines()));
  final List<String> result = <String>[];
  for (int lineNumber = 1; lineNumber <= lines.length; lineNumber++) {
    result.add(overlay.render(1, lineNumber));
  }
  overlay.dispose();
  return result;
}

void group(String name, void Function() body) => body();
void test(String name, void Function() body) => body();
void expect(Object? actual, Object? expected) {
  assert(actual == expected, 'expected $expected, got $actual');
}

void runAll() {
  group('whitespace.test.ts (1:1 truth replay)', () {
    test('batch', () {
      final Map<String, Object?> p =
          _project(_render(<String>[' ' * 1000])[0])..remove('inner');
      expect(jsonEncode(p), jsonEncode(_c(0)[1]));
    });
    test('empty', () {
      expect(jsonEncode(_render(<String>['', 'text']).map((String h) => _project(h)['inner']).toList()),
          jsonEncode(_c(1)[1]));
    });
    test('geometry', () {
      final String html = _render(<String>[' \t '])[0];
      final String? viewBox = RegExp(r'viewBox="([^"]*)"').firstMatch(html)?.group(1);
      final String? path = RegExp(r' d="([^"]*)"').firstMatch(html)?.group(1);
      expect(jsonEncode(<Object?>[viewBox, path?.trim()]),
          jsonEncode(<Object?>[_c(2)[1], _c(2)[2]]));
    });
    final List<String> lines = <String>['a  b', '\ta\tb', 'a   ', '   ', 'a b'];
    for (int i = 0; i < 5; i++) {
      final String mode = <String>['all', 'boundary', 'trailing', 'none', 'selection'][i];
      test('mode-$mode', () {
        final Object? actual = _render(lines, <int, Object?>{EditorOption.renderWhitespace: mode})
            .map((String h) => <String, Object?>{
                  'glyphs': _project(h)['glyphs'],
                  'shapes': _project(h)['shapes'],
                })
            .toList();
        expect(jsonEncode(actual), jsonEncode(_c(3 + i)[1]));
      });
    }
    test('selection', () {
      final Object? actual = _render(lines, <int, Object?>{EditorOption.renderWhitespace: 'selection'}, <Selection>[
        Selection(1, 2, 1, 3),
        Selection(2, 1, 2, 2),
      ]).map((String h) => _project(h)['glyphs']).toList();
      expect(jsonEncode(actual), jsonEncode(_c(8)[1]));
    });
    test('stopAfter', () {
      expect(jsonEncode(_render(<String>['    text'], <int, Object?>{EditorOption.stopRenderingLineAfter: 2}).map((String h) => _project(h)['glyphs']).toList()),
          jsonEncode(_c(9)[1]));
    });
    test('font', () {
      final Map<String, Object?> p = _project(_render(<String>[' \t '], <int, Object?>{EditorOption.experimentalWhitespaceRendering: 'font'})[0]);
      expect(jsonEncode(<Object?>[p['svgs'], p['markers']]), jsonEncode(_c(10).skip(1).toList()));
    });
    test('off', () {
      expect(jsonEncode(_render(<String>[' \t '], <int, Object?>{EditorOption.experimentalWhitespaceRendering: 'off'}).map((String h) => _project(h)['inner']).toList()),
          jsonEncode(_c(11)[1]));
    });
  });
}
