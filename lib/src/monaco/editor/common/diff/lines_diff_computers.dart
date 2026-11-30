// 1:1 port of vscode/src/vs/editor/common/diff/linesDiffComputers.ts

import 'default_lines_diff_computer/default_lines_diff_computer.dart'
    show DefaultLinesDiffComputer;
import './external_lines_diff_computer.dart' show getExternalLinesDiffComputer;
import './legacy_lines_diff_computer.dart' show LegacyLinesDiffComputer;
import './lines_diff_computer.dart' show ILinesDiffComputer;

/// 1:1: `export const linesDiffComputers = { ... satisfies Record<...> }`
class LinesDiffComputers {
  ILinesDiffComputer getLegacy() => LegacyLinesDiffComputer();

  ILinesDiffComputer getDefault() => DefaultLinesDiffComputer();

  Future<ILinesDiffComputer> getAdvancedExternal() =>
      getExternalLinesDiffComputer(false);

  Future<ILinesDiffComputer> getAdvancedWasm() =>
      getExternalLinesDiffComputer(true);
}

final LinesDiffComputers linesDiffComputers = LinesDiffComputers();
