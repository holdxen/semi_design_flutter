// Upstream-derived tests for the row renderer consuming an inlay hint's
// resolved `CssProperties` (wave151 model layer -> wave152 view layer).
//
// Reference (`bfbf12b35b9`):
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts`
//    `_updateHintsDecorators`: per label part `cssProperties =
//    { fontSize, fontFamily: var(--code-editorInlayHintsFontFamily) + fallback,
//    verticalAlign, unicodeBidi }`, plus `textEdits -> cursor: default`,
//    active link `textDecoration: underline` (+ `cursor: pointer` and
//    `editorLink.activeForeground` with the trigger modifier) and the
//    `editor.inlayHints.padding` box (`padding` / `borderRadius`);
//  * `inlayHintsController.ts:565-566` (`widthInPixels = (fontSize / 3) | 0`,
//    `widthInEm = widthInPixels / editorFontSize`) and
//    `monospaceLineBreaksComputer.ts:421/452` (box width
//    `widthInEm * fontInfo.fontSize` px), measured on the host canvas
//    (`measureText`) rather than a fixed character width;
//  * `editorLine.ts` / `viewLine.ts` span styling is DOM/CSS upstream; this
//    port maps the values onto `SyntaxSpan` fields → `TextStyle` / placeholder
//    advance / painted rounded box.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inlay_hints_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart'
    show SyntaxSpan;
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart'
    show MonacoCommand;
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/line_injected_text.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const TextStyle _textStyle = TextStyle(fontSize: 14, fontFamily: 'monospace');

/// `_getLayoutInfo` with `editor.inlayHints.padding` on: `fontSize: 12px`,
/// `fontFamily: options.fontFamily || editor.fontFamily` → `Fira Code`.
const InlayHintLayoutInfo _paddedLayout = InlayHintLayoutInfo(
  fontSize: 12,
  fontFamily: 'Fira Code',
  padding: true,
  isUniform: false,
  editorFontSize: 14,
  editorFontFamily: 'monospace',
);

/// `editor.inlayHints.padding` on with the editor font unchanged (fontSize 14,
/// monospace): isolates the CSS box/placeholder advance from font metrics.
const InlayHintLayoutInfo _paddingOnlyLayout = InlayHintLayoutInfo(
  fontSize: 14,
  fontFamily: 'monospace',
  padding: true,
  isUniform: false,
  editorFontSize: 14,
  editorFontFamily: 'monospace',
);

/// Uniform (padding-off) layout: the editor font and baseline alignment.
const InlayHintLayoutInfo _uniformLayout = InlayHintLayoutInfo(
  fontSize: 14,
  fontFamily: 'monospace',
  padding: false,
  isUniform: true,
  editorFontSize: 14,
  editorFontFamily: 'monospace',
);

class _NullProvider implements InlayHintProvider {
  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => const <MonacoInlayHint>[];
}

InlayHintItem _afterHint({
  String label = ': int',
  List<InlayHintLabelPart>? labelParts,
  bool paddingLeft = true,
  bool paddingRight = true,
  List<MonacoTextEdit> textEdits = const <MonacoTextEdit>[],
  InlayHintKind kind = InlayHintKind.other,
}) => InlayHintItem(
  MonacoInlayHint(
    position: const Position(1, 4),
    label: label,
    labelParts: labelParts,
    kind: kind,
    paddingLeft: paddingLeft,
    paddingRight: paddingRight,
    textEdits: textEdits,
  ),
  InlayHintAnchor(Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
  _NullProvider(),
);

Document _doc(String text) => Document.create(text);

Widget _looseHost(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(alignment: Alignment.topLeft, child: child),
);

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, height: 240, child: child),
    ),
  ),
);

EditorLineWidget _firstRow(WidgetTester tester) => tester
    .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
    .firstWhere((EditorLineWidget row) => row.line.lineNumber == 1);

RenderEditorLine _rowRender(WidgetTester tester) =>
    tester.renderObject<RenderEditorLine>(find.byWidget(_firstRow(tester)));

({Color? foreground, Color? background}) _hintColors(LineInjectedText run) =>
    (foreground: const Color(0xFF112233), background: const Color(0x44112233));

Future<void> _pumpViewport(
  WidgetTester tester,
  Document doc,
  InlayHintsInjectionLayer layer, {
  InlayHintCssProperties? Function(LineInjectedText run)? cssProperties,
  ({Color? foreground, Color? background}) Function(LineInjectedText run)?
      colors =
      _hintColors,
  EditorLineMetrics metrics = _metrics,
  TextStyle textStyle = _textStyle,
  ValueChanged<double>? onContentWidthMeasured,
}) async {
  await tester.pumpWidget(
    _host(
      EditorViewport(
        document: doc,
        metrics: metrics,
        textStyle: textStyle,
        injectedDisplayText: layer.displayTextForLine,
        injectedTextColors: colors,
        injectedTextCssProperties: cssProperties,
        onContentWidthMeasured: onContentWidthMeasured,
      ),
    ),
  );
  await tester.pump();
}

SyntaxSpan _labelSpan(WidgetTester tester, String label) {
  final EditorLineWidget row = _firstRow(tester);
  return row.line.spans.firstWhere(
    (SyntaxSpan span) => row.line.text.substring(span.start, span.end) == label,
  );
}

TextSpan _textSpanFor(WidgetTester tester, String text) {
  final TextSpan root = _rowRender(tester).debugTextSpan;
  return root.children!.whereType<TextSpan>().firstWhere(
    (TextSpan span) => span.text == text,
  );
}

void main() {
  group('InlayHintCssProperties → injected label span', () {
    testWidgets(
      'font size/family/fallback, padding box and radius reach the span, '
      'the TextStyle and the placeholder advance',
      (WidgetTester tester) async {
        final Document doc = _doc('var x');
        addTearDown(doc.dispose);
        final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
          document: doc,
        );
        layer.update(<InlayHintItem>[_afterHint()], layout: _paddingOnlyLayout);

        // First without CSS properties: the fallback that existed before.
        await _pumpViewport(tester, doc, layer);
        final double widthWithoutCss = _rowRender(tester).size.width;

        await _pumpViewport(
          tester,
          doc,
          layer,
          cssProperties: layer.cssPropertiesForRun,
        );

        final EditorLineWidget row = _firstRow(tester);
        expect(row.line.text, 'var :\u00a0int  x');

        // `labelPartCssProperties`: fontSize 14 → quarter 3, pad 3,
        // padding '1px 3px', borderRadius '3px'.
        final SyntaxSpan label = _labelSpan(tester, ':\u00a0int');
        expect(label.start, 4);
        expect(label.end, 9);
        expect(label.foreground, 0xFF112233);
        expect(label.background, 0x44112233);
        expect(label.fontSize, 14);
        expect(label.fontFamily, 'monospace');
        expect(label.fontFamilyFallback, editorDefaultFontFamilyFallback());
        expect(label.textDecoration, isNull);
        expect(label.cursor, isNull);
        expect(label.paddingTop, 1);
        expect(label.paddingRight, 3);
        expect(label.paddingBottom, 1);
        expect(label.paddingLeft, 3);
        expect(label.borderRadiusTopLeft, 3);
        expect(label.borderRadiusTopRight, 3);
        expect(label.borderRadiusBottomRight, 3);
        expect(label.borderRadiusBottomLeft, 3);

        // `_buildTextSpan`: per-span TextStyle (the CSS background is painted
        // as a rounded box, so the square TextStyle background is suppressed).
        final TextSpan labelText = _textSpanFor(tester, ':\u00a0int');
        expect(labelText.style!.fontSize, 14);
        expect(labelText.style!.fontFamily, 'monospace');
        expect(
          labelText.style!.fontFamilyFallback,
          editorDefaultFontFamilyFallback(),
        );
        expect(labelText.style!.color, const Color(0xFF112233));
        expect(labelText.style!.backgroundColor, isNull);
        expect(labelText.style!.decoration, TextDecoration.none);

        // Horizontal padding is an exact placeholder advance: two `WidgetSpan`s
        // (left/right), and the row is 6px wider than the same row without CSS.
        final List<WidgetSpan> placeholders = _rowRender(tester)
            .debugTextSpan
            .children!
            .whereType<WidgetSpan>()
            .toList(growable: false);
        expect(placeholders, hasLength(2));
        expect(
          _rowRender(tester).size.width - widthWithoutCss,
          closeTo(6, 0.001),
        );

        // The painted box covers the label glyph box plus its 3px/1px padding
        // with the 3px corner radius and the host-resolved background colour.
        final List<EditorLineSpanBox> boxes = _rowRender(tester)
            .debugBoxDecorations;
        expect(boxes, hasLength(1));
        final EditorLineSpanBox box = boxes.single;
        expect(box.color, const Color(0x44112233));
        expect(box.borderRadius, BorderRadius.all(Radius.circular(3)));
        expect(
          box.rect.left,
          closeTo(_rowRender(tester).localOffsetOfColumn(5) - 3, 0.001),
        );
        expect(
          box.rect.right,
          closeTo(_rowRender(tester).localOffsetOfColumn(10), 0.001),
        );
        // Label glyph box = 5 chars (':', NBSP, 'i','n','t') at the measured
        // space advance in this row's font.
        final double charWidth = measureTextWithStyle(_textStyle, 'm');
        expect(box.rect.width, closeTo(5 * charWidth + 6, 0.001));

        // Caret mapping is in shaped-paragraph coordinates: a column after the
        // padded label lands after its horizontal padding and round-trips.
        final double afterLabel = _rowRender(tester).localOffsetOfColumn(10);
        expect(_rowRender(tester).columnAtLocalOffset(afterLabel), 10);
        expect(
          _rowRender(tester).localOffsetOfColumn(5),
          closeTo(4 * charWidth + 3, 0.001),
        );
      },
    );

    testWidgets('multi-part padding maps first / middle / last corners', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc('var x');
      addTearDown(doc.dispose);
      final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
        document: doc,
      );
      layer.update(<InlayHintItem>[
        _afterHint(
          label: 'abc',
          labelParts: const <InlayHintLabelPart>[
            InlayHintLabelPart(label: 'a'),
            InlayHintLabelPart(label: 'b'),
            InlayHintLabelPart(label: 'c'),
          ],
        ),
      ], layout: _paddedLayout);

      await _pumpViewport(
        tester,
        doc,
        layer,
        cssProperties: layer.cssPropertiesForRun,
      );
      expect(_firstRow(tester).line.text, 'var abc  x');

      // First part: `padding: 1px 0 1px 3px`, `borderRadius: 3px 0 0 3px`.
      final SyntaxSpan first = _labelSpan(tester, 'a');
      expect(first.paddingTop, 1);
      expect(first.paddingRight, 0);
      expect(first.paddingBottom, 1);
      expect(first.paddingLeft, 3);
      expect(first.borderRadiusTopLeft, 3);
      expect(first.borderRadiusTopRight, 0);
      expect(first.borderRadiusBottomRight, 0);
      expect(first.borderRadiusBottomLeft, 3);

      // Middle part: `padding: 1px 0 1px 0`, no radius.
      final SyntaxSpan middle = _labelSpan(tester, 'b');
      expect(middle.paddingTop, 1);
      expect(middle.paddingRight, 0);
      expect(middle.paddingBottom, 1);
      expect(middle.paddingLeft, 0);
      expect(middle.borderRadiusTopLeft, 0);
      expect(middle.borderRadiusTopRight, 0);
      expect(middle.borderRadiusBottomRight, 0);
      expect(middle.borderRadiusBottomLeft, 0);

      // Last part: `padding: 1px 3px 1px 0`, `borderRadius: 0 3px 3px 0`.
      final SyntaxSpan last = _labelSpan(tester, 'c');
      expect(last.paddingTop, 1);
      expect(last.paddingRight, 3);
      expect(last.paddingBottom, 1);
      expect(last.paddingLeft, 0);
      expect(last.borderRadiusTopLeft, 0);
      expect(last.borderRadiusTopRight, 3);
      expect(last.borderRadiusBottomRight, 3);
      expect(last.borderRadiusBottomLeft, 0);

      // Only the outer edges need horizontal placeholder advance (left of the
      // first part, right of the last); the middle part has none.
      final List<WidgetSpan> placeholders = _rowRender(tester)
          .debugTextSpan
          .children!
          .whereType<WidgetSpan>()
          .toList(growable: false);
      expect(placeholders, hasLength(2));

      // Three chips, each with its own corners.
      final List<EditorLineSpanBox> boxes = _rowRender(tester)
          .debugBoxDecorations;
      expect(boxes, hasLength(3));
      expect(
        boxes[0].borderRadius,
        const BorderRadius.only(
          topLeft: Radius.circular(3),
          bottomLeft: Radius.circular(3),
        ),
      );
      expect(
        boxes[2].borderRadius,
        const BorderRadius.only(
          topRight: Radius.circular(3),
          bottomRight: Radius.circular(3),
        ),
      );
    });

    testWidgets(
      'non-uniform hint font falls back to middle alignment metadata',
      (WidgetTester tester) async {
        // The CSS box / TextStyle fields are what the renderer can represent;
        // verticalAlign ('middle' vs 'baseline') and unicodeBidi ('isolate')
        // stay metadata on InlayHintCssProperties: Flutter has no per-span
        // `vertical-align` baseline shift and `TextSpan` has no `unicode-bidi:
        // isolate` switch (direction is paragraph-level, and injecting Unicode
        // isolate controls would change text offsets / caret mapping).
        final Document doc = _doc('var x');
        addTearDown(doc.dispose);
        final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
          fontSize: 10,
          fontFamily: 'Fira Code',
          editorFontSize: 14,
          editorFontFamily: 'monospace',
        );
        final InlayHintCssProperties css = layout.labelPartCssProperties(
          item: _afterHint(),
          partIndex: 0,
          isFirst: true,
          isLastOrTooLong: true,
        );
        expect(css.verticalAlign, 'middle');
        expect(css.unicodeBidi, 'isolate');
        final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
          document: doc,
        );
        layer.update(<InlayHintItem>[_afterHint()], layout: layout);
        await _pumpViewport(
          tester,
          doc,
          layer,
          cssProperties: layer.cssPropertiesForRun,
        );
        final SyntaxSpan label = _labelSpan(tester, ':\u00a0int');
        expect(label.fontSize, 10);
        expect(label.fontFamily, 'Fira Code');
        expect(label.hasPaddingBox, isFalse);
        expect(_rowRender(tester).debugBoxDecorations, isEmpty);
        final TextSpan labelText = _textSpanFor(tester, ':\u00a0int');
        expect(labelText.style!.fontSize, 10);
        expect(labelText.style!.fontFamily, 'Fira Code');
        // Without a padding box the background stays the TextStyle background.
        expect(labelText.style!.backgroundColor, const Color(0x44112233));
      },
    );
  });

  group('active link underline / cursor', () {
    testWidgets('active link with trigger gets underline + pointer cursor', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc('var x');
      addTearDown(doc.dispose);
      final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
        document: doc,
      );
      final InlayHintItem item = _afterHint(
        label: 'more',
        paddingLeft: false,
        paddingRight: false,
        labelParts: const <InlayHintLabelPart>[
          InlayHintLabelPart(
            label: 'more',
            command: MonacoCommand(id: 'test.cmd', title: 'Test'),
          ),
        ],
      );
      layer.update(
        <InlayHintItem>[item],
        layout: _uniformLayout,
        activePart: RenderedInlayHintLabelPart(item, 0),
        hasTriggerModifier: true,
      );

      await _pumpViewport(
        tester,
        doc,
        layer,
        cssProperties: layer.cssPropertiesForRun,
        // Host colour resolution may read the run's CSS: trigger-active links
        // take `editorLink.activeForeground`.
        colors: (LineInjectedText run) {
          final InlayHintCssProperties? css = layer.cssPropertiesForRun(run);
          return (
            foreground: css?.hasTriggerModifier == true
                ? const Color(0xFF0000FF)
                : const Color(0xFF808080),
            background: null,
          );
        },
      );

      expect(_firstRow(tester).line.text, 'varmore x');
      final SyntaxSpan label = _labelSpan(tester, 'more');
      expect(label.textDecoration, 'underline');
      expect(label.cursor, 'pointer');
      expect(label.foreground, 0xFF0000FF);
      expect(label.fontSize, 14);
      expect(label.fontFamily, 'monospace');
      expect(label.paddingTop, 0);
      expect(label.paddingLeft, 0);
      expect(label.hasPaddingBox, isFalse);

      final TextSpan labelText = _textSpanFor(tester, 'more');
      expect(labelText.style!.decoration, TextDecoration.underline);
      expect(labelText.style!.color, const Color(0xFF0000FF));
    });

    testWidgets('a hovered link without the trigger keeps underline only', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc('var x');
      addTearDown(doc.dispose);
      final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
        document: doc,
      );
      final InlayHintItem item = _afterHint(
        label: 'more',
        paddingLeft: false,
        paddingRight: false,
        labelParts: const <InlayHintLabelPart>[
          InlayHintLabelPart(
            label: 'more',
            command: MonacoCommand(id: 'c', title: 'C'),
          ),
        ],
      );
      layer.update(
        <InlayHintItem>[item],
        layout: _uniformLayout,
        activePart: RenderedInlayHintLabelPart(item, 0),
      );
      await _pumpViewport(
        tester,
        doc,
        layer,
        cssProperties: layer.cssPropertiesForRun,
      );
      final SyntaxSpan label = _labelSpan(tester, 'more');
      expect(label.textDecoration, 'underline');
      expect(label.cursor, isNull);
      expect(
        label.foreground,
        0xFF112233,
        reason: 'not the active-link colour',
      );
      expect(
        _textSpanFor(tester, 'more').style!.decoration,
        TextDecoration.underline,
      );
    });

    testWidgets(
      'a hint with text edits carries cursor: default, no underline',
      (WidgetTester tester) async {
        final Document doc = _doc('var x');
        addTearDown(doc.dispose);
        final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
          document: doc,
        );
        layer.update(<InlayHintItem>[
          _afterHint(
            label: 'more',
            paddingLeft: false,
            paddingRight: false,
            textEdits: <MonacoTextEdit>[
              MonacoTextEdit(range: Range(1, 5, 1, 6), newText: 'y'),
            ],
          ),
        ], layout: _uniformLayout);
        await _pumpViewport(
          tester,
          doc,
          layer,
          cssProperties: layer.cssPropertiesForRun,
        );
        final SyntaxSpan label = _labelSpan(tester, 'more');
        expect(label.cursor, 'default');
        expect(label.textDecoration, isNull);
        expect(
          _textSpanFor(tester, 'more').style!.decoration,
          TextDecoration.none,
        );
      },
    );
  });

  group('measured widthInEm → padding cells', () {
    testWidgets(
      'the row uses the host text measurement of " " instead of charWidth',
      (WidgetTester tester) async {
        // Upstream: widthInPixels = (30 / 3) | 0 = 10px, widthInEm = 10 / 40.
        // The host measures ' ' with the row font (TextPainter → Ahem in the
        // test binding: 40px). 10 / 40 → 1 measured cell, vs 10 / charWidth(8)
        // → 2 from the old fixed fallback.
        final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
          fontSize: 30,
          editorFontSize: 40,
          editorFontFamily: 'monospace',
        );
        expect(layout.whitespaceWidthInPixels, 10);
        final double space = measureSpaceWidthForStyle(_largeStyle);
        expect(space, greaterThan(0));
        final int measuredCells = (10 / space).ceil();
        final int fallbackCells = (10 / 8).ceil();
        expect(
          measuredCells,
          isNot(fallbackCells),
          reason: 'the fixture must distinguish measureText from charWidth',
        );

        final Document doc = _doc('var x');
        addTearDown(doc.dispose);
        final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
          document: doc,
        );
        layer.update(<InlayHintItem>[_afterHint()], layout: layout);

        await _pumpViewport(
          tester,
          doc,
          layer,
          metrics: _largeMetrics,
          textStyle: _largeStyle,
        );
        final EditorLineWidget row = _firstRow(tester);
        expect(
          row.line.text,
          'var${' ' * measuredCells}:\u00a0int${' ' * measuredCells} x',
          reason:
              'the padding widthInEm is materialised with the measured '
              'space advance, not the fixed charWidth',
        );
        expect(row.line.text.length, 10 + 2 * measuredCells);
        expect(
          row.line.text.length,
          lessThan(10 + 2 * fallbackCells),
          reason: 'measured space is narrower than charWidth 8 here',
        );
      },
    );
  });

  group('SyntaxSpan per-span typography', () {
    testWidgets('fontWeight/fontSize/fontFamily/fallback/decoration/background '
        'map to the span TextStyle', (WidgetTester tester) async {
      const TextStyle base = TextStyle(
        fontSize: 14,
        fontFamily: 'monospace',
        color: Color(0xFF000000),
      );
      await tester.pumpWidget(
        _host(
          const EditorLineWidget(
            line: EditorLine(
              lineNumber: 1,
              text: 'ab',
              spans: <SyntaxSpan>[
                SyntaxSpan(
                  start: 0,
                  end: 2,
                  foreground: 0xFF112233,
                  background: 0x44AABBCC,
                  fontStyle: 1 | 4,
                  fontSize: 18,
                  fontFamily: 'Fira Code',
                  fontFamilyFallback: <String>['Droid Sans Mono', 'monospace'],
                  fontWeight: 600,
                  textDecoration: 'line-through',
                ),
              ],
            ),
            style: base,
            lineHeight: 24,
          ),
        ),
      );
      await tester.pump();

      final RenderEditorLine render = tester.renderObject<RenderEditorLine>(
        find.byType(EditorLineWidget),
      );
      final TextSpan span = render.debugTextSpan.children!.first as TextSpan;
      expect(span.style!.fontSize, 18);
      expect(span.style!.fontFamily, 'Fira Code');
      expect(span.style!.fontFamilyFallback, const <String>[
        'Droid Sans Mono',
        'monospace',
      ]);
      expect(span.style!.fontWeight, FontWeight.w600);
      expect(span.style!.fontStyle, FontStyle.italic);
      expect(
        span.style!.decoration,
        TextDecoration.combine(<TextDecoration>[
          TextDecoration.underline,
          TextDecoration.lineThrough,
        ]),
      );
      expect(span.style!.backgroundColor, const Color(0x44AABBCC));
      expect(span.style!.color, const Color(0xFF112233));
      // No CSS padding on this span: no placeholders / painted boxes.
      expect(render.debugTextSpan.children!.whereType<WidgetSpan>(), isEmpty);
      expect(render.debugBoxDecorations, isEmpty);
    });

    testWidgets(
      'a fontSize/padding-only span change relayouts (width follows the span)',
      (WidgetTester tester) async {
        Future<void> pump(SyntaxSpan span) => tester.pumpWidget(
          _looseHost(
            EditorLineWidget(
              line: EditorLine(
                lineNumber: 1,
                text: 'ab',
                spans: <SyntaxSpan>[span],
              ),
              style: _textStyle,
              lineHeight: 20,
            ),
          ),
        );
        await pump(const SyntaxSpan(start: 0, end: 2, foreground: 0xFF000000));
        final RenderEditorLine render = tester.renderObject<RenderEditorLine>(
          find.byType(EditorLineWidget),
        );
        final double baseWidth = render.size.width;
        expect(
          baseWidth,
          closeTo(2 * measureTextWithStyle(_textStyle, 'a'), 0.001),
        );

        // Same text and colour, only the span's font size changed: the row
        // must reshape, not merely repaint.
        await pump(
          const SyntaxSpan(
            start: 0,
            end: 2,
            foreground: 0xFF000000,
            fontSize: 28,
          ),
        );
        final double larger = render.size.width;
        expect(
          larger,
          closeTo(
            2 *
                measureTextWithStyle(
                  const TextStyle(fontSize: 28, fontFamily: 'monospace'),
                  'a',
                ),
            0.001,
          ),
        );
        expect(larger, greaterThan(baseWidth));

        // Adding a CSS padding box changes the advance without a text change.
        await pump(
          const SyntaxSpan(
            start: 0,
            end: 2,
            foreground: 0xFF000000,
            background: 0x44AABBCC,
            paddingLeft: 4,
            paddingRight: 4,
          ),
        );
        expect(render.size.width, closeTo(baseWidth + 8, 0.001));
        expect(render.debugBoxDecorations, hasLength(1));
      },
    );

    test('SyntaxSpan equality and copy helpers keep every CSS field', () {
      const SyntaxSpan span = SyntaxSpan(
        start: 2,
        end: 5,
        foreground: 0xFF112233,
        background: 0x44AABBCC,
        fontStyle: 1 | 2 | 4 | 8,
        fontSize: 12,
        fontFamily: 'Fira Code',
        fontFamilyFallback: <String>['monospace'],
        fontWeight: 600,
        textDecoration: 'underline',
        cursor: 'pointer',
        paddingTop: 1,
        paddingRight: 3,
        paddingBottom: 1,
        paddingLeft: 3,
        borderRadiusTopLeft: 3,
        borderRadiusTopRight: 0,
        borderRadiusBottomRight: 0,
        borderRadiusBottomLeft: 3,
      );
      expect(span == span.withOffsets(2, 5), isTrue);
      expect(span.hashCode, span.withOffsets(2, 5).hashCode);
      expect(span == span.withForeground(0xFF112233), isTrue);

      final SyntaxSpan moved = span.withOffsets(4, 7);
      expect(moved.start, 4);
      expect(moved.end, 7);
      expect(moved.fontSize, 12);
      expect(moved.fontFamily, 'Fira Code');
      expect(moved.fontFamilyFallback, <String>['monospace']);
      expect(moved.fontWeight, 600);
      expect(moved.textDecoration, 'underline');
      expect(moved.cursor, 'pointer');
      expect(moved.paddingLeft, 3);
      expect(moved.paddingRight, 3);
      expect(moved.borderRadiusTopLeft, 3);
      expect(moved.borderRadiusBottomLeft, 3);
      expect(moved.sameStyle(span), isTrue);

      final SyntaxSpan recoloured = span.withForeground(0xFF445566);
      expect(recoloured.foreground, 0xFF445566);
      expect(recoloured.background, span.background);
      expect(recoloured.paddingLeft, 3);
      expect(recoloured.fontSize, 12);
      expect(recoloured.sameStyle(span), isFalse);

      // A changed per-span style makes the spans unequal (the row relayouts).
      expect(span == span.withForeground(0xFF445566), isFalse);
      const SyntaxSpan differentFont = SyntaxSpan(
        start: 2,
        end: 5,
        foreground: 0xFF112233,
        fontSize: 13,
      );
      expect(span == differentFont, isFalse);
    });
  });

  group('MonacoEditorView mirror', () {
    testWidgets('forwards injectedTextCssProperties to the viewport and '
        'renders the styled label', (WidgetTester tester) async {
      final Document doc = _doc('var x');
      addTearDown(doc.dispose);
      final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
        document: doc,
      );
      layer.update(<InlayHintItem>[_afterHint()], layout: _paddedLayout);

      final InlayHintCssProperties? Function(LineInjectedText run) cssCallback =
          layer.cssPropertiesForRun;
      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            document: doc,
            metrics: _metrics,
            textStyle: _textStyle,
            colors: EditorLayerPalettes.light,
            showScrollbars: false,
            injectedTextColors: _hintColors,
            injectedTextCssProperties: cssCallback,
          ),
        ),
      );
      await tester.pump();

      final EditorViewport viewport = tester.widget<EditorViewport>(
        find.byType(EditorViewport),
      );
      expect(viewport.injectedTextCssProperties, same(cssCallback));

      final EditorLineWidget row = _firstRow(tester);
      expect(row.line.text, 'var :\u00a0int  x');
      final SyntaxSpan label = _labelSpan(tester, ':\u00a0int');
      expect(label.fontSize, 12);
      expect(label.fontFamily, 'Fira Code');
      expect(label.paddingLeft, 3);
      expect(label.borderRadiusTopLeft, 3);

      // The rendered row owns the padding box/placeholder advance too.
      final RenderEditorLine render = _rowRender(tester);
      expect(render.debugBoxDecorations, hasLength(1));
      expect(
        render.debugTextSpan.children!.whereType<WidgetSpan>(),
        hasLength(2),
      );
      expect(_textSpanFor(tester, ':\u00a0int').style!.fontSize, 12);
    });

    testWidgets(
      'a hovered textEdits hint shows the CSS default cursor and restores text '
      'on exit',
      (WidgetTester tester) async {
        final Document doc = _doc('var x');
        addTearDown(doc.dispose);
        final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
          document: doc,
        );
        layer.update(<InlayHintItem>[
          _afterHint(
            label: 'more',
            paddingLeft: false,
            paddingRight: false,
            textEdits: <MonacoTextEdit>[
              MonacoTextEdit(range: Range(1, 5, 1, 6), newText: 'y'),
            ],
          ),
        ], layout: _uniformLayout);

        await tester.pumpWidget(
          _host(
            MonacoEditorView(
              document: doc,
              metrics: _metrics,
              textStyle: _textStyle,
              colors: EditorLayerPalettes.light,
              showScrollbars: false,
              injectedTextColors: _hintColors,
              injectedTextCssProperties: layer.cssPropertiesForRun,
            ),
          ),
        );
        await tester.pump();

        final EditorLineWidget row = _firstRow(tester);
        expect(row.line.text, 'varmore x');
        final Offset rowOrigin = tester.getTopLeft(find.byWidget(row));
        final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
        // Text offset 3 is the first label character ('m').
        await tester.sendEventToBinding(
          pointer.hover(
            rowOrigin +
                Offset(
                  _rowRender(tester).localOffsetOfColumn(4) + 1,
                  _metrics.lineHeight / 2,
                ),
          ),
        );
        await tester.pump();

        expect(
          tester
              .widgetList<MouseRegion>(find.byType(MouseRegion))
              .any(
                (MouseRegion region) =>
                    region.cursor == SystemMouseCursors.basic,
              ),
          isTrue,
          reason: 'CssProperties.cursor == default → SystemMouseCursors.basic',
        );
        expect(
          tester
              .widgetList<MouseRegion>(find.byType(MouseRegion))
              .any(
                (MouseRegion region) =>
                    region.cursor == SystemMouseCursors.text,
              ),
          isFalse,
          reason: 'the inlay CSS cursor overrides the editor text cursor',
        );

        await tester.sendEventToBinding(pointer.hover(const Offset(700, 700)));
        await tester.pump();
        expect(
          tester
              .widgetList<MouseRegion>(find.byType(MouseRegion))
              .any(
                (MouseRegion region) =>
                    region.cursor == SystemMouseCursors.basic,
              ),
          isFalse,
        );
      },
    );

    testWidgets(
      'a trigger-active link shows the pointer cursor; without the trigger '
      'the editor text cursor remains',
      (WidgetTester tester) async {
        final Document doc = _doc('var x');
        addTearDown(doc.dispose);
        final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
          document: doc,
        );
        final InlayHintItem item = _afterHint(
          label: 'more',
          paddingLeft: false,
          paddingRight: false,
          labelParts: const <InlayHintLabelPart>[
            InlayHintLabelPart(
              label: 'more',
              command: MonacoCommand(id: 'test.cmd', title: 'Test'),
            ),
          ],
        );
        // First: hovered active part WITHOUT the trigger modifier → underline
        // only, no CSS pointer cursor.
        layer.update(
          <InlayHintItem>[item],
          layout: _uniformLayout,
          activePart: RenderedInlayHintLabelPart(item, 0),
        );
        await tester.pumpWidget(
          _host(
            MonacoEditorView(
              document: doc,
              metrics: _metrics,
              textStyle: _textStyle,
              colors: EditorLayerPalettes.light,
              showScrollbars: false,
              injectedTextColors: _hintColors,
              injectedTextCssProperties: layer.cssPropertiesForRun,
            ),
          ),
        );
        await tester.pump();

        final EditorLineWidget row = _firstRow(tester);
        final Offset rowOrigin = tester.getTopLeft(find.byWidget(row));
        final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          pointer.hover(
            rowOrigin +
                Offset(
                  _rowRender(tester).localOffsetOfColumn(4) + 1,
                  _metrics.lineHeight / 2,
                ),
          ),
        );
        await tester.pump();
        expect(
          tester
              .widgetList<MouseRegion>(find.byType(MouseRegion))
              .any(
                (MouseRegion region) =>
                    region.cursor == SystemMouseCursors.click,
              ),
          isFalse,
        );
        expect(_labelSpan(tester, 'more').cursor, isNull);

        // Trigger modifier pressed while the pointer rests on the label: the
        // host re-decorates with hasTriggerModifier and the next build must
        // switch the hover cursor to pointer without another mouse move.
        layer.update(
          <InlayHintItem>[item],
          layout: _uniformLayout,
          activePart: RenderedInlayHintLabelPart(item, 0),
          hasTriggerModifier: true,
        );
        await tester.pump();
        expect(_labelSpan(tester, 'more').cursor, 'pointer');
        expect(
          tester
              .widgetList<MouseRegion>(find.byType(MouseRegion))
              .any(
                (MouseRegion region) =>
                    region.cursor == SystemMouseCursors.click,
              ),
          isTrue,
          reason: 'cursor: pointer is resolved from the hovered run on rebuild',
        );
      },
    );

    testWidgets(
      'hover mapping uses the same measured padding cells as the rendered row',
      (WidgetTester tester) async {
        // Same 30px hint font on a 40px editor font as the viewport test:
        // widthInEm = 10/40. The padding run is one measured cell. If the view
        // still counted 2 cells from charWidth, a hover on the first label
        // glyph (display offset 4) would land inside the padding run and be
        // rejected as whitespace.
        final InlayHintLayoutInfo layout = InlayHintLayoutInfo.resolve(
          fontSize: 30,
          editorFontSize: 40,
          editorFontFamily: 'monospace',
        );
        final Document doc = _doc('var x');
        addTearDown(doc.dispose);
        final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
          document: doc,
        );
        layer.update(<InlayHintItem>[_afterHint()], layout: layout);

        ({int lineNumber, int outputOffset})? hovered;
        await tester.pumpWidget(
          _host(
            MonacoEditorView(
              document: doc,
              metrics: _largeMetrics,
              textStyle: _largeStyle,
              colors: EditorLayerPalettes.light,
              showScrollbars: false,
              injectedTextColors: _hintColors,
              injectedTextCssProperties: layer.cssPropertiesForRun,
              onHoverInlayHint: (({int lineNumber, int outputOffset})? hit) {
                hovered = hit;
              },
            ),
          ),
        );
        await tester.pump();

        final EditorLineWidget row = _firstRow(tester);
        final RenderEditorLine render = _rowRender(tester);
        expect(row.line.text, 'var :\u00a0int  x');
        // Text offset 4 is the first label character (':').
        expect(row.line.text.substring(4, 5), ':');

        final Offset rowOrigin = tester.getTopLeft(find.byWidget(row));
        final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          pointer.hover(
            rowOrigin + Offset(render.localOffsetOfColumn(5) + 1, 24),
          ),
        );
        await tester.pump();

        expect(
          hovered,
          isNotNull,
          reason:
              'the measured 1-cell padding leaves display offset 5 inside '
              'the label run; the charWidth fallback (2 cells) would place it '
              'inside the whitespace run',
        );
        expect(hovered!.lineNumber, 1);
      },
    );

    testWidgets(
      'the host content-width callback includes the CSS label padding',
      (WidgetTester tester) async {
        final Document doc = _doc('var x');
        addTearDown(doc.dispose);
        final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
          document: doc,
        );
        layer.update(<InlayHintItem>[_afterHint()], layout: _paddingOnlyLayout);

        double? reported;
        await tester.pumpWidget(
          _host(
            MonacoEditorView(
              document: doc,
              metrics: _metrics,
              textStyle: _textStyle,
              colors: EditorLayerPalettes.light,
              showScrollbars: false,
              injectedTextColors: _hintColors,
              injectedTextCssProperties: layer.cssPropertiesForRun,
              onContentWidthChanged: (double width) => reported = width,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        // The viewport reports the char grid plus the padded label's horizontal
        // placeholders: 'var :\u00a0int  x' = 12 columns * 8px + 3px + 3px.
        expect(reported, closeTo(12 * _metrics.charWidth + 6, 0.001));
      },
    );
  });

  group('content width', () {
    testWidgets(
      'onContentWidthMeasured adds the CSS horizontal padding of a padded label',
      (WidgetTester tester) async {
        final Document doc = _doc('var x');
        addTearDown(doc.dispose);
        final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
          document: doc,
        );
        layer.update(<InlayHintItem>[_afterHint()], layout: _paddingOnlyLayout);

        double? withoutCss;
        await _pumpViewport(
          tester,
          doc,
          layer,
          onContentWidthMeasured: (double width) => withoutCss = width,
        );
        expect(withoutCss, 12 * _metrics.charWidth);
        final double rowWidthWithoutCss = _rowRender(tester).size.width;

        double? withCss;
        await _pumpViewport(
          tester,
          doc,
          layer,
          cssProperties: layer.cssPropertiesForRun,
          onContentWidthMeasured: (double width) => withCss = width,
        );
        // 'var :\u00a0int  x' is 12 grid columns; the padded label adds a 3px
        // left + 3px right `WidgetSpan` placeholder advance in `editor_line.dart`,
        // so both the shaped row and the reported scroll extent are 6px wider
        // than the character grid.
        expect(withCss, closeTo(12 * _metrics.charWidth + 6, 0.001));
        expect(withCss! - withoutCss!, closeTo(6, 0.001));
        expect(
          _rowRender(tester).size.width - rowWidthWithoutCss,
          closeTo(6, 0.001),
          reason: 'the reported delta must equal the shaped row delta',
        );
      },
    );

    testWidgets(
      'multi-part padding contributes only the outer left/right paddings',
      (WidgetTester tester) async {
        final Document doc = _doc('var x');
        addTearDown(doc.dispose);
        final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
          document: doc,
        );
        layer.update(<InlayHintItem>[
          _afterHint(
            label: 'abc',
            labelParts: const <InlayHintLabelPart>[
              InlayHintLabelPart(label: 'a'),
              InlayHintLabelPart(label: 'b'),
              InlayHintLabelPart(label: 'c'),
            ],
          ),
        ], layout: _paddedLayout);

        double? measured;
        await _pumpViewport(
          tester,
          doc,
          layer,
          cssProperties: layer.cssPropertiesForRun,
          onContentWidthMeasured: (double width) => measured = width,
        );
        expect(_firstRow(tester).line.text, 'var abc  x');
        // 'var abc  x' = 10 grid columns. `_paddedLayout` gives the first part
        // pad-left 3 and the last part pad-right 3; the middle part has 0, so
        // the per-run sum is 6px (not 12px).
        expect(measured, closeTo(10 * _metrics.charWidth + 6, 0.001));
      },
    );
  });
}

const EditorLineMetrics _largeMetrics = EditorLineMetrics(
  fontSize: 40,
  lineHeight: 48,
  charWidth: 8,
  letterSpacing: 0,
);

const TextStyle _largeStyle = TextStyle(fontSize: 40, fontFamily: 'monospace');
