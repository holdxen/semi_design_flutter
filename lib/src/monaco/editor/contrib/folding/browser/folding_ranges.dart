// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/folding/browser/foldingRanges.ts @bfbf12b
// Translated 1:1 from TypeScript. Do not refactor.
//
// Platform adaptations (no algorithm/control-flow change):
//   - `const enum FoldSource` -> class + static const int (project convention)
//   - `Uint32Array` -> `Uint32List` (same 32-bit truncation on store)
//   - `(a / 32) | 0` -> `a ~/ 32`; `Math.floor((lo + hi) / 2)` -> `(lo + hi) ~/ 2`
//   - `>>> n` on masked (non-negative) values -> `>> n`
//   - `Number.MAX_VALUE` -> `double.maxFinite`
//   - `FoldingRegions | FoldRange[]` -> `Object` + runtime branch (is List)
//   - `export interface SelectedLines` is declared in folding.ts (not yet
//     ported); carrier declared here so this leaf file stays dependency-closed.
// ---------------------------------------------------------------------------

import 'dart:typed_data';

import './folding.dart' show SelectedLines;

export './folding.dart' show SelectedLines;

// ---------------------------------------------------------------------------
// 1:1: `export interface ILineRange`
// ---------------------------------------------------------------------------

/// 1:1: `export interface ILineRange`
class ILineRange {
  ILineRange({required this.startLineNumber, required this.endLineNumber});

  final int startLineNumber;
  final int endLineNumber;
}

// ---------------------------------------------------------------------------
// 1:1: `export const enum FoldSource`
// ---------------------------------------------------------------------------

/// 1:1: `export const enum FoldSource`
class FoldSource {
  static const int provider = 0;
  static const int userDefined = 1;
  static const int recovered = 2;
}

/// 1:1: `export const foldSourceAbbr = { [provider]: ' ', [userDefined]: 'u', [recovered]: 'r' }`
const Map<int, String> foldSourceAbbr = <int, String>{
  FoldSource.provider: ' ',
  FoldSource.userDefined: 'u',
  FoldSource.recovered: 'r',
};

// ---------------------------------------------------------------------------
// 1:1: `export interface FoldRange`
// ---------------------------------------------------------------------------

/// 1:1: `export interface FoldRange`
class FoldRange {
  FoldRange({
    required this.startLineNumber,
    required this.endLineNumber,
    this.type,
    required this.isCollapsed,
    required this.source,
  });

  int startLineNumber;
  int endLineNumber;
  String? type;
  bool isCollapsed;
  int source;
}

/// 1:1: `export const MAX_FOLDING_REGIONS = 0xFFFF`
const int MAX_FOLDING_REGIONS = 0xFFFF;

/// Convenience mirror of `new Uint32Array(values)` used at source call sites
/// (e.g. `FoldingRegions.sanitizeAndMerge` builds inputs as `FoldRange[]`, and
/// `foldingRanges.test.ts` feeds plain arrays where the runtime coerces to
/// `Uint32Array`). Keeps every call site's shape identical to the TS source.
Uint32List toUint32List(List<int> values) =>
    Uint32List.fromList(values);

/// 1:1: `export const MAX_LINE_NUMBER = 0xFFFFFF`
const int MAX_LINE_NUMBER = 0xFFFFFF;

/// 1:1: `const MASK_INDENT = 0xFF000000`
const int MASK_INDENT = 0xFF000000;

// ---------------------------------------------------------------------------
// 1:1: `class BitField`
// ---------------------------------------------------------------------------

class BitField {
  BitField(int size) : _states = Uint32List(((size / 32).ceil())) {
    // 1:1: `const numWords = Math.ceil(size / 32); new Uint32Array(numWords)`
  }

  // 1:1: `private readonly _states: Uint32Array;`
  final Uint32List _states; // private in source

  bool get(int index) {
    final int arrayIndex = index ~/ 32; // 1:1: `(index / 32) | 0`
    final int bit = index % 32;
    return (_states[arrayIndex] & (1 << bit)) != 0;
  }

  void set(int index, bool newState) {
    final int arrayIndex = index ~/ 32; // 1:1: `(index / 32) | 0`
    final int bit = index % 32;
    final int value = _states[arrayIndex];
    if (newState) {
      _states[arrayIndex] = value | (1 << bit);
    } else {
      _states[arrayIndex] = value & ~(1 << bit);
    }
  }
}

// ---------------------------------------------------------------------------
// 1:1: `export class FoldingRegions`
// ---------------------------------------------------------------------------

class FoldingRegions {
  FoldingRegions(Uint32List startIndexes, Uint32List endIndexes,
      [List<String?>? types])
      : _startIndexes = startIndexes,
        _endIndexes = endIndexes,
        _types = types,
        _collapseStates = BitField(startIndexes.length),
        _userDefinedStates = BitField(startIndexes.length),
        _recoveredStates = BitField(startIndexes.length) {
    if (startIndexes.length != endIndexes.length ||
        startIndexes.length > MAX_FOLDING_REGIONS) {
      throw Exception('invalid startIndexes or endIndexes size');
    }
    _parentsComputed = false;
  }

  // 1:1: `private readonly _startIndexes: Uint32Array;`
  final Uint32List _startIndexes; // private in source
  // 1:1: `private readonly _endIndexes: Uint32Array;`
  final Uint32List _endIndexes; // private in source
  // 1:1: `private readonly _collapseStates: BitField;`
  final BitField _collapseStates; // private in source
  // 1:1: `private readonly _userDefinedStates: BitField;`
  final BitField _userDefinedStates; // private in source
  // 1:1: `private readonly _recoveredStates: BitField;`
  final BitField _recoveredStates; // private in source

  // 1:1: `private _parentsComputed: boolean;`
  late bool _parentsComputed; // private in source
  // 1:1: `private readonly _types: Array<string | undefined> | undefined;`
  final List<String?>? _types; // private in source

  void ensureParentIndices() {
    // 1:1: `private ensureParentIndices()`
    if (!_parentsComputed) {
      _parentsComputed = true;
      final List<int> parentIndexes = <int>[];
      bool isInsideLast(int startLineNumber, int endLineNumber) {
        final int index = parentIndexes[parentIndexes.length - 1];
        return getStartLineNumber(index) <= startLineNumber &&
            getEndLineNumber(index) >= endLineNumber;
      }

      for (int i = 0, len = _startIndexes.length; i < len; i++) {
        final int startLineNumber = _startIndexes[i];
        final int endLineNumber = _endIndexes[i];
        if (startLineNumber > MAX_LINE_NUMBER ||
            endLineNumber > MAX_LINE_NUMBER) {
          throw Exception(
              'startLineNumber or endLineNumber must not exceed $MAX_LINE_NUMBER');
        }
        while (parentIndexes.length > 0 &&
            !isInsideLast(startLineNumber, endLineNumber)) {
          parentIndexes.removeLast();
        }
        final int parentIndex = parentIndexes.length > 0
            ? parentIndexes[parentIndexes.length - 1]
            : -1;
        parentIndexes.add(i);
        _startIndexes[i] = startLineNumber + ((parentIndex & 0xFF) << 24);
        _endIndexes[i] = endLineNumber + ((parentIndex & 0xFF00) << 16);
      }
    }
  }

  int get length => _startIndexes.length;

  int getStartLineNumber(int index) => _startIndexes[index] & MAX_LINE_NUMBER;

  int getEndLineNumber(int index) => _endIndexes[index] & MAX_LINE_NUMBER;

  String? getType(int index) => _types != null ? _types[index] : null;

  bool hasTypes() => _types != null;

  bool isCollapsed(int index) => _collapseStates.get(index);

  void setCollapsed(int index, bool newState) {
    _collapseStates.set(index, newState);
  }

  bool isUserDefined(int index) {
    // 1:1: `private isUserDefined(index)`
    return _userDefinedStates.get(index);
  }

  void setUserDefined(int index, bool newState) {
    // 1:1: `private setUserDefined(index, newState)`
    _userDefinedStates.set(index, newState);
  }

  bool isRecovered(int index) {
    // 1:1: `private isRecovered(index)`
    return _recoveredStates.get(index);
  }

  void setRecovered(int index, bool newState) {
    // 1:1: `private setRecovered(index, newState)`
    _recoveredStates.set(index, newState);
  }

  int getSource(int index) {
    if (isUserDefined(index)) {
      return FoldSource.userDefined;
    } else if (isRecovered(index)) {
      return FoldSource.recovered;
    }
    return FoldSource.provider;
  }

  void setSource(int index, int source) {
    if (source == FoldSource.userDefined) {
      setUserDefined(index, true);
      setRecovered(index, false);
    } else if (source == FoldSource.recovered) {
      setUserDefined(index, false);
      setRecovered(index, true);
    } else {
      setUserDefined(index, false);
      setRecovered(index, false);
    }
  }

  bool setCollapsedAllOfType(String type, bool newState) {
    bool hasChanged = false;
    final List<String?>? types = _types;
    if (types != null) {
      for (int i = 0; i < types.length; i++) {
        if (types[i] == type) {
          setCollapsed(i, newState);
          hasChanged = true;
        }
      }
    }
    return hasChanged;
  }

  FoldingRegion toRegion(int index) => FoldingRegion(this, index);

  int getParentIndex(int index) {
    ensureParentIndices();
    final int parent =
        ((_startIndexes[index] & MASK_INDENT) >> 24) +
            ((_endIndexes[index] & MASK_INDENT) >> 16);
    if (parent == MAX_FOLDING_REGIONS) {
      return -1;
    }
    return parent;
  }

  bool contains(int index, int line) =>
      getStartLineNumber(index) <= line && getEndLineNumber(index) >= line;

  int findIndex(int line) {
    // 1:1: `private findIndex(line)`
    int low = 0, high = _startIndexes.length;
    if (high == 0) {
      return -1; // no children
    }
    while (low < high) {
      final int mid = (low + high) ~/ 2; // 1:1: `Math.floor((low + high) / 2)`
      if (line < getStartLineNumber(mid)) {
        high = mid;
      } else {
        low = mid + 1;
      }
    }
    return low - 1;
  }

  int findRange(int line) {
    int index = findIndex(line);
    if (index >= 0) {
      final int endLineNumber = getEndLineNumber(index);
      if (endLineNumber >= line) {
        return index;
      }
      index = getParentIndex(index);
      while (index != -1) {
        if (contains(index, line)) {
          return index;
        }
        index = getParentIndex(index);
      }
    }
    return -1;
  }

  @override
  String toString() {
    final List<String> res = <String>[];
    for (int i = 0; i < length; i++) {
      res.add(
          '[${foldSourceAbbr[getSource(i)]}${isCollapsed(i) ? '+' : '-'}] ${getStartLineNumber(i)}/${getEndLineNumber(i)}');
    }
    return res.join(', ');
  }

  FoldRange toFoldRange(int index) {
    return FoldRange(
      startLineNumber: _startIndexes[index] & MAX_LINE_NUMBER,
      endLineNumber: _endIndexes[index] & MAX_LINE_NUMBER,
      type: _types != null ? _types[index] : null,
      isCollapsed: isCollapsed(index),
      source: getSource(index),
    );
  }

  static FoldingRegions fromFoldRanges(List<FoldRange> ranges) {
    final int rangesLength = ranges.length;
    final Uint32List startIndexes = Uint32List(rangesLength);
    final Uint32List endIndexes = Uint32List(rangesLength);
    List<String?>? types = <String?>[];
    bool gotTypes = false;
    for (int i = 0; i < rangesLength; i++) {
      final FoldRange range = ranges[i];
      startIndexes[i] = range.startLineNumber;
      endIndexes[i] = range.endLineNumber;
      types.add(range.type);
      // 1:1: `if (range.type) { gotTypes = true; }` (JS truthiness: '' is falsy)
      if (range.type != null && range.type != '') {
        gotTypes = true;
      }
    }
    if (!gotTypes) {
      types = null;
    }
    final FoldingRegions regions =
        FoldingRegions(startIndexes, endIndexes, types);
    for (int i = 0; i < rangesLength; i++) {
      if (ranges[i].isCollapsed) {
        regions.setCollapsed(i, true);
      }
      regions.setSource(i, ranges[i].source);
    }
    return regions;
  }

  /// Two inputs, each a FoldingRegions or a FoldRange[], are merged.
  /// Each input must be pre-sorted on startLineNumber.
  /// The first list is assumed to always include all regions currently defined by range providers.
  /// The second list only contains the previously collapsed and all manual ranges.
  /// If the line position matches, the range of the new range is taken, and the range is no longer manual
  /// When an entry in one list overlaps an entry in the other, the second list's entry "wins" and
  /// overlapping entries in the first list are discarded.
  /// Invalid entries are discarded. An entry is invalid if:
  /// 		the start and end line numbers aren't a valid range of line numbers,
  /// 		it is out of sequence or has the same start line as a preceding entry,
  /// 		it overlaps a preceding entry and is not fully contained by that entry.
  static List<FoldRange> sanitizeAndMerge(
    Object rangesA,
    Object rangesB,
    num? maxLineNumber, [
    SelectedLines? selection,
  ]) {
    final num effectiveMaxLineNumber =
        maxLineNumber ?? double.maxFinite; // 1:1: `?? Number.MAX_VALUE`

    FoldRange? Function(int) getIndexedFunction(Object r, int limit) {
      // 1:1: `Array.isArray(r) ? (i) => i < limit ? r[i] : undefined
      //                  : (i) => i < limit ? r.toFoldRange(i) : undefined`
      if (r is List) {
        return (int i) => i < limit ? r[i] as FoldRange : null;
      }
      final FoldingRegions regions = r as FoldingRegions;
      return (int i) => i < limit ? regions.toFoldRange(i) : null;
    }

    int lengthOf(Object r) => r is List ? r.length : (r as FoldingRegions).length;

    final FoldRange? Function(int) getA =
        getIndexedFunction(rangesA, lengthOf(rangesA));
    final FoldRange? Function(int) getB =
        getIndexedFunction(rangesB, lengthOf(rangesB));
    int indexA = 0;
    int indexB = 0;
    FoldRange? nextA = getA(0);
    FoldRange? nextB = getB(0);

    final List<FoldRange> stackedRanges = <FoldRange>[];
    FoldRange? topStackedRange;
    int prevLineNumber = 0;
    final List<FoldRange> resultRanges = <FoldRange>[];

    while (nextA != null || nextB != null) {
      FoldRange? useRange;

      if (nextB != null &&
          (nextA == null || nextA.startLineNumber >= nextB.startLineNumber)) {
        if (nextA != null && nextA.startLineNumber == nextB.startLineNumber) {
          if (nextB.source == FoldSource.userDefined) {
            // a user defined range (possibly unfolded)
            useRange = nextB;
          } else {
            // a previously folded range or a (possibly unfolded) recovered range
            useRange = nextA;
            // stays collapsed if the range still has the same number of lines or the selection is not in the range or after it
            useRange.isCollapsed = nextB.isCollapsed &&
                (nextA.endLineNumber == nextB.endLineNumber ||
                    !(selection?.startsInside(
                            nextA.startLineNumber + 1, nextA.endLineNumber + 1) ??
                        false));
            useRange.source = FoldSource.provider;
          }
          nextA = getA(++indexA); // not necessary, just for speed
        } else {
          useRange = nextB;
          if (nextB.isCollapsed && nextB.source == FoldSource.provider) {
            // a previously collapsed range
            useRange.source = FoldSource.recovered;
          }
        }
        nextB = getB(++indexB);
      } else {
        // nextA is next. The user folded B set takes precedence and we sometimes need to look
        // ahead in it to check for an upcoming conflict.
        int scanIndex = indexB;
        FoldRange? prescanB = nextB;
        while (true) {
          if (prescanB == null ||
              prescanB.startLineNumber > nextA!.endLineNumber) {
            useRange = nextA;
            break; // no conflict, use this nextA
          }
          if (prescanB.source == FoldSource.userDefined &&
              prescanB.endLineNumber > nextA.endLineNumber) {
            // we found a user folded range, it wins
            break; // without setting nextResult, so this nextA gets skipped
          }
          prescanB = getB(++scanIndex);
        }
        nextA = getA(++indexA);
      }

      if (useRange != null) {
        while (topStackedRange != null &&
            topStackedRange.endLineNumber < useRange.startLineNumber) {
          // 1:1: `topStackedRange = stackedRanges.pop();` — JS `Array.pop()`
          // on an empty array yields `undefined` (not a throw). The loop then
          // ends because topStackedRange becomes null. Mirror that here.
          topStackedRange =
              stackedRanges.isNotEmpty ? stackedRanges.removeLast() : null;
        }
        if (useRange.endLineNumber > useRange.startLineNumber &&
            useRange.startLineNumber > prevLineNumber &&
            useRange.endLineNumber <= effectiveMaxLineNumber &&
            (topStackedRange == null ||
                topStackedRange.endLineNumber >= useRange.endLineNumber)) {
          resultRanges.add(useRange);
          prevLineNumber = useRange.startLineNumber;
          if (topStackedRange != null) {
            stackedRanges.add(topStackedRange);
          }
          topStackedRange = useRange;
        }
      }
    }
    return resultRanges;
  }
}

// ---------------------------------------------------------------------------
// 1:1: `export class FoldingRegion`
// ---------------------------------------------------------------------------

class FoldingRegion implements ILineRange {
  FoldingRegion(this.ranges, this.index);

  // 1:1: `private readonly ranges: FoldingRegions`
  final FoldingRegions ranges; // private in source
  // 1:1: `private index: number`
  final int index;

  @override
  int get startLineNumber => ranges.getStartLineNumber(index);

  @override
  int get endLineNumber => ranges.getEndLineNumber(index);

  int get regionIndex => index;

  int get parentIndex => ranges.getParentIndex(index);

  bool get isCollapsed => ranges.isCollapsed(index);

  bool containedBy(ILineRange range) =>
      range.startLineNumber <= startLineNumber &&
      range.endLineNumber >= endLineNumber;

  bool containsLine(int lineNumber) =>
      startLineNumber <= lineNumber && lineNumber <= endLineNumber;

  bool hidesLine(int lineNumber) =>
      startLineNumber < lineNumber && lineNumber <= endLineNumber;
}
