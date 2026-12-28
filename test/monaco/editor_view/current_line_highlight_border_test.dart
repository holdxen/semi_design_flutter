// Current-line highlight border theming/geometry + `SemiCodeView`
// `renderLineHighlightOnlyWhenFocus` prop (wave167 residuals of wave166).
//
// Upstream references:
// - src/vs/editor/browser/viewParts/currentLineHighlight/currentLineHighlight.ts
//   `registerThemingParticipant` (`:237-263`):
//   - fill rules on `.monaco-editor.focused .view-overlays .current-line` and
//     `.monaco-editor .view-overlays .current-line` (and `.current-line-margin`);
//   - border rule gated on `!lineHighlight || lineHighlight.isTransparent() ||
//     theme.defines(editorLineHighlightBorder)` and `if (lineHighlightBorder)`:
//     `.monaco-editor .view-overlays .current-line-exact` and
//     `.monaco-editor .margin-view-overlays .current-line-exact-margin` get
//     `border: 2px solid ${lineHighlightBorder}` plus `border-width: 1px` when
//     `isHighContrast(theme.type)`. Neither selector has `.focused`.
// - src/vs/editor/common/core/editorColorRegistry.ts:14-16
//   `editorLineHighlight` (`editor.lineHighlightBackground`) registered with
//   default `null`; `editorInactiveLineHighlight` default `editorLineHighlight`;
//   `editorLineHighlightBorder` defaults `{ dark: '#282828', light: '#eeeeee',
//   hcDark: '#f38518', hcLight: contrastBorder }`.
// - src/vs/platform/theme/common/theme.ts:24-26
//   `isHighContrast(scheme)` true for `HIGH_CONTRAST_DARK` / `HIGH_CONTRAST_LIGHT`.
// - src/vs/platform/theme/common/themeService.ts:48-61
//   `getColor` falls back to registry default; `defines` reports whether the
//   theme's own colour table explicitly carries the key.
// - src/vs/base/common/color.ts:466-468
//   `isTransparent()` is `this.rgba.a === 0`.
// - src/vs/editor/browser/viewParts/currentLineHighlight/currentLineHighlight.css
//   `.current-line` uses `box-sizing: border-box`.
import 'dart:ui'
    show Canvas, Offset, Paint, PaintingStyle, Paragraph, Rect, Size;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/upstream_theme_colors.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _StrokeRect {
  const _StrokeRect({
    required this.rect,
    required this.color,
    required this.stroke,
    required this.strokeWidth,
  });

  final Rect rect;
  final Color color;
  final bool stroke;
  final double strokeWidth;
}

class _Recorder implements Canvas {
  final List<_StrokeRect> rects = <_StrokeRect>[];

  List<_StrokeRect> get fills => <_StrokeRect>[
    for (final r in rects)
      if (!r.stroke) r,
  ];

  List<_StrokeRect> get strokes => <_StrokeRect>[
    for (final r in rects)
      if (r.stroke) r,
  ];

  @override
  void drawRect(Rect rect, Paint paint) => rects.add(
    _StrokeRect(
      rect: rect,
      color: paint.color,
      stroke: paint.style == PaintingStyle.stroke,
      strokeWidth: paint.strokeWidth,
    ),
  );

  @override
  void drawParagraph(Paragraph paragraph, Offset offset) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _host(Widget child, {double width = 600, double height = 300}) =>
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

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

EditorLayerGeometry _geometry() => const EditorLayerGeometry(
  viewport: Size(400, 200),
  scrollTop: 0,
  scrollLeft: 0,
  lineHeight: 20,
  charWidth: 8,
  contentLeft: 50,
  paddingTop: 0,
  firstVisibleLine: 1,
  lastVisibleLine: 10,
);

EditorLayerContext _layerContext(
  Canvas canvas,
  Document doc, {
  int line = 2,
  bool focused = true,
}) => EditorLayerContext(
  canvas: canvas,
  document: doc,
  geometry: _geometry(),
  selection: Range(line, 1, line, 1),
  selections: <Range>[Range(line, 1, line, 1)],
  focused: focused,
);

EditorCurrentLineLayer _currentLineLayer(WidgetTester tester) {
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    find.byKey(const ValueKey<String>('editor-underlays')),
  );
  return stack.layers.whereType<EditorCurrentLineLayer>().single;
}

Future<EditorGutterPainter> _pumpGutterPainter(
  WidgetTester tester, {
  required EditorLayerColors colors,
}) async {
  final Document doc = Document.create('a\nb\nc');
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(() {
    scroll.dispose();
    doc.dispose();
  });
  await tester.pumpWidget(
    _host(
      EditorLineNumberGutter(
        document: doc,
        metrics: _metrics,
        scroll: scroll,
        width: 60,
        padding: 8,
        colors: colors,
        textStyle: const TextStyle(fontSize: 14, color: Color(0xFF000000)),
        activeLineNumber: 2,
        showLineHighlight: true,
        focused: true,
      ),
      width: 60,
      height: 200,
    ),
  );
  final CustomPaint customPaint = tester.widget<CustomPaint>(
    find.byKey(const ValueKey<String>('editor-line-number-gutter')),
  );
  return customPaint.painter! as EditorGutterPainter;
}

void main() {
  group('border visibility rule (currentLineHighlight.ts:252-263)', () {
    test(
      'vs / vs-dark defaults: lineHighlight default null, 2px registry border',
      () {
        expect(SemiCodeTheme.vs.isHighContrast, isFalse);
        expect(SemiCodeTheme.vs.colors.currentLine.a, 0);
        expect(SemiCodeTheme.vs.colors.currentLineBorderWidth, 2);
        expect(
          SemiCodeTheme.vs.colors.effectiveCurrentLineBorder?.toARGB32(),
          0xFFEEEEEE,
        );
        expect(
          SemiCodeTheme.vsDark.colors.effectiveCurrentLineBorder?.toARGB32(),
          0xFF282828,
        );
        expect(SemiCodeTheme.vsDark.colors.currentLineBorderWidth, 2);
      },
    );

    test(
      'hc-black / hc-light defaults: 1px border with registry HC colours',
      () {
        expect(SemiCodeTheme.hcBlack.isHighContrast, isTrue);
        expect(SemiCodeTheme.hcBlack.colors.currentLineBorderWidth, 1);
        expect(
          SemiCodeTheme.hcBlack.colors.effectiveCurrentLineBorder?.toARGB32(),
          0xFFF38518,
        );
        expect(SemiCodeTheme.hcLight.isHighContrast, isTrue);
        expect(SemiCodeTheme.hcLight.colors.currentLineBorderWidth, 1);
        expect(
          SemiCodeTheme.hcLight.colors.effectiveCurrentLineBorder?.toARGB32(),
          0xFF0F4A85,
        );
      },
    );

    test(
      'bare map with no border key and no fallback resolves null border colour',
      () {
        final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
          const <String, int>{'editor.background': 0xFF101010},
        );
        expect(theme.colors.currentLine.a, 0);
        expect(theme.colors.hasExplicitLineHighlightBorder, isFalse);
        expect(theme.colors.currentLineBorder, isNull);
        expect(theme.colors.effectiveCurrentLineBorder, isNull);
      },
    );

    test('absent lineHighlightBackground (transparent effective fill) keeps fallback border even when border key not in map', () {
      final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
        const <String, int>{'editor.background': 0xFF101010},
        fallback: SemiCodeTheme.vsDark,
      );
      // Upstream `editor.lineHighlightBackground` registry default is null, so
      // `!lineHighlight` holds; `getColor(lineHighlightBorder)` falls back to
      // `#282828` and is painted even though `defines(border)` is false.
      expect(theme.colors.hasExplicitLineHighlightBorder, isFalse);
      expect(theme.colors.effectiveCurrentLineBorder?.toARGB32(), 0xFF282828);
    });

    test('non-transparent lineHighlightBackground without explicit border key suppresses border', () {
      final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
        const <String, int>{'editor.lineHighlightBackground': 0x80112233},
        fallback: SemiCodeTheme.vsDark,
      );
      // `getColor(lineHighlightBorder)` still resolves the inherited colour,
      // but the theming participant emits no `.current-line-exact` rule.
      expect(theme.colors.currentLineBorder?.toARGB32(), 0xFF282828);
      expect(theme.colors.hasExplicitLineHighlightBorder, isFalse);
      expect(theme.colors.effectiveCurrentLineBorder, isNull);
    });

    test('non-transparent lineHighlightBackground WITH explicit border key paints that border', () {
      final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
        const <String, int>{
          'editor.lineHighlightBackground': 0xFF112233,
          'editor.lineHighlightBorder': 0xFFABCDEF,
        },
      );
      expect(theme.colors.hasExplicitLineHighlightBorder, isTrue);
      expect(theme.colors.effectiveCurrentLineBorder?.toARGB32(), 0xFFABCDEF);
    });

    test(
      'alpha > 0 fill is not transparent (Color.isTransparent is a === 0)',
      () {
        final SemiCodeTheme suppressed = SemiCodeTheme.fromThemeColors(
          const <String, int>{'editor.lineHighlightBackground': 0x01112233},
          fallback: SemiCodeTheme.vs,
        );
        expect(suppressed.colors.currentLine.a, greaterThan(0));
        expect(suppressed.colors.effectiveCurrentLineBorder, isNull);

        final SemiCodeTheme explicitTransparent = SemiCodeTheme.fromThemeColors(
          const <String, int>{'editor.lineHighlightBackground': 0x00000000},
          fallback: SemiCodeTheme.vs,
        );
        expect(
          explicitTransparent.colors.effectiveCurrentLineBorder?.toARGB32(),
          0xFFEEEEEE,
        );
      },
    );

    test('null border colour never emits a border rule even when theme.defines is true', () {
      const EditorLayerColors colors = EditorLayerColors(
        background: Color(0xFF000000),
        foreground: Color(0xFFFFFFFF),
        selection: Color(0xFF264F78),
        currentLine: Color(0x80112233),
        currentLineBorder: null,
        hasExplicitLineHighlightBorder: true,
      );
      expect(colors.effectiveCurrentLineBorder, isNull);
    });

    test('legacy hand-built EditorLayerColors defaults: 2px width, transparent fill allows border', () {
      const EditorLayerColors legacy = EditorLayerColors(
        background: Color(0xFFFFFFFF),
        foreground: Color(0xFF000000),
        selection: Color(0xFFADD6FF),
        currentLine: Color(0x00000000),
        currentLineBorder: Color(0xFFEEEEEE),
      );
      expect(legacy.currentLineBorderWidth, 2);
      expect(legacy.hasExplicitLineHighlightBorder, isFalse);
      expect(legacy.effectiveCurrentLineBorder, const Color(0xFFEEEEEE));
    });

    test('SemiCodeTheme.fromColors defaults and isHighContrast option', () {
      final SemiCodeTheme normal = SemiCodeTheme.fromColors(
        0xFF1E1E1E,
        0xFFD4D4D4,
      );
      expect(normal.isHighContrast, isFalse);
      expect(normal.colors.currentLineBorderWidth, 2);
      expect(normal.colors.effectiveCurrentLineBorder, isNotNull);

      final SemiCodeTheme hc = SemiCodeTheme.fromColors(
        0xFF000000,
        0xFFFFFFFF,
        isHighContrast: true,
      );
      expect(hc.isHighContrast, isTrue);
      expect(hc.colors.currentLineBorderWidth, 1);
    });

    test('fromThemeColors high-contrast detection via contrastBorder, fallback, or explicit override', () {
      expect(
        SemiCodeTheme.fromThemeColors(hcBlackThemeColors).isHighContrast,
        isTrue,
      );
      expect(
        SemiCodeTheme.fromThemeColors(hcLightThemeColors).isHighContrast,
        isTrue,
      );
      expect(
        SemiCodeTheme.fromThemeColors(hcBlackThemeColors)
            .colors
            .currentLineBorderWidth,
        1,
      );
      expect(
        SemiCodeTheme.fromThemeColors(vsThemeColors).isHighContrast,
        isFalse,
      );
      expect(
        SemiCodeTheme.fromThemeColors(vsDarkThemeColors).isHighContrast,
        isFalse,
      );
      expect(
        SemiCodeTheme.fromThemeColors(const <String, int>{
          'contrastBorder': 0xFF6FC3DF,
        }).isHighContrast,
        isTrue,
      );
      final SemiCodeTheme inherited = SemiCodeTheme.fromThemeColors(
        const <String, int>{},
        fallback: SemiCodeTheme.hcBlack,
      );
      expect(inherited.isHighContrast, isTrue);
      expect(inherited.colors.currentLineBorderWidth, 1);

      final SemiCodeTheme overridden = SemiCodeTheme.fromThemeColors(
        const <String, int>{'contrastBorder': 0xFF6FC3DF},
        isHighContrast: false,
      );
      expect(overridden.isHighContrast, isFalse);
      expect(overridden.colors.currentLineBorderWidth, 2);
      expect(
        SemiCodeTheme.fromThemeColors(
          const <String, int>{},
          isHighContrast: true,
        ).colors.currentLineBorderWidth,
        1,
      );
    });
  });

  group('EditorCurrentLineLayer border geometry (currentLineHighlight.ts:253-261)', () {
    test('2px stroke centred inside the line box by default (border-box deflate 1)', () {
      final Document doc = Document.create('a\nb\nc');
      addTearDown(doc.dispose);
      const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
        color: Color(0x00000000),
        borderColor: Color(0xFFEEEEEE),
      );
      final _Recorder canvas = _Recorder();
      layer.paint(_layerContext(canvas, doc, line: 2));
      expect(layer.borderWidth, 2);
      expect(canvas.strokes, hasLength(1));
      expect(canvas.strokes.single.strokeWidth, 2);
      expect(
        canvas.strokes.single.rect,
        Rect.fromLTWH(50, 20, 350, 20).deflate(1),
      );
      expect(canvas.strokes.single.color.toARGB32(), 0xFFEEEEEE);
    });

    test(
      '1px HC stroke centred inside the line box (border-box deflate 0.5)',
      () {
        final Document doc = Document.create('a\nb\nc');
        addTearDown(doc.dispose);
        const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
          color: Color(0x00000000),
          borderColor: Color(0xFFF38518),
          borderWidth: 1,
        );
        final _Recorder canvas = _Recorder();
        layer.paint(_layerContext(canvas, doc, line: 3));
        expect(canvas.strokes, hasLength(1));
        expect(canvas.strokes.single.strokeWidth, 1);
        expect(
          canvas.strokes.single.rect,
          Rect.fromLTWH(50, 40, 350, 20).deflate(0.5),
        );
      },
    );

    test(
      'border selector has no .focused qualifier: border still drawn unfocused',
      () {
        // `.monaco-editor .view-overlays .current-line-exact` (`:253`) is not
        // scoped to `.focused`, unlike the background fill rules (`:245,250`).
        final Document doc = Document.create('a\nb');
        addTearDown(doc.dispose);
        const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
          color: Color(0x80112233),
          inactiveColor: Color(0x80445566),
          borderColor: Color(0xFF282828),
        );
        final _Recorder canvas = _Recorder();
        layer.paint(_layerContext(canvas, doc, focused: false));
        expect(canvas.fills.single.color.toARGB32(), 0x80445566);
        expect(canvas.strokes.single.color.toARGB32(), 0xFF282828);
      },
    );

    test('null or alpha-0 border colour paints no stroke rect', () {
      final Document doc = Document.create('a\nb');
      addTearDown(doc.dispose);
      const EditorCurrentLineLayer noBorder = EditorCurrentLineLayer(
        color: Color(0x80112233),
        borderColor: null,
      );
      const EditorCurrentLineLayer clearBorder = EditorCurrentLineLayer(
        color: Color(0x80112233),
        borderColor: Color(0x00112233),
      );
      final _Recorder a = _Recorder();
      final _Recorder b = _Recorder();
      noBorder.paint(_layerContext(a, doc));
      clearBorder.paint(_layerContext(b, doc));
      expect(a.strokes, isEmpty);
      expect(a.fills, hasLength(1));
      expect(b.strokes, isEmpty);
      expect(b.fills, hasLength(1));
    });

    testWidgets(
      'MonacoEditorView layer stack consumes effectiveCurrentLineBorder and width',
      (WidgetTester tester) async {
        final Document doc = Document.create('a\nb\nc');
        addTearDown(doc.dispose);

        Future<void> pumpWith(SemiCodeTheme theme) => tester.pumpWidget(
          _host(
            MonacoEditorView(
              document: doc,
              metrics: _metrics,
              textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
              colors: theme.colors,
              selection: Range(1, 1, 1, 1),
            ),
          ),
        );

        await pumpWith(SemiCodeTheme.hcBlack);
        EditorCurrentLineLayer layer = _currentLineLayer(tester);
        expect(layer.borderWidth, 1);
        expect(layer.borderColor?.toARGB32(), 0xFFF38518);
        _Recorder canvas = _Recorder();
        layer.paint(_layerContext(canvas, doc));
        expect(canvas.strokes.single.strokeWidth, 1);

        await pumpWith(
          SemiCodeTheme.fromThemeColors(const <String, int>{
            'editor.lineHighlightBackground': 0xFF112233,
          }, fallback: SemiCodeTheme.vsDark),
        );
        layer = _currentLineLayer(tester);
        expect(layer.borderColor, isNull);
        canvas = _Recorder();
        layer.paint(_layerContext(canvas, doc));
        expect(canvas.strokes, isEmpty);

        await pumpWith(
          SemiCodeTheme.fromThemeColors(const <String, int>{
            'editor.lineHighlightBackground': 0xFF112233,
            'editor.lineHighlightBorder': 0xFF112233,
          }),
        );
        layer = _currentLineLayer(tester);
        expect(layer.borderWidth, 2);
        expect(layer.borderColor?.toARGB32(), 0xFF112233);
        canvas = _Recorder();
        layer.paint(_layerContext(canvas, doc));
        expect(canvas.strokes.single.strokeWidth, 2);
      },
    );
  });

  group('gutter current-line-exact-margin border (editor_gutter.dart)', () {
    testWidgets(
      'EditorLineNumberGutter passes effective border + 1px HC width to painter',
      (WidgetTester tester) async {
        final EditorGutterPainter painter = await _pumpGutterPainter(
          tester,
          colors: SemiCodeTheme.hcBlack.colors,
        );
        expect(painter.highlightBorder?.toARGB32(), 0xFFF38518);
        expect(painter.highlightBorderWidth, 1);
        final _Recorder canvas = _Recorder();
        painter.paint(canvas, const Size(60, 200));
        expect(canvas.strokes, hasLength(1));
        expect(canvas.strokes.single.strokeWidth, 1);
        expect(
          canvas.strokes.single.rect,
          Rect.fromLTWH(0, 20, 60, 20).deflate(0.5),
        );
      },
    );

    testWidgets(
      'EditorLineNumberGutter 2px default and suppression by border rule',
      (WidgetTester tester) async {
        final EditorGutterPainter normal = await _pumpGutterPainter(
          tester,
          colors: SemiCodeTheme.vsDark.colors,
        );
        expect(normal.highlightBorderWidth, 2);
        final _Recorder canvas = _Recorder();
        normal.paint(canvas, const Size(60, 200));
        expect(canvas.strokes.single.strokeWidth, 2);
        expect(
          canvas.strokes.single.rect,
          Rect.fromLTWH(0, 20, 60, 20).deflate(1),
        );

        final EditorGutterPainter suppressed = await _pumpGutterPainter(
          tester,
          colors: SemiCodeTheme.fromThemeColors(const <String, int>{
            'editor.lineHighlightBackground': 0x80112233,
          }, fallback: SemiCodeTheme.vsDark).colors,
        );
        expect(suppressed.highlightBorder, isNull);
        final _Recorder suppressedCanvas = _Recorder();
        suppressed.paint(suppressedCanvas, const Size(60, 200));
        expect(suppressedCanvas.strokes, isEmpty);
        expect(suppressedCanvas.fills, isNotEmpty);
      },
    );

    test(
      'EditorGutterPainter default width is 2 and shouldRepaint tracks width',
      () {
        final Document doc = Document.create('a\nb');
        addTearDown(doc.dispose);
        EditorGutterPainter build(double width) => EditorGutterPainter(
          document: doc,
          metrics: _metrics,
          scrollTop: 0,
          padding: 8,
          color: const Color(0xFF000000),
          textStyle: const TextStyle(fontSize: 14),
          activeLineNumber: 2,
          activeColor: const Color(0xFF000000),
          showLineHighlight: true,
          highlightColor: const Color(0x00000000),
          highlightBorder: const Color(0xFF282828),
          highlightBorderWidth: width,
        );
        final EditorGutterPainter two = build(2);
        final EditorGutterPainter one = build(1);
        expect(two.highlightBorderWidth, 2);
        expect(two.shouldRepaint(one), isTrue);
        expect(one.shouldRepaint(one), isFalse);
        // Direct callers omitting highlightBorderWidth keep the legacy 2px default.
        final EditorGutterPainter defaultWidth = EditorGutterPainter(
          document: doc,
          metrics: _metrics,
          scrollTop: 0,
          padding: 8,
          color: const Color(0xFF000000),
          activeColor: const Color(0xFF000000),
          textStyle: const TextStyle(fontSize: 14),
          highlightColor: const Color(0x00000000),
        );
        expect(defaultWidth.highlightBorderWidth, 2);
      },
    );
  });

  group('SemiCodeView.renderLineHighlightOnlyWhenFocus', () {
    test('widget default is false (upstream option default false)', () {
      const SemiCodeView view = SemiCodeView(text: 'a\nb');
      expect(view.renderLineHighlightOnlyWhenFocus, isFalse);
    });

    testWidgets(
      'forwards to MonacoEditorView and EditorCurrentLineLayer.renderOnFocus',
      (WidgetTester tester) async {
        Future<void> pump(bool onlyWhenFocus) => tester.pumpWidget(
          _host(
            SemiCodeView(
              text: 'alpha\nbeta\ngamma',
              theme: SemiCodeTheme.vsDark,
              renderLineHighlightOnlyWhenFocus: onlyWhenFocus,
            ),
          ),
        );

        await pump(true);
        expect(
          tester
              .widget<MonacoEditorView>(find.byType(MonacoEditorView))
              .renderLineHighlightOnlyWhenFocus,
          isTrue,
        );
        expect(_currentLineLayer(tester).renderOnFocus, isTrue);
        expect(tester.takeException(), isNull);

        await pump(false);
        expect(
          tester
              .widget<MonacoEditorView>(find.byType(MonacoEditorView))
              .renderLineHighlightOnlyWhenFocus,
          isFalse,
        );
        expect(_currentLineLayer(tester).renderOnFocus, isFalse);

        await pump(true);
        expect(_currentLineLayer(tester).renderOnFocus, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renderOnFocus=true layer skips while unfocused and paints when focused',
      (WidgetTester tester) async {
        final Document doc = Document.create('alpha\nbeta\ngamma');
        addTearDown(doc.dispose);
        await tester.pumpWidget(
          _host(
            SemiCodeView(
              text: 'alpha\nbeta\ngamma',
              theme: SemiCodeTheme.hcBlack,
              renderLineHighlightOnlyWhenFocus: true,
            ),
          ),
        );
        final EditorCurrentLineLayer layer = _currentLineLayer(tester);
        expect(layer.renderOnFocus, isTrue);

        final _Recorder unfocused = _Recorder();
        layer.paint(_layerContext(unfocused, doc, focused: false));
        expect(unfocused.rects, isEmpty);

        final _Recorder focused = _Recorder();
        layer.paint(_layerContext(focused, doc, focused: true));
        // Fill is transparent on hc-black; 1px border still paints.
        expect(focused.strokes.single.strokeWidth, 1);
      },
    );

    testWidgets(
      'default false keeps painting on unfocused context (border without fill)',
      (WidgetTester tester) async {
        final Document doc = Document.create('alpha\nbeta\ngamma');
        addTearDown(doc.dispose);
        await tester.pumpWidget(
          _host(
            SemiCodeView(
              text: 'alpha\nbeta\ngamma',
              theme: SemiCodeTheme.vsDark,
            ),
          ),
        );
        final EditorCurrentLineLayer layer = _currentLineLayer(tester);
        expect(layer.renderOnFocus, isFalse);
        final _Recorder canvas = _Recorder();
        layer.paint(_layerContext(canvas, doc, focused: false));
        expect(canvas.strokes.single.strokeWidth, 2);
        expect(canvas.strokes.single.color.toARGB32(), 0xFF282828);
      },
    );
  });
}
