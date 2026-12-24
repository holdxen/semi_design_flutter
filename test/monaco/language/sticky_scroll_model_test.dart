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
//    index and the `endLine + 1` range end, with containment matching
//    `FoldingRegions.getParentIndex` (siblings are not chained);
//  * the indentation model (`computeIndentationScopes`): the shared
//    `IndentRangeProvider` scanner (`computeIndentRangesFromLines`), offSide,
//    region markers (including JS `startFlags`/`endFlags`), indentation-depth
//    limits and the sibling/forest tree structure (the exhaustive upstream
//    fixtures live in `sticky_indentation_range_provider_test.dart`);
//  * the candidate walk (`getCandidateStickyLinesIntersectingFromStickyModel`):
//    binary-searched child windows, the intersection test, the depth `top`,
//    the `end - 1` candidate end, and the `isValidRange` guard;
//  * the provider chain (`StickyModelProvider`): the `defaultModel` selection
//    order and the "newer request supersedes an in-flight one" guard;
//  * outline provider grouping (`OutlineModel.create` + `_compact`): one group
//    per matching symbol provider (`root/provider_<index>` in
//    `LanguageFeatureRegistry.ordered` order), legacy flat
//    `SymbolInformation` providers merged into the same single ordered list
//    (priority descending, equal priorities non-builtin before builtin, then
//    later registration first),
//    `OutlineGroup.label` from `provider.displayName ?? 'Unknown Outline
//    Provider'`, empty/failing providers dropped, single group compaction;
//  * outline group selection (`_stickyModelFromOutlineModel`): keeping the
//    previous `outlineProviderId` (`preferredProvider`) while its group
//    exists, otherwise the `_findSumOfRangesOfGroup` maximum (first wins ties),
//    and the upstream single-group branch that carries `preferredProvider`
//    through unchanged;
//  * cancellation while providers are pending (the result is dropped rather
//    than falling through to folding, and a mid-flight cancellation keeps the
//    previous provider model like upstream CANCELED).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/sticky_scroll_model.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css_bindings.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css_language_service.dart';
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

MonacoEditorController _controller({
  String languageId = 'dart',
  int lines = 30,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'x\n' * lines,
    languageId: languageId,
  );
  addTearDown(controller.dispose);
  return controller;
}

CancellationToken _newToken() => (CancellationTokenSource()..token).token;

StickyModelFromOutlineProvider _outlineProvider(
  DocumentSymbolService service,
  MonacoEditorController controller,
) => StickyModelFromOutlineProvider(service: service, controller: controller);

class _MutableSymbolProvider implements DocumentSymbolProvider {
  _MutableSymbolProvider(this.symbols, {this.displayName});

  List<DocumentSymbol> symbols;
  int calls = 0;

  /// Upstream `DocumentSymbolProvider.displayName?: string`, exposed
  /// structurally (the port's provider interface does not declare it).
  final String? displayName;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return symbols;
  }
}

class _NullableSymbolProvider implements DocumentSymbolProvider {
  _NullableSymbolProvider(this.symbols);

  final List<DocumentSymbol>? symbols;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => symbols;
}

class _ThrowingSymbolProvider implements DocumentSymbolProvider {
  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => throw StateError('provider failed');
}

class _ControlledSymbolProvider implements DocumentSymbolProvider {
  final List<Completer<List<DocumentSymbol>?>> pending =
      <Completer<List<DocumentSymbol>?>>[];

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) {
    final Completer<List<DocumentSymbol>?> completer =
        Completer<List<DocumentSymbol>?>();
    pending.add(completer);
    return completer.future;
  }
}

class _LegacySymbolProvider implements SymbolInformationProvider {
  _LegacySymbolProvider(this.infos, {this.displayName});

  final List<SymbolInformation> infos;
  final String? displayName;
  int calls = 0;

  @override
  Future<List<SymbolInformation>?> provideSymbolInformation(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return infos;
  }
}

List<(int, int, double, double)> _candidateTuples(
  List<StickyLineCandidate> candidates,
) => <(int, int, double, double)>[
  for (final StickyLineCandidate candidate in candidates)
    (
      candidate.startLineNumber,
      candidate.endLineNumber,
      candidate.top,
      candidate.height,
    ),
];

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

    test('a parent must contain the whole range, not just its start', () {
      // Upstream `FoldingRegions.ensureParentIndices`: `(2,5)` starts before
      // `(3,8)` but does not contain its end, so `(3,8)` is a sibling under
      // `(1,10)`. The old start-only stack parented it under `(2,5)`.
      final List<FoldingRegion> regions = <FoldingRegion>[
        const FoldingRegion(startLine: 1, endLine: 10),
        const FoldingRegion(startLine: 2, endLine: 5),
        const FoldingRegion(startLine: 3, endLine: 8),
      ];
      final StickyElement root = stickyElementFromFoldingRegions(regions);
      final StickyElement outer = root.children.single;
      expect(outer.range!.startLineNumber, 1);
      expect(
        outer.children.map((StickyElement e) => e.range!.startLineNumber),
        <int>[2, 3],
      );
      expect(outer.children[1].children, isEmpty);
      expect(identical(outer.children[1].parent, outer), isTrue);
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

    test('scopes use the folding half-open range convention', () {
      final StickyElement root = stickyElementFromIndentationScopes(
        const <StickyRange>[StickyRange(1, 10), StickyRange(2, 9)],
      );
      // `computeIndentationScopes` ends are inclusive (FoldingRegions
      // convention); upstream `_fromFoldingRegions` stores `endLine + 1`.
      expect(root.children.single.range!.endLineNumber, 11);
      expect(root.children.single.children.single.range!.endLineNumber, 10);
      // The candidate provider's `end - 1` is therefore the scope's last
      // indented line and `findScrollWidgetState`'s `end + 1` is the line
      // after the block, exactly like the folding model.
      final StickyLineCandidateProvider provider = StickyLineCandidateProvider(
        model: _modelWith(root),
        lineCount: 20,
        lineHeight: 19,
      );
      final List<StickyLineCandidate> candidates = provider
          .getCandidateStickyLinesIntersecting(const StickyRange(5, 6));
      expect(candidates, hasLength(2));
      expect(candidates[0].endLineNumber, 10);
      expect(candidates[1].endLineNumber, 9);
      expect(candidates[1].top, 19);
    });

    // Wave146: the indentation model now mirrors upstream
    // `IndentRangeProvider` (`computeRanges` + `FoldingRegions` parent
    // indices) instead of the old per-line heuristic. These model-level tests
    // cover the shapes that differ from the heuristic: sibling scopes under a
    // parent, the single-body-line minimum, offSide, markers and the limit.
    test('upstream Fold Java scopes are siblings under their class, not a '
        'chain', () {
      const List<String> lines = <String>[
        /* 1*/ 'class A {',
        /* 2*/ '  void foo() {',
        /* 3*/ '    console.log();',
        /* 4*/ '    console.log();',
        /* 5*/ '  }',
        /* 6*/ '',
        /* 7*/ '  void bar() {',
        /* 8*/ '    console.log();',
        /* 9*/ '  }',
        /*10*/ '}',
        /*11*/ 'interface B {',
        /*12*/ '  void bar();',
        /*13*/ '}',
      ];
      final List<StickyRange> scopes = computeIndentationScopes(
        lines,
        tabSize: 4,
      );
      expect(
        scopes.map((StickyRange s) => (s.startLineNumber, s.endLineNumber)),
        <(int, int)>[(1, 9), (2, 4), (7, 8), (11, 12)],
        reason: 'upstream `Fold Java` ranges',
      );
      final StickyElement root = stickyElementFromIndentationScopes(scopes);
      expect(
        root.children.map((StickyElement e) => e.range!.startLineNumber),
        <int>[1, 11],
        reason: 'two root scopes: the class and the interface',
      );
      final StickyElement outer = root.children.first;
      expect(outer.range!.endLineNumber, 10, reason: 'sticky end is 9 + 1');
      expect(
        outer.children.map((StickyElement e) => e.range!.startLineNumber),
        <int>[2, 7],
        reason: 'the two methods are siblings under the class, not nested',
      );
      expect(
        outer.children.map((StickyElement e) => e.range!.endLineNumber),
        <int>[5, 9],
      );
      expect(
        outer.children.every((StickyElement e) => e.children.isEmpty),
        isTrue,
      );
      expect(root.children.last.range!.endLineNumber, 13);

      final StickyLineCandidateProvider candidates =
          StickyLineCandidateProvider(
            model: _modelWith(root),
            lineCount: 13,
            lineHeight: 19,
          );
      expect(
        _candidateTuples(
          candidates.getCandidateStickyLinesIntersecting(
            const StickyRange(8, 8),
          ),
        ),
        <(int, int, double, double)>[(1, 9, 0, 19), (7, 8, 19, 19)],
        reason: 'inside the second method only the class and that method stick',
      );
      expect(
        _candidateTuples(
          candidates.getCandidateStickyLinesIntersecting(
            const StickyRange(3, 3),
          ),
        ),
        <(int, int, double, double)>[(1, 9, 0, 19), (2, 4, 19, 19)],
        reason: 'inside the first method the first method sticks at depth 1',
      );
    });

    test('a single body line is enough for an indentation scope', () {
      // Upstream `endLineNumber - line >= 1`: `(1, 2)` is retained; the old
      // heuristic required `end > start + 1` and dropped this shape.
      final List<StickyRange> scopes = computeIndentationScopes(const <String>[
        'A',
        '  B',
      ], tabSize: 4);
      expect(scopes, hasLength(1));
      expect(scopes.single.startLineNumber, 1);
      expect(scopes.single.endLineNumber, 2);
      final StickyElement root = stickyElementFromIndentationScopes(scopes);
      expect(root.children.single.range!.endLineNumber, 3);
      final StickyLineCandidateProvider candidates =
          StickyLineCandidateProvider(
            model: _modelWith(root),
            lineCount: 2,
            lineHeight: 19,
          );
      expect(
        _candidateTuples(
          candidates.getCandidateStickyLinesIntersecting(
            const StickyRange(2, 2),
          ),
        ),
        <(int, int, double, double)>[(1, 2, 0, 19)],
        reason: 'upstream keeps a scope that hides its one body line',
      );
    });

    test('offSide ends the block above the blank run in the sticky model', () {
      const List<String> lines = <String>[
        /* 1*/ 'def a:',
        /* 2*/ '  pass',
        /* 3*/ '   ',
        /* 4*/ '  def b:',
        /* 5*/ '    pass',
        /* 6*/ '  ',
        /* 7*/ '      ',
        /* 8*/ 'def c: # since there was a deintent here',
      ];
      final StickyElement offSideRoot = stickyElementFromIndentationScopes(
        computeIndentationScopes(
          lines,
          tabSize: 4,
          foldingRules: const FoldingRules(offSide: true),
        ),
      );
      final StickyElement defaultRoot = stickyElementFromIndentationScopes(
        computeIndentationScopes(lines, tabSize: 4),
      );
      // Upstream `Fold Whitespace Python` (offSide true): `(1,5)` and
      // `(4,5)`. Without offSide the trailing blanks stay inside => `(1,7)`
      // and `(4,7)`.
      expect(offSideRoot.children.single.range!.endLineNumber, 6);
      expect(
        offSideRoot.children.single.children.single.range!.endLineNumber,
        6,
      );
      expect(defaultRoot.children.single.range!.endLineNumber, 8);
      expect(
        defaultRoot.children.single.children.single.range!.endLineNumber,
        8,
      );
      expect(
        _candidateTuples(
          StickyLineCandidateProvider(
            model: _modelWith(offSideRoot),
            lineCount: 8,
            lineHeight: 19,
          ).getCandidateStickyLinesIntersecting(const StickyRange(4, 4)),
        ),
        <(int, int, double, double)>[(1, 5, 0, 19), (4, 5, 19, 19)],
      );
      expect(
        _candidateTuples(
          StickyLineCandidateProvider(
            model: _modelWith(defaultRoot),
            lineCount: 8,
            lineHeight: 19,
          ).getCandidateStickyLinesIntersecting(const StickyRange(4, 4)),
        ),
        <(int, int, double, double)>[(1, 7, 0, 19), (4, 7, 19, 19)],
      );
    });

    test('foldingMaximumRegions keeps the shallow indentation levels in the '
        'sticky model', () {
      const List<String> lines = <String>[
        'class A {',
        '  void foo() {',
        '    console.log();',
        '    console.log();',
        '  }',
        '',
        '  void bar() {',
        '    console.log();',
        '  }',
        '}',
        'interface B {',
        '  void bar();',
        '}',
      ];
      final StickyElement limited = stickyElementFromIndentationScopes(
        computeIndentationScopes(lines, tabSize: 4, foldingMaximumRegions: 2),
      );
      expect(
        limited.children.map((StickyElement e) => e.range!.startLineNumber),
        <int>[1, 11],
      );
      expect(
        limited.children.every((StickyElement e) => e.children.isEmpty),
        isTrue,
        reason: 'limit 2 drops both indent-2 methods',
      );
      expect(
        _candidateTuples(
          StickyLineCandidateProvider(
            model: _modelWith(limited),
            lineCount: 13,
            lineHeight: 19,
          ).getCandidateStickyLinesIntersecting(const StickyRange(8, 8)),
        ),
        <(int, int, double, double)>[(1, 9, 0, 19)],
      );

      final StickyElement three = stickyElementFromIndentationScopes(
        computeIndentationScopes(lines, tabSize: 4, foldingMaximumRegions: 3),
      );
      expect(
        three.children.map((StickyElement e) => e.range!.startLineNumber),
        <int>[1, 11],
      );
      expect(
        three.children.first.children.map(
          (StickyElement e) => e.range!.startLineNumber,
        ),
        <int>[2],
        reason: 'limit 3 keeps the first boundary-indent method as a child',
      );
      expect(
        _candidateTuples(
          StickyLineCandidateProvider(
            model: _modelWith(three),
            lineCount: 13,
            lineHeight: 19,
          ).getCandidateStickyLinesIntersecting(const StickyRange(3, 3)),
        ),
        <(int, int, double, double)>[(1, 9, 0, 19), (2, 4, 19, 19)],
      );
    });

    test('region markers become sticky scopes through the folding-region '
        'model', () {
      const List<String> lines = <String>[
        /* 1*/ 'class A {',
        /* 2*/ '  #region',
        /* 3*/ '  void foo() {',
        /* 4*/ '     ',
        /* 5*/ '     return 0;',
        /* 6*/ '  }',
        /* 7*/ '  #endregion',
        /* 8*/ '}',
      ];
      const FoldingRules rules = FoldingRules(
        markers: FoldingMarkers(
          start: r'^\s*#region\b',
          end: r'^\s*#endregion\b',
        ),
      );
      final List<StickyRange> scopes = computeIndentationScopes(
        lines,
        tabSize: 4,
        foldingRules: rules,
      );
      expect(
        scopes.map((StickyRange s) => (s.startLineNumber, s.endLineNumber)),
        <(int, int)>[(1, 7), (2, 7), (3, 5)],
        reason: 'upstream `Inside region, indented`',
      );
      final StickyElement root = stickyElementFromIndentationScopes(scopes);
      expect(root.children.single.range!.endLineNumber, 8);
      expect(root.children.single.children.single.range!.endLineNumber, 8);
      expect(
        root
            .children
            .single
            .children
            .single
            .children
            .single
            .range!
            .endLineNumber,
        6,
      );
      expect(
        _candidateTuples(
          StickyLineCandidateProvider(
            model: _modelWith(root),
            lineCount: 8,
            lineHeight: 19,
          ).getCandidateStickyLinesIntersecting(const StickyRange(4, 4)),
        ),
        <(int, int, double, double)>[
          (1, 7, 0, 19),
          (2, 7, 19, 19),
          (3, 5, 38, 19),
        ],
        reason: 'the class, the #region marker and the method all stick',
      );
    });

    test('stateful marker flags reach the sticky indentation scopes', () {
      // Upstream `Markers with stateful flags`: `start: /^\s*#region\b/gi`
      // matches the upper-case `#REGION`, `end: /^\s*#endregion\b/g` matches
      // `#endregion`. The sticky adapter shares the folding scanner, so the
      // flags (previously dropped by the duplicate collector) reach it.
      const List<String> lines = <String>[
        /* 1*/ '#REGION',
        /* 2*/ '  void foo() {',
        /* 3*/ '    return;',
        /* 4*/ '  }',
        /* 5*/ '#endregion',
      ];
      const FoldingRules flagged = FoldingRules(
        markers: FoldingMarkers(
          start: r'^\s*#region\b',
          end: r'^\s*#endregion\b',
          startFlags: 'gi',
          endFlags: 'g',
        ),
      );
      final List<StickyRange> scopes = computeIndentationScopes(
        lines,
        tabSize: 4,
        foldingRules: flagged,
      );
      expect(
        scopes.map((StickyRange s) => (s.startLineNumber, s.endLineNumber)),
        <(int, int)>[(1, 5), (2, 3)],
        reason: 'start /gi opens a marker region at #REGION; end /g closes it',
      );
      final StickyElement root = stickyElementFromIndentationScopes(scopes);
      expect(root.children, hasLength(1));
      expect(root.children.single.range!.startLineNumber, 1);
      expect(root.children.single.range!.endLineNumber, 6);
      expect(root.children.single.children.single.range!.startLineNumber, 2);
      expect(root.children.single.children.single.range!.endLineNumber, 4);

      // Without `i`, `#REGION` is an ordinary indent-0 line and the
      // `#endregion` end marker pushes no marker region (no start marker was
      // seen), so the block ends before it: (1,4) and (2,3).
      final List<StickyRange> noI = computeIndentationScopes(
        lines,
        tabSize: 4,
        foldingRules: const FoldingRules(
          markers: FoldingMarkers(
            start: r'^\s*#region\b',
            end: r'^\s*#endregion\b',
          ),
        ),
      );
      expect(
        noI.map((StickyRange s) => (s.startLineNumber, s.endLineNumber)),
        <(int, int)>[(1, 4), (2, 3)],
        reason: 'case-sensitive start marker misses #REGION',
      );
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

  // Upstream `StickyModelFromCandidateOutlineProvider._stickyModelFromOutlineModel`
  // and `_findSumOfRangesOfGroup` (`stickyScrollModelProvider.ts:231-272,
  // 300-310`).
  group('outline group selection', () {
    StickyOutlineGroup group(
      String id,
      int order,
      List<DocumentSymbol> symbols,
    ) => StickyOutlineGroup(id: id, order: order, symbols: symbols);

    StickyOutlineGroup emptyGroup(String id, int order) =>
        group(id, order, const <DocumentSymbol>[]);

    test('the range sum adds every element including nested children', () {
      final List<DocumentSymbol> symbols = <DocumentSymbol>[
        _symbol(
          'outer',
          startLine: 1,
          endLine: 10,
          children: <DocumentSymbol>[
            _symbol('inner', startLine: 2, endLine: 9),
          ],
        ),
      ];
      // `(10 - 1) + (9 - 2) = 16`: the overlapping spans are counted once per
      // element, not de-duplicated.
      expect(stickyOutlineGroupRangeSum(symbols), 16);
    });

    test('picks the group with the largest sum of range spans', () {
      final List<DocumentSymbol> small = <DocumentSymbol>[
        _symbol('small', startLine: 1, endLine: 6), // 5
      ];
      final List<DocumentSymbol> large = <DocumentSymbol>[
        _symbol(
          'A',
          startLine: 1,
          endLine: 12, // 11
          children: <DocumentSymbol>[
            _symbol(
              'm',
              startLine: 2,
              endLine: 10, // 8
              children: <DocumentSymbol>[
                _symbol('x', startLine: 3, endLine: 8), // 5
              ],
            ),
          ],
        ),
      ];
      final StickyOutlineSelection selection = selectStickyOutlineGroup(
        groups: <StickyOutlineGroup>[
          group('root/provider_0', 0, small),
          group('root/provider_1', 1, large),
        ],
      );
      expect(selection.providerId, 'root/provider_1');
      expect(selection.symbols.single.name, 'A');
    });

    test('a tie keeps the first group in provider order', () {
      final StickyOutlineSelection selection = selectStickyOutlineGroup(
        groups: <StickyOutlineGroup>[
          group('root/provider_0', 0, <DocumentSymbol>[
            _symbol('first', startLine: 1, endLine: 7),
          ]),
          group('root/provider_1', 1, <DocumentSymbol>[
            _symbol('second', startLine: 4, endLine: 10),
          ]),
        ],
      );
      // Both sum 6; upstream only replaces the optimum on a strictly larger
      // sum (`if (totalSumRanges > maxTotalSumOfRanges)`).
      expect(selection.providerId, 'root/provider_0');
      expect(selection.symbols.single.name, 'first');
    });

    test('the preferred provider is kept while its group exists', () {
      final List<DocumentSymbol> small = <DocumentSymbol>[
        _symbol('small', startLine: 1, endLine: 6),
      ];
      final List<DocumentSymbol> large = <DocumentSymbol>[
        _symbol('large', startLine: 1, endLine: 20),
      ];
      final StickyOutlineSelection selection = selectStickyOutlineGroup(
        groups: <StickyOutlineGroup>[
          group('root/provider_0', 0, small),
          group('root/provider_1', 1, large),
        ],
        preferredProviderId: 'root/provider_0',
      );
      // The previous model's `outlineProviderId` wins over the larger group.
      expect(selection.providerId, 'root/provider_0');
      expect(selection.symbols.single.name, 'small');
    });

    test('a missing preferred provider falls back to the largest group', () {
      final StickyOutlineSelection selection = selectStickyOutlineGroup(
        groups: <StickyOutlineGroup>[
          group('root/provider_0', 0, <DocumentSymbol>[
            _symbol('small', startLine: 1, endLine: 6),
          ]),
          group('root/provider_1', 1, <DocumentSymbol>[
            _symbol('large', startLine: 1, endLine: 20),
          ]),
        ],
        preferredProviderId: 'root/provider_9',
      );
      expect(selection.providerId, 'root/provider_1');
      expect(selection.symbols.single.name, 'large');
    });

    test('a single group is compacted and reports no new provider id', () {
      final List<DocumentSymbol> symbols = <DocumentSymbol>[
        _symbol('only', startLine: 1, endLine: 9),
      ];
      final StickyOutlineSelection selection = selectStickyOutlineGroup(
        groups: <StickyOutlineGroup>[group('root/provider_3', 3, symbols)],
      );
      // `OutlineModel._compact` adopts the one group's elements, so the
      // `OutlineGroup` branch is not taken and the id stays undefined.
      expect(selection.providerId, isNull);
      expect(selection.symbols, same(symbols));
    });

    test('the single-group branch returns the incoming preferred id', () {
      final StickyOutlineSelection selection = selectStickyOutlineGroup(
        groups: <StickyOutlineGroup>[
          group('root/provider_0', 0, <DocumentSymbol>[
            _symbol('only', startLine: 1, endLine: 9),
          ]),
        ],
        preferredProviderId: 'root/provider_1',
      );
      // Upstream's else branch (`outlineElements = outlineModel.children`)
      // returns `providerID: preferredProvider` unchanged, even though the
      // selected elements are not an `OutlineGroup` anymore.
      expect(selection.providerId, 'root/provider_1');
      expect(selection.symbols.single.name, 'only');
    });

    test('empty groups do not count towards the group count', () {
      final List<DocumentSymbol> large = <DocumentSymbol>[
        _symbol('large', startLine: 1, endLine: 20),
      ];
      final StickyOutlineSelection single = selectStickyOutlineGroup(
        groups: <StickyOutlineGroup>[
          emptyGroup('root/provider_0', 0),
          group('root/provider_1', 1, large),
        ],
      );
      // One non-empty group: compacted, so no provider id.
      expect(single.providerId, isNull);
      expect(single.symbols.single.name, 'large');

      final StickyOutlineSelection multiple = selectStickyOutlineGroup(
        groups: <StickyOutlineGroup>[
          emptyGroup('root/provider_0', 0),
          group('root/provider_2', 2, large),
          group('root/provider_3', 3, <DocumentSymbol>[
            _symbol('small', startLine: 1, endLine: 4),
          ]),
        ],
      );
      expect(multiple.providerId, 'root/provider_2');
      expect(multiple.symbols.single.name, 'large');
    });

    test('no non-empty group selects nothing', () {
      final StickyOutlineSelection selection = selectStickyOutlineGroup(
        groups: <StickyOutlineGroup>[
          emptyGroup('root/provider_0', 0),
          emptyGroup('root/provider_1', 1),
        ],
      );
      expect(selection.symbols, isEmpty);
      expect(selection.providerId, isNull);
    });
  });

  // Upstream `OutlineModel.create` / `_compact`
  // (`contrib/documentSymbols/browser/outlineModel.ts:196-299`) as consumed by
  // `StickyModelFromCandidateOutlineProvider.createModelFromProvider`
  // (`stickyScrollModelProvider.ts:217-219`).
  group('outline provider groups', () {
    test(
      'priority decides the registry order and therefore the group ids',
      () async {
        final _MutableSymbolProvider high = _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('high', startLine: 1, endLine: 4)], // 3
        );
        final _MutableSymbolProvider low = _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('low', startLine: 1, endLine: 20)], // 19
        );
        final DocumentSymbolService service = DocumentSymbolService();
        // `high` is registered first but has the higher selector score, so
        // `LanguageFeatureRegistry.ordered` puts it first => provider_0.
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: high,
          priority: 1,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: low,
          priority: 0,
        );
        final MonacoEditorController controller = _controller();
        final StickyModelFromOutlineProvider provider = _outlineProvider(
          service,
          controller,
        );
        final List<StickyOutlineGroup> groups = await provider
            .computeOutlineGroups(_newToken());
        expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
          'root/provider_0',
          'root/provider_1',
        ]);
        expect(
          groups.map((StickyOutlineGroup g) => g.symbols.single.name),
          <String>['high', 'low'],
        );
        expect(groups.map((StickyOutlineGroup g) => g.order), <int>[0, 1]);
        expect(
          groups.map((StickyOutlineGroup g) => g.label),
          everyElement(unknownOutlineProviderLabel),
        );
        // Coverage selection is independent of registry priority: `low`
        // (provider_1) sums 19 > 3.
        final StickyModel? model = await provider.computeStickyModel(
          _newToken(),
        );
        expect(model, isNotNull);
        expect(model!.outlineProviderId, 'root/provider_1');
        expect(model.element!.children.single.range!.startLineNumber, 1);
        expect(model.element!.children.single.range!.endLineNumber, 20);
      },
    );

    test(
      'a production CSS provider feeds a sticky group with its label',
      () async {
        // The real `CssDocumentSymbolProvider` through the real
        // `DocumentSymbolService`, with the label a host would pass at
        // registration (`LanguageFeatureRegistry.register(label:)`); the group
        // gets it verbatim, like upstream's registered `displayName`.
        final DocumentSymbolService service = DocumentSymbolService();
        service.registerDocumentSymbolProvider(
          CssDocumentSymbolProvider(CssLanguageService(), displayName: 'CSS'),
          selector: const LanguageSelector.language('css'),
          label: 'CSS Language Features',
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: '@media screen {\n  .a { color: red; }\n}\n',
          languageId: 'css',
        );
        addTearDown(controller.dispose);
        final StickyModelFromOutlineProvider provider = _outlineProvider(
          service,
          controller,
        );
        final List<StickyOutlineGroup> groups = await provider
            .computeOutlineGroups(_newToken());
        expect(groups, hasLength(1));
        expect(groups.single.id, 'root/provider_0');
        expect(groups.single.displayName, 'CSS Language Features');
        expect(groups.single.symbols.single.name, '@media screen');
      },
    );

    test('registration labels reach the sticky groups like the extension-flow '
        'displayName', () async {
      // Upstream: the extension host registers
      // `(metadata.label) || _extLabel(extension)` as the provider's
      // `displayName` (`extHostLanguageFeatures.ts:2316`,
      // `mainThreadLanguageFeatures.ts:179-185`), and
      // `OutlineModel.create` labels each group with
      // `provider.displayName ?? 'Unknown Outline Provider'`
      // (`outlineModel.ts:204`). The port stores that label on the
      // registration (`DocumentSymbolService.registerDocumentSymbolProvider`)
      // and `computeOutlineGroups` must report it on the group.
      final DocumentSymbolService service = DocumentSymbolService();
      // Priority 2 is the TypeScript-style metadata label, priority 1 has
      // no label at all (fallback), priority 0 carries an own displayName.
      service.registerDocumentSymbolProvider(
        _MutableSymbolProvider(<DocumentSymbol>[
          _symbol('labelled', startLine: 1, endLine: 10),
        ]),
        selector: const LanguageSelector.language('dart'),
        priority: 2,
        label: 'TypeScript',
      );
      service.registerDocumentSymbolProvider(
        _MutableSymbolProvider(<DocumentSymbol>[
          _symbol('unlabelled', startLine: 1, endLine: 8),
        ]),
        selector: const LanguageSelector.language('dart'),
        priority: 1,
      );
      service.registerDocumentSymbolProvider(
        _MutableSymbolProvider(<DocumentSymbol>[
          _symbol('own', startLine: 1, endLine: 6),
        ], displayName: 'Own Display Name'),
        selector: const LanguageSelector.language('dart'),
        priority: 0,
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(),
      );
      final List<StickyOutlineGroup> groups = await provider
          .computeOutlineGroups(_newToken());
      expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
        'root/provider_0',
        'root/provider_1',
        'root/provider_2',
      ]);
      expect(groups.map((StickyOutlineGroup g) => g.displayName), <String>[
        'TypeScript',
        unknownOutlineProviderLabel,
        'Own Display Name',
      ]);
      expect(
        groups.map((StickyOutlineGroup g) => g.label),
        groups.map((StickyOutlineGroup g) => g.displayName),
      );
    });

    test(
      'equal-priority providers are grouped later-registration first',
      () async {
        final _MutableSymbolProvider first = _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('first', startLine: 1, endLine: 10)], // 9
        );
        final _MutableSymbolProvider second = _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('second', startLine: 1, endLine: 6)], // 5
        );
        final DocumentSymbolService service = DocumentSymbolService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: first,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: second,
        );
        final StickyModelFromOutlineProvider provider = _outlineProvider(
          service,
          _controller(),
        );
        final List<StickyOutlineGroup> groups = await provider
            .computeOutlineGroups(_newToken());
        expect(
          groups.map((StickyOutlineGroup g) => g.symbols.single.name),
          <String>['second', 'first'],
        );
        final StickyModel? model = await provider.computeStickyModel(
          _newToken(),
        );
        // `first` was registered earlier, so it is provider_1; it covers more
        // lines and wins the maximum-sum selection.
        expect(model!.outlineProviderId, 'root/provider_1');
        expect(model.element!.children.single.range!.endLineNumber, 10);
      },
    );

    test('only providers matching the editor language are grouped', () async {
      final _MutableSymbolProvider dartA = _MutableSymbolProvider(
        <DocumentSymbol>[_symbol('dartA', startLine: 1, endLine: 5)], // 4
      );
      final _MutableSymbolProvider dartB = _MutableSymbolProvider(
        <DocumentSymbol>[_symbol('dartB', startLine: 1, endLine: 9)], // 8
      );
      final _MutableSymbolProvider python = _MutableSymbolProvider(
        <DocumentSymbol>[_symbol('python', startLine: 1, endLine: 40)], // 39
      );
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: dartA,
      );
      service.registry.register(
        selector: const LanguageSelector.language('python'),
        provider: python,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: dartB,
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(languageId: 'dart'),
      );
      final List<StickyOutlineGroup> groups = await provider
          .computeOutlineGroups(_newToken());
      // Only the two dart providers form groups; the python provider's index
      // is not counted and it is never called.
      expect(
        groups.map((StickyOutlineGroup g) => g.symbols.single.name),
        <String>['dartB', 'dartA'],
      );
      expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
        'root/provider_0',
        'root/provider_1',
      ]);
      expect(python.calls, 0);
      final StickyModel? model = await provider.computeStickyModel(_newToken());
      expect(model!.outlineProviderId, 'root/provider_0');
      expect(model.element!.children.single.range!.endLineNumber, 9);
    });

    test('null, empty and throwing providers are dropped without failing the model', () async {
      final _ThrowingSymbolProvider throwing = _ThrowingSymbolProvider();
      final _NullableSymbolProvider empty = _NullableSymbolProvider(
        const <DocumentSymbol>[],
      );
      final _MutableSymbolProvider good = _MutableSymbolProvider(
        <DocumentSymbol>[_symbol('good', startLine: 1, endLine: 8)],
      );
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: throwing,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: empty,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: good,
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(),
      );
      // Registry order (equal priority, later first): good(0), empty(1),
      // throwing(2). `OutlineModel.create` catches provider failures and
      // removes empty groups.
      final List<StickyOutlineGroup> groups = await provider
          .computeOutlineGroups(_newToken());
      expect(groups, hasLength(1));
      expect(groups.single.id, 'root/provider_0');
      expect(groups.single.symbols.single.name, 'good');
      expect(good.calls, 1);
      final StickyModel? model = await provider.computeStickyModel(_newToken());
      expect(model, isNotNull);
      // One non-empty group is compacted => no provider id.
      expect(model!.outlineProviderId, isNull);
      expect(model.element!.children.single.range!.endLineNumber, 8);
    });

    test('an empty provider leaves its index gap in the group ids', () async {
      final _MutableSymbolProvider big = _MutableSymbolProvider(
        <DocumentSymbol>[_symbol('big', startLine: 1, endLine: 20)], // 19
      );
      final _NullableSymbolProvider empty = _NullableSymbolProvider(null);
      final _MutableSymbolProvider small = _MutableSymbolProvider(
        <DocumentSymbol>[_symbol('small', startLine: 1, endLine: 6)], // 5
      );
      final DocumentSymbolService service = DocumentSymbolService();
      // Registration order (equal priority, later first): small(0), empty(1),
      // big(2).
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: big,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: empty,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: small,
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(),
      );
      final List<StickyOutlineGroup> groups = await provider
          .computeOutlineGroups(_newToken());
      expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
        'root/provider_0',
        'root/provider_2',
      ]);
      expect(
        groups.map((StickyOutlineGroup g) => g.symbols.single.name),
        <String>['small', 'big'],
      );
      final StickyModel? model = await provider.computeStickyModel(_newToken());
      // big has the largest sum and its id keeps the gap (provider_2).
      expect(model!.outlineProviderId, 'root/provider_2');
      expect(model.element!.children.single.range!.endLineNumber, 20);
    });

    test(
      'a preferred provider is kept across updates while its group exists',
      () async {
        final _MutableSymbolProvider a = _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('A', startLine: 1, endLine: 13)], // 12
        );
        final _MutableSymbolProvider b = _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('B', startLine: 1, endLine: 6)], // 5
        );
        final DocumentSymbolService service = DocumentSymbolService();
        // Registration order: a then b => registry order [b(0), a(1)].
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: a,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: b,
        );
        final StickyModelFromOutlineProvider provider = _outlineProvider(
          service,
          _controller(),
        );
        final StickyModel? first = await provider.computeStickyModel(
          _newToken(),
        );
        // First run: a (provider_1) covers 12 lines vs b's 5.
        expect(first!.outlineProviderId, 'root/provider_1');
        expect(first.element!.children.single.range!.endLineNumber, 13);

        // a shrinks and b grows; the previous model's outlineProviderId still
        // points at a's group, so a stays selected despite the smaller sum.
        a.symbols = <DocumentSymbol>[
          _symbol('A2', startLine: 1, endLine: 3),
        ]; // 2
        b.symbols = <DocumentSymbol>[
          _symbol('B2', startLine: 1, endLine: 20),
        ]; // 19
        final StickyModel? second = await provider.computeStickyModel(
          _newToken(),
        );
        expect(second!.outlineProviderId, 'root/provider_1');
        expect(second.element!.children.single.range!.endLineNumber, 3);
        expect(identical(provider.stickyModel, second), isTrue);
      },
    );

    test(
      'the preferred provider is cleared when the outline model is invalid',
      () async {
        final _MutableSymbolProvider a = _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('A', startLine: 1, endLine: 13)],
        );
        final _MutableSymbolProvider b = _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('B', startLine: 1, endLine: 6)],
        );
        final DocumentSymbolService service = DocumentSymbolService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: a,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: b,
        );
        final StickyModelFromOutlineProvider provider = _outlineProvider(
          service,
          _controller(),
        );
        final StickyModel? first = await provider.computeStickyModel(
          _newToken(),
        );
        expect(first!.outlineProviderId, 'root/provider_1');

        // Every outline provider is empty => INVALID; `_invalid()` clears the
        // stored model, including its preferred provider id.
        a.symbols = const <DocumentSymbol>[];
        b.symbols = const <DocumentSymbol>[];
        expect(await provider.computeStickyModel(_newToken()), isNull);
        expect(provider.stickyModel, isNull);

        // With no preference left, the largest group wins again: b covers 19.
        a.symbols = <DocumentSymbol>[_symbol('A3', startLine: 1, endLine: 4)];
        b.symbols = <DocumentSymbol>[_symbol('B3', startLine: 1, endLine: 20)];
        final StickyModel? third = await provider.computeStickyModel(
          _newToken(),
        );
        expect(third!.outlineProviderId, 'root/provider_0');
        expect(third.element!.children.single.range!.endLineNumber, 20);
      },
    );

    test(
      'a compacted single group keeps the previous preferred provider id',
      () async {
        final _MutableSymbolProvider a = _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('A', startLine: 1, endLine: 13)],
        );
        final _MutableSymbolProvider b = _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('B', startLine: 1, endLine: 6)],
        );
        final DocumentSymbolService service = DocumentSymbolService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: a,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: b,
        );
        final StickyModelFromOutlineProvider provider = _outlineProvider(
          service,
          _controller(),
        );
        final StickyModel? first = await provider.computeStickyModel(
          _newToken(),
        );
        expect(first!.outlineProviderId, 'root/provider_1');

        // Only b remains: `OutlineModel._compact` adopts b's elements, but
        // upstream's else branch returns `preferredProvider` unchanged.
        a.symbols = const <DocumentSymbol>[];
        b.symbols = <DocumentSymbol>[_symbol('B2', startLine: 1, endLine: 8)];
        final StickyModel? second = await provider.computeStickyModel(
          _newToken(),
        );
        expect(second!.element!.children.single.range!.endLineNumber, 8);
        expect(second.outlineProviderId, 'root/provider_1');

        // a's group is back; the carried id still prefers it over the larger b.
        a.symbols = <DocumentSymbol>[_symbol('A2', startLine: 1, endLine: 5)];
        b.symbols = <DocumentSymbol>[_symbol('B3', startLine: 1, endLine: 20)];
        final StickyModel? third = await provider.computeStickyModel(
          _newToken(),
        );
        expect(third!.outlineProviderId, 'root/provider_1');
        expect(third.element!.children.single.range!.endLineNumber, 5);
      },
    );

    test('a language whose only symbol provider is legacy flat still builds an outline model', () async {
      final _LegacySymbolProvider legacy = _LegacySymbolProvider(
        <SymbolInformation>[
          SymbolInformation(name: 'Widget', range: Range(1, 1, 12, 1)),
          SymbolInformation(
            name: 'build',
            range: Range(2, 1, 11, 1),
            containerName: 'Widget',
          ),
        ],
      );
      final DocumentSymbolService service = DocumentSymbolService();
      service.symbolInformationRegistry.register(
        selector: const LanguageSelector.language('dart'),
        provider: legacy,
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(),
      );
      final List<StickyOutlineGroup> groups = await provider
          .computeOutlineGroups(_newToken());
      expect(groups, hasLength(1));
      expect(groups.single.id, 'root/provider_0');
      expect(groups.single.symbols.single.name, 'Widget');
      expect(groups.single.symbols.single.children.single.name, 'build');
      expect(legacy.calls, 1);

      final StickyModel? model = await provider.computeStickyModel(_newToken());
      expect(model, isNotNull);
      expect(model!.outlineProviderId, isNull);
      expect(model.element!.children.single.range!.startLineNumber, 1);
      expect(model.element!.children.single.range!.endLineNumber, 12);
      final StickyElement child =
          model.element!.children.single.children.single;
      expect(child.range!.startLineNumber, 2);
      expect(child.range!.endLineNumber, 11);
    });

    test(
      'legacy flat providers are grouped alongside hierarchical providers',
      () async {
        final _MutableSymbolProvider hierarchical = _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('small', startLine: 1, endLine: 5)], // 4
        );
        final _LegacySymbolProvider legacy = _LegacySymbolProvider(
          <SymbolInformation>[
            SymbolInformation(name: 'Widget', range: Range(1, 1, 12, 1)),
            SymbolInformation(
              name: 'build',
              range: Range(2, 1, 11, 1),
              containerName: 'Widget',
            ),
          ], // 11 + 9 = 20
        );
        final DocumentSymbolService service = DocumentSymbolService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: hierarchical,
        );
        service.symbolInformationRegistry.register(
          selector: const LanguageSelector.language('dart'),
          provider: legacy,
        );
        final StickyModelFromOutlineProvider provider = _outlineProvider(
          service,
          _controller(),
        );
        final List<StickyOutlineGroup> groups = await provider
            .computeOutlineGroups(_newToken());
        // Both registries feed one upstream-ordered list. Equal priorities are
        // ordered later-registration first (`_compareByScoreAndTime`), so the
        // later-registered legacy provider is provider_0 and the hierarchical
        // one is provider_1 — legacy providers are no longer concatenated
        // after all hierarchical providers.
        expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
          'root/provider_0',
          'root/provider_1',
        ]);
        expect(groups.map((StickyOutlineGroup g) => g.order), <int>[0, 1]);
        expect(
          groups.map((StickyOutlineGroup g) => g.symbols.single.name),
          <String>['Widget', 'small'],
        );
        expect(
          groups.map((StickyOutlineGroup g) => g.displayName),
          everyElement(unknownOutlineProviderLabel),
        );
        expect(legacy.calls, 1);
        final StickyModel? model = await provider.computeStickyModel(
          _newToken(),
        );
        // The legacy group sums 20 > 4 and keeps its merged-list index 0.
        expect(model!.outlineProviderId, 'root/provider_0');
        expect(model.element!.children.single.range!.endLineNumber, 12);
        expect(legacy.calls, 2);
      },
    );

    test('provider displayName labels the group; null or absent keeps the fallback', () async {
      final DocumentSymbolService service = DocumentSymbolService();
      // Registration order is named(0), emptyName(1), unnamed(2),
      // legacy(3) with priorities 3, 2, 1, 0.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        priority: 3,
        provider: _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('named', startLine: 1, endLine: 10)], // 9
          displayName: 'Dart Outline',
        ),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        priority: 2,
        provider: _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('emptyName', startLine: 1, endLine: 6)], // 5
          displayName: '',
        ),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        priority: 1,
        provider: _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('unnamed', startLine: 1, endLine: 20)], // 19
        ),
      );
      // A provider class that does not expose `displayName` at all.
      final _FixedSymbolProvider noGetter = _FixedSymbolProvider(
        <DocumentSymbol>[_symbol('noGetter', startLine: 1, endLine: 4)],
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        priority: 0,
        provider: noGetter,
      );
      service.symbolInformationRegistry.register(
        selector: const LanguageSelector.language('dart'),
        priority: 4,
        provider: _LegacySymbolProvider(<SymbolInformation>[
          SymbolInformation(name: 'legacy', range: Range(1, 1, 8, 1)), // 7
        ], displayName: 'Legacy Outline'),
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(),
      );
      final List<StickyOutlineGroup> groups = await provider
          .computeOutlineGroups(_newToken());
      // Order: legacy priority 4, named 3, emptyName 2, unnamed 1, noGetter 0.
      expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
        'root/provider_0',
        'root/provider_1',
        'root/provider_2',
        'root/provider_3',
        'root/provider_4',
      ]);
      expect(groups.map((StickyOutlineGroup g) => g.order), <int>[
        0,
        1,
        2,
        3,
        4,
      ]);
      // `provider.displayName ?? 'Unknown Outline Provider'`: an explicit
      // empty string is kept (upstream only coalesces null/undefined), a
      // null getter and a provider with no getter both use the fallback.
      expect(groups.map((StickyOutlineGroup g) => g.displayName), <String>[
        'Legacy Outline',
        'Dart Outline',
        '',
        unknownOutlineProviderLabel,
        unknownOutlineProviderLabel,
      ]);
      // Upstream `OutlineGroup.label` is the same value as `displayName`.
      expect(
        groups.map((StickyOutlineGroup g) => g.label),
        groups.map((StickyOutlineGroup g) => g.displayName),
      );
      // Labels never influence coverage selection: the unnamed provider's
      // group sums 19 and is selected by its merged-list id provider_3.
      final StickyModel? model = await provider.computeStickyModel(_newToken());
      expect(model!.outlineProviderId, 'root/provider_3');
      expect(model.element!.children.single.range!.endLineNumber, 20);
    });

    test('legacy and hierarchical providers interleave by priority and later registration', () async {
      final DocumentSymbolService service = DocumentSymbolService();
      // Upstream `_compareByScoreAndTime`: score (priority) descending, then
      // registration time descending. Registrations: hLow(p0, first),
      // lHigh(p5, second), hHigh(p5, third), lLow(p0, fourth).
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        priority: 0,
        provider: _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('hLow', startLine: 1, endLine: 9)], // 8
        ),
      );
      service.symbolInformationRegistry.register(
        selector: const LanguageSelector.language('dart'),
        priority: 5,
        provider: _LegacySymbolProvider(<SymbolInformation>[
          SymbolInformation(name: 'lHigh', range: Range(1, 1, 20, 1)), // 19
        ]),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        priority: 5,
        provider: _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('hHigh', startLine: 1, endLine: 4)], // 3
        ),
      );
      service.symbolInformationRegistry.register(
        selector: const LanguageSelector.language('dart'),
        priority: 0,
        provider: _LegacySymbolProvider(<SymbolInformation>[
          SymbolInformation(name: 'lLow', range: Range(1, 1, 6, 1)), // 5
        ]),
      );
      final List<OutlineProviderEntry> ordered = service
          .orderedOutlineProviders('dart');
      // Priority 5: hHigh (registered third) then lHigh (second).
      // Priority 0: lLow (fourth) then hLow (first).
      expect(ordered.map((OutlineProviderEntry e) => e.index), <int>[
        0,
        1,
        2,
        3,
      ]);
      expect(ordered.map((OutlineProviderEntry e) => e.isLegacy), <bool>[
        false,
        true,
        true,
        false,
      ]);
      expect(ordered.map((OutlineProviderEntry e) => e.priority), <int>[
        5,
        5,
        0,
        0,
      ]);
      expect(
        ordered[0].registrationOrder,
        greaterThan(ordered[1].registrationOrder),
      );
      expect(
        ordered[2].registrationOrder,
        greaterThan(ordered[3].registrationOrder),
      );

      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(),
      );
      final List<StickyOutlineGroup> groups = await provider
          .computeOutlineGroups(_newToken());
      expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
        'root/provider_0',
        'root/provider_1',
        'root/provider_2',
        'root/provider_3',
      ]);
      expect(groups.map((StickyOutlineGroup g) => g.order), <int>[0, 1, 2, 3]);
      expect(
        groups.map((StickyOutlineGroup g) => g.symbols.single.name),
        <String>['hHigh', 'lHigh', 'lLow', 'hLow'],
      );
      // The legacy provider at merged index 1 covers the most lines (19)
      // and wins; it is not pushed behind the hierarchical groups.
      final StickyModel? model = await provider.computeStickyModel(_newToken());
      expect(model!.outlineProviderId, 'root/provider_1');
      expect(model.element!.children.single.range!.endLineNumber, 20);
    });

    test(
      'an equal-sum tie favours the first group in the merged provider order',
      () async {
        final DocumentSymbolService service = DocumentSymbolService();
        // `hier` is registered first, `legacy` second; both priority 0. The
        // shared registration clock orders the later legacy provider first,
        // so it is provider_0 and wins the coverage tie (`totalSumRanges >
        // maxTotalSumOfRanges`, first wins).
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _MutableSymbolProvider(
            <DocumentSymbol>[_symbol('hier', startLine: 1, endLine: 7)], // 6
          ),
        );
        service.symbolInformationRegistry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _LegacySymbolProvider(<SymbolInformation>[
            SymbolInformation(name: 'legacy', range: Range(1, 1, 7, 1)), // 6
          ]),
        );
        final StickyModelFromOutlineProvider provider = _outlineProvider(
          service,
          _controller(),
        );
        final List<StickyOutlineGroup> groups = await provider
            .computeOutlineGroups(_newToken());
        expect(
          groups.map((StickyOutlineGroup g) => g.symbols.single.name),
          <String>['legacy', 'hier'],
        );
        final StickyModel? model = await provider.computeStickyModel(
          _newToken(),
        );
        expect(model!.outlineProviderId, 'root/provider_0');
        expect(model.element!.children.single.range!.endLineNumber, 7);
      },
    );

    test('an empty legacy provider keeps its merged-list index gap', () async {
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        priority: 10,
        provider: _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('first', startLine: 1, endLine: 5)], // 4
        ),
      );
      service.symbolInformationRegistry.register(
        selector: const LanguageSelector.language('dart'),
        priority: 5,
        provider: _LegacySymbolProvider(const <SymbolInformation>[]),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        priority: 0,
        provider: _MutableSymbolProvider(
          <DocumentSymbol>[_symbol('second', startLine: 1, endLine: 20)], // 19
        ),
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(),
      );
      final List<StickyOutlineGroup> groups = await provider
          .computeOutlineGroups(_newToken());
      // The empty legacy group was index 1 of the merged list (first priority
      // 10, legacy priority 5, second priority 0); after it is dropped the
      // surviving groups keep ids provider_0 and provider_2.
      expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
        'root/provider_0',
        'root/provider_2',
      ]);
      expect(groups.map((StickyOutlineGroup g) => g.order), <int>[0, 2]);
      final StickyModel? model = await provider.computeStickyModel(_newToken());
      expect(model!.outlineProviderId, 'root/provider_2');
      expect(model.element!.children.single.range!.endLineNumber, 20);
    });

    test('a higher-priority legacy provider registered mid-flight retries with '
        'the merged list and takes index 0', () async {
      final _ControlledSymbolProvider controlled = _ControlledSymbolProvider();
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: controlled,
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(),
      );
      final Future<List<StickyOutlineGroup>> pending = provider
          .computeOutlineGroups(_newToken());
      await Future<void>.delayed(Duration.zero);
      expect(controlled.pending, hasLength(1));

      // The legacy provider has a higher priority (index 0 in the merged
      // list) and a displayName, so the ordered list changes mid-flight and
      // `OutlineModel.create`'s retry rule applies to the merged list too.
      final _LegacySymbolProvider legacy = _LegacySymbolProvider(
        <SymbolInformation>[
          SymbolInformation(name: 'lateLegacy', range: Range(1, 1, 12, 1)),
        ],
        displayName: 'Late Legacy',
      );
      service.symbolInformationRegistry.register(
        selector: const LanguageSelector.language('dart'),
        priority: 10,
        provider: legacy,
      );
      await Future<void>.delayed(Duration.zero);
      expect(legacy.calls, 0);
      expect(controlled.pending, hasLength(1));

      // The stale batch settles; its answer is discarded and the new list
      // runs with legacy first.
      controlled.pending[0].complete(<DocumentSymbol>[
        _symbol('stale', startLine: 1, endLine: 20),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(legacy.calls, 1);
      expect(controlled.pending, hasLength(2));
      controlled.pending[1].complete(<DocumentSymbol>[
        _symbol('controlled', startLine: 1, endLine: 5),
      ]);

      final List<StickyOutlineGroup> groups = await pending;
      expect(groups.map((StickyOutlineGroup g) => g.id), <String>[
        'root/provider_0',
        'root/provider_1',
      ]);
      expect(
        groups.map((StickyOutlineGroup g) => g.symbols.single.name),
        <String>['lateLegacy', 'controlled'],
      );
      expect(groups.map((StickyOutlineGroup g) => g.displayName), <String>[
        'Late Legacy',
        unknownOutlineProviderLabel,
      ]);
    });

    test('the selected group resolves the upstream stickyScroll.test.ts candidates', () async {
      // `documentSymbolProviderForTestModel` from
      // `contrib/stickyScroll/test/browser/stickyScroll.test.ts:69-130`.
      List<DocumentSymbol> upstreamFixture() => <DocumentSymbol>[
        _symbol('foo', startLine: 1, endLine: 3),
        _symbol(
          'TestClass',
          startLine: 4,
          endLine: 12,
          selectionLine: 7,
          children: <DocumentSymbol>[
            _symbol(
              'functionOfClass',
              startLine: 8,
              endLine: 12,
              selectionLine: 9,
              children: <DocumentSymbol>[
                _symbol('function1', startLine: 10, endLine: 11),
              ],
            ),
          ],
        ),
        _symbol(
          'bar',
          startLine: 13,
          endLine: 14,
          children: <DocumentSymbol>[
            _symbol('insideBar', startLine: 13, endLine: 13),
          ],
        ),
      ];
      expect(
        stickyOutlineGroupRangeSum(upstreamFixture()),
        12,
        reason: 'foo 2 + TestClass 5 + functionOfClass 3 + function1 1 + bar 1',
      );

      final _MutableSymbolProvider other = _MutableSymbolProvider(
        <DocumentSymbol>[_symbol('other', startLine: 1, endLine: 10)], // 9
      );
      final _MutableSymbolProvider fixture = _MutableSymbolProvider(
        upstreamFixture(),
      );
      final DocumentSymbolService service = DocumentSymbolService();
      // Registration order (equal priority, later first): fixture(provider_0),
      // other(provider_1); fixture sums 12 > 9 and is selected.
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: other,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: fixture,
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(lines: 13),
      );
      final StickyModel? model = await provider.computeStickyModel(_newToken());
      expect(model!.outlineProviderId, 'root/provider_0');
      expect(model.element!.children, hasLength(3));

      final StickyLineCandidateProvider candidateProvider =
          StickyLineCandidateProvider(
            model: model,
            lineCount: 14,
            lineHeight: 19,
          );
      expect(
        _candidateTuples(
          candidateProvider.getCandidateStickyLinesIntersecting(
            const StickyRange(1, 4),
          ),
        ),
        <(int, int, double, double)>[(1, 2, 0, 19)],
      );
      expect(
        _candidateTuples(
          candidateProvider.getCandidateStickyLinesIntersecting(
            const StickyRange(8, 10),
          ),
        ),
        <(int, int, double, double)>[(7, 11, 0, 19), (9, 11, 19, 19)],
      );
      expect(
        _candidateTuples(
          candidateProvider.getCandidateStickyLinesIntersecting(
            const StickyRange(10, 13),
          ),
        ),
        <(int, int, double, double)>[(7, 11, 0, 19), (9, 11, 19, 19)],
      );
    });

    test('cancelling pending outline providers drops the result', () async {
      final _ControlledSymbolProvider slow = _ControlledSymbolProvider();
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: slow,
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(),
      );
      final CancellationTokenSource source = CancellationTokenSource();
      final Future<StickyModel?> pending = provider.computeStickyModel(
        source.token,
      );
      await Future<void>.delayed(Duration.zero);
      expect(slow.pending, hasLength(1));

      source.cancel();
      // The request resolves without waiting for the provider.
      expect(await pending, isNull);
      expect(provider.stickyModel, isNull);

      // A late provider answer is ignored and does not become the model.
      slow.pending.single.complete(<DocumentSymbol>[
        _symbol('late', startLine: 1, endLine: 10),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(provider.stickyModel, isNull);
    });

    test('a cancelled outline request aborts the chain instead of falling through to folding', () async {
      final _ControlledSymbolProvider slow = _ControlledSymbolProvider();
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: slow,
      );
      final StickyModelProvider chain = StickyModelProvider(
        defaultModel: 'outlineModel',
        outline: _outlineProvider(service, _controller()),
        folding: StickyModelFromFoldingProvider(
          regions: () => <FoldingRegion>[
            const FoldingRegion(startLine: 1, endLine: 11),
          ],
          versionId: () => 1,
          languageId: () => 'dart',
        ),
      );
      final CancellationTokenSource source = CancellationTokenSource();
      final Future<StickyModel?> pending = chain.update(source.token);
      await Future<void>.delayed(Duration.zero);
      expect(slow.pending, hasLength(1));

      source.cancel();
      // Upstream `Status.CANCELED` returns null; it must not try folding.
      expect(await pending, isNull);
      expect(chain.model, isNull);

      slow.pending.single.complete(<DocumentSymbol>[
        _symbol('late', startLine: 1, endLine: 10),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(chain.model, isNull);
    });

    test('cancellation during compute keeps the previous model, pre-cancellation clears it', () async {
      final _ControlledSymbolProvider controlled = _ControlledSymbolProvider();
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: controlled,
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(),
      );

      final Future<StickyModel?> firstPending = provider.computeStickyModel(
        _newToken(),
      );
      await Future<void>.delayed(Duration.zero);
      controlled.pending[0].complete(<DocumentSymbol>[
        _symbol('first', startLine: 1, endLine: 13),
      ]);
      final StickyModel? first = await firstPending;
      expect(first, isNotNull);
      expect(provider.stickyModel, same(first));

      // Cancellation while the provider is running: upstream reports CANCELED
      // without assigning or clearing `_stickyModel`.
      final CancellationTokenSource source = CancellationTokenSource();
      final Future<StickyModel?> inFlight = provider.computeStickyModel(
        source.token,
      );
      await Future<void>.delayed(Duration.zero);
      expect(controlled.pending, hasLength(2));
      source.cancel();
      expect(await inFlight, isNull);
      expect(provider.stickyModel, same(first));
      controlled.pending[1].complete(<DocumentSymbol>[
        _symbol('late', startLine: 1, endLine: 20),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(provider.stickyModel, same(first));

      // Cancellation before the provider runs is `_invalid()` upstream,
      // which clears the stored model.
      final CancellationTokenSource preCancelled = CancellationTokenSource();
      preCancelled.cancel();
      expect(await provider.computeStickyModel(preCancelled.token), isNull);
      expect(provider.stickyModel, isNull);
    });
  });

  // Wave141 edges. Upstream `StickyModelCandidateProvider.computeStickyModel`
  // applies `isModelValid` to the *provider model*: the outline provider's
  // model is valid only with children, while the folding and indentation
  // providers only reject `null` (`StickyModelFromCandidateFoldingProvider
  // .isModelValid` is `model !== null`). A valid source that yields zero
  // ranges therefore produces a valid empty sticky model and stops the chain.
  group('empty folding and indentation models', () {
    test('a valid folding source with zero ranges returns a valid empty model '
        'and stops the chain', () async {
      bool indentationCalled = false;
      final StickyModelProvider chain = StickyModelProvider(
        defaultModel: 'outlineModel',
        folding: StickyModelFromFoldingProvider(
          regions: () => const <FoldingRegion>[],
          versionId: () => 9,
          languageId: () => 'dart',
          isProviderValid: () => true,
        ),
        indentation: StickyModelFromIndentationProvider(
          scopes: () {
            indentationCalled = true;
            return const <StickyRange>[StickyRange(1, 10)];
          },
          versionId: () => 9,
          languageId: () => 'dart',
        ),
      );
      final StickyModel? model = await chain.update(_newToken());
      expect(model, isNotNull);
      expect(model!.versionId, 9);
      expect(model.element, isNotNull);
      expect(model.element!.children, isEmpty);
      expect(chain.model, same(model));
      expect(
        indentationCalled,
        isFalse,
        reason:
            'an empty folding model is VALID upstream, so the chain '
            'stops before the indentation provider',
      );
    });

    test('an invalid folding source (no folding source) falls through to '
        'indentation', () async {
      final StickyModelProvider chain = StickyModelProvider(
        defaultModel: 'outlineModel',
        folding: StickyModelFromFoldingProvider(
          regions: () => const <FoldingRegion>[],
          versionId: () => 1,
          languageId: () => 'dart',
          isProviderValid: () => false,
        ),
        indentation: StickyModelFromIndentationProvider(
          scopes: () => const <StickyRange>[StickyRange(1, 10)],
          versionId: () => 4,
          languageId: () => 'dart',
        ),
      );
      final StickyModel? model = await chain.update(_newToken());
      expect(model, isNotNull);
      expect(model!.versionId, 4);
      expect(model.element!.children.single.range!.endLineNumber, 11);
    });

    test(
      'a valid folding provider with zero ranges builds an empty model',
      () async {
        final StickyModelFromFoldingProvider provider =
            StickyModelFromFoldingProvider(
              regions: () => const <FoldingRegion>[],
              versionId: () => 5,
              languageId: () => 'dart',
              isProviderValid: () => true,
            );
        final StickyModel? model = await provider.computeStickyModel(
          _newToken(),
        );
        expect(model, isNotNull);
        expect(model!.element, isNotNull);
        expect(model.element!.children, isEmpty);
        expect(model.versionId, 5);
        expect(provider.stickyModel, same(model));
      },
    );

    test(
      'the indentation provider yields a valid empty model for zero scopes',
      () async {
        final StickyModelFromIndentationProvider provider =
            StickyModelFromIndentationProvider(
              scopes: () => const <StickyRange>[],
              versionId: () => 2,
              languageId: () => 'dart',
            );
        final StickyModel? model = await provider.computeStickyModel(
          _newToken(),
        );
        expect(model, isNotNull);
        expect(model!.element, isNotNull);
        expect(model.element!.children, isEmpty);
        expect(model.versionId, 2);
        expect(provider.stickyModel, same(model));
      },
    );
  });

  // Upstream `OutlineModel.create` cancels an internal token linked to the
  // caller's when the ordered provider list changes while providers are still
  // running, then retries with the new list once the running batch settles.
  group('outline provider list change retry', () {
    test('a provider list change while a request is pending retries with the '
        'new list', () async {
      final _ControlledSymbolProvider controlled = _ControlledSymbolProvider();
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: controlled,
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(),
      );
      final Future<StickyModel?> pending = provider.computeStickyModel(
        _newToken(),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controlled.pending, hasLength(1));

      // The ordered provider list changes while the first provider is still
      // running: the internal token is cancelled, but the running batch is
      // awaited first (upstream `Promise.all(promises).then(...)`).
      final _MutableSymbolProvider added = _MutableSymbolProvider(
        <DocumentSymbol>[_symbol('added', startLine: 1, endLine: 10)],
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: added,
      );
      await Future<void>.delayed(Duration.zero);
      expect(added.calls, 0);
      expect(controlled.pending, hasLength(1));

      // The stale batch settles; its answer must not become the model.
      controlled.pending[0].complete(<DocumentSymbol>[
        _symbol('stale', startLine: 1, endLine: 20),
      ]);
      await Future<void>.delayed(Duration.zero);
      // The retry captures the new ordered list: `added` (later registration
      // first, equal priority) then the controlled provider.
      expect(added.calls, 1);
      expect(controlled.pending, hasLength(2));

      controlled.pending[1].complete(const <DocumentSymbol>[]);
      final StickyModel? model = await pending;
      expect(model, isNotNull);
      // One non-empty group compacts into the root: no provider id is stamped,
      // and the stale `stale` symbol (1..20) is not part of the model.
      expect(model!.outlineProviderId, isNull);
      expect(model.element!.children, hasLength(1));
      expect(model.element!.children.single.range!.startLineNumber, 1);
      expect(model.element!.children.single.range!.endLineNumber, 10);
      expect(provider.stickyModel, same(model));
    });

    test('a registry change that leaves the ordered provider list unchanged '
        'does not retry', () async {
      final _ControlledSymbolProvider controlled = _ControlledSymbolProvider();
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: controlled,
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(),
      );
      final Future<StickyModel?> pending = provider.computeStickyModel(
        _newToken(),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controlled.pending, hasLength(1));

      // A provider for another language fires the registry event, but
      // `providersFor('dart')` is unchanged; upstream's `equals(newProvider,
      // provider)` keeps the batch alive (no cancel, no retry).
      service.registry.register(
        selector: const LanguageSelector.language('javascript'),
        provider: _MutableSymbolProvider(const <DocumentSymbol>[]),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controlled.pending, hasLength(1));

      controlled.pending.single.complete(<DocumentSymbol>[
        _symbol('only', startLine: 2, endLine: 12),
      ]);
      final StickyModel? model = await pending;
      expect(model, isNotNull);
      expect(model!.element!.children.single.range!.startLineNumber, 2);
      expect(model.element!.children.single.range!.endLineNumber, 12);
    });

    test('a legacy provider registration also triggers the retry', () async {
      final _ControlledSymbolProvider controlled = _ControlledSymbolProvider();
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: controlled,
      );
      final StickyModelFromOutlineProvider provider = _outlineProvider(
        service,
        _controller(),
      );
      final Future<StickyModel?> pending = provider.computeStickyModel(
        _newToken(),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controlled.pending, hasLength(1));

      // The port merges the hierarchical and legacy registries into one
      // upstream-ordered provider list; a legacy registration changes that
      // list too.
      final _LegacySymbolProvider legacy = _LegacySymbolProvider(
        <SymbolInformation>[
          SymbolInformation(name: 'legacy', range: Range(1, 1, 8, 1)),
        ],
      );
      service.symbolInformationRegistry.register(
        selector: const LanguageSelector.language('dart'),
        provider: legacy,
      );
      await Future<void>.delayed(Duration.zero);
      expect(legacy.calls, 0);
      expect(controlled.pending, hasLength(1));

      controlled.pending[0].complete(const <DocumentSymbol>[]);
      await Future<void>.delayed(Duration.zero);
      expect(legacy.calls, 1);
      expect(controlled.pending, hasLength(2));
      controlled.pending[1].complete(const <DocumentSymbol>[]);

      final StickyModel? model = await pending;
      expect(model, isNotNull);
      expect(model!.element!.children, hasLength(1));
      expect(model.element!.children.single.range!.startLineNumber, 1);
      expect(model.element!.children.single.range!.endLineNumber, 8);
    });
  });

  // Upstream `StickyLineCandidateProvider.getCandidateStickyLinesIntersecting`
  // ends with `filterHiddenRanges`, using the hidden areas of the editor's
  // view model; the caller supplies those hidden ranges.
  group('candidate hidden-range filtering', () {
    /// root -> outer (1..20) -> [inside (3..9), after (10..15)].
    StickyElement tree() {
      final StickyElement inside = StickyElement(
        range: const StickyRange(3, 9),
      );
      final StickyElement after = StickyElement(
        range: const StickyRange(10, 15),
      );
      final StickyElement outer = StickyElement(
        range: const StickyRange(1, 20),
        children: <StickyElement>[inside, after],
      );
      return StickyElement(children: <StickyElement>[outer]);
    }

    StickyLineCandidateProvider providerFor(List<StickyRange> hiddenRanges) =>
        StickyLineCandidateProvider(
          model: _modelWith(tree()),
          lineCount: 20,
          lineHeight: 19,
          hiddenRanges: hiddenRanges,
        );

    test(
      'drops a candidate fully inside a hidden range and keeps the others',
      () {
        final List<StickyLineCandidate> candidates = providerFor(
          const <StickyRange>[StickyRange(2, 8)],
        ).getCandidateStickyLinesIntersecting(const StickyRange(1, 20));
        // `inside` (3, 8) is hidden; outer (1, 19) starts before the hidden
        // area and `after` (10, 14) spills past it.
        expect(_candidateTuples(candidates), <(int, int, double, double)>[
          (1, 19, 0, 19),
          (10, 14, 19, 19),
        ]);
      },
    );

    test('the hidden range end + 1 allowance decides boundary candidates', () {
      // `inside` candidate (3, 8) is hidden when `8 <= hiddenEnd + 1`.
      final List<int> kept = <int>[
        for (final StickyLineCandidate candidate in providerFor(
          const <StickyRange>[StickyRange(2, 6)],
        ).getCandidateStickyLinesIntersecting(const StickyRange(1, 20)))
          candidate.startLineNumber,
      ];
      expect(kept, <int>[1, 3, 10]);
      final List<int> dropped = <int>[
        for (final StickyLineCandidate candidate in providerFor(
          const <StickyRange>[StickyRange(2, 7)],
        ).getCandidateStickyLinesIntersecting(const StickyRange(1, 20)))
          candidate.startLineNumber,
      ];
      expect(dropped, <int>[1, 10]);
    });
  });

  // Upstream recomputes the indentation provider from the current text model
  // whenever the chain runs after a content change (`IndentRangeProvider
  // .compute` -> `computeRanges(model, ...)`), so the port's provider must
  // read the latest scope tree on every run rather than reuse a stale model.
  group('indentation model refresh', () {
    test('recomputes from the latest scope list on every chain run', () async {
      List<StickyRange> scopes = const <StickyRange>[
        StickyRange(1, 10),
        StickyRange(2, 9),
      ];
      int version = 3;
      final StickyModelProvider chain = StickyModelProvider(
        defaultModel: 'indentationModel',
        indentation: StickyModelFromIndentationProvider(
          scopes: () => scopes,
          versionId: () => version,
          languageId: () => 'dart',
        ),
      );
      final StickyModel? first = await chain.update(_newToken());
      expect(first, isNotNull);
      expect(first!.versionId, 3);
      expect(first.element!.children.single.range!.endLineNumber, 11);
      expect(
        first.element!.children.single.children.single.range!.endLineNumber,
        10,
      );

      // An edit replaces the scope tree and bumps the document version: the
      // next update must read the new list, not the previous model.
      scopes = const <StickyRange>[StickyRange(1, 14), StickyRange(3, 13)];
      version = 4;
      final StickyModel? second = await chain.update(_newToken());
      expect(second, isNotNull);
      expect(second, isNot(same(first)));
      expect(second!.versionId, 4);
      expect(second.element!.children.single.range!.endLineNumber, 15);
      expect(
        second.element!.children.single.children.single.range!.startLineNumber,
        3,
      );
      expect(
        second.element!.children.single.children.single.range!.endLineNumber,
        14,
      );
      expect(chain.model, same(second));
      expect(chain.providers.single.stickyModel, same(second));
    });
  });
}
