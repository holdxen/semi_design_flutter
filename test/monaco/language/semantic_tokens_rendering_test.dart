// Upstream-derived tests for the semantic-token render driver.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/semanticTokens/browser/documentSemanticTokens.ts`
//    (`ModelSemanticColoring`) — debounced refetch after content changes, at most
//    one in-flight request, pending changes collected mid-request, a stale
//    response (model version moved on) not applied, provider `onDidChange`
//    refetch, theme change clearing + refetching, `releaseDocumentSemanticTokens`
//    on dispose, "semantic tokens eats up all errors";
//  * `src/vs/editor/contrib/semanticTokens/browser/viewportSemanticTokens.ts`
//    (`_tokenizeViewportNow`) — "clear the tokens when semantic colouring is
//    disabled or the provider went away";
//  * `src/vs/editor/common/model/tokens/tokenizationTextModelPart.ts`
//    (`getLineTokens` = grammar + `addSparseTokens`).
//
// Dart target: `lib/src/monaco/language/semantic_tokens_rendering.dart`.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_token_styling.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens_rendering.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const SemanticTokensLegend _legend = SemanticTokensLegend(
  tokenTypes: <String>['class', 'variable'],
  tokenModifiers: <String>['declaration'],
);

/// A provider whose behaviour the test controls.
class _Provider implements SemanticTokensProvider {
  _Provider({this.response});

  @override
  SemanticTokensLegend get legend => _legend;
  Future<SemanticTokens?> Function(Document model)? response;
  int calls = 0;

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
}

/// A provider with its own legend (per-provider styling input).
class _LegendProvider implements SemanticTokensProvider {
  _LegendProvider(this.legend, this.response);

  @override
  final SemanticTokensLegend legend;
  final SemanticTokens? response;

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async => response;
}

/// A delta-capable provider (upstream's `lastResultId` handshake).
class _DeltaProvider
    implements SemanticTokensProvider, SemanticTokensDeltaProvider {
  _DeltaProvider({required this.first, required this.second, this.third});

  @override
  SemanticTokensLegend get legend => _legend;
  final SemanticTokens first;
  final Object? second;
  /// Optional third response; defaults to [second] when omitted.
  final Object? third;
  int calls = 0;
  final List<String?> lastResultIds = <String?>[];
  final List<String?> released = <String?>[];

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async => first;

  @override
  Future<Object?> provideDocumentSemanticTokensWithResultId(
    Document model,
    String? lastResultId,
    CancellationToken token,
  ) async {
    lastResultIds.add(lastResultId);
    calls++;
    return calls == 1 ? first : (calls == 2 ? second : (third ?? second));
  }

  @override
  void releaseDocumentSemanticTokens(String? resultId) =>
      released.add(resultId);

  @override
  MonacoDisposable Function(void Function() listener)? get onDidChange => null;
}

/// A delta-capable provider whose responses can be gated to simulate a slow
/// provider while the model changes.
class _GatedDeltaProvider
    implements SemanticTokensProvider, SemanticTokensDeltaProvider {
  _GatedDeltaProvider(this.responses);

  final List<Object?> responses;
  int calls = 0;
  Completer<Object?>? gate;
  final List<String?> lastResultIds = <String?>[];
  final List<String?> released = <String?>[];

  @override
  SemanticTokensLegend get legend => _legend;

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async => null;

  @override
  Future<Object?> provideDocumentSemanticTokensWithResultId(
    Document model,
    String? lastResultId,
    CancellationToken token,
  ) {
    lastResultIds.add(lastResultId);
    final int index = calls++;
    final Completer<Object?>? pendingGate = gate;
    if (index == 1 && pendingGate != null) return pendingGate.future;
    return Future<Object?>.value(responses[index]);
  }

  @override
  void releaseDocumentSemanticTokens(String? resultId) =>
      released.add(resultId);

  @override
  MonacoDisposable Function(void Function() listener)? get onDidChange => null;
}

/// 1:1: `RunOnceScheduler` with manual time so the tests are deterministic.
class _FakeScheduler implements SemanticTokensScheduler {
  _FakeScheduler(this._callback);

  final void Function() _callback;
  Duration? pendingDelay;

  @override
  bool get isScheduled => pendingDelay != null;

  Duration? get delay => pendingDelay;

  @override
  void schedule(Duration delay) => pendingDelay = delay;

  @override
  void cancel() => pendingDelay = null;

  /// Runs the pending callback, if any (returns whether it ran).
  bool flush() {
    final Duration? pending = pendingDelay;
    pendingDelay = null;
    if (pending == null) return false;
    _callback();
    return true;
  }
}

SemanticTokens _tokens({
  required List<SemanticToken> data,
  String? resultId,
  List<int> rawData = const <int>[],
}) => SemanticTokens(data: data, resultId: resultId, rawData: rawData);

SemanticTokens _classToken({int length = 5}) => _tokens(
  data: <SemanticToken>[
    SemanticToken(line: 0, character: 0, length: length, tokenType: 'class'),
  ],
  rawData: <int>[0, 0, length, 0, 0],
);

SemanticTokenStyling _styling() => SemanticTokenStyling(
  legend: _legend,
  rules: <SemanticTokenStyleRule>[
    SemanticTokenStyleRule.fromColorEntry('class', 0xFF00FF00),
    SemanticTokenStyleRule.fromColorEntry('variable.readonly', 0xFFFF0000),
  ],
);

List<SyntaxSpan> _grammar(String text) => <SyntaxSpan>[
  SyntaxSpan(start: 0, end: text.length, foreground: 0xFF333333),
];

void main() {
  late TextModel model;
  late SemanticTokensService service;
  SemanticTokenRendering? rendering;

  /// Builds the driver under test. [schedulerFactory] lets a test keep a
  /// reference to the fake scheduler so it can advance time.
  SemanticTokenRendering build({
    bool isEnabled = true,
    void Function()? onDidChange,
    SemanticTokensScheduler Function(void Function() callback)? schedulerFactory,
  }) {
    service = SemanticTokensService();
    rendering = SemanticTokenRendering(
      service: service,
      model: model,
      languageId: 'dart',
      styling: _styling(),
      isEnabled: isEnabled,
      onDidChange: onDidChange,
      schedulerFactory: schedulerFactory,
    );
    return rendering!;
  }

  void register(SemanticTokensProvider provider) {
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: provider,
    );
  }

  setUp(() {
    model = TextModel.createFromString('class A {}', languageId: 'dart');
  });

  tearDown(() {
    rendering?.dispose();
    rendering = null;
    model.dispose();
  });

  group('request lifecycle (ModelSemanticColoring)', () {
    test('a response becomes per-line tokens and merges into the line', () async {
      final SemanticTokenRendering driver = build();
      register(_Provider(response: (Document _) async => _classToken()));
      int notifications = 0;
      // `onDidChange` was null when the driver was built; use a second driver so
      // the notification is observable.
      rendering!.dispose();
      rendering = SemanticTokenRendering(
        service: service,
        model: model,
        languageId: 'dart',
        styling: _styling(),
        onDidChange: () => notifications++,
      );
      final SemanticTokenRendering active = rendering!;
      await active.requestTokens();
      expect(notifications, 1);
      expect(active.hasCompleteSemanticTokens, isTrue);
      expect(active.hasSomeSemanticTokens, isTrue);
      expect(active.lineTokensFor(1).single.startCharacter, 0);
      expect(active.lineTokensFor(1).single.endCharacter, 5);

      final List<SyntaxSpan> merged = active.mergeIntoLine(
        1,
        'class A {}',
        _grammar('class A {}'),
      );
      expect(merged.first.foreground, 0xFF00FF00);
      expect(merged.last.end, 'class A {}'.length);
      expect(driver, isNotNull); // silence the unused-local lint
    });

    test('mergeIntoLine keeps the semantic fontStyle and the grammar bits it '
        'does not set', () async {
      // Upstream: `tokenizationTextModelPart.getLineTokens` returns the
      // `addSparseTokens` result, whose per-span `FontStyle` is
      // `(grammarStyle & ~bMask) | (semanticStyle & bMask)`. The render driver
      // must hand that merged mask through unchanged.
      service = SemanticTokensService();
      final SemanticTokenRendering driver = SemanticTokenRendering(
        service: service,
        model: model,
        languageId: 'dart',
        styling: SemanticTokenStyling(
          legend: _legend,
          rules: <SemanticTokenStyleRule>[
            const SemanticTokenStyleRule(
              selector: SemanticTokenSelector(
                type: 'class',
                modifiers: <String>[],
                id: 'class',
              ),
              style: SemanticTokenStyle(foreground: 0xFF00FF00, italic: true),
            ),
          ],
        ),
      );
      rendering = driver;
      register(_Provider(response: (Document _) async => _classToken()));
      await driver.requestTokens();
      expect(
        driver.lineTokensFor(1).single.metadata &
            SemanticTokenMetadata.useItalic,
        isNot(0),
      );

      final List<SyntaxSpan> merged = driver.mergeIntoLine(
        1,
        'class A {}',
        <SyntaxSpan>[
          const SyntaxSpan(
            start: 0,
            end: 10,
            foreground: 0xFF333333,
            fontStyle: 2, // TextMate bold
          ),
        ],
      );
      expect(merged, hasLength(2));
      expect(merged.first.foreground, 0xFF00FF00);
      // Semantic italic (1) + TextMate bold (2): neither overwrites the other.
      expect(merged.first.fontStyle, 1 | 2);
      expect(merged.last.foreground, 0xFF333333);
      expect(merged.last.fontStyle, 2);
    });

    test('no provider means no tokens', () async {
      final SemanticTokenRendering driver = build();
      await driver.requestTokens();
      expect(driver.hasCompleteSemanticTokens, isFalse);
      expect(driver.hasSomeSemanticTokens, isFalse);
      expect(driver.lineTokens, isEmpty);
    });

    test('disabled colouring never calls the provider and clears the tokens',
        () async {
      final _Provider provider = _Provider(response: (Document _) async => _classToken());
      final SemanticTokenRendering driver = build(isEnabled: false);
      register(provider);
      await driver.requestTokens();
      expect(provider.calls, 0);
      expect(driver.hasSomeSemanticTokens, isFalse);
    });

    test('an unknown line has no tokens and keeps the grammar spans', () {
      final SemanticTokenRendering driver = build();
      final List<SyntaxSpan> grammar = _grammar('class A {}');
      expect(driver.lineTokensFor(1), isEmpty);
      expect(driver.mergeIntoLine(1, 'class A {}', grammar), same(grammar));
    });
  });

  group('debounce and version protection', () {
    test('a content change schedules one debounced request', () async {
      final _Provider provider = _Provider(response: (Document _) async => _classToken(length: 1));
      late _FakeScheduler fake;
      final SemanticTokenRendering driver = build(
        schedulerFactory: (void Function() callback) =>
            fake = _FakeScheduler(callback),
      );
      register(provider);
      // Registering a provider fires the registry's `onDidChange`: upstream
      // `handleRegistryChange()` schedules one refetch with the debounce delay
      // (`documentSemanticTokens.ts:195-198`). Drop that pending run so this
      // test observes only the content-change schedule.
      expect(driver.isScheduled, isTrue);
      expect(fake.delay, kSemanticTokensRequestMinDelay);
      fake.cancel();
      expect(driver.isScheduled, isFalse);
      driver.handleContentChanged(
        const DocumentContentChangedEvent(
          changes: <DocumentContentChange>[],
          versionId: 1,
          isUndoing: false,
          isRedoing: false,
        ),
      );
      // The debounce delay is the upstream 300ms minimum by default.
      expect(driver.isScheduled, isTrue);
      expect(fake.delay, kSemanticTokensRequestMinDelay);
      // Scheduling twice keeps one pending run (`RunOnceScheduler`).
      driver.handleContentChanged(
        const DocumentContentChangedEvent(
          changes: <DocumentContentChange>[],
          versionId: 1,
          isUndoing: false,
          isRedoing: false,
        ),
      );
      expect(fake.delay, kSemanticTokensRequestMinDelay);
      expect(fake.flush(), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(provider.calls, 1);
      expect(driver.hasSomeSemanticTokens, isTrue);
    });

    test('a response for an older model version is dropped and rescheduled',
        () async {
      final Completer<SemanticTokens?> gate = Completer<SemanticTokens?>();
      final _Provider provider = _Provider(response: (Document _) => gate.future);
      late _FakeScheduler fake;
      final SemanticTokenRendering driver = build(
        schedulerFactory: (void Function() callback) =>
            fake = _FakeScheduler(callback),
      );
      register(provider);
      final Future<void> request = driver.requestTokens();
      expect(driver.hasPendingRequest, isTrue);

      // Edit while the request is in flight, like typing during a slow provider.
      model.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(1, 1, 1, 1),
          'x',
          false,
          false,
          false,
        ),
      ]);
      driver.handleContentChanged(
        const DocumentContentChangedEvent(
          changes: <DocumentContentChange>[],
          versionId: 2,
          isUndoing: false,
          isRedoing: false,
        ),
      );
      gate.complete(_classToken(length: 99));
      await request;
      // The stale result described the old text: drop it, refetch instead
      // (`rescheduleIfNeeded`).
      expect(driver.hasCompleteSemanticTokens, isFalse);
      expect(driver.hasSomeSemanticTokens, isFalse);
      expect(driver.isScheduled, isTrue);
      expect(provider.calls, 1);

      expect(fake.flush(), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(driver.hasCompleteSemanticTokens, isTrue);
    });

    test('a dropped stale response still releases the superseded resultId',
        () async {
      final _GatedDeltaProvider provider = _GatedDeltaProvider(<Object?>[
        _tokens(
          data: <SemanticToken>[
            const SemanticToken(line: 0, character: 0, length: 5, tokenType: 'class'),
          ],
          rawData: <int>[0, 0, 5, 0, 0],
          resultId: 'r1',
        ),
        _tokens(
          data: <SemanticToken>[
            const SemanticToken(line: 0, character: 0, length: 5, tokenType: 'class'),
          ],
          rawData: <int>[0, 0, 5, 0, 0],
          resultId: 'r2',
        ),
        _tokens(
          data: <SemanticToken>[
            const SemanticToken(line: 0, character: 0, length: 5, tokenType: 'class'),
          ],
          rawData: <int>[0, 0, 5, 0, 0],
          resultId: 'r3',
        ),
      ]);
      late _FakeScheduler fake;
      final SemanticTokenRendering driver = build(
        schedulerFactory: (void Function() callback) =>
            fake = _FakeScheduler(callback),
      );
      register(provider);
      await driver.requestTokens();
      expect(driver.currentResponse?.resultId, 'r1');
      expect(provider.released, isEmpty);

      provider.gate = Completer<Object?>();
      fake.cancel();
      final Future<void> request = driver.requestTokens();
      // The model moves on while the request for r2 is in flight; the port
      // drops r2 instead of applying it over pending changes.
      model.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(1, 1, 1, 1),
          'x',
          false,
          false,
          false,
        ),
      ]);
      provider.gate!.complete(provider.responses[1]);
      await request;
      // Accepting r2 disposed r1 (`documentSemanticTokens.ts:312-315`) even
      // though the driver kept the older applied tokens and rescheduled.
      expect(driver.currentResponse?.resultId, 'r1');
      expect(driver.hasSomeSemanticTokens, isTrue);
      expect(provider.released, <String?>['r1']);
      expect(driver.isScheduled, isTrue);

      fake.flush();
      await Future<void>.delayed(Duration.zero);
      // The refetch asks delta against the retained r2 response, then disposes
      // it when r3 is installed.
      expect(provider.lastResultIds, <String?>[null, 'r1', 'r2']);
      expect(driver.currentResponse?.resultId, 'r3');
      expect(provider.released, <String?>['r1', 'r2']);

      driver.dispose();
      expect(provider.released, <String?>['r1', 'r2', 'r3']);
    });

    test('a provider error keeps the previous tokens', () async {
      int calls = 0;
      final _Provider provider = _Provider(
        response: (Document _) async {
          calls++;
          if (calls == 1) return _classToken();
          throw StateError('provider is busy');
        },
      );
      final SemanticTokenRendering driver = build();
      register(provider);
      await driver.requestTokens();
      expect(driver.hasSomeSemanticTokens, isTrue);
      await driver.requestTokens();
      // "Semantic tokens eats up all errors": the previous tokens stay.
      expect(driver.hasSomeSemanticTokens, isTrue);
      expect(driver.lineTokensFor(1).single.endCharacter, 5);
    });

    test('a provider change mid-request refetches when the request finishes',
        () async {
      final Completer<SemanticTokens?> gate = Completer<SemanticTokens?>();
      final _Provider provider = _Provider(response: (Document _) => gate.future);
      late _FakeScheduler fake;
      final SemanticTokenRendering driver = build(
        schedulerFactory: (void Function() callback) =>
            fake = _FakeScheduler(callback),
      );
      register(provider);
      // Drop the debounced refetch that registering the provider scheduled
      // (`handleRegistryChange`), so the in-flight provider event is the only
      // trigger under test.
      fake.cancel();
      final Future<void> request = driver.requestTokens();
      driver.handleProviderDidChange();
      // A request is running: remember to refetch instead of scheduling now.
      expect(fake.delay, isNull);
      gate.complete(_classToken(length: 2));
      await request;
      expect(driver.isScheduled, isTrue);
      expect(driver.currentResponse?.data.single.length, 2);
    });
  });

  group('external triggers', () {
    test('a provider change schedules an immediate refetch', () async {
      final _Provider provider = _Provider(response: (Document _) async => _classToken(length: 1));
      late _FakeScheduler fake;
      final SemanticTokenRendering driver = build(
        schedulerFactory: (void Function() callback) =>
            fake = _FakeScheduler(callback),
      );
      register(provider);
      driver.handleProviderDidChange();
      expect(fake.delay, Duration.zero);
      expect(fake.flush(), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(driver.hasSomeSemanticTokens, isTrue);
    });

    test('a theme change clears the tokens and refetches', () async {
      final _Provider provider = _Provider(response: (Document _) async => _classToken());
      late _FakeScheduler fake;
      final SemanticTokenRendering driver = build(
        schedulerFactory: (void Function() callback) =>
            fake = _FakeScheduler(callback),
      );
      register(provider);
      await driver.requestTokens();
      expect(driver.hasSomeSemanticTokens, isTrue);
      driver.handleThemeChange();
      // `handleThemeChange` drops the stale colours synchronously.
      expect(driver.hasSomeSemanticTokens, isFalse);
      expect(driver.hasCompleteSemanticTokens, isFalse);
      expect(driver.isScheduled, isTrue);
      expect(fake.delay, kSemanticTokensRequestMinDelay);
    });

    test('dispose releases the resultId and clears the state', () async {
      final _DeltaProvider provider = _DeltaProvider(
        first: _tokens(
          data: <SemanticToken>[
            const SemanticToken(line: 0, character: 0, length: 5, tokenType: 'class'),
          ],
          rawData: <int>[0, 0, 5, 0, 0],
          resultId: 'r1',
        ),
        second: const SemanticTokensEdits(
          resultId: 'r2',
          edits: <SemanticTokensEdit>[
            SemanticTokensEdit(start: 2, deleteCount: 1, data: <int>[1]),
          ],
        ),
      );
      final SemanticTokenRendering driver = build();
      register(provider);
      await driver.requestTokens();
      expect(provider.lastResultIds, <String?>[null]);
      expect(provider.released, isEmpty);
      driver.dispose();
      // `SemanticTokenResponse.dispose` -> `releaseDocumentSemanticTokens`.
      expect(provider.released, <String?>['r1']);
      expect(driver.hasCompleteSemanticTokens, isFalse);
      expect(driver.lineTokens, isEmpty);
    });

    test('a replacement response releases the previous resultId', () async {
      final _DeltaProvider provider = _DeltaProvider(
        first: _tokens(
          data: <SemanticToken>[
            const SemanticToken(line: 0, character: 0, length: 5, tokenType: 'class'),
          ],
          rawData: <int>[0, 0, 5, 0, 0],
          resultId: 'r1',
        ),
        second: const SemanticTokensEdits(
          resultId: 'r2',
          edits: <SemanticTokensEdit>[
            SemanticTokensEdit(start: 2, deleteCount: 1, data: <int>[1]),
          ],
        ),
      );
      final SemanticTokenRendering driver = build();
      register(provider);
      await driver.requestTokens();
      expect(driver.currentResponse?.resultId, 'r1');
      expect(provider.released, isEmpty);

      await driver.requestTokens();
      // `if (this._currentDocumentResponse) { dispose(); ... }`
      // (`documentSemanticTokens.ts:312-315`): the response being replaced is
      // disposed before the new one is installed.
      expect(driver.currentResponse?.resultId, 'r2');
      expect(provider.released, <String?>['r1']);

      driver.dispose();
      // `ModelSemanticColoring.dispose` disposes the response it still holds.
      expect(provider.released, <String?>['r1', 'r2']);
    });

    test('a theme change releases the response it clears', () async {
      final _DeltaProvider provider = _DeltaProvider(
        first: _tokens(
          data: <SemanticToken>[
            const SemanticToken(line: 0, character: 0, length: 5, tokenType: 'class'),
          ],
          rawData: <int>[0, 0, 5, 0, 0],
          resultId: 'r1',
        ),
        second: const SemanticTokensEdits(resultId: 'r2', edits: <SemanticTokensEdit>[]),
      );
      final SemanticTokenRendering driver = build();
      register(provider);
      await driver.requestTokens();
      expect(provider.released, isEmpty);

      driver.handleThemeChange();
      // `_setDocumentSemanticTokens(null, ...)` disposes the current response
      // before clearing the token store (`documentSemanticTokens.ts:312-315`).
      expect(provider.released, <String?>['r1']);
      expect(driver.currentResponse, isNull);
      expect(driver.hasSomeSemanticTokens, isFalse);

      driver.dispose();
      // A cleared response is not released a second time on dispose.
      expect(provider.released, <String?>['r1']);
    });

    test('a null response clears and releases the previous resultId', () async {
      final _DeltaProvider provider = _DeltaProvider(
        first: _tokens(
          data: <SemanticToken>[
            const SemanticToken(line: 0, character: 0, length: 5, tokenType: 'class'),
          ],
          rawData: <int>[0, 0, 5, 0, 0],
          resultId: 'r1',
        ),
        second: null,
      );
      final SemanticTokenRendering driver = build();
      register(provider);
      await driver.requestTokens();
      expect(driver.hasCompleteSemanticTokens, isTrue);
      expect(provider.released, isEmpty);

      await driver.requestTokens();
      // `!tokens` -> `_setDocumentSemanticTokens(null, true)`, which disposes
      // the old response (`documentSemanticTokens.ts:312-315,326-330`).
      expect(provider.lastResultIds, <String?>[null, 'r1']);
      expect(provider.released, <String?>['r1']);
      expect(driver.currentResponse, isNull);
      expect(driver.hasCompleteSemanticTokens, isTrue);
      expect(driver.hasSomeSemanticTokens, isFalse);
    });
  });

  group('delta handshake', () {
    test('a second request sends the previous resultId and applies the edits',
        () async {
      final _DeltaProvider provider = _DeltaProvider(
        first: _tokens(
          data: <SemanticToken>[
            const SemanticToken(line: 0, character: 0, length: 5, tokenType: 'class'),
          ],
          rawData: <int>[0, 0, 5, 0, 0],
          resultId: 'r1',
        ),
        second: const SemanticTokensEdits(
          resultId: 'r2',
          edits: <SemanticTokensEdit>[
            // Patch the length field of the single token to 1.
            SemanticTokensEdit(start: 2, deleteCount: 1, data: <int>[1]),
          ],
        ),
      );
      final SemanticTokenRendering driver = build();
      register(provider);
      await driver.requestTokens();
      expect(driver.lineTokensFor(1).single.endCharacter, 5);
      expect(driver.currentResponse?.resultId, 'r1');

      await driver.requestTokens();
      // `provider === lastProvider ? lastResultId : null`.
      expect(provider.lastResultIds, <String?>[null, 'r1']);
      expect(driver.lineTokensFor(1).single.endCharacter, 1);
      expect(driver.currentResponse?.resultId, 'r2');
    });
  });

  group('invalid delta and cancelled responses (documentSemanticTokens.ts:316-343)', () {
    test('an invalid delta clears the tokens and schedules an immediate full '
        'refresh', () async {
      final _DeltaProvider provider = _DeltaProvider(
        first: _tokens(
          data: <SemanticToken>[
            const SemanticToken(line: 0, character: 0, length: 5, tokenType: 'class'),
          ],
          rawData: <int>[0, 0, 5, 0, 0],
          resultId: 'r1',
        ),
        // An edit past the end of the current data: upstream
        // `warnInvalidEditStart` -> `rejectInvalidEdits(true)` (:373-377).
        second: const SemanticTokensEdits(
          resultId: 'r2',
          edits: <SemanticTokensEdit>[
            SemanticTokensEdit(start: 999, deleteCount: 1),
          ],
        ),
        third: _tokens(
          data: <SemanticToken>[
            const SemanticToken(line: 0, character: 0, length: 1, tokenType: 'class'),
          ],
          rawData: <int>[0, 0, 1, 0, 0],
          resultId: 'r3',
        ),
      );
      late _FakeScheduler fake;
      int notifications = 0;
      final SemanticTokenRendering driver = build(
        schedulerFactory: (void Function() callback) =>
            fake = _FakeScheduler(callback),
        onDidChange: () => notifications++,
      );
      register(provider);
      // Drop the registry-change debounce so only the requests under test run.
      fake.cancel();
      await driver.requestTokens();
      expect(driver.currentResponse?.resultId, 'r1');
      expect(driver.lineTokensFor(1).single.endCharacter, 5);
      expect(notifications, 1);
      expect(provider.released, isEmpty);
      notifications = 0;

      await driver.requestTokens();
      // `rejectInvalidEdits(true)` (:331-343): the previous response (`r1`) is
      // disposed and the invalid edits' own resultId (`r2`) is released, the
      // applied tokens are cleared (`setSemanticTokens(null, true)`) and
      // `_fetchDocumentSemanticTokens.schedule(0)` arms an immediate refresh.
      expect(provider.released, <String?>['r1', 'r2']);
      expect(driver.currentResponse, isNull);
      expect(driver.hasSomeSemanticTokens, isFalse);
      expect(driver.hasCompleteSemanticTokens, isTrue);
      expect(driver.isScheduled, isTrue);
      expect(fake.delay, Duration.zero);
      expect(notifications, 1);

      expect(fake.flush(), isTrue);
      await Future<void>.delayed(Duration.zero);
      // The refresh is a full request: `rejectInvalidEdits` already forgot the
      // delta handshake, so the provider is not sent a `lastResultId`.
      expect(provider.lastResultIds, <String?>[null, 'r1', null]);
      expect(driver.currentResponse?.resultId, 'r3');
      expect(driver.lineTokensFor(1).single.endCharacter, 1);
      expect(provider.released, <String?>['r1', 'r2']);

      driver.dispose();
      expect(provider.released, <String?>['r1', 'r2', 'r3']);
    });

    test('a response that lands after dispose is dropped but its accepted '
        'resultId is released', () async {
      final _GatedDeltaProvider provider = _GatedDeltaProvider(<Object?>[
        _tokens(
          data: <SemanticToken>[
            const SemanticToken(line: 0, character: 0, length: 5, tokenType: 'class'),
          ],
          rawData: <int>[0, 0, 5, 0, 0],
          resultId: 'r1',
        ),
        _tokens(
          data: <SemanticToken>[
            const SemanticToken(line: 0, character: 0, length: 1, tokenType: 'class'),
          ],
          rawData: <int>[0, 0, 1, 0, 0],
          resultId: 'r2',
        ),
      ]);
      late _FakeScheduler fake;
      final SemanticTokenRendering driver = build(
        schedulerFactory: (void Function() callback) =>
            fake = _FakeScheduler(callback),
      );
      register(provider);
      await driver.requestTokens();
      expect(driver.currentResponse?.resultId, 'r1');
      expect(provider.released, isEmpty);

      fake.cancel();
      provider.gate = Completer<Object?>();
      final Future<void> request = driver.requestTokens();
      expect(driver.hasPendingRequest, isTrue);
      // Dispose while the second request is in flight: the token is cancelled
      // and the driver releases `r1`.
      driver.dispose();
      expect(provider.released, <String?>['r1']);
      // The provider ignores the cancellation and answers anyway. The service
      // has no cancellation gate (`getDocumentSemanticTokens`, :45-83), so it
      // accepts `r2` even though the requesting driver is gone.
      provider.gate!.complete(provider.responses[1]);
      await request;
      // Upstream `_setDocumentSemanticTokens`'s `_isDisposed` branch
      // (:316-321) drops the response but still calls
      // `provider.releaseDocumentSemanticTokens(tokens.resultId)`.
      expect(provider.released, <String?>['r1', 'r2']);
      expect(driver.currentResponse, isNull);
      expect(driver.lineTokens, isEmpty);
      expect(driver.isScheduled, isFalse);
      // The dropped response is not left behind in the service's delta
      // handshake either.
      expect(service.lastProvider, isNull);
      expect(service.lastResultId, isNull);
    });
  });

  group('per-provider legend and per-model responses', () {
    test('the answering provider legend resolves the styling, not the '
        'driver construction legend', () async {
      // Upstream `_setDocumentSemanticTokens`: `const styling =
      // this._semanticTokensStylingService.getStyling(provider);` — the legend
      // of the provider that answered (`getStyling(provider)` ->
      // `provider.getLegend()`), not of `providers[0]`. The service stamps
      // that legend on the winning tokens (`SemanticTokens.legend`).
      const SemanticTokensLegend providerLegend = SemanticTokensLegend(
        tokenTypes: <String>['function'],
      );
      service = SemanticTokensService();
      final SemanticTokenRendering driver = SemanticTokenRendering(
        service: service,
        model: model,
        languageId: 'dart',
        styling: SemanticTokenStyling(
          legend: _legend,
          rules: <SemanticTokenStyleRule>[
            SemanticTokenStyleRule.fromColorEntry('class', 0xFF00FF00),
            SemanticTokenStyleRule.fromColorEntry('function', 0xFFFF0000),
          ],
        ),
      );
      rendering = driver;
      // Driver legend index 0 = `class` (green); the provider legend index 0
      // = `function` (red). The result must be painted red.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _LegendProvider(
          providerLegend,
          const SemanticTokens(
            data: <SemanticToken>[
              SemanticToken(
                line: 0,
                character: 0,
                length: 5,
                tokenType: 'function',
              ),
            ],
            rawData: <int>[0, 0, 5, 0, 0],
          ),
        ),
      );
      await driver.requestTokens();
      expect(driver.currentResponse?.legend, same(providerLegend));
      expect(driver.lineTokensFor(1).single.style.foreground, 0xFFFF0000);
      final List<SyntaxSpan> merged = driver.mergeIntoLine(
        1,
        'class A {}',
        _grammar('class A {}'),
      );
      expect(merged.first.foreground, 0xFFFF0000);
    });

    test('disposing one model driver releases only its own response', () async {
      // Each model owns its `ModelSemanticColoring` and its
      // `_currentDocumentResponse` (`documentSemanticTokens.ts:216-222`);
      // two models sharing one `SemanticTokensService` must not release or
      // forget each other's resultId handshake.
      final TextModel other = TextModel.createFromString(
        'fn main() {}',
        languageId: 'rust',
      );
      addTearDown(other.dispose);
      service = SemanticTokensService();
      final _DeltaProvider rustProvider = _DeltaProvider(
        first: _tokens(
          data: <SemanticToken>[
            const SemanticToken(
              line: 0,
              character: 0,
              length: 2,
              tokenType: 'class',
            ),
          ],
          rawData: <int>[0, 0, 2, 0, 0],
          resultId: 'rust-r1',
        ),
        second: _tokens(
          data: <SemanticToken>[
            const SemanticToken(
              line: 0,
              character: 0,
              length: 2,
              tokenType: 'class',
            ),
          ],
          rawData: <int>[0, 0, 2, 0, 0],
          resultId: 'rust-r2',
        ),
      );
      final _DeltaProvider dartProvider = _DeltaProvider(
        first: _tokens(
          data: <SemanticToken>[
            const SemanticToken(
              line: 0,
              character: 0,
              length: 5,
              tokenType: 'class',
            ),
          ],
          rawData: <int>[0, 0, 5, 0, 0],
          resultId: 'dart-r1',
        ),
        second: _tokens(
          data: <SemanticToken>[
            const SemanticToken(
              line: 0,
              character: 0,
              length: 5,
              tokenType: 'class',
            ),
          ],
          rawData: <int>[0, 0, 5, 0, 0],
          resultId: 'dart-r2',
        ),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: dartProvider,
      );
      service.registry.register(
        selector: const LanguageSelector.language('rust'),
        provider: rustProvider,
      );
      final SemanticTokenRendering dartDriver = SemanticTokenRendering(
        service: service,
        model: model,
        languageId: 'dart',
        styling: _styling(),
      );
      final SemanticTokenRendering rustDriver = SemanticTokenRendering(
        service: service,
        model: other,
        languageId: 'rust',
        styling: _styling(),
      );
      addTearDown(rustDriver.dispose);
      await dartDriver.requestTokens();
      await rustDriver.requestTokens();
      expect(dartProvider.lastResultIds, <String?>[null]);
      expect(rustProvider.lastResultIds, <String?>[null]);
      expect(service.resultIdFor(model.document), 'dart-r1');
      expect(service.resultIdFor(other.document), 'rust-r1');

      // Disposing dart's driver releases dart's response only.
      dartDriver.dispose();
      expect(dartProvider.released, <String?>['dart-r1']);
      expect(rustProvider.released, isEmpty);
      expect(service.hasResponseFor(other.document), isTrue);
      expect(service.resultIdFor(other.document), 'rust-r1');

      // Rust's next (delta) request still carries its previous resultId.
      await rustDriver.requestTokens();
      expect(rustProvider.lastResultIds, <String?>[null, 'rust-r1']);
      expect(service.resultIdFor(other.document), 'rust-r2');
    });
  });
}
