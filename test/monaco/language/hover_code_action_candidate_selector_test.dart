// Candidate-driven provider selection on the hover and code-action production
// paths.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/hover/browser/getHover.ts:37-53` —
//    `getHoverProviderResultsAsAsyncIterable` builds its provider list with
//    `registry.ordered(model, recursive)` and maps it with
//    `providers.map((provider, index) => executeProvider(provider, index,
//    model, position, token))`, so the `ordinal` a result carries is the index
//    inside that *ordered* list. `getHover` and the `_executeHoverProvider`
//    command funnel through it with the default `recursive = false`
//    (`:51-54`); only `_executeHoverProvider_recursive` passes `true`
//    (`:56-59`).
//  * `recursive` only changes the exclusive-selector takeover
//    (`languageFeatureRegistry.ts:191-203`): with `recursive` a matching
//    exclusive selector scores 0 instead of zeroing every other entry. The
//    candidate path models the non-recursive takeover, and the port has no
//    recursive hover entry point, so `recursive = false` is what is mirrored.
//  * `src/vs/editor/contrib/codeAction/browser/codeAction.ts:181-191` —
//    `getCodeActionProviders` walks `registry.all(model)` and then drops the
//    providers whose `providedCodeActionKinds` cannot contribute;
//    `getCodeActions` (`:100-175`) maps that list in order and keeps it in
//    `allActions`. The `_executeCodeActionProvider` command (`:351-369`)
//    fetches `codeActionProvider` off `ILanguageFeaturesService` and funnels
//    through the same `getCodeActions`.
//  * `languageFeatureRegistry.ts:104-120` (`all`), `:134-136` (`ordered`),
//    `:171-203` (`_updateScores`: `new MatchCandidate(model.uri,
//    model.getLanguageId(), …)` scored with `shouldSynchronizeModel(model)`),
//    `:210-232` (`_compareByScoreAndTime`).
//  * `languageSelector.ts:66-68` (sync gate), `:78-86` (`scheme`),
//    `:108-126` (glob / `IRelativePattern`).
//
// Before this change both services selected with `registry.providersFor
// (languageId)`, which scores no selector at all: it cannot see a glob or
// relative-pattern filter, ignores `scheme`, and never applies the 50 MB
// synchronization gate. The tests marked "RED-before" fail on that baseline.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _matchingUri = 'file:///work/lib/main.dart';
const String _documentUri = 'file:///work/main.dart';

class _Hover implements HoverProvider {
  _Hover(this.name);

  final String name;
  int calls = 0;

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return MonacoHover(contents: name);
  }
}

class _Actions implements CodeActionProvider {
  _Actions(this.title);

  final String title;
  int calls = 0;

  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    calls++;
    return <CodeAction>[CodeAction(title: title)];
  }
}

MonacoEditorController _controller({String? documentUri}) =>
    MonacoEditorController(
      text: 'foo bar\nbaz qux',
      languageId: 'dart',
      documentUri: documentUri,
    );

Future<MonacoHover?> _hover(
  HoverService service,
  MonacoEditorController controller,
) => service.provideHover(
  controller: controller,
  position: const Position(1, 2),
);

Future<List<CodeAction>> _actions(
  CodeActionService service,
  MonacoEditorController controller,
) => service.provideCodeActions(
  controller: controller,
  range: Range(1, 1, 1, 4),
);

void main() {
  group('glob / relative-pattern / scheme selectors score on the hover path', () {
    test('a glob-scoped provider answers when it matches the document URI', () async {
      // RED-before: `providersFor(languageId)` never selects a glob filter
      // (`matches` returns false for a `globPattern` with no language), so the
      // provider is never asked.
      final _Hover glob = _Hover('glob');
      final HoverService service = HoverService();
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: glob,
      );
      final MonacoEditorController controller = _controller(
        documentUri: _matchingUri,
      );
      final MonacoHover? hover = await _hover(service, controller);
      expect(glob.calls, 1);
      expect(hover, isNotNull);
      controller.dispose();
    });

    test(
      'a glob-scoped provider is not asked for a non-matching URI',
      () async {
        final _Hover glob = _Hover('glob');
        final HoverService service = HoverService();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );
        final MonacoEditorController controller = _controller(
          documentUri: 'file:///work/test/other.dart',
        );
        expect(await _hover(service, controller), isNull);
        expect(glob.calls, 0);
        controller.dispose();
      },
    );

    test(
      'a relative-pattern provider answers only for its base directory',
      () async {
        final _Hover matching = _Hover('matching');
        final _Hover other = _Hover('other');
        final HoverService service = HoverService();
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
        final MonacoHover? hover = await _hover(service, controller);
        expect(matching.calls, 1);
        expect(other.calls, 0);
        expect(hover, isNotNull);
        controller.dispose();
      },
    );

    test(
      'a scheme filter that does not match the document is not asked',
      () async {
        // RED-before: the language-id-only `matches` reads only the `language`
        // field, so a `{language, scheme}` registration whose scheme cannot
        // match still answered.
        final _Hover wrongScheme = _Hover('wrong-scheme');
        final _Hover rightScheme = _Hover('right-scheme');
        final HoverService service = HoverService();
        service.registry.register(
          selector: const LanguageSelector.filter(
            language: 'dart',
            scheme: 'untitled',
          ),
          provider: wrongScheme,
        );
        service.registry.register(
          selector: const LanguageSelector.filter(
            language: 'dart',
            scheme: 'file',
          ),
          provider: rightScheme,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final MonacoHover? hover = await _hover(service, controller);
        expect(wrongScheme.calls, 0);
        expect(rightScheme.calls, 1);
        expect(hover, isNotNull);
        controller.dispose();
      },
    );

    test(
      'a scheme-only registration is selected by the candidate URI',
      () async {
        // RED-before: a filter with no `language` has nothing for `matches(id)`
        // to compare, so the legacy path dropped it entirely.
        final _Hover schemeOnly = _Hover('scheme-only');
        final HoverService service = HoverService();
        service.registry.register(
          selector: const LanguageSelector.filter(scheme: 'file'),
          provider: schemeOnly,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final MonacoHover? hover = await _hover(service, controller);
        expect(schemeOnly.calls, 1);
        expect(hover, isNotNull);
        controller.dispose();
      },
    );
  });

  group('glob / relative-pattern / scheme selectors score on the codeAction path', () {
    test(
      'a glob-scoped provider answers when it matches the document URI',
      () async {
        // RED-before: `providersFor(languageId)` never selects a glob filter.
        final _Actions glob = _Actions('glob');
        final CodeActionService service = CodeActionService();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final List<CodeAction> actions = await _actions(service, controller);
        expect(glob.calls, 1);
        expect(actions.single.title, 'glob');
        controller.dispose();
      },
    );

    test(
      'a glob-scoped provider is not asked for a non-matching URI',
      () async {
        final _Actions glob = _Actions('glob');
        final CodeActionService service = CodeActionService();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );
        final MonacoEditorController controller = _controller(
          documentUri: 'file:///work/test/other.dart',
        );
        expect(await _actions(service, controller), isEmpty);
        expect(glob.calls, 0);
        controller.dispose();
      },
    );

    test(
      'a relative-pattern provider answers only for its base directory',
      () async {
        final _Actions matching = _Actions('matching');
        final _Actions other = _Actions('other');
        final CodeActionService service = CodeActionService();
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
        final List<CodeAction> actions = await _actions(service, controller);
        expect(matching.calls, 1);
        expect(other.calls, 0);
        expect(actions.single.title, 'matching');
        controller.dispose();
      },
    );

    test(
      'a scheme filter that does not match the document is not asked',
      () async {
        // RED-before: the language-id-only `matches` ignores `scheme`.
        final _Actions wrongScheme = _Actions('wrong-scheme');
        final _Actions rightScheme = _Actions('right-scheme');
        final CodeActionService service = CodeActionService();
        service.registry.register(
          selector: const LanguageSelector.filter(
            language: 'dart',
            scheme: 'untitled',
          ),
          provider: wrongScheme,
        );
        service.registry.register(
          selector: const LanguageSelector.filter(
            language: 'dart',
            scheme: 'file',
          ),
          provider: rightScheme,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final List<CodeAction> actions = await _actions(service, controller);
        expect(wrongScheme.calls, 0);
        expect(rightScheme.calls, 1);
        expect(actions.single.title, 'right-scheme');
        controller.dispose();
      },
    );

    test(
      'a scheme-only registration is selected by the candidate URI',
      () async {
        // RED-before: a filter with no `language` is dropped by `matches(id)`.
        final _Actions schemeOnly = _Actions('scheme-only');
        final CodeActionService service = CodeActionService();
        service.registry.register(
          selector: const LanguageSelector.filter(scheme: 'file'),
          provider: schemeOnly,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final List<CodeAction> actions = await _actions(service, controller);
        expect(schemeOnly.calls, 1);
        expect(actions.single.title, 'scheme-only');
        controller.dispose();
      },
    );
  });

  group('an unsynchronized model drops ordinary providers on both paths', () {
    test('hover path (HoverService.provideHover)', () async {
      final _Hover ordinary = _Hover('ordinary');
      final _Hover allModels = _Hover('all-models');
      final HoverService service = HoverService();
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
        documentUri: _documentUri,
      );
      final MonacoHover? hover = await _hover(service, big);
      expect(
        hover,
        isNotNull,
        reason: 'the hasAccessToAllModels registration survives the gate',
      );
      expect(
        ordinary.calls,
        0,
        reason: 'languageSelector.ts:66-68: score 0 without synchronization',
      );
      expect(
        allModels.calls,
        1,
        reason: 'hasAccessToAllModels escapes the gate',
      );
      big.dispose();
      tooLarge.dispose();

      // Control: the same registry on a small model still asks the ordinary
      // provider, so the drop above is the size gate alone.
      final Document small = Document.create('ab');
      final MonacoEditorController normal = MonacoEditorController(
        model: small,
        languageId: 'dart',
        documentUri: _documentUri,
      );
      await _hover(service, normal);
      expect(ordinary.calls, 1, reason: 'control: an ordinary model is synced');
      normal.dispose();
      small.dispose();
    });

    test('codeAction path (CodeActionService.provideCodeActions)', () async {
      final _Actions ordinary = _Actions('ordinary');
      final _Actions allModels = _Actions('all-models');
      final CodeActionService service = CodeActionService();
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
        documentUri: _documentUri,
      );
      final List<CodeAction> actions = await _actions(service, big);
      expect(
        actions.single.title,
        'all-models',
        reason: 'the hasAccessToAllModels registration survives the gate',
      );
      expect(
        ordinary.calls,
        0,
        reason: 'languageSelector.ts:66-68: score 0 without synchronization',
      );
      expect(
        allModels.calls,
        1,
        reason: 'hasAccessToAllModels escapes the gate',
      );
      big.dispose();
      tooLarge.dispose();

      final Document small = Document.create('ab');
      final MonacoEditorController normal = MonacoEditorController(
        model: small,
        languageId: 'dart',
        documentUri: _documentUri,
      );
      await _actions(service, normal);
      expect(ordinary.calls, 1, reason: 'control: an ordinary model is synced');
      normal.dispose();
      small.dispose();
    });
  });

  group('ordering follows the candidate score, not registration priority', () {
    test('hover ordinals follow the score-ordered provider list', () async {
      // Registered wildcard-first: the legacy `providersFor` order is
      // registration order (both priorities are 0), the candidate order is
      // `_compareByScoreAndTime` — the exact `language` filter scores 10 and
      // the `'*'` filter scores 5 (`languageSelector.ts:45-60`), so the exact
      // provider comes first. Upstream's ordinal is the index inside that
      // ordered list (`getHover.ts:40`).
      final _Hover wildcard = _Hover('wildcard');
      final _Hover exact = _Hover('exact');
      final HoverService service = HoverService();
      service.registry.register(
        selector: const LanguageSelector.language('*'),
        provider: wildcard,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: exact,
      );
      final MonacoEditorController controller = _controller(
        documentUri: _matchingUri,
      );
      final MonacoHover? hover = await _hover(service, controller);
      expect(wildcard.calls, 1);
      expect(exact.calls, 1);
      expect(
        <String>[
          for (final MonacoHoverPart part in hover!.parts)
            (part.provider as _Hover).name,
        ],
        <String>['exact', 'wildcard'],
        reason: 'score 10 before score 5, per _compareByScoreAndTime',
      );
      expect(
        <int>[for (final MonacoHoverPart part in hover.parts) part.ordinal],
        <int>[0, 1],
        reason:
            'the ordinal is the index inside the ordered list '
            '(getHover.ts:40)',
      );
      controller.dispose();
    });

    test('code actions merge in candidate order', () async {
      // Same registry shape as the hover ordering test: the exact language
      // filter (10) must precede the `'*'` filter (5) in the merged list.
      final _Actions wildcard = _Actions('wildcard');
      final _Actions exact = _Actions('exact');
      final CodeActionService service = CodeActionService();
      service.registry.register(
        selector: const LanguageSelector.language('*'),
        provider: wildcard,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: exact,
      );
      final MonacoEditorController controller = _controller(
        documentUri: _matchingUri,
      );
      final List<CodeAction> actions = await _actions(service, controller);
      expect(
        <String>[for (final CodeAction action in actions) action.title],
        <String>['exact', 'wildcard'],
        reason:
            'getCodeActions keeps registry.all(model) order '
            '(codeAction.ts:184)',
      );
      controller.dispose();
    });
  });

  group('plain-language registrations keep working', () {
    test(
      'a plain language hover provider answers without a documentUri',
      () async {
        final _Hover plain = _Hover('plain');
        final HoverService service = HoverService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: plain,
        );
        final MonacoEditorController controller = _controller();
        final MonacoHover? hover = await _hover(service, controller);
        expect(plain.calls, 1);
        expect(hover, isNotNull);
        controller.dispose();
      },
    );

    test(
      'a plain language codeAction provider answers without a documentUri',
      () async {
        final _Actions plain = _Actions('plain');
        final CodeActionService service = CodeActionService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: plain,
        );
        final MonacoEditorController controller = _controller();
        final List<CodeAction> actions = await _actions(service, controller);
        expect(plain.calls, 1);
        expect(actions.single.title, 'plain');
        controller.dispose();
      },
    );

    test(
      'the legacy providersFor(languageId) API is unchanged for callers',
      () async {
        final _Hover plain = _Hover('plain');
        final _Hover other = _Hover('other');
        final HoverService service = HoverService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: plain,
        );
        service.registry.register(
          selector: const LanguageSelector.language('json'),
          provider: other,
        );
        expect(service.registry.providersFor('dart'), <HoverProvider>[plain]);
        expect(service.registry.providersFor('json'), <HoverProvider>[other]);
        expect(service.registry.hasProvidersFor('dart'), isTrue);
        expect(service.registry.hasProvidersFor('rust'), isFalse);
      },
    );
  });
}
