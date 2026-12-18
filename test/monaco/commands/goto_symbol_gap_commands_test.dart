// Command ids, metadata and keybindings for the two goto-symbol ids that were
// missing from the port.
//
// Upstream reference (VS Code `bfbf12b35b9`),
// `src/vs/editor/contrib/gotoSymbol/browser/goToCommands.ts`:
//   * `:743` `GenericGoToLocationAction` —
//       id `editor.action.goToLocation`, title "Go to Any Symbol",
//       precondition `!inPeekEditor && !isInEmbeddedEditor` (`PeekContext.
//       notInPeekEditor` + `EditorContextKeys.isInEmbeddedEditor.toNegated()`),
//       no keybinding and no `menu` entry (the class is constructed with an
//       explicit `Location[]` inside `editor.action.goToLocations`);
//   * `:447` `PeekDeclarationAction` (via `DeclarationAction`) —
//       id `editor.action.peekDeclaration`, title "Peek Declaration",
//       precondition `hasDeclarationProvider && !inPeekEditor &&
//       !isInEmbeddedEditor`, `openInPeek: true`, menu
//       `MenuId.EditorContextPeek` group `peek` order 3, **no** keybinding.
//
// The port has no peek editor and no embedded-editor marker, so the remaining
// precondition is `editorHasDeclarationProvider`; `goToLocation` keeps no
// precondition (upstream's two negated ones are structural).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';

ContextKeyService _context({
  bool hasDeclarationProvider = true,
  bool hasDefinitionProvider = true,
  bool hasReferenceProvider = true,
  bool readOnly = false,
}) => ContextKeyService(<String, Object?>{
  'editorTextFocus': true,
  'textInputFocus': true,
  'editorFocus': true,
  'editorReadonly': readOnly,
  'editorReadOnly': readOnly,
  'writable': !readOnly,
  'editorHasDeclarationProvider': hasDeclarationProvider,
  'hasDeclarationProvider': hasDeclarationProvider,
  'editorHasDefinitionProvider': hasDefinitionProvider,
  'hasDefinitionProvider': hasDefinitionProvider,
  'editorHasReferenceProvider': hasReferenceProvider,
  'hasReferenceProvider': hasReferenceProvider,
});

void main() {
  group('command ids', () {
    test('ids are the upstream spellings', () {
      expect(MonacoViewCommands.goToLocation, 'editor.action.goToLocation');
      expect(
        MonacoViewCommands.peekDeclaration,
        'editor.action.peekDeclaration',
      );
    });

    test('both ids are registered by the mounted editor (allIds)', () {
      expect(
        MonacoViewCommands.allIds,
        contains(MonacoViewCommands.goToLocation),
      );
      expect(
        MonacoViewCommands.allIds,
        contains(MonacoViewCommands.peekDeclaration),
      );
      // Exactly once.
      expect(
        MonacoViewCommands.allIds
            .where((String id) => id == MonacoViewCommands.goToLocation)
            .length,
        1,
      );
      expect(
        MonacoViewCommands.allIds
            .where((String id) => id == MonacoViewCommands.peekDeclaration)
            .length,
        1,
      );
      // Together with the other goto-symbol actions.
      expect(
        MonacoViewCommands.allIds,
        contains(MonacoViewCommands.revealDefinition),
      );
      expect(
        MonacoViewCommands.allIds,
        contains(MonacoViewCommands.peekDefinition),
      );
      expect(
        MonacoViewCommands.allIds,
        contains(MonacoViewCommands.goToReferences),
      );
    });
  });

  group('catalog metadata', () {
    test('goToLocation matches GenericGoToLocationAction', () {
      final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.goToLocation);
      expect(metadata, isNotNull);
      expect(metadata!.title, '跳转到任意符号');
      expect(metadata.category, '导航');
      expect(metadata.aliases, contains('Go to Any Symbol'));
      // Upstream's action is constructed with its reference list, so it needs a
      // command argument: hidden from the palette like the other argument-only
      // goto commands.
      expect(metadata.showInQuickAccess, isFalse);
      // `notInPeekEditor && !isInEmbeddedEditor` — both structural in the port.
      expect(metadata.when, isNull);
      expect(metadata.isAvailable(_context()), isTrue);
      expect(metadata.isAvailable(_context(readOnly: true)), isTrue);
    });

    test('peekDeclaration matches PeekDeclarationAction', () {
      final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoViewCommands.peekDeclaration);
      expect(metadata, isNotNull);
      expect(metadata!.title, '查看声明');
      expect(metadata.category, '导航');
      expect(metadata.when, 'editorHasDeclarationProvider');
      expect(metadata.showInQuickAccess, isTrue);
      expect(metadata.aliases, contains('Peek Declaration'));
      expect(metadata.aliases, contains('Declaration'));
      expect(
        metadata.isAvailable(_context(hasDeclarationProvider: true)),
        isTrue,
      );
      expect(
        metadata.isAvailable(_context(hasDeclarationProvider: false)),
        isFalse,
        reason: 'upstream precondition hasDeclarationProvider',
      );
    });
  });

  group('keybindings', () {
    test('neither id has a default keybinding upstream', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        expect(
          monacoCommandKeybindingLabel(MonacoViewCommands.goToLocation, os: os),
          isNull,
        );
        expect(
          monacoCommandKeybindingLabel(
            MonacoViewCommands.peekDeclaration,
            os: os,
          ),
          isNull,
        );
      }
    });

    test('the default keymap never resolves to them', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os);
        for (final String id in <String>[
          MonacoViewCommands.goToLocation,
          MonacoViewCommands.peekDeclaration,
        ]) {
          expect(
            rules.where((KeybindingRule rule) => rule.commandId == id).length,
            0,
          );
        }
      }
    });

    test('F12/Shift+F12 keep their definition/reference targets', () {
      final KeybindingResolver resolver = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.mac),
      );
      expect(
        resolver.resolve(const EditorKeyChord(EditorKey.f12), _context()),
        MonacoViewCommands.revealDefinition,
      );
      expect(
        resolver.resolve(
          const EditorKeyChord(EditorKey.f12, shift: true),
          _context(),
        ),
        MonacoViewCommands.goToReferences,
      );
    });
  });

  group('registration', () {
    test('headless controller does not register them', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      expect(
        controller.isCommandRegistered(MonacoViewCommands.goToLocation),
        isFalse,
      );
      expect(
        controller.isCommandRegistered(MonacoViewCommands.peekDeclaration),
        isFalse,
      );
    });
  });
}
