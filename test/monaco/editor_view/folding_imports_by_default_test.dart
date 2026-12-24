// `editor.foldingImportsByDefault`, derived from upstream
// `src/vs/editor/contrib/folding/browser/folding.ts`.
//
// Upstream does not forward this option to providers (`syntaxRangeProvider.ts`
// passes the empty `foldingContext`): it is a post-processing step run once per
// folding model inside `triggerFoldingModelChanged`:
//
//   if (this._foldingImportsByDefault && !this._currentModelHasFoldedImports) {
//     const hasChanges =
//       foldingRanges.setCollapsedAllOfType(FoldingRangeKind.Imports.value, true);
//     if (hasChanges) this._currentModelHasFoldedImports = hasChanges;
//   }
//
// `setCollapsedAllOfType` (contrib/folding/browser/foldingRanges.ts) collapses
// every range whose type is `imports`, so the option folds a file's import
// block by default and leaves untyped ranges alone. The guard makes it a
// once-per-model default: a user who expands the imports keeps them open until
// the folding model is rebuilt (`onModelChanged`: model switch, `editor.folding`
// or `editor.foldingMaximumRegions` changes).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

int _rowCount(WidgetTester tester) =>
    tester.widgetList(find.byType(EditorLineWidget)).length;

Finder _foldToggle(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine'));

/// A provider with a mutable range list, so a test can answer the refresh a
/// content or model change triggers.
class _MutableFoldingProvider implements FoldingRangeProvider {
  _MutableFoldingProvider(this.ranges);

  List<MonacoFoldingRange> ranges;
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    if (token.isCancelled) return null;
    return ranges;
  }
}

class _Harness {
  _Harness(
    this.tester, {
    String text = 'a\nb\nc\nd\ne\nf\ng\nh',
    MonacoEditorOptions? options,
  }) : controller = MonacoEditorController(
         text: text,
         languageId: 'plaintext',
         options: options,
       ),
       service = FoldingRangeService();

  final WidgetTester tester;
  final MonacoEditorController controller;
  final FoldingRangeService service;

  Future<void> pump() async {
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRangeService: service,
        ),
      ),
    );
    await _settle(tester);
  }
}

/// Runs the port's zero-delay folding refresh plus the provider's async
/// completion (the upstream delayer would fire on this same turn).
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

void main() {
  testWidgets(
    'imports-typed provider ranges start collapsed; untyped ones do not',
    (WidgetTester tester) async {
      final _Harness harness = _Harness(
        tester,
        text: 'import a\nimport b\nimport c\n\nx\ny\nz',
        options: MonacoEditorOptions(foldingImportsByDefault: true),
      );
      harness.service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _MutableFoldingProvider(<MonacoFoldingRange>[
          // Upstream `FoldingRangeKind.Imports` range: the import block.
          const MonacoFoldingRange(
            startLine: 1,
            endLine: 3,
            kind: FoldingRangeKind.imports,
          ),
          // Provider range without a kind: not an import range, never folded
          // by `editor.foldingImportsByDefault`.
          const MonacoFoldingRange(startLine: 5, endLine: 7),
        ]),
      );
      await harness.pump();

      // Lines 2-3 are hidden by the collapsed import range; the untyped 5..7
      // range stays expanded.
      expect(_rowCount(tester), 5);
      expect(_foldToggle(1), findsOneWidget);
      expect(_foldToggle(5), findsOneWidget);
    },
  );

  testWidgets('the default keeps imports expanded', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    final _MutableFoldingProvider provider = _MutableFoldingProvider(
      <MonacoFoldingRange>[
        const MonacoFoldingRange(
          startLine: 1,
          endLine: 4,
          kind: FoldingRangeKind.imports,
        ),
      ],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump();

    expect(
      MonacoEditorOptions.defaults.foldingImportsByDefault,
      isFalse,
      reason: 'upstream `editorOptions.ts` default is false',
    );
    expect(_rowCount(tester), 8, reason: 'the import range is expanded');
  });

  testWidgets('imports are folded once per folding model', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      tester,
      options: MonacoEditorOptions(foldingImportsByDefault: true),
    );
    final _MutableFoldingProvider provider = _MutableFoldingProvider(
      <MonacoFoldingRange>[
        const MonacoFoldingRange(
          startLine: 1,
          endLine: 4,
          kind: FoldingRangeKind.imports,
        ),
      ],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump();
    expect(_rowCount(tester), 5);

    // The user expands the imports; upstream keeps
    // `_currentModelHasFoldedImports` true, so a later provider refresh does
    // not fold them again.
    expect(harness.controller.executeCommand('editor.unfoldAll'), isTrue);
    await tester.pump();
    expect(_rowCount(tester), 8);

    harness.controller.value = 'a\nb\nc\nd\ne\nf\ng\nh\n';
    await _settle(tester);
    expect(provider.calls, 2, reason: 'the content change refreshed the ranges');
    expect(
      _rowCount(tester),
      9,
      reason: 'the user-expanded import range survives the provider refresh',
    );
  });

  testWidgets('a new model folds its imports again', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      tester,
      options: MonacoEditorOptions(foldingImportsByDefault: true),
    );
    final _MutableFoldingProvider provider = _MutableFoldingProvider(
      <MonacoFoldingRange>[
        const MonacoFoldingRange(
          startLine: 1,
          endLine: 4,
          kind: FoldingRangeKind.imports,
        ),
      ],
    );
    harness.service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await harness.pump();
    expect(_rowCount(tester), 5);

    // `onModelChanged` builds a fresh folding model, which resets
    // `_currentModelHasFoldedImports` upstream.
    provider.ranges = <MonacoFoldingRange>[
      const MonacoFoldingRange(
        startLine: 1,
        endLine: 3,
        kind: FoldingRangeKind.imports,
      ),
    ];
    final Document next = Document.create('1\n2\n3\n4\n5\n6\n7\n8\n9\n10');
    addTearDown(next.dispose);
    harness.controller.setModel(next);
    await _settle(tester);

    expect(provider.calls, 2);
    expect(
      _rowCount(tester),
      8,
      reason: 'the new model hides lines 2-3 behind its collapsed imports',
    );
  });

  testWidgets(
    'changing foldingMaximumRegions resets the once-per-model guard',
    (WidgetTester tester) async {
      final _Harness harness = _Harness(
        tester,
        options: MonacoEditorOptions(
          foldingImportsByDefault: true,
          foldingMaximumRegions: 1,
        ),
      );
      final _MutableFoldingProvider provider = _MutableFoldingProvider(
        <MonacoFoldingRange>[
          const MonacoFoldingRange(
            startLine: 1,
            endLine: 4,
            kind: FoldingRangeKind.imports,
          ),
          const MonacoFoldingRange(startLine: 5, endLine: 8),
        ],
      );
      harness.service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await harness.pump();
      expect(_rowCount(tester), 5);

      expect(harness.controller.executeCommand('editor.unfoldAll'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 8);

      // Upstream `editor.foldingMaximumRegions` changes re-run
      // `onModelChanged`, which resets the guard and re-applies the default.
      harness.controller.options = harness.controller.options.copyWith(
        foldingMaximumRegions: 2,
      );
      await _settle(tester);

      expect(
        provider.calls,
        2,
        reason:
            'the option change re-runs `onModelChanged`, which re-queries the '
            'provider with the new collector limit',
      );
      expect(
        _rowCount(tester),
        5,
        reason:
            'the reset guard folds the import range again (and the limit-2 '
            'recompute keeps the 5..8 untyped range as a second top-level fold)',
      );
    },
  );
}
