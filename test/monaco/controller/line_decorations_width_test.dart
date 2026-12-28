// `editor.lineDecorationsWidth` parity tests (wave167), derived from upstream
// VS Code (`bfbf12b35b9`):
// - src/vs/editor/common/config/editorOptions.ts:1286-1297 (`clampedInt`):
//   string → JS `parseInt(value, 10)` (leading integer prefix, or NaN); non-number
//   or NaN → defaultValue (10); `Math.max(minimum, r)` then `Math.min(maximum, r)`;
//   `r | 0` truncation toward zero. Note: Infinity is NOT NaN, so `+Infinity`
//   clamps to 1000 and `-Infinity` clamps to 0.
// - editorOptions.ts:3446-3470 (`class EditorLineDecorationsWidth`):
//   defaultValue 10; `validate` returns `-parseFloat(...)` for
//   `/^\d+(\.\d+)?ch$/` (negative numbers signal a `ch` multiple) and
//   `clampedInt(input, 10, 0, 1000)` otherwise; `compute` multiplies `-value *
//   env.fontInfo.typicalHalfwidthCharacterWidth` for negative values through
//   `clampedInt` and returns non-negative `value` unchanged.
// - editorOptions.ts:3047-3053,3066-3069 (`EditorLayoutInfoComputer`):
//   `if (folding && showFoldingDecoration) lineDecorationsWidth += 16;`
//   (`showFoldingDecoration = showFoldingControls !== 'never'`), then
//   `decorationsLeft = lineNumbersLeft + lineNumbersWidth` and
//   `contentLeft = decorationsLeft + lineDecorationsWidth` — the `+16` happens
//   AFTER the option's 0..1000 clamp and is never re-clamped.
// - Upstream test files referencing `lineDecorationsWidth`:
//   - src/vs/editor/test/browser/config/editorLayoutProvider.test.ts
//     (suite `'Editor ViewLayout - EditorLayoutProvider'`), test
//     `'issue #31312: When wrapping, leave 2px for the cursor'` (line 682):
//     input `lineDecorationsWidth: 26` with harness `folding: false` →
//     `decorationsLeft: 66` (`lineNumbersWidth: 36`), `decorationsWidth: 26`,
//     `contentLeft: 92`. Also default `lineDecorationsWidth: 10` fixtures at
//     lines 129 / 426 / 766 (`noMinimapInput` / `'leaves the rightmost column
//     for the word wrap indicator when wrapping to the viewport'`).
//   - src/vs/editor/test/browser/view/wordWrapIndicator.test.ts:194:
//     `lineDecorationsWidth: 0` (0 is a valid width after min clamp).
//   Upstream has no dedicated `editorOptions.test.ts` case for this key; the
//   validate/compute cases below port `EditorLineDecorationsWidth` +
//   `clampedInt` branch-for-branch.
//
// JS `parseInt` vs Dart note: Dart's `double.parse`/`int.parse` reject trailing
// junk like `'20px'` or `'2ch'` (FormatException) and accept exponents like
// `'1e3'` (=1000). Upstream `parseInt(value, 10)` reads ONLY the optional sign
// plus leading ASCII digits: `'20px'` → 20, `'1e3'` → 1, `'0x10'` (radix 10) → 0.
// The port therefore implements JS `parseInt(..., 10)` prefix parsing explicitly
// and parses the matched digit substring via `double.parse` so arbitrarily long
// digit strings saturate to ±Infinity and clamp just like JS doubles.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/options_registry.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/font_family.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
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
  double hostWidth = 500,
}) async {
  tester.view.physicalSize = Size(hostWidth, 400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller), width: hostWidth),
  );
  await tester.pump();
  return controller;
}

EditorLineNumberGutter _gutter(WidgetTester tester) =>
    tester.widget<EditorLineNumberGutter>(find.byType(EditorLineNumberGutter));

/// Mirrors `_SemiCodeEditorState._measureMetrics`'s measurement of
/// `typicalHalfwidthCharacterWidth` (the advance of `'n'`).
double _halfwidth(MonacoEditorOptions options) {
  final ({String family, List<String> fallback}) resolved =
      resolveMonacoFontFamily(options.fontFamily);
  return measureCharWidth(
    fontSize: options.fontSize,
    fontFamily: resolved.family,
    fontFamilyFallback: resolved.fallback.isEmpty ? null : resolved.fallback,
    letterSpacing: options.letterSpacing,
  );
}

double _lineNumbersWidth(MonacoEditorOptions options, int lineCount) {
  final int digits = lineCount.toString().length;
  final int digitCount = digits > options.lineNumbersMinChars
      ? digits
      : options.lineNumbersMinChars;
  final ({String family, List<String> fallback}) resolved =
      resolveMonacoFontFamily(options.fontFamily);
  final double perDigit = measureDigitWidth(
    fontSize: options.fontSize,
    fontFamily: resolved.family,
    fontFamilyFallback: resolved.fallback.isEmpty ? null : resolved.fallback,
    letterSpacing: options.letterSpacing,
  );
  return (digitCount * perDigit).roundToDouble();
}

/// Rendered `contentLeft`: `MonacoEditorView` sits directly in the gutter Row's
/// `Expanded` after the line-number/decorations gutter.
double _renderedContentLeft(WidgetTester tester) {
  final double editorLeft = tester.getTopLeft(find.byType(SemiCodeEditor)).dx;
  final double contentLeft = tester
      .getTopLeft(find.byType(MonacoEditorView).first)
      .dx;
  return contentLeft - editorLeft;
}

String _text(int lines) =>
    <String>[for (int i = 1; i <= lines; i++) 'line $i'].join('\n');

void main() {
  group('EditorLineDecorationsWidth.validate + compute', () {
    test('default is 10 and optionValue / registry metadata agree', () {
      final MonacoEditorOptions defaults = MonacoEditorOptions.defaults;
      expect(defaults.lineDecorationsWidth, 10);
      expect(defaults.lineDecorationsWidthValidated, 10);
      expect(defaults.optionValue('lineDecorationsWidth'), 10);
      expect(defaults.lineDecorationsWidthInPixels(8), 10);

      final MonacoOptionSpec spec =
          monacoOptionSpecByKey['lineDecorationsWidth']!;
      expect(spec.status, MonacoOptionStatus.implemented);
      expect(spec.type, 'integer');
      expect(spec.defaultValue, 10);
      expect(spec.min, 0);
      expect(spec.max, 1000);
    });

    test('numeric inputs clamp to 0..1000 and truncate like r | 0', () {
      final Map<Object?, int> cases = <Object?, int>{
        0: 0,
        24: 24,
        1000: 1000,
        1001: 1000,
        -5: 0,
        12.7: 12,
        12.2: 12,
        999.99: 999,
      };
      for (final MapEntry<Object?, int> entry in cases.entries) {
        final num validated = MonacoEditorOptions.validateLineDecorationsWidth(
          entry.key,
        );
        expect(validated, entry.value, reason: 'validate(${entry.key})');
        expect(
          MonacoEditorOptions.computeLineDecorationsWidth(
            validated,
            typicalHalfwidthCharacterWidth: 8,
          ),
          entry.value,
          reason: 'compute(${entry.key})',
        );
        expect(
          MonacoEditorOptions(lineDecorationsWidth: entry.key)
              .lineDecorationsWidth,
          entry.value,
          reason: 'field(${entry.key})',
        );
      }
    });

    test('string inputs follow JS parseInt(..., 10) and clamp 0..1000', () {
      final Map<String, int> cases = <String, int>{
        '24': 24,
        '24.9': 24,
        '20px': 20,
        '  24px ': 24,
        '1e3': 1, // parseInt stops at 'e' (not scientific notation).
        '0x10': 0, // radix 10 stops at 'x'.
        '1001px': 1000,
        '-5px': 0,
        'abc': 10,
        '': 10,
        '   ': 10,
        '-': 10,
        '+': 10,
      };
      for (final MapEntry<String, int> entry in cases.entries) {
        expect(
          MonacoEditorOptions.validateLineDecorationsWidth(entry.key),
          entry.value,
          reason: 'validate(${entry.key})',
        );
        expect(
          MonacoEditorOptions.resolveLineDecorationsWidth(
            entry.key,
            typicalHalfwidthCharacterWidth: 8,
          ),
          entry.value,
          reason: 'resolve(${entry.key})',
        );
      }
    });

    test('Nch strings map to negative sentinel and compute against charWidth', () {
      expect(MonacoEditorOptions.validateLineDecorationsWidth('2ch'), -2);
      expect(MonacoEditorOptions.validateLineDecorationsWidth('2.5ch'), -2.5);
      expect(
        MonacoEditorOptions.validateLineDecorationsWidth('2ch'),
        lessThan(0),
      );

      // compute: value < 0 → clampedInt(-value * typicalHalfwidth, 10, 0, 1000).
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          '2ch',
          typicalHalfwidthCharacterWidth: 8,
        ),
        16,
      );
      // -(-2.5) * 7 = 17.5 → r | 0 truncates toward zero → 17 (NOT round → 18).
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          '2.5ch',
          typicalHalfwidthCharacterWidth: 7,
        ),
        17,
      );
      // 0ch: validate returns -0.0 which is NOT < 0 in JS or Dart → compute
      // returns it unchanged (0 px after int truncation).
      expect(MonacoEditorOptions.validateLineDecorationsWidth('0ch'), 0);
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          '0ch',
          typicalHalfwidthCharacterWidth: 8,
        ),
        0,
      );
      // Upper clamp also applies to computed ch pixels: 2000 * 8 = 16000 → 1000.
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          '2000ch',
          typicalHalfwidthCharacterWidth: 8,
        ),
        1000,
      );
    });

    test('"-2ch" never produces a negative ch sentinel: parseInt gives -2 → 0', () {
      // Upstream regex is `/^\d+(\.\d+)?ch$/` (no leading `-`), so '-2ch' falls
      // into `clampedInt` → JS `parseInt('-2ch', 10)` = -2 → Math.max(0, -2) = 0.
      // Because validate already clamped it to 0 (non-negative), compute's
      // `value < 0` branch is never entered and '-2ch' is 0px, NOT 2ch.
      final num validated = MonacoEditorOptions.validateLineDecorationsWidth(
        '-2ch',
      );
      expect(validated, 0);
      expect(
        validated >= 0,
        isTrue,
        reason: 'negative sentinel never produced',
      );
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          '-2ch',
          typicalHalfwidthCharacterWidth: 8,
        ),
        0,
      );
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          '-0.5ch',
          typicalHalfwidthCharacterWidth: 8,
        ),
        0,
      );
    });

    test('regex edge cases: .5ch / 2.ch / 2.5CH / " 2ch" fail ch regex then parseInt', () {
      // Leading '.' fails `^\d+` AND `parseInt('.5ch', 10)` has no leading
      // integer digits → NaN → default 10.
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          '.5ch',
          typicalHalfwidthCharacterWidth: 8,
        ),
        10,
      );
      // `'2.ch'` fails `(\.\d+)?` (dot needs digits) → `parseInt` reads `2` → 2px.
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          '2.ch',
          typicalHalfwidthCharacterWidth: 8,
        ),
        2,
      );
      // Uppercase `CH` is not `ch` → `parseInt('2.5CH', 10)` = 2 → 2px.
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          '2.5CH',
          typicalHalfwidthCharacterWidth: 8,
        ),
        2,
      );
      // Leading space fails anchored `^\d` → `parseInt` trims space and reads 2!
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          ' 2ch',
          typicalHalfwidthCharacterWidth: 8,
        ),
        2,
      );
      // `+2ch` likewise fails `^\d` → `parseInt('+2ch')` = 2px.
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          '+2ch',
          typicalHalfwidthCharacterWidth: 8,
        ),
        2,
      );
    });

    test('null / bool / map / NaN / Infinity match upstream clampedInt', () {
      for (final Object? input in <Object?>[
        null,
        true,
        false,
        double.nan,
        'NaN',
        <String, Object?>{},
        <Object?>[24],
      ]) {
        expect(
          MonacoEditorOptions.resolveLineDecorationsWidth(
            input,
            typicalHalfwidthCharacterWidth: 8,
          ),
          10,
          reason: 'input=$input',
        );
      }
      // Upstream clampedInt only checks isNaN before Math.min/Math.max, so
      // Infinity survives to Math.min(1000, Infinity) = 1000 (1000 | 0 = 1000),
      // and -Infinity → Math.max(0, -Infinity) = 0.
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          double.infinity,
          typicalHalfwidthCharacterWidth: 8,
        ),
        1000,
      );
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          double.negativeInfinity,
          typicalHalfwidthCharacterWidth: 8,
        ),
        0,
      );
      // 400 digits saturate to +Infinity like JS parseInt, then clamp to 1000.
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          '9' * 400,
          typicalHalfwidthCharacterWidth: 8,
        ),
        1000,
      );
      // If typicalHalfwidthCharacterWidth were NaN, compute's clampedInt falls
      // back to defaultValue 10 (matches upstream).
      expect(
        MonacoEditorOptions.resolveLineDecorationsWidth(
          '2ch',
          typicalHalfwidthCharacterWidth: double.nan,
        ),
        10,
      );
    });
  });

  group('MonacoEditorOptions field / copyWith / equality', () {
    test(
      'field computes fallback px and keeps validated value / optionValue',
      () {
        final MonacoEditorOptions options = MonacoEditorOptions(
          lineDecorationsWidth: '2ch',
        );
        expect(options.lineDecorationsWidthValidated, -2);
        expect(options.lineDecorationsWidth, 16); // fallback charWidth 8
        expect(options.optionValue('lineDecorationsWidth'), 16);
        expect(options.lineDecorationsWidthInPixels(10), 20);
      },
    );

    test('copyWith preserves ch multiple unless overridden and updates px', () {
      final MonacoEditorOptions ch = MonacoEditorOptions(
        lineDecorationsWidth: '2ch',
      );
      final MonacoEditorOptions copied = ch.copyWith(fontSize: 16);
      expect(copied.lineDecorationsWidthValidated, -2);
      expect(copied.lineDecorationsWidthInPixels(10), 20);

      expect(
        ch.copyWith(lineDecorationsWidth: '3ch').lineDecorationsWidthValidated,
        -3,
      );
      expect(ch.copyWith(lineDecorationsWidth: '3ch').lineDecorationsWidth, 24);
      expect(
        ch.copyWith(lineDecorationsWidth: 40).lineDecorationsWidthValidated,
        40,
      );
      expect(ch.copyWith(lineDecorationsWidth: 40).lineDecorationsWidth, 40);
      expect(
        ch
            .copyWith(lineDecorationsWidth: 40)
            .optionValue('lineDecorationsWidth'),
        40,
      );
      // Explicit null passed to constructor validates to default 10.
      expect(
        MonacoEditorOptions(lineDecorationsWidth: null).lineDecorationsWidth,
        10,
      );
    });

    test('== hashCode toString distinguish 2ch from fixed 16px', () {
      final MonacoEditorOptions a = MonacoEditorOptions(
        lineDecorationsWidth: '2ch',
      );
      final MonacoEditorOptions b = MonacoEditorOptions(
        lineDecorationsWidth: '2ch',
      );
      final MonacoEditorOptions fixed = MonacoEditorOptions(
        lineDecorationsWidth: 16,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(fixed),
        reason: 'ch multiple scales with font, fixed px does not',
      );
      expect(a.toString(), contains('lineDecorationsWidth: 16'));
    });
  });

  group('SemiCodeEditor gutter + contentLeft wiring', () {
    setUp(clearFontMeasurementCache);
    tearDown(clearFontMeasurementCache);

    testWidgets(
      'numeric lineDecorationsWidth drives decoration padding and gutter width',
      (WidgetTester tester) async {
        for (final int width in <int>[0, 24, 80]) {
          final MonacoEditorOptions options = MonacoEditorOptions(
            fontSize: 14,
            fontFamily: 'monospace',
            folding: false,
            lineDecorationsWidth: width,
          );
          await _pump(tester, text: _text(3), options: options);
          final double lineNumbersWidth = _lineNumbersWidth(options, 3);
          expect(_gutter(tester).padding, width.toDouble());
          expect(
            _gutter(tester).width,
            closeTo(lineNumbersWidth + width, 1e-9),
          );
          expect(
            _renderedContentLeft(tester),
            closeTo(lineNumbersWidth + width, 1e-9),
          );
        }

        // 1001 clamps to 1000 (upstream EditorLineDecorationsWidth 0..1000).
        // Wide host so the 1000px non-flex gutter Row child fits without overflow.
        final MonacoEditorOptions over = MonacoEditorOptions(
          fontSize: 14,
          fontFamily: 'monospace',
          folding: false,
          lineDecorationsWidth: 1001,
        );
        await _pump(tester, text: _text(3), options: over, hostWidth: 2000);
        expect(_gutter(tester).padding, 1000);
        expect(
          _renderedContentLeft(tester),
          closeTo(_lineNumbersWidth(over, 3) + 1000, 1e-9),
        );
      },
    );

    testWidgets(
      'live option changes update decoration column and contentLeft delta',
      (WidgetTester tester) async {
        final MonacoEditorOptions initial = MonacoEditorOptions(
          fontSize: 14,
          fontFamily: 'monospace',
          folding: false,
          lineDecorationsWidth: 24,
        );
        final MonacoEditorController controller = await _pump(
          tester,
          text: _text(3),
          options: initial,
        );
        final double beforeContentLeft = _renderedContentLeft(tester);
        expect(
          beforeContentLeft,
          closeTo(_lineNumbersWidth(initial, 3) + 24, 1e-9),
        );

        controller.options = controller.options.copyWith(
          lineDecorationsWidth: 54,
          folding: false,
        );
        await tester.pump();
        expect(_gutter(tester).padding, 54);
        expect(
          _renderedContentLeft(tester),
          closeTo(beforeContentLeft + 30, 1e-9),
        );
      },
    );

    testWidgets(
      'folding + showFoldingControls add 16 AFTER the 0..1000 option clamp',
      (WidgetTester tester) async {
        final MonacoEditorOptions base = MonacoEditorOptions(
          fontSize: 14,
          fontFamily: 'monospace',
          lineDecorationsWidth: 1000,
          showFoldingControls: MonacoShowFoldingControls.always,
        );
        await _pump(tester, text: _text(3), options: base, hostWidth: 2000);
        final double lineNumbersWidth = _lineNumbersWidth(base, 3);
        // Upstream computeLayout: 1000 + 16 = 1016 (no second clamp to 1000).
        expect(_gutter(tester).padding, 1016);
        expect(_gutter(tester).width, closeTo(lineNumbersWidth + 1016, 1e-9));
        expect(
          _renderedContentLeft(tester),
          closeTo(lineNumbersWidth + 1016, 1e-9),
        );

        await _pump(
          tester,
          text: _text(3),
          options: base.copyWith(
            showFoldingControls: MonacoShowFoldingControls.never,
          ),
          hostWidth: 2000,
        );
        expect(_gutter(tester).padding, 1000);
        expect(
          _renderedContentLeft(tester),
          closeTo(lineNumbersWidth + 1000, 1e-9),
        );

        await _pump(
          tester,
          text: _text(3),
          options: base.copyWith(folding: false),
          hostWidth: 2000,
        );
        expect(_gutter(tester).padding, 1000);
      },
    );

    testWidgets(
      'upstream EditorLayoutProvider issue #31312: lineDecorationsWidth 26 with folding off '
      'gives contentLeft = decorationsLeft + 26 (66 + 26 = 92 upstream)',
      (WidgetTester tester) async {
        // Upstream editorLayoutProvider.test.ts:682 `'issue #31312: When wrapping,
        // leave 2px for the cursor'` passes lineDecorationsWidth: 26 with
        // harness folding: false and asserts decorationsWidth: 26, decorationsLeft:
        // 66 (lineNumbersWidth 36 + glyphMargin 0), contentLeft: 92. Port the exact
        // 66 + 26 = 92 arithmetic plus the live widget layout with custom width 26.
        expect(66 + 26, 92);

        final MonacoEditorOptions options = MonacoEditorOptions(
          fontSize: 14,
          fontFamily: 'monospace',
          lineNumbersMinChars: 3,
          folding: false,
          lineDecorationsWidth: 26,
        );
        await _pump(tester, text: _text(3), options: options);
        final double lineNumbersWidth = _lineNumbersWidth(options, 3);
        expect(_gutter(tester).width, closeTo(lineNumbersWidth + 26, 1e-9));
        expect(
          _renderedContentLeft(tester),
          closeTo(lineNumbersWidth + 26, 1e-9),
        );

        // Upstream default fixture (`lineDecorationsWidth: 10`, folding off)
        // still yields 10px decoration column.
        await _pump(
          tester,
          text: _text(3),
          options: options.copyWith(lineDecorationsWidth: 10),
        );
        expect(_gutter(tester).padding, 10);
        expect(
          _renderedContentLeft(tester),
          closeTo(lineNumbersWidth + 10, 1e-9),
        );
      },
    );

    testWidgets(
      "'2ch' end-to-end uses measured typicalHalfwidthCharacterWidth and rescales on fontSize change",
      (WidgetTester tester) async {
        final MonacoEditorOptions initial = MonacoEditorOptions(
          fontSize: 14,
          fontFamily: 'monospace',
          folding: false,
          lineDecorationsWidth: '2ch',
        );
        final MonacoEditorController controller = await _pump(
          tester,
          text: _text(3),
          options: initial,
        );
        final double expected14 =
            MonacoEditorOptions.computeLineDecorationsWidth(
              -2,
              typicalHalfwidthCharacterWidth: _halfwidth(initial),
            ).toDouble();
        expect(_gutter(tester).padding, expected14);
        expect(
          _gutter(tester).width,
          closeTo(_lineNumbersWidth(initial, 3) + expected14, 1e-9),
        );
        expect(
          _renderedContentLeft(tester),
          closeTo(_lineNumbersWidth(initial, 3) + expected14, 1e-9),
        );

        // Changing fontSize updates the measured typicalHalfwidthCharacterWidth;
        // upstream re-runs compute() on fontInfo change so '2ch' scales with it.
        controller.options = controller.options.copyWith(fontSize: 24);
        await tester.pump();
        final MonacoEditorOptions next = controller.options;
        final double expected24 =
            MonacoEditorOptions.computeLineDecorationsWidth(
              -2,
              typicalHalfwidthCharacterWidth: _halfwidth(next),
            ).toDouble();
        expect(_gutter(tester).padding, expected24);
        expect(
          _renderedContentLeft(tester),
          closeTo(_lineNumbersWidth(next, 3) + expected24, 1e-9),
        );
      },
    );

    testWidgets(
      "extraOptions map input routes through validate + compute with live char width",
      (WidgetTester tester) async {
        final MonacoEditorOptions initial = MonacoEditorOptions(
          fontSize: 14,
          fontFamily: 'monospace',
          folding: false,
          extraOptions: const <String, Object?>{
            'lineDecorationsWidth': '2.5ch',
          },
        );
        final MonacoEditorController controller = await _pump(
          tester,
          text: _text(3),
          options: initial,
        );
        final double expectedCh =
            MonacoEditorOptions.computeLineDecorationsWidth(
              -2.5,
              typicalHalfwidthCharacterWidth: _halfwidth(initial),
            ).toDouble();
        expect(_gutter(tester).padding, expectedCh);

        // Raw '20px' string in the map → parseInt → 20px.
        controller.options = controller.options.copyWith(
          extraOptions: const <String, Object?>{'lineDecorationsWidth': '20px'},
        );
        await tester.pump();
        expect(_gutter(tester).padding, 20);
        expect(
          _renderedContentLeft(tester),
          closeTo(_lineNumbersWidth(initial, 3) + 20, 1e-9),
        );

        // Raw '-2ch' in the map → parseInt('-2ch') = -2 → clamped to 0 (not 2ch).
        controller.options = controller.options.copyWith(
          extraOptions: const <String, Object?>{'lineDecorationsWidth': '-2ch'},
        );
        await tester.pump();
        expect(_gutter(tester).padding, 0);

        // Invalid string falls back to default 10.
        controller.options = controller.options.copyWith(
          extraOptions: const <String, Object?>{'lineDecorationsWidth': 'abc'},
        );
        await tester.pump();
        expect(_gutter(tester).padding, 10);
      },
    );
  });
}
