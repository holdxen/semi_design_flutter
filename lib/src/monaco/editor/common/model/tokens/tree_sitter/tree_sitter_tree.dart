// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/tokens/treeSitter/treeSitterTree.ts
// @bfbf12b (460 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `@vscode/tree-sitter-wasm` handles (`Tree` / `Parser` / `Range` /
//     `Point`) are abstract interfaces; `cursorUtils.dart` already carries the
//     `Tree` / `TreeCursor` / `TreeNode` carriers used by the traversal helpers.
//   * `ILogService` / `ITelemetryService` / `TextModel` are dynamic handles
//     (`getVersionId` / `getFullModelRange` / `getValueLength` /
//     `getTextBuffer().getNearestChunk`).
//   * `performance.now()` → `Stopwatch`-free monotonic helper
//     ([nowMs], overridable for replay).
//   * `setTimeout0` from `base/common/platform.dart`.
//   * The `const enum TelemetryParseType` becomes a String constant pair.
// ---------------------------------------------------------------------------

import '../../../../../base/common/async.dart' show TaskQueue;
import '../../../../../base/common/lifecycle.dart' show Disposable, toDisposable;
import '../../../../../base/common/observable.dart'
    show
        IObservable,
        IObservableWithChange,
        ISettableObservable,
        observableValue,
        transaction;
import '../../../../../base/common/platform.dart' show setTimeout0;
import '../../../core/range.dart' show Range;
import '../../../core/text/text_length.dart' show TextLength;
import '../treeSitter/cursor_utils.dart'
    show
        Tree,
        TreeCursor,
        TreeNode,
        getClosestPreviousNodes,
        gotoNthChild,
        gotoParent,
        nextSiblingOrParentSibling;

/// 1:1: `TreeSitter.Point` (`{ row, column }`, both 0-based).
class TreeSitterPoint {
  const TreeSitterPoint(this.row, this.column);

  final int row;
  final int column;

  Map<String, Object?> toJson() =>
      <String, Object?>{'row': row, 'column': column};

  @override
  String toString() => '($row,$column)';
}

/// 1:1: `TreeSitter.Range` (`{ startIndex, endIndex, startPosition,
/// endPosition }`).
class TreeSitterRange {
  const TreeSitterRange(
    this.startIndex,
    this.endIndex,
    this.startPosition,
    this.endPosition,
  );

  final int startIndex;
  final int endIndex;
  final TreeSitterPoint startPosition;
  final TreeSitterPoint endPosition;

  Map<String, Object?> toJson() => <String, Object?>{
        'startIndex': startIndex,
        'endIndex': endIndex,
        'startPosition': startPosition.toJson(),
        'endPosition': endPosition.toJson(),
      };
}

/// 1:1: `TreeSitter.Edit` (`{ startIndex, oldEndIndex, newEndIndex,
/// startPosition, oldEndPosition, newEndPosition }`).
class TreeSitterEdit {
  const TreeSitterEdit({
    required this.startIndex,
    required this.oldEndIndex,
    required this.newEndIndex,
    required this.startPosition,
    required this.oldEndPosition,
    required this.newEndPosition,
  });

  final int startIndex;
  final int oldEndIndex;
  final int newEndIndex;
  final TreeSitterPoint startPosition;
  final TreeSitterPoint oldEndPosition;
  final TreeSitterPoint newEndPosition;
}

/// 1:1: `TreeSitter.Tree` extended with the mutating surface the port reads.
abstract class TreeSitterTree implements Tree {
  TreeNode get rootNode;
  TreeSitterTree copy();
  void delete();
  void edit(TreeSitterEdit edit);
}

/// 1:1: `TreeSitter.Parser`.
abstract class TreeSitterParser {
  TreeSitterTree? parse(
    String? Function(int index) callback, [
    TreeSitterTree? oldTree,
    Map<String, Object?>? options,
  ]);
  void reset();
  void delete();
  Object? get language;
  void setLanguage(Object? language);
}

/// 1:1: `TreeParseUpdateEvent`.
class TreeParseUpdateEvent {
  const TreeParseUpdateEvent({required this.ranges, required this.versionId});

  final List<RangeChange> ranges;
  final int versionId;
}

/// 1:1: `RangeWithOffsets`.
class RangeWithOffsets {
  const RangeWithOffsets(this.range, this.startOffset, this.endOffset);

  final Range range;
  final int startOffset;
  final int endOffset;
}

/// 1:1: `RangeChange`.
class RangeChange {
  RangeChange(this.newRange, this.newRangeStartOffset, this.newRangeEndOffset);

  Range newRange;
  int newRangeStartOffset;
  int newRangeEndOffset;

  Map<String, Object?> toJson() => <String, Object?>{
        'newRange': <Object?>[
          newRange.startLineNumber,
          newRange.startColumn,
          newRange.endLineNumber,
          newRange.endColumn,
        ],
        'newRangeStartOffset': newRangeStartOffset,
        'newRangeEndOffset': newRangeEndOffset,
      };
}

/// 1:1: `const enum TelemetryParseType`.
abstract final class TelemetryParseType {
  static const String full = 'fullParse';
  static const String incremental = 'incrementalParse';
}

/// Monotonic clock used instead of `performance.now()`; overridable for replay.
double Function() nowMs = () =>
    DateTime.now().microsecondsSinceEpoch / 1000.0;

/// 1:1: `rangesEqual(a, b)`.
bool rangesEqual(TreeSitterRange a, TreeSitterRange b) =>
    a.startPosition.row == b.startPosition.row &&
    a.startPosition.column == b.startPosition.column &&
    a.endPosition.row == b.endPosition.row &&
    a.endPosition.column == b.endPosition.column &&
    a.startIndex == b.startIndex &&
    a.endIndex == b.endIndex;

/// 1:1: `rangesIntersect(a, b)`.
bool rangesIntersect(TreeSitterRange a, TreeSitterRange b) =>
    (a.startIndex <= b.startIndex && a.endIndex >= b.startIndex) ||
    (b.startIndex <= a.startIndex && b.endIndex >= a.startIndex);

/// 1:1: `newTimeOutProgressCallback()`.
bool Function() newTimeOutProgressCallback() {
  double lastYieldTime = nowMs();
  return () {
    final double now = nowMs();
    if (now - lastYieldTime > 50) {
      lastYieldTime = now;
      return true;
    }
    return false;
  };
}

/// 1:1: `TreeSitterTree extends Disposable`.
class TreeSitterTreeModel extends Disposable {
  TreeSitterTreeModel(
    this.languageId,
    List<TreeSitterRange>? ranges,
    this._parser,
    this._parserClass, {
    required dynamic textModel,
    dynamic logService,
    dynamic telemetryService,
  }) : super() {
    _textModel = textModel;
    _logService = logService;
    _telemetryService = telemetryService;
    _ranges = ranges;

    _tree = observableValue<TreeSitterTree?, TreeParseUpdateEvent>(
        'tree', null);
    tree = _tree;

    _treeLastParsedVersion =
        observableValue<int, void>('treeLastParsedVersion', -1);
    treeLastParsedVersion = _treeLastParsedVersion;

    register(toDisposable(() {
      _tree.get()?.delete();
      _lastFullyParsed?.delete();
      _lastFullyParsedWithEdits?.delete();
      _parser.delete();
    }));
    handleContentChange(null, _ranges);
  }

  /// 1:1: `public readonly languageId`.
  final String languageId;

  late final ISettableObservable<TreeSitterTree?, TreeParseUpdateEvent> _tree;

  /// 1:1: `public readonly tree`.
  late final IObservableWithChange<TreeSitterTree?, TreeParseUpdateEvent> tree;

  late final ISettableObservable<int, void> _treeLastParsedVersion;

  /// 1:1: `public readonly treeLastParsedVersion`.
  late final IObservable<int> treeLastParsedVersion;

  TreeSitterTree? _lastFullyParsed;
  TreeSitterTree? _lastFullyParsedWithEdits;

  final TaskQueue _onDidChangeContentQueue = TaskQueue();

  final TreeSitterParser _parser;
  final Object? _parserClass;

  /// 1:1: `private _ranges: TreeSitter.Range[] | undefined` (mutable).
  List<TreeSitterRange>? _ranges;

  late final dynamic _textModel;
  late final dynamic _logService;
  late final dynamic _telemetryService;

  /// 1:1: `public handleContentChange(e, ranges?)`.
  void handleContentChange(dynamic e, [List<TreeSitterRange>? ranges]) {
    final int version = _textModel.getVersionId() as int;
    List<TreeSitterRange> newRanges = <TreeSitterRange>[];
    if (ranges != null) {
      newRanges = _setRanges(ranges);
    }
    if (e != null) {
      _applyEdits((e as dynamic).changes as List<dynamic>);
    }

    _onDidChangeContentQueue.clearPending();
    _onDidChangeContentQueue.schedule<void>(() async {
      if (storeIsDisposed) {
        // No need to continue the queue if we are disposed
        return;
      }

      final TreeSitterTree? oldTree = _lastFullyParsed;
      List<TreeSitterRange>? changedNodes;
      if (_lastFullyParsedWithEdits != null && _lastFullyParsed != null) {
        changedNodes =
            _findChangedNodes(_lastFullyParsedWithEdits!, _lastFullyParsed!);
      }

      final TreeSitterTree? completed = await _parseAndUpdateTree(version);
      if (completed != null) {
        List<RangeChange>? rangesOut;
        if (changedNodes == null) {
          final List<TreeSitterRange>? currentRanges = _ranges;
          if (currentRanges != null) {
            rangesOut = currentRanges
                .map((TreeSitterRange r) => RangeChange(
                      Range(
                        r.startPosition.row + 1,
                        r.startPosition.column + 1,
                        r.endPosition.row + 1,
                        r.endPosition.column + 1,
                      ),
                      r.startIndex,
                      r.endIndex,
                    ))
                .toList();
          }
        } else if (oldTree != null) {
          rangesOut = _findTreeChanges(completed, changedNodes, newRanges);
        }
        rangesOut ??= <RangeChange>[
          RangeChange(
            _textModel.getFullModelRange() as Range,
            0,
            _textModel.getValueLength() as int,
          ),
        ];

        final TreeSitterTree? previousTree = _tree.get();
        transaction((dynamic tx) {
          _tree.set(completed, tx as dynamic,
              TreeParseUpdateEvent(ranges: rangesOut!, versionId: version));
          _treeLastParsedVersion.set(version, tx as dynamic, null);
        });
        previousTree?.delete();
      }
    });
  }

  /// 1:1: `get ranges()`.
  List<TreeSitterRange>? get ranges => _ranges;

  /// Test/replay seam: set the configured included ranges.
  set rangesForTest(List<TreeSitterRange>? value) => _ranges = value;

  /// 1:1: `public getInjectionTrees(startIndex, languageId)`.
  Object? getInjectionTrees(int startIndex, String languageId) {
    // TODO
    return null;
  }

  /// 1:1: `_applyEdits(changes)`.
  void _applyEdits(List<dynamic> changes) {
    for (final dynamic change in changes) {
      final dynamic c = change;
      final TextLength originalTextLength =
          TextLength.ofRange(Range.lift(c.range as Range)!);
      final TextLength newTextLength = TextLength.ofText(c.text as String);
      final TextLength summedTextLengths = (c.text as String).length == 0
          ? newTextLength
          : originalTextLength.add(newTextLength);
      final TreeSitterEdit edit = TreeSitterEdit(
        startIndex: c.rangeOffset as int,
        oldEndIndex: (c.rangeOffset as int) + (c.rangeLength as int),
        newEndIndex: (c.rangeOffset as int) + (c.text as String).length,
        startPosition: TreeSitterPoint(
            (c.range as Range).startLineNumber - 1,
            (c.range as Range).startColumn - 1),
        oldEndPosition: TreeSitterPoint(
            (c.range as Range).endLineNumber - 1,
            (c.range as Range).endColumn - 1),
        newEndPosition: TreeSitterPoint(
          (c.range as Range).startLineNumber + summedTextLengths.lineCount - 1,
          summedTextLengths.lineCount != 0
              ? summedTextLengths.columnCount
              : (c.range as Range).endColumn + summedTextLengths.columnCount,
        ),
      );
      _tree.get()?.edit(edit);
      _lastFullyParsedWithEdits?.edit(edit);
    }
  }

  /// 1:1: `_findChangedNodes(newTree, oldTree)`.
  List<TreeSitterRange>? _findChangedNodes(
      TreeSitterTree newTree, TreeSitterTree oldTree) {
    final List<TreeSitterRange>? currentRanges = _ranges;
    if ((currentRanges != null &&
            currentRanges.every((TreeSitterRange range) =>
                range.startPosition.row != newTree.rootNode.startPositionRow)) ||
        newTree.rootNode.startPositionRow != 0) {
      return <TreeSitterRange>[];
    }
    final TreeCursor newCursor = newTree.walk();
    final TreeCursor oldCursor = oldTree.walk();

    final List<TreeSitterRange> nodes = <TreeSitterRange>[];
    bool next = true;

    do {
      if (newCursor.currentNode.hasChanges) {
        // Check if only one of the children has changes.
        // If it's only one, then we go to that child.
        // If it's more then, we need to go to each child
        // If it's none, then we've found one of our ranges
        final List<TreeNode?> newChildren = newCursor.currentNode.children;
        final List<int> indexChangedChildren = <int>[];
        final List<TreeNode?> changedChildren = <TreeNode?>[];
        for (int index = 0; index < newChildren.length; index++) {
          final TreeNode? c = newChildren[index];
          if ((c?.hasChanges ?? false) ||
              oldCursor.currentNode.children.length <= index) {
            indexChangedChildren.add(index);
            changedChildren.add(c);
          }
        }
        // If we have changes and we *had* an error, the whole node should be
        // refreshed.
        if (changedChildren.isEmpty ||
            newCursor.currentNode.hasError !=
                oldCursor.currentNode.hasError) {
          // walk up again until we get to the first one that's named as unnamed
          // nodes can be too granular
          while (newCursor.currentNode.parent != null &&
              next &&
              !newCursor.currentNode.isNamed) {
            next = gotoParent(newCursor, oldCursor);
          }
          // Use the end position of the previous node and the start position of
          // the current node
          final TreeNode newNode = newCursor.currentNode;
          final TreeNode closestPreviousNode =
              getClosestPreviousNodes(newCursor, newTree) ?? newNode;
          nodes.add(TreeSitterRange(
            closestPreviousNode.startIndex,
            newNode.endIndex,
            TreeSitterPoint(closestPreviousNode.startPositionRow,
                closestPreviousNode.startPositionColumn),
            TreeSitterPoint(
                newNode.endPositionRow, newNode.endPositionColumn),
          ));
          next = nextSiblingOrParentSibling(newCursor, oldCursor);
        } else if (changedChildren.length >= 1) {
          next = gotoNthChild(newCursor, oldCursor, indexChangedChildren[0]);
        }
      } else {
        next = nextSiblingOrParentSibling(newCursor, oldCursor);
      }
    } while (next);

    newCursor.delete();
    oldCursor.delete();
    return nodes;
  }

  /// 1:1: `_findTreeChanges(newTree, changedNodes, newRanges)`.
  List<RangeChange> _findTreeChanges(TreeSitterTree newTree,
      List<TreeSitterRange> changedNodes, List<TreeSitterRange> newRanges) {
    int newRangeIndex = 0;
    final List<RangeChange> mergedChanges = <RangeChange>[];

    for (int nodeIndex = 0; nodeIndex < changedNodes.length; nodeIndex++) {
      final TreeSitterRange node = changedNodes[nodeIndex];

      if (mergedChanges.isNotEmpty) {
        final RangeChange last = mergedChanges[mergedChanges.length - 1];
        if (node.startIndex >= last.newRangeStartOffset &&
            node.endIndex <= last.newRangeEndOffset) {
          // This node is within the previous range, skip it
          continue;
        }
      }

      final TreeCursor cursor = newTree.walk();
      bool cursorContainersNode() =>
          cursor.startIndex < node.startIndex &&
          cursor.endIndex > node.endIndex;

      while (cursorContainersNode()) {
        // See if we can go to a child
        bool child = cursor.gotoFirstChild();
        bool foundChild = false;
        while (child) {
          if (cursorContainersNode() && cursor.currentNode.isNamed) {
            foundChild = true;
            break;
          } else {
            child = cursor.gotoNextSibling();
          }
        }
        if (!foundChild) {
          cursor.gotoParent();
          break;
        }
        if (cursor.currentNode.childCount == 0) {
          break;
        }
      }

      final TreeSitterPoint startPosition =
          TreeSitterPoint(cursor.currentNode.startPositionRow,
              cursor.currentNode.startPositionColumn);
      final TreeSitterPoint endPosition = TreeSitterPoint(
          cursor.currentNode.endPositionRow,
          cursor.currentNode.endPositionColumn);
      final int startIndex = cursor.startIndex;
      final int endIndex = cursor.endIndex;

      final RangeChange newChange = RangeChange(
        Range(startPosition.row + 1, startPosition.column + 1,
            endPosition.row + 1, endPosition.column + 1),
        startIndex,
        endIndex,
      );
      if (newRangeIndex < newRanges.length &&
          rangesIntersect(
            newRanges[newRangeIndex],
            TreeSitterRange(
                startIndex, endIndex, startPosition, endPosition),
          )) {
        // combine the new change with the range
        if (newRanges[newRangeIndex].startIndex <
            newChange.newRangeStartOffset) {
          newChange.newRange = newChange.newRange.setStartPosition(
              newRanges[newRangeIndex].startPosition.row + 1,
              newRanges[newRangeIndex].startPosition.column + 1);
          newChange.newRangeStartOffset = newRanges[newRangeIndex].startIndex;
        }
        if (newRanges[newRangeIndex].endIndex > newChange.newRangeEndOffset) {
          newChange.newRange = newChange.newRange.setEndPosition(
              newRanges[newRangeIndex].endPosition.row + 1,
              newRanges[newRangeIndex].endPosition.column + 1);
          newChange.newRangeEndOffset = newRanges[newRangeIndex].endIndex;
        }
        newRangeIndex++;
      } else if (newRangeIndex < newRanges.length &&
          newRanges[newRangeIndex].endIndex < newChange.newRangeStartOffset) {
        // add the full range to the merged changes
        mergedChanges.add(RangeChange(
          Range(
            newRanges[newRangeIndex].startPosition.row + 1,
            newRanges[newRangeIndex].startPosition.column + 1,
            newRanges[newRangeIndex].endPosition.row + 1,
            newRanges[newRangeIndex].endPosition.column + 1,
          ),
          newRanges[newRangeIndex].startIndex,
          newRanges[newRangeIndex].endIndex,
        ));
      }

      if (mergedChanges.isNotEmpty &&
          mergedChanges[mergedChanges.length - 1].newRangeEndOffset >=
              newChange.newRangeStartOffset) {
        // Merge the changes
        final RangeChange last = mergedChanges[mergedChanges.length - 1];
        last.newRange = Range.fromPositions(
            last.newRange.getStartPosition(),
            end: newChange.newRange.getEndPosition());
        last.newRangeEndOffset = newChange.newRangeEndOffset;
      } else {
        mergedChanges.add(newChange);
      }
    }
    return _constrainRanges(mergedChanges);
  }

  /// 1:1: `_constrainRanges(changes)`.
  List<RangeChange> _constrainRanges(List<RangeChange> changes) {
    final List<TreeSitterRange>? currentRanges = _ranges;
    if (currentRanges == null) {
      return changes;
    }

    final List<RangeChange> constrainedChanges = <RangeChange>[];
    int changesIndex = 0;
    int rangesIndex = 0;
    while (changesIndex < changes.length &&
        rangesIndex < currentRanges.length) {
      final RangeChange change = changes[changesIndex];
      final TreeSitterRange range = currentRanges[rangesIndex];
      if (change.newRangeEndOffset < range.startIndex) {
        // Change is before the range, move to the next change
        changesIndex++;
      } else if (change.newRangeStartOffset > range.endIndex) {
        // Change is after the range, move to the next range
        rangesIndex++;
      } else {
        // Change is within the range, constrain it
        final int newRangeStartOffset =
            _maxInt(change.newRangeStartOffset, range.startIndex);
        final int newRangeEndOffset =
            _minInt(change.newRangeEndOffset, range.endIndex);
        final Range newRange = change.newRange.intersectRanges(Range(
          range.startPosition.row + 1,
          range.startPosition.column + 1,
          range.endPosition.row + 1,
          range.endPosition.column + 1,
        ))!;
        constrainedChanges
            .add(RangeChange(newRange, newRangeStartOffset, newRangeEndOffset));
        // Remove the intersected range from the current change
        if (newRangeEndOffset < change.newRangeEndOffset) {
          change.newRange = Range.fromPositions(
              newRange.getEndPosition(),
              end: change.newRange.getEndPosition());
          change.newRangeStartOffset = newRangeEndOffset + 1;
        } else {
          // Move to the next change
          changesIndex++;
        }
      }
    }

    return constrainedChanges;
  }

  /// 1:1: `_parseAndUpdateTree(version)`.
  Future<TreeSitterTree?> _parseAndUpdateTree(int version) async {
    final TreeSitterTree? parsed = await _parse();
    if (parsed != null) {
      _lastFullyParsed?.delete();
      _lastFullyParsed = parsed.copy();
      _lastFullyParsedWithEdits?.delete();
      _lastFullyParsedWithEdits = parsed.copy();

      return parsed;
    } else if (_tree.get() == null) {
      // No tree means this is the initial parse and there were edits
      // parse function doesn't handle this well and we can end up with an
      // incorrect tree, so we reset
      _parser.reset();
    }
    return null;
  }

  /// 1:1: `_parse()`.
  Future<TreeSitterTree?> _parse() {
    String parseType = TelemetryParseType.full;
    if (_tree.get() != null) {
      parseType = TelemetryParseType.incremental;
    }
    return _parseAndYield(parseType);
  }

  /// 1:1: `_parseAndYield(parseType)`.
  Future<TreeSitterTree?> _parseAndYield(String parseType) async {
    double time = 0;
    int passes = 0;
    final int inProgressVersion = _textModel.getVersionId() as int;
    TreeSitterTree? newTree;

    final bool Function() progressCallback = newTimeOutProgressCallback();

    do {
      final double timer = nowMs();

      newTree = _parser.parse(
        (int index) => _parseCallback(index),
        _tree.get(),
        <String, Object?>{'progressCallback': progressCallback, 'includedRanges': _ranges},
      );

      time += nowMs() - timer;
      passes++;

      // So long as this isn't the initial parse, even if the model changes and
      // edits are applied, the tree parsing will continue correctly after the
      // await.
      await Future<void>(() => setTimeout0(() {}));

    } while (!storeIsDisposed &&
        newTree == null && inProgressVersion == _textModel.getVersionId());

    _sendParseTimeTelemetry(parseType, time, passes);
    return (newTree != null && inProgressVersion == _textModel.getVersionId())
        ? newTree
        : null;
  }

  /// 1:1: `_parseCallback(index)`.
  String? _parseCallback(int index) {
    try {
      return _textModel.getTextBuffer().getNearestChunk(index) as String;
    } catch (e) {
      _logService.debug('Error getting chunk for tree-sitter parsing', e);
    }
    return null;
  }

  /// 1:1: `_setRanges(newRanges)`.
  List<TreeSitterRange> _setRanges(List<TreeSitterRange> newRanges) {
    final List<TreeSitterRange> unKnownRanges = <TreeSitterRange>[];
    final List<TreeSitterRange>? currentRanges = _ranges;
    // If we have existing ranges, find the parts of the new ranges that are not
    // included in the existing ones
    if (currentRanges != null) {
      for (final TreeSitterRange newRange in newRanges) {
        bool isFullyIncluded = false;

        for (int i = 0; i < currentRanges.length; i++) {
          final TreeSitterRange existingRange = currentRanges[i];

          if (rangesEqual(existingRange, newRange) ||
              rangesIntersect(existingRange, newRange)) {
            isFullyIncluded = true;
            break;
          }
        }

        if (!isFullyIncluded) {
          unKnownRanges.add(newRange);
        }
      }
    } else {
      // No existing ranges, all new ranges are unknown
      unKnownRanges.addAll(newRanges);
    }

    // 1:1: `this._ranges = newRanges`
    _ranges = newRanges;
    return unKnownRanges;
  }

  /// 1:1: `_sendParseTimeTelemetry(parseType, time, passes)`.
  void _sendParseTimeTelemetry(String parseType, double time, int passes) {
    _logService.debug(
        'Tree parsing ($parseType) took $time ms and $passes passes.');
    if (parseType == TelemetryParseType.full) {
      _telemetryService.publicLog2('treeSitter.fullParse',
          <String, Object?>{'languageId': languageId, 'time': time, 'passes': passes});
    } else {
      _telemetryService.publicLog2('treeSitter.incrementalParse',
          <String, Object?>{'languageId': languageId, 'time': time, 'passes': passes});
    }
  }

  /// 1:1: `public createParsedTreeSync(src)`.
  TreeSitterTree? createParsedTreeSync(String src) {
    final TreeSitterParser parser =
        (_parserClass as Object? Function()? ?? () => _parser)()
            as TreeSitterParser;
    parser.setLanguage(_parser.language);
    final TreeSitterTree? parsedTree = parser.parse((int index) => src);
    parser.delete();
    return parsedTree;
  }

  /// Test/replay seam: `_findTreeChanges` / `_constrainRanges` are pure over
  /// (tree, changedNodes, newRanges).
  List<RangeChange> findTreeChangesForTest(TreeSitterTree newTree,
          List<TreeSitterRange> changedNodes, List<TreeSitterRange> newRanges) =>
      _findTreeChanges(newTree, changedNodes, newRanges);

  /// Test/replay seam: `ranges` mutate + unknown-range computation.
  List<TreeSitterRange> setRangesForTest(List<TreeSitterRange> newRanges) =>
      _setRanges(newRanges);

  /// Test/replay seam: `_constrainRanges` clipping to `_ranges`.
  List<RangeChange> constrainRangesForTest(List<RangeChange> changes) =>
      _constrainRanges(changes);
}

int _maxInt(int a, int b) => a > b ? a : b;

int _minInt(int a, int b) => a < b ? a : b;
