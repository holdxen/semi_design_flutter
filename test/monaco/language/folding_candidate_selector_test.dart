// Candidate-driven provider selection on the folding production path.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/folding/browser/folding.ts:79` —
//    `FoldingController.getFoldingRangeProviders` asks
//    `languageFeaturesService.foldingRangeProvider.ordered(model)`;
//  * `src/vs/editor/contrib/folding/browser/syntaxRangeProvider.ts:66-93` —
//    `collectSyntaxRanges` walks that list and stores the provider's index
//    as the range `rank`, which the port keeps in
//    `FoldingRangeService.provideFoldingRangesOrNull`;
//  * `languageFeatureRegistry.ts:171-189` — the candidate is
//    `new MatchCandidate(model.uri, model.getLanguageId(), …)` scored with
//    `shouldSynchronizeModel(model)`;
//  * `languageSelector.ts:66-68` (sync gate), `:78-86` (`scheme`),
//    `:108-126` (glob / `IRelativePattern`).
//
// The port's `Document` has no URI of its own, so the candidate URI is the
// host's `MonacoEditorController.documentUri`. Before this change the
// service selected with `registry.providersFor(languageId)`, which cannot
// see a glob / relative-pattern / `scheme` filter at all — the tests marked
// "RED-before" fail on that baseline.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const String _matchingUri = 'file:///work/lib/main.dart';

class _Provider implements FoldingRangeProvider {
  _Provider(this.ranges);

  final List<MonacoFoldingRange> ranges;
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return ranges;
  }
}

MonacoEditorController _controller({String? documentUri}) =>
    MonacoEditorController(
      text: 'a\nb\nc\nd\ne\n',
      languageId: 'dart',
      documentUri: documentUri,
    );

void main() {
  late FoldingRangeService service;

  setUp(() {
    service = FoldingRangeService();
  });

  group(
    'glob / relative-pattern / scheme selectors score on the folding path',
    () {
      test(
        'a glob-scoped provider answers when it matches the document URI',
        () async {
          // RED-before: `providersFor(languageId)` never selects a glob filter,
          // so `provideFoldingRangesOrNull` returns null (no array collected).
          final _Provider glob = _Provider(<MonacoFoldingRange>[
            MonacoFoldingRange(startLine: 1, endLine: 2),
          ]);
          service.registry.register(
            selector: const LanguageSelector.globPattern('**/main.dart'),
            provider: glob,
          );
          final MonacoEditorController controller = _controller(
            documentUri: _matchingUri,
          );
          final List<MonacoFoldingRange>? ranges = await service
              .provideFoldingRangesOrNull(controller: controller);
          expect(glob.calls, 1);
          expect(ranges, hasLength(1));
          controller.dispose();
        },
      );

      test('a non-matching glob provider is not asked while the language provider still answers', () async {
        // RED-before: the legacy path asks the glob provider anyway.
        final _Provider glob = _Provider(<MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 1, endLine: 2),
        ]);
        final _Provider language = _Provider(<MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 3, endLine: 4),
        ]);
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: language,
        );
        final MonacoEditorController controller = _controller(
          documentUri: 'file:///work/lib/other.txt',
        );
        final List<MonacoFoldingRange>? ranges = await service
            .provideFoldingRangesOrNull(controller: controller);
        expect(glob.calls, 0);
        expect(language.calls, 1);
        expect(ranges, hasLength(1));
        expect(ranges!.single.startLine, 3);
        controller.dispose();
      });

      test(
        'a relative-pattern provider answers only for its base directory',
        () async {
          final _Provider matching = _Provider(<MonacoFoldingRange>[
            MonacoFoldingRange(startLine: 1, endLine: 2),
          ]);
          final _Provider other = _Provider(<MonacoFoldingRange>[
            MonacoFoldingRange(startLine: 3, endLine: 4),
          ]);
          service.registry.register(
            selector: LanguageSelector.relativePattern(
              base: '/work/lib',
              pattern: '*.dart',
            ),
            provider: matching,
          );
          service.registry.register(
            selector: LanguageSelector.relativePattern(
              base: '/work/test',
              pattern: '*.dart',
            ),
            provider: other,
          );
          final MonacoEditorController controller = _controller(
            documentUri: _matchingUri,
          );
          final List<MonacoFoldingRange>? ranges = await service
              .provideFoldingRangesOrNull(controller: controller);
          expect(matching.calls, 1);
          expect(other.calls, 0);
          expect(ranges, hasLength(1));
          controller.dispose();
        },
      );

      test(
        'a scheme filter that does not match the document is not asked',
        () async {
          // RED-before: the legacy `matches` ignores `scheme`.
          final _Provider untitled = _Provider(<MonacoFoldingRange>[
            MonacoFoldingRange(startLine: 1, endLine: 2),
          ]);
          service.registry.register(
            selector: const LanguageSelector.filter(
              language: 'dart',
              scheme: 'untitled',
            ),
            provider: untitled,
          );
          final MonacoEditorController controller = _controller(
            documentUri: _matchingUri,
          );
          expect(
            await service.provideFoldingRangesOrNull(controller: controller),
            isNull,
          );
          expect(untitled.calls, 0);
          controller.dispose();
        },
      );
    },
  );

  group('documentUri absence and plain-language regression', () {
    test('without a host documentUri only language selectors match', () async {
      final _Provider glob = _Provider(<MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 1, endLine: 2),
      ]);
      final _Provider language = _Provider(<MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 3, endLine: 4),
      ]);
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: glob,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: language,
      );
      final MonacoEditorController controller = _controller();
      final List<MonacoFoldingRange>? ranges = await service
          .provideFoldingRangesOrNull(controller: controller);
      expect(glob.calls, 0);
      expect(language.calls, 1);
      expect(ranges, hasLength(1));
      expect(ranges!.single.startLine, 3);
      controller.dispose();
    });

    test(
      'a plain language provider still answers when a documentUri is present',
      () async {
        final _Provider language = _Provider(<MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 1, endLine: 2),
        ]);
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: language,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final List<MonacoFoldingRange>? ranges = await service
            .provideFoldingRangesOrNull(controller: controller);
        expect(language.calls, 1);
        expect(ranges, hasLength(1));
        controller.dispose();
      },
    );
  });

  group('candidate ordering feeds the provider rank (folding.ts:79, syntaxRangeProvider.ts:66-93)', () {
    test(
      'the later-registered of two equal-score providers carries rank 0',
      () async {
        final _Provider first = _Provider(<MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 1, endLine: 2),
        ]);
        final _Provider second = _Provider(<MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 3, endLine: 4),
        ]);
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: first,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: second,
        );
        final MonacoEditorController controller = _controller();
        final List<MonacoFoldingRange>? ranges = await service
            .provideFoldingRangesOrNull(controller: controller);
        expect(ranges, hasLength(2));
        final MonacoFoldingRange top = ranges!.firstWhere(
          (MonacoFoldingRange range) => range.startLine == 1,
        );
        final MonacoFoldingRange other = ranges.firstWhere(
          (MonacoFoldingRange range) => range.startLine == 3,
        );
        expect(
          top.rank,
          1,
          reason: 'first registration ranks after the later one',
        );
        expect(other.rank, 0, reason: 'later registration is asked first');
        controller.dispose();
      },
    );

    test('an explicit higher priority carries rank 0', () async {
      final _Provider plain = _Provider(<MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 1, endLine: 2),
      ]);
      final _Provider prioritised = _Provider(<MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 3, endLine: 4),
      ]);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: plain,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: prioritised,
        priority: 99,
      );
      final MonacoEditorController controller = _controller();
      final List<MonacoFoldingRange>? ranges = await service
          .provideFoldingRangesOrNull(controller: controller);
      expect(ranges, hasLength(2));
      expect(
        ranges!
            .firstWhere((MonacoFoldingRange range) => range.startLine == 3)
            .rank,
        0,
      );
      controller.dispose();
    });

    test('a throwing provider is isolated from the others', () async {
      final _ThrowingProvider broken = _ThrowingProvider();
      final _Provider healthy = _Provider(<MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 1, endLine: 2),
      ]);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: broken,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: healthy,
      );
      final MonacoEditorController controller = _controller(
        documentUri: _matchingUri,
      );
      final List<MonacoFoldingRange>? ranges = await service
          .provideFoldingRangesOrNull(controller: controller);
      expect(broken.calls, 1);
      expect(ranges, hasLength(1));
      expect(ranges!.single.startLine, 1);
      controller.dispose();
    });
  });
}

class _ThrowingProvider implements FoldingRangeProvider {
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    throw StateError('boom');
  }
}
