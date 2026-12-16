import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _RenameProvider implements RenameProvider {
  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async =>
      <MonacoTextEdit>[
        MonacoTextEdit(range: Range(1, 1, 1, 4), newText: newName),
      ];
}

class _CodeActionProvider implements CodeActionProvider {
  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async =>
      const <CodeAction>[
        CodeAction(title: 'Fix it', kind: 'quickfix'),
      ];
}

void main() {
  test('rename service returns provider edits with the new name', () async {
    final RenameService service = RenameService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _RenameProvider(),
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'foo', languageId: 'dart');
    final List<MonacoTextEdit>? edits = await service.provideRename(
      controller: controller,
      position: const Position(1, 1),
      newName: 'bar',
    );
    expect(edits!.single.newText, 'bar');
    controller.dispose();
  });

  test('code action service merges actions', () async {
    final CodeActionService service = CodeActionService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _CodeActionProvider(),
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'foo', languageId: 'dart');
    final List<CodeAction> actions = await service.provideCodeActions(
      controller: controller,
      range: Range(1, 1, 1, 4),
    );
    expect(actions.single.title, 'Fix it');
    controller.dispose();
  });
}
