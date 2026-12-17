// Default keybindings for the contrib commands added with caretOperations,
// lineSelection and wordPartOperations.
//
// Upstream sources: `contrib/lineSelection/browser/lineSelection.ts` (CtrlCmd+L,
// textInputFocus), `contrib/caretOperations/browser/transpose.ts` (mac
// Ctrl+T, textInputFocus, writable), `contrib/wordPartOperations/browser/
// wordPartOperations.ts` (mac Ctrl+Alt+Arrow / Ctrl+Alt+Backspace/Delete,
// textInputFocus; delete commands are writable). Move-caret actions have no
// default keybinding upstream.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';

EditorKeyChord chord(
  EditorKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  bool meta = false,
}) => EditorKeyChord(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta);

ContextKeyService context({
  bool textInputFocus = true,
  bool editorReadonly = false,
}) => ContextKeyService(<String, Object?>{
  'textInputFocus': textInputFocus,
  'editorTextFocus': textInputFocus,
  'editorFocus': textInputFocus,
  'editorReadonly': editorReadonly,
  'editorReadOnly': editorReadonly,
  'writable': !editorReadonly,
});

void main() {
  final KeybindingResolver mac = KeybindingResolver(
    defaultMonacoKeybindings(os: MonacoOperatingSystem.mac),
  );
  final KeybindingResolver linux = KeybindingResolver(
    defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
  );
  final KeybindingResolver windows = KeybindingResolver(
    defaultMonacoKeybindings(os: MonacoOperatingSystem.windows),
  );

  group('expandLineSelection', () {
    test('is Cmd+L on macOS and Ctrl+L elsewhere', () {
      expect(
        mac.resolve(chord(EditorKey.keyL, meta: true), context()),
        'expandLineSelection',
      );
      expect(
        linux.resolve(chord(EditorKey.keyL, ctrl: true), context()),
        'expandLineSelection',
      );
      expect(
        windows.resolve(chord(EditorKey.keyL, ctrl: true), context()),
        'expandLineSelection',
      );
    });

    test('requires text input focus but not a writable model', () {
      expect(
        mac.resolve(
          chord(EditorKey.keyL, meta: true),
          context(textInputFocus: false),
        ),
        isNull,
      );
      expect(
        mac.resolve(
          chord(EditorKey.keyL, meta: true),
          context(editorReadonly: true),
        ),
        'expandLineSelection',
      );
    });

    test('does not shadow selectHighlights (Cmd/Ctrl+Shift+L)', () {
      expect(
        mac.resolve(chord(EditorKey.keyL, meta: true, shift: true), context()),
        'editor.action.selectHighlights',
      );
      expect(
        windows.resolve(
          chord(EditorKey.keyL, ctrl: true, shift: true),
          context(),
        ),
        'editor.action.selectHighlights',
      );
    });
  });

  group('transposeLetters', () {
    test('is Ctrl+T on macOS only', () {
      expect(
        mac.resolve(chord(EditorKey.keyT, ctrl: true), context()),
        'editor.action.transposeLetters',
      );
      expect(
        linux.resolve(chord(EditorKey.keyT, ctrl: true), context()),
        isNull,
      );
      expect(
        windows.resolve(chord(EditorKey.keyT, ctrl: true), context()),
        isNull,
      );
    });

    test('is gated on text focus and a writable model', () {
      expect(
        mac.resolve(
          chord(EditorKey.keyT, ctrl: true),
          context(textInputFocus: false),
        ),
        isNull,
      );
      expect(
        mac.resolve(
          chord(EditorKey.keyT, ctrl: true),
          context(editorReadonly: true),
        ),
        isNull,
      );
    });

    test('does not change the existing editor.action.transpose binding', () {
      final Iterable<KeybindingRule> rules = defaultMonacoKeybindings(
        os: MonacoOperatingSystem.mac,
      );
      expect(
        rules.any(
          (KeybindingRule r) => r.commandId == 'editor.action.transpose',
        ),
        isFalse,
        reason: 'editor.action.transpose has no default keybinding upstream',
      );
    });
  });

  group('cursorWordPart*', () {
    test('use Ctrl+Alt+Arrow on macOS', () {
      expect(
        mac.resolve(
          chord(EditorKey.arrowLeft, ctrl: true, alt: true),
          context(),
        ),
        'cursorWordPartLeft',
      );
      expect(
        mac.resolve(
          chord(EditorKey.arrowLeft, ctrl: true, alt: true, shift: true),
          context(),
        ),
        'cursorWordPartLeftSelect',
      );
      expect(
        mac.resolve(
          chord(EditorKey.arrowRight, ctrl: true, alt: true),
          context(),
        ),
        'cursorWordPartRight',
      );
      expect(
        mac.resolve(
          chord(EditorKey.arrowRight, ctrl: true, alt: true, shift: true),
          context(),
        ),
        'cursorWordPartRightSelect',
      );
    });

    test('do not collide with plain word movement or raw line movement', () {
      expect(
        mac.resolve(chord(EditorKey.arrowLeft, alt: true), context()),
        'cursorWordLeft',
      );
      expect(
        mac.resolve(
          chord(EditorKey.arrowLeft, alt: true, shift: true),
          context(),
        ),
        'cursorWordLeftSelect',
      );
      expect(
        mac.resolve(chord(EditorKey.arrowRight, meta: true), context()),
        'cursorEnd',
      );
    });

    test('are only bound on macOS', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(
            chord(EditorKey.arrowLeft, ctrl: true, alt: true),
            context(),
          ),
          isNull,
        );
        expect(
          resolver.resolve(
            chord(EditorKey.arrowRight, ctrl: true, alt: true),
            context(),
          ),
          isNull,
        );
        // The Shift variant is a pre-existing column-select binding on
        // Windows (not Linux), never a word-part binding.
        expect(
          resolver.resolve(
            chord(EditorKey.arrowRight, ctrl: true, alt: true, shift: true),
            context(),
          ),
          resolver == windows ? 'cursorColumnSelectRight' : isNull,
        );
      }
    });

    test('still work on a read-only model and require text input focus', () {
      expect(
        mac.resolve(
          chord(EditorKey.arrowLeft, ctrl: true, alt: true),
          context(editorReadonly: true),
        ),
        'cursorWordPartLeft',
      );
      expect(
        mac.resolve(
          chord(EditorKey.arrowLeft, ctrl: true, alt: true),
          context(textInputFocus: false),
        ),
        isNull,
      );
    });
  });

  group('deleteWordPart*', () {
    test('use Ctrl+Alt+Backspace / Ctrl+Alt+Delete on macOS', () {
      expect(
        mac.resolve(
          chord(EditorKey.backspace, ctrl: true, alt: true),
          context(),
        ),
        'deleteWordPartLeft',
      );
      expect(
        mac.resolve(chord(EditorKey.delete, ctrl: true, alt: true), context()),
        'deleteWordPartRight',
      );
    });

    test('do not collide with plain deleteWordLeft/Right', () {
      expect(
        mac.resolve(chord(EditorKey.backspace, alt: true), context()),
        'deleteWordLeft',
      );
      expect(
        mac.resolve(chord(EditorKey.delete, alt: true), context()),
        'deleteWordRight',
      );
      expect(
        mac.resolve(chord(EditorKey.backspace, ctrl: true), context()),
        'deleteLeft',
      );
      expect(
        mac.resolve(chord(EditorKey.delete, ctrl: true), context()),
        'deleteRight',
      );
    });

    test('are only bound on macOS', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        linux,
        windows,
      ]) {
        // Upstream binds Ctrl+Alt+Backspace to `editor.action.removeBrackets`
        // on every platform (`contrib/bracketMatching`), so on Linux/Windows
        // that chord must not resolve to a deleteWordPart* command. Upstream
        // deleteWordPart* rules are macOS-only.
        expect(
          resolver.resolve(
            chord(EditorKey.backspace, ctrl: true, alt: true),
            context(),
          ),
          isNot('deleteWordPartLeft'),
        );
        expect(
          resolver.resolve(
            chord(EditorKey.delete, ctrl: true, alt: true),
            context(),
          ),
          isNull,
        );
      }
    });

    test('are gated on text input focus and a writable model', () {
      expect(
        mac.resolve(
          chord(EditorKey.backspace, ctrl: true, alt: true),
          context(editorReadonly: true),
        ),
        isNull,
      );
      expect(
        mac.resolve(
          chord(EditorKey.backspace, ctrl: true, alt: true),
          context(textInputFocus: false),
        ),
        isNull,
      );
    });
  });

  test('move-caret actions have no default keybinding upstream', () {
    for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
      final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os);
      expect(
        rules.where(
          (KeybindingRule r) =>
              r.commandId.contains('moveCarret') ||
              r.commandId.contains('moveCaret'),
        ),
        isEmpty,
      );
    }
  });

  // `contrib/wordOperations/browser/wordOperations.ts` kbOpts: only
  // `cursorWordLeft`/`cursorWordLeftSelect` (CtrlCmd+Left) and
  // `cursorWordEndRight`/`cursorWordEndRightSelect` (CtrlCmd+Right, mac
  // Alt+Right) are bound. `cursorWordRight` (= `CursorWordRight`) has no
  // default keybinding upstream.
  group('word movement ids', () {
    test('Ctrl/Cmd+Right resolves to cursorWordEndRight, not cursorWordRight',
        () {
      expect(
        mac.resolve(chord(EditorKey.arrowRight, alt: true), context()),
        'cursorWordEndRight',
      );
      expect(
        mac.resolve(
          chord(EditorKey.arrowRight, alt: true, shift: true),
          context(),
        ),
        'cursorWordEndRightSelect',
      );
      expect(
        linux.resolve(chord(EditorKey.arrowRight, ctrl: true), context()),
        'cursorWordEndRight',
      );
      expect(
        windows.resolve(
          chord(EditorKey.arrowRight, ctrl: true, shift: true),
          context(),
        ),
        'cursorWordEndRightSelect',
      );
    });

    test('the start/end/accessibility word ids have no default keybinding',
        () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os);
        expect(
          rules.where(
            (KeybindingRule r) =>
                r.commandId.contains('cursorWordStart') ||
                r.commandId.contains('cursorWordEndLeft') ||
                r.commandId.contains('cursorWordAccessibility'),
          ),
          isEmpty,
        );
      }
    });
  });

  // `contrib/multicursor/browser/multicursor.ts` kbOpts.
  group('multicursor keybindings', () {
    test('editor.action.changeAll is CtrlCmd+F2 and needs writable text focus',
        () {
      expect(
        mac.resolve(chord(EditorKey.f2, meta: true), context()),
        'editor.action.changeAll',
      );
      expect(
        linux.resolve(chord(EditorKey.f2, ctrl: true), context()),
        'editor.action.changeAll',
      );
      expect(
        linux.resolve(
          chord(EditorKey.f2, ctrl: true),
          context(editorReadonly: true),
        ),
        isNull,
      );
      expect(
        linux.resolve(
          chord(EditorKey.f2, ctrl: true),
          context(textInputFocus: false),
        ),
        isNull,
      );
    });

    test('editor.action.insertCursorAtEndOfEachLineSelected is Shift+Alt+I',
        () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(
            chord(EditorKey.keyI, shift: true, alt: true),
            context(),
          ),
          'editor.action.insertCursorAtEndOfEachLineSelected',
        );
      }
    });

    test('moveSelectionToNextFindMatch is the CtrlCmd+K CtrlCmd+D chord', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        final EditorKeyChord first = resolver == mac
            ? chord(EditorKey.keyK, meta: true)
            : chord(EditorKey.keyK, ctrl: true);
        final EditorKeyChord second = resolver == mac
            ? chord(EditorKey.keyD, meta: true)
            : chord(EditorKey.keyD, ctrl: true);
        expect(
          resolver.resolveSequence(<EditorKeyChord>[first, second], context()),
          'editor.action.moveSelectionToNextFindMatch',
        );
      }
    });

    test('addCursorsToTop/Bottom and focus cursors have no keybinding', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os);
        expect(
          rules.where(
            (KeybindingRule r) =>
                r.commandId == 'editor.action.addCursorsToTop' ||
                r.commandId == 'editor.action.addCursorsToBottom' ||
                r.commandId == 'editor.action.focusNextCursor' ||
                r.commandId == 'editor.action.focusPreviousCursor' ||
                r.commandId == 'editor.action.moveSelectionToPreviousFindMatch',
          ),
          isEmpty,
        );
      }
    });
  });
}
