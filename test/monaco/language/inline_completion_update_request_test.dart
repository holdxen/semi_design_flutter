// Upstream-derived tests for `UpdateRequest.satisfies` and for the cached
// explicit trigger path (VS Code `bfbf12b35b9`, 1.148.0,
// `src/vs/editor/contrib/inlineCompletions/browser/model/inlineCompletionsSource.ts`):
//
//   * `:170-174`:
//
//     ```ts
//     if (this._updateOperation.value?.request.satisfies(request)) {
//         return this._updateOperation.value.promise;
//     } else if (target?.request?.satisfies(request)) {
//         return Promise.resolve(true);
//     }
//     ```
//
//   * `:563-584`:
//
//     ```ts
//     public satisfies(other: UpdateRequest): boolean {
//         return this.position.equals(other.position)
//             && equalsIfDefined(this.context.selectedSuggestionInfo, other.context.selectedSuggestionInfo, thisEqualsC())
//             && (other.context.triggerKind === InlineCompletionTriggerKind.Automatic
//                 || this.context.triggerKind === InlineCompletionTriggerKind.Explicit)
//             && this.versionId === other.versionId
//             && isSubset(other.providers, this.providers);
//     }
//     ```
//
//   * `model/inlineCompletionsModel.ts:873-887` (`_deltaSelectedInlineCompletionIndex`)
//     is the existing cycling path that already checks this cache; hover /
//     always-toolbar `model.triggerExplicitly()` (`inlineCompletionsModel.ts:
//     507-509`) goes through the same `fetch`, so a cached explicit list at
//     the same position/version answers an explicit trigger without a provider
//     call and the selected candidate id is preserved.
//
// The port's `InlineCompletionContext` does not carry `selectedSuggestionInfo`
// (no suggest-widget inline completion request exists in the port), so the
// four modelled conditions are tested here.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

class _CountingProvider implements InlineCompletionProvider {
  _CountingProvider(this.items);

  final List<MonacoInlineCompletion> items;
  int calls = 0;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return InlineCompletionList(items: items);
  }
}

InlineCompletionUpdateRequest _request({
  Position position = const Position(1, 4),
  InlineCompletionTriggerKind triggerKind =
      InlineCompletionTriggerKind.automatic,
  int versionId = 2,
  Set<InlineCompletionProvider> providers = const <InlineCompletionProvider>{},
}) => InlineCompletionUpdateRequest(
  position: position,
  context: InlineCompletionContext(triggerKind: triggerKind),
  versionId: versionId,
  providers: providers,
);

void main() {
  group('InlineCompletionUpdateRequest.satisfies (UpdateRequest.satisfies)', () {
    final _CountingProvider a = _CountingProvider(
      const <MonacoInlineCompletion>[],
    );
    final _CountingProvider b = _CountingProvider(
      const <MonacoInlineCompletion>[],
    );

    test('identical requests satisfy each other', () {
      final InlineCompletionUpdateRequest automatic = _request();
      final InlineCompletionUpdateRequest explicit = _request(
        triggerKind: InlineCompletionTriggerKind.explicit,
      );
      expect(automatic.satisfies(_request()), isTrue);
      expect(
        explicit.satisfies(
          _request(triggerKind: InlineCompletionTriggerKind.explicit),
        ),
        isTrue,
      );
      expect(explicit.isExplicitRequest, isTrue);
      expect(automatic.isExplicitRequest, isFalse);
    });

    test('a cached automatic request only answers an automatic request', () {
      final InlineCompletionUpdateRequest cachedAutomatic = _request();
      final InlineCompletionUpdateRequest incomingAutomatic = _request();
      final InlineCompletionUpdateRequest incomingExplicit = _request(
        triggerKind: InlineCompletionTriggerKind.explicit,
      );
      expect(cachedAutomatic.satisfies(incomingAutomatic), isTrue);
      // `this.context.triggerKind === Explicit` is false for the cached
      // automatic request and the incoming request is not Automatic.
      expect(cachedAutomatic.satisfies(incomingExplicit), isFalse);
    });

    test('a cached explicit request answers both automatic and explicit '
        'requests', () {
      final InlineCompletionUpdateRequest cachedExplicit = _request(
        triggerKind: InlineCompletionTriggerKind.explicit,
      );
      expect(
        cachedExplicit.satisfies(
          _request(triggerKind: InlineCompletionTriggerKind.explicit),
        ),
        isTrue,
      );
      expect(cachedExplicit.satisfies(_request()), isTrue);
    });

    test('a different position or model version never satisfies', () {
      final InlineCompletionUpdateRequest cached = _request(
        triggerKind: InlineCompletionTriggerKind.explicit,
      );
      expect(
        cached.satisfies(
          _request(
            position: const Position(1, 5),
            triggerKind: InlineCompletionTriggerKind.explicit,
          ),
        ),
        isFalse,
      );
      expect(
        cached.satisfies(
          _request(
            versionId: 3,
            triggerKind: InlineCompletionTriggerKind.explicit,
          ),
        ),
        isFalse,
      );
    });

    test('providers: new request set must be a subset of the cached set', () {
      final InlineCompletionUpdateRequest cachedA = _request(
        triggerKind: InlineCompletionTriggerKind.explicit,
        providers: <InlineCompletionProvider>{a},
      );
      // isSubset(other.providers, this.providers) = incoming ⊆ cached: cached
      // {A} answers a new request over {A} and over {} (which needs no
      // provider).
      expect(
        cachedA.satisfies(
          _request(
            triggerKind: InlineCompletionTriggerKind.explicit,
            providers: <InlineCompletionProvider>{a},
          ),
        ),
        isTrue,
      );
      expect(
        cachedA.satisfies(
          _request(
            triggerKind: InlineCompletionTriggerKind.explicit,
            providers: const <InlineCompletionProvider>{},
          ),
        ),
        isTrue,
      );
      // Cached {A} cannot answer a request over {A, B}: B is not in the cached
      // response's provider set.
      expect(
        cachedA.satisfies(
          _request(
            triggerKind: InlineCompletionTriggerKind.explicit,
            providers: <InlineCompletionProvider>{a, b},
          ),
        ),
        isFalse,
      );
      // Cached {A, B} answers a request over {A}: the new request's providers
      // are a subset of the cached set.
      final InlineCompletionUpdateRequest cachedAB = _request(
        triggerKind: InlineCompletionTriggerKind.explicit,
        providers: <InlineCompletionProvider>{a, b},
      );
      expect(
        cachedAB.satisfies(
          _request(
            triggerKind: InlineCompletionTriggerKind.explicit,
            providers: <InlineCompletionProvider>{a},
          ),
        ),
        isTrue,
      );
      // Disjoint provider sets never satisfy.
      expect(
        cachedA.satisfies(
          _request(
            triggerKind: InlineCompletionTriggerKind.explicit,
            providers: <InlineCompletionProvider>{b},
          ),
        ),
        isFalse,
      );
      // An empty cached provider set only answers a request that needs no
      // provider.
      expect(
        _request(
          triggerKind: InlineCompletionTriggerKind.explicit,
          providers: const <InlineCompletionProvider>{},
        ).satisfies(
          _request(
            triggerKind: InlineCompletionTriggerKind.explicit,
            providers: <InlineCompletionProvider>{a},
          ),
        ),
        isFalse,
      );
    });

    test(
      'inlineCompletionRequestSatisfies treats a null cache as unsatisfied',
      () {
        final InlineCompletionUpdateRequest incoming = _request(
          triggerKind: InlineCompletionTriggerKind.explicit,
        );
        expect(inlineCompletionRequestSatisfies(null, incoming), isFalse);
        expect(inlineCompletionRequestSatisfies(incoming, incoming), isTrue);
      },
    );
  });

  group('cached explicit hover trigger (fetch satisfies behaviour)', () {
    test('a hover explicit trigger reuses a cached satisfying explicit list '
        'without refetching and keeps the selected candidate', () async {
      final _CountingProvider provider = _CountingProvider(
        const <MonacoInlineCompletion>[
          MonacoInlineCompletion(insertText: 'alpha'),
          MonacoInlineCompletion(insertText: 'beta'),
        ],
      );
      final InlineCompletionService service = InlineCompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a',
        languageId: 'dart',
      );
      const Position position = Position(1, 2);
      Set<InlineCompletionProvider> providers() =>
          service.registry.providersFor('dart').toSet();

      // 1. Automatic request: cached request is Automatic.
      InlineCompletionUpdateRequest cached = InlineCompletionUpdateRequest(
        position: position,
        context: const InlineCompletionContext(
          triggerKind: InlineCompletionTriggerKind.automatic,
        ),
        versionId: controller.model.getVersionId(),
        providers: providers(),
      );
      InlineCompletionList? list = await service.provideCompletionsList(
        controller: controller,
        position: position,
        context: cached.context,
      );
      expect(provider.calls, 1);
      expect(list!.items.length, 2);
      int selectedIndex = 0;

      // 2. Hover `triggerExplicitly` while the cache holds an automatic
      // request: UpdateRequest.satisfies rejects it (an explicit request needs
      // a cached explicit request), so the provider is queried again and the
      // fresh list starts at its first candidate.
      InlineCompletionUpdateRequest incoming = InlineCompletionUpdateRequest(
        position: position,
        context: const InlineCompletionContext(
          triggerKind: InlineCompletionTriggerKind.explicit,
        ),
        versionId: controller.model.getVersionId(),
        providers: providers(),
      );
      if (!inlineCompletionRequestSatisfies(cached, incoming)) {
        list = await service.provideCompletionsList(
          controller: controller,
          position: position,
          context: incoming.context,
        );
        selectedIndex = 0;
        cached = incoming;
      }
      expect(provider.calls, 2);
      expect(selectedIndex, 0);

      // 3. The user cycles to candidate 1. A second hover triggers
      // triggerExplicitly again; the cached explicit request satisfies the new
      // explicit request (same position, version and providers), so `fetch`
      // returns immediately: no provider call, no reset of selectedIndex.
      selectedIndex = 1;
      final InlineCompletionUpdateRequest hoverExplicit =
          InlineCompletionUpdateRequest(
            position: position,
            context: const InlineCompletionContext(
              triggerKind: InlineCompletionTriggerKind.explicit,
            ),
            versionId: controller.model.getVersionId(),
            providers: providers(),
          );
      if (!inlineCompletionRequestSatisfies(cached, hoverExplicit)) {
        list = await service.provideCompletionsList(
          controller: controller,
          position: position,
          context: hoverExplicit.context,
        );
        selectedIndex = 0;
        cached = hoverExplicit;
      }
      expect(provider.calls, 2);
      expect(selectedIndex, 1);
      expect(list!.items[selectedIndex].insertText, 'beta');

      // 4. An automatic request at the same position/version is also answered
      // by the cached explicit response: `other.triggerKind === Automatic`.
      final InlineCompletionUpdateRequest automaticAgain =
          InlineCompletionUpdateRequest(
            position: position,
            context: const InlineCompletionContext(
              triggerKind: InlineCompletionTriggerKind.automatic,
            ),
            versionId: controller.model.getVersionId(),
            providers: providers(),
          );
      expect(inlineCompletionRequestSatisfies(cached, automaticAgain), isTrue);

      // 5. After a document edit the version changes; the cached request no
      // longer satisfies, so the host refetches (and would reset the list).
      controller.model.setValue('ab');
      final InlineCompletionUpdateRequest afterTyping =
          InlineCompletionUpdateRequest(
            position: position,
            context: const InlineCompletionContext(
              triggerKind: InlineCompletionTriggerKind.explicit,
            ),
            versionId: controller.model.getVersionId(),
            providers: providers(),
          );
      expect(inlineCompletionRequestSatisfies(cached, afterTyping), isFalse);

      // 6. A provider-set change invalidates the cache the same way: the
      // cached providers {A} are not a subset of the new request over {B}.
      final _CountingProvider other = _CountingProvider(
        const <MonacoInlineCompletion>[],
      );
      final InlineCompletionUpdateRequest otherProviders =
          InlineCompletionUpdateRequest(
            position: position,
            context: const InlineCompletionContext(
              triggerKind: InlineCompletionTriggerKind.explicit,
            ),
            versionId: cached.versionId,
            providers: <InlineCompletionProvider>{other},
          );
      expect(inlineCompletionRequestSatisfies(cached, otherProviders), isFalse);

      controller.dispose();
    });
  });
}
