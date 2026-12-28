// `editor.renderLineHighlightOnlyWhenFocus` + `editor.inactiveLineHighlightBackground`
// (wave166) — the current-line highlight focus model, ported from upstream:
//
// - src/vs/editor/browser/viewParts/currentLineHighlight/currentLineHighlight.ts:41,68
//   `_renderLineHighlightOnlyWhenFocus = options.get(EditorOption.renderLineHighlightOnlyWhenFocus)`
//   and `_focused = false` initially.
// - currentLineHighlight.ts:116-123 `onFocusChanged(e)`: when
//   `!_renderLineHighlightOnlyWhenFocus` returns false (no repaint); otherwise
//   stores `this._focused = e.isFocused` and returns true.
// - currentLineHighlight.ts:184-189 `_shouldRenderInMargin()`:
//   `(gutter || all) && (!onlyWhenFocus || _focused)`.
// - currentLineHighlight.ts:191-198 `_shouldRenderInContent()`:
//   `(line || all) && _selectionIsEmpty && (!onlyWhenFocus || _focused)`.
// - currentLineHighlight.ts:237-263 theming participant:
//   `.monaco-editor.focused .view-overlays .current-line { background-color:
//   <editor.lineHighlightBackground> }` and `.monaco-editor .view-overlays
//   .current-line { background-color: <editor.inactiveLineHighlightBackground> }`
//   (same pair for `.margin-view-overlays .current-line-margin`), and the
//   `.current-line-exact` border rules under
//   `!lineHighlight || lineHighlight.isTransparent() || theme.defines(editorLineHighlightBorder)`.
// - src/vs/editor/common/core/editorColorRegistry.ts:14-16
//   `editorLineHighlight`, `editorInactiveLineHighlight = registerColor(...,
//   editorLineHighlight)` (default = active) and `editorLineHighlightBorder`.
// - src/vs/editor/common/config/editorOptions.ts:6756-6773
//   `renderLineHighlight` (default `'line'`) and
//   `renderLineHighlightOnlyWhenFocus` (boolean, default `false`).
// - src/vs/editor/common/viewModel/viewModelImpl.ts:246-251
//   `setHasFocus` emits `ViewFocusChangedEvent` on every focus change.
import 'dart:ui'
    show Canvas, Offset, Paint, PaintingStyle, Paragraph, Rect, Size;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/options_registry.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// Records the fill/stroke colours a layer paints.
class _Recorder implements Canvas {
  final List<({Rect rect, Color color, bool stroke})> rects =
      <({Rect rect, Color color, bool stroke})>[];

  List<int> get colors => <int>[for (final r in rects) r.color.toARGB32()];

  @override
  void drawRect(Rect rect, Paint paint) => rects.add((
    rect: rect,
    color: paint.color,
    stroke: paint.style == PaintingStyle.stroke,
  ));

  @override
  void drawParagraph(Paragraph paragraph, Offset offset) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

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
  Range? selection,
  bool focused = true,
}) => EditorLayerContext(
  canvas: canvas,
  document: doc,
  geometry: _geometry(),
  selection: selection ?? Range(1, 1, 1, 1),
  selections: <Range>[selection ?? Range(1, 1, 1, 1)],
  focused: focused,
);

const Color _active = Color(0xFF112233);
const Color _inactive = Color(0xFF445566);
const Color _border = Color(0xFF778899);

Widget _host(Widget child, {double width = 500, double height = 300}) =>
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

SemiCodeTheme _theme({
  int lineHighlight = 0x80112233,
  int inactiveLineHighlight = 0x80445566,
  int lineHighlightBorder = 0xFF778899,
}) => SemiCodeTheme.fromThemeColors(<String, int>{
  'editor.background': 0xFF1E1E1E,
  'editor.foreground': 0xFFD4D4D4,
  'editor.lineHighlightBackground': lineHighlight,
  'editor.inactiveLineHighlightBackground': inactiveLineHighlight,
  'editor.lineHighlightBorder': lineHighlightBorder,
});

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required MonacoEditorOptions options,
  SemiCodeTheme? theme,
  FocusNode? focusNode,
  String text = 'line 1\nline 2\nline 3',
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        theme: theme ?? _theme(),
        focusNode: focusNode,
      ),
    ),
  );
  await tester.pump();
  return controller;
}

/// The current-line layer the underlay stack is painting with (or none when
/// `showCurrentLine` is off).
EditorCurrentLineLayer? _currentLineLayer(WidgetTester tester) {
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    find.byKey(const ValueKey<String>('editor-underlays')),
  );
  final Iterable<EditorCurrentLineLayer> layers = stack.layers
      .whereType<EditorCurrentLineLayer>();
  return layers.isEmpty ? null : layers.single;
}

EditorGutterPainter _gutterPainter(WidgetTester tester) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.byKey(const ValueKey<String>('editor-line-number-gutter')),
  );
  return paint.painter! as EditorGutterPainter;
}

EditorLineNumberGutter _gutterWidget(WidgetTester tester) =>
    tester.widget<EditorLineNumberGutter>(find.byType(EditorLineNumberGutter));

/// `editor-line-number-gutter` rect fills, as (color, style) pairs.
List<({Color color, bool stroke})> _gutterRects(EditorGutterPainter painter) {
  final _Recorder canvas = _Recorder();
  painter.paint(canvas, const Size(80, 100));
  return <({Color color, bool stroke})>[
    for (final r in canvas.rects) (color: r.color, stroke: r.stroke),
  ];
}

void main() {
  group('option: editor.renderLineHighlightOnlyWhenFocus', () {
    test('defaults to false and is a typed field (upstream default false)', () {
      // editorOptions.ts:6770-6773: EditorBooleanOption default false.
      expect(
        MonacoEditorOptions.defaults.renderLineHighlightOnlyWhenFocus,
        isFalse,
      );
      expect(
        MonacoEditorOptions.defaults.optionValue(
          'renderLineHighlightOnlyWhenFocus',
        ),
        isFalse,
      );
      final MonacoEditorOptions options = MonacoEditorOptions(
        renderLineHighlightOnlyWhenFocus: true,
      );
      expect(options.renderLineHighlightOnlyWhenFocus, isTrue);
      expect(options.optionValue('renderLineHighlightOnlyWhenFocus'), isTrue);
    });

    test('round-trips through copyWith, optionValue, == and hashCode', () {
      final MonacoEditorOptions on = MonacoEditorOptions.defaults.copyWith(
        renderLineHighlightOnlyWhenFocus: true,
      );
      expect(on.renderLineHighlightOnlyWhenFocus, isTrue);
      expect(on.optionValue('renderLineHighlightOnlyWhenFocus'), isTrue);
      expect(
        on,
        equals(MonacoEditorOptions(renderLineHighlightOnlyWhenFocus: true)),
      );
      expect(
        on.hashCode,
        MonacoEditorOptions(renderLineHighlightOnlyWhenFocus: true).hashCode,
      );
      final MonacoEditorOptions off = on.copyWith(
        renderLineHighlightOnlyWhenFocus: false,
      );
      expect(off.renderLineHighlightOnlyWhenFocus, isFalse);
      expect(off, equals(MonacoEditorOptions.defaults));
      expect(off == on, isFalse);
    });

    test('renderLineHighlight enum still defaults to line', () {
      expect(
        MonacoEditorOptions.defaults.renderLineHighlight,
        MonacoRenderLineHighlight.line,
      );
    });

    test('registry spec is implemented with a covering test named', () {
      final MonacoOptionSpec spec =
          monacoOptionSpecByKey['renderLineHighlightOnlyWhenFocus']!;
      expect(spec.status, MonacoOptionStatus.implemented);
      expect(spec.type, 'boolean');
      expect(spec.defaultValue, isFalse);
      expect(spec.note, contains('renderLineHighlightOnlyWhenFocus'));
    });
  });

  group(
    'EditorCurrentLineLayer focus model (upstream theming participant)',
    () {
      test(
        'unfocused paints the inactive colour, focused the active colour',
        () {
          final Document doc = Document.create('a\nb\nc');
          addTearDown(doc.dispose);
          const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
            color: _active,
            inactiveColor: _inactive,
          );
          final _Recorder focused = _Recorder();
          layer.paint(_layerContext(focused, doc, focused: true));
          expect(focused.colors, <int>[_active.toARGB32()]);

          final _Recorder unfocused = _Recorder();
          layer.paint(_layerContext(unfocused, doc, focused: false));
          expect(unfocused.colors, <int>[_inactive.toARGB32()]);
        },
      );

      test(
        'inactive colour defaults to the active colour (registry default)',
        () {
          // editorColorRegistry.ts:15: editorInactiveLineHighlight defaults to
          // editorLineHighlight, so an unfocused editor keeps the active fill.
          final Document doc = Document.create('a\nb');
          addTearDown(doc.dispose);
          const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
            color: _active,
          );
          final _Recorder unfocused = _Recorder();
          layer.paint(_layerContext(unfocused, doc, focused: false));
          expect(unfocused.colors, <int>[_active.toARGB32()]);
        },
      );

      test(
        'renderOnFocus (onlyWhenFocus=true) skips the layer while unfocused',
        () {
          // currentLineHighlight.ts:191-198 `_shouldRenderInContent`:
          // `(!onlyWhenFocus || _focused)`.
          final Document doc = Document.create('a\nb');
          addTearDown(doc.dispose);
          const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
            color: _active,
            inactiveColor: _inactive,
            renderOnFocus: true,
          );
          final _Recorder unfocused = _Recorder();
          layer.paint(_layerContext(unfocused, doc, focused: false));
          expect(unfocused.rects, isEmpty);

          final _Recorder focused = _Recorder();
          layer.paint(_layerContext(focused, doc, focused: true));
          expect(focused.colors, <int>[_active.toARGB32()]);
        },
      );

      test('a non-empty selection hides the content highlight', () {
        // currentLineHighlight.ts:191-198: `_selectionIsEmpty` term.
        final Document doc = Document.create('a\nb');
        addTearDown(doc.dispose);
        const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
          color: _active,
          inactiveColor: _inactive,
        );
        final _Recorder canvas = _Recorder();
        layer.paint(
          _layerContext(
            canvas,
            doc,
            selection: Range(1, 1, 1, 2),
            focused: true,
          ),
        );
        expect(canvas.rects, isEmpty);
      });

      test('paints the border even while unfocused', () {
        final Document doc = Document.create('a\nb');
        addTearDown(doc.dispose);
        const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
          color: _active,
          inactiveColor: _inactive,
          borderColor: _border,
        );
        final _Recorder canvas = _Recorder();
        layer.paint(_layerContext(canvas, doc, focused: false));
        expect(canvas.rects, hasLength(2));
        expect(canvas.rects[1].stroke, isTrue);
        expect(canvas.rects[1].color.toARGB32(), _border.toARGB32());
      });
    },
  );

  group('SemiCodeEditor content highlight + focus', () {
    testWidgets(
      'onlyWhenFocus=false: unfocused still paints the inactive colour',
      (WidgetTester tester) async {
        final FocusNode focus = FocusNode();
        addTearDown(focus.dispose);
        await _pumpEditor(
          tester,
          options: MonacoEditorOptions(),
          focusNode: focus,
        );
        // The editor starts unfocused (nothing requested focus).
        focus.unfocus();
        await tester.pump();
        final EditorCurrentLineLayer layer = _currentLineLayer(tester)!;
        expect(layer.color, const Color(0x80112233));
        expect(layer.inactiveColor, const Color(0x80445566));
        expect(layer.renderOnFocus, isFalse);
        final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
          find.byKey(const ValueKey<String>('editor-underlays')),
        );
        expect(stack.focused, isFalse);
      },
    );

    testWidgets(
      'onlyWhenFocus=true: layer skips when unfocused and draws on focus',
      (WidgetTester tester) async {
        final FocusNode focus = FocusNode();
        addTearDown(focus.dispose);
        await _pumpEditor(
          tester,
          options: MonacoEditorOptions(renderLineHighlightOnlyWhenFocus: true),
          focusNode: focus,
        );
        final EditorCurrentLineLayer layer = _currentLineLayer(tester)!;
        expect(layer.renderOnFocus, isTrue);
        expect(layer.inactiveColor, const Color(0x80445566));

        // Focus the editor: the layer stack must rebuild with focused=true.
        focus.requestFocus();
        await tester.pump();
        final EditorLayerStackView focusedStack = tester
            .widget<EditorLayerStackView>(
              find.byKey(const ValueKey<String>('editor-underlays')),
            );
        expect(focusedStack.focused, isTrue);
        expect(_currentLineLayer(tester)!.renderOnFocus, isTrue);

        // Blur again: rebuild must flip focused back to false.
        focus.unfocus();
        await tester.pump();
        final EditorLayerStackView blurredStack = tester
            .widget<EditorLayerStackView>(
              find.byKey(const ValueKey<String>('editor-underlays')),
            );
        expect(blurredStack.focused, isFalse);
      },
    );

    testWidgets(
      'inactiveLineHighlightBackground defaults to lineHighlightBackground',
      (WidgetTester tester) async {
        // editorColorRegistry.ts:15 registers editor.inactiveLineHighlightBackground
        // with editorLineHighlight as default: the built-in tables carry the key
        // as null / absent, so the palette must fall back to currentLine.
        final SemiCodeTheme noInactiveKey = SemiCodeTheme.fromThemeColors(
          const <String, int>{
            'editor.background': 0xFF1E1E1E,
            'editor.foreground': 0xFFD4D4D4,
            'editor.lineHighlightBackground': 0x80112233,
          },
        );
        expect(noInactiveKey.colors.inactiveLineHighlight, isNull);
        final SemiCodeTheme withInactiveKey = _theme();
        expect(
          withInactiveKey.colors.inactiveLineHighlight,
          const Color(0x80445566),
        );
        expect(withInactiveKey.colors.currentLine, const Color(0x80112233));
        await _pumpEditor(
          tester,
          options: MonacoEditorOptions(),
          theme: noInactiveKey,
        );
        final EditorCurrentLineLayer layer = _currentLineLayer(tester)!;
        expect(layer.color, const Color(0x80112233));
        expect(layer.inactiveColor, isNull);
      },
    );

    testWidgets('renderLineHighlight matrix controls content vs margin', (
      WidgetTester tester,
    ) async {
      // currentLineHighlight.ts:184-198: content only for line/all, margin only
      // for gutter/all; the active-line-number colour is independent.
      for (final MonacoRenderLineHighlight mode
          in MonacoRenderLineHighlight.values) {
        await _pumpEditor(
          tester,
          options: MonacoEditorOptions(renderLineHighlight: mode),
        );
        final bool content =
            mode == MonacoRenderLineHighlight.line ||
            mode == MonacoRenderLineHighlight.all;
        final bool margin =
            mode == MonacoRenderLineHighlight.gutter ||
            mode == MonacoRenderLineHighlight.all;
        expect(_currentLineLayer(tester) != null, content, reason: mode.name);
        // Default onlyWhenFocus=false; nothing focused yet, so the margin
        // highlight still shows (the focus gate is `!onlyWhenFocus || focused`).
        expect(
          _gutterWidget(tester).showLineHighlight,
          margin,
          reason: mode.name,
        );
      }
    });

    testWidgets(
      'gutter margin highlight follows focus when onlyWhenFocus=true',
      (WidgetTester tester) async {
        final FocusNode focus = FocusNode();
        addTearDown(focus.dispose);
        await _pumpEditor(
          tester,
          options: MonacoEditorOptions(
            renderLineHighlight: MonacoRenderLineHighlight.all,
            renderLineHighlightOnlyWhenFocus: true,
          ),
          focusNode: focus,
        );

        // Unfocused: `_shouldRenderInMargin()` is false (currentLineHighlight.ts:188).
        expect(_gutterWidget(tester).showLineHighlight, isFalse);
        expect(_gutterWidget(tester).focused, isFalse);

        focus.requestFocus();
        await tester.pump();
        expect(_gutterWidget(tester).showLineHighlight, isTrue);
        expect(_gutterWidget(tester).focused, isTrue);

        focus.unfocus();
        await tester.pump();
        expect(_gutterWidget(tester).showLineHighlight, isFalse);
        expect(_gutterWidget(tester).focused, isFalse);
      },
    );

    testWidgets('gutter margin fill uses the inactive colour when unfocused', (
      WidgetTester tester,
    ) async {
      final FocusNode focus = FocusNode();
      addTearDown(focus.dispose);
      await _pumpEditor(
        tester,
        options: MonacoEditorOptions(
          renderLineHighlight: MonacoRenderLineHighlight.gutter,
        ),
        focusNode: focus,
      );
      focus.unfocus();
      await tester.pump();
      EditorGutterPainter painter = _gutterPainter(tester);
      expect(painter.showLineHighlight, isTrue);
      expect(painter.focused, isFalse);
      expect(painter.inactiveLineHighlightColor, const Color(0x80445566));
      List<({Color color, bool stroke})> rects = _gutterRects(painter);
      expect(
        rects.where((r) => !r.stroke).map((r) => r.color.toARGB32()).toList(),
        <int>[0x80445566],
      );

      focus.requestFocus();
      await tester.pump();
      painter = _gutterPainter(tester);
      expect(painter.focused, isTrue);
      rects = _gutterRects(painter);
      expect(
        rects.where((r) => !r.stroke).map((r) => r.color.toARGB32()).toList(),
        <int>[0x80112233],
      );
    });

    testWidgets(
      'onlyWhenFocus=false keeps the gutter highlight while unfocused',
      (WidgetTester tester) async {
        final FocusNode focus = FocusNode();
        addTearDown(focus.dispose);
        await _pumpEditor(
          tester,
          options: MonacoEditorOptions(
            renderLineHighlight: MonacoRenderLineHighlight.all,
          ),
          focusNode: focus,
        );
        focus.unfocus();
        await tester.pump();
        expect(_gutterWidget(tester).showLineHighlight, isTrue);
        final EditorGutterPainter painter = _gutterPainter(tester);
        final List<int> fills = _gutterRects(painter)
            .where((r) => !r.stroke)
            .map((r) => r.color.toARGB32())
            .toList();
        expect(fills, <int>[0x80445566]);
      },
    );
  });

  group('options changes repaint the layers', () {
    testWidgets(
      'toggling onlyWhenFocus via controller options updates the view',
      (WidgetTester tester) async {
        final FocusNode focus = FocusNode();
        addTearDown(focus.dispose);
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          options: MonacoEditorOptions(),
          focusNode: focus,
        );
        expect(_currentLineLayer(tester)!.renderOnFocus, isFalse);

        controller.options = controller.options.copyWith(
          renderLineHighlightOnlyWhenFocus: true,
        );
        await tester.pump();
        expect(_currentLineLayer(tester)!.renderOnFocus, isTrue);

        controller.options = controller.options.copyWith(
          renderLineHighlightOnlyWhenFocus: false,
        );
        await tester.pump();
        expect(_currentLineLayer(tester)!.renderOnFocus, isFalse);
      },
    );

    testWidgets('changing renderLineHighlight removes/adds the content layer', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        options: MonacoEditorOptions(
          renderLineHighlight: MonacoRenderLineHighlight.line,
        ),
      );
      expect(_currentLineLayer(tester), isNotNull);
      controller.options = controller.options.copyWith(
        renderLineHighlight: MonacoRenderLineHighlight.none,
      );
      await tester.pump();
      expect(_currentLineLayer(tester), isNull);
      controller.options = controller.options.copyWith(
        renderLineHighlight: MonacoRenderLineHighlight.all,
      );
      await tester.pump();
      expect(_currentLineLayer(tester), isNotNull);
    });

    testWidgets('cursor move keeps the highlight on the new line', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        options: MonacoEditorOptions(),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 1)),
      ]);
      await tester.pump();
      final EditorCurrentLineLayer layer = _currentLineLayer(tester)!;
      final _Recorder canvas = _Recorder();
      layer.paint(
        EditorLayerContext(
          canvas: canvas,
          document: controller.model,
          geometry: _geometry(),
          selection: Range(2, 1, 2, 1),
          selections: <Range>[Range(2, 1, 2, 1)],
          focused: false,
        ),
      );
      // Line 2 top = (2-1)*20 = 20; unfocused fill = inactive colour.
      final Iterable<({Rect rect, Color color, bool stroke})> fills = canvas
          .rects
          .where((r) => !r.stroke);
      expect(fills, hasLength(1));
      expect(fills.single.rect.top, 20);
      expect(fills.single.color.toARGB32(), 0x80445566);
    });
  });

  group('theme colour resolution', () {
    test('fromThemeColors resolves editor.inactiveLineHighlightBackground', () {
      final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
        const <String, int>{
          'editor.lineHighlightBackground': 0x80112233,
          'editor.inactiveLineHighlightBackground': 0x80445566,
        },
      );
      expect(theme.colors.currentLine, const Color(0x80112233));
      expect(theme.colors.inactiveLineHighlight, const Color(0x80445566));
    });

    test(
      'built-in vs palette has no line fill and a transparent inactive fill',
      () {
        expect(SemiCodeTheme.vs.colors.currentLine, const Color(0x00000000));
        expect(
          SemiCodeTheme.vs.colors.inactiveLineHighlight,
          const Color(0x00000000),
        );
        expect(
          SemiCodeTheme.vsDark.colors.inactiveLineHighlight,
          const Color(0x00000000),
        );
      },
    );
  });

  group('MonacoEditorView props', () {
    testWidgets('forwards renderLineHighlightOnlyWhenFocus to the layer', (
      WidgetTester tester,
    ) async {
      final Document doc = Document.create('a\nb');
      addTearDown(doc.dispose);
      const EditorLineMetrics metrics = EditorLineMetrics(
        fontSize: 14,
        lineHeight: 20,
        charWidth: 8,
        letterSpacing: 0,
      );
      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            document: doc,
            metrics: metrics,
            textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
            colors: EditorLayerPalettes.light,
            selection: Range(1, 1, 1, 1),
            renderLineHighlightOnlyWhenFocus: true,
            showCurrentLine: true,
          ),
        ),
      );
      final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
        find.byKey(const ValueKey<String>('editor-underlays')),
      );
      final EditorCurrentLineLayer layer = stack.layers
          .whereType<EditorCurrentLineLayer>()
          .single;
      expect(layer.renderOnFocus, isTrue);
    });

    testWidgets('showCurrentLine=false omits the layer even when focused', (
      WidgetTester tester,
    ) async {
      final Document doc = Document.create('a\nb');
      addTearDown(doc.dispose);
      const EditorLineMetrics metrics = EditorLineMetrics(
        fontSize: 14,
        lineHeight: 20,
        charWidth: 8,
        letterSpacing: 0,
      );
      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            document: doc,
            metrics: metrics,
            textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
            colors: EditorLayerPalettes.light,
            selection: Range(1, 1, 1, 1),
            showCurrentLine: false,
          ),
        ),
      );
      final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
        find.byKey(const ValueKey<String>('editor-underlays')),
      );
      expect(stack.layers.whereType<EditorCurrentLineLayer>(), isEmpty);
    });
  });
}
