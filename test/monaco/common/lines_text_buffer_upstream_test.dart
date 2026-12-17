// Upstream: `src/vs/editor/test/common/model/linesTextBuffer/linesTextBuffer.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// The upstream file tests two private static helpers of `PieceTreeTextBuffer`:
//  * `_getInverseEditRanges(ops)` — suite `PieceTreeTextBuffer._getInverseEdits`
//    (18 cases);
//  * `_toSingleEditOperation(ops)` — suite
//    `PieceTreeTextBuffer._toSingleEditOperation` (11 cases).
//
// Dart targets:
//  * `TextModel.applyEdits(..., computeUndoEdits: true)`
//    (`lib/src/monaco/editor_view/text_model.dart` → `Document`)
//    returns the `ApplyEditsResult.reverseEdits`, i.e. one
//    `IValidEditOperation` per input operation whose `range` **is** the inverse
//    range produced by `PieceTreeTextBuffer._getInverseEditRanges`
//    (`lib/src/monaco/textbuffer/piece_tree_text_buffer.dart`). That public
//    projection is the only observable form of the same computation, so the
//    18 `_getInverseEditRanges` cases are asserted through
//    `applyEdits(...).map(op => op.range)`; every expected `Range` below is
//    copied verbatim from upstream `inverseEditOp(...)`.
//  * the 11 `_toSingleEditOperation` cases are skipped: the Dart
//    `_toSingleEditOperation` is library-private and is only called from
//    `_reduceOperations` when the edit batch reaches 1000 operations; upstream
//    calls it directly with 1-9 operations, and no public path reproduces that
//    input/output pair without changing the upstream inputs (README gap 12).
//
// Adaptation notes (no expectation is derived from the Dart implementation):
//  * upstream's `editOp(...)` pre-computes `rangeOffset/rangeLength/eolCount/
//    firstLineLength/lastLineLength` from the range and text; the Dart
//    `applyEdits` recomputes the same fields from `ValidAnnotatedEditOperation`'s
//    range + text, so the hand-built values are redundant here.
//  * the document fixture only has to make the upstream ranges valid
//    (`_getInverseEditRanges` is purely range/text based); it uses five 40-char
//    lines so every upstream column (max 25) stays in range.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show IValidEditOperation, ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// Upstream `editOp(startLineNumber, startColumn, endLineNumber, endColumn,
/// text)` — `text == null` is upstream's delete form.
ValidAnnotatedEditOperation _editOp(
  int startLineNumber,
  int startColumn,
  int endLineNumber,
  int endColumn,
  List<String>? text,
) => ValidAnnotatedEditOperation(
  null,
  Range(startLineNumber, startColumn, endLineNumber, endColumn),
  text == null ? '' : text.join('\n'),
  false, // forceMoveMarkers
  false, // isAutoWhitespaceEdit
  false, // isTracked
);

/// Upstream `assertInverseEdits(ops, expected)`.
void _assertInverseEdits(
  TextModel model,
  List<ValidAnnotatedEditOperation> ops,
  List<Range> expected,
) {
  final List<IValidEditOperation> reverse = model.applyEdits(
    ops,
    computeUndoEdits: true,
  );
  expect(reverse.length, expected.length);
  for (int i = 0; i < expected.length; i++) {
    expect(reverse[i].range, expected[i]);
  }
}

const String _padding = 'abcdefghijklmnopqrstuvwxyz0123456789ABCD';

TextModel _createModel() =>
    TextModel.createFromString(List<String>.filled(5, _padding).join('\n'));

void main() {
  group('PieceTreeTextBuffer._getInverseEdits', () {
    late TextModel model;

    setUp(() {
      model = _createModel();
    });

    tearDown(() {
      model.dispose();
    });

    test('single insert', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['hello']),
        ],
        <Range>[Range(1, 1, 1, 6)],
      );
    });

    test('Bug 19872: Undo is funky', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(2, 1, 2, 2, <String>['']),
          _editOp(3, 1, 4, 2, <String>['']),
        ],
        <Range>[Range(2, 1, 2, 1), Range(3, 1, 3, 1)],
      );
    });

    test('two single unrelated inserts', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['hello']),
          _editOp(2, 1, 2, 1, <String>['world']),
        ],
        <Range>[Range(1, 1, 1, 6), Range(2, 1, 2, 6)],
      );
    });

    test('two single inserts 1', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['hello']),
          _editOp(1, 2, 1, 2, <String>['world']),
        ],
        <Range>[Range(1, 1, 1, 6), Range(1, 7, 1, 12)],
      );
    });

    test('two single inserts 2', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['hello']),
          _editOp(1, 4, 1, 4, <String>['world']),
        ],
        <Range>[Range(1, 1, 1, 6), Range(1, 9, 1, 14)],
      );
    });

    test('multiline insert', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['hello', 'world']),
        ],
        <Range>[Range(1, 1, 2, 6)],
      );
    });

    test('two unrelated multiline inserts', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['hello', 'world']),
          _editOp(2, 1, 2, 1, <String>['how', 'are', 'you?']),
        ],
        <Range>[Range(1, 1, 2, 6), Range(3, 1, 5, 5)],
      );
    });

    test('two multiline inserts 1', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['hello', 'world']),
          _editOp(1, 2, 1, 2, <String>['how', 'are', 'you?']),
        ],
        <Range>[Range(1, 1, 2, 6), Range(2, 7, 4, 5)],
      );
    });

    test('single delete', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[_editOp(1, 1, 1, 6, null)],
        <Range>[Range(1, 1, 1, 1)],
      );
    });

    test('two single unrelated deletes', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 6, null),
          _editOp(2, 1, 2, 6, null),
        ],
        <Range>[Range(1, 1, 1, 1), Range(2, 1, 2, 1)],
      );
    });

    test('two single deletes 1', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 6, null),
          _editOp(1, 7, 1, 12, null),
        ],
        <Range>[Range(1, 1, 1, 1), Range(1, 2, 1, 2)],
      );
    });

    test('two single deletes 2', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 6, null),
          _editOp(1, 9, 1, 14, null),
        ],
        <Range>[Range(1, 1, 1, 1), Range(1, 4, 1, 4)],
      );
    });

    test('multiline delete', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[_editOp(1, 1, 2, 6, null)],
        <Range>[Range(1, 1, 1, 1)],
      );
    });

    test('two unrelated multiline deletes', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 2, 6, null),
          _editOp(3, 1, 5, 5, null),
        ],
        <Range>[Range(1, 1, 1, 1), Range(2, 1, 2, 1)],
      );
    });

    test('two multiline deletes 1', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 2, 6, null),
          _editOp(2, 7, 4, 5, null),
        ],
        <Range>[Range(1, 1, 1, 1), Range(1, 2, 1, 2)],
      );
    });

    test('single replace', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 6, <String>['Hello world']),
        ],
        <Range>[Range(1, 1, 1, 12)],
      );
    });

    test('two replaces', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 6, <String>['Hello world']),
          _editOp(1, 7, 1, 8, <String>['How are you?']),
        ],
        <Range>[Range(1, 1, 1, 12), Range(1, 13, 1, 25)],
      );
    });

    test('many edits', () {
      _assertInverseEdits(
        model,
        <ValidAnnotatedEditOperation>[
          _editOp(1, 2, 1, 2, <String>['', '  ']),
          _editOp(1, 5, 1, 6, <String>['']),
          _editOp(1, 9, 1, 9, <String>['', '']),
        ],
        <Range>[Range(1, 2, 2, 3), Range(2, 6, 2, 6), Range(2, 9, 3, 1)],
      );
    });
  });

  group('PieceTreeTextBuffer._toSingleEditOperation', () {
    // Upstream drives `_toSingleEditOperation(ops)` directly with 1-9 edits and
    // compares the merged operation. The Dart helper is library-private and
    // only runs from `_reduceOperations` at 1000+ operations, so no public call
    // can reproduce the upstream input/output pair. Each upstream case is kept
    // as a documented skip (upstream `test(...)` name preserved).

    test(
      'one edit op is unchanged',
      () {
        // No public equivalent of the private `_toSingleEditOperation`.
      },
      skip:
          'Dart _toSingleEditOperation is library-private and only called '
          'at 1000+ operations; upstream calls it directly with 1-9 edits '
          '(README gap 12)',
    );

    test(
      'two edits on one line',
      () {
        // No public equivalent of the private `_toSingleEditOperation`.
      },
      skip:
          'Dart _toSingleEditOperation is library-private and only called '
          'at 1000+ operations; upstream calls it directly with 1-9 edits '
          '(README gap 12)',
    );

    test(
      'insert multiple newlines',
      () {
        // No public equivalent of the private `_toSingleEditOperation`.
      },
      skip:
          'Dart _toSingleEditOperation is library-private and only called '
          'at 1000+ operations; upstream calls it directly with 1-9 edits '
          '(README gap 12)',
    );

    test(
      'delete empty text',
      () {
        // No public equivalent of the private `_toSingleEditOperation`.
      },
      skip:
          'Dart _toSingleEditOperation is library-private and only called '
          'at 1000+ operations; upstream calls it directly with 1-9 edits '
          '(README gap 12)',
    );

    test(
      'two unrelated edits',
      () {
        // No public equivalent of the private `_toSingleEditOperation`.
      },
      skip:
          'Dart _toSingleEditOperation is library-private and only called '
          'at 1000+ operations; upstream calls it directly with 1-9 edits '
          '(README gap 12)',
    );

    test(
      'many edits',
      () {
        // No public equivalent of the private `_toSingleEditOperation`.
      },
      skip:
          'Dart _toSingleEditOperation is library-private and only called '
          'at 1000+ operations; upstream calls it directly with 1-9 edits '
          '(README gap 12)',
    );

    test(
      'many edits reversed',
      () {
        // No public equivalent of the private `_toSingleEditOperation`.
      },
      skip:
          'Dart _toSingleEditOperation is library-private and only called '
          'at 1000+ operations; upstream calls it directly with 1-9 edits '
          '(README gap 12)',
    );

    test(
      'replacing newlines 1',
      () {
        // No public equivalent of the private `_toSingleEditOperation`.
      },
      skip:
          'Dart _toSingleEditOperation is library-private and only called '
          'at 1000+ operations; upstream calls it directly with 1-9 edits '
          '(README gap 12)',
    );

    test(
      'replacing newlines 2',
      () {
        // No public equivalent of the private `_toSingleEditOperation`.
      },
      skip:
          'Dart _toSingleEditOperation is library-private and only called '
          'at 1000+ operations; upstream calls it directly with 1-9 edits '
          '(README gap 12)',
    );

    test(
      'advanced',
      () {
        // No public equivalent of the private `_toSingleEditOperation`.
      },
      skip:
          'Dart _toSingleEditOperation is library-private and only called '
          'at 1000+ operations; upstream calls it directly with 1-9 edits '
          '(README gap 12)',
    );

    test(
      'advanced simplified',
      () {
        // No public equivalent of the private `_toSingleEditOperation`.
      },
      skip:
          'Dart _toSingleEditOperation is library-private and only called '
          'at 1000+ operations; upstream calls it directly with 1-9 edits '
          '(README gap 12)',
    );
  });
}
