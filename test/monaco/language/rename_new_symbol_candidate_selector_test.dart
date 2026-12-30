// Candidate-driven provider selection on the rename and new-symbol-name
// production paths.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/rename/browser/rename.ts:52-54` —
//    `RenameSkeleton` builds its provider list with `registry.ordered(model)`
//    (the constructor's `this._providers = registry.ordered(model)`), so the
//    location and edit phases walk the *scored* list, not a language-id list.
//  * `rename.ts:117-120` — `hasProvider(registry, model)` is
//    `registry.ordered(model).length > 0`; the registry counterpart
//    `has(model)` is `all(model).length > 0`
//    (`languageFeatureRegistry.ts:92-94`), both candidate-scored.
//  * `rename.ts:246` — the rename widget reads its suggestion providers with
//    `this._languageFeaturesService.newSymbolNamesProvider.all(model)`
//    (`languageFeatureRegistry.ts:104-120`: `_updateScores(model, false)`
//    then every entry with `_score > 0`).
//  * `languageFeatureRegistry.ts:134-136` (`ordered`), `:171-203`
//    (`_updateScores`: `new MatchCandidate(model.uri, model.getLanguageId(), …)`
//    scored with `shouldSynchronizeModel(model)`), `:210-232`
//    (`_compareByScoreAndTime`).
//  * `languageSelector.ts:66-68` (sync gate), `:78-86` (`scheme`),
//    `:108-126` (glob / `IRelativePattern`).
//
// Before this change `RenameSkeleton` selected with
// `registry.providersFor(languageId)`, `RenameService.hasProvider` with
// `registry.hasProvidersFor(controller.languageId)` and
// `NewSymbolNameService.provideNewSymbolNames` with
// `registry.providersFor(controller.languageId)`: none of them scores a
// selector, so a glob / relative-pattern / scheme filter is invisible and the
// 50 MB synchronization gate never applies. The tests marked "RED-before"
// fail on that baseline.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/new_symbol_name.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _matchingUri = 'file:///work/lib/main.dart';
const String _documentUri = 'file:///work/main.dart';

class _Rename implements RenameProvider {
  _Rename(this.name, {this.returnEdits = true, this.order});

  final String name;
  final bool returnEdits;

  /// Walk-order recorder shared by the providers of one ordering test.
  final List<String>? order;
  int calls = 0;

  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async {
    calls++;
    order?.add(name);
    if (!returnEdits) return null;
    return <MonacoTextEdit>[
      MonacoTextEdit(range: Range(1, 1, 1, 4), newText: newName),
    ];
  }
}

class _Names implements NewSymbolNameProvider {
  _Names(this.name);

  final String name;
  int calls = 0;

  @override
  Future<List<NewSymbolName>?> provideNewSymbolNames(
    Document model,
    Range range,
    NewSymbolNameTriggerKind triggerKind,
    CancellationToken token,
  ) async {
    calls++;
    return <NewSymbolName>[NewSymbolName(newSymbolName: '$name-name')];
  }
}

MonacoEditorController _controller({String? documentUri}) =>
    MonacoEditorController(
      text: 'foo bar\nbaz qux',
      languageId: 'dart',
      documentUri: documentUri,
    );

Future<RenameWorkspaceResult> _rename(
  RenameService service,
  MonacoEditorController controller,
) => service.rawRename(
  controller: controller,
  position: const Position(1, 2),
  newName: 'renamed',
);

Future<List<NewSymbolName>> _names(
  NewSymbolNameService service,
  MonacoEditorController controller,
) => service.provideNewSymbolNames(
  controller: controller,
  range: Range(1, 1, 1, 4),
);

void main() {
  group('glob / relative-pattern / scheme selectors score on the rename path', () {
    test('a glob-scoped provider answers when it matches the document URI', () async {
      // RED-before: `providersFor(languageId)` never selects a glob filter
      // (`matches` returns false for a `globPattern` with no language), so the
      // skeleton never asks the provider.
      final _Rename glob = _Rename('glob');
      final RenameService service = RenameService();
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: glob,
      );
      final MonacoEditorController controller = _controller(
        documentUri: _matchingUri,
      );
      final RenameWorkspaceResult result = await _rename(service, controller);
      expect(glob.calls, 1);
      expect(result.rejectReason, isNull);
      controller.dispose();
    });

    test(
      'a glob-scoped provider is not asked for a non-matching URI',
      () async {
        final _Rename glob = _Rename('glob');
        final RenameService service = RenameService();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );
        final MonacoEditorController controller = _controller(
          documentUri: 'file:///work/test/other.dart',
        );
        await _rename(service, controller);
        expect(glob.calls, 0);
        controller.dispose();
      },
    );

    test(
      'a relative-pattern provider answers only for its base directory',
      () async {
        final _Rename matching = _Rename('matching');
        final _Rename other = _Rename('other');
        final RenameService service = RenameService();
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
        await _rename(service, controller);
        expect(matching.calls, 1);
        expect(other.calls, 0);
        controller.dispose();
      },
    );

    test(
      'a scheme filter that does not match the document is not asked',
      () async {
        // RED-before: the language-id-only `matches` reads only the `language`
        // field, so the wrong-scheme provider (registered later, hence first
        // on the legacy later-registration-first tie) still answered.
        final _Rename right = _Rename('right');
        final _Rename wrong = _Rename('wrong');
        final RenameService service = RenameService();
        service.registry.register(
          selector: const LanguageSelector.filter(
            language: 'dart',
            scheme: 'file',
          ),
          provider: right,
        );
        service.registry.register(
          selector: const LanguageSelector.filter(
            language: 'dart',
            scheme: 'untitled',
          ),
          provider: wrong,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final RenameWorkspaceResult result = await _rename(service, controller);
        expect(wrong.calls, 0, reason: 'scheme mismatch must score 0');
        expect(right.calls, 1);
        expect(result.rejectReason, isNull);
        controller.dispose();
      },
    );

    test(
      'a scheme-only registration is selected by the candidate URI',
      () async {
        // RED-before: a filter with no `language` has nothing for `matches(id)`
        // to compare, so the legacy path dropped it entirely.
        final _Rename schemeOnly = _Rename('scheme-only');
        final RenameService service = RenameService();
        service.registry.register(
          selector: const LanguageSelector.filter(scheme: 'file'),
          provider: schemeOnly,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final RenameWorkspaceResult result = await _rename(service, controller);
        expect(schemeOnly.calls, 1);
        expect(result.rejectReason, isNull);
        controller.dispose();
      },
    );
  });

  group('the rename hasProvider gate is candidate-scored', () {
    test('a scheme-mismatched-only registry reports no provider', () async {
      // RED-before: `hasProvidersFor(languageId)` matches on the language id
      // alone, so a `{language, scheme}` registration whose scheme can never
      // match still reported a provider
      // (`languageFeatureRegistry.ts:92-94` scores it 0).
      final RenameService service = RenameService();
      service.registry.register(
        selector: const LanguageSelector.filter(
          language: 'dart',
          scheme: 'untitled',
        ),
        provider: _Rename('wrong'),
      );
      final MonacoEditorController controller = _controller(
        documentUri: _matchingUri,
      );
      expect(service.hasProvider(controller), isFalse);
      controller.dispose();
    });

    test('a plain language registry still reports a provider', () async {
      final RenameService service = RenameService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Rename('plain'),
      );
      final MonacoEditorController controller = _controller();
      expect(service.hasProvider(controller), isTrue);
      controller.dispose();
    });
  });

  group('an unsynchronized model drops ordinary rename providers', () {
    test('RenameSkeleton selection (RenameService.rawRename)', () async {
      // Registered hasAccessToAllModels first so the legacy
      // later-registration-first tie asks the ordinary provider first; the
      // candidate path drops it on the oversized model instead.
      final _Rename allModels = _Rename('all-models');
      final _Rename ordinary = _Rename('ordinary');
      final RenameService service = RenameService();
      service.registry.register(
        selector: const LanguageSelector.language(
          'dart',
          hasAccessToAllModels: true,
        ),
        provider: allModels,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: ordinary,
      );
      final Document tooLarge = Document.create('a' * (kModelSyncLimit + 1));
      final MonacoEditorController big = MonacoEditorController(
        model: tooLarge,
        languageId: 'dart',
        documentUri: _documentUri,
      );
      await _rename(service, big);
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

      // Control: the same registry on a small model asks the ordinary
      // provider, so the drop above is the size gate alone.
      final Document small = Document.create('ab');
      final MonacoEditorController normal = MonacoEditorController(
        model: small,
        languageId: 'dart',
        documentUri: _documentUri,
      );
      await _rename(service, normal);
      expect(ordinary.calls, 1, reason: 'control: an ordinary model is synced');
      normal.dispose();
      small.dispose();
    });
  });

  group('rename provider order follows the candidate score', () {
    test('the exact language filter is asked before the wildcard', () async {
      // Registered exact-first: the legacy `providersFor` order is
      // later-registration-first on equal priorities, so the wildcard is asked
      // first; the candidate order is `_compareByScoreAndTime` — the exact
      // `language` filter scores 10 and the `'*'` filter scores 5
      // (`languageSelector.ts:45-60`). Both providers report "no result" so
      // the whole walk is observable.
      final List<String> order = <String>[];
      final _Rename exact = _Rename('exact', returnEdits: false, order: order);
      final _Rename wildcard = _Rename(
        'wildcard',
        returnEdits: false,
        order: order,
      );
      final RenameService service = RenameService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: exact,
      );
      service.registry.register(
        selector: const LanguageSelector.language('*'),
        provider: wildcard,
      );
      final MonacoEditorController controller = _controller(
        documentUri: _matchingUri,
      );
      await _rename(service, controller);
      expect(exact.calls, 1);
      expect(wildcard.calls, 1);
      expect(
        order,
        <String>['exact', 'wildcard'],
        reason:
            'score 10 before score 5, per _compareByScoreAndTime '
            '(RenameSkeleton walks `registry.ordered(model)`, rename.ts:52-54)',
      );
      controller.dispose();
    });
  });

  group(
    'the new-symbol-name path scores selectors like upstream all(model)',
    () {
      test('a glob-scoped provider is asked when it matches the URI', () async {
        // RED-before: `providersFor(languageId)` never selects a glob filter.
        final _Names glob = _Names('glob');
        final NewSymbolNameService service = NewSymbolNameService();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final List<NewSymbolName> names = await _names(service, controller);
        expect(glob.calls, 1);
        expect(names.single.newSymbolName, 'glob-name');
        controller.dispose();
      });

      test(
        'a glob-scoped provider is not asked for a non-matching URI',
        () async {
          final _Names glob = _Names('glob');
          final NewSymbolNameService service = NewSymbolNameService();
          service.registry.register(
            selector: const LanguageSelector.globPattern('**/main.dart'),
            provider: glob,
          );
          final MonacoEditorController controller = _controller(
            documentUri: 'file:///work/test/other.dart',
          );
          expect(await _names(service, controller), isEmpty);
          expect(glob.calls, 0);
          controller.dispose();
        },
      );

      test('a scheme-only registration is selected by the URI', () async {
        // RED-before: a filter with no `language` is dropped by `matches(id)`.
        final _Names schemeOnly = _Names('scheme-only');
        final NewSymbolNameService service = NewSymbolNameService();
        service.registry.register(
          selector: const LanguageSelector.filter(scheme: 'file'),
          provider: schemeOnly,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final List<NewSymbolName> names = await _names(service, controller);
        expect(names.single.newSymbolName, 'scheme-only-name');
        controller.dispose();
      });

      test('merged results follow the candidate order', () async {
        // Registered exact-first: legacy order asks the wildcard first
        // (later-registration-first tie), the candidate order asks the exact
        // filter first (score 10 > 5) — `rename.ts:246` feeds the widget the
        // registry-ordered list.
        final _Names exact = _Names('exact');
        final _Names wildcard = _Names('wildcard');
        final NewSymbolNameService service = NewSymbolNameService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: exact,
        );
        service.registry.register(
          selector: const LanguageSelector.language('*'),
          provider: wildcard,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final List<NewSymbolName> names = await _names(service, controller);
        expect(
          <String>[for (final NewSymbolName name in names) name.newSymbolName],
          <String>['exact-name', 'wildcard-name'],
          reason: 'score 10 before score 5, per _compareByScoreAndTime',
        );
        controller.dispose();
      });

      test('a plain language provider answers without a documentUri', () async {
        final _Names plain = _Names('plain');
        final NewSymbolNameService service = NewSymbolNameService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: plain,
        );
        final MonacoEditorController controller = _controller();
        final List<NewSymbolName> names = await _names(service, controller);
        expect(names.single.newSymbolName, 'plain-name');
        controller.dispose();
      });
    },
  );

  group('plain-language registrations keep working', () {
    test(
      'a plain language rename provider answers without a documentUri',
      () async {
        final _Rename plain = _Rename('plain');
        final RenameService service = RenameService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: plain,
        );
        final MonacoEditorController controller = _controller();
        final RenameWorkspaceResult result = await _rename(service, controller);
        expect(plain.calls, 1);
        expect(result.rejectReason, isNull);
        controller.dispose();
      },
    );

    test(
      'the legacy providersFor(languageId) API is unchanged for callers',
      () {
        final _Rename plain = _Rename('plain');
        final _Rename other = _Rename('other');
        final RenameService service = RenameService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: plain,
        );
        service.registry.register(
          selector: const LanguageSelector.language('json'),
          provider: other,
        );
        expect(service.registry.providersFor('dart'), <RenameProvider>[plain]);
        expect(service.registry.providersFor('json'), <RenameProvider>[other]);
        expect(service.registry.hasProvidersFor('dart'), isTrue);
        expect(service.registry.hasProvidersFor('rust'), isFalse);
      },
    );
  });
}
