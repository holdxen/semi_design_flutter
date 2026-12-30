// Candidate-driven provider selection on the completion production path.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/suggest/browser/suggest.ts:293` —
//    `provideSuggestionItems` (the item-production path the port's
//    `CompletionService.provideCompletions` mirrors) walks
//    `registry.orderedGroups(model)`, i.e. groups ordered by the score
//    computed for the *model*;
//  * `suggestModel.ts:232` and `suggestInlineCompletions.ts:233` —
//    `completionProvider.all(model)` for the trigger-character gates;
//  * `suggestModel.ts:337,444`, `codeEditorWidget.ts:2407` —
//    `completionProvider.has(model)`;
//  * `languageFeatureRegistry.ts:171-189` — every one of those builds the
//    candidate `new MatchCandidate(model.uri, model.getLanguageId(), …)`
//    scored with `shouldSynchronizeModel(model)`;
//  * `languageSelector.ts:66-68` (sync gate), `:78-86` (`scheme`),
//    `:108-126` (glob / `IRelativePattern` against `candidateUri.fsPath`).
//
// The port's `Document` has no URI of its own, so the candidate URI is the
// host's `MonacoEditorController.documentUri`. Before this change
// `provideCompletions` selected with `registry.providersFor(languageId)`,
// whose `LanguageSelector.matches` only ever sees the language id — a
// path/scheme-scoped completion provider could therefore neither be
// selected (glob/relative-pattern/scheme) nor excluded (mismatching
// scheme). The tests below marked "RED-before" fail on that baseline.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

const String _matchingUri = 'file:///work/lib/main.dart';

class _Provider implements CompletionProvider {
  _Provider(this.label, {this.log});

  final String label;

  /// Call-order log: `provideCompletions` sorts the merged items with
  /// upstream's suggest comparator, so *provider* order is only observable
  /// through the order the providers are asked in.
  final List<String>? log;
  int calls = 0;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    log?.add(label);
    return CompletionList(
      items: <CompletionItem>[CompletionItem(label: label)],
    );
  }
}

class _ThrowingProvider implements CompletionProvider {
  int calls = 0;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    throw StateError('boom');
  }
}

MonacoEditorController _controller({String? documentUri}) =>
    MonacoEditorController(
      text: 'ab',
      languageId: 'dart',
      documentUri: documentUri,
    );

Future<CompletionList?> _complete(
  CompletionService service,
  MonacoEditorController controller, {
  Set<CompletionProvider>? providerFilter,
}) => service.provideCompletions(
  controller: controller,
  position: const Position(1, 2),
  providerFilter: providerFilter,
);

void main() {
  late CompletionService service;

  setUp(() {
    service = CompletionService();
  });

  group(
    'glob / relative-pattern / scheme selectors score on the completion path',
    () {
      test(
        'a glob-scoped provider answers when it matches the document URI',
        () async {
          // RED-before: `providersFor(languageId)` never selects a glob filter.
          final _Provider glob = _Provider('glob');
          service.registry.register(
            selector: const LanguageSelector.globPattern('**/main.dart'),
            provider: glob,
          );
          final MonacoEditorController controller = _controller(
            documentUri: _matchingUri,
          );
          final CompletionList? list = await _complete(service, controller);
          expect(glob.calls, 1);
          expect(list!.items.single.label, 'glob');
          controller.dispose();
        },
      );

      test('a non-matching glob provider is not asked while the language provider still answers', () async {
        // RED-before: the legacy path asks the glob provider anyway (its
        // `matches` cannot see the glob) and returns its items too.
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
        final CompletionList? list = await _complete(service, controller);
        expect(glob.calls, 0);
        expect(language.calls, 1);
        expect(list!.items.single.label, 'language');
        controller.dispose();
      });

      test(
        'a relative-pattern provider answers only for its base directory',
        () async {
          final _Provider matching = _Provider('relative-match');
          final _Provider other = _Provider('relative-other');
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
          final CompletionList? list = await _complete(service, controller);
          expect(matching.calls, 1);
          expect(other.calls, 0);
          expect(list!.items.single.label, 'relative-match');
          controller.dispose();
        },
      );

      test(
        'a scheme filter matches the document scheme and is asked',
        () async {
          final _Provider file = _Provider('file-scheme');
          service.registry.register(
            selector: const LanguageSelector.filter(
              language: 'dart',
              scheme: 'file',
            ),
            provider: file,
          );
          final MonacoEditorController controller = _controller(
            documentUri: _matchingUri,
          );
          final CompletionList? list = await _complete(service, controller);
          expect(file.calls, 1);
          expect(list!.items.single.label, 'file-scheme');
          controller.dispose();
        },
      );

      test(
        'a provider whose scheme filter does not match is not asked',
        () async {
          // RED-before: the legacy `matches` ignores `scheme`, so the provider
          // answers for every document of its language.
          final _Provider untitled = _Provider('untitled-only');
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
          final CompletionList? list = await _complete(service, controller);
          expect(untitled.calls, 0);
          expect(list, isNull);
          controller.dispose();
        },
      );
    },
  );

  group('documentUri absence and plain-language regression', () {
    test('without a host documentUri only language selectors match', () async {
      // RED-before this asserts the *negative* half: with no URI the glob
      // provider must stay unselected, while the plain provider keeps
      // answering exactly as before (the preservation guarantee).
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
      final CompletionList? list = await _complete(service, controller);
      expect(glob.calls, 0);
      expect(language.calls, 1);
      expect(list!.items.single.label, 'language');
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
        final CompletionList? list = await _complete(service, controller);
        expect(language.calls, 1);
        expect(list!.items.single.label, 'language');
        controller.dispose();
      },
    );
  });

  group('candidate ordering (languageFeatureRegistry.ts:210-232)', () {
    test(
      'equal-score providers keep the later-registration-first order',
      () async {
        final List<String> order = <String>[];
        final _Provider first = _Provider('first', log: order);
        final _Provider second = _Provider('second', log: order);
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: first,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: second,
        );
        final MonacoEditorController controller = _controller();
        final CompletionList? list = await _complete(service, controller);
        expect(
          order,
          <String>['second', 'first'],
          reason:
              'equal scores tie-break on registration order '
              '(`_compareByScoreAndTime`, later registration first)',
        );
        expect(list, isNotNull);
        controller.dispose();
      },
    );

    test('an explicit higher priority still sorts first', () async {
      final List<String> order = <String>[];
      final _Provider low = _Provider('low', log: order);
      final _Provider high = _Provider('high', log: order);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: low,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: high,
        priority: 99,
      );
      final MonacoEditorController controller = _controller();
      final CompletionList? list = await _complete(service, controller);
      expect(order, <String>['high', 'low']);
      expect(list, isNotNull);
      controller.dispose();
    });

    test('an explicit priority below the selector score ranks after a default registration', () async {
      // `_effectiveScore` (`language_features.dart`): a default registration
      // scores the upstream selector score (10 for an exact `language`), an
      // explicit `priority: 5` stays 5 — so the default one sorts first on
      // the candidate path. RED-before: the legacy path ranks 5 above 0.
      final List<String> order = <String>[];
      final _Provider explicit = _Provider('priority-5', log: order);
      final _Provider fallback = _Provider('default', log: order);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: explicit,
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: fallback,
      );
      final MonacoEditorController controller = _controller();
      final CompletionList? list = await _complete(service, controller);
      expect(
        order,
        <String>['default', 'priority-5'],
        reason:
            'an explicit priority below the selector score (10) ranks '
            'after a default registration on the candidate path',
      );
      expect(list, isNotNull);
      controller.dispose();
    });
  });

  group('preserved behaviour on the candidate path', () {
    test('providerFilter still restricts the asked providers', () async {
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
        documentUri: _matchingUri,
      );
      // Both match the candidate; the filter alone decides who is asked
      // (`suggest.ts:306-308`), including for the path-scoped provider.
      final CompletionList? onlyGlob = await _complete(
        service,
        controller,
        providerFilter: <CompletionProvider>{glob},
      );
      expect(glob.calls, 1);
      expect(language.calls, 0);
      expect(onlyGlob!.items.single.label, 'glob');
      final CompletionList? onlyLanguage = await _complete(
        service,
        controller,
        providerFilter: <CompletionProvider>{language},
      );
      expect(glob.calls, 1);
      expect(language.calls, 1);
      expect(onlyLanguage!.items.single.label, 'language');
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
      final CompletionList? list = await _complete(service, controller);
      expect(broken.calls, 1);
      expect(list!.items.single.label, 'healthy');
      controller.dispose();
    });
  });
}
