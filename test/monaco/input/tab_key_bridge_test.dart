// Tab / Shift+Tab routing between the editor and Flutter focus traversal.
//
// Upstream (`coreCommands.ts` @ bfbf12b35b9):
//   * `tab` — precondition `writable`, kbExpr `editorTextFocus &&
//     tabDoesNotMoveFocus`, primary Tab; inserts indentation (or advances a
//     snippet);
//   * `outdent` — same guards, primary Shift+Tab; outdents the selected lines.
// When `editorTabMovesFocus` is true (or the model is read-only) no editor
// command matches Tab, so focus moves instead. The Dart controller cannot move
// Flutter focus; `MonacoTabKeyBridge` exposes the decision and delegates
// focus movement to a host callback or lets Flutter's traversal continue.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/tab_focus_mode.dart';
import 'package:semi_design_flutter/src/monaco/input/tab_key_bridge.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const String _toggleId = 'editor.action.toggleTabFocusMode';

void main() {
  setUp(MonacoTabFocus.instance.resetForTesting);
  tearDown(MonacoTabFocus.instance.resetForTesting);

  group('normal editing', () {
    test('Tab inserts indentation at the caret', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      final MonacoTabKeyBridge bridge = MonacoTabKeyBridge(
        controller: controller,
      );

      final MonacoTabKeyRoute route = bridge.route();
      expect(route.action, MonacoTabKeyAction.insertTab);
      expect(route.forward, isTrue);
      expect(route.commandId, 'tab');
      expect(route.reason, 'editor-command');
      expect(route.isHandledByEditor, isTrue);

      expect(bridge.handleTabKey(), isTrue);
      // insertSpaces: true, tabSize: 4, caret at visible column 1 -> 3 spaces.
      expect(controller.value, 'a   bc');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 5)),
      );
    });

    test('Shift+Tab outdents the selected lines', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '    abc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 5)),
      ]);
      final MonacoTabKeyBridge bridge = MonacoTabKeyBridge(
        controller: controller,
      );

      final MonacoTabKeyRoute route = bridge.route(shift: true);
      expect(route.action, MonacoTabKeyAction.outdent);
      expect(route.forward, isFalse);
      expect(route.commandId, 'outdent');
      expect(route.reason, 'editor-command');
      expect(route.isHandledByEditor, isTrue);

      expect(bridge.handleTabKey(shift: true), isTrue);
      expect(controller.value, 'abc');
    });

    test('route matches what executing the resolved command does', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      final MonacoTabKeyBridge bridge = MonacoTabKeyBridge(
        controller: controller,
      );

      expect(bridge.route().commandId, 'tab');
      expect(controller.executeCommand('tab'), isTrue);
      // tabSize 4 at column 1 inserts four spaces.
      expect(controller.value, '    abc');
    });
  });

  group('tab focus mode', () {
    test('enabling the mode routes Tab/Shift+Tab to focus movement', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      final MonacoTabKeyBridge bridge = MonacoTabKeyBridge(
        controller: controller,
      );
      expect(controller.executeCommand(_toggleId), isTrue);
      expect(controller.tabMovesFocus, isTrue);

      final MonacoTabKeyRoute forwardRoute = bridge.route();
      expect(forwardRoute.action, MonacoTabKeyAction.moveFocus);
      expect(forwardRoute.forward, isTrue);
      expect(forwardRoute.commandId, isNull);
      expect(forwardRoute.reason, 'tab-focus-mode');
      expect(forwardRoute.isHandledByEditor, isFalse);

      final MonacoTabKeyRoute backwardRoute = bridge.route(shift: true);
      expect(backwardRoute.action, MonacoTabKeyAction.moveFocus);
      expect(backwardRoute.forward, isFalse);
      expect(backwardRoute.reason, 'tab-focus-mode');

      // Without a host focus mover the bridge does not consume the key, so the
      // host can let Flutter's own focus traversal handle it. No text changes.
      expect(bridge.handleTabKey(), isFalse);
      expect(controller.value, 'abc');
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 2)),
      );
    });

    test('delegates focus movement to the host through onMoveFocus', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      controller.executeCommand(_toggleId);
      final List<bool> moves = <bool>[];
      final MonacoTabKeyBridge bridge = MonacoTabKeyBridge(
        controller: controller,
        onMoveFocus: ({required bool forward}) {
          moves.add(forward);
          return true;
        },
      );

      expect(bridge.handleTabKey(), isTrue);
      expect(bridge.handleTabKey(shift: true), isTrue);
      expect(moves, <bool>[true, false]);

      // A focus mover that reports "not moved" lets the event fall through.
      bridge.onMoveFocus = ({required bool forward}) => false;
      expect(bridge.handleTabKey(), isFalse);
      expect(controller.value, 'abc');
    });

    test('disabling the mode returns Tab to the editor', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      final MonacoTabKeyBridge bridge = MonacoTabKeyBridge(
        controller: controller,
      );

      controller.executeCommand(_toggleId);
      expect(bridge.route().action, MonacoTabKeyAction.moveFocus);
      controller.executeCommand(_toggleId);
      expect(bridge.route().action, MonacoTabKeyAction.insertTab);
      expect(bridge.handleTabKey(), isTrue);
      expect(controller.value, 'a   bc');
    });

    test('follows the effective mode when the option is explicitly on', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(tabFocusMode: true),
      );
      addTearDown(controller.dispose);
      final MonacoTabKeyBridge bridge = MonacoTabKeyBridge(
        controller: controller,
      );
      expect(bridge.route().action, MonacoTabKeyAction.moveFocus);
      // Toggling the global mode off does not turn off the explicit option.
      controller.executeCommand(_toggleId);
      controller.executeCommand(_toggleId);
      expect(controller.options.tabFocusMode, isTrue);
      expect(controller.tabMovesFocus, isTrue);
      expect(bridge.route().action, MonacoTabKeyAction.moveFocus);
    });
  });

  group('read-only', () {
    test('a read-only model never traps Tab: focus moves instead', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '    abc',
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 5)),
      ]);
      final List<bool> moves = <bool>[];
      final MonacoTabKeyBridge bridge = MonacoTabKeyBridge(
        controller: controller,
        onMoveFocus: ({required bool forward}) {
          moves.add(forward);
          return true;
        },
      );

      final MonacoTabKeyRoute forwardRoute = bridge.route();
      expect(forwardRoute.action, MonacoTabKeyAction.moveFocus);
      expect(forwardRoute.forward, isTrue);
      expect(forwardRoute.reason, 'read-only');
      expect(forwardRoute.commandId, isNull);

      final MonacoTabKeyRoute backwardRoute = bridge.route(shift: true);
      expect(backwardRoute.action, MonacoTabKeyAction.moveFocus);
      expect(backwardRoute.forward, isFalse);
      expect(backwardRoute.reason, 'read-only');

      expect(bridge.handleTabKey(), isTrue);
      expect(bridge.handleTabKey(shift: true), isTrue);
      expect(moves, <bool>[true, false]);
      expect(controller.value, '    abc');
    });

    test(
      'tab focus mode on a read-only model is reported as tab-focus-mode',
      () {
        MonacoTabFocus.instance.setTabFocusMode(true);
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abc',
          options: MonacoEditorOptions(readOnly: true),
        );
        addTearDown(controller.dispose);
        final MonacoTabKeyBridge bridge = MonacoTabKeyBridge(
          controller: controller,
        );
        expect(bridge.route().action, MonacoTabKeyAction.moveFocus);
        expect(bridge.route().reason, 'tab-focus-mode');
        expect(bridge.handleTabKey(), isFalse);
        expect(controller.value, 'abc');
      },
    );
  });

  group('focus and overrides', () {
    test('Tab passes through when the editor does not own text focus', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      bool moved = false;
      final MonacoTabKeyBridge bridge = MonacoTabKeyBridge(
        controller: controller,
        onMoveFocus: ({required bool forward}) {
          moved = true;
          return true;
        },
      );

      final MonacoTabKeyRoute route = bridge.route(editorHasFocus: false);
      expect(route.action, MonacoTabKeyAction.passThrough);
      expect(route.reason, 'editor-not-focused');
      expect(route.isHandledByEditor, isFalse);

      expect(bridge.handleTabKey(editorHasFocus: false), isFalse);
      expect(moved, isFalse);
      expect(controller.value, 'abc');

      // With text focus restored, the editor handles the same key.
      expect(bridge.route().action, MonacoTabKeyAction.insertTab);
    });

    test(
      'a host keybinding that wins on Tab is passed through, not swallowed',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abc',
        );
        addTearDown(controller.dispose);
        final KeybindingResolver resolver = KeybindingResolver(<KeybindingRule>[
          ...defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
          const KeybindingRule(
            EditorKeyChord(EditorKey.tab),
            'host.customTab',
            when: 'editorTextFocus',
            weight: 2000,
          ),
        ]);
        final MonacoTabKeyBridge bridge = MonacoTabKeyBridge(
          controller: controller,
          resolver: resolver,
        );

        final MonacoTabKeyRoute route = bridge.route();
        expect(route.action, MonacoTabKeyAction.passThrough);
        expect(route.commandId, 'host.customTab');
        expect(route.reason, 'host-keybinding');
        expect(bridge.handleTabKey(), isFalse);
        expect(controller.value, 'abc');
      },
    );

    test('route descriptions are diagnostic-friendly', () {
      const MonacoTabKeyRoute route = MonacoTabKeyRoute(
        action: MonacoTabKeyAction.moveFocus,
        forward: false,
        reason: 'tab-focus-mode',
      );
      expect(
        route.toString(),
        'MonacoTabKeyRoute(action: moveFocus, forward: false, '
        'commandId: null, reason: tab-focus-mode)',
      );
      expect(
        const MonacoTabKeyRoute(
          action: MonacoTabKeyAction.outdent,
          forward: false,
          commandId: 'outdent',
        ).isHandledByEditor,
        isTrue,
      );
      expect(
        const MonacoTabKeyRoute(
          action: MonacoTabKeyAction.passThrough,
          forward: true,
        ).isHandledByEditor,
        isFalse,
      );
    });
  });
}
