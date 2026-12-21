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
  final List<String?> released = <String?>[];

  @override
  SemanticTokensLegend get legend => _legend;

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async => _responses[calls++] as SemanticTokens?;

  @override
  Future<Object?> provideDocumentSemanticTokensWithResultId(
    Document model,
    String? lastResultId,
    CancellationToken token,
  ) async {
    this.lastResultId = lastResultId;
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
}
