// `editor.lineNumbersMinChars` 的上游证据：
// - vscode src/vs/editor/common/config/editorOptions.ts:6584-6587
//   `lineNumbersMinChars: register(new EditorIntOption(
//   EditorOption.lineNumbersMinChars, 'lineNumbersMinChars', 5, 1, 300))`
//   —— 默认 5，值域 1..300（EditorIntOption 的 validate 按该范围夹取）。
// - src/vs/editor/common/config/editorOptions.ts:3056-3058
//   `const digitCount = Math.max(lineNumbersDigitCount, lineNumbersMinChars);`
//   `lineNumbersWidth = Math.round(digitCount * maxDigitWidth);`
//   `lineNumbersDigitCount` = `digitCount(model.getLineCount())`
//   （src/vs/editor/browser/config/editorConfiguration.ts:190,223；默认 1）。
// 端口只接线宽度效果，行号文本本身与 `editorLineNumbers` 无关。
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';

void main() {
  test('defaults to the upstream 5 and validates like EditorIntOption', () {
    expect(MonacoEditorOptions.defaults.lineNumbersMinChars, 5);
    expect(MonacoEditorOptions().optionValue('lineNumbersMinChars'), 5);

    // EditorIntOption(…, 5, 1, 300) 的夹取。
    expect(MonacoEditorOptions(lineNumbersMinChars: 0).lineNumbersMinChars, 1);
    expect(
      MonacoEditorOptions(lineNumbersMinChars: 500).lineNumbersMinChars,
      300,
    );
    expect(
      MonacoEditorOptions(lineNumbersMinChars: 10).lineNumbersMinChars,
      10,
    );
  });

  test('copyWith and equality carry lineNumbersMinChars', () {
    final MonacoEditorOptions base = MonacoEditorOptions(
      lineNumbersMinChars: 7,
    );
    expect(
      base.copyWith(fontSize: 15).lineNumbersMinChars,
      7,
      reason: '未传该参数时保持当前值',
    );
    expect(base.copyWith(lineNumbersMinChars: 12).lineNumbersMinChars, 12);
    expect(
      base.copyWith(lineNumbersMinChars: 0).lineNumbersMinChars,
      1,
      reason: 'copyWith 也走构造器的值域夹取',
    );
    expect(base, MonacoEditorOptions(lineNumbersMinChars: 7));
    expect(base.hashCode, MonacoEditorOptions(lineNumbersMinChars: 7).hashCode);
    expect(base, isNot(MonacoEditorOptions(lineNumbersMinChars: 8)));
  });
}
