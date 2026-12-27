// Active line-number colour in every mode, independent of
// `renderLineHighlight`. Upstream evidence:
// - src/vs/editor/browser/viewParts/lineNumbers/lineNumbers.ts:43-45
//   `_lastCursorModelPosition = new Position(1, 1); ... _activeModelLineNumber = 1;`
// - lineNumbers.ts:73-86 `onCursorStateChanged` sets
//   `_activeModelLineNumber = _lastCursorModelPosition.lineNumber` from
//   `e.selections[0]` (the primary selection) on every cursor move, with no
//   check of `renderLineHighlight`.
// - lineNumbers.ts:147-151 `prepareRender` returns early (no output) when the
//   mode is `RenderLineNumbersType.Off`.
// - lineNumbers.ts:195-197:
//   `if (modelLineNumber === this._activeModelLineNumber) {
//     extraClassNames += ' active-line-number';
//   }` — applied in `on`, `relative` and `interval` (the modes that reach
//   `prepareRender`); in `relative` the cursor line is the
//   `relative-current-line-number` span showing its real number
//   (lineNumbers.ts:122-128), in `interval` the cursor line is always printed
//   (lineNumbers.ts:130-142).
// - lineNumbers.css:27-33:
//   `.monaco-editor .line-numbers { color: var(--vscode-editorLineNumber-foreground); }`
//   `.monaco-editor .line-numbers.active-line-number {
//     color: var(--vscode-editorLineNumber-activeForeground); }`
// - src/vs/editor/browser/viewParts/currentLineHighlight/currentLineHighlight.ts:184-196:
//   `_shouldRenderInMargin` / `_shouldRenderInContent` are the only places
//   `renderLineHighlight` gates the current-line background/border; the
//   active-line-number class never consults it.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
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
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller, theme: theme)),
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

EditorLineNumberGutter _gutterWidget(WidgetTester tester) =>
    tester.widget<EditorLineNumberGutter>(find.byType(EditorLineNumberGutter));

String _text(int lines) =>
    <String>[for (int i = 1; i <= lines; i++) 'line $i'].join('\n');

const Color _lineNumber = Color(0xFF858585);
const Color _activeLineNumber = Color(0xFFC6C6C6);

SemiCodeTheme _darkTheme() => SemiCodeTheme.fromThemeColors(const <String, int>{
  'editor.background': 0xFF1E1E1E,
  'editor.foreground': 0xFFD4D4D4,
  'editorLineNumber.foreground': 0xFF858585,
  'editorLineNumber.activeForeground': 0xFFC6C6C6,
});

void main() {
  testWidgets(
    'on mode paints the cursor line with editorLineNumber.activeForeground '
    'for every renderLineHighlight value',
    (WidgetTester tester) async {
      for (final MonacoRenderLineHighlight mode
          in MonacoRenderLineHighlight.values) {
        final MonacoEditorController controller = await _pump(
          tester,
          text: _text(3),
          options: MonacoEditorOptions(
            lineNumbers: MonacoLineNumbers.on,
            renderLineHighlight: mode,
          ),
          theme: _darkTheme(),
        );
        final EditorGutterPainter painter = _gutterPainter(tester);
        expect(
          painter.colorForModelLine(1),
          _activeLineNumber,
          reason: '${mode.name}: cursor line (line 1) is active-line-number',
        );
        expect(
          painter.colorForModelLine(2),
          _lineNumber,
          reason: '${mode.name}: non-cursor lines keep foreground',
        );
        // The margin background/border still follows renderLineHighlight
        // (`currentLineHighlight.ts:184-189`), not the active-line colour.
        expect(
          _gutterWidget(tester).showLineHighlight,
          mode == MonacoRenderLineHighlight.gutter ||
              mode == MonacoRenderLineHighlight.all,
          reason: mode.name,
        );

        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 1)),
        ]);
        await tester.pump();
        final EditorGutterPainter moved = _gutterPainter(tester);
        expect(
          moved.colorForModelLine(2),
          _activeLineNumber,
          reason: '${mode.name}: active colour follows the cursor',
        );
        expect(
          moved.colorForModelLine(1),
          _lineNumber,
          reason: '${mode.name}: the old cursor line loses the active colour',
        );
      }
    },
  );

  testWidgets(
    'interval mode paints the cursor line active even when it is not a '
    'multiple of ten',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pump(
        tester,
        text: _text(25),
        options: MonacoEditorOptions(
          lineNumbers: MonacoLineNumbers.interval,
          renderLineHighlight: MonacoRenderLineHighlight.none,
        ),
        theme: _darkTheme(),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(7, 1)),
      ]);
      await tester.pump();
      final EditorGutterPainter painter = _gutterPainter(tester);
      expect(painter.lineNumbersMode, MonacoLineNumbers.interval);
      expect(painter.labelForModelLine(7), '7');
      expect(painter.labelForModelLine(9), '');
      expect(painter.labelForModelLine(10), '10');
      expect(painter.labelForModelLine(25), '25');
      expect(
        painter.colorForModelLine(7),
        _activeLineNumber,
        reason: 'interval always prints the cursor line and marks it active',
      );
      expect(painter.colorForModelLine(10), _lineNumber);
      expect(painter.colorForModelLine(20), _lineNumber);
      expect(painter.colorForModelLine(25), _lineNumber);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(10, 1)),
      ]);
      await tester.pump();
      final EditorGutterPainter moved = _gutterPainter(tester);
      expect(moved.colorForModelLine(10), _activeLineNumber);
      expect(moved.colorForModelLine(7), _lineNumber);
      expect(moved.colorForModelLine(20), _lineNumber);
    },
  );

  testWidgets(
    'relative mode paints the cursor line active with renderLineHighlight '
    'none, neighbours keep the foreground colour',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pump(
        tester,
        text: _text(5),
        options: MonacoEditorOptions(
          lineNumbers: MonacoLineNumbers.relative,
          renderLineHighlight: MonacoRenderLineHighlight.none,
        ),
        theme: _darkTheme(),
      );
      final EditorGutterPainter painter = _gutterPainter(tester);
      expect(painter.colorForModelLine(1), _activeLineNumber);
      expect(painter.colorForModelLine(2), _lineNumber);
      expect(painter.labelForModelLine(1), '1');
      expect(painter.labelForModelLine(2), '1');

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(3, 1)),
      ]);
      await tester.pump();
      final EditorGutterPainter moved = _gutterPainter(tester);
      expect(moved.colorForModelLine(3), _activeLineNumber);
      expect(moved.colorForModelLine(1), _lineNumber);
      expect(moved.colorForModelLine(2), _lineNumber);
      expect(moved.labelForModelLine(3), '3');
      expect(moved.labelForModelLine(2), '1');
    },
  );

  testWidgets('off mode renders no gutter at all', (WidgetTester tester) async {
    await _pump(
      tester,
      text: _text(3),
      options: MonacoEditorOptions(
        lineNumbers: MonacoLineNumbers.off,
        renderLineHighlight: MonacoRenderLineHighlight.all,
      ),
      theme: _darkTheme(),
    );
    expect(
      find.byKey(const ValueKey<String>('editor-line-number-gutter')),
      findsNothing,
    );
  });
}
