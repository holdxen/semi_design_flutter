// Port of vscode `src/vs/editor/common/model/intervalTree.ts`.
//
// The interval tree behind all decorations: a red-black tree ordered by
// (start, end) whose nodes carry a lazily-applied `delta`, so an edit can shift
// every decoration past the edit point without touching them.
//
// This is the whole file, minus two things that belong to the model layer and
// are not needed to track ranges:
//   * `setOptions`' dependency on `ModelDecorationOptions` is kept via a small
//     [DecorationOptionsLike] carrier.
//   * The model's decoration bookkeeping (`_decorations`, version cache, event
//     emission) lives in the model, not here.
//
// Dart differences:
//  * `metadata` bit-packing is preserved verbatim (one int, six fields).
//  * `parent/left/right` start at [intervalSentinel]; the sentinel is built with
//    a post-construction fixup because Dart cannot self-reference in an
//    initializer.
//  * `null!` node ids become `''`.

import 'range.dart';

/// 1:1: `export const enum ClassName`.
abstract final class DecorationClassName {
  static const String editorHintDecoration = 'squiggly-hint';
  static const String editorInfoDecoration = 'squiggly-info';
  static const String editorWarningDecoration = 'squiggly-warning';
  static const String editorErrorDecoration = 'squiggly-error';
  static const String editorUnnecessaryDecoration = 'squiggly-unnecessary';
  static const String editorUnnecessaryInlineDecoration =
      'squiggly-inline-unnecessary';
  static const String editorDeprecatedInlineDecoration =
      'squiggly-inline-deprecated';
}

/// 1:1: `export const enum NodeColor`.
abstract final class IntervalNodeColor {
  static const int black = 0;
  static const int red = 1;
}

/// 1:1: `enum Constants` — the metadata bit layout.
abstract final class _Constants {
  static const int colorMask = 0x01;
  static const int colorMaskInverse = 0xFE;
  static const int colorOffset = 0;

  static const int isVisitedMask = 0x02;
  static const int isVisitedMaskInverse = 0xFD;
  static const int isVisitedOffset = 1;

  static const int isForValidationMask = 0x04;
  static const int isForValidationMaskInverse = 0xFB;
  static const int isForValidationOffset = 2;

  static const int stickinessMask = 0x18;
  static const int stickinessMaskInverse = 0xE7;
  static const int stickinessOffset = 3;

  static const int collapseOnReplaceEditMask = 0x20;
  static const int collapseOnReplaceEditMaskInverse = 0xDF;
  static const int collapseOnReplaceEditOffset = 5;

  static const int isMarginMask = 0x40;
  static const int isMarginMaskInverse = 0xBF;
  static const int isMarginOffset = 6;

  static const int affectsFontMask = 0x80;
  static const int affectsFontMaskInverse = 0x7F;
  static const int affectsFontOffset = 7;

  static const int minSafeDelta = -(1 << 30);
  static const int maxSafeDelta = 1 << 30;
}

/// 1:1: `TrackedRangeStickiness`.
abstract final class TrackedRangeStickiness {
  static const int alwaysGrowsWhenTypingAtEdges = 0;
  static const int neverGrowsWhenTypingAtEdges = 1;
  static const int growsOnlyWhenTypingBefore = 2;
  static const int growsOnlyWhenTypingAfter = 3;
}

/// Decoration options carrier shared by the interval tree and the model layer.
///
/// 1:1: `ModelDecorationOptions` (`src/vs/editor/common/model/textModel.ts`),
/// kept as a lightweight immutable carrier so the tree does not depend on the
/// whole options class. `setOptions` reads the members that affect metadata
/// (`className`, `glyphMarginClassName`, `stickiness`, `collapseOnReplaceEdit`,
/// `affectsFont`); the model layer additionally reads `overviewRuler`,
/// `minimap`, `lineNumberClassName`, `after`/`before`, `lineHeight`, etc.
///
/// Dart differences: the `overviewRuler` and `minimap` members are typed
/// `Object?` to keep the tree layer free of option subclasses; the model
/// recognises `ModelDecorationOverviewRulerOptions` /
/// `ModelDecorationMinimapOptions` (and treats any other non-null value as
/// "present", which the tree-routing tests rely on).
class DecorationOptionsLike {
  const DecorationOptionsLike({
    this.description = '',
    this.className,
    this.glyphMarginClassName,
    this.stickiness = TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges,
    this.collapseOnReplaceEdit = false,
    this.affectsFont = false,
    this.overviewRuler,
    this.minimap,
    this.lineNumberClassName,
    this.isWholeLine = false,
    this.showIfCollapsed = false,
    this.zIndex = 0,
    this.hoverMessage,
    this.hoverMessageCopyContent,
    this.after,
    this.before,
    this.lineHeight,
    this.fontSize,
    this.fontFamily,
    this.fontWeight,
    this.fontStyle,
  });

  /// 1:1: `description` — debug label for the decoration.
  final String description;

  final String? className;
  final String? glyphMarginClassName;
  final int stickiness;
  final bool collapseOnReplaceEdit;
  final bool affectsFont;

  /// Non-null when the decoration shows in the overview ruler (which routes it
  /// to the second interval tree).
  final Object? overviewRuler;

  /// Non-null when the decoration should be rendered in the minimap.
  final Object? minimap;

  /// 1:1: `lineNumberClassName` — routes line-number visual updates.
  final String? lineNumberClassName;

  /// 1:1: `isWholeLine` — spans the entire line for rendering.
  final bool isWholeLine;

  /// 1:1: `showIfCollapsed` — injected text is kept even on collapsed ranges.
  final bool showIfCollapsed;

  /// 1:1: `zIndex` — decoration stacking order.
  final int zIndex;

  /// 1:1: `hoverMessage` (opaque payload: the port does not model markdown).
  final Object? hoverMessage;

  /// 1:1: `hoverMessageCopyContent`.
  final String? hoverMessageCopyContent;

  /// 1:1: `after` injected text options (opaque; `hasInjectedText` routes the
  /// node to the injected-text tree).
  final Object? after;

  /// 1:1: `before` injected text options.
  final Object? before;

  /// 1:1: `lineHeight` — multiplier for custom line heights.
  final double? lineHeight;

  /// 1:1: `IModelDecorationOptions.fontSize` — the one font property
  /// `ModelDecorationOptions` stores (the others only feed `affectsFont`).
  final String? fontSize;

  /// 1:1: `IModelDecorationOptions.fontFamily` / `fontWeight` / `fontStyle`.
  ///
  /// Upstream's `ModelDecorationOptions` does not retain these three: it reads
  /// them only to decide `affectsFont`. The port keeps them on the carrier so
  /// callers can express them; `_normalizeOptions` computes `affectsFont` from
  /// all four and drops them (see `decorations.dart`).
  final String? fontFamily;
  final String? fontWeight;
  final String? fontStyle;

  /// Whether any of the four font options is set.
  bool get hasFontOptions =>
      (fontSize != null && fontSize!.isNotEmpty) ||
      (fontFamily != null && fontFamily!.isNotEmpty) ||
      (fontWeight != null && fontWeight!.isNotEmpty) ||
      (fontStyle != null && fontStyle!.isNotEmpty);

  /// Whether this decoration contributes injected text.
  bool get hasInjectedText => after != null || before != null;
}

/// 1:1: `export class IntervalNode`.
class IntervalNode {
  IntervalNode(this.id, this.start, this.end)
      : delta = 0,
        maxEnd = end,
        ownerId = 0,
        options = const DecorationOptionsLike(),
        cachedVersionId = 0,
        cachedAbsoluteStart = start,
        cachedAbsoluteEnd = end,
        range = null {
    _setNodeColor(this, IntervalNodeColor.red);
    _setNodeIsForValidation(this, false);
    _setNodeIsInGlyphMargin(this, false);
    _setNodeStickiness(
        this, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges);
    _setCollapseOnReplaceEdit(this, false);
    _setNodeAffectsFont(this, false);
    _setNodeIsVisited(this, false);
  }

  /// Packed colour / visited / validation / stickiness / margin / font bits.
  int metadata = 0;

  /// Links stay null until the node is inserted or becomes the sentinel.
  ///
  /// TS initialises them to `this`; referencing [intervalSentinel] during
  /// construction would recurse while that final is being created.
  IntervalNode? _parent;
  IntervalNode? _left;
  IntervalNode? _right;

  IntervalNode get parent => _parent!;
  set parent(IntervalNode value) => _parent = value;

  IntervalNode get left => _left!;
  set left(IntervalNode value) => _left = value;

  IntervalNode get right => _right!;
  set right(IntervalNode value) => _right = value;

  int start;
  int end;

  /// Lazily-applied shift for the right subtree.
  int delta;

  int maxEnd;

  String id;
  int ownerId;
  DecorationOptionsLike options;

  int cachedVersionId;
  int cachedAbsoluteStart;
  int cachedAbsoluteEnd;
  Range? range;

  /// 1:1: `reset(versionId, start, end, range)`.
  void reset(int versionId, int start, int end, Range? range) {
    this.start = start;
    this.end = end;
    maxEnd = end;
    cachedVersionId = versionId;
    cachedAbsoluteStart = start;
    cachedAbsoluteEnd = end;
    this.range = range;
  }

  /// 1:1: `setOptions(options)`.
  void setOptions(DecorationOptionsLike options) {
    this.options = options;
    final String? className = options.className;
    _setNodeIsForValidation(
      this,
      className == DecorationClassName.editorErrorDecoration ||
          className == DecorationClassName.editorWarningDecoration ||
          className == DecorationClassName.editorInfoDecoration,
    );
    _setNodeIsInGlyphMargin(this, options.glyphMarginClassName != null);
    _setNodeStickiness(this, options.stickiness);
    _setCollapseOnReplaceEdit(this, options.collapseOnReplaceEdit);
    _setNodeAffectsFont(this, options.affectsFont);
  }

  /// 1:1: `setCachedOffsets(absoluteStart, absoluteEnd, cachedVersionId)`.
  void setCachedOffsets(
      int absoluteStart, int absoluteEnd, int cachedVersionId) {
    if (this.cachedVersionId != cachedVersionId) {
      range = null;
    }
    this.cachedVersionId = cachedVersionId;
    cachedAbsoluteStart = absoluteStart;
    cachedAbsoluteEnd = absoluteEnd;
  }

  /// 1:1: `detach()`.
  void detach() {
    parent = intervalSentinel;
    left = intervalSentinel;
    right = intervalSentinel;
  }
}

/// 1:1: `export const SENTINEL`.
final IntervalNode intervalSentinel = _createIntervalSentinel();

IntervalNode _createIntervalSentinel() {
  final IntervalNode node = IntervalNode('', 0, 0);
  node
    .._parent = node
    .._left = node
    .._right = node;
  _setNodeColor(node, IntervalNodeColor.black);
  return node;
}

// ---------------------------------------------------------------------------
// metadata accessors (1:1 with the TS bit twiddling)
// ---------------------------------------------------------------------------

int getNodeColor(IntervalNode node) =>
    (node.metadata & _Constants.colorMask) >> _Constants.colorOffset;

void _setNodeColor(IntervalNode node, int color) {
  node.metadata =
      (node.metadata & _Constants.colorMaskInverse) | (color << _Constants.colorOffset);
}

bool getNodeIsVisited(IntervalNode node) =>
    ((node.metadata & _Constants.isVisitedMask) >>
            _Constants.isVisitedOffset) ==
        1;

void _setNodeIsVisited(IntervalNode node, bool value) {
  node.metadata = (node.metadata & _Constants.isVisitedMaskInverse) |
      ((value ? 1 : 0) << _Constants.isVisitedOffset);
}

bool getNodeIsForValidation(IntervalNode node) =>
    ((node.metadata & _Constants.isForValidationMask) >>
            _Constants.isForValidationOffset) ==
        1;

void _setNodeIsForValidation(IntervalNode node, bool value) {
  node.metadata = (node.metadata & _Constants.isForValidationMaskInverse) |
      ((value ? 1 : 0) << _Constants.isForValidationOffset);
}

bool getNodeIsInGlyphMargin(IntervalNode node) =>
    ((node.metadata & _Constants.isMarginMask) >> _Constants.isMarginOffset) ==
        1;

void _setNodeIsInGlyphMargin(IntervalNode node, bool value) {
  node.metadata = (node.metadata & _Constants.isMarginMaskInverse) |
      ((value ? 1 : 0) << _Constants.isMarginOffset);
}

bool getNodeAffectsFont(IntervalNode node) =>
    ((node.metadata & _Constants.affectsFontMask) >>
            _Constants.affectsFontOffset) ==
        1;

void _setNodeAffectsFont(IntervalNode node, bool value) {
  node.metadata = (node.metadata & _Constants.affectsFontMaskInverse) |
      ((value ? 1 : 0) << _Constants.affectsFontOffset);
}

int getNodeStickiness(IntervalNode node) =>
    (node.metadata & _Constants.stickinessMask) >>
        _Constants.stickinessOffset;

void _setNodeStickiness(IntervalNode node, int stickiness) {
  node.metadata = (node.metadata & _Constants.stickinessMaskInverse) |
      (stickiness << _Constants.stickinessOffset);
}

/// 1:1: `export function setNodeStickiness`.
void setNodeStickiness(IntervalNode node, int stickiness) =>
    _setNodeStickiness(node, stickiness);

bool getCollapseOnReplaceEdit(IntervalNode node) =>
    ((node.metadata & _Constants.collapseOnReplaceEditMask) >>
            _Constants.collapseOnReplaceEditOffset) ==
        1;

void _setCollapseOnReplaceEdit(IntervalNode node, bool value) {
  node.metadata = (node.metadata & _Constants.collapseOnReplaceEditMaskInverse) |
      ((value ? 1 : 0) << _Constants.collapseOnReplaceEditOffset);
}

/// 1:1: `export function recomputeMaxEnd(node)`.
void recomputeMaxEnd(IntervalNode node) {
  int maxEnd = node.end;
  if (!identical(node.left, intervalSentinel) &&
      node.left.maxEnd > maxEnd) {
    maxEnd = node.left.maxEnd;
  }
  if (!identical(node.right, intervalSentinel) &&
      node.right.maxEnd + node.delta > maxEnd) {
    maxEnd = node.right.maxEnd + node.delta;
  }
  node.maxEnd = maxEnd;
}

/// 1:1: `function intervalCompare(aStart, aEnd, bStart, bEnd)`.
int intervalCompare(int aStart, int aEnd, int bStart, int bEnd) {
  if (aStart < bStart) return -1;
  if (aStart > bStart) return 1;
  if (aEnd < bEnd) return -1;
  if (aEnd > bEnd) return 1;
  return 0;
}

/// 1:1: `export class IntervalTree`.
class IntervalTree {
  IntervalNode root = intervalSentinel;
  bool requestNormalizeDelta = false;

  /// 1:1: `intervalSearch(...)`.
  List<IntervalNode> intervalSearch(
    int start,
    int end, [
    int filterOwnerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    int cachedVersionId = 0,
    bool onlyMarginDecorations = false,
  ]) {
    if (identical(root, intervalSentinel)) return <IntervalNode>[];
    return _intervalSearch(this, start, end, filterOwnerId,
        filterOutValidation, filterFontDecorations, cachedVersionId,
        onlyMarginDecorations);
  }

  /// 1:1: `search(...)`.
  List<IntervalNode> search([
    int filterOwnerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    int cachedVersionId = 0,
    bool onlyMarginDecorations = false,
  ]) {
    if (identical(root, intervalSentinel)) return <IntervalNode>[];
    return _search(this, filterOwnerId, filterOutValidation,
        filterFontDecorations, cachedVersionId, onlyMarginDecorations);
  }

  /// 1:1: `collectNodesFromOwner(ownerId)`.
  List<IntervalNode> collectNodesFromOwner(int ownerId) =>
      _collectNodesFromOwner(this, ownerId);

  /// 1:1: `collectNodesPostOrder()`.
  List<IntervalNode> collectNodesPostOrder() =>
      _collectNodesPostOrder(this);

  /// 1:1: `insert(node)`.
  void insert(IntervalNode node) {
    _rbTreeInsert(this, node);
    _normalizeDeltaIfNecessary();
  }

  /// 1:1: `delete(node)`.
  void delete(IntervalNode node) {
    _rbTreeDelete(this, node);
    _normalizeDeltaIfNecessary();
  }

  /// 1:1: `resolveNode(node, cachedVersionId)`.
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

  /// 1:1: `acceptReplace(offset, length, textLength, forceMoveMarkers)`.
  void acceptReplace(
      int offset, int length, int textLength, bool forceMoveMarkers) {
    // (1) collect the nodes intersecting this edit
    final List<IntervalNode> nodesOfInterest =
        _searchForEditing(this, offset, offset + length);

    // (2) remove them from the tree
    for (final IntervalNode node in nodesOfInterest) {
      _rbTreeDelete(this, node);
    }
    _normalizeDeltaIfNecessary();

    // (3) edit every remaining node
    _noOverlapReplace(this, offset, offset + length, textLength);
    _normalizeDeltaIfNecessary();

    // (4) edit the nodes of interest and put them back
    for (final IntervalNode node in nodesOfInterest) {
      node.start = node.cachedAbsoluteStart;
      node.end = node.cachedAbsoluteEnd;
      nodeAcceptEdit(node, offset, offset + length, textLength,
          forceMoveMarkers);
      node.maxEnd = node.end;
      _rbTreeInsert(this, node);
    }
    _normalizeDeltaIfNecessary();
  }

  /// 1:1: `getAllInOrder()`.
  List<IntervalNode> getAllInOrder() => search();

  void _normalizeDeltaIfNecessary() {
    if (!requestNormalizeDelta) return;
    requestNormalizeDelta = false;
    _normalizeDelta(this);
  }
}

/// 1:1: `function normalizeDelta(T)`.
void _normalizeDelta(IntervalTree t) {
  IntervalNode node = t.root;
  int delta = 0;
  while (!identical(node, intervalSentinel)) {
    if (!identical(node.left, intervalSentinel) &&
        !getNodeIsVisited(node.left)) {
      node = node.left;
      continue;
    }

    if (!identical(node.right, intervalSentinel) &&
        !getNodeIsVisited(node.right)) {
      delta += node.delta;
      node = node.right;
      continue;
    }

    node.start = delta + node.start;
    node.end = delta + node.end;
    node.delta = 0;
    recomputeMaxEnd(node);

    _setNodeIsVisited(node, true);

    _setNodeIsVisited(node.left, false);
    _setNodeIsVisited(node.right, false);
    if (identical(node, node.parent.right)) {
      delta -= node.parent.delta;
    }
    node = node.parent;
  }

  _setNodeIsVisited(t.root, false);
}

/// 1:1: the marker-move semantics enum.
abstract final class _MarkerMoveSemantics {
  static const int markerDefined = 0;
  static const int forceMove = 1;
  static const int forceStay = 2;
}

/// 1:1: `adjustMarkerBeforeColumn`.
bool _adjustMarkerBeforeColumn(int markerOffset,
    bool markerStickToPreviousCharacter, int checkOffset, int moveSemantics) {
  if (markerOffset < checkOffset) return true;
  if (markerOffset > checkOffset) return false;
  if (moveSemantics == _MarkerMoveSemantics.forceMove) return false;
  if (moveSemantics == _MarkerMoveSemantics.forceStay) return true;
  return markerStickToPreviousCharacter;
}

/// 1:1: `export function nodeAcceptEdit(node, start, end, textLength, force)`.
void nodeAcceptEdit(IntervalNode node, int start, int end, int textLength,
    bool forceMoveMarkers) {
  final int nodeStickiness = getNodeStickiness(node);
  final bool startStickToPreviousCharacter =
      nodeStickiness == TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges ||
          nodeStickiness == TrackedRangeStickiness.growsOnlyWhenTypingBefore;
  // Upstream `nodeAcceptEdit`: the end marker sticks to the previous character
  // for `NeverGrowsWhenTypingAtEdges` and `GrowsOnlyWhenTypingBefore`; a range
  // only grows at its end edge when the end marker does not stick.
  final bool endStickToPreviousCharacter =
      nodeStickiness == TrackedRangeStickiness.neverGrowsWhenTypingAtEdges ||
          nodeStickiness == TrackedRangeStickiness.growsOnlyWhenTypingBefore;

  final int deletingCnt = end - start;
  final int insertingCnt = textLength;
  final int commonLength =
      deletingCnt > insertingCnt ? insertingCnt : deletingCnt;

  final int nodeStart = node.start;
  final int nodeEnd = node.end;

  bool startDone = false;
  bool endDone = false;

  if (start <= nodeStart &&
      nodeEnd <= end &&
      getCollapseOnReplaceEdit(node)) {
    // This edit encompasses the entire decoration range and the decoration has
    // asked to become collapsed.
    node.start = start;
    startDone = true;
    node.end = start;
    endDone = true;
  }

  {
    // Handle start of range.
    final int moveSemantics = forceMoveMarkers
        ? _MarkerMoveSemantics.forceMove
        : (deletingCnt > 0
            ? _MarkerMoveSemantics.forceStay
            : _MarkerMoveSemantics.markerDefined);
    if (!startDone &&
        _adjustMarkerBeforeColumn(nodeStart, startStickToPreviousCharacter,
            start, moveSemantics)) {
      startDone = true;
    }
    if (!endDone &&
        _adjustMarkerBeforeColumn(nodeEnd, endStickToPreviousCharacter, start,
            moveSemantics)) {
      endDone = true;
    }
  }

  if (commonLength > 0 && !forceMoveMarkers) {
    final int moveSemantics = deletingCnt > insertingCnt
        ? _MarkerMoveSemantics.forceStay
        : _MarkerMoveSemantics.markerDefined;
    if (!startDone &&
        _adjustMarkerBeforeColumn(nodeStart, startStickToPreviousCharacter,
            start + commonLength, moveSemantics)) {
      startDone = true;
    }
    if (!endDone &&
        _adjustMarkerBeforeColumn(nodeEnd, endStickToPreviousCharacter,
            start + commonLength, moveSemantics)) {
      endDone = true;
    }
  }

  {
    final int moveSemantics = forceMoveMarkers
        ? _MarkerMoveSemantics.forceMove
        : _MarkerMoveSemantics.markerDefined;
    if (!startDone &&
        _adjustMarkerBeforeColumn(
            nodeStart, startStickToPreviousCharacter, end, moveSemantics)) {
      node.start = start + insertingCnt;
      startDone = true;
    }
    if (!endDone &&
        _adjustMarkerBeforeColumn(
            nodeEnd, endStickToPreviousCharacter, end, moveSemantics)) {
      node.end = start + insertingCnt;
      endDone = true;
    }
  }

  // Finish
  final int deltaColumn = insertingCnt - deletingCnt;
  if (!startDone) {
    final int v = nodeStart + deltaColumn;
    node.start = v < 0 ? 0 : v;
  }
  if (!endDone) {
    final int v = nodeEnd + deltaColumn;
    node.end = v < 0 ? 0 : v;
  }

  if (node.start > node.end) {
    node.end = node.start;
  }
}

/// 1:1: `function searchForEditing(T, start, end)`.
List<IntervalNode> _searchForEditing(IntervalTree t, int start, int end) {
  IntervalNode node = t.root;
  int delta = 0;
  final List<IntervalNode> result = <IntervalNode>[];
  while (!identical(node, intervalSentinel)) {
    if (getNodeIsVisited(node)) {
      _setNodeIsVisited(node.left, false);
      _setNodeIsVisited(node.right, false);
      if (identical(node, node.parent.right)) {
        delta -= node.parent.delta;
      }
      node = node.parent;
      continue;
    }

    if (!getNodeIsVisited(node.left)) {
      final int nodeMaxEnd = delta + node.maxEnd;
      if (nodeMaxEnd < start) {
        _setNodeIsVisited(node, true);
        continue;
      }

      if (!identical(node.left, intervalSentinel)) {
        node = node.left;
        continue;
      }
    }

    final int nodeStart = delta + node.start;
    if (nodeStart > end) {
      _setNodeIsVisited(node, true);
      continue;
    }

    final int nodeEnd = delta + node.end;
    if (nodeEnd >= start) {
      node.setCachedOffsets(nodeStart, nodeEnd, 0);
      result.add(node);
    }
    _setNodeIsVisited(node, true);

    if (!identical(node.right, intervalSentinel) &&
        !getNodeIsVisited(node.right)) {
      delta += node.delta;
      node = node.right;
      continue;
    }
  }

  _setNodeIsVisited(t.root, false);
  return result;
}

/// 1:1: `function noOverlapReplace(T, start, end, textLength)`.
void _noOverlapReplace(
    IntervalTree t, int start, int end, int textLength) {
  IntervalNode node = t.root;
  int delta = 0;
  final int editDelta = textLength - (end - start);
  while (!identical(node, intervalSentinel)) {
    if (getNodeIsVisited(node)) {
      _setNodeIsVisited(node.left, false);
      _setNodeIsVisited(node.right, false);
      if (identical(node, node.parent.right)) {
        delta -= node.parent.delta;
      }
      recomputeMaxEnd(node);
      node = node.parent;
      continue;
    }

    if (!getNodeIsVisited(node.left)) {
      final int nodeMaxEnd = delta + node.maxEnd;
      if (nodeMaxEnd < start) {
        _setNodeIsVisited(node, true);
        continue;
      }

      if (!identical(node.left, intervalSentinel)) {
        node = node.left;
        continue;
      }
    }

    final int nodeStart = delta + node.start;
    if (nodeStart > end) {
      node.start += editDelta;
      node.end += editDelta;
      node.delta += editDelta;
      if (node.delta < _Constants.minSafeDelta ||
          node.delta > _Constants.maxSafeDelta) {
        t.requestNormalizeDelta = true;
      }
      _setNodeIsVisited(node, true);
      continue;
    }

    _setNodeIsVisited(node, true);

    if (!identical(node.right, intervalSentinel) &&
        !getNodeIsVisited(node.right)) {
      delta += node.delta;
      node = node.right;
      continue;
    }
  }

  _setNodeIsVisited(t.root, false);
}

/// 1:1: `function collectNodesFromOwner(T, ownerId)`.
List<IntervalNode> _collectNodesFromOwner(IntervalTree t, int ownerId) {
  IntervalNode node = t.root;
  final List<IntervalNode> result = <IntervalNode>[];
  while (!identical(node, intervalSentinel)) {
    if (getNodeIsVisited(node)) {
      _setNodeIsVisited(node.left, false);
      _setNodeIsVisited(node.right, false);
      node = node.parent;
      continue;
    }

    if (!identical(node.left, intervalSentinel) &&
        !getNodeIsVisited(node.left)) {
      node = node.left;
      continue;
    }

    if (node.ownerId == ownerId) {
      result.add(node);
    }

    _setNodeIsVisited(node, true);

    if (!identical(node.right, intervalSentinel) &&
        !getNodeIsVisited(node.right)) {
      node = node.right;
      continue;
    }
  }

  _setNodeIsVisited(t.root, false);
  return result;
}

/// 1:1: `function collectNodesPostOrder(T)`.
List<IntervalNode> _collectNodesPostOrder(IntervalTree t) {
  IntervalNode node = t.root;
  final List<IntervalNode> result = <IntervalNode>[];
  while (!identical(node, intervalSentinel)) {
    if (getNodeIsVisited(node)) {
      _setNodeIsVisited(node.left, false);
      _setNodeIsVisited(node.right, false);
      node = node.parent;
      continue;
    }

    if (!identical(node.left, intervalSentinel) &&
        !getNodeIsVisited(node.left)) {
      node = node.left;
      continue;
    }

    if (!identical(node.right, intervalSentinel) &&
        !getNodeIsVisited(node.right)) {
      node = node.right;
      continue;
    }

    result.add(node);

    _setNodeIsVisited(node, true);
  }

  _setNodeIsVisited(t.root, false);
  return result;
}

/// 1:1: `function search(T, ...)`.
List<IntervalNode> _search(
    IntervalTree t,
    int filterOwnerId,
    bool filterOutValidation,
    bool filterFontDecorations,
    int cachedVersionId,
    bool onlyMarginDecorations) {
  IntervalNode node = t.root;
  int delta = 0;
  final List<IntervalNode> result = <IntervalNode>[];
  while (!identical(node, intervalSentinel)) {
    if (getNodeIsVisited(node)) {
      _setNodeIsVisited(node.left, false);
      _setNodeIsVisited(node.right, false);
      if (identical(node, node.parent.right)) {
        delta -= node.parent.delta;
      }
      node = node.parent;
      continue;
    }

    if (!identical(node.left, intervalSentinel) &&
        !getNodeIsVisited(node.left)) {
      node = node.left;
      continue;
    }

    // 1:1 with Upstream: a non-zero `filterOwnerId` only excludes nodes that
    // belong to a *different* non-zero owner; owner-less (0) decorations are
    // treated as global and stay visible in owner-scoped queries.
    if ((filterOwnerId == 0 ||
            node.ownerId == 0 ||
            node.ownerId == filterOwnerId) &&
        (!filterOutValidation || !getNodeIsForValidation(node)) &&
        (!filterFontDecorations || !getNodeAffectsFont(node)) &&
        (!onlyMarginDecorations || getNodeIsInGlyphMargin(node))) {
      final int nodeStart = delta + node.start;
      final int nodeEnd = delta + node.end;
      node.setCachedOffsets(nodeStart, nodeEnd, cachedVersionId);
      result.add(node);
    }

    _setNodeIsVisited(node, true);

    if (!identical(node.right, intervalSentinel) &&
        !getNodeIsVisited(node.right)) {
      delta += node.delta;
      node = node.right;
      continue;
    }
  }

  _setNodeIsVisited(t.root, false);
  return result;
}

/// 1:1: `function intervalSearch(T, intervalStart, intervalEnd, ...)`.
List<IntervalNode> _intervalSearch(
    IntervalTree t,
    int intervalStart,
    int intervalEnd,
    int filterOwnerId,
    bool filterOutValidation,
    bool filterFontDecorations,
    int cachedVersionId,
    bool onlyMarginDecorations) {
  IntervalNode node = t.root;
  int delta = 0;
  final List<IntervalNode> result = <IntervalNode>[];
  while (!identical(node, intervalSentinel)) {
    if (getNodeIsVisited(node)) {
      _setNodeIsVisited(node.left, false);
      _setNodeIsVisited(node.right, false);
      if (identical(node, node.parent.right)) {
        delta -= node.parent.delta;
      }
      node = node.parent;
      continue;
    }

    if (!getNodeIsVisited(node.left)) {
      final int nodeMaxEnd = delta + node.maxEnd;
      if (nodeMaxEnd < intervalStart) {
        _setNodeIsVisited(node, true);
        continue;
      }

      if (!identical(node.left, intervalSentinel)) {
        node = node.left;
        continue;
      }
    }

    final int nodeStart = delta + node.start;
    if (nodeStart > intervalEnd) {
      _setNodeIsVisited(node, true);
      continue;
    }

    final int nodeEnd = delta + node.end;
    if (nodeEnd >= intervalStart &&
        (filterOwnerId == 0 ||
            node.ownerId == 0 ||
            node.ownerId == filterOwnerId) &&
        (!filterOutValidation || !getNodeIsForValidation(node)) &&
        (!filterFontDecorations || !getNodeAffectsFont(node)) &&
        (!onlyMarginDecorations || getNodeIsInGlyphMargin(node))) {
      node.setCachedOffsets(nodeStart, nodeEnd, cachedVersionId);
      result.add(node);
    }

    _setNodeIsVisited(node, true);

    if (!identical(node.right, intervalSentinel) &&
        !getNodeIsVisited(node.right)) {
      delta += node.delta;
      node = node.right;
      continue;
    }
  }

  _setNodeIsVisited(t.root, false);
  return result;
}

// ---------------------------------------------------------------------------
// Red-black tree plumbing
// ---------------------------------------------------------------------------

IntervalNode _rbTreeInsert(IntervalTree t, IntervalNode newNode) {
  if (identical(t.root, intervalSentinel)) {
    newNode.parent = intervalSentinel;
    newNode.left = intervalSentinel;
    newNode.right = intervalSentinel;
    _setNodeColor(newNode, IntervalNodeColor.black);
    t.root = newNode;
    return t.root;
  }

  _treeInsert(t, newNode);

  _recomputeMaxEndWalkToRoot(newNode.parent);

  // repair the tree
  IntervalNode x = newNode;
  while (!identical(x, t.root) &&
      getNodeColor(x.parent) == IntervalNodeColor.red) {
    if (identical(x.parent, x.parent.parent.left)) {
      final IntervalNode y = x.parent.parent.right;

      if (getNodeColor(y) == IntervalNodeColor.red) {
        _setNodeColor(x.parent, IntervalNodeColor.black);
        _setNodeColor(y, IntervalNodeColor.black);
        _setNodeColor(x.parent.parent, IntervalNodeColor.red);
        x = x.parent.parent;
      } else {
        if (identical(x, x.parent.right)) {
          x = x.parent;
          _leftRotate(t, x);
        }
        _setNodeColor(x.parent, IntervalNodeColor.black);
        _setNodeColor(x.parent.parent, IntervalNodeColor.red);
        _rightRotate(t, x.parent.parent);
      }
    } else {
      final IntervalNode y = x.parent.parent.left;

      if (getNodeColor(y) == IntervalNodeColor.red) {
        _setNodeColor(x.parent, IntervalNodeColor.black);
        _setNodeColor(y, IntervalNodeColor.black);
        _setNodeColor(x.parent.parent, IntervalNodeColor.red);
        x = x.parent.parent;
      } else {
        if (identical(x, x.parent.left)) {
          x = x.parent;
          _rightRotate(t, x);
        }
        _setNodeColor(x.parent, IntervalNodeColor.black);
        _setNodeColor(x.parent.parent, IntervalNodeColor.red);
        _leftRotate(t, x.parent.parent);
      }
    }
  }

  _setNodeColor(t.root, IntervalNodeColor.black);
  return newNode;
}

void _treeInsert(IntervalTree t, IntervalNode z) {
  int delta = 0;
  IntervalNode x = t.root;
  final int zAbsoluteStart = z.start;
  final int zAbsoluteEnd = z.end;
  while (true) {
    final int cmp = intervalCompare(
        zAbsoluteStart, zAbsoluteEnd, x.start + delta, x.end + delta);
    if (cmp < 0) {
      // Insert to the left: not affected by this node's delta.
      if (identical(x.left, intervalSentinel)) {
        z.start -= delta;
        z.end -= delta;
        z.maxEnd -= delta;
        x.left = z;
        break;
      } else {
        x = x.left;
      }
    } else {
      // Insert to the right: not affected by delta + x.delta.
      if (identical(x.right, intervalSentinel)) {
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
  z.left = intervalSentinel;
  z.right = intervalSentinel;
  _setNodeColor(z, IntervalNodeColor.red);
}

void _rbTreeDelete(IntervalTree t, IntervalNode z) {
  IntervalNode x;
  IntervalNode y;

  // RB-DELETE, except we do not swap z and y in case c): we always delete what
  // z points at.

  if (identical(z.left, intervalSentinel)) {
    x = z.right;
    y = z;

    // x's delta is no longer influenced by z's delta.
    x.delta += z.delta;
    if (x.delta < _Constants.minSafeDelta ||
        x.delta > _Constants.maxSafeDelta) {
      t.requestNormalizeDelta = true;
    }
    x.start += z.delta;
    x.end += z.delta;
  } else if (identical(z.right, intervalSentinel)) {
    x = z.left;
    y = z;
  } else {
    y = _leftest(z.right);
    x = y.right;

    // y's delta is no longer influenced by z's delta, but walking x's whole
    // right subtree is unnecessary: keep z's delta in y and adjust only x.
    x.start += y.delta;
    x.end += y.delta;
    x.delta += y.delta;
    if (x.delta < _Constants.minSafeDelta ||
        x.delta > _Constants.maxSafeDelta) {
      t.requestNormalizeDelta = true;
    }

    y.start += z.delta;
    y.end += z.delta;
    y.delta = z.delta;
    if (y.delta < _Constants.minSafeDelta ||
        y.delta > _Constants.maxSafeDelta) {
      t.requestNormalizeDelta = true;
    }
  }

  if (identical(y, t.root)) {
    t.root = x;
    _setNodeColor(x, IntervalNodeColor.black);

    z.detach();
    _resetIntervalSentinel();
    recomputeMaxEnd(x);
    t.root.parent = intervalSentinel;
    return;
  }

  final bool yWasRed = getNodeColor(y) == IntervalNodeColor.red;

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
    _setNodeColor(y, getNodeColor(z));

    if (identical(z, t.root)) {
      t.root = y;
    } else {
      if (identical(z, z.parent.left)) {
        z.parent.left = y;
      } else {
        z.parent.right = y;
      }
    }

    if (!identical(y.left, intervalSentinel)) {
      y.left.parent = y;
    }
    if (!identical(y.right, intervalSentinel)) {
      y.right.parent = y;
    }
  }

  z.detach();

  if (yWasRed) {
    _recomputeMaxEndWalkToRoot(x.parent);
    if (!identical(y, z)) {
      _recomputeMaxEndWalkToRoot(y);
      _recomputeMaxEndWalkToRoot(y.parent);
    }
    _resetIntervalSentinel();
    return;
  }

  _recomputeMaxEndWalkToRoot(x);
  _recomputeMaxEndWalkToRoot(x.parent);
  if (!identical(y, z)) {
    _recomputeMaxEndWalkToRoot(y);
    _recomputeMaxEndWalkToRoot(y.parent);
  }

  // RB-DELETE-FIXUP
  IntervalNode w;
  while (!identical(x, t.root) &&
      getNodeColor(x) == IntervalNodeColor.black) {
    if (identical(x, x.parent.left)) {
      w = x.parent.right;

      if (getNodeColor(w) == IntervalNodeColor.red) {
        _setNodeColor(w, IntervalNodeColor.black);
        _setNodeColor(x.parent, IntervalNodeColor.red);
        _leftRotate(t, x.parent);
        w = x.parent.right;
      }

      if (getNodeColor(w.left) == IntervalNodeColor.black &&
          getNodeColor(w.right) == IntervalNodeColor.black) {
        _setNodeColor(w, IntervalNodeColor.red);
        x = x.parent;
      } else {
        if (getNodeColor(w.right) == IntervalNodeColor.black) {
          _setNodeColor(w.left, IntervalNodeColor.black);
          _setNodeColor(w, IntervalNodeColor.red);
          _rightRotate(t, w);
          w = x.parent.right;
        }

        _setNodeColor(w, getNodeColor(x.parent));
        _setNodeColor(x.parent, IntervalNodeColor.black);
        _setNodeColor(w.right, IntervalNodeColor.black);
        _leftRotate(t, x.parent);
        x = t.root;
      }
    } else {
      w = x.parent.left;

      if (getNodeColor(w) == IntervalNodeColor.red) {
        _setNodeColor(w, IntervalNodeColor.black);
        _setNodeColor(x.parent, IntervalNodeColor.red);
        _rightRotate(t, x.parent);
        w = x.parent.left;
      }

      if (getNodeColor(w.left) == IntervalNodeColor.black &&
          getNodeColor(w.right) == IntervalNodeColor.black) {
        _setNodeColor(w, IntervalNodeColor.red);
        x = x.parent;
      } else {
        if (getNodeColor(w.left) == IntervalNodeColor.black) {
          _setNodeColor(w.right, IntervalNodeColor.black);
          _setNodeColor(w, IntervalNodeColor.red);
          _leftRotate(t, w);
          w = x.parent.left;
        }

        _setNodeColor(w, getNodeColor(x.parent));
        _setNodeColor(x.parent, IntervalNodeColor.black);
        _setNodeColor(w.left, IntervalNodeColor.black);
        _rightRotate(t, x.parent);
        x = t.root;
      }
    }
  }

  _setNodeColor(x, IntervalNodeColor.black);
  _resetIntervalSentinel();
}

void _resetIntervalSentinel() {
  intervalSentinel.parent = intervalSentinel;
  intervalSentinel.delta = 0;
  intervalSentinel.start = 0;
  intervalSentinel.end = 0;
}

IntervalNode _leftest(IntervalNode node) {
  while (!identical(node.left, intervalSentinel)) {
    node = node.left;
  }
  return node;
}

void _leftRotate(IntervalTree t, IntervalNode x) {
  final IntervalNode y = x.right; // set y.

  // y's delta is no longer influenced by x's delta.
  y.delta += x.delta;
  if (y.delta < _Constants.minSafeDelta ||
      y.delta > _Constants.maxSafeDelta) {
    t.requestNormalizeDelta = true;
  }
  y.start += x.delta;
  y.end += x.delta;

  x.right = y.left; // turn y's left subtree into x's right subtree.
  if (!identical(y.left, intervalSentinel)) {
    y.left.parent = x;
  }
  y.parent = x.parent; // link x's parent to y.
  if (identical(x.parent, intervalSentinel)) {
    t.root = y;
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

void _rightRotate(IntervalTree t, IntervalNode y) {
  final IntervalNode x = y.left;

  y.delta -= x.delta;
  if (y.delta < _Constants.minSafeDelta ||
      y.delta > _Constants.maxSafeDelta) {
    t.requestNormalizeDelta = true;
  }
  y.start -= x.delta;
  y.end -= x.delta;

  y.left = x.right;
  if (!identical(x.right, intervalSentinel)) {
    x.right.parent = y;
  }
  x.parent = y.parent;
  if (identical(y.parent, intervalSentinel)) {
    t.root = x;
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

int _maxEndOf(IntervalNode node) =>
    identical(node, intervalSentinel) ? 0 : node.maxEnd;

int _max3(int a, int b, int c) {
  int m = a > b ? a : b;
  return m > c ? m : c;
}

void _recomputeMaxEndWalkToRoot(IntervalNode node) {
  while (!identical(node, intervalSentinel)) {
    // Upstream `computeMaxEnd(node)` starts from `node.end`; using `node.start`
    // under-reports the subtree maximum and makes `intervalSearch` /
    // `_searchForEditing` prune nodes that actually intersect the query.
    final int maxEnd =
        _max3(node.end, _maxEndOf(node.left), _maxEndOf(node.right) + node.delta);
    if (node.maxEnd == maxEnd) break;
    node.maxEnd = maxEnd;
    node = node.parent;
  }
}
