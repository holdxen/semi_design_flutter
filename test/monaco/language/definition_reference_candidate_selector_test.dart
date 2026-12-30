// Candidate-driven provider selection on the go-to / reference production
// paths (definition, declaration, implementation, type definition,
// references).
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/gotoSymbol/browser/goToSymbol.ts:34-37` —
//    `getLocationLinks` builds its provider list with
//    `const provider = registry.ordered(model, recursive);` and maps every
//    provider, isolating failures (`:38-46`); all five command entry points
//    (`goToCommands.ts:256,383,470,556,698`) funnel through it with
//    `recursive = false`.
//  * `goToSymbol.ts:77-88` — `getReferencesAtPosition` is the same
//    `getLocationLinks` walk with the two-phase `includeDeclaration` compact
//    retry.
//  * `languageFeatureRegistry.ts:104-120` (`all`), `:134-136` (`ordered`),
//    `:171-203` (`_updateScores`: `new MatchCandidate(model.uri,
//    model.getLanguageId, …)` scored with `shouldSynchronizeModel(model)`),
//    `:210-232` (`_compareByScoreAndTime`).
//  * `languageSelector.ts:66-68` (sync gate), `:78-86` (`scheme`),
//    `:108-126` (glob / `IRelativePattern`).
//
// Before this change `_collectLocations` and `ReferenceService
// .findReferenceLinks` selected with `registry.providersFor(languageId)`,
// which scores no selector at all: a glob / relative-pattern / scheme filter
// is invisible and the 50 MB synchronization gate never applies. The tests
// marked "RED-before" fail on that baseline.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/references_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _matchingUri = 'file:///work/lib/main.dart';
const String _documentUri = 'file:///work/main.dart';

const Position _position = Position(1, 2);

class _Loc
    implements
        DefinitionProvider,
        DeclarationProvider,
        ImplementationProvider,
        TypeDefinitionProvider {
  _Loc(this.name, {this.order});

  final String name;
  final List<String>? order;
  int calls = 0;

  Future<List<MonacoLocation>?> _locations() async {
    calls++;
    order?.add(name);
    return <MonacoLocation>[
      MonacoLocation(
        range: Range(1, 1, 1, 4),
        uri: 'file:///work/lib/main.dart',
      ),
    ];
  }

  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) => _locations();

  @override
  Future<List<MonacoLocation>?> provideDeclaration(
    Document model,
    Position position,
    CancellationToken token,
  ) => _locations();

  @override
  Future<List<MonacoLocation>?> provideImplementation(
    Document model,
    Position position,
    CancellationToken token,
  ) => _locations();

  @override
  Future<List<MonacoLocation>?> provideTypeDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) => _locations();
}

class _Ref implements ReferenceProvider {
  _Ref(this.name);

  final String name;
  int calls = 0;

  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async {
    calls++;
    return <MonacoLocation>[
      MonacoLocation(
        range: Range(1, 1, 1, 4),
        uri: 'file:///work/lib/main.dart',
      ),
    ];
  }
}

MonacoEditorController _controller({String? documentUri}) =>
    MonacoEditorController(
      text: 'foo bar\nbaz qux',
      languageId: 'dart',
      documentUri: documentUri,
    );

void main() {
  group('glob / relative-pattern / scheme selectors score on the goto walk', () {
    test('a glob-scoped provider answers on all four goto services', () async {
      // RED-before: `providersFor(languageId)` never selects a glob filter
      // (`matches` returns false for a `globPattern` with no language).
      final MonacoEditorController controller = _controller(
        documentUri: _matchingUri,
      );

      final _Loc definition = _Loc('definition');
      final DefinitionService definitionService = DefinitionService();
      definitionService.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: definition,
      );
      expect(
        await definitionService.findDefinitions(
          controller: controller,
          position: _position,
        ),
        hasLength(1),
      );
      expect(definition.calls, 1);

      final _Loc declaration = _Loc('declaration');
      final DeclarationService declarationService = DeclarationService();
      declarationService.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: declaration,
      );
      expect(
        await declarationService.findDeclarations(
          controller: controller,
          position: _position,
        ),
        hasLength(1),
      );
      expect(declaration.calls, 1);

      final _Loc implementation = _Loc('implementation');
      final ImplementationService implementationService =
          ImplementationService();
      implementationService.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: implementation,
      );
      expect(
        await implementationService.findImplementations(
          controller: controller,
          position: _position,
        ),
        hasLength(1),
      );
      expect(implementation.calls, 1);

      final _Loc typeDefinition = _Loc('type-definition');
      final TypeDefinitionService typeDefinitionService =
          TypeDefinitionService();
      typeDefinitionService.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: typeDefinition,
      );
      expect(
        await typeDefinitionService.findTypeDefinitions(
          controller: controller,
          position: _position,
        ),
        hasLength(1),
      );
      expect(typeDefinition.calls, 1);

      controller.dispose();
    });

    test(
      'a glob-scoped provider is not asked for a non-matching URI',
      () async {
        final _Loc glob = _Loc('glob');
        final DefinitionService service = DefinitionService();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );
        final MonacoEditorController controller = _controller(
          documentUri: 'file:///work/test/other.dart',
        );
        expect(
          await service.findDefinitions(
            controller: controller,
            position: _position,
          ),
          isEmpty,
        );
        expect(glob.calls, 0);
        controller.dispose();
      },
    );

    test(
      'a relative-pattern provider answers only for its base directory',
      () async {
        final _Loc matching = _Loc('matching');
        final _Loc other = _Loc('other');
        final DefinitionService service = DefinitionService();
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
        expect(
          await service.findDefinitions(
            controller: controller,
            position: _position,
          ),
          hasLength(1),
        );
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
        final _Loc right = _Loc('right');
        final _Loc wrong = _Loc('wrong');
        final DefinitionService service = DefinitionService();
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
        final List<MonacoLocation> locations = await service.findDefinitions(
          controller: controller,
          position: _position,
        );
        expect(wrong.calls, 0, reason: 'scheme mismatch must score 0');
        expect(right.calls, 1);
        expect(locations, hasLength(1));
        controller.dispose();
      },
    );

    test(
      'a scheme-only registration is selected by the candidate URI',
      () async {
        // RED-before: a filter with no `language` has nothing for `matches(id)`
        // to compare, so the legacy path dropped it entirely.
        final _Loc schemeOnly = _Loc('scheme-only');
        final DefinitionService service = DefinitionService();
        service.registry.register(
          selector: const LanguageSelector.filter(scheme: 'file'),
          provider: schemeOnly,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        expect(
          await service.findDefinitions(
            controller: controller,
            position: _position,
          ),
          hasLength(1),
        );
        expect(schemeOnly.calls, 1);
        controller.dispose();
      },
    );
  });

  group('an unsynchronized model drops ordinary goto providers', () {
    test('the definition walk (DefinitionService.findDefinitions)', () async {
      // hasAccessToAllModels registered first: the legacy
      // later-registration-first tie still asks the ordinary provider, the
      // candidate path drops it on the oversized model instead.
      final _Loc allModels = _Loc('all-models');
      final _Loc ordinary = _Loc('ordinary');
      final DefinitionService service = DefinitionService();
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
      await service.findDefinitions(controller: big, position: _position);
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
      await service.findDefinitions(controller: normal, position: _position);
      expect(ordinary.calls, 1, reason: 'control: an ordinary model is synced');
      normal.dispose();
      small.dispose();
    });
  });

  group('merged goto results follow the candidate order', () {
    test('the exact language filter is asked before the wildcard', () async {
      // Registered exact-first: the legacy `providersFor` order is
      // later-registration-first on equal priorities (wildcard first), the
      // candidate order scores exact 10 before wildcard 5
      // (`languageSelector.ts:45-60`); `getLocationLinks` merges every result
      // in that order (`goToSymbol.ts:34-46`).
      final List<String> order = <String>[];
      final _Loc exact = _Loc('exact', order: order);
      final _Loc wildcard = _Loc('wildcard', order: order);
      final DefinitionService service = DefinitionService();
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
      final List<MonacoLocation> locations = await service.findDefinitions(
        controller: controller,
        position: _position,
      );
      expect(locations, hasLength(2));
      expect(order, <String>[
        'exact',
        'wildcard',
      ], reason: 'score 10 before score 5, per _compareByScoreAndTime');
      controller.dispose();
    });
  });

  group('the reference paths score selectors too', () {
    test(
      'a glob-scoped reference provider answers on findReferenceLinks',
      () async {
        // RED-before: `providersFor(languageId)` never selects a glob filter.
        final _Ref glob = _Ref('glob');
        final ReferenceService service = ReferenceService();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final List<ReferenceLocation> links = await service.findReferenceLinks(
          controller: controller,
          position: _position,
          sourceUri: _matchingUri,
        );
        expect(glob.calls, 1);
        expect(links, hasLength(1));
        controller.dispose();
      },
    );

    test('a scheme-mismatched reference provider is not asked', () async {
      // RED-before: the language-id-only `matches` ignores `scheme`.
      final _Ref right = _Ref('right');
      final _Ref wrong = _Ref('wrong');
      final ReferenceService service = ReferenceService();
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
      final List<ReferenceLocation> links = await service.findReferenceLinks(
        controller: controller,
        position: _position,
        sourceUri: _matchingUri,
      );
      expect(wrong.calls, 0, reason: 'scheme mismatch must score 0');
      expect(right.calls, 1);
      expect(links, hasLength(1));
      controller.dispose();
    });

    test(
      'a plain language reference provider answers without a documentUri',
      () async {
        final _Ref plain = _Ref('plain');
        final ReferenceService service = ReferenceService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: plain,
        );
        final MonacoEditorController controller = _controller();
        final List<MonacoLocation> locations = await service.findReferences(
          controller: controller,
          position: _position,
        );
        expect(plain.calls, 1);
        expect(locations, hasLength(1));
        controller.dispose();
      },
    );
  });

  group('plain-language registrations keep working', () {
    test(
      'a plain language goto provider answers without a documentUri',
      () async {
        final _Loc plain = _Loc('plain');
        final DefinitionService service = DefinitionService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: plain,
        );
        final MonacoEditorController controller = _controller();
        final List<MonacoLocation> locations = await service.findDefinitions(
          controller: controller,
          position: _position,
        );
        expect(plain.calls, 1);
        expect(locations, hasLength(1));
        controller.dispose();
      },
    );

    test(
      'the legacy providersFor(languageId) API is unchanged for callers',
      () {
        final _Loc plain = _Loc('plain');
        final _Loc other = _Loc('other');
        final DefinitionService service = DefinitionService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: plain,
        );
        service.registry.register(
          selector: const LanguageSelector.language('json'),
          provider: other,
        );
        expect(service.registry.providersFor('dart'), <DefinitionProvider>[
          plain,
        ]);
        expect(service.registry.providersFor('json'), <DefinitionProvider>[
          other,
        ]);
        expect(service.registry.hasProvidersFor('dart'), isTrue);
        expect(service.registry.hasProvidersFor('rust'), isFalse);
      },
    );
  });
}
