// Candidate-driven provider selection on the inlay-hint production path.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts:189` —
//    `if (!model || !this._languageFeaturesService.inlayHintsProvider.has(model))
//    return;` gates the whole provide pass;
//  * `:250-260` — the session subscribes `provider.onDidChangeInlayHints`
//    only for the providers that gate let through;
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHints.ts:76` —
//    `InlayHintsFragments.create` walks `registry.ordered(model).reverse()`;
//  * `languageFeatureRegistry.ts:171-189` — the candidate is
//    `new MatchCandidate(model.uri, model.getLanguageId(), …)` scored with
//    `shouldSynchronizeModel(model)`;
//  * `languageSelector.ts:66-68` (sync gate), `:78-86` (`scheme`),
//    `:108-126` (glob / `IRelativePattern`).
//
// The port's `Document` has no URI of its own, so the candidate URI is the
// host's `MonacoEditorController.documentUri`. Before this change the service
// selected with `registry.providersFor(languageId)`, which cannot see a glob /
// relative-pattern / `scheme` filter at all — the tests marked "RED-before"
// fail on that baseline.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _matchingUri = 'file:///work/lib/main.dart';

MonacoEditorController _controller({String? documentUri}) =>
    MonacoEditorController(
      text: 'a\nb\nc\nd\n',
      languageId: 'dart',
      documentUri: documentUri,
    );

MonacoInlayHint _hint(String label) =>
    MonacoInlayHint(position: const Position(1, 1), label: label);

Range _range() => Range(1, 1, 4, 2);

class _Provider implements InlayHintProvider {
  _Provider(this.name);

  final String name;
  int calls = 0;

  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    calls++;
    return <MonacoInlayHint>[_hint(name)];
  }
}

void main() {
  late InlayHintService service;

  setUp(() {
    service = InlayHintService();
  });

  group(
    'glob / relative-pattern / scheme selectors score on the inlay path',
    () {
      test(
        'a glob-scoped provider answers when it matches the document URI',
        () async {
          // RED-before: `providersFor(languageId)` never selects a glob
          // filter, so `provideHints` asks nobody.
          final _Provider glob = _Provider('glob');
          service.registry.register(
            selector: const LanguageSelector.globPattern('**/main.dart'),
            provider: glob,
          );
          final MonacoEditorController controller = _controller(
            documentUri: _matchingUri,
          );
          final List<MonacoInlayHint> hints = await service.provideHints(
            controller: controller,
            range: _range(),
          );
          expect(glob.calls, 1);
          expect(hints, hasLength(1));
          controller.dispose();
        },
      );

      test('a non-matching glob provider is not asked while the language '
          'provider still answers', () async {
        // RED-before: the legacy path asks the glob provider anyway.
        final _Provider glob = _Provider('glob');
        final _Provider language = _Provider('language');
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
        final List<MonacoInlayHint> hints = await service.provideHints(
          controller: controller,
          range: _range(),
        );
        expect(glob.calls, 0);
        expect(language.calls, 1);
        expect(hints.single.label, 'language');
        controller.dispose();
      });

      test(
        'a relative-pattern provider answers only for its base directory',
        () async {
          final _Provider matching = _Provider('matching');
          final _Provider other = _Provider('other');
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
          final List<MonacoInlayHint> hints = await service.provideHints(
            controller: controller,
            range: _range(),
          );
          expect(matching.calls, 1);
          expect(other.calls, 0);
          expect(hints, hasLength(1));
          controller.dispose();
        },
      );

      test(
        'a scheme filter that does not match the document is not asked',
        () async {
          // RED-before: the legacy `matches` ignores `scheme`.
          final _Provider untitled = _Provider('untitled');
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
            await service.provideHints(controller: controller, range: _range()),
            isEmpty,
          );
          expect(untitled.calls, 0);
          controller.dispose();
        },
      );

      test(
        'the fragment pass (inlayHints.ts:76) uses the same selection',
        () async {
          final _Provider glob = _Provider('glob');
          final _Provider language = _Provider('language');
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
          final InlayHintsFragments fragments = await service.provideFragments(
            controller: controller,
            ranges: <Range>[_range()],
          );
          expect(glob.calls, 0);
          expect(language.calls, 1);
          expect(
            fragments.items.map((InlayHintItem item) => item.hint.label),
            <String>['language'],
          );
          fragments.dispose();
          controller.dispose();
        },
      );
    },
  );

  group('documentUri absence and plain-language regression', () {
    test('without a host documentUri only language selectors match', () async {
      final _Provider glob = _Provider('glob');
      final _Provider language = _Provider('language');
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: glob,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: language,
      );
      final MonacoEditorController controller = _controller();
      final List<MonacoInlayHint> hints = await service.provideHints(
        controller: controller,
        range: _range(),
      );
      expect(glob.calls, 0);
      expect(language.calls, 1);
      expect(hints, hasLength(1));
      controller.dispose();
    });

    test(
      'a plain language provider still answers when a documentUri is present',
      () async {
        final _Provider language = _Provider('language');
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: language,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final List<MonacoInlayHint> hints = await service.provideHints(
          controller: controller,
          range: _range(),
        );
        expect(language.calls, 1);
        expect(hints, hasLength(1));
        controller.dispose();
      },
    );
  });

  group('an unsynchronized model drops ordinary providers (model.ts:1629)', () {
    test('the 50 MB gate applies to the inlay-hint path', () async {
      final _Provider ordinary = _Provider('ordinary');
      final _Provider allModels = _Provider('all-models');
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: ordinary,
      );
      service.registry.register(
        selector: const LanguageSelector.language(
          'dart',
          hasAccessToAllModels: true,
        ),
        provider: allModels,
      );
      final Document tooLarge = Document.create('a' * (kModelSyncLimit + 1));
      final MonacoEditorController big = MonacoEditorController(
        model: tooLarge,
        languageId: 'dart',
        documentUri: _matchingUri,
      );
      await service.provideHints(controller: big, range: _range());
      expect(ordinary.calls, 0, reason: 'languageSelector.ts:66-68');
      expect(allModels.calls, 1, reason: 'hasAccessToAllModels escapes');
      big.dispose();
      tooLarge.dispose();

      final Document small = Document.create('ab');
      final MonacoEditorController normal = MonacoEditorController(
        model: small,
        languageId: 'dart',
        documentUri: _matchingUri,
      );
      await service.provideHints(controller: normal, range: _range());
      expect(ordinary.calls, 1, reason: 'the size gate alone caused the drop');
      normal.dispose();
      small.dispose();
    });
  });

  group(
    'candidate ordering feeds the fragment provider order (inlayHints.ts:76)',
    () {
      test(
        'the later-registered of two equal-score providers comes first',
        () async {
          final _Provider first = _Provider('first');
          final _Provider second = _Provider('second');
          service.registry.register(
            selector: const LanguageSelector.language('dart'),
            provider: first,
          );
          service.registry.register(
            selector: const LanguageSelector.language('dart'),
            provider: second,
          );
          final MonacoEditorController controller = _controller(
            documentUri: _matchingUri,
          );
          final List<MonacoInlayHint> hints = await service.provideHints(
            controller: controller,
            range: _range(),
          );
          expect(hints.map((MonacoInlayHint hint) => hint.label), <String>[
            'second',
            'first',
          ]);
          controller.dispose();
        },
      );

      test('an explicit higher priority comes first', () async {
        final _Provider plain = _Provider('plain');
        final _Provider prioritised = _Provider('prioritised');
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: plain,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: prioritised,
          priority: 99,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final List<MonacoInlayHint> hints = await service.provideHints(
          controller: controller,
          range: _range(),
        );
        expect(hints.map((MonacoInlayHint hint) => hint.label), <String>[
          'prioritised',
          'plain',
        ]);
        controller.dispose();
      });
    },
  );
}
