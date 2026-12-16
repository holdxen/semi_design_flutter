// `editor.action.toggleHighContrast`: the command/keybinding side of the
// standalone high-contrast theme action.
//
// Reference (VS Code @ bfbf12b35b9):
//   * `src/vs/editor/standalone/browser/toggleHighContrast/toggleHighContrast.ts`
//     — action id `editor.action.toggleHighContrast`, label "Toggle High
//     Contrast Theme", no precondition (so read-only editors can run it) and
//     no default keybinding.
//   * `standaloneThemeService.toggleHighContrast` semantics are covered by
//     `test/monaco/editor_view/monaco_high_contrast_test.dart`; these tests
//     assert that the command registry, command catalog and keybinding
//     resolver actually reach that logic.
//
// The default keymap mirrors upstream: the action has no default keybinding,
// so it is reached through quick command or a host-supplied `extraKeybinding`.
import 'package:flutter/widgets.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';

const String _id = 'editor.action.toggleHighContrast';

EditorKeyChord _chord(
  EditorKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  bool meta = false,
}) => EditorKeyChord(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta);

ContextKeyService _context({
  bool textInputFocus = true,
  bool editorReadonly = false,
}) => ContextKeyService(<String, Object?>{
  'textInputFocus': textInputFocus,
  'editorTextFocus': textInputFocus,
  'editorReadonly': editorReadonly,
  'editorReadOnly': editorReadonly,
  'writable': !editorReadonly,
});

void main() {
  setUp(MonacoThemes.resetForTesting);
  tearDown(MonacoThemes.resetForTesting);

  group('controller command', () {
    test('is registered and toggles the light theme through hc-light', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);

      expect(controller.isCommandRegistered(_id), isTrue);
      expect(
        controller.registeredCommandIds,
        contains('editor.action.toggleHighContrast'),
      );
      expect(controller.executeCommand(_id), isTrue);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
      expect(MonacoThemes.currentTheme.isHighContrast, isTrue);

      expect(controller.executeCommand(_id), isTrue);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vs));
      expect(MonacoThemes.currentTheme.isHighContrast, isFalse);
    });

    test('toggles the dark theme through hc-black and back', () {
      MonacoThemes.setTheme('vs-dark');
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);

      expect(controller.executeCommand(_id), isTrue);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcBlack));
      expect(MonacoThemes.currentTheme.isDark, isTrue);

      expect(controller.executeCommand(_id), isTrue);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.vsDark));
    });

    test('restores a custom theme saved before the toggle', () {
      final MonacoTheme custom = MonacoThemes.defineTheme(
        id: 'toggle-custom',
        base: 'vs',
        colors: const <String, Color>{},
      );
      MonacoThemes.setTheme(custom.id);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);

      controller.executeCommand(_id);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
      controller.executeCommand(_id);
      expect(MonacoThemes.currentTheme, same(custom));
    });

    test('is allowed on a read-only model (upstream has no precondition)', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);

      expect(controller.executeCommand(_id), isTrue);
      expect(MonacoThemes.currentTheme, same(MonacoThemes.hcLight));
      expect(controller.value, 'abc');
    });

    test('notifies MonacoThemes listeners so widgets can repaint', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      int notifications = 0;
      void listener() => notifications++;
      MonacoThemes.current.addListener(listener);
      addTearDown(() => MonacoThemes.current.removeListener(listener));

      controller.executeCommand(_id);
      expect(notifications, 1);
      expect(MonacoThemes.autoDetectHighContrast, isTrue);
      expect(MonacoThemes.highContrastActive, isFalse);
    });
  });

  group('command catalog', () {
    test('publishes metadata with the upstream label as an alias', () {
      final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
          .metadataFor(_id);
      expect(metadata, isNotNull);
      expect(metadata!.id, _id);
      expect(metadata.title, isNotEmpty);
      expect(metadata.category, isNotEmpty);
      expect(metadata.when, isNull);
      expect(metadata.showInQuickAccess, isTrue);
      expect(
        metadata.aliases,
        containsAll(<String>[
          'Toggle High Contrast Theme',
          'Toggle High Contrast',
          'High Contrast',
        ]),
      );
    });

    test('is offered by quick command even on a read-only model', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);
      final Set<String> availableIds = <String>{
        ...controller.registeredCommandIds,
        ...MonacoQuickAccessCommands.uiActionIds,
      };
      final List<MonacoCommandMetadata> visible =
          MonacoCommandCatalog.availableCommands(
            controller.commandMetadata,
            availableIds: availableIds,
            context: _context(editorReadonly: true),
          );
      expect(
        visible.map((MonacoCommandMetadata m) => m.id),
        contains('editor.action.toggleHighContrast'),
      );
    });
  });

  group('keybinding path', () {
    test('upstream has no default keybinding and the port adds none', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        expect(
          defaultMonacoKeybindings(os: os)
              .any((KeybindingRule r) => r.commandId == _id),
          isFalse,
          reason:
              'editor.action.toggleHighContrast has no default keybinding on '
              '$os upstream',
        );
        expect(
          monacoCommandKeybindingLabel(_id, os: os),
          isNull,
          reason: 'no keybinding label is derived from the default keymap',
        );
      }
    });

    test('a host extraKeybinding can bind the action', () {
      final KeybindingResolver resolver = KeybindingResolver(<KeybindingRule>[
        ...defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
        KeybindingRule(
          _chord(EditorKey.keyH, ctrl: true, shift: true, alt: true),
          'editor.action.toggleHighContrast',
        ),
      ]);
      expect(
        resolver.resolve(
          _chord(EditorKey.keyH, ctrl: true, shift: true, alt: true),
          _context(),
        ),
        'editor.action.toggleHighContrast',
      );
    });
  });
}
