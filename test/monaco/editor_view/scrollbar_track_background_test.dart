// `scrollbar.background` scrollbar track background (wave170).
//
// Upstream evidence (VS Code bfbf12b35b9 = 1.148.0):
//   * `src/vs/platform/theme/common/colors/miscColors.ts:68-70`:
//       `export const scrollbarBackground = registerColor('scrollbar.background',
//          null, nls.localize('scrollbarBackground', "Scrollbar track background color."));`
//     The default is `null` in all 4 built-in variants (the captured
//     `docs/monaco_parity/reference/theme-colors.json` records
//     `"scrollbar.background": null` for vs, vs-dark, hc-black and hc-light).
//   * `src/vs/base/browser/ui/scrollbar/media/scrollbars.css:67-69`:
//       `.monaco-scrollable-element > .scrollbar {`
//     `    background: var(--vscode-scrollbar-background);`
//     `}`
//     The rule sits on the `.scrollbar` element itself (full track cross size:
//     `VerticalScrollbar._renderDomNode` in `verticalScrollbar.ts:74-80` sets
//     `domNode` width = `smallSize` = `verticalScrollbarSize`, while `.slider`
//     is a child offset by `(verticalScrollbarSize - verticalSliderSize) / 2` at
//     `verticalScrollbar.ts:62`), not on `.slider`.
//   * Same file, lines 12-28: `.monaco-scrollable-element > .visible` sets
//     `opacity: 1; transition: opacity 100ms linear;` and
//     `.monaco-scrollable-element > .invisible` sets `opacity: 0;
//     pointer-events: none` (`.invisible.fade` transitions 800ms linear).
//     `ScrollbarVisibilityController` (`scrollbarVisibilityController.ts:22,79,90,115-118`)
//     toggles those `visible` / `invisible [fade]` class names on the scrollbar
//     `domNode` passed from `AbstractScrollbar` (`abstractScrollbar.ts:66-74`),
//     so the track fill fades together with slider and arrows.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scrollbar.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/upstream_theme_colors.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const EditorLayerColors _baseColors = EditorLayerColors(
  background: Color(0xFFFFFFFF),
  foreground: Color(0xFF112233),
  selection: Color(0x33000000),
  currentLine: Color(0x11000000),
  scrollbarSlider: Color(0x66223344),
  scrollbarSliderHover: Color(0x99223344),
  scrollbarSliderActive: Color(0xCC223344),
);

const ValueKey<String> _verticalBarKey = ValueKey<String>(
  'editor-vertical-scrollbar',
);
const ValueKey<String> _horizontalBarKey = ValueKey<String>(
  'editor-horizontal-scrollbar',
);

Document _doc(int lines, {int longAt = 1, int longChars = 120}) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    if (i < lines) {
      sb.write(i == longAt ? 'x' * longChars : 'line $i');
      sb.write('\n');
    } else {
      sb.write('line $i');
    }
  }
  return Document.create(sb.toString());
}

Widget _editorScrollbarHost(
  Widget scrollbar, {
  Size size = const Size(20, 200),
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox.fromSize(size: size, child: scrollbar),
    ),
  );
}

EditorScrollbar _directBar({
  Axis axis = Axis.vertical,
  Color? trackColor,
  bool visible = true,
  bool hasArrows = false,
  List<EditorRulerMarker> markers = const <EditorRulerMarker>[],
  double thumbFraction = 0.5,
}) {
  return EditorScrollbar(
    axis: axis,
    scrollOffset: 0,
    maxScrollOffset: 1000,
    thumbFraction: thumbFraction,
    visible: visible,
    thumbColor: const Color(0xFFFF0000),
    thumbHoverColor: const Color(0xFF0000FF),
    trackColor: trackColor,
    arrowColor: const Color(0xFF00FF00),
    thickness: axis == Axis.vertical ? 20 : 12,
    sliderThickness: axis == Axis.vertical ? 12 : 8,
    crossInset: 4,
    hasArrows: hasArrows,
    arrowSize: 16,
    markers: markers,
    onScrollTo: (_) {},
  );
}

CustomPaint _trackCustomPaint(WidgetTester tester, [Finder? within]) {
  final Finder scope = within ?? find.byType(EditorScrollbar);
  final Iterable<CustomPaint> paints = tester
      .widgetList<CustomPaint>(
        find.descendant(of: scope, matching: find.byType(CustomPaint)),
      )
      .where((CustomPaint w) => w.painter != null);
  expect(paints, isNotEmpty, reason: 'scrollbar must paint its CustomPaint');
  return paints.first;
}

Future<Uint8List> _paintRgba(
  WidgetTester tester,
  CustomPainter painter,
  Size size, {
  Color? background,
}) async {
  final Uint8List? bytes = await tester.runAsync<Uint8List>(() async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);
    if (background != null) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()..color = background,
      );
    }
    painter.paint(canvas, size);
    final ui.Picture picture = recorder.endRecording();
    final ui.Image image = await picture.toImage(
      size.width.round(),
      size.height.round(),
    );
    final ByteData data = (await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    ))!;
    image.dispose();
    picture.dispose();
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  });
  return bytes!;
}

void _expectPixel(
  Uint8List rgba,
  int width,
  int x,
  int y,
  Color expected, {
  String? reason,
}) {
  final int argb = expected.toARGB32();
  final List<int> want = <int>[
    (argb >> 16) & 0xFF,
    (argb >> 8) & 0xFF,
    argb & 0xFF,
    (argb >> 24) & 0xFF,
  ];
  final int base = (y * width + x) * 4;
  for (int i = 0; i < 4; i++) {
    expect(
      rgba[base + i],
      closeTo(want[i], 1),
      reason:
          '${reason ?? ''} pixel($x,$y) channel $i: got '
          '${rgba.sublist(base, base + 4)} want $want',
    );
  }
}

Widget _monacoViewHost(
  Document doc,
  EditorScrollState scroll,
  EditorLayerColors colors,
) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 300,
        height: 200,
        child: MonacoEditorView(
          document: doc,
          metrics: _metrics,
          textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
          colors: colors,
          scrollState: scroll,
          showIndentGuides: false,
          scrollBeyondLastLine: false,
          overscanRows: 0,
          verticalScrollbarVisibility: ScrollbarVisibility.visible,
          horizontalScrollbarVisibility: ScrollbarVisibility.visible,
        ),
      ),
    ),
  );
}

void main() {
  setUp(() {
    MonacoThemes.resetForTesting();
  });
  tearDown(() {
    MonacoThemes.resetForTesting();
  });

  group('EditorScrollbar trackColor painting', () {
    testWidgets(
      'default trackColor is null and paints no track rect (thumb only)',
      (WidgetTester tester) async {
        const Size size = Size(20, 200);
        await tester.pumpWidget(_editorScrollbarHost(_directBar(), size: size));
        final EditorScrollbar bar = tester.widget<EditorScrollbar>(
          find.byType(EditorScrollbar),
        );
        expect(bar.trackColor, isNull);
        final CustomPainter painter = _trackCustomPaint(tester).painter!;

        // Sample outside thumbRect (thumbCross = 12 - 8 = 4, crossStart = 8 →
        // thumb x in [8, 12), thumb y in [0, 100) when hasArrows is false).
        final Uint8List rgba = await _paintRgba(
          tester,
          painter,
          size,
          background: const Color(0xFF102030),
        );
        const Color bg = Color(0xFF102030);
        for (final Offset p in <Offset>[
          Offset(1, 50),
          Offset(18, 50),
          Offset(0, 0),
          Offset(19, 199),
          Offset(10, 150),
          Offset(10, 199),
        ]) {
          _expectPixel(
            rgba,
            size.width.round(),
            p.dx.round(),
            p.dy.round(),
            bg,
          );
        }
        // Thumb itself is still painted with thumbColor.
        _expectPixel(
          rgba,
          size.width.round(),
          10,
          50,
          const Color(0xFFFF0000),
          reason: 'thumb painted',
        );
      },
    );

    testWidgets(
      'trackColor == transparent paints zero track pixels and skips fill',
      (WidgetTester tester) async {
        const Size size = Size(20, 200);
        await tester.pumpWidget(
          _editorScrollbarHost(
            _directBar(trackColor: const Color(0x00000000)),
            size: size,
          ),
        );
        final Uint8List rgba = await _paintRgba(
          tester,
          _trackCustomPaint(tester).painter!,
          size,
          background: const Color(0xFF102030),
        );
        _expectPixel(rgba, size.width.round(), 1, 150, const Color(0xFF102030));
      },
    );

    testWidgets(
      'opaque trackColor fills full track cross & length extents behind thumb, markers and arrows',
      (WidgetTester tester) async {
        const Size size = Size(20, 200);
        // hasArrows: arrowSpace = 16, usableTrack = 168, fraction 0.5 →
        // thumbLength = 84, start = 16 → thumbRect = (8, 16, 4, 84).
        // marker at fraction 0.75 → y = 0.75*200 - 1 = 149 (height 2).
        await tester.pumpWidget(
          _editorScrollbarHost(
            _directBar(
              trackColor: const Color(0xFF223344),
              hasArrows: true,
              markers: const <EditorRulerMarker>[
                EditorRulerMarker(fraction: 0.75, color: Color(0xFFFFFF00)),
              ],
            ),
            size: size,
          ),
        );
        final Uint8List rgba = await _paintRgba(
          tester,
          _trackCustomPaint(tester).painter!,
          size,
          background: const Color(0xFF102030),
        );
        const Color track = Color(0xFF223344);
        final int w = size.width.round();
        // Full track cross-extent (0 and 19 are outside crossInset 4 thumb).
        _expectPixel(rgba, w, 0, 100, track, reason: 'left track edge');
        _expectPixel(rgba, w, 19, 100, track, reason: 'right track edge');
        // Track between arrows and thumb.
        _expectPixel(rgba, w, 10, 14, track, reason: 'above thumb');
        _expectPixel(rgba, w, 10, 120, track, reason: 'below thumb');
        // Track under the leading arrow band (arrow icon is drawn by widget
        // above CustomPaint, not inside the thumb painter).
        _expectPixel(rgba, w, 2, 4, track, reason: 'inside arrow band');
        _expectPixel(rgba, w, 10, 190, track, reason: 'trailing arrow band');
        // Thumb is painted OVER track.
        _expectPixel(
          rgba,
          w,
          10,
          50,
          const Color(0xFFFF0000),
          reason: 'thumb over track',
        );
        // Marker bar is painted OVER track (and outside thumb cross-inset).
        _expectPixel(
          rgba,
          w,
          10,
          150,
          const Color(0xFFFFFF00),
          reason: 'marker over track',
        );
        // Cross gap beside the marker bar (marker uses thumbCross/crossStart):
        _expectPixel(rgba, w, 1, 150, track, reason: 'track beside marker');
      },
    );

    testWidgets('horizontal trackColor fills full track height behind thumb', (
      WidgetTester tester,
    ) async {
      const Size size = Size(200, 12);
      // thumbCross = min(8, 12) - 2*4 = 0? Clamp: crossInset clamps to crossExtent/2 = 6,
      // so inset = 4, thumbCross = 8 - 8 = 0 → degenerate thumb! Use a dedicated bar with
      // crossInset: 1 for horizontal so thumbCross = 8 - 2 = 6.
      await tester.pumpWidget(
        _editorScrollbarHost(
          EditorScrollbar(
            axis: Axis.horizontal,
            scrollOffset: 0,
            maxScrollOffset: 1000,
            thumbFraction: 0.5,
            visible: true,
            thumbColor: const Color(0xFFFF0000),
            thumbHoverColor: const Color(0xFF0000FF),
            trackColor: const Color(0xFF223344),
            thickness: 12,
            sliderThickness: 8,
            crossInset: 1,
            onScrollTo: (_) {},
          ),
          size: size,
        ),
      );
      final Uint8List rgba = await _paintRgba(
        tester,
        _trackCustomPaint(tester).painter!,
        size,
        background: const Color(0xFF102030),
      );
      const Color track = Color(0xFF223344);
      // Thumb x: [0, 100), crossExtent 12, thumbCross 6 → crossStart 3, thumb y [3,9).
      _expectPixel(rgba, 200, 150, 6, track, reason: 'right of thumb');
      _expectPixel(rgba, 200, 150, 0, track, reason: 'top edge full cross');
      _expectPixel(rgba, 200, 150, 11, track, reason: 'bottom edge full cross');
      _expectPixel(
        rgba,
        200,
        50,
        6,
        const Color(0xFFFF0000),
        reason: 'thumb over horizontal track',
      );
    });

    testWidgets('translucent trackColor blends sourceOver over background', (
      WidgetTester tester,
    ) async {
      const Size size = Size(20, 200);
      const Color track = Color(0x80223344); // alpha 128/255 ≈ 0.50196
      await tester.pumpWidget(
        _editorScrollbarHost(_directBar(trackColor: track), size: size),
      );
      final Uint8List rgba = await _paintRgba(
        tester,
        _trackCustomPaint(tester).painter!,
        size,
        background: const Color(0xFF000000),
      );
      // Over black: expected channel ≈ src * (128/255).
      const double alpha = 128 / 255;
      final Color blended = Color.fromARGB(
        255,
        (0x22 * alpha).round(),
        (0x33 * alpha).round(),
        (0x44 * alpha).round(),
      );
      _expectPixel(rgba, 20, 2, 150, blended, reason: 'sourceOver on black');
      _expectPixel(
        rgba,
        20,
        2,
        150,
        blended,
        reason: 'alpha composited opaque',
      );
    });

    testWidgets(
      'shouldRepaint tracks trackColor changes and live update repaints pixels',
      (WidgetTester tester) async {
        const Size size = Size(20, 200);
        await tester.pumpWidget(
          _editorScrollbarHost(
            _directBar(trackColor: const Color(0xFF112233)),
            size: size,
          ),
        );
        final CustomPainter p1 = _trackCustomPaint(tester).painter!;
        await tester.pumpWidget(
          _editorScrollbarHost(
            _directBar(trackColor: const Color(0xFF445566)),
            size: size,
          ),
        );
        final CustomPainter p2 = _trackCustomPaint(tester).painter!;
        expect(p2.shouldRepaint(p1), isTrue);
        final Uint8List rgba = await _paintRgba(
          tester,
          p2,
          size,
          background: const Color(0xFFFFFFFF),
        );
        _expectPixel(
          rgba,
          20,
          2,
          150,
          const Color(0xFF445566),
          reason: 'live trackColor change repaints track',
        );

        await tester.pumpWidget(
          _editorScrollbarHost(
            _directBar(trackColor: const Color(0xFF445566)),
            size: size,
          ),
        );
        final CustomPainter p3 = _trackCustomPaint(tester).painter!;
        expect(p3.shouldRepaint(p2), isFalse);

        // Changing only trackColor from null → color also triggers repaint.
        final CustomPainter p4 = (await _pumpAndGetPainter(
          tester,
          _directBar(trackColor: null),
        )).painter!;
        expect(p2.shouldRepaint(p4), isTrue);
      },
    );
  });

  group('EditorScrollbar visibility / fade sharing (scrollbars.css:12-28)', () {
    testWidgets(
      'track CustomPaint lives inside the same AnimatedOpacity and IgnorePointer as the thumb',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _editorScrollbarHost(_directBar(trackColor: const Color(0xFF223344))),
        );
        final Finder animatedOpacity = find.descendant(
          of: find.byType(EditorScrollbar),
          matching: find.byType(AnimatedOpacity),
        );
        final Finder ignorePointer = find.descendant(
          of: find.byType(EditorScrollbar),
          matching: find.byType(IgnorePointer),
        );
        expect(tester.widget<AnimatedOpacity>(animatedOpacity).opacity, 1);
        expect(
          tester.widget<AnimatedOpacity>(animatedOpacity).duration,
          const Duration(milliseconds: 100),
        );
        expect(tester.widget<IgnorePointer>(ignorePointer).ignoring, isFalse);
        expect(
          find.descendant(
            of: animatedOpacity,
            matching: find.byWidget(_trackCustomPaint(tester)),
          ),
          findsOneWidget,
          reason:
              'track fill CustomPaint is painted inside AnimatedOpacity like '
              '.scrollbar background inside upstream .visible node',
        );

        // Flip to visible: false — upstream toggles .invisible.fade on the
        // same .scrollbar DOM node (opacity 1 → 0 over 800ms linear, pointer-events none).
        await tester.pumpWidget(
          _editorScrollbarHost(
            _directBar(trackColor: const Color(0xFF223344), visible: false),
          ),
        );
        await tester.pump();
        final AnimatedOpacity midFade = tester.widget<AnimatedOpacity>(
          animatedOpacity,
        );
        expect(midFade.opacity, 0, reason: 'target opacity 0');
        expect(midFade.duration, const Duration(milliseconds: 800));
        expect(midFade.curve, Curves.linear);
        expect(tester.widget<IgnorePointer>(ignorePointer).ignoring, isTrue);

        // Mid-fade (400ms of 800ms): FadeTransition opacity is ~0.5 for BOTH
        // track and slider because the track CustomPaint lives in the same
        // subtree (like `.scrollbar` background and `.slider` under `.invisible.fade`).
        await tester.pump(const Duration(milliseconds: 400));
        final FadeTransition fade = tester.widget<FadeTransition>(
          find.descendant(
            of: find.byType(EditorScrollbar),
            matching: find.byType(FadeTransition),
          ),
        );
        expect(fade.opacity.value, closeTo(0.5, 0.05));
        // CustomPaint with trackColor is still mounted and in subtree while fading.
        expect(_trackCustomPaint(tester).painter, isNotNull);
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.widget<AnimatedOpacity>(animatedOpacity).opacity, 0);
      },
    );

    testWidgets(
      'unneeded bar (maxScrollOffset 0 or full fraction) paints nothing incl. track',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _editorScrollbarHost(
            const EditorScrollbar(
              axis: Axis.vertical,
              scrollOffset: 0,
              maxScrollOffset: 0,
              thumbFraction: 1,
              visible: true,
              thumbColor: Color(0xFFFF0000),
              thumbHoverColor: Color(0xFF0000FF),
              trackColor: Color(0xFF223344),
              onScrollTo: _noop,
            ),
          ),
        );
        expect(
          find.descendant(
            of: find.byType(EditorScrollbar),
            matching: find.byType(CustomPaint),
          ),
          findsNothing,
        );
      },
    );
  });

  group('SemiCodeTheme scrollbar.background mapping', () {
    test('built-in and chrome-only themes leave scrollbarBackground null', () {
      for (final SemiCodeTheme theme in <SemiCodeTheme>[
        SemiCodeTheme.vs,
        SemiCodeTheme.vsDark,
        SemiCodeTheme.hcBlack,
        SemiCodeTheme.hcLight,
        SemiCodeTheme.light,
        SemiCodeTheme.dark,
      ]) {
        expect(
          theme.colors.scrollbarBackground,
          isNull,
          reason: theme.toString(),
        );
        expect(theme.colorOrNull('scrollbar.background'), isNull);
      }
      for (final Map<String, int> table in <Map<String, int>>[
        vsThemeColors,
        vsDarkThemeColors,
        hcBlackThemeColors,
        hcLightThemeColors,
      ]) {
        // theme-colors.json records scrollbar.background: null for all 4 bases;
        // the generated int tables omit null values.
        expect(table.containsKey('scrollbar.background'), isFalse);
        expect(
          SemiCodeTheme.fromThemeColors(table).colors.scrollbarBackground,
          isNull,
        );
      }
      expect(
        SemiCodeTheme.fromColors(
          0xFF101010,
          0xFFEEEEEE,
        ).colors.scrollbarBackground,
        isNull,
      );
    });

    test(
      'fromThemeColors resolves scrollbar.background and preserves alpha',
      () {
        final SemiCodeTheme opaque = SemiCodeTheme.fromThemeColors(
          <String, int>{'scrollbar.background': 0xFF223344},
        );
        expect(opaque.colors.scrollbarBackground, const Color(0xFF223344));
        expect(
          opaque.colorOrNull('scrollbar.background'),
          const Color(0xFF223344),
        );

        final SemiCodeTheme translucent = SemiCodeTheme.fromThemeColors(
          <String, int>{'scrollbar.background': 0x33223344},
        );
        expect(translucent.colors.scrollbarBackground, const Color(0x33223344));
      },
    );

    test('fromThemeColors falls back to fallback palette, otherwise null', () {
      final SemiCodeTheme withTrack = SemiCodeTheme.fromThemeColors(
        <String, int>{'scrollbar.background': 0xFF445566},
      );
      final SemiCodeTheme inherited = SemiCodeTheme.fromThemeColors(
        <String, int>{'editor.background': 0xFF101010},
        fallback: withTrack,
      );
      expect(inherited.colors.scrollbarBackground, const Color(0xFF445566));

      final SemiCodeTheme overridden = SemiCodeTheme.fromThemeColors(
        <String, int>{'scrollbar.background': 0xFF778899},
        fallback: withTrack,
      );
      expect(overridden.colors.scrollbarBackground, const Color(0xFF778899));

      expect(
        SemiCodeTheme.fromThemeColors(<String, int>{
          'editor.background': 0xFF101010,
        }, fallback: SemiCodeTheme.vs).colors.scrollbarBackground,
        isNull,
      );
    });

    test('MonacoThemes.defineTheme carries scrollbar.background into semiTheme and derived themes', () {
      final MonacoTheme before = MonacoThemes.currentTheme;
      addTearDown(() => MonacoThemes.setTheme(before.id));

      final MonacoTheme custom = MonacoThemes.defineTheme(
        id: 'wave170-scrollbar-track',
        base: 'vs',
        colors: const <String, Color>{
          'scrollbar.background': Color(0x80203040),
        },
      );
      expect(
        custom.semiTheme.colors.scrollbarBackground,
        const Color(0x80203040),
      );
      final MonacoTheme derived = MonacoThemes.defineTheme(
        id: 'wave170-scrollbar-track-derived',
        base: 'vs',
        colors: const <String, Color>{},
      );
      // Direct base 'vs' has no track override, so derived does not carry it;
      // instead a theme built from custom's semiTheme via fromThemeColors inherits.
      expect(derived.semiTheme.colors.scrollbarBackground, isNull);
      final SemiCodeTheme fromCustomFallback = SemiCodeTheme.fromThemeColors(
        <String, int>{'editor.background': 0xFF101010},
        fallback: custom.semiTheme,
      );
      expect(
        fromCustomFallback.colors.scrollbarBackground,
        const Color(0x80203040),
      );
    });
  });

  group('MonacoEditorView and SemiCodeEditor forward chain', () {
    testWidgets(
      'MonacoEditorView forwards colors.scrollbarBackground to vertical and horizontal EditorScrollbars',
      (WidgetTester tester) async {
        final Document doc = _doc(100);
        addTearDown(doc.dispose);
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);

        const Color track = Color(0x80223344);
        await tester.pumpWidget(
          _monacoViewHost(
            doc,
            scroll,
            const EditorLayerColors(
              background: Color(0xFFFFFFFF),
              foreground: Color(0xFF112233),
              selection: Color(0x33000000),
              currentLine: Color(0x11000000),
              scrollbarSlider: Color(0x66223344),
              scrollbarBackground: track,
            ),
          ),
        );
        await tester.pump();

        final EditorScrollbar vBar = tester.widget<EditorScrollbar>(
          find.byKey(_verticalBarKey),
        );
        final EditorScrollbar hBar = tester.widget<EditorScrollbar>(
          find.byKey(_horizontalBarKey),
        );
        expect(vBar.trackColor, track);
        expect(hBar.trackColor, track);

        // Live theme colour update repaints via shouldRepaint.
        final CustomPainter beforePainter = _trackCustomPaint(
          tester,
          find.byKey(_verticalBarKey),
        ).painter!;
        await tester.pumpWidget(
          _monacoViewHost(
            doc,
            scroll,
            const EditorLayerColors(
              background: Color(0xFFFFFFFF),
              foreground: Color(0xFF112233),
              selection: Color(0x33000000),
              currentLine: Color(0x11000000),
              scrollbarSlider: Color(0x66223344),
              scrollbarBackground: Color(0xFF445566),
            ),
          ),
        );
        await tester.pump();
        expect(
          tester
              .widget<EditorScrollbar>(find.byKey(_verticalBarKey))
              .trackColor,
          const Color(0xFF445566),
        );
        expect(
          tester
              .widget<EditorScrollbar>(find.byKey(_horizontalBarKey))
              .trackColor,
          const Color(0xFF445566),
        );
        final CustomPainter afterPainter = _trackCustomPaint(
          tester,
          find.byKey(_verticalBarKey),
        ).painter!;
        expect(afterPainter.shouldRepaint(beforePainter), isTrue);

        // Absent scrollbarBackground keeps both bars at null trackColor.
        await tester.pumpWidget(_monacoViewHost(doc, scroll, _baseColors));
        await tester.pump();
        expect(
          tester
              .widget<EditorScrollbar>(find.byKey(_verticalBarKey))
              .trackColor,
          isNull,
        );
        expect(
          tester
              .widget<EditorScrollbar>(find.byKey(_horizontalBarKey))
              .trackColor,
          isNull,
        );
      },
    );

    testWidgets(
      'SemiCodeEditor with theme containing scrollbar.background forwards trackColor to both bars and paints track',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: List<String>.generate(
            120,
            (int i) => i == 0 ? 'x' * 160 : 'line ${i + 1}',
          ).join('\n'),
          options: MonacoEditorOptions(
            extraOptions: const <String, Object?>{
              'scrollbar': <String, Object?>{
                'vertical': 'visible',
                'horizontal': 'visible',
              },
            },
          ),
        );
        addTearDown(controller.dispose);

        final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(<String, int>{
          'editor.background': 0xFF101820,
          'editor.foreground': 0xFFE0E0E0,
          'scrollbar.background': 0x80223344,
        }, fallback: SemiCodeTheme.vsDark);
        expect(theme.colors.scrollbarBackground, const Color(0x80223344));

        Widget host(SemiCodeTheme t) => Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 320,
              height: 200,
              child: SemiCodeEditor(controller: controller, theme: t),
            ),
          ),
        );

        await tester.pumpWidget(host(theme));
        await tester.pump();

        final EditorScrollbar vBar = tester.widget<EditorScrollbar>(
          find.byKey(_verticalBarKey),
        );
        final EditorScrollbar hBar = tester.widget<EditorScrollbar>(
          find.byKey(_horizontalBarKey),
        );
        expect(vBar.trackColor, const Color(0x80223344));
        expect(vBar.visible, isTrue);
        expect(hBar.trackColor, const Color(0x80223344));
        expect(hBar.visible, isTrue);

        // End-to-end pixel check: the vertical bar's CustomPaint paints the
        // translucent track colour blended over editor.background.
        final CustomPaint cp = _trackCustomPaint(
          tester,
          find.byKey(_verticalBarKey),
        );
        final Size barSize = tester.getSize(find.byWidget(cp));
        final Uint8List rgba = await _paintRgba(
          tester,
          cp.painter!,
          barSize,
          background: const Color(0xFF101820),
        );
        const double a = 128 / 255;
        final Color blendedOverEditorBg = Color.fromARGB(
          255,
          (0x22 * a + 0x10 * (1 - a)).round(),
          (0x33 * a + 0x18 * (1 - a)).round(),
          (0x44 * a + 0x20 * (1 - a)).round(),
        );
        // Near the bottom of the bar, away from the top thumb and from the
        // bottom cross-axis inset (x = 1).
        _expectPixel(
          rgba,
          barSize.width.round(),
          1,
          barSize.height.round() - 40,
          blendedOverEditorBg,
          reason: 'SemiCodeEditor track pixel blended over editor.background',
        );

        // Without scrollbar.background the default theme produces null trackColor.
        final SemiCodeTheme defaultTheme = SemiCodeTheme.fromThemeColors(
          <String, int>{'editor.background': 0xFF101820},
          fallback: SemiCodeTheme.vsDark,
        );
        await tester.pumpWidget(host(defaultTheme));
        await tester.pump();
        expect(
          tester
              .widget<EditorScrollbar>(find.byKey(_verticalBarKey))
              .trackColor,
          isNull,
        );
        expect(
          tester
              .widget<EditorScrollbar>(find.byKey(_horizontalBarKey))
              .trackColor,
          isNull,
        );
      },
    );
  });
}

Future<CustomPaint> _pumpAndGetPainter(
  WidgetTester tester,
  EditorScrollbar bar,
) async {
  await tester.pumpWidget(_editorScrollbarHost(bar));
  return _trackCustomPaint(tester);
}

void _noop(double _) {}
