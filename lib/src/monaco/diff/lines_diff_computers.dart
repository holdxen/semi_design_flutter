// Port of VSCode `src/vs/editor/common/diff/linesDiffComputers.ts`
// （只保留纯 Dart 的 legacy/default；外部/WASM 计算器属于宿主服务胶水，不移植）。
import 'lines_diff_computer.dart';
import 'legacy_lines_diff_computer.dart';
import 'default_lines_diff_computer.dart';

abstract final class LinesDiffComputers {
  static ILinesDiffComputer getLegacy() => LegacyLinesDiffComputer();

  static ILinesDiffComputer getDefault() => DefaultLinesDiffComputer();
}
