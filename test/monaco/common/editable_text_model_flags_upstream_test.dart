// Upstream: `src/vs/editor/test/common/model/editableTextModel.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Scope: three suites of that file whose harness only needs a `TextModel`:
//   * `EditorModel - EditableTextModel.applyEdits updates mightContainRTL`
//     (6 upstream cases)
//   * `EditorModel - EditableTextModel.applyEdits updates mightContainNonBasicASCII`
//     (5 upstream cases)
//   * `EditorModel - EditableTextModel.applyEdits` (39 upstream cases that go
//     through the shared helper `testApplyEditsWithSyncedModels`)
// The remaining upstream cases of the same file are out of scope:
//   * 2 `overlapping edits` cases expect a throw for invalid overlapping input;
//   * 2 `change while emitting events` cases need raw change events while an
//     edit is being emitted;
//   * 3 `issue #1580` / `issue #47733` / `issue #48741` assert EOL and undo-stack
//     internals;
//   * 5 `CRLF edit normalization` cases live in another suite and are claimed by
//     the EOL normalization evidence file.
// Upstream `testApplyEditsWithSyncedModels` also drives a `MirrorTextModel`
// (`src/vs/editor/common/model/mirrorTextModel.ts`) and asserts an
// offset<->position walk; that class is not ported, so the mirror assertions are
// not transcribed (they are not part of the upstream `assert` literals either).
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
    show IValidEditOperation, ValidAnnotatedEditOperation;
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

/// Re-applies upstream `IValidEditOperation`s as annotated edit operations.
List<ValidAnnotatedEditOperation> _reapply(List<IValidEditOperation> ops) =>
    ops
        .map((IValidEditOperation edit) => ValidAnnotatedEditOperation(
              edit.identifier,
              edit.range,
              edit.text,
              false, // forceMoveMarkers
              false, // isAutoWhitespaceEdit
              false, // isTracked
            ))
        .toList();

/// Upstream `simplifyEdit` for the inverse-of-inverse edits.
List<Map<String, Object>> _simplifyInverse(List<IValidEditOperation> ops) =>
    ops
        .map((IValidEditOperation edit) => <String, Object>{
              'range': edit.range,
              'text': edit.text,
              'forceMoveMarkers': false,
            })
        .toList();

/// Upstream `simplifyEdit` for the input edit operations.
List<Map<String, Object>> _simplifyOriginal(
        List<ValidAnnotatedEditOperation> ops) =>
    ops
        .map((ValidAnnotatedEditOperation edit) => <String, Object>{
              'range': edit.range,
              'text': edit.text ?? '',
              'forceMoveMarkers': edit.forceMoveMarkers,
            })
        .toList();

/// Port of upstream `testApplyEditsWithSyncedModels(original, edits, expected,
/// inputEditsAreInvalid)`.
void _testApplyEditsWithSyncedModels(
  List<String> original,
  List<ValidAnnotatedEditOperation> edits,
  List<String> expected, {
  bool inputEditsAreInvalid = false,
}) {
  final String originalStr = original.join('\n');
  final String expectedStr = expected.join('\n');

  final TextModel model = TextModel.createFromString(originalStr);
  addTearDown(model.dispose);

  // Apply edits & collect inverse edits.
  final List<IValidEditOperation> inverseEdits =
      model.applyEdits(edits, computeUndoEdits: true);

  // Assert edits produced expected result.
  expect(model.getValue(), expectedStr);

  // Apply the inverse edits.
  final List<IValidEditOperation> inverseInverseEdits =
      model.applyEdits(_reapply(inverseEdits), computeUndoEdits: true);

  // Assert the inverse edits brought back model to original state.
  expect(model.getValue(), originalStr);

  if (!inputEditsAreInvalid) {
    // Assert the inverse of the inverse edits are the original edits.
    expect(_simplifyInverse(inverseInverseEdits), _simplifyOriginal(edits));
  }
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

  group(
      'EditorModel - EditableTextModel.applyEdits '
      '(upstream common/model/editableTextModel.test.ts)', () {

    test('high-low surrogates 1', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          '📚some',
          'very nice',
          'text',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 2, 1, 2, <String>['a']),
        ],
        <String>[
          'a📚some',
          'very nice',
          'text',
        ],
        inputEditsAreInvalid: true,
      );
    });

    test('high-low surrogates 2', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          '📚some',
          'very nice',
          'text',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 2, 1, 3, <String>['a']),
        ],
        <String>[
          'asome',
          'very nice',
          'text',
        ],
        inputEditsAreInvalid: true,
      );
    });

    test('high-low surrogates 3', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          '📚some',
          'very nice',
          'text',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 2, <String>['a']),
        ],
        <String>[
          'asome',
          'very nice',
          'text',
        ],
        inputEditsAreInvalid: true,
      );
    });

    test('high-low surrogates 4', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          '📚some',
          'very nice',
          'text',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 3, <String>['a']),
        ],
        <String>[
          'asome',
          'very nice',
          'text',
        ],
        inputEditsAreInvalid: true,
      );
    });

    test('Bug 19872: Undo is funky', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'something',
          ' A',
          '',
          ' B',
          'something else',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(2, 1, 2, 2, <String>['']),
          _editOp(3, 1, 4, 2, <String>['']),
        ],
        <String>[
          'something',
          'A',
          'B',
          'something else',
        ],
      );
    });

    test('Bug 19872: Undo is funky (2)', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'something',
          'A',
          'B',
          'something else',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(2, 1, 2, 1, <String>[' ']),
          _editOp(3, 1, 3, 1, <String>['', ' ']),
        ],
        <String>[
          'something',
          ' A',
          '',
          ' B',
          'something else',
        ],
      );
    });

    test('insert empty text', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['']),
        ],
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
      );
    });

    test('last op is no-op', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 2, <String>['']),
          _editOp(4, 1, 4, 1, <String>['']),
        ],
        <String>[
          'y First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
      );
    });

    test('insert text without newline 1', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['foo ']),
        ],
        <String>[
          'foo My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
      );
    });

    test('insert text without newline 2', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 3, 1, 3, <String>[' foo']),
        ],
        <String>[
          'My foo First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
      );
    });

    test('insert one newline', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 4, 1, 4, <String>['', '']),
        ],
        <String>[
          'My ',
          'First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
      );
    });

    test('insert text with one newline', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 3, 1, 3, <String>[' new line', 'No longer']),
        ],
        <String>[
          'My new line',
          'No longer First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
      );
    });

    test('insert text with two newlines', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 3, 1, 3, <String>[' new line', 'One more line in the middle', 'No longer']),
        ],
        <String>[
          'My new line',
          'One more line in the middle',
          'No longer First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
      );
    });

    test('insert text with many newlines', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 3, 1, 3, <String>['', '', '', '', '']),
        ],
        <String>[
          'My',
          '',
          '',
          '',
          ' First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
      );
    });

    test('insert multiple newlines', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 3, 1, 3, <String>['', '', '', '', '']),
          _editOp(3, 15, 3, 15, <String>['a', 'b']),
        ],
        <String>[
          'My',
          '',
          '',
          '',
          ' First Line',
          '\t\tMy Second Line',
          '    Third Linea',
          'b',
          '',
          '1',
        ],
      );
    });

    test('delete empty text', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['']),
        ],
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
      );
    });

    test('delete text from one line', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 2, <String>['']),
        ],
        <String>[
          'y First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
      );
    });

    test('delete text from one line 2', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 3, <String>['a']),
        ],
        <String>[
          'a First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
      );
    });

    test('delete all text from a line', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 14, <String>['']),
        ],
        <String>[
          '',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
      );
    });

    test('delete text from two lines', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 4, 2, 6, <String>['']),
        ],
        <String>[
          'My Second Line',
          '    Third Line',
          '',
          '1',
        ],
      );
    });

    test('delete text from many lines', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 4, 3, 5, <String>['']),
        ],
        <String>[
          'My Third Line',
          '',
          '1',
        ],
      );
    });

    test('delete everything', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '1',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 5, 2, <String>['']),
        ],
        <String>[
          '',
        ],
      );
    });

    test('two unrelated edits', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'My First Line',
          '\t\tMy Second Line',
          '    Third Line',
          '',
          '123',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(2, 1, 2, 3, <String>['\t']),
          _editOp(3, 1, 3, 5, <String>['']),
        ],
        <String>[
          'My First Line',
          '\tMy Second Line',
          'Third Line',
          '',
          '123',
        ],
      );
    });

    test('two edits on one line', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\t<!@#fifth#@!>\t\t',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(5, 3, 5, 7, <String>['']),
          _editOp(5, 12, 5, 16, <String>['']),
        ],
        <String>[
          '\t\tfirst\t    ',
          '\t\tsecond line',
          '\tthird line',
          'fourth line',
          '\t\tfifth\t\t',
        ],
      );
    });

    test('many edits', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          '{"x" : 1}',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 2, 1, 2, <String>['\n  ']),
          _editOp(1, 5, 1, 6, <String>['']),
          _editOp(1, 9, 1, 9, <String>['\n']),
        ],
        <String>[
          '{',
          '  "x": 1',
          '}',
        ],
      );
    });

    test('many edits reversed', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          '{',
          '  "x": 1',
          '}',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 2, 2, 3, <String>['']),
          _editOp(2, 6, 2, 6, <String>[' ']),
          _editOp(2, 9, 3, 1, <String>['']),
        ],
        <String>[
          '{"x" : 1}',
        ],
      );
    });

    test('replacing newlines 1', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          '{',
          '"a": true,',
          '',
          '"b": true',
          '}',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 2, 2, 1, <String>['', '\t']),
          _editOp(2, 11, 4, 1, <String>['', '\t']),
        ],
        <String>[
          '{',
          '\t"a": true,',
          '\t"b": true',
          '}',
        ],
      );
    });

    test('replacing newlines 2', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'some text',
          'some more text',
          'now comes an empty line',
          '',
          'after empty line',
          'and the last line',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 5, 3, 1, <String>[' text', 'some more text', 'some more text']),
          _editOp(3, 2, 4, 1, <String>['o more lines', 'asd', 'asd', 'asd']),
          _editOp(5, 1, 5, 6, <String>['zzzzzzzz']),
          _editOp(5, 11, 6, 16, <String>['1', '2', '3', '4']),
        ],
        <String>[
          'some text',
          'some more text',
          'some more textno more lines',
          'asd',
          'asd',
          'asd',
          'zzzzzzzz empt1',
          '2',
          '3',
          '4ne',
        ],
      );
    });

    test('advanced 1', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          ' {       "d": [',
          '             null',
          '        ] /*comment*/',
          '        ,"e": /*comment*/ [null] }',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 2, <String>['']),
          _editOp(1, 3, 1, 10, <String>['', '  ']),
          _editOp(1, 16, 2, 14, <String>['', '    ']),
          _editOp(2, 18, 3, 9, <String>['', '  ']),
          _editOp(3, 22, 4, 9, <String>['']),
          _editOp(4, 10, 4, 10, <String>['', '  ']),
          _editOp(4, 28, 4, 28, <String>['', '    ']),
          _editOp(4, 32, 4, 32, <String>['', '  ']),
          _editOp(4, 33, 4, 34, <String>['', '']),
        ],
        <String>[
          '{',
          '  "d": [',
          '    null',
          '  ] /*comment*/,',
          '  "e": /*comment*/ [',
          '    null',
          '  ]',
          '}',
        ],
      );
    });

    test('advanced simplified', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          '   abc',
          ' ,def',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 4, <String>['']),
          _editOp(1, 7, 2, 2, <String>['']),
          _editOp(2, 3, 2, 3, <String>['', '']),
        ],
        <String>[
          'abc,',
          'def',
        ],
      );
    });

    test('issue #144', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'package caddy',
          '',
          'func main() {',
          '\tfmt.Println("Hello World! :)")',
          '}',
          '',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 6, 1, <String>['package caddy', '', 'import "fmt"', '', 'func main() {', '\tfmt.Println("Hello World! :)")', '}', '']),
        ],
        <String>[
          'package caddy',
          '',
          'import "fmt"',
          '',
          'func main() {',
          '\tfmt.Println("Hello World! :)")',
          '}',
          '',
        ],
      );
    });

    test('issue #2586 Replacing selected end-of-line with newline locks up the document', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'something',
          'interesting',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 10, 2, 1, <String>['', '']),
        ],
        <String>[
          'something',
          'interesting',
        ],
      );
    });

    test('issue #3980', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'class A {',
          '    someProperty = false;',
          '    someMethod() {',
          '    this.someMethod();',
          '    }',
          '}',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 8, 1, 9, <String>['', '']),
          _editOp(3, 17, 3, 18, <String>['', '']),
          _editOp(3, 18, 3, 18, <String>['    ']),
          _editOp(4, 5, 4, 5, <String>['    ']),
        ],
        <String>[
          'class A',
          '{',
          '    someProperty = false;',
          '    someMethod()',
          '    {',
          '        this.someMethod();',
          '    }',
          '}',
        ],
      );
    });

    test('touching edits: two inserts at the same position', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'hello world',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['a']),
          _editOp(1, 1, 1, 1, <String>['b']),
        ],
        <String>[
          'abhello world',
        ],
      );
    });

    test('touching edits: insert and replace touching', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'hello world',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['b']),
          _editOp(1, 1, 1, 3, <String>['ab']),
        ],
        <String>[
          'babllo world',
        ],
      );
    });

    test('touching edits: two touching replaces', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'hello world',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 2, <String>['H']),
          _editOp(1, 2, 1, 3, <String>['E']),
        ],
        <String>[
          'HEllo world',
        ],
      );
    });

    test('touching edits: two touching deletes', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'hello world',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 2, <String>['']),
          _editOp(1, 2, 1, 3, <String>['']),
        ],
        <String>[
          'llo world',
        ],
      );
    });

    test('touching edits: insert and replace', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'hello world',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 1, <String>['H']),
          _editOp(1, 1, 1, 3, <String>['e']),
        ],
        <String>[
          'Hello world',
        ],
      );
    });

    test('touching edits: replace and insert', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'hello world',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 1, 1, 3, <String>['H']),
          _editOp(1, 3, 1, 3, <String>['e']),
        ],
        <String>[
          'Hello world',
        ],
      );
    });

  });
}
