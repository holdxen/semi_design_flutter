import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _Provider implements CodeLensProvider {
  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async =>
      <MonacoCodeLens>[
        MonacoCodeLens(
          range: Range(1, 1, 1, 5),
          command: const MonacoCommand(id: 'refs', title: '1 reference'),
        ),
      ];
}

class _Failing implements CodeLensProvider {
  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async =>
      throw StateError('fail');
}

void main() {
  test('code lens service merges providers and skips failures', () async {
    final CodeLensService service = CodeLensService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Failing(),
      priority: 5,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(),
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'main()', languageId: 'dart');
    final List<MonacoCodeLens> lenses =
        await service.provideCodeLenses(controller: controller);
    expect(lenses.single.command!.title, '1 reference');
    controller.dispose();
  });
}
