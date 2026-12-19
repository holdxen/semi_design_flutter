// `editor.lineNumbers` 四模式的上游证据：
// - vscode src/vs/editor/common/config/editorOptions.ts：
//   `RenderLineNumbersType`（Off=0/On=1/Relative=2/Interval=3）与
//   `EditorRenderLineNumbersOption.validate`（'off'|'on'|'relative'|'interval'）。
// - vscode src/vs/editor/browser/viewParts/lineNumbers/lineNumbers.ts
//   `_getLineRenderLineNumber`：
//     * relative：`|_lastCursorModelPosition.lineNumber - modelLineNumber|`，
//       距离为 0 时显示真实行号（被包进 `relative-current-line-number` span）。
//     * interval：每 10 行显示一次真实行号，另外永远显示当前行和最后一行。
//     * `_lastCursorModelPosition` 取 `e.selections[0]`（primary selection）的模型位置。
//   `prepareRender` 在 `renderType === Off` 时直接不输出任何行号。
// 因此这里断言 label 计算（纯函数）+ gutter 是否拿到模式/primary 光标行。
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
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

/// The gutter painter currently mounted (the path the gutter actually paints).
EditorGutterPainter _gutterPainter(WidgetTester tester) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.byKey(const ValueKey<String>('editor-line-number-gutter')),
  );
  return paint.painter! as EditorGutterPainter;
}

/// A document with exactly [lines] model lines (no trailing newline, so the
/// final line number is [lines] — interval mode renders that line).
String _text(int lines) =>
    <String>[for (int i = 1; i <= lines; i++) 'line $i'].join('\n');

void main() {
  group('upstream _getLineRenderLineNumber', () {
    test('relative renders distance to the cursor, real line number on it', () {
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.relative,
          modelLineNumber: 3,
          cursorModelLineNumber: 3,
          finalModelLineNumber: 10,
        ),
        '3',
        reason: '距离 0 时上游显示真实行号，而不是 0',
      );
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.relative,
          modelLineNumber: 1,
          cursorModelLineNumber: 3,
          finalModelLineNumber: 10,
        ),
        '2',
      );
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.relative,
          modelLineNumber: 10,
          cursorModelLineNumber: 3,
          finalModelLineNumber: 10,
        ),
        '7',
      );
      // 光标下方与上方对称。
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.relative,
          modelLineNumber: 5,
          cursorModelLineNumber: 8,
          finalModelLineNumber: 10,
        ),
        '3',
      );
    });

    test('interval renders every 10th line, the cursor line and the last line',
        () {
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.interval,
          modelLineNumber: 10,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 25,
        ),
        '10',
      );
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.interval,
          modelLineNumber: 20,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 25,
        ),
        '20',
      );
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.interval,
          modelLineNumber: 5,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 25,
        ),
        '',
      );
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.interval,
          modelLineNumber: 7,
          cursorModelLineNumber: 7,
          finalModelLineNumber: 25,
        ),
        '7',
        reason: '间隔模式仍然永远显示光标所在行',
      );
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.interval,
          modelLineNumber: 25,
          cursorModelLineNumber: 7,
          finalModelLineNumber: 25,
        ),
        '25',
        reason: '最后一行即使不是 10 的倍数也要显示',
      );
    });
  });

  testWidgets('relative gutter recomputes when the primary cursor moves',
      (WidgetTester tester) async {
    final MonacoEditorController controller = await _pump(
      tester,
      text: _text(5),
      options: MonacoEditorOptions(lineNumbers: MonacoLineNumbers.relative),
    );
    expect(_gutterPainter(tester).cursorLine, 1);
    expect(_gutterPainter(tester).lineNumbersMode, MonacoLineNumbers.relative);
    expect(_gutterPainter(tester).labelForModelLine(3), '2');

    controller.setSelections(<Selection>[Selection(4, 1, 4, 1)]);
    await tester.pump();

    final EditorGutterPainter moved = _gutterPainter(tester);
    expect(moved.cursorLine, 4, reason: '相对行号必须以新的光标行重算');
    expect(moved.labelForModelLine(4), '4', reason: '当前行显示真实行号');
    expect(moved.labelForModelLine(1), '3');
    expect(moved.labelForModelLine(5), '1');
  });

  testWidgets('relative gutter follows the primary of a multi-cursor state',
      (WidgetTester tester) async {
    final MonacoEditorController controller = await _pump(
      tester,
      text: _text(8),
      options: MonacoEditorOptions(lineNumbers: MonacoLineNumbers.relative),
    );
    // 上游 `e.selections[0]` 是 primary：故意让第 2 行先出现，primary 在第 6 行。
    controller.setSelections(<Selection>[
      Selection(6, 1, 6, 1),
      Selection(2, 1, 2, 1),
    ]);
    await tester.pump();

    expect(_gutterPainter(tester).cursorLine, 6);
    expect(_gutterPainter(tester).labelForModelLine(2), '4');
    expect(_gutterPainter(tester).labelForModelLine(6), '6');
    expect(_gutterPainter(tester).labelForModelLine(8), '2');
  });

  testWidgets('interval gutter shows multiples of 10, the cursor and the last '
      'line', (WidgetTester tester) async {
    final MonacoEditorController controller = await _pump(
      tester,
      text: _text(25),
      options: MonacoEditorOptions(lineNumbers: MonacoLineNumbers.interval),
    );
    expect(_gutterPainter(tester).lineNumbersMode, MonacoLineNumbers.interval);
    expect(_gutterPainter(tester).labelForModelLine(1), '1');
    expect(_gutterPainter(tester).labelForModelLine(9), '');
    expect(_gutterPainter(tester).labelForModelLine(10), '10');
    expect(_gutterPainter(tester).labelForModelLine(20), '20');
    expect(_gutterPainter(tester).labelForModelLine(25), '25');

    controller.setSelections(<Selection>[Selection(7, 1, 7, 1)]);
    await tester.pump();

    expect(_gutterPainter(tester).cursorLine, 7);
    expect(_gutterPainter(tester).labelForModelLine(7), '7');
    expect(_gutterPainter(tester).labelForModelLine(3), '');
    expect(_gutterPainter(tester).labelForModelLine(10), '10');
  });

  testWidgets('off mode renders no gutter; on mode renders absolute numbers',
      (WidgetTester tester) async {
    await _pump(
      tester,
      text: _text(3),
      options: MonacoEditorOptions(lineNumbers: MonacoLineNumbers.off),
    );
    expect(
      find.byKey(const ValueKey<String>('editor-line-number-gutter')),
      findsNothing,
    );

    await _pump(
      tester,
      text: _text(3),
      options: MonacoEditorOptions(lineNumbers: 'on'),
    );
    final EditorGutterPainter painter = _gutterPainter(tester);
    expect(painter.lineNumbersMode, MonacoLineNumbers.on);
    expect(painter.labelForModelLine(1), '1');
    expect(painter.labelForModelLine(3), '3');
  });
}
