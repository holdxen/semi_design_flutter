// `editor.stopRenderingLineAfter` rendering + click-to-expand
// (`contrib/longLinesHelper/browser/longLinesHelper.ts`,
// `common/viewLayout/viewLineRenderer.ts`).
//
// Upstream renders the first N characters of a long line followed by a
// `Show more (<n> chars)` part. A mousedown whose model column is at or past the
// truncation point sets the option to `-1`, re-rendering the full line. A press
// to the right of the rendered line targets `CONTENT_EMPTY` and does not expand.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/long_lines_helper.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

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
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

MonacoEditorController _controller({
  required String text,
  int? stopRenderingLineAfter,
}) => MonacoEditorController(
  text: text,
  options: MonacoEditorOptions(
    extraOptions: stopRenderingLineAfter == null
        ? const <String, Object?>{}
        : <String, Object?>{'stopRenderingLineAfter': stopRenderingLineAfter},
  ),
);

Future<void> _pumpView(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  await tester.pumpWidget(
    _host(
      MonacoEditorView(
        document: controller.model,
        controller: controller,
        metrics: _metrics,
        textStyle: _textStyle,
        colors: EditorLayerPalettes.light,
      ),
    ),
  );
  await tester.pump();
}

EditorLineWidget _row(WidgetTester tester, int lineNumber) {
  return tester
      .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
      .firstWhere((EditorLineWidget row) => row.line.lineNumber == lineNumber);
}

RenderEditorLine _renderRow(WidgetTester tester, int lineNumber) {
  final EditorLineWidget widget = _row(tester, lineNumber);
  return tester.renderObject<RenderEditorLine>(find.byWidget(widget));
}

/// Global point inside the character cell at [column] of row [lineNumber].
Offset _pointOnColumn(
  WidgetTester tester,
  int lineNumber,
  int column, {
  double rowY = 10,
}) {
  final RenderEditorLine row = _renderRow(tester, lineNumber);
  final double left = row.localOffsetOfColumn(column);
  final double right = row.localOffsetOfColumn(column + 1);
  // Pick a point clearly inside the cell: an exact midpoint can round to the
  // next character boundary in the text painter's hit test.
  return row.localToGlobal(Offset(left + (right - left) * 0.25, rowY));
}

int _stopAfter(MonacoEditorController controller) =>
    controller.options.optionValue('stopRenderingLineAfter')! as int;

void main() {
  group('pure helpers', () {
    test('formats overflowing counts like upstream', () {
      expect(formatOverflowingCharCount(0), '0 chars');
      expect(formatOverflowingCharCount(2), '2 chars');
      expect(formatOverflowingCharCount(1023), '1023 chars');
      expect(formatOverflowingCharCount(1024), '1.0 KB');
      expect(formatOverflowingCharCount(1536), '1.5 KB');
      expect(formatOverflowingCharCount(1024 * 1024), '1.0 MB');
      expect(overflowingLineSuffix(190), 'Show more (190 chars)');
    });

    test('truncation only applies to lines past a non-negative limit', () {
      expect(truncateLineForRendering('abcdef', null), isNull);
      expect(truncateLineForRendering('abcdef', -1), isNull);
      expect(truncateLineForRendering('abcdef', 6), isNull);
      expect(truncateLineForRendering('abcdef', 7), isNull);

      final RenderedLineTruncation truncation = truncateLineForRendering(
        'abcdef',
        3,
      )!;
      expect(truncation.limit, 3);
      expect(truncation.overflowingCharCount, 3);
      expect(truncation.suffix, 'Show more (3 chars)');
      expect(truncation.applyTo('abcdef'), 'abcShow more (3 chars)');

      final RenderedLineTruncation zero = truncateLineForRendering('abc', 0)!;
      expect(zero.limit, 0);
      expect(zero.applyTo('abc'), 'Show more (3 chars)');

      final RenderedLineTruncation huge = truncateLineForRendering(
        'x' * (1024 * 1024 + 5),
        0,
      )!;
      expect(huge.suffix, 'Show more (1.0 MB)');
    });

    test('click expansion uses column >= stopRenderingLineAfter', () {
      expect(
        shouldExpandLineAfterClick(stopRenderingLineAfter: -1, column: 999),
        isFalse,
      );
      expect(
        shouldExpandLineAfterClick(stopRenderingLineAfter: 10, column: 9),
        isFalse,
      );
      expect(
        shouldExpandLineAfterClick(stopRenderingLineAfter: 10, column: 10),
        isTrue,
      );
      expect(
        shouldExpandLineAfterClick(stopRenderingLineAfter: 10, column: 11),
        isTrue,
      );
      expect(
        shouldExpandLineAfterClick(stopRenderingLineAfter: 0, column: 1),
        isTrue,
      );
    });
  });

  group('EditorViewport rendering', () {
    testWidgets('truncates the row and appends the Show more suffix', (
      WidgetTester tester,
    ) async {
      final Document document = Document.create('abcdefghij');
      addTearDown(document.dispose);
      await tester.pumpWidget(
        _host(
          EditorViewport(
            document: document,
            metrics: _metrics,
            textStyle: _textStyle,
            stopRenderingLineAfter: 4,
          ),
          height: 60,
        ),
      );
      await tester.pump();
      final EditorLineWidget row = tester.widget<EditorLineWidget>(
        find.byType(EditorLineWidget).first,
      );
      expect(row.line.text, 'abcdShow more (6 chars)');
    });

    testWidgets('leaves the row untouched without the option', (
      WidgetTester tester,
    ) async {
      final Document document = Document.create('abcdefghij');
      addTearDown(document.dispose);
      await tester.pumpWidget(
        _host(
          EditorViewport(
            document: document,
            metrics: _metrics,
            textStyle: _textStyle,
          ),
          height: 60,
        ),
      );
      await tester.pump();
      final EditorLineWidget row = tester.widget<EditorLineWidget>(
        find.byType(EditorLineWidget).first,
      );
      expect(row.line.text, 'abcdefghij');
    });

    testWidgets(
      'truncates before whitespace/tab rendering and keeps short lines',
      (WidgetTester tester) async {
        final Document document = Document.create('ab\tcd\nhi');
        addTearDown(document.dispose);
        await tester.pumpWidget(
          _host(
            EditorViewport(
              document: document,
              metrics: _metrics,
              textStyle: _textStyle,
              stopRenderingLineAfter: 3,
              renderWhitespace: MonacoRenderWhitespace.none,
            ),
            height: 60,
          ),
        );
        await tester.pump();
        final List<String> texts = tester
            .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
            .map((EditorLineWidget row) => row.line.text)
            .toList();
        expect(texts, hasLength(2));
        // 'ab\t' occupies 4 display columns (tab stop at column 5), then the
        // suffix; the overflow count is raw characters ('cd' = 2).
        expect(texts[0], 'ab  Show more (2 chars)');
        expect(texts[1], 'hi');
      },
    );
  });

  group('MonacoEditorView long lines helper', () {
    final String longLine = List<String>.filled(200, 'x').join();

    testWidgets('renders the truncated line by default', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = _controller(
        text: '$longLine\nshort',
        stopRenderingLineAfter: 10,
      );
      addTearDown(controller.dispose);
      await _pumpView(tester, controller);

      expect(
        _row(tester, 1).line.text,
        '${longLine.substring(0, 10)}Show more (190 chars)',
      );
      expect(_row(tester, 2).line.text, 'short');
    });

    testWidgets('press at the truncation column expands the line', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = _controller(
        text: '$longLine\nshort',
        stopRenderingLineAfter: 10,
      );
      addTearDown(controller.dispose);
      await _pumpView(tester, controller);
      expect(_stopAfter(controller), 10);

      // Column 10 is the last rendered character: upstream's
      // `position.column >= stopRenderingLineAfter` already matches here.
      await tester.tapAt(_pointOnColumn(tester, 1, 10));
      await tester.pump();

      expect(_stopAfter(controller), -1);
      expect(_row(tester, 1).line.text, longLine);
      expect(_row(tester, 1).line.text.contains('Show more'), isFalse);
    });

    testWidgets('pressing the Show more suffix also expands', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = _controller(
        text: '$longLine\nshort',
        stopRenderingLineAfter: 10,
      );
      addTearDown(controller.dispose);
      await _pumpView(tester, controller);
      expect(_stopAfter(controller), 10);

      // The suffix starts at display column 11, after the 10 rendered chars.
      await tester.tapAt(_pointOnColumn(tester, 1, 14));
      await tester.pump();
      expect(_stopAfter(controller), -1);
      expect(_row(tester, 1).line.text, longLine);
    });

    testWidgets('press before the truncation column does not expand', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = _controller(
        text: '$longLine\nshort',
        stopRenderingLineAfter: 10,
      );
      addTearDown(controller.dispose);
      await _pumpView(tester, controller);

      await tester.tapAt(_pointOnColumn(tester, 1, 9));
      await tester.pump();
      expect(_stopAfter(controller), 10);
      expect(_row(tester, 1).line.text, contains('Show more (190 chars)'));
    });

    testWidgets('press right of the rendered line targets CONTENT_EMPTY', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = _controller(
        text: '$longLine\nshort',
        stopRenderingLineAfter: 10,
      );
      addTearDown(controller.dispose);
      await _pumpView(tester, controller);

      final RenderEditorLine row = _renderRow(tester, 1);
      final Offset rightOfLine = row.localToGlobal(
        Offset(row.size.width + 20, 10),
      );
      // Sanity: the point is still inside the editor's content area.
      expect(
        rightOfLine.dx,
        lessThan(tester.getRect(find.byType(MonacoEditorView)).right),
      );
      await tester.tapAt(rightOfLine);
      await tester.pump();
      expect(_stopAfter(controller), 10);
      expect(_row(tester, 1).line.text, contains('Show more (190 chars)'));
    });

    testWidgets('press on another (short) line does not expand', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = _controller(
        text: '$longLine\nshort\nthird',
        stopRenderingLineAfter: 10,
      );
      addTearDown(controller.dispose);
      await _pumpView(tester, controller);

      await tester.tapAt(_pointOnColumn(tester, 2, 2));
      await tester.pump();
      expect(_stopAfter(controller), 10);
    });

    testWidgets('press outside the text rows does not expand', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = _controller(
        text: '$longLine\nshort',
        stopRenderingLineAfter: 10,
      );
      addTearDown(controller.dispose);
      await _pumpView(tester, controller);

      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      // Below the last line, inside the empty scroll-beyond area.
      await tester.tapAt(Offset(editor.left + 100, editor.top + 150));
      await tester.pump();
      expect(_stopAfter(controller), 10);
    });

    testWidgets('an already expanded line stays expanded', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = _controller(
        text: '$longLine\nshort',
        stopRenderingLineAfter: -1,
      );
      addTearDown(controller.dispose);
      await _pumpView(tester, controller);
      expect(_row(tester, 1).line.text, longLine);

      await tester.tapAt(_pointOnColumn(tester, 1, 20));
      await tester.pump();
      expect(_stopAfter(controller), -1);
      expect(_row(tester, 1).line.text, longLine);
    });

    testWidgets('disabling truncation re-renders the full line', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = _controller(
        text: '$longLine\nshort',
        stopRenderingLineAfter: 10,
      );
      addTearDown(controller.dispose);
      await _pumpView(tester, controller);
      expect(_row(tester, 1).line.text, contains('Show more'));

      controller.options = controller.options.copyWith(
        extraOptions: <String, Object?>{
          ...controller.options.extraOptions,
          'stopRenderingLineAfter': -1,
        },
      );
      await tester.pump();
      expect(_row(tester, 1).line.text, longLine);
    });

    testWidgets('primary click still places the caret when expanding', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = _controller(
        text: '$longLine\nshort',
        stopRenderingLineAfter: 10,
      );
      addTearDown(controller.dispose);
      await _pumpView(tester, controller);

      final TestGesture gesture = await tester.startGesture(
        _pointOnColumn(tester, 1, 10),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(_stopAfter(controller), -1);
      expect(controller.primarySelection.getPosition().lineNumber, 1);
    });

    testWidgets('SemiCodeEditor (real editable editor) expands on click', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = _controller(
        text: '$longLine\nshort',
        stopRenderingLineAfter: 10,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 640,
              height: 300,
              child: SemiCodeEditor(
                controller: controller,
                theme: SemiCodeTheme.vsDark,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        tester
            .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
            .firstWhere((EditorLineWidget row) => row.line.lineNumber == 1)
            .line
            .text,
        contains('Show more (190 chars)'),
      );

      final RenderEditorLine row = tester.renderObject<RenderEditorLine>(
        find.byWidget(
          tester
              .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
              .firstWhere((EditorLineWidget row) => row.line.lineNumber == 1),
        ),
      );
      final double left = row.localOffsetOfColumn(10);
      final double right = row.localOffsetOfColumn(11);
      await tester.tapAt(
        row.localToGlobal(Offset(left + (right - left) * 0.25, 10)),
      );
      await tester.pump();

      expect(_stopAfter(controller), -1);
      expect(
        tester
            .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
            .firstWhere((EditorLineWidget row) => row.line.lineNumber == 1)
            .line
            .text,
        longLine,
      );
    });
  });

  group('Show more button (upstream .mtkoverflow)', () {
    final String longLine = List<String>.filled(200, 'x').join();
    const ValueKey<String> buttonKey = ValueKey<String>('monaco-show-more-1');

    Future<MonacoEditorController> pumpEditor(WidgetTester tester) async {
      final MonacoEditorController controller = _controller(
        text: '$longLine\nshort',
        stopRenderingLineAfter: 10,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 640,
              height: 300,
              child: SemiCodeEditor(
                controller: controller,
                theme: SemiCodeTheme.vsDark,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return controller;
    }

    RenderEditorLine rowOf(WidgetTester tester) => tester
        .renderObject<RenderEditorLine>(
          find.byWidget(
            tester
                .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
                .firstWhere(
                  (EditorLineWidget row) => row.line.lineNumber == 1,
                ),
          ),
        );

    BoxDecoration buttonDecoration(WidgetTester tester) {
      final Container container = tester.widget<Container>(
        find.descendant(
          of: find.byKey(buttonKey),
          matching: find.byType(Container),
        ),
      );
      return container.decoration! as BoxDecoration;
    }

    testWidgets(
      'renders the upstream colours, border, padding, size and semantics',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await pumpEditor(tester);
        final RenderEditorLine row = rowOf(tester);
        expect(find.byKey(buttonKey), findsOneWidget);

        // `viewLineRenderer` appends `Show more (…)` after the 10 rendered
        // characters, so the button starts at display column 11 (0-based 10).
        final double charWidth = row.localOffsetOfColumn(2);
        final RenderedLineTruncation truncation = truncateLineForRendering(
          longLine,
          10,
        )!;
        final Size size = tester.getSize(find.byKey(buttonKey));
        expect(size.height, moreOrLessEquals(row.size.height));
        expect(
          size.width,
          moreOrLessEquals(
            overflowingLineButtonWidth(truncation.suffix.length, charWidth),
          ),
        );
        final Offset expectedOrigin = row.localToGlobal(
          Offset(row.localOffsetOfColumn(11), 0),
        );
        expect(
          tester.getTopLeft(find.byKey(buttonKey)).dx,
          moreOrLessEquals(expectedOrigin.dx, epsilon: 0.5),
        );
        expect(
          tester.getTopLeft(find.byKey(buttonKey)).dy,
          moreOrLessEquals(expectedOrigin.dy, epsilon: 0.5),
        );

        // `.mtkoverflow` colours: button background/foreground, contrast
        // border (falling back to `currentColor`) and 1px border radius 2.
        final SemiCodeTheme theme = SemiCodeTheme.vsDark;
        final BoxDecoration decoration = buttonDecoration(tester);
        expect(
          decoration.color,
          theme.color(
            kOverflowingLineBackgroundColorKey,
            fallback: theme.colors.background,
          ),
        );
        expect(
          (decoration.border! as Border).top.width,
          kOverflowingLineBorderWidth,
        );
        expect(
          decoration.borderRadius,
          BorderRadius.circular(kOverflowingLineBorderRadius),
        );
        final Container container = tester.widget<Container>(
          find.descendant(
            of: find.byKey(buttonKey),
            matching: find.byType(Container),
          ),
        );
        expect(
          container.padding,
          const EdgeInsets.symmetric(horizontal: kOverflowingLinePadding),
        );

        // The suffix text uses `button.foreground` and the accessible button
        // role/label.
        final Text text = tester.widget<Text>(
          find.descendant(
            of: find.byKey(buttonKey),
            matching: find.byType(Text),
          ),
        );
        expect(text.data, truncation.suffix);
        expect(
          text.style!.color,
          theme.color(
            kOverflowingLineForegroundColorKey,
            fallback: theme.colors.foreground,
          ),
        );
        expect(text.style!.decoration, TextDecoration.none);
        final Iterable<Semantics> semantics = tester.widgetList<Semantics>(
          find.descendant(
            of: find.byKey(buttonKey),
            matching: find.byType(Semantics),
          ),
        );
        expect(
          semantics.any(
            (Semantics node) =>
                node.properties.button == true &&
                node.properties.label == truncation.suffix,
          ),
          isTrue,
        );
        expect(
          tester
              .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
              .firstWhere((EditorLineWidget row) => row.line.lineNumber == 1)
              .line
              .text,
          contains(truncation.suffix),
        );
        expect(_stopAfter(controller), 10);
      },
    );

    testWidgets(
      'resolves button.background/foreground/hoverBackground/contrastBorder '
      'from the theme colors',
      (WidgetTester tester) async {
        // `viewLines.css:34-46`: background button.background, color
        // button.foreground, border contrastBorder, hover background
        // button.hoverBackground.
        final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(<String, int>{
          ...SemiCodeTheme.vsDark.themeColors,
          'button.background': 0xFF112233,
          'button.foreground': 0xFF445566,
          'button.hoverBackground': 0xFF778899,
          'contrastBorder': 0xFFAABBCC,
        });
        final MonacoEditorController controller = _controller(
          text: '$longLine\nshort',
          stopRenderingLineAfter: 10,
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: SizedBox(
                width: 640,
                height: 300,
                child: SemiCodeEditor(controller: controller, theme: theme),
              ),
            ),
          ),
        );
        await tester.pump();

        final BoxDecoration decoration = buttonDecoration(tester);
        expect(decoration.color, const Color(0xFF112233));
        final Border border = decoration.border! as Border;
        expect(border.top.color, const Color(0xFFAABBCC));
        expect(border.top.width, kOverflowingLineBorderWidth);
        expect(
          tester
              .widget<Text>(
                find.descendant(
                  of: find.byKey(buttonKey),
                  matching: find.byType(Text),
                ),
              )
              .style!
              .color,
          const Color(0xFF445566),
        );

        final TestGesture mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(find.byKey(buttonKey)));
        await tester.pump();
        expect(buttonDecoration(tester).color, const Color(0xFF778899));
      },
    );

    testWidgets('a missing contrastBorder falls back to currentColor '
        '(the button foreground)', (WidgetTester tester) async {
      // `.mtkoverflow { border-color: var(--vscode-contrastBorder) }`: an
      // undefined variable resolves to CSS `currentColor` = the element's
      // resolved `color` (button.foreground), not the editor foreground.
      final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(<String, int>{
        ...SemiCodeTheme.vsDark.themeColors,
        'button.foreground': 0xFFCC0000,
      });
      expect(theme.colors.buttonBorder, isNull);
      final MonacoEditorController controller = _controller(
        text: '$longLine\nshort',
        stopRenderingLineAfter: 10,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: 640,
              height: 300,
              child: SemiCodeEditor(controller: controller, theme: theme),
            ),
          ),
        ),
      );
      await tester.pump();
      final Border border = buttonDecoration(tester).border! as Border;
      expect(border.top.color, const Color(0xFFCC0000));
      expect(theme.colors.foreground, isNot(const Color(0xFFCC0000)));
    });

    testWidgets('hover highlights + underlines and click expands the line', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await pumpEditor(tester);
      final SemiCodeTheme theme = SemiCodeTheme.vsDark;
      expect(
        buttonDecoration(tester).color,
        theme.color(
          kOverflowingLineBackgroundColorKey,
          fallback: theme.colors.background,
        ),
      );

      final TestGesture mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.byKey(buttonKey)));
      await tester.pump();

      // `.mtkoverflow:hover` background + the port's underline affordance.
      expect(
        buttonDecoration(tester).color,
        theme.color(
          kOverflowingLineHoverBackgroundColorKey,
          fallback: theme.color(
            kOverflowingLineBackgroundColorKey,
            fallback: theme.colors.background,
          ),
        ),
      );
      final Text hoveredText = tester.widget<Text>(
        find.descendant(
          of: find.byKey(buttonKey),
          matching: find.byType(Text),
        ),
      );
      expect(hoveredText.style!.decoration, TextDecoration.underline);

      // The press re-renders the whole line (`stopRenderingLineAfter: -1`).
      await tester.tap(find.byKey(buttonKey));
      await tester.pump();
      expect(_stopAfter(controller), -1);
      expect(find.byKey(buttonKey), findsNothing);
      expect(
        tester
            .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
            .firstWhere((EditorLineWidget row) => row.line.lineNumber == 1)
            .line
            .text,
        longLine,
      );
    });
  });
}
