// Port of VSCode `src/vs/editor/common/diff/linesDiffComputers.ts`
// (`linesDiffComputers`) plus the name → computer resolution of
// `resolveLinesDiffComputer` (`src/vs/editor/common/services/editorWebWorker.ts`).
//
// Upstream:
//
// ```ts
// export const linesDiffComputers = {
//   getLegacy: () => new LegacyLinesDiffComputer(),
//   getDefault: () => new DefaultLinesDiffComputer(),
//   getAdvancedExternal: () => getExternalLinesDiffComputer(false),
//   getAdvancedWasm: () => getExternalLinesDiffComputer(true),
// };
//
// function resolveLinesDiffComputer(algorithm: DiffAlgorithmName) {
//   switch (algorithm) {
//     case 'legacy': return linesDiffComputers.getLegacy();
//     case 'advanced': return linesDiffComputers.getDefault();
//     case 'advanced-external': return linesDiffComputers.getAdvancedExternal();
//     case 'advanced-wasm': return linesDiffComputers.getAdvancedWasm();
//   }
// }
// ```
//
// `getAdvancedExternal` / `getAdvancedWasm` build an
// `ExternalLinesDiffComputer` that talks to the editor web worker
// (`externalLinesDiffComputer.ts`); the Dart port has no worker transport and its
// `externalLinesDiffComputer.ts` counterpart is not ported, so both fall back to
// `getDefault()` — the same computer upstream's `advanced` selects. This is the
// documented deviation recorded in `DiffAlgorithm` (the option itself still
// accepts and stores the upstream names).
import 'default_lines_diff_computer.dart';
import 'editor/diff_editor_options.dart' show DiffAlgorithm;
import 'legacy_lines_diff_computer.dart';
import 'lines_diff_computer.dart';

abstract final class LinesDiffComputers {
  static ILinesDiffComputer getLegacy() => LegacyLinesDiffComputer();

  static ILinesDiffComputer getDefault() => DefaultLinesDiffComputer();

  /// Upstream `linesDiffComputers.getAdvancedExternal()` (`ExternalLinesDiffComputer`
  /// with `useWasm: false`). Not ported: falls back to [getDefault].
  static ILinesDiffComputer getAdvancedExternal() => getDefault();

  /// Upstream `linesDiffComputers.getAdvancedWasm()` (`ExternalLinesDiffComputer`
  /// with `useWasm: true`). Not ported: falls back to [getDefault].
  static ILinesDiffComputer getAdvancedWasm() => getDefault();

  /// 1:1: `resolveLinesDiffComputer` (`editorWebWorker.ts`) over
  /// `linesDiffComputers`: maps the `diffEditor.diffAlgorithm` option value to
  /// the computer that computes the diff.
  static ILinesDiffComputer resolve(DiffAlgorithm algorithm) =>
      switch (algorithm) {
        DiffAlgorithm.legacy => getLegacy(),
        DiffAlgorithm.advanced => getDefault(),
        DiffAlgorithm.advancedExternal => getAdvancedExternal(),
        DiffAlgorithm.advancedWasm => getAdvancedWasm(),
      };
}
