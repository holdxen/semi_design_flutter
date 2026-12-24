// The collapsed `inline-folded` placeholder (`⋯`).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//  * `src/vs/editor/contrib/folding/browser/foldingDecorations.ts:34-85`:
//    every collapsed, non-hidden visual decoration sets
//    `afterContentClassName: 'inline-folded'` — the plain, highlighted, manual
//    and no-controls variants alike; only `showFoldingHighlights` picks between
//    the highlighted (`folded-background` + minimap) and plain variants, and
//    hidden nested ranges get `HIDDEN_RANGE_DECORATION` without it.
//  * `src/vs/editor/contrib/folding/browser/folding.css:33-40`:
//    `.monaco-editor .inline-folded:after { color:
//    var(--vscode-editor-foldPlaceholderForeground); margin: 0.1em 0.2em 0
//    0.2em; content: "\22EF"; display: inline; line-height: 1em; cursor:
//    pointer; }` — U+22EF (midline horizontal ellipsis), default
//    `editor.foldPlaceholderForeground` `#808080`
//    (`foldingDecorations.ts:18`), so it is independent of
//    `editor.foldingHighlight` and `showFoldingControls: never`.
//  * `FoldingModel.updatePost` (`foldingModel.ts:225-251`): the decoration
//    range spans the whole fold from `getLineMaxColumn(start)` to
//    `getLineMaxColumn(end) + 1`; the `afterContent` part attaches at the
//    view range's end, which for a collapsed fold is the end of its visible
//    head line (the last wrapped row).
//  * `folding.ts:407-490` (`onEditorMouseDown`/`onEditorMouseUp`): a
//    `CONTENT_TEXT` press at the line max column toggles an already collapsed
//    region; the placeholder is inside that content text and carries
//    `cursor: pointer`. This is separate from
//    `editor.unfoldOnClickAfterEndOfLine` (the `CONTENT_EMPTY` case).
//
// The port's `EditorLine` is text-only, so the placeholder is rendered as an
// overlay widget at the end of the collapsed head's last rendered row. Hidden
// nested collapses have no view row and therefore no placeholder.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

Widget _host(Widget child, {double width = 600}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, height: 300, child: child),
    ),
  ),
);

Finder _placeholder(int startLine) =>
    find.byKey(ValueKey<String>('monaco-inline-fold-placeholder-$startLine'));

Finder _foldToggle(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine'));

List<EditorLine> _rows(WidgetTester tester) => tester
    .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
    .map((EditorLineWidget widget) => widget.line)
    .toList();

Text _placeholderText(WidgetTester tester, int startLine) => tester.widget<Text>(
  find.descendant(of: _placeholder(startLine), matching: find.byType(Text)),
);

const List<FoldingRegion> _collapsedHead = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 4, isCollapsed: true),
];

const List<FoldingRegion> _expandedHead = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 4),
];

Future<void> _pump(
  WidgetTester tester, {
  required MonacoEditorController controller,
  required List<FoldingRegion> regions,
  SemiCodeTheme? theme,
  double width = 600,
}) async {
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        theme: theme,
        foldingRegions: regions,
      ),
      width: width,
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('a collapsed fold head shows the ⋯ placeholder after its text', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'head\na\nb\nc\ntail',
    );
    addTearDown(controller.dispose);
    await _pump(
      tester,
      controller: controller,
      regions: _collapsedHead,
    );

    expect(_placeholder(1), findsOneWidget);
    final Text text = _placeholderText(tester, 1);
    expect(text.data, '\u22EF', reason: 'folding.css `content: "\\22EF"`');
    expect(
      text.style?.color,
      MonacoThemes.vs.semiTheme.colorOrNull('editor.foldPlaceholderForeground'),
      reason: 'editor.foldPlaceholderForeground defaults to #808080',
    );
    expect(
      _rows(tester).map((EditorLine r) => r.lineNumber),
      <int>[1, 5],
      reason: 'the placeholder is decoration only: lines 2..4 stay hidden',
    );
    // It sits on the head row and to the right of the `head` text.
    final Rect row = tester.getRect(
      find.byWidgetPredicate(
        (Widget w) => w is EditorLineWidget && w.line.lineNumber == 1,
      ),
    );
    final Rect placeholder = tester.getRect(_placeholder(1));
    expect(placeholder.top, closeTo(row.top, 1));
    expect(placeholder.bottom, closeTo(row.bottom, 1));
    expect(placeholder.left, greaterThan(row.left + 2));
    // A hidden nested range never gets a placeholder of its own.
    expect(_placeholder(2), findsNothing);
    expect(_placeholder(3), findsNothing);
    expect(_placeholder(4), findsNothing);
  });

  testWidgets('an expanded range has no placeholder', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'head\na\nb\nc\ntail',
    );
    addTearDown(controller.dispose);
    await _pump(tester, controller: controller, regions: _expandedHead);

    expect(_rows(tester), hasLength(5));
    expect(_placeholder(1), findsNothing);
  });

  testWidgets('the placeholder follows the gutter collapse state', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'head\na\nb\nc\ntail',
    );
    addTearDown(controller.dispose);
    await _pump(tester, controller: controller, regions: _expandedHead);
    expect(_placeholder(1), findsNothing);

    await tester.tap(_foldToggle(1));
    await tester.pump();
    expect(_rows(tester), hasLength(2));
    expect(_placeholder(1), findsOneWidget);

    await tester.tap(_foldToggle(1));
    await tester.pump();
    expect(_rows(tester), hasLength(5));
    expect(_placeholder(1), findsNothing);
  });

  testWidgets(
    'clicking the placeholder unfolds the fold and places the caret at line end',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'head\na\nb\nc\ntail',
      );
      addTearDown(controller.dispose);
      // `unfoldOnClickAfterEndOfLine` defaults to false; the placeholder is
      // content text at the line max column, not the CONTENT_EMPTY path.
      expect(controller.options.unfoldOnClickAfterEndOfLine, isFalse);
      await _pump(
        tester,
        controller: controller,
        regions: _collapsedHead,
      );
      expect(_rows(tester), hasLength(2));

      await tester.tap(_placeholder(1));
      await tester.pump();

      expect(
        _rows(tester).map((EditorLine r) => r.lineNumber),
        <int>[1, 2, 3, 4, 5],
        reason: 'clicking the ⋯ after a collapsed head toggles that region',
      );
      expect(_placeholder(1), findsNothing);
      expect(
        controller.primarySelection.getPosition(),
        const Position(1, 5),
        reason: 'mousedown still places the caret at the end of `head`',
      );
    },
  );

  testWidgets('foldingHighlight false still shows the placeholder', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'head\na\nb\nc\ntail',
      options: MonacoEditorOptions(foldingHighlight: false),
    );
    addTearDown(controller.dispose);
    await _pump(
      tester,
      controller: controller,
      regions: _collapsedHead,
    );

    expect(_rows(tester), hasLength(2));
    expect(_placeholder(1), findsOneWidget);
  });

  testWidgets('showFoldingControls never still shows the placeholder', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'head\na\nb\nc\ntail',
      options: MonacoEditorOptions(
        showFoldingControls: MonacoShowFoldingControls.never,
      ),
    );
    addTearDown(controller.dispose);
    await _pump(
      tester,
      controller: controller,
      regions: _collapsedHead,
    );

    expect(_rows(tester), hasLength(2));
    expect(_foldToggle(1), findsNothing);
    expect(_placeholder(1), findsOneWidget);
  });

  testWidgets('editor.folding off has no folding model and no placeholder', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'head\na\nb\nc\ntail',
      options: MonacoEditorOptions(folding: false),
    );
    addTearDown(controller.dispose);
    await _pump(
      tester,
      controller: controller,
      regions: _collapsedHead,
    );

    expect(_rows(tester), hasLength(5));
    expect(_placeholder(1), findsNothing);
    expect(_foldToggle(1), findsNothing);
  });

  testWidgets('a hidden nested collapsed range gets its placeholder once shown', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'outer\ninner\na\nb\nc\nd\nend',
    );
    addTearDown(controller.dispose);
    const List<FoldingRegion> regions = <FoldingRegion>[
      FoldingRegion(startLine: 1, endLine: 7, isCollapsed: true),
      FoldingRegion(startLine: 2, endLine: 3, isCollapsed: true),
    ];
    await _pump(tester, controller: controller, regions: regions);

    expect(
      _rows(tester).map((EditorLine r) => r.lineNumber),
      <int>[1],
      reason: 'the outer collapsed range hides everything below its head',
    );
    expect(_placeholder(1), findsOneWidget);
    expect(
      _placeholder(2),
      findsNothing,
      reason: 'the hidden inner range has upstream\'s hidden-range decoration '
          '(no afterContent class)',
    );

    await tester.tap(_placeholder(1));
    await tester.pump();
    expect(
      _rows(tester).map((EditorLine r) => r.lineNumber),
      <int>[1, 2, 4, 5, 6, 7],
      reason: 'unfolding the outer range exposes the still-collapsed inner one',
    );
    expect(_placeholder(1), findsNothing);
    expect(_placeholder(2), findsOneWidget);
  });

  testWidgets('the placeholder uses a custom editor.foldPlaceholderForeground', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'head\na\nb\nc\ntail',
    );
    addTearDown(controller.dispose);
    final SemiCodeTheme theme = SemiCodeTheme(
      colors: MonacoThemes.vs.semiTheme.colors,
      themeColors: <String, int>{
        ...MonacoThemes.vs.semiTheme.themeColors,
        'editor.foldPlaceholderForeground': 0xFF123456,
      },
    );
    await _pump(
      tester,
      controller: controller,
      regions: _collapsedHead,
      theme: theme,
    );

    expect(_placeholderText(tester, 1).style?.color, const Color(0xFF123456));
  });

  testWidgets('a wrapped collapsed head puts the placeholder on its last row', (
    WidgetTester tester,
  ) async {
    final String longHead = 'head ${'word ' * 30}end';
    final MonacoEditorController controller = MonacoEditorController(
      text: '$longHead\nbody\ntail',
      options: MonacoEditorOptions(wordWrap: MonacoWordWrap.on),
    );
    addTearDown(controller.dispose);
    await _pump(
      tester,
      controller: controller,
      regions: const <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 2, isCollapsed: true),
      ],
      width: 400,
    );

    final List<Rect> headRows = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .where((EditorLineWidget w) => w.line.lineNumber == 1)
        .map((EditorLineWidget w) => tester.getRect(find.byWidget(w)))
        .toList();
    expect(
      headRows.length,
      greaterThan(1),
      reason: 'the fixture head must wrap for this test to mean anything',
    );
    final Rect lastHeadRow = headRows.reduce(
      (Rect a, Rect b) => a.top >= b.top ? a : b,
    );
    final Rect placeholder = tester.getRect(_placeholder(1));
    expect(
      placeholder.top,
      closeTo(lastHeadRow.top, 1),
      reason: 'the after-content decoration anchors at the end of the head '
          'model line (its last wrapped view line)',
    );
    expect(_rows(tester).where((EditorLine r) => r.lineNumber == 1), hasLength(headRows.length));
  });
}
