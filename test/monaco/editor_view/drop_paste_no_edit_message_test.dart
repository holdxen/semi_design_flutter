// Upstream-derived tests for `copyPasteController.ts`'s
// `showPasteAsNoEditMessage` inline message
// (`vs/editor/contrib/dropOrPasteInto/browser/copyPasteController.ts:311-319`,
// called from `handlePaste` when no provider matches a paste-as preference and
// from `showPasteAsPick` when the preference filters out every edit):
//
//   "No paste edits for '{0}' found" — kindLabel = `only.value`, the
//   comma-joined `preferences` values (or `empty` for an empty list), or the
//   `providerId` — shown through `MessageController.showMessage` at
//   `selections[0].getStartPosition()`.
//
// Also covers `handlePaste`'s `MessageController.get(editor)?.closeMessage()`
// at the start of a paste, and that the automatic paste path (no preference)
// stays silent like upstream's `doPasteInline` fallback.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/drop_into_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

MonacoEditorController _controller(String text) {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  addTearDown(controller.dispose);
  return controller;
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 520, height: 260, child: child),
    ),
  ),
);

Future<void> _flush(WidgetTester tester) async {
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

void main() {
  group('paste-as no-edit inline message (copyPasteController.ts:311-319)', () {
    test('an unmatched only-kind shows the message at selections[0].getStartPosition', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);
      // Reversed selection: `getStartPosition` normalises to (1, 2).
      controller.setSelections(<Selection>[Selection(1, 4, 1, 2)]);

      final DropOrPasteEditResult result = await drop.pasteAs(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
        preference: const PastePreference.only('html'),
      );

      expect(result.applied, isFalse);
      expect(result.reason, 'no-edit');
      expect(result.selectorShown, isFalse);
      expect(drop.hasSelector, isFalse);
      expect(controller.value, 'abc');
      expect(controller.messageController.isVisible, isTrue);
      expect(
        controller.messageController.message,
        "No paste edits for 'html' found",
      );
      expect(controller.messageController.position, const Position(1, 2));
    });

    test(
      'an unmatched preferences list joins the kind labels with a comma',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.pasteAs(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
          preference: const PastePreference.preferences(<String>[
            'custom.one',
            'custom.two',
          ]),
        );

        expect(result.applied, isFalse);
        expect(result.reason, 'no-edit');
        expect(controller.value, 'abc');
        expect(
          controller.messageController.message,
          "No paste edits for 'custom.one, custom.two' found",
        );
      },
    );

    test(
      'an empty preferences list reports the localized empty label',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.pasteAs(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
          preference: const PastePreference.preferences(<String>[]),
        );

        expect(result.applied, isFalse);
        expect(result.reason, 'no-edit');
        // upstream `preference.preferences.length ? ... : localize('noPreferences', "empty")`
        expect(
          controller.messageController.message,
          "No paste edits for 'empty' found",
        );
      },
    );

    test('an unmatched provider id label is the provider id', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);

      final DropOrPasteEditResult result = await drop.pasteAs(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
        preference: const PastePreference.provider('missing-provider'),
      );

      expect(result.applied, isFalse);
      expect(result.reason, 'no-edit');
      expect(
        controller.messageController.message,
        "No paste edits for 'missing-provider' found",
      );
    });

    test(
      'a matching preference applies the edit and shows no message',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);

        final DropOrPasteEditResult result = await drop.pasteAs(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
          preference: const PastePreference.only('text.plain'),
        );

        expect(result.applied, isTrue);
        expect(result.reason, isNull);
        expect(controller.value, 'apayloadbc');
        expect(controller.messageController.isVisible, isFalse);
      },
    );

    test('pasteAs without a preference and no edits is silent (showPasteAsPick returns false)', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController(
        includeDefaultProviders: false,
      );
      addTearDown(drop.dispose);

      final DropOrPasteEditResult result = await drop.pasteAs(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
      );

      expect(result.applied, isFalse);
      expect(result.reason, 'no-edit');
      expect(result.selectorShown, isFalse);
      expect(controller.messageController.isVisible, isFalse);
    });

    test(
      'pasteInto with a preference that matches no edit shows the message',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);

        final DropOrPasteEditResult result = await drop.pasteInto(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
          preference: const PastePreference.only('html'),
        );

        expect(result.applied, isFalse);
        expect(result.reason, 'no-edit');
        expect(controller.value, 'abc');
        expect(
          controller.messageController.message,
          "No paste edits for 'html' found",
        );
      },
    );

    test('automatic pasteInto without a preference stays silent (doPasteInline fallback)', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);

      final DropOrPasteEditResult result = await drop.pasteInto(
        controller: controller,
        dataTransfer: EditorDataTransfer(<String, Object?>{
          EditorMimeTypes.html: '<b>bold</b>',
        }),
      );

      expect(result.applied, isFalse);
      expect(result.reason, 'no-edit');
      expect(controller.value, 'abc');
      expect(controller.messageController.isVisible, isFalse);
    });

    test(
      'a new paste closes the previous message (handlePaste closeMessage)',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController(
          includeDefaultProviders: false,
        );
        addTearDown(drop.dispose);
        controller.messageController.showMessage(
          'stale message',
          const Position(1, 1),
        );
        expect(controller.messageController.isVisible, isTrue);

        final DropOrPasteEditResult result = await drop.pasteAs(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
        );

        expect(result.reason, 'no-edit');
        expect(controller.messageController.isVisible, isFalse);
      },
    );

    test(
      'an unmatched paste replaces a previous message instead of stacking',
      () async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);
        controller.messageController.showMessage(
          "No paste edits for 'old' found",
          const Position(1, 1),
        );

        await drop.pasteAs(
          controller: controller,
          dataTransfer: EditorDataTransfer.text('payload'),
          preference: const PastePreference.only('html'),
        );

        expect(
          controller.messageController.message,
          "No paste edits for 'html' found",
        );
      },
    );

    test('moving the cursor closes the inline message (MessageController lifecycle)', () async {
      final MonacoEditorController controller = _controller('abc');
      final DropIntoEditorController drop = DropIntoEditorController();
      addTearDown(drop.dispose);

      await drop.pasteAs(
        controller: controller,
        dataTransfer: EditorDataTransfer.text('payload'),
        preference: const PastePreference.only('html'),
      );
      expect(controller.messageController.isVisible, isTrue);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);

      expect(controller.messageController.isVisible, isFalse);
      expect(controller.messageController.message, isNull);
    });

    test('pasteAsNoEditMessage formats the upstream localize templates', () {
      expect(
        pasteAsNoEditMessage(const PastePreference.only('custom.kind')),
        "No paste edits for 'custom.kind' found",
      );
      expect(
        pasteAsNoEditMessage(
          const PastePreference.preferences(<String>['a.kind', 'b.kind']),
        ),
        "No paste edits for 'a.kind, b.kind' found",
      );
      expect(
        pasteAsNoEditMessage(const PastePreference.preferences(<String>[])),
        "No paste edits for 'empty' found",
      );
      expect(
        pasteAsNoEditMessage(const PastePreference.provider('link')),
        "No paste edits for 'link' found",
      );
    });
  });

  group('SemiCodeEditor inline message rendering', () {
    testWidgets(
      'editor.action.pasteAs with an unmatched kind renders the no-edit message inline',
      (WidgetTester tester) async {
        final MonacoEditorController controller = _controller('abc');
        final DropIntoEditorController drop = DropIntoEditorController();
        addTearDown(drop.dispose);
        await tester.pumpWidget(
          _host(SemiCodeEditor(controller: controller, dropIntoEditor: drop)),
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);

        expect(
          controller.executeCommand('editor.action.pasteAs', <String, Object?>{
            'kind': 'html',
            'dataTransfer': EditorDataTransfer.text('payload'),
          }),
          isTrue,
        );
        await _flush(tester);

        expect(controller.model.getValue(), 'abc');
        expect(controller.messageController.isVisible, isTrue);
        expect(
          controller.messageController.message,
          "No paste edits for 'html' found",
        );
        expect(
          find.byKey(const ValueKey<String>('monaco-message-overlay')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('monaco-message-text')),
          findsOneWidget,
        );
        expect(find.text("No paste edits for 'html' found"), findsOneWidget);
        expect(find.text('Paste as…'), findsNothing);
      },
    );
  });
}
