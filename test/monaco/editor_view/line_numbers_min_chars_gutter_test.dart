// Gutter 宽度使用 `editor.lineNumbersMinChars` 的上游证据：
// - src/vs/editor/common/config/editorOptions.ts:3056-3058
//   `digitCount = Math.max(lineNumbersDigitCount, lineNumbersMinChars)`
//   `lineNumbersWidth = Math.round(digitCount * maxDigitWidth)`
// - src/vs/editor/common/config/editorOptions.ts:6584-6587
//   默认 5，值域 1..300。
// - src/vs/editor/browser/config/editorConfiguration.ts:190,223
//   `lineNumbersDigitCount = digitCount(model.getLineCount())`（默认 1）。
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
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

/// The width the editor hands to the line-number gutter.
double _gutterWidth(WidgetTester tester) => tester
    .widget<EditorLineNumberGutter>(find.byType(EditorLineNumberGutter))
    .width;

String _text(int lines) =>
    <String>[for (int i = 1; i <= lines; i++) 'line $i'].join('\n');

void main() {
  testWidgets('minChars widens the gutter for a short document', (
    WidgetTester tester,
  ) async {
    await _pump(
      tester,
      text: _text(3),
      options: MonacoEditorOptions(lineNumbersMinChars: 1),
    );
    final double one = _gutterWidth(tester);

    await _pump(
      tester,
      text: _text(3),
      options: MonacoEditorOptions(lineNumbersMinChars: 10),
    );
    final double ten = _gutterWidth(tester);

    expect(
      ten,
      greaterThan(one),
      reason: '宽度按 max(行号位数, lineNumbersMinChars) * 数字宽 计算',
    );
  });

  testWidgets('line-number digits win once they exceed minChars', (
    WidgetTester tester,
  ) async {
    await _pump(
      tester,
      text: _text(3),
      options: MonacoEditorOptions(lineNumbersMinChars: 1),
    );
    final double oneDigit = _gutterWidth(tester);

    await _pump(
      tester,
      text: _text(100),
      options: MonacoEditorOptions(lineNumbersMinChars: 1),
    );
    final double threeDigits = _gutterWidth(tester);

    expect(
      threeDigits,
      greaterThan(oneDigit),
      reason: '100 行有 3 位行号，此时 max(digits, minChars) = 3 > 1',
    );
  });
}
