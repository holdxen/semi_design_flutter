// Controller-level tests for `applyTextInput`'s `isDoingComposition` flag:
// the typing interceptors that live inside the controller seam — the
// auto-indent attempt and the simple-character overtype — must behave per
// upstream while the flag is set, and byte-for-byte unchanged when it is
// not (the default).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursor.ts:578` —
//     `typeWithInterceptors(!!this._compositionState, ...)`.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:31-32` —
//     `AutoIndentOperation.getEdits` runs only when
//     `!isDoingComposition && _isAutoIndentType(...)`.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:557-563` —
//     `SimpleCharacterTypeOperation` picks `ReplaceOvertypeCommand` from
//     `config.inputMode === 'overtype' && !isDoingComposition`, so a
//     composition inserts instead of overtyping.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:413-426` —
//     `CompositionEndOvertypeOperation` is the composition *commit's* overtype
//     step: it runs only for `config.inputMode === 'overtype'` and builds one
//     `ReplaceOvertypeCommandOnCompositionEnd(composition.insertedTextRange)`
//     per `CompositionOutcome` (`replaceCommand.ts:138-163` deletes
//     `text.length` characters after the committed range), reached from
//     `compositionEndWithInterceptors` (`cursorTypeOperations.ts:91-93` for a
//     non-single-character outcome, `:159-162` as the final fallback).
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:804-827` —
//     `CompositionOperation` (a preedit update) is a plain replace: no
//     auto-closing, surround or skip-over interceptor, which is the gate the
//     `isCompositionCommit` flag now implements.
//   * `src/vs/editor/test/browser/controller/upstream_input_parity_test`'s
//     upstream source: `src/vs/editor/test/common/cursor/cursor.test.ts`
//     overtype cases; the flag=false expectation here is the port's existing
//     `E10 multi-cursor overtype` oracle
//     (`test/monaco/controller/upstream_input_parity_test.dart:441-453`).
//
// The electric-character interceptor is gated by the same flag but is
// covered through the input bridge in
// `test/monaco/input/text_input_bridge_composition_test.dart`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

MonacoEditorController _overtypeController() {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'ab\ncd',
    options: MonacoEditorOptions(detectIndentation: false, overtype: true),
  );
  addTearDown(controller.dispose);
  controller.setSelections(<Selection>[caret(1, 2), caret(2, 2)]);
  return controller;
}

MonacoEditorController _autoIndentController() {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'if (x) {\n        ',
    languageId: 'dart',
    options: MonacoEditorOptions(
      detectIndentation: false,
      autoIndent: MonacoAutoIndent.full,
    ),
  );
  addTearDown(controller.dispose);
  controller.setSelections(<Selection>[caret(2, 9)]);
  return controller;
}

void main() {
  group('SimpleCharacterTypeOperation overtype gate (:561)', () {
    test('ordinary multi-cursor typing still overtypes (flag defaults false)',
        () {
      final MonacoEditorController controller = _overtypeController();
      controller.applyTextInput(
        'aXb\ncd',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
      );
      // `E10 multi-cursor overtype`: `ReplaceOvertypeCommand` replaces the
      // next character at every cursor.
      expect(controller.value, 'aX\ncX');
      expect(controller.selections, <Selection>[caret(1, 3), caret(2, 3)]);
    });

    test('a composition edit inserts at every cursor instead of overtyping '
        '(cursorTypeEditOperations.ts:561)', () {
      final MonacoEditorController controller = _overtypeController();
      controller.applyTextInput(
        'aXb\ncd',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
        isDoingComposition: true,
      );
      // `config.inputMode === 'overtype' && !isDoingComposition` is false
      // while composing, so `SimpleCharacterTypeOperation` builds a plain
      // `ReplaceCommand` for every selection: the `b` and the `d` survive.
      expect(controller.value, 'aXb\ncXd');
      expect(controller.selections, <Selection>[caret(1, 3), caret(2, 3)]);
    });

    test('a composition commit overtypes at every cursor instead '
        '(CompositionEndOvertypeOperation, :413-426)', () {
      final MonacoEditorController controller = _overtypeController();
      controller.applyTextInput(
        'aXb\ncd',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
        isDoingComposition: true,
        isCompositionCommit: true,
      );
      // The commit is `compositionEndWithInterceptors`, which falls through to
      // `CompositionEndOvertypeOperation` in overtype mode: every cursor
      // replaces the character that followed the committed one (`b` and `d`).
      expect(controller.value, 'aX\ncX');
      expect(controller.selections, <Selection>[caret(1, 3), caret(2, 3)]);
    });
  });

  group('composition-end auto-closing gate (cursorTypeOperations.ts:152-154)', () {
    test('a preedit update never auto-closes, the commit does', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb',
        languageId: 'dart',
        options: MonacoEditorOptions(detectIndentation: false),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 2), caret(2, 2)]);

      // Preedit: `CompositionOperation` (`cursorTypeEditOperations.ts:804-827`)
      // replaces plainly at both cursors.
      controller.applyTextInput(
        'a(\nb',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
        isDoingComposition: true,
      );
      expect(controller.value, 'a(\nb(');

      // Commit: `compositionEndWithInterceptors` runs the auto-closing step
      // with `chIsAlreadyTyped: true`, so the close token follows at both
      // cursors.
      controller.applyTextInput(
        'a()\nb(',
        selectionAnchorOffset: 3,
        selectionExtentOffset: 3,
        isDoingComposition: true,
        isCompositionCommit: true,
      );
      expect(controller.value, 'a()\nb()');
      expect(controller.selections, <Selection>[caret(1, 3), caret(2, 3)]);
    });
  });

  group('AutoIndentOperation gate (:31-32)', () {
    test('ordinary typing at the seam still auto-indents (flag false)', () {
      final MonacoEditorController controller = _autoIndentController();
      controller.applyTextInput(
        'if (x) {\n        }',
        selectionAnchorOffset: 18,
        selectionExtentOffset: 18,
      );
      // Same oracle as `auto_indent_cursor_configuration_test.dart:241-242`.
      expect(controller.value, 'if (x) {\n    }');
      expect(controller.primarySelection, caret(2, 6));
    });

    test('isDoingComposition: true leaves the plain insert (flag true)', () {
      final MonacoEditorController controller = _autoIndentController();
      controller.applyTextInput(
        'if (x) {\n        }',
        selectionAnchorOffset: 18,
        selectionExtentOffset: 18,
        isDoingComposition: true,
      );
      // `AutoIndentOperation.getEdits` early-returns on the flag, and the
      // electric interceptor is gated the same way, so the committed `}`
      // keeps the 8 spaces exactly where the caret is.
      expect(controller.value, 'if (x) {\n        }');
      expect(controller.primarySelection, caret(2, 10));
    });
  });
}
