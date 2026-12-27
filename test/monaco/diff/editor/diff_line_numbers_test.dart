// Upstream-derived tests for diff editor line-number drawing (VS Code
// `bfbf12b35b9`):
//
// * `browser/viewParts/lineNumbers/lineNumbers.ts:111-145`
//   `LineNumbersOverlay._getLineRenderLineNumber`: `off` hides every number,
//   `relative` renders the distance to the cursor line (the cursor line shows
//   its real number), `interval` shows the cursor line, every 10th line and
//   the last line, `on` shows the model line.
// * `diffEditorEditors.ts:180-210`: the diff sub-editors inherit
//   `editor.lineNumbers`; `lineNumbers: off` gives `lineNumbersWidth = 0`
//   (`editorOptions.ts:3050-3058`), which the port's `_lineNumbersWidth()` mirrors
//   and the panes gate the whole line-number gutter on.
// * `editorOptions.ts:3055-3058`:
//   `lineNumbersWidth = round(max(lineNumbersDigitCount, lineNumbersMinChars) *
//   maxDigitWidth)` — `lineNumbersMinChars` (default 5) widens the number
//   column of a short document.
// * `lineNumbers.css` + `editorColorRegistry.ts:30,49-51`: `editorLineNumber.
//   foreground` / `editorLineNumber.activeForeground` colour the numbers; the
//   cursor line in `relative` mode is the active line number.
// * `accessibleDiffViewer.ts:539-597`: the accessible diff viewer draws its
//   own two-column line numbers (not part of the gutter).
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart'
    show
        diffSignColumnWidth,
        DiffEditorPane,
        DiffEditorGutterPainter,
        DiffInlineOriginalLineNumberStripPainter,
        GutterPaintedText;
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_pane.dart'
    show DiffPane, DiffGutterPainter;
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart'
    show SemiDiffTheme;
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart'
    show MonacoEditorView;
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart'
    show EditorLayerColors;
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart'
    show measureDigitWidth;

double _digitWidth(DiffEditorPane pane) => measureDigitWidth(
  fontSize: pane.metrics.fontSize,
  fontFamily: pane.textStyle.fontFamily,
  fontFamilyFallback: pane.textStyle.fontFamilyFallback,
);

/// Paints [painter] into a throwaway recording canvas so the painter records
/// its `lastPaintedTexts` (the same path `CustomPaint` takes).
void _recordPaintDiffEditor(
  DiffEditorGutterPainter painter, {
  Size size = const Size(70, 400),
}) {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), size);
  recorder.endRecording().dispose();
}

void _recordPaintDiffEditorStrip(
  DiffInlineOriginalLineNumberStripPainter painter, {
  Size size = const Size(70, 400),
}) {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), size);
  recorder.endRecording().dispose();
}

void _recordPaintDiffGutter(
  DiffGutterPainter painter, {
  Size size = const Size(70, 400),
}) {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), size);
  recorder.endRecording().dispose();
}

Widget _host(Widget child, {double width = 1000, double height = 400}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

DiffEditorGutterPainter _paneGutter(WidgetTester tester, String side) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.byKey(ValueKey<String>('diff-gutter-$side')),
  );
  return paint.painter! as DiffEditorGutterPainter;
}

/// A 30-line side-by-side diff with one changed line (so `+`/`−` signs exist).
SemiDiffEditor _diff({
  bool showLineNumbers = true,
  SemiCodeTheme theme = SemiCodeTheme.vs,
  bool compactMode = false,
  bool hideOriginalLineNumbers = false,
  bool renderSideBySide = true,
}) {
  final String original = List<String>.generate(
    30,
    (int i) => 'line ${i + 1}',
  ).join('\n');
  final List<String> modifiedLines = original.split('\n');
  modifiedLines[4] = 'line 5 changed';
  final String modified = modifiedLines.join('\n');
  return SemiDiffEditor(
    originalText: original,
    modifiedText: modified,
    theme: theme,
    showLineNumbers: showLineNumbers,
    compactMode: compactMode,
    hideOriginalLineNumbers: hideOriginalLineNumbers,
    renderSideBySide: renderSideBySide,
    useInlineViewWhenSpaceIsLimited: false,
  );
}

/// Builds a `SemiDiffEditor` whose inner controllers carry the given editor
/// options (the diff sub-editors inherit `editor.lineNumbers` /
/// `editor.lineNumbersMinChars` from the base editor options).
Future<({DiffEditorPane pane, MonacoEditorController modified})> _mountPanes(
  WidgetTester tester, {
  required MonacoEditorOptions options,
  required String originalText,
  required String modifiedText,
}) async {
  final MonacoEditorController original = MonacoEditorController(
    text: originalText,
    options: options.copyWith(readOnly: true),
  );
  final MonacoEditorController modified = MonacoEditorController(
    text: modifiedText,
    options: options,
  );
  addTearDown(() {
    original.dispose();
    modified.dispose();
  });
  await tester.pumpWidget(
    _host(
      SemiDiffEditor(
        originalText: originalText,
        modifiedText: modifiedText,
        originalController: original,
        modifiedController: modified,
        readOnly: false,
        renderSideBySide: true,
        useInlineViewWhenSpaceIsLimited: false,
      ),
    ),
  );
  await tester.pump();
  final List<DiffEditorPane> panes = tester
      .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
      .toList();
  return (pane: panes.first, modified: modified);
}

void main() {
  group('editor.lineNumbers in the side-by-side diff gutter', () {
    testWidgets('relative numbers show the distance to the cursor line', (
      WidgetTester tester,
    ) async {
      // `lineNumbers.ts:117-120`: `Relative` uses `|cursorModelLine - modelLine|`,
      // the cursor line itself shows its real line number.
      final ({DiffEditorPane pane, MonacoEditorController modified}) editor =
          await _mountPanes(
            tester,
            options: MonacoEditorOptions(
              lineNumbers: MonacoLineNumbers.relative,
            ),
            originalText: 'a\nb\nc\nd\ne',
            modifiedText: 'a\nb\nc\nX\ne',
          );
      editor.modified.setSelections(<Selection>[
        Selection.collapsed(const Position(3, 1)),
      ]);
      await tester.pump();
      final DiffEditorGutterPainter modifiedGutter = _paneGutter(
        tester,
        'modified',
      );
      expect(modifiedGutter.lineNumbersMode, MonacoLineNumbers.relative);
      expect(modifiedGutter.cursorLine, 3);
      expect(modifiedGutter.labelForModelLine(3), '3');
      expect(modifiedGutter.labelForModelLine(4), '1');
      expect(modifiedGutter.labelForModelLine(1), '2');
      expect(modifiedGutter.labelForModelLine(5), '2');
      // The relative cursor line is the active line number
      // (`editorLineNumber.activeForeground`); its neighbours use
      // `editorLineNumber.foreground` (`lineNumbers.css`).
      expect(
        modifiedGutter.numberColorForModelLine(3),
        SemiDiffTheme.light.lineNumberActiveForeground,
      );
      expect(
        modifiedGutter.numberColorForModelLine(4),
        SemiDiffTheme.light.lineNumberForeground,
      );
    });

    testWidgets('interval numbers show the cursor line, every 10th line and '
        'the last line', (WidgetTester tester) async {
      // `lineNumbers.ts:122-128`: `Interval` shows the cursor line, lines at
      // multiples of 10 and the final line.
      final String lines = List<String>.generate(
        25,
        (int i) => 'l${i + 1}',
      ).join('\n');
      final ({DiffEditorPane pane, MonacoEditorController modified}) editor =
          await _mountPanes(
            tester,
            options: MonacoEditorOptions(
              lineNumbers: MonacoLineNumbers.interval,
            ),
            originalText: lines,
            modifiedText: lines.replaceFirst('l3', 'L3'),
          );
      editor.modified.setSelections(<Selection>[
        Selection.collapsed(const Position(3, 1)),
      ]);
      await tester.pump();
      final DiffEditorGutterPainter modifiedGutter = _paneGutter(
        tester,
        'modified',
      );
      expect(modifiedGutter.labelForModelLine(3), '3');
      expect(modifiedGutter.labelForModelLine(4), '');
      expect(modifiedGutter.labelForModelLine(10), '10');
      expect(modifiedGutter.labelForModelLine(20), '20');
      expect(modifiedGutter.labelForModelLine(25), '25');
      expect(modifiedGutter.labelForModelLine(11), '');
    });

    testWidgets('lineNumbers: off hides the gutter and its width is 0', (
      WidgetTester tester,
    ) async {
      // `editorOptions.ts:3055-3058`: `off` → `lineNumbersWidth = 0`. The port
      // gates the whole pane gutter on `lineNumbers !== off`.
      await _mountPanes(
        tester,
        options: MonacoEditorOptions(lineNumbers: MonacoLineNumbers.off),
        originalText: 'a\nb\nc',
        modifiedText: 'a\nX\nc',
      );
      expect(
        find.byKey(const ValueKey<String>('diff-gutter-original')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('diff-gutter-modified')),
        findsNothing,
      );
      // The diff text still renders; only the gutter is gone.
      expect(find.byType(MonacoEditorView), findsNWidgets(2));
      final DiffEditorPane pane = tester
          .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
          .first;
      expect(pane.gutterWidth, 0);
    });

    testWidgets('showLineNumbers: false hides the gutter columns', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(_diff(showLineNumbers: false), width: 1000),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('diff-gutter-original')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('diff-gutter-modified')),
        findsNothing,
      );
    });

    testWidgets('lineNumbersMinChars widens the number column for a short '
        'document', (WidgetTester tester) async {
      // `editorOptions.ts:3055-3058`: `max(digitCount, lineNumbersMinChars)`.
      // A 3-line document with `lineNumbersMinChars: 8` gets a wider gutter
      // than the default 5.
      final ({DiffEditorPane pane, MonacoEditorController modified}) wide =
          await _mountPanes(
            tester,
            options: MonacoEditorOptions(lineNumbersMinChars: 8),
            originalText: 'a\nb\nc',
            modifiedText: 'a\nX\nc',
          );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      final ({DiffEditorPane pane, MonacoEditorController modified}) narrow =
          await _mountPanes(
            tester,
            options: MonacoEditorOptions(lineNumbersMinChars: 1),
            originalText: 'a\nb\nc',
            modifiedText: 'a\nX\nc',
          );
      expect(wide.pane.gutterWidth, greaterThan(narrow.pane.gutterWidth));
    });

    testWidgets('the facade passes editor options.lineNumbers to the inner '
        'controllers', (WidgetTester tester) async {
      // `MonacoDiffEditor.createDiffEditor` passes the base editor options to
      // both inner controllers (`monaco.dart:1502-1533`); the panes read
      // `controller.options.lineNumbers`.
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoModel original = monaco.createModel(
        id: 'orig.txt',
        text: 'a\nb\nc',
      );
      final MonacoModel modified = monaco.createModel(
        id: 'mod.txt',
        text: 'a\nX\nc',
      );
      final MonacoDiffEditor diff = monaco.createDiffEditor(
        original: original,
        modified: modified,
        options: MonacoEditorOptions(
          lineNumbers: MonacoLineNumbers.relative,
          lineNumbersMinChars: 8,
        ),
      );
      addTearDown(diff.dispose);
      expect(
        diff.getOriginalEditor().options.lineNumbers,
        MonacoLineNumbers.relative,
      );
      expect(
        diff.getModifiedEditor().options.lineNumbers,
        MonacoLineNumbers.relative,
      );
      expect(diff.getModifiedEditor().options.lineNumbersMinChars, 8);
    });
  });

  group('editorLineNumber colours', () {
    testWidgets('gutter numbers use editorLineNumber.foreground from a '
        'custom theme', (WidgetTester tester) async {
      // `lineNumbers.css:6-33`: `var(--vscode-editorLineNumber-foreground)`;
      // `editorColorRegistry.ts:30`.
      const SemiCodeTheme custom = SemiCodeTheme(
        themeColors: <String, int>{
          'editorLineNumber.foreground': 0xFF112233,
          'editorLineNumber.activeForeground': 0xFF445566,
        },
        colors: EditorLayerColors(
          background: Color(0xFFFFFFFF),
          foreground: Color(0xFF000000),
          selection: Color(0xFFADD6FF),
          inactiveSelection: Color(0xFFE5EBF1),
          currentLine: Color(0x00000000),
          currentLineBorder: Color(0xFFEEEEEE),
          indentGuide: Color(0xFFD3D3D3),
          indentGuideActive: Color(0xFF939393),
          cursor: Color(0xFF000000),
          scrollbarSlider: Color(0x66646464),
          scrollbarSliderHover: Color(0xB3646464),
          scrollbarSliderActive: Color(0x99000000),
          minimapSlider: Color(0x33646464),
        ),
      );
      await tester.pumpWidget(_host(_diff(theme: custom), width: 1000));
      await tester.pump();
      final DiffEditorGutterPainter modifiedGutter = _paneGutter(
        tester,
        'modified',
      );
      // Line 1 is the cursor line: `.line-numbers.active-line-number`
      // (`lineNumbers.css:31-33`) uses `editorLineNumber.activeForeground`
      // even in `on` mode; line 2 keeps `editorLineNumber.foreground`.
      expect(
        modifiedGutter.numberColorForModelLine(1),
        const Color(0xFF445566),
      );
      expect(
        modifiedGutter.numberColorForModelLine(2),
        const Color(0xFF112233),
      );
      // The inline deleted-code margin reads the same key.
      final DiffEditorPane pane = tester
          .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
          .first;
      expect(pane.theme.lineNumberForeground, const Color(0xFF112233));
    });

    test('built-in themes carry the upstream editorLineNumber colours', () {
      // `editorColorRegistry.ts:30,49-50`:
      // light `#237893` / `#0B216F`, dark `#858585` / `#C6C6C6`.
      expect(
        SemiCodeTheme.vs.themeColors['editorLineNumber.foreground'],
        0xFF237893,
      );
      expect(
        SemiCodeTheme.vs.themeColors['editorLineNumber.activeForeground'],
        0xFF0B216F,
      );
      expect(SemiDiffTheme.light.lineNumberForeground, const Color(0xFF237893));
      expect(
        SemiDiffTheme.light.lineNumberActiveForeground,
        const Color(0xFF0B216F),
      );
      expect(SemiDiffTheme.dark.lineNumberForeground, const Color(0xFF858585));
      expect(
        SemiDiffTheme.dark.lineNumberActiveForeground,
        const Color(0xFFC6C6C6),
      );
    });
  });

  group('DiffPane fallback (useTrueInlineView)', () {
    testWidgets('its gutter follows editor.lineNumbers', (
      WidgetTester tester,
    ) async {
      // `LineNumbersOverlay._getLineRenderLineNumber` for the display-document
      // fallback: the fallback pane's gutter reads the modified editor's
      // `editor.lineNumbers` (relative measures from the cursor's model line
      // of the display rows).
      final MonacoEditorController original = MonacoEditorController(
        text: 'a\nb\nc\nd',
        options: MonacoEditorOptions(
          readOnly: true,
          lineNumbers: MonacoLineNumbers.relative,
        ),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: 'a\nb\nX\nd',
        options: MonacoEditorOptions(lineNumbers: MonacoLineNumbers.relative),
      );
      addTearDown(() {
        original.dispose();
        modified.dispose();
      });
      modified.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 1)),
      ]);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: 'a\nb\nc\nd',
            modifiedText: 'a\nb\nX\nd',
            useTrueInlineView: true,
            renderSideBySide: false,
            originalController: original,
            modifiedController: modified,
          ),
        ),
      );
      await tester.pump();
      final Finder paneFinder = find.byType(DiffPane);
      expect(paneFinder, findsOneWidget);
      final CustomPaint paint = tester.widget<CustomPaint>(
        find.byKey(const ValueKey<String>('diff-gutter-unified')),
      );
      final DiffGutterPainter painter = paint.painter! as DiffGutterPainter;
      expect(painter.lineNumbersMode, MonacoLineNumbers.relative);
      expect(painter.cursorLine, 2);
      // The unified display row 2 is modified line 2 (the cursor row): the
      // cursor row shows its real number, neighbours the distance.
      expect(painter.labelForLineNumber(2), '2');
      expect(painter.labelForLineNumber(1), '1');
      expect(painter.labelForLineNumber(3), '1');
    });
  });

  group('gutter paint output (paint-level assertions)', () {
    // `diffEditorDecorations.ts`: `diffLineDeleteDecorationBackgroundWithIndicator`
    // / `diffLineAddDecorationBackgroundWithIndicator` give changed lines a
    // `delete-sign` (`−`) / `insert-sign` (`+`) in the line-decorations margin
    // (`registrations.contribution.ts:34-47`), gated on `renderIndicators`
    // (`diffEditorDecorations.ts`: `renderIndicators ? ...WithIndicator : ...`).
    // The painter records every text run it paints (`lastPaintedTexts`), so
    // the recorded run is the same `TextPainter.paint` call the framework
    // executes.
    testWidgets(
      'side-by-side paint draws − on the original and + on the modified '
      'changed line, in the sign column',
      (WidgetTester tester) async {
        await tester.pumpWidget(_host(_diff(), width: 1000));
        await tester.pump();
        final DiffEditorGutterPainter original = _paneGutter(
          tester,
          'original',
        );
        final DiffEditorGutterPainter modified = _paneGutter(
          tester,
          'modified',
        );
        _recordPaintDiffEditor(original);
        _recordPaintDiffEditor(modified);

        final List<GutterPaintedText> originalSigns = original.lastPaintedTexts
            .where((GutterPaintedText t) => t.isSign)
            .toList();
        final List<GutterPaintedText> modifiedSigns = modified.lastPaintedTexts
            .where((GutterPaintedText t) => t.isSign)
            .toList();
        // `_diff()` changes original/modified line 5.
        expect(originalSigns.map((GutterPaintedText t) => t.text), <String>[
          '−',
        ]);
        expect(originalSigns.single.modelLine, 5);
        expect(modifiedSigns.map((GutterPaintedText t) => t.text), <String>[
          '+',
        ]);
        expect(modifiedSigns.single.modelLine, 5);

        // The sign sits in the 10px `diffSignColumnWidth` lane at the right
        // edge of the gutter: `size.width - diffSignColumnWidth`.
        expect(originalSigns.single.offset.dx, 70 - diffSignColumnWidth);
        expect(modifiedSigns.single.offset.dx, 70 - diffSignColumnWidth);
        // The number runs include line 5 on both sides and are flagged as
        // numbers, not signs.
        final List<GutterPaintedText> originalNumbers = original
            .lastPaintedTexts
            .where((GutterPaintedText t) => !t.isSign)
            .toList();
        expect(
          originalNumbers.where((GutterPaintedText t) => t.text == '5'),
          isNotEmpty,
        );
        expect(
          originalNumbers.every((GutterPaintedText t) => !t.isSign),
          isTrue,
        );
      },
    );

    testWidgets('renderIndicators: false paints no + / − runs', (
      WidgetTester tester,
    ) async {
      // `diffEditorDecorations.ts`: `renderIndicators ? ...WithIndicator :
      // ...Background` — the sign is the only part the option controls;
      // the line backgrounds (`line-insert` / `line-delete`) stay.
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: 'a\nb\nc',
            modifiedText: 'a\nX\nc',
            renderIndicators: false,
            renderSideBySide: true,
            useInlineViewWhenSpaceIsLimited: false,
          ),
        ),
      );
      await tester.pump();
      final DiffEditorGutterPainter original = _paneGutter(tester, 'original');
      final DiffEditorGutterPainter modified = _paneGutter(tester, 'modified');
      expect(original.renderIndicators, isFalse);
      expect(modified.renderIndicators, isFalse);
      _recordPaintDiffEditor(original);
      _recordPaintDiffEditor(modified);
      expect(
        original.lastPaintedTexts.where((GutterPaintedText t) => t.isSign),
        isEmpty,
      );
      expect(
        modified.lastPaintedTexts.where((GutterPaintedText t) => t.isSign),
        isEmpty,
      );
      // Numbers are still painted without the sign option.
      expect(original.lastPaintedTexts, isNotEmpty);
      expect(modified.lastPaintedTexts, isNotEmpty);
    });

    testWidgets(
      'DiffPane fallback paint draws the inline − / + runs per display row',
      (WidgetTester tester) async {
        // The display-document fallback (`useTrueInlineView`) numbers and
        // signs its own display document. `renderUnified` folds a deleted
        // line into an `inserted` display row (true inline text, no deleted
        // row), so that row keeps the modified-side `+`; deleted rows that
        // are not folded are owned by an inline deleted-code zone and get
        // `−` (`inlineDiffDeletedCodeMargin.ts`).
        await tester.pumpWidget(
          _host(
            const SemiDiffEditor(
              originalText: 'a\nb\nc',
              modifiedText: 'a\nX\nc',
              useTrueInlineView: true,
              renderSideBySide: false,
            ),
          ),
        );
        await tester.pump();
        final Finder paintFinder = find.byKey(
          const ValueKey<String>('diff-gutter-unified'),
        );
        expect(paintFinder, findsOneWidget);
        final DiffGutterPainter painter =
            tester.widget<CustomPaint>(paintFinder).painter!
                as DiffGutterPainter;
        _recordPaintDiffGutter(painter);
        final List<GutterPaintedText> signs = painter.lastPaintedTexts
            .where((GutterPaintedText t) => t.isSign)
            .toList();
        expect(signs.map((GutterPaintedText t) => t.text), <String>['+']);
        expect(signs.single.modelLine, 2);

        // `renderIndicators: false` drops the sign runs here too.
        await tester.pumpWidget(
          _host(
            const SemiDiffEditor(
              originalText: 'a\nb\nc',
              modifiedText: 'a\nX\nc',
              useTrueInlineView: true,
              renderSideBySide: false,
              renderIndicators: false,
            ),
          ),
        );
        await tester.pump();
        final DiffGutterPainter plain =
            tester.widget<CustomPaint>(paintFinder).painter!
                as DiffGutterPainter;
        _recordPaintDiffGutter(plain);
        expect(
          plain.lastPaintedTexts.where((GutterPaintedText t) => t.isSign),
          isEmpty,
        );
      },
    );
  });

  group('inline original line-number strip (diffEditorWidget.ts:172-180)', () {
    // Upstream keeps the original editor alive in the inline layout as a narrow
    // column: `originalLeft = gutterWidth`, `originalWidth = max(5,
    // originalEditor.layoutInfoDecorationsLeft)` (the original line-number
    // gutter), unless `inlineViewHideOriginalLineNumbers` sets it to 0. The
    // port's inline pane renders only the modified model; this strip paints the
    // original line-number column from the modified pane's ViewModel.
    DiffInlineOriginalLineNumberStripPainter stripPainter(WidgetTester t) {
      final CustomPaint paint = t.widget<CustomPaint>(
        find.byKey(const ValueKey<String>('diff-inline-original-strip')),
      );
      return paint.painter! as DiffInlineOriginalLineNumberStripPainter;
    }

    Future<void> pumpInline(
      WidgetTester tester, {
      required String original,
      required String modified,
      bool hideOriginalLineNumbers = false,
      bool compactMode = false,
      MonacoEditorOptions? originalOptions,
      MonacoEditorOptions? modifiedOptions,
    }) async {
      final bool useControllers = originalOptions != null || modifiedOptions != null;
      final MonacoEditorController? originalController = useControllers
          ? MonacoEditorController(text: original, options: originalOptions)
          : null;
      final MonacoEditorController? modifiedController = useControllers
          ? MonacoEditorController(text: modified, options: modifiedOptions)
          : null;
      if (originalController != null) addTearDown(originalController.dispose);
      if (modifiedController != null) addTearDown(modifiedController.dispose);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: original,
            modifiedText: modified,
            originalController: originalController,
            modifiedController: modifiedController,
            hideOriginalLineNumbers: hideOriginalLineNumbers,
            compactMode: compactMode,
            renderSideBySide: false,
            useInlineViewWhenSpaceIsLimited: false,
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('paints the original line numbers beside the modified gutter', (
      WidgetTester tester,
    ) async {
      // Original 1..5, modified `a`, `x` (new), `c`, `d`, `e`: line 2 inserted
      // (no original row), a..e unchanged rows map to original 1..5 minus the
      // insert. The strip shows the paired original numbers; inserted line 2
      // has no number.
      await pumpInline(
        tester,
        original: 'a\nc\nd\ne',
        modified: 'a\nx\nc\nd\ne',
      );
      expect(
        find.byKey(const ValueKey<String>('diff-inline-original-strip')),
        findsOneWidget,
      );
      final DiffInlineOriginalLineNumberStripPainter painter = stripPainter(
        tester,
      );
      expect(painter.originalLineNumbers, isNotNull);
      expect(painter.labelForModifiedLine(1), '1');
      expect(painter.labelForModifiedLine(2), ''); // inserted row
      expect(painter.labelForModifiedLine(3), '2');
      expect(painter.labelForModifiedLine(5), '4');
      _recordPaintDiffEditorStrip(painter);
      expect(
        painter.lastPaintedTexts.map((GutterPaintedText t) => t.text),
        <String>['1', '2', '3', '4'],
      );
    });

    testWidgets('deleted rows obey the original editor line-number mode', (
      WidgetTester tester,
    ) async {
      await pumpInline(
        tester,
        original: 'a\nold\nz',
        modified: 'a\nz',
        originalOptions: MonacoEditorOptions(
          lineNumbers: MonacoLineNumbers.relative,
        ),
      );
      final Finder deletedNumber = find.byKey(
        const ValueKey<String>('diff-deleted-code-number-diff-deleted-code-0-0'),
      );
      expect(tester.widget<Text>(deletedNumber).data, '1');

      await pumpInline(
        tester,
        original: 'a\nold\nz',
        modified: 'a\nz',
        originalOptions: MonacoEditorOptions(lineNumbers: MonacoLineNumbers.off),
      );
      expect(deletedNumber, findsNothing);
      expect(_paneGutter(tester, 'unified').labelForModelLine(2), '2');
    });

    testWidgets('hideOriginalLineNumbers hides the strip '
        '(inlineViewHideOriginalLineNumbers)', (WidgetTester tester) async {
      // `diffEditorOptions.ts:97`: `inlineViewHideOriginalLineNumbers =
      // hideOriginalLineNumbers || compactMode`; `diffEditorWidget.ts:174-175`
      // sets `originalWidth = 0` -> no strip column.
      await pumpInline(
        tester,
        original: 'a\nc',
        modified: 'a\nx\nc',
        hideOriginalLineNumbers: true,
      );
      expect(
        find.byKey(const ValueKey<String>('diff-inline-original-strip')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('compactMode implies hiding the strip too', (
      WidgetTester tester,
    ) async {
      await pumpInline(
        tester,
        original: 'a\nc',
        modified: 'a\nc',
        compactMode: true,
      );
      expect(
        find.byKey(const ValueKey<String>('diff-inline-original-strip')),
        findsNothing,
      );
    });

    testWidgets('strip column sits left of the modified gutter and shares its '
        'row geometry', (WidgetTester tester) async {
      // Upstream `diffEditorWidget.ts:173,180`: `originalLeft = gutterWidth`,
      // `modifiedLeft = gutterWidth + originalWidth` — the strip is a column
      // left of the modified editor, full height.
      await pumpInline(tester, original: 'a\nb\nc', modified: 'a\nX\nc');
      final Rect strip = tester.getRect(
        find.byKey(const ValueKey<String>('diff-inline-original-strip')),
      );
      final Rect modifiedGutter = tester.getRect(
        find.byKey(const ValueKey<String>('diff-gutter-unified')),
      );
      expect(strip.right, modifiedGutter.left);
      expect(strip.top, modifiedGutter.top);
      expect(strip.bottom, modifiedGutter.bottom);
      final double digit = _digitWidth(
        tester.widget<DiffEditorPane>(find.byType(DiffEditorPane)),
      );
      expect(strip.width, (5 * digit).roundToDouble());
      expect(modifiedGutter.width, strip.width + diffSignColumnWidth);
    });

    testWidgets('each width uses its own document length and minimum digits', (
      WidgetTester tester,
    ) async {
      await pumpInline(
        tester,
        original: List<String>.generate(100, (i) => 'line $i').join('\n'),
        modified: 'line 0\nline 1',
        originalOptions: MonacoEditorOptions(lineNumbersMinChars: 1),
        modifiedOptions: MonacoEditorOptions(lineNumbersMinChars: 2),
      );
      final double digit = _digitWidth(
        tester.widget<DiffEditorPane>(find.byType(DiffEditorPane)),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('diff-inline-original-strip'))).width,
        (3 * digit).roundToDouble(),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('diff-gutter-unified'))).width,
        (2 * digit).roundToDouble() + diffSignColumnWidth,
      );
    });

    testWidgets('original digits remain visible with modified numbers off', (
      WidgetTester tester,
    ) async {
      await pumpInline(
        tester,
        original: 'a\nold\nz',
        modified: 'a\nz',
        modifiedOptions: MonacoEditorOptions(lineNumbers: MonacoLineNumbers.off),
      );
      expect(find.byKey(const ValueKey('diff-gutter-unified')), findsNothing);
      expect(find.byKey(const ValueKey('diff-inline-original-strip')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('diff-deleted-code-number-diff-deleted-code-0-0')),
        findsOneWidget,
      );
    });

    testWidgets('replaced rows number the deleted and added lines separately', (
      WidgetTester tester,
    ) async {
      await pumpInline(tester, original: 'a\none\ntwo\nz', modified: 'a\nX\nz');
      final DiffInlineOriginalLineNumberStripPainter original = stripPainter(
        tester,
      );
      final DiffEditorGutterPainter modified = _paneGutter(tester, 'unified');
      expect(original.labelForModifiedLine(1), '1');
      expect(original.labelForModifiedLine(2), '');
      expect(original.labelForModifiedLine(3), '4');
      _recordPaintDiffEditorStrip(original);
      _recordPaintDiffEditor(modified);
      final List<GutterPaintedText> oldRows = original.lastPaintedTexts;
      final List<GutterPaintedText> newRows = modified.lastPaintedTexts
          .where((t) => !t.isSign)
          .toList();
      expect(oldRows.map((t) => t.text), <String>['1', '4']);
      expect(newRows.map((t) => t.text), <String>['1', '2', '3']);
      expect(oldRows.first.offset.dy, newRows.first.offset.dy);
      expect(oldRows.last.offset.dy, newRows.last.offset.dy);
      final Rect margin = tester.getRect(
        find.byKey(const ValueKey('diff-deleted-code-margin-diff-deleted-code-0')),
      );
      final Rect gutter = tester.getRect(
        find.byKey(const ValueKey('diff-gutter-unified')),
      );
      expect(margin.left, gutter.left);
      expect(margin.right, gutter.right);
      for (int i = 0; i < 2; i++) {
        final Finder number = find.byKey(
          ValueKey<String>('diff-deleted-code-number-diff-deleted-code-0-$i'),
        );
        final Finder text = find.byKey(
          ValueKey<String>('diff-deleted-code-line-diff-deleted-code-0-$i'),
        );
        expect(tester.widget<Text>(number).data, '${i + 2}');
        expect(tester.getRect(number).right, margin.left);
        expect(tester.getCenter(number).dy, tester.getCenter(text).dy);
      }
    });
  });
}
