// `editor.find.cursorMoveOnType` (`editorOptions.ts:1755`, default `true`):
// `research(moveCursor: true)` gates the cursor move on
// `editor.getOption(find).cursorMoveOnType` (`findModel.ts:234`). This pins
// the port's gate: with the option off, a `moveCursor` research does not move
// the cursor; with it on (default), it does.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/find/find_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

void main() {
  test('cursorMoveOnType: true (default) moves the cursor on research', () {
    final controller = MonacoEditorController(text: 'bar foo foo');
    addTearDown(controller.dispose);
    // Construct with an empty search string (no matches, no move), then
    // `updateOptions(moveCursor: true)` forces a research with the move flag —
    // upstream `research(e.moveCursor)` from `onFindReplaceStateChange`.
    final find = FindController(controller)
      ..updateOptions(const FindOptions(searchString: 'foo'), moveCursor: true);
    // The caret starts at (1,1); the first match is at (1,5)-(1,8), so the
    // cursor jumps to (1,8).
    expect(controller.primarySelection.getEndPosition(), const Position(1, 8));
  });

  test('cursorMoveOnType: false keeps the cursor in place', () {
    final controller = MonacoEditorController(text: 'bar foo foo');
    addTearDown(controller.dispose);
    // The editor option gates the cursor move (`editor.options.find`).
    controller.options = controller.options.copyWith(
      find: const MonacoFindOptions(cursorMoveOnType: false),
    );
    final find = FindController(controller)
      ..updateOptions(
        const FindOptions(searchString: 'foo'),
        moveCursor: true,
      );
    // Even with `moveCursor: true`, the option gates the move.
    expect(controller.primarySelection.getEndPosition(), const Position(1, 1));
  });

  test('option plumbing: default true, optionValue round-trips, == honours it', () {
    expect(MonacoFindOptions().cursorMoveOnType, isTrue);
    expect(
      (MonacoEditorOptions().optionValue('find') as Map<String, Object?>)[
          'cursorMoveOnType'
        ],
      true,
    );
    const base = MonacoFindOptions();
    final off = base.copyWith(cursorMoveOnType: false);
    expect(off.cursorMoveOnType, isFalse);
    expect(off, isNot(base));
  });
}
