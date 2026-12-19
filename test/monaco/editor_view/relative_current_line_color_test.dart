// `relative` 模式当前行颜色（`relative-current-line-number`）的上游证据：
// - src/vs/editor/browser/viewParts/lineNumbers/lineNumbers.ts:124-126
//   `diff === 0` 时返回
//   `'<span class="relative-current-line-number">' + modelLineNumber + '</span>'`。
// - src/vs/editor/browser/viewParts/lineNumbers/lineNumbers.css:17-21
//   `.monaco-editor .relative-current-line-number { text-align: left;
//   display: inline-block; width: 100%; }` —— 该 span **没有**自己的颜色规则，
//   因此它继承外层 `.line-numbers` 的颜色 `editorLineNumber.foreground`
//   （lineNumbers.css:21-23），而不是某個专用 key：上游不存在
//   `editor.relativeLineNumberForeground`（grep 上游确认无此 color id）。
// - lineNumbers.ts:195-197 `if (modelLineNumber === this._activeModelLineNumber)
//   extraClassNames += ' active-line-number';` 与 lineNumbers.css:24-27
//   `.monaco-editor .line-numbers.active-line-number { color:
//   var(--vscode-editorLineNumber-activeForeground); }`
//   —— 相对模式下距离 0 的这一行同时带 `.active-line-number`，所以当前行是
//   唯一使用 `editorLineNumber.activeForeground` 的行号。
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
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
    'relative current line uses editorLineNumber.activeForeground, others keep '
    'editorLineNumber.foreground',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pump(
        tester,
        text: _text(5),
        options: MonacoEditorOptions(
          lineNumbers: MonacoLineNumbers.relative,
          renderLineHighlight: MonacoRenderLineHighlight.line,
        ),
        theme: _darkTheme(),
      );
      final EditorGutterPainter painter = _gutterPainter(tester);
      expect(painter.lineNumbersMode, MonacoLineNumbers.relative);
      // 上游 prepareRender 的 active-line-number 与 renderLineHighlight 无关：
      // 这里的 default `line` 高亮不会置空这一行号颜色。
      expect(
        painter.colorForModelLine(1),
        _activeLineNumber,
        reason: '当前行（距离 0、显示真实行号）用 editorLineNumber.activeForeground',
      );
      expect(
        painter.colorForModelLine(2),
        _lineNumber,
        reason: '其它相对行号保持 editorLineNumber.foreground',
      );
      expect(painter.labelForModelLine(1), '1');

      controller.setSelections(<Selection>[Selection(3, 1, 3, 1)]);
      await tester.pump();

      final EditorGutterPainter moved = _gutterPainter(tester);
      expect(moved.colorForModelLine(3), _activeLineNumber);
      expect(moved.colorForModelLine(1), _lineNumber);
      expect(moved.colorForModelLine(2), _lineNumber);
      expect(moved.labelForModelLine(3), '3', reason: '距离 0 显示真实行号');
    },
  );

  testWidgets(
    'missing theme color falls back to the normal line-number color',
    (WidgetTester tester) async {
      await _pump(
        tester,
        text: _text(3),
        options: MonacoEditorOptions(
          lineNumbers: MonacoLineNumbers.relative,
          renderLineHighlight: MonacoRenderLineHighlight.line,
        ),
        // 旧式手工调色板：没有 themeColors，因此没有 editorLineNumber.* key。
        theme: const SemiCodeTheme(
          colors: EditorLayerColors(
            background: Color(0xFF1E1E1E),
            foreground: Color(0xFFD4D4D4),
            selection: Color(0xFF264F78),
            currentLine: Color(0x00000000),
          ),
        ),
      );
      final EditorGutterPainter painter = _gutterPainter(tester);
      expect(
        painter.colorForModelLine(1),
        painter.colorForModelLine(2),
        reason: '主题无 activeForeground 时回退到普通行号颜色，当前行不再突出',
      );
      expect(
        painter.colorForModelLine(1),
        painter.colorForModelLine(3),
        reason: '回退后整列同色，当前行不再突出',
      );
    },
  );
}
