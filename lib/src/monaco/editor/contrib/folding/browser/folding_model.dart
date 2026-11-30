// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/folding/browser/foldingModel.ts @bfbf12b
// Translated 1:1 from TypeScript. Do not refactor.
//
// Platform adaptations (no algorithm/control-flow change):
//   - `ITextModel` / `IModelDecorationOptions` / `IModelDecorationsChangeAccessor`
//     / `IModelDeltaDecoration` live in common/model.ts (still pending) =>
//     minimal local contracts capturing exactly the members the source uses.
//   - `SelectedLines` is declared here (source: ./folding.ts, pending) and also
//     imported by foldingRanges.dart — the two declarations are structurally
//     identical by design; foldingRanges.dart keeps its own copy so that its
//     leaf file stays dependency-closed.
//   - Object literals `{ model, collapseStateChanged }` -> [FoldingModelChangeEvent].
//   - `{ [key: string]: boolean | undefined }` -> `Map<String, bool>`.
//   - `readonly IRange[]` -> `List<IRange>` (Dart has no readonly view).
//   - `Number.MAX_VALUE` -> `double.maxFinite`.
//   - `filter.length === 2` (arity sniffing) -> explicit `is RegionFilterWithLevel`.
//   - `foldingRegion = null` inside `while (x != null)` loops: Dart cannot assign
//     null to a non-nullable promoted var; loops restructured to break instead,
//     preserving exit conditions exactly.
// ---------------------------------------------------------------------------

import 'dart:typed_data' show Uint32List;

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/hash.dart' show hash;
import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../common/core/range.dart' show IRange, Range;
import './folding.dart' show SelectedLines;
import './folding_ranges.dart'
    show FoldRange, FoldSource, FoldingRegion, FoldingRegions, ILineRange;

// ---------------------------------------------------------------------------
// Local minimal contracts (in-source dependencies still pending)
// ---------------------------------------------------------------------------

/// 1:1: `export interface IDecorationProvider`
abstract class IDecorationProvider {
  IModelDecorationOptions getDecorationOption(
      bool isCollapsed, bool isHidden, bool isManual);
  T? changeDecorations<T>(
      T? Function(IModelDecorationsChangeAccessor accessor) callback);
  void removeDecorations(List<String> decorationIds);
}

/// Minimal `IModelDecorationOptions` carrier (source: common/model.ts).
abstract class IModelDecorationOptions {}

/// 1:1: `IModelDecorationsChangeAccessor` surface used here.
abstract class IModelDecorationsChangeAccessor {
  void changeDecorationOptions(String id, IModelDecorationOptions options);
  List<String> deltaDecorations(
      List<String> oldDecorationIds, List<IModelDeltaDecoration> newDecorations);
}

/// 1:1: `interface IModelDeltaDecoration`
class IModelDeltaDecoration {
  IModelDeltaDecoration({required this.range, required this.options});

  final IRange range;
  final IModelDecorationOptions options;
}

/// 1:1: `ITextModel` surface used by FoldingModel (source: common/model.ts).
abstract class ITextModelForFoldingModel {
  int getLineCount();
  String getLineContent(int lineNumber);
  int getLineMaxColumn(int lineNumber);
  IRange? getDecorationRange(String id);
}

/// 1:1: `export interface FoldingModelChangeEvent`

class FoldingModelChangeEvent {
  FoldingModelChangeEvent({required this.model, this.collapseStateChanged});

  final FoldingModel model;
  final List<FoldingRegion>? collapseStateChanged;
}

/// 1:1: `interface ILineMemento extends ILineRange`
class ILineMemento implements ILineRange {
  ILineMemento({
    required this.startLineNumber,
    required this.endLineNumber,
    this.checksum,
    this.isCollapsed,
    this.source,
  });

  @override
  final int startLineNumber;
  @override
  final int endLineNumber;
  final int? checksum;
  final bool? isCollapsed;
  final int? source;
}

/// 1:1: `export type CollapseMemento = ILineMemento[]`
typedef CollapseMemento = List<ILineMemento>;

/// 1:1: `type RegionFilter = (r: FoldingRegion) => boolean`
typedef RegionFilter = bool Function(FoldingRegion r);
/// 1:1: `type RegionFilterWithLevel = (r: FoldingRegion, level: number) => boolean`
typedef RegionFilterWithLevel = bool Function(FoldingRegion r, int level);

// ---------------------------------------------------------------------------
// 1:1: `export class FoldingModel implements IDisposable`
// ---------------------------------------------------------------------------

class FoldingModel implements IDisposable {
  FoldingModel(this._textModel, this._decorationProvider)
      : _regions = FoldingRegions(_emptyUint32(), _emptyUint32()),
        _editorDecorationIds = <String>[] {}

  // 1:1: `private readonly _textModel: ITextModel;`
  final ITextModelForFoldingModel _textModel; // private in source
  // 1:1: `private readonly _decorationProvider: IDecorationProvider;`
  final IDecorationProvider _decorationProvider; // private in source

  // 1:1: `private _regions: FoldingRegions;`
  FoldingRegions _regions; // private in source
  // 1:1: `private _editorDecorationIds: string[];`
  List<String> _editorDecorationIds; // private in source

  // 1:1: `private readonly _updateEventEmitter = new Emitter<FoldingModelChangeEvent>();`
  final Emitter<FoldingModelChangeEvent> _updateEventEmitter =
      Emitter<FoldingModelChangeEvent>(); // private in source
  // 1:1: `public readonly onDidChange: Event<FoldingModelChangeEvent>`
  late final Event<FoldingModelChangeEvent> onDidChange =
      _updateEventEmitter.event;

  FoldingRegions get regions => _regions;

  ITextModelForFoldingModel get textModel => _textModel;

  IDecorationProvider get decorationProvider => _decorationProvider;

  void toggleCollapseState(List<FoldingRegion> toggledRegions) {
    if (toggledRegions.isEmpty) {
      return;
    }
    toggledRegions = toggledRegions.toList()
      ..sort((FoldingRegion r1, FoldingRegion r2) =>
          r1.regionIndex - r2.regionIndex);

    // 1:1: `const processed: { [key: string]: boolean | undefined } = {};`
    final Map<String, bool> processed = <String, bool>{};
    _decorationProvider.changeDecorations<void>((IModelDecorationsChangeAccessor accessor) {
      int k = 0; // index from [0 ... this.regions.length]
      int dirtyRegionEndLine = -1; // end of the range where decorations need to be updated
      int lastHiddenLine = -1; // the end of the last hidden lines
      void updateDecorationsUntil(int index) {
        while (k < index) {
          final int endLineNumber = _regions.getEndLineNumber(k);
          final bool isCollapsed = _regions.isCollapsed(k);
          if (endLineNumber <= dirtyRegionEndLine) {
            final bool isManual = regions.getSource(k) != FoldSource.provider;
            accessor.changeDecorationOptions(
                _editorDecorationIds[k],
                _decorationProvider.getDecorationOption(
                    isCollapsed, endLineNumber <= lastHiddenLine, isManual));
          }
          if (isCollapsed && endLineNumber > lastHiddenLine) {
            lastHiddenLine = endLineNumber;
          }
          k++;
        }
      }

      for (final FoldingRegion region in toggledRegions) {
        final int index = region.regionIndex;
        final String editorDecorationId = _editorDecorationIds[index];
        if (editorDecorationId.isNotEmpty &&
            !(processed[editorDecorationId] ?? false)) {
          processed[editorDecorationId] = true;

          updateDecorationsUntil(index); // update all decorations up to current index using the old dirtyRegionEndLine

          final bool newCollapseState = !_regions.isCollapsed(index);
          _regions.setCollapsed(index, newCollapseState);

          dirtyRegionEndLine =
              _max(dirtyRegionEndLine, _regions.getEndLineNumber(index));
        }
      }
      updateDecorationsUntil(_regions.length);
      return null;
    });
    _updateEventEmitter.fire(FoldingModelChangeEvent(
        model: this, collapseStateChanged: toggledRegions));
  }

  void removeManualRanges(List<IRange> ranges) {
    final Set<int> rangeIndexesToRemove = <int>{};
    bool removeAll = false;
    for (final IRange range in ranges) {
      if (Range.isEmptyStatic(range)) {
        int index = _regions.findRange(range.startLineNumber);
        while (index != -1 && _regions.getSource(index) == FoldSource.provider) {
          index = _regions.getParentIndex(index);
        }
        if (index == -1) {
          removeAll = true;
        } else {
          rangeIndexesToRemove.add(index);
        }
      }
    }
    final List<FoldRange> newFoldingRanges = <FoldRange>[];
    bool intersectsSelection(FoldRange foldRange) {
      for (final IRange range in ranges) {
        if (!Range.isEmptyStatic(range) &&
            !(range.startLineNumber > foldRange.endLineNumber ||
                foldRange.startLineNumber > range.endLineNumber)) {
          return true;
        }
      }
      return false;
    }

    for (int i = 0; i < _regions.length; i++) {
      final FoldRange foldRange = _regions.toFoldRange(i);
      if (foldRange.source == FoldSource.provider ||
          (!removeAll &&
              !rangeIndexesToRemove.contains(i) &&
              !intersectsSelection(foldRange))) {
        newFoldingRanges.add(foldRange);
      }
    }
    updatePost(FoldingRegions.fromFoldRanges(newFoldingRanges));
  }

  void update(FoldingRegions newRegions, [SelectedLines? selection]) {
    final List<FoldRange> foldedOrManualRanges =
        _currentFoldedOrManualRanges(selection);
    final List<FoldRange> newRanges = FoldingRegions.sanitizeAndMerge(
        newRegions, foldedOrManualRanges, _textModel.getLineCount(), selection);
    updatePost(FoldingRegions.fromFoldRanges(newRanges));
  }

  void updatePost(FoldingRegions newRegions) {
    final List<IModelDeltaDecoration> newEditorDecorations =
        <IModelDeltaDecoration>[];
    int lastHiddenLine = -1;
    for (int index = 0, limit = newRegions.length;
        index < limit;
        index++) {
      final int startLineNumber = newRegions.getStartLineNumber(index);
      final int endLineNumber = newRegions.getEndLineNumber(index);
      final bool isCollapsed = newRegions.isCollapsed(index);
      final bool isManual =
          newRegions.getSource(index) != FoldSource.provider;
      final IRange decorationRange =
          Range(startLineNumber, _textModel.getLineMaxColumn(startLineNumber),
              endLineNumber, _textModel.getLineMaxColumn(endLineNumber) + 1);
      newEditorDecorations.add(IModelDeltaDecoration(
          range: decorationRange,
          options: _decorationProvider.getDecorationOption(
              isCollapsed, endLineNumber <= lastHiddenLine, isManual)));
      if (isCollapsed && endLineNumber > lastHiddenLine) {
        lastHiddenLine = endLineNumber;
      }
    }
    _decorationProvider.changeDecorations<void>((IModelDecorationsChangeAccessor
        accessor) {
      _editorDecorationIds =
          accessor.deltaDecorations(_editorDecorationIds, newEditorDecorations);
      return null;
    });
    _regions = newRegions;
    _updateEventEmitter.fire(FoldingModelChangeEvent(model: this));
  }

  List<FoldRange> _currentFoldedOrManualRanges([SelectedLines? selection]) {
    final List<FoldRange> foldedRanges = <FoldRange>[];
    for (int i = 0, limit = _regions.length; i < limit; i++) {
      bool isCollapsed = regions.isCollapsed(i);
      final int source = regions.getSource(i);
      if (isCollapsed || source != FoldSource.provider) {
        final FoldRange foldRange = _regions.toFoldRange(i);
        final IRange? decRange =
            _textModel.getDecorationRange(_editorDecorationIds[i]);
        if (decRange != null) {
          if (isCollapsed &&
              (selection?.startsInside(
                      decRange.startLineNumber + 1, decRange.endLineNumber) ??
                  false)) {
            isCollapsed = false; // uncollapse is the range is blocked
          }
          foldedRanges.add(FoldRange(
            startLineNumber: decRange.startLineNumber,
            endLineNumber: decRange.endLineNumber,
            type: foldRange.type,
            isCollapsed: isCollapsed,
            source: source,
          ));
        }
      }
    }

    return foldedRanges;
  }

  /// Collapse state memento, for persistence only
  CollapseMemento? getMemento() {
    final List<FoldRange> foldedOrManualRanges = _currentFoldedOrManualRanges();
    final List<ILineMemento> result = <ILineMemento>[];
    final int maxLineNumber = _textModel.getLineCount();
    for (int i = 0, limit = foldedOrManualRanges.length; i < limit; i++) {
      final FoldRange range = foldedOrManualRanges[i];
      if (range.startLineNumber >= range.endLineNumber ||
          range.startLineNumber < 1 ||
          range.endLineNumber > maxLineNumber) {
        continue;
      }
      final int checksum = _getLinesChecksum(
          range.startLineNumber + 1, range.endLineNumber);
      result.add(ILineMemento(
        startLineNumber: range.startLineNumber,
        endLineNumber: range.endLineNumber,
        isCollapsed: range.isCollapsed,
        source: range.source,
        checksum: checksum,
      ));
    }
    return (result.length > 0) ? result : null;
  }

  /// Apply persisted state, for persistence only
  void applyMemento(CollapseMemento state) {
    final List<FoldRange> rangesToRestore = <FoldRange>[];
    final int maxLineNumber = _textModel.getLineCount();
    for (final ILineMemento range in state) {
      if (range.startLineNumber >= range.endLineNumber ||
          range.startLineNumber < 1 ||
          range.endLineNumber > maxLineNumber) {
        continue;
      }
      final int checksum = _getLinesChecksum(
          range.startLineNumber + 1, range.endLineNumber);
      // 1:1: `if (!range.checksum || checksum === range.checksum)`
      if (range.checksum == null ||
          range.checksum == 0 ||
          checksum == range.checksum) {
        rangesToRestore.add(FoldRange(
          startLineNumber: range.startLineNumber,
          endLineNumber: range.endLineNumber,
          type: null,
          isCollapsed: range.isCollapsed ?? true,
          source: range.source ?? FoldSource.provider,
        ));
      }
    }

    final List<FoldRange> newRanges = FoldingRegions.sanitizeAndMerge(
        _regions, rangesToRestore, maxLineNumber);
    updatePost(FoldingRegions.fromFoldRanges(newRanges));
  }

  int _getLinesChecksum(int lineNumber1, int lineNumber2) {
    final int h = hash(_textModel.getLineContent(lineNumber1) +
        _textModel.getLineContent(lineNumber2));
    return h % 1000000; // 6 digits is plenty
  }

  @override
  void dispose() {
    _decorationProvider.removeDecorations(_editorDecorationIds);
    _updateEventEmitter.dispose();
  }

  List<FoldingRegion> getAllRegionsAtLine(int lineNumber,
      [bool Function(FoldingRegion r, int level)? filter]) {
    final List<FoldingRegion> result = <FoldingRegion>[];
    int index = _regions.findRange(lineNumber);
    int level = 1;
    while (index >= 0) {
      final FoldingRegion current = _regions.toRegion(index);
      if (filter == null || filter(current, level)) {
        result.add(current);
      }
      level++;
      index = current.parentIndex;
    }
    return result;
  }

  FoldingRegion? getRegionAtLine(int lineNumber) {
    final int index = _regions.findRange(lineNumber);
    if (index >= 0) {
      return _regions.toRegion(index);
    }
    return null;
  }

  List<FoldingRegion> getRegionsInside(FoldingRegion? region,
      [Object? filter]) {
    final List<FoldingRegion> result = <FoldingRegion>[];
    final int index = region != null ? region.regionIndex + 1 : 0;
    final num endLineNumber =
        region != null ? region.endLineNumber : double.maxFinite;

    if (filter is RegionFilterWithLevel) {
      // 1:1: `if (filter && filter.length === 2)` (arity sniffing)
      final List<FoldingRegion> levelStack = <FoldingRegion>[];
      for (int i = index, len = _regions.length; i < len; i++) {
        final FoldingRegion current = _regions.toRegion(i);
        if (_regions.getStartLineNumber(i) < endLineNumber) {
          while (levelStack.isNotEmpty &&
              !current.containedBy(levelStack[levelStack.length - 1])) {
            levelStack.removeLast();
          }
          levelStack.add(current);
          if (filter(current, levelStack.length)) {
            result.add(current);
          }
        } else {
          break;
        }
      }
    } else {
      final RegionFilter? simpleFilter = filter as RegionFilter?;
      for (int i = index, len = _regions.length; i < len; i++) {
        final FoldingRegion current = _regions.toRegion(i);
        if (_regions.getStartLineNumber(i) < endLineNumber) {
          if (simpleFilter == null || simpleFilter(current)) {
            result.add(current);
          }
        } else {
          break;
        }
      }
    }
    return result;
  }
}

// ---------------------------------------------------------------------------
// 1:1: free functions
// ---------------------------------------------------------------------------

/// Collapse or expand the regions at the given locations
/// @param levels The number of levels. Use 1 to only impact the regions at the location, use Number.MAX_VALUE for all levels.
/// @param lineNumbers the location of the regions to collapse or expand, or if not set, all regions in the model.
void toggleCollapseState(
    FoldingModel foldingModel, int levels, List<int> lineNumbers) {
  final List<FoldingRegion> toToggle = <FoldingRegion>[];
  for (final int lineNumber in lineNumbers) {
    final FoldingRegion? region = foldingModel.getRegionAtLine(lineNumber);
    if (region != null) {
      final bool doCollapse = !region.isCollapsed;
      toToggle.add(region);
      if (levels > 1) {
        final List<FoldingRegion> regionsInside = foldingModel.getRegionsInside(
            region,
            (FoldingRegion r, int level) =>
                r.isCollapsed != doCollapse && level < levels);
        toToggle.addAll(regionsInside);
      }
    }
  }
  foldingModel.toggleCollapseState(toToggle);
}

/// Collapse or expand the regions at the given locations including all children.
void setCollapseStateLevelsDown(FoldingModel foldingModel, bool doCollapse,
    [num levels = double.maxFinite, List<int>? lineNumbers]) {
  final List<FoldingRegion> toToggle = <FoldingRegion>[];
  if (lineNumbers != null && lineNumbers.isNotEmpty) {
    for (final int lineNumber in lineNumbers) {
      final FoldingRegion? region = foldingModel.getRegionAtLine(lineNumber);
      if (region != null) {
        if (region.isCollapsed != doCollapse) {
          toToggle.add(region);
        }
        if (levels > 1) {
          final List<FoldingRegion> regionsInside =
              foldingModel.getRegionsInside(
                  region,
                  (FoldingRegion r, int level) =>
                      r.isCollapsed != doCollapse && level < levels);
          toToggle.addAll(regionsInside);
        }
      }
    }
  } else {
    final List<FoldingRegion> regionsInside = foldingModel.getRegionsInside(null,
        (FoldingRegion r, int level) =>
            r.isCollapsed != doCollapse && level < levels);
    toToggle.addAll(regionsInside);
  }
  foldingModel.toggleCollapseState(toToggle);
}

/// Collapse or expand the regions at the given locations including all parents.
void setCollapseStateLevelsUp(FoldingModel foldingModel, bool doCollapse,
    int levels, List<int> lineNumbers) {
  final List<FoldingRegion> toToggle = <FoldingRegion>[];
  for (final int lineNumber in lineNumbers) {
    final List<FoldingRegion> regions = foldingModel.getAllRegionsAtLine(
        lineNumber,
        (FoldingRegion region, int level) =>
            region.isCollapsed != doCollapse && level <= levels);
    toToggle.addAll(regions);
  }
  foldingModel.toggleCollapseState(toToggle);
}

/// Collapse or expand a region at the given locations. If the inner most region is already collapsed/expanded, uses the first parent instead.
void setCollapseStateUp(
    FoldingModel foldingModel, bool doCollapse, List<int> lineNumbers) {
  final List<FoldingRegion> toToggle = <FoldingRegion>[];
  for (final int lineNumber in lineNumbers) {
    final List<FoldingRegion> regions = foldingModel.getAllRegionsAtLine(
        lineNumber,
        (FoldingRegion region, int level) =>
            region.isCollapsed != doCollapse);
    if (regions.isNotEmpty) {
      toToggle.add(regions[0]);
    }
  }
  foldingModel.toggleCollapseState(toToggle);
}

/// Folds or unfolds all regions that have a given level, except if they contain one of the blocked lines.
/// @param foldLevel level. Level == 1 is the top level
/// @param doCollapse Whether to collapse or expand
void setCollapseStateAtLevel(FoldingModel foldingModel, int foldLevel,
    bool doCollapse, List<int> blockedLineNumbers) {
  bool filter(FoldingRegion region, int level) =>
      level == foldLevel &&
      region.isCollapsed != doCollapse &&
      !blockedLineNumbers.any((int line) => region.containsLine(line));
  final List<FoldingRegion> toToggle =
      foldingModel.getRegionsInside(null, filter);
  foldingModel.toggleCollapseState(toToggle);
}

/// Folds or unfolds all regions, except if they contain or are contained by a region of one of the blocked lines.
void setCollapseStateForRest(FoldingModel foldingModel, bool doCollapse,
    List<int> blockedLineNumbers) {
  final List<FoldingRegion> filteredRegions = <FoldingRegion>[];
  for (final int lineNumber in blockedLineNumbers) {
    final List<FoldingRegion> regions =
        foldingModel.getAllRegionsAtLine(lineNumber, null);
    if (regions.isNotEmpty) {
      filteredRegions.add(regions[0]);
    }
  }
  bool filter(FoldingRegion region) =>
      filteredRegions.every((FoldingRegion filteredRegion) =>
          !filteredRegion.containedBy(region) &&
          !region.containedBy(filteredRegion)) &&
      region.isCollapsed != doCollapse;
  final List<FoldingRegion> toToggle =
      foldingModel.getRegionsInside(null, filter);
  foldingModel.toggleCollapseState(toToggle);
}

/// Folds all regions for which the lines start with a given regex
void setCollapseStateForMatchingLines(
    FoldingModel foldingModel, RegExp regExp, bool doCollapse) {
  final ITextModelForFoldingModel editorModel = foldingModel.textModel;
  final FoldingRegions regions = foldingModel.regions;
  final List<FoldingRegion> toToggle = <FoldingRegion>[];
  for (int i = regions.length - 1; i >= 0; i--) {
    if (doCollapse != regions.isCollapsed(i)) {
      final int startLineNumber = regions.getStartLineNumber(i);
      if (regExp.hasMatch(editorModel.getLineContent(startLineNumber))) {
        toToggle.add(regions.toRegion(i));
      }
    }
  }
  foldingModel.toggleCollapseState(toToggle);
}

/// Folds all regions of the given type
void setCollapseStateForType(
    FoldingModel foldingModel, String type, bool doCollapse) {
  final FoldingRegions regions = foldingModel.regions;
  final List<FoldingRegion> toToggle = <FoldingRegion>[];
  for (int i = regions.length - 1; i >= 0; i--) {
    if (doCollapse != regions.isCollapsed(i) && type == regions.getType(i)) {
      toToggle.add(regions.toRegion(i));
    }
  }
  foldingModel.toggleCollapseState(toToggle);
}

/// Get line to go to for parent fold of current line
///
/// @return Parent fold start line
int? getParentFoldLine(int lineNumber, FoldingModel foldingModel) {
  int? startLineNumber;
  final FoldingRegion? foldingRegion = foldingModel.getRegionAtLine(lineNumber);
  if (foldingRegion != null) {
    startLineNumber = foldingRegion.startLineNumber;
    // If current line is not the start of the current fold, go to top line of current fold. If not, go to parent fold
    if (lineNumber == startLineNumber) {
      final int parentFoldingIdx = foldingRegion.parentIndex;
      if (parentFoldingIdx != -1) {
        startLineNumber =
            foldingModel.regions.getStartLineNumber(parentFoldingIdx);
      } else {
        startLineNumber = null;
      }
    }
  }
  return startLineNumber;
}

/// Get line to go to for previous fold at the same level of current line
///
/// @return Previous fold start line
int? getPreviousFoldLine(int lineNumber, FoldingModel foldingModel) {
  final FoldingRegion? initial = foldingModel.getRegionAtLine(lineNumber);
  // If on the folding range start line, go to previous sibling.
  if (initial != null && initial.startLineNumber == lineNumber) {
    // 1:1: the inner `lineNumber !== foldingRegion.startLineNumber` check can
    // never be true in the source either (both are known equal here); kept for
    // structure, unreachable as in source.
    {
      // Find min line number to stay within parent.
      final int expectedParentIndex = initial.parentIndex;
      int minLineNumber = 0;
      if (expectedParentIndex != -1) {
        minLineNumber =
            foldingModel.regions.getStartLineNumber(initial.parentIndex);
      }

      // Find fold at same level.
      FoldingRegion? foldingRegion = initial;
      while (foldingRegion != null) {
        if (foldingRegion.regionIndex > 0) {
          foldingRegion = foldingModel.regions
              .toRegion(foldingRegion.regionIndex - 1);

          // Keep at same level.
          if (foldingRegion.startLineNumber <= minLineNumber) {
            return null;
          } else if (foldingRegion.parentIndex == expectedParentIndex) {
            return foldingRegion.startLineNumber;
          }
        } else {
          return null;
        }
      }
    }
  } else {
    // Go to last fold that's before the current line.
    if (foldingModel.regions.length > 0) {
      FoldingRegion? foldingRegion = foldingModel.regions
          .toRegion(foldingModel.regions.length - 1);
      while (foldingRegion != null) {
        // Found fold before current line.
        if (foldingRegion.startLineNumber < lineNumber) {
          return foldingRegion.startLineNumber;
        }
        if (foldingRegion.regionIndex > 0) {
          foldingRegion = foldingModel.regions
              .toRegion(foldingRegion.regionIndex - 1);
        } else {
          foldingRegion = null;
        }
      }
    }
  }
  return null;
}

/// Get line to go to next fold at the same level of current line
///
/// @return Next fold start line
int? getNextFoldLine(int lineNumber, FoldingModel foldingModel) {
  final FoldingRegion? initial = foldingModel.getRegionAtLine(lineNumber);
  // If on the folding range start line, go to next sibling.
  if (initial != null && initial.startLineNumber == lineNumber) {
    // Find max line number to stay within parent.
    final int expectedParentIndex = initial.parentIndex;
    int maxLineNumber = 0;
    if (expectedParentIndex != -1) {
      maxLineNumber =
          foldingModel.regions.getEndLineNumber(initial.parentIndex);
    } else if (foldingModel.regions.length == 0) {
      return null;
    } else {
      maxLineNumber = foldingModel.regions
          .getEndLineNumber(foldingModel.regions.length - 1);
    }

    // Find fold at same level.
    FoldingRegion? foldingRegion = initial;
    while (foldingRegion != null) {
      if (foldingRegion.regionIndex < foldingModel.regions.length) {
        final int nextIndex = foldingRegion.regionIndex + 1;
        // 1:1: source reads `toRegion(index + 1)` even when `index + 1` is one
        // past the end (guard is `< length`, not `<=`). On a Uint32Array that
        // yields undefined and every comparison below is false, so the loop
        // advances once more and then exits via the `else`. Reproduce the same
        // outcome without indexing past the buffer.
        if (nextIndex >= foldingModel.regions.length) {
          return null;
        }
        foldingRegion = foldingModel.regions.toRegion(nextIndex);

        // Keep at same level.
        if (foldingRegion.startLineNumber >= maxLineNumber) {
          return null;
        } else if (foldingRegion.parentIndex == expectedParentIndex) {
          return foldingRegion.startLineNumber;
        }
      } else {
        return null;
      }
    }
  } else {
    // Go to first fold that's after the current line.
    if (foldingModel.regions.length > 0) {
      FoldingRegion? foldingRegion = foldingModel.regions.toRegion(0);
      while (foldingRegion != null) {
        // Found fold after current line.
        if (foldingRegion.startLineNumber > lineNumber) {
          return foldingRegion.startLineNumber;
        }
        // 1:1: source guard is `< length`, so `index + 1` can equal length;
        // the Uint32Array read yields undefined and the loop exits. Mirror
        // that without indexing past the buffer.
        if (foldingRegion.regionIndex + 1 < foldingModel.regions.length) {
          foldingRegion = foldingModel.regions
              .toRegion(foldingRegion.regionIndex + 1);
        } else {
          foldingRegion = null;
        }
      }
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// helpers
// ---------------------------------------------------------------------------

int _max(int a, int b) => a > b ? a : b;

Uint32List _emptyUint32() => Uint32List(0);
