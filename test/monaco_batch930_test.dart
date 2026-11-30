// batch930 — replay of tool/ts2dart/_batch930_truth.json, recorded from the
// real `contentHoverRendered.ts` `computeHoverPositions`.
//
// The Dart side drives the **real port** and compares both positions.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/content_hover_rendered.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/hover_types.dart'
    show HoverAnchor, IHoverPart;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch930_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakePart implements IHoverPart {
  _FakePart(this.range, {this.forceShowAtRangeValue = false});

  @override
  final Range range;

  final bool forceShowAtRangeValue;

  @override
  Object get owner => this;

  @override
  bool? get forceShowAtRange => forceShowAtRangeValue;

  @override
  bool? get isBeforeContent => false;

  @override
  bool isValidForHoverAnchor(HoverAnchor anchor) => true;
}

class _FakeEditor {
  _FakeEditor({
    required this.hasModelValue,
    this.minColumn = 1,
    this.modelColumnOffset = 0,
  });

  final bool hasModelValue;
  final int minColumn;
  final int modelColumnOffset;

  bool hasModel() => hasModelValue;

  Object getViewModel() => _FakeViewModel(minColumn, modelColumnOffset);
}

class _FakeViewModel {
  _FakeViewModel(this.minColumn, this.offset);

  final int minColumn;
  final int offset;

  Object get coordinatesConverter => _FakeCoordinatesConverter(offset);

  int getLineMinColumn(int lineNumber) => minColumn;
}

class _FakeCoordinatesConverter {
  _FakeCoordinatesConverter(this.offset);

  final int offset;

  Range convertModelRangeToViewRange(Range r) => Range(
      r.startLineNumber, r.startColumn - offset, r.endLineNumber, r.endColumn - offset);

  Position convertViewPositionToModelPosition(Position p) =>
      Position(p.lineNumber, p.column + offset);
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch930 contentHoverRendered (truth replay)', () {
    test('computeHoverPositions matches truth', () {
      final Map<String, (_FakeEditor, Range, List<IHoverPart>)> cases =
          <String, (_FakeEditor, Range, List<IHoverPart>)>{
        'no-model-single-part': (
          _FakeEditor(hasModelValue: false),
          Range(3, 5, 3, 9),
          <IHoverPart>[_FakePart(Range(3, 2, 3, 4))],
        ),
        'no-model-part-other-line': (
          _FakeEditor(hasModelValue: false),
          Range(3, 5, 3, 9),
          <IHoverPart>[_FakePart(Range(5, 1, 5, 4))],
        ),
        'force-show-at-range': (
          _FakeEditor(hasModelValue: false),
          Range(3, 5, 3, 9),
          <IHoverPart>[
            _FakePart(Range(3, 2, 3, 4)),
            _FakePart(Range(7, 3, 7, 6), forceShowAtRangeValue: true),
          ],
        ),
        'model-clamps-to-line-min-column': (
          _FakeEditor(hasModelValue: true, minColumn: 4, modelColumnOffset: 2),
          Range(2, 8, 2, 12),
          <IHoverPart>[_FakePart(Range(2, 1, 2, 3))],
        ),
        'model-no-clamp-needed': (
          _FakeEditor(hasModelValue: true, minColumn: 1, modelColumnOffset: 0),
          Range(2, 8, 2, 12),
          <IHoverPart>[_FakePart(Range(2, 6, 2, 7))],
        ),
      };

      for (final Object? raw in truth['cases']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final (_FakeEditor, Range, List<IHoverPart>) entry = cases[name]!;
        final ComputedHoverPositions actual =
            computeHoverPositions(entry.$1, entry.$2, entry.$3);

        final List<Object?> expectedShowAt = c['showAt']! as List<Object?>;
        final List<Object?> expectedSecondary =
            c['showAtSecondary']! as List<Object?>;

        expect(
          <int>[actual.showAtPosition.lineNumber, actual.showAtPosition.column],
          <int>[expectedShowAt[0]! as int, expectedShowAt[1]! as int],
          reason: '$name.showAt',
        );
        expect(
          <int>[
            actual.showAtSecondaryPosition.lineNumber,
            actual.showAtSecondaryPosition.column
          ],
          <int>[expectedSecondary[0]! as int, expectedSecondary[1]! as int],
          reason: '$name.showAtSecondary',
        );
      }
    });
  });
}
