import '../../../logging/semi_logger.dart';

/// SmartDialog 的旧日志入口，保留 API 以免破坏调用方；
/// 内部统一委托给全库的 [SemiLogger]。
class SmartLog {
  static void d(Object? object) => SemiLogger.d(object);

  static void i(Object? object) => SemiLogger.i(object);
}
