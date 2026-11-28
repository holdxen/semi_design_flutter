// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/intervalTree.ts (1281 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: `ModelDecorationOptions` lives in textModel.ts (not yet
// translated) — a narrowed abstract carrier is declared here with the five
// members intervalTree reads; textModel.dart's real class will implement it.
// `const enum ClassName` / `NodeColor` / `MarkerMoveSemantics` become static
// const members. The private `Constants` enum is kept as a class. JS `>>>`
// becomes `>>` (metadata is always a small non-negative int). `detach()`'s
// `null!` wires a dedicated [DETACHED] sentinel (same adaptation as
// rbTreeBase.dart). `Math.min/max` -> `math.min/max`.
// ---------------------------------------------------------------------------

import 'dart:math' as math;

import '../core/range.dart' show Range;
import '../model.dart' show TrackedRangeStickiness;

/// 1:1: narrowed `ModelDecorationOptions` (textModel.ts owns the full class).
abstract class ModelDecorationOptions {
  String? get className;
  String? get glyphMarginClassName;
  int get stickiness;
  bool get collapseOnReplaceEdit;
  bool? get affectsFont;
}

//
// The red-black tree is based on the "Introduction to Algorithms" by Cormen,
// Leiserson and Rivest.
//

/// 1:1: `export const enum ClassName`.
abstract class ClassName {
  static const String EditorHintDecoration = 'squiggly-hint';
  static const String EditorInfoDecoration = 'squiggly-info';
  static const String EditorWarningDecoration = 'squiggly-warning';
  static const String EditorErrorDecoration = 'squiggly-error';
  static const String EditorUnnecessaryDecoration = 'squiggly-unnecessary';
  static const String EditorUnnecessaryInlineDecoration =
      'squiggly-inline-unnecessary';
  static const String EditorDeprecatedInlineDecoration =
      'squiggly-inline-deprecated';
}

/// 1:1: `export const enum NodeColor`.
abstract class NodeColor {
  static const int Black = 0;
  static const int Red = 1;
}

/// 1:1: module-private `const enum Constants`.
abstract class Constants {
  static const int ColorMask = 1; // 0b00000001
  static const int ColorMaskInverse = 254; // 0b11111110
  static const int ColorOffset = 0;

  static const int IsVisitedMask = 2; // 0b00000010
  static const int IsVisitedMaskInverse = 253; // 0b11111101
  static const int IsVisitedOffset = 1;

  static const int IsForValidationMask = 4; // 0b00000100
  static const int IsForValidationMaskInverse = 251; // 0b11111011
  static const int IsForValidationOffset = 2;

  static const int StickinessMask = 24; // 0b00011000
  static const int StickinessMaskInverse = 231; // 0b11100111
  static const int StickinessOffset = 3;

  static const int CollapseOnReplaceEditMask = 32; // 0b00100000
  static const int CollapseOnReplaceEditMaskInverse = 223; // 0b11011111
  static const int CollapseOnReplaceEditOffset = 5;

  static const int IsMarginMask = 64; // 0b01000000
  static const int IsMarginMaskInverse = 191; // 0b10111111
  static const int IsMarginOffset = 6;

  static const int AffectsFontMask = 128; // 0b10000000
  static const int AffectsFontMaskInverse = 127; // 0b01111111
  static const int AffectsFontOffset = 7;

  /// MIN SMI (SMall Integer) as defined in v8.
  static const int MIN_SAFE_DELTA = -(1 << 30);

  /// MAX SMI (SMall Integer) as defined in v8.
  static const int MAX_SAFE_DELTA = 1 << 30;
}

int getNodeColor(IntervalNode node) {
  return (node.metadata & Constants.ColorMask) >> Constants.ColorOffset;
}

void setNodeColor(IntervalNode node, int color) {
  node.metadata =
      (node.metadata & Constants.ColorMaskInverse) | (color << Constants.ColorOffset);
}

bool getNodeIsVisited(IntervalNode node) {
  return ((node.metadata & Constants.IsVisitedMask) >> Constants.IsVisitedOffset) == 1;
}

void setNodeIsVisited(IntervalNode node, bool value) {
  node.metadata = (node.metadata & Constants.IsVisitedMaskInverse) |
      ((value ? 1 : 0) << Constants.IsVisitedOffset);
}

bool getNodeIsForValidation(IntervalNode node) {
  return ((node.metadata & Constants.IsForValidationMask) >>
          Constants.IsForValidationOffset) ==
      1;
}

void setNodeIsForValidation(IntervalNode node, bool value) {
  node.metadata = (node.metadata & Constants.IsForValidationMaskInverse) |
      ((value ? 1 : 0) << Constants.IsForValidationOffset);
}

bool getNodeIsInGlyphMargin(IntervalNode node) {
  return ((node.metadata & Constants.IsMarginMask) >> Constants.IsMarginOffset) == 1;
}

void setNodeIsInGlyphMargin(IntervalNode node, bool value) {
  node.metadata = (node.metadata & Constants.IsMarginMaskInverse) |
      ((value ? 1 : 0) << Constants.IsMarginOffset);
}

bool getNodeAffectsFont(IntervalNode node) {
  return ((node.metadata & Constants.AffectsFontMask) >>
          Constants.AffectsFontOffset) ==
      1;
}

void setNodeAffectsFont(IntervalNode node, bool value) {
  node.metadata = (node.metadata & Constants.AffectsFontMaskInverse) |
      ((value ? 1 : 0) << Constants.AffectsFontOffset);
}

int getNodeStickiness(IntervalNode node) {
  return (node.metadata & Constants.StickinessMask) >> Constants.StickinessOffset;
}

void _setNodeStickiness(IntervalNode node, int stickiness) {
  node.metadata = (node.metadata & Constants.StickinessMaskInverse) |
      (stickiness << Constants.StickinessOffset);
}

bool getCollapseOnReplaceEdit(IntervalNode node) {
  return ((node.metadata & Constants.CollapseOnReplaceEditMask) >>
          Constants.CollapseOnReplaceEditOffset) ==
      1;
}

void setCollapseOnReplaceEdit(IntervalNode node, bool value) {
  node.metadata = (node.metadata & Constants.CollapseOnReplaceEditMaskInverse) |
      ((value ? 1 : 0) << Constants.CollapseOnReplaceEditOffset);
}

void setNodeStickiness(IntervalNode node, int stickiness) {
  _setNodeStickiness(node, stickiness);
}

/// 1:1: `export class IntervalNode`.
class IntervalNode {
  /// contains binary encoded information for color, visited, isForValidation
  /// and stickiness.
  int metadata = 0;

  late IntervalNode parent;
  late IntervalNode left;
  late IntervalNode right;

  int start;
  int end;
  int delta = 0;
  int maxEnd;

  final String id;
  int ownerId = 0;
  ModelDecorationOptions? options;

  int cachedVersionId = 0;
  late int cachedAbsoluteStart;
  late int cachedAbsoluteEnd;
  Range? range;

  IntervalNode(this.id, this.start, this.end) : maxEnd = end {
    cachedAbsoluteStart = start;
    cachedAbsoluteEnd = end;
    parent = this;
    left = this;
    right = this;
    setNodeColor(this, NodeColor.Red);
    // FORCE_OVERFLOWING_TEST: this.delta = start;
    delta = 0;
    maxEnd = end;

    ownerId = 0;
    options = null;
    setNodeIsForValidation(this, false);
    setNodeIsInGlyphMargin(this, false);
    _setNodeStickiness(this, TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges);
    setCollapseOnReplaceEdit(this, false);
    setNodeAffectsFont(this, false);

    cachedVersionId = 0;
    cachedAbsoluteStart = start;
    cachedAbsoluteEnd = end;
    range = null;

    setNodeIsVisited(this, false);
  }

  void reset(int versionId, int start, int end, Range range) {
    this.start = start;
    this.end = end;
    maxEnd = end;
    cachedVersionId = versionId;
    cachedAbsoluteStart = start;
    cachedAbsoluteEnd = end;
    this.range = range;
  }

  void setOptions(ModelDecorationOptions options) {
    this.options = options;
    final String? className = this.options!.className;
    setNodeIsForValidation(this, (className == ClassName.EditorErrorDecoration ||
        className == ClassName.EditorWarningDecoration ||
        className == ClassName.EditorInfoDecoration));
    setNodeIsInGlyphMargin(this, this.options!.glyphMarginClassName != null);
    _setNodeStickiness(this, this.options!.stickiness);
    setCollapseOnReplaceEdit(this, this.options!.collapseOnReplaceEdit);
    setNodeAffectsFont(this, this.options!.affectsFont ?? false);
  }

  void setCachedOffsets(int absoluteStart, int absoluteEnd, int cachedVersionId) {
    if (this.cachedVersionId != cachedVersionId) {
      range = null;
    }
    this.cachedVersionId = cachedVersionId;
    cachedAbsoluteStart = absoluteStart;
    cachedAbsoluteEnd = absoluteEnd;
  }

  void detach() {
    // 1:1: TS `null!` — dedicated DETACHED sentinel (rbTreeBase.dart pattern).
    parent = DETACHED;
    left = DETACHED;
    right = DETACHED;
  }
}

final IntervalNode SENTINEL = IntervalNode('', 0, 0);
final IntervalNode DETACHED = IntervalNode('', 0, 0);
final IntervalNode _sentinelWiring = _wireSentinel();
IntervalNode _wireSentinel() {
  SENTINEL.parent = SENTINEL;
  SENTINEL.left = SENTINEL;
  SENTINEL.right = SENTINEL;
  setNodeColor(SENTINEL, NodeColor.Black);
  return SENTINEL;
}

/// 1:1: `export class IntervalTree`.
class IntervalTree {
  IntervalNode root = SENTINEL;
  bool requestNormalizeDelta = false;

  List<IntervalNode> intervalSearch(
      int start,
      int end,
      int filterOwnerId,
      bool filterOutValidation,
      bool filterFontDecorations,
      int cachedVersionId,
      bool onlyMarginDecorations) {
    if (identical(root, SENTINEL)) {
      return <IntervalNode>[];
    }
    return intervalSearchFn(
        this, start, end, filterOwnerId, filterOutValidation, filterFontDecorations, cachedVersionId, onlyMarginDecorations);
  }

  List<IntervalNode> search(int filterOwnerId, bool filterOutValidation,
      bool filterFontDecorations, int cachedVersionId, bool onlyMarginDecorations) {
    if (identical(root, SENTINEL)) {
      return <IntervalNode>[];
    }
    return searchFn(this, filterOwnerId, filterOutValidation, filterFontDecorations, cachedVersionId, onlyMarginDecorations);
  }

  /// Will not set `cachedAbsoluteStart` nor `cachedAbsoluteEnd` on the returned
  /// nodes!
  List<IntervalNode> collectNodesFromOwner(int ownerId) {
    return collectNodesFromOwnerFn(this, ownerId);
  }

  /// Will not set `cachedAbsoluteStart` nor `cachedAbsoluteEnd` on the returned
  /// nodes!
  List<IntervalNode> collectNodesPostOrder() {
    return collectNodesPostOrderFn(this);
  }

  void insert(IntervalNode node) {
    rbTreeInsert(this, node);
    _normalizeDeltaIfNecessary();
  }

  void delete(IntervalNode node) {
    rbTreeDelete(this, node);
    _normalizeDeltaIfNecessary();
  }

  void resolveNode(IntervalNode node, int cachedVersionId) {
    final IntervalNode initialNode = node;
    int delta = 0;
    while (!identical(node, root)) {
      if (identical(node, node.parent.right)) {
        delta += node.parent.delta;
      }
      node = node.parent;
    }

    final int nodeStart = initialNode.start + delta;
    final int nodeEnd = initialNode.end + delta;
    initialNode.setCachedOffsets(nodeStart, nodeEnd, cachedVersionId);
  }

  void acceptReplace(int offset, int length, int textLength, bool forceMoveMarkers) {
    // Our strategy is to remove all directly impacted nodes, and then add them
    // back to the tree.

    // (1) collect all nodes that are intersecting this edit as nodes of interest
    final List<IntervalNode> nodesOfInterest = searchForEditing(this, offset, offset + length);

    // (2) remove all nodes that are intersecting this edit
    for (int i = 0, len = nodesOfInterest.length; i < len; i++) {
      final IntervalNode node = nodesOfInterest[i];
      rbTreeDelete(this, node);
    }
    _normalizeDeltaIfNecessary();

    // (3) edit all tree nodes except the nodes of interest
    noOverlapReplace(this, offset, offset + length, textLength);
    _normalizeDeltaIfNecessary();

    // (4) edit the nodes of interest and insert them back in the tree
    for (int i = 0, len = nodesOfInterest.length; i < len; i++) {
      final IntervalNode node = nodesOfInterest[i];
      node.start = node.cachedAbsoluteStart;
      node.end = node.cachedAbsoluteEnd;
      nodeAcceptEdit(node, offset, (offset + length), textLength, forceMoveMarkers);
      node.maxEnd = node.end;
      rbTreeInsert(this, node);
    }
    _normalizeDeltaIfNecessary();
  }

  List<IntervalNode> getAllInOrder() {
    return searchFn(this, 0, false, false, 0, false);
  }

  void _normalizeDeltaIfNecessary() {
    if (!requestNormalizeDelta) {
      return;
    }
    requestNormalizeDelta = false;
    normalizeDelta(this);
  }
}

//#region Delta Normalization
void normalizeDelta(IntervalTree T) {
  IntervalNode node = T.root;
  int delta = 0;
  while (!identical(node, SENTINEL)) {
    if (!identical(node.left, SENTINEL) && !getNodeIsVisited(node.left)) {
      // go left
      node = node.left;
      continue;
    }

    if (!identical(node.right, SENTINEL) && !getNodeIsVisited(node.right)) {
      // go right
      delta += node.delta;
      node = node.right;
      continue;
    }

    // handle current node
    node.start = delta + node.start;
    node.end = delta + node.end;
    node.delta = 0;
    recomputeMaxEnd(node);

    setNodeIsVisited(node, true);

    // going up from this node
    setNodeIsVisited(node.left, false);
    setNodeIsVisited(node.right, false);
    if (identical(node, node.parent.right)) {
      delta -= node.parent.delta;
    }
    node = node.parent;
  }

  setNodeIsVisited(T.root, false);
}
//#endregion

//#region Editing

/// 1:1: `const enum MarkerMoveSemantics`.
abstract class MarkerMoveSemantics {
  static const int MarkerDefined = 0;
  static const int ForceMove = 1;
  static const int ForceStay = 2;
}

bool adjustMarkerBeforeColumn(int markerOffset,
    bool markerStickToPreviousCharacter, int checkOffset, int moveSemantics) {
  if (markerOffset < checkOffset) {
    return true;
  }
  if (markerOffset > checkOffset) {
    return false;
  }
  if (moveSemantics == MarkerMoveSemantics.ForceMove) {
    return false;
  }
  if (moveSemantics == MarkerMoveSemantics.ForceStay) {
    return true;
  }
  return markerStickToPreviousCharacter;
}

/// This is a lot more complicated than strictly necessary to maintain the same
/// behaviour as when decorations were implemented using two markers.
void nodeAcceptEdit(IntervalNode node, int start, int end, int textLength,
    bool forceMoveMarkers) {
  final int nodeStickiness = getNodeStickiness(node);
  final bool startStickToPreviousCharacter = (nodeStickiness ==
          TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges ||
      nodeStickiness == TrackedRangeStickiness.GrowsOnlyWhenTypingBefore);
  final bool endStickToPreviousCharacter = (nodeStickiness ==
          TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges ||
      nodeStickiness == TrackedRangeStickiness.GrowsOnlyWhenTypingBefore);

  final int deletingCnt = (end - start);
  final int insertingCnt = textLength;
  final int commonLength = math.min(deletingCnt, insertingCnt);

  final int nodeStart = node.start;
  bool startDone = false;

  final int nodeEnd = node.end;
  bool endDone = false;

  if (start <= nodeStart && nodeEnd <= end && getCollapseOnReplaceEdit(node)) {
    // This edit encompasses the entire decoration range
    // and the decoration has asked to become collapsed
    node.start = start;
    startDone = true;
    node.end = start;
    endDone = true;
  }

  {
    final int moveSemantics = forceMoveMarkers
        ? MarkerMoveSemantics.ForceMove
        : (deletingCnt > 0
            ? MarkerMoveSemantics.ForceStay
            : MarkerMoveSemantics.MarkerDefined);
    if (!startDone &&
        adjustMarkerBeforeColumn(
            nodeStart, startStickToPreviousCharacter, start, moveSemantics)) {
      startDone = true;
    }
    if (!endDone &&
        adjustMarkerBeforeColumn(
            nodeEnd, endStickToPreviousCharacter, start, moveSemantics)) {
      endDone = true;
    }
  }

  if (commonLength > 0 && !forceMoveMarkers) {
    final int moveSemantics = (deletingCnt > insertingCnt
        ? MarkerMoveSemantics.ForceStay
        : MarkerMoveSemantics.MarkerDefined);
    if (!startDone &&
        adjustMarkerBeforeColumn(nodeStart, startStickToPreviousCharacter,
            start + commonLength, moveSemantics)) {
      startDone = true;
    }
    if (!endDone &&
        adjustMarkerBeforeColumn(nodeEnd, endStickToPreviousCharacter,
            start + commonLength, moveSemantics)) {
      endDone = true;
    }
  }

  {
    final int moveSemantics = forceMoveMarkers
        ? MarkerMoveSemantics.ForceMove
        : MarkerMoveSemantics.MarkerDefined;
    if (!startDone &&
        adjustMarkerBeforeColumn(
            nodeStart, startStickToPreviousCharacter, end, moveSemantics)) {
      node.start = start + insertingCnt;
      startDone = true;
    }
    if (!endDone &&
        adjustMarkerBeforeColumn(
            nodeEnd, endStickToPreviousCharacter, end, moveSemantics)) {
      node.end = start + insertingCnt;
      endDone = true;
    }
  }

  // Finish
  final int deltaColumn = (insertingCnt - deletingCnt);
  if (!startDone) {
    node.start = math.max(0, nodeStart + deltaColumn);
  }
  if (!endDone) {
    node.end = math.max(0, nodeEnd + deltaColumn);
  }

  if (node.start > node.end) {
    node.end = node.start;
  }
}

List<IntervalNode> searchForEditing(IntervalTree T, int start, int end) {
  // https://en.wikipedia.org/wiki/Interval_tree#Augmented_tree
  // Now, it is known that two intervals A and B overlap only when both
  // A.low <= B.high and A.high >= B.low. When searching the trees for
  // nodes overlapping with a given interval, you can immediately skip:
  //  a) all nodes to the right of nodes whose low value is past the end of the given interval.
  //  b) all nodes that have their maximum 'high' value below the start of the given interval.
  IntervalNode node = T.root;
  int delta = 0;
  int nodeMaxEnd = 0;
  int nodeStart = 0;
  int nodeEnd = 0;
  final List<IntervalNode> result = <IntervalNode>[];
  int resultLen = 0;
  while (!identical(node, SENTINEL)) {
    if (getNodeIsVisited(node)) {
      // going up from this node
      setNodeIsVisited(node.left, false);
      setNodeIsVisited(node.right, false);
      if (identical(node, node.parent.right)) {
        delta -= node.parent.delta;
      }
      node = node.parent;
      continue;
    }

    if (!getNodeIsVisited(node.left)) {
      // first time seeing this node
      nodeMaxEnd = delta + node.maxEnd;
      if (nodeMaxEnd < start) {
        // cover case b) from above
        // there is no need to search this node or its children
        setNodeIsVisited(node, true);
        continue;
      }

      if (!identical(node.left, SENTINEL)) {
        // go left
        node = node.left;
        continue;
      }
    }

    // handle current node
    nodeStart = delta + node.start;
    if (nodeStart > end) {
      // cover case a) from above
      // there is no need to search this node or its right subtree
      setNodeIsVisited(node, true);
      continue;
    }

    nodeEnd = delta + node.end;
    if (nodeEnd >= start) {
      node.setCachedOffsets(nodeStart, nodeEnd, 0);
      result.add(node);
      resultLen++;
    }
    setNodeIsVisited(node, true);

    if (!identical(node.right, SENTINEL) && !getNodeIsVisited(node.right)) {
      // go right
      delta += node.delta;
      node = node.right;
      continue;
    }
  }

  setNodeIsVisited(T.root, false);

  return result;
}

void noOverlapReplace(IntervalTree T, int start, int end, int textLength) {
  // https://en.wikipedia.org/wiki/Interval_tree#Augmented_tree
  // Now, it is known that two intervals A and B overlap only when both
  // A.low <= B.high and A.high >= B.low. When searching the trees for
  // nodes overlapping with a given interval, you can immediately skip:
  //  a) all nodes to the right of nodes whose low value is past the end of the given interval.
  //  b) all nodes that have their maximum 'high' value below the start of the given interval.
  IntervalNode node = T.root;
  int delta = 0;
  int nodeMaxEnd = 0;
  int nodeStart = 0;
  final int editDelta = (textLength - (end - start));
  while (!identical(node, SENTINEL)) {
    if (getNodeIsVisited(node)) {
      // going up from this node
      setNodeIsVisited(node.left, false);
      setNodeIsVisited(node.right, false);
      if (identical(node, node.parent.right)) {
        delta -= node.parent.delta;
      }
      recomputeMaxEnd(node);
      node = node.parent;
      continue;
    }

    if (!getNodeIsVisited(node.left)) {
      // first time seeing this node
      nodeMaxEnd = delta + node.maxEnd;
      if (nodeMaxEnd < start) {
        // cover case b) from above
        // there is no need to search this node or its children
        setNodeIsVisited(node, true);
        continue;
      }

      if (!identical(node.left, SENTINEL)) {
        // go left
        node = node.left;
        continue;
      }
    }

    // handle current node
    nodeStart = delta + node.start;
    if (nodeStart > end) {
      node.start += editDelta;
      node.end += editDelta;
      node.delta += editDelta;
      if (node.delta < Constants.MIN_SAFE_DELTA ||
          node.delta > Constants.MAX_SAFE_DELTA) {
        T.requestNormalizeDelta = true;
      }
      // cover case a) from above
      // there is no need to search this node or its right subtree
      setNodeIsVisited(node, true);
      continue;
    }

    setNodeIsVisited(node, true);

    if (!identical(node.right, SENTINEL) && !getNodeIsVisited(node.right)) {
      // go right
      delta += node.delta;
      node = node.right;
      continue;
    }
  }

  setNodeIsVisited(T.root, false);
}

//#endregion

//#region Searching

List<IntervalNode> collectNodesFromOwnerFn(IntervalTree T, int ownerId) {
  IntervalNode node = T.root;
  final List<IntervalNode> result = <IntervalNode>[];
  int resultLen = 0;
  while (!identical(node, SENTINEL)) {
    if (getNodeIsVisited(node)) {
      // going up from this node
      setNodeIsVisited(node.left, false);
      setNodeIsVisited(node.right, false);
      node = node.parent;
      continue;
    }

    if (!identical(node.left, SENTINEL) && !getNodeIsVisited(node.left)) {
      // go left
      node = node.left;
      continue;
    }

    // handle current node
    if (node.ownerId == ownerId) {
      result.add(node);
      resultLen++;
    }

    setNodeIsVisited(node, true);

    if (!identical(node.right, SENTINEL) && !getNodeIsVisited(node.right)) {
      // go right
      node = node.right;
      continue;
    }
  }

  setNodeIsVisited(T.root, false);

  return result;
}

List<IntervalNode> collectNodesPostOrderFn(IntervalTree T) {
  IntervalNode node = T.root;
  final List<IntervalNode> result = <IntervalNode>[];
  int resultLen = 0;
  while (!identical(node, SENTINEL)) {
    if (getNodeIsVisited(node)) {
      // going up from this node
      setNodeIsVisited(node.left, false);
      setNodeIsVisited(node.right, false);
      node = node.parent;
      continue;
    }

    if (!identical(node.left, SENTINEL) && !getNodeIsVisited(node.left)) {
      // go left
      node = node.left;
      continue;
    }

    if (!identical(node.right, SENTINEL) && !getNodeIsVisited(node.right)) {
      // go right
      node = node.right;
      continue;
    }

    // handle current node
    result.add(node);
    resultLen++;
    setNodeIsVisited(node, true);
  }

  setNodeIsVisited(T.root, false);

  return result;
}

List<IntervalNode> searchFn(IntervalTree T, int filterOwnerId,
    bool filterOutValidation, bool filterFontDecorations, int cachedVersionId,
    bool onlyMarginDecorations) {
  IntervalNode node = T.root;
  int delta = 0;
  int nodeStart = 0;
  int nodeEnd = 0;
  final List<IntervalNode> result = <IntervalNode>[];
  int resultLen = 0;
  while (!identical(node, SENTINEL)) {
    if (getNodeIsVisited(node)) {
      // going up from this node
      setNodeIsVisited(node.left, false);
      setNodeIsVisited(node.right, false);
      if (identical(node, node.parent.right)) {
        delta -= node.parent.delta;
      }
      node = node.parent;
      continue;
    }

    if (!identical(node.left, SENTINEL) && !getNodeIsVisited(node.left)) {
      // go left
      node = node.left;
      continue;
    }

    // handle current node
    nodeStart = delta + node.start;
    nodeEnd = delta + node.end;

    node.setCachedOffsets(nodeStart, nodeEnd, cachedVersionId);

    bool include = true;
    if (filterOwnerId != 0 && node.ownerId != 0 && node.ownerId != filterOwnerId) {
      include = false;
    }
    if (filterOutValidation && getNodeIsForValidation(node)) {
      include = false;
    }
    if (filterFontDecorations && getNodeAffectsFont(node)) {
      include = false;
    }
    if (onlyMarginDecorations && !getNodeIsInGlyphMargin(node)) {
      include = false;
    }

    if (include) {
      result.add(node);
      resultLen++;
    }

    setNodeIsVisited(node, true);

    if (!identical(node.right, SENTINEL) && !getNodeIsVisited(node.right)) {
      // go right
      delta += node.delta;
      node = node.right;
      continue;
    }
  }

  setNodeIsVisited(T.root, false);

  return result;
}

List<IntervalNode> intervalSearchFn(IntervalTree T, int intervalStart,
    int intervalEnd, int filterOwnerId, bool filterOutValidation,
    bool filterFontDecorations, int cachedVersionId, bool onlyMarginDecorations) {
  // https://en.wikipedia.org/wiki/Interval_tree#Augmented_tree
  // Now, it is known that two intervals A and B overlap only when both
  // A.low <= B.high and A.high >= B.low. When searching the trees for
  // nodes overlapping with a given interval, you can immediately skip:
  //  a) all nodes to the right of nodes whose low value is past the end of the given interval.
  //  b) all nodes that have their maximum 'high' value below the start of the given interval.

  IntervalNode node = T.root;
  int delta = 0;
  int nodeMaxEnd = 0;
  int nodeStart = 0;
  int nodeEnd = 0;
  final List<IntervalNode> result = <IntervalNode>[];
  int resultLen = 0;
  while (!identical(node, SENTINEL)) {
    if (getNodeIsVisited(node)) {
      // going up from this node
      setNodeIsVisited(node.left, false);
      setNodeIsVisited(node.right, false);
      if (identical(node, node.parent.right)) {
        delta -= node.parent.delta;
      }
      node = node.parent;
      continue;
    }

    if (!getNodeIsVisited(node.left)) {
      // first time seeing this node
      nodeMaxEnd = delta + node.maxEnd;
      if (nodeMaxEnd < intervalStart) {
        // cover case b) from above
        // there is no need to search this node or its children
        setNodeIsVisited(node, true);
        continue;
      }

      if (!identical(node.left, SENTINEL)) {
        // go left
        node = node.left;
        continue;
      }
    }

    // handle current node
    nodeStart = delta + node.start;
    if (nodeStart > intervalEnd) {
      // cover case a) from above
      // there is no need to search this node or its right subtree
      setNodeIsVisited(node, true);
      continue;
    }

    nodeEnd = delta + node.end;

    if (nodeEnd >= intervalStart) {
      // There is overlap
      node.setCachedOffsets(nodeStart, nodeEnd, cachedVersionId);

      bool include = true;
      if (filterOwnerId != 0 && node.ownerId != 0 && node.ownerId != filterOwnerId) {
        include = false;
      }
      if (filterOutValidation && getNodeIsForValidation(node)) {
        include = false;
      }
      if (filterFontDecorations && getNodeAffectsFont(node)) {
        include = false;
      }
      if (onlyMarginDecorations && !getNodeIsInGlyphMargin(node)) {
        include = false;
      }

      if (include) {
        result.add(node);
        resultLen++;
      }
    }

    setNodeIsVisited(node, true);

    if (!identical(node.right, SENTINEL) && !getNodeIsVisited(node.right)) {
      // go right
      delta += node.delta;
      node = node.right;
      continue;
    }
  }

  setNodeIsVisited(T.root, false);

  return result;
}

//#endregion

//#region Insertion
IntervalNode rbTreeInsert(IntervalTree T, IntervalNode newNode) {
  if (identical(T.root, SENTINEL)) {
    newNode.parent = SENTINEL;
    newNode.left = SENTINEL;
    newNode.right = SENTINEL;
    setNodeColor(newNode, NodeColor.Black);
    T.root = newNode;
    return T.root;
  }

  treeInsert(T, newNode);

  recomputeMaxEndWalkToRoot(newNode.parent);

  // repair tree
  IntervalNode x = newNode;
  while (!identical(x, T.root) && getNodeColor(x.parent) == NodeColor.Red) {
    if (identical(x.parent, x.parent.parent.left)) {
      final IntervalNode y = x.parent.parent.right;

      if (getNodeColor(y) == NodeColor.Red) {
        setNodeColor(x.parent, NodeColor.Black);
        setNodeColor(y, NodeColor.Black);
        setNodeColor(x.parent.parent, NodeColor.Red);
        x = x.parent.parent;
      } else {
        if (identical(x, x.parent.right)) {
          x = x.parent;
          leftRotate(T, x);
        }
        setNodeColor(x.parent, NodeColor.Black);
        setNodeColor(x.parent.parent, NodeColor.Red);
        rightRotate(T, x.parent.parent);
      }
    } else {
      final IntervalNode y = x.parent.parent.left;

      if (getNodeColor(y) == NodeColor.Red) {
        setNodeColor(x.parent, NodeColor.Black);
        setNodeColor(y, NodeColor.Black);
        setNodeColor(x.parent.parent, NodeColor.Red);
        x = x.parent.parent;
      } else {
        if (identical(x, x.parent.left)) {
          x = x.parent;
          rightRotate(T, x);
        }
        setNodeColor(x.parent, NodeColor.Black);
        setNodeColor(x.parent.parent, NodeColor.Red);
        leftRotate(T, x.parent.parent);
      }
    }
  }

  setNodeColor(T.root, NodeColor.Black);

  return newNode;
}

void treeInsert(IntervalTree T, IntervalNode z) {
  int delta = 0;
  IntervalNode x = T.root;
  final int zAbsoluteStart = z.start;
  final int zAbsoluteEnd = z.end;
  while (true) {
    final int cmp = intervalCompare(
        zAbsoluteStart, zAbsoluteEnd, x.start + delta, x.end + delta);
    if (cmp < 0) {
      // this node should be inserted to the left
      // => it is not affected by the node's delta
      if (identical(x.left, SENTINEL)) {
        z.start -= delta;
        z.end -= delta;
        z.maxEnd -= delta;
        x.left = z;
        break;
      } else {
        x = x.left;
      }
    } else {
      // this node should be inserted to the right
      // => it is not affected by the node's delta
      if (identical(x.right, SENTINEL)) {
        z.start -= (delta + x.delta);
        z.end -= (delta + x.delta);
        z.maxEnd -= (delta + x.delta);
        x.right = z;
        break;
      } else {
        delta += x.delta;
        x = x.right;
      }
    }
  }

  z.parent = x;
  z.left = SENTINEL;
  z.right = SENTINEL;
  setNodeColor(z, NodeColor.Red);
}
//#endregion

//#region Deletion
void rbTreeDelete(IntervalTree T, IntervalNode z) {
  IntervalNode x;
  IntervalNode y;

  // RB-DELETE except we don't swap z and y in case c)
  // i.e. we always delete what's pointed at by z.

  if (identical(z.left, SENTINEL)) {
    x = z.right;
    y = z;

    // x's delta is no longer influenced by z's delta
    x.delta += z.delta;
    if (x.delta < Constants.MIN_SAFE_DELTA || x.delta > Constants.MAX_SAFE_DELTA) {
      T.requestNormalizeDelta = true;
    }
    x.start += z.delta;
    x.end += z.delta;
  } else if (identical(z.right, SENTINEL)) {
    x = z.left;
    y = z;
  } else {
    y = leftest(z.right);
    x = y.right;

    // y's delta is no longer influenced by z's delta,
    // but we don't want to walk the entire right-hand-side subtree of x.
    // we therefore maintain z's delta in y, and adjust only x
    x.start += y.delta;
    x.end += y.delta;
    x.delta += y.delta;
    if (x.delta < Constants.MIN_SAFE_DELTA || x.delta > Constants.MAX_SAFE_DELTA) {
      T.requestNormalizeDelta = true;
    }

    y.start += z.delta;
    y.end += z.delta;
    y.delta = z.delta;
    if (y.delta < Constants.MIN_SAFE_DELTA || y.delta > Constants.MAX_SAFE_DELTA) {
      T.requestNormalizeDelta = true;
    }
  }

  if (identical(y, T.root)) {
    T.root = x;
    setNodeColor(x, NodeColor.Black);

    z.detach();
    resetSentinel();
    recomputeMaxEnd(x);
    T.root.parent = SENTINEL;
    return;
  }

  final bool yWasRed = (getNodeColor(y) == NodeColor.Red);

  if (identical(y, y.parent.left)) {
    y.parent.left = x;
  } else {
    y.parent.right = x;
  }

  if (identical(y, z)) {
    x.parent = y.parent;
  } else {
    if (identical(y.parent, z)) {
      x.parent = y;
    } else {
      x.parent = y.parent;
    }

    y.left = z.left;
    y.right = z.right;
    y.parent = z.parent;
    setNodeColor(y, getNodeColor(z));

    if (identical(z, T.root)) {
      T.root = y;
    } else {
      if (identical(z, z.parent.left)) {
        z.parent.left = y;
      } else {
        z.parent.right = y;
      }
    }

    if (!identical(y.left, SENTINEL)) {
      y.left.parent = y;
    }
    if (!identical(y.right, SENTINEL)) {
      y.right.parent = y;
    }
  }

  z.detach();

  if (yWasRed) {
    recomputeMaxEndWalkToRoot(x.parent);
    if (!identical(y, z)) {
      recomputeMaxEndWalkToRoot(y);
      recomputeMaxEndWalkToRoot(y.parent);
    }
    resetSentinel();
    return;
  }

  recomputeMaxEndWalkToRoot(x);
  recomputeMaxEndWalkToRoot(x.parent);
  if (!identical(y, z)) {
    recomputeMaxEndWalkToRoot(y);
    recomputeMaxEndWalkToRoot(y.parent);
  }

  // RB-DELETE-FIXUP
  IntervalNode w;
  while (!identical(x, T.root) && getNodeColor(x) == NodeColor.Black) {
    if (identical(x, x.parent.left)) {
      w = x.parent.right;

      if (getNodeColor(w) == NodeColor.Red) {
        setNodeColor(w, NodeColor.Black);
        setNodeColor(x.parent, NodeColor.Red);
        leftRotate(T, x.parent);
        w = x.parent.right;
      }

      if (getNodeColor(w.left) == NodeColor.Black &&
          getNodeColor(w.right) == NodeColor.Black) {
        setNodeColor(w, NodeColor.Red);
        x = x.parent;
      } else {
        if (getNodeColor(w.right) == NodeColor.Black) {
          setNodeColor(w.left, NodeColor.Black);
          setNodeColor(w, NodeColor.Red);
          rightRotate(T, w);
          w = x.parent.right;
        }

        setNodeColor(w, getNodeColor(x.parent));
        setNodeColor(x.parent, NodeColor.Black);
        setNodeColor(w.right, NodeColor.Black);
        leftRotate(T, x.parent);
        x = T.root;
      }
    } else {
      w = x.parent.left;

      if (getNodeColor(w) == NodeColor.Red) {
        setNodeColor(w, NodeColor.Black);
        setNodeColor(x.parent, NodeColor.Red);
        rightRotate(T, x.parent);
        w = x.parent.left;
      }

      if (getNodeColor(w.left) == NodeColor.Black &&
          getNodeColor(w.right) == NodeColor.Black) {
        setNodeColor(w, NodeColor.Red);
        x = x.parent;
      } else {
        if (getNodeColor(w.left) == NodeColor.Black) {
          setNodeColor(w.right, NodeColor.Black);
          setNodeColor(w, NodeColor.Red);
          leftRotate(T, w);
          w = x.parent.left;
        }

        setNodeColor(w, getNodeColor(x.parent));
        setNodeColor(x.parent, NodeColor.Black);
        setNodeColor(w.left, NodeColor.Black);
        rightRotate(T, x.parent);
        x = T.root;
      }
    }
  }

  setNodeColor(x, NodeColor.Black);
  resetSentinel();
}

IntervalNode leftest(IntervalNode node) {
  while (!identical(node.left, SENTINEL)) {
    node = node.left;
  }
  return node;
}

void resetSentinel() {
  SENTINEL.parent = SENTINEL;
  SENTINEL.delta = 0; // optional
  SENTINEL.start = 0; // optional
  SENTINEL.end = 0; // optional
}
//#endregion

//#region Rotations
void leftRotate(IntervalTree T, IntervalNode x) {
  final IntervalNode y = x.right; // set y.

  y.delta += x.delta; // y's delta is no longer influenced by x's delta
  if (y.delta < Constants.MIN_SAFE_DELTA || y.delta > Constants.MAX_SAFE_DELTA) {
    T.requestNormalizeDelta = true;
  }
  y.start += x.delta;
  y.end += x.delta;

  x.right = y.left; // turn y's left subtree into x's right subtree.
  if (!identical(y.left, SENTINEL)) {
    y.left.parent = x;
  }
  y.parent = x.parent; // link x's parent to y.
  if (identical(x.parent, SENTINEL)) {
    T.root = y;
  } else if (identical(x, x.parent.left)) {
    x.parent.left = y;
  } else {
    x.parent.right = y;
  }

  y.left = x; // put x on y's left.
  x.parent = y;

  recomputeMaxEnd(x);
  recomputeMaxEnd(y);
}

void rightRotate(IntervalTree T, IntervalNode y) {
  final IntervalNode x = y.left;

  y.delta -= x.delta;
  if (y.delta < Constants.MIN_SAFE_DELTA || y.delta > Constants.MAX_SAFE_DELTA) {
    T.requestNormalizeDelta = true;
  }
  y.start -= x.delta;
  y.end -= x.delta;

  y.left = x.right;
  if (!identical(x.right, SENTINEL)) {
    x.right.parent = y;
  }
  x.parent = y.parent;
  if (identical(y.parent, SENTINEL)) {
    T.root = x;
  } else if (identical(y, y.parent.right)) {
    y.parent.right = x;
  } else {
    y.parent.left = x;
  }

  x.right = y;
  y.parent = x;

  recomputeMaxEnd(y);
  recomputeMaxEnd(x);
}
//#endregion

//#region max end computation

int computeMaxEnd(IntervalNode node) {
  int maxEnd = node.end;
  if (!identical(node.left, SENTINEL)) {
    final int leftMaxEnd = node.left.maxEnd;
    if (leftMaxEnd > maxEnd) {
      maxEnd = leftMaxEnd;
    }
  }
  if (!identical(node.right, SENTINEL)) {
    final int rightMaxEnd = node.right.maxEnd + node.delta;
    if (rightMaxEnd > maxEnd) {
      maxEnd = rightMaxEnd;
    }
  }
  return maxEnd;
}

void recomputeMaxEnd(IntervalNode node) {
  node.maxEnd = computeMaxEnd(node);
}

void recomputeMaxEndWalkToRoot(IntervalNode node) {
  while (!identical(node, SENTINEL)) {
    final int maxEnd = computeMaxEnd(node);

    if (node.maxEnd == maxEnd) {
      // no need to go further
      return;
    }

    node.maxEnd = maxEnd;
    node = node.parent;
  }
}

//#endregion

//#region utils
int intervalCompare(int aStart, int aEnd, int bStart, int bEnd) {
  if (aStart == bStart) {
    return aEnd - bEnd;
  }
  return aStart - bStart;
}
//#endregion
