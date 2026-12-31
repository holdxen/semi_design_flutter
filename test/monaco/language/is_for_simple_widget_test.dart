// `isForSimpleWidget` — the model flag that completes the second conjunct of
// `shouldSynchronizeModel` (`model.ts:1629-1633`) and the creation option the
// port mirrors on `Document.create`.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/model.ts:724-729` — `ITextModel.isForSimpleWidget`
//    (`@internal`: "This model is constructed for a simple widget code
//    editor"), `:1629-1633` — `shouldSynchronizeModel(model) =
//    !model.isTooLargeForSyncing() && !model.isForSimpleWidget`, `:641-651` —
//    `ITextModelCreationOptions.isForSimpleWidget` (`@internal`);
//  * `src/vs/editor/common/model/textModel.ts:193-194`
//    (`DEFAULT_CREATION_OPTIONS.isForSimpleWidget: false`), `:251,320`
//    (`this.isForSimpleWidget = creationOptions.isForSimpleWidget`);
//  * `src/vs/editor/common/services/modelService.ts:440`
//    (`createModel(value, languageSelection, resource?,
//    isForSimpleWidget: boolean = false)`) — the only setter in `src/vs/**`:
//    every `createModel(..., true)` call site lives under `src/vs/workbench/**`
//    (chat, notebook diff, debug REPL, suggest-enabled input, terminal chat),
//    zero under `src/vs/editor/**`;
//  * Monaco's public surface never exposes it: `monaco.d.ts:1034`
//    (`createModel(value, language?, uri?)`), `standaloneEditor.ts:224-235` →
//    `standaloneCodeEditor.ts:616-617` (`modelService.createModel(value,
//    languageSelection, uri)` — three arguments), and the string
//    `isForSimpleWidget` appears nowhere in `monaco.d.ts`;
//  * behavioral consumers inside `src/vs/editor`: `languageFeatureRegistry
//    .ts:189` (registry score) and `wordHighlighter.ts:100` (other-model
//    filter) read `shouldSynchronizeModel(model)`; `indentation.ts:118,232`
//    and the `modelService.ts:203-558` reads only round the flag through
//    `getCreationOptions` — the values they consume (`tabSize`,
//    `insertSpaces`) never depend on it.
//
// The port mirrors the flag as a `Document.create` creation option (default
// `false`, 1:1 with `modelService.createModel`'s default) and threads it
// through `shouldSynchronizeModel` / `LanguageFeatureCandidate.forDocument`
// into every candidate-scored consumer, so the gate is literally
// `!isTooLargeForSyncing() && !isForSimpleWidget` instead of "the 50 MB half
// only". Because Monaco's standalone `createModel` cannot set the flag, every
// production document in this port is `false` — the `true` path is pinned here
// so the modelled conjunct cannot silently regress.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/diff/document_diff_provider.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computer.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/document_range_semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_token_styling.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens_rendering.dart';
import 'package:semi_design_flutter/src/monaco/language/structural_diff.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _documentUri = 'file:///work/main.dart';

const SemanticTokensLegend _legend = SemanticTokensLegend(
  tokenTypes: <String>['class'],
  tokenModifiers: <String>['declaration'],
);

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

class _RangeProvider implements DocumentRangeSemanticTokensProvider {
  _RangeProvider(this.name);

  final String name;
  int calls = 0;

  @override
  SemanticTokensLegend get legend => _legend;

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

class _SemanticProvider implements SemanticTokensProvider {
  _SemanticProvider(this.name);

  final String name;
  int calls = 0;

  @override
  SemanticTokensLegend get legend => _legend;

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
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

class _MultiProvider implements MultiDocumentHighlightProvider {
  _MultiProvider();

  int calls = 0;
  List<Document>? lastOtherModels;

  @override
  Future<Map<Document, List<DocumentHighlight>>?>
  provideMultiDocumentHighlights(
    Document primaryModel,
    Position position,
    List<Document> otherModels,
    CancellationToken token,
  ) async {
    calls++;
    lastOtherModels = otherModels;
    return <Document, List<DocumentHighlight>>{};
  }
}

class _StructuralProvider implements StructuralDiffProvider {
  _StructuralProvider(this.calls);

  final List<String> calls;

  @override
  FutureOr<StructuralDiff?> provideStructuralDiff(
    StructuralDiffModel originalModel,
    StructuralDiffModel modifiedModel,
    StructuralDiffContext context,
    CancellationToken token,
  ) async {
    calls.add('structural');
    return null;
  }
}

/// The upstream "text diff completed" answer, so `compute` reaches the
/// provider walk (`structuralDiff.ts:96-128`).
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

StructuralDiffModel _structuralModel({
  required String id,
  bool isForSimpleWidget = false,
}) {
  final Document document = Document.create(
    'const value = 1;\n',
    isForSimpleWidget: isForSimpleWidget,
  );
  addTearDown(document.dispose);
  return StructuralDiffModel(id: id, document: document, languageId: 'dart');
}

void main() {
  group('model state (textModel.ts:193-194,251,320; modelService.ts:440)', () {
    test('Document.create defaults isForSimpleWidget to false', () {
      final Document plain = Document.create('ab');
      addTearDown(plain.dispose);
      expect(
        plain.isForSimpleWidget,
        isFalse,
        reason: 'DEFAULT_CREATION_OPTIONS.isForSimpleWidget: false',
      );
    });

    test('Document.create carries an explicit simple-widget model', () {
      final Document simple = Document.create(
        'ab',
        isForSimpleWidget: true,
      );
      addTearDown(simple.dispose);
      expect(
        simple.isForSimpleWidget,
        isTrue,
        reason: 'modelService.createModel(..., isForSimpleWidget: true)',
      );
    });
  });

  group('shouldSynchronizeModel (model.ts:1629-1633)', () {
    test('the simple-widget conjunct wins over the size conjunct', () {
      expect(shouldSynchronizeModel(modelValueLength: 2), isTrue);
      expect(
        shouldSynchronizeModel(modelValueLength: 2, isForSimpleWidget: true),
        isFalse,
        reason: '!model.isForSimpleWidget',
      );
      expect(
        shouldSynchronizeModel(
          modelValueLength: kModelSyncLimit,
          isForSimpleWidget: true,
        ),
        isFalse,
        reason: 'the flag gates even a small-enough model',
      );
      expect(
        shouldSynchronizeModel(
          modelValueLength: kModelSyncLimit + 1,
          isForSimpleWidget: false,
        ),
        isFalse,
        reason: 'the size half is unchanged',
      );
    });

    test(
      'the default false keeps the 50 MB half as the only gate',
      () {
        expect(shouldSynchronizeModel(modelValueLength: kModelSyncLimit), isTrue);
        expect(
          shouldSynchronizeModel(modelValueLength: kModelSyncLimit + 1),
          isFalse,
        );
      },
    );
  });

  group('LanguageFeatureCandidate.forDocument', () {
    test('isForSimpleWidget: true -> unsynchronized for a small buffer', () {
      expect(
        LanguageFeatureCandidate.forDocument(
          languageId: 'dart',
          documentUri: _documentUri,
          modelValueLength: 2,
          isForSimpleWidget: true,
        ).isSynchronized,
        isFalse,
      );
      expect(
        LanguageFeatureCandidate.forDocument(
          languageId: 'dart',
          documentUri: _documentUri,
          modelValueLength: 2,
        ).isSynchronized,
        isTrue,
        reason: 'default false: the plain path is unchanged',
      );
    });

    test('the flag wins over the "no model to measure" default', () {
      expect(
        LanguageFeatureCandidate.forDocument(
          languageId: 'dart',
          isForSimpleWidget: true,
        ).isSynchronized,
        isFalse,
        reason: 'a caller that knows the flag knows the model',
      );
      expect(
        LanguageFeatureCandidate.forDocument(languageId: 'dart').isSynchronized,
        isTrue,
      );
    });
  });

  group('wired consumers drop ordinary providers on a simple-widget model', () {
    test('controller candidate (MonacoEditorController.languageFeatureCandidate)', () {
      final Document simple = Document.create('ab', isForSimpleWidget: true);
      final MonacoEditorController controller = MonacoEditorController(
        model: simple,
        languageId: 'dart',
        documentUri: _documentUri,
      );
      addTearDown(controller.dispose);
      addTearDown(simple.dispose);

      expect(controller.languageFeatureCandidate.isSynchronized, isFalse);
      expect(
        controller.languageFeatureCandidate.uri,
        Uri.parse(_documentUri),
        reason: 'only the synchronization half changes',
      );
    });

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

      final Document simple = Document.create('ab', isForSimpleWidget: true);
      final MonacoEditorController controller = MonacoEditorController(
        model: simple,
        languageId: 'dart',
        documentUri: _documentUri,
      );
      expect(
        await service.provideCompletions(
          controller: controller,
          position: const Position(1, 1),
        ),
        isNotNull,
        reason: 'the hasAccessToAllModels registration survives the gate',
      );
      expect(ordinary.calls, 0, reason: 'languageSelector.ts:66-68');
      expect(allModels.calls, 1);
      controller.dispose();
      simple.dispose();

      final Document plain = Document.create('ab');
      final MonacoEditorController normal = MonacoEditorController(
        model: plain,
        languageId: 'dart',
        documentUri: _documentUri,
      );
      final CompletionList? control = await service.provideCompletions(
        controller: normal,
        position: const Position(1, 1),
      );
      expect(ordinary.calls, 1, reason: 'control: default-false model runs it');
      expect(
        control!.items.map((CompletionItem item) => item.label),
        containsAll(<String>['ordinary', 'all-models']),
      );
      normal.dispose();
      plain.dispose();
    });

    test(
      'range semantic-tokens path (provideResultForModel, '
      'document_range_semantic_tokens.dart)',
      () async {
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

        final Document simple = Document.create(
          'abcdef',
          isForSimpleWidget: true,
        );
        expect(
          await service.provideResultForModel(
            model: simple,
            languageId: 'dart',
            documentUri: _documentUri,
            range: Range(1, 1, 1, 6),
          ),
          isNotNull,
        );
        expect(ordinary.calls, 0, reason: 'score 0 without synchronization');
        expect(allModels.calls, 1);
        simple.dispose();

        final Document plain = Document.create('abcdef');
        final DocumentRangeSemanticTokensResult? control = await service
            .provideResultForModel(
              model: plain,
              languageId: 'dart',
              documentUri: _documentUri,
              range: Range(1, 1, 1, 6),
            );
        expect(control, isNotNull);
        expect(ordinary.calls, 1, reason: 'control: default-false model runs it');
        plain.dispose();
      },
    );

    test(
      'document semantic-tokens path (provideTokensForModel, semantic_tokens.dart)',
      () async {
        final _SemanticProvider ordinary = _SemanticProvider('ordinary');
        final _SemanticProvider allModels = _SemanticProvider('all-models');
        final SemanticTokensService service = SemanticTokensService();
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

        final Document simple = Document.create(
          'class A {}',
          isForSimpleWidget: true,
        );
        expect(
          await service.provideTokensForModel(
            model: simple,
            languageId: 'dart',
            documentUri: _documentUri,
          ),
          isNotNull,
        );
        expect(ordinary.calls, 0, reason: 'score 0 without synchronization');
        expect(allModels.calls, 1);
        simple.dispose();

        final Document plain = Document.create('class A {}');
        final SemanticTokens? control = await service.provideTokensForModel(
          model: plain,
          languageId: 'dart',
          documentUri: _documentUri,
        );
        expect(control, isNotNull);
        expect(ordinary.calls, 1, reason: 'control: default-false model runs it');
        plain.dispose();
      },
    );

    test(
      'render driver (SemanticTokenRendering.requestTokens, '
      'semantic_tokens_rendering.dart)',
      () async {
        final _SemanticProvider ordinary = _SemanticProvider('ordinary');
        final _SemanticProvider allModels = _SemanticProvider('all-models');
        final SemanticTokensService service = SemanticTokensService();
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

        final Document simple = Document.create(
          'class A {}',
          isForSimpleWidget: true,
        );
        final TextModel simpleModel = TextModel.wrap(simple, languageId: 'dart');
        final SemanticTokenRendering simpleDriver = SemanticTokenRendering(
          service: service,
          model: simpleModel,
          languageId: 'dart',
          documentUri: _documentUri,
          styling: SemanticTokenStyling(legend: _legend),
        );
        await simpleDriver.requestTokens();
        expect(ordinary.calls, 0, reason: 'score 0 without synchronization');
        expect(allModels.calls, 1);
        simpleDriver.dispose();
        simpleModel.dispose(); // disposes the wrapped document too

        final TextModel plainModel = TextModel.createFromString(
          'class A {}',
          languageId: 'dart',
        );
        final SemanticTokenRendering plainDriver = SemanticTokenRendering(
          service: service,
          model: plainModel,
          languageId: 'dart',
          documentUri: _documentUri,
          styling: SemanticTokenStyling(legend: _legend),
        );
        await plainDriver.requestTokens();
        expect(ordinary.calls, 1, reason: 'control: default-false model runs it');
        plainDriver.dispose();
        plainModel.dispose();
      },
    );

    test(
      'multi-model word highlights exclude a simple-widget other model '
      '(wordHighlighter.ts:97-103)',
      () async {
        final MonacoEditorController primary = MonacoEditorController(
          text: 'foo bar',
          languageId: 'dart',
        );
        addTearDown(primary.dispose);
        final _MultiProvider flagged = _MultiProvider();
        final DocumentHighlightService flaggedService =
            DocumentHighlightService();
        flaggedService.multiDocumentRegistry.register(
          selector: const LanguageSelector.language('dart'),
          provider: flagged,
          priority: 10,
        );
        final Document otherDocument = Document.create(
          'foo baz foo',
          isForSimpleWidget: true,
        );
        final MonacoEditorController other = MonacoEditorController(
          model: otherDocument,
          languageId: 'dart',
          documentUri: _documentUri,
        );
        addTearDown(other.dispose);
        addTearDown(otherDocument.dispose);

        await flaggedService.provideMultiModelHighlights(
          controller: primary,
          position: const Position(1, 2),
          otherControllers: <MonacoEditorController>[other],
        );
        expect(flagged.calls, 1, reason: 'the primary model is asked');
        expect(
          flagged.lastOtherModels,
          isEmpty,
          reason: 'shouldSynchronizeModel(otherModel) excludes it',
        );

        final _MultiProvider plain = _MultiProvider();
        final DocumentHighlightService plainService = DocumentHighlightService();
        plainService.multiDocumentRegistry.register(
          selector: const LanguageSelector.language('dart'),
          provider: plain,
          priority: 10,
        );
        final Document plainOtherDocument = Document.create('foo baz foo');
        final MonacoEditorController plainOther = MonacoEditorController(
          model: plainOtherDocument,
          languageId: 'dart',
          documentUri: _documentUri,
        );
        addTearDown(plainOther.dispose);
        addTearDown(plainOtherDocument.dispose);

        await plainService.provideMultiModelHighlights(
          controller: primary,
          position: const Position(1, 2),
          otherControllers: <MonacoEditorController>[plainOther],
        );
        expect(plain.calls, 1);
        expect(
          plain.lastOtherModels,
          <Document>[plainOtherDocument],
          reason: 'control: default-false other model stays in',
        );
      },
    );

    test(
      'structural diff provider walk (structural_diff.dart:488-497)',
      () async {
        final StructuralDiffService service = StructuralDiffService();
        final List<String> calls = <String>[];
        int textDiffComputations = 0;
        Future<DocumentDiff?> computer(
          StructuralDiffModel originalModel,
          StructuralDiffModel modifiedModel,
          IDocumentDiffProviderOptions options,
          CancellationToken token,
        ) async {
          textDiffComputations++;
          return _identicalTextDiff(originalModel, modifiedModel, options, token);
        }

        service.registerProvider(
          selector: const LanguageSelector.language('dart'),
          provider: _StructuralProvider(calls),
        );

        final StructuralDiffResult? flaggedResult = await service.compute(
          computer,
          null,
          _structuralModel(id: 'file:///work/original.dart'),
          _structuralModel(
            id: _documentUri,
            isForSimpleWidget: true,
          ),
          (CancellationTokenSource()..token).token,
        );
        expect(flaggedResult, isNull);
        expect(
          calls,
          isEmpty,
          reason: 'the modified model is unsynchronized, so no provider runs',
        );
        expect(textDiffComputations, 0);

        final StructuralDiffResult? control = await service.compute(
          computer,
          null,
          _structuralModel(id: 'file:///work/original.dart'),
          _structuralModel(id: _documentUri),
          (CancellationTokenSource()..token).token,
        );
        expect(control, isNull, reason: 'the provider declined (returned null)');
        expect(calls, <String>['structural']);
        expect(textDiffComputations, 1);
      },
    );
  });
}
