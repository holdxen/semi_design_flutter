// Upstream-derived behavior tests for the read-only message controller and
// the inline message contribution.
//
// Sources:
//  * src/vs/editor/contrib/readOnlyMessage/browser/contribution.ts
//      - onDidAttemptReadOnlyEdit -> MessageController.showMessage(
//          readOnlyMessage || "Cannot edit in read-only editor", getPosition())
//  * src/vs/editor/contrib/message/browser/messageController.ts
//      - messageVisible context key, Escape -> leaveEditorMessage,
//        close on cursor position / model change, alert() announcement
//  * src/vs/editor/common/viewModel/viewModelImpl.ts
//      - `_executeCursorEdit` fires ReadOnlyEditAttempt only on read-only models
//  * src/vs/editor/contrib/message/browser/messageController.ts keybinding
//      - `leaveEditorMessage` at weight EditorContrib + 30

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/read_only_message.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

MonacoEditorController _readOnly({
  String text = 'abc',
  String? readOnlyMessage,
  List<Selection>? selections,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(
      readOnly: true,
      readOnlyMessage: readOnlyMessage,
    ),
  );
  controller.setSelections(selections ?? <Selection>[caret(1, 1)]);
  return controller;
}

ContextKeyService _context({bool messageVisible = false}) =>
    ContextKeyService(<String, Object?>{
      'editorTextFocus': true,
      'textInputFocus': true,
      'editorFocus': true,
      'editorReadonly': true,
      'editorReadOnly': true,
      'writable': false,
      'messageVisible': messageVisible,
    });

void main() {
  group('readOnlyMessage controller', () {
    test('shows the default message on a blocked command at the cursor', () {
      final MonacoEditorController controller = _readOnly(
        selections: <Selection>[caret(1, 2)],
      );
      addTearDown(controller.dispose);
      final List<void Function()> events = <void Function()>[];
      controller.addAttemptReadOnlyEditListener(() => events.add(() {}));
      int messageChanges = 0;
      controller.messageController.addListener(() => messageChanges++);

      expect(controller.executeCommand('editor.action.commentLine'), isFalse);
      expect(controller.value, 'abc');
      expect(controller.messageController.isVisible, isTrue);
      expect(
        controller.messageController.message,
        kReadOnlyEditorDefaultMessage,
      );
      expect(controller.messageController.position, const Position(1, 2));
      expect(events, hasLength(1));
      expect(messageChanges, 1);
    });

    test('uses editor.readOnlyMessage when configured', () {
      final MonacoEditorController controller = _readOnly(
        readOnlyMessage: '此文档为只读',
        selections: <Selection>[caret(1, 3)],
      );
      addTearDown(controller.dispose);

      expect(
        controller.executeCommand('editor.action.deleteLines'),
        isFalse,
      );
      expect(controller.messageController.isVisible, isTrue);
      expect(controller.messageController.message, '此文档为只读');
      expect(controller.messageController.position, const Position(1, 3));
    });

    test('an empty readOnlyMessage falls back to the default message', () {
      final MonacoEditorController controller = _readOnly(
        readOnlyMessage: '',
      );
      addTearDown(controller.dispose);

      controller.reportReadOnlyEditAttempt();
      expect(
        controller.messageController.message,
        kReadOnlyEditorDefaultMessage,
      );
    });

    test('applyTextInput on a read-only model shows the message', () {
      final MonacoEditorController controller = _readOnly(
        selections: <Selection>[caret(1, 1)],
      );
      addTearDown(controller.dispose);
      final List<void Function()> events = <void Function()>[];
      controller.addAttemptReadOnlyEditListener(() => events.add(() {}));

      expect(
        controller.applyTextInput(
          'abcx',
          selectionAnchorOffset: 4,
          selectionExtentOffset: 4,
        ),
        isFalse,
      );
      expect(controller.value, 'abc');
      expect(controller.messageController.isVisible, isTrue);
      expect(controller.messageController.position, const Position(1, 1));
      expect(events, hasLength(1));
    });

    test('selection-only text input on read-only does not attempt an edit', () {
      final MonacoEditorController controller = _readOnly(
        selections: <Selection>[caret(1, 1)],
      );
      addTearDown(controller.dispose);

      expect(
        controller.applyTextInput(
          'abc',
          selectionAnchorOffset: 1,
          selectionExtentOffset: 3,
        ),
        isFalse,
      );
      expect(controller.messageController.isVisible, isFalse);
    });

    test('reportReadOnlyEditAttempt is a no-op on a writable model', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final List<void Function()> events = <void Function()>[];
      controller.addAttemptReadOnlyEditListener(() => events.add(() {}));

      controller.reportReadOnlyEditAttempt();
      expect(controller.messageController.isVisible, isFalse);
      expect(events, isEmpty);

      // Editing commands still run and never raise the read-only event.
      expect(controller.executeCommand('editor.action.commentLine'), isTrue);
      expect(controller.value, '// abc');
      expect(controller.messageController.isVisible, isFalse);
      expect(events, isEmpty);
    });

    test('removeAttemptReadOnlyEditListener stops notifications', () {
      final MonacoEditorController controller = _readOnly();
      addTearDown(controller.dispose);
      int calls = 0;
      void listener() => calls++;
      controller.addAttemptReadOnlyEditListener(listener);
      controller.reportReadOnlyEditAttempt();
      expect(calls, 1);
      controller.removeAttemptReadOnlyEditListener(listener);
      controller.reportReadOnlyEditAttempt();
      expect(calls, 1);
    });

    test('publishes the messageVisible context key while showing', () {
      final MonacoEditorController controller = _readOnly();
      addTearDown(controller.dispose);
      final ContextKeyService context = _context();
      controller.applyContextKeys(context);
      expect(context.get('messageVisible'), isFalse);

      controller.reportReadOnlyEditAttempt();
      controller.applyContextKeys(context);
      expect(context.get('messageVisible'), isTrue);

      expect(controller.executeCommand('leaveEditorMessage'), isTrue);
      controller.applyContextKeys(context);
      expect(context.get('messageVisible'), isFalse);
    });

    test('cursor movement closes the message (MessageController)', () {
      final MonacoEditorController controller = _readOnly(
        selections: <Selection>[caret(1, 1)],
      );
      addTearDown(controller.dispose);
      controller.reportReadOnlyEditAttempt();
      expect(controller.messageController.isVisible, isTrue);

      expect(controller.executeCommand('cursorRight'), isTrue);
      expect(controller.messageController.isVisible, isFalse);
      expect(controller.messageController.message, isNull);
      expect(controller.messageController.position, isNull);
    });

    test('a selection change closes the message', () {
      final MonacoEditorController controller = _readOnly();
      addTearDown(controller.dispose);
      controller.reportReadOnlyEditAttempt();
      expect(controller.messageController.isVisible, isTrue);

      controller.setSelections(<Selection>[Selection(1, 1, 1, 3)]);
      expect(controller.messageController.isVisible, isFalse);
    });

    test('turning readOnly off closes the message', () {
      final MonacoEditorController controller = _readOnly();
      addTearDown(controller.dispose);
      controller.reportReadOnlyEditAttempt();
      expect(controller.messageController.isVisible, isTrue);

      controller.options = controller.options.copyWith(readOnly: false);
      expect(controller.messageController.isVisible, isFalse);
    });

    test('leaveEditorMessage is allowed read-only and is idempotent', () {
      final MonacoEditorController controller = _readOnly();
      addTearDown(controller.dispose);
      expect(controller.executeCommand('leaveEditorMessage'), isTrue);
      controller.reportReadOnlyEditAttempt();
      expect(controller.messageController.isVisible, isTrue);
      int changes = 0;
      controller.messageController.addListener(() => changes++);
      expect(controller.executeCommand('leaveEditorMessage'), isTrue);
      expect(controller.messageController.isVisible, isFalse);
      expect(changes, 1);
      expect(controller.executeCommand('leaveEditorMessage'), isTrue);
      expect(changes, 1);
    });

    test('repeated attempts re-show and re-notify the message', () {
      final MonacoEditorController controller = _readOnly();
      addTearDown(controller.dispose);
      int changes = 0;
      controller.messageController.addListener(() => changes++);
      controller.reportReadOnlyEditAttempt();
      controller.reportReadOnlyEditAttempt();
      expect(controller.messageController.isVisible, isTrue);
      expect(changes, 2);
    });
  });

  group('leaveEditorMessage keybinding / catalog', () {
    ContextKeyService context({bool messageVisible = false}) =>
        ContextKeyService(<String, Object?>{
          'editorTextFocus': true,
          'textInputFocus': true,
          'editorFocus': true,
          'editorReadonly': true,
          'editorReadOnly': true,
          'writable': false,
          'messageVisible': messageVisible,
        });

    test('Escape closes the message when messageVisible', () {
      final KeybindingResolver resolver = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.mac),
      );
      expect(
        resolver.resolve(
          const EditorKeyChord(EditorKey.escape),
          context(messageVisible: true),
        ),
        'leaveEditorMessage',
      );
    });

    test('Escape does not bind leaveEditorMessage without messageVisible', () {
      final KeybindingResolver resolver = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.mac),
      );
      expect(
        resolver.resolve(
          const EditorKeyChord(EditorKey.escape),
          context(messageVisible: false),
        ),
        isNot('leaveEditorMessage'),
      );
    });

    test('catalog publishes leaveEditorMessage metadata', () {
      final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
          .metadataFor('leaveEditorMessage');
      expect(metadata, isNotNull);
      expect(metadata!.when, 'messageVisible');
      expect(metadata.title, isNotEmpty);
      expect(metadata.category, isNotEmpty);
    });
  });
}
