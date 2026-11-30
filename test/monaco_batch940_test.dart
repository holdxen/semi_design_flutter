// batch940 — replay of tool/ts2dart/_batch940_truth.json, recorded from the
// real `coreCommands.ts` `determineScrollMethod`,
// `_computeDesiredScrollTop` (5 unit branches) and `_computeDesiredScrollLeft`.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/core_commands.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch940_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakeViewModel {
  final Map<String, Object?> viewLayout = <String, Object?>{
    'getCurrentScrollTop': () => 500,
    'getCurrentScrollLeft': () => 40,
    'getFutureViewport': () => <String, Object?>{'top': 100},
    'getVerticalOffsetForLineNumber': (int line) => line * 20,
  };

  final Map<String, Object?> cursorConfig = <String, Object?>{
    'pageSize': 10,
    'lineHeight': 18,
    'typicalHalfwidthCharacterWidth': 8,
  };

  int getLineCount() => 100;

  int getCurrentScrollTop() => 500;

  int getCurrentScrollLeft() => 40;

  Map<String, Object?> getFutureViewport() => <String, Object?>{'top': 100};

  num getVerticalOffsetForLineNumber(int line) => line * 20;

  Map<String, Object?> convertViewRangeToModelRange(Object range) =>
      <String, Object?>{'startLineNumber': 6, 'endLineNumber': 20};

  Map<String, Object?> convertModelPositionToViewPosition(Object position) =>
      <String, Object?>{
        'lineNumber': (position as dynamic).lineNumber as int,
      };

  Object getCompletelyVisibleViewRangeAtScrollTop(num top) =>
      <String, Object?>{'startLineNumber': 1, 'endLineNumber': 10};
}

/// The port reads `viewModel.viewLayout.*` / `viewModel.model.*` /
/// `viewModel.cursorConfig.*` through dynamic handles; this adapter exposes
/// exactly those shapes.
class _ViewModelAdapter {
  _ViewModelAdapter(this._fake);

  final _FakeViewModel _fake;

  Object get viewLayout => _LayoutAdapter(_fake);

  Object get model => _ModelAdapter(_fake);

  Object get cursorConfig => _CursorConfigAdapter(_fake);

  Object get coordinatesConverter => _ConverterAdapter(_fake);

  Object getCompletelyVisibleViewRangeAtScrollTop(num top) =>
      _fake.getCompletelyVisibleViewRangeAtScrollTop(top);
}

class _LayoutAdapter {
  _LayoutAdapter(this._fake);

  final _FakeViewModel _fake;

  num getCurrentScrollTop() => _fake.getCurrentScrollTop();
  num getCurrentScrollLeft() => _fake.getCurrentScrollLeft();
  Object getFutureViewport() => _fake.getFutureViewport();
  num getVerticalOffsetForLineNumber(int line) =>
      _fake.getVerticalOffsetForLineNumber(line);
}

class _ModelAdapter {
  _ModelAdapter(this._fake);

  final _FakeViewModel _fake;

  int getLineCount() => _fake.getLineCount();
}

class _CursorConfigAdapter {
  _CursorConfigAdapter(this._fake);

  final _FakeViewModel _fake;

  num get pageSize => _fake.cursorConfig['pageSize']! as num;
  num get lineHeight => _fake.cursorConfig['lineHeight']! as num;
  num get typicalHalfwidthCharacterWidth =>
      _fake.cursorConfig['typicalHalfwidthCharacterWidth']! as num;
}

class _ConverterAdapter {
  _ConverterAdapter(this._fake);

  final _FakeViewModel _fake;

  Object convertViewRangeToModelRange(Object range) =>
      _fake.convertViewRangeToModelRange(range);

  Object convertModelPositionToViewPosition(Object position) =>
      _fake.convertModelPositionToViewPosition(position);
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch940 coreCommands (truth replay)', () {
    test('determineScrollMethod matches truth', () {
      final Map<String, ({String unit, String direction})> cases =
          <String, ({String unit, String direction})>{
        'column-left': (unit: EditorScrollUnit.column, direction: EditorScrollDirection.left),
        'column-up': (unit: EditorScrollUnit.column, direction: EditorScrollDirection.up),
        'line-down': (unit: EditorScrollUnit.line, direction: EditorScrollDirection.down),
        'page-left': (unit: EditorScrollUnit.page, direction: EditorScrollDirection.left),
        'editor-up': (unit: EditorScrollUnit.editor, direction: EditorScrollDirection.up),
      };
      for (final Object? raw in truth['methods']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final ({String unit, String direction}) entry = cases[name]!;
        expect(
          determineScrollMethod(EditorScrollParsedArguments(
            direction: entry.direction,
            unit: entry.unit,
            value: 1,
            revealCursor: false,
          )),
          c['value'],
          reason: name,
        );
      }
    });

    test('computeDesiredScrollTop matches truth', () {
      final Map<String, ({String unit, String direction, num value})> cases =
          <String, ({String unit, String direction, num value})>{
        'line-up': (unit: 'line', direction: 'up', value: 3),
        'line-down': (unit: 'line', direction: 'down', value: 3),
        'line-up-clamp': (unit: 'line', direction: 'up', value: 50),
        'line-down-clamp': (unit: 'line', direction: 'down', value: 500),
        'editor-up': (unit: 'editor', direction: 'up', value: 1),
        'editor-down': (unit: 'editor', direction: 'down', value: 1),
        'page-up': (unit: 'page', direction: 'up', value: 2),
        'page-down': (unit: 'page', direction: 'down', value: 2),
        'half-page-up': (unit: 'halfPage', direction: 'up', value: 1),
        'half-page-down': (unit: 'halfPage', direction: 'down', value: 3),
        'wrapped-down': (unit: 'wrappedLine', direction: 'down', value: 4),
      };
      for (final Object? raw in truth['scrollTop']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final ({String unit, String direction, num value}) entry = cases[name]!;
        final num actual = computeDesiredScrollTop(
          _ViewModelAdapter(_FakeViewModel()),
          EditorScrollParsedArguments(
            direction: entry.direction,
            unit: entry.unit,
            value: entry.value,
            revealCursor: false,
          ),
        );
        expect(actual, c['value'], reason: name);
      }
    });

    test('computeDesiredScrollLeft matches truth', () {
      final Map<String, ({String direction, num value})> cases =
          <String, ({String direction, num value})>{
        'left': (direction: 'left', value: 3),
        'right': (direction: 'right', value: 3),
      };
      for (final Object? raw in truth['scrollLeft']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final ({String direction, num value}) entry = cases[name]!;
        final num actual = computeDesiredScrollLeft(
          _ViewModelAdapter(_FakeViewModel()),
          EditorScrollParsedArguments(
            direction: entry.direction,
            unit: 'column',
            value: entry.value,
            revealCursor: false,
          ),
        );
        expect(actual, c['value'], reason: name);
      }
    });

    test('cursor move dispatch matches the source switch', () {
      // simpleMove: Left..WrappedLineLastNonWhitespaceCharacter
      for (int d = CursorMoveDirection.left;
          d <= CursorMoveDirection.wrappedLineLastNonWhitespaceCharacter;
          d++) {
        expect(cursorMoveDispatch(d), 'simpleMove', reason: 'direction $d');
      }
      // viewportMove: ViewPortTop..ViewPortIfOutside
      for (int d = CursorMoveDirection.viewPortTop;
          d <= CursorMoveDirection.viewPortIfOutside;
          d++) {
        expect(cursorMoveDispatch(d), 'viewportMove', reason: 'direction $d');
      }
      expect(cursorMoveDispatch(99), isNull);
    });

    test('command ids and PAGE_SIZE_MARKER expansion', () {
      expect(coreCursorCommandIds.length, 31);
      expect(coreCursorCommandIds.contains('cursorMove'), isTrue);
      expect(coreScrollCommandIds, <String>[
        'editorScroll',
        'scrollLineUp',
        'scrollLineDown',
        'scrollPageUp',
        'scrollPageDown',
      ]);
      expect(columnSelectionCommandIds.length, 6);

      // `-1` value → page size from the dynamic args, else the configured one.
      final Map<String, Object?> expanded = expandCursorMoveBasedArgs(
        <String, Object?>{
          'direction': 3,
          'unit': 0,
          'select': false,
          'value': pageSizeMarker,
        },
        dynamicPageSize: 25,
        configuredPageSize: 10,
      );
      expect(expanded['value'], 25);

      final Map<String, Object?> expandedFallback = expandCursorMoveBasedArgs(
        <String, Object?>{
          'direction': 3,
          'unit': 0,
          'select': false,
          'value': pageSizeMarker,
        },
        configuredPageSize: 10,
      );
      expect(expandedFallback['value'], 10);

      expect(effectiveCursorMoveSource('mouse', true), 'PROGRAMMATIC');
      expect(effectiveCursorMoveSource('mouse', false), 'mouse');
    });
  });
}
