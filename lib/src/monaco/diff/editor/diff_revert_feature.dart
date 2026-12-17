// The selection / hunk model behind the diff editor's revert affordances.
//
// 1:1 reference: VS Code `bfbf12b35b9`:
//
//   * `features/revertButtonsFeature.ts` `_selectedDiffs`: the selections' line
//     ranges are a `LineRangeSet`; a mapping participates when it has inner
//     changes and its modified range intersects the selection; the revert
//     payload is the inner changes that intersect a selection;
//     the hunk buttons are created for every other mapping whose modified range
//     is non-empty and which has inner changes; the selection button reverts
//     `selectedDiffs.flatMap(d => d.rangeMappings)`;
//   * `features/gutterFeature.ts` `_currentDiff`: the mapping whose modified
//     range contains the modified cursor line — the hunk toolbar shown by the
//     split-view gutter.
import '../range_mapping.dart';
import '../line_range.dart';
import '../../textbuffer/range.dart';

/// One mapping selected by the modified editor's selections, with the inner
/// changes the revert applies.
///
/// 1:1: the `{ mapping, rangeMappings }` entries of
/// `revertButtonsFeature.ts`'s `selectedDiffs`.
class DiffSelectedHunk {
  const DiffSelectedHunk({required this.mapping, required this.rangeMappings});

  final DetailedLineRangeMapping mapping;

  /// 1:1: `mapping.lineRangeMapping.innerChanges!.filter(c =>
  /// selections.some(s => Range.areIntersecting(c.modifiedRange, s)))`.
  final List<RangeMapping> rangeMappings;

  @override
  String toString() =>
      'DiffSelectedHunk(${mapping.modified}, ${rangeMappings.length} mappings)';
}

/// 1:1: `revertButtonsFeature.ts` `_selectedDiffs`.
///
/// Returns the empty list when every selection is empty, when no mapping has
/// inner changes, or when no inner change intersects a selection (upstream's
/// `result.length === 0 || result.every(r => r.rangeMappings.length === 0)`
/// guard).
List<DiffSelectedHunk> computeSelectedDiffHunks({
  required List<DetailedLineRangeMapping> mappings,
  required List<Range> selections,
}) {
  if (selections.every((Range selection) => selection.isEmptyRange())) {
    return const <DiffSelectedHunk>[];
  }
  final LineRangeSet selectedLineNumbers = LineRangeSet(<LineRange>[
    for (final Range selection in selections)
      LineRange.fromRangeInclusive(selection),
  ]);
  final List<DiffSelectedHunk> result = <DiffSelectedHunk>[
    for (final DetailedLineRangeMapping mapping in mappings)
      if (mapping.innerChanges != null &&
          selectedLineNumbers.intersects(mapping.modified))
        DiffSelectedHunk(
          mapping: mapping,
          rangeMappings: <RangeMapping>[
            for (final RangeMapping c in mapping.innerChanges!)
              if (selections.any(
                (Range selection) =>
                    Range.areIntersecting(c.modifiedRange, selection),
              ))
                c,
          ],
        ),
  ];
  if (result.isEmpty) return const <DiffSelectedHunk>[];
  if (result.every((DiffSelectedHunk hunk) => hunk.rangeMappings.isEmpty)) {
    return const <DiffSelectedHunk>[];
  }
  return result;
}

/// 1:1: `revertButtonsFeature.ts`'s hunk-button filter: the modified range is
/// non-empty and the mapping carries inner changes.
///
/// A pure deletion has an empty modified range: it renders a deleted-code view
/// zone instead of a revert button (the button's line anchor would be the
/// empty boundary range).
bool canRevertHunkAtMapping(DetailedLineRangeMapping mapping) =>
    !mapping.modified.isEmpty && mapping.innerChanges != null;

/// The hunks that can render a revert button (upstream's `for (const m of
/// diff.mappings)` loop, minus the already-selected mappings).
List<DetailedLineRangeMapping> revertHunkMappings({
  required List<DetailedLineRangeMapping> mappings,
  required List<DiffSelectedHunk> selectedDiffs,
}) {
  final Set<DetailedLineRangeMapping> selected = <DetailedLineRangeMapping>{
    for (final DiffSelectedHunk hunk in selectedDiffs) hunk.mapping,
  };
  return <DetailedLineRangeMapping>[
    for (final DetailedLineRangeMapping mapping in mappings)
      if (!selected.contains(mapping) && canRevertHunkAtMapping(mapping))
        mapping,
  ];
}

/// 1:1: `gutterFeature.ts` `_currentDiff`: the mapping whose modified line
/// range contains [modifiedLineNumber] (upstream `.contains` is
/// `start <= line < endExclusive`).
DetailedLineRangeMapping? mappingAtModifiedLine({
  required List<DetailedLineRangeMapping> mappings,
  required int modifiedLineNumber,
}) {
  for (final DetailedLineRangeMapping mapping in mappings) {
    if (mapping.modified.contains(modifiedLineNumber)) return mapping;
  }
  return null;
}
