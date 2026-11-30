// batch961 — replay of tool/ts2dart/_batch961_truth.json, recorded from the
// real `mouseTarget.ts` path predicates, target factory and view-zone logic.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/controller/mouse_target.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show IPosition, Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch961_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _ZoneContext implements IZoneAtCoordContext {
  _ZoneContext(this._ws, this.lineCount);

  final ({int verticalOffset, int height, int afterLineNumber})? _ws;
  final int lineCount;

  @override
  ({int verticalOffset, int height, int afterLineNumber})?
      getWhitespaceAtVerticalOffset(num mouseVerticalOffset) => _ws;
  @override
  int getLineCount() => lineCount;
  @override
  int getLineMaxColumn(int lineNumber) => 80;
}

Object? _pos(IPosition? p) => p == null
    ? null
    : <String, Object?>{'lineNumber': p.lineNumber, 'column': p.column};

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch961 mouseTarget (truth replay)', () {
    test('ElementPath predicates match truth', () {
      for (final Object? raw in truth['elementPath']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final List<int> path = (c['path']! as List<Object?>).cast<int>();
        final String name = c['name']! as String;

        expect(ElementPath.isTextArea(path), c['isTextArea'],
            reason: '$name.isTextArea');
        expect(ElementPath.isChildOfViewLines(path), c['isChildOfViewLines'],
            reason: '$name.isChildOfViewLines');
        expect(ElementPath.isStrictChildOfViewLines(path),
            c['isStrictChildOfViewLines'],
            reason: '$name.isStrictChildOfViewLines');
        expect(ElementPath.isChildOfScrollableElement(path),
            c['isChildOfScrollableElement'],
            reason: '$name.isChildOfScrollableElement');
        expect(ElementPath.isChildOfMinimap(path), c['isChildOfMinimap'],
            reason: '$name.isChildOfMinimap');
        expect(ElementPath.isChildOfContentWidgets(path),
            c['isChildOfContentWidgets'],
            reason: '$name.isChildOfContentWidgets');
        expect(ElementPath.isChildOfOverflowGuard(path),
            c['isChildOfOverflowGuard'],
            reason: '$name.isChildOfOverflowGuard');
        expect(ElementPath.isChildOfOverflowingContentWidgets(path),
            c['isChildOfOverflowingContentWidgets'],
            reason: '$name.isChildOfOverflowingContentWidgets');
        expect(ElementPath.isChildOfOverlayWidgets(path),
            c['isChildOfOverlayWidgets'],
            reason: '$name.isChildOfOverlayWidgets');
        expect(ElementPath.isChildOfOverflowingOverlayWidgets(path),
            c['isChildOfOverflowingOverlayWidgets'],
            reason: '$name.isChildOfOverflowingOverlayWidgets');
      }
    });

    test('_deduceRage matches truth', () {
      for (final Object? raw in truth['deduceRage']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final Map<String, Object?>? pos = c['position'] as Map<String, Object?>?;
        final Map<String, Object?>? range = c['range'] as Map<String, Object?>?;

        final IPosition? position = pos == null
            ? null
            : Position(pos['lineNumber']! as int, pos['column']! as int);
        final Range? theRange = range == null
            ? null
            : Range(range['startLineNumber']! as int,
                range['startColumn']! as int, range['endLineNumber']! as int,
                range['endColumn']! as int);

        // `_deduceRage` is only reachable through the factories. `createUnknown`
        // ignores any passed range (it only calls `_deduceRage(position)`), while
        // `createContentText` threads the range through — so pick per case.
        final MouseTargetData target;
        if (position == null && theRange == null) {
          target = MouseTarget.createUnknown(null, 11, null);
        } else if (position == null) {
          target = MouseTarget.createContentText(
              null, 11, Position(1, 1), theRange, null);
        } else {
          target = MouseTarget.createContentText(
              null, 11, position, theRange, null);
        }
        final Map<String, Object?>? expected =
            c['result'] as Map<String, Object?>?;
        if (expected == null) {
          expect(target.range, isNull, reason: c['name']! as String);
        } else {
          expect(target.range, isNotNull, reason: c['name']! as String);
          expect(target.range!.startLineNumber, expected['startLineNumber']);
          expect(target.range!.startColumn, expected['startColumn']);
          expect(target.range!.endLineNumber, expected['endLineNumber']);
          expect(target.range!.endColumn, expected['endColumn']);
        }
      }
    });

    test('factories carry the source type/position/range shapes', () {
      final Position p = Position(3, 7);
      expect(MouseTarget.createUnknown(null, 5, p).type,
          MouseTargetType.UNKNOWN);
      expect(MouseTarget.createUnknown(null, 5, p).range, isNotNull);
      expect(MouseTarget.createTextarea(null, 5).position, isNull);
      expect(MouseTarget.createTextarea(null, 5).range, isNull);

      final MouseTargetData margin = MouseTarget.createMargin(
          MouseTargetType.GUTTER_LINE_NUMBERS, null, 5, p, Range(3, 7, 3, 9), 'd');
      expect(margin.type, MouseTargetType.GUTTER_LINE_NUMBERS);
      expect(margin.detail, 'd');

      final MouseTargetData viewZone = MouseTarget.createViewZone(
          MouseTargetType.CONTENT_VIEW_ZONE, null, 5, p, 'zone');
      expect(viewZone.range!.startLineNumber, 3);

      final MouseTargetData widget =
          MouseTarget.createContentWidget(null, 5, 'w');
      expect(widget.position, isNull);
      expect(widget.detail, 'w');

      final MouseTargetData outside =
          MouseTarget.createOutsideEditor(5, p, 'below', 12);
      expect(outside.outsidePosition, 'below');
      expect(outside.outsideDistance, 12);
      expect(outside.element, isNull);
    });

    test('_typeToString matches truth for every enum member', () {
      for (final Object? raw in truth['typeToString']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int type = c['type']! as int;
        final MouseTargetData target = MouseTargetData(
          type: type,
          element: null,
          mouseColumn: 1,
          position: Position(1, 1),
          range: Range(1, 1, 1, 1),
        );
        expect(MouseTarget.toStringOf(target).split(':').first, c['result'],
            reason: 'type=$type');
      }
      // The full enum value set must be 0..13 in source order.
      expect(MouseTargetType.UNKNOWN, 0);
      expect(MouseTargetType.TEXTAREA, 1);
      expect(MouseTargetType.GUTTER_GLYPH_MARGIN, 2);
      expect(MouseTargetType.GUTTER_LINE_NUMBERS, 3);
      expect(MouseTargetType.GUTTER_LINE_DECORATIONS, 4);
      expect(MouseTargetType.GUTTER_VIEW_ZONE, 5);
      expect(MouseTargetType.CONTENT_TEXT, 6);
      expect(MouseTargetType.CONTENT_EMPTY, 7);
      expect(MouseTargetType.CONTENT_VIEW_ZONE, 8);
      expect(MouseTargetType.CONTENT_WIDGET, 9);
      expect(MouseTargetType.OVERVIEW_RULER, 10);
      expect(MouseTargetType.SCROLLBAR, 11);
      expect(MouseTargetType.OVERLAY_WIDGET, 12);
      expect(MouseTargetType.OUTSIDE_EDITOR, 13);
    });

    test('getZoneAtCoord matches truth', () {
      for (final Object? raw
          in truth['getZoneAtCoord']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final Map<String, Object?>? ws =
            c['ws'] as Map<String, Object?>?;

        final _ZoneContext ctx = _ZoneContext(
          ws == null
              ? null
              : (
                  verticalOffset: ws['verticalOffset']! as int,
                  height: ws['height']! as int,
                  afterLineNumber: ws['afterLineNumber']! as int,
                ),
          // The `no-zone` truth row omits these (they are unused then).
          c['lineCount'] as int? ?? 0,
        );

        final MouseTargetViewZoneData? actual =
            getZoneAtCoord(ctx, c['offset'] as num? ?? 0);
        final Map<String, Object?>? expected =
            c['result'] as Map<String, Object?>?;
        if (expected == null) {
          expect(actual, isNull, reason: name);
          continue;
        }
        expect(actual, isNotNull, reason: name);
        final MouseTargetViewZoneData zone = actual!;
        final Map<String, Object?>? expectedPosition =
            expected['position'] as Map<String, Object?>?;
        if (expectedPosition != null) {
          expect(_pos(zone.position), expectedPosition,
              reason: '$name.position');
        }
        expect(_pos(zone.positionBefore), expected['positionBefore'],
            reason: '$name.positionBefore');
        expect(_pos(zone.positionAfter), expected['positionAfter'],
            reason: '$name.positionAfter');
        expect(zone.afterLineNumber, expected['afterLineNumber']);
      }
    });

    test('PartFingerprint values match the source enum', () {
      expect(PartFingerprint.None, 0);
      expect(PartFingerprint.ContentWidgets, 1);
      expect(PartFingerprint.OverflowingContentWidgets, 2);
      expect(PartFingerprint.OverflowGuard, 3);
      expect(PartFingerprint.OverlayWidgets, 4);
      expect(PartFingerprint.OverflowingOverlayWidgets, 5);
      expect(PartFingerprint.ScrollableElement, 6);
      expect(PartFingerprint.TextArea, 7);
      expect(PartFingerprint.ViewLines, 8);
      expect(PartFingerprint.Minimap, 9);
      expect(PartFingerprint.ViewLinesGpu, 10);
    });

    test('empty-content data carriers', () {
      expect(EMPTY_CONTENT_AFTER_LINES.isAfterLines, isTrue);
      expect(EMPTY_CONTENT_AFTER_LINES.horizontalDistanceToText, isNull);

      final MouseTargetContentEmptyData inLines =
          createEmptyContentDataInLines(12);
      expect(inLines.isAfterLines, isFalse);
      expect(inLines.horizontalDistanceToText, 12);
    });
  });
}
