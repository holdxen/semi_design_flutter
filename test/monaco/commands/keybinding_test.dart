// Chord resolution and the built-in default keymap.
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

void main() {
  group('resolver', () {
    test('returns the matching command and null otherwise', () {
      final KeybindingResolver resolver = KeybindingResolver(<KeybindingRule>[
        KeybindingRule(chord(EditorKey.keyA, ctrl: true), 'cmd.a'),
      ]);
      expect(resolver.resolve(chord(EditorKey.keyA, ctrl: true)), 'cmd.a');
      expect(resolver.resolve(chord(EditorKey.keyA)), isNull);
      expect(
        resolver.resolve(chord(EditorKey.keyA, ctrl: true, shift: true)),
        isNull,
      );
    });

    test('when expressions gate a rule', () {
      final KeybindingResolver resolver = KeybindingResolver(<KeybindingRule>[
        KeybindingRule(
          chord(EditorKey.keyF, ctrl: true),
          'find',
          when: 'editorTextFocus',
        ),
      ]);
      final ContextKeyService context = ContextKeyService();
      expect(
        resolver.resolve(chord(EditorKey.keyF, ctrl: true), context),
        isNull,
      );
      context.set('editorTextFocus', true);
      expect(
        resolver.resolve(chord(EditorKey.keyF, ctrl: true), context),
        'find',
      );
    });

    test('a later rule runs when the first when expression is false', () {
      final KeybindingResolver resolver = KeybindingResolver(<KeybindingRule>[
        KeybindingRule(
          chord(EditorKey.keyF, ctrl: true),
          'findInWidget',
          when: 'findWidgetVisible',
        ),
        KeybindingRule(
          chord(EditorKey.keyF, ctrl: true),
          'find',
          when: 'editorTextFocus',
        ),
      ]);
      final ContextKeyService context = ContextKeyService(<String, Object?>{
        'findWidgetVisible': false,
        'editorTextFocus': true,
      });
      expect(
        resolver.resolve(chord(EditorKey.keyF, ctrl: true), context),
        'find',
      );
    });

    test('higher weight wins and insertion order breaks ties', () {
      final KeybindingResolver resolver = KeybindingResolver(<KeybindingRule>[
        KeybindingRule(chord(EditorKey.enter), 'low', weight: 0),
        KeybindingRule(chord(EditorKey.enter), 'high', weight: 10),
        KeybindingRule(chord(EditorKey.enter), 'highSecond', weight: 10),
      ]);
      expect(resolver.resolve(chord(EditorKey.enter)), 'high');
    });

    test('malformed when expressions are treated as no match', () {
      final KeybindingResolver resolver = KeybindingResolver(<KeybindingRule>[
        KeybindingRule(chord(EditorKey.keyA), 'bad', when: 'a &&'),
        KeybindingRule(chord(EditorKey.keyA), 'good'),
      ]);
      expect(
        resolver.resolve(chord(EditorKey.keyA), ContextKeyService()),
        'good',
      );
    });

    test('two-chord bindings resolve as a sequence', () {
      final KeybindingResolver resolver = KeybindingResolver(<KeybindingRule>[
        KeybindingRule(
          chord(EditorKey.keyK, ctrl: true),
          'comment',
          nextChord: chord(EditorKey.keyC, ctrl: true),
          when: 'editorTextFocus',
        ),
      ]);
      final ContextKeyService context = ContextKeyService(<String, Object?>{
        'editorTextFocus': true,
      });
      expect(
        resolver.resolve(chord(EditorKey.keyK, ctrl: true), context),
        isNull,
      );
      expect(
        resolver.startsSequence(chord(EditorKey.keyK, ctrl: true), context),
        isTrue,
      );
      expect(
        resolver.resolveSequence(<EditorKeyChord>[
          chord(EditorKey.keyK, ctrl: true),
          chord(EditorKey.keyC, ctrl: true),
        ], context),
        'comment',
      );
    });
  });

  group('default keybindings', () {
    final KeybindingResolver mac = KeybindingResolver(
      defaultMonacoKeybindings(os: MonacoOperatingSystem.mac),
    );
    final KeybindingResolver linux = KeybindingResolver(
      defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
    );
    final KeybindingResolver windows = KeybindingResolver(
      defaultMonacoKeybindings(os: MonacoOperatingSystem.windows),
    );

    test('Escape removes secondary cursors then cancels a selection', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os);
        expect(
          rules.any(
            (KeybindingRule r) =>
                r.chord.key == EditorKey.escape &&
                r.commandId == 'removeSecondaryCursors' &&
                r.when == 'editorHasMultipleSelections && textInputFocus',
          ),
          isTrue,
        );
        expect(
          rules.any(
            (KeybindingRule r) =>
                r.chord.key == EditorKey.escape &&
                r.commandId == 'cancelSelection' &&
                r.when == 'editorHasSelection && textInputFocus',
          ),
          isTrue,
        );
      }
    });

    test('arrows and shift variants', () {
      expect(mac.resolve(chord(EditorKey.arrowLeft)), 'cursorLeft');
      expect(
        mac.resolve(chord(EditorKey.arrowLeft, shift: true)),
        'cursorLeftSelect',
      );
      expect(
        mac.resolve(chord(EditorKey.arrowDown, shift: true)),
        'cursorDownSelect',
      );
      expect(mac.resolve(chord(EditorKey.pageDown)), 'cursorPageDown');
    });

    test('home, end, top and bottom', () {
      expect(mac.resolve(chord(EditorKey.home)), 'cursorHome');
      expect(mac.resolve(chord(EditorKey.end, shift: true)), 'cursorEndSelect');
      expect(mac.resolve(chord(EditorKey.home, ctrl: true)), isNull);
      expect(
        mac.resolve(chord(EditorKey.arrowDown, meta: true, shift: true)),
        'cursorBottomSelect',
      );
      expect(mac.resolve(chord(EditorKey.arrowUp, meta: true)), 'cursorTop');
    });

    test('word movement is platform-aware', () {
      expect(mac.resolve(chord(EditorKey.arrowLeft, ctrl: true)), isNull);
      expect(
        mac.resolve(chord(EditorKey.arrowLeft, alt: true)),
        'cursorWordLeft',
      );
      expect(
        mac.resolve(chord(EditorKey.arrowLeft, alt: true, shift: true)),
        'cursorWordLeftSelect',
      );
      expect(
        linux.resolve(chord(EditorKey.arrowRight, ctrl: true)),
        'cursorWordEndRight',
      );
      expect(
        windows.resolve(chord(EditorKey.arrowRight, ctrl: true, shift: true)),
        'cursorWordEndRightSelect',
      );
    });

    test('macOS Cmd+Left/Right go to line edges', () {
      expect(mac.resolve(chord(EditorKey.arrowLeft, meta: true)), 'cursorHome');
      expect(mac.resolve(chord(EditorKey.arrowRight, meta: true)), 'cursorEnd');
      expect(linux.resolve(chord(EditorKey.arrowLeft, meta: true)), isNull);
    });

    test('new line, indent, bracket and scroll bindings', () {
      expect(
        mac.resolve(chord(EditorKey.bracketRight, meta: true)),
        'editor.action.indentLines',
      );
      expect(
        mac.resolve(chord(EditorKey.bracketLeft, meta: true)),
        'editor.action.outdentLines',
      );
      expect(
        mac.resolve(chord(EditorKey.backslash, meta: true, shift: true)),
        'editor.action.jumpToBracket',
      );
      expect(
        mac.resolve(chord(EditorKey.enter, meta: true)),
        'editor.action.insertLineAfter',
      );
      expect(
        mac.resolve(chord(EditorKey.enter, meta: true, shift: true)),
        'editor.action.insertLineBefore',
      );
      expect(
        windows.resolve(chord(EditorKey.bracketRight, ctrl: true)),
        'editor.action.indentLines',
      );
      expect(
        windows.resolve(chord(EditorKey.enter, ctrl: true)),
        'editor.action.insertLineAfter',
      );
      expect(
        mac.resolve(chord(EditorKey.arrowDown, ctrl: true)),
        'scrollLineDown',
      );
      expect(
        windows.resolve(chord(EditorKey.arrowUp, ctrl: true)),
        'scrollLineUp',
      );
      expect(
        linux.resolve(chord(EditorKey.pageDown, alt: true)),
        'scrollPageDown',
      );
      expect(
        mac.resolve(chord(EditorKey.pageDown, meta: true)),
        'scrollPageDown',
      );
    });

    test('comment line chords are platform-aware', () {
      expect(
        mac.resolveSequence(<EditorKeyChord>[
          chord(EditorKey.keyK, meta: true),
          chord(EditorKey.keyC, meta: true),
        ]),
        'editor.action.addCommentLine',
      );
      expect(
        windows.resolveSequence(<EditorKeyChord>[
          chord(EditorKey.keyK, ctrl: true),
          chord(EditorKey.keyU, ctrl: true),
        ]),
        'editor.action.removeCommentLine',
      );
    });

    test('editing keys map to delete and clipboard commands', () {
      expect(mac.resolve(chord(EditorKey.backspace)), 'deleteLeft');
      expect(mac.resolve(chord(EditorKey.delete)), 'deleteRight');
      expect(
        mac.resolve(chord(EditorKey.keyC, meta: true)),
        'editor.action.clipboardCopyAction',
      );
      expect(
        linux.resolve(chord(EditorKey.keyX, ctrl: true)),
        'editor.action.clipboardCutAction',
      );
      expect(
        linux.resolve(chord(EditorKey.keyV, ctrl: true)),
        'editor.action.clipboardPasteAction',
      );
      expect(mac.resolve(chord(EditorKey.tab)), 'tab');
      expect(
        linux.resolve(chord(EditorKey.backspace, ctrl: true)),
        'deleteWordLeft',
      );
      expect(
        mac.resolve(chord(EditorKey.backspace, alt: true)),
        'deleteWordLeft',
      );
      expect(
        linux.resolve(chord(EditorKey.delete, ctrl: true)),
        'deleteWordRight',
      );
      expect(
        mac.resolve(chord(EditorKey.slash, meta: true)),
        'editor.action.commentLine',
      );
      expect(
        linux.resolve(chord(EditorKey.slash, ctrl: true)),
        'editor.action.commentLine',
      );
      expect(mac.resolve(chord(EditorKey.tab, shift: true)), 'outdent');
      expect(
        mac.resolve(chord(EditorKey.keyA, alt: true, shift: true)),
        'editor.action.blockComment',
      );
      expect(
        linux.resolve(chord(EditorKey.keyK, ctrl: true, shift: true)),
        'editor.action.deleteLines',
      );
      expect(
        mac.resolve(chord(EditorKey.arrowUp, alt: true)),
        'editor.action.moveLinesUpAction',
      );
      expect(
        linux.resolve(chord(EditorKey.arrowDown, alt: true, shift: true)),
        'editor.action.insertCursorBelow',
      );
      expect(linux.resolve(chord(EditorKey.keyJ, ctrl: true)), isNull);
      expect(
        mac.resolve(chord(EditorKey.keyJ, ctrl: true)),
        'editor.action.joinLines',
      );
      expect(
        mac.resolve(
          chord(EditorKey.arrowRight, meta: true, ctrl: true, shift: true),
        ),
        'editor.action.smartSelect.expand',
      );
      expect(
        linux.resolve(chord(EditorKey.arrowLeft, alt: true, shift: true)),
        'editor.action.smartSelect.shrink',
      );
      expect(
        linux.resolve(
          chord(EditorKey.arrowDown, ctrl: true, alt: true, shift: true),
        ),
        'editor.action.copyLinesDownAction',
      );
    });

    test('formatting shortcuts match upstream per platform', () {
      expect(
        mac.resolve(chord(EditorKey.keyF, alt: true, shift: true)),
        'editor.action.formatDocument',
      );
      expect(
        windows.resolve(chord(EditorKey.keyF, alt: true, shift: true)),
        'editor.action.formatDocument',
      );
      expect(
        linux.resolve(chord(EditorKey.keyI, ctrl: true, shift: true)),
        'editor.action.formatDocument',
      );
      expect(
        linux.resolve(chord(EditorKey.keyF, alt: true, shift: true)),
        isNull,
      );
      expect(
        mac.resolveSequence(<EditorKeyChord>[
          chord(EditorKey.keyK, meta: true),
          chord(EditorKey.keyF, meta: true),
        ]),
        'editor.action.formatSelection',
      );
      expect(
        linux.resolveSequence(<EditorKeyChord>[
          chord(EditorKey.keyK, ctrl: true),
          chord(EditorKey.keyF, ctrl: true),
        ]),
        'editor.action.formatSelection',
      );
    });

    test('select all and history', () {
      expect(
        mac.resolve(chord(EditorKey.keyA, meta: true)),
        'editor.action.selectAll',
      );
      expect(
        linux.resolve(chord(EditorKey.keyA, ctrl: true)),
        'editor.action.selectAll',
      );
      expect(mac.resolve(chord(EditorKey.keyZ, meta: true)), 'undo');
      expect(
        mac.resolve(chord(EditorKey.keyZ, meta: true, shift: true)),
        'redo',
      );
      expect(linux.resolve(chord(EditorKey.keyY, ctrl: true)), 'redo');
      expect(mac.resolve(chord(EditorKey.keyY, ctrl: true)), isNull);
    });
  });
}
