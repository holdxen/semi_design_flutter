// Upstream-derived tests for provider/registry `onDidChange` consumption by the
// document-wide semantic-token driver.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/semanticTokens/browser/documentSemanticTokens.ts`
//    - `DocumentSemanticTokensFeature` constructor `bindProviderChangeListeners`
//      (`:77-86`): every provider's `onDidChange` is subscribed and forwarded to
//      `watcher.handleProviderDidChange(p)`;
//    - registry change (`:112-118`): rebind the provider listeners, then
//      `watcher.handleRegistryChange()` for every watcher;
//    - `ModelSemanticColoring.handleRegistryChange` (`:195-198`):
//      `_updateRelevantProviders()` + schedule with the debounce delay;
//    - `handleProviderDidChange` (`:200-209`): ignore a provider that is not in
//      `_relevantProviders`; if a request is running only remember the change,
//      otherwise schedule immediately (`schedule(0)`);
//    - `_updateRelevantProviders` (`:212-214`): `provider.all(model)` — every
//      provider that matches the model language, not just the top priority
//      group;
//    - `ModelSemanticColoring.dispose` (`:217-238`): listeners go away with the
//      watcher.
//
// Dart target: `lib/src/monaco/language/semantic_tokens_rendering.dart`.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_token_styling.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens_rendering.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const SemanticTokensLegend _legend = SemanticTokensLegend(
  tokenTypes: <String>['class', 'variable'],
  tokenModifiers: <String>['declaration'],
);

/// Upstream `Event<void>` is `(listener) => IDisposable`; this is the manual
/// emitter behind a provider's `onDidChange`.
class _EventSource {
  final List<void Function()> listeners = <void Function()>[];
  int subscriptions = 0;
  int disposals = 0;

  int get activeListeners => listeners.length;

  MonacoDisposable subscribe(void Function() listener) {
    subscriptions++;
    listeners.add(listener);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      disposals++;
      listeners.remove(listener);
    };
  }

  void fire() {
    // Snapshot like upstream `EventEmitter`: a listener may dispose while the
    // event is being delivered.
    for (final void Function() listener in List<void Function()>.of(
      listeners,
    )) {
      listener();
    }
  }
}

/// A provider that can emit `onDidChange` (upstream's optional reload trigger).
class _EventProvider
    implements SemanticTokensProvider, SemanticTokensDeltaProvider {
  _EventProvider({this.response, this.emitsChange = true});

  @override
  SemanticTokensLegend get legend => _legend;

  final _EventSource emitter = _EventSource();
  final bool emitsChange;
  Future<SemanticTokens?> Function(Document model)? response;
  int calls = 0;
  final List<String?> lastResultIds = <String?>[];
  final List<String?> released = <String?>[];

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) {
    calls++;
    final Future<SemanticTokens?> Function(Document model)? current = response;
    if (current == null) return Future<SemanticTokens?>.value();
    return current(model);
  }

  @override
  Future<Object?> provideDocumentSemanticTokensWithResultId(
    Document model,
    String? lastResultId,
    CancellationToken token,
  ) {
    lastResultIds.add(lastResultId);
    return provideDocumentSemanticTokens(model, token);
  }

  @override
  void releaseDocumentSemanticTokens(String? resultId) =>
      released.add(resultId);

  @override
  MonacoDisposable Function(void Function() listener)? get onDidChange =>
      emitsChange ? emitter.subscribe : null;
}

/// 1:1: `RunOnceScheduler` with manual time so the tests are deterministic.
class _FakeScheduler implements SemanticTokensScheduler {
  _FakeScheduler(this._callback);

  final void Function() _callback;
  Duration? pendingDelay;

  @override
  bool get isScheduled => pendingDelay != null;

  @override
  void schedule(Duration delay) => pendingDelay = delay;

  @override
  void cancel() => pendingDelay = null;

  bool flush() {
    final Duration? pending = pendingDelay;
    pendingDelay = null;
    if (pending == null) return false;
    _callback();
    return true;
  }
}

SemanticTokens _classToken({int length = 5}) => SemanticTokens(
  data: <SemanticToken>[
    SemanticToken(line: 0, character: 0, length: length, tokenType: 'class'),
  ],
  rawData: <int>[0, 0, length, 0, 0],
);

SemanticTokenStyling _styling() => SemanticTokenStyling(
  legend: _legend,
  rules: <SemanticTokenStyleRule>[
    SemanticTokenStyleRule.fromColorEntry('class', 0xFF00FF00),
  ],
);

void main() {
  late TextModel model;
  late SemanticTokensService service;
  late _FakeScheduler fake;
  SemanticTokenRendering? driver;

  SemanticTokenRendering build() {
    driver = SemanticTokenRendering(
      service: service,
      model: model,
      languageId: 'dart',
      styling: _styling(),
      schedulerFactory: (void Function() callback) =>
          fake = _FakeScheduler(callback),
    );
    return driver!;
  }

  MonacoDisposable register(
    SemanticTokensProvider provider, {
    String language = 'dart',
    int priority = 0,
  }) => service.registry.register(
    selector: LanguageSelector.language(language),
    provider: provider,
    priority: priority,
  );

  setUp(() {
    model = TextModel.createFromString('class A {}', languageId: 'dart');
    service = SemanticTokensService();
  });

  tearDown(() {
    driver?.dispose();
    driver = null;
    model.dispose();
  });

  test('a provider onDidChange schedules an immediate refetch', () async {
    // `bindProviderChangeListeners` subscribes the provider (`:81`) and
    // `handleProviderDidChange` schedules(0) when no request is running (`:200-209`).
    final _EventProvider provider = _EventProvider(
      response: (Document _) async => _classToken(length: 1),
    );
    register(provider);
    final SemanticTokenRendering active = build();
    // Constructing the watcher binds, but does not schedule on its own (the
    // widget issues the initial `schedule(0)` explicitly).
    expect(provider.emitter.subscriptions, 1);
    expect(provider.emitter.activeListeners, 1);
    expect(active.isScheduled, isFalse);

    provider.emitter.fire();
    expect(active.isScheduled, isTrue);
    expect(fake.pendingDelay, Duration.zero, reason: 'schedule(0)');
    expect(fake.flush(), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(provider.calls, 1);
    expect(active.hasSomeSemanticTokens, isTrue);
  });

  test('a provider event during a request refetches when the request finishes', () async {
    // `handleProviderDidChange` sets `_providersChangedDuringRequest` while a
    // request is in flight; `rescheduleIfNeeded` schedules the debounced retry
    // once the response lands.
    final Completer<SemanticTokens?> gate = Completer<SemanticTokens?>();
    final _EventProvider provider = _EventProvider(
      response: (Document _) => gate.future,
    );
    register(provider);
    final SemanticTokenRendering active = build();

    final Future<void> request = active.requestTokens();
    expect(active.hasPendingRequest, isTrue);
    provider.emitter.fire();
    // No immediate schedule while the first request is still running.
    expect(active.isScheduled, isFalse);
    expect(fake.pendingDelay, isNull);

    gate.complete(_classToken(length: 2));
    await request;
    expect(active.currentResponse?.data.single.length, 2);
    expect(active.isScheduled, isTrue);
    expect(
      fake.pendingDelay,
      kSemanticTokensRequestMinDelay,
      reason: 'rescheduleIfNeeded uses the debounce delay',
    );
    expect(fake.flush(), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(provider.calls, 2);
  });

  test('an event from a provider registered for another language is ignored', () async {
    // `_relevantProviders = new Set(this._provider.all(this._model))` (`:213`);
    // `handleProviderDidChange` returns early for a provider outside the set.
    final _EventProvider dart = _EventProvider(
      response: (Document _) async => _classToken(),
    );
    final _EventProvider python = _EventProvider(
      response: (Document _) async => _classToken(),
    );
    register(dart);
    register(python, language: 'python');
    final SemanticTokenRendering active = build();

    expect(dart.emitter.activeListeners, 1);
    expect(
      python.emitter.activeListeners,
      0,
      reason: 'a provider for another language is not bound',
    );
    python.emitter.fire();
    expect(active.isScheduled, isFalse);
    expect(fake.pendingDelay, isNull);
  });

  test('every provider matching the language is relevant, across priority groups', () async {
    // `provider.all(model)` returns all matching providers, so a lower-priority
    // provider's reload event still refetches even though it never answers
    // `getDocumentSemanticTokens` (`orderedGroups(model)[0]`).
    final _EventProvider high = _EventProvider(
      response: (Document _) async => _classToken(length: 5),
    );
    final _EventProvider low = _EventProvider(
      response: (Document _) async => _classToken(length: 1),
    );
    register(high, priority: 10);
    register(low, priority: 1);
    final SemanticTokenRendering active = build();

    expect(low.emitter.activeListeners, 1);
    low.emitter.fire();
    expect(fake.pendingDelay, Duration.zero);
    expect(fake.flush(), isTrue);
    await Future<void>.delayed(Duration.zero);
    // The high-priority provider is the one asked ...
    expect(high.calls, 1);
    expect(low.calls, 0);
    // ... and its response is applied.
    expect(active.lineTokensFor(1).single.endCharacter, 5);
  });

  test('a registry change re-evaluates and re-binds provider listeners', () async {
    // Registry `onDidChange` -> rebind + `handleRegistryChange()` (`:112-118`):
    // update relevant providers and schedule with the debounce delay.
    final _EventProvider first = _EventProvider(
      response: (Document _) async => _classToken(),
    );
    final MonacoDisposable firstRegistration = register(first);
    final SemanticTokenRendering active = build();
    await active.requestTokens();
    expect(first.calls, 1);

    // Registering a second provider fires the registry event: schedule(debounce).
    final _EventProvider second = _EventProvider(
      response: (Document _) async => _classToken(),
    );
    final MonacoDisposable secondRegistration = register(second);
    expect(active.isScheduled, isTrue);
    expect(fake.pendingDelay, kSemanticTokensRequestMinDelay);
    expect(second.emitter.subscriptions, 1);
    expect(first.emitter.activeListeners, 1);

    // Both providers now have bound listeners.
    expect(second.emitter.activeListeners, 1);
    fake.cancel();

    // A new provider's event is consumed ...
    second.emitter.fire();
    expect(fake.pendingDelay, Duration.zero);
    fake.cancel();

    // ... and removing its registration unsubscribes it (`DisposableStore.clear`).
    secondRegistration();
    expect(second.emitter.activeListeners, 0);
    expect(active.isScheduled, isTrue);
    expect(fake.pendingDelay, kSemanticTokensRequestMinDelay);
    fake.cancel();
    second.emitter.fire();
    expect(active.isScheduled, isFalse);

    // The remaining provider is still bound.
    first.emitter.fire();
    expect(fake.pendingDelay, Duration.zero);
    fake.cancel();

    firstRegistration();
    expect(first.emitter.activeListeners, 0);
  });

  test('dispose unsubscribes from provider and registry events', () async {
    final _EventProvider provider = _EventProvider(
      response: (Document _) async => _classToken(),
    );
    register(provider);
    final SemanticTokenRendering active = build();
    expect(provider.emitter.activeListeners, 1);
    active.dispose();
    driver = null;

    expect(provider.emitter.activeListeners, 0);
    expect(provider.emitter.disposals, 1);
    provider.emitter.fire();
    expect(fake.pendingDelay, isNull);

    // A registry change after dispose must not re-arm the disposed scheduler.
    register(_EventProvider(response: (Document _) async => _classToken()));
    expect(fake.pendingDelay, isNull);
  });

  test(
    'a provider without onDidChange is left unbound and still answers',
    () async {
      // `typeof p.onDidChange === 'function'` is checked before subscribing.
      final _EventProvider silent = _EventProvider(
        response: (Document _) async => _classToken(),
        emitsChange: false,
      );
      register(silent);
      final SemanticTokenRendering active = build();
      expect(silent.emitter.subscriptions, 0);
      expect(active.isScheduled, isFalse);
      await active.requestTokens();
      expect(active.hasCompleteSemanticTokens, isTrue);
    },
  );
}
