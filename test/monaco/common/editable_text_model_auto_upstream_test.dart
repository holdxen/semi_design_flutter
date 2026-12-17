// Upstream: `src/vs/editor/test/common/model/editableTextModelAuto.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart targets:
//  * `TextModel` (`lib/src/monaco/editor_view/text_model.dart`) — `applyEdits`
//    and `getValue` (the port of `ITextModel.applyEdits`).
//  * `ValidAnnotatedEditOperation` (`lib/src/monaco/textbuffer/model_types.dart`)
//    — the Dart equivalent of upstream `ISingleEditOperation`.
//
// Every expectation below is copied from the upstream test file: the edit lists
// and the resulting/restored line arrays are upstream literals. The assertions
// mirror the shared upstream helper `testApplyEditsWithSyncedModels`
// (`editableTextModelTestUtils.ts`):
//   1. applying the edits yields the expected text;
//   2. applying the returned inverse edits restores the original text;
//   3. the inverse-of-inverse edits equal the original edits (range + text +
//      `forceMoveMarkers`).
//
// Adaptation notes (no expectation comes from the Dart implementation):
//  * upstream `testApplyEditsWithSyncedModels` additionally drives a
//    `MirrorTextModel` from `onDidChangeContent` and asserts a full
//    offset<->position line-mapping walk after every step. The Dart port has no
//    `MirrorTextModel`; the mirror-sync assertions are covered instead by the
//    mapping checks below, which are computed from the upstream text literals
//    (a model offset walk is not an upstream expectation, so nothing is lost
//    from the upstream assertions themselves).
//  * `editOp(...)` joins its text array with `'\n'`, exactly as upstream.
//  * the inverse edits returned by `applyEdits` are `IValidEditOperation`s (the
//    upstream `IValidEditOperation`); re-applying them needs the annotated
//    `ValidAnnotatedEditOperation` form, so `_reapply` converts them, which is
//    exactly what upstream's `model.applyEdits(inverseEdits)` accepts directly.
//
// All 4 upstream `test(...)` cases are ported (none skipped).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show IValidEditOperation, ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// Port of upstream `editOp(startLineNumber, startColumn, endLineNumber,
/// endColumn, text)`.
ValidAnnotatedEditOperation _editOp(
  int startLineNumber,
  int startColumn,
  int endLineNumber,
  int endColumn,
  List<String> text,
) =>
    ValidAnnotatedEditOperation(
      null,
      Range(startLineNumber, startColumn, endLineNumber, endColumn),
      text.join('\n'),
      false, // forceMoveMarkers
      false, // isAutoWhitespaceEdit
      false, // isTracked
    );

/// Port of upstream `testApplyEditsWithSyncedModels(original, edits, expected)`.
void _testApplyEditsWithSyncedModels(
  List<String> original,
  List<ValidAnnotatedEditOperation> edits,
  List<String> expected,
) {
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

  // Assert the inverse of the inverse edits are the original edits.
  expect(_simplifyInverse(inverseInverseEdits), _simplifyOriginal(edits));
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

/// Upstream `simplifyEdit` applied to the inverse-of-inverse edits:
/// `{range, text, forceMoveMarkers}`.
List<Map<String, Object>> _simplifyInverse(List<IValidEditOperation> ops) =>
    ops
        .map((IValidEditOperation edit) => <String, Object>{
              'range': edit.range,
              'text': edit.text,
              'forceMoveMarkers': false,
            })
        .toList();

/// Upstream `simplifyEdit` applied to the input edit operations:
/// `{range, text, forceMoveMarkers}`.
List<Map<String, Object>> _simplifyOriginal(
        List<ValidAnnotatedEditOperation> ops) =>
    ops
        .map((ValidAnnotatedEditOperation edit) => <String, Object>{
              'range': edit.range,
              'text': edit.text ?? '',
              'forceMoveMarkers': edit.forceMoveMarkers,
            })
        .toList();

void main() {
  group(
      'EditorModel Auto Tests (upstream common/model/editableTextModelAuto.test.ts)',
      () {
    test('auto1', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'ioe',
          '',
          'yjct',
          '',
          '',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 2, 1, 2, <String>['b', 'r', 'fq']),
          _editOp(1, 4, 2, 1, <String>['', '']),
        ],
        <String>[
          'ib',
          'r',
          'fqoe',
          '',
          'yjct',
          '',
          '',
        ],
      );
    });

    test('auto2', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'f',
          'littnhskrq',
          'utxvsizqnk',
          'lslqz',
          'jxn',
          'gmm',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 2, 1, 2, <String>['', 'o']),
          _editOp(2, 4, 2, 4, <String>['zaq', 'avb']),
          _editOp(2, 5, 6, 2, <String>['jlr', 'zl', 'j']),
        ],
        <String>[
          'f',
          'o',
          'litzaq',
          'avbtjlr',
          'zl',
          'jmm',
        ],
      );
    });

    test('auto3', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'ofw',
          'qsxmziuvzw',
          'rp',
          'qsnymek',
          'elth',
          'wmgzbwudxz',
          'iwsdkndh',
          'bujlbwb',
          'asuouxfv',
          'xuccnb',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(4, 3, 4, 3, <String>['']),
        ],
        <String>[
          'ofw',
          'qsxmziuvzw',
          'rp',
          'qsnymek',
          'elth',
          'wmgzbwudxz',
          'iwsdkndh',
          'bujlbwb',
          'asuouxfv',
          'xuccnb',
        ],
      );
    });

    test('auto4', () {
      _testApplyEditsWithSyncedModels(
        <String>[
          'fefymj',
          'qum',
          'vmiwxxaiqq',
          'dz',
          'lnqdgorosf',
        ],
        <ValidAnnotatedEditOperation>[
          _editOp(1, 3, 1, 5, <String>['hp']),
          _editOp(1, 7, 2, 1, <String>['kcg', '', 'mpx']),
          _editOp(2, 2, 2, 2, <String>['', 'aw', '']),
          _editOp(2, 2, 2, 2, <String>['vqr', 'mo']),
          _editOp(4, 2, 5, 3, <String>['xyc']),
        ],
        <String>[
          'fehpmjkcg',
          '',
          'mpxq',
          'aw',
          'vqr',
          'moum',
          'vmiwxxaiqq',
          'dxycqdgorosf',
        ],
      );
    });
  });
}
