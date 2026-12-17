import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

class _Provider implements SemanticTokensProvider {
  @override
  SemanticTokensLegend get legend =>
      const SemanticTokensLegend(tokenTypes: <String>['keyword']);

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async =>
      const SemanticTokens(data: <SemanticToken>[
        SemanticToken(
          line: 0,
          character: 0,
          length: 3,
          tokenType: 'keyword',
          tokenModifiers: <String>['bold'],
        ),
      ]);
}

class _Empty implements SemanticTokensProvider {
  @override
  SemanticTokensLegend get legend => const SemanticTokensLegend();

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async => null;
}

class _Failing implements SemanticTokensProvider {
  @override
  SemanticTokensLegend get legend => const SemanticTokensLegend();

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async =>
      throw StateError('fail');
}

void main() {
  // Upstream `getDocumentSemanticTokens` (getSemanticTokens.ts:71-88): the
  // first result with actual tokens wins; a provider error is only rethrown
  // when no provider in the highest-priority group produced tokens.
  test('a failing provider in the highest group is rethrown when no tokens', () async {
    final SemanticTokensService service = SemanticTokensService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Failing(),
      priority: 5,
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'var x', languageId: 'dart');
    await expectLater(
      service.provideTokens(controller: controller),
      throwsA(isA<StateError>()),
    );
    controller.dispose();
  });

  test('semantic token service prefers the highest-priority group', () async {
    final SemanticTokensService service = SemanticTokensService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Failing(),
      priority: 5,
    );
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(),
      priority: 5,
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'var x', languageId: 'dart');
    final SemanticTokens? tokens = await service.provideTokens(
      controller: controller,
    );
    expect(tokens!.data.single.length, 3);
    controller.dispose();
  });

  test('a lower-priority group is never consulted', () async {
    final SemanticTokensService service = SemanticTokensService();
    // Highest group: a provider that returns nothing.
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Empty(),
      priority: 10,
    );
    // Lower group: a provider that would return tokens.
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(),
    );
    final MonacoEditorController controller =
        MonacoEditorController(text: 'var x', languageId: 'dart');
    expect(await service.provideTokens(controller: controller), isNull);
    controller.dispose();
  });

  test('no provider returns null', () async {
    final SemanticTokensService service = SemanticTokensService();
    final MonacoEditorController controller =
        MonacoEditorController(text: 'var x', languageId: 'dart');
    expect(await service.provideTokens(controller: controller), isNull);
    controller.dispose();
  });
}
