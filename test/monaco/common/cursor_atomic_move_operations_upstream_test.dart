// Upstream: `src/vs/editor/test/common/controller/cursorAtomicMoveOperations.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `lib/src/monaco/textbuffer/atomic_tab_move_operations.dart`
// (`AtomicTabMoveOperations`, `AtomicMoveDirection`, ported 1:1 from
// `src/vs/editor/common/cursor/cursorAtomicMoveOperations.ts`).
//
// Every expected array below is copied verbatim from the upstream test-case
// tables; the two upstream helpers are reproduced as loops over those tables
// (`whitespaceVisibleColumn` returns a 3-tuple, `atomicPosition` a single
// position, both 0-based, `-1` meaning "not in the leading whitespace").
//
// Observation-surface mapping (documented, because it is not 1:1):
//  * Upstream `Direction.Left/Right/Nearest` -> `AtomicMoveDirection.left/right/nearest`.
//  * Upstream `whitespaceVisibleColumn(...)` returns a TS tuple
//    `[number, number, number]`; Dart has no tuples, the port returns
//    `List<int>` of the same three values in the same order.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/atomic_tab_move_operations.dart';

/// One upstream `{ lineContent, tabSize, ... }` test-case object.
class _WhitespaceCase {
  const _WhitespaceCase(
    this.lineContent,
    this.tabSize,
    this.prevTabStopPosition,
    this.prevTabStopVisibleColumn,
    this.visibleColumn,
  );

  final String lineContent;
  final int tabSize;
  final List<int> prevTabStopPosition;
  final List<int> prevTabStopVisibleColumn;
  final List<int> visibleColumn;
}

class _AtomicCase {
  const _AtomicCase(
    this.lineContent,
    this.tabSize,
    this.left,
    this.right,
    this.nearest,
  );

  final String lineContent;
  final int tabSize;
  final List<int> left;
  final List<int> right;
  final List<int> nearest;
}

void main() {
  // ---------------------------------------------------------------------------
  // Upstream: suite('Cursor move command test')
  // ---------------------------------------------------------------------------

  test('Test whitespaceVisibleColumn', () {
    const List<_WhitespaceCase> testCases = <_WhitespaceCase>[
      _WhitespaceCase(
        '        ',
        4,
        <int>[-1, 0, 0, 0, 0, 4, 4, 4, 4, -1],
        <int>[-1, 0, 0, 0, 0, 4, 4, 4, 4, -1],
        <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, -1],
      ),
      _WhitespaceCase(
        '  ',
        4,
        <int>[-1, 0, 0, -1],
        <int>[-1, 0, 0, -1],
        <int>[0, 1, 2, -1],
      ),
      _WhitespaceCase(
        '\t',
        4,
        <int>[-1, 0, -1],
        <int>[-1, 0, -1],
        <int>[0, 4, -1],
      ),
      _WhitespaceCase(
        '\t ',
        4,
        <int>[-1, 0, 1, -1],
        <int>[-1, 0, 4, -1],
        <int>[0, 4, 5, -1],
      ),
      _WhitespaceCase(
        ' \t\t ',
        4,
        <int>[-1, 0, 0, 2, 3, -1],
        <int>[-1, 0, 0, 4, 8, -1],
        <int>[0, 1, 4, 8, 9, -1],
      ),
      _WhitespaceCase(
        ' \tA',
        4,
        <int>[-1, 0, 0, -1, -1],
        <int>[-1, 0, 0, -1, -1],
        <int>[0, 1, 4, -1, -1],
      ),
      _WhitespaceCase(
        'A',
        4,
        <int>[-1, -1, -1],
        <int>[-1, -1, -1],
        <int>[0, -1, -1],
      ),
      _WhitespaceCase(
        '',
        4,
        <int>[-1, -1],
        <int>[-1, -1],
        <int>[0, -1],
      ),
    ];

    for (final _WhitespaceCase testCase in testCases) {
      final int maxPosition = testCase.visibleColumn.length;
      for (int position = 0; position < maxPosition; position++) {
        final List<int> actual = AtomicTabMoveOperations.whitespaceVisibleColumn(
          testCase.lineContent,
          position,
          testCase.tabSize,
        );
        final List<int> expected = <int>[
          testCase.prevTabStopPosition[position],
          testCase.prevTabStopVisibleColumn[position],
          testCase.visibleColumn[position],
        ];
        expect(actual, expected,
            reason: 'line=${testCase.lineContent} position=$position');
      }
    }
  });

  test('Test atomicPosition', () {
    const List<_AtomicCase> testCases = <_AtomicCase>[
      _AtomicCase(
        '        ',
        4,
        <int>[-1, 0, 0, 0, 0, 4, 4, 4, 4, -1],
        <int>[4, 4, 4, 4, 8, 8, 8, 8, -1, -1],
        <int>[0, 0, 0, 4, 4, 4, 4, 8, 8, -1],
      ),
      _AtomicCase(
        ' \t',
        4,
        <int>[-1, 0, 0, -1],
        <int>[2, 2, -1, -1],
        <int>[0, 0, 2, -1],
      ),
      _AtomicCase(
        '\t ',
        4,
        <int>[-1, 0, -1, -1],
        <int>[1, -1, -1, -1],
        <int>[0, 1, -1, -1],
      ),
      _AtomicCase(
        ' \t ',
        4,
        <int>[-1, 0, 0, -1, -1],
        <int>[2, 2, -1, -1, -1],
        <int>[0, 0, 2, -1, -1],
      ),
      _AtomicCase(
        '        A',
        4,
        <int>[-1, 0, 0, 0, 0, 4, 4, 4, 4, -1, -1],
        <int>[4, 4, 4, 4, 8, 8, 8, 8, -1, -1, -1],
        <int>[0, 0, 0, 4, 4, 4, 4, 8, 8, -1, -1],
      ),
      _AtomicCase(
        '      foo',
        4,
        <int>[-1, 0, 0, 0, 0, -1, -1, -1, -1, -1, -1],
        <int>[4, 4, 4, 4, -1, -1, -1, -1, -1, -1, -1],
        <int>[0, 0, 0, 4, 4, -1, -1, -1, -1, -1, -1],
      ),
    ];

    for (final _AtomicCase testCase in testCases) {
      for (final (AtomicMoveDirection, List<int>) entry
          in <(AtomicMoveDirection, List<int>)>[
        (AtomicMoveDirection.left, testCase.left),
        (AtomicMoveDirection.right, testCase.right),
        (AtomicMoveDirection.nearest, testCase.nearest),
      ]) {
        final (AtomicMoveDirection direction, List<int> expected) = entry;
        final List<int> actual = <int>[
          for (int i = 0; i < expected.length; i++)
            AtomicTabMoveOperations.atomicPosition(
              testCase.lineContent,
              i,
              testCase.tabSize,
              direction,
            ),
        ];
        expect(actual, expected,
            reason: 'line=${testCase.lineContent} direction=$direction');
      }
    }
  });
}
