import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';

void main() {
  test('controller registerCommand exposes host commands', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc');
    int calls = 0;
    controller.registerCommand('custom.host', (Object? argument) {
      calls++;
    });
    expect(controller.executeCommand('custom.host', 1), isTrue);
    expect(calls, 1);
    controller.dispose();
  });

  test('registerCommand respects readOnly unless allowReadOnly is set', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: const MonacoEditorOptions(readOnly: true),
    );
    int calls = 0;
    controller.registerCommand('custom.blocked', (Object? argument) {
      calls++;
    });
    controller.registerCommand(
      'custom.allowed',
      (Object? argument) {
        calls++;
      },
      allowReadOnly: true,
    );
    expect(controller.executeCommand('custom.blocked'), isFalse);
    expect(controller.executeCommand('custom.allowed'), isTrue);
    expect(calls, 1);
    controller.dispose();
  });

  test('Monaco facade creates models and controllers with registered commands', () {
    final Monaco monaco = Monaco();
    final MonacoModel model =
        monaco.createModel(id: 'main.dart', text: 'abc', languageId: 'dart');
    expect(monaco.models.getModel('main.dart'), same(model));
    int calls = 0;
    monaco.addEditorAction(
      id: 'custom.action',
      handler: (Object? argument) => calls++,
      keybindings: <KeybindingRule>[
        const KeybindingRule(
          EditorKeyChord(EditorKey.keyK, ctrl: true),
          'custom.action',
          weight: 100,
        ),
      ],
    );
    expect(monaco.keybindingRules, hasLength(1));
    final MonacoEditorController controller =
        monaco.createEditor(model: model.document, languageId: 'dart');
    expect(controller.executeCommand('custom.action'), isTrue);
    expect(calls, 1);
    controller.dispose();
  });
}
