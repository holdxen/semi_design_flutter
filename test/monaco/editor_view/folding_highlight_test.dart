// `editor.foldingHighlight`, from the upstream decoration provider to a
// painted `folded-background` strip.
//
// Upstream `src/vs/editor/contrib/folding/browser/foldingDecorations.ts`
//
//  * `FoldingDecorationProvider.showFoldingHighlights` is bound to
//    `EditorOption.foldingHighlight` (default true, `editorOptions.ts`);
//  * `getDecorationOption(isCollapsed, isHidden, isManual)` returns the
//    `..._HIGHLIGHTED_*` variants — `className: 'folded-background'`,
//    `minimap: foldedBackgroundMinimap`, `isWholeLine: true` — **only** for a
//    collapsed range. The plain variants have no `className` and expanded
//    ranges never carry `folded-background`;
//  * `folding.css` paints `.folded-background { background-color:
//    var(--vscode-editor-foldBackground); }`, and `foldBackground` is registered
//    as `transparent(editorSelectionBackground, 0.3)` for light/dark while the
//    high-contrast themes register `null`.
//  * The decoration range spans the whole fold (`startLineNumber` ..
//    `endLineNumber`), but a collapsed range hides every row after its head, so
//    the visible strip is the head line's.
//
// These tests pin that decision (on by default, off when the option is off, only
// for the collapsed state, and nothing in a high-contrast theme).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, height: 300, child: child),
    ),
  ),
);

int _rowCount(WidgetTester tester) =>
    tester.widgetList(find.byType(EditorLineWidget)).length;

/// The whole-line decorations the editor hands to its content-decoration
/// layer. `_decorations()` also carries inline/underline entries; folding
/// highlight is the only whole-line one in these scenarios.
List<EditorDecoration> _lineDecorations(WidgetTester tester) {
  final MonacoEditorView view = tester.widget<MonacoEditorView>(
    find.byType(MonacoEditorView),
  );
  return view.decorations
      .where((EditorDecoration d) => d.kind == EditorDecorationKind.line)
      .toList();
}

/// A single fold over lines 1..4 of a 5-line document. Line 1 is the head, so a
/// collapsed range leaves exactly two rows (head + `tail`).
const List<FoldingRegion> _collapsedHead = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 4, isCollapsed: true),
];

const List<FoldingRegion> _expandedFold = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 4),
];

class _Harness {
  _Harness(this.tester, {this.theme, MonacoEditorOptions? options})
    : controller = MonacoEditorController(
        text: 'head\na\nb\nc\ntail',
        options: options,
      ) {
    addTearDown(controller.dispose);
  }

  final WidgetTester tester;
  final MonacoEditorController controller;
  final SemiCodeTheme? theme;

  Future<void> pump(List<FoldingRegion> regions) async {
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          theme: theme,
          foldingRegions: regions,
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> tapFoldIcon(int startLine) async {
    await tester.tap(
      find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine')),
    );
    await tester.pump();
  }
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('a collapsed range is highlighted with editor.foldBackground', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    await harness.pump(_collapsedHead);

    expect(
      _rowCount(tester),
      2,
      reason:
          'the region stays collapsed: highlight is a background, not a fold',
    );
    final List<EditorDecoration> lines = _lineDecorations(tester);
    expect(
      lines,
      hasLength(1),
      reason: 'only the collapsed range carries a whole-line highlight',
    );
    final EditorDecoration fold = lines.single;
    expect(fold.range.startLineNumber, 1, reason: 'the fold head line');
    expect(
      fold.range.endLineNumber,
      4,
      reason: 'upstream decoration spans the whole folding region',
    );
    expect(
      fold.color,
      MonacoThemes.vs.semiTheme.colorOrNull('editor.foldBackground'),
      reason:
          'editor.foldBackground = transparent(editorSelectionBackground, 0.3)',
    );
  });

  testWidgets('foldingHighlight false paints no folded-background', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(
      tester,
      options: MonacoEditorOptions(foldingHighlight: false),
    );
    await harness.pump(_collapsedHead);

    expect(
      _rowCount(tester),
      2,
      reason: 'the range is still collapsed; only the highlight is off',
    );
    expect(_lineDecorations(tester), isEmpty);
  });

  testWidgets('the highlight appears and disappears with the collapse state', (
    WidgetTester tester,
  ) async {
    final _Harness harness = _Harness(tester);
    await harness.pump(_expandedFold);

    expect(
      _lineDecorations(tester),
      isEmpty,
      reason: 'an expanded range is never a folded-background decoration',
    );
    expect(_rowCount(tester), 5);

    // Collapse through the gutter icon; the widget owns the fold state and
    // rebuilds itself, so a plain pump is enough.
    await harness.tapFoldIcon(1);
    expect(_rowCount(tester), 2);
    expect(
      _lineDecorations(tester),
      hasLength(1),
      reason: 'collapsing must add the folded-background decoration',
    );

    await harness.tapFoldIcon(1);
    expect(_rowCount(tester), 5);
    expect(
      _lineDecorations(tester),
      isEmpty,
      reason: 'unfolding must drop the folded-background decoration',
    );
  });

  testWidgets('high-contrast themes register no foldBackground', (
    WidgetTester tester,
  ) async {
    // `foldingDecorations.ts` registers `foldBackground` with `hcDark: null`,
    // `hcLight: null`: `.folded-background` keeps the class but the variable
    // never resolves to a color, so nothing is painted.
    final _Harness harness = _Harness(
      tester,
      theme: MonacoThemes.hcBlack.semiTheme,
    );
    await harness.pump(_collapsedHead);

    expect(_rowCount(tester), 2);
    expect(_lineDecorations(tester), isEmpty);
  });
}
