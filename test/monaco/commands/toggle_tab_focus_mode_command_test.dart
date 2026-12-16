// `editor.action.toggleTabFocusMode`: command, keybindings, catalog metadata.
//
// Reference (VS Code @ bfbf12b35b9):
//   * `src/vs/editor/contrib/toggleTabFocusMode/browser/toggleTabFocusMode.ts`
//     — action id `editor.action.toggleTabFocusMode`, label "Toggle Tab Key
//     Moves Focus", no precondition, `f1: true`;
//     keybinding primary `CtrlCmd+M`, macOS override `WinCtrl+Shift+M`
//     (Control+Shift+M, not Command), weight `KeybindingWeight.EditorContrib`.
//   * `TabFocus.setTabFocusMode` flips the process-wide mode and alerts
//     "Pressing Tab will now move focus to the next focusable element" /
//     "Pressing Tab will now insert the tab character".
//   * `EditorContextKeys.tabMovesFocus` is `editorTabMovesFocus`, with
//     `tabDoesNotMoveFocus` as its negation. Upstream `tab`/`outdent`
//     keybindings are guarded by `!editorTabMovesFocus`, so enabling the mode
//     removes the editor's Tab handling.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/tab_focus_mode.dart';
import 'package:semi_design_flutter/src/monaco/input/flutter_keymap.dart';

const String _id = 'editor.action.toggleTabFocusMode';

EditorKeyChord _chord(
  EditorKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  bool meta = false,
}) => EditorKeyChord(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta);

ContextKeyService _context({bool readOnly = false}) =>
    ContextKeyService(<String, Object?>{
      'editorTextFocus': true,
      'textInputFocus': true,
      'editorFocus': true,
      'editorReadonly': readOnly,
      'editorReadOnly': readOnly,
      'writable': !readOnly,
    });

ContextKeyService _controllerContext(
  MonacoEditorController controller, {
  bool editorHasFocus = true,
}) {
  final ContextKeyService context = ContextKeyService(<String, Object?>{
    'editorTextFocus': editorHasFocus,
    'textInputFocus': editorHasFocus,
    'editorFocus': editorHasFocus,
  });
  controller.applyContextKeys(context);
  return context;
}

void main() {
  setUp(MonacoTabFocus.instance.resetForTesting);
  tearDown(MonacoTabFocus.instance.resetForTesting);

  group('controller command', () {
    test('is registered and toggles the global mode with upstream alerts', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);

      expect(controller.isCommandRegistered(_id), isTrue);
      expect(controller.registeredCommandIds, contains(_id));
      expect(controller.tabMovesFocus, isFalse);

      expect(controller.executeCommand(_id), isTrue);
      expect(MonacoTabFocus.instance.tabFocusMode, isTrue);
      expect(controller.tabMovesFocus, isTrue);
      expect(
        MonacoTabFocus.instance.lastAnnouncement,
        'Pressing Tab will now move focus to the next focusable element',
      );

      expect(controller.executeCommand(_id), isTrue);
      expect(MonacoTabFocus.instance.tabFocusMode, isFalse);
      expect(controller.tabMovesFocus, isFalse);
      expect(
        MonacoTabFocus.instance.lastAnnouncement,
        'Pressing Tab will now insert the tab character',
      );
      expect(controller.value, 'abc');
    });

    test('is allowed on a read-only model (upstream has no precondition)', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);

      expect(controller.executeCommand(_id), isTrue);
      expect(controller.tabMovesFocus, isTrue);
      expect(controller.value, 'abc');
      // The action's own handler is read-only safe; normal editing commands
      // stay blocked.
      expect(controller.executeCommand('tab'), isFalse);
      expect(controller.value, 'abc');
    });

    test('the command handler toggles the process-wide state for every '
        'editor', () {
      final MonacoEditorController first = MonacoEditorController(text: 'a');
      final MonacoEditorController second = MonacoEditorController(text: 'b');
      addTearDown(first.dispose);
      addTearDown(second.dispose);

      expect(first.executeCommand(_id), isTrue);
      expect(first.tabMovesFocus, isTrue);
      expect(second.tabMovesFocus, isTrue);
      expect(MonacoTabFocus.instance.tabFocusMode, isTrue);

      expect(second.executeCommand(_id), isTrue);
      expect(first.tabMovesFocus, isFalse);
      expect(second.tabMovesFocus, isFalse);
    });
  });

  group('command catalog', () {
    test('publishes the upstream label and has no precondition', () {
      final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
          .metadataFor(_id);
      expect(metadata, isNotNull);
      expect(metadata!.id, _id);
      expect(metadata.title, isNotEmpty);
      expect(metadata.category, isNotEmpty);
      expect(metadata.when, isNull, reason: 'upstream has no precondition');
      expect(metadata.showInQuickAccess, isTrue);
      expect(
        metadata.aliases,
        containsAll(<String>[
          'Toggle Tab Key Moves Focus',
          'Tab Focus Mode',
          'Tab Moves Focus',
        ]),
      );
      expect(metadata.isAvailable(_context()), isTrue);
      expect(metadata.isAvailable(_context(readOnly: true)), isTrue);
    });

    test('is offered by quick command, including on read-only models', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);
      final Set<String> availableIds = <String>{
        ...controller.registeredCommandIds,
        ...MonacoQuickAccessCommands.uiActionIds,
      };

      for (final ContextKeyService context in <ContextKeyService>[
        _context(),
        _context(readOnly: true),
      ]) {
        final List<MonacoCommandMetadata> visible =
            MonacoCommandCatalog.availableCommands(
              controller.commandMetadata,
              availableIds: availableIds,
              context: context,
            );
        expect(visible.map((MonacoCommandMetadata m) => m.id), contains(_id));
      }
    });

    test('is searchable by the upstream English label', () {
      final MonacoCommandMetadata metadata = MonacoCommandCatalog.builtIn
          .metadataFor(_id)!;
      final List<MonacoCommandMetadata> matches = MonacoCommandCatalog.builtIn
          .search(
            'tab moves focus',
            candidates: <MonacoCommandMetadata>[metadata],
          );
      expect(matches, <MonacoCommandMetadata>[metadata]);
    });
  });

  group('default keybindings', () {
    test('Windows and Linux bind Ctrl+M with no when clause', () {
      for (final MonacoOperatingSystem os in <MonacoOperatingSystem>[
        MonacoOperatingSystem.windows,
        MonacoOperatingSystem.linux,
      ]) {
        final List<KeybindingRule> rules = defaultMonacoKeybindings(os: os)
            .where((KeybindingRule r) => r.commandId == _id)
            .toList();
        expect(rules, hasLength(1), reason: 'one rule on $os');
        expect(rules.single.chord, _chord(EditorKey.keyM, ctrl: true));
        expect(rules.single.when, isNull);
        expect(rules.single.nextChord, isNull);
        expect(rules.single.weight, 1100);
        expect(
          monacoCommandKeybindingLabel(_id, os: os),
          'Ctrl+M',
          reason: 'upstream primary is Ctrl+M on $os',
        );
      }
    });

    test(
      'macOS replaces the primary with Control+Shift+M (WinCtrl+Shift+M)',
      () {
        final List<KeybindingRule> rules = defaultMonacoKeybindings(
          os: MonacoOperatingSystem.mac,
        ).where((KeybindingRule r) => r.commandId == _id).toList();
        expect(rules, hasLength(1));
        expect(
          rules.single.chord,
          _chord(EditorKey.keyM, ctrl: true, shift: true),
          reason: 'WinCtrl is Control; Command (meta) is not part of the chord',
        );
        expect(rules.single.chord.meta, isFalse);
        expect(rules.single.when, isNull);
        expect(rules.single.weight, 1100);
        expect(
          monacoCommandKeybindingLabel(_id, os: MonacoOperatingSystem.mac),
          '⌃⇧M',
        );
      },
    );

    test('the resolver reaches the command through the default keymap', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      // Upstream has no `when` on the action, so even focus-less/read-only
      // contexts resolve it.
      final ContextKeyService context = _context(readOnly: true);

      final KeybindingResolver linux = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
      );
      expect(linux.resolve(_chord(EditorKey.keyM, ctrl: true), context), _id);
      expect(
        linux.resolve(_chord(EditorKey.keyM, ctrl: true, meta: true), context),
        isNull,
      );
      expect(
        linux.resolve(_chord(EditorKey.keyM, ctrl: true, shift: true), context),
        isNull,
      );
      expect(linux.resolve(_chord(EditorKey.keyM), context), isNull);

      final KeybindingResolver mac = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.mac),
      );
      expect(
        mac.resolve(_chord(EditorKey.keyM, ctrl: true, shift: true), context),
        _id,
      );
      expect(mac.resolve(_chord(EditorKey.keyM, meta: true), context), isNull);
      expect(mac.resolve(_chord(EditorKey.keyM, ctrl: true), context), isNull);
    });

    test('maps LogicalKeyboardKey.keyM so the chord is reachable from '
        'Flutter key events', () {
      expect(editorKeyFor(LogicalKeyboardKey.keyM), EditorKey.keyM);
    });
  });

  group('tab keybinding interaction', () {
    test('enabling the mode removes the editor tab/outdent bindings through '
        'the context keys', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final KeybindingResolver resolver = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
      );

      expect(
        resolver.resolve(_chord(EditorKey.tab), _controllerContext(controller)),
        'tab',
      );
      expect(
        resolver.resolve(
          _chord(EditorKey.tab, shift: true),
          _controllerContext(controller),
        ),
        'outdent',
      );

      expect(controller.executeCommand(_id), isTrue);
      final ContextKeyService enabledContext = _controllerContext(controller);
      expect(enabledContext.getBool('editorTabMovesFocus'), isTrue);
      expect(enabledContext.getBool('tabDoesNotMoveFocus'), isFalse);
      expect(
        resolver.resolve(_chord(EditorKey.tab), enabledContext),
        isNull,
        reason: 'upstream tab keybinding is guarded by !editorTabMovesFocus',
      );
      expect(
        resolver.resolve(_chord(EditorKey.tab, shift: true), enabledContext),
        isNull,
        reason:
            'upstream outdent keybinding is guarded by '
            '!editorTabMovesFocus',
      );
      // The toggle action itself has no when clause and stays reachable.
      expect(
        resolver.resolve(_chord(EditorKey.keyM, ctrl: true), enabledContext),
        _id,
      );
    });

    test('disabling the mode restores the tab/outdent bindings', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      final KeybindingResolver resolver = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
      );

      controller.executeCommand(_id);
      expect(
        resolver.resolve(_chord(EditorKey.tab), _controllerContext(controller)),
        isNull,
      );
      controller.executeCommand(_id);
      expect(
        resolver.resolve(_chord(EditorKey.tab), _controllerContext(controller)),
        'tab',
      );
      expect(
        resolver.resolve(
          _chord(EditorKey.tab, shift: true),
          _controllerContext(controller),
        ),
        'outdent',
      );
    });

    test(
      'a read-only model never binds tab/outdent, regardless of the mode',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abc',
          options: MonacoEditorOptions(readOnly: true),
        );
        addTearDown(controller.dispose);
        final KeybindingResolver resolver = KeybindingResolver(
          defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
        );
        expect(
          resolver.resolve(
            _chord(EditorKey.tab),
            _controllerContext(controller),
          ),
          isNull,
        );
        controller.executeCommand(_id);
        expect(
          resolver.resolve(
            _chord(EditorKey.tab),
            _controllerContext(controller),
          ),
          isNull,
        );
      },
    );
  });
}
