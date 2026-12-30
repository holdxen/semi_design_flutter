// `SelectionRangeService` — the port of upstream
// `provideSelectionRanges(registry, model, positions, options, token)`
// (`src/vs/editor/contrib/smartSelect/browser/smartSelect.ts`, `bfbf12b35b9`).
//
// Because the service owns the whole upstream provider chain, every chain it
// returns also contains the **always-appended** word provider's ranges
// (`_addInWordRanges` / `_addWordRanges`) plus the model's full range, and —
// with `selectLeadingAndTrailingWhitespace` (the `smartSelect` option default)
// — the leading/trailing-whitespace variants of a step that wraps onto a new
// line. The language-provider merging, filtering, ordering, containment-chain
// and duplicate rules themselves are asserted below exactly as before; the
// built-in ranges they now carry are marked per expectation.
//
// The built-in bracket provider is prepended only when the registry has no
// provider for the language (`providers.length === 1` after the word provider
// is appended), which is why language-provider cases do not contain bracket
// ranges.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/languages/script_tokenizer.dart'
    show TypeScriptTokenizer;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _SelectionRangeProvider implements SelectionRangeProvider {
  _SelectionRangeProvider(this.result, {this.onCall, this.throwError = false});

  final List<List<SelectionRange>>? result;
  final void Function(CancellationToken token)? onCall;
  final bool throwError;
  int calls = 0;
  List<Position>? lastPositions;

  @override
  Future<List<List<SelectionRange>>?> provideSelectionRanges(
    Document model,
    List<Position> positions,
    CancellationToken token,
  ) async {
    calls++;
    lastPositions = positions;
    onCall?.call(token);
    if (throwError) throw StateError('selection range failed');
    return result;
  }
}

List<SelectionRange> _ranges(List<Range> ranges) => <SelectionRange>[
  for (final Range range in ranges) SelectionRange(range: range),
];

MonacoEditorController _controller({String languageId = 'dart'}) =>
    MonacoEditorController(text: 'foo("bar")\nbaz', languageId: languageId);

void main() {
  group('SelectionRangeService', () {
    test('orders ranges innermost to outermost, filters ranges that do not '
        'contain the position and removes duplicates', () async {
      final SelectionRangeService service = SelectionRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _SelectionRangeProvider(<List<SelectionRange>>[
          _ranges(<Range>[
            // Unordered provider output: outer before inner.
            Range(1, 1, 1, 10), // call
            Range(1, 6, 1, 9), // bar
            Range(1, 5, 1, 10), // "bar"
            Range(1, 6, 1, 9), // duplicate of bar
            Range(2, 1, 2, 4), // does not contain position (1, 6)
          ]),
        ]),
      );
      final MonacoEditorController controller = _controller();
      final List<List<Range>> chains = await service.provideSelectionRanges(
        controller: controller,
        positions: const <Position>[Position(1, 6)],
      );
      expect(chains, hasLength(1));
      expect(chains.single, <Range>[
        Range(1, 6, 1, 9), // "bar": provider, word subword and word range
        Range(1, 5, 1, 10), // "bar": provider
        Range(1, 1, 1, 10), // call: provider
        // line 1 without and with leading/trailing whitespace, then the
        // document range from the word provider
        Range(1, 1, 1, 11),
        Range(1, 1, 2, 4),
      ]);
      controller.dispose();
    });

    test(
      'drops provider ranges that do not form a containment chain',
      () async {
        final SelectionRangeService service = SelectionRangeService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _SelectionRangeProvider(<List<SelectionRange>>[
            _ranges(<Range>[
              Range(1, 1, 1, 4), // disjoint from (1, 6); sorted after it
              Range(1, 6, 1, 9),
            ]),
          ]),
        );
        final MonacoEditorController controller = _controller();
        final List<List<Range>> chains = await service.provideSelectionRanges(
          controller: controller,
          positions: const <Position>[Position(1, 6)],
        );
        expect(chains.single, <Range>[
          Range(1, 6, 1, 9), // "bar": provider + word provider
          Range(1, 1, 1, 11), // line 1 with trivia
          Range(1, 1, 2, 4), // document range
        ]);
        controller.dispose();
      },
    );

    test('merges providers per position and keeps outer list aligned with '
        'positions', () async {
      final SelectionRangeService service = SelectionRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _SelectionRangeProvider(<List<SelectionRange>>[
          _ranges(<Range>[Range(1, 1, 1, 4)]),
          _ranges(<Range>[Range(2, 1, 2, 4)]),
        ]),
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _SelectionRangeProvider(<List<SelectionRange>>[
          _ranges(<Range>[Range(1, 1, 1, 8)]),
          _ranges(<Range>[Range(1, 1, 2, 4)]),
        ]),
        priority: 1,
      );
      final MonacoEditorController controller = _controller();
      final List<List<Range>> chains = await service.provideSelectionRanges(
        controller: controller,
        positions: const <Position>[Position(1, 2), Position(2, 2)],
      );
      expect(chains, hasLength(2));
      expect(chains[0], <Range>[
        Range(1, 1, 1, 4), // provider A + word range of "foo"
        Range(1, 1, 1, 8), // provider B
        Range(1, 1, 1, 11), // line 1 with trivia
        Range(1, 1, 2, 4), // document range
      ]);
      expect(chains[1], <Range>[
        Range(2, 1, 2, 4), // provider A + word range of "baz"
        Range(1, 1, 2, 4), // provider B + document range
      ]);
      controller.dispose();
    });

    test('ignores provider results with a mismatched position count or empty '
        'outer list, and skips failing providers', () async {
      final SelectionRangeService service = SelectionRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _SelectionRangeProvider(null, throwError: true),
        priority: 10,
      );
      // Two positions, but only one chain returned: ignored as invalid.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _SelectionRangeProvider(<List<SelectionRange>>[
          _ranges(<Range>[Range(1, 1, 1, 8)]),
        ]),
        priority: 9,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _SelectionRangeProvider(const <List<SelectionRange>>[]),
        priority: 8,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _SelectionRangeProvider(<List<SelectionRange>>[
          _ranges(<Range>[Range(1, 1, 1, 4)]),
          _ranges(<Range>[Range(2, 1, 2, 4)]),
        ]),
        priority: 1,
      );
      final MonacoEditorController controller = _controller();
      final List<List<Range>> chains = await service.provideSelectionRanges(
        controller: controller,
        positions: const <Position>[Position(1, 2), Position(2, 2)],
      );
      expect(chains, hasLength(2));
      expect(chains[0], <Range>[
        Range(1, 1, 1, 4), // last provider + word range
        Range(1, 1, 1, 11), // line 1 with trivia
        Range(1, 1, 2, 4), // document range
      ]);
      expect(chains[1], <Range>[
        Range(2, 1, 2, 4), // last provider + word range
        Range(1, 1, 2, 4), // document range
      ]);
      controller.dispose();
    });

    test('only the built-in providers contribute when no language provider '
        'matches', () async {
      final SelectionRangeService service = SelectionRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: _SelectionRangeProvider(<List<SelectionRange>>[
          _ranges(<Range>[Range(1, 1, 1, 4)]),
        ]),
      );
      final MonacoEditorController controller = _controller();
      final List<List<Range>> chains = await service.provideSelectionRanges(
        controller: controller,
        positions: const <Position>[Position(1, 2), Position(2, 2)],
      );
      expect(chains, hasLength(2));
      expect(chains[0], <Range>[
        Range(1, 1, 1, 4), // word range of "foo"
        Range(1, 1, 1, 11), // line 1 with trivia
        Range(1, 1, 2, 4), // document range
      ]);
      expect(chains[1], <Range>[
        Range(2, 1, 2, 4), // word range of "baz"
        Range(1, 1, 2, 4), // document range
      ]);
      // No positions never invokes providers.
      expect(
        await service.provideSelectionRanges(
          controller: controller,
          positions: const <Position>[],
        ),
        isEmpty,
      );
      controller.dispose();
    });

    test(
      'cancelled token skips providers and drops in-flight results',
      () async {
        final SelectionRangeService service = SelectionRangeService();
        final _SelectionRangeProvider provider = _SelectionRangeProvider(
          <List<SelectionRange>>[
            _ranges(<Range>[Range(1, 1, 1, 4)]),
            _ranges(<Range>[Range(2, 1, 2, 4)]),
          ],
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final MonacoEditorController controller = _controller();
        const List<Position> positions = <Position>[
          Position(1, 2),
          Position(2, 2),
        ];

        final CancellationTokenSource cancelled = CancellationTokenSource()
          ..cancel();
        final List<List<Range>> preCancelled = await service
            .provideSelectionRanges(
              controller: controller,
              positions: positions,
              token: cancelled.token,
            );
        expect(preCancelled, hasLength(2));
        expect(preCancelled[0], isEmpty);
        expect(preCancelled[1], isEmpty);
        expect(provider.calls, 0);

        final SelectionRangeService cancelling = SelectionRangeService();
        final CancellationTokenSource source = CancellationTokenSource();
        final _SelectionRangeProvider fallback = _SelectionRangeProvider(
          <List<SelectionRange>>[
            _ranges(<Range>[Range(1, 1, 1, 4)]),
            _ranges(<Range>[Range(2, 1, 2, 4)]),
          ],
        );
        cancelling.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _SelectionRangeProvider(<List<SelectionRange>>[
            _ranges(<Range>[Range(1, 1, 1, 4)]),
            _ranges(<Range>[Range(2, 1, 2, 4)]),
          ], onCall: (CancellationToken token) => source.cancel()),
          // Candidate-path scale: `_effectiveScore` compares an explicit
          // priority against the upstream selector score (10 for an exact
          // `language`), so a "higher priority" registration must exceed 10 —
          // `priority: 5` now ranks *after* a default registration (the
          // semantics waves176/177 blessed in
          // `completion_candidate_selector_test.dart`).
          priority: 99,
        );
        cancelling.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: fallback,
        );
        final List<List<Range>> inFlight = await cancelling
            .provideSelectionRanges(
              controller: controller,
              positions: positions,
              token: source.token,
            );
        expect(inFlight, hasLength(2));
        expect(inFlight[0], isEmpty);
        expect(inFlight[1], isEmpty);
        expect(fallback.calls, 0);
        controller.dispose();
      },
    );

    test('the built-in bracket provider scans token-aware', () async {
      // The controller forwards its tokenizer + language id to the built-in
      // `BracketSelectionRangeProvider`, so the `${` pair of the TypeScript
      // language configuration is found (and its range covers two columns).
      final MonacoEditorController controller = MonacoEditorController(
        text: r'`${foo}`',
        languageId: 'typescript',
      );
      controller.tokenizationRegistry = LanguageTokenizationRegistry()
        ..register('typescript', const TypeScriptTokenizer());
      final List<List<Range>> chains = await controller.selectionRangeService
          .provideSelectionRanges(
            controller: controller,
            positions: const <Position>[Position(1, 6)],
          );
      expect(chains.single, <Range>[
        Range(1, 4, 1, 7), // "foo": word range + ${} inner range (duplicate)
        Range(1, 2, 1, 8), // "${foo}": ${} outer range
        Range(1, 1, 1, 9), // document range from the word provider
      ]);
      controller.dispose();
    });
  });
}
