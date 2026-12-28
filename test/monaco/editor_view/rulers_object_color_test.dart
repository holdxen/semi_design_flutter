// Rendering parity for `editor.rulers` (`rulers.ts:21-98`, `rulers.css:5-11`,
// `editorColorRegistry.ts:53` `editorRuler.foreground`).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/language/color.dart';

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

class _DrawnRect {
  const _DrawnRect(this.rect, this.argb);

  final Rect rect;

  /// 8-bit ARGB channels (avoids float32 round-trip precision noise on
  /// `paint.color` equality in wide-gamut Flutter `Color`).
  final int argb;
}

class _RecordingCanvas implements Canvas {
  final List<_DrawnRect> rects = <_DrawnRect>[];

  @override
  void drawRect(Rect rect, Paint paint) {
    rects.add(_DrawnRect(rect, paint.color.toARGB32()));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<_DrawnRect> _paintRulers(
  WidgetTester tester, {
  Size size = const Size(500, 240),
}) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.byKey(const ValueKey<String>('monaco-rulers')),
  );
  final _RecordingCanvas canvas = _RecordingCanvas();
  final dynamic painter = paint.painter;
  (painter as dynamic).paint(canvas, size);
  return canvas.rects;
}

double _charWidth(WidgetTester tester) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.byKey(const ValueKey<String>('monaco-rulers')),
  );
  return ((paint.painter as dynamic).charWidth as num).toDouble();
}

Color _defaultColor(WidgetTester tester) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.byKey(const ValueKey<String>('monaco-rulers')),
  );
  return (paint.painter as dynamic).defaultColor as Color;
}

void main() {
  group('editorRuler.foreground defaults (editorColorRegistry.ts:53)', () {
    test('built-in themes match upstream hex values', () {
      expect(
        defaultEditorRulerColor(SemiCodeTheme.vs),
        const Color(0xFFD3D3D3),
      );
      expect(
        defaultEditorRulerColor(SemiCodeTheme.vsDark),
        const Color(0xFF5A5A5A),
      );
      expect(
        defaultEditorRulerColor(SemiCodeTheme.hcBlack),
        const Color(0xFFFFFFFF),
      );
      expect(
        defaultEditorRulerColor(SemiCodeTheme.hcLight),
        const Color(0xFF292929),
      );
    });

    test(
      'legacy palettes without themeColors key fall back by polarity/HC',
      () {
        final SemiCodeTheme light = SemiCodeTheme.fromColors(
          0xFFFFFFFF,
          0xFF000000,
        );
        final SemiCodeTheme dark = SemiCodeTheme.fromColors(
          0xFF1E1E1E,
          0xFFD4D4D4,
        );
        expect(defaultEditorRulerColor(light), const Color(0xFFD3D3D3));
        expect(defaultEditorRulerColor(dark), const Color(0xFF5A5A5A));
        expect(
          defaultEditorRulerColor(SemiCodeTheme.hcBlack),
          const Color(0xFFFFFFFF),
        );
      },
    );
  });

  group('ruler position and per-ruler color (rulers.ts:88-97)', () {
    test(
      'monacoRulerOffsetX is column * charWidth - scrollLeft, even column 0',
      () {
        const MonacoRulerOption zero = MonacoRulerOption(column: 0);
        expect(
          monacoRulerOffsetX(
            zero,
            typicalHalfwidthCharacterWidth: 8.4,
            scrollLeft: 0,
          ),
          0.0,
        );
        const MonacoRulerOption ruler = MonacoRulerOption(column: 80);
        expect(
          monacoRulerOffsetX(
            ruler,
            typicalHalfwidthCharacterWidth: 8.4,
            scrollLeft: 100,
          ),
          closeTo(80 * 8.4 - 100, 1e-9),
        );
      },
    );

    test('resolveRulerPaintColor: falsy or invalid colors fall back to default', () {
      const Color fallback = Color(0xFF5A5A5A);
      expect(
        resolveRulerPaintColor(const MonacoRulerOption(column: 10), fallback),
        fallback,
      );
      expect(
        resolveRulerPaintColor(
          const MonacoRulerOption(column: 10, color: ''),
          fallback,
        ),
        fallback,
      );
      expect(
        resolveRulerPaintColor(
          const MonacoRulerOption(column: 10, color: 'not-a-color'),
          fallback,
        ),
        fallback,
      );
      expect(
        resolveRulerPaintColor(
          const MonacoRulerOption(column: 10, color: '#F00'),
          fallback,
        ),
        const Color(0xFFFF0000),
      );
      expect(
        resolveRulerPaintColor(
          const MonacoRulerOption(column: 10, color: '#12345678'),
          fallback,
        ),
        const Color(0x78123456),
      );
      final int? rgbaArgb = MonacoColorFormat.parse('rgba(10, 20, 30, 0.5)')
          ?.argb;
      expect(rgbaArgb, isNotNull);
      expect(
        resolveRulerPaintColor(
          const MonacoRulerOption(column: 10, color: 'rgba(10, 20, 30, 0.5)'),
          fallback,
        ),
        Color(rgbaArgb!),
      );
      // 'transparent' is truthy in JS and valid CSS -> draws transparent line.
      expect(
        resolveRulerPaintColor(
          const MonacoRulerOption(column: 10, color: 'transparent'),
          fallback,
        ),
        const Color(0x00000000),
      );
    });

    testWidgets(
      'integer List<int> rulers render at upstream x positions with default color',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _host(
            SemiCodeEditor(
              text: 'hello',
              options: MonacoEditorOptions(rulers: <int>[10, 20]),
            ),
          ),
        );
        await tester.pump();
        final List<_DrawnRect> rects = _paintRulers(tester);
        final double charWidth = _charWidth(tester);
        expect(charWidth, greaterThan(0));
        expect(rects, hasLength(2));
        expect(rects[0].rect.left, closeTo(10 * charWidth, 1e-6));
        expect(rects[1].rect.left, closeTo(20 * charWidth, 1e-6));
        for (final _DrawnRect r in rects) {
          expect(r.rect.width, 1.0);
          expect(r.argb, 0xFFD3D3D3); // vs light editorRuler.foreground
        }
      },
    );

    testWidgets(
      'object ruler colors override default; null color uses theme editorRuler.foreground',
      (WidgetTester tester) async {
        final SemiCodeTheme customTheme = SemiCodeTheme.fromThemeColors(
          const <String, int>{
            'editor.background': 0xFFFFFFFF,
            'editorRuler.foreground': 0xFF112233,
          },
        );
        await tester.pumpWidget(
          _host(
            SemiCodeEditor(
              text: 'hello',
              theme: customTheme,
              options: MonacoEditorOptions(
                rulers: <Object?>[
                  100,
                  <String, Object?>{'column': 50, 'color': '#ff0000'},
                  <String, Object?>{'column': 200, 'color': '#12345678'},
                  <String, Object?>{'column': 25},
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        final List<_DrawnRect> rects = _paintRulers(tester);
        final double charWidth = _charWidth(tester);
        expect(_defaultColor(tester), const Color(0xFF112233));
        for (int i = 0; i < 4; i++) {
          final double column = <double>[25, 50, 100, 200][i];
          expect(rects[i].rect.left, closeTo(column * charWidth, 1e-6));
        }
        expect(rects[0].argb, 0xFF112233); // null -> theme key
        expect(rects[1].argb, 0xFFFF0000); // explicit #ff0000
        expect(rects[2].argb, 0xFF112233); // int entry -> default
        expect(rects[3].argb, 0x78123456); // explicit #rrggbbaa
      },
    );

    testWidgets(
      'dark theme without explicit color uses dark editorRuler.foreground (#5A5A5A)',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _host(
            SemiCodeEditor(
              text: 'hello',
              theme: SemiCodeTheme.vsDark,
              options: MonacoEditorOptions(
                rulers: <Object?>[
                  <String, Object?>{'column': 40, 'color': 'invalid-css'},
                  80,
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        final List<_DrawnRect> rects = _paintRulers(tester);
        expect(rects, hasLength(2));
        expect(rects[0].argb, 0xFF5A5A5A); // invalid -> default
        expect(rects[1].argb, 0xFF5A5A5A);
      },
    );

    testWidgets(
      'column 0 is drawn at content left and extraOptions["rulers"] works',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _host(
            SemiCodeEditor(
              text: 'hello',
              options: MonacoEditorOptions(
                extraOptions: <String, Object?>{
                  'rulers': <Object?>[
                    <String, Object?>{'column': 0, 'color': '#abcdef'},
                    'skip-me',
                    25,
                  ],
                },
              ),
            ),
          ),
        );
        await tester.pump();
        final List<_DrawnRect> rects = _paintRulers(tester);
        final double charWidth = _charWidth(tester);
        expect(rects, hasLength(2));
        expect(rects[0].rect.left, 0.0);
        expect(rects[0].argb, 0xFFABCDEF);
        expect(rects[1].rect.left, closeTo(25 * charWidth, 1e-6));
        expect(rects[1].argb, 0xFFD3D3D3);
      },
    );

    testWidgets(
      'live copyWith update repaints per-ruler colors and positions',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'hello',
          options: MonacoEditorOptions(rulers: const <int>[10]),
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
        await tester.pump();
        expect(_paintRulers(tester), hasLength(1));

        controller.options = controller.options.copyWith(
          rulers: <Map<String, Object?>>[
            <String, Object?>{'column': 15, 'color': '#00ff00'},
          ],
        );
        await tester.pump();
        final List<_DrawnRect> rects = _paintRulers(tester);
        expect(rects, hasLength(1));
        expect(rects.single.rect.left, closeTo(15 * _charWidth(tester), 1e-6));
        expect(rects.single.argb, 0xFF00FF00);

        controller.options = controller.options.copyWith(rulers: const <int>[]);
        await tester.pump();
        expect(
          find.byKey(const ValueKey<String>('monaco-rulers')),
          findsNothing,
        );
      },
    );
  });
}
