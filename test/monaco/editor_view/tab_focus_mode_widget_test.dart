// Widget-level behaviour for `contrib/toggleTabFocusMode` (MON-F-58 UI).
//
// Upstream reference (VS Code @ bfbf12b35b9):
//   * `contrib/toggleTabFocusMode/browser/toggleTabFocusMode.ts` binds
//     `editor.action.toggleTabFocusMode` to `CtrlCmd+M` (macOS
//     `Control+Shift+M`) with no precondition and announces the new mode.
//   * `coreCommands.ts` binds `tab` (insert indentation) and `outdent` with
//     `editorTextFocus && !editorReadonly && !editorTabMovesFocus`; when
//     `editorTabMovesFocus` is true no editor command matches Tab and the host
//     moves focus.
//   * `editorContextKeys.ts` derives `editorTabMovesFocus` /
//     `tabDoesNotMoveFocus` from the editor's effective `tabFocusMode`
//     (`option || TabFocus.getTabFocusMode()`).
//
// The editable widget's key context now calls `controller.applyContextKeys`, so
// Ctrl+M flips Tab routing in a real widget; the tab bridge moves Flutter
// focus through the enclosing FocusTraversalGroup (or a host `onMoveFocus`).
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/options_registry.dart';
import 'package:semi_design_flutter/src/monaco/controller/tab_focus_mode.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/input/tab_key_bridge.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

typedef _Editor = ({
  MonacoEditorController controller,
  FocusNode editorFocus,
  FocusNode beforeFocus,
  FocusNode afterFocus,
});

Future<_Editor> _pumpEditor(
  WidgetTester tester, {
  String text = 'abc',
  bool readOnly = false,
  bool tabFocusMode = false,
  MonacoTabFocusMover? onMoveFocus,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(
      readOnly: readOnly,
      tabFocusMode: tabFocusMode,
    ),
  );
  final FocusNode editorFocus = FocusNode(debugLabel: 'editor');
  final FocusNode beforeFocus = FocusNode(debugLabel: 'before');
  final FocusNode afterFocus = FocusNode(debugLabel: 'after');
  addTearDown(() {
    controller.dispose();
    editorFocus.dispose();
    beforeFocus.dispose();
    afterFocus.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: <Widget>[
            Focus(
              focusNode: beforeFocus,
              child: const SizedBox(width: 40, height: 24),
            ),
            SizedBox(
              width: 640,
              height: 300,
              child: SemiCodeEditor(
                controller: controller,
                focusNode: editorFocus,
                onMoveFocus: onMoveFocus,
              ),
            ),
            Focus(
              focusNode: afterFocus,
              child: const SizedBox(width: 40, height: 24),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  editorFocus.requestFocus();
  await tester.pump();
  return (
    controller: controller,
    editorFocus: editorFocus,
    beforeFocus: beforeFocus,
    afterFocus: afterFocus,
  );
}

Future<void> _sendChord(
  WidgetTester tester, {
  LogicalKeyboardKey? modifier,
  LogicalKeyboardKey? secondModifier,
  required LogicalKeyboardKey key,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  if (secondModifier != null) await tester.sendKeyDownEvent(secondModifier);
  await tester.sendKeyEvent(key);
  if (secondModifier != null) await tester.sendKeyUpEvent(secondModifier);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

Future<void> _pressTab(WidgetTester tester, {bool shift = false}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

/// Captures `SemanticsService` announcements sent over the accessibility
/// channel (`AnnounceSemanticsEvent` → `{'type': 'announce', 'data': {...}}`).
List<String> _captureAnnouncements(WidgetTester tester) {
  final List<String> messages = <String>[];
  final TestDefaultBinaryMessenger messenger =
      tester.binding.defaultBinaryMessenger;
  messenger.setMockDecodedMessageHandler<Object?>(
    SystemChannels.accessibility,
    (Object? message) async {
      if (message is Map) {
        final Object? data = message['data'];
        if (data is Map && data['message'] is String) {
          messages.add(data['message']! as String);
        }
      }
      return null;
    },
  );
  addTearDown(() {
    messenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      null,
    );
  });
  return messages;
}

void main() {
  setUp(() {
    MonacoTabFocus.instance.resetForTesting();
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    MonacoTabFocus.instance.resetForTesting();
  });

  test('options_registry reports tabFocusMode as wired', () {
    final MonacoOptionSpec spec = monacoOptionSpecByKey['tabFocusMode']!;
    expect(spec.status, MonacoOptionStatus.implemented);
    expect(spec.note, contains('applyContextKeys'));
    expect(spec.note, contains('FocusTraversalGroup'));
  });

  group('default mode (editor traps Tab)', () {
    testWidgets(
      'Tab inserts indentation and Shift+Tab outdents in the editor',
      (WidgetTester tester) async {
        final _Editor editor = await _pumpEditor(tester, text: 'abc');
        editor.controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await tester.pump();

        await _pressTab(tester);
        expect(editor.controller.value, 'a   bc');
        expect(editor.editorFocus.hasFocus, isTrue);
        expect(editor.afterFocus.hasFocus, isFalse);

        // Shift+Tab outdents a line with leading indentation.
        editor.controller.value = '    abc';
        editor.controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 5)),
        ]);
        await tester.pump();
        await _pressTab(tester, shift: true);
        expect(editor.controller.value, 'abc');
        expect(editor.editorFocus.hasFocus, isTrue);
      },
    );

    testWidgets('Ctrl+M on Linux toggles and announces the new mode', (
      WidgetTester tester,
    ) async {
      final List<String> announcements = _captureAnnouncements(tester);
      final _Editor editor = await _pumpEditor(tester);
      expect(editor.controller.tabMovesFocus, isFalse);

      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.controlLeft,
        key: LogicalKeyboardKey.keyM,
      );
      expect(editor.controller.tabMovesFocus, isTrue);
      expect(MonacoTabFocus.instance.tabFocusMode, isTrue);
      await tester.pump();
      expect(announcements, <String>[MonacoTabFocus.onAnnouncement]);

      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.controlLeft,
        key: LogicalKeyboardKey.keyM,
      );
      expect(editor.controller.tabMovesFocus, isFalse);
      await tester.pump();
      expect(announcements, <String>[
        MonacoTabFocus.onAnnouncement,
        MonacoTabFocus.offAnnouncement,
      ]);
      // Toggling does not edit the document.
      expect(editor.controller.value, 'abc');
    });

    testWidgets('macOS uses Control+Shift+M, not Control+M', (
      WidgetTester tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final _Editor editor = await _pumpEditor(tester);

      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.controlLeft,
        key: LogicalKeyboardKey.keyM,
      );
      expect(editor.controller.tabMovesFocus, isFalse);

      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.controlLeft,
        secondModifier: LogicalKeyboardKey.shiftLeft,
        key: LogicalKeyboardKey.keyM,
      );
      expect(editor.controller.tabMovesFocus, isTrue);
      expect(MonacoTabFocus.instance.tabFocusMode, isTrue);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('tab focus mode on (Tab moves focus)', () {
    testWidgets(
      'after Ctrl+M Tab moves to the next focusable widget and Shift+Tab to '
      'the previous one, without editing',
      (WidgetTester tester) async {
        final _Editor editor = await _pumpEditor(tester);
        await _sendChord(
          tester,
          modifier: LogicalKeyboardKey.controlLeft,
          key: LogicalKeyboardKey.keyM,
        );
        expect(editor.controller.tabMovesFocus, isTrue);

        await _pressTab(tester);
        expect(editor.afterFocus.hasFocus, isTrue);
        expect(editor.editorFocus.hasFocus, isFalse);
        expect(editor.controller.value, 'abc');

        // Focus the editor again and walk backwards.
        editor.editorFocus.requestFocus();
        await tester.pump();
        await _pressTab(tester, shift: true);
        expect(editor.beforeFocus.hasFocus, isTrue);
        expect(editor.editorFocus.hasFocus, isFalse);
        expect(editor.controller.value, 'abc');

        // Turning the mode off restores editor Tab handling.
        editor.editorFocus.requestFocus();
        await tester.pump();
        await _sendChord(
          tester,
          modifier: LogicalKeyboardKey.controlLeft,
          key: LogicalKeyboardKey.keyM,
        );
        expect(editor.controller.tabMovesFocus, isFalse);
        editor.controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await tester.pump();
        await _pressTab(tester);
        expect(editor.controller.value, 'a   bc');
        expect(editor.editorFocus.hasFocus, isTrue);
      },
    );

    testWidgets('tabFocusMode option at construction behaves the same', (
      WidgetTester tester,
    ) async {
      final _Editor editor = await _pumpEditor(tester, tabFocusMode: true);
      expect(editor.controller.tabMovesFocus, isTrue);

      await _pressTab(tester);
      expect(editor.afterFocus.hasFocus, isTrue);
      expect(editor.controller.value, 'abc');
    });

    testWidgets('onMoveFocus receives the direction and keeps focus in place', (
      WidgetTester tester,
    ) async {
      final List<bool> moves = <bool>[];
      final _Editor editor = await _pumpEditor(
        tester,
        tabFocusMode: true,
        onMoveFocus: ({required bool forward}) {
          moves.add(forward);
          return true;
        },
      );

      await _pressTab(tester);
      expect(editor.controller.value, 'abc');
      expect(editor.editorFocus.hasFocus, isTrue);
      await _pressTab(tester, shift: true);
      expect(editor.controller.value, 'abc');
      expect(moves, <bool>[true, false]);
    });

    testWidgets('a read-only model never traps Tab even in default mode', (
      WidgetTester tester,
    ) async {
      final _Editor editor = await _pumpEditor(tester, readOnly: true);
      expect(editor.controller.tabMovesFocus, isFalse);

      await _pressTab(tester);
      expect(editor.afterFocus.hasFocus, isTrue);
      expect(editor.controller.value, 'abc');
    });
  });

  group('MonacoEditorView standalone', () {
    const EditorLineMetrics metrics = EditorLineMetrics(
      fontSize: 14,
      lineHeight: 20,
      charWidth: 8,
      letterSpacing: 0,
    );

    Future<
      ({
        MonacoEditorController controller,
        FocusNode viewFocus,
        FocusNode beforeFocus,
        FocusNode afterFocus,
      })
    >
    pumpView(WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      final FocusNode viewFocus = FocusNode(debugLabel: 'view');
      final FocusNode beforeFocus = FocusNode(debugLabel: 'before');
      final FocusNode afterFocus = FocusNode(debugLabel: 'after');
      addTearDown(() {
        controller.dispose();
        viewFocus.dispose();
        beforeFocus.dispose();
        afterFocus.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: Column(
              children: <Widget>[
                Focus(
                  focusNode: beforeFocus,
                  child: const SizedBox(width: 40, height: 24),
                ),
                SizedBox(
                  width: 400,
                  height: 200,
                  child: MonacoEditorView(
                    document: controller.model,
                    controller: controller,
                    metrics: metrics,
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontFamily: 'monospace',
                    ),
                    colors: EditorLayerPalettes.light,
                    focusNode: viewFocus,
                    selection: Range(1, 1, 1, 1),
                  ),
                ),
                Focus(
                  focusNode: afterFocus,
                  child: const SizedBox(width: 40, height: 24),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      viewFocus.requestFocus();
      await tester.pump();
      return (
        controller: controller,
        viewFocus: viewFocus,
        beforeFocus: beforeFocus,
        afterFocus: afterFocus,
      );
    }

    testWidgets(
      'key context comes from controller.applyContextKeys: Ctrl+M flips Tab '
      'from editor indent to focus traversal',
      (WidgetTester tester) async {
        final ({
          MonacoEditorController controller,
          FocusNode viewFocus,
          FocusNode beforeFocus,
          FocusNode afterFocus,
        })
        view = await pumpView(tester);

        await _pressTab(tester);
        expect(view.controller.value, '    abc');
        expect(view.viewFocus.hasFocus, isTrue);

        await _sendChord(
          tester,
          modifier: LogicalKeyboardKey.controlLeft,
          key: LogicalKeyboardKey.keyM,
        );
        expect(view.controller.tabMovesFocus, isTrue);

        await _pressTab(tester);
        expect(view.afterFocus.hasFocus, isTrue);
        expect(view.viewFocus.hasFocus, isFalse);
        expect(view.controller.value, '    abc');

        view.viewFocus.requestFocus();
        await tester.pump();
        await _pressTab(tester, shift: true);
        expect(view.beforeFocus.hasFocus, isTrue);
        expect(view.controller.value, '    abc');
      },
    );
  });
}
