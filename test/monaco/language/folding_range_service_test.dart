import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

class _FoldingProvider implements FoldingRangeProvider {
  _FoldingProvider(this.ranges, {this.onCall, this.throwError = false});

  final List<MonacoFoldingRange>? ranges;
  final void Function(CancellationToken token)? onCall;
  final bool throwError;
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    onCall?.call(token);
    if (throwError) throw StateError('folding failed');
    return ranges;
  }
}

// 10 lines (`a` .. `j`) so `endLine <= lineCount` has a clear boundary.
MonacoEditorController _controller({String languageId = 'dart'}) =>
    MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf\ng\nh\ni\nj',
      languageId: languageId,
    );

void main() {
  group('FoldingRangeService', () {
    test('merges providers, sorts by start line and lets higher priority win '
        'on equal start lines', () async {
      final FoldingRangeService service = FoldingRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FoldingProvider(<MonacoFoldingRange>[
          MonacoFoldingRange(
            startLine: 3,
            endLine: 8,
            kind: FoldingRangeKind.region,
          ),
          MonacoFoldingRange(startLine: 6, endLine: 7),
        ]),
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FoldingProvider(<MonacoFoldingRange>[
          // Same start line as the higher-priority range: the ranges collector
          // keeps only the first entry (higher priority).
          MonacoFoldingRange(
            startLine: 3,
            endLine: 4,
            kind: FoldingRangeKind.imports,
          ),
          MonacoFoldingRange(
            startLine: 1,
            endLine: 10,
            kind: FoldingRangeKind.comment,
          ),
        ]),
        priority: 1,
      );
      final MonacoEditorController controller = _controller();
      final List<MonacoFoldingRange> ranges = await service
          .provideFoldingRanges(controller: controller);
      expect(ranges.map((MonacoFoldingRange range) => range.startLine), <int>[
        1,
        3,
        6,
      ]);
      expect(ranges.map((MonacoFoldingRange range) => range.endLine), <int>[
        10,
        8,
        7,
      ]);
      expect(ranges.first.kind, FoldingRangeKind.comment);
      expect(ranges[1].kind, FoldingRangeKind.region);
      expect(ranges.last.kind, isNull);
      controller.dispose();
    });

    test(
      'filters ranges that are outside the document or not foldable',
      () async {
        final FoldingRangeService service = FoldingRangeService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _FoldingProvider(<MonacoFoldingRange>[
            // startLine must be > 0
            MonacoFoldingRange(startLine: 0, endLine: 2),
            // end must be greater than start
            MonacoFoldingRange(startLine: 2, endLine: 2),
            MonacoFoldingRange(startLine: 5, endLine: 4),
            // end must be within the model's line count (10)
            MonacoFoldingRange(startLine: 4, endLine: 11),
            // valid range
            MonacoFoldingRange(startLine: 2, endLine: 4),
          ]),
        );
        final MonacoEditorController controller = _controller();
        final List<MonacoFoldingRange> ranges = await service
            .provideFoldingRanges(controller: controller);
        expect(ranges, hasLength(1));
        expect(ranges.single.startLine, 2);
        expect(ranges.single.endLine, 4);
        controller.dispose();
      },
    );

    test('skips failing, null and empty providers; no matching language yields '
        'no ranges', () async {
      final FoldingRangeService service = FoldingRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FoldingProvider(null, throwError: true),
        priority: 10,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FoldingProvider(null),
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FoldingProvider(const <MonacoFoldingRange>[]),
      );
      service.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: _FoldingProvider(<MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 1, endLine: 2),
        ]),
        priority: 99,
      );
      final MonacoEditorController controller = _controller();
      expect(
        await service.provideFoldingRanges(controller: controller),
        isEmpty,
      );
      controller.dispose();
    });

    test(
      'cancelled token skips providers and drops in-flight results',
      () async {
        final FoldingRangeService service = FoldingRangeService();
        final _FoldingProvider provider = _FoldingProvider(<MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 1, endLine: 2),
        ]);
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final MonacoEditorController controller = _controller();

        final CancellationTokenSource cancelled = CancellationTokenSource()
          ..cancel();
        expect(
          await service.provideFoldingRanges(
            controller: controller,
            token: cancelled.token,
          ),
          isEmpty,
        );
        expect(provider.calls, 0);

        final FoldingRangeService cancelling = FoldingRangeService();
        final CancellationTokenSource source = CancellationTokenSource();
        final _FoldingProvider fallback = _FoldingProvider(<MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 1, endLine: 2),
        ]);
        cancelling.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _FoldingProvider(<MonacoFoldingRange>[
            MonacoFoldingRange(startLine: 3, endLine: 4),
          ], onCall: (CancellationToken token) => source.cancel()),
          priority: 2,
        );
        cancelling.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: fallback,
        );
        expect(
          await cancelling.provideFoldingRanges(
            controller: controller,
            token: source.token,
          ),
          isEmpty,
        );
        expect(fallback.calls, 0);
        controller.dispose();
      },
    );
  });
}
