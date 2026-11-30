// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/folding/browser/hiddenRangeModel.ts
// @bfbf12b
// Translated 1:1 from TypeScript. Do not refactor.
//
// Platform adaptations (no algorithm/control-flow change):
//   - `FoldingModel` (foldingModel.ts, still pending) -> minimal local contract
//     exposing only what this file reads: `onDidChange`, `regions`, `textModel`.
//   - `IModelContentChangedEvent` -> minimal local contract with `changes`.
//   - `Emitter<IRange[]>` uses the ported `base/common/event.dart` Emitter;
//     `fire()` keeps the source name.
//   - `Number.MAX_VALUE` -> `double.maxFinite`.
//   - `adjustedStartLine` truthiness -> explicit `!= 0` (line numbers are
//     never 0 in practice; the source's `if (adjustedStartLine)` treats 0/MS
//     sentinel as "no adjust", which `null` already conveys here).
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../common/core/misc/eol_counter.dart' show countEOL;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/core/selection.dart' show Selection;
import './folding_model.dart' show FoldingModel, ITextModelForFoldingModel;
import './folding_ranges.dart' show FoldingRegions;

/// 1:1: `interface IModelContentChangedEvent` surface (`changes`).
abstract class IModelContentChangedEventForHiddenRanges {
  List<IModelContentChangeForHiddenRanges> get changes;
}

/// 1:1: `interface IModelContentChange` surface (`range`, `text`).
abstract class IModelContentChangeForHiddenRanges {
  IRange get range;
  String get text;
}

// ---------------------------------------------------------------------------
// 1:1: `export class HiddenRangeModel implements IDisposable`
// ---------------------------------------------------------------------------

class HiddenRangeModel implements IDisposable {
  HiddenRangeModel(FoldingModel model)
      : _foldingModel = model,
        _hiddenRanges = <IRange>[],
        _hasLineChanges = false {
    _foldingModelListener = model.onDidChange((Object? _) {
      updateHiddenRanges();
    });
    if (model.regions.length != 0) {
      updateHiddenRanges();
    }
  }

  // 1:1: `private readonly _foldingModel: FoldingModel;`
  final FoldingModel _foldingModel; // private in source
  // 1:1: `private _hiddenRanges: IRange[];`
  List<IRange> _hiddenRanges; // private in source
  // 1:1: `private _foldingModelListener: IDisposable | null;`
  IDisposable? _foldingModelListener; // private in source
  // 1:1: `private readonly _updateEventEmitter = new Emitter<IRange[]>();`
  final Emitter<List<IRange>> _updateEventEmitter =
      Emitter<List<IRange>>(); // private in source
  // 1:1: `private _hasLineChanges: boolean = false;`
  bool _hasLineChanges = false; // private in source

  Event<List<IRange>> get onDidChange => _updateEventEmitter.event;

  List<IRange> get hiddenRanges => _hiddenRanges;

  void notifyChangeModelContent(IModelContentChangedEventForHiddenRanges e) {
    if (_hiddenRanges.length != 0 && !_hasLineChanges) {
      _hasLineChanges = e.changes.any((IModelContentChangeForHiddenRanges change) {
        return change.range.endLineNumber != change.range.startLineNumber ||
            countEOL(change.text).$1 != 0;
      });
    }
  }

  void updateHiddenRanges() {
    // 1:1: `private updateHiddenRanges()`
    bool updateHiddenAreas = false;
    final List<IRange> newHiddenAreas = <IRange>[];
    int i = 0; // index into hidden
    int k = 0;

    num lastCollapsedStart = double.maxFinite; // 1:1: `Number.MAX_VALUE`
    int lastCollapsedEnd = -1;

    final FoldingRegions ranges = _foldingModel.regions;
    for (; i < ranges.length; i++) {
      if (!ranges.isCollapsed(i)) {
        continue;
      }

      final int startLineNumber = ranges.getStartLineNumber(i) + 1; // the first line is not hidden
      final int endLineNumber = ranges.getEndLineNumber(i);
      if (lastCollapsedStart <= startLineNumber &&
          endLineNumber <= lastCollapsedEnd) {
        // ignore ranges contained in collapsed regions
        continue;
      }

      if (!updateHiddenAreas &&
          k < _hiddenRanges.length &&
          _hiddenRanges[k].startLineNumber == startLineNumber &&
          _hiddenRanges[k].endLineNumber == endLineNumber) {
        // reuse the old ranges
        newHiddenAreas.add(_hiddenRanges[k]);
        k++;
      } else {
        updateHiddenAreas = true;
        newHiddenAreas.add(Range(startLineNumber, 1, endLineNumber, 1));
      }
      lastCollapsedStart = startLineNumber;
      lastCollapsedEnd = endLineNumber;
    }
    if (_hasLineChanges || updateHiddenAreas || k < _hiddenRanges.length) {
      applyHiddenRanges(newHiddenAreas);
    }
  }

  void applyHiddenRanges(List<IRange> newHiddenAreas) {
    // 1:1: `private applyHiddenRanges(newHiddenAreas)`
    _hiddenRanges = newHiddenAreas;
    _hasLineChanges = false;
    _updateEventEmitter.fire(newHiddenAreas);
  }

  bool hasRanges() => _hiddenRanges.length > 0;

  bool isHidden(int line) => findRange(_hiddenRanges, line) != null;

  bool adjustSelections(List<Selection> selections) {
    bool hasChanges = false;
    final ITextModelForFoldingModel editorModel = _foldingModel.textModel;
    IRange? lastRange;

    int? adjustLine(int line) {
      if (lastRange == null || !isInside(line, lastRange!)) {
        lastRange = findRange(_hiddenRanges, line);
      }
      final IRange? range = lastRange;
      if (range != null) {
        return range.startLineNumber - 1;
      }
      return null;
    }

    for (int i = 0, len = selections.length; i < len; i++) {
      Selection selection = selections[i];
      final int? adjustedStartLine = adjustLine(selection.startLineNumber);
      if (adjustedStartLine != null) {
        selection = selection.setStartPosition(adjustedStartLine,
            editorModel.getLineMaxColumn(adjustedStartLine));
        hasChanges = true;
      }
      final int? adjustedEndLine = adjustLine(selection.endLineNumber);
      if (adjustedEndLine != null) {
        selection = selection.setEndPosition(
            adjustedEndLine, editorModel.getLineMaxColumn(adjustedEndLine));
        hasChanges = true;
      }
      selections[i] = selection;
    }
    return hasChanges;
  }

  @override
  void dispose() {
    if (hiddenRanges.length > 0) {
      _hiddenRanges = <IRange>[];
      _updateEventEmitter.fire(_hiddenRanges);
    }
    final IDisposable? listener = _foldingModelListener;
    if (listener != null) {
      listener.dispose();
      _foldingModelListener = null;
    }
    _updateEventEmitter.dispose();
  }
}

/// 1:1: `function isInside(line, range)`
bool isInside(int line, IRange range) =>
    line >= range.startLineNumber && line <= range.endLineNumber;

/// 1:1: `function findRange(ranges, line): IRange | null`
IRange? findRange(List<IRange> ranges, int line) {
  final int i =
      findFirstIdxMonotonousOrArrLenHelper(ranges, line) - 1;
  if (i >= 0 && ranges[i].endLineNumber >= line) {
    return ranges[i];
  }
  return null;
}

/// 1:1: `findFirstIdxMonotonousOrArrLen(ranges, r => line < r.startLineNumber)`
/// (from base/common/arraysFind.dart; local alias keeps the predicate shape).
int findFirstIdxMonotonousOrArrLenHelper(List<IRange> ranges, int line) {
  int low = 0, high = ranges.length;
  while (low < high) {
    final int mid = (low + high) >> 1;
    if (line < ranges[mid].startLineNumber) {
      high = mid;
    } else {
      low = mid + 1;
    }
  }
  return low;
}
