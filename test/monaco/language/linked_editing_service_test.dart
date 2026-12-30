import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/linked_editing.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _LinkedEditingProvider implements LinkedEditingRangeProvider {
  _LinkedEditingProvider(this.result, {this.onCall, this.throwError = false});

  final LinkedEditingRanges? result;
  final void Function(CancellationToken token)? onCall;
  final bool throwError;
  int calls = 0;
  Position? lastPosition;

  @override
  Future<LinkedEditingRanges?> provideLinkedEditingRanges(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    lastPosition = position;
    onCall?.call(token);
    if (throwError) throw StateError('linked editing failed');
    return result;
  }
}

MonacoEditorController _controller({String languageId = 'dart'}) =>
    MonacoEditorController(text: '<div></div>', languageId: languageId);

final LinkedEditingRanges _htmlRanges = LinkedEditingRanges(
  ranges: <Range>[Range(1, 1, 1, 4), Range(1, 6, 1, 9)],
);

void main() {
  group('LinkedEditingRangeService', () {
    test('returns the first non-empty result in priority order', () async {
      final LinkedEditingRangeService service = LinkedEditingRangeService();
      final RegExp wordPattern = RegExp(r'[A-Za-z]+');
      final _LinkedEditingProvider high = _LinkedEditingProvider(
        LinkedEditingRanges(
          ranges: <Range>[Range(1, 1, 1, 4), Range(1, 6, 1, 9)],
          wordPattern: wordPattern,
        ),
      );
      final _LinkedEditingProvider low = _LinkedEditingProvider(_htmlRanges);
      service.registry.register(
        selector: const LanguageSelector.language('html'),
        provider: low,
      );
      service.registry.register(
        selector: const LanguageSelector.language('html'),
        provider: high,
        // Candidate-path scale: `_effectiveScore` compares an explicit
        // priority against the upstream selector score (10 for an exact
        // `language`), so a "higher priority" registration must exceed 10 —
        // `priority: 5` now ranks *after* a default registration (the
        // semantics waves176/177 blessed in
        // `completion_candidate_selector_test.dart`).
        priority: 99,
      );
      final MonacoEditorController controller = _controller(languageId: 'html');
      final LinkedEditingRanges? result = await service.provideRanges(
        controller: controller,
        position: const Position(1, 2),
      );
      expect(result, isNotNull);
      expect(result!.ranges, <Range>[Range(1, 1, 1, 4), Range(1, 6, 1, 9)]);
      expect(result.wordPattern, same(wordPattern));
      expect(low.calls, 0);
      expect(high.lastPosition, const Position(1, 2));
      controller.dispose();
    });

    test(
      'null, empty and failing providers fall through to the next provider',
      () async {
        final LinkedEditingRangeService service = LinkedEditingRangeService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _LinkedEditingProvider(null, throwError: true),
          priority: 10,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _LinkedEditingProvider(null),
          priority: 9,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _LinkedEditingProvider(
            const LinkedEditingRanges(ranges: <Range>[]),
          ),
          priority: 8,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _LinkedEditingProvider(_htmlRanges),
          priority: 1,
        );
        final MonacoEditorController controller = _controller();
        final LinkedEditingRanges? result = await service.provideRanges(
          controller: controller,
          position: const Position(1, 2),
        );
        expect(result, same(_htmlRanges));
        controller.dispose();
      },
    );

    test('returns null when every matching provider has no ranges', () async {
      final LinkedEditingRangeService service = LinkedEditingRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _LinkedEditingProvider(null),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _LinkedEditingProvider(
          const LinkedEditingRanges(ranges: <Range>[]),
        ),
      );
      // A provider registered for another language is not consulted.
      service.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: _LinkedEditingProvider(_htmlRanges),
        priority: 99,
      );
      final MonacoEditorController controller = _controller();
      expect(
        await service.provideRanges(
          controller: controller,
          position: const Position(1, 2),
        ),
        isNull,
      );
      controller.dispose();
    });

    test(
      'cancelled token skips providers and drops in-flight results',
      () async {
        final LinkedEditingRangeService service = LinkedEditingRangeService();
        final _LinkedEditingProvider provider = _LinkedEditingProvider(
          _htmlRanges,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final MonacoEditorController controller = _controller();

        final CancellationTokenSource cancelled = CancellationTokenSource()
          ..cancel();
        expect(
          await service.provideRanges(
            controller: controller,
            position: const Position(1, 2),
            token: cancelled.token,
          ),
          isNull,
        );
        expect(provider.calls, 0);

        final LinkedEditingRangeService cancelling =
            LinkedEditingRangeService();
        final CancellationTokenSource source = CancellationTokenSource();
        final _LinkedEditingProvider fallback = _LinkedEditingProvider(
          _htmlRanges,
        );
        cancelling.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _LinkedEditingProvider(
            _htmlRanges,
            onCall: (CancellationToken token) => source.cancel(),
          ),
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
        expect(
          await cancelling.provideRanges(
            controller: controller,
            position: const Position(1, 2),
            token: source.token,
          ),
          isNull,
        );
        expect(fallback.calls, 0);
        controller.dispose();
      },
    );
  });
}
