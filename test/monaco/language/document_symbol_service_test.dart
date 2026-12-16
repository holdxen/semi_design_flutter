import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _Provider implements DocumentSymbolProvider {
  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async =>
      <DocumentSymbol>[
        DocumentSymbol(
          name: 'main',
          kind: 'function',
          range: Range(1, 1, 1, 8),
          selectionRange: Range(1, 1, 1, 5),
        ),
      ];
}

class _Failing implements DocumentSymbolProvider {
  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async =>
      throw StateError('fail');
}

void main() {
  test('document symbol service merges providers and skips failures', () async {
    final DocumentSymbolService service = DocumentSymbolService();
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
    final List<DocumentSymbol> symbols =
        await service.provideSymbols(controller: controller);
    expect(symbols.single.name, 'main');
    controller.dispose();
  });
}
