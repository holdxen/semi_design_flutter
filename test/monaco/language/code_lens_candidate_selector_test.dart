// Candidate-driven provider selection on the code-lens production path.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/codelens/browser/codelensController.ts:149` —
//    `if (!this._languageFeaturesService.codeLensProvider.has(model)) return;`
//  * `src/vs/editor/contrib/codelens/browser/codelensController.ts:164` —
//    `for (const provider of …codeLensProvider.all(model))`, which feeds
//    `CodeLensModel`'s per-provider results and the `(line, provider rank,
//    column)` sort;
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
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _matchingUri = 'file:///work/lib/main.dart';

MonacoEditorController _controller({String? documentUri}) =>
    MonacoEditorController(
      text: 'a\nb\nc\nd\n',
      languageId: 'dart',
      documentUri: documentUri,
    );

MonacoCodeLens _lens(String id, int line) => MonacoCodeLens(
  range: Range(line, 1, line, 2),
  command: MonacoCommand(id: id, title: id),
);

class _Provider implements CodeLensProvider {
  _Provider(this.name, {this.lensLine = 1});

  final String name;
  final int lensLine;
  int calls = 0;

  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return <MonacoCodeLens>[_lens(name, lensLine)];
  }
}

class _ThrowingProvider implements CodeLensProvider {
  int calls = 0;

  @override
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    throw StateError('boom');
  }
}

List<String> _titles(List<MonacoCodeLens> lenses) => <String>[
  for (final MonacoCodeLens lens in lenses) lens.command!.title,
];

void main() {
  late CodeLensService service;

  setUp(() {
    service = CodeLensService();
  });

  group(
    'glob / relative-pattern / scheme selectors score on the code-lens path',
    () {
      test(
        'a glob-scoped provider answers when it matches the document URI',
        () async {
          // RED-before: `providersFor(languageId)` never selects a glob
          // filter, so `provideCodeLenses` asks nobody.
          final _Provider glob = _Provider('glob');
          service.registry.register(
            selector: const LanguageSelector.globPattern('**/main.dart'),
            provider: glob,
          );
          final MonacoEditorController controller = _controller(
            documentUri: _matchingUri,
          );
          final List<MonacoCodeLens> lenses = await service.provideCodeLenses(
            controller: controller,
          );
          expect(glob.calls, 1);
          expect(lenses, hasLength(1));
          controller.dispose();
        },
      );

      test('a non-matching glob provider is not asked while the language '
          'provider still answers', () async {
        // RED-before: the legacy path asks the glob provider anyway.
        final _Provider glob = _Provider('glob');
        final _Provider language = _Provider('language', lensLine: 3);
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
        final List<MonacoCodeLens> lenses = await service.provideCodeLenses(
          controller: controller,
        );
        expect(glob.calls, 0);
        expect(language.calls, 1);
        expect(lenses, hasLength(1));
        expect(lenses.single.range.startLineNumber, 3);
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
          final List<MonacoCodeLens> lenses = await service.provideCodeLenses(
            controller: controller,
          );
          expect(matching.calls, 1);
          expect(other.calls, 0);
          expect(lenses, hasLength(1));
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
            await service.provideCodeLenses(controller: controller),
            isEmpty,
          );
          expect(untitled.calls, 0);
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
      final List<MonacoCodeLens> lenses = await service.provideCodeLenses(
        controller: controller,
      );
      expect(glob.calls, 0);
      expect(language.calls, 1);
      expect(lenses, hasLength(1));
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
        final List<MonacoCodeLens> lenses = await service.provideCodeLenses(
          controller: controller,
        );
        expect(language.calls, 1);
        expect(lenses, hasLength(1));
        controller.dispose();
      },
    );
  });

  group('an unsynchronized model drops ordinary providers (model.ts:1629)', () {
    test('the 50 MB gate applies to the code-lens path', () async {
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
      final List<MonacoCodeLens> lenses = await service.provideCodeLenses(
        controller: big,
      );
      expect(ordinary.calls, 0, reason: 'languageSelector.ts:66-68');
      expect(allModels.calls, 1, reason: 'hasAccessToAllModels escapes');
      expect(lenses, hasLength(1));
      big.dispose();
      tooLarge.dispose();

      final Document small = Document.create('ab');
      final MonacoEditorController normal = MonacoEditorController(
        model: small,
        languageId: 'dart',
        documentUri: _matchingUri,
      );
      await service.provideCodeLenses(controller: normal);
      expect(ordinary.calls, 1, reason: 'the size gate alone caused the drop');
      normal.dispose();
      small.dispose();
    });
  });

  group('candidate ordering feeds the lens provider rank '
      '(codelensController.ts:164, CodeLensModel sort)', () {
    test(
      'the later-registered of two equal-score providers sorts first',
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
        final List<MonacoCodeLens> lenses = await service.provideCodeLenses(
          controller: controller,
        );
        expect(first.calls, 1);
        expect(second.calls, 1);
        // Both lenses sit on line 1 / column 1, so the `(line, provider
        // rank, column, order)` sort is decided by the candidate's
        // provider rank alone: later registration first.
        expect(_titles(lenses), <String>['second', 'first']);
        controller.dispose();
      },
    );

    test('an explicit higher priority is asked first', () async {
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
      final List<MonacoCodeLens> lenses = await service.provideCodeLenses(
        controller: controller,
      );
      expect(plain.calls, 1);
      expect(prioritised.calls, 1);
      expect(_titles(lenses), <String>['prioritised', 'plain']);
      controller.dispose();
    });

    test('a throwing provider is isolated from the others', () async {
      final _ThrowingProvider broken = _ThrowingProvider();
      final _Provider healthy = _Provider('healthy');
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
      final List<MonacoCodeLens> lenses = await service.provideCodeLenses(
        controller: controller,
      );
      expect(broken.calls, 1);
      expect(lenses, hasLength(1));
      expect(_titles(lenses), <String>['healthy']);
      controller.dispose();
    });
  });
}
