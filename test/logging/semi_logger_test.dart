// SemiLogger 的行为：统一 tag、按级别过滤、错误对象随日志记录。
//
// 用 package:logger 自带的 MemoryOutput 捕获输出，避免依赖控制台。
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:logger/logger.dart' show MemoryOutput, OutputEvent;

String _flatten(MemoryOutput output) =>
    output.buffer.map((OutputEvent e) => e.lines.join('\n')).join('\n');

void main() {
  tearDown(() {
    // 还原成默认输出，避免影响其它测试。
    SemiLogger.configure(
      level: Level.debug,
      filter: DevelopmentFilter(),
      output: ConsoleOutput(),
    );
  });

  test('debug 日志带 SemiDesign tag 写入', () {
    final MemoryOutput output = MemoryOutput();
    SemiLogger.configure(
      output: output,
      level: Level.debug,
      filter: DevelopmentFilter(),
    );

    SemiLogger.d('hello world');

    final String text = _flatten(output);
    expect(text, contains('hello world'));
    expect(text, contains('SemiDesign'));
  });

  test('低于当前级别的日志被丢弃', () {
    final MemoryOutput output = MemoryOutput();
    SemiLogger.configure(
      output: output,
      level: Level.warning,
      filter: ProductionFilter(),
    );

    SemiLogger.d('drop-me');
    SemiLogger.w('keep-me');

    final String text = _flatten(output);
    expect(text, isNot(contains('drop-me')),
        reason: 'debug 低于 warning，应被过滤');
    expect(text, contains('keep-me'));
  });

  test('error 日志随附的异常也会被记录', () {
    final MemoryOutput output = MemoryOutput();
    SemiLogger.configure(
      output: output,
      level: Level.debug,
      filter: DevelopmentFilter(),
    );

    SemiLogger.e('boom', error: StateError('bad state'));

    final String text = _flatten(output);
    expect(text, contains('boom'));
    expect(text, contains('bad state'));
  });
}
