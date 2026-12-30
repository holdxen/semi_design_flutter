// Candidate-driven provider selection on the document-symbol production path.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/quickAccess/browser/gotoSymbolQuickAccess.ts:81,
//    :120, :128` — `if (this._languageFeaturesService.documentSymbolProvider
//    .has(model))` gates `provideWithTextEditor` / `waitForLanguageSymbol
//    Registry`;
//  * `src/vs/editor/contrib/documentSymbols/browser/outlineModel.ts:440-441` —
//    `const registry = …documentSymbolProvider; const provider =
//    registry.ordered(textModel);`, the list `OutlineModel.create` walks;
//  * `languageFeatureRegistry.ts:171-189` — the candidate is
//    `new MatchCandidate(model.uri, model.getLanguageId(), …)` scored with
//    `shouldSynchronizeModel(model)`;
//  * `languageSelector.ts:66-68` (sync gate), `:78-86` (`scheme`),
//    `:108-126` (glob / `IRelativePattern`).
//
// The port's `Document` has no URI of its own, so the candidate URI is the
// host's `MonacoEditorController.documentUri`. Before this change the service
// selected with `orderedEntriesFor(languageId)`, which cannot see a glob /
// relative-pattern / `scheme` filter at all — the tests marked "RED-before"
// fail on that baseline. `orderedOutlineProviders(languageId)` keeps its
// language-id-only behaviour for existing callers and tests.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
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

DocumentSymbol _sym(String name) => DocumentSymbol(
  name: name,
  range: Range(1, 1, 4, 2),
  selectionRange: Range(1, 1, 1, 2),
);

class _Provider implements DocumentSymbolProvider {
  _Provider(this.name);

  final String name;
  int calls = 0;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return <DocumentSymbol>[_sym(name)];
  }
}

class _ThrowingProvider implements DocumentSymbolProvider {
  int calls = 0;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    throw StateError('boom');
  }
}

List<String> _names(List<DocumentSymbol> symbols) => <String>[
  for (final DocumentSymbol symbol in symbols) symbol.name,
];

void main() {
  late DocumentSymbolService service;

  setUp(() {
    service = DocumentSymbolService();
  });

  group(
    'glob / relative-pattern / scheme selectors score on the document-symbol '
    'path',
    () {
      test(
        'a glob-scoped provider answers when it matches the document URI',
        () async {
          // RED-before: `orderedEntriesFor(languageId)` never selects a glob
          // filter, so `provideSymbols` asks nobody.
          final _Provider glob = _Provider('glob');
          service.registry.register(
            selector: const LanguageSelector.globPattern('**/main.dart'),
            provider: glob,
          );
          final MonacoEditorController controller = _controller(
            documentUri: _matchingUri,
          );
          final List<DocumentSymbol> symbols = await service.provideSymbols(
            controller: controller,
          );
          expect(glob.calls, 1);
          expect(_names(symbols), <String>['glob']);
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
        final List<DocumentSymbol> symbols = await service.provideSymbols(
          controller: controller,
        );
        expect(glob.calls, 0);
        expect(language.calls, 1);
        expect(_names(symbols), <String>['language']);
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
          final List<DocumentSymbol> symbols = await service.provideSymbols(
            controller: controller,
          );
          expect(matching.calls, 1);
          expect(other.calls, 0);
          expect(_names(symbols), <String>['matching']);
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
          expect(await service.provideSymbols(controller: controller), isEmpty);
          expect(untitled.calls, 0);
          controller.dispose();
        },
      );

      test(
        'the legacy SymbolInformation registry is scored the same way',
        () async {
          final _LegacyProvider glob = _LegacyProvider('glob');
          final _LegacyProvider language = _LegacyProvider('language');
          service.symbolInformationRegistry.register(
            selector: const LanguageSelector.globPattern('**/main.dart'),
            provider: glob,
          );
          service.symbolInformationRegistry.register(
            selector: const LanguageSelector.language('dart'),
            provider: language,
          );
          final MonacoEditorController controller = _controller(
            documentUri: 'file:///work/lib/other.txt',
          );
          final List<DocumentSymbol> symbols = await service.provideSymbols(
            controller: controller,
          );
          expect(glob.calls, 0, reason: 'the legacy registry scores globs too');
          expect(language.calls, 1);
          expect(_names(symbols), <String>['language']);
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
      final List<DocumentSymbol> symbols = await service.provideSymbols(
        controller: controller,
      );
      expect(glob.calls, 0);
      expect(language.calls, 1);
      expect(_names(symbols), <String>['language']);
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
        final List<DocumentSymbol> symbols = await service.provideSymbols(
          controller: controller,
        );
        expect(language.calls, 1);
        expect(_names(symbols), <String>['language']);
        controller.dispose();
      },
    );
  });

  group('an unsynchronized model drops ordinary providers (model.ts:1629)', () {
    test('the 50 MB gate applies to the document-symbol path', () async {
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
      final List<DocumentSymbol> symbols = await service.provideSymbols(
        controller: big,
      );
      expect(ordinary.calls, 0, reason: 'languageSelector.ts:66-68');
      expect(allModels.calls, 1, reason: 'hasAccessToAllModels escapes');
      expect(_names(symbols), <String>['all-models']);
      big.dispose();
      tooLarge.dispose();

      final Document small = Document.create('ab');
      final MonacoEditorController normal = MonacoEditorController(
        model: small,
        languageId: 'dart',
        documentUri: _matchingUri,
      );
      await service.provideSymbols(controller: normal);
      expect(ordinary.calls, 1, reason: 'the size gate alone caused the drop');
      normal.dispose();
      small.dispose();
    });
  });

  group('candidate ordering feeds the outline provider order '
      '(outlineModel.ts:440, _compareByScoreAndTime)', () {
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
        // Every provider returns the same range, so the stable top-level
        // sort keeps the provider order: `outlineModel.ts:440`'s
        // `registry.ordered(textModel)` is what feeds it.
        final List<DocumentSymbol> symbols = await service.provideSymbols(
          controller: controller,
        );
        expect(_names(symbols), <String>['second', 'first']);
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
      final List<DocumentSymbol> symbols = await service.provideSymbols(
        controller: controller,
      );
      expect(_names(symbols), <String>['prioritised', 'plain']);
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
      final List<DocumentSymbol> symbols = await service.provideSymbols(
        controller: controller,
      );
      expect(broken.calls, 1);
      expect(_names(symbols), <String>['healthy']);
      controller.dispose();
    });
  });
}

class _LegacyProvider implements SymbolInformationProvider {
  _LegacyProvider(this.name);

  final String name;
  int calls = 0;

  @override
  Future<List<SymbolInformation>?> provideSymbolInformation(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return <SymbolInformation>[
      SymbolInformation(name: name, kind: 'function', range: Range(1, 1, 4, 2)),
    ];
  }
}
