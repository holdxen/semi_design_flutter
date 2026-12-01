// Decoration management on top of [IntervalTree].
//
// Port of the decoration half of vscode `textModel.ts`:
//   * `DecorationsTrees` — the three trees (plain / overview-ruler / injected
//     text), chosen per node by its options.
//   * `deltaDecorations(old, new)` — the two-pointer merge that reuses nodes,
//     deletes leftovers, and creates new ones.
//   * Range reads (`getDecorationRange`, `getLineDecorations`, …).
//
// Kept out of the buffer: decorations need `versionId` and line/offset
// conversion, both of which belong to the model layer assembled in
// `document.dart`.
//
// Dart differences:
//  * `{[id: string]: IntervalNode}` → `Map<String, IntervalNode>`.
//  * The `_onDidChangeDecorations` recording machinery (injected text, line
//    height, font) is dropped: those feed view-layer invalidation that does not
//    exist yet. [onDidChangeDecorations] is a plain listener list.
//  * `_normalizeOptions` is provided by the caller, since options normalisation
//    lives with the options class.

import 'interval_tree.dart';
import 'range.dart';

/// The model surface decorations need.
abstract class DecorationHost {
  int getVersionId();
  int getLineCount();
  int getOffsetAt(int lineNumber, int column);
  Range? getRangeAt(int startOffset, int endOffset);
}

/// 1:1: `class DecorationsTrees`.
///
/// Three interval trees so that "which decorations need the overview ruler" and
/// "which carry injected text" are answered without filtering everything.
class DecorationsTrees {
  /// Decorations that do not show up in the overview ruler.
  final IntervalTree tree0 = IntervalTree();

  /// Decorations that show up in the overview ruler.
  final IntervalTree tree1 = IntervalTree();

  /// Decorations containing injected text.
  final IntervalTree injectedTextTree = IntervalTree();

  /// 1:1: the tree a node belongs to, by its options.
  IntervalTree treeFor(DecorationOptionsLike options, {bool hasInjectedText = false}) {
    if (hasInjectedText) return injectedTextTree;
    return options.overviewRuler != null ? tree1 : tree0;
  }

  /// 1:1: `ensureAllNodesHaveRanges(host)`.
  void ensureAllNodesHaveRanges(DecorationHost host) {
    getAll(host);
  }

  /// 1:1: `getAll(host, ownerId, filterOutValidation, ...)`.
  List<IntervalNode> getAll(
    DecorationHost host, [
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMarginDecorations = false,
    bool filterInjectedTextDecorations = false,
  ]) {
    final int versionId = host.getVersionId();
    final List<IntervalNode> result = <IntervalNode>[];
    for (final IntervalTree tree in <IntervalTree>[
      tree0,
      tree1,
      if (!filterInjectedTextDecorations) injectedTextTree,
    ]) {
      final List<IntervalNode> nodes = tree.search(
          ownerId, filterOutValidation, filterFontDecorations, versionId,
          onlyMarginDecorations);
      for (final IntervalNode node in nodes) {
        _resolveNodeRange(host, node, versionId);
      }
      result.addAll(nodes);
    }
    return result;
  }

  /// 1:1: `getDecorationsInInterval(host, start, end, ...)`.
  List<IntervalNode> getDecorationsInInterval(
    DecorationHost host,
    int startOffset,
    int endOffset, [
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMarginDecorations = false,
  ]) {
    final int versionId = host.getVersionId();
    final List<IntervalNode> result = <IntervalNode>[];
    for (final IntervalTree tree in <IntervalTree>[
      tree0,
      tree1,
      injectedTextTree,
    ]) {
      final List<IntervalNode> nodes = tree.intervalSearch(
          startOffset, endOffset, ownerId, filterOutValidation,
          filterFontDecorations, versionId, onlyMarginDecorations);
      for (final IntervalNode node in nodes) {
        _resolveNodeRange(host, node, versionId);
      }
      result.addAll(nodes);
    }
    return result;
  }

  /// 1:1: `getNodeRange(host, node)` — resolves the node and caches its Range.
  Range getNodeRange(DecorationHost host, IntervalNode node) {
    _resolveNodeRange(host, node, host.getVersionId());
    return node.range!;
  }

  void _resolveNodeRange(
      DecorationHost host, IntervalNode node, int versionId) {
    _treeOf(node).resolveNode(node, versionId);
    if (node.range == null) {
      final Range? range =
          host.getRangeAt(node.cachedAbsoluteStart, node.cachedAbsoluteEnd);
      node.range = range;
    }
  }

  /// The tree a node currently sits in.
  ///
  /// Tracked by insertion: a node is only ever in one tree, so a linear probe on
  /// the three roots keeps this simple (the alternative is a field on the node,
  /// which would deviate from the TS shape).
  IntervalTree _treeOf(IntervalNode node) {
    if (_contains(tree0, node)) return tree0;
    if (_contains(tree1, node)) return tree1;
    return injectedTextTree;
  }

  bool _contains(IntervalTree tree, IntervalNode node) {
    IntervalNode? current = tree.root;
    while (current != null &&
        !identical(current, intervalSentinel) &&
        current.id.isNotEmpty) {
      if (identical(current, node)) return true;
      current = intervalCompare(node.start, node.end, current.start, current.end) < 0
          ? current.left
          : current.right;
      if (identical(current, intervalSentinel)) return false;
    }
    return false;
  }
}

/// The decoration bookkeeping for one document.
///
/// Holds the id → node map and applies the two-pointer merge.
class DecorationManager {
  DecorationManager(this._host);

  final DecorationHost _host;

  /// 1:1: `_decorations: { [decorationId: string]: IntervalNode }`.
  final Map<String, IntervalNode> decorations = <String, IntervalNode>{};

  /// 1:1: `class DecorationsTrees`.
  final DecorationsTrees trees = DecorationsTrees();

  int _lastDecorationId = 0;
  String _instanceId = '0';

  /// Listener for "decorations changed".
  final List<void Function()> _changeListeners = <void Function()>[];

  void addChangeListener(void Function() listener) =>
      _changeListeners.add(listener);

  void _fireChanged() {
    for (final void Function() listener in _changeListeners) {
      listener();
    }
  }

  /// 1:1: `deltaDecorations(oldDecorations, newDecorations, ownerId)`.
  ///
  /// Pairs old ids with new decorations positionally: a reused node is removed,
  /// repositioned, and re-inserted; leftover old ids are deleted; leftover new
  /// decorations get fresh nodes. Returns the ids for the new decorations.
  List<String> deltaDecorations(List<String> oldDecorationsIds,
      List<DecorationSpec> newDecorations, [int ownerId = 0]) {
    if (oldDecorationsIds.isEmpty && newDecorations.isEmpty) {
      return const <String>[];
    }

    final int versionId = _host.getVersionId();
    final int oldLen = oldDecorationsIds.length;
    final int newLen = newDecorations.length;
    int oldIndex = 0;
    int newIndex = 0;
    final List<String> result = List<String>.filled(newLen, '');

    while (oldIndex < oldLen || newIndex < newLen) {
      IntervalNode? node;

      if (oldIndex < oldLen) {
        // (1) take an old node
        while (oldIndex < oldLen) {
          final String decorationId = oldDecorationsIds[oldIndex++];
          node = decorations[decorationId];
          if (node != null) break;
        }

        // (2) remove it from the tree
        final IntervalNode? existing = node;
        if (existing != null) {
          trees.treeFor(existing.options).delete(existing);
        }
      }

      if (newIndex < newLen) {
        // (3) create a node if none was reused
        if (node == null) {
          final int internalId = ++_lastDecorationId;
          final String decorationId = '$_instanceId;$internalId';
          node = IntervalNode(decorationId, 0, 0);
          decorations[decorationId] = node;
        }

        // (4) initialise it
        final DecorationSpec spec = newDecorations[newIndex];
        final Range range = spec.range;
        final int startOffset =
            _host.getOffsetAt(range.startLineNumber, range.startColumn);
        final int endOffset =
            _host.getOffsetAt(range.endLineNumber, range.endColumn);

        node.ownerId = ownerId;
        node.reset(versionId, startOffset, endOffset, range);
        node.setOptions(spec.options);

        trees.treeFor(spec.options, hasInjectedText: spec.hasInjectedText)
            .insert(node);

        result[newIndex] = node.id;
        newIndex++;
      } else {
        // No new decoration left: the old node is simply dropped.
        final IntervalNode? existing = node;
        if (existing != null) {
          decorations.remove(existing.id);
        }
      }
    }

    _fireChanged();
    return result;
  }

  /// 1:1: `getDecorationRange(id)`.
  Range? getDecorationRange(String decorationId) {
    final IntervalNode? node = decorations[decorationId];
    if (node == null) return null;
    return trees.getNodeRange(_host, node);
  }

  /// 1:1: `getDecorationsInRange(range, ownerId, filterOutValidation)`.
  List<IntervalNode> getDecorationsInRange(
      Range range, [int ownerId = 0, bool filterOutValidation = false]) {
    final int startOffset =
        _host.getOffsetAt(range.startLineNumber, range.startColumn);
    final int endOffset =
        _host.getOffsetAt(range.endLineNumber, range.endColumn);
    return trees.getDecorationsInInterval(
        _host, startOffset, endOffset, ownerId, filterOutValidation);
  }

  /// 1:1: `getAllDecorations(ownerId, filterOutValidation)`.
  List<IntervalNode> getAllDecorations(
          [int ownerId = 0, bool filterOutValidation = false]) =>
      trees.getAll(_host, ownerId, filterOutValidation);

  /// 1:1: `_getTrackedRange` / `_setTrackedRange(id, range, stickiness)`.
  ///
  /// A tracked range is a decoration with fixed stickiness and no visuals.
  String? setTrackedRange(
      String? id, Range? newRange, int stickiness) {
    final IntervalNode? node = id != null ? decorations[id] : null;

    if (node == null) {
      if (newRange == null) return null;
      return deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(
          range: newRange,
          options: DecorationOptionsLike(stickiness: stickiness),
        ),
      ]).first;
    }

    final String existingId = id!;
    if (newRange == null) {
      deltaDecorations(<String>[existingId], const <DecorationSpec>[]);
      return null;
    }

    deltaDecorations(<String>[existingId], <DecorationSpec>[
      DecorationSpec(
        range: newRange,
        options: DecorationOptionsLike(stickiness: stickiness),
      ),
    ]);
    return existingId;
  }

  /// 1:1: `removeAllDecorationsWithOwnerId(ownerId)`.
  void removeAllDecorationsWithOwnerId(int ownerId) {
    final List<IntervalNode> nodes = <IntervalNode>[
      ...trees.tree0.collectNodesFromOwner(ownerId),
      ...trees.tree1.collectNodesFromOwner(ownerId),
      ...trees.injectedTextTree.collectNodesFromOwner(ownerId),
    ];

    for (final IntervalNode node in nodes) {
      decorations.remove(node.id);
      trees.treeFor(node.options).delete(node);
    }

    if (nodes.isNotEmpty) _fireChanged();
  }

  /// Applies a text edit to every decoration.
  ///
  /// 1:1: `textModel._doApplyEdits` → `_decorationsTree.acceptReplace` for each
  /// tree. Called by the document after the buffer mutated.
  void acceptReplace(
      int offset, int length, int textLength, bool forceMoveMarkers) {
    trees.tree0.acceptReplace(offset, length, textLength, forceMoveMarkers);
    trees.tree1.acceptReplace(offset, length, textLength, forceMoveMarkers);
    trees.injectedTextTree
        .acceptReplace(offset, length, textLength, forceMoveMarkers);
  }

  /// Releases listener registrations.
  void dispose() => _changeListeners.clear();
}

/// One decoration in a `deltaDecorations` call.
///
/// 1:1: `IModelDeltaDecoration`.
class DecorationSpec {
  const DecorationSpec({
    required this.range,
    required this.options,
    this.hasInjectedText = false,
  });

  final Range range;
  final DecorationOptionsLike options;

  /// Whether the decoration contributes injected text (routes it to the third
  /// tree). The options class does not model injection yet.
  final bool hasInjectedText;
}
