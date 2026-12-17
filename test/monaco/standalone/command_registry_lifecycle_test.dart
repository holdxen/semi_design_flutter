// Command-registry lifecycle tests for the standalone `Monaco` facade
// (MON-CORE-06): registrations propagate to live editors, become reachable
// through `executeCommand`, and are removed again on dispose/detach.
//
// Upstream behaviour:
//  * `monaco.editor.addCommand` / `addEditorAction` return `IDisposable`;
//    disposing the registration unregisters the command;
//  * commands registered on the facade are available on editors created
//    afterwards and on editors attached to the facade;
//  * `ICodeEditor.executeCommand`/keybindings only run registered commands.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 200, child: child),
    ),
  ),
);

void main() {
  group('Monaco command registry lifecycle', () {
    test('addCommand registers on existing and future editors, and disposing '
        'the subscription unregisters everywhere', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorController before = monaco.createEditor(text: 'a');
      addTearDown(before.dispose);
      final MonacoModel model = monaco.createModel(id: 'm', text: 'b');
      final MonacoEditorController after = monaco.createEditor(
        model: model.document,
      );
      addTearDown(after.dispose);

      int calls = 0;
      final MonacoSubscription subscription = monaco.addCommand(
        MonacoCommandDescriptor(
          id: 'custom.global',
          handler: (Object? argument) {
            calls++;
          },
        ),
      );

      expect(before.isCommandRegistered('custom.global'), isTrue);
      expect(after.isCommandRegistered('custom.global'), isTrue);
      expect(before.executeCommand('custom.global'), isTrue);
      expect(after.executeCommand('custom.global', 1), isTrue);
      expect(calls, 2);

      subscription.dispose();
      expect(before.isCommandRegistered('custom.global'), isFalse);
      expect(after.isCommandRegistered('custom.global'), isFalse);
      expect(before.executeCommand('custom.global'), isFalse);
      expect(after.executeCommand('custom.global'), isFalse);
      expect(calls, 2);
    });

    test('addEditorAction disposes its command and keybinding rules', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorController controller = monaco.createEditor(text: 'a');
      addTearDown(controller.dispose);
      int calls = 0;
      final MonacoSubscription action = monaco.addEditorAction(
        id: 'custom.action',
        handler: (Object? argument) => calls++,
        keybindings: const <KeybindingRule>[
          KeybindingRule(
            EditorKeyChord(EditorKey.keyJ, ctrl: true),
            'custom.action',
          ),
        ],
      );
      expect(monaco.keybindingRules, hasLength(1));
      expect(controller.executeCommand('custom.action'), isTrue);
      expect(calls, 1);

      action.dispose();
      expect(monaco.keybindingRules, isEmpty);
      expect(controller.isCommandRegistered('custom.action'), isFalse);
      expect(controller.executeCommand('custom.action'), isFalse);
      expect(calls, 1);
    });

    test('attachEditor propagates facade commands and detachEditor takes them '
        'back without touching built-ins', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a',
      );
      addTearDown(controller.dispose);
      int calls = 0;
      monaco.registerCommand('custom.attached', (Object? argument) {
        calls++;
      });
      // A command registered directly on the controller must survive detach.
      int localCalls = 0;
      controller.registerCommand('custom.local', (Object? argument) {
        localCalls++;
      });
      // A command registered after attach also propagates.
      monaco.attachEditor(controller);
      expect(controller.isCommandRegistered('custom.attached'), isTrue);
      expect(controller.executeCommand('custom.attached'), isTrue);

      monaco.registerCommand('custom.late', (Object? argument) {
        calls++;
      });
      expect(controller.isCommandRegistered('custom.late'), isTrue);
      expect(controller.executeCommand('custom.late'), isTrue);

      monaco.detachEditor(controller);
      expect(controller.isCommandRegistered('custom.attached'), isFalse);
      expect(controller.isCommandRegistered('custom.late'), isFalse);
      expect(controller.executeCommand('custom.attached'), isFalse);
      expect(controller.executeCommand('custom.late'), isFalse);
      // Controller-owned and built-in commands remain.
      expect(controller.isCommandRegistered('custom.local'), isTrue);
      expect(controller.executeCommand('custom.local'), isTrue);
      expect(localCalls, 1);
      expect(controller.isCommandRegistered('undo'), isTrue);
      expect(calls, 2);

      // Re-attaching re-registers the facade commands.
      monaco.attachEditor(controller);
      expect(controller.isCommandRegistered('custom.attached'), isTrue);
      expect(controller.isCommandRegistered('custom.late'), isTrue);
      monaco.detachEditor(controller);
    });

    test(
      'controller.unregisterCommand removes the command and its metadata',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'a',
        );
        addTearDown(controller.dispose);
        controller.registerCommand('custom.host', (Object? argument) {});
        expect(controller.isCommandRegistered('custom.host'), isTrue);
        expect(
          controller.commandMetadata.any(
            (MonacoCommandMetadata d) => d.id == 'custom.host',
          ),
          isTrue,
        );
        expect(controller.unregisterCommand('custom.host'), isTrue);
        expect(controller.isCommandRegistered('custom.host'), isFalse);
        expect(
          controller.commandMetadata.any(
            (MonacoCommandMetadata d) => d.id == 'custom.host',
          ),
          isFalse,
        );
        expect(controller.unregisterCommand('custom.host'), isFalse);
        expect(controller.unregisterCommand('does.not.exist'), isFalse);
      },
    );
  });

  group('widget + facade', () {
    testWidgets('SemiCodeEditor inherits facade commands, removes them when it '
        'detaches, and keeps built-ins', (WidgetTester tester) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      int calls = 0;
      monaco.registerCommand('custom.widget', (Object? argument) {
        calls++;
      });
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, monaco: monaco)),
      );
      await tester.pump();

      expect(controller.isCommandRegistered('custom.widget'), isTrue);
      expect(controller.executeCommand('custom.widget'), isTrue);
      expect(calls, 1);
      // View-level commands are also mounted.
      expect(controller.isCommandRegistered('editor.fold'), isTrue);

      // Removing the editor detaches it from the facade: global commands go
      // away, the controller's built-ins stay.
      await tester.pumpWidget(_host(const SizedBox.shrink()));
      await tester.pump();
      expect(controller.isCommandRegistered('custom.widget'), isFalse);
      expect(controller.executeCommand('custom.widget'), isFalse);
      expect(controller.isCommandRegistered('editor.fold'), isFalse);
      expect(controller.isCommandRegistered('undo'), isTrue);
      expect(calls, 1);
    });

    testWidgets(
      'commands registered after the widget mounts reach the editor',
      (WidgetTester tester) async {
        final Monaco monaco = Monaco();
        addTearDown(monaco.dispose);
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abc',
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _host(SemiCodeEditor(controller: controller, monaco: monaco)),
        );
        await tester.pump();

        int calls = 0;
        final MonacoSubscription subscription = monaco.addCommand(
          MonacoCommandDescriptor(
            id: 'custom.late',
            handler: (Object? argument) => calls++,
          ),
        );
        expect(controller.executeCommand('custom.late'), isTrue);
        expect(calls, 1);

        subscription.dispose();
        expect(controller.executeCommand('custom.late'), isFalse);
      },
    );
  });
}
