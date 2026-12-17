// Upstream-derived widget tests for `contrib/readOnlyMessage` + the inline
// `MessageController` overlay.
//
// Reference: `src/vs/editor/contrib/readOnlyMessage/browser/contribution.ts`
// (`ReadOnlyMessageController` listens to `onDidAttemptReadOnlyEdit`, shows
// `editor.readOnlyMessage` or `nls.localize('editor.readonly', ...)`, and
// passes the primary cursor position to `MessageController.showMessage`),
// `contrib/message/browser/messageController.ts` + `messageController.css`
// (`MessageWidget` ABOVE/BELOW content widget, `-6px` left margin, hover-widget
// colours, close on blur/cursor/model change, Escape `leaveEditorMessage`,
// `aria.alert`). The controller/commands half is covered by
// `test/monaco/controller/read_only_message_test.dart`; this file covers the
// view: triggers, overlay rendering/position, clearing, focus and Semantics.
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/controller/read_only_message.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_lines_viewport.dart';

Widget _host(Widget child, {double width = 520, double height = 240}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

Finder get _message =>
    find.byKey(const ValueKey<String>('monaco-message-overlay'));

Finder get _liveRegion =>
    find.byKey(const ValueKey<String>('monaco-message-live-region'));

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  String? character,
}) async {
  await tester.sendKeyEvent(key, character: character);
  await tester.pump();
}

Future<({MonacoEditorController controller, FocusNode focus})> _pumpEditor(
  WidgetTester tester, {
  String text = 'abc',
  bool readOnly = true,
  String? readOnlyMessage,
  double lineHeight = 20,
  double height = 240,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(
      readOnly: readOnly,
      readOnlyMessage: readOnlyMessage,
      fontSize: 14,
      lineHeight: lineHeight,
    ),
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(controller: controller, focusNode: focus),
      height: height,
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus);
}

void main() {
  testWidgets('typing a printable character on a read-only editor shows the '
      'default message and leaves the document unchanged', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester);
    int attempts = 0;
    editor.controller.addAttemptReadOnlyEditListener(() => attempts++);

    await _press(tester, LogicalKeyboardKey.keyA, character: 'a');

    expect(_message, findsOneWidget);
    expect(find.text(kReadOnlyEditorDefaultMessage), findsOneWidget);
    expect(attempts, 1);
    expect(editor.controller.messageController.isVisible, isTrue);
    expect(editor.controller.messageController.position, const Position(1, 1));
    expect(editor.controller.value, 'abc');
  });

  testWidgets('editor.readOnlyMessage overrides the default; an empty string '
      'falls back to the default', (WidgetTester tester) async {
    await _pumpEditor(tester, readOnlyMessage: 'Read only editor');
    await _press(tester, LogicalKeyboardKey.keyA, character: 'a');
    expect(find.text('Read only editor'), findsOneWidget);
    expect(find.text(kReadOnlyEditorDefaultMessage), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    final ({MonacoEditorController controller, FocusNode focus}) empty =
        await _pumpEditor(tester, readOnlyMessage: '');
    await _press(tester, LogicalKeyboardKey.keyB, character: 'b');
    expect(find.text(kReadOnlyEditorDefaultMessage), findsOneWidget);
    expect(empty.controller.options.readOnlyMessage, '');
  });

  testWidgets('the message is announced through a live-region Semantics node', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await _pumpEditor(tester, readOnlyMessage: 'Read only editor');

    await _press(tester, LogicalKeyboardKey.keyA, character: 'a');

    expect(find.bySemanticsLabel('Read only editor'), findsOneWidget);
    final SemanticsData data = tester
        .getSemantics(_liveRegion)
        .getSemanticsData();
    expect(data.flagsCollection.isLiveRegion, isTrue);
    expect(data.label, 'Read only editor');
    // Root semantics still carries the configured hint as before.
    expect(
      tester.getSemantics(find.bySemanticsLabel('1 lines of plaintext')).hint,
      'Read only editor',
    );
    handle.dispose();
  });

  testWidgets('Escape closes the message through leaveEditorMessage', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester);
    await _press(tester, LogicalKeyboardKey.keyA, character: 'a');
    expect(_message, findsOneWidget);

    await _press(tester, LogicalKeyboardKey.escape);
    expect(_message, findsNothing);
    expect(editor.controller.messageController.isVisible, isFalse);
    // Escape did not leave the editor or edit the document.
    expect(editor.focus.hasFocus, isTrue);
    expect(editor.controller.value, 'abc');
  });

  testWidgets('losing focus closes the message', (WidgetTester tester) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester);
    await _press(tester, LogicalKeyboardKey.keyA, character: 'a');
    expect(_message, findsOneWidget);

    editor.focus.unfocus();
    await tester.pump();
    expect(_message, findsNothing);
    expect(editor.controller.messageController.isVisible, isFalse);
  });

  testWidgets('moving the mouse outside the anchor band closes the message', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'a\nb\nc\nd\ne\nf\ng\nh\ni\nj\nk');
    editor.controller.messageController.showMessage(
      'Read only',
      const Position(1, 1),
    );
    await tester.pump();
    expect(find.text('Read only'), findsOneWidget);
    // The overlay is informational: it must not swallow editor pointer events.
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey<String>('monaco-message-overlay')),
        matching: find.byType(IgnorePointer),
      ),
      findsOneWidget,
    );

    final Rect viewport = tester.getRect(
      find.byType(EditorLinesViewport).first,
    );
    double yForLine(int line) => viewport.top + (line - 1) * 20 + 10;

    final TestGesture gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: Offset(viewport.left + 20, yForLine(5)));
    // First move fixes the band: anchor line 1 - 3 .. first move line 6 + 3.
    await gesture.moveTo(Offset(viewport.left + 20, yForLine(6)));
    await tester.pump();
    expect(find.text('Read only'), findsOneWidget);
    // Still inside the band (line 9 <= 6 + 3).
    await gesture.moveTo(Offset(viewport.left + 20, yForLine(9)));
    await tester.pump();
    expect(find.text('Read only'), findsOneWidget);
    // Outside the band -> upstream closes the message on mouse move.
    await gesture.moveTo(Offset(viewport.left + 20, yForLine(10)));
    await tester.pump();
    expect(find.text('Read only'), findsNothing);
    expect(editor.controller.messageController.isVisible, isFalse);
  });

  testWidgets('moving the cursor closes the message while navigation still '
      'works on a read-only editor', (WidgetTester tester) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester);
    await _press(tester, LogicalKeyboardKey.keyA, character: 'a');
    expect(_message, findsOneWidget);

    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_message, findsNothing);
    expect(
      editor.controller.primarySelection.getPosition(),
      const Position(1, 2),
    );
  });

  testWidgets('a content change closes the message', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester);
    await _press(tester, LogicalKeyboardKey.keyA, character: 'a');
    expect(_message, findsOneWidget);

    // Host/app programmatic update: upstream closes the message on model change.
    editor.controller.value = 'abcd';
    await tester.pump();
    expect(_message, findsNothing);
    expect(editor.controller.messageController.isVisible, isFalse);
  });

  testWidgets('cut and paste shortcuts report a read-only attempt and do not '
      'edit', (WidgetTester tester) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(_message, findsOneWidget);
    expect(find.text(kReadOnlyEditorDefaultMessage), findsOneWidget);
    expect(editor.controller.value, 'abc');

    await _press(tester, LogicalKeyboardKey.escape);
    expect(_message, findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(_message, findsOneWidget);
    expect(editor.controller.value, 'abc');
  });

  testWidgets('backspace, delete and enter are read-only edit attempts', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester);

    for (final (LogicalKeyboardKey key, String? character)
        in <(LogicalKeyboardKey, String?)>[
          (LogicalKeyboardKey.backspace, '\b'),
          (LogicalKeyboardKey.delete, null),
          (LogicalKeyboardKey.enter, '\n'),
        ]) {
      await _press(tester, key, character: character);
      expect(
        _message,
        findsOneWidget,
        reason: 'key $key must show the message',
      );
      expect(editor.controller.value, 'abc');
      await _press(tester, LogicalKeyboardKey.escape);
      expect(_message, findsNothing);
    }
  });

  testWidgets('navigation and select-all keys do not show the message', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester);

    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(_message, findsNothing);
    expect(editor.controller.messageController.isVisible, isFalse);
    // Ctrl+A still selected the read-only document.
    expect(
      editor.controller.primarySelection.getPosition(),
      const Position(1, 4),
    );
  });

  testWidgets('a writable editor does not show the read-only message', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, readOnly: false);
    await _press(tester, LogicalKeyboardKey.keyA, character: 'a');
    expect(_message, findsNothing);
    expect(editor.controller.messageController.isVisible, isFalse);
  });

  testWidgets('a blocked command shows the message (command trigger)', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester);
    expect(editor.controller.executeCommand('deleteLeft'), isFalse);
    await tester.pump();
    expect(_message, findsOneWidget);
    expect(find.text(kReadOnlyEditorDefaultMessage), findsOneWidget);
    expect(editor.controller.value, 'abc');
  });

  testWidgets('dropping text on a read-only editor reports an attempt instead '
      'of editing', (WidgetTester tester) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(readOnly: true, lineHeight: 20),
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Overlay(
            initialEntries: <OverlayEntry>[
              OverlayEntry(
                builder: (BuildContext context) => Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 520,
                    height: 240,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SizedBox(
                          width: 60,
                          height: 240,
                          child: Center(
                            child: Draggable<Object>(
                              data: 'dropped text',
                              feedback: const SizedBox(
                                width: 20,
                                height: 20,
                                child: ColoredBox(color: Color(0x55000000)),
                              ),
                              child: Container(
                                key: const ValueKey<String>('drag-source'),
                                width: 40,
                                height: 20,
                                color: const Color(0xFFCCCCCC),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: SemiCodeEditor(
                            controller: controller,
                            focusNode: focus,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.drag(
      find.byKey(const ValueKey<String>('drag-source')),
      const Offset(140, 60),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(_message, findsOneWidget);
    expect(find.text(kReadOnlyEditorDefaultMessage), findsOneWidget);
    expect(controller.value, 'abc');
  });

  testWidgets('a message is anchored above the caret and falls back below near '
      'the top edge', (WidgetTester tester) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'a\nb\nc\nd');
    final Rect viewport = tester.getRect(
      find.byType(EditorLinesViewport).first,
    );

    // Line 3 has 40px above it: enough for the 8px gap + 6px arrow + 22px box.
    editor.controller.messageController.showMessage(
      'Above',
      const Position(3, 1),
    );
    await tester.pump();
    expect(find.text('Above'), findsOneWidget);
    final Rect above = tester.getRect(_message);
    expect(above.left, moreOrLessEquals(viewport.left, epsilon: 0.01));
    expect(
      above.top,
      moreOrLessEquals(viewport.top + 40 - 8 - 6 - 22, epsilon: 0.5),
    );

    // Line 1 has no room above, so the widget is placed BELOW the line.
    editor.controller.messageController.showMessage(
      'Below',
      const Position(1, 1),
    );
    await tester.pump();
    expect(find.text('Above'), findsNothing);
    final Rect below = tester.getRect(_message);
    // Below: 8px gap + 6px arrow above the message box.
    expect(
      below.top,
      moreOrLessEquals(viewport.top + 20 + 8 + 6, epsilon: 0.5),
    );
  });

  testWidgets('a new attempt replaces the current message', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester);

    editor.controller.messageController.showMessage(
      'First',
      const Position(1, 1),
    );
    await tester.pump();
    expect(find.text('First'), findsOneWidget);

    editor.controller.messageController.showMessage(
      'Second',
      const Position(1, 1),
    );
    await tester.pump();
    expect(find.text('First'), findsNothing);
    expect(find.text('Second'), findsOneWidget);
    expect(_message, findsOneWidget);
  });
}
