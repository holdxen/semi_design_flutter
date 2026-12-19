// `editor.lineNumbers` 选项的上游证据：
// - vscode src/vs/editor/common/config/editorOptions.ts：
//   `RenderLineNumbersType { Off = 0, On = 1, Relative = 2, Interval = 3,
//   Custom = 4 }`；`EditorRenderLineNumbersOption` 默认
//   `{ renderType: On, renderFn: null }`，schema enum 为
//   'off'|'on'|'relative'|'interval'，`validate` 把未识别的字符串归为 Off。
// 端口保留早先的 boolean 形式（true -> on / false -> off）作为兼容入口。
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';

void main() {
  test('render types match upstream RenderLineNumbersType', () {
    expect(MonacoLineNumbers.off.renderType, 0);
    expect(MonacoLineNumbers.on.renderType, 1);
    expect(MonacoLineNumbers.relative.renderType, 2);
    expect(MonacoLineNumbers.interval.renderType, 3);
    expect(MonacoLineNumbers.off.key, 'off');
    expect(MonacoLineNumbers.on.key, 'on');
    expect(MonacoLineNumbers.relative.key, 'relative');
    expect(MonacoLineNumbers.interval.key, 'interval');
    expect(MonacoLineNumbers.off.isRendered, isFalse);
    expect(MonacoLineNumbers.on.isRendered, isTrue);
    expect(MonacoLineNumbers.relative.isRendered, isTrue);
    expect(MonacoLineNumbers.interval.isRendered, isTrue);
  });

  test('optionValue reports the upstream {renderType, renderFn} object', () {
    expect(
      MonacoEditorOptions().optionValue('lineNumbers'),
      <String, Object?>{'renderType': 1, 'renderFn': null},
      reason: '上游默认 renderType = On',
    );
    for (final MonacoLineNumbers mode in MonacoLineNumbers.values) {
      expect(
        MonacoEditorOptions(lineNumbers: mode).optionValue('lineNumbers'),
        <String, Object?>{'renderType': mode.renderType, 'renderFn': null},
        reason: mode.key,
      );
    }
  });

  test('validate accepts the four upstream strings', () {
    expect(MonacoLineNumbers.fromValue('off'), MonacoLineNumbers.off);
    expect(MonacoLineNumbers.fromValue('on'), MonacoLineNumbers.on);
    expect(MonacoLineNumbers.fromValue('relative'), MonacoLineNumbers.relative);
    expect(MonacoLineNumbers.fromValue('interval'), MonacoLineNumbers.interval);
    // 上游 `validate` 的 else 分支：不认识的值落到 Off。
    expect(MonacoLineNumbers.fromValue('custom'), MonacoLineNumbers.off);
    // 未提供（undefined/null）时保持默认 On。
    expect(MonacoLineNumbers.fromValue(null), MonacoLineNumbers.on);
    // 端口旧 boolean 形式。
    expect(MonacoLineNumbers.fromValue(false), MonacoLineNumbers.off);
    expect(MonacoLineNumbers.fromValue(true), MonacoLineNumbers.on);
    expect(MonacoLineNumbers.fromBool(false), MonacoLineNumbers.off);
    expect(MonacoLineNumbers.fromBool(true), MonacoLineNumbers.on);
  });

  test('legacy boolean callers and copyWith stay source-compatible', () {
    final MonacoEditorOptions on = MonacoEditorOptions(lineNumbers: true);
    expect(on.lineNumbers, MonacoLineNumbers.on);
    expect(on.lineNumbersEnabled, isTrue);

    final MonacoEditorOptions off = MonacoEditorOptions(lineNumbers: false);
    expect(off.lineNumbers, MonacoLineNumbers.off);
    expect(off.lineNumbersEnabled, isFalse);

    expect(
      off.copyWith(lineNumbers: true).lineNumbers,
      MonacoLineNumbers.on,
    );
    expect(
      on.copyWith(lineNumbers: false).lineNumbersEnabled,
      isFalse,
    );
    // copyWith 也接受枚举，且未传该参数时保持当前模式。
    final MonacoEditorOptions relative = on.copyWith(
      lineNumbers: MonacoLineNumbers.relative,
    );
    expect(relative.lineNumbers, MonacoLineNumbers.relative);
    expect(
      relative.copyWith(fontSize: 13).lineNumbers,
      MonacoLineNumbers.relative,
    );
    expect(
      MonacoEditorOptions(lineNumbers: MonacoLineNumbers.interval)
          .copyWith(lineNumbers: 'off')
          .lineNumbers,
      MonacoLineNumbers.off,
    );
  });

  test('equality and defaults treat the legacy boolean like its enum', () {
    expect(MonacoEditorOptions().lineNumbers, MonacoLineNumbers.on);
    expect(
      MonacoEditorOptions(lineNumbers: true),
      MonacoEditorOptions(lineNumbers: MonacoLineNumbers.on),
    );
    expect(
      MonacoEditorOptions(lineNumbers: false),
      MonacoEditorOptions(lineNumbers: MonacoLineNumbers.off),
    );
    expect(
      MonacoEditorOptions(lineNumbers: false).hashCode,
      MonacoEditorOptions(lineNumbers: MonacoLineNumbers.off).hashCode,
    );
  });
}
