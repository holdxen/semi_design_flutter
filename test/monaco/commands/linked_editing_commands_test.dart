// Command metadata and default keybindings for `contrib/linkedEditing`.
//
// Upstream (`contrib/linkedEditing/browser/linkedEditing.ts`):
//   * `editor.action.linkedEditing` — label "Start Linked Editing",
//     precondition `writable && hasRenameProvider`, primary
//     `CtrlCmd+Shift+F2` with `editorTextFocus` and EditorContrib weight.
//     `EditorContextKeys.hasRenameProvider` is the context key
//     `editorHasRenameProvider`; this port models both halves in the keybinding
//     and command catalog, and the controller handler repeats the rename check
//     so direct `executeCommand` calls cannot bypass it.
//   * `cancelLinkedEditingInput` — precondition `LinkedEditingInputVisible`,
//     primary `Escape`, secondary `Shift+Escape`, `editorTextFocus`, weight
//     EditorContrib+99 (above the anchor cancel and the core selection rules).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';

EditorKeyChord chord(
  EditorKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  bool meta = false,
}) => EditorKeyChord(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta);

ContextKeyService context({
  bool editorTextFocus = true,
  bool textInputFocus = true,
  bool editorReadonly = false,
  bool linkedEditingInputVisible = false,
  bool selectionAnchorSet = false,
  bool hasRenameProvider = true,
  bool hasSelection = false,
  bool hasMultipleSelections = false,
}) => ContextKeyService(<String, Object?>{
  'editorTextFocus': editorTextFocus,
  'textInputFocus': textInputFocus,
  'editorFocus': editorTextFocus,
  'editorReadonly': editorReadonly,
  'editorReadOnly': editorReadonly,
  'writable': !editorReadonly,
  'LinkedEditingInputVisible': linkedEditingInputVisible,
  'selectionAnchorSet': selectionAnchorSet,
  'editorHasRenameProvider': hasRenameProvider,
  'hasRenameProvider': hasRenameProvider,
  'editorHasSelection': hasSelection,
  'editorHasMultipleSelections': hasMultipleSelections,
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

  group('command metadata', () {
    test('both commands are described and registered by the controller', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      expect(controller.registeredCommandIds, contains('editor.action.linkedEditing'));
      expect(controller.registeredCommandIds, contains('cancelLinkedEditingInput'));

      final MonacoCommandMetadata start = MonacoCommandCatalog.builtIn
          .metadataFor('editor.action.linkedEditing')!;
      expect(start.title, '开始链接编辑');
      expect(start.category, '编辑');
      expect(start.when, '!editorReadonly && editorHasRenameProvider');
      expect(start.aliases, contains('Start Linked Editing'));
      expect(start.showInQuickAccess, isTrue);

      final MonacoCommandMetadata cancel = MonacoCommandCatalog.builtIn
          .metadataFor('cancelLinkedEditingInput')!;
      expect(cancel.title, '取消链接编辑');
      expect(cancel.category, '编辑');
      expect(cancel.when, 'LinkedEditingInputVisible');
      expect(cancel.aliases, contains('Cancel Linked Editing'));
      expect(cancel.showInQuickAccess, isTrue);
    });

    test('availability follows the context keys', () {
      final MonacoCommandMetadata start = MonacoCommandCatalog.builtIn
          .metadataFor('editor.action.linkedEditing')!;
      final MonacoCommandMetadata cancel = MonacoCommandCatalog.builtIn
          .metadataFor('cancelLinkedEditingInput')!;

      expect(start.isAvailable(context()), isTrue);
      expect(start.isAvailable(context(editorReadonly: true)), isFalse);
      expect(start.isAvailable(context(hasRenameProvider: false)), isFalse);
      expect(
        start.isAvailable(
          context(editorReadonly: true, hasRenameProvider: false),
        ),
        isFalse,
      );

      expect(cancel.isAvailable(context()), isFalse);
      expect(
        cancel.isAvailable(context(linkedEditingInputVisible: true)),
        isTrue,
      );
      // Upstream has no writable precondition on the cancel command.
      expect(
        cancel.isAvailable(
          context(linkedEditingInputVisible: true, editorReadonly: true),
        ),
        isTrue,
      );
    });

    test('quick command/help labels use the resolved keybinding', () {
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.linkedEditing',
          os: MonacoOperatingSystem.mac,
        ),
        '⇧⌘F2',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.linkedEditing',
          os: MonacoOperatingSystem.linux,
        ),
        'Ctrl+Shift+F2',
      );
      expect(
        monacoCommandKeybindingLabel(
          'cancelLinkedEditingInput',
          os: MonacoOperatingSystem.linux,
        ),
        'Esc',
      );
    });
  });

  group('editor.action.linkedEditing keybinding', () {
    test('is CtrlCmd+Shift+F2 on every platform', () {
      expect(
        mac.resolve(
          chord(EditorKey.f2, meta: true, shift: true),
          context(),
        ),
        'editor.action.linkedEditing',
      );
      expect(
        linux.resolve(
          chord(EditorKey.f2, ctrl: true, shift: true),
          context(),
        ),
        'editor.action.linkedEditing',
      );
      expect(
        windows.resolve(
          chord(EditorKey.f2, ctrl: true, shift: true),
          context(),
        ),
        'editor.action.linkedEditing',
      );
    });

    test('requires editor text focus, a writable model and a rename provider', () {
      expect(
        mac.resolve(
          chord(EditorKey.f2, meta: true, shift: true),
          context(editorTextFocus: false),
        ),
        isNull,
      );
      expect(
        mac.resolve(
          chord(EditorKey.f2, meta: true, shift: true),
          context(editorReadonly: true),
        ),
        isNull,
      );
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(
            chord(
              EditorKey.f2,
              ctrl: resolver != mac,
              meta: resolver == mac,
              shift: true,
            ),
            context(hasRenameProvider: false),
          ),
          isNull,
        );
      }
    });

    test('does not shadow the plain F2 rename binding', () {
      // Plain F2 resolves to upstream `editor.action.rename` (gated by
      // `editorHasRenameProvider`); the linked-editing rule requires
      // Shift+CtrlCmd and must not capture plain F2 or Cmd+F2.
      expect(
        mac.resolve(chord(EditorKey.f2), context()),
        'editor.action.rename',
      );
      expect(
        mac.resolve(chord(EditorKey.f2), context(hasRenameProvider: false)),
        isNull,
      );
      // Cmd/Ctrl+F2 is not rename: upstream binds `editor.action.changeAll`
      // (`CompatChangeAll` kbOpts primary `CtrlCmd | KeyCode.F2`,
      // `editorTextFocus`, writable precondition — `multicursor.ts:831`).
      expect(
        mac.resolve(
          chord(EditorKey.f2, meta: true),
          context(),
        ),
        'editor.action.changeAll',
      );
    });
  });

  group('cancelLinkedEditingInput keybinding', () {
    test('Escape and Shift+Escape are bound while the session is visible', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        final ContextKeyService visible = context(
          linkedEditingInputVisible: true,
        );
        expect(
          resolver.resolve(chord(EditorKey.escape), visible),
          'cancelLinkedEditingInput',
        );
        expect(
          resolver.resolve(
            chord(EditorKey.escape, shift: true),
            visible,
          ),
          'cancelLinkedEditingInput',
        );
      }
    });

    test('is unavailable without LinkedEditingInputVisible', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(chord(EditorKey.escape), context()),
          isNull,
        );
        expect(
          resolver.resolve(
            chord(EditorKey.escape),
            context(hasSelection: true),
          ),
          'cancelSelection',
        );
        expect(
          resolver.resolve(
            chord(EditorKey.escape),
            context(hasMultipleSelections: true),
          ),
          'removeSecondaryCursors',
        );
      }
    });

    test('outranks the anchor cancel and core selection commands', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(
            chord(EditorKey.escape),
            context(
              linkedEditingInputVisible: true,
              selectionAnchorSet: true,
              hasSelection: true,
              hasMultipleSelections: true,
            ),
          ),
          'cancelLinkedEditingInput',
        );
      }
    });

    test('requires text input focus', () {
      for (final KeybindingResolver resolver in <KeybindingResolver>[
        mac,
        linux,
        windows,
      ]) {
        expect(
          resolver.resolve(
            chord(EditorKey.escape),
            context(
              linkedEditingInputVisible: true,
              textInputFocus: false,
            ),
          ),
          isNull,
        );
      }
    });
  });
}
