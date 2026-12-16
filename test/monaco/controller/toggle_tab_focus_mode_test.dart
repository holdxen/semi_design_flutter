// `contrib/toggleTabFocusMode`: effective tab-focus state and context keys.
//
// Reference (VS Code @ bfbf12b35b9):
//   * `src/vs/editor/browser/config/tabFocus.ts` — process-wide `TabFocus`
//     emitter; `setTabFocusMode` fires on every call.
//   * `src/vs/editor/browser/config/editorConfiguration.ts:131` — effective
//     `tabFocusMode` is `option || TabFocus.getTabFocusMode()`.
//   * `src/vs/editor/common/editorContextKeys.ts` — `editorTabMovesFocus` and
//     its negation `tabDoesNotMoveFocus`.
//   * `src/vs/editor/test/browser/widget/codeEditorWidget.test.ts` and
//     `editorConfiguration.test.ts` `tabFocusMode` suites — the state matrices
//     mirrored below.
//
// Command/keybinding metadata lives in
// `test/monaco/commands/toggle_tab_focus_mode_command_test.dart`; Tab routing
// lives in `test/monaco/input/tab_key_bridge_test.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/tab_focus_mode.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

typedef _TabState = ({
  bool effective,
  bool contextMovesFocus,
  bool contextDoesNotMoveFocus,
});

void main() {
  setUp(MonacoTabFocus.instance.resetForTesting);
  tearDown(MonacoTabFocus.instance.resetForTesting);

  group('effective mode (option || global TabFocus)', () {
    for (final bool? configured in <bool?>[null, false, true]) {
      test('tabMovesFocus and context keys follow the effective mode with '
          'tabFocusMode=$configured', () {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abc',
          options: configured == null
              ? null
              : MonacoEditorOptions(tabFocusMode: configured),
        );
        addTearDown(controller.dispose);

        final List<_TabState> states = <_TabState>[];
        void record() {
          final ContextKeyService context = ContextKeyService();
          controller.applyContextKeys(context);
          states.add((
            effective: controller.tabMovesFocus,
            contextMovesFocus: context.getBool('editorTabMovesFocus'),
            contextDoesNotMoveFocus: context.getBool('tabDoesNotMoveFocus'),
          ));
        }

        // Mirrors `codeEditorWidget.test.ts`:
        // initial, global false, global true, global false,
        // option true, global false, option false.
        record();
        MonacoTabFocus.instance.setTabFocusMode(false);
        record();
        MonacoTabFocus.instance.setTabFocusMode(true);
        record();
        MonacoTabFocus.instance.setTabFocusMode(false);
        record();
        controller.options = controller.options.copyWith(tabFocusMode: true);
        record();
        MonacoTabFocus.instance.setTabFocusMode(false);
        record();
        controller.options = controller.options.copyWith(tabFocusMode: false);
        record();

        final bool initial = configured == true;
        final List<_TabState> expected = <_TabState>[
          (
            effective: initial,
            contextMovesFocus: initial,
            contextDoesNotMoveFocus: !initial,
          ),
          (
            effective: initial,
            contextMovesFocus: initial,
            contextDoesNotMoveFocus: !initial,
          ),
          (
            effective: true,
            contextMovesFocus: true,
            contextDoesNotMoveFocus: false,
          ),
          (
            effective: initial,
            contextMovesFocus: initial,
            contextDoesNotMoveFocus: !initial,
          ),
          (
            effective: true,
            contextMovesFocus: true,
            contextDoesNotMoveFocus: false,
          ),
          (
            effective: true,
            contextMovesFocus: true,
            contextDoesNotMoveFocus: false,
          ),
          (
            effective: false,
            contextMovesFocus: false,
            contextDoesNotMoveFocus: true,
          ),
        ];
        expect(states, expected);
        expect(controller.tabDoesNotMoveFocus, isNot(controller.tabMovesFocus));
      });
    }

    test('the explicit option stays stored while the global mode changes', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(tabFocusMode: false),
      );
      addTearDown(controller.dispose);
      expect(controller.options.tabFocusMode, isFalse);
      expect(controller.options.optionValue('tabFocusMode'), isFalse);

      MonacoTabFocus.instance.setTabFocusMode(true);
      expect(controller.tabMovesFocus, isTrue);
      expect(
        controller.options.tabFocusMode,
        isFalse,
        reason: 'effective tab focus is derived, not written back to options',
      );

      MonacoTabFocus.instance.setTabFocusMode(false);
      expect(controller.tabMovesFocus, isFalse);
    });
  });

  group('global TabFocus state', () {
    test('setTabFocusMode fires listeners on every call, like the emitter', () {
      final List<bool> seen = <bool>[];
      void listener(bool enabled) => seen.add(enabled);
      MonacoTabFocus.instance.addListener(listener);
      addTearDown(() => MonacoTabFocus.instance.removeListener(listener));

      MonacoTabFocus.instance.setTabFocusMode(false);
      MonacoTabFocus.instance.setTabFocusMode(false);
      MonacoTabFocus.instance.setTabFocusMode(true);
      MonacoTabFocus.instance.setTabFocusMode(true);

      expect(seen, <bool>[false, false, true, true]);
      expect(MonacoTabFocus.instance.tabFocusMode, isTrue);
      expect(MonacoTabFocus.instance.enabled, isTrue);
    });

    test('toggle flips the mode and records the upstream alert text', () {
      expect(MonacoTabFocus.instance.lastAnnouncement, isNull);
      expect(MonacoTabFocus.instance.toggle(), isTrue);
      expect(
        MonacoTabFocus.instance.lastAnnouncement,
        'Pressing Tab will now move focus to the next focusable element',
      );
      expect(MonacoTabFocus.instance.toggle(), isFalse);
      expect(
        MonacoTabFocus.instance.lastAnnouncement,
        'Pressing Tab will now insert the tab character',
      );
    });

    test(
      'resetForTesting restores the default without notifying listeners',
      () {
        MonacoTabFocus.instance.toggle();
        final List<bool> seen = <bool>[];
        void listener(bool enabled) => seen.add(enabled);
        MonacoTabFocus.instance.addListener(listener);
        addTearDown(() => MonacoTabFocus.instance.removeListener(listener));

        MonacoTabFocus.instance.resetForTesting();
        expect(MonacoTabFocus.instance.tabFocusMode, isFalse);
        expect(MonacoTabFocus.instance.lastAnnouncement, isNull);
        expect(seen, isEmpty);
      },
    );
  });

  group('controller notifications', () {
    test('toggling the global mode notifies only effective changes', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(tabFocusMode: false),
      );
      addTearDown(controller.dispose);
      int optionChanges = 0;
      bool? lastOptionsEvent;
      controller.addListener((MonacoEditorChange change) {
        if (change.options) {
          optionChanges++;
          lastOptionsEvent = change.options;
        }
      });

      expect(
        controller.executeCommand('editor.action.toggleTabFocusMode'),
        isTrue,
      );
      expect(controller.tabMovesFocus, isTrue);
      expect(optionChanges, 1);
      expect(lastOptionsEvent, isTrue);

      expect(
        controller.executeCommand('editor.action.toggleTabFocusMode'),
        isTrue,
      );
      expect(controller.tabMovesFocus, isFalse);
      expect(optionChanges, 2);
      expect(controller.value, 'abc');
    });

    test('global changes are silent while the explicit option keeps the '
        'effective mode on', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(tabFocusMode: true),
      );
      addTearDown(controller.dispose);
      int optionChanges = 0;
      controller.addListener((MonacoEditorChange change) {
        if (change.options) optionChanges++;
      });

      // Global goes false -> true -> false; effective stays true throughout.
      expect(
        controller.executeCommand('editor.action.toggleTabFocusMode'),
        isTrue,
      );
      expect(
        controller.executeCommand('editor.action.toggleTabFocusMode'),
        isTrue,
      );

      expect(controller.tabMovesFocus, isTrue);
      expect(optionChanges, 0);
    });

    test('a disposed controller stops listening to the global mode', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      int optionChanges = 0;
      controller.addListener((MonacoEditorChange change) {
        if (change.options) optionChanges++;
      });
      controller.dispose();

      MonacoTabFocus.instance.setTabFocusMode(true);
      expect(optionChanges, 0);
    });
  });

  group('applyContextKeys', () {
    test('writes controller-derived keys and leaves focus keys alone', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(columnSelection: true),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection(1, 1, 1, 2),
        Selection.collapsed(const Position(1, 3)),
      ]);

      final ContextKeyService context = ContextKeyService(<String, Object?>{
        'editorTextFocus': false,
        'textInputFocus': false,
        'editorFocus': false,
      });
      controller.applyContextKeys(context);

      expect(context.get('editorTextFocus'), isFalse);
      expect(context.get('textInputFocus'), isFalse);
      expect(context.get('editorFocus'), isFalse);
      expect(context.getBool('editorReadonly'), isFalse);
      expect(context.getBool('editorReadOnly'), isFalse);
      expect(context.getBool('writable'), isTrue);
      expect(context.getBool('editorHasSelection'), isTrue);
      expect(context.getBool('editorHasMultipleSelections'), isTrue);
      expect(context.getBool('columnSelection'), isTrue);
      expect(context.getBool('editorColumnSelection'), isTrue);
      expect(context.getBool('editorTabMovesFocus'), isFalse);
      expect(context.getBool('tabDoesNotMoveFocus'), isTrue);
      expect(context.getString('editorLangId'), 'plaintext');
      expect(context.get('selectionAnchorSet'), isFalse);
      expect(context.get('hasWordHighlights'), isFalse);
      expect(context.get('LinkedEditingInputVisible'), isFalse);
    });

    test('read-only and tab-focus keys update together', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(readOnly: true, tabFocusMode: true),
      );
      addTearDown(controller.dispose);
      final ContextKeyService context = ContextKeyService();
      controller.applyContextKeys(context);

      expect(context.getBool('editorReadonly'), isTrue);
      expect(context.getBool('editorReadOnly'), isTrue);
      expect(context.getBool('writable'), isFalse);
      expect(context.getBool('editorTabMovesFocus'), isTrue);
      expect(context.getBool('tabDoesNotMoveFocus'), isFalse);
      expect(context.getBool('editorHasSelection'), isFalse);
      expect(context.getBool('editorHasMultipleSelections'), isFalse);
    });
  });
}
