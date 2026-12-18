// `editor.action.clipboardCopyWithSyntaxHighlightingAction` command metadata.
//
// Upstream reference (VS Code `bfbf12b35b9`):
//   `src/vs/editor/contrib/clipboard/browser/clipboard.ts:160`
//   `ExecCommandCopyWithSyntaxHighlightingAction`:
//     * id: 'editor.action.clipboardCopyWithSyntaxHighlightingAction'
//     * label: "Copy with Syntax Highlighting"
//     * precondition: undefined
//     * kbOpts: { kbExpr: EditorContextKeys.textInputFocus, primary: 0,
//       weight: KeybindingWeight.EditorContrib } — `primary: 0` means no
//       default keybinding.
//
// The port registers it on the controller next to the other platform clipboard
// commands (only when a clipboard adapter is injected) and gives it catalog
// metadata so the quick command palette can list and run it.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';

ContextKeyService _context({bool readOnly = false}) =>
    ContextKeyService(<String, Object?>{
      'editorTextFocus': true,
      'textInputFocus': true,
      'editorFocus': true,
      'editorReadonly': readOnly,
      'editorReadOnly': readOnly,
      'writable': !readOnly,
    });

void main() {
  group('command id and catalog metadata', () {
    test('id is the upstream spelling', () {
      expect(
        MonacoClipboardCommands.copyWithSyntaxHighlighting,
        'editor.action.clipboardCopyWithSyntaxHighlightingAction',
      );
    });

    test('allIds carries the whole clipboard family exactly once', () {
      expect(MonacoClipboardCommands.allIds.toSet().length, 4);
      expect(MonacoClipboardCommands.allIds, <String>[
        MonacoClipboardCommands.copy,
        MonacoClipboardCommands.cut,
        MonacoClipboardCommands.paste,
        MonacoClipboardCommands.copyWithSyntaxHighlighting,
      ]);
      expect(MonacoClipboardCommands.copy, 'editor.action.clipboardCopyAction');
      expect(MonacoClipboardCommands.cut, 'editor.action.clipboardCutAction');
      expect(
        MonacoClipboardCommands.paste,
        'editor.action.clipboardPasteAction',
      );
    });

    test('catalog metadata matches the upstream action', () {
      final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoClipboardCommands.copyWithSyntaxHighlighting);
      expect(metadata, isNotNull);
      expect(metadata!.id, MonacoClipboardCommands.copyWithSyntaxHighlighting);
      expect(metadata.title, '复制（带语法高亮）');
      expect(metadata.category, '剪贴板');
      // Upstream `precondition: undefined`.
      expect(metadata.when, isNull);
      expect(metadata.showInQuickAccess, isTrue);
      expect(metadata.aliases, contains('Copy with Syntax Highlighting'));
      expect(metadata.aliases, contains('Copy as HTML'));
      expect(
        metadata.isAvailable(_context()),
        isTrue,
        reason: 'no precondition upstream, so it is available everywhere',
      );
      expect(metadata.isAvailable(_context(readOnly: true)), isTrue);
    });

    test('metadata exists even when the clipboard adapter is missing', () {
      // Upstream registers the action unconditionally; the Dart port registers
      // the handler only with an injected clipboard, but the catalog row must
      // still exist so quick command can describe it.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      expect(
        controller.isCommandRegistered(
          MonacoClipboardCommands.copyWithSyntaxHighlighting,
        ),
        isFalse,
      );
      expect(
        MonacoCommandCatalog.builtIn.metadataFor(
          MonacoClipboardCommands.copyWithSyntaxHighlighting,
        ),
        isNotNull,
      );
    });

    test('registration follows the injected clipboard adapter', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        clipboard: MemoryMonacoClipboard(),
      );
      addTearDown(controller.dispose);
      expect(
        controller.isCommandRegistered(
          MonacoClipboardCommands.copyWithSyntaxHighlighting,
        ),
        isTrue,
      );
      expect(
        controller.commandMetadata
            .map((MonacoCommandMetadata m) => m.id)
            .contains(MonacoClipboardCommands.copyWithSyntaxHighlighting),
        isTrue,
      );
    });
  });

  group('keybinding', () {
    test('has no default keybinding upstream (primary: 0)', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        expect(
          monacoCommandKeybindingLabel(
            MonacoClipboardCommands.copyWithSyntaxHighlighting,
            os: os,
          ),
          isNull,
          reason: 'ExecCommandCopyWithSyntaxHighlightingAction binds nothing',
        );
      }
    });

    test('the default keymap never resolves to the action', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os);
        expect(
          rules
              .where(
                (KeybindingRule rule) =>
                    rule.commandId ==
                    MonacoClipboardCommands.copyWithSyntaxHighlighting,
              )
              .length,
          0,
        );
      }
    });

    test('the plain clipboard chords still target the platform commands', () {
      final KeybindingResolver resolver = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.mac),
      );
      expect(
        resolver.resolve(
          const EditorKeyChord(EditorKey.keyC, meta: true),
          _context(),
        ),
        MonacoClipboardCommands.copy,
      );
      expect(
        resolver.resolve(
          const EditorKeyChord(EditorKey.keyX, meta: true),
          _context(),
        ),
        MonacoClipboardCommands.cut,
      );
      expect(
        resolver.resolve(
          const EditorKeyChord(EditorKey.keyV, meta: true),
          _context(),
        ),
        MonacoClipboardCommands.paste,
      );
    });
  });
}
