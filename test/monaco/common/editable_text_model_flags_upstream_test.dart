// Upstream: `src/vs/editor/test/common/model/editableTextModel.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Scope: the two suites of that file whose harness only needs a `TextModel`
// (ModelT applyEdits + flags):
//   * `EditorModel - EditableTextModel.applyEdits updates mightContainRTL`
//     (6 upstream cases)
//   * `EditorModel - EditableTextModel.applyEdits updates mightContainNonBasicASCII`
//     (5 upstream cases)
// The remaining suites of the same upstream file drive
// `testApplyEditsWithSyncedModels`, which needs `MirrorTextModel`
// (`src/vs/editor/common/model/mirrorTextModel.ts`); that class is not ported,
// so those cases are out of scope (see README.md).
//
// Every `expect` below is the upstream `assert.strictEqual(before/after)` pair,
// with the original text and edit operations copied verbatim.
//
// Out-of-range edit adaptation: upstream `TextModel.applyEdits` clamps edit
// ranges through `_validateRangeRelaxedNoAllocations`; the Dart port's
// `applyEdits` does not clamp by itself, so the two upstream "delete" edits
// `(1,1)-(10,10)` are passed through the Dart model's public
// `validateRange(range)` (upstream's `validateRange`, documented 1:1) before
// being applied. This reproduces what upstream's applyEdits does internally; it
// does not change any expected flag value.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

ValidAnnotatedEditOperation _editOp(
  int startLineNumber,
  int startColumn,
  int endLineNumber,
  int endColumn,
  List<String> text,
) {
  return ValidAnnotatedEditOperation(
    null,
    Range(startLineNumber, startColumn, endLineNumber, endColumn),
    text.join('\n'),
    false,
    false,
    false,
  );
}

/// Mirrors upstream `testApplyEdits(original, edits, before, after)` for
/// `mightContainRTL`.
void _testApplyEditsRtl(
  List<String> original,
  List<ValidAnnotatedEditOperation> edits,
  bool before,
  bool after, {
  bool clampEditRanges = false,
}) {
  final TextModel model = TextModel.createFromString(original.join('\n'));
  model.setEOL(EndOfLineSequence.lf);

  expect(model.mightContainRTL(), before);
  final List<ValidAnnotatedEditOperation> ops = clampEditRanges
      ? <ValidAnnotatedEditOperation>[
          for (final ValidAnnotatedEditOperation op in edits)
            ValidAnnotatedEditOperation(
              op.identifier,
              model.validateRange(op.range),
              op.text,
              op.forceMoveMarkers,
              op.isAutoWhitespaceEdit,
              op.isTracked,
            ),
        ]
      : edits;
  model.applyEdits(ops);
  expect(model.mightContainRTL(), after);
  model.dispose();
}

/// Mirrors upstream `testApplyEdits(original, edits, before, after)` for
/// `mightContainNonBasicASCII`.
void _testApplyEditsNonBasicAscii(
  List<String> original,
  List<ValidAnnotatedEditOperation> edits,
  bool before,
  bool after, {
  bool clampEditRanges = false,
}) {
  final TextModel model = TextModel.createFromString(original.join('\n'));
  model.setEOL(EndOfLineSequence.lf);

  expect(model.mightContainNonBasicASCII(), before);
  final List<ValidAnnotatedEditOperation> ops = clampEditRanges
      ? <ValidAnnotatedEditOperation>[
          for (final ValidAnnotatedEditOperation op in edits)
            ValidAnnotatedEditOperation(
              op.identifier,
              model.validateRange(op.range),
              op.text,
              op.forceMoveMarkers,
              op.isAutoWhitespaceEdit,
              op.isTracked,
            ),
        ]
      : edits;
  model.applyEdits(ops);
  expect(model.mightContainNonBasicASCII(), after);
  model.dispose();
}

void main() {
  group(
      'EditorModel - EditableTextModel.applyEdits updates mightContainRTL '
      '(upstream common/model/editableTextModel.test.ts)', () {
    test('start with RTL, insert LTR', () {
      _testApplyEditsRtl(
        <String>['Hello,\nזוהי עובדה מבוססת שדעתו'],
        <ValidAnnotatedEditOperation>[_editOp(1, 1, 1, 1, <String>['hello'])],
        true,
        true,
      );
    });

    test('start with RTL, delete RTL', () {
      _testApplyEditsRtl(
        <String>['Hello,\nזוהי עובדה מבוססת שדעתו'],
        <ValidAnnotatedEditOperation>[_editOp(1, 1, 10, 10, <String>[''])],
        true,
        true,
        clampEditRanges: true,
      );
    });

    test('start with RTL, insert RTL', () {
      _testApplyEditsRtl(
        <String>['Hello,\nזוהי עובדה מבוססת שדעתו'],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['هناك حقيقة مثبتة منذ زمن طويل'])
        ],
        true,
        true,
      );
    });

    test('start with LTR, insert LTR', () {
      _testApplyEditsRtl(
        <String>['Hello,\nworld!'],
        <ValidAnnotatedEditOperation>[_editOp(1, 1, 1, 1, <String>['hello'])],
        false,
        false,
      );
    });

    test('start with LTR, insert RTL 1', () {
      _testApplyEditsRtl(
        <String>['Hello,\nworld!'],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['هناك حقيقة مثبتة منذ زمن طويل'])
        ],
        false,
        true,
      );
    });

    test('start with LTR, insert RTL 2', () {
      _testApplyEditsRtl(
        <String>['Hello,\nworld!'],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['זוהי עובדה מבוססת שדעתו'])
        ],
        false,
        true,
      );
    });
  });

  group('EditorModel - EditableTextModel.applyEdits updates '
      'mightContainNonBasicASCII (upstream common/model/editableTextModel.test.ts)',
      () {
    test('start with NON-ASCII, insert ASCII', () {
      _testApplyEditsNonBasicAscii(
        <String>['Hello,\nZürich'],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['hello', 'second line'])
        ],
        true,
        true,
      );
    });

    test('start with NON-ASCII, delete NON-ASCII', () {
      _testApplyEditsNonBasicAscii(
        <String>['Hello,\nZürich'],
        <ValidAnnotatedEditOperation>[_editOp(1, 1, 10, 10, <String>[''])],
        true,
        true,
        clampEditRanges: true,
      );
    });

    test('start with NON-ASCII, insert NON-ASCII', () {
      _testApplyEditsNonBasicAscii(
        <String>['Hello,\nZürich'],
        <ValidAnnotatedEditOperation>[_editOp(1, 1, 1, 1, <String>['Zürich'])],
        true,
        true,
      );
    });

    test('start with ASCII, insert ASCII', () {
      _testApplyEditsNonBasicAscii(
        <String>['Hello,\nworld!'],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['hello', 'second line'])
        ],
        false,
        false,
      );
    });

    test('start with ASCII, insert NON-ASCII', () {
      _testApplyEditsNonBasicAscii(
        <String>['Hello,\nworld!'],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['Zürich', 'Zürich'])
        ],
        false,
        true,
      );
    });
  });
}
