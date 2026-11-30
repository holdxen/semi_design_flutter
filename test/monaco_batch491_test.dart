// 1:1 replay of stableEditorScroll.ts.
// Truth: tool/ts2dart/_batch491_truth.cjs -> batch491_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/stable_editor_scroll.dart'
    show StableEditorBottomScrollState, StableEditorScrollState;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch491_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Editor {
  _Editor({
    required this.scrollTop,
    required this.contentHeight,
    required this.visibleRanges,
    required this.position,
    required this.pending,
    required this.topForPosition,
    required this.topForLineFn,
    required this.bottomForLineFn,
  });

  int scrollTop;
  int contentHeight;
  List<Range> visibleRanges;
  Position? position;
  bool pending;
  int topForPosition;
  int Function(int line) topForLineFn;
  int Function(int line) bottomForLineFn;
  final List<List<Object?>> calls = <List<Object?>>[];

  int getScrollTop() => scrollTop;
  int getContentHeight() => contentHeight;
  bool hasPendingScrollAnimation() => pending;
  List<Range> getVisibleRanges() => visibleRanges;
  Position? getPosition() => position;
  int getTopForPosition(int lineNumber, int column) => topForPosition;
  int getTopForLineNumber(int lineNumber) => topForLineFn(lineNumber);
  int getBottomForLineNumber(int lineNumber) => bottomForLineFn(lineNumber);

  void setScrollTop(int value, [int? scrollType]) =>
      calls.add(<Object?>[value, scrollType]);
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      (raw as List<dynamic>)[0] as String: raw[1],
  };

  _Editor base() => _Editor(
        scrollTop: 100,
        contentHeight: 1000,
        visibleRanges: <Range>[Range(5, 3, 5, 8)],
        position: Position(6, 2),
        pending: false,
        topForPosition: 70,
        topForLineFn: (int line) => 80,
        bottomForLineFn: (int line) => 90,
      );

  void check(String name, List<List<Object?>> calls) {
    expect(calls, expected[name], reason: name);
  }

  test('StableEditorScrollState matches real TS truth', () {
    {
      final _Editor e = base();
      e.scrollTop = 0;
      e.topForPosition = 50;
      e.topForLineFn = (int line) => 50;
      e.bottomForLineFn = (int line) => 60;
      final StableEditorScrollState state = StableEditorScrollState.capture(e);
      e.scrollTop = 200;
      e.contentHeight = 1200;
      state.restore(e);
      check('topNoRestore', e.calls);
    }
    {
      final _Editor e = base();
      final StableEditorScrollState state = StableEditorScrollState.capture(e);
      e.scrollTop = 150;
      e.contentHeight = 1100;
      state.restore(e);
      check('restore', e.calls);
    }
    {
      final _Editor e = base();
      final StableEditorScrollState state = StableEditorScrollState.capture(e);
      state.restore(e);
      check('unchangedNoRestore', e.calls);
    }
    {
      final _Editor e = base()
        ..topForLineFn = (int line) => line * 10;
      final StableEditorScrollState state = StableEditorScrollState.capture(e);
      e.scrollTop = 150;
      e.contentHeight = 1100;
      e.position = Position(9, 1);
      state.restoreRelativeVerticalPositionOfCursor(e);
      check('restoreCursor', e.calls);
    }
  });

  test('StableEditorBottomScrollState matches real TS truth', () {
    {
      final _Editor e = base();
      e.visibleRanges = <Range>[Range(5, 3, 7, 8)];
      e.pending = true;
      final StableEditorBottomScrollState state =
          StableEditorBottomScrollState.capture(e);
      e.scrollTop = 150;
      e.contentHeight = 1100;
      state.restore(e);
      check('bottomPending', e.calls);
    }
    {
      final _Editor e = base();
      e.visibleRanges = <Range>[Range(5, 3, 7, 8)];
      final StableEditorBottomScrollState state =
          StableEditorBottomScrollState.capture(e);
      e.scrollTop = 150;
      e.contentHeight = 1100;
      e.bottomForLineFn = (int line) => line * 20;
      state.restore(e);
      check('bottomRestore', e.calls);
    }
  });
}
