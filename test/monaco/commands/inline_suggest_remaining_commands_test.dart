// Upstream-derived metadata/keybinding tests for the six remaining inline
// suggestion command ids (VS Code `bfbf12b35b9`):
//
// * `contrib/inlineCompletions/browser/controller/commandIds.ts`:
//   `inlineSuggestCommitAlternativeActionId` =
//   `editor.action.inlineSuggest.commitAlternativeAction`,
//   `jumpToNextInlineEditId` = `editor.action.inlineSuggest.jump`,
//   `toggleShowCollapsedId` = `editor.action.inlineSuggest.toggleShowCollapsed`,
//   `renameSymbolCommandId` = `editor.action.inlineSuggest.renameSymbol`.
// * `contrib/inlineCompletions/browser/controller/commands.ts`:
//   - `AcceptInlineCompletionAlternativeAction`: precondition
//     `inlineSuggestionAlternativeActionVisible && inlineEditVisible`, kbOpts
//     `primary: Shift+Tab, weight: 203`; plus a second weight-203 rule `when:
//     inInlineEditsPreviewEditor` (no preview editor in the port).
//   - `JumpToNextInlineEdit`: precondition `inlineEditVisible`, kbOpts
//     `primary: Tab, weight: 201`, kbExpr `inlineEditVisible && !tabMovesFocus
//     && !suggestWidgetVisible && !hoverFocused && tabShouldJumpToInlineEdit`.
//   - `ToggleInlineCompletionShowCollapsed`: label "Toggle Inline Suggestions
//     Show Collapsed", precondition `ContextKeyExpr.true()`, no keybinding;
//     toggles `editor.inlineSuggest.edits.showCollapsed`.
//   - `ToggleAlwaysShowInlineSuggestionToolbar` (id
//     `editor.action.inlineSuggest.toggleAlwaysShowToolbar`): Action2 title
//     "Always Show Toolbar", `f1: false`, no keybinding, toggled by
//     `config.editor.inlineSuggest.showToolbar == 'always'`; flips
//     `editor.inlineSuggest.showToolbar` between `'always'` and `'onHover'`.
//   - `DevExtractReproSample`: label "Developer: Extract Inline Suggest State",
//     precondition `inlineEditVisible || inlineSuggestionVisible`, no
//     keybinding.
// * `contrib/inlineCompletions/browser/model/renameSymbolProcessor.ts:436`:
//   `CommandsRegistry.registerCommand(renameSymbolCommandId, (source,
//   renameRunnable) => ...)`, no precondition/keybinding/title; it is an
//   internal argument-taking command.
//
// The port has no inline-edit (NES) state, so `inlineEditVisible`,
// `inlineSuggestionAlternativeActionVisible`, `cursorAtInlineEdit`,
// `tabShouldJumpToInlineEdit`, `tabShouldAcceptInlineEdit` and
// `inInlineEditsPreviewEditor` are published as false by the view; the
// keybinding rules still document the upstream chords/weights/preconditions.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';

EditorKeyChord _chord(
  EditorKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  bool meta = false,
}) => EditorKeyChord(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta);

ContextKeyService _context([Map<String, Object?> extra = const {}]) =>
    ContextKeyService(<String, Object?>{
      'editorTextFocus': true,
      'textInputFocus': true,
      'editorFocus': true,
      'editorReadonly': false,
      'editorReadOnly': false,
      'writable': true,
      ...extra,
    });

/// A context with every key the inline keybindings read, defaulting to the
/// port's no-inline-edit state.
ContextKeyService _inlineContext({
  bool inlineSuggestionVisible = false,
  bool inlineEditVisible = false,
  bool alternativeActionVisible = false,
  bool tabShouldJump = false,
  bool tabShouldAccept = false,
  bool tabMovesFocus = false,
  bool suggestWidgetVisible = false,
  bool hoverFocused = false,
}) => _context(<String, Object?>{
  'inlineSuggestionVisible': inlineSuggestionVisible,
  'inlineEditVisible': inlineEditVisible,
  'inlineSuggestionAlternativeActionVisible': alternativeActionVisible,
  'tabShouldJumpToInlineEdit': tabShouldJump,
  'tabShouldAcceptInlineEdit': tabShouldAccept,
  'editorTabMovesFocus': tabMovesFocus,
  'suggestWidgetVisible': suggestWidgetVisible,
  'editorHoverFocused': hoverFocused,
  // `AcceptInlineCompletion`'s kbExpr also reads these two.
  'editor.hasSelection': false,
  'inlineSuggestionHasIndentationLessThanTabSize': true,
});

List<KeybindingRule> _rulesFor(MonacoOperatingSystem os, String commandId) =>
    defaultMonacoKeybindings(os: os)
        .where((KeybindingRule rule) => rule.commandId == commandId)
        .toList();

void main() {
  const List<String> newInlineIds = <String>[
    MonacoViewCommands.inlineSuggestCommitAlternativeAction,
    MonacoViewCommands.inlineSuggestJump,
    MonacoViewCommands.inlineSuggestToggleShowCollapsed,
    MonacoViewCommands.inlineSuggestRenameSymbol,
    MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
    MonacoViewCommands.inlineSuggestDevExtractRepro,
  ];

  group('command ids and catalog metadata', () {
    test('ids match commandIds.ts / commands.ts exactly', () {
      expect(
        MonacoViewCommands.inlineSuggestCommitAlternativeAction,
        'editor.action.inlineSuggest.commitAlternativeAction',
      );
      expect(
        MonacoViewCommands.inlineSuggestJump,
        'editor.action.inlineSuggest.jump',
      );
      expect(
        MonacoViewCommands.inlineSuggestToggleShowCollapsed,
        'editor.action.inlineSuggest.toggleShowCollapsed',
      );
      expect(
        MonacoViewCommands.inlineSuggestRenameSymbol,
        'editor.action.inlineSuggest.renameSymbol',
      );
      expect(
        MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
        'editor.action.inlineSuggest.toggleAlwaysShowToolbar',
      );
      expect(
        MonacoViewCommands.inlineSuggestDevExtractRepro,
        'editor.action.inlineSuggest.dev.extractRepro',
      );
    });

    test('every id is in MonacoViewCommands.allIds exactly once', () {
      for (final String id in newInlineIds) {
        expect(MonacoViewCommands.allIds, contains(id));
        expect(
          MonacoViewCommands.allIds.where((String entry) => entry == id).length,
          1,
          reason: id,
        );
      }
    });

    test('every id has a catalog descriptor with a title and category', () {
      for (final String id in newInlineIds) {
        final MonacoCommandMetadata? descriptor = MonacoCommandCatalog.builtIn
            .metadataFor(id);
        expect(descriptor, isNotNull, reason: id);
        expect(descriptor!.title, isNotEmpty, reason: id);
        expect(descriptor.category, isNotEmpty, reason: id);
        expect(descriptor.aliases, isNotEmpty, reason: id);
      }
    });

    test('jump descriptor: precondition inlineEditVisible, English label', () {
      final MonacoCommandMetadata descriptor = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.inlineSuggestJump)!;
      expect(descriptor.when, 'inlineEditVisible');
      expect(descriptor.aliases, contains('Jump to next inline edit'));
      expect(descriptor.aliases, contains('Jump'));
      // Precondition `inlineEditVisible`: false without inline-edit state,
      // and true only when the (unported) inline-edit key is set.
      expect(descriptor.isAvailable(_context()), isFalse);
      expect(
        descriptor.isAvailable(
          _context(<String, Object?>{'inlineEditVisible': true}),
        ),
        isTrue,
      );
      expect(descriptor.showInQuickAccess, isTrue);
    });

    test(
      'commitAlternativeAction descriptor: both inline-edit preconditions',
      () {
        final MonacoCommandMetadata descriptor = MonacoCommandCatalog.builtIn
            .metadataFor(
              MonacoViewCommands.inlineSuggestCommitAlternativeAction,
            )!;
        expect(
          descriptor.when,
          'inlineSuggestionAlternativeActionVisible && inlineEditVisible',
        );
        expect(
          descriptor.aliases,
          contains('Accept Inline Suggestion Alternative Action'),
        );
        expect(descriptor.isAvailable(_context()), isFalse);
        expect(
          descriptor.isAvailable(
            _context(<String, Object?>{
              'inlineEditVisible': true,
              'inlineSuggestionAlternativeActionVisible': false,
            }),
          ),
          isFalse,
        );
        expect(
          descriptor.isAvailable(
            _context(<String, Object?>{
              'inlineEditVisible': false,
              'inlineSuggestionAlternativeActionVisible': true,
            }),
          ),
          isFalse,
        );
        expect(
          descriptor.isAvailable(
            _context(<String, Object?>{
              'inlineEditVisible': true,
              'inlineSuggestionAlternativeActionVisible': true,
            }),
          ),
          isTrue,
        );
        expect(descriptor.showInQuickAccess, isTrue);
      },
    );

    test('toggleShowCollapsed descriptor: ContextKeyExpr.true()', () {
      final MonacoCommandMetadata descriptor = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.inlineSuggestToggleShowCollapsed)!;
      expect(descriptor.when, isNull);
      expect(descriptor.isAvailable(_context()), isTrue);
      expect(
        descriptor.aliases,
        contains('Toggle Inline Suggestions Show Collapsed'),
      );
      expect(descriptor.showInQuickAccess, isTrue);
    });

    test('toggleAlwaysShowToolbar descriptor: title "Always Show Toolbar"', () {
      final MonacoCommandMetadata descriptor = MonacoCommandCatalog.builtIn
          .metadataFor(
            MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
          )!;
      expect(descriptor.when, isNull);
      expect(descriptor.isAvailable(_context()), isTrue);
      expect(descriptor.aliases, contains('Always Show Toolbar'));
      expect(descriptor.showInQuickAccess, isTrue);
    });

    test('dev.extractRepro descriptor: inlineEditVisible || inlineSuggestionVisible', () {
      final MonacoCommandMetadata descriptor = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.inlineSuggestDevExtractRepro)!;
      expect(descriptor.when, 'inlineEditVisible || inlineSuggestionVisible');
      expect(
        descriptor.aliases,
        contains('Developer: Extract Inline Suggest State'),
      );
      expect(
        descriptor.aliases,
        contains('Developer: Inline Suggest Extract Repro'),
      );
      expect(descriptor.isAvailable(_context()), isFalse);
      expect(
        descriptor.isAvailable(
          _context(<String, Object?>{'inlineSuggestionVisible': true}),
        ),
        isTrue,
      );
      expect(
        descriptor.isAvailable(
          _context(<String, Object?>{'inlineEditVisible': true}),
        ),
        isTrue,
      );
      expect(descriptor.showInQuickAccess, isTrue);
    });

    test(
      'renameSymbol is internal: hidden from quick access, no precondition',
      () {
        final MonacoCommandMetadata descriptor = MonacoCommandCatalog.builtIn
            .metadataFor(MonacoViewCommands.inlineSuggestRenameSymbol)!;
        expect(descriptor.when, isNull);
        expect(descriptor.isAvailable(_context()), isTrue);
        expect(descriptor.showInQuickAccess, isFalse);
        // Upstream registers it with a title only as the alternative action's
        // "Rename" label; it takes `(source, renameRunnable)` arguments.
        expect(descriptor.aliases, contains('Rename'));
      },
    );
  });

  group('default keybindings', () {
    test(
      'jump is Tab, weight 1201 (upstream 201), with the inline-edit when',
      () {
        for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
          final List<KeybindingRule> rules = _rulesFor(
            os,
            MonacoViewCommands.inlineSuggestJump,
          );
          expect(rules, hasLength(1), reason: '$os');
          final KeybindingRule rule = rules.single;
          expect(rule.chord, _chord(EditorKey.tab), reason: '$os');
          expect(rule.weight, 1201, reason: '$os');
          expect(
            rule.when,
            'editorTextFocus && inlineEditVisible && !editorTabMovesFocus && '
            '!suggestWidgetVisible && !editorHoverFocused && '
            'tabShouldJumpToInlineEdit',
            reason: '$os',
          );
        }
      },
    );

    test('commitAlternativeAction is Shift+Tab, weight 1203 (upstream 203), '
        'gated on alternative action + inline edit', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final List<KeybindingRule> rules = _rulesFor(
          os,
          MonacoViewCommands.inlineSuggestCommitAlternativeAction,
        );
        expect(rules, hasLength(1), reason: '$os');
        final KeybindingRule rule = rules.single;
        expect(rule.chord, _chord(EditorKey.tab, shift: true), reason: '$os');
        expect(rule.weight, 1203, reason: '$os');
        expect(
          rule.when,
          'editorTextFocus && inlineSuggestionAlternativeActionVisible && '
          'inlineEditVisible',
          reason: '$os',
        );
      }
    });

    test('the other four commands have no default keybinding', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        for (final String id in <String>[
          MonacoViewCommands.inlineSuggestToggleShowCollapsed,
          MonacoViewCommands.inlineSuggestRenameSymbol,
          MonacoViewCommands.inlineSuggestToggleAlwaysShowToolbar,
          MonacoViewCommands.inlineSuggestDevExtractRepro,
        ]) {
          expect(_rulesFor(os, id), isEmpty, reason: '$os $id');
        }
      }
    });

    test(
      'Tab resolves to jump only with inlineEditVisible + tabShouldJump',
      () {
        final KeybindingResolver linux = KeybindingResolver(
          defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
        );
        final EditorKeyChord tab = _chord(EditorKey.tab);

        // The port's actual state: ghost visible, no inline edits -> the
        // ordinary inline completion commit (Tab, weight 1200), not jump.
        expect(
          linux.resolve(tab, _inlineContext(inlineSuggestionVisible: true)),
          MonacoViewCommands.inlineSuggestAccept,
        );
        // Jump requires `inlineEditVisible` (both the precondition and kbExpr),
        // `tabShouldJumpToInlineEdit`, and none of the exclusion keys.
        expect(
          linux.resolve(
            tab,
            _inlineContext(
              inlineSuggestionVisible: true,
              inlineEditVisible: true,
              tabShouldJump: false,
            ),
          ),
          MonacoViewCommands.inlineSuggestAccept,
        );
        expect(
          linux.resolve(
            tab,
            _inlineContext(
              inlineSuggestionVisible: true,
              inlineEditVisible: true,
              tabShouldJump: true,
              tabMovesFocus: true,
            ),
          ),
          isNot(MonacoViewCommands.inlineSuggestJump),
        );
        expect(
          linux.resolve(
            tab,
            _inlineContext(
              inlineSuggestionVisible: true,
              inlineEditVisible: true,
              tabShouldJump: true,
              suggestWidgetVisible: true,
            ),
          ),
          isNot(MonacoViewCommands.inlineSuggestJump),
        );
        expect(
          linux.resolve(
            tab,
            _inlineContext(
              inlineSuggestionVisible: true,
              inlineEditVisible: true,
              tabShouldJump: true,
              hoverFocused: true,
            ),
          ),
          isNot(MonacoViewCommands.inlineSuggestJump),
        );
        // Weight 1201 beats `inlineSuggest.commit` (1200) once every condition
        // holds.
        expect(
          linux.resolve(
            tab,
            _inlineContext(
              inlineSuggestionVisible: true,
              inlineEditVisible: true,
              tabShouldJump: true,
            ),
          ),
          MonacoViewCommands.inlineSuggestJump,
        );
      },
    );

    test('Shift+Tab resolves to the alternative action only when gated', () {
      final KeybindingResolver linux = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
      );
      final EditorKeyChord shiftTab = _chord(EditorKey.tab, shift: true);

      // Port state: no inline edit / alternative action -> not the command
      // (Shift+Tab stays the ordinary outdent).
      expect(
        linux.resolve(shiftTab, _inlineContext()),
        isNot(MonacoViewCommands.inlineSuggestCommitAlternativeAction),
      );
      expect(
        linux.resolve(
          shiftTab,
          _inlineContext(
            inlineEditVisible: true,
            alternativeActionVisible: false,
          ),
        ),
        isNot(MonacoViewCommands.inlineSuggestCommitAlternativeAction),
      );
      expect(
        linux.resolve(
          shiftTab,
          _inlineContext(
            inlineEditVisible: false,
            alternativeActionVisible: true,
          ),
        ),
        isNot(MonacoViewCommands.inlineSuggestCommitAlternativeAction),
      );
      // Both preconditions hold: weight 1203 beats the default outdent (0).
      expect(
        linux.resolve(
          shiftTab,
          _inlineContext(
            inlineSuggestionVisible: true,
            inlineEditVisible: true,
            alternativeActionVisible: true,
          ),
        ),
        MonacoViewCommands.inlineSuggestCommitAlternativeAction,
      );
    });
  });
}
