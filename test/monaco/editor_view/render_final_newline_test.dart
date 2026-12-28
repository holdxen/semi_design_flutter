// `editor.renderFinalNewline` (`on | off | dimmed`) in the line-number gutter.
//
// Upstream evidence (VS Code 1.148.0, HEAD bfbf12b35b9):
// * src/vs/editor/common/config/editorOptions.ts:6750-6754:
//   `renderFinalNewline: register(new EditorStringEnumOption(...,
//   (platform.isLinux ? 'dimmed' : 'on') as 'off' | 'on' | 'dimmed',
//   ['off', 'on', 'dimmed'], { description: "Render last line number when the
//   file ends with a newline." }))`; `EditorStringEnumOption.validate`
//   (`editorOptions.ts:1432-1434`) uses `stringSet(input, defaultValue,
//   allowedValues)`, so an unknown value falls back to the default. The
//   captured standalone reference (`docs/monaco_parity/reference/defaults.json`)
//   is `'on'` (the macOS default), which is what the port models.
// * src/vs/editor/browser/viewParts/lineNumbers/lineNumbers.ts:30,55,66-68:
//   `_renderFinalNewline = options.get(EditorOption.renderFinalNewline)`
//   re-read on every configuration change.
// * lineNumbers.ts:186-194 (`prepareRender`):
//     if (lineNumber === lineCount && viewModel.getLineLength(lineNumber) === 0) {
//       // this is the last line
//       if (this._renderFinalNewline === 'off') { renderLineNumber = ''; }
//       if (this._renderFinalNewline === 'dimmed') {
//         extraClassNames += ' dimmed-line-number';
//       }
//     }
//   — applied after the mode's own label (so `on`, `relative` and `interval`
//   are all affected) and before `modelLineNumber === _activeModelLineNumber`
//   adds ` active-line-number` (lineNumbers.ts:195-197).
// * lineNumbers.ts:110-145 `_getLineRenderLineNumber`: the mode label itself
//   (relative distance with the real number on the cursor line, interval every
//   10th + cursor + last line) is unchanged by renderFinalNewline.
// * lineNumbers.ts:220-229 (theming participant):
//     const editorLineNumbersColor = theme.getColor(editorLineNumbers);
//     const editorDimmedLineNumberColor = theme.getColor(editorDimmedLineNumber);
//     if (editorDimmedLineNumberColor) { ... .line-numbers.dimmed-line-number
//       { color: <dimmed>; } }
//     else if (editorLineNumbersColor) { ... .line-numbers.dimmed-line-number
//       { color: editorLineNumbersColor.transparent(0.4) } }
// * src/vs/editor/common/core/editorColorRegistry.ts:51:
//   `editorDimmedLineNumber = registerColor('editorLineNumber.dimmedForeground',
//   null, ...)` — registered null, so the built-in themes resolve null and
//   take the 40% transparent fallback (`theme-colors.json` records
//   `editorLineNumber.dimmedForeground: null` for vs/vs-dark/hc-black/hc-light).
// * lineNumbers.css:25-33: `.line-numbers` uses `editorLineNumber.foreground`;
//   `.line-numbers.active-line-number` uses `editorLineNumber.activeForeground`.
//   The dimmed rule is emitted by the theming participant at runtime, i.e.
//   AFTER the static stylesheet, with equal specificity, so it wins on the
//   active line too (prepareRender adds both classes to the empty final line).
// * No upstream `.test.ts` file references `renderFinalNewline` (grep over
//   `src/vs/editor/test` and other `*.test.ts` finds none); the expectations
//   below are derived from the source above.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart'
    show DiffEditorGutterPainter, DiffEditorPane;
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart'
    show SemiDiffTheme;
import 'package:semi_design_flutter/src/monaco/diff/editor/semi_diff_editor.dart'
    show SemiDiffEditor;
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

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
  SemiCodeTheme? theme,
  double height = 300,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(controller: controller, theme: theme),
      height: height,
    ),
  );
  await tester.pump();
  return controller;
}

EditorGutterPainter _gutterPainter(WidgetTester tester) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.byKey(const ValueKey<String>('editor-line-number-gutter')),
  );
  return paint.painter! as EditorGutterPainter;
}

const Color _lineNumber = Color(0xFF858585);
const Color _activeLineNumber = Color(0xFFC6C6C6);
const Color _dimmedFromForeground = Color(0x66858585); // 0xFF858585 * 0.4

SemiCodeTheme _darkTheme({int? dimmedForeground}) =>
    SemiCodeTheme.fromThemeColors(<String, int>{
      'editor.background': 0xFF1E1E1E,
      'editor.foreground': 0xFFD4D4D4,
      'editorLineNumber.foreground': 0xFF858585,
      'editorLineNumber.activeForeground': 0xFFC6C6C6,
      'editorLineNumber.dimmedForeground': ?dimmedForeground,
    });

void main() {
  group('MonacoEditorOptions.renderFinalNewline', () {
    test('defaults to on and round-trips every upstream value', () {
      expect(
        MonacoEditorOptions.defaults.renderFinalNewline,
        MonacoRenderFinalNewline.on,
      );
      expect(
        MonacoEditorOptions.defaults.optionValue('renderFinalNewline'),
        'on',
      );
      for (final String value in <String>['on', 'off', 'dimmed']) {
        final MonacoEditorOptions options = MonacoEditorOptions(
          renderFinalNewline: value,
        );
        expect(
          options.renderFinalNewline.key,
          value,
          reason: 'renderFinalNewline: "$value" is a valid enum value',
        );
        expect(options.optionValue('renderFinalNewline'), value);
        expect(
          options.copyWith().renderFinalNewline,
          options.renderFinalNewline,
        );
      }
    });

    test('invalid values fall back to the default like stringSet', () {
      // `EditorStringEnumOption.validate` (editorOptions.ts:1432-1434):
      // `stringSet(input, this.defaultValue, this._allowedValues)`.
      for (final Object? value in <Object?>['bogus', true, false, 0, 1]) {
        expect(
          MonacoEditorOptions(renderFinalNewline: value).renderFinalNewline,
          MonacoRenderFinalNewline.on,
          reason: 'value $value → defaultValue',
        );
      }
      expect(
        MonacoRenderFinalNewline.fromValue('dimmed'),
        MonacoRenderFinalNewline.dimmed,
      );
      expect(
        MonacoRenderFinalNewline.fromValue(MonacoRenderFinalNewline.off),
        MonacoRenderFinalNewline.off,
      );
    });

    test('copyWith updates the field; equality and hashCode follow it', () {
      final MonacoEditorOptions base = MonacoEditorOptions.defaults;
      final MonacoEditorOptions off = base.copyWith(renderFinalNewline: 'off');
      expect(off.renderFinalNewline, MonacoRenderFinalNewline.off);
      expect(off, isNot(equals(base)));
      expect(off.hashCode, isNot(base.hashCode));
      expect(off.copyWith(renderFinalNewline: 'on'), equals(base));
      expect(
        base.copyWith(renderFinalNewline: 'bogus').renderFinalNewline,
        MonacoRenderFinalNewline.on,
      );
      expect(off.toString(), contains('renderFinalNewline: off'));
    });
  });

  group('lineNumberLabel with renderFinalNewline', () {
    test('on keeps the empty final line number in every mode', () {
      for (final MonacoLineNumbers mode in <MonacoLineNumbers>[
        MonacoLineNumbers.on,
        MonacoLineNumbers.relative,
        MonacoLineNumbers.interval,
      ]) {
        expect(
          lineNumberLabel(
            mode: mode,
            modelLineNumber: 4,
            cursorModelLineNumber: 1,
            finalModelLineNumber: 4,
            finalLineIsEmpty: true,
          ),
          isNotEmpty,
          reason: '${mode.name}: default on renders the final line number',
        );
      }
    });

    test('off hides the empty final line in on, relative and interval', () {
      // on: line 4 → ''; relative (cursor 1): distance 3 → ''; interval: the
      // final line is always shown by the mode (lineNumbers.ts:138-141), but
      // renderFinalNewline === 'off' clears the label (lineNumbers.ts:188-190).
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.on,
          modelLineNumber: 4,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 4,
          renderFinalNewline: MonacoRenderFinalNewline.off,
          finalLineIsEmpty: true,
        ),
        '',
      );
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.relative,
          modelLineNumber: 4,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 4,
          renderFinalNewline: MonacoRenderFinalNewline.off,
          finalLineIsEmpty: true,
        ),
        '',
      );
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.interval,
          modelLineNumber: 4,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 4,
          renderFinalNewline: MonacoRenderFinalNewline.off,
          finalLineIsEmpty: true,
        ),
        '',
        reason: 'interval 模式最后一行也显示行号，但 off 会清空它',
      );
    });

    test('off leaves a non-empty final line and earlier lines alone', () {
      // Document does not end with a newline: getLineLength(lineCount) > 0.
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.on,
          modelLineNumber: 4,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 4,
          renderFinalNewline: MonacoRenderFinalNewline.off,
          finalLineIsEmpty: false,
        ),
        '4',
        reason: 'no trailing newline: last line shows its number',
      );
      // Non-final lines are untouched.
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.on,
          modelLineNumber: 3,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 4,
          renderFinalNewline: MonacoRenderFinalNewline.off,
          finalLineIsEmpty: true,
        ),
        '3',
      );
    });

    test('dimmed keeps the label; the painter carries the dimmed colour', () {
      for (final MonacoLineNumbers mode in <MonacoLineNumbers>[
        MonacoLineNumbers.on,
        MonacoLineNumbers.relative,
        MonacoLineNumbers.interval,
      ]) {
        expect(
          lineNumberLabel(
            mode: mode,
            modelLineNumber: 4,
            cursorModelLineNumber: 1,
            finalModelLineNumber: 4,
            renderFinalNewline: MonacoRenderFinalNewline.dimmed,
            finalLineIsEmpty: true,
          ),
          isNotEmpty,
          reason: '${mode.name}: dimmed only adds a class, not clear the label',
        );
      }
    });

    test('an empty document mirrors upstream getLineLength(1) === 0', () {
      // An empty document has lineCount 1 with line 1 empty, so upstream
      // treats it as "ends with a newline" too (lineNumbers.ts:186).
      final Document document = Document.create('');
      addTearDown(document.dispose);
      expect(document.getLineCount(), 1);
      expect(document.getLineLength(1), 0);
      final EditorGutterPainter painter = EditorGutterPainter(
        document: document,
        metrics: const EditorLineMetrics(
          fontSize: 16,
          lineHeight: 20,
          charWidth: 8,
          letterSpacing: 0,
        ),
        scrollTop: 0,
        padding: 8,
        color: const Color(0xFF000000),
        textStyle: const TextStyle(fontSize: 16, color: Color(0xFF000000)),
        activeColor: const Color(0xFFC6C6C6),
        renderFinalNewline: MonacoRenderFinalNewline.off,
        highlightColor: const Color(0x00000000),
      );
      expect(
        painter.labelForModelLine(1),
        '',
        reason: 'line 1 is lineCount && length 0',
      );
      expect(painter.isDimmedFinalLine(1), isFalse);
    });
  });

  group('dimmedLineNumberColor', () {
    test('uses editorLineNumber.dimmedForeground when set', () {
      const Color dimmed = Color(0xFF808080);
      expect(
        dimmedLineNumberColor(
          dimmedForeground: dimmed,
          lineNumberForeground: const Color(0xFF858585),
        ),
        dimmed,
      );
    });

    test('falls back to editorLineNumber.foreground at 40% alpha', () {
      // `editorLineNumbersColor.transparent(0.4)` (lineNumbers.ts:226): the
      // upstream Color.transparent multiplies alpha by the factor.
      final Color? color = dimmedLineNumberColor(
        dimmedForeground: null,
        lineNumberForeground: const Color(0xFF858585),
      );
      expect(color, _dimmedFromForeground);
      expect(color!.a, closeTo(0xFF / 255 * 0.4, 0.002));
    });

    test('returns null when neither key is set (no rule is emitted)', () {
      expect(
        dimmedLineNumberColor(
          dimmedForeground: null,
          lineNumberForeground: null,
        ),
        isNull,
      );
    });
  });

  group('SemiCodeEditor end-to-end', () {
    testWidgets('default (on) renders the final empty line number', (
      WidgetTester tester,
    ) async {
      await _pump(
        tester,
        text: 'a\nb\n',
        options: MonacoEditorOptions(),
        theme: _darkTheme(),
      );
      final EditorGutterPainter painter = _gutterPainter(tester);
      expect(painter.renderFinalNewline, MonacoRenderFinalNewline.on);
      expect(painter.labelForModelLine(3), '3');
      // Cursor is on line 1; the empty final line uses the normal foreground.
      expect(painter.colorForModelLine(3), _lineNumber);
      expect(painter.isDimmedFinalLine(3), isFalse);
    });

    testWidgets(
      'off hides the final empty line number in on/relative/interval modes '
      'while the cursor moves',
      (WidgetTester tester) async {
        for (final MonacoLineNumbers mode in <MonacoLineNumbers>[
          MonacoLineNumbers.on,
          MonacoLineNumbers.relative,
          MonacoLineNumbers.interval,
        ]) {
          final MonacoEditorController controller = await _pump(
            tester,
            text: 'a\nb\n',
            options: MonacoEditorOptions(
              lineNumbers: mode,
              renderFinalNewline: 'off',
            ),
            theme: _darkTheme(),
          );
          final EditorGutterPainter painter = _gutterPainter(tester);
          expect(painter.renderFinalNewline, MonacoRenderFinalNewline.off);
          expect(painter.labelForModelLine(3), '', reason: mode.name);
          expect(painter.labelForModelLine(1), isNotEmpty, reason: mode.name);
          if (mode == MonacoLineNumbers.on) {
            expect(painter.labelForModelLine(2), '2');
          }
          if (mode == MonacoLineNumbers.relative) {
            expect(painter.labelForModelLine(2), '1');
          }
          // Move the cursor to the final line: relative mode would render its
          // real number there (distance 0), but the final-newline override
          // still wins because `prepareRender` clears the label after the
          // mode label.
          controller.setSelections(<Selection>[
            Selection.collapsed(const Position(3, 1)),
          ]);
          await tester.pump();
          final EditorGutterPainter moved = _gutterPainter(tester);
          expect(
            moved.labelForModelLine(3),
            '',
            reason: '${mode.name}: off hides the final line even on the cursor',
          );
          if (mode == MonacoLineNumbers.relative) {
            expect(moved.labelForModelLine(1), '2');
          }
        }
      },
    );

    testWidgets(
      'off leaves the last line number when there is no trailing newline',
      (WidgetTester tester) async {
        await _pump(
          tester,
          text: 'a\nb\nc',
          options: MonacoEditorOptions(renderFinalNewline: 'off'),
          theme: _darkTheme(),
        );
        final EditorGutterPainter painter = _gutterPainter(tester);
        expect(painter.labelForModelLine(3), '3');
        expect(painter.colorForModelLine(3), _lineNumber);
      },
    );

    testWidgets('a single-line document with no newline keeps its number', (
      WidgetTester tester,
    ) async {
      await _pump(
        tester,
        text: 'only line',
        options: MonacoEditorOptions(renderFinalNewline: 'off'),
        theme: _darkTheme(),
      );
      final EditorGutterPainter painter = _gutterPainter(tester);
      expect(painter.labelForModelLine(1), '1');
    });

    testWidgets(
      'dimmed paints the final line with the 40% foreground fallback',
      (WidgetTester tester) async {
        await _pump(
          tester,
          text: 'a\nb\n',
          options: MonacoEditorOptions(renderFinalNewline: 'dimmed'),
          theme: _darkTheme(),
        );
        final EditorGutterPainter painter = _gutterPainter(tester);
        expect(painter.renderFinalNewline, MonacoRenderFinalNewline.dimmed);
        expect(painter.isDimmedFinalLine(3), isTrue);
        // Cursor is on line 1; line 3 is the empty final line → dimmed only.
        expect(painter.colorForModelLine(3), _dimmedFromForeground);
        expect(painter.colorForModelLine(1), _activeLineNumber);
        expect(painter.labelForModelLine(3), '3');
      },
    );

    testWidgets(
      'dimmed uses editorLineNumber.dimmedForeground when the theme sets it',
      (WidgetTester tester) async {
        const int dimmed = 0xFF808080;
        await _pump(
          tester,
          text: 'a\nb\n',
          options: MonacoEditorOptions(renderFinalNewline: 'dimmed'),
          theme: _darkTheme(dimmedForeground: dimmed),
        );
        final EditorGutterPainter painter = _gutterPainter(tester);
        expect(painter.colorForModelLine(3), const Color(dimmed));
      },
    );

    testWidgets(
      'cursor on the dimmed final line: dimmed rule wins over active-line, '
      'like the theming participant rule emitted after lineNumbers.css',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pump(
          tester,
          text: 'a\nb\n',
          options: MonacoEditorOptions(renderFinalNewline: 'dimmed'),
          theme: _darkTheme(),
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(3, 1)),
        ]);
        await tester.pump();
        final EditorGutterPainter painter = _gutterPainter(tester);
        expect(painter.isDimmedFinalLine(3), isTrue);
        expect(
          painter.colorForModelLine(3),
          _dimmedFromForeground,
          reason: 'dimmed 规则与 active 同特异性但后发，末行同时带两个类时取 dimmed 色',
        );
        expect(painter.labelForModelLine(3), '3');
      },
    );
  });

  group('diff editor gutter', () {
    Future<({DiffEditorPane pane, MonacoEditorController modified})> mountPanes(
      WidgetTester tester, {
      required String originalText,
      required String modifiedText,
      required MonacoEditorOptions options,
    }) async {
      final MonacoEditorController original = MonacoEditorController(
        text: originalText,
        options: options.copyWith(readOnly: true),
      );
      final MonacoEditorController modified = MonacoEditorController(
        text: modifiedText,
        options: options,
      );
      addTearDown(() {
        original.dispose();
        modified.dispose();
      });
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: originalText,
            modifiedText: modifiedText,
            originalController: original,
            modifiedController: modified,
            readOnly: false,
            theme: _darkTheme(),
            renderSideBySide: true,
            useInlineViewWhenSpaceIsLimited: false,
          ),
        ),
      );
      await tester.pump();
      final List<DiffEditorPane> panes = tester
          .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
          .toList();
      return (pane: panes.first, modified: modified);
    }

    DiffEditorGutterPainter paneGutter(WidgetTester tester, String side) {
      final CustomPaint paint = tester.widget<CustomPaint>(
        find.byKey(ValueKey<String>('diff-gutter-$side')),
      );
      return paint.painter! as DiffEditorGutterPainter;
    }

    testWidgets('side-by-side gutter follows renderFinalNewline off/dimmed', (
      WidgetTester tester,
    ) async {
      // Modified ends with a newline (line 3 is empty); original does not.
      await mountPanes(
        tester,
        originalText: 'a\nb\nc',
        modifiedText: 'a\nb\n',
        options: MonacoEditorOptions(renderFinalNewline: 'off'),
      );
      final DiffEditorGutterPainter modifiedGutter = paneGutter(
        tester,
        'modified',
      );
      expect(modifiedGutter.renderFinalNewline, MonacoRenderFinalNewline.off);
      expect(modifiedGutter.finalModelLineNumber, 3);
      expect(modifiedGutter.finalLineIsEmpty, isTrue);
      expect(modifiedGutter.labelForModelLine(3), '');
      expect(modifiedGutter.labelForModelLine(1), '1');
      final DiffEditorGutterPainter originalGutter = paneGutter(
        tester,
        'original',
      );
      expect(originalGutter.finalModelLineNumber, 3);
      expect(originalGutter.finalLineIsEmpty, isFalse);
      expect(originalGutter.labelForModelLine(3), '3');
    });

    testWidgets('dimmed final line uses the diff theme dimmed colour', (
      WidgetTester tester,
    ) async {
      await mountPanes(
        tester,
        originalText: 'a\nb\nc',
        modifiedText: 'a\nb\n',
        options: MonacoEditorOptions(renderFinalNewline: 'dimmed'),
      );
      final DiffEditorGutterPainter modifiedGutter = paneGutter(
        tester,
        'modified',
      );
      expect(modifiedGutter.isDimmedFinalLine(3), isTrue);
      expect(modifiedGutter.labelForModelLine(3), '3');
      expect(
        modifiedGutter.numberColorForModelLine(3),
        SemiDiffTheme.of(_darkTheme()).lineNumberDimmedForeground,
      );
      // Non-final lines keep editorLineNumber.foreground.
      expect(
        modifiedGutter.numberColorForModelLine(2),
        SemiDiffTheme.of(_darkTheme()).lineNumberForeground,
      );
      final DiffEditorGutterPainter originalGutter = paneGutter(
        tester,
        'original',
      );
      expect(originalGutter.isDimmedFinalLine(3), isFalse);
    });
  });
}
