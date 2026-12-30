// Candidate-driven provider selection in `StructuralDiffs.compute`.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/structuralDiff/common/structuralDiff.ts:62` —
//    `const providers = registry.ordered(modifiedModel);` the walk is scored
//    against the *modified* model (its URI, language id and synchronization
//    state), not against its language id alone;
//  * `src/vs/editor/common/languageFeatureRegistry.ts:134` (`ordered(model)`),
//    `:171-189` (`_updateScores`: `new MatchCandidate(model.uri,
//    model.getLanguageId(), …)` scored with `shouldSynchronizeModel(model)`),
//    `:92-94` (`has(model)` = `all(model).length > 0`), `:210-232`
//    (`_compareByScoreAndTime`);
//  * `src/vs/editor/common/languages/languageSelector.ts:66-68` (the 50 MB
//    `shouldSynchronizeModel` gate), `:78-86` (`scheme`), `:88-96` (`language`,
//    `'*'` scores 5), `:108-126` (glob / `IRelativePattern`).
//
// The port's model URI is `StructuralDiffModel.id` (the `DiffTextModel.id`
// stand-in for `ITextModel.uri.toString()`), so
// `LanguageFeatureCandidate.forDocument({languageId, documentUri: id,
// modelValueLength})` carries exactly the facts upstream `ordered(modifiedModel)`
// scores. Before this change `compute` called `registry.providersFor
// (languageId)`, which cannot see a `scheme` / `globPattern` filter or the
// synchronization gate and cannot order by the selector score; the tests
// marked "RED-before" fail on that baseline.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/document_diff_provider.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computer.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/structural_diff.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const String _matchingUri = 'file:///work/lib/main.dart';

class _Provider implements StructuralDiffProvider {
  _Provider(this.tag, this.calls, {this.throwError = false});

  final String tag;
  final List<String> calls;
  final bool throwError;

  @override
  FutureOr<StructuralDiff?> provideStructuralDiff(
    StructuralDiffModel originalModel,
    StructuralDiffModel modifiedModel,
    StructuralDiffContext context,
    CancellationToken token,
  ) async {
    calls.add(tag);
    if (throwError) throw StateError('structural diff provider failed');
    return null;
  }
}

/// The upstream "text diff completed" answer: no changes, no timeout, so
/// `compute` reaches the provider walk (`structuralDiff.ts:96-128`).
Future<DocumentDiff?> _identicalTextDiff(
  StructuralDiffModel originalModel,
  StructuralDiffModel modifiedModel,
  IDocumentDiffProviderOptions options,
  CancellationToken token,
) async => const DocumentDiff(
  identical: true,
  quitEarly: false,
  changes: <DetailedLineRangeMapping>[],
  moves: <MovedText>[],
);

StructuralDiffModel _model({
  required String id,
  String languageId = 'dart',
  String text = 'const value = 1;\n',
}) {
  final Document document = Document.create(text);
  addTearDown(document.dispose);
  return StructuralDiffModel(
    id: id,
    document: document,
    languageId: languageId,
  );
}

void main() {
  late StructuralDiffService service;
  late List<String> calls;
  late int textDiffComputations;

  Future<StructuralDiffResult?> runCompute({
    String modifiedId = _matchingUri,
    String modifiedLanguage = 'dart',
    String modifiedText = 'const value = 1;\n',
    void Function(Object error)? onProviderError,
  }) async {
    textDiffComputations = 0;
    Future<DocumentDiff?> computer(
      StructuralDiffModel originalModel,
      StructuralDiffModel modifiedModel,
      IDocumentDiffProviderOptions options,
      CancellationToken token,
    ) async {
      textDiffComputations++;
      return _identicalTextDiff(originalModel, modifiedModel, options, token);
    }

    return service.compute(
      computer,
      null,
      _model(id: 'file:///work/original.dart'),
      _model(
        id: modifiedId,
        languageId: modifiedLanguage,
        text: modifiedText,
      ),
      (CancellationTokenSource()..token).token,
      onProviderError: onProviderError,
    );
  }

  setUp(() {
    service = StructuralDiffService();
    calls = <String>[];
    textDiffComputations = 0;
  });

  group('scheme / glob selectors score against the modified model', () {
    test(
      'RED-before: a scheme filter that excludes the modified model URI is '
      'never asked (structuralDiff.ts:62)',
      () async {
        // `LanguageFilter { language: 'dart', scheme: 'untitled' }`: the
        // language id matches, the modified model is a `file:` document, so
        // `score(...)` returns 0 for the whole filter
        // (`languageSelector.ts:78-86`) and `ordered(modifiedModel)` drops it.
        service.registerProvider(
          selector: const LanguageSelector.filter(
            language: 'dart',
            scheme: 'untitled',
          ),
          provider: _Provider('scheme-scoped', calls),
        );

        final StructuralDiffResult? result = await runCompute();

        expect(result, isNull);
        expect(
          calls,
          isEmpty,
          reason:
              'registry.ordered(modifiedModel) scores the `untitled` scheme '
              'filter 0 for a file: modified model, so no provider runs and '
              'the text diff is never started',
        );
        expect(textDiffComputations, 0);
      },
    );

    test(
      'RED-before: a glob-scoped provider answers when it matches the '
      'modified model URI (structuralDiff.ts:62)',
      () async {
        // A glob-only filter never matches a language id
        // (`languageSelector.ts:108-126`, `matches` documents that a
        // `globPattern` without a `language` is a file-path constraint), so
        // the language-id-only walk selected nothing at all.
        service.registerProvider(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: _Provider('glob-matching', calls),
        );

        final StructuralDiffResult? result = await runCompute();

        expect(result, isNull, reason: 'the provider declined (returned null)');
        expect(calls, <String>['glob-matching']);
        expect(textDiffComputations, 1);
      },
    );

    test(
      'a glob-scoped provider is not asked when the modified model URI does '
      'not match',
      () async {
        service.registerProvider(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: _Provider('glob-matching', calls),
        );

        final StructuralDiffResult? result = await runCompute(
          modifiedId: 'file:///work/lib/other.txt',
        );

        expect(result, isNull);
        expect(calls, isEmpty);
        expect(textDiffComputations, 0);
      },
    );

    test(
      'a relative-pattern provider answers only for its base directory',
      () async {
        // `IRelativePattern` (`languageSelector.ts:112-119`) is a path
        // constraint too: neither registration can be selected by a
        // language-id-only walk (`matches` returns false for a `pattern`
        // without a `language`).
        service.registerProvider(
          selector: LanguageSelector.relativePattern(
            base: '/work/lib',
            pattern: '*.dart',
          ),
          provider: _Provider('relative-matching', calls),
        );
        service.registerProvider(
          selector: LanguageSelector.relativePattern(
            base: '/work/test',
            pattern: '*.dart',
          ),
          provider: _Provider('relative-other', calls),
        );

        final StructuralDiffResult? result = await runCompute();

        expect(result, isNull);
        expect(calls, <String>['relative-matching']);
        expect(textDiffComputations, 1);
      },
    );

    test('without a model URI only language selectors match', () async {
      service.registerProvider(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: _Provider('glob', calls),
      );
      service.registerProvider(
        selector: const LanguageSelector.filter(
          language: 'dart',
          scheme: 'file',
        ),
        provider: _Provider('scheme', calls),
      );
      service.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('language', calls),
      );

      final StructuralDiffResult? result = await runCompute(modifiedId: '');

      expect(result, isNull);
      expect(
        calls,
        <String>['language'],
        reason:
            'a null candidate URI scores 0 for every scheme / pattern filter '
            '(`languageSelector.ts:66-68,108-126`); the language filter still '
            'scores 10',
      );
    },
    );
  });

  group('the 50 MB synchronization gate (languageSelector.ts:66-68)', () {
    test(
      'RED-before: a plain language registration is dropped for a model above '
      'the sync limit while hasAccessToAllModels survives',
      () async {
        service.registerProvider(
          selector: const LanguageSelector.language('dart'),
          provider: _Provider('plain', calls),
        );
        service.registerProvider(
          selector: const LanguageSelector.filter(
            language: 'dart',
            hasAccessToAllModels: true,
          ),
          provider: _Provider('all-models', calls),
        );

        // `shouldSynchronizeModel(model)` is `bufferTextLength <= 50 MB`
        // (`model.ts:1629-1633`, `textModel.ts:188`); above the limit every
        // filter without `hasAccessToAllModels` scores 0.
        final StructuralDiffResult? result = await runCompute(
          modifiedText: 'a' * (kModelSyncLimit + 1),
        );

        expect(result, isNull);
        expect(
          calls,
          <String>['all-models'],
          reason:
              'the unsynchronized model zeroes the plain `language` filter; '
              'the hasAccessToAllModels registration escapes the gate',
        );
      },
    );
  });

  group('plain-language regression', () {
    test('a plain language provider still answers for the modified model',
        () async {
      service.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('exact', calls),
      );

      final StructuralDiffResult? result = await runCompute();

      expect(result, isNull);
      expect(calls, <String>['exact']);
      expect(textDiffComputations, 1);
    });

    test('a `*` language provider still answers (score 5)', () async {
      service.registerProvider(
        selector: const LanguageSelector.language('*'),
        provider: _Provider('wildcard', calls),
      );

      final StructuralDiffResult? result = await runCompute();

      expect(result, isNull);
      expect(calls, <String>['wildcard']);
    });

    test('a legacy RegExp pattern selector still scores on the model path',
        () async {
      service.registerProvider(
        selector: LanguageSelector.pattern(RegExp(r'main\.dart$')),
        provider: _Provider('regex-path', calls),
      );

      final StructuralDiffResult? result = await runCompute();

      expect(result, isNull);
      expect(calls, <String>['regex-path']);
    });
  });

  group('provider order is the upstream score order (ordered)', () {
    test(
      'RED-before: an exact language registration precedes a `*` registration '
      'regardless of registration order',
      () async {
        // `languageSelector.ts:88-96`: an exact `language` match scores 10,
        // `language: '*'` scores 5, so `_compareByScoreAndTime`
        // (`languageFeatureRegistry.ts:210-232`) puts the exact match first
        // even though it was registered first. The legacy language-id walk
        // uses the registration priority (both 0) and therefore asks the
        // later registration first.
        service.registerProvider(
          selector: const LanguageSelector.language('dart'),
          provider: _Provider('exact', calls),
        );
        service.registerProvider(
          selector: const LanguageSelector.language('*'),
          provider: _Provider('wildcard', calls),
        );

        final StructuralDiffResult? result = await runCompute();

        expect(result, isNull);
        expect(
          calls,
          <String>['exact', 'wildcard'],
          reason:
              'registry.ordered(modifiedModel) sorts by the selector score '
              'descending (10 before 5), not by registration time',
        );
      },
    );

    test('an explicit priority still orders the walk', () async {
      service.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('plain', calls),
      );
      service.registerProvider(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('prioritised', calls),
        priority: 99,
      );

      final StructuralDiffResult? result = await runCompute();

      expect(result, isNull);
      expect(calls, <String>['prioritised', 'plain']);
    });
  });

  group('provider failures (structuralDiff.ts:106-119)', () {
    test(
      'a throwing provider is reported to onProviderError and the next '
      'provider runs',
      () async {
        final List<Object> errors = <Object>[];
        service.registerProvider(
          selector: const LanguageSelector.language('dart'),
          provider: _Provider('broken', calls, throwError: true),
        );
        service.registerProvider(
          selector: const LanguageSelector.language('dart'),
          provider: _Provider('healthy', calls),
        );

        final StructuralDiffResult? result = await runCompute(
          onProviderError: errors.add,
        );

        expect(result, isNull);
        expect(
          calls,
          <String>['healthy', 'broken'],
          reason:
              'both registrations score 10, so `_compareByScoreAndTime` '
              '(`languageFeatureRegistry.ts:210-232`) asks the later one '
              'first — the same order the legacy priority tie produced, i.e. '
              'the fallback walk is unchanged by candidate scoring',
        );
        expect(errors, hasLength(1));
        expect(errors.single, isA<StateError>());
      },
    );
  });

  group('the legacy language-id arm is unchanged', () {
    test('providersFor(languageId) keeps its language-id-only walk', () {
      service.registerProvider(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: _Provider('glob', calls),
      );
      service.registerProvider(
        selector: const LanguageSelector.filter(
          language: 'dart',
          scheme: 'untitled',
        ),
        provider: _Provider('scheme', calls),
      );

      // Legacy: the `scheme` constraint is invisible and a glob-only filter
      // never matches a language id.
      expect(
        service.registry.providersFor('dart').map(
          (StructuralDiffProvider provider) => (provider as _Provider).tag,
        ),
        <String>['scheme'],
      );
      expect(service.registry.hasProvidersFor('dart'), isTrue);
      expect(service.registry.hasProvidersFor('typescript'), isFalse);

      // The candidate arm scores both constraints, exactly like
      // `registry.ordered(modifiedModel)`.
      expect(
        service.registry
            .providersForCandidate(
              LanguageFeatureCandidate.forDocument(
                languageId: 'dart',
                documentUri: _matchingUri,
              ),
            )
            .map((StructuralDiffProvider provider) => (provider as _Provider).tag),
        <String>['glob'],
      );
      expect(
        service.registry.hasProvidersForCandidate(
          LanguageFeatureCandidate.forDocument(
            languageId: 'dart',
            documentUri: _matchingUri,
          ),
        ),
        isTrue,
      );
      expect(
        service.registry.hasProvidersForCandidate(
          LanguageFeatureCandidate.forDocument(
            languageId: 'dart',
            documentUri: 'file:///work/lib/other.txt',
          ),
        ),
        isFalse,
      );
    });
  });
}
