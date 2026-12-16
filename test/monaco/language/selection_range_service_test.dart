import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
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
        Range(1, 6, 1, 9),
        Range(1, 5, 1, 10),
        Range(1, 1, 1, 10),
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
        expect(chains.single, <Range>[Range(1, 6, 1, 9)]);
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
      expect(chains[0], <Range>[Range(1, 1, 1, 4), Range(1, 1, 1, 8)]);
      expect(chains[1], <Range>[Range(2, 1, 2, 4), Range(1, 1, 2, 4)]);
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
      expect(chains[0], <Range>[Range(1, 1, 1, 4)]);
      expect(chains[1], <Range>[Range(2, 1, 2, 4)]);
      controller.dispose();
    });

    test(
      'empty chains when no provider matches and for other languages',
      () async {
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
        expect(chains[0], isEmpty);
        expect(chains[1], isEmpty);
        // No positions never invokes providers.
        expect(
          await service.provideSelectionRanges(
            controller: controller,
            positions: const <Position>[],
          ),
          isEmpty,
        );
        controller.dispose();
      },
    );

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
          priority: 5,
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
  });
}
