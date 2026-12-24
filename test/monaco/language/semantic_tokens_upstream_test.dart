// Upstream-derived tests for the semantic-token contract, decoding and delta
// application.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/languages.ts` — `SemanticTokens` (`resultId?`,
//    `data: Uint32Array`), `SemanticTokensEdit`, `SemanticTokensEdits`,
//    `DocumentSemanticTokensProvider`;
//  * `src/vs/editor/contrib/semanticTokens/common/getSemanticTokens.ts` —
//    `isSemanticTokens` / `isSemanticTokensEdits`, highest-priority group only,
//    results visited in provider order: the first `result.error` is thrown even
//    when a later provider returned tokens, otherwise the first result with
//    tokens wins (`getSemanticTokens.ts:67-77`);
//  * `src/vs/editor/common/languageFeatureRegistry.ts:206-227` —
//    `LanguageFeatureRegistry._compareByScoreAndTime`: a higher score sorts
//    first, and on equal scores a **later** registration (`_time`) sorts first,
//    which is the provider order `orderedGroups(model)[0]` hands to the service;
//  * `src/vs/editor/contrib/semanticTokens/browser/documentSemanticTokens.ts`
//    (`ModelSemanticColoring._acceptBackgroundTokenization`) — the
//    delta-application loop and the `resultId` handshake.
//
// Dart target: `lib/src/monaco/language/semantic_tokens.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const SemanticTokensLegend _legend = SemanticTokensLegend(
  tokenTypes: <String>['namespace', 'type', 'class', 'keyword'],
  tokenModifiers: <String>['declaration', 'static', 'deprecated'],
);

class _Full implements SemanticTokensProvider, SemanticTokensDeltaProvider {
  _Full(this._responses);

  final List<Object?> _responses;
  int calls = 0;
  String? lastResultId;
  CancellationToken? lastToken;
  void Function(CancellationToken token)? onCall;
  final List<String?> released = <String?>[];

  @override
  SemanticTokensLegend get legend => _legend;

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async {
    lastToken = token;
    onCall?.call(token);
    return _responses[calls++] as SemanticTokens?;
  }

  @override
  Future<Object?> provideDocumentSemanticTokensWithResultId(
    Document model,
    String? lastResultId,
    CancellationToken token,
  ) async {
    this.lastResultId = lastResultId;
    lastToken = token;
    onCall?.call(token);
    return _responses[calls++];
  }

  @override
  void releaseDocumentSemanticTokens(String? resultId) =>
      released.add(resultId);

  @override
  MonacoDisposable Function(void Function() listener)? get onDidChange => null;
}

class _Throwing implements SemanticTokensProvider {
  _Throwing([this.message = 'boom']);

  final String message;

  @override
  SemanticTokensLegend get legend => _legend;

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async => throw StateError(message);
}

class _Null implements SemanticTokensProvider {
  @override
  SemanticTokensLegend get legend => _legend;

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async => null;
}

MonacoEditorController _controller() =>
    MonacoEditorController(text: 'class A {}', languageId: 'dart');

void main() {
  group('discriminators (getSemanticTokens.ts:23-29)', () {
    test('isSemanticTokens / isSemanticTokensEdits', () {
      const SemanticTokens tokens = SemanticTokens(data: <SemanticToken>[]);
      const SemanticTokensEdits edits =
          SemanticTokensEdits(edits: <SemanticTokensEdit>[]);
      expect(isSemanticTokens(tokens), isTrue);
      expect(isSemanticTokens(edits), isFalse);
      expect(isSemanticTokensEdits(edits), isTrue);
      expect(isSemanticTokensEdits(tokens), isFalse);
      expect(isSemanticTokens(null), isFalse);
      expect(isSemanticTokensEdits(null), isFalse);
    });
  });

  group('decodeSemanticTokens (toMultilineTokens2 integer decoding)', () {
    test('accumulates deltaLine / deltaStart and resolves the legend', () {
      // Token 0: line 0, start 0, length 5, type 2 (class), no modifiers.
      // Token 1: +0 lines, +6 start, length 1, type 3 (keyword), mods 0b001.
      // Token 2: +2 lines, start 4, length 3, type 1 (type), mods 0b110.
      final List<SemanticToken> tokens = decodeSemanticTokens(
        <int>[0, 0, 5, 2, 0, 0, 6, 1, 3, 1, 2, 4, 3, 1, 6],
        _legend,
      );
      expect(tokens, hasLength(3));
      expect(tokens[0].line, 0);
      expect(tokens[0].character, 0);
      expect(tokens[0].length, 5);
      expect(tokens[0].tokenType, 'class');
      expect(tokens[0].tokenModifiers, isEmpty);
      expect(tokens[1].line, 0);
      expect(tokens[1].character, 6);
      expect(tokens[1].tokenType, 'keyword');
      expect(tokens[1].tokenModifiers, <String>['declaration']);
      expect(tokens[2].line, 2);
      // A new line resets the start to deltaStart (not accumulated).
      expect(tokens[2].character, 4);
      expect(tokens[2].tokenType, 'type');
      expect(tokens[2].tokenModifiers, <String>['static', 'deprecated']);
    });

    test('an out-of-range token type index decodes to an empty type', () {
      final List<SemanticToken> tokens = decodeSemanticTokens(
        <int>[0, 0, 1, 99, 0],
        _legend,
      );
      expect(tokens.single.tokenType, '');
    });

    test('a trailing partial stride is ignored', () {
      expect(decodeSemanticTokens(<int>[0, 0, 1], _legend), isEmpty);
      expect(decodeSemanticTokens(const <int>[], _legend), isEmpty);
    });
  });

  group('applySemanticTokensEdits (documentSemanticTokens.ts:353-397)', () {
    test('an empty edit list keeps the current data', () {
      expect(
        applySemanticTokensEdits(
          <int>[1, 2, 3],
          const SemanticTokensEdits(edits: <SemanticTokensEdit>[]),
        ),
        <int>[1, 2, 3],
      );
    });

    test('a single replacement edit splices the array', () {
      // Replace the 5 integers at offset 5 with 10 new ones.
      final List<int>? merged = applySemanticTokensEdits(
        <int>[0, 0, 1, 0, 0, 0, 2, 1, 0, 0, 0, 3, 1, 0, 0],
        SemanticTokensEdits(
          edits: <SemanticTokensEdit>[
            SemanticTokensEdit(
              start: 5,
              deleteCount: 5,
              data: <int>[0, 9, 1, 0, 0, 1, 4, 1, 0, 0],
            ),
          ],
        ),
      );
      expect(
        merged,
        <int>[0, 0, 1, 0, 0, 0, 9, 1, 0, 0, 1, 4, 1, 0, 0, 0, 3, 1, 0, 0],
      );
    });

    test('a pure insertion keeps the tail', () {
      final List<int>? merged = applySemanticTokensEdits(
        <int>[0, 0, 1, 0, 0],
        const SemanticTokensEdits(
          edits: <SemanticTokensEdit>[
            SemanticTokensEdit(start: 5, deleteCount: 0, data: <int>[1, 0, 2, 1, 0]),
          ],
        ),
      );
      expect(merged, <int>[0, 0, 1, 0, 0, 1, 0, 2, 1, 0]);
    });

    test('a pure deletion removes the range', () {
      final List<int>? merged = applySemanticTokensEdits(
        <int>[0, 0, 1, 0, 0, 1, 0, 2, 1, 0],
        const SemanticTokensEdits(
          edits: <SemanticTokensEdit>[SemanticTokensEdit(start: 5, deleteCount: 5)],
        ),
      );
      expect(merged, <int>[0, 0, 1, 0, 0]);
    });

    test('multiple edits are applied from the end', () {
      final List<int>? merged = applySemanticTokensEdits(
        <int>[1, 1, 1, 1, 1, 2, 2, 2, 2, 2],
        const SemanticTokensEdits(
          edits: <SemanticTokensEdit>[
            SemanticTokensEdit(start: 0, deleteCount: 5, data: <int>[7, 7, 7, 7, 7]),
            SemanticTokensEdit(start: 5, deleteCount: 5, data: <int>[8, 8, 8, 8, 8]),
          ],
        ),
      );
      expect(merged, <int>[7, 7, 7, 7, 7, 8, 8, 8, 8, 8]);
    });

    test('an edit past the end is invalid (upstream rejects the response)', () {
      expect(
        applySemanticTokensEdits(
          <int>[0, 0, 1, 0, 0],
          const SemanticTokensEdits(
            edits: <SemanticTokensEdit>[
              SemanticTokensEdit(start: 99, deleteCount: 1),
            ],
          ),
        ),
        isNull,
      );
    });

    test('a negative destination length is invalid', () {
      expect(
        applySemanticTokensEdits(
          <int>[0, 0, 1],
          const SemanticTokensEdits(
            edits: <SemanticTokensEdit>[
              SemanticTokensEdit(start: 0, deleteCount: 99),
            ],
          ),
        ),
        isNull,
      );
    });
  });

  group('provider handshake (getSemanticTokens.ts:49-88)', () {
    test('a delta is applied to the previous raw data and re-decoded', () async {
      final _Full provider = _Full(<Object?>[
        // First response: two tokens on line 0.
        const SemanticTokens(
          resultId: 'r1',
          rawData: <int>[0, 0, 1, 2, 0, 0, 2, 1, 3, 0],
          data: <SemanticToken>[],
        ),
        // Second response: a delta replacing the first token's length.
        const SemanticTokensEdits(
          resultId: 'r2',
          edits: <SemanticTokensEdit>[
            SemanticTokensEdit(start: 2, deleteCount: 1, data: <int>[5]),
          ],
        ),
      ]);
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);

      final SemanticTokens? first =
          await service.provideTokens(controller: controller);
      expect(first!.resultId, 'r1');
      expect(service.lastResultId, 'r1');
      // No previous resultId on the first call.
      expect(provider.lastResultId, isNull);

      final SemanticTokens? second =
          await service.provideTokens(controller: controller);
      // The delta request carries the previous resultId.
      expect(provider.lastResultId, 'r1');
      expect(second!.resultId, 'r2');
      // The merged raw data has the patched length.
      expect(second.rawData, <int>[0, 0, 5, 2, 0, 0, 2, 1, 3, 0]);
      // ... and the decoded token reflects it.
      expect(second.data.first.length, 5);
      expect(second.data, hasLength(2));
      // Installing the merged response disposes the response it replaces
      // (`documentSemanticTokens.ts:312-315`): r1 is released once.
      expect(provider.released, <String?>['r1']);
      service.releaseLastResult();
      expect(provider.released, <String?>['r1', 'r2']);
    });

    test('an invalid delta drops the response and re-requests', () async {
      final _Full provider = _Full(<Object?>[
        const SemanticTokens(
          resultId: 'r1',
          rawData: <int>[0, 0, 1, 2, 0],
          data: <SemanticToken>[],
        ),
        const SemanticTokensEdits(
          resultId: 'r2',
          edits: <SemanticTokensEdit>[
            SemanticTokensEdit(start: 999, deleteCount: 1),
          ],
        ),
      ]);
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      await service.provideTokens(controller: controller);
      expect(await service.provideTokens(controller: controller), isNull);
      // `rejectInvalidEdits(true)` clears the response so the next request asks
      // for full tokens again; it disposes the previous response and releases
      // the invalid edit's own resultId (`documentSemanticTokens.ts:331-343`).
      expect(service.lastResultId, isNull);
      expect(provider.released, <String?>['r1', 'r2']);
    });

    test('an invalid delta stops at that result, releases both resultIds and '
        'flags an immediate full refresh', () async {
      final _Full first = _Full(<Object?>[
        const SemanticTokens(
          resultId: 'r1',
          rawData: <int>[0, 0, 1, 2, 0],
          data: <SemanticToken>[],
        ),
        const SemanticTokensEdits(
          resultId: 'r2',
          edits: <SemanticTokensEdit>[
            SemanticTokensEdit(start: 999, deleteCount: 1),
          ],
        ),
      ]);
      final _Full later = _Full(<Object?>[
        const SemanticTokens(
          resultId: 'r-later-1',
          rawData: <int>[0, 0, 2, 2, 0],
          data: <SemanticToken>[],
        ),
        const SemanticTokens(
          resultId: 'r-later-2',
          rawData: <int>[0, 0, 3, 2, 0],
          data: <SemanticToken>[],
        ),
      ]);
      final SemanticTokensService service = SemanticTokensService();
      // Same priority: the later registration (`first`) is ordered first, so it
      // wins the first request and is the only provider the second request
      // sends a `lastResultId` to (`provider === lastProvider ? ... : null`).
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: later,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: first,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final SemanticTokens? initial =
          await service.provideTokens(controller: controller);
      expect(initial!.resultId, 'r1');

      final SemanticTokens? rejected =
          await service.provideTokens(controller: controller);
      // `rejectInvalidEdits(true); return;` (`documentSemanticTokens.ts:
      // 331-343`): the provider-order loop stops at the invalid delta; a later
      // provider's full result is not used.
      expect(rejected, isNull);
      expect(service.lastProvider, isNull);
      expect(service.lastResultId, isNull);
      // Both providers are in the top group, so both are asked in parallel
      // (`Promise.all`, `getSemanticTokens.ts:49`); only the delta provider gets
      // the previous resultId.
      expect(first.calls, 2);
      expect(later.calls, 2);
      expect(first.lastResultId, 'r1');
      expect(later.lastResultId, isNull);
      // The previous response (`r1`) and the invalid edits' own resultId (`r2`)
      // are both released. The later provider's resultId is untouched (its
      // result was never accepted).
      expect(first.released, <String?>['r1', 'r2']);
      expect(later.released, isEmpty);
      // `requestFullRefresh` (`documentSemanticTokens.ts:335-341`): the render
      // driver must clear its tokens and `schedule(0)`. Consuming resets it.
      expect(service.consumeInvalidDeltaRefresh(), isTrue);
      expect(service.consumeInvalidDeltaRefresh(), isFalse);
    });

    test('a fresh request resets an unread invalid-delta refresh flag',
        () async {
      final _Full provider = _Full(<Object?>[
        const SemanticTokens(
          resultId: 'r1',
          rawData: <int>[0, 0, 1, 2, 0],
          data: <SemanticToken>[],
        ),
        const SemanticTokensEdits(
          resultId: 'r2',
          edits: <SemanticTokensEdit>[
            SemanticTokensEdit(start: 999, deleteCount: 1),
          ],
        ),
        const SemanticTokens(
          resultId: 'r3',
          rawData: <int>[0, 0, 1, 2, 0],
          data: <SemanticToken>[],
        ),
      ]);
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      expect(
        (await service.provideTokens(controller: controller))!.resultId,
        'r1',
      );
      expect(await service.provideTokens(controller: controller), isNull);
      // The flag is left unread (no driver consumed it, as if the caller
      // discarded the request). A new request starts from a clean slate and
      // asks for full tokens because `rejectInvalidEdits` cleared the handshake.
      final SemanticTokens? refreshed =
          await service.provideTokens(controller: controller);
      expect(refreshed!.resultId, 'r3');
      expect(provider.lastResultId, isNull);
      expect(service.consumeInvalidDeltaRefresh(), isFalse);
      expect(provider.released, <String?>['r1', 'r2']);
    });

    test('a full replacement response disposes the previous response', () async {
      final _Full provider = _Full(<Object?>[
        const SemanticTokens(
          resultId: 'r1',
          rawData: <int>[0, 0, 1, 2, 0],
          data: <SemanticToken>[],
        ),
        const SemanticTokens(
          resultId: 'r2',
          rawData: <int>[0, 0, 5, 2, 0],
          data: <SemanticToken>[],
        ),
      ]);
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final SemanticTokens? first =
          await service.provideTokens(controller: controller);
      expect(first!.resultId, 'r1');
      expect(provider.released, isEmpty);

      final SemanticTokens? second =
          await service.provideTokens(controller: controller);
      expect(second!.resultId, 'r2');
      // `SemanticTokensResponse.dispose()` -> `releaseDocumentSemanticTokens`
      // (`documentSemanticTokens.ts:312-315,441-443`).
      expect(provider.released, <String?>['r1']);
      service.releaseLastResult();
      expect(provider.released, <String?>['r1', 'r2']);
      expect(service.lastResultId, isNull);
    });

    test('a delta from a different provider is ignored', () async {
      final _Full first = _Full(<Object?>[
        const SemanticTokens(data: <SemanticToken>[], resultId: 'r1', rawData: <int>[0, 0, 1, 2, 0]),
      ]);
      final _Full second = _Full(<Object?>[
        const SemanticTokensEdits(
          edits: <SemanticTokensEdit>[SemanticTokensEdit(start: 0, deleteCount: 0)],
        ),
      ]);
      final SemanticTokensService service = SemanticTokensService();
      // Same priority => same group. `second` is the later registration, so
      // upstream's tie-break orders it first; its delta is ignored because it
      // is not the last provider, then `first` returns full tokens.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: first,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: second,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final SemanticTokens? result =
          await service.provideTokens(controller: controller);
      expect(result!.resultId, 'r1');
      // `second` was asked in the same group but its delta was not used.
      expect(second.calls, 1);
    });

    test('same score: the later-registered provider is ordered first and its '
        'tokens win', () async {
      final _Full early = _Full(<Object?>[
        const SemanticTokens(
          data: <SemanticToken>[],
          resultId: 'r-early',
          rawData: <int>[0, 0, 1, 2, 0],
        ),
      ]);
      final _Full late = _Full(<Object?>[
        const SemanticTokens(
          data: <SemanticToken>[],
          resultId: 'r-late',
          rawData: <int>[0, 0, 2, 2, 0],
        ),
      ]);
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: early,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: late,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final SemanticTokens? result =
          await service.provideTokens(controller: controller);
      expect(result!.resultId, 'r-late');
      expect(service.lastProvider, same(late));
      // Both providers of the group are asked in parallel.
      expect(early.calls, 1);
      expect(late.calls, 1);
    });

    test('a higher priority still outranks a later registration; the lower '
        'group is not asked', () async {
      final _Full high = _Full(<Object?>[
        const SemanticTokens(
          data: <SemanticToken>[],
          resultId: 'r-high',
          rawData: <int>[0, 0, 1, 2, 0],
        ),
      ]);
      final _Full low = _Full(<Object?>[
        const SemanticTokens(
          data: <SemanticToken>[],
          resultId: 'r-low',
          rawData: <int>[0, 0, 2, 2, 0],
        ),
      ]);
      final SemanticTokensService service = SemanticTokensService();
      // The high-priority provider is registered first; the later registration
      // is in a lower group and must not preempt it.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: high,
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: low,
        priority: 1,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final SemanticTokens? result =
          await service.provideTokens(controller: controller);
      expect(result!.resultId, 'r-high');
      expect(high.calls, 1);
      expect(low.calls, 0);
    });

    test('a token result ordered before a later error wins in the same group',
        () async {
      final _Full provider = _Full(<Object?>[
        const SemanticTokens(data: <SemanticToken>[], resultId: 'r1', rawData: <int>[0, 0, 1, 2, 0]),
      ]);
      final SemanticTokensService service = SemanticTokensService();
      // `provider` is registered later, so upstream's tie-break orders it
      // before the throwing provider. The loop returns its tokens before it
      // reaches the later error.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Throwing('later error in provider order'),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final SemanticTokens? result =
          await service.provideTokens(controller: controller);
      expect(result!.resultId, 'r1');
    });

    test('an earlier error in provider order is thrown even when a later '
        'provider returned tokens', () async {
      final _Full provider = _Full(<Object?>[
        const SemanticTokens(
          data: <SemanticToken>[],
          resultId: 'r1',
          rawData: <int>[0, 0, 1, 2, 0],
        ),
      ]);
      final SemanticTokensService service = SemanticTokensService();
      // Both have the same priority. The later registration is ordered first,
      // so its error is the first `result.error` the upstream loop sees; the
      // earlier-registered provider's tokens (returned in parallel) must not
      // mask it.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Throwing('provider-order error'),
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      await expectLater(
        service.provideTokens(controller: controller),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            'provider-order error',
          ),
        ),
      );
      // The provider that returned tokens was still asked (same group).
      expect(provider.calls, 1);
      // No token response was accepted before the error was thrown.
      expect(service.lastResultId, isNull);
    });

    test('the first error in provider order wins, not the first registered',
        () async {
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Throwing('registered first, ordered second'),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Throwing('registered later, ordered first'),
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      await expectLater(
        service.provideTokens(controller: controller),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            'registered later, ordered first',
          ),
        ),
      );
    });

    test('an error is rethrown when nobody produced tokens', () async {
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Null(),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Throwing(),
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      await expectLater(
        service.provideTokens(controller: controller),
        throwsA(isA<StateError>()),
      );
    });

    test('a pre-cancelled token is forwarded to every provider and the service '
        'neither skips providers nor discards their results', () async {
      // `getDocumentSemanticTokens` (`getSemanticTokens.ts:45-83`) has no
      // cancellation gate: the token is only forwarded to the providers (:53)
      // and every result is visited. Honouring it is the provider's job; the
      // caller (`ModelSemanticColoring`) drops stale results.
      final SemanticTokensService service = SemanticTokensService();
      final CancellationTokenSource cancelled = CancellationTokenSource()
        ..cancel();
      final List<CancellationToken> seenTokens = <CancellationToken>[];
      final _Full nullProvider = _Full(<Object?>[null])
        ..onCall = seenTokens.add;
      final _Full tokenProvider = _Full(<Object?>[
        const SemanticTokens(
          data: <SemanticToken>[],
          resultId: 'r-cancelled',
          rawData: <int>[0, 0, 1, 2, 0],
        ),
      ])..onCall = seenTokens.add;
      // Same priority: the later registration is `providers[0]`; both are asked.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: nullProvider,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: tokenProvider,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final SemanticTokens? result = await service.provideTokens(
        controller: controller,
        token: cancelled.token,
      );
      expect(result, isNotNull);
      expect(result!.resultId, 'r-cancelled');
      expect(service.lastProvider, same(tokenProvider));
      expect(service.lastResultId, 'r-cancelled');
      expect(nullProvider.calls, 1);
      expect(tokenProvider.calls, 1);
      expect(seenTokens, hasLength(2));
      for (final CancellationToken token in seenTokens) {
        expect(identical(token, cancelled.token), isTrue);
      }
    });

    test('a token cancelled while the group is running does not stop other '
        'providers or drop the result', () async {
      final SemanticTokensService service = SemanticTokensService();
      final CancellationTokenSource source = CancellationTokenSource();
      final _Full fallback = _Full(<Object?>[
        const SemanticTokens(
          data: <SemanticToken>[],
          resultId: 'r-fallback',
          rawData: <int>[0, 0, 1, 2, 0],
        ),
      ]);
      final _Full cancelling = _Full(<Object?>[
        const SemanticTokens(
          data: <SemanticToken>[],
          resultId: 'r-cancelling',
          rawData: <int>[0, 0, 2, 2, 0],
        ),
      ])..onCall = (CancellationToken token) => source.cancel();
      // Register the cancelling provider second so it is ordered first: it
      // cancels the token while answering and its result must still win.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: fallback,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: cancelling,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final SemanticTokens? result = await service.provideTokens(
        controller: controller,
        token: source.token,
      );
      expect(result, isNotNull);
      expect(result!.resultId, 'r-cancelling');
      expect(service.lastProvider, same(cancelling));
      expect(service.lastResultId, 'r-cancelling');
      // The other provider of the top group was still invoked.
      expect(fallback.calls, 1);
      expect(cancelling.calls, 1);
      expect(source.isCancelled, isTrue);
    });

    test('results that are neither SemanticTokens nor SemanticTokensEdits are '
        'normalized to null (`getSemanticTokens.ts:59-61`)', () async {
      final SemanticTokensService service = SemanticTokensService();
      final _Full garbage = _Full(<Object?>[
        // Not a token set and not an edits list: upstream's `isSemanticTokens`
        // / `isSemanticTokensEdits` checks both fail and the result becomes
        // null. A map with a `data` key is not duck-typed into tokens.
        <String, Object?>{'data': <int>[0, 0, 1, 2, 0]},
        'not-tokens',
      ]);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: garbage,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      expect(await service.provideTokens(controller: controller), isNull);
      expect(service.lastProvider, isNull);
      expect(service.lastResultId, isNull);
      expect(await service.provideTokens(controller: controller), isNull);
      expect(service.lastProvider, isNull);
      expect(garbage.calls, 2);
    });

    test('an unknown result from an earlier provider is skipped in favour of a '
        'later provider\'s tokens', () async {
      final SemanticTokensService service = SemanticTokensService();
      final _Full winner = _Full(<Object?>[
        const SemanticTokens(
          data: <SemanticToken>[],
          resultId: 'r-winner',
          rawData: <int>[0, 0, 1, 2, 0],
        ),
      ]);
      final _Full garbage = _Full(<Object?>[42]);
      // Same priority: `garbage` (registered second) is `providers[0]`. Its
      // result is normalized to null, so the loop reaches `winner`.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: winner,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: garbage,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      final SemanticTokens? result =
          await service.provideTokens(controller: controller);
      expect(result!.resultId, 'r-winner');
      expect(service.lastProvider, same(winner));
      expect(garbage.calls, 1);
      expect(winner.calls, 1);
    });

    test('a provider that threw still wins over an unknown result from an '
        'earlier provider', () async {
      final SemanticTokensService service = SemanticTokensService();
      final _Full garbage = _Full(<Object?>[<String, Object?>{}]);
      // `garbage` (registered first) is ordered second; the throwing provider
      // (registered later) is ordered first. Its error is thrown before the
      // unknown result is even visited.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: garbage,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Throwing('error before unknown result'),
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      await expectLater(
        service.provideTokens(controller: controller),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            'error before unknown result',
          ),
        ),
      );
      expect(garbage.calls, 1);
    });

    test('releaseLastResult calls releaseDocumentSemanticTokens', () async {
      final _Full provider = _Full(<Object?>[
        const SemanticTokens(
          data: <SemanticToken>[],
          resultId: 'r7',
          rawData: <int>[0, 0, 1, 2, 0],
        ),
      ]);
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = _controller();
      addTearDown(controller.dispose);
      await service.provideTokens(controller: controller);
      service.releaseLastResult();
      expect(provider.released, <String?>['r7']);
      expect(service.lastResultId, isNull);
    });
  });

  group('per-model _currentDocumentResponse '
      '(documentSemanticTokens.ts:216-222)', () {
    // Upstream every model owns its own `ModelSemanticColoring` and therefore
    // its own `_currentDocumentResponse` (provider + resultId + raw data).
    // The port's service is shared by every driver, so one model's response
    // must never become another model's delta handshake or be released by
    // another model's clear/dispose.
    SemanticTokens _full(String resultId) => SemanticTokens(
      data: const <SemanticToken>[],
      resultId: resultId,
      rawData: const <int>[0, 0, 1, 2, 0],
    );

    test('two models keep independent delta handshakes and result ids', () async {
      final _Full dartProvider = _Full(<Object?>[
        _full('d1'),
        const SemanticTokensEdits(
          resultId: 'd2',
          edits: <SemanticTokensEdit>[
            SemanticTokensEdit(start: 2, deleteCount: 1, data: <int>[5]),
          ],
        ),
        _full('d3'),
      ]);
      final _Full pythonProvider = _Full(<Object?>[
        _full('p1'),
        const SemanticTokensEdits(
          resultId: 'p2',
          edits: <SemanticTokensEdit>[
            SemanticTokensEdit(start: 2, deleteCount: 1, data: <int>[9]),
          ],
        ),
        _full('p3'),
      ]);
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: dartProvider,
      );
      service.registry.register(
        selector: const LanguageSelector.language('python'),
        provider: pythonProvider,
      );
      final MonacoEditorController dart = MonacoEditorController(
        text: 'class A {}',
        languageId: 'dart',
      );
      final MonacoEditorController python = MonacoEditorController(
        text: 'x = 1',
        languageId: 'python',
      );
      addTearDown(dart.dispose);
      addTearDown(python.dispose);

      final SemanticTokens? dartFirst = await service.provideTokens(
        controller: dart,
      );
      expect(dartFirst!.resultId, 'd1');
      // The answering provider's legend is attached to the result (per
      // provider styling input, `getStyling(provider)` upstream).
      expect(dartFirst.legend, same(_legend));
      expect(dartProvider.lastResultId, isNull);

      final SemanticTokens? pythonFirst = await service.provideTokens(
        controller: python,
      );
      expect(pythonFirst!.resultId, 'p1');
      expect(pythonProvider.lastResultId, isNull);

      // Dart's delta request must carry dart's resultId, not python's.
      final SemanticTokens? dartSecond = await service.provideTokens(
        controller: dart,
      );
      expect(dartProvider.lastResultId, 'd1');
      expect(dartSecond!.resultId, 'd2');
      expect(pythonProvider.lastResultId, isNull);

      // Python's delta request must carry python's resultId, not the more
      // recently installed dart one.
      final SemanticTokens? pythonSecond = await service.provideTokens(
        controller: python,
      );
      expect(pythonProvider.lastResultId, 'p1');
      expect(pythonSecond!.resultId, 'p2');
      expect(service.resultIdFor(dart.model), 'd2');
      expect(service.resultIdFor(python.model), 'p2');
      expect(service.providerFor(dart.model), same(dartProvider));
      expect(service.providerFor(python.model), same(pythonProvider));
      expect(service.hasResponseFor(dart.model), isTrue);
      expect(service.hasResponseFor(python.model), isTrue);

      // Releasing dart's response leaves python's handshake untouched.
      service.releaseLastResultFor(dart.model);
      expect(dartProvider.released, <String?>['d1', 'd2']);
      // Python's `p1` was already disposed when its delta `p2` was installed.
      expect(pythonProvider.released, <String?>['p1']);
      expect(service.hasResponseFor(dart.model), isFalse);
      expect(service.resultIdFor(python.model), 'p2');

      // Python's next request still gets its previous resultId (`p2`).
      await service.provideTokens(controller: python);
      expect(pythonProvider.lastResultId, 'p2');
      expect(service.resultIdFor(python.model), 'p3');

      // Dart, with no held response left, gets no lastResultId and its next
      // full response re-installs the handshake (no release of p2).
      await service.provideTokens(controller: dart);
      expect(dartProvider.lastResultId, isNull);
      expect(service.resultIdFor(dart.model), 'd3');
      expect(pythonProvider.released, <String?>['p1', 'p2']);

      service.releaseAllResults();
      expect(dartProvider.released, <String?>['d1', 'd2', 'd3']);
      expect(pythonProvider.released, <String?>['p1', 'p2', 'p3']);
      expect(service.hasResponseFor(dart.model), isFalse);
      expect(service.hasResponseFor(python.model), isFalse);
      expect(service.lastProvider, isNull);
      expect(service.lastResultId, isNull);
    });

    test('the compatibility getters and releaseLastResult act on the last '
        'installed response only', () async {
      final _Full dartProvider = _Full(<Object?>[_full('d1')]);
      final _Full pythonProvider = _Full(<Object?>[_full('p1')]);
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: dartProvider,
      );
      service.registry.register(
        selector: const LanguageSelector.language('python'),
        provider: pythonProvider,
      );
      final MonacoEditorController dart = MonacoEditorController(
        text: 'class A {}',
        languageId: 'dart',
      );
      final MonacoEditorController python = MonacoEditorController(
        text: 'x = 1',
        languageId: 'python',
      );
      addTearDown(dart.dispose);
      addTearDown(python.dispose);
      await service.provideTokens(controller: dart);
      await service.provideTokens(controller: python);
      expect(service.lastProvider, same(pythonProvider));
      expect(service.lastResultId, 'p1');
      // The no-argument release targets the last installed response (python);
      // dart's handshake survives.
      service.releaseLastResult();
      expect(pythonProvider.released, <String?>['p1']);
      expect(dartProvider.released, isEmpty);
      expect(service.resultIdFor(dart.model), 'd1');
      expect(service.lastProvider, isNull);
    });

    test('an invalid dart delta flags only dart for a full refresh and '
        'leaves python intact', () async {
      final _Full dartProvider = _Full(<Object?>[
        _full('d1'),
        const SemanticTokensEdits(
          resultId: 'd2',
          edits: <SemanticTokensEdit>[
            SemanticTokensEdit(start: 999, deleteCount: 1),
          ],
        ),
        _full('d3'),
      ]);
      final _Full pythonProvider = _Full(<Object?>[_full('p1')]);
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: dartProvider,
      );
      service.registry.register(
        selector: const LanguageSelector.language('python'),
        provider: pythonProvider,
      );
      final MonacoEditorController dart = MonacoEditorController(
        text: 'class A {}',
        languageId: 'dart',
      );
      final MonacoEditorController python = MonacoEditorController(
        text: 'x = 1',
        languageId: 'python',
      );
      addTearDown(dart.dispose);
      addTearDown(python.dispose);
      await service.provideTokens(controller: dart);
      await service.provideTokens(controller: python);

      expect(await service.provideTokens(controller: dart), isNull);
      // `rejectInvalidEdits(true)` disposed dart's previous response and
      // released the invalid edit's own resultId.
      expect(dartProvider.released, <String?>['d1', 'd2']);
      // Only dart asked for a full refresh; python's handshake is intact.
      expect(service.consumeInvalidDeltaRefresh(python.model), isFalse);
      expect(service.hasResponseFor(python.model), isTrue);
      expect(service.resultIdFor(python.model), 'p1');
      expect(service.consumeInvalidDeltaRefresh(dart.model), isTrue);
      expect(service.consumeInvalidDeltaRefresh(dart.model), isFalse);
      // The no-argument compatibility accessor reads the most recent request's
      // model (dart), whose flag was already consumed.
      expect(service.consumeInvalidDeltaRefresh(), isFalse);
      // The last installed response is still python's; dart's invalid delta
      // disposed only dart's response.
      expect(service.lastProvider, same(pythonProvider));
      expect(service.lastResultId, 'p1');

      // Disposing a model's driver (`releaseLastResultFor`) also drops its
      // pending invalid-delta refresh flag and nothing else.
      await service.provideTokens(controller: dart);
      expect(service.lastResultId, 'd3');
      expect(dartProvider.lastResultId, isNull);
      expect(service.resultIdFor(dart.model), 'd3');
      expect(service.resultIdFor(python.model), 'p1');
      service.releaseAllResults();
      expect(dartProvider.released, <String?>['d1', 'd2', 'd3']);
      expect(pythonProvider.released, <String?>['p1']);
    });
  });
}
