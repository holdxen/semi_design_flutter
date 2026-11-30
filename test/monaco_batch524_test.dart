// 1:1 replay of longDistnaceWidgetPlacement.ts.
// Truth: tool/ts2dart/_batch524_truth.cjs -> batch524_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/core/2d/size.dart' show Size2D;
import '../lib/src/monaco/editor/common/core/ranges/offset_range.dart' show OffsetRange;
import '../lib/src/monaco/editor/common/core/ranges/line_range.dart'
    show LineRange;
import '../lib/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/long_distance_hint/long_distnace_widget_placement.dart'
    show
        ContinuousLineSizes,
        WidgetLayoutConstants,
        WidgetPlacementContext,
        WidgetOutline,
        splitIntoContinuousLineRanges;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch524_truth.json').readAsStringSync())
        as Map<String, dynamic>);

List<List<num>> _sizes(List<dynamic> raw) =>
    raw.map((dynamic s) => <num>[s[0], s[1]]).toList();

void _expect(Object? actual, Object? expected, String reason) {
  if (actual.toString() != expected.toString()) {
    throw StateError('$reason: $actual != $expected');
  }
}

class _EditorObs {
  _EditorObs(this.tops);
  final Map<int, int> tops;
  Object get editor => _Editor(tops);
  Object observeTopForLineNumber(int lineNumber) => _Observable();
}

class _Editor {
  _Editor(this.tops);
  final Map<int, int> tops;
  int getTopForLineNumber(int n) => tops[n] ?? 100;
}

class _Observable {
  Object read(Object reader) => 0;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  final List<Size2D> sizes = <Size2D>[
    Size2D(100, 20),
    Size2D(120, 20),
    Size2D(80, 20),
    Size2D(140, 20),
    Size2D(90, 20),
  ];
  final ContinuousLineSizes info =
      ContinuousLineSizes(LineRange.ofLength(10, 5), 100, sizes);
  final WidgetLayoutConstants constants = WidgetLayoutConstants(
    previewEditorMargin: 4,
    widgetPadding: 8,
    widgetBorder: 1,
    lowerBarHeight: 6,
    minWidgetWidth: 120,
  );
  final WidgetPlacementContext context = WidgetPlacementContext(
      info, 300, (int lineNumber) => lineNumber == 11 ? 20 : 0);

  test('WidgetPlacementContext matches real TS truth', () {
    final Map<String, Object?> available =
        expected['available'] as Map<String, Object?>;
    _expect(
      _sizes(available['sizes'] as List<dynamic>),
      context.availableSpaceSizes
          .map((Size2D s) => <num>[s.width, s.height])
          .toList(),
      'available',
    );
    _expect(
      available['prefix'],
      context.availableSpaceHeightPrefixSums,
      'prefix',
    );
    final OffsetRange vertical =
        context.getWidgetVerticalOutline(10, 40, constants);
    _expect(vertical.start, (expected['vertical'] as List<dynamic>)[0],
        'vertical start');
    final WidgetOutline? outline =
        context.tryFindWidgetOutline(12, 40, 300, constants);
    final Map<String, dynamic> outlineTruth =
        (expected['outline'] as Map<String, Object?>).cast<String, dynamic>();
    if (outlineTruth.isEmpty) {
      expect(outline, isNull, reason: 'outline');
    } else {
      expect(outline, isNotNull, reason: 'outline');
      _expect(outline!.horizontalWidgetRange.start,
          (outlineTruth['h'] as List<dynamic>)[0], 'outline h');
      _expect(outline.verticalWidgetRange.start,
          (outlineTruth['v'] as List<dynamic>)[0], 'outline v');
    }
  });

  test('splitIntoContinuousLineRanges matches real TS truth', () {
    final Map<int, int> tops = <int, int>{
      for (int i = 0; i < 5; i++) 10 + i: 100 + i * 20,
    };
    final Object obs = _EditorObs(tops);
    final List<dynamic> actual = splitIntoContinuousLineRanges(
            LineRange.ofLength(10, 5), sizes, 100, obs, Object())
        .map((ContinuousLineSizes r) => <String, Object?>{
              'start': r.lineRange.startLineNumber,
              'count': r.lineRange.length,
              'top': r.top,
              'sizes': r.sizes.length,
            })
        .toList();
    _expect(actual, expected['continuous'], 'continuous');

    tops[13] = 500;
    final List<dynamic> split = splitIntoContinuousLineRanges(
            LineRange.ofLength(10, 5), sizes, 100, obs, Object())
        .map((ContinuousLineSizes r) => <String, Object?>{
              'start': r.lineRange.startLineNumber,
              'count': r.lineRange.length,
              'top': r.top,
              'sizes': r.sizes.length,
            })
        .toList();
    _expect(split, expected['split'], 'split');
  });
}
