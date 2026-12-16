// Widget-level behaviour for `contrib/unusualLineTerminators` (MON-F-61 UI).
//
// Upstream reference (VS Code @ bfbf12b35b9):
//   * `contrib/unusualLineTerminators/browser/unusualLineTerminators.ts` —
//     when `unusualLineTerminators` is `prompt` the detector calls
//     `IDialogService.confirm` with title "Unusual Line Terminators", message
//     "Detected unusual line terminators", the document basename in the detail,
//     primary "Remove Unusual Line Terminators" and cancel "Ignore"; "Ignore"
//     is remembered per model; `auto` removes immediately; `off` and read-only
//     editors never prompt; undo does not re-trigger detection.
//   * `TextModel.removeUnusualLineTerminators(selections)` — removes every
//     U+2028/U+2029 (no EOL substitution at HEAD) and maps the selections
//     through the deletions.
//
// The controller core is tested in `test/monaco/controller/
// unusual_line_terminators_test.dart`; this file covers the real widget UI:
// the built-in dialog, keyboard operation, host confirmation service/callback,
// prompt callback takeover, focus, undo and ARIA announcement.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/options_registry.dart';
import 'package:semi_design_flutter/src/monaco/controller/unusual_line_terminators.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _dialogKey = ValueKey<String>(
  'unusual-line-terminators-dialog',
);
const ValueKey<String> _removeKey = ValueKey<String>(
  'unusual-line-terminators-remove',
);
const ValueKey<String> _ignoreKey = ValueKey<String>(
  'unusual-line-terminators-ignore',
);

Selection _caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

class _FakeConfirmationService
    implements UnusualLineTerminatorsConfirmationService {
  _FakeConfirmationService(this.result);

  final bool result;
  final List<UnusualLineTerminatorsPrompt> prompts =
      <UnusualLineTerminatorsPrompt>[];

  @override
  Future<bool> confirm(UnusualLineTerminatorsPrompt prompt) {
    prompts.add(prompt);
    return Future<bool>.value(result);
  }
}

Future<({MonacoEditorController controller, FocusNode focus})> _pumpEditor(
  WidgetTester tester, {
  String text = 'a\u2028b',
  MonacoUnusualLineTerminators mode = MonacoUnusualLineTerminators.prompt,
  bool readOnly = false,
  String? documentName = 'demo.txt',
  UnusualLineTerminatorsConfirmationService? confirmationService,
  UnusualLineTerminatorsConfirmCallback? onConfirm,
  void Function(UnusualLineTerminatorsPrompt prompt)? onPrompt,
  MonacoEditorController? controller,
}) async {
  final MonacoEditorController c =
      controller ??
      MonacoEditorController(
        text: text,
        options: MonacoEditorOptions(
          readOnly: readOnly,
          unusualLineTerminators: mode,
        ),
        documentName: documentName,
      );
  final FocusNode focus = FocusNode(debugLabel: 'unusual-editor');
  addTearDown(() {
    if (controller == null) c.dispose();
    focus.dispose();
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 300,
          child: SemiCodeEditor(
            controller: c,
            focusNode: focus,
            unusualLineTerminatorsConfirmationService: confirmationService,
            onUnusualLineTerminatorsConfirm: onConfirm,
            onUnusualLineTerminatorsPrompt: onPrompt,
          ),
        ),
      ),
    ),
  );
  // Let the controller's scheduled detector microtask run, then render the
  // prompt and its post-frame focus/ARIA work.
  await tester.pump();
  await tester.pump();
  await tester.pump();
  return (controller: c, focus: focus);
}

Future<void> _sendChord(
  WidgetTester tester, {
  LogicalKeyboardKey? modifier,
  required LogicalKeyboardKey key,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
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
  setUp(resetUnusualLineTerminatorsIgnoreStateForTesting);
  tearDown(resetUnusualLineTerminatorsIgnoreStateForTesting);

  test('options_registry reports unusualLineTerminators as wired', () {
    final MonacoOptionSpec spec =
        monacoOptionSpecByKey['unusualLineTerminators']!;
    expect(spec.status, MonacoOptionStatus.implemented);
    expect(spec.note, contains('SemiCodeEditor'));
    expect(spec.note, contains('SemanticsService'));
  });

  group('prompt mode with the built-in dialog', () {
    testWidgets(
      'shows the upstream title/message/detail/buttons and announces it',
      (WidgetTester tester) async {
        final List<String> announcements = _captureAnnouncements(tester);
        final ({MonacoEditorController controller, FocusNode focus}) editor =
            await _pumpEditor(tester, text: 'a\u2028b\u2029c');

        expect(find.byKey(_dialogKey), findsOneWidget);
        expect(find.text('Unusual Line Terminators'), findsOneWidget);
        expect(find.text('Detected unusual line terminators'), findsOneWidget);
        expect(
          find.textContaining(
            "The file 'demo.txt' contains one or more unusual line terminator",
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('`editor.unusualLineTerminators`'),
          findsOneWidget,
        );
        expect(find.text('Remove Unusual Line Terminators'), findsOneWidget);
        expect(find.text('Ignore'), findsOneWidget);
        // The prompt is pending until the user decides.
        expect(editor.controller.unusualLineTerminatorsPrompt, isNotNull);
        expect(editor.controller.value, 'a\u2028b\u2029c');
        // ARIA: title/message announced through SemanticsService.
        await tester.pump();
        expect(
          announcements,
          contains(
            'Unusual Line Terminators. Detected unusual line terminators',
          ),
        );
      },
    );

    testWidgets(
      'Remove deletes every terminator, maps the selection, closes the dialog '
      'and restores focus; undo restores text and selection without re-prompting',
      (WidgetTester tester) async {
        final ({MonacoEditorController controller, FocusNode focus}) editor =
            await _pumpEditor(tester, text: 'a\u2028bcd');
        final MonacoEditorController controller = editor.controller;

        // Backwards selection "bcd": anchor at col 6, extent at col 3.
        controller.setSelections(<Selection>[Selection(1, 6, 1, 3)]);
        await tester.pump();

        await tester.tap(find.byKey(_removeKey));
        await tester.pump();
        await tester.pump();
        await tester.pump();

        expect(controller.value, 'abcd');
        expect(controller.primarySelection, Selection(1, 5, 1, 2));
        expect(find.byKey(_dialogKey), findsNothing);
        expect(controller.unusualLineTerminatorsPrompt, isNull);
        expect(editor.focus.hasFocus, isTrue);

        // Undo through the real keyboard path (Ctrl+Z).
        await _sendChord(
          tester,
          modifier: LogicalKeyboardKey.controlLeft,
          key: LogicalKeyboardKey.keyZ,
        );
        await tester.pump();
        expect(controller.value, 'a\u2028bcd');
        expect(controller.primarySelection, Selection(1, 6, 1, 3));
        // Undo must not immediately re-run the detector.
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        expect(find.byKey(_dialogKey), findsNothing);
        expect(controller.unusualLineTerminatorsPrompt, isNull);
      },
    );

    testWidgets(
      'Ignore keeps the text and selection, closes the dialog, restores focus, '
      'and remembers the model',
      (WidgetTester tester) async {
        final ({MonacoEditorController controller, FocusNode focus}) editor =
            await _pumpEditor(tester, text: 'a\u2028b');
        final MonacoEditorController controller = editor.controller;
        controller.setSelections(<Selection>[_caret(1, 3)]);
        await tester.pump();

        await tester.tap(find.byKey(_ignoreKey));
        await tester.pump();
        await tester.pump();

        expect(controller.value, 'a\u2028b');
        expect(controller.primarySelection, _caret(1, 3));
        expect(find.byKey(_dialogKey), findsNothing);
        expect(controller.unusualLineTerminatorsPrompt, isNull);
        expect(editor.focus.hasFocus, isTrue);

        // The ignored model is remembered: later edits do not re-prompt.
        controller.value = 'a\u2028bc';
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();
        expect(find.byKey(_dialogKey), findsNothing);
        expect(controller.unusualLineTerminatorsPrompt, isNull);
      },
    );

    testWidgets('Enter confirms and Escape ignores while the dialog is open', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus}) enterEditor =
          await _pumpEditor(tester, text: 'a\u2028b');
      expect(find.byKey(_dialogKey), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(enterEditor.controller.value, 'ab');
      expect(find.byKey(_dialogKey), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      final ({MonacoEditorController controller, FocusNode focus})
      escapeEditor = await _pumpEditor(tester, text: 'a\u2028b');
      expect(find.byKey(_dialogKey), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      expect(escapeEditor.controller.value, 'a\u2028b');
      expect(find.byKey(_dialogKey), findsNothing);
      expect(escapeEditor.controller.unusualLineTerminatorsPrompt, isNull);
    });

    testWidgets('switching the option to auto resolves the pending prompt', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(tester, text: 'a\u2028b');
      expect(find.byKey(_dialogKey), findsOneWidget);

      editor.controller.options = editor.controller.options.copyWith(
        unusualLineTerminators: MonacoUnusualLineTerminators.auto,
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(find.byKey(_dialogKey), findsNothing);
      expect(editor.controller.value, 'ab');
      expect(editor.controller.unusualLineTerminatorsPrompt, isNull);
    });

    testWidgets('auto removes silently, off and read-only never prompt', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, FocusNode focus}) autoEditor =
          await _pumpEditor(
            tester,
            text: 'a\u2028b',
            mode: MonacoUnusualLineTerminators.auto,
          );
      await tester.pump();
      expect(find.byKey(_dialogKey), findsNothing);
      expect(autoEditor.controller.value, 'ab');
      expect(autoEditor.controller.unusualLineTerminatorsPrompt, isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      final ({MonacoEditorController controller, FocusNode focus}) offEditor =
          await _pumpEditor(
            tester,
            text: 'a\u2028b',
            mode: MonacoUnusualLineTerminators.off,
          );
      expect(find.byKey(_dialogKey), findsNothing);
      expect(offEditor.controller.value, 'a\u2028b');
      expect(offEditor.controller.unusualLineTerminatorsPrompt, isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      final ({MonacoEditorController controller, FocusNode focus})
      readOnlyEditor = await _pumpEditor(
        tester,
        text: 'a\u2028b',
        readOnly: true,
      );
      expect(find.byKey(_dialogKey), findsNothing);
      expect(readOnlyEditor.controller.value, 'a\u2028b');
      expect(readOnlyEditor.controller.unusualLineTerminatorsPrompt, isNull);
    });
  });

  group('host-provided prompt handling', () {
    testWidgets('a confirmation service replaces the built-in dialog', (
      WidgetTester tester,
    ) async {
      for (final bool confirmed in <bool>[true, false]) {
        final _FakeConfirmationService service = _FakeConfirmationService(
          confirmed,
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'a\u2028b',
          documentName: 'demo.txt',
        );
        addTearDown(controller.dispose);
        await _pumpEditor(
          tester,
          controller: controller,
          confirmationService: service,
        );
        await tester.pump();

        expect(find.byKey(_dialogKey), findsNothing);
        expect(service.prompts, hasLength(1));
        final UnusualLineTerminatorsPrompt prompt = service.prompts.single;
        expect(prompt.title, 'Unusual Line Terminators');
        expect(prompt.message, 'Detected unusual line terminators');
        expect(prompt.documentName, 'demo.txt');
        expect(prompt.matchCount, 1);
        expect(controller.value, confirmed ? 'ab' : 'a\u2028b');
        expect(controller.unusualLineTerminatorsPrompt, isNull);

        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      }
    });

    testWidgets('onUnusualLineTerminatorsConfirm decides without a dialog', (
      WidgetTester tester,
    ) async {
      final List<UnusualLineTerminatorsPrompt> prompts =
          <UnusualLineTerminatorsPrompt>[];
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(
            tester,
            text: 'a\u2028b',
            onConfirm: (UnusualLineTerminatorsPrompt prompt) {
              prompts.add(prompt);
              return true;
            },
          );
      await tester.pump();

      expect(find.byKey(_dialogKey), findsNothing);
      expect(prompts, hasLength(1));
      expect(editor.controller.value, 'ab');
      expect(editor.controller.unusualLineTerminatorsPrompt, isNull);
    });

    testWidgets('onUnusualLineTerminatorsPrompt hands the prompt to the host', (
      WidgetTester tester,
    ) async {
      final List<UnusualLineTerminatorsPrompt> prompts =
          <UnusualLineTerminatorsPrompt>[];
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(tester, text: 'a\u2028b', onPrompt: prompts.add);
      await tester.pump();

      expect(find.byKey(_dialogKey), findsNothing);
      expect(prompts, hasLength(1));
      expect(editor.controller.unusualLineTerminatorsPrompt, isNotNull);

      // The host resolves the pending prompt itself.
      expect(await editor.controller.confirmUnusualLineTerminators(), isTrue);
      await tester.pump();
      expect(editor.controller.value, 'ab');
      expect(find.byKey(_dialogKey), findsNothing);
    });

    testWidgets(
      'a prompt callback configured directly on the controller is preserved',
      (WidgetTester tester) async {
        final List<UnusualLineTerminatorsPrompt> prompts =
            <UnusualLineTerminatorsPrompt>[];
        final MonacoEditorController controller = MonacoEditorController(
          text: 'a\u2028b',
          documentName: 'demo.txt',
          onUnusualLineTerminatorsPrompt: prompts.add,
        );
        addTearDown(controller.dispose);
        final ({MonacoEditorController controller, FocusNode focus}) editor =
            await _pumpEditor(tester, controller: controller);
        await tester.pump();

        // The controller-level callback owns the prompt; no built-in dialog and
        // no duplicate callback invocation.
        expect(find.byKey(_dialogKey), findsNothing);
        expect(prompts, hasLength(1));
        expect(controller.unusualLineTerminatorsPrompt, isNotNull);
        expect(await editor.controller.confirmUnusualLineTerminators(), isTrue);
        await tester.pump();
        expect(controller.value, 'ab');
        expect(find.byKey(_dialogKey), findsNothing);
      },
    );
  });
}
