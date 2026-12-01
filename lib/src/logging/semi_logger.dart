// 全库统一日志工具，基于 pub.dev 的 `logger` 包。
//
// 为什么再包一层，而不是各处直接用 `Logger`：
//   * 全库共用一个实例与一个 tag，日志一眼能认出是 Semi 组件库输出；
//   * 默认按 `kDebugMode` 选级别、用 `DevelopmentFilter`——debug 打印、release 静默，
//     不会把内部日志泄漏到宿主的生产控制台；
//   * 宿主只需调用一次 [SemiLogger.configure] 即可改级别 / 换输出 / 接自己的 printer。
//
// 使用示例：
// ```dart
// SemiLogger.d('document rebuilt: $lineCount lines');
// try {
//   ...
// } catch (e, st) {
//   SemiLogger.e('apply edits failed', error: e, stackTrace: st);
// }
// ```
//
// Reference: package:logger 2.x（Logger / PrettyPrinter / DevelopmentFilter）。

import 'package:flutter/foundation.dart' show kDebugMode, kReleaseMode;
import 'package:logger/logger.dart';

// 让宿主只依赖 `semi_design_flutter` 就能拿到配置所需的类型，
// 而不必再单独 `import 'package:logger/logger.dart'`。
export 'package:logger/logger.dart'
    show
        ConsoleOutput,
        DevelopmentFilter,
        Level,
        LogFilter,
        LogOutput,
        LogPrinter,
        MemoryOutput,
        PrettyPrinter,
        ProductionFilter,
        SimplePrinter;

/// 全库统一日志入口。
class SemiLogger {
  SemiLogger._();

  /// 日志 tag，出现在每条日志前缀里。
  static const String name = 'SemiDesign';

  /// 当前生效级别；低于它的日志会被过滤器丢弃。
  ///
  /// 默认 debug 模式 `debug`、release 模式 `warning`，由 [configure] 改动。
  static Level _level = kDebugMode ? Level.debug : Level.warning;

  static LogFilter? _filter;
  static LogPrinter? _printer;
  static LogOutput? _output;

  static Logger _logger = _create();

  static Logger _create() {
    return Logger(
      // DevelopmentFilter 在 debug 全开、release 全静默；宿主若要线上保留告警/错误，
      // 可 `configure(filter: ProductionFilter(), level: Level.warning)`。
      filter: _filter ?? DevelopmentFilter(),
      printer: _printer ??
          PrettyPrinter(
            methodCount: 0,
            errorMethodCount: 8,
            lineLength: 100,
            colors: !kReleaseMode,
            printEmojis: true,
          ),
      output: _output,
      level: _level,
    );
  }

  /// 调整全局日志配置；宿主通常在 `main()` 里调用一次。
  ///
  /// 传 `null` 的项保持不变。传了任意参数都会用新配置重建内部 Logger。
  static void configure({
    Level? level,
    LogFilter? filter,
    LogPrinter? printer,
    LogOutput? output,
  }) {
    if (level != null) _level = level;
    if (filter != null) _filter = filter;
    if (printer != null) _printer = printer;
    if (output != null) _output = output;
    _logger = _create();
  }

  /// 当前生效级别。
  static Level get level => _level;

  static String _tag(Object? message) => '[$name] $message';

  /// trace：最细粒度，通常只在深度排查时打开。
  static void t(Object? message,
          {Object? error, StackTrace? stackTrace, DateTime? time}) =>
      _logger.t(_tag(message), error: error, stackTrace: stackTrace, time: time);

  /// debug：开发期诊断信息。
  static void d(Object? message,
          {Object? error, StackTrace? stackTrace, DateTime? time}) =>
      _logger.d(_tag(message), error: error, stackTrace: stackTrace, time: time);

  /// info：正常流程中的关键节点。
  static void i(Object? message,
          {Object? error, StackTrace? stackTrace, DateTime? time}) =>
      _logger.i(_tag(message), error: error, stackTrace: stackTrace, time: time);

  /// warning：可恢复的异常或非预期状态。
  static void w(Object? message,
          {Object? error, StackTrace? stackTrace, DateTime? time}) =>
      _logger.w(_tag(message), error: error, stackTrace: stackTrace, time: time);

  /// error：操作失败，但仍能继续运行。
  static void e(Object? message,
          {Object? error, StackTrace? stackTrace, DateTime? time}) =>
      _logger.e(_tag(message), error: error, stackTrace: stackTrace, time: time);

  /// fatal：不可恢复的错误。
  static void f(Object? message,
          {Object? error, StackTrace? stackTrace, DateTime? time}) =>
      _logger.f(_tag(message), error: error, stackTrace: stackTrace, time: time);
}
