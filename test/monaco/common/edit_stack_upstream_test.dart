// Upstream: `src/vs/editor/test/common/model/editStack.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `SingleModelEditStackData`
// (`lib/src/monaco/textbuffer/edit_stack.dart`, a documented 1:1 port of
// `src/vs/editor/common/model/editStack.ts`).
//
// Upstream has a single test, `issue #118041: unicode character undo bug`: it
// builds one `SingleModelEditStackData`, serializes it, deserializes the
// buffer, and `assert.deepStrictEqual`s the result against the original.
// The constructor arguments (versions 1/2, both EOLs `LF`, the two cursor
// states, and the one `TextChange(428, '\uFEFF', 428, '')`) and the expectation
// (field-for-field equality after the round trip) are copied verbatim.
//
// Dart has no structural equality on these classes, so the deep-equality
// assertion is expressed as explicit per-field expectations instead of
// rewriting the values.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/edit_stack.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_types.dart'
    show EndOfLineSequence;
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/text_change.dart';

void main() {
  group('EditStack', () {
    test('issue #118041: unicode character undo bug', () {
      final SingleModelEditStackData stackData = SingleModelEditStackData(
        1,
        2,
        EndOfLineSequence.lf,
        EndOfLineSequence.lf,
        <Selection>[Selection(10, 2, 10, 2)],
        <Selection>[Selection(10, 1, 10, 1)],
        <TextChange>[const TextChange(428, '\uFEFF', 428, '')],
      );

      final Uint8List buff = stackData.serialize();
      final SingleModelEditStackData actual =
          SingleModelEditStackData.deserialize(buff);

      // Upstream: assert.deepStrictEqual(actual, stackData).
      expect(actual.beforeVersionId, 1);
      expect(actual.afterVersionId, 2);
      expect(actual.beforeEOL, EndOfLineSequence.lf);
      expect(actual.afterEOL, EndOfLineSequence.lf);

      expect(actual.beforeCursorState, isNotNull);
      expect(actual.beforeCursorState!.length, 1);
      expect(actual.beforeCursorState![0].selectionStartLineNumber, 10);
      expect(actual.beforeCursorState![0].selectionStartColumn, 2);
      expect(actual.beforeCursorState![0].positionLineNumber, 10);
      expect(actual.beforeCursorState![0].positionColumn, 2);

      expect(actual.afterCursorState, isNotNull);
      expect(actual.afterCursorState!.length, 1);
      expect(actual.afterCursorState![0].selectionStartLineNumber, 10);
      expect(actual.afterCursorState![0].selectionStartColumn, 1);
      expect(actual.afterCursorState![0].positionLineNumber, 10);
      expect(actual.afterCursorState![0].positionColumn, 1);

      expect(actual.changes.length, 1);
      expect(actual.changes[0].oldPosition, 428);
      expect(actual.changes[0].oldText, '\uFEFF');
      expect(actual.changes[0].newPosition, 428);
      expect(actual.changes[0].newText, '');
    });
  });
}
