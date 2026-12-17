// The "true inline view" predicates of the diff editor.
//
// 1:1 reference: VS Code `bfbf12b35b9` (1.148.0),
// `src/vs/editor/browser/widget/diffEditor/components/diffEditorViewZones/diffEditorViewZones.ts`:
//
// ```ts
// export function allowsTrueInlineDiffRendering(mapping: DetailedLineRangeMapping): boolean {
// 	if (!mapping.innerChanges) {
// 		return false;
// 	}
// 	return mapping.innerChanges.every(c =>
// 		(rangeIsSingleLine(c.modifiedRange) && rangeIsSingleLine(c.originalRange))
// 		|| c.originalRange.equalsRange(new Range(1, 1, 1, 1))
// 	);
// }
//
// export function rangeIsSingleLine(range: Range): boolean {
// 	return range.startLineNumber === range.endLineNumber;
// }
// ```
//
// The functions live here (instead of in `diff_editor_view_zones.dart`, their
// upstream file) because `diffEditorOptions.ts` and `diffEditorDecorations.ts`
// both consume them and the port's view-zone module imports the view model; a
// separate module keeps the dependency graph acyclic. `diff_editor_view_zones.dart`
// re-exports them so the upstream file layout stays discoverable.
import '../range_mapping.dart';
import '../../textbuffer/range.dart';

/// 1:1: upstream `rangeIsSingleLine`.
bool rangeIsSingleLine(IRange range) =>
    range.startLineNumber == range.endLineNumber;

/// 1:1: upstream `allowsTrueInlineDiffRendering`.
///
/// A mapping can be rendered as inline deleted text (instead of a deleted-code
/// view zone) only when it carries inner changes and every inner change is
/// single-line on both sides — or the original side is the empty range at
/// `(1, 1)` (deleting nothing, so prepending the empty text before a multi-line
/// modified range is harmless). `every` on an empty list is `true`, like
/// upstream.
bool allowsTrueInlineDiffRendering(DetailedLineRangeMapping mapping) {
  final List<RangeMapping>? innerChanges = mapping.innerChanges;
  if (innerChanges == null) return false;
  return innerChanges.every(
    (RangeMapping c) =>
        (rangeIsSingleLine(c.modifiedRange) &&
            rangeIsSingleLine(c.originalRange)) ||
        _isEmptyRangeAtStart(c.originalRange),
  );
}

/// 1:1: `c.originalRange.equalsRange(new Range(1, 1, 1, 1))`.
bool _isEmptyRangeAtStart(IRange range) =>
    range.startLineNumber == 1 &&
    range.startColumn == 1 &&
    range.endLineNumber == 1 &&
    range.endColumn == 1;
