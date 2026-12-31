// `shouldSynchronizeModel` (the 50 MB half of the upstream candidate) on the
// completion / folding / document-range semantic-token production paths.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/model.ts:1629-1633` —
//    `shouldSynchronizeModel(model) = !model.isTooLargeForSyncing() &&
//    !model.isForSimpleWidget`;
//  * `src/vs/editor/common/model/textModel.ts:188,333,368,633-634` —
//    `_MODEL_SYNC_LIMIT = 50 * 1024 * 1024`, `bufferTextLength`,
//    `_isTooLargeForSyncing = bufferTextLength > limit`;
//  * `src/vs/editor/common/languages/languageSelector.ts:66-68` —
//    `if (!candidateIsSynchronized && !hasAccessToAllModels) return 0;`
//    so *every* filter of an ordinary registration scores 0 on a model that
//    is too large, and only `hasAccessToAllModels` registrations survive;
//  * `languageFeatureRegistry.ts:189` — `entry._score = score(...,
//    shouldSynchronizeModel(model), ...)`.
//
// The port models `isForSimpleWidget` as a `Document.create` creation option
// (default `false`, 1:1 with `modelService.createModel`'s default
// `modelService.ts:440`), so in production only the 50 MB half is observable
// — see `shouldSynchronizeModel`; the flag half is pinned in
// `is_for_simple_widget_test.dart`. These
// tests build a real `kModelSyncLimit + 1` character document (≈180 ms) so
// the gate is exercised end to end through each service, not just as a pure
// function.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_range_semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart'
    show SemanticToken, SemanticTokens, SemanticTokensLegend;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _documentUri = 'file:///work/main.dart';

class _CompletionProvider implements CompletionProvider {
  _CompletionProvider(this.name);

  final String name;
  int calls = 0;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return CompletionList(items: <CompletionItem>[CompletionItem(label: name)]);
  }
}

class _FoldingProvider implements FoldingRangeProvider {
  _FoldingProvider(this.name);

  final String name;
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 2)];
  }
}

class _RangeProvider implements DocumentRangeSemanticTokensProvider {
  _RangeProvider(this.name);

  final String name;
  int calls = 0;

  @override
  SemanticTokensLegend get legend =>
      SemanticTokensLegend(tokenTypes: <String>[name]);

  @override
  Future<SemanticTokens?> provideDocumentRangeSemanticTokens(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    calls++;
    return SemanticTokens(
      data: <SemanticToken>[
        const SemanticToken(
          line: 0,
          character: 0,
          length: 3,
          tokenType: 'class',
        ),
      ],
    );
  }
}

void main() {
  group('the boundary itself (textModel.ts:188,368; model.ts:1629-1633)', () {
    test('shouldSynchronizeModel is inclusive at 50 MB and false above it', () {
      expect(kModelSyncLimit, 50 * 1024 * 1024);
      expect(shouldSynchronizeModel(modelValueLength: kModelSyncLimit), isTrue);
      expect(
        shouldSynchronizeModel(modelValueLength: kModelSyncLimit + 1),
        isFalse,
      );
      expect(
        LanguageFeatureCandidate.forDocument(
          languageId: 'dart',
          documentUri: _documentUri,
          modelValueLength: kModelSyncLimit + 1,
        ).isSynchronized,
        isFalse,
      );
      expect(
        LanguageFeatureCandidate.forDocument(
          languageId: 'dart',
          documentUri: _documentUri,
          modelValueLength: kModelSyncLimit,
        ).isSynchronized,
        isTrue,
      );
    });
  });

  group('an unsynchronized model drops ordinary providers on every path', () {
    test('completion path (CompletionService.provideCompletions)', () async {
      final _CompletionProvider ordinary = _CompletionProvider('ordinary');
      final _CompletionProvider allModels = _CompletionProvider('all-models');
      final CompletionService service = CompletionService();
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
      expect(
        await service.provideCompletions(
          controller: big,
          position: const Position(1, 1),
        ),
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

      // Control: the very same registry on a small model still asks the
      // ordinary provider, so the drop above is the size gate alone.
      final Document small = Document.create('ab');
      final MonacoEditorController normal = MonacoEditorController(
        model: small,
        languageId: 'dart',
        documentUri: _documentUri,
      );
      final CompletionList? control = await service.provideCompletions(
        controller: normal,
        position: const Position(1, 1),
      );
      expect(ordinary.calls, 1);
      expect(
        control!.items.map((CompletionItem item) => item.label),
        containsAll(<String>['ordinary', 'all-models']),
      );
      normal.dispose();
      small.dispose();
    });

    test(
      'folding path (FoldingRangeService.provideFoldingRangesOrNull)',
      () async {
        final _FoldingProvider ordinary = _FoldingProvider('ordinary');
        final _FoldingProvider allModels = _FoldingProvider('all-models');
        final FoldingRangeService service = FoldingRangeService();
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
        expect(
          await service.provideFoldingRangesOrNull(controller: big),
          isNotNull,
          reason:
              'the hasAccessToAllModels registration still returns an array',
        );
        expect(ordinary.calls, 0, reason: 'score 0 without synchronization');
        expect(allModels.calls, 1);
        big.dispose();
        tooLarge.dispose();

        final Document small = Document.create('ab');
        final MonacoEditorController normal = MonacoEditorController(
          model: small,
          languageId: 'dart',
          documentUri: _documentUri,
        );
        expect(
          await service.provideFoldingRangesOrNull(controller: normal),
          isNotNull,
        );
        expect(
          ordinary.calls,
          1,
          reason: 'control: small model is synchronized',
        );
        normal.dispose();
        small.dispose();
      },
    );

    test('range semantic-tokens path (provideResultForModel)', () async {
      final _RangeProvider ordinary = _RangeProvider('ordinary');
      final _RangeProvider allModels = _RangeProvider('all-models');
      final DocumentRangeSemanticTokensService service =
          DocumentRangeSemanticTokensService();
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
      expect(
        await service.provideResultForModel(
          model: tooLarge,
          languageId: 'dart',
          documentUri: _documentUri,
          range: Range(1, 1, 1, 6),
        ),
        isNotNull,
      );
      expect(ordinary.calls, 0, reason: 'score 0 without synchronization');
      expect(allModels.calls, 1);
      tooLarge.dispose();

      final Document small = Document.create('abcdef');
      final DocumentRangeSemanticTokensResult? control = await service
          .provideResultForModel(
            model: small,
            languageId: 'dart',
            documentUri: _documentUri,
            range: Range(1, 1, 1, 6),
          );
      expect(control, isNotNull);
      expect(ordinary.calls, 1, reason: 'control: small model is synchronized');
      small.dispose();
    });
  });
}
