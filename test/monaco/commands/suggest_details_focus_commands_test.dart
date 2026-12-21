// Command-layer expectations for the suggest details focus commands added in
// wave 116 (MON-F-56).
//
// Upstream sources (VS Code `bfbf12b35b9`, 1.148.0; used as the expectation,
// never the port):
//  * `src/vs/editor/contrib/suggest/browser/suggestController.ts`
//      - `:739-741` `toggleSuggestionFocus()` -> `widget.toggleDetailsFocus()`
//      - `:1050-1062` `registerEditorCommand({ id: 'toggleSuggestionFocus',
//        precondition: SuggestContext.Visible, kbOpts: { weight, kbExpr:
//        EditorContextKeys.textInputFocus, primary: CtrlCmd|Alt|Space, mac:
//        WinCtrl|Alt|Space } })`
//      - `:1119-1135` `suggestWidgetCopy`: an `EditorCommand` with
//        `precondition: SuggestContext.DetailsFocused`, `kbOpts: { weight:
//        weight + 10, kbExpr: SuggestContext.DetailsFocused, primary:
//        CtrlCmd|KeyC, win: { primary: CtrlCmd|KeyC, secondary:
//        [CtrlCmd|Insert] } }`, run body
//        `getWindow(editor.getDomNode()).document.execCommand('copy')`.
//      - `:837` `const weight = KeybindingWeight.EditorContrib + 90`.
//  * `src/vs/editor/contrib/suggest/browser/suggest.ts:36`: `DetailsFocused`
//    raw context key `suggestWidgetDetailsFocused`.
//  * `src/vs/editor/browser/editorExtensions.ts:125-146`: an `EditorCommand`'s
//    `precondition` is ANDed with its `kbExpr` into the keybinding `when`.
//  * `src/vs/platform/keybinding/common/keybindingsRegistry.ts:121-141`: `win`
//    overrides apply on Windows only; `mac` only on macOS.
//  * VS Code #207014 "[win] Ctrl+INS doesn't copy from suggest details"
//    (`4e1f33661de`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';

EditorKeyChord _chord(
  EditorKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  bool meta = false,
}) => EditorKeyChord(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta);

ContextKeyService _context(Map<String, Object?> extra) =>
    ContextKeyService(<String, Object?>{
      'editorTextFocus': true,
      'textInputFocus': true,
      'editorFocus': true,
      'editorReadonly': false,
      'editorReadOnly': false,
      'writable': true,
      ...extra,
    });

Iterable<KeybindingRule> _rulesFor(
  MonacoOperatingSystem os,
  String commandId,
) =>
    defaultMonacoKeybindings(os: os)
        .where((KeybindingRule rule) => rule.commandId == commandId);

void main() {
  group('suggest details focus command ids', () {
    test('match suggestController.ts', () {
      expect(
        MonacoViewCommands.toggleSuggestionFocus,
        'editor.action.toggleSuggestionFocus',
      );
      expect(MonacoViewCommands.suggestWidgetCopy, 'suggestWidgetCopy');
    });

    test(
      'are registered by the mounted widget (MonacoViewCommands.allIds)',
      () {
        expect(
          MonacoViewCommands.allIds,
          containsAll(<String>[
            MonacoViewCommands.toggleSuggestionFocus,
            MonacoViewCommands.suggestWidgetCopy,
          ]),
        );
      },
    );
  });

  group('suggest details focus command metadata', () {
    test('toggleSuggestionFocus is gated on suggestWidgetVisible', () {
      final MonacoCommandMetadata toggle = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.toggleSuggestionFocus)!;
      // `precondition: SuggestContext.Visible`.
      expect(toggle.when, 'suggestWidgetVisible');
      expect(toggle.aliases, contains('Toggle Suggestion Focus'));
      expect(toggle.title, isNotEmpty);
      expect(
        toggle.isAvailable(
          _context(<String, Object?>{'suggestWidgetVisible': false}),
        ),
        isFalse,
      );
      expect(
        toggle.isAvailable(
          _context(<String, Object?>{'suggestWidgetVisible': true}),
        ),
        isTrue,
      );
    });

    test('suggestWidgetCopy is gated on suggestWidgetDetailsFocused', () {
      final MonacoCommandMetadata copy = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.suggestWidgetCopy)!;
      // `precondition: SuggestContext.DetailsFocused`.
      expect(copy.when, 'suggestWidgetDetailsFocused');
      expect(copy.aliases, contains('Copy Suggestion Details'));
      expect(copy.title, isNotEmpty);
      expect(
        copy.isAvailable(
          _context(<String, Object?>{'suggestWidgetDetailsFocused': false}),
        ),
        isFalse,
      );
      expect(
        copy.isAvailable(
          _context(<String, Object?>{'suggestWidgetDetailsFocused': true}),
        ),
        isTrue,
      );
    });
  });

  group('suggest details focus default keybindings', () {
    final Map<MonacoOperatingSystem, KeybindingResolver> resolvers =
        <MonacoOperatingSystem, KeybindingResolver>{
          for (final MonacoOperatingSystem os in MonacoOperatingSystem.values)
            os: KeybindingResolver(defaultMonacoKeybindings(os: os)),
        };

    test('toggleSuggestionFocus is Ctrl+Alt+Space at weight 1190', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final List<KeybindingRule> rules = _rulesFor(
          os,
          MonacoViewCommands.toggleSuggestionFocus,
        ).toList();
        expect(rules, hasLength(1), reason: 'one rule on ${os.name}');
        final KeybindingRule rule = rules.single;
        expect(rule.chord, _chord(EditorKey.space, ctrl: true, alt: true));
        // `precondition` AND `kbExpr` (`editorExtensions.ts:132-137`).
        expect(rule.when, 'suggestWidgetVisible && textInputFocus');
        // `KeybindingWeight.EditorContrib + 90` -> 1100 + 90 in the port.
        expect(rule.weight, 1190);
        expect(
          resolvers[os]!.resolve(
            _chord(EditorKey.space, ctrl: true, alt: true),
            _context(<String, Object?>{'suggestWidgetVisible': true}),
          ),
          MonacoViewCommands.toggleSuggestionFocus,
          reason: os.name,
        );
      }
      // The mac override is WinCtrl (Control), not Command.
      expect(
        resolvers[MonacoOperatingSystem.mac]!.resolve(
          _chord(EditorKey.space, meta: true, alt: true),
          _context(<String, Object?>{'suggestWidgetVisible': true}),
        ),
        isNot(MonacoViewCommands.toggleSuggestionFocus),
      );
    });

    test('toggleSuggestionFocus requires widget visibility and text focus', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final KeybindingResolver resolver = resolvers[os]!;
        final EditorKeyChord chord = _chord(
          EditorKey.space,
          ctrl: true,
          alt: true,
        );
        expect(
          resolver.resolve(
            chord,
            _context(<String, Object?>{'suggestWidgetVisible': false}),
          ),
          isNull,
          reason: 'hidden widget on ${os.name}',
        );
        expect(
          resolver.resolve(
            chord,
            _context(<String, Object?>{
              'suggestWidgetVisible': true,
              'textInputFocus': false,
            }),
          ),
          isNull,
          reason: 'details focused (textInputFocus false) on ${os.name}',
        );
        // Ctrl+Space still triggers the widget, not the focus toggle.
        expect(
          resolver.resolve(
            _chord(EditorKey.space, ctrl: true),
            _context(<String, Object?>{
              'suggestWidgetVisible': true,
              'editorHasCompletionItemProvider': true,
            }),
          ),
          'editor.action.triggerSuggest',
        );
      }
    });

    test('suggestWidgetCopy is CtrlCmd+C at weight 1200, details-focused '
        'only', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final List<KeybindingRule> rules = _rulesFor(
          os,
          MonacoViewCommands.suggestWidgetCopy,
        ).toList();
        expect(rules, hasLength(1), reason: 'one rule on ${os.name}');
        final KeybindingRule rule = rules.single;
        expect(
          rule.chord,
          os == MonacoOperatingSystem.mac
              ? _chord(EditorKey.keyC, meta: true)
              : _chord(EditorKey.keyC, ctrl: true),
        );
        // precondition and kbExpr are both `suggestWidgetDetailsFocused`.
        expect(rule.when, 'suggestWidgetDetailsFocused');
        // `weight + 10` = `EditorContrib + 90 + 10` -> 1200 in the port.
        expect(rule.weight, 1200);
      }
      // `weight + 10` outranks the core CtrlCmd+C copy action (weight 0), so
      // the details selection is copied while the details pane has focus.
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final EditorKeyChord primary = os == MonacoOperatingSystem.mac
            ? _chord(EditorKey.keyC, meta: true)
            : _chord(EditorKey.keyC, ctrl: true);
        expect(
          resolvers[os]!.resolve(
            primary,
            _context(<String, Object?>{
              'textInputFocus': false,
              'suggestWidgetDetailsFocused': true,
            }),
          ),
          MonacoViewCommands.suggestWidgetCopy,
          reason: os.name,
        );
        // The list has focus (editor text focus): the condition fails and the
        // key falls through to the core editor copy action, never the details
        // copy command.
        expect(
          resolvers[os]!.resolve(
            primary,
            _context(<String, Object?>{
              'textInputFocus': true,
              'suggestWidgetDetailsFocused': false,
            }),
          ),
          isNot(MonacoViewCommands.suggestWidgetCopy),
          reason: os.name,
        );
      }
    });

    test('keybinding labels follow the platform chords', () {
      expect(
        monacoCommandKeybindingLabel(
          MonacoViewCommands.toggleSuggestionFocus,
          os: MonacoOperatingSystem.linux,
        ),
        'Ctrl+Alt+Space',
      );
      expect(
        monacoCommandKeybindingLabel(
          MonacoViewCommands.toggleSuggestionFocus,
          os: MonacoOperatingSystem.windows,
        ),
        'Ctrl+Alt+Space',
      );
      expect(
        monacoCommandKeybindingLabel(
          MonacoViewCommands.toggleSuggestionFocus,
          os: MonacoOperatingSystem.mac,
        ),
        '⌃⌥Space',
      );
      expect(
        monacoCommandKeybindingLabel(
          MonacoViewCommands.suggestWidgetCopy,
          os: MonacoOperatingSystem.linux,
        ),
        'Ctrl+C',
      );
      expect(
        monacoCommandKeybindingLabel(
          MonacoViewCommands.suggestWidgetCopy,
          os: MonacoOperatingSystem.mac,
        ),
        '⌘C',
      );
    });
  });
}
