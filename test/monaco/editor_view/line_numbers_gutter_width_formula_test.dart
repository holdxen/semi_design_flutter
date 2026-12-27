// Gutter width formula, derived from upstream
// `EditorLayoutInfoComputer.computeLayout` (VS Code `bfbf12b35b9`):
// - src/vs/editor/common/config/editorOptions.ts:3035
//   `showLineNumbers = (options.get(EditorOption.lineNumbers).renderType !== RenderLineNumbersType.Off)`
// - editorOptions.ts:3036,3055-3059
//   `lineNumbersMinChars = options.get(EditorOption.lineNumbersMinChars)`;
//   `digitCount = Math.max(lineNumbersDigitCount, lineNumbersMinChars)`;
//   `lineNumbersWidth = Math.round(digitCount * maxDigitWidth)` — 0 when
//   `showLineNumbers` is false.
// - editorOptions.ts:3448-3471 `EditorLineDecorationsWidth` default `10`
//   (line 3451).
// - editorOptions.ts:3047-3053
//   `const folding = options.get(EditorOption.folding);`
//   `const showFoldingDecoration = options.get(EditorOption.showFoldingControls) !== 'never';`
//   `if (folding && showFoldingDecoration) { lineDecorationsWidth += 16; }`
// - editorOptions.ts:3066-3069
//   `lineNumbersLeft = glyphMarginLeft + glyphMarginWidth;`
//   `decorationsLeft = lineNumbersLeft + lineNumbersWidth;`
//   `contentLeft = decorationsLeft + lineDecorationsWidth;`
// - editorOptions.ts:6496-6499 `folding` default true; editorOptions.ts:6857-6869
//   `showFoldingControls` default `'mouseover'` with values
//   `always` / `never` / `mouseover` (the `never` description says it reduces
//   the gutter size).
// - editorOptions.ts:6584-6587 `lineNumbersMinChars` default 5, range 1..300.
// - src/vs/editor/browser/config/fontMeasurements.ts:224 maxDigitWidth is the
//   widest of the ten digits (`Math.max(digit0.width, ... digit9.width)`).
// - Port's gutter widget carries `lineNumbersWidth + lineDecorationsWidth`
//   (`decorationsLeft` in upstream coordinates): the digits column plus the
//   decorations/folding column. The port keeps no 40px minimum (upstream has
//   no floor in computeLayout).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/font_family.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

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

Future<MonacoEditorController> _pump(
  WidgetTester tester, {
  required String text,
  required MonacoEditorOptions options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
  await tester.pump();
  return controller;
}

double _gutterWidth(WidgetTester tester) => tester
    .widget<EditorLineNumberGutter>(find.byType(EditorLineNumberGutter))
    .width;

/// Same font description the editor measures the gutter with
/// (`_gutterWidth` passes the resolved family + fallback list).
double _digitWidth({double fontSize = 14}) {
  final ({String family, List<String> fallback}) resolved =
      resolveMonacoFontFamily('monospace');
  return measureDigitWidth(
    fontSize: fontSize,
    fontFamily: resolved.family,
    fontFamilyFallback: resolved.fallback.isEmpty ? null : resolved.fallback,
  );
}

String _text(int lines) =>
    <String>[for (int i = 1; i <= lines; i++) 'line $i'].join('\n');

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets(
    'width is round(max(digits, lineNumbersMinChars) * maxDigitWidth) plus '
    'lineDecorationsWidth (10 + 16 folding)',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pump(
        tester,
        text: _text(3),
        options: MonacoEditorOptions(
          fontSize: 14,
          fontFamily: 'monospace',
          lineNumbersMinChars: 5,
        ),
      );
      final double digitWidth = _digitWidth();
      final double expected = (5 * digitWidth).roundToDouble() + 10 + 16;
      expect(_gutterWidth(tester), closeTo(expected, 1e-9));
      expect(controller.options.lineNumbersMinChars, 5);
    },
  );

  testWidgets('showFoldingControls never drops the 16px folding column', (
    WidgetTester tester,
  ) async {
    final double digitWidth = _digitWidth();
    await _pump(
      tester,
      text: _text(3),
      options: MonacoEditorOptions(
        fontSize: 14,
        fontFamily: 'monospace',
        showFoldingControls: MonacoShowFoldingControls.never,
      ),
    );
    expect(
      _gutterWidth(tester),
      closeTo((5 * digitWidth).roundToDouble() + 10, 1e-9),
    );
  });

  testWidgets('folding false drops the 16px folding column', (
    WidgetTester tester,
  ) async {
    final double digitWidth = measureDigitWidth(
      fontSize: 14,
      fontFamily: 'monospace',
    );
    await _pump(
      tester,
      text: _text(3),
      options: MonacoEditorOptions(
        fontSize: 14,
        fontFamily: 'monospace',
        folding: false,
      ),
    );
    expect(
      _gutterWidth(tester),
      closeTo((5 * digitWidth).roundToDouble() + 10, 1e-9),
    );
  });

  testWidgets('folding always keeps the 16px folding column', (
    WidgetTester tester,
  ) async {
    final double digitWidth = measureDigitWidth(
      fontSize: 14,
      fontFamily: 'monospace',
    );
    await _pump(
      tester,
      text: _text(3),
      options: MonacoEditorOptions(
        fontSize: 14,
        fontFamily: 'monospace',
        showFoldingControls: MonacoShowFoldingControls.always,
      ),
    );
    expect(
      _gutterWidth(tester),
      closeTo((5 * digitWidth).roundToDouble() + 10 + 16, 1e-9),
    );
  });

  testWidgets(
    'digits beyond lineNumbersMinChars widen the column and the 40px floor is '
    'gone',
    (WidgetTester tester) async {
      // A one-digit document with `lineNumbersMinChars: 1` is narrower than
      // the old port floor of 40px: upstream has no floor, so the width is
      // round(1 * digitWidth) + 10 + 16. The test font's digit is 14px wide
      // (1 digit + 26 = 40), so measure the exact formula rather than asserting
      // a strict `< 40` inequality that depends on the font.
      final double digitWidth = _digitWidth();
      await _pump(
        tester,
        text: _text(3),
        options: MonacoEditorOptions(
          fontSize: 14,
          fontFamily: 'monospace',
          lineNumbersMinChars: 1,
        ),
      );
      final double narrow = _gutterWidth(tester);
      expect(narrow, closeTo((1 * digitWidth).roundToDouble() + 10 + 16, 1e-9));

      // The port no longer clamps to a 40px minimum: a smaller font gives
      // round(1 * digitWidth) + 10 + 16 < 40 (upstream computeLayout has no
      // floor at `editorOptions.ts:3055-3059`).
      final double smallDigitWidth = _digitWidth(fontSize: 8);
      await _pump(
        tester,
        text: _text(3),
        options: MonacoEditorOptions(
          fontSize: 8,
          fontFamily: 'monospace',
          lineNumbersMinChars: 1,
        ),
      );
      expect(
        _gutterWidth(tester),
        closeTo((1 * smallDigitWidth).roundToDouble() + 10 + 16, 1e-9),
      );
      expect(_gutterWidth(tester), lessThan(40));

      // 100 lines -> 3 digits win over `lineNumbersMinChars: 1`.
      await _pump(
        tester,
        text: _text(100),
        options: MonacoEditorOptions(
          fontSize: 14,
          fontFamily: 'monospace',
          lineNumbersMinChars: 1,
        ),
      );
      expect(
        _gutterWidth(tester),
        closeTo((3 * digitWidth).roundToDouble() + 10 + 16, 1e-9),
      );
    },
  );

  testWidgets('lineNumbers off gives a zero gutter width', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pump(
      tester,
      text: _text(3),
      options: MonacoEditorOptions(lineNumbers: MonacoLineNumbers.off),
    );
    expect(controller.options.lineNumbersEnabled, isFalse);
    expect(find.byType(EditorLineNumberGutter), findsNothing);
  });
}
