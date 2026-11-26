// ---------------------------------------------------------------------------
// Partial port of vscode/src/vs/editor/contrib/folding/browser/folding.ts @bfbf12b
//
// The full folding.ts (1326 lines, editor-contribution wiring, keybindings,
// DOM mouse handling, actions) is still `pending`. This file currently carries
// ONLY the dependency-closed pure declarations that leaf files import:
//   - `SelectedLines`              (used by foldingRanges.ts + foldingModel.ts)
//   - `RangeProvider` / `FoldingLimitReporter` (used by the range providers)
// Each declaration is a literal 1:1 copy of its source block; when the full
// folding.ts is ported these are moved into it and this partial file is
// deleted. Tracked in PORT_PROGRESS.md as folding.ts = pending.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show IDisposable;
import 'foldingRanges.dart' show FoldingRegions;

// ---------------------------------------------------------------------------
// 1:1: `export interface SelectedLines` (folding.ts:587-589)
// ---------------------------------------------------------------------------

abstract class SelectedLines {
  bool startsInside(int startLine, int endLine);
}

// ---------------------------------------------------------------------------
// 1:1: `export interface RangeProvider` (folding.ts)
// ---------------------------------------------------------------------------

abstract class RangeProvider implements IDisposable {
  String get id;
  Future<FoldingRegions?> compute(Object? cancelationToken);
  @override
  void dispose();
}

// ---------------------------------------------------------------------------
// 1:1: `export interface FoldingLimitReporter` (folding.ts)
// ---------------------------------------------------------------------------

abstract class FoldingLimitReporter {
  int get limit;
  void update(int computed, Object? limit);
}

// ---------------------------------------------------------------------------
// 1:1: `export function toSelectedLines(selections: Selection[] | null)`
// (folding.ts:591-598) — the empty-array branch; the mapped branch needs the
// editor `Selection` type and lands with the full folding.ts port.
// ---------------------------------------------------------------------------

class EmptySelectedLines implements SelectedLines {
  const EmptySelectedLines();

  @override
  bool startsInside(int startLine, int endLine) => false;
}

/// 1:1: `if (!selections || selections.length === 0) return { startsInside: () => false };`
SelectedLines toSelectedLinesEmpty() => const EmptySelectedLines();
