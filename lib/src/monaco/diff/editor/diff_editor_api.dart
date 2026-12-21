// The diff editor's data API, split out of the Flutter widgets so it can be
// tested without a `WidgetTester` and reused by the standalone facade.
//
// Upstream references (VS Code `src/vs/editor/browser/widget/diffEditor/`):
//   * `diffEditorWidget.ts` `getLineChanges()` / `getDiffComputationResult()`
//     and `toLineChanges(state)`;
//   * `diffEditorViewModel.ts` `DiffState` (`mappings`, `movedTexts`,
//     `identical`, `quitEarly`);
//   * `diffEditorWidget.ts` `saveViewState()` / `restoreViewState()`
//     returning `IDiffEditorViewState` (`editorCommon.ts`), which stores each
//     inner editor's `ICodeEditorViewState` (cursor state + view state) plus
//     the diff model's serialized state (the Dart type lives next to
//     `MonacoDiffEditor`, because it composes the editor view state type);
//   * `diffEditorViewModel.ts` `UnchangedRegion` / `serializeState`.
//
// The port keeps the same shapes with these Dart differences:
//   * the legacy `ILineChange` is a class instead of a structural interface
//     (Dart has no structural object typing);
//   * the modern `changes2` field points at the same
//     `DetailedLineRangeMapping` list the diff algorithm produced;
//   * view states are plain serializable value objects (`Position` /
//     `Selection` are the port's own core types).
import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import '../diff_computer.dart' show ICharChange, ILineChange;
import '../line_range.dart';
import '../lines_diff_computer.dart' show LinesDiff, MovedText;
import '../range_mapping.dart';

/// A line change, 1:1 with upstream `ILineChange` (legacy shape).
///
/// `originalEndLineNumber == 0` marks an insertion and
/// `modifiedEndLineNumber == 0` a deletion, exactly like
/// `legacyLinesDiffComputer.ts`; `charChanges` is null for insertions/deletions
/// (`toLineChanges` drops the inner changes there) and only present for
/// replacements.
class LineChange implements ILineChange {
  const LineChange({
    required this.originalStartLineNumber,
    required this.originalEndLineNumber,
    required this.modifiedStartLineNumber,
    required this.modifiedEndLineNumber,
    this.charChanges,
  });

  @override
  final int originalStartLineNumber;
  @override
  final int originalEndLineNumber;
  @override
  final int modifiedStartLineNumber;
  @override
  final int modifiedEndLineNumber;
  @override
  final List<ICharChange>? charChanges;

  /// `true` for a pure insertion (`originalEndLineNumber == 0`).
  bool get isInsertion => originalEndLineNumber == 0 && modifiedEndLineNumber != 0;

  /// `true` for a pure deletion (`modifiedEndLineNumber == 0`).
  bool get isDeletion => modifiedEndLineNumber == 0 && originalEndLineNumber != 0;

  @override
  String toString() =>
      'LineChange(original: $originalStartLineNumber-$originalEndLineNumber, '
      'modified: $modifiedStartLineNumber-$modifiedEndLineNumber, '
      'chars: ${charChanges?.length ?? 0})';
}

/// One character-level change, 1:1 with upstream `ICharChange`.
class CharChange implements ICharChange {
  const CharChange({
    required this.originalStartLineNumber,
    required this.originalStartColumn,
    required this.originalEndLineNumber,
    required this.originalEndColumn,
    required this.modifiedStartLineNumber,
    required this.modifiedStartColumn,
    required this.modifiedEndLineNumber,
    required this.modifiedEndColumn,
  });

  @override
  final int originalStartLineNumber;
  @override
  final int originalEndLineNumber;
  @override
  final int modifiedStartLineNumber;
  @override
  final int modifiedEndLineNumber;
  @override
  final int originalStartColumn;
  @override
  final int originalEndColumn;
  @override
  final int modifiedStartColumn;
  @override
  final int modifiedEndColumn;
}

/// 1:1 port of `toLineChanges` from `diffEditorWidget.ts`.
///
/// Insertions and deletions use the legacy zero-line convention:
///   * insertion: `originalStartLineNumber = original.startLineNumber - 1`,
///     `originalEndLineNumber = 0`;
///   * deletion: `modifiedStartLineNumber = modified.startLineNumber - 1`,
///     `modifiedEndLineNumber = 0`;
///   * inner changes are dropped for both (upstream sets
///     `innerChanges = undefined`).
/// Everything else maps the exclusive line range to the inclusive legacy range
/// (`endLineNumberExclusive - 1`).
List<ILineChange> toLineChanges(List<DetailedLineRangeMapping> mappings) {
  final List<ILineChange> result = <ILineChange>[];
  for (final DetailedLineRangeMapping mapping in mappings) {
    final LineRange original = mapping.original;
    final LineRange modified = mapping.modified;
    final int originalStartLineNumber;
    final int originalEndLineNumber;
    final int modifiedStartLineNumber;
    final int modifiedEndLineNumber;
    List<ICharChange>? charChanges = mapping.innerChanges == null
        ? null
        : <ICharChange>[
            for (final RangeMapping m in mapping.innerChanges!)
              CharChange(
                originalStartLineNumber: m.originalRange.startLineNumber,
                originalStartColumn: m.originalRange.startColumn,
                originalEndLineNumber: m.originalRange.endLineNumber,
                originalEndColumn: m.originalRange.endColumn,
                modifiedStartLineNumber: m.modifiedRange.startLineNumber,
                modifiedStartColumn: m.modifiedRange.startColumn,
                modifiedEndLineNumber: m.modifiedRange.endLineNumber,
                modifiedEndColumn: m.modifiedRange.endColumn,
              ),
          ];

    if (original.isEmpty) {
      // Insertion.
      originalStartLineNumber = original.startLineNumber - 1;
      originalEndLineNumber = 0;
      charChanges = null;
    } else {
      originalStartLineNumber = original.startLineNumber;
      originalEndLineNumber = original.endLineNumberExclusive - 1;
    }

    if (modified.isEmpty) {
      // Deletion.
      modifiedStartLineNumber = modified.startLineNumber - 1;
      modifiedEndLineNumber = 0;
      charChanges = null;
    } else {
      modifiedStartLineNumber = modified.startLineNumber;
      modifiedEndLineNumber = modified.endLineNumberExclusive - 1;
    }

    result.add(
      LineChange(
        originalStartLineNumber: originalStartLineNumber,
        originalEndLineNumber: originalEndLineNumber,
        modifiedStartLineNumber: modifiedStartLineNumber,
        modifiedEndLineNumber: modifiedEndLineNumber,
        charChanges: charChanges,
      ),
    );
  }
  return result;
}

/// The result of `diffEditorWidget.getDiffComputationResult()`.
///
/// `changes` / `changes2` mirror upstream's deprecated legacy vs. modern
/// representations of exactly the same diff. `identical` is upstream's
/// byte-wise equality (not "no computed changes": ignoring trailing whitespace
/// can produce an empty change list for non-identical documents). `quitEarly`
/// is the diff computer's `hitTimeout`.
///
/// [moves] mirrors the underlying `DiffState.movedTexts`, which upstream
/// computes when `experimental.showMoves && renderSideBySide`
/// (`diffEditorOptions.ts` `showMoves`, consumed by
/// `diffEditorViewModel.ts` as `computeMoves`). Upstream's widget-level
/// `getDiffComputationResult()` does not expose moves (only the internal
/// state does), so this field is documented as the port's exposure of that
/// same data rather than as part of upstream's public result type.
class DiffComputationResult {
  const DiffComputationResult({
    required this.changes,
    required this.changes2,
    required this.identical,
    required this.quitEarly,
    this.moves = const <MovedText>[],
  });

  /// Deprecated legacy line changes (`ILineChange[]` upstream).
  final List<ILineChange> changes;

  /// Modern line range mappings (`DetailedLineRangeMapping[]` upstream).
  final List<DetailedLineRangeMapping> changes2;

  /// Both documents are byte-wise identical.
  final bool identical;

  /// The diff computation timed out at `maxComputationTime`.
  final bool quitEarly;

  /// Moved text blocks (`DiffState.movedTexts` upstream).
  final List<MovedText> moves;

  /// Builds the result from a `LinesDiff` plus the identity check.
  factory DiffComputationResult.fromLinesDiff(
    LinesDiff diff, {
    required bool identical,
  }) => DiffComputationResult(
    changes: toLineChanges(diff.changes),
    changes2: diff.changes,
    identical: identical && diff.changes.isEmpty,
    quitEarly: diff.hitTimeout,
    moves: diff.moves,
  );
}

/// Port-internal command id dispatched by `MonacoDiffEditor.revealFirstDiff`.
///
/// Upstream `revealFirstDiff` is a widget method (`diffEditorWidget.ts`
/// `_goTo(diffs[0])`) with no command id; the Flutter port's viewport lives in
/// the diff widget, so a widget can register this command to center the first
/// change while the facade sets the modified cursor.
const String revealFirstDiffCommandId = 'diffEditor.revealFirstDiff';

/// The diff editor command ids registered by upstream `commands.ts`
/// (`src/vs/editor/browser/widget/diffEditor/commands.ts`, `bfbf12b35b9`).
///
/// The port exposes the ones whose behaviour exists as `MonacoDiffEditor`
/// methods; the constants let a host register commands / menus / keybindings
/// under the upstream ids:
///
/// | id | upstream class | port status |
/// |---|---|---|
/// | `diffEditor.toggleCollapseUnchangedRegions` | `ToggleCollapseUnchangedRegions` | `MonacoDiffEditor.toggleCollapseUnchangedRegions()`: flips the port's `DiffEditorOptions.hideUnchangedRegions.enabled` and collapses/expands unchanged-region view state accordingly |
/// | `diffEditor.toggleShowMovedCodeBlocks` | `ToggleShowMovedCodeBlocks` | `MonacoDiffEditor.toggleShowMovedCodeBlocks()` |
/// | `diffEditor.toggleUseInlineViewWhenSpaceIsLimited` | `ToggleUseInlineViewWhenSpaceIsLimited` | `MonacoDiffEditor.toggleUseInlineViewWhenSpaceIsLimited()` |
/// | `diffEditor.switchSide` | `SwitchSide` | `MonacoDiffEditor.switchSide()`: maps focus and the translated selection to the other side (`mapToOtherSide()`) and focuses that inner editor |
/// | `diffEditor.exitCompareMove` | `ExitCompareMove` | `MonacoDiffEditor.exitCompareMove()`; a mounted `SemiDiffEditor` registers the command on both inner editors (its `comparingMovedCode` precondition becomes a no-op when no move is selected) and binds Escape |
/// | `diffEditor.collapseAllUnchangedRegions` | `CollapseAllUnchangedRegions` | `MonacoDiffEditor.collapseAllUnchangedRegions()` |
/// | `diffEditor.showAllUnchangedRegions` | `ShowAllUnchangedRegions` | `MonacoDiffEditor.showAllUnchangedRegions()` |
/// | `diffEditor.revert` | `RevertHunkOrSelection` | `MonacoDiffEditor.revert()` / `revertRangeMappings()` / `revertFocusedRangeMappings()`; a mounted `SemiDiffEditor` registers the command on the modified editor |
/// | `editor.action.accessibleDiffViewer.next` (F7) | `AccessibleDiffViewerNext` | `MonacoDiffEditor.accessibleDiffViewerNext()`; the widget handles F7 directly |
/// | `editor.action.accessibleDiffViewer.prev` (Shift+F7) | `AccessibleDiffViewerPrev` | `MonacoDiffEditor.accessibleDiffViewerPrev()`; the widget handles Shift+F7 directly |
///
/// `diffEditor.computeDiff` is **not** a command upstream: it is the telemetry
/// event name logged by `diffProviderFactoryService.ts`
/// (`telemetryService.publicLog2('diffEditor.computeDiff', ...)`), so there is no
/// command surface to port for it.
const String toggleCollapseUnchangedRegionsCommandId =
    'diffEditor.toggleCollapseUnchangedRegions';
const String toggleShowMovedCodeBlocksCommandId =
    'diffEditor.toggleShowMovedCodeBlocks';
const String toggleUseInlineViewWhenSpaceIsLimitedCommandId =
    'diffEditor.toggleUseInlineViewWhenSpaceIsLimited';
const String switchSideCommandId = 'diffEditor.switchSide';
const String exitCompareMoveCommandId = 'diffEditor.exitCompareMove';
const String collapseAllUnchangedRegionsCommandId =
    'diffEditor.collapseAllUnchangedRegions';
const String showAllUnchangedRegionsCommandId =
    'diffEditor.showAllUnchangedRegions';
const String revertCommandId = 'diffEditor.revert';
const String accessibleDiffViewerNextCommandId =
    'editor.action.accessibleDiffViewer.next';
const String accessibleDiffViewerPrevCommandId =
    'editor.action.accessibleDiffViewer.prev';

/// `diffEditor.computeDiff`: the upstream **telemetry event** name
/// (`diffProviderFactoryService.ts`), not a command id.
const String computeDiffTelemetryEventName = 'diffEditor.computeDiff';

// ---------------------------------------------------------------------------
// `mapToOtherSide` / `switchSide` helpers (`diffEditorWidget.ts`).
// ---------------------------------------------------------------------------

/// 1:1: `translatePosition` in `browser/widget/diffEditor/utils.ts`.
///
/// Translates a position on the **original** side through the diff mappings to
/// the modified side. Callers flip the mappings (`DetailedLineRangeMapping.flip`)
/// to translate from modified to original, exactly like upstream.
Range translatePosition(
  Position posInOriginal,
  List<DetailedLineRangeMapping> mappings,
) {
  DetailedLineRangeMapping? mapping;
  for (final DetailedLineRangeMapping candidate in mappings) {
    if (candidate.original.startLineNumber <= posInOriginal.lineNumber) {
      mapping = candidate;
    } else {
      break;
    }
  }
  if (mapping == null) {
    // No changes before the position.
    return Range(posInOriginal.lineNumber, posInOriginal.column,
        posInOriginal.lineNumber, posInOriginal.column);
  }
  if (mapping.original.endLineNumberExclusive <= posInOriginal.lineNumber) {
    final int newLineNumber = posInOriginal.lineNumber -
        mapping.original.endLineNumberExclusive +
        mapping.modified.endLineNumberExclusive;
    return Range(newLineNumber, posInOriginal.column, newLineNumber,
        posInOriginal.column);
  }
  final List<RangeMapping>? innerChanges = mapping.innerChanges;
  if (innerChanges == null) {
    // Only for the legacy algorithm.
    return Range(mapping.modified.startLineNumber, 1,
        mapping.modified.startLineNumber, 1);
  }
  RangeMapping? innerMapping;
  for (final RangeMapping candidate in innerChanges) {
    if (Position.isBeforeOrEqual(
        candidate.originalRange.getStartPosition(), posInOriginal)) {
      innerMapping = candidate;
    } else {
      break;
    }
  }
  if (innerMapping == null) {
    final int newLineNumber = posInOriginal.lineNumber -
        mapping.original.startLineNumber +
        mapping.modified.startLineNumber;
    return Range(newLineNumber, posInOriginal.column, newLineNumber,
        posInOriginal.column);
  }
  if (innerMapping.originalRange.containsPositionIn(posInOriginal)) {
    return innerMapping.modifiedRange;
  }
  // `lengthBetweenPositions(innerMapping.originalRange.getEndPosition(), pos)`
  // followed by `addToPosition(innerMapping.modifiedRange.getEndPosition())`.
  final Position end = innerMapping.originalRange.getEndPosition();
  final int lineCount = posInOriginal.lineNumber - end.lineNumber;
  final int columnCount = lineCount == 0
      ? posInOriginal.column - end.column
      : posInOriginal.column - 1;
  final Position modifiedEnd = innerMapping.modifiedRange.getEndPosition();
  final Position resultPosition = lineCount == 0
      ? Position(modifiedEnd.lineNumber, modifiedEnd.column + columnCount)
      : Position(modifiedEnd.lineNumber + lineCount, columnCount + 1);
  return Range(resultPosition.lineNumber, resultPosition.column,
      resultPosition.lineNumber, resultPosition.column);
}
