// Upstream-derived tests for the sticky-scroll model
// (`contrib/stickyScroll/browser/stickyScrollElement.ts`,
// `stickyScrollModelProvider.ts`, `stickyScrollProvider.ts`).
//
// Covered here:
//  * the outline builder (`_stickyModelFromOutlineModel` /
//    `_stickyModelFromOutlineElement`): sibling order, the
//    "selection start == body end" skip, the same-start-line flattening, and
//    the `(selectionRange.start, range.end)` element range;
//  * the folding builder (`_fromFoldingRegions`): nesting through the parent
//    index and the `endLine + 1` range end;
//  * the indentation model (`computeIndentationScopes`);
//  * the candidate walk (`getCandidateStickyLinesIntersectingFromStickyModel`):
//    binary-searched child windows, the intersection test, the depth `top`,
//    the `end - 1` candidate end, and the `isValidRange` guard;
//  * the provider chain (`StickyModelProvider`): the `defaultModel` selection
//    order and the "newer request supersedes an in-flight one" guard.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/sticky_scroll_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

DocumentSymbol _symbol(
  String name, {
  required int startLine,
  required int endLine,
  int? selectionLine,
  List<DocumentSymbol> children = const <DocumentSymbol>[],
}) {
  final int selection = selectionLine ?? startLine;
  return DocumentSymbol(
    name: name,
    kind: 'function',
    range: Range(startLine, 1, endLine, 1),
    selectionRange: Range(selection, 1, selection, 6),
    children: children,
  );
}

StickyModel _modelWith(StickyElement element) =>
    StickyModel(versionId: 1, languageId: 'dart', element: element);

class _FixedSymbolProvider implements DocumentSymbolProvider {
  _FixedSymbolProvider(this.symbols);

  final List<DocumentSymbol> symbols;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => symbols;
}

/// Candidate provider whose completions the test controls, for the
/// "newer request supersedes the older one" guard.
class _ManualCandidateProvider extends StickyModelCandidateProvider {
  final List<Completer<StickyModel?>> completers = <Completer<StickyModel?>>[];

  @override
  StickyModel? get stickyModel => null;

  @override
  Future<StickyModel?> computeStickyModel(CancellationToken token) {
    final Completer<StickyModel?> completer = Completer<StickyModel?>();
    completers.add(completer);
    return completer.future;
  }
}

void main() {
  group('outline model', () {
    test('builds the nested element tree from document symbols', () {
      final List<DocumentSymbol> symbols = <DocumentSymbol>[
        _symbol(
          'A',
          startLine: 1,
          endLine: 11,
          children: <DocumentSymbol>[
            _symbol(
              'f',
              startLine: 2,
              endLine: 10,
              children: <DocumentSymbol>[
                _symbol('x', startLine: 3, endLine: 3),
              ],
            ),
          ],
        ),
      ];
      final StickyElement root = stickyOutlineElementFromSymbols(symbols);
      expect(root.children, hasLength(1));
      expect(root.children.single.range!.startLineNumber, 1);
      expect(root.children.single.range!.endLineNumber, 11);
      expect(root.children.single.children, hasLength(1));
      final StickyElement method = root.children.single.children.single;
      expect(method.range!.startLineNumber, 2);
      expect(method.range!.endLineNumber, 10);
      // `x` selection start (3) == its range end (3): no body, no row.
      expect(method.children, isEmpty);
      // The outline builder passes `undefined` as parent upstream.
      expect(method.parent, isNull);
    });

    test('sibling order is start ascending then end descending', () {
      final List<DocumentSymbol> symbols = <DocumentSymbol>[
        _symbol('later', startLine: 3, endLine: 9),
        _symbol('short', startLine: 1, endLine: 4),
        _symbol('long', startLine: 1, endLine: 12),
      ];
      final StickyElement root = stickyOutlineElementFromSymbols(symbols);
      expect(
        root.children.map((StickyElement e) => e.range!.startLineNumber),
        <int>[1, 1, 3],
      );
      expect(
        root.children.map((StickyElement e) => e.range!.endLineNumber),
        <int>[12, 4, 9],
      );
    });

    test('a child starting on its parent start line is flattened', () {
      final List<DocumentSymbol> symbols = <DocumentSymbol>[
        _symbol(
          'A',
          startLine: 1,
          endLine: 11,
          children: <DocumentSymbol>[
            _symbol(
              'B',
              startLine: 1,
              endLine: 8,
              children: <DocumentSymbol>[
                _symbol('C', startLine: 2, endLine: 7),
              ],
            ),
          ],
        ),
      ];
      final StickyElement root = stickyOutlineElementFromSymbols(symbols);
      expect(root.children.single.children, hasLength(1));
      expect(root.children.single.children.single.range!.startLineNumber, 2);
      expect(root.children.single.children.single.range!.endLineNumber, 7);
    });

    test('a child whose selection range ends with its body is skipped', () {
      final List<DocumentSymbol> symbols = <DocumentSymbol>[
        _symbol(
          'A',
          startLine: 1,
          endLine: 11,
          children: <DocumentSymbol>[
            _symbol('one-liner', startLine: 4, endLine: 4),
            _symbol('body', startLine: 5, endLine: 9),
          ],
        ),
      ];
      final StickyElement root = stickyOutlineElementFromSymbols(symbols);
      expect(
        root.children.single.children.map(
          (StickyElement e) => e.range!.startLineNumber,
        ),
        <int>[5],
      );
    });
  });

  group('folding model', () {
    test('nests regions by enclosing range and stores endLine + 1', () {
      final List<FoldingRegion> regions = <FoldingRegion>[
        const FoldingRegion(startLine: 1, endLine: 11),
        const FoldingRegion(startLine: 2, endLine: 10),
        const FoldingRegion(startLine: 5, endLine: 6),
      ];
      final StickyElement root = stickyElementFromFoldingRegions(regions);
      expect(root.children, hasLength(1));
      final StickyElement outer = root.children.single;
      expect(outer.range!.startLineNumber, 1);
      expect(outer.range!.endLineNumber, 12);
      final StickyElement inner = outer.children.single;
      expect(inner.range!.startLineNumber, 2);
      expect(inner.range!.endLineNumber, 11);
      expect(inner.children.single.range!.startLineNumber, 5);
      expect(identical(inner.parent, outer), isTrue);
    });
  });

  group('indentation model', () {
    test('detects indented scopes and ends them before the dedent', () {
      const List<String> lines = <String>[
        'class A {',
        '  void f() {',
        '    a();',
        '    b();',
        '  }',
        '}',
      ];
      final List<StickyRange> scopes = computeIndentationScopes(
        lines,
        tabSize: 4,
      );
      expect(scopes, hasLength(2));
      expect(scopes[0].startLineNumber, 1);
      // `  }` on line 5 is still inside `class A {`, which ends on line 6.
      expect(scopes[0].endLineNumber, 5);
      expect(scopes[1].startLineNumber, 2);
      expect(scopes[1].endLineNumber, 4);
    });

    test('blank lines inside a scope do not end it', () {
      const List<String> lines = <String>[
        'class A {',
        '  a();',
        '',
        '  b();',
        '}',
      ];
      final List<StickyRange> scopes = computeIndentationScopes(
        lines,
        tabSize: 4,
      );
      expect(scopes, hasLength(1));
      expect(scopes.single.startLineNumber, 1);
      expect(scopes.single.endLineNumber, 4);
    });

    test('scopes form one nested chain below the root', () {
      final StickyElement root = stickyElementFromIndentationScopes(
        const <StickyRange>[StickyRange(1, 10), StickyRange(2, 9)],
      );
      expect(root.children, hasLength(1));
      expect(root.children.single.children, hasLength(1));
      expect(root.children.single.children.single.range!.startLineNumber, 2);
    });
  });

  group('candidate provider', () {
    /// root -> (1, 11) -> (2, 10), as the outline builder produces.
    StickyElement nestedElement() {
      final StickyElement inner = StickyElement(
        range: const StickyRange(2, 10),
      );
      final StickyElement outer = StickyElement(
        range: const StickyRange(1, 11),
        children: <StickyElement>[inner],
      );
      return StickyElement(children: <StickyElement>[outer]);
    }

    test('returns intersecting scopes with depth tops and end - 1', () {
      final StickyLineCandidateProvider provider = StickyLineCandidateProvider(
        model: _modelWith(nestedElement()),
        lineCount: 20,
        lineHeight: 19,
      );
      final List<StickyLineCandidate> candidates = provider
          .getCandidateStickyLinesIntersecting(const StickyRange(5, 6));
      expect(candidates, hasLength(2));
      expect(candidates[0].startLineNumber, 1);
      expect(candidates[0].endLineNumber, 10);
      expect(candidates[0].top, 0);
      expect(candidates[1].startLineNumber, 2);
      expect(candidates[1].endLineNumber, 9);
      expect(candidates[1].top, 19);
    });

    test('ignores scopes outside the queried range', () {
      final StickyLineCandidateProvider provider = StickyLineCandidateProvider(
        model: _modelWith(nestedElement()),
        lineCount: 20,
        lineHeight: 19,
      );
      expect(
        provider.getCandidateStickyLinesIntersecting(const StickyRange(15, 16)),
        isEmpty,
      );
    });

    test('ignores a scope that hides no line and an out-of-model range', () {
      final StickyElement shortScope = StickyElement(
        range: const StickyRange(1, 2),
      );
      final StickyElement invalidScope = StickyElement(
        range: const StickyRange(3, 99),
      );
      final StickyElement root = StickyElement(
        children: <StickyElement>[shortScope, invalidScope],
      );
      final StickyLineCandidateProvider provider = StickyLineCandidateProvider(
        model: _modelWith(root),
        lineCount: 20,
        lineHeight: 19,
      );
      expect(
        provider.getCandidateStickyLinesIntersecting(const StickyRange(1, 20)),
        isEmpty,
      );
    });
  });

  group('provider chain', () {
    List<FoldingRegion> folds() => <FoldingRegion>[
      const FoldingRegion(startLine: 1, endLine: 11),
      const FoldingRegion(startLine: 2, endLine: 10),
    ];

    test('outlineModel prefers the outline model', () async {
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FixedSymbolProvider(<DocumentSymbol>[
          _symbol(
            'A',
            startLine: 1,
            endLine: 11,
            children: <DocumentSymbol>[_symbol('f', startLine: 2, endLine: 10)],
          ),
        ]),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'x\n' * 12,
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final StickyModelProvider provider = StickyModelProvider(
        defaultModel: 'outlineModel',
        outline: StickyModelFromOutlineProvider(
          service: service,
          controller: controller,
        ),
        folding: StickyModelFromFoldingProvider(
          regions: folds,
          versionId: () => 1,
          languageId: () => 'dart',
        ),
        indentation: StickyModelFromIndentationProvider(
          scopes: () => const <StickyRange>[StickyRange(1, 10)],
          versionId: () => 1,
          languageId: () => 'dart',
        ),
      );
      final StickyModel? model = await provider.update(
        (CancellationTokenSource()..token).token,
      );
      expect(model, isNotNull);
      expect(model!.outlineProviderId, isNull);
      // Outline model: element range (selection start, body end).
      expect(model.element!.children, hasLength(1));
      expect(model.element!.children.single.range!.endLineNumber, 11);
      expect(model.element!.children.single.children, hasLength(1));
    });

    test('outlineModel falls back to the folding model when symbols are '
        'empty', () async {
      final DocumentSymbolService service = DocumentSymbolService();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'x\n' * 12,
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final StickyModelProvider provider = StickyModelProvider(
        defaultModel: 'outlineModel',
        outline: StickyModelFromOutlineProvider(
          service: service,
          controller: controller,
        ),
        folding: StickyModelFromFoldingProvider(
          regions: folds,
          versionId: () => 7,
          languageId: () => 'dart',
        ),
        indentation: StickyModelFromIndentationProvider(
          scopes: () => const <StickyRange>[StickyRange(1, 10)],
          versionId: () => 7,
          languageId: () => 'dart',
        ),
      );
      final StickyModel? model = await provider.update(
        (CancellationTokenSource()..token).token,
      );
      expect(model, isNotNull);
      expect(model!.versionId, 7);
      // Folding model: range end is the fold end plus one.
      expect(model.element!.children.single.range!.endLineNumber, 12);
    });

    test('foldingProviderModel skips the outline model', () async {
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _FixedSymbolProvider(<DocumentSymbol>[
          _symbol('A', startLine: 1, endLine: 11),
        ]),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'x\n' * 12,
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final StickyModelProvider provider = StickyModelProvider(
        defaultModel: 'foldingProviderModel',
        outline: StickyModelFromOutlineProvider(
          service: service,
          controller: controller,
        ),
        folding: StickyModelFromFoldingProvider(
          regions: folds,
          versionId: () => 1,
          languageId: () => 'dart',
        ),
      );
      final StickyModel? model = await provider.update(
        (CancellationTokenSource()..token).token,
      );
      // Outline would report (1, 11); folding reports (1, 12).
      expect(model!.element!.children.single.range!.endLineNumber, 12);
    });

    test('indentationModel only consults the indentation model', () async {
      final StickyModelProvider provider = StickyModelProvider(
        defaultModel: 'indentationModel',
        outline: StickyModelFromOutlineProvider(
          service: DocumentSymbolService(),
          controller: MonacoEditorController(text: 'x'),
        ),
        folding: StickyModelFromFoldingProvider(
          regions: folds,
          versionId: () => 1,
          languageId: () => 'dart',
        ),
        indentation: StickyModelFromIndentationProvider(
          scopes: () => const <StickyRange>[StickyRange(3, 9)],
          versionId: () => 3,
          languageId: () => 'dart',
        ),
      );
      final StickyModel? model = await provider.update(
        (CancellationTokenSource()..token).token,
      );
      expect(model!.versionId, 3);
      expect(model.element!.children.single.range!.startLineNumber, 3);
    });

    test('an unknown defaultModel registers no candidate provider', () async {
      final StickyModelProvider provider = StickyModelProvider(
        defaultModel: 'notAModel',
        folding: StickyModelFromFoldingProvider(
          regions: folds,
          versionId: () => 1,
          languageId: () => 'dart',
        ),
      );
      expect(provider.providers, isEmpty);
      expect(
        await provider.update((CancellationTokenSource()..token).token),
        isNull,
      );
    });

    test('a newer update supersedes the in-flight one', () async {
      final _ManualCandidateProvider candidate = _ManualCandidateProvider();
      final StickyModelProvider provider = StickyModelProvider(
        defaultModel: 'indentationModel',
        indentation: candidate,
      );
      final Future<StickyModel?> first = provider.update(
        (CancellationTokenSource()..token).token,
      );
      await Future<void>.delayed(Duration.zero);
      expect(candidate.completers, hasLength(1));
      final Future<StickyModel?> second = provider.update(
        (CancellationTokenSource()..token).token,
      );
      await Future<void>.delayed(Duration.zero);
      expect(candidate.completers, hasLength(2));
      candidate.completers[0].complete(
        _modelWith(
          StickyElement(
            children: <StickyElement>[
              StickyElement(range: const StickyRange(1, 10)),
            ],
          ),
        ),
      );
      candidate.completers[1].complete(
        _modelWith(
          StickyElement(
            children: <StickyElement>[
              StickyElement(range: const StickyRange(2, 9)),
            ],
          ),
        ),
      );
      // The first request resolves but its generation is stale.
      expect(await first, isNull);
      final StickyModel? accepted = await second;
      expect(accepted, isNotNull);
      expect(accepted!.element!.children.single.range!.startLineNumber, 2);
      expect(provider.model, same(accepted));
    });

    test('cancellation drops the result', () async {
      final CancellationTokenSource source = CancellationTokenSource();
      source.cancel();
      final StickyModelProvider provider = StickyModelProvider(
        defaultModel: 'outlineModel',
        outline: StickyModelFromOutlineProvider(
          service: DocumentSymbolService(),
          controller: MonacoEditorController(text: 'x'),
        ),
        folding: StickyModelFromFoldingProvider(
          regions: folds,
          versionId: () => 1,
          languageId: () => 'dart',
        ),
      );
      expect(await provider.update(source.token), isNull);
      expect(provider.model, isNull);
    });
  });
}
