// `.mtkoverflow` styling for the `Show more (…)` suffix in the read-only
// `MonacoEditorView` / `EditorViewport`, and the theme resolution of its
// button colours.
//
// Upstream sources (`bfbf12b35b9`), used as the expectation:
//  * `src/vs/editor/browser/viewParts/viewLines/viewLines.css:34-46` —
//    `.mtkoverflow { background-color: var(--vscode-button-background,
//    var(--vscode-editor-background)); color: var(--vscode-button-foreground,
//    var(--vscode-editor-foreground)); border-width: 1px; border-style: solid;
//    border-color: var(--vscode-contrastBorder); border-radius: 2px;
//    padding: 4px; cursor: pointer; }` and `.mtkoverflow:hover {
//    background-color: var(--vscode-button-hoverBackground); }`;
//  * `src/vs/editor/common/viewLayout/viewLineRenderer.ts:1244-1248` — the
//    suffix is rendered as `<span class="mtkoverflow">Show more (…)</span>`
//    appended to the line;
//  * `src/vs/platform/theme/common/colors/inputColors.ts:113-127` — the
//    registered `button.foreground` / `button.background` /
//    `button.hoverBackground` defaults per theme base;
//  * `src/vs/platform/theme/common/colors/baseColors.ts:41-43` —
//    `contrastBorder` is null in `light`/`dark` and set in the HC bases;
//  * `src/vs/editor/standalone/browser/standaloneThemeService.ts:96-115` —
//    `getColor(id)` falls back to the registry default when the theme does
//    not define the id, and undefined CSS variables fall back per `var()`;
//  * `src/vs/editor/contrib/longLinesHelper/browser/longLinesHelper.ts:24-30` —
//    the click-to-expand contribution.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/long_lines_helper.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart'
    show SyntaxSpan;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const TextStyle _textStyle = TextStyle(fontSize: 14, fontFamily: 'monospace');

Widget _host(Widget child, {double width = 500, double height = 200}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, height: height, child: child),
      ),
    );

EditorLayerColors _colors({
  Color background = const Color(0xFF102030),
  Color foreground = const Color(0xFFE0E0E0),
  Color? buttonBackground,
  Color? buttonForeground,
  Color? buttonHoverBackground,
  Color? buttonBorder,
}) => EditorLayerColors(
  background: background,
  foreground: foreground,
  selection: const Color(0xFFADD6FF),
  currentLine: const Color(0x00000000),
  buttonBackground: buttonBackground,
  buttonForeground: buttonForeground,
  buttonHoverBackground: buttonHoverBackground,
  buttonBorder: buttonBorder,
);

MonacoEditorController _controller({String text = 'abcdefghij'}) =>
    MonacoEditorController(
      text: text,
      options: MonacoEditorOptions(
        extraOptions: const <String, Object?>{'stopRenderingLineAfter': 4},
      ),
    );

Future<void> _pumpView(
  WidgetTester tester,
  MonacoEditorController controller, {
  EditorLayerColors? colors,
}) async {
  await tester.pumpWidget(
    _host(
      MonacoEditorView(
        document: controller.model,
        controller: controller,
        metrics: _metrics,
        textStyle: _textStyle,
        colors: colors ?? _colors(),
        selection: Range(1, 1, 1, 1),
      ),
    ),
  );
  await tester.pump();
}

EditorLineWidget _row(WidgetTester tester, int lineNumber) => tester
    .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
    .firstWhere((EditorLineWidget row) => row.line.lineNumber == lineNumber);

RenderEditorLine _renderRow(WidgetTester tester, int lineNumber) {
  final EditorLineWidget widget = _row(tester, lineNumber);
  return tester.renderObject<RenderEditorLine>(find.byWidget(widget));
}

/// The content surface's own `MouseRegion` (the closest ancestor of the
/// viewport), whose cursor is the editor's `mouseStyle` / `.mtkoverflow`
/// pointer. Scrollbar regions carry their own cursor and are excluded.
MouseCursor? _contentCursor(WidgetTester tester) {
  final Finder region = find
      .ancestor(
        of: find.byType(EditorViewport),
        matching: find.byType(MouseRegion),
      )
      .first;
  return tester.widget<MouseRegion>(region).cursor;
}

void main() {
  group('theme resolution of .mtkoverflow button colours', () {
    test('button.* and contrastBorder resolve from the theme map', () {
      final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
        const <String, int>{
          'editor.background': 0xFF101010,
          'editor.foreground': 0xFF202020,
          'button.background': 0xFF007ACC,
          'button.foreground': 0xFFFF0000,
          'button.hoverBackground': 0xFF0062A3,
          'contrastBorder': 0xFF00FF00,
        },
      );
      expect(theme.colors.buttonBackground, const Color(0xFF007ACC));
      expect(theme.colors.buttonForeground, const Color(0xFFFF0000));
      expect(theme.colors.buttonHoverBackground, const Color(0xFF0062A3));
      expect(theme.colors.buttonBorder, const Color(0xFF00FF00));
    });

    test(
      'missing button keys stay null and fall through to the fallback theme',
      () {
        final SemiCodeTheme base = SemiCodeTheme.fromThemeColors(
          const <String, int>{
            'editor.background': 0xFF101010,
            'editor.foreground': 0xFF202020,
            'button.background': 0xFF0E639C,
            'button.hoverBackground': 0xFF1177BB,
          },
        );
        final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
          const <String, int>{
            'editor.background': 0xFF303030,
            'editor.foreground': 0xFF404040,
          },
          fallback: base,
        );
        expect(theme.colors.buttonBackground, const Color(0xFF0E639C));
        expect(theme.colors.buttonHoverBackground, const Color(0xFF1177BB));
        // No button.foreground / contrastBorder anywhere: the view applies the
        // CSS undefined-variable fallbacks (editor foreground / currentColor).
        expect(theme.colors.buttonForeground, isNull);
        expect(theme.colors.buttonBorder, isNull);
      },
    );

    test('built-in themes carry the registry button values', () {
      // `inputColors.ts:113-127` + `baseColors.ts:41-43`.
      expect(SemiCodeTheme.vs.colors.buttonBackground, const Color(0xFF007ACC));
      expect(SemiCodeTheme.vs.colors.buttonForeground, const Color(0xFFFFFFFF));
      expect(
        SemiCodeTheme.vs.colors.buttonHoverBackground,
        const Color(0xFF0062A3),
      );
      expect(SemiCodeTheme.vs.colors.buttonBorder, isNull);

      expect(
        SemiCodeTheme.vsDark.colors.buttonBackground,
        const Color(0xFF0E639C),
      );
      expect(
        SemiCodeTheme.vsDark.colors.buttonForeground,
        const Color(0xFFFFFFFF),
      );
      expect(
        SemiCodeTheme.vsDark.colors.buttonHoverBackground,
        const Color(0xFF1177BB),
      );
      expect(SemiCodeTheme.vsDark.colors.buttonBorder, isNull);

      expect(
        SemiCodeTheme.hcBlack.colors.buttonBackground,
        const Color(0xFF000000),
      );
      expect(
        SemiCodeTheme.hcBlack.colors.buttonHoverBackground,
        const Color(0xFF000000),
      );
      expect(
        SemiCodeTheme.hcBlack.colors.buttonBorder,
        const Color(0xFF6FC3DF),
      );

      expect(
        SemiCodeTheme.hcLight.colors.buttonBackground,
        const Color(0xFF0F4A85),
      );
      expect(
        SemiCodeTheme.hcLight.colors.buttonHoverBackground,
        const Color(0xFF0F4A85),
      );
      expect(
        SemiCodeTheme.hcLight.colors.buttonBorder,
        const Color(0xFF0F4A85),
      );
    });

    test('fromColors derives the button defaults by brightness polarity', () {
      final SemiCodeTheme light = SemiCodeTheme.fromColors(
        0xFFFFFFFF,
        0xFF000000,
      );
      expect(light.colors.buttonBackground, const Color(0xFF007ACC));
      expect(light.colors.buttonHoverBackground, const Color(0xFF0062A3));
      expect(light.colors.buttonForeground, const Color(0xFF000000));
      expect(light.colors.buttonBorder, isNull);

      final SemiCodeTheme dark = SemiCodeTheme.fromColors(
        0xFF1E1E1E,
        0xFFD4D4D4,
      );
      expect(dark.colors.buttonBackground, const Color(0xFF0E639C));
      expect(dark.colors.buttonHoverBackground, const Color(0xFF1177BB));
      expect(dark.colors.buttonForeground, const Color(0xFFD4D4D4));
      expect(dark.colors.buttonBorder, isNull);
    });
  });

  group('SyntaxSpan border fields', () {
    test('copy helpers and equality keep border colour/width', () {
      const SyntaxSpan span = SyntaxSpan(
        start: 2,
        end: 5,
        foreground: 0xFF112233,
        background: 0x44AABBCC,
        borderColor: 0xFF00FF00,
        borderWidth: kOverflowingLineBorderWidth,
        paddingLeft: kOverflowingLinePadding,
        paddingRight: kOverflowingLinePadding,
        borderRadiusTopLeft: kOverflowingLineBorderRadius,
        borderRadiusTopRight: kOverflowingLineBorderRadius,
        borderRadiusBottomRight: kOverflowingLineBorderRadius,
        borderRadiusBottomLeft: kOverflowingLineBorderRadius,
      );
      expect(span.hasPaddingBox, isTrue);
      expect(span.borderColor, 0xFF00FF00);
      expect(span.borderWidth, 1);
      expect(span.withOffsets(2, 5), span);
      expect(span.withForeground(0xFF112233), span);
      expect(
        span
            .withTokenStyle(
              foreground: 0xFF112233,
              background: 0x44AABBCC,
              fontStyle: 0,
            )
            .withOffsets(2, 5),
        span,
      );
      expect(span.withOffsets(4, 7).borderColor, 0xFF00FF00);
      expect(span.withOffsets(4, 7).borderWidth, 1);
      expect(span.sameStyle(span.withForeground(0xFF445566)), isFalse);
      const SyntaxSpan noBorder = SyntaxSpan(
        start: 2,
        end: 5,
        foreground: 0xFF112233,
        background: 0x44AABBCC,
        paddingLeft: kOverflowingLinePadding,
        paddingRight: kOverflowingLinePadding,
        borderRadiusTopLeft: kOverflowingLineBorderRadius,
        borderRadiusTopRight: kOverflowingLineBorderRadius,
        borderRadiusBottomRight: kOverflowingLineBorderRadius,
        borderRadiusBottomLeft: kOverflowingLineBorderRadius,
      );
      expect(span.sameStyle(noBorder), isFalse);
    });

    test('a border-only span (no background) still paints a box', () {
      // `.mtkoverflow` background may resolve transparent; the border box is
      // then the only painted decoration.
      const SyntaxSpan span = SyntaxSpan(
        start: 0,
        end: 2,
        foreground: 0xFF000000,
        borderColor: 0xFF00FF00,
        borderWidth: 1,
        paddingLeft: 4,
        paddingRight: 4,
      );
      expect(span.hasPaddingBox, isTrue);
      expect(span.background, isNull);
    });
  });

  group('EditorViewport .mtkoverflow suffix span and box', () {
    testWidgets(
      'paints button background, border, radius, padding and foreground',
      (WidgetTester tester) async {
        final Document document = Document.create('abcdefghij');
        addTearDown(document.dispose);
        const OverflowingLineStyle style = OverflowingLineStyle(
          background: Color(0xFF007ACC),
          foreground: Color(0xFFFFFFFF),
          border: Color(0xFF00FF00),
          hoverBackground: Color(0xFF0062A3),
        );
        Future<void> pump({required bool withStyle}) async {
          await tester.pumpWidget(
            _host(
              EditorViewport(
                document: document,
                metrics: _metrics,
                textStyle: _textStyle,
                stopRenderingLineAfter: 4,
                overflowStyle: withStyle ? style : null,
                hoveredOverflowRow: null,
              ),
              height: 60,
            ),
          );
          await tester.pump();
        }

        await pump(withStyle: false);
        final double plainWidth = _renderRow(tester, 1).size.width;

        await pump(withStyle: true);
        final EditorLineWidget rowWidget = _row(tester, 1);
        final RenderEditorLine render = _renderRow(tester, 1);
        expect(rowWidget.line.text, 'abcdShow more (6 chars)');

        // `.mtkoverflow` span: button background/foreground, 1px contrast
        // border, radius 2, padding 4.
        final SyntaxSpan suffix = rowWidget.line.spans.last;
        expect(suffix.start, 4);
        expect(suffix.end, rowWidget.line.text.length);
        expect(suffix.foreground, 0xFFFFFFFF);
        expect(suffix.background, 0xFF007ACC);
        expect(suffix.borderColor, 0xFF00FF00);
        expect(suffix.borderWidth, kOverflowingLineBorderWidth);
        expect(suffix.borderWidth, 1);
        expect(suffix.borderRadiusTopLeft, kOverflowingLineBorderRadius);
        expect(suffix.borderRadiusTopRight, kOverflowingLineBorderRadius);
        expect(suffix.borderRadiusBottomRight, kOverflowingLineBorderRadius);
        expect(suffix.borderRadiusBottomLeft, kOverflowingLineBorderRadius);
        expect(suffix.borderRadiusTopLeft, 2);
        expect(suffix.paddingTop, kOverflowingLinePadding);
        expect(suffix.paddingRight, kOverflowingLinePadding);
        expect(suffix.paddingBottom, kOverflowingLinePadding);
        expect(suffix.paddingLeft, kOverflowingLinePadding);
        expect(suffix.paddingLeft, 4);
        expect(suffix.isUnderline, isFalse);

        // The padding + border box is painted behind the suffix glyphs and
        // widens the row by padding+border on both sides (CSS content-box).
        final List<EditorLineSpanBox> boxes = render.debugBoxDecorations;
        expect(boxes, hasLength(1));
        final EditorLineSpanBox box = boxes.single;
        expect(box.color, const Color(0xFF007ACC));
        expect(box.borderColor, const Color(0xFF00FF00));
        expect(box.borderWidth, 1);
        expect(box.borderRadius, BorderRadius.circular(2));
        expect(render.size.width - plainWidth, closeTo(2 * (4 + 1), 0.001));
        final double suffixStart = render.localOffsetOfColumn(5);
        expect(box.rect.left, closeTo(suffixStart - 5, 0.001));
        expect(
          box.rect.right,
          closeTo(
            render.localOffsetOfColumn(rowWidget.line.text.length + 1),
            0.001,
          ),
        );
      },
    );

    testWidgets(
      'hoveredOverflowRow switches the background and underlines the suffix',
      (WidgetTester tester) async {
        final Document document = Document.create('abcdefghij');
        addTearDown(document.dispose);
        const OverflowingLineStyle style = OverflowingLineStyle(
          background: Color(0xFF007ACC),
          foreground: Color(0xFFFFFFFF),
          border: Color(0xFF00FF00),
          hoverBackground: Color(0xFF0062A3),
        );
        Future<void> pump({int? hoveredRow}) async {
          await tester.pumpWidget(
            _host(
              EditorViewport(
                document: document,
                metrics: _metrics,
                textStyle: _textStyle,
                stopRenderingLineAfter: 4,
                overflowStyle: style,
                hoveredOverflowRow: hoveredRow,
              ),
              height: 60,
            ),
          );
          await tester.pump();
        }

        await pump(hoveredRow: null);
        expect(_row(tester, 1).line.spans.last.background, 0xFF007ACC);
        expect(
          _renderRow(tester, 1).debugBoxDecorations.single.color,
          const Color(0xFF007ACC),
        );

        await pump(hoveredRow: 1);
        final SyntaxSpan hovered = _row(tester, 1).line.spans.last;
        // `.mtkoverflow:hover` background + the port's underline affordance.
        expect(hovered.background, 0xFF0062A3);
        expect(hovered.isUnderline, isTrue);
        expect(hovered.cursor, 'pointer');
        expect(
          _renderRow(tester, 1).debugBoxDecorations.single.color,
          const Color(0xFF0062A3),
        );
      },
    );
  });

  group('MonacoEditorView read-only hover', () {
    final String longLine = List<String>.filled(200, 'x').join();

    testWidgets(
      'pointer over the suffix highlights background + underline with a pointer cursor',
      (WidgetTester tester) async {
        final MonacoEditorController controller = _controller(
          text: '$longLine\nshort',
        );
        addTearDown(controller.dispose);
        await _pumpView(
          tester,
          controller,
          colors: _colors(
            buttonBackground: const Color(0xFF007ACC),
            buttonForeground: const Color(0xFFFFFFFF),
            buttonHoverBackground: const Color(0xFF0062A3),
            buttonBorder: const Color(0xFF00FF00),
          ),
        );

        final EditorLineWidget rowWidget = _row(tester, 1);
        final RenderEditorLine render = _renderRow(tester, 1);
        expect(
          rowWidget.line.text,
          '${longLine.substring(0, 4)}Show more (196 chars)',
        );
        final SyntaxSpan suffix = rowWidget.line.spans.last;
        expect(suffix.foreground, 0xFFFFFFFF);
        expect(suffix.background, 0xFF007ACC);
        expect(suffix.borderColor, 0xFF00FF00);
        expect(suffix.borderWidth, 1);
        expect(suffix.isUnderline, isFalse);
        expect(
          render.debugBoxDecorations.single.color,
          const Color(0xFF007ACC),
        );
        expect(_contentCursor(tester), SystemMouseCursors.text);

        final Offset rowOrigin = tester.getTopLeft(find.byWidget(rowWidget));
        final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          pointer.hover(
            rowOrigin +
                Offset(
                  render.localOffsetOfColumn(5) + 4,
                  _metrics.lineHeight / 2,
                ),
          ),
        );
        await tester.pump();

        // `.mtkoverflow:hover` background + underline + cursor: pointer.
        final SyntaxSpan hovered = _row(tester, 1).line.spans.last;
        expect(hovered.background, 0xFF0062A3);
        expect(hovered.isUnderline, isTrue);
        expect(hovered.cursor, 'pointer');
        expect(
          _renderRow(tester, 1).debugBoxDecorations.single.color,
          const Color(0xFF0062A3),
        );
        expect(_contentCursor(tester), SystemMouseCursors.click);

        // Leaving the suffix (back over the truncated text) restores the base
        // state and the editor cursor.
        await tester.sendEventToBinding(
          pointer.hover(
            rowOrigin +
                Offset(render.localOffsetOfColumn(2), _metrics.lineHeight / 2),
          ),
        );
        await tester.pump();
        expect(_row(tester, 1).line.spans.last.background, 0xFF007ACC);
        expect(_row(tester, 1).line.spans.last.isUnderline, isFalse);
        expect(_contentCursor(tester), SystemMouseCursors.text);
      },
    );

    testWidgets(
      'CSS undefined-variable fallbacks: editor background/foreground, currentColor border',
      (WidgetTester tester) async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        await _pumpView(
          tester,
          controller,
          colors: _colors(
            background: const Color(0xFF102030),
            foreground: const Color(0xFFE0E0E0),
          ),
        );
        final SyntaxSpan suffix = _row(tester, 1).line.spans.last;
        // button.background -> editor background, button.foreground -> editor
        // foreground, contrastBorder -> currentColor (button foreground),
        // button.hoverBackground -> base background.
        expect(suffix.background, 0xFF102030);
        expect(suffix.foreground, 0xFFE0E0E0);
        expect(suffix.borderColor, 0xFFE0E0E0);
        expect(suffix.borderWidth, 1);

        final Offset rowOrigin = tester.getTopLeft(
          find.byWidget(_row(tester, 1)),
        );
        final RenderEditorLine render = _renderRow(tester, 1);
        final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          pointer.hover(
            rowOrigin +
                Offset(render.localOffsetOfColumn(5), _metrics.lineHeight / 2),
          ),
        );
        await tester.pump();
        expect(_row(tester, 1).line.spans.last.background, 0xFF102030);
        expect(_row(tester, 1).line.spans.last.isUnderline, isTrue);
      },
    );

    testWidgets(
      'CSS fallbacks keep an explicit button.foreground as the currentColor border',
      (WidgetTester tester) async {
        final MonacoEditorController controller = _controller();
        addTearDown(controller.dispose);
        await _pumpView(
          tester,
          controller,
          colors: _colors(
            background: const Color(0xFF102030),
            foreground: const Color(0xFFE0E0E0),
            buttonForeground: const Color(0xFFFF0000),
          ),
        );
        final SyntaxSpan suffix = _row(tester, 1).line.spans.last;
        expect(suffix.foreground, 0xFFFF0000);
        expect(suffix.background, 0xFF102030);
        expect(suffix.borderColor, 0xFFFF0000);
      },
    );

    testWidgets('hover on a wrapped line only targets the last row suffix', (
      WidgetTester tester,
    ) async {
      // `aaaa bbbb cccc dddd eeee ffff gggg hhhh` wraps at column 20 into two
      // rows (break on the space), matching `monaco_editor_view_truncation_test`.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'aaaa bbbb cccc dddd eeee ffff gggg hhhh',
        options: MonacoEditorOptions(
          extraOptions: const <String, Object?>{'stopRenderingLineAfter': 10},
        ),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            document: controller.model,
            controller: controller,
            metrics: _metrics,
            textStyle: _textStyle,
            colors: _colors(
              buttonBackground: const Color(0xFF007ACC),
              buttonForeground: const Color(0xFFFFFFFF),
              buttonHoverBackground: const Color(0xFF0062A3),
            ),
            viewModel: ViewModel(TextModel.wrap(controller.model))
              ..setWrapColumn(20),
            selection: Range(1, 1, 1, 1),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final List<EditorLineWidget> rows = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .toList();
      expect(rows, hasLength(2));
      expect(rows.first.line.text.contains('Show more'), isFalse);
      expect(rows.last.line.text.contains('Show more'), isTrue);

      final Offset firstOrigin = tester.getTopLeft(find.byWidget(rows.first));
      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      // Hovering the first (continuation-less) row must not highlight anything.
      await tester.sendEventToBinding(
        pointer.hover(firstOrigin + const Offset(4, 10)),
      );
      await tester.pump();
      expect(
        tester
            .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
            .last
            .line
            .spans
            .last
            .background,
        0xFF007ACC,
      );

      // Hovering the last row's suffix switches to button.hoverBackground.
      final List<EditorLineWidget> rebuilt = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .toList();
      final EditorLineWidget lastRow = rebuilt.last;
      final RenderEditorLine lastRender = tester.renderObject<RenderEditorLine>(
        find.byWidget(lastRow),
      );
      final Offset lastOrigin = tester.getTopLeft(find.byWidget(lastRow));
      // The suffix starts right after the row's 10 rendered characters (the
      // wrapped row is truncated at `stopRenderingLineAfter`).
      final int suffixStart = lastRow.line.text.indexOf('Show more');
      await tester.sendEventToBinding(
        pointer.hover(
          lastOrigin +
              Offset(lastRender.localOffsetOfColumn(suffixStart + 1) + 4, 10),
        ),
      );
      await tester.pump();
      expect(
        tester
            .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
            .last
            .line
            .spans
            .last
            .background,
        0xFF0062A3,
      );
    });
  });
}
