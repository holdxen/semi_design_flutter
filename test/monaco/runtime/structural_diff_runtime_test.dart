// Runtime wiring of the structural-diff service (MON-CORE-19, wave 125).
//
// Upstream reference (VS Code `bfbf12b35b9`):
//
//   * `src/vs/editor/common/services/languageFeaturesService.ts`: provider
//     registries live on `ILanguageFeaturesService`;
//     `structuralDiffProvider = new LanguageFeatureRegistry<StructuralDiffProvider>()`
//     alongside the other feature registries. `MonacoLanguageServiceSet` is the
//     port's counterpart of that collection, so `structuralDiff` belongs there.
//   * `src/vs/editor/contrib/structuralDiff/common/structuralDiff.ts`:
//     `StructuralDiffs.compute(..., languageFeaturesService.structuralDiffProvider, ...)`
//     reads that registry; `StructuralDiffService.compute` delegates to
//     `StructuralDiffs.compute` with its own registry.
//   * `src/vs/workbench/api/test/browser/extHostLanguageFeatures.test.ts`
//     ('registers and unregisters providers'): registers into
//     `languageFeaturesService.structuralDiffProvider` and checks
//     `all(model)` before/after the registration is disposed. The runtime tests
//     mirror that through `runtime.services.structuralDiff` and its registration
//     disposable.
//   * `src/vs/editor/contrib/structuralDiff/test/common/structuralDiff.test.ts`:
//     providers are selected by the *modified* model's language.
//
// Upstream has no standalone `monaco.languages.registerStructuralDiffProvider`:
// `src/vs/monaco.d.ts`, `editor.api.d.ts` and `standaloneLanguages.ts` contain
// no `StructuralDiff` member. Registration only happens through the VS Code
// extension host into `ILanguageFeaturesService.structuralDiffProvider`
// (`mainThreadLanguageFeatures.ts`). `runtime.structuralDiff` /
// `runtime.services.structuralDiff` is therefore the port's host seam, and it
// is deliberately *not* projected into `LspLanguageServiceSet`: structural diff
// is not an LSP capability.
//
// The text-diff worker upstream replaces with `StructuralDiffTextDiffComputer`;
// these tests use the real `DocumentDiffProvider` through
// `structuralDiffTextDiffComputer`, like the language-layer tests.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/document_diff_provider_impl.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/structural_diff.dart';
import 'package:semi_design_flutter/src/monaco/runtime/runtime.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _FnProvider implements StructuralDiffProvider {
  _FnProvider(this._provide);

  final FutureOr<StructuralDiff?> Function(
    StructuralDiffModel originalModel,
    StructuralDiffModel modifiedModel,
    StructuralDiffContext context,
    CancellationToken token,
  )
  _provide;

  @override
  FutureOr<StructuralDiff?> provideStructuralDiff(
    StructuralDiffModel originalModel,
    StructuralDiffModel modifiedModel,
    StructuralDiffContext context,
    CancellationToken token,
  ) => _provide(originalModel, modifiedModel, context, token);
}

({
  Document originalDocument,
  Document modifiedDocument,
  StructuralDiffModel originalModel,
  StructuralDiffModel modifiedModel,
})
_createModels() {
  final Document originalDocument = Document.create('const value = 1;\n');
  final Document modifiedDocument = Document.create('const value = 2;\n');
  return (
    originalDocument: originalDocument,
    modifiedDocument: modifiedDocument,
    originalModel: StructuralDiffModel(
      id: 'original:/file.dart',
      document: originalDocument,
      languageId: 'original-language',
    ),
    modifiedModel: StructuralDiffModel(
      id: 'modified:/file.dart',
      document: modifiedDocument,
      languageId: 'modified-language',
    ),
  );
}

/// A complete, valid result that covers every text change in [context] with
/// classification "other" — enough for `validateStructuralDiff` to pass.
StructuralDiff _coveredResult(
  StructuralDiffModel originalModel,
  StructuralDiffModel modifiedModel,
  StructuralDiffContext context, {
  String id = 'file',
}) {
  final List<StructuralDiffCoverage> originalChanges = <StructuralDiffCoverage>[
    for (int index = 0; index < context.changes.length; index++)
      StructuralDiffCoverage(
        textChangeIndex: index,
        range: context.changes[index].originalRange,
        classification: StructuralDiffClassification.other,
      ),
  ];
  final List<StructuralDiffCoverage> modifiedChanges = <StructuralDiffCoverage>[
    for (int index = 0; index < context.changes.length; index++)
      StructuralDiffCoverage(
        textChangeIndex: index,
        range: context.changes[index].modifiedRange,
        classification: StructuralDiffClassification.other,
      ),
  ];
  return StructuralDiff(
    root: StructuralDiffNode(
      id: id,
      originalItem: StructuralDiffItem(
        name: originalModel.id,
        kind: 'file',
        range: originalModel.document.getFullModelRange(),
      ),
      modifiedItem: StructuralDiffItem(
        name: modifiedModel.id,
        kind: 'file',
        range: modifiedModel.document.getFullModelRange(),
      ),
      originalChanges: originalChanges,
      modifiedChanges: modifiedChanges,
    ),
    isIncomplete: false,
  );
}

MonacoLanguageRuntime _runtime(MonacoLanguageServiceSet services) =>
    MonacoLanguageRuntime(
      options: const MonacoLanguageRuntimeOptions(
        enableJson: false,
        enableJsonc: false,
      ),
      services: services,
    );

void main() {
  group('Structural diff runtime wiring', () {
    test(
      'MonacoLanguageServiceSet owns a default StructuralDiffService per set',
      () {
        final MonacoLanguageServiceSet first = MonacoLanguageServiceSet();
        final MonacoLanguageServiceSet second = MonacoLanguageServiceSet();
        addTearDown(first.dispose);
        addTearDown(second.dispose);

        expect(first.structuralDiff, isA<StructuralDiffService>());
        expect(second.structuralDiff, isA<StructuralDiffService>());
        expect(identical(first.structuralDiff, second.structuralDiff), isFalse);
        expect(
          identical(
            first.structuralDiff.registry,
            second.structuralDiff.registry,
          ),
          isFalse,
        );
      },
    );

    test(
      'a pre-built StructuralDiffService is adopted and shared by identity',
      () async {
        final StructuralDiffService shared = StructuralDiffService();
        final MonacoLanguageServiceSet services = MonacoLanguageServiceSet(
          structuralDiff: shared,
        );
        final MonacoLanguageServiceSet other = MonacoLanguageServiceSet(
          structuralDiff: shared,
        );
        final MonacoLanguageRuntime runtime = _runtime(services);
        addTearDown(() async {
          await runtime.dispose();
          services.dispose();
          other.dispose();
        });

        expect(identical(services.structuralDiff, shared), isTrue);
        expect(
          identical(services.structuralDiff.registry, shared.registry),
          isTrue,
        );
        // Adopting the same service into another set shares its registry.
        expect(
          identical(other.structuralDiff.registry, shared.registry),
          isTrue,
        );
        expect(identical(runtime.services, services), isTrue);
        expect(identical(runtime.services.structuralDiff, shared), isTrue);
        expect(identical(runtime.structuralDiff, shared), isTrue);
      },
    );

    test('registers a provider through runtime services and computes a structural diff', () async {
      final fixtures = _createModels();
      final MonacoLanguageServiceSet services = MonacoLanguageServiceSet();
      final MonacoLanguageRuntime runtime = _runtime(services);
      final List<String> calls = <String>[];
      StructuralDiffModel? seenOriginal;
      StructuralDiffModel? seenModified;
      StructuralDiffContext? seenContext;

      final MonacoDisposable registration = runtime.structuralDiff
          .registerProvider(
            selector: const LanguageSelector.language('modified-language'),
            provider: _FnProvider((
              originalModel,
              modifiedModel,
              context,
              token,
            ) {
              calls.add('modified');
              seenOriginal = originalModel;
              seenModified = modifiedModel;
              seenContext = context;
              return _coveredResult(originalModel, modifiedModel, context);
            }),
          );
      // A provider selected by the original model's language must not run:
      // upstream calls `registry.ordered(modifiedModel)`
      // (`structuralDiff.ts:62`).
      final MonacoDisposable originalRegistration = runtime
          .services
          .structuralDiff
          .registerProvider(
            selector: const LanguageSelector.language('original-language'),
            provider: _FnProvider((o, m, context, token) {
              calls.add('original');
              return _coveredResult(o, m, context);
            }),
          );
      addTearDown(() async {
        registration();
        originalRegistration();
        await runtime.dispose();
        services.dispose();
      });

      // Upstream extHost test: `structuralDiffProvider.all(model)` sees the
      // provider between registration and disposal.
      expect(
        runtime.services.structuralDiff.registry.providersFor(
          'modified-language',
        ),
        hasLength(1),
      );
      expect(
        runtime.services.structuralDiff.registry.providersFor(
          'original-language',
        ),
        hasLength(1),
      );

      final StructuralDiffResult? result = await runtime.structuralDiff.compute(
        structuralDiffTextDiffComputer(DocumentDiffProvider()),
        6000,
        fixtures.originalModel,
        fixtures.modifiedModel,
        CancellationTokenSource().token,
      );

      expect(calls, <String>['modified']);
      expect(identical(seenOriginal, fixtures.originalModel), isTrue);
      expect(identical(seenModified, fixtures.modifiedModel), isTrue);
      expect(seenContext, isNotNull);
      expect(seenContext!.changes, hasLength(1));
      expect(result, isNotNull);
      expect(identical(result!.context, seenContext), isTrue);
      expect(result.isIncomplete, isFalse);
      expect(result.root.id, 'file');
      expect(
        Range.equalsRange(
          result.root.originalItem!.range,
          fixtures.originalDocument.getFullModelRange(),
        ),
        isTrue,
      );
      expect(
        Range.equalsRange(
          result.root.modifiedItem!.range,
          fixtures.modifiedDocument.getFullModelRange(),
        ),
        isTrue,
      );

      // Disposing the registration unregisters the provider; compute then
      // finds no provider and never asks for a text diff.
      registration();
      originalRegistration();
      expect(
        runtime.services.structuralDiff.registry.providersFor(
          'modified-language',
        ),
        isEmpty,
      );
      expect(
        await runtime.services.structuralDiff.compute(
          structuralDiffTextDiffComputer(DocumentDiffProvider()),
          6000,
          fixtures.originalModel,
          fixtures.modifiedModel,
          CancellationTokenSource().token,
        ),
        isNull,
      );
      expect(calls, <String>['modified']);
    });

    test(
      'provider priority is honored through the runtime-owned registry',
      () async {
        final fixtures = _createModels();
        final MonacoLanguageServiceSet services = MonacoLanguageServiceSet();
        final MonacoLanguageRuntime runtime = _runtime(services);
        final List<String> calls = <String>[];
        final MonacoDisposable low = runtime.structuralDiff.registerProvider(
          selector: const LanguageSelector.language('modified-language'),
          priority: 0,
          provider: _FnProvider((o, m, context, token) {
            calls.add('low');
            return _coveredResult(o, m, context, id: 'low');
          }),
        );
        final MonacoDisposable high = runtime.structuralDiff.registerProvider(
          selector: const LanguageSelector.language('modified-language'),
          priority: 10,
          provider: _FnProvider((o, m, context, token) {
            calls.add('high');
            return _coveredResult(o, m, context, id: 'high');
          }),
        );
        addTearDown(() async {
          low();
          high();
          await runtime.dispose();
          services.dispose();
        });

        final StructuralDiffResult? result = await runtime
            .services
            .structuralDiff
            .compute(
              structuralDiffTextDiffComputer(DocumentDiffProvider()),
              6000,
              fixtures.originalModel,
              fixtures.modifiedModel,
              CancellationTokenSource().token,
            );

        // Highest priority (upstream selector score) is tried first and its
        // result wins; the lower-priority provider is not called.
        expect(calls, <String>['high']);
        expect(result, isNotNull);
        expect(result!.root.id, 'high');
      },
    );

    test('service set dispose leaves host structural-diff registrations to their owner', () async {
      final fixtures = _createModels();
      final MonacoLanguageServiceSet services = MonacoLanguageServiceSet();
      final MonacoLanguageRuntime runtime = _runtime(services);
      final MonacoDisposable registration = services.structuralDiff
          .registerProvider(
            selector: const LanguageSelector.language('modified-language'),
            provider: _FnProvider(
              (o, m, context, token) => _coveredResult(o, m, context),
            ),
          );
      addTearDown(() async {
        registration();
        await runtime.dispose();
        services.dispose();
      });

      // `MonacoLanguageServiceSet.dispose` only releases the registrations
      // the set installed itself (the default document color provider);
      // structural-diff providers are registered by the host, like every
      // other host-provided language feature. `runtime.dispose` does not own
      // them either.
      await runtime.dispose();
      services.dispose();
      expect(services.isDisposed, isTrue);
      expect(
        services.structuralDiff.registry.providersFor('modified-language'),
        hasLength(1),
      );
      expect(
        await services.structuralDiff.compute(
          structuralDiffTextDiffComputer(DocumentDiffProvider()),
          6000,
          fixtures.originalModel,
          fixtures.modifiedModel,
          CancellationTokenSource().token,
        ),
        isNotNull,
      );

      registration();
      expect(
        services.structuralDiff.registry.providersFor('modified-language'),
        isEmpty,
      );
    });
  });
}
