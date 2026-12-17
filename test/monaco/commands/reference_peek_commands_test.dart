// Command ids, metadata, preconditions and default keybindings for the
// references-peek / goto-symbol command family (MON-F-25 references,
// MON-F-49 goto-symbol commands).
//
// Expectations come from VS Code `bfbf12b35b9`:
//   * `src/vs/editor/contrib/gotoSymbol/browser/goToCommands.ts`
//       - `editor.action.referenceSearch.trigger` (PeekReferencesAction):
//         title "Peek References", precondition
//         `hasReferenceProvider && !inPeekEditor && !isInEmbeddedEditor`,
//         **no** default keybinding, menu `MenuId.EditorContextPeek`
//         group `peek` order 6;
//       - `editor.action.goToReferences` (GoToReferencesAction): title
//         "Go to References", precondition `hasReferenceProvider &&
//         !inPeekEditor && !isInEmbeddedEditor`, keybinding
//         `Shift+F12` (when `editorTextFocus`, weight
//         `KeybindingWeight.EditorContrib`);
//       - `editor.action.findReferences`, `editor.action.goToLocations`,
//         `editor.action.peekLocations`: `CommandsRegistry` commands with an
//         args metadata block and no keybinding / precondition;
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesController.ts`
//       - `closeReferenceSearch` (alias `closeReferenceSearchEditor`):
//         keybinding `Escape` / `Shift+Escape`, when
//         `referenceSearchVisible && !config.editor.stablePeek &&
//         (editorTextFocus || !inputFocused)`, weight
//         `KeybindingWeight.WorkbenchContrib + 50`;
//       - `goToNextReference`: `F4` primary, `F12` secondary, when
//         `referenceSearchVisible || inPeekEditor`, weight
//         `EditorContrib - 10`;
//       - `goToPreviousReference`: `Shift+F4` primary, `Shift+F12` secondary,
//         same when/weight;
//   * `src/vs/editor/contrib/gotoSymbol/browser/symbolNavigation.ts`
//       - `editor.gotoNextSymbolFromResult`: precondition `hasSymbols`,
//         keybinding `F12`, weight `EditorContrib`;
//       - `editor.gotoNextSymbolFromResult.cancel`: when `hasSymbols`,
//         keybinding `Escape`, weight `EditorContrib`.
//
// The port keeps one `when` string per rule (no `secondary` chord list), so
// upstream secondary chords become separate rules with the same `when` and
// weight. Weights use the port's 1000-based contrib scale (see
// `default_keybindings.dart`): `EditorContrib` = 1100.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/input/flutter_keymap.dart'
    show editorKeyFor;
import 'package:flutter/services.dart' show LogicalKeyboardKey;

EditorKeyChord _chord(
  EditorKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  bool meta = false,
}) => EditorKeyChord(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta);

ContextKeyService _context({
  bool editorTextFocus = true,
  bool readOnly = false,
  bool hasReferenceProvider = true,
  bool hasDefinitionProvider = true,
  bool referenceSearchVisible = false,
  bool hasSymbols = false,
  bool hasSelection = false,
  bool messageVisible = false,
  bool markersNavigationVisible = false,
  bool linkedEditingInputVisible = false,
  bool selectionAnchorSet = false,
  bool parameterHintsVisible = false,
}) => ContextKeyService(<String, Object?>{
  'editorTextFocus': editorTextFocus,
  'textInputFocus': editorTextFocus,
  'editorFocus': editorTextFocus,
  'editorReadonly': readOnly,
  'editorReadOnly': readOnly,
  'writable': !readOnly,
  'editorHasReferenceProvider': hasReferenceProvider,
  'editorHasDefinitionProvider': hasDefinitionProvider,
  'referenceSearchVisible': referenceSearchVisible,
  'hasSymbols': hasSymbols,
  'editorHasSelection': hasSelection,
  'messageVisible': messageVisible,
  'markersNavigationVisible': markersNavigationVisible,
  'LinkedEditingInputVisible': linkedEditingInputVisible,
  'selectionAnchorSet': selectionAnchorSet,
  'parameterHintsVisible': parameterHintsVisible,
  'editorHasMultipleSelections': false,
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

  group('command ids match the upstream registrations', () {
    test('ids are the upstream spellings', () {
      expect(
        MonacoViewCommands.peekReferences,
        'editor.action.referenceSearch.trigger',
      );
      expect(MonacoViewCommands.goToReferences, 'editor.action.goToReferences');
      expect(MonacoViewCommands.findReferences, 'editor.action.findReferences');
      expect(MonacoViewCommands.goToLocations, 'editor.action.goToLocations');
      expect(MonacoViewCommands.peekLocations, 'editor.action.peekLocations');
      expect(MonacoViewCommands.closeReferenceSearch, 'closeReferenceSearch');
      expect(MonacoViewCommands.goToNextReference, 'goToNextReference');
      expect(
        MonacoViewCommands.goToPreviousReference,
        'goToPreviousReference',
      );
      expect(
        MonacoViewCommands.gotoNextSymbolFromResult,
        'editor.gotoNextSymbolFromResult',
      );
      expect(
        MonacoViewCommands.gotoNextSymbolFromResultCancel,
        'editor.gotoNextSymbolFromResult.cancel',
      );
    });

    test('referencePeekIds carries the whole family exactly once', () {
      expect(MonacoViewCommands.referencePeekIds.toSet().length, 9);
      expect(MonacoViewCommands.referencePeekIds, <String>[
        MonacoViewCommands.peekReferences,
        MonacoViewCommands.findReferences,
        MonacoViewCommands.goToLocations,
        MonacoViewCommands.peekLocations,
        MonacoViewCommands.closeReferenceSearch,
        MonacoViewCommands.goToNextReference,
        MonacoViewCommands.goToPreviousReference,
        MonacoViewCommands.gotoNextSymbolFromResult,
        MonacoViewCommands.gotoNextSymbolFromResultCancel,
      ]);
    });

    test('the family has metadata even where the widget does not register it', () {
      for (final String id in MonacoViewCommands.referencePeekIds) {
        expect(
          MonacoCommandCatalog.builtIn.metadataFor(id),
          isNotNull,
          reason: '$id must have quick-command metadata',
        );
      }
    });

    test('argument-only commands are hidden from quick access', () {
      // `editor.action.findReferences` / `goToLocations` / `peekLocations`
      // are `CommandsRegistry` commands taking structured arguments, so the
      // palette cannot run them (upstream has no palette menu item either).
      for (final String id in <String>[
        MonacoViewCommands.findReferences,
        MonacoViewCommands.goToLocations,
        MonacoViewCommands.peekLocations,
      ]) {
        expect(
          MonacoCommandCatalog.builtIn.metadataFor(id)!.showInQuickAccess,
          isFalse,
          reason: '$id must stay out of quick access',
        );
      }
      // The peek/navigation commands are ordinary actions and stay listed.
      for (final String id in <String>[
        MonacoViewCommands.peekReferences,
        MonacoViewCommands.closeReferenceSearch,
        MonacoViewCommands.goToNextReference,
        MonacoViewCommands.goToPreviousReference,
        MonacoViewCommands.gotoNextSymbolFromResult,
        MonacoViewCommands.gotoNextSymbolFromResultCancel,
      ]) {
        expect(
          MonacoCommandCatalog.builtIn.metadataFor(id)!.showInQuickAccess,
          isTrue,
          reason: '$id must be listed in quick access',
        );
      }
    });
  });

  group('preconditions follow the upstream when clauses', () {
    List<String> visible(
      Iterable<String> ids,
      Map<String, Object?> keys,
    ) => MonacoCommandCatalog.availableCommands(
      MonacoCommandCatalog.builtIn.descriptors,
      availableIds: ids.toSet(),
      context: ContextKeyService(keys),
      includeHidden: true,
    ).map((MonacoCommandMetadata d) => d.id).toList();

    test('references actions require a reference provider', () {
      // `goToCommands.ts` preconditions both references actions on
      // `EditorContextKeys.hasReferenceProvider` (plus the peek/embedded
      // negations this port has no context key for).
      final List<String> ids = <String>[
        MonacoViewCommands.goToReferences,
        MonacoViewCommands.peekReferences,
      ];
      expect(visible(ids, <String, Object?>{}), isEmpty);
      expect(
        visible(ids, <String, Object?>{'editorHasReferenceProvider': true})
            .toSet(),
        ids.toSet(),
      );
    });

    test('closeReferenceSearch / goToNext|PreviousReference are gated on '
        'referenceSearchVisible', () {
      // `referencesController.ts`: the close rule uses
      // `ctxReferenceSearchVisible` and both navigation rules use
      // `ContextKeyExpr.or(ctxReferenceSearchVisible, PeekContext.inPeekEditor)`.
      final List<String> ids = <String>[
        MonacoViewCommands.closeReferenceSearch,
        MonacoViewCommands.goToNextReference,
        MonacoViewCommands.goToPreviousReference,
      ];
      expect(visible(ids, <String, Object?>{}), isEmpty);
      expect(
        visible(ids, <String, Object?>{'referenceSearchVisible': true})
            .toSet(),
        ids.toSet(),
      );
    });

    test('symbol-navigation commands are gated on hasSymbols', () {
      // `symbolNavigation.ts` uses `ctxHasSymbols` for both the editor command
      // precondition and the cancel keybinding's `when`.
      final List<String> ids = <String>[
        MonacoViewCommands.gotoNextSymbolFromResult,
        MonacoViewCommands.gotoNextSymbolFromResultCancel,
      ];
      expect(visible(ids, <String, Object?>{}), isEmpty);
      expect(
        visible(ids, <String, Object?>{'hasSymbols': true}).toSet(),
        ids.toSet(),
      );
    });

    test('the argument-only goto commands carry no precondition', () {
      // `CommandsRegistry.registerCommand` for findReferences/goToLocations/
      // peekLocations has no precondition upstream.
      expect(
        visible(<String>[MonacoViewCommands.goToLocations], <String, Object?>{}),
        <String>[MonacoViewCommands.goToLocations],
      );
    });
  });

  group('default keybindings', () {
    test('goToNextReference is F4 with F12 as the upstream secondary chord', () {
      final ContextKeyService peekVisible = _context(
        referenceSearchVisible: true,
      );
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(_chord(EditorKey.f4), peekVisible),
          MonacoViewCommands.goToNextReference,
        );
        // `secondary: [KeyCode.F12]` upstream.
        expect(
          resolver.resolve(_chord(EditorKey.f12), peekVisible),
          MonacoViewCommands.goToNextReference,
        );
      }
    });

    test('goToPreviousReference is Shift+F4 with Shift+F12 as the upstream '
        'secondary chord', () {
      final ContextKeyService peekVisible = _context(
        referenceSearchVisible: true,
      );
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(_chord(EditorKey.f4, shift: true), peekVisible),
          MonacoViewCommands.goToPreviousReference,
        );
        expect(
          resolver.resolve(_chord(EditorKey.f12, shift: true), peekVisible),
          MonacoViewCommands.goToPreviousReference,
        );
      }
    });

    test('reference navigation chords do not fire while the peek is closed', () {
      final ContextKeyService closed = _context();
      // Without `referenceSearchVisible` F4 has no binding at all.
      expect(mac.resolve(_chord(EditorKey.f4), closed), isNull);
      expect(linux.resolve(_chord(EditorKey.f4), closed), isNull);
      // F12 falls back to Go to Definition (`editor.action.revealDefinition`),
      // which is the pre-existing binding.
      expect(
        mac.resolve(_chord(EditorKey.f12), closed),
        MonacoViewCommands.revealDefinition,
      );
      expect(
        mac.resolve(_chord(EditorKey.f12, shift: true), closed),
        MonacoViewCommands.goToReferences,
      );
    });

    test('closeReferenceSearch is Escape / Shift+Escape while the peek is '
        'visible and outranks every other Escape rule', () {
      final ContextKeyService everything = _context(
        referenceSearchVisible: true,
        hasSelection: true,
        messageVisible: true,
        markersNavigationVisible: true,
        linkedEditingInputVisible: true,
        selectionAnchorSet: true,
        parameterHintsVisible: true,
      );
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(_chord(EditorKey.escape), everything),
          MonacoViewCommands.closeReferenceSearch,
        );
        expect(
          resolver.resolve(_chord(EditorKey.escape, shift: true), everything),
          MonacoViewCommands.closeReferenceSearch,
        );
      }
      // Closed peek: Escape falls back to the ordinary core commands.
      expect(
        linux.resolve(_chord(EditorKey.escape), _context()),
        isNot(MonacoViewCommands.closeReferenceSearch),
      );
    });

    test('editor.gotoNextSymbolFromResult is F12 while hasSymbols, and '
        'editor.gotoNextSymbolFromResult.cancel is Escape', () {
      final ContextKeyService hasSymbols = _context(hasSymbols: true);
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(_chord(EditorKey.f12), hasSymbols),
          MonacoViewCommands.gotoNextSymbolFromResult,
        );
        expect(
          resolver.resolve(_chord(EditorKey.escape), hasSymbols),
          MonacoViewCommands.gotoNextSymbolFromResultCancel,
        );
      }
      // Without `hasSymbols` F12 stays Go to Definition.
      expect(
        linux.resolve(_chord(EditorKey.f12), _context()),
        MonacoViewCommands.revealDefinition,
      );
    });

    test('the peek trigger and the argument-only commands have no default '
        'keybinding', () {
      // Upstream `PeekReferencesAction` has no `keybinding` block, and the
      // `CommandsRegistry` commands have no `KeybindingsRegistry` rule.
      for (final String id in <String>[
        MonacoViewCommands.peekReferences,
        MonacoViewCommands.findReferences,
        MonacoViewCommands.goToLocations,
        MonacoViewCommands.peekLocations,
      ]) {
        expect(
          monacoCommandKeybindingLabel(id, os: MonacoOperatingSystem.linux),
          isNull,
          reason: '$id must not have a default keybinding',
        );
      }
    });

    test('keybinding labels match the upstream chord spelling', () {
      expect(
        monacoCommandKeybindingLabel(
          MonacoViewCommands.goToNextReference,
          os: MonacoOperatingSystem.linux,
        ),
        'F4',
      );
      expect(
        monacoCommandKeybindingLabel(
          MonacoViewCommands.goToPreviousReference,
          os: MonacoOperatingSystem.linux,
        ),
        'Shift+F4',
      );
      expect(
        monacoCommandKeybindingLabel(
          MonacoViewCommands.closeReferenceSearch,
          os: MonacoOperatingSystem.linux,
        ),
        // The port's keybinding labels use the upstream `KeyCode` short name
        // (`Escape` in VS Code's `KeybindingService`); this port spells it
        // `Esc` (`keybinding_label.dart`), which every other Escape binding
        // already asserts.
        'Esc',
      );
      expect(
        monacoCommandKeybindingLabel(
          MonacoViewCommands.gotoNextSymbolFromResult,
          os: MonacoOperatingSystem.linux,
        ),
        'F12',
      );
      expect(
        monacoCommandKeybindingLabel(
          MonacoViewCommands.gotoNextSymbolFromResultCancel,
          os: MonacoOperatingSystem.linux,
        ),
        'Esc',
      );
    });
  });

  group('Flutter keymap', () {
    test('F4 maps onto EditorKey.f4', () {
      // `goToNextReference`'s primary chord is `KeyCode.F4`.
      expect(editorKeyFor(LogicalKeyboardKey.f4), EditorKey.f4);
    });
  });
}
