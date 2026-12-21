import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_range_semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const SemanticTokensLegend _legend = SemanticTokensLegend(
  tokenTypes: <String>['variable', 'function'],
  tokenModifiers: <String>['declaration'],
);

SemanticTokens _tokens(String tokenType, {int line = 1}) => SemanticTokens(
  data: <SemanticToken>[
    SemanticToken(
      line: line - 1,
      character: 0,
      length: 3,
      tokenType: tokenType,
    ),
  ],
);

class _RangeTokensProvider implements DocumentRangeSemanticTokensProvider {
  _RangeTokensProvider(
    this.tokens, {
    this.legend = _legend,
    this.onCall,
    this.throwError = false,
  });

  @override
  final SemanticTokensLegend legend;

  final SemanticTokens? tokens;
  final void Function(CancellationToken token)? onCall;
  final bool throwError;
  int calls = 0;
  Range? lastRange;

  @override
  Future<SemanticTokens?> provideDocumentRangeSemanticTokens(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    calls++;
    lastRange = range;
    onCall?.call(token);
    if (throwError) throw StateError('range semantic tokens failed');
    return tokens;
  }
}

MonacoEditorController _controller({String languageId = 'dart'}) =>
    MonacoEditorController(text: 'foo bar\nbaz', languageId: languageId);

void main() {
  group('DocumentRangeSemanticTokensService', () {
    test('only the highest-priority provider group is queried and the first '
        'non-null result wins', () async {
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      final _RangeTokensProvider topNull = _RangeTokensProvider(null);
      final _RangeTokensProvider topHit = _RangeTokensProvider(
        _tokens('function'),
      );
      final _RangeTokensProvider lowerHit = _RangeTokensProvider(
        _tokens('variable'),
      );
      // Same priority: upstream orders the later registration first, so
      // `topNull` (registered second) is `providers[0]` and is asked before
      // `topHit` in the port's sequential top-group loop.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: topHit,
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: topNull,
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: lowerHit,
        priority: 1,
      );
      final MonacoEditorController controller = _controller();
      final Range range = Range(1, 1, 1, 6);
      final SemanticTokens? tokens = await service.provideTokens(
        controller: controller,
        range: range,
      );
      expect(tokens, isNotNull);
      expect(tokens!.data.single.tokenType, 'function');
      expect(topNull.calls, 1);
      expect(topHit.lastRange, range);
      // Upstream `getDocumentRangeSemanticTokensProviders` returns
      // `orderedGroups(model)[0]`; lower-priority groups are never asked.
      expect(lowerHit.calls, 0);
      controller.dispose();
    });

    test('first non-null token result in provider order wins within the top '
        'group; equal priorities order the later registration first', () async {
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      // `function` is registered second, so it is ordered first on the tie and
      // its non-null result wins over the earlier-registered `variable`.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(_tokens('variable')),
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(_tokens('function')),
        priority: 5,
      );
      final MonacoEditorController controller = _controller();
      final SemanticTokens? tokens = await service.provideTokens(
        controller: controller,
        range: Range(1, 1, 1, 6),
      );
      expect(tokens!.data.single.tokenType, 'function');
      controller.dispose();
    });

    test('a failing provider in the top group is skipped', () async {
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      final _RangeTokensProvider failing = _RangeTokensProvider(
        null,
        throwError: true,
      );
      // Register the failing provider second so the tie-break orders it first;
      // it throws and the loop falls through to the earlier registration.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(_tokens('variable')),
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: failing,
        priority: 5,
      );
      final MonacoEditorController controller = _controller();
      final SemanticTokens? tokens = await service.provideTokens(
        controller: controller,
        range: Range(1, 1, 1, 6),
      );
      expect(tokens!.data.single.tokenType, 'variable');
      expect(failing.calls, 1);
      controller.dispose();
    });

    test('returns null when no provider matches or all top-group results are '
        'null', () async {
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      final MonacoEditorController controller = _controller();
      expect(
        await service.provideTokens(
          controller: controller,
          range: Range(1, 1, 1, 6),
        ),
        isNull,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(null),
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(null, throwError: true),
        priority: 5,
      );
      // A lower-priority provider with tokens must not rescue the request.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(_tokens('variable')),
        priority: 1,
      );
      // A provider registered for another language is not consulted.
      service.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: _RangeTokensProvider(_tokens('variable')),
        priority: 99,
      );
      expect(
        await service.provideTokens(
          controller: controller,
          range: Range(1, 1, 1, 6),
        ),
        isNull,
      );
      controller.dispose();
    });

    test('legendFor returns the highest-priority provider legend', () async {
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      const SemanticTokensLegend topLegend = SemanticTokensLegend(
        tokenTypes: <String>['class'],
      );
      const SemanticTokensLegend firstTopLegend = SemanticTokensLegend(
        tokenTypes: <String>['namespace'],
      );
      final MonacoEditorController controller = _controller();
      expect(service.legendFor(controller: controller), isNull);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(null, legend: firstTopLegend),
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(null, legend: topLegend),
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(null),
        priority: 1,
      );
      service.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: _RangeTokensProvider(null),
        priority: 99,
      );
      // Upstream reads `providers[0].getLegend()`: highest priority first, and
      // on equal priorities the later registration sorts first
      // (`languageFeatureRegistry.ts:206-227`), so `topLegend` (registered
      // second) is `providers[0]`.
      expect(service.legendFor(controller: controller)!.tokenTypes, <String>[
        'class',
      ]);
      controller.dispose();
    });

    test(
      'cancelled token skips providers and drops in-flight results',
      () async {
        final DocumentRangeSemanticTokensService service =
            DocumentRangeSemanticTokensService();
        final _RangeTokensProvider provider = _RangeTokensProvider(
          _tokens('function'),
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
          priority: 5,
        );
        final MonacoEditorController controller = _controller();

        final CancellationTokenSource cancelled = CancellationTokenSource()
          ..cancel();
        expect(
          await service.provideTokens(
            controller: controller,
            range: Range(1, 1, 1, 6),
            token: cancelled.token,
          ),
          isNull,
        );
        expect(provider.calls, 0);

        final DocumentRangeSemanticTokensService cancelling =
            DocumentRangeSemanticTokensService();
        final CancellationTokenSource source = CancellationTokenSource();
        final _RangeTokensProvider fallback = _RangeTokensProvider(
          _tokens('variable'),
        );
        // Register the cancelling provider second so the tie-break orders it
        // first; it cancels the token before `fallback` is reached.
        cancelling.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: fallback,
          priority: 5,
        );
        cancelling.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _RangeTokensProvider(
            _tokens('function'),
            onCall: (CancellationToken token) => source.cancel(),
          ),
          priority: 5,
        );
        expect(
          await cancelling.provideTokens(
            controller: controller,
            range: Range(1, 1, 1, 6),
            token: source.token,
          ),
          isNull,
        );
        expect(fallback.calls, 0);
        controller.dispose();
      },
    );
  });
}
