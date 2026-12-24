// Upstream-derived tests for builtin selector de-prioritisation in the
// structural-diff provider registry.
//
// `StructuralDiffs.compute` walks `registry.providersFor(modifiedModel
// .languageId)` (upstream `structuralDiffProvider.ordered(modifiedModel)`)
// and tries each provider until one returns a result. The order is
// `languageFeatureRegistry.ts:210-232` `_compareByScoreAndTime`: selector
// score descending, non-builtin before builtin, then later registration first.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/document_diff_provider.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computer.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/structural_diff.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

class _NullProvider implements StructuralDiffProvider {
  _NullProvider(this.tag, this.calls);

  final String tag;
  final List<String> calls;

  @override
  FutureOr<StructuralDiff?> provideStructuralDiff(
    StructuralDiffModel originalModel,
    StructuralDiffModel modifiedModel,
    StructuralDiffContext context,
    CancellationToken token,
  ) async {
    calls.add(tag);
    return null;
  }
}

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

void main() {
  test(
    'registerProvider carries selector/registration isBuiltin and compute '
    'walks the deprioritised order',
    () async {
      final List<String> calls = <String>[];
      final StructuralDiffService service = StructuralDiffService();
      // Registration order:
      // 1 non-builtin-early p5, 2 builtin-late p5,
      // 3 non-builtin-p3, 4 builtin-p3-late.
      service.registerProvider(
        selector: const LanguageSelector.language('modified-language'),
        provider: _NullProvider('non-builtin-early', calls),
        priority: 5,
      );
      service.registerProvider(
        selector: const LanguageSelector.language(
          'modified-language',
          isBuiltin: true,
        ),
        provider: _NullProvider('builtin-late', calls),
        priority: 5,
      );
      service.registerProvider(
        selector: const LanguageSelector.language('modified-language'),
        provider: _NullProvider('non-builtin-p3', calls),
        priority: 3,
      );
      service.registerProvider(
        selector: const LanguageSelector.language('modified-language'),
        provider: _NullProvider('builtin-p3-late', calls),
        priority: 3,
        isBuiltin: true,
      );

      final List<LanguageFeatureEntry<StructuralDiffProvider>> entries =
          service.registry.orderedEntriesFor('modified-language');
      expect(
        entries.map(
          (LanguageFeatureEntry<StructuralDiffProvider> e) =>
              (e.provider as _NullProvider).tag,
        ),
        <String>[
          'non-builtin-early',
          'builtin-late',
          'non-builtin-p3',
          'builtin-p3-late',
        ],
      );
      expect(
        entries.map((LanguageFeatureEntry<StructuralDiffProvider> e) => e.isBuiltin),
        <bool>[false, true, false, true],
      );

      final Document originalDocument = Document.create('x\n');
      final Document modifiedDocument = Document.create('x\n');
      addTearDown(originalDocument.dispose);
      addTearDown(modifiedDocument.dispose);
      final StructuralDiffModel original = StructuralDiffModel(
        id: 'original:/file.ts',
        document: originalDocument,
        languageId: 'original-language',
      );
      final StructuralDiffModel modified = StructuralDiffModel(
        id: 'modified:/file.ts',
        document: modifiedDocument,
        languageId: 'modified-language',
      );
      final StructuralDiffResult? result = await service.compute(
        _identicalTextDiff,
        null,
        original,
        modified,
        (CancellationTokenSource()..token).token,
      );
      expect(result, isNull);
      // p5: non-builtin early before builtin later. p3: non-builtin before
      // builtin (which was registered later) — builtin step before time.
      expect(calls, <String>[
        'non-builtin-early',
        'builtin-late',
        'non-builtin-p3',
        'builtin-p3-late',
      ]);
      expect(service.registry.providersFor('modified-language'), hasLength(4));
      expect(service.registry.providersFor('original-language'), isEmpty);
    },
  );
}
