// Upstream: `src/vs/editor/test/common/model/modelEditOperation.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `TextModel.applyEdits` (`lib/src/monaco/editor_view/text_model.dart`
// → `lib/src/monaco/textbuffer/document.dart`), with edit operations built from
// `ValidAnnotatedEditOperation` (`lib/src/monaco/textbuffer/model_types.dart`).
//
// Upstream `assertSingleEditOp` applies one edit, checks the resulting line
// content, applies the returned inverse edit, checks the document is restored,
// and finally compares the operations returned by the second apply with the
// original one. All expectations below are copied from the upstream file
// (LINE1..LINE5 and the editedLines literals). All 8 upstream `test(...)`
// cases are ported.
//
// Adaptation note: upstream's `ISingleEditOperation` carries
// `forceMoveMarkers`, while the Dart `IValidEditOperation` returned by
// `applyEdits` does not. Upstream always runs `simplifyEdit`, which turns the
// flag into `edit.forceMoveMarkers || false`; every upstream edit literal sets
// it to `false`, so the comparison reduces to range + text, asserted here.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show IValidEditOperation, ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _line1 = 'My First Line';
const String _line2 = '\t\tMy Second Line';
const String _line3 = '    Third Line';
const String _line4 = '';
const String _line5 = '1';

ValidAnnotatedEditOperation _createSingleEditOp(
  String text,
  int positionLineNumber,
  int positionColumn, [
  int? selectionLineNumber,
  int? selectionColumn,
]) {
  final Range range = Range(
    selectionLineNumber ?? positionLineNumber,
    selectionColumn ?? positionColumn,
    positionLineNumber,
    positionColumn,
  );

  return ValidAnnotatedEditOperation(
    null,
    range,
    text,
    false, // forceMoveMarkers
    false, // isAutoWhitespaceEdit
    false, // isTracked
  );
}

void main() {
  group('Editor Model - Model Edit Operation', () {
    late TextModel model;

    setUp(() {
      const String text = '$_line1\r\n$_line2\n$_line3\n$_line4\r\n$_line5';
      model = TextModel.createFromString(text);
    });

    tearDown(() {
      model.dispose();
    });

    void assertSingleEditOp(
      ValidAnnotatedEditOperation singleEditOp,
      List<String> editedLines,
    ) {
      final List<ValidAnnotatedEditOperation> editOp =
          <ValidAnnotatedEditOperation>[singleEditOp];

      final List<IValidEditOperation> inverseEditOp =
          model.applyEdits(editOp, computeUndoEdits: true);

      expect(model.getLineCount(), editedLines.length);
      for (int i = 0; i < editedLines.length; i++) {
        expect(model.getLineContent(i + 1), editedLines[i]);
      }

      final List<IValidEditOperation> originalOp = model.applyEdits(
        <ValidAnnotatedEditOperation>[
          for (final IValidEditOperation op in inverseEditOp)
            ValidAnnotatedEditOperation(
              op.identifier,
              op.range,
              op.text,
              false,
              false,
              false,
            ),
        ],
        computeUndoEdits: true,
      );

      expect(model.getLineCount(), 5);
      expect(model.getLineContent(1), _line1);
      expect(model.getLineContent(2), _line2);
      expect(model.getLineContent(3), _line3);
      expect(model.getLineContent(4), _line4);
      expect(model.getLineContent(5), _line5);

      expect(originalOp.length, editOp.length);
      for (int i = 0; i < editOp.length; i++) {
        expect(originalOp[i].range.toString(), editOp[i].range.toString());
        expect(originalOp[i].text, editOp[i].text);
      }
    }

    test('Insert inline', () {
      assertSingleEditOp(
        _createSingleEditOp('a', 1, 1),
        <String>['a$_line1', _line2, _line3, _line4, _line5],
      );
    });

    test('Replace inline/inline 1', () {
      assertSingleEditOp(
        _createSingleEditOp(' incredibly awesome', 1, 3),
        <String>['My incredibly awesome First Line', _line2, _line3, _line4, _line5],
      );
    });

    test('Replace inline/inline 2', () {
      assertSingleEditOp(
        _createSingleEditOp(' with text at the end.', 1, 14),
        <String>[
          'My First Line with text at the end.',
          _line2,
          _line3,
          _line4,
          _line5,
        ],
      );
    });

    test('Replace inline/inline 3', () {
      assertSingleEditOp(
        _createSingleEditOp('My new First Line.', 1, 1, 1, 14),
        <String>['My new First Line.', _line2, _line3, _line4, _line5],
      );
    });

    test('Replace inline/multi line 1', () {
      assertSingleEditOp(
        _createSingleEditOp('My new First Line.', 1, 1, 3, 15),
        <String>['My new First Line.', _line4, _line5],
      );
    });

    test('Replace inline/multi line 2', () {
      assertSingleEditOp(
        _createSingleEditOp('My new First Line.', 1, 2, 3, 15),
        <String>['MMy new First Line.', _line4, _line5],
      );
    });

    test('Replace inline/multi line 3', () {
      assertSingleEditOp(
        _createSingleEditOp('My new First Line.', 1, 2, 3, 2),
        <String>['MMy new First Line.   Third Line', _line4, _line5],
      );
    });

    test('Replace muli line/multi line', () {
      assertSingleEditOp(
        _createSingleEditOp('1\n2\n3\n4\n', 1, 1),
        <String>['1', '2', '3', '4', _line1, _line2, _line3, _line4, _line5],
      );
    });
  });
}
