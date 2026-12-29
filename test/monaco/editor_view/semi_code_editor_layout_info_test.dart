// Widget tests for `ICodeEditor.getLayoutInfo()` on the editable editor
// (`MON-CORE-02` D5).
//
// Public surface (upstream `ICodeEditor.getLayoutInfo()`,
// `editorBrowser.ts:1099-1102`, `codeEditorWidget.ts:1472-1476`):
//  * `SemiCodeEditorStateOf.getLayoutInfo()` (state facade, also reachable via
//    `tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor))`);
//  * `SemiCodeEditorHandle.getLayoutInfo()` (imperative handle, the same
//    surface as the other layout queries; detached -> `EditorLayoutInfo.empty`,
//    upstream's initial computed `EditorOption.layoutInfo` value,
//    `editorOptions.ts:2749-2784`).
//
// Expected numbers are derived from the same measured font metrics the editor
// uses (`measureDigitWidth` / `measureCharWidth`, `editor_line_metrics.dart`)
// and from the upstream `EditorLayoutInfoComputer.computeLayout` formulas
// (`editorOptions.ts:3008-3170`): gutter widths, minimap strip, scrollbars,
// wrapping flags. Cross-checks against the rendered Row confirm
// `layoutInfo.contentLeft` is the actual `MonacoEditorView` x origin and
// `layoutInfo.minimap.minimapWidth` is the reserved minimap strip width.
//
// Needs the clone-only `semi_code_editor.dart` hunk (`/tmp/wave173-ax-semi.diff`)
// and the new exports (`lib/monaco_editor.dart`, `editor_view.dart`).

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_glyph_margin.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layout_info.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/font_family.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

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

String _lines(int count) =>
    List<String>.generate(count, (int i) => 'line $i').join('\n');

double _digitWidth({double fontSize = 14}) {
  final ({String family, List<String> fallback}) resolved =
      resolveMonacoFontFamily('monospace');
  return measureDigitWidth(
    fontSize: fontSize,
    fontFamily: resolved.family,
    fontFamilyFallback: resolved.fallback.isEmpty ? null : resolved.fallback,
  );
}

double _charWidth({double fontSize = 14}) {
  final ({String family, List<String> fallback}) resolved =
      resolveMonacoFontFamily('monospace');
  return measureCharWidth(
    fontSize: fontSize,
    fontFamily: resolved.family,
    fontFamilyFallback: resolved.fallback.isEmpty ? null : resolved.fallback,
  );
}

({SemiCodeEditorHandle handle, MonacoEditorController controller})
_editorOptions(
  WidgetTester tester, {
  MonacoEditorOptions? options,
  String? text,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text ?? _lines(4),
    options: options ?? MonacoEditorOptions(fontSize: 14),
  );
  final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
  addTearDown(controller.dispose);
  addTearDown(handle.dispose);
  return (handle: handle, controller: controller);
}

Future<void> _pump(
  WidgetTester tester, {
  required SemiCodeEditorHandle handle,
  required MonacoEditorController controller,
  double width = 600,
  double height = 300,
}) async {
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(controller: controller, handle: handle),
      width: width,
      height: height,
    ),
  );
  await tester.pump();
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('getLayoutInfo() public API', () {
    testWidgets('state facade and handle agree; detached handle is empty', (
      WidgetTester tester,
    ) async {
      final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
      e = _editorOptions(tester);
      expect(e.handle.isAttached, isFalse);
      expect(e.handle.getLayoutInfo(), EditorLayoutInfo.empty);
      expect(e.handle.getLayoutInfo().width, 0);
      expect(e.handle.getLayoutInfo().height, 0);
      expect(
        e.handle.getLayoutInfo().minimap.renderMinimap,
        RenderMinimap.none,
      );
      expect(e.handle.getLayoutInfo().wrappingColumn, -1);

      await _pump(tester, handle: e.handle, controller: e.controller);
      final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
        find.byType(SemiCodeEditor),
      );
      final EditorLayoutInfo fromHandle = e.handle.getLayoutInfo();
      final EditorLayoutInfo fromState = state.getLayoutInfo();
      expect(fromHandle, fromState);
      expect(fromHandle.width, 600);
      expect(fromHandle.height, 300);
    });

    testWidgets('default editor: upstream layout formulas vs rendered Row', (
      WidgetTester tester,
    ) async {
      final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
      e = _editorOptions(
        tester,
        // Defaults exercised: glyphMargin off, lineNumbers on (port default on
        // with minChars 5), folding on + mouseover controls (+16),
        // minimap on (port default true), scrollbar 14 / 12, wordWrap off.
        options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
      );
      await _pump(tester, handle: e.handle, controller: e.controller);
      final EditorLayoutInfo info = e.handle.getLayoutInfo();

      final double perDigit = _digitWidth();
      final double lineNumbersWidth = (5 * perDigit).roundToDouble();
      final double decorationsWidth = 10 + 16;
      final double minimapWidth = tester
          .widget<EditorMinimap>(find.byType(EditorMinimap))
          .width;

      expect(info.width, 600);
      expect(info.height, 300);
      expect(info.glyphMarginLeft, 0);
      expect(info.glyphMarginWidth, 0);
      expect(info.glyphMarginDecorationLaneCount, 1);
      expect(info.lineNumbersLeft, 0);
      expect(info.lineNumbersWidth, lineNumbersWidth);
      expect(info.decorationsLeft, lineNumbersWidth);
      expect(info.decorationsWidth, decorationsWidth);
      expect(info.contentLeft, lineNumbersWidth + decorationsWidth);
      expect(info.minimap.renderMinimap, RenderMinimap.text);
      expect(info.minimap.minimapWidth, minimapWidth);
      expect(info.minimap.minimapLeft, 600 - minimapWidth - 14);
      expect(info.minimap.minimapHeightIsEditorHeight, isFalse);
      expect(info.minimap.minimapIsSampling, isFalse);
      expect(info.minimap.minimapScale, 1);
      expect(info.minimap.minimapLineHeight, 2);
      expect(info.minimap.minimapCanvasOuterHeight, 300);
      expect(info.minimap.minimapCanvasInnerHeight, 300);
      expect(info.minimap.minimapCanvasOuterWidth, minimapWidth);
      expect(info.minimap.minimapCanvasInnerWidth, minimapWidth);
      expect(
        info.contentWidth,
        600 - lineNumbersWidth - decorationsWidth - minimapWidth,
      );
      expect(
        info.viewportColumn,
        ((info.contentWidth - 14 - 2) / _charWidth()).floor(),
      );
      expect(info.isWordWrapMinified, isFalse);
      expect(info.isViewportWrapping, isFalse);
      expect(info.wrappingColumn, -1);
      expect(info.verticalScrollbarWidth, 14);
      expect(info.horizontalScrollbarHeight, 12);
      expect(
        info.overviewRuler,
        const OverviewRulerPosition(width: 14, height: 300, top: 0, right: 0),
      );

      // The reported `contentLeft` is where `MonacoEditorView` actually starts
      // (editor-root coordinates, gutter + decoration column before it).
      final double editorLeft = tester
          .getTopLeft(find.byType(SemiCodeEditor))
          .dx;
      final double viewLeft = tester
          .getTopLeft(find.byType(MonacoEditorView))
          .dx;
      expect(viewLeft - editorLeft, info.contentLeft);
      // The minimap strip reserves the width the widget received.
      expect(
        tester.getSize(find.byType(EditorMinimap)).width,
        info.minimap.minimapWidth,
      );
    });

    testWidgets('glyphMargin on: glyphMarginWidth = lineHeight and shifts '
        'lineNumbersLeft / contentLeft', (WidgetTester tester) async {
      final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
      e = _editorOptions(
        tester,
        options: MonacoEditorOptions(
          fontSize: 14,
          lineHeight: 20,
          glyphMargin: true,
          minimap: false,
          folding: false,
          lineDecorationsWidth: 10,
        ),
      );
      await _pump(tester, handle: e.handle, controller: e.controller);
      final EditorLayoutInfo info = e.handle.getLayoutInfo();
      final double lineNumbersWidth = (5 * _digitWidth()).roundToDouble();

      expect(info.glyphMarginWidth, 20);
      expect(info.glyphMarginLeft, 0);
      expect(info.lineNumbersLeft, 20);
      expect(info.lineNumbersWidth, lineNumbersWidth);
      expect(info.decorationsLeft, 20 + lineNumbersWidth);
      expect(info.decorationsWidth, 10);
      expect(info.contentLeft, 20 + lineNumbersWidth + 10);
      expect(info.minimap.renderMinimap, RenderMinimap.none);
      expect(info.minimap.minimapWidth, 0);
      expect(info.contentWidth, 600 - 20 - lineNumbersWidth - 10);
      final double glyphHeight = tester
          .getSize(find.byType(EditorGlyphMargin))
          .height;
      expect(glyphHeight, greaterThan(0));
      expect(
        tester.getTopLeft(find.byType(EditorGlyphMargin)).dx -
            tester.getTopLeft(find.byType(SemiCodeEditor)).dx,
        0,
      );
      expect(
        tester.getTopLeft(find.byType(MonacoEditorView)).dx -
            tester.getTopLeft(find.byType(SemiCodeEditor)).dx,
        info.contentLeft,
      );
    });

    testWidgets('lineNumbers off / relative / minChars 8 / custom '
        'lineDecorationsWidth', (WidgetTester tester) async {
      final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
      e = _editorOptions(
        tester,
        options: MonacoEditorOptions(
          fontSize: 14,
          lineHeight: 20,
          glyphMargin: true,
          lineNumbers: MonacoLineNumbers.off,
          folding: false,
          minimap: false,
          lineDecorationsWidth: 24,
        ),
      );
      await _pump(tester, handle: e.handle, controller: e.controller);
      EditorLayoutInfo info = e.handle.getLayoutInfo();
      expect(info.lineNumbersWidth, 0);
      expect(info.decorationsWidth, 24);
      expect(info.contentLeft, 20 + 0 + 24);
      expect(info.contentWidth, 600 - 20 - 24);

      // `relative` renders line numbers with the same width formula as `on`
      // (`editorOptions.ts:3055`: renderType !== Off).
      e.controller.options = e.controller.options.copyWith(
        lineNumbers: MonacoLineNumbers.relative,
        lineNumbersMinChars: 8,
      );
      await tester.pump();
      info = e.handle.getLayoutInfo();
      expect(info.lineNumbersWidth, (8 * _digitWidth()).roundToDouble());
      expect(info.decorationsLeft, 20 + (8 * _digitWidth()).roundToDouble());

      e.controller.options = e.controller.options.copyWith(
        lineNumbersMinChars: 5,
        lineDecorationsWidth: 10,
        folding: true,
        showFoldingControls: MonacoShowFoldingControls.never,
      );
      await tester.pump();
      info = e.handle.getLayoutInfo();
      // `showFoldingControls: 'never'` keeps the +16 off
      // (`editorOptions.ts:3047-3053`).
      expect(info.decorationsWidth, 10);
      expect(info.lineNumbersWidth, (5 * _digitWidth()).roundToDouble());

      e.controller.options = e.controller.options.copyWith(
        showFoldingControls: MonacoShowFoldingControls.always,
      );
      await tester.pump();
      info = e.handle.getLayoutInfo();
      expect(info.decorationsWidth, 10 + 16);
    });

    testWidgets('digit count above lineNumbersMinChars (1000 lines)', (
      WidgetTester tester,
    ) async {
      final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
      e = _editorOptions(
        tester,
        text: _lines(1000),
        options: MonacoEditorOptions(
          fontSize: 14,
          lineHeight: 20,
          minimap: false,
          folding: false,
        ),
      );
      await _pump(tester, handle: e.handle, controller: e.controller);
      final EditorLayoutInfo info = e.handle.getLayoutInfo();
      // 4 digits but lineNumbersMinChars default 5 => max(4, 5) = 5.
      expect(info.lineNumbersWidth, (5 * _digitWidth()).roundToDouble());
    });

    testWidgets(
      'minimap side left shifts gutters and content by minimapWidth',
      (WidgetTester tester) async {
        final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
        e = _editorOptions(
          tester,
          options: MonacoEditorOptions(
            fontSize: 14,
            lineHeight: 20,
            glyphMargin: true,
            folding: false,
            extraOptions: const <String, Object?>{
              'minimap': <String, Object?>{'side': 'left'},
            },
          ),
        );
        await _pump(tester, handle: e.handle, controller: e.controller);
        final EditorLayoutInfo info = e.handle.getLayoutInfo();
        final double minimapWidth = tester
            .widget<EditorMinimap>(find.byType(EditorMinimap))
            .width;
        final double lineNumbersWidth = (5 * _digitWidth()).roundToDouble();
        expect(minimapWidth, greaterThan(0));
        expect(info.minimap.minimapLeft, 0);
        expect(info.minimap.minimapWidth, minimapWidth);
        expect(info.glyphMarginLeft, minimapWidth);
        expect(info.lineNumbersLeft, minimapWidth + 20);
        expect(info.decorationsLeft, minimapWidth + 20 + lineNumbersWidth);
        expect(info.contentLeft, minimapWidth + 20 + lineNumbersWidth + 10);
        expect(
          tester.getTopLeft(find.byType(MonacoEditorView)).dx -
              tester.getTopLeft(find.byType(SemiCodeEditor)).dx,
          info.contentLeft,
        );
        expect(
          tester.getTopLeft(find.byType(EditorMinimap)).dx -
              tester.getTopLeft(find.byType(SemiCodeEditor)).dx,
          0,
        );
      },
    );

    testWidgets(
      'minimap disabled and scrollbar sizes / arrows option changes',
      (WidgetTester tester) async {
        final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
        e = _editorOptions(
          tester,
          options: MonacoEditorOptions(
            fontSize: 14,
            lineHeight: 20,
            minimap: false,
            folding: false,
          ),
        );
        await _pump(tester, handle: e.handle, controller: e.controller);
        EditorLayoutInfo info = e.handle.getLayoutInfo();
        expect(info.minimap.renderMinimap, RenderMinimap.none);
        expect(info.minimap.minimapWidth, 0);
        expect(info.minimap.minimapLeft, 0);
        expect(info.minimap.minimapCanvasInnerHeight, 300);
        expect(info.minimap.minimapCanvasOuterHeight, 300);
        expect(info.verticalScrollbarWidth, 14);
        expect(info.horizontalScrollbarHeight, 12);
        expect(
          info.overviewRuler,
          const OverviewRulerPosition(width: 14, height: 300, top: 0, right: 0),
        );

        e.controller.options = e.controller.options.copyWith(
          extraOptions: const <String, Object?>{
            'scrollbar': <String, Object?>{
              'verticalScrollbarSize': 22,
              'horizontalScrollbarSize': 18,
              'verticalHasArrows': true,
              'arrowSize': 10,
            },
          },
        );
        await tester.pump();
        info = e.handle.getLayoutInfo();
        expect(info.verticalScrollbarWidth, 22);
        expect(info.horizontalScrollbarHeight, 18);
        expect(
          info.overviewRuler,
          const OverviewRulerPosition(
            width: 22,
            height: 280,
            top: 10,
            right: 0,
          ),
        );
        // viewportColumn uses verticalScrollbarWidth = 22.
        expect(
          info.viewportColumn,
          ((info.contentWidth - 22 - 2) / _charWidth()).floor(),
        );
      },
    );

    testWidgets('wordWrap on / wordWrapColumn / bounded wrap flags', (
      WidgetTester tester,
    ) async {
      final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
      e = _editorOptions(
        tester,
        options: MonacoEditorOptions(
          fontSize: 14,
          lineHeight: 20,
          minimap: false,
          folding: false,
          wordWrap: MonacoWordWrap.on,
        ),
      );
      await _pump(tester, handle: e.handle, controller: e.controller);
      EditorLayoutInfo info = e.handle.getLayoutInfo();
      expect(info.isViewportWrapping, isTrue);
      expect(info.isWordWrapMinified, isFalse);
      expect(info.wrappingColumn, info.viewportColumn);
      expect(
        info.viewportColumn,
        ((info.contentWidth - 14 - 2) / _charWidth()).floor(),
      );

      e.controller.options = e.controller.options.copyWith(
        wordWrap: MonacoWordWrap.wordWrapColumn,
        wordWrapColumn: 60,
      );
      await tester.pump();
      info = e.handle.getLayoutInfo();
      expect(info.isViewportWrapping, isFalse);
      expect(info.wrappingColumn, 60);

      e.controller.options = e.controller.options.copyWith(
        wordWrap: MonacoWordWrap.bounded,
        wordWrapColumn: 30,
      );
      await tester.pump();
      info = e.handle.getLayoutInfo();
      expect(info.isViewportWrapping, isTrue);
      expect(info.wrappingColumn, 30);

      e.controller.options = e.controller.options.copyWith(
        wordWrap: MonacoWordWrap.bounded,
        wordWrapColumn: 100000,
      );
      await tester.pump();
      info = e.handle.getLayoutInfo();
      expect(info.isViewportWrapping, isTrue);
      expect(info.wrappingColumn, info.viewportColumn);

      // wordWrapOverride1 (explicit-exception option) drives the effective
      // wrap through `optionValue` when injected via `extraOptions`.
      e.controller.options = e.controller.options.copyWith(
        wordWrap: MonacoWordWrap.off,
        wordWrapColumn: 30,
        extraOptions: const <String, Object?>{
          'wordWrapOverride1': 'wordWrapColumn',
        },
      );
      await tester.pump();
      info = e.handle.getLayoutInfo();
      expect(info.isViewportWrapping, isFalse);
      expect(info.wrappingColumn, 30);
    });

    testWidgets('container resize and banner reserve change width/height', (
      WidgetTester tester,
    ) async {
      final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
      e = _editorOptions(tester, options: MonacoEditorOptions(fontSize: 14));
      await _pump(tester, handle: e.handle, controller: e.controller);
      EditorLayoutInfo info = e.handle.getLayoutInfo();
      expect(info.width, 600);
      expect(info.height, 300);

      await tester.pumpWidget(
        _host(
          SemiCodeEditor(controller: e.controller, handle: e.handle),
          width: 500,
          height: 240,
        ),
      );
      await tester.pump();
      info = e.handle.getLayoutInfo();
      expect(info.width, 500);
      expect(info.height, 240);
      expect(
        info.viewportColumn,
        ((info.contentWidth - 14 - 2) / _charWidth()).floor(),
      );
    });

    testWidgets('minimap fill / fit layout fields come from upstream minimap '
        'math through the live minimap strip', (WidgetTester tester) async {
      final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
      e = _editorOptions(
        tester,
        text: _lines(200),
        options: MonacoEditorOptions(
          fontSize: 14,
          lineHeight: 20,
          folding: false,
          extraOptions: const <String, Object?>{
            'minimap': <String, Object?>{'size': 'fill'},
          },
        ),
      );
      await _pump(tester, handle: e.handle, controller: e.controller);
      final EditorLayoutInfo info = e.handle.getLayoutInfo();
      expect(info.minimap.renderMinimap, RenderMinimap.text);
      expect(info.minimap.minimapWidth, greaterThan(0));
      // The port's minimap widget computes `computeMinimapLayout` for the
      // same strip; the public layout's canvas fields mirror upstream's
      // `_computeMinimapLayout` for the same inputs.
      final EditorMinimap minimap = tester.widget<EditorMinimap>(
        find.byType(EditorMinimap),
      );
      expect(minimap.width, info.minimap.minimapWidth);
      // `fill` with 200 lines in a 300px/20px editor: desiredRatio =
      // (200 + 14) / 300, minimapLineCount = floor(200 / desiredRatio) = 280,
      // ratio 0.714 <= 1 => not sampling; fill shrinks rows to 1px and the
      // static minimap canvas is ceil(max(15, 214) * 1) = 214.
      expect(info.minimap.minimapHeightIsEditorHeight, isTrue);
      expect(info.minimap.minimapIsSampling, isFalse);
      expect(info.minimap.minimapScale, 1);
      expect(info.minimap.minimapLineHeight, 1);
      expect(info.minimap.minimapCanvasInnerHeight, 214);
      expect(info.minimap.minimapCanvasOuterHeight, 300);
    });
  });
}
