// `SemiCodeEditor` host wiring for the wave146 `EditorMinimap` layout options
// (MON-F-59) and the live sticky indentation folding-rule wiring (MON-F-55).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `common/config/editorOptions.ts:3512-3534,3576-3586,3703-3710` —
//     `editor.minimap.size` (`proportional`/`fill`/`fit`), `side`
//     (`left`/`right`), `showSlider` (`always`/`mouseover`), `autohide`
//     (`none`/`mouseover`/`scroll`) stringSet validation; defaults
//     `proportional`/`right`/`mouseover`/`none`.
//   * `common/config/editorOptions.ts:2840-3005` — `_computeMinimapLayout`:
//     `minimapLeft = side === 'left' ? 0 : outerWidth - minimapWidth -
//     verticalScrollbarWidth`; `scrollBeyondLastLine` feeds
//     `computeContainedMinimapLineCount` (`:2815-2820`).
//   * `common/config/editorOptions.ts:3099-3105` — when the minimap is on the
//     left (`minimapLeft === 0`), `glyphMarginLeft`, `lineNumbersLeft`,
//     `decorationsLeft` and `contentLeft` each `+= minimapWidth`.
//   * `browser/viewParts/minimap/minimap.ts:1375-1450,1608-1621` and
//     `minimap.css:8-19,38-55` — the minimap owns its pointer/scroll state and
//     decides slider / autohide visibility from it (`showSlider`/`autohide`).
//   * `contrib/stickyScroll/browser/stickyScrollModelProvider.ts:369-388` and
//     `contrib/folding/browser/indentRangeProvider.ts:29-34,126-225` — the
//     indentation candidate reads `model.getOptions().tabSize`, the language's
//     `foldingRules` (`offSide` / `markers`) and `editor.foldingMaximumRegions`.
//
// These tests pin:
//   * nested `editor.minimap.{size,side,showSlider,autohide}` values (via
//     `extraOptions['minimap']`) reach `EditorMinimap` + `MinimapPainter`;
//     unknown values fall back to the defaults; `editor.scrollBeyondLastLine`
//     is forwarded; default layout (proportional/right/mouseover/none) is
//     unchanged;
//   * `showSlider`/`autohide` work live through the `EditorMinimap`'s own
//     state (hover, drag/scroll grace, option refresh);
//   * `side: left` lays the minimap first, shifts glyph margin, line numbers,
//     content, fold controls, the sticky-scroll host and the sticky context
//     menu by `minimapWidth`; `side: right` stays as before; find-widget
//     `rightInset` stays `2 * 14 + minimapWidth` on both sides (upstream
//     `overlayWidgets.ts:183-196` always offsets `right` by minimap width);
//   * live sticky indentation matches the model for `offSide`, `markers` and
//     `foldingMaximumRegions`, and a language-configuration change invalidates
//     the cached scopes so the rows follow the new `foldingRules`.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

import 'upstream_feature_support.dart' show rightClickAt;

const ValueKey<String> _minimapKey = ValueKey<String>('monaco-minimap');
const ValueKey<String> _stickyScrollKey = ValueKey<String>(
  'monaco-sticky-scroll',
);
const ValueKey<String> _stickyMenuKey = ValueKey<String>(
  'monaco-sticky-context-menu',
);

EditorMinimap _minimap(WidgetTester tester) =>
    tester.widget<EditorMinimap>(find.byType(EditorMinimap));

MinimapPainter _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(find.byKey(_minimapKey)).painter!
        as MinimapPainter;

/// The `Opacity` `EditorMinimap` adds for `autohide: mouseover` / `scroll`
/// (upstream sets `opacity: 0` on the whole minimap node).
Opacity? _minimapOpacity(WidgetTester tester) {
  final Finder finder = find.descendant(
    of: find.byType(EditorMinimap),
    matching: find.byType(Opacity),
  );
  if (finder.evaluate().isEmpty) return null;
  return tester.widget<Opacity>(finder.first);
}

Future<TestGesture> _hoverAt(WidgetTester tester, Offset position) async {
  final TestGesture mouse = await tester.createGesture(
    kind: PointerDeviceKind.mouse,
  );
  addTearDown(mouse.removePointer);
  await mouse.addPointer();
  await mouse.moveTo(position);
  await tester.pump();
  return mouse;
}

Widget _host(Widget child, {double width = 500, double height = 240}) =>
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, height: height, child: child),
          ),
        ),
      ),
    );

class _Harness {
  _Harness(this.controller, this.scroll);

  final MonacoEditorController controller;
  final EditorScrollState scroll;
}

Future<_Harness> _mount(
  WidgetTester tester, {
  String text = 'const a = 1;\nconst b = 2;\nconst c = 3;',
  String languageId = 'plaintext',
  MonacoEditorOptions? options,
  List<FoldingRegion>? foldingRegions,
  LanguageConfigurationService? languageConfigurationService,
  double width = 500,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: options ?? MonacoEditorOptions(),
    languageConfigurations: languageConfigurationService?.registry,
    languageConfigurationService: languageConfigurationService,
  );
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(() {
    controller.dispose();
    scroll.dispose();
    languageConfigurationService?.dispose();
  });
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        scrollState: scroll,
        foldingRegions: foldingRegions,
      ),
      width: width,
    ),
  );
  await tester.pump();
  return _Harness(controller, scroll);
}

/// Serialises a nested `extraOptions['minimap']` override.
MonacoEditorOptions _minimapOptions(
  Map<String, Object?> minimap, {
  bool? scrollBeyondLastLine,
  bool glyphMargin = false,
  int? foldingMaximumRegions,
}) => MonacoEditorOptions(
  glyphMargin: glyphMargin,
  scrollBeyondLastLine: scrollBeyondLastLine ?? true,
  foldingMaximumRegions: foldingMaximumRegions ?? 5000,
  extraOptions: <String, Object?>{
    'minimap': <String, Object?>{...minimap},
  },
);

ValueKey<String> _stickyRowKey(int line) =>
    ValueKey<String>('monaco-sticky-line-$line');

Finder _stickyRow(int line) => find.byKey(_stickyRowKey(line));

/// Every `monaco-sticky-line-N` row key, ignoring the background/text/fold keys
/// that share the prefix.
Finder _stickyRows() => find.byWidgetPredicate((Widget widget) {
  final Key? key = widget.key;
  if (key is! ValueKey<String>) return false;
  final String value = key.value;
  return value.startsWith('monaco-sticky-line-') &&
      !value.startsWith('monaco-sticky-line-bg-') &&
      !value.startsWith('monaco-sticky-line-text-') &&
      !value.startsWith('monaco-sticky-fold-');
});

Finder _rowText(int rowLine, String text) =>
    find.descendant(of: _stickyRow(rowLine), matching: find.text(text));

/// Upstream `indentRangeProvider.test.ts` "Fold Whitespace Python": the blank
/// lines 6-7 stay inside the blocks (offSide false → ends 7) or belong to the
/// next block (offSide true → ends 5).
const String _pythonText =
    'def a:\n  pass\n   \n  def b:\n    pass\n  \n      \n'
    'def c: # since there was a deintent here';

/// Upstream `indentRangeProvider.test.ts` nested regions fixture: indent 0
/// throughout, so only `foldingRules.markers` produce scopes (1..4, 5..7).
const String _markerText =
    '#region A\nline 2\nline 3\n#endregion\n#region B\nline 6\n#endregion';

/// Upstream `indentRangeProvider.test.ts` Java fixture: ranges
/// `(1,9), (2,4), (7,8), (11,12)` under the default limit and
/// `(1,9), (2,4), (11,12)` / `(1,9)` / `(1,9)` under limits 3 / 2 / 1.
const String _javaText =
    'class A {\n  void foo() {\n    console.log();\n    console.log();\n'
    '  }\n\n  void bar() {\n    console.log();\n  }\n}\n'
    'interface B {\n  void bar();\n}';

/// 9 lines with nested scopes root (1..8) > child (2..7).
const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

const LanguageConfiguration _plainConfiguration = LanguageConfiguration();

const LanguageConfiguration _offSideConfiguration = LanguageConfiguration(
  foldingRules: FoldingRules(offSide: true),
);

const LanguageConfiguration _markerConfiguration = LanguageConfiguration(
  foldingRules: FoldingRules(
    markers: FoldingMarkers(start: r'^\s*#region\b', end: r'^\s*#endregion\b'),
  ),
);

/// Reads the row height and scrolls to [lines] lines; the sticky rows only
/// appear once the viewport is inside the scope.
Future<double> _scrollToLines(
  WidgetTester tester,
  EditorScrollState scroll,
  double lines,
) async {
  scroll.setScrollPosition(top: 1);
  await tester.pump();
  final double lineHeight = tester.getSize(_stickyRow(1)).height;
  scroll.setScrollPosition(top: lines * lineHeight);
  await tester.pump();
  return lineHeight;
}

void main() {
  setUp(() {
    clearFontMeasurementCache();
    MonacoThemes.resetForTesting();
    MonacoThemeService.resetForTesting();
  });
  tearDown(() {
    MonacoThemeService.resetForTesting();
    MonacoThemes.resetForTesting();
    clearFontMeasurementCache();
  });

  group('nested editor.minimap options reach EditorMinimap/MinimapPainter', () {
    testWidgets(
      'defaults stay proportional/right/mouseover/none and the default layout '
      'is unchanged',
      (WidgetTester tester) async {
        await _mount(tester);

        final EditorMinimap minimap = _minimap(tester);
        final MinimapPainter painter = _painter(tester);
        expect(minimap.size, MinimapSize.proportional);
        expect(minimap.side, MinimapSide.right);
        expect(minimap.showSlider, MinimapShowSlider.mouseover);
        expect(minimap.autohide, MinimapAutohide.none);
        expect(minimap.scrollBeyondLastLine, isTrue);
        expect(painter.size, MinimapSize.proportional);
        expect(painter.side, MinimapSide.right);
        expect(painter.showSlider, MinimapShowSlider.mouseover);
        expect(painter.autohide, MinimapAutohide.none);
        expect(painter.scrollBeyondLastLine, isTrue);
        // The painter carries the editor's outer width (`editorOptions.ts:
        // 3017`), not the one-strip Row slot it is laid out in.
        expect(
          painter.outerWidth,
          tester.getSize(find.byType(SemiCodeEditor)).width,
        );
        expect(
          painter.layoutInfoFor(Size(minimap.width, 240)).size,
          MinimapSize.proportional,
        );

        // `autohide: none` paints the map; `showSlider: mouseover` without a
        // hover hides the slider.
        expect(painter.isMinimapVisible, isTrue);
        expect(painter.isSliderVisible, isFalse);
        expect(_minimapOpacity(tester), isNull);

        // Default side right: the strip sits at `minimapLeft`
        // (`editorOptions.ts:2999`) — one scrollbar width short of the
        // editor's edge — and overlays the text view, which runs to the edge
        // like upstream's scrollable element (`editorScrollbar.ts:104-117`).
        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        final Rect minimapRect = tester.getRect(find.byKey(_minimapKey));
        expect(minimapRect.right, closeTo(editorRect.right - 14, 0.01));
        expect(minimapRect.width, closeTo(minimap.width, 0.01));
        expect(
          tester.getRect(find.byType(MonacoEditorView)).right,
          closeTo(editorRect.right, 0.01),
        );
        expect(minimapRect.height, closeTo(editorRect.height, 0.01));
      },
    );

    testWidgets('nested extraOptions minimap size/side/showSlider/autohide and '
        'editor.scrollBeyondLastLine reach both the widget and the painter', (
      WidgetTester tester,
    ) async {
      await _mount(
        tester,
        text: _javaText,
        options: _minimapOptions(<String, Object?>{
          'size': 'fill',
          'side': 'left',
          'showSlider': 'always',
          'autohide': 'scroll',
        }, scrollBeyondLastLine: false),
      );

      final EditorMinimap minimap = _minimap(tester);
      final MinimapPainter painter = _painter(tester);
      expect(minimap.size, MinimapSize.fill);
      expect(painter.size, MinimapSize.fill);
      expect(minimap.side, MinimapSide.left);
      expect(painter.side, MinimapSide.left);
      expect(minimap.showSlider, MinimapShowSlider.always);
      expect(painter.showSlider, MinimapShowSlider.always);
      expect(minimap.autohide, MinimapAutohide.scroll);
      expect(painter.autohide, MinimapAutohide.scroll);
      expect(minimap.scrollBeyondLastLine, isFalse);
      expect(painter.scrollBeyondLastLine, isFalse);

      // The layout follows the selected mode: `fill` with the scroll tail
      // disabled lays the whole document out statically in the editor height
      // (no `viewportHeight - lineHeight` extra lines).
      final MinimapLayoutInfo info = painter.layoutInfoFor(
        Size(minimap.width, 240),
      );
      expect(info.size, MinimapSize.fill);
      expect(info.side, MinimapSide.left);
      expect(info.minimapHeightIsEditorHeight, isTrue);
      expect(info.scrollBeyondLastLine, isFalse);
      expect(info.minimapLeft, 0);

      // `autohide: scroll` starts hidden, so the always-slider is hidden with
      // the whole map until a scroll activates it.
      expect(painter.isMinimapVisible, isFalse);
      expect(painter.isSliderVisible, isFalse);
    });

    testWidgets(
      'unknown nested minimap values fall back to the upstream defaults',
      (WidgetTester tester) async {
        await _mount(
          tester,
          options: _minimapOptions(<String, Object?>{
            'size': 'giant',
            'side': 'middle',
            'showSlider': 'sometimes',
            'autohide': 'forever',
          }),
        );

        final EditorMinimap minimap = _minimap(tester);
        final MinimapPainter painter = _painter(tester);
        expect(minimap.size, MinimapSize.proportional);
        expect(minimap.side, MinimapSide.right);
        expect(minimap.showSlider, MinimapShowSlider.mouseover);
        expect(minimap.autohide, MinimapAutohide.none);
        expect(painter.size, MinimapSize.proportional);
        expect(painter.side, MinimapSide.right);
        expect(painter.showSlider, MinimapShowSlider.mouseover);
        expect(painter.autohide, MinimapAutohide.none);
        // The invalid `side` did not move the strip: default right layout.
        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        expect(
          tester.getRect(find.byKey(_minimapKey)).right,
          closeTo(editorRect.right - 14, 0.01),
        );
      },
    );

    testWidgets(
      'minimap options are read live from a controller options change',
      (WidgetTester tester) async {
        final _Harness h = await _mount(tester);
        expect(_minimap(tester).size, MinimapSize.proportional);
        expect(_minimap(tester).side, MinimapSide.right);
        expect(_painter(tester).isSliderVisible, isFalse);

        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        h.controller.options = h.controller.options.copyWith(
          scrollBeyondLastLine: false,
          extraOptions: <String, Object?>{
            'minimap': <String, Object?>{
              'size': 'fit',
              'side': 'left',
              'showSlider': 'always',
              'autohide': 'none',
            },
          },
        );
        await tester.pump();

        final EditorMinimap minimap = _minimap(tester);
        final MinimapPainter painter = _painter(tester);
        expect(minimap.size, MinimapSize.fit);
        expect(painter.size, MinimapSize.fit);
        expect(minimap.side, MinimapSide.left);
        expect(painter.side, MinimapSide.left);
        expect(minimap.showSlider, MinimapShowSlider.always);
        expect(painter.showSlider, MinimapShowSlider.always);
        expect(minimap.autohide, MinimapAutohide.none);
        expect(painter.autohide, MinimapAutohide.none);
        expect(minimap.scrollBeyondLastLine, isFalse);
        expect(painter.scrollBeyondLastLine, isFalse);
        // `showSlider: always` paints the slider immediately on the next frame.
        expect(painter.isSliderVisible, isTrue);
        // `side: left` moved the strip to the editor's leading edge.
        expect(
          tester.getRect(find.byKey(_minimapKey)).left,
          closeTo(editorRect.left, 0.01),
        );
      },
    );
  });

  group('showSlider / autohide live visibility through the host', () {
    testWidgets(
      'showSlider: mouseover reveals the slider on hover and after a scroll '
      'and hides it again',
      (WidgetTester tester) async {
        final _Harness h = await _mount(tester);
        expect(_painter(tester).pointerOver, isFalse);
        expect(_painter(tester).isSliderVisible, isFalse);

        final TestGesture mouse = await _hoverAt(
          tester,
          tester.getCenter(find.byKey(_minimapKey)),
        );
        expect(_painter(tester).pointerOver, isTrue);
        expect(_painter(tester).isSliderVisible, isTrue);

        await mouse.moveTo(const Offset(900, 700));
        await tester.pump();
        expect(_painter(tester).pointerOver, isFalse);
        expect(_painter(tester).isSliderVisible, isFalse);

        // A scroll keeps `.slider-scrolling` for 500ms (with the pointer away).
        h.scroll.setScrollPosition(top: 30);
        await tester.pump();
        expect(_painter(tester).sliderScrolling, isTrue);
        expect(_painter(tester).isSliderVisible, isTrue);
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(_painter(tester).sliderScrolling, isFalse);
        expect(_painter(tester).isSliderVisible, isFalse);

        await mouse.removePointer();
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'autohide: mouseover hides the map and its slider until the pointer '
      'enters, and hides them again on exit',
      (WidgetTester tester) async {
        await _mount(
          tester,
          options: _minimapOptions(<String, Object?>{'autohide': 'mouseover'}),
        );
        MinimapPainter painter = _painter(tester);
        expect(painter.autohide, MinimapAutohide.mouseover);
        expect(painter.isMinimapVisible, isFalse);
        expect(painter.isSliderVisible, isFalse);
        expect(_minimapOpacity(tester)?.opacity, 0);

        final TestGesture mouse = await _hoverAt(
          tester,
          tester.getCenter(find.byKey(_minimapKey)),
        );
        painter = _painter(tester);
        expect(painter.pointerOver, isTrue);
        expect(painter.isMinimapVisible, isTrue);
        expect(_minimapOpacity(tester)?.opacity, 1);

        await mouse.moveTo(const Offset(900, 700));
        await tester.pump();
        painter = _painter(tester);
        expect(painter.isMinimapVisible, isFalse);
        expect(_minimapOpacity(tester)?.opacity, 0);

        await mouse.removePointer();
        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
      'autohide: scroll shows the map on a scroll for 500ms, stays visible '
      'while hovered and hides after the pointer leaves',
      (WidgetTester tester) async {
        final _Harness h = await _mount(
          tester,
          options: _minimapOptions(<String, Object?>{
            'autohide': 'scroll',
            'showSlider': 'always',
          }),
        );
        expect(_painter(tester).autohide, MinimapAutohide.scroll);
        expect(_painter(tester).showSlider, MinimapShowSlider.always);
        expect(_painter(tester).isMinimapVisible, isFalse);
        expect(_painter(tester).isSliderVisible, isFalse);
        expect(_minimapOpacity(tester)?.opacity, 0);

        // A scroll activates `.active` / `autohideScrollActive` for 500ms.
        h.scroll.setScrollPosition(top: 10);
        await tester.pump();
        expect(_painter(tester).autohideScrollActive, isTrue);
        expect(_painter(tester).isMinimapVisible, isTrue);
        expect(_painter(tester).isSliderVisible, isTrue);
        expect(_minimapOpacity(tester)?.opacity, 1);

        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(_painter(tester).autohideScrollActive, isFalse);
        expect(_painter(tester).isMinimapVisible, isFalse);

        // Scroll again and hover the map: it stays visible past the 500ms
        // grace period (`_hideImmediatelyIfMouseIsOutside` re-checks).
        h.scroll.setScrollPosition(top: 30);
        await tester.pump();
        expect(_painter(tester).isMinimapVisible, isTrue);
        final TestGesture mouse = await _hoverAt(
          tester,
          tester.getCenter(find.byKey(_minimapKey)),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        expect(_painter(tester).isMinimapVisible, isTrue);

        // Leaving the map starts the 500ms hide delay again.
        await mouse.moveTo(const Offset(900, 700));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        expect(_painter(tester).isMinimapVisible, isFalse);

        await mouse.removePointer();
        await tester.pumpWidget(const SizedBox());
      },
    );
  });

  group('side: left editor layout (upstream editorOptions.ts:3099-3105)', () {
    testWidgets(
      'minimap becomes the first Row child; glyph margin, line numbers, text '
      'view and fold controls all shift right by minimapWidth',
      (WidgetTester tester) async {
        await _mount(
          tester,
          text: 'a\nb\nc\nd',
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 3),
          ],
          options: _minimapOptions(<String, Object?>{
            'side': 'left',
          }, glyphMargin: true),
        );

        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        final EditorMinimap minimap = _minimap(tester);
        final Rect minimapRect = tester.getRect(find.byKey(_minimapKey));
        final EditorGlyphMargin glyph = tester.widget<EditorGlyphMargin>(
          find.byType(EditorGlyphMargin),
        );
        final EditorLineNumberGutter gutter = tester
            .widget<EditorLineNumberGutter>(
              find.byType(EditorLineNumberGutter),
            );
        final Rect glyphRect = tester.getRect(find.byType(EditorGlyphMargin));
        final Rect gutterRect = tester.getRect(
          find.byType(EditorLineNumberGutter),
        );
        final Rect viewRect = tester.getRect(find.byType(MonacoEditorView));

        expect(minimap.side, MinimapSide.left);
        expect(_painter(tester).side, MinimapSide.left);
        expect(minimapRect.left, closeTo(editorRect.left, 0.01));
        expect(minimapRect.width, closeTo(minimap.width, 0.01));
        expect(minimapRect.height, closeTo(editorRect.height, 0.01));
        expect(_painter(tester).outerWidth, editorRect.width);
        expect(
          _painter(tester)
              .layoutInfoFor(Size(minimap.width, editorRect.height))
              .minimapLeft,
          0,
        );

        // The Row order is minimap → glyph margin → line numbers → content.
        expect(glyphRect.left, closeTo(minimapRect.right, 0.01));
        expect(glyphRect.width, closeTo(glyph.width, 0.01));
        expect(gutterRect.left, closeTo(glyphRect.right, 0.01));
        expect(gutterRect.width, closeTo(gutter.width, 0.01));
        expect(viewRect.left, closeTo(gutterRect.right, 0.01));
        expect(viewRect.right, closeTo(editorRect.right, 0.01));
        expect(
          viewRect.width,
          closeTo(
            editorRect.width - minimap.width - glyph.width - gutter.width,
            0.01,
          ),
        );

        // The fold-control overlay lives in editor-root coordinates: its icon
        // is centred in the trailing 16px of the gutter, offset by the leading
        // minimap (before wave147 it stayed at gutter - 16 and drifted into the
        // minimap).
        final Rect foldRect = tester.getRect(
          find.byKey(const ValueKey<String>('monaco-fold-toggle-visible-1')),
        );
        expect(
          foldRect.left,
          closeTo(minimapRect.right + glyph.width + gutter.width - 16, 0.01),
        );
        final Rect foldHoverRect = tester.getRect(
          find.byKey(const ValueKey<String>('monaco-fold-controls-hover')),
        );
        // Upstream `.margin-view-overlays:hover .codicon` covers the whole
        // margin strip (`contentLeft` = glyph margin + line numbers + line
        // decorations), starting at the glyph margin right after the left
        // minimap — not just the line-number gutter.
        expect(foldHoverRect.left, closeTo(glyphRect.left, 0.01));
        expect(foldHoverRect.width, closeTo(glyph.width + gutter.width, 0.01));
        expect(
          find.byKey(const ValueKey<String>('monaco-fold-toggle-1')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'side: right keeps the pre-wave147 layout and left/right give the text '
      'view the same content width (upstream contentWidth = remainingWidth - '
      'minimapWidth)',
      (WidgetTester tester) async {
        // `side: right` (default): gutter first, minimap trailing, fold icon
        // sits in the gutter at the editor root's leading edge.
        await _mount(
          tester,
          text: 'a\nb\nc\nd',
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 3),
          ],
          options: _minimapOptions(<String, Object?>{
            'side': 'right',
          }, glyphMargin: true),
        );
        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        final Rect rightMinimap = tester.getRect(find.byKey(_minimapKey));
        final EditorGlyphMargin glyph = tester.widget<EditorGlyphMargin>(
          find.byType(EditorGlyphMargin),
        );
        final EditorLineNumberGutter gutter = tester
            .widget<EditorLineNumberGutter>(
              find.byType(EditorLineNumberGutter),
            );
        final Rect glyphRect = tester.getRect(find.byType(EditorGlyphMargin));
        final Rect rightView = tester.getRect(find.byType(MonacoEditorView));
        expect(rightMinimap.right, closeTo(editorRect.right - 14, 0.01));
        expect(glyphRect.left, closeTo(editorRect.left, 0.01));
        expect(rightView.left, closeTo(glyphRect.right + gutter.width, 0.01));
        expect(rightView.right, closeTo(editorRect.right, 0.01));
        final Rect rightFoldRect = tester.getRect(
          find.byKey(const ValueKey<String>('monaco-fold-toggle-visible-1')),
        );
        expect(
          rightFoldRect.left,
          closeTo(editorRect.left + glyph.width + gutter.width - 16, 0.01),
        );

        // `side: left`: same content width, shifted right by the minimap.
        await _mount(
          tester,
          text: 'a\nb\nc\nd',
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 3),
          ],
          options: _minimapOptions(<String, Object?>{
            'side': 'left',
          }, glyphMargin: true),
        );
        final Rect leftMinimap = tester.getRect(find.byKey(_minimapKey));
        final Rect leftView = tester.getRect(find.byType(MonacoEditorView));
        expect(leftMinimap.left, closeTo(editorRect.left, 0.01));
        expect(leftMinimap.width, closeTo(rightMinimap.width, 0.01));
        // The boxes differ by the strip's slot — upstream's scrollable is
        // `contentWidth + minimapWidth` wide on the right and `contentWidth`
        // wide on the left (`editorScrollbar.ts:114-116`) — while the
        // content width the text gets is the same number on both sides
        // (`contentWidth = remainingWidth - minimapWidth`,
        // `editorOptions.ts:3110`).
        expect(
          leftView.width,
          closeTo(rightView.width - rightMinimap.width, 0.01),
        );
        expect(
          leftView.left,
          closeTo(rightView.left + leftMinimap.width, 0.01),
        );
      },
    );

    testWidgets(
      'side: left keeps the sticky host left-anchored; its rows still take '
      'the minimap inset',
      (WidgetTester tester) async {
        final _Harness h = await _mount(
          tester,
          text: _nestedText,
          options: _minimapOptions(<String, Object?>{'side': 'left'}),
        );
        h.scroll.setScrollPosition(top: 100);
        await tester.pump();

        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        final Rect minimapRect = tester.getRect(find.byKey(_minimapKey));
        final Rect stickyRect = tester.getRect(find.byKey(_stickyScrollKey));
        // Upstream `stickyScrollWidget.ts:193`: the host is
        // `layoutInfo.width - verticalScrollbarWidth` wide and left-anchored
        // (`stickyScroll.css:11`), so `minimap.side` moves neither edge — the
        // strip covers the host's leading `minimapWidth` px instead
        // (`view.ts:289-290`).
        expect(stickyRect.left, closeTo(editorRect.left, 0.01));
        expect(stickyRect.right, closeTo(editorRect.right - 14, 0.01));
        expect(
          stickyRect.width,
          closeTo(editorRect.width - 14, 0.01),
        );
        // The rows still render inside the shifted host, and their gutter
        // column lines up with the editor's real gutter (not the minimap).
        expect(_stickyRow(1), findsOneWidget);
        expect(_rowText(1, 'root'), findsOneWidget);
        expect(_stickyRow(2), findsOneWidget);
        final Rect rowRect = tester.getRect(_stickyRow(2));
        final Rect gutterRect = tester.getRect(
          find.byType(EditorLineNumberGutter),
        );
        expect(rowRect.left, closeTo(minimapRect.right, 0.01));
        expect(rowRect.left, closeTo(gutterRect.left, 0.01));
      },
    );

    testWidgets(
      'the Find bar keeps right = 2 * verticalScrollbarWidth + minimapWidth on '
      'both sides (upstream overlayWidgets.ts:183-196 does not depend on side)',
      (WidgetTester tester) async {
        Future<Rect> showFind(MonacoEditorController controller) async {
          expect(
            controller.executeCommand(
              'editor.actions.findWithArgs',
              <String, Object?>{'searchString': 'foo'},
            ),
            isTrue,
          );
          await tester.pump();
          await tester.pump();
          final Finder search = find.byKey(
            const ValueKey<String>('monaco-find-search'),
          );
          expect(search, findsOneWidget);
          return tester.getRect(
            find.ancestor(of: search, matching: find.byType(Material)).last,
          );
        }

        // `side: left`: the bar still sits `2 * 14 + minimapWidth` from the
        // editor's right edge, even though the minimap is on the left.
        final _Harness left = await _mount(
          tester,
          text: 'foo bar\nfoo',
          options: _minimapOptions(<String, Object?>{'side': 'left'}),
        );
        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        final double minimapWidth = _minimap(tester).width;
        final Rect leftBar = await showFind(left.controller);
        expect(
          leftBar.right,
          closeTo(editorRect.right - 2 * 14 - minimapWidth, 0.01),
        );

        // `side: right`: the same inset from the same right edge.
        await tester.pumpWidget(const SizedBox());
        final _Harness right = await _mount(
          tester,
          text: 'foo bar\nfoo',
          options: _minimapOptions(<String, Object?>{'side': 'right'}),
        );
        final Rect rightBar = await showFind(right.controller);
        expect(
          rightBar.right,
          closeTo(editorRect.right - 2 * 14 - minimapWidth, 0.01),
        );
      },
    );

    testWidgets(
      'side: left sticky-scroll context menu is anchored at the pointer in '
      'editor-root coordinates and clamps inside the sticky host',
      (WidgetTester tester) async {
        final _Harness h = await _mount(
          tester,
          text: _nestedText,
          options: _minimapOptions(<String, Object?>{'side': 'left'}),
        );
        h.scroll.setScrollPosition(top: 100);
        await tester.pump();

        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        final Rect minimapRect = tester.getRect(find.byKey(_minimapKey));
        final Rect stickyRect = tester.getRect(find.byKey(_stickyScrollKey));
        expect(stickyRect.left, closeTo(editorRect.left, 0.01),
            reason: 'the host is left-anchored on both sides '
                '(`stickyScrollWidget.ts:193`)');
        // …so with `side: left` the strip covers the host's head instead of
        // starting where the host does (`view.ts:289-290`).
        expect(minimapRect.left, closeTo(stickyRect.left, 0.01));
        expect(minimapRect.right, lessThan(stickyRect.right));

        // Interior secondary press: the menu opens exactly at the pointer,
        // which is in editor coordinates (the old code used the sticky host's
        // local x, placing the menu minimapWidth too far left).
        final Offset pointer =
            tester.getTopLeft(find.byKey(_stickyRowKey(2))) +
            const Offset(60, 10);
        await rightClickAt(tester, pointer);
        expect(find.byKey(_stickyMenuKey), findsOneWidget);
        Rect menuRect = tester.getRect(find.byKey(_stickyMenuKey));
        expect(menuRect.left, closeTo(pointer.dx, 0.5));
        expect(menuRect.top, closeTo(pointer.dy, 0.5));

        // The sticky menu barrier covers the editor: a primary press outside
        // the menu closes it (the editor is not focused in this harness).
        await tester.tapAt(const Offset(250, 235));
        await tester.pump();
        expect(find.byKey(_stickyMenuKey), findsNothing);

        // Press at the sticky host's right edge: the clamp keeps the 196px
        // menu inside the sticky host (its right edge is the editor's right
        // edge with the minimap on the left).
        final Rect row2 = tester.getRect(_stickyRow(2));
        await rightClickAt(
          tester,
          Offset(stickyRect.right - 4, row2.center.dy),
        );
        expect(find.byKey(_stickyMenuKey), findsOneWidget);
        menuRect = tester.getRect(find.byKey(_stickyMenuKey));
        expect(menuRect.left, closeTo(editorRect.right - 196, 0.5));
        expect(menuRect.right, closeTo(editorRect.right, 0.5));

        await tester.tapAt(const Offset(250, 235));
        await tester.pump();
        expect(find.byKey(_stickyMenuKey), findsNothing);
      },
    );

    testWidgets(
      'side: right keeps the sticky host spanning left: 0 … editor - '
      'verticalScrollbarWidth',
      (WidgetTester tester) async {
        final _Harness h = await _mount(
          tester,
          text: _nestedText,
          options: _minimapOptions(<String, Object?>{'side': 'right'}),
        );
        h.scroll.setScrollPosition(top: 100);
        await tester.pump();

        final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
        final Rect minimapRect = tester.getRect(find.byKey(_minimapKey));
        final Rect stickyRect = tester.getRect(find.byKey(_stickyScrollKey));
        expect(stickyRect.left, closeTo(editorRect.left, 0.01));
        // Upstream `stickyScrollWidget.ts:193`: the host is the editor minus
        // the vertical bar, i.e. it runs *under* the strip
        // (`view.ts:289-290` paints the minimap over it) rather than stopping
        // at `minimapLeft` (`editorOptions.ts:2999`).
        expect(
          stickyRect.right,
          closeTo(editorRect.right - 14, 0.01),
        );
        expect(
          stickyRect.width,
          closeTo(editorRect.width - 14, 0.01),
        );
        // The strip's right edge and the host's coincide: both stop where the
        // vertical bar starts (`verticalScrollbar.ts:76-81`).
        expect(minimapRect.right, closeTo(stickyRect.right, 0.01));
        expect(_rowText(1, 'root'), findsOneWidget);
      },
    );
  });

  group('F-55 live sticky indentation folding-rule wiring', () {
    testWidgets('offSide rules change the live indentation scopes; a language-'
        'configuration change invalidates the cached scopes', (
      WidgetTester tester,
    ) async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register('mylang', _plainConfiguration);
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      final _Harness h = await _mount(
        tester,
        text: _pythonText,
        languageId: 'mylang',
        languageConfigurationService: service,
      );
      expect(registry.get('mylang'), same(_plainConfiguration));

      // offSide false: ranges 1..7, 4..7. At 4.5 lines the root row and the
      // nested `def b` row both stick (its scope ends below the viewport top).
      await _scrollToLines(tester, h.scroll, 4.5);
      expect(_stickyRows(), findsNWidgets(2));
      expect(_rowText(1, 'def a:'), findsOneWidget);
      expect(_rowText(4, '  def b:'), findsOneWidget);
      expect(_rowText(7, '      '), findsNothing);

      // Shift+hover the nested row previews its scope's end line
      // (`end + 1` = line 8, `def c: …`), matching the model's range 4..7.
      final TestGesture mouse = await _hoverAt(
        tester,
        tester.getCenter(_stickyRow(4)),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(
        _rowText(4, 'def c: # since there was a deintent here'),
        findsOneWidget,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(_stickyRow(4), findsOneWidget);
      await mouse.removePointer();

      // Replace the language configuration with `offSide: true` on the same
      // language/text/version: ranges become 1..5, 4..5, so at 4.5 lines the
      // nested row (ending at line 5, above the viewport top) disappears.
      // The rendered rows change without any document/language/tabSize
      // change, proving the cache was invalidated and recomputed with the
      // new `foldingRules`.
      final registration = registry.register('mylang', _offSideConfiguration);
      await tester.pump();
      expect(h.controller.languageConfiguration?.foldingRules?.offSide, isTrue);
      expect(_stickyRows(), findsNWidgets(1));
      expect(_rowText(1, 'def a:'), findsOneWidget);
      expect(_stickyRow(4), findsNothing);

      // Shift+hover row 1 now previews the offSide scope end (line 6).
      final TestGesture mouse2 = await _hoverAt(
        tester,
        tester.getCenter(_stickyRow(1)),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(_rowText(1, '6'), findsOneWidget);
      expect(
        _rowText(1, 'def c: # since there was a deintent here'),
        findsNothing,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      // Switching back to the plain configuration restores the nested row.
      registration();
      await tester.pump();
      expect(
        h.controller.languageConfiguration?.foldingRules?.offSide,
        isNot(isTrue),
      );
      expect(_stickyRows(), findsNWidgets(2));
      expect(_rowText(4, '  def b:'), findsOneWidget);

      await mouse2.removePointer();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'a language configuration with foldingRules.markers creates live '
      'sticky scopes from #region/#endregion; without the rules there are none',
      (WidgetTester tester) async {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry()
              ..register('mylang', _plainConfiguration);
        final LanguageConfigurationService service =
            LanguageConfigurationService(registry: registry);
        final _Harness h = await _mount(
          tester,
          text: _markerText,
          languageId: 'mylang',
          languageConfigurationService: service,
        );

        // The marker ranges are (1..4) and (5..7) with indent 0 throughout. At
        // 4.5 lines the second region's `#region B` (line 5) is sticky.
        final markerRegistration = registry.register(
          'mylang',
          _markerConfiguration,
        );
        await tester.pump();
        expect(registry.get('mylang'), same(_markerConfiguration));
        final double lineHeight = await _scrollToLines(tester, h.scroll, 4.5);
        expect(_stickyRows(), findsNWidgets(1));
        expect(_rowText(5, '#region B'), findsOneWidget);
        expect(lineHeight, greaterThan(0));

        // Without markers, computeIndentationScopes yields no ranges for this
        // flat text, so the live editor shows no sticky rows. Disposing the
        // marker registration falls back to the plain configuration registered
        // before it (the registry composes fields; re-registering an empty
        // configuration alone would keep the marker rules).
        markerRegistration();
        await tester.pump();
        expect(h.controller.languageConfiguration?.foldingRules, isNull);
        expect(_stickyRows(), findsNothing);

        // Registering the markers again brings the region row back.
        registry.register('mylang', _markerConfiguration);
        await tester.pump();
        h.scroll.setScrollPosition(top: 4.5 * lineHeight);
        await tester.pump();
        expect(_rowText(5, '#region B'), findsOneWidget);
      },
    );

    testWidgets(
      'editor.foldingMaximumRegions changes the live indentation scopes and '
      'recomputes them when the option changes',
      (WidgetTester tester) async {
        // javaText ranges with limit 4+: (1,9), (2,4), (7,8), (11,12).
        final _Harness h = await _mount(
          tester,
          text: _javaText,
          options: MonacoEditorOptions(
            stickyScroll: true,
            foldingMaximumRegions: 4,
          ),
        );
        await _scrollToLines(tester, h.scroll, 2.0);
        expect(_stickyRows(), findsNWidgets(2));
        expect(_rowText(1, 'class A {'), findsOneWidget);
        expect(_rowText(2, '  void foo() {'), findsOneWidget);

        // limit 1: only `(1,9)` survives → just the class row.
        h.controller.options = h.controller.options.copyWith(
          foldingMaximumRegions: 1,
        );
        await tester.pump();
        expect(_stickyRows(), findsNWidgets(1));
        expect(_rowText(1, 'class A {'), findsOneWidget);
        expect(_stickyRow(2), findsNothing);

        // limit 0 yields no ranges and therefore no sticky rows.
        h.controller.options = h.controller.options.copyWith(
          foldingMaximumRegions: 0,
        );
        await tester.pump();
        expect(_stickyRows(), findsNothing);

        // Back to 4: the nested method row returns.
        h.controller.options = h.controller.options.copyWith(
          foldingMaximumRegions: 4,
        );
        await tester.pump();
        expect(_stickyRows(), findsNWidgets(2));
        expect(_rowText(2, '  void foo() {'), findsOneWidget);
      },
    );
  });
}
