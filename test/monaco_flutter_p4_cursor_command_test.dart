// P4 acceptance — cursor keys use the engine's command vocabulary.
//
// The component layer used to hard-code `_nav(dLine, dColumn)` per key. Now the
// key resolves to a `cursor*` id (plus a `CursorMoveArguments` payload), which is
// the vocabulary VS Code registers, and only the *execution* stays local.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

KeyDownEvent _key(LogicalKeyboardKey key) => KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.keyA,
      logicalKey: key,
      character: null,
      timeStamp: Duration.zero,
    );

void main() {
  // `HardwareKeyboard.instance` is read for the shift state, which requires an
  // initialized services binding.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P4 cursor command — key mapping', () {
    test('arrow keys become cursorMove with character/line units', () {
      final EditorCursorCommand left =
          cursorCommandForKey(_key(LogicalKeyboardKey.arrowLeft), pageSize: 10)!;
      expect(left.id, 'cursorMove');
      expect(left.toCursorMoveArgs()['to'], 'left');
      expect(left.toCursorMoveArgs()['by'], 'character');

      final EditorCursorCommand down =
          cursorCommandForKey(_key(LogicalKeyboardKey.arrowDown), pageSize: 10)!;
      expect(down.toCursorMoveArgs()['to'], 'down');
      expect(down.toCursorMoveArgs()['by'], 'line');
    });

    test('page keys use the page unit, not N lines', () {
      final EditorCursorCommand pageDown =
          cursorCommandForKey(_key(LogicalKeyboardKey.pageDown), pageSize: 20)!;
      expect(pageDown.toCursorMoveArgs()['by'], 'page');
      expect(pageDown.toCursorMoveArgs()['to'], 'down');
      expect(pageDown.value, 1,
          reason: 'one page, not pageSize lines — matches VS Code args');
    });

    test('home and end are their own ids, with a Select suffix for shift', () {
      expect(
        cursorCommandForKey(_key(LogicalKeyboardKey.home), pageSize: 10,
                shiftOverride: false)!
            .id,
        'cursorHome',
      );
      expect(
        cursorCommandForKey(_key(LogicalKeyboardKey.home), pageSize: 10,
                shiftOverride: true)!
            .id,
        'cursorHomeSelect',
      );
      expect(
        cursorCommandForKey(_key(LogicalKeyboardKey.end), pageSize: 10,
                shiftOverride: false)!
            .id,
        'cursorEnd',
      );
      expect(
        cursorCommandForKey(_key(LogicalKeyboardKey.end), pageSize: 10,
                shiftOverride: true)!
            .id,
        'cursorEndSelect',
      );
    });

    test('shift is carried on cursorMove as `select`', () {
      final EditorCursorCommand shifted = cursorCommandForKey(
          _key(LogicalKeyboardKey.arrowRight),
          pageSize: 10,
          shiftOverride: true)!;
      expect(shifted.select, isTrue);
      expect(shifted.toCursorMoveArgs()['select'], isTrue);
    });

    test('non-cursor keys are not claimed', () {
      for (final LogicalKeyboardKey key in <LogicalKeyboardKey>[
        LogicalKeyboardKey.keyA,
        LogicalKeyboardKey.backspace,
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.escape,
      ]) {
        expect(cursorCommandForKey(_key(key), pageSize: 10), isNull,
            reason: '${key.keyLabel} must flow through the input pipeline');
      }
    });
  });

  group('P4 cursor command — execution payload', () {
    test('resolveCursorMove turns direction+unit into deltas', () {
      final EditorCursorCommand left = cursorCommandForKey(
          _key(LogicalKeyboardKey.arrowLeft),
          pageSize: 10)!;
      expect(resolveCursorMove(left, pageSize: 10),
          (deltaLine: 0, deltaColumn: -1));

      final EditorCursorCommand up =
          cursorCommandForKey(_key(LogicalKeyboardKey.arrowUp), pageSize: 10)!;
      expect(resolveCursorMove(up, pageSize: 10),
          (deltaLine: -1, deltaColumn: 0));
    });

    test('a page move resolves to the page size', () {
      final EditorCursorCommand pageDown =
          cursorCommandForKey(_key(LogicalKeyboardKey.pageDown), pageSize: 20)!;
      expect(resolveCursorMove(pageDown, pageSize: 20),
          (deltaLine: 20, deltaColumn: 0));

      final EditorCursorCommand pageUp =
          cursorCommandForKey(_key(LogicalKeyboardKey.pageUp), pageSize: 20)!;
      expect(resolveCursorMove(pageUp, pageSize: 20),
          (deltaLine: -20, deltaColumn: 0));
    });
  });

  group('P4 cursor command — adapter still moves the caret', () {
    test('arrow down moves one line', () {
      final MonacoEditorController c = MonacoEditorController(text: 'a\nb\nc');
      addTearDown(c.dispose);
      final KeyboardAdapter adapter = KeyboardAdapter(controller: c);

      expect(c.selection.active.lineNumber, 1);
      adapter.handleKey(_key(LogicalKeyboardKey.arrowDown),
          viewportHeight: 200, lineHeight: 20);
      expect(c.selection.active.lineNumber, 2);
    });

    test('home moves to column 1, end to line end', () {
      final MonacoEditorController c = MonacoEditorController(text: 'hello');
      addTearDown(c.dispose);
      final KeyboardAdapter adapter = KeyboardAdapter(controller: c);

      c.setCursor(const MonacoPosition(1, 4));
      adapter.handleKey(_key(LogicalKeyboardKey.home),
          viewportHeight: 200, lineHeight: 20);
      expect(c.selection.active.column, 1);

      adapter.handleKey(_key(LogicalKeyboardKey.end),
          viewportHeight: 200, lineHeight: 20);
      expect(c.selection.active.column, 6);
    });
  });
}
