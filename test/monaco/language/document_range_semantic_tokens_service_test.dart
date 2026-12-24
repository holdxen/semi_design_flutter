import 'dart:async';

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

/// A top-group provider whose future stays pending until the test completes
/// it, so the order in which the service starts and awaits providers is
/// observable.
class _PendingRangeTokensProvider
    implements DocumentRangeSemanticTokensProvider {
  @override
  SemanticTokensLegend get legend => _legend;

  final Completer<SemanticTokens?> completer = Completer<SemanticTokens?>();
  int calls = 0;
  Range? lastRange;
  CancellationToken? receivedToken;

  @override
  Future<SemanticTokens?> provideDocumentRangeSemanticTokens(
    Document model,
    Range range,
    CancellationToken token,
  ) {
    calls++;
    lastRange = range;
    receivedToken = token;
    return completer.future;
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
      // `topNull` (registered second) is `providers[0]`. `Promise.all`
      // (`getSemanticTokens.ts:110`) asks the whole top group before the
      // provider-order loop (:127-131) picks the first non-null result.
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

    test('all top-group providers are requested concurrently and awaited '
        'before choosing', () async {
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      final _PendingRangeTokensProvider early = _PendingRangeTokensProvider();
      final _PendingRangeTokensProvider late = _PendingRangeTokensProvider();
      // Same priority: the later registration (`late`) is ordered first.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: early,
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: late,
        priority: 5,
      );
      final MonacoEditorController controller = _controller();
      final Range range = Range(1, 1, 1, 6);
      final CancellationTokenSource source = CancellationTokenSource();
      bool completed = false;
      final Future<SemanticTokens?> request = service
          .provideTokens(
            controller: controller,
            range: range,
            token: source.token,
          )
          .then((SemanticTokens? tokens) {
            completed = true;
            return tokens;
          });
      await Future<void>.delayed(Duration.zero);
      // `Promise.all` (`getSemanticTokens.ts:110`): every provider of the top
      // group is invoked before any result is awaited/selected.
      expect(early.calls, 1);
      expect(late.calls, 1);
      expect(early.lastRange, range);
      expect(late.lastRange, range);
      // The same token instance is forwarded to every provider (:113).
      expect(identical(early.receivedToken, source.token), isTrue);
      expect(identical(late.receivedToken, source.token), isTrue);
      expect(completed, isFalse);

      // The provider ordered second resolves first with tokens; the request
      // must still await the provider ordered first, because that one's
      // tokens would take precedence.
      early.completer.complete(_tokens('variable'));
      await Future<void>.delayed(Duration.zero);
      expect(completed, isFalse);

      // The provider ordered first answered null, so the later result wins.
      late.completer.complete(null);
      final SemanticTokens? tokens = await request;
      expect(completed, isTrue);
      expect(tokens!.data.single.tokenType, 'variable');
      controller.dispose();
    });

    test('the first non-null result in provider order wins even when a later '
        'provider resolves first', () async {
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      final _PendingRangeTokensProvider early = _PendingRangeTokensProvider();
      final _PendingRangeTokensProvider late = _PendingRangeTokensProvider();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: early,
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: late,
        priority: 5,
      );
      final MonacoEditorController controller = _controller();
      bool completed = false;
      final Future<SemanticTokens?> request = service
          .provideTokens(controller: controller, range: Range(1, 1, 1, 6))
          .then((SemanticTokens? tokens) {
            completed = true;
            return tokens;
          });
      await Future<void>.delayed(Duration.zero);
      expect(early.calls, 1);
      expect(late.calls, 1);

      // `early` (ordered second) resolves first...
      early.completer.complete(_tokens('variable'));
      await Future<void>.delayed(Duration.zero);
      expect(completed, isFalse);

      // ...but `late` is `providers[0]`; its tokens win (:127-131).
      late.completer.complete(_tokens('function'));
      final SemanticTokens? tokens = await request;
      expect(tokens!.data.single.tokenType, 'function');
      controller.dispose();
    });

    test('a provider that throws counts as null; an earlier error does not '
        'preempt a later result', () async {
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      final _PendingRangeTokensProvider failing = _PendingRangeTokensProvider();
      final _PendingRangeTokensProvider fallback =
          _PendingRangeTokensProvider();
      // Register `failing` second so it is ordered first: its error is the
      // first result visited. Unlike the document-wide loop (:68-71),
      // `getDocumentRangeSemanticTokens` catches the error, logs it via
      // `onUnexpectedExternalError` and treats that provider as null
      // (:114-117), then picks the later non-null result (:127-131).
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: fallback,
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: failing,
        priority: 5,
      );
      final MonacoEditorController controller = _controller();
      bool completed = false;
      final Future<SemanticTokens?> request = service
          .provideTokens(controller: controller, range: Range(1, 1, 1, 6))
          .then((SemanticTokens? tokens) {
            completed = true;
            return tokens;
          });
      await Future<void>.delayed(Duration.zero);
      expect(failing.calls, 1);
      expect(fallback.calls, 1);

      failing.completer.completeError(
        StateError('range semantic tokens failed'),
      );
      await Future<void>.delayed(Duration.zero);
      // The failing provider became null; the request still awaits `fallback`.
      expect(completed, isFalse);

      fallback.completer.complete(_tokens('variable'));
      final SemanticTokens? tokens = await request;
      expect(tokens!.data.single.tokenType, 'variable');
      controller.dispose();
    });

    test('a cancelled token is forwarded to all providers; the service '
        'neither skips providers nor discards their results', () async {
      // `getDocumentRangeSemanticTokens` (:106-139) has no cancellation gate
      // of its own: it passes the caller's token to every provider (:113) and
      // visits the results regardless. Honouring the token is the provider's
      // responsibility; callers such as the viewport driver drop stale results.
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      final CancellationTokenSource cancelled = CancellationTokenSource()
        ..cancel();
      CancellationToken? earlyToken;
      CancellationToken? lateToken;
      final _RangeTokensProvider early = _RangeTokensProvider(
        _tokens('variable'),
        onCall: (CancellationToken token) => earlyToken = token,
      );
      final _RangeTokensProvider late = _RangeTokensProvider(
        _tokens('function'),
        onCall: (CancellationToken token) => lateToken = token,
      );
      // Same priority: `late` (registered second) is `providers[0]`.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: early,
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: late,
        priority: 5,
      );
      final MonacoEditorController controller = _controller();
      final SemanticTokens? tokens = await service.provideTokens(
        controller: controller,
        range: Range(1, 1, 1, 6),
        token: cancelled.token,
      );
      expect(tokens!.data.single.tokenType, 'function');
      expect(early.calls, 1);
      expect(late.calls, 1);
      expect(identical(earlyToken, cancelled.token), isTrue);
      expect(identical(lateToken, cancelled.token), isTrue);

      // A token cancelled while the group is running does not stop the other
      // providers from being invoked or drop their results.
      final DocumentRangeSemanticTokensService cancelling =
          DocumentRangeSemanticTokensService();
      final CancellationTokenSource source = CancellationTokenSource();
      final _RangeTokensProvider fallback = _RangeTokensProvider(
        _tokens('variable'),
      );
      // Register the cancelling provider second so the tie-break orders it
      // first; it cancels the token as it answers.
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
      final SemanticTokens? cancelledDuringRequest = await cancelling
          .provideTokens(
            controller: controller,
            range: Range(1, 1, 1, 6),
            token: source.token,
          );
      expect(cancelledDuringRequest!.data.single.tokenType, 'function');
      expect(fallback.calls, 1);
      controller.dispose();
    });

    test('provideResultForModel returns the provider whose tokens won '
        '(DocumentRangeSemanticTokensResult)', () async {
      // Upstream `getDocumentRangeSemanticTokens` (:156-192) returns
      // `new DocumentRangeSemanticTokensResult(provider, result)` so the
      // caller can resolve `result.provider.getLegend()` (:188-226) and
      // `getStyling(provider)` (viewportSemanticTokens.ts:179-181).
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      const SemanticTokensLegend firstLegend = SemanticTokensLegend(
        tokenTypes: <String>['namespace'],
      );
      const SemanticTokensLegend hitLegend = SemanticTokensLegend(
        tokenTypes: <String>['function'],
      );
      final _RangeTokensProvider hit = _RangeTokensProvider(
        _tokens('function'),
        legend: hitLegend,
      );
      final _RangeTokensProvider nil = _RangeTokensProvider(
        null,
        legend: firstLegend,
      );
      // Equal priority: the later registration is ordered first, so `nil`
      // (registered second) is `providers[0]` and `hit` is visited second.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: hit,
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: nil,
        priority: 5,
      );
      final MonacoEditorController controller = _controller();
      final Range range = Range(1, 1, 1, 6);
      final DocumentRangeSemanticTokensResult? result = await service
          .provideResult(controller: controller, range: range);
      expect(result, isNotNull);
      expect(result!.provider, same(hit));
      expect(result.tokens!.data.single.tokenType, 'function');
      expect(result.legend.tokenTypes, <String>['function']);

      // Every provider returned null: upstream still returns `results[0]`, a
      // result without tokens whose provider is the first in order.
      final DocumentRangeSemanticTokensService allNull =
          DocumentRangeSemanticTokensService();
      final _RangeTokensProvider first = _RangeTokensProvider(
        null,
        legend: firstLegend,
      );
      allNull.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: first,
        priority: 5,
      );
      allNull.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(null, legend: hitLegend),
        priority: 5,
      );
      final DocumentRangeSemanticTokensResult? empty = await allNull
          .provideResultForModel(
            model: controller.model,
            languageId: 'dart',
            range: range,
          );
      expect(empty, isNotNull);
      // The second registration (`hitLegend` provider) is ordered first.
      expect(empty!.provider.legend.tokenTypes, <String>['function']);
      expect(empty.tokens, isNull);

      // No provider: `getDocumentRangeSemanticTokens` returns null.
      final DocumentRangeSemanticTokensService none =
          DocumentRangeSemanticTokensService();
      expect(
        await none.provideResultForModel(
          model: controller.model,
          languageId: 'dart',
          range: range,
        ),
        isNull,
      );
      controller.dispose();
    });

    test('provideTokensForModel stamps the answering provider legend on the '
        'winning tokens (per-provider styling input)', () async {
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      const SemanticTokensLegend firstLegend = SemanticTokensLegend(
        tokenTypes: <String>['namespace'],
      );
      const SemanticTokensLegend hitLegend = SemanticTokensLegend(
        tokenTypes: <String>['function'],
        tokenModifiers: <String>['static'],
      );
      final _RangeTokensProvider hit = _RangeTokensProvider(
        _tokens('function'),
        legend: hitLegend,
      );
      // Registered later -> ordered first; returns no tokens, so the legend of
      // the second provider (the one that answered) must be stamped.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: hit,
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(null, legend: firstLegend),
        priority: 5,
      );
      final MonacoEditorController controller = _controller();
      final SemanticTokens? tokens = await service.provideTokens(
        controller: controller,
        range: Range(1, 1, 1, 6),
      );
      expect(tokens, isNotNull);
      expect(tokens!.legend, same(hitLegend));
      expect(tokens.data.single.tokenType, 'function');
      // No provider at all -> no tokens.
      final DocumentRangeSemanticTokensService none =
          DocumentRangeSemanticTokensService();
      expect(
        await none.provideTokens(controller: controller, range: Range(1, 1, 1, 6)),
        isNull,
      );
      controller.dispose();
    });

    test('legendForRange follows _provideDocumentRangeSemanticTokensLegend '
        '(:210-226): single provider needs no request, multiple providers '
        'use the answering result.provider', () async {
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      const SemanticTokensLegend firstLegend = SemanticTokensLegend(
        tokenTypes: <String>['namespace'],
      );
      const SemanticTokensLegend secondLegend = SemanticTokensLegend(
        tokenTypes: <String>['function'],
      );
      final MonacoEditorController controller = _controller();
      final Range range = Range(1, 1, 1, 6);
      // No provider -> null.
      expect(
        await service.legendForRange(controller: controller, range: range),
        isNull,
      );

      // Exactly one provider -> its legend without a request.
      final _RangeTokensProvider only = _RangeTokensProvider(
        _tokens('function'),
        legend: secondLegend,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: only,
        priority: 5,
      );
      expect(
        (await service.legendForRange(
          controller: controller,
          range: range,
        ))!.tokenTypes,
        <String>['function'],
      );
      expect(only.calls, 0);

      // A second top-group provider: the ordered-first provider returns
      // null, so the legend is the second provider's (`result.provider`).
      final _RangeTokensProvider nil = _RangeTokensProvider(
        null,
        legend: firstLegend,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: nil,
        priority: 5,
      );
      expect(
        (await service.legendForRange(
          controller: controller,
          range: range,
        ))!.tokenTypes,
        <String>['function'],
      );
      expect(nil.calls, 1);
      expect(only.calls, 1);

      // Without a range the upstream backwards-compatibility branch still
      // returns providers[0].getLegend() (the later registration `nil`).
      expect(
        service.legendFor(controller: controller)!.tokenTypes,
        <String>['namespace'],
      );

      // Every provider returned null: upstream returns results[0]'s provider
      // legend, i.e. the ordered-first provider (`nil`).
      final DocumentRangeSemanticTokensService empty =
          DocumentRangeSemanticTokensService();
      empty.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(null, legend: secondLegend),
        priority: 5,
      );
      empty.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(null, legend: firstLegend),
        priority: 5,
      );
      expect(
        (await empty.legendForRange(
          controller: controller,
          range: range,
        ))!.tokenTypes,
        <String>['namespace'],
      );

      // A throwing provider counts as null; the later provider answers.
      final DocumentRangeSemanticTokensService throwing =
          DocumentRangeSemanticTokensService();
      throwing.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(
          _tokens('function'),
          legend: secondLegend,
        ),
        priority: 5,
      );
      throwing.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeTokensProvider(
          null,
          legend: firstLegend,
          throwError: true,
        ),
        priority: 5,
      );
      expect(
        (await throwing.legendForRange(
          controller: controller,
          range: range,
        ))!.tokenTypes,
        <String>['function'],
      );
      controller.dispose();
    });
  });
}
