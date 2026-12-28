// Upstream-derived tests for the `leaveSnippet` and `acceptSnippet` editor
// commands (`snippetController2.ts` `SnippetController2`, VS Code HEAD
// `bfbf12b35b9`):
//
//   * `finish()` (`src/vs/editor/contrib/snippet/browser/snippetController2.ts:290-294`):
//     `while (this._inSnippet.get()) { this.next(); }` — `next()` (`:319-322`)
//     runs `session.next()` then `_updateState()` (`:230-261`), which on the
//     final tab stop pushes an undo stack element and calls `cancel()`
//     (`cancel(resetSelection: false)`).
//   * `cancel(resetSelection = false)` (`:296-315`): resets `_inSnippet`,
//     `_hasPrevTabstop`, `_hasNextTabstop` and `_inSnippetChoice` context keys,
//     disposes `_session`, clears `_modelVersionId` to -1 and, only when
//     `resetSelection` is true, runs
//     `this._editor.setSelections([this._editor.getSelection()!])`.
//   * Command registrations (`:378-400`):
//     - `leaveSnippet`: precondition `SnippetController2.InSnippetMode`
//       (`inSnippetMode`, `:58`), handler `ctrl => ctrl.cancel(true)`,
//       `kbOpts` weight `KeybindingWeight.EditorContrib + 30`
//       (`keybindingsRegistry.ts:72` `EditorContrib = 100`; this port's 1000-based
//       contrib scale puts `EditorContrib` at 1100 so the rule weight is 1130),
//       `kbExpr: EditorContextKeys.textInputFocus` (`'textInputFocus'`,
//       `editorContextKeys.ts:25`), primary `KeyCode.Escape`, secondary
//       `KeyMod.Shift | KeyCode.Escape`.
//     - `acceptSnippet`: precondition `InSnippetMode`, handler
//       `ctrl => ctrl.finish()`, `kbOpts` COMMENTED OUT (`:392-398`) so it has
//       NO default keybinding.
//   * `Command.register` (`src/vs/editor/browser/editorExtensions.ts:135-155`)
//     folds `precondition` and `kbExpr` into keybinding `when`
//     (`inSnippetMode && textInputFocus`), and `EditorCommand.runCommand`
//     (`:314-326`) checks `precondition` against context keys before invoking
//     the handler (neither command has a `writable` precondition).
//   * Upstream tests ported (`snippetController2.test.ts`):
//     - `'Cancelling snippet mode should discard added cursors #68512 (hard cancel)'`
//       (`:437-454`, `ctrl.cancel(true)` keeps only primary selection);
//     - contrast with `'Cancelling snippet mode should discard added cursors
//       #68512 (soft cancel)'` (`:417-436`, selections leaving placeholders
//       cancel snippet mode via `cancel()`/`resetSelection: false` and KEEP
//       both selections — soft path covered by existing wave166 tests and
//       contrasted here).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

ContextKeyService _context(
  MonacoEditorController controller, {
  bool textInputFocus = true,
  Map<String, Object?> extra = const <String, Object?>{},
}) {
  final ContextKeyService context = ContextKeyService(<String, Object?>{
    'textInputFocus': textInputFocus,
    'editorTextFocus': textInputFocus,
    'editorFocus': textInputFocus,
  });
  controller.applyContextKeys(context);
  if (extra.isNotEmpty) context.setAll(extra);
  return context;
}

void _expectContextKeys(
  MonacoEditorController controller, {
  required bool inSnippetMode,
  bool hasPrevTabstop = false,
  bool hasNextTabstop = false,
}) {
  final ContextKeyService context = _context(controller);
  expect(
    context.get('inSnippetMode'),
    inSnippetMode,
    reason: 'inSnippetMode context key',
  );
  expect(
    context.get('hasPrevTabstop'),
    hasPrevTabstop,
    reason: 'hasPrevTabstop context key',
  );
  expect(
    context.get('hasNextTabstop'),
    hasNextTabstop,
    reason: 'hasNextTabstop context key',
  );
}

void main() {
  group('snippet command registration and keybindings', () {
    test('leaveSnippet and acceptSnippet are registered with inSnippetMode metadata', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);

      expect(controller.isCommandRegistered('leaveSnippet'), isTrue);
      expect(controller.isCommandRegistered('acceptSnippet'), isTrue);
      expect(controller.registeredCommandIds, contains('leaveSnippet'));
      expect(controller.registeredCommandIds, contains('acceptSnippet'));

      for (final String id in <String>['leaveSnippet', 'acceptSnippet']) {
        final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
            .metadataFor(id);
        expect(metadata, isNotNull);
        expect(metadata!.when, 'inSnippetMode');
        expect(
          metadata.isAvailable(
            _context(
              controller,
              extra: <String, Object?>{'inSnippetMode': true},
            ),
          ),
          isTrue,
        );
        expect(metadata.isAvailable(_context(controller)), isFalse);
        // `commandMetadata` must also surface both for commandMetadata tests.
        expect(
          controller.commandMetadata.where((d) => d.id == id),
          hasLength(1),
        );
      }
    });

    test('leaveSnippet has Escape and Shift+Escape rules at 1130; acceptSnippet has none', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os);
        final List<KeybindingRule> leaveRules = rules
            .where((KeybindingRule r) => r.commandId == 'leaveSnippet')
            .toList();
        expect(leaveRules, hasLength(2), reason: '$os leaveSnippet rules');
        for (final KeybindingRule rule in leaveRules) {
          expect(rule.chord.key, EditorKey.escape);
          expect(rule.when, 'inSnippetMode && textInputFocus');
          // Upstream EditorContrib (100) + 30 = 130; port EditorContrib = 1100.
          expect(rule.weight, 1130);
        }
        expect(leaveRules.where((r) => !r.chord.shift), hasLength(1));
        expect(leaveRules.where((r) => r.chord.shift), hasLength(1));

        // Upstream snippetController2.ts:391-399: acceptSnippet kbOpts is
        // commented out, so not even Enter is bound to it.
        expect(
          rules.where((KeybindingRule r) => r.commandId == 'acceptSnippet'),
          isEmpty,
          reason: '$os must not bind acceptSnippet',
        );
      }
    });

    test('resolver picks leaveSnippet over multi-cursor/selection Escape, below parameter hints', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final KeybindingResolver resolver = KeybindingResolver(
          defaultMonacoKeybindings(os: os),
        );
        const EditorKeyChord escape = EditorKeyChord(EditorKey.escape);
        const EditorKeyChord shiftEscape = EditorKeyChord(
          EditorKey.escape,
          shift: true,
        );

        final MonacoEditorController controller = MonacoEditorController(
          text: 'abc\ndef',
        );
        addTearDown(controller.dispose);
        // Outside snippet mode neither chord resolves to leaveSnippet.
        expect(
          resolver.resolve(escape, _context(controller)),
          isNot('leaveSnippet'),
        );
        expect(
          resolver.resolve(shiftEscape, _context(controller)),
          isNot('leaveSnippet'),
        );

        controller.insertSnippet(r'${1:one}-${2:two}$0');
        expect(resolver.resolve(escape, _context(controller)), 'leaveSnippet');
        expect(
          resolver.resolve(shiftEscape, _context(controller)),
          'leaveSnippet',
        );

        // Outrank core Escape removeSecondaryCursors (1001) and anchor cancel
        // (1100), matching upstream 130 > core / EditorCore rules.
        controller.setSelections(<Selection>[
          Selection(1, 1, 1, 3),
          Selection(1, 5, 1, 8),
        ]);
        expect(
          resolver.resolve(escape, _context(controller)),
          isNot('leaveSnippet'),
          reason: 'selections outside placeholders cancel snippet mode (soft cancel)',
        );

        // Re-enter snippet mode and check competing contrib weights.
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
        ]);
        controller.insertSnippet(r'${1:abc}$0');
        final ContextKeyService withAnchor = _context(
          controller,
          extra: <String, Object?>{'selectionAnchorSet': true},
        );
        expect(resolver.resolve(escape, withAnchor), 'leaveSnippet');

        // Parameter hints weight EditorContrib+75 (upstream 175, port 1175)
        // and suggest hideSuggestWidget EditorContrib+90 (upstream 190) stay
        // above leaveSnippet (upstream 130, port 1130), just as upstream.
        final ContextKeyService withParameterHints = _context(
          controller,
          extra: <String, Object?>{'parameterHintsVisible': true},
        );
        expect(
          resolver.resolve(escape, withParameterHints),
          'closeParameterHints',
        );

        // textInputFocus false disables leaveSnippet's kbExpr.
        expect(
          resolver.resolve(escape, _context(controller, textInputFocus: false)),
          isNot('leaveSnippet'),
        );
        expect(
          resolver.resolve(
            shiftEscape,
            _context(controller, textInputFocus: false),
          ),
          isNot('leaveSnippet'),
        );
      }
    });
  });

  group('context keys from controller snippet session', () {
    test('applyContextKeys tracks inSnippetMode, hasPrevTabstop, hasNextTabstop, inSnippetChoice', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      _expectContextKeys(controller, inSnippetMode: false);

      final SnippetSession session = controller.insertSnippet(
        r'${1|alpha,bravo|}-${2:two}-$0',
      );
      expect(controller.activeSnippetSession, same(session));
      expect(session.modeState.inSnippetMode, isTrue);
      _expectContextKeys(
        controller,
        inSnippetMode: true,
        hasPrevTabstop: false,
        hasNextTabstop: true,
      );
      expect(
        _context(controller).get('inSnippetChoice'),
        isTrue,
        reason: 'first group contains a choice placeholder',
      );

      session.next();
      _expectContextKeys(
        controller,
        inSnippetMode: true,
        hasPrevTabstop: true,
        hasNextTabstop: true,
      );
      expect(_context(controller).get('inSnippetChoice'), isFalse);

      controller.executeCommand('leaveSnippet');
      _expectContextKeys(controller, inSnippetMode: false);
      expect(_context(controller).get('inSnippetChoice'), isFalse);
    });
  });

  group('leaveSnippet (cancel(true))', () {
    // Port of upstream `snippetController2.test.ts:437-454`
    // `'Cancelling snippet mode should discard added cursors #68512 (hard cancel)'`.
    test('hard cancel #68512 discards added cursors and keeps primary, text intact', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);

      final SnippetSession session = controller.insertSnippet(
        '.REGION \${2:FUNCTION_NAME}\n'
        'CREATE.FUNCTION \${1:VOID} \${2:FUNCTION_NAME}(\${3:})\n'
        '\t\${4:}\n'
        'END\n'
        '.ENDREGION\$0',
      );
      expect(controller.selections, <Selection>[Selection(2, 17, 2, 21)]);
      expect(session.modeState.inSnippetMode, isTrue);

      session.next();
      expect(controller.selections, <Selection>[
        Selection(1, 9, 1, 22),
        Selection(2, 22, 2, 35),
      ]);
      _expectContextKeys(
        controller,
        inSnippetMode: true,
        hasPrevTabstop: true,
        hasNextTabstop: true,
      );

      controller.setSelections(<Selection>[
        Selection(1, 22, 1, 22),
        Selection(2, 35, 2, 35),
      ]);
      _expectContextKeys(
        controller,
        inSnippetMode: true,
        hasPrevTabstop: true,
        hasNextTabstop: true,
      );
      final String textBeforeLeave = controller.value;

      expect(controller.executeCommand('leaveSnippet'), isTrue);

      // Upstream assertContextKeys(contextKeys, false, false, false) and
      // assertSelections(editor, new Selection(1, 22, 1, 22)).
      _expectContextKeys(controller, inSnippetMode: false);
      expect(_context(controller).get('inSnippetChoice'), isFalse);
      expect(controller.selections, <Selection>[Selection(1, 22, 1, 22)]);
      expect(controller.activeSnippetSession, isNull);
      expect(session.isActive, isFalse);
      expect(session.modeState.inSnippetMode, isFalse);
      expect(controller.value, textBeforeLeave);
    });

    test('leaveSnippet reduces to primary Selection without collapsing its range', () {
      // Multi-cursor insertion creates two occurrences of ${1:abcdef}.
      final MonacoEditorController multi = MonacoEditorController(
        text: 'xx\nyy',
      );
      addTearDown(multi.dispose);
      multi.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
        Selection.collapsed(const Position(2, 1)),
      ]);
      final SnippetSession session = multi.insertSnippet(r'${1:abcdef}$0');
      expect(multi.selections, hasLength(2));

      // Set sub-ranges inside each occurrence of group 1 so snippet mode stays
      // active while the primary selection is non-collapsed.
      final List<Selection> ranges = <Selection>[
        Selection(1, 2, 1, 5),
        Selection(2, 2, 2, 4),
      ];
      multi.setSelections(ranges);
      expect(session.modeState.inSnippetMode, isTrue);
      final Selection primaryBefore = multi.primarySelection;
      expect(primaryBefore.startColumn == primaryBefore.endColumn, isFalse);

      expect(multi.executeCommand('leaveSnippet'), isTrue);
      expect(multi.selections, <Selection>[primaryBefore]);
      expect(multi.activeSnippetSession, isNull);
      _expectContextKeys(multi, inSnippetMode: false);
    });

    test(
      'leaveSnippet does not undo or push an extra undo step for cancellation',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'base',
        );
        addTearDown(controller.dispose);
        controller.insertSnippet(r'${1:hello}-world$0');
        expect(controller.value, 'hello-worldbase');
        final String insertedText = controller.value;

        controller.executeCommand('leaveSnippet');
        expect(controller.value, insertedText);
        expect(controller.activeSnippetSession, isNull);

        // After leaving snippet mode Tab no longer walks placeholders: no
        // snippet session becomes active again and Tab runs normally.
        expect(controller.executeCommand('tab'), isTrue);
        expect(controller.activeSnippetSession, isNull);
      },
    );

    test('precondition inSnippetMode gates command execution when no snippet is active', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc\ndef',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection(1, 1, 1, 2),
        Selection(2, 1, 2, 3),
      ]);

      // Command is registered (returns true per port executeCommand contract),
      // but upstream EditorCommand precondition InSnippetMode prevents
      // `cancel(true)` from running — so secondary selections are NOT reduced.
      expect(controller.executeCommand('leaveSnippet'), isTrue);
      expect(controller.selections, <Selection>[
        Selection(1, 1, 1, 2),
        Selection(2, 1, 2, 3),
      ]);
      expect(controller.executeCommand('acceptSnippet'), isTrue);
      expect(controller.selections, hasLength(2));
    });

    test('leaveSnippet works on a read-only editor (upstream has no writable precondition)', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      final SnippetSession session = controller.insertSnippet(
        r'${1:abc}-${2:def}$0',
      );
      controller.options = controller.options.copyWith(readOnly: true);
      expect(controller.readOnly, isTrue);
      expect(session.modeState.inSnippetMode, isTrue);

      expect(controller.executeCommand('leaveSnippet'), isTrue);
      expect(controller.activeSnippetSession, isNull);
      expect(session.isActive, isFalse);
      _expectContextKeys(controller, inSnippetMode: false);
    });

    test('cancelActiveSnippetSession (cancel(false) replacement path) keeps selections', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'one\ntwo',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
        Selection.collapsed(const Position(2, 1)),
      ]);
      controller.insertSnippet(r'${1:abc}$0');
      expect(controller.selections, hasLength(2));

      expect(controller.cancelActiveSnippetSession(), isTrue);
      // Upstream `cancel()` / `cancel(false)` does not reset selections.
      expect(controller.selections, hasLength(2));
      expect(controller.activeSnippetSession, isNull);
      _expectContextKeys(controller, inSnippetMode: false);
    });
  });

  group('acceptSnippet (finish())', () {
    test('steps next() through every placeholder to final tab stop and disposes session', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      final SnippetSession session = controller.insertSnippet(
        r'${1:one}-${2:two}-${3:three}$0',
      );
      expect(controller.value, 'one-two-three');
      expect(controller.selections, <Selection>[Selection(1, 1, 1, 4)]);

      expect(controller.executeCommand('acceptSnippet'), isTrue);

      // Upstream finish() lands the caret on $0 (end of group 0, which is the
      // last ordered stop after 1, 2, 3) and _updateState() cancels(false).
      expect(controller.value, 'one-two-three');
      expect(controller.selections, <Selection>[Selection(1, 14, 1, 14)]);
      expect(controller.activeSnippetSession, isNull);
      expect(session.isActive, isFalse);
      expect(session.modeState.inSnippetMode, isFalse);
      _expectContextKeys(
        controller,
        inSnippetMode: false,
        hasPrevTabstop: false,
        hasNextTabstop: false,
      );
      expect(
        controller.executeCommand('acceptSnippet'),
        isTrue,
        reason: 'second call is a harmless no-op after mode exit',
      );
      expect(controller.selections, <Selection>[Selection(1, 14, 1, 14)]);
    });

    test(
      'stops at an explicit non-trailing final tab stop, not end of line',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
        );
        addTearDown(controller.dispose);
        controller.insertSnippet(r'${1:foo} + ${2:bar}$0 tail');

        expect(controller.executeCommand('acceptSnippet'), isTrue);
        expect(controller.value, 'foo + bar tail');
        // $0 sits right after `bar` (column 10), before ` tail`.
        expect(controller.selections, <Selection>[Selection(1, 10, 1, 10)]);
        expect(controller.activeSnippetSession, isNull);
        _expectContextKeys(controller, inSnippetMode: false);
      },
    );

    test('single-placeholder snippet jumps straight to final tab stop', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'prefix ',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 8)),
      ]);
      final SnippetSession session = controller.insertSnippet(
        r'${1:hello} world',
      );
      expect(controller.value, 'prefix hello world');
      // Only ${1:hello} is a placeholder; `world` is plain text so $0 is
      // appended at the end of the snippet insertion.
      expect(session.modeState.inSnippetMode, isTrue);

      expect(controller.executeCommand('acceptSnippet'), isTrue);
      expect(controller.value, 'prefix hello world');
      expect(controller.selections, hasLength(1));
      expect(controller.selections.single.positionColumn, 19);
      expect(controller.activeSnippetSession, isNull);
      _expectContextKeys(controller, inSnippetMode: false);
    });

    test('finish loop oracle: matches repeated next() to mode exit (transforms included)', () {
      final MonacoEditorController viaCommand = MonacoEditorController(
        text: '',
      );
      final MonacoEditorController viaLoop = MonacoEditorController(text: '');
      addTearDown(viaCommand.dispose);
      addTearDown(viaLoop.dispose);

      const String source = r'${1:alpha}-${2:$1-BETA}-${3:gamma}';
      viaCommand.insertSnippet(source);
      final SnippetSession loopSession = viaLoop.insertSnippet(source);
      while (loopSession.modeState.inSnippetMode) {
        if (!loopSession.next()) break;
      }

      expect(viaCommand.executeCommand('acceptSnippet'), isTrue);
      expect(viaCommand.value, viaLoop.value);
      expect(viaCommand.selections, viaLoop.selections);
      expect(viaCommand.selections.single.positionColumn, 23);
    });

    test('multi-cursor acceptSnippet keeps every cursor at its final tab stop (cancel(false))', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'l1\nl2',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
        Selection.collapsed(const Position(2, 1)),
      ]);
      controller.insertSnippet(r'${1:a}-${2:b}$0');
      expect(controller.value, 'a-bl1\na-bl2');
      expect(controller.selections, hasLength(2));

      expect(controller.executeCommand('acceptSnippet'), isTrue);

      // Upstream `finish()` calls `cancel()` with `resetSelection: false`, so
      // unlike `leaveSnippet` BOTH cursors remain at their `$0` positions.
      expect(controller.selections, hasLength(2));
      expect(controller.selections, <Selection>[
        Selection(1, 4, 1, 4),
        Selection(2, 4, 2, 4),
      ]);
      expect(controller.activeSnippetSession, isNull);
      _expectContextKeys(controller, inSnippetMode: false);
    });

    test(
      'acceptSnippet works on read-only editors (no writable precondition)',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
        );
        addTearDown(controller.dispose);
        controller.insertSnippet(r'${1:abc}-${2:def}$0');
        controller.options = controller.options.copyWith(readOnly: true);
        expect(controller.readOnly, isTrue);

        expect(controller.executeCommand('acceptSnippet'), isTrue);
        expect(controller.value, 'abc-def');
        expect(controller.selections, <Selection>[Selection(1, 8, 1, 8)]);
        expect(controller.activeSnippetSession, isNull);
        _expectContextKeys(controller, inSnippetMode: false);
      },
    );

    test('after acceptSnippet a new insertSnippet starts a fresh session (no merge)', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      final SnippetSession first = controller.insertSnippet(r'${1:a}-${2:b}$0');
      controller.executeCommand('acceptSnippet');
      expect(first.isActive, isFalse);
      expect(controller.activeSnippetSession, isNull);

      final SnippetSession second = controller.insertSnippet(r'${1:new}$0');
      expect(second, isNot(same(first)));
      expect(controller.activeSnippetSession, same(second));
      expect(second.modeState.inSnippetMode, isTrue);
      _expectContextKeys(
        controller,
        inSnippetMode: true,
        hasPrevTabstop: false,
        hasNextTabstop: true,
      );
    });
  });
}
