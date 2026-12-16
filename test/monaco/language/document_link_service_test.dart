import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _Provider implements DocumentLinkProvider {
  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async =>
      <MonacoDocumentLink>[
        MonacoDocumentLink(
          range: Range(1, 1, 1, 5),
          target: 'https://example.com',
        ),
      ];
}

class _Failing implements DocumentLinkProvider {
  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async =>
      throw StateError('fail');
}

void main() {
  test('document link service merges providers and skips failures', () async {
    final DocumentLinkService service = DocumentLinkService();
    service.registry.register(
      selector: const LanguageSelector.language('markdown'),
      provider: _Failing(),
      priority: 5,
    );
    service.registry.register(
      selector: const LanguageSelector.language('markdown'),
      provider: _Provider(),
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: '[x](url)', languageId: 'markdown');
    final List<MonacoDocumentLink> links =
        await service.provideLinks(controller: controller);
    expect(links.single.target, 'https://example.com');
    controller.dispose();
  });
}
