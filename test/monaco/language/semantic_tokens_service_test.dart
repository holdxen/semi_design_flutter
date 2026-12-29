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
  // Upstream `getDocumentSemanticTokens` (getSemanticTokens.ts:67-77) visits
  // results in provider order: a higher score sorts first and, on equal
  // scores, a later registration sorts first (`languageFeatureRegistry.ts:
  // 206-227`). The first `result.error` in that order is thrown even when a
  // later provider returned tokens; only after that check does the first result
  // with tokens win.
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

  test('same priority: the later registered provider is ordered first and '
      'its tokens win over the earlier registration\'s error', () async {
    final SemanticTokensService service = SemanticTokensService();
    // `_Failing` is registered first, so upstream's tie-break orders the
    // token-providing later registration before it; the loop returns those
    // tokens before reaching the later error.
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

  test('an error ordered before a later token result is rethrown', () async {
    final SemanticTokensService service = SemanticTokensService();
    // `_Provider` is registered first and is therefore ordered second within
    // the equal-priority group. The later-registered `_Failing` is ordered
    // first, so its error must win even though `_Provider` returned tokens.
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(),
      priority: 5,
    );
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

  test('an error in a higher-priority group is rethrown even though a lower '
      'group could produce tokens', () async {
    final SemanticTokensService service = SemanticTokensService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Provider(),
      priority: 1,
    );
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
      // The service now selects through the candidate-aware
      // `highestPriorityGroupForCandidate`, whose score is the upstream
      // selector score when no registration priority was supplied
      // (`_effectiveScore`: `language('dart')` scores 10). An explicit
      // lower priority keeps this provider in a *lower* group — the port's
      // `register(priority:)` override (`LanguageFeatureRegistry` §4.4).
      priority: 5,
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
