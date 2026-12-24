// Upstream-derived tests for the viewport (range) semantic-token driver.
//
// Upstream: VS Code `bfbf12b35b9`
//   `src/vs/editor/contrib/semanticTokens/browser/viewportSemanticTokens.ts`
//   (`ViewportSemanticTokensContribution`) and its test
//   `test/browser/viewportSemanticTokens.test.ts` ("DocumentRangeSemanticTokens
//   provider onDidChange event should trigger refresh"):
//     * a completed document-wide token set suppresses range requests;
//     * "no provider" / "colouring disabled" clear whatever partial tokens exist;
//     * a response whose `getVersionId()` moved on is dropped;
//     * `setPartialSemanticTokens(range, ...)` only replaces the requested
//       range's lines;
//     * the contribution schedules through a 100ms `RunOnceScheduler` and cancels
//       outstanding requests.
//
// Dart target: `lib/src/monaco/language/semantic_tokens_viewport_rendering.dart`.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/language/document_range_semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_token_styling.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens_rendering.dart'
    show SemanticTokensScheduler, kSemanticTokensViewportDelay;
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens_viewport_rendering.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const SemanticTokensLegend _legend = SemanticTokensLegend(
  tokenTypes: <String>['class'],
);

/// 1:1: `RunOnceScheduler` with manual time.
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

/// A `DocumentRangeSemanticTokensProvider` answering only some ranges with its
/// own legend, so two top-group providers can win different visible ranges.
class _RangeProvider implements DocumentRangeSemanticTokensProvider {
  _RangeProvider({required this.legend, required this.respond});

  @override
  final SemanticTokensLegend legend;
  final SemanticTokens? Function(Range range) respond;

  @override
  Future<SemanticTokens?> provideDocumentRangeSemanticTokens(
    Document model,
    Range range,
    CancellationToken token,
  ) async => respond(range);
}

SemanticTokens _classToken({int line = 0, int length = 5}) => SemanticTokens(
  data: <SemanticToken>[
    SemanticToken(line: line, character: 0, length: length, tokenType: 'class'),
  ],
  rawData: <int>[line, 0, length, 0, 0],
);

SemanticTokenStyling _styling() => SemanticTokenStyling(
  legend: _legend,
  rules: <SemanticTokenStyleRule>[
    SemanticTokenStyleRule.fromColorEntry('class', 0xFF00FF00),
  ],
);

void main() {
  late TextModel model;
  SemanticTokensViewportRendering? rendering;

  setUp(() {
    model = TextModel.createFromString('class A {}\nclass B {}\nclass C {}');
  });

  tearDown(() {
    rendering?.dispose();
    rendering = null;
    model.dispose();
  });

  SemanticTokensViewportRendering build({
    bool isEnabled = true,
    bool Function()? hasProvider,
    bool Function()? hasComplete,
    List<Range> Function()? visibleRanges,
    List<Range> Function()? visibleRangesPlusViewportAboveBelow,
    Future<SemanticTokens?> Function(Range, CancellationToken)?
    requestRangeTokens,
    void Function()? onDidChange,
    SemanticTokensScheduler Function(void Function() callback)?
    schedulerFactory,
  }) {
    rendering = SemanticTokensViewportRendering(
      model: model,
      languageId: 'dart',
      styling: _styling(),
      requestRangeTokens: requestRangeTokens,
      visibleRanges: visibleRanges ?? () => <Range>[Range(1, 1, 3, 11)],
      visibleRangesPlusViewportAboveBelow:
          visibleRangesPlusViewportAboveBelow,
      isEnabled: isEnabled,
      hasProvider: hasProvider ?? () => true,
      hasCompleteSemanticTokens: hasComplete ?? () => false,
      onDidChange: onDidChange,
      schedulerFactory: schedulerFactory,
    );
    return rendering!;
  }

  group('_tokenizeViewportNow gating (viewportSemanticTokens.ts)', () {
    test('complete document tokens suppress range requests', () async {
      int calls = 0;
      final SemanticTokensViewportRendering driver = build(
        hasComplete: () => true,
        requestRangeTokens: (Range range, CancellationToken token) async {
          calls++;
          return _classToken();
        },
      );
      await driver.refresh();
      expect(calls, 0);
      expect(driver.hasSomeSemanticTokens, isFalse);
    });

    test('no range provider clears the partial tokens', () async {
      // Upstream `_tokenizeViewportNow`: "if (!hasDocumentRangeSemanticTokensProvider) {
      //   if (hasSomeSemanticTokens()) setSemanticTokens(null, false); return; }"
      bool hasProvider = true;
      int notifications = 0;
      final SemanticTokensViewportRendering driver = build(
        hasProvider: () => hasProvider,
        onDidChange: () => notifications++,
        requestRangeTokens: (Range range, CancellationToken token) async =>
            _classToken(length: 5),
      );
      await driver.refresh();
      expect(driver.hasSomeSemanticTokens, isTrue);
      expect(notifications, greaterThan(0));

      // The only provider is removed at runtime.
      hasProvider = false;
      await driver.refresh();
      expect(driver.hasSomeSemanticTokens, isFalse);
      expect(notifications, greaterThan(1));
    });

    test('colouring disabled clears the partial tokens', () async {
      int calls = 0;
      final SemanticTokensViewportRendering driver = build(
        isEnabled: false,
        requestRangeTokens: (Range range, CancellationToken token) async {
          calls++;
          return _classToken();
        },
      );
      await driver.refresh();
      expect(calls, 0);
      expect(driver.hasSomeSemanticTokens, isFalse);
    });
  });

  group('_requestRange', () {
    test('a result fills the requested lines only', () async {
      final SemanticTokensViewportRendering driver = build(
        visibleRanges: () => <Range>[Range(1, 1, 2, 11)],
        requestRangeTokens: (Range range, CancellationToken token) async =>
            SemanticTokens(
              data: <SemanticToken>[
                SemanticToken(
                  line: 0,
                  character: 0,
                  length: 5,
                  tokenType: 'class',
                ),
                SemanticToken(
                  line: 1,
                  character: 0,
                  length: 5,
                  tokenType: 'class',
                ),
              ],
              rawData: <int>[0, 0, 5, 0, 0, 1, 0, 5, 0, 0],
            ),
      );
      await driver.refresh();
      expect(driver.lineTokensFor(1).single.endCharacter, 5);
      expect(driver.lineTokensFor(2).single.endCharacter, 5);
      // Line 3 was outside the requested range.
      expect(driver.lineTokensFor(3), isEmpty);
      // The merged line takes the semantic colour over the request range.
      final List<SyntaxSpan> merged = driver.mergeIntoLine(
        1,
        'class A {}',
        <SyntaxSpan>[
          const SyntaxSpan(start: 0, end: 10, foreground: 0xFF333333),
        ],
      );
      expect(merged.first.foreground, 0xFF00FF00);
      expect(merged.last.end, 10);
    });

    test('a second request only replaces the lines of its own range', () async {
      // First request covers line 1, second covers line 2: upstream's
      // `setPartialSemanticTokens` leaves the other lines untouched.
      final SemanticTokensViewportRendering driver = build(
        visibleRanges: () => <Range>[Range(1, 1, 1, 11)],
        requestRangeTokens: (Range range, CancellationToken token) async =>
            _classToken(line: range.startLineNumber - 1, length: 5),
      );
      await driver.refresh();
      expect(driver.lineTokensFor(1).single.endCharacter, 5);
      expect(driver.lineTokensFor(2), isEmpty);

      // Re-arm with a different visible range.
      driver.dispose();
      rendering = SemanticTokensViewportRendering(
        model: model,
        languageId: 'dart',
        styling: _styling(),
        requestRangeTokens: (Range range, CancellationToken token) async =>
            _classToken(line: 1, length: 4),
        visibleRanges: () => <Range>[Range(2, 1, 2, 11)],
      );
      final SemanticTokensViewportRendering second = rendering!;
      await second.refresh();
      expect(second.lineTokensFor(2).single.endCharacter, 4);
    });

    test('a stale result is dropped when the model version moved on', () async {
      final Completer<SemanticTokens?> gate = Completer<SemanticTokens?>();
      final SemanticTokensViewportRendering driver = build(
        requestRangeTokens: (Range range, CancellationToken token) =>
            gate.future,
      );
      final Future<void> refresh = driver.refresh();
      // Edit while the range request is in flight.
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
      gate.complete(_classToken());
      await refresh;
      expect(driver.hasSomeSemanticTokens, isFalse);
    });

    test('several visible ranges are requested in parallel', () async {
      final List<Range> requested = <Range>[];
      final SemanticTokensViewportRendering driver = build(
        visibleRanges: () => <Range>[Range(1, 1, 1, 11), Range(3, 1, 3, 11)],
        requestRangeTokens: (Range range, CancellationToken token) async {
          requested.add(range);
          return _classToken(line: range.startLineNumber - 1, length: 5);
        },
      );
      await driver.refresh();
      expect(requested, hasLength(2));
      expect(driver.lineTokensFor(1).single.endCharacter, 5);
      expect(driver.lineTokensFor(3).single.endCharacter, 5);
      expect(driver.lineTokensFor(2), isEmpty);
    });

    test(
      'a throwing request is ignored instead of crashing the viewport',
      () async {
        final SemanticTokensViewportRendering driver = build(
          requestRangeTokens: (Range range, CancellationToken token) async =>
              throw StateError('range provider failed'),
        );
        await driver.refresh();
        expect(driver.hasSomeSemanticTokens, isFalse);
      },
    );
  });

  group('per-provider styling and visible ranges', () {
    test('a result carrying the answering provider legend is styled with '
        'that legend, not the driver construction legend', () async {
      // Upstream merges the styling from the provider that answered
      // (`const styling = this._semanticTokensStylingService.getStyling(provider)`
      // in viewportSemanticTokens.ts:179-181); the port's service stamps
      // `provider.getLegend()` on the winning tokens (`SemanticTokens.legend`).
      // Here the driver's own styling says index 0 is `class` (green), while
      // the result's legend says index 0 is `function` (red).
      final SemanticTokensLegend driverLegend = const SemanticTokensLegend(
        tokenTypes: <String>['class'],
      );
      final SemanticTokensLegend providerLegend = const SemanticTokensLegend(
        tokenTypes: <String>['function'],
      );
      rendering = SemanticTokensViewportRendering(
        model: model,
        languageId: 'dart',
        styling: SemanticTokenStyling(
          legend: driverLegend,
          rules: <SemanticTokenStyleRule>[
            SemanticTokenStyleRule.fromColorEntry('class', 0xFF00FF00),
            SemanticTokenStyleRule.fromColorEntry('function', 0xFFFF0000),
          ],
        ),
        requestRangeTokens: (Range range, CancellationToken token) async =>
            SemanticTokens(
              data: <SemanticToken>[
                const SemanticToken(
                  line: 0,
                  character: 0,
                  length: 5,
                  tokenType: 'function',
                ),
              ],
              rawData: <int>[0, 0, 5, 0, 0],
              legend: providerLegend,
            ),
        visibleRanges: () => <Range>[Range(1, 1, 1, 11)],
      );
      await rendering!.refresh();
      expect(rendering!.lineTokensFor(1).single.style.foreground, 0xFFFF0000);
      final List<SyntaxSpan> merged = rendering!.mergeIntoLine(
        1,
        'class A {}',
        <SyntaxSpan>[
          const SyntaxSpan(start: 0, end: 10, foreground: 0xFF333333),
        ],
      );
      expect(merged.first.foreground, 0xFFFF0000);
    });

    test('a result without a legend keeps the driver styling', () async {
      // Custom `requestRangeTokens` callbacks construct tokens directly (no
      // service), so no provider legend is attached: the construction-time
      // styling is used, as before.
      final SemanticTokensViewportRendering driver = build(
        visibleRanges: () => <Range>[Range(1, 1, 1, 11)],
        requestRangeTokens: (Range range, CancellationToken token) async =>
            _classToken(length: 5),
      );
      await driver.refresh();
      expect(driver.lineTokensFor(1).single.style.foreground, 0xFF00FF00);
    });

    test('the expanded visible-ranges callback takes precedence over the '
        'one-row-overscan visibleRanges callback', () async {
      // Upstream `_tokenizeViewportNow` requests
      // `editor.getVisibleRangesPlusViewportAboveBelow()`
      // (viewportSemanticTokens.ts:160), not the plain visible ranges.
      final List<Range> requested = <Range>[];
      final SemanticTokensViewportRendering driver = build(
        visibleRanges: () => <Range>[Range(1, 1, 1, 11)],
        visibleRangesPlusViewportAboveBelow: () =>
            <Range>[Range(2, 1, 3, 11), Range(5, 1, 5, 11)],
        requestRangeTokens: (Range range, CancellationToken token) async {
          requested.add(range);
          return _classToken(line: range.startLineNumber - 1, length: 5);
        },
      );
      await driver.refresh();
      expect(
        requested,
        <Range>[Range(2, 1, 3, 11), Range(5, 1, 5, 11)],
      );
      expect(driver.lineTokensFor(1), isEmpty);
      expect(driver.lineTokensFor(2).single.endCharacter, 5);
    });

    test('a driver built with only the expanded visible-ranges callback '
        'still requests its ranges', () async {
      final List<Range> requested = <Range>[];
      rendering = SemanticTokensViewportRendering(
        model: model,
        languageId: 'dart',
        styling: _styling(),
        requestRangeTokens: (Range range, CancellationToken token) async {
          requested.add(range);
          return _classToken(line: range.startLineNumber - 1, length: 5);
        },
        visibleRangesPlusViewportAboveBelow: () =>
            <Range>[Range(1, 1, 2, 11)],
      );
      await rendering!.refresh();
      expect(requested, <Range>[Range(1, 1, 2, 11)]);
      expect(rendering!.hasSomeSemanticTokens, isTrue);
    });

    test('two providers winning different visible ranges are each styled '
        'with their own legend (getStyling(provider) per result)', () async {
      // `viewportSemanticTokens.ts:179-181` resolves the styling from the
      // provider of *each* result (`getStyling(provider)` ->
      // `provider.getLegend()`). The port's range service stamps the winning
      // provider's legend on the returned tokens, so the driver restyles each
      // range result with its own provider's legend.
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
      const SemanticTokensLegend classLegend = SemanticTokensLegend(
        tokenTypes: <String>['class'],
      );
      const SemanticTokensLegend functionLegend = SemanticTokensLegend(
        tokenTypes: <String>['function'],
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeProvider(
          legend: classLegend,
          respond: (Range range) {
            if (range.startLineNumber != 1) return null;
            return SemanticTokens(
              data: <SemanticToken>[
                const SemanticToken(
                  line: 0,
                  character: 0,
                  length: 5,
                  tokenType: 'class',
                ),
              ],
              rawData: <int>[0, 0, 5, 0, 0],
            );
          },
        ),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _RangeProvider(
          legend: functionLegend,
          respond: (Range range) {
            if (range.startLineNumber != 3) return null;
            return SemanticTokens(
              data: <SemanticToken>[
                const SemanticToken(
                  line: 2,
                  character: 0,
                  length: 5,
                  tokenType: 'function',
                ),
              ],
              rawData: <int>[2, 0, 5, 0, 0],
            );
          },
        ),
      );
      rendering = SemanticTokensViewportRendering(
        model: model,
        languageId: 'dart',
        // The construction styling knows `class` (green); the second range's
        // provider says index 0 is `function` (red).
        styling: SemanticTokenStyling(
          legend: classLegend,
          rules: <SemanticTokenStyleRule>[
            SemanticTokenStyleRule.fromColorEntry('class', 0xFF00FF00),
            SemanticTokenStyleRule.fromColorEntry('function', 0xFFFF0000),
          ],
        ),
        requestRangeTokens: (Range range, CancellationToken token) =>
            service.provideTokensForModel(
              model: model.document,
              languageId: 'dart',
              range: range,
              token: token,
            ),
        visibleRanges: () => <Range>[Range(1, 1, 1, 11), Range(3, 1, 3, 11)],
      );
      await rendering!.refresh();
      expect(rendering!.lineTokensFor(1).single.style.foreground, 0xFF00FF00);
      expect(rendering!.lineTokensFor(3).single.style.foreground, 0xFFFF0000);
    });
  });

  group('scheduling and disposal', () {
    test('the viewport scheduler uses the upstream 100ms delay', () {
      late _FakeScheduler fake;
      final SemanticTokensViewportRendering driver = build(
        schedulerFactory: (void Function() callback) =>
            fake = _FakeScheduler(callback),
      );
      expect(driver.isScheduled, isFalse);
      driver.schedule();
      expect(driver.isScheduled, isTrue);
      expect(fake.pendingDelay, kSemanticTokensViewportDelay);
      driver.dispose();
      expect(driver.isScheduled, isFalse);
    });

    test('a provider onDidChange can re-arm the scheduler', () async {
      int requests = 0;
      late _FakeScheduler fake;
      final SemanticTokensViewportRendering driver = build(
        schedulerFactory: (void Function() callback) =>
            fake = _FakeScheduler(callback),
        requestRangeTokens: (Range range, CancellationToken token) async {
          requests++;
          return _classToken();
        },
      );
      // `bindRangeProvidersChangeListeners`: onDidChange -> schedule.
      driver.schedule();
      expect(fake.flush(), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(requests, 1);
      expect(driver.hasSomeSemanticTokens, isTrue);
    });

    test('dispose cancels outstanding requests', () async {
      final Completer<SemanticTokens?> gate = Completer<SemanticTokens?>();
      CancellationToken? captured;
      final SemanticTokensViewportRendering driver = build(
        requestRangeTokens: (Range range, CancellationToken token) {
          captured = token;
          return gate.future;
        },
      );
      final Future<void> refresh = driver.refresh();
      driver.dispose();
      expect(captured?.isCancelled, isTrue);
      gate.complete(_classToken());
      await refresh;
      expect(driver.hasSomeSemanticTokens, isFalse);
    });

    test('cancelOutstandingRequests keeps the already applied tokens', () async {
      // `ViewportSemanticTokensContribution`'s content/provider trigger is
      // `_cancelAll()` (requests only), then re-arm: the partial tokens already
      // in the store survive until the next response replaces them.
      final Completer<SemanticTokens?> gate = Completer<SemanticTokens?>();
      int calls = 0;
      final SemanticTokensViewportRendering driver = build(
        requestRangeTokens: (Range range, CancellationToken token) {
          calls++;
          return calls == 1
              ? Future<SemanticTokens?>.value(_classToken(length: 5))
              : gate.future;
        },
      );
      await driver.refresh();
      expect(driver.lineTokensFor(1).single.endCharacter, 5);

      final Future<void> pending = driver.refresh();
      driver.cancelOutstandingRequests();
      gate.complete(_classToken(length: 9));
      await pending;

      // The cancelled response was dropped, not applied.
      expect(driver.lineTokensFor(1).single.endCharacter, 5);
    });
  });
}
