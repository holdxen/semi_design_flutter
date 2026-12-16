import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _Provider implements DocumentColorProvider {
  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async =>
      <MonacoColorInformation>[
        MonacoColorInformation(
          range: Range(1, 1, 1, 8),
          color: const MonacoColor(0xFFFF0000),
        ),
      ];
}

class _Failing implements DocumentColorProvider {
  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async =>
      throw StateError('fail');
}

void main() {
  test('color service merges providers and skips failures', () async {
    final DocumentColorService service = DocumentColorService();
    service.registry.register(
      selector: const LanguageSelector.language('css'),
      provider: _Failing(),
      priority: 5,
    );
    service.registry.register(
      selector: const LanguageSelector.language('css'),
      provider: _Provider(),
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: '#ff0000', languageId: 'css');
    final List<MonacoColorInformation> colors =
        await service.provideColors(controller: controller);
    expect(colors.single.color.argb, 0xFFFF0000);
    controller.dispose();
  });
}
