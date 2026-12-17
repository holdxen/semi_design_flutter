// Decoration management on top of [IntervalTree].
//
// Port of the decoration half of vscode `textModel.ts`:
//   * `DecorationsTrees` — the three trees (plain / overview-ruler / injected
//     text), chosen per node by its options.
//   * `deltaDecorations(old, new)` — the two-pointer merge that reuses nodes,
//     deletes leftovers, and creates new ones.
//   * `changeDecorations(callback, ownerId)` — the batched accessor whose
//     mutations emit one deferred `onDidChangeDecorations` event.
//   * `getAllDecorations` / `getLineDecorations` / `getDecorationsInRange` /
//     `getDecorationOptions` / `getOverviewRulerDecorations` /
//     `getInjectedTextDecorations` / `getAllMarginDecorations` — the model
//     decoration reads, returning [ModelDecoration] values (`id`, `ownerId`,
//     `range`, `options`).
//
// Kept out of the buffer: decorations need `versionId` and line/offset
// conversion, both of which belong to the model layer assembled in
// `document.dart`.
//
// Dart differences:
//  * `{[id: string]: IntervalNode}` → `Map<String, IntervalNode>`.
//  * The `_onDidChangeDecorations` affected-line bookkeeping (injected text,
//    line height, font invalidation) is not modelled; [ModelDecorationsChangedEvent]
//    carries the four booleans Upstream's public event exposes
//    (`affectsMinimap`, `affectsOverviewRuler`, `affectsGlyphMargin`,
//    `affectsLineNumber`).
//  * `invalidFunc` after a `changeDecorations` callback returns becomes a
//    `StateError` on the accessor.
//  * `_normalizeOptions` is the caller's [DecorationOptionsLike] (the carrier
//    already applies Upstream's defaults).

import '../../logging/semi_logger.dart';
import 'interval_tree.dart';
import 'range.dart';

/// 1:1: `export enum OverviewRulerLane`.
abstract final class OverviewRulerLane {
  static const int left = 1;
  static const int center = 2;
  static const int right = 4;
  static const int full = 7;
}

/// 1:1: `export enum MinimapPosition`.
abstract final class MinimapPosition {
  static const int inline = 1;
  static const int gutter = 2;
}

/// 1:1: `IModelDecorationOverviewRulerOptions` (colour fields kept opaque-safe).
class ModelDecorationOverviewRulerOptions {
  const ModelDecorationOverviewRulerOptions({
    this.color = '',
    this.darkColor = '',
    this.position = OverviewRulerLane.center,
  });

  final String color;
  final String darkColor;
  final int position;
}

/// 1:1: `IModelDecorationMinimapOptions`.
class ModelDecorationMinimapOptions {
  const ModelDecorationMinimapOptions({
    required this.position,
    this.sectionHeaderStyle,
    this.sectionHeaderText,
  });

  final int position;
  final int? sectionHeaderStyle;
  final String? sectionHeaderText;
}

/// 1:1: `ModelDecorationInjectedTextOptions`.
///
/// `DecorationOptionsLike.after` / `.before` accept either this class or an
/// option map (`{'content': 'x', ...}`); [from] normalises the map the way
/// Upstream's `ModelDecorationInjectedTextOptions.from` does (notably
/// `widthInEm` is kept only when it is a finite, non-negative number).
class ModelDecorationInjectedTextOptions {
  const ModelDecorationInjectedTextOptions({
    this.content = '',
    this.inlineClassName,
    this.inlineClassNameAffectsLetterSpacing = false,
    this.widthInEm,
    this.attachedData,
    this.cursorStops,
    this.tokens,
  });

  factory ModelDecorationInjectedTextOptions.from(Object? options) {
    if (options is ModelDecorationInjectedTextOptions) return options;
    if (options is Map) {
      final Object? rawWidth = options['widthInEm'];
      double? widthInEm;
      if (rawWidth is num && rawWidth.isFinite && rawWidth >= 0) {
        widthInEm = rawWidth.toDouble();
      }
      return ModelDecorationInjectedTextOptions(
        content: (options['content'] as String?) ?? '',
        inlineClassName: options['inlineClassName'] as String?,
        inlineClassNameAffectsLetterSpacing:
            options['inlineClassNameAffectsLetterSpacing'] == true,
        widthInEm: widthInEm,
        attachedData: options['attachedData'],
        cursorStops: options['cursorStops'],
        tokens: options['tokens'],
      );
    }
    return const ModelDecorationInjectedTextOptions();
  }

  final String content;
  final String? inlineClassName;
  final bool inlineClassNameAffectsLetterSpacing;
  final double? widthInEm;
  final Object? attachedData;
  final Object? cursorStops;
  final Object? tokens;
}

/// 1:1: `IModelDecoration` — one decoration as the model exposes it.
///
/// [range] is resolved against the current model; [options] is the normalized
/// [DecorationOptionsLike] the decoration was created or updated with.
class ModelDecoration {
  const ModelDecoration({
    required this.id,
    required this.ownerId,
    required this.range,
    required this.options,
  });

  /// Resolves a tree node (whose range must already be resolved).
  factory ModelDecoration.fromNode(IntervalNode node) => ModelDecoration(
        id: node.id,
        ownerId: node.ownerId,
        range: node.range!,
        options: node.options,
      );

  final String id;
  final int ownerId;
  final Range range;
  final DecorationOptionsLike options;

  @override
  String toString() =>
      'ModelDecoration($id, owner $ownerId, $range, ${options.description})';
}

/// 1:1: `IModelDecorationsChangedEvent`.
class ModelDecorationsChangedEvent {
  const ModelDecorationsChangedEvent({
    this.affectsMinimap = false,
    this.affectsOverviewRuler = false,
    this.affectsGlyphMargin = false,
    this.affectsLineNumber = false,
  });

  final bool affectsMinimap;
  final bool affectsOverviewRuler;
  final bool affectsGlyphMargin;
  final bool affectsLineNumber;

  @override
  String toString() => 'ModelDecorationsChangedEvent('
      'minimap: $affectsMinimap, overviewRuler: $affectsOverviewRuler, '
      'glyphMargin: $affectsGlyphMargin, lineNumber: $affectsLineNumber)';
}

/// The model surface decorations need.
abstract class DecorationHost {
  int getVersionId();
  int getLineCount();
  int getLineMaxColumn(int lineNumber);
  int getOffsetAt(int lineNumber, int column);
  Range? getRangeAt(int startOffset, int endOffset);

  /// 1:1: `_validateRangeRelaxedNoAllocations` — clamps a decoration range to
  /// the document without surrogate-pair expansion. Hosts that only see
  /// in-bounds ranges can rely on this default.
  Range validateRangeRelaxed(IRange range) => range is Range
      ? range
      : Range(range.startLineNumber, range.startColumn,
          range.endLineNumber, range.endColumn);
}

Range _toRange(IRange range) => range is Range
    ? range
    : Range(range.startLineNumber, range.startColumn, range.endLineNumber,
        range.endColumn);

/// 1:1: `LINE_HEIGHT_CEILING` in `textModel.ts`.
const double _lineHeightCeiling = 300;

/// 1:1: `_normalizeOptions(options)` — `ModelDecorationOptions` normalisation.
///
/// Mirrors the parts of `ModelDecorationOptions`'s constructor that the model
/// surface observes:
///  * `after` / `before` are normalised to [ModelDecorationInjectedTextOptions];
///  * `affectsFont` is derived from `fontSize` / `fontFamily` / `fontWeight` /
///    `fontStyle` (an explicit `affectsFont: true` is not honoured upstream);
///  * only `fontSize` survives on the options object — upstream's
///    `ModelDecorationOptions` drops `fontFamily` / `fontWeight` / `fontStyle`
///    after using them for `affectsFont`;
///  * `lineHeight` uses upstream's truthiness + ceiling: `0`/null become `null`
///    and values above 300 clamp to 300.
///
/// When the incoming options already have this normal form the same instance is
/// returned, so hot paths do not allocate.
DecorationOptionsLike _normalizeOptions(DecorationOptionsLike options) {
  final Object? after = options.after;
  final Object? before = options.before;
  final bool injectedAlreadyNormalized = (after == null ||
          after is ModelDecorationInjectedTextOptions) &&
      (before == null || before is ModelDecorationInjectedTextOptions);
  final bool affectsFont = options.hasFontOptions;
  final double? rawLineHeight = options.lineHeight;
  final double? lineHeight = rawLineHeight == null || rawLineHeight == 0
      ? null
      : (rawLineHeight > _lineHeightCeiling
          ? _lineHeightCeiling
          : rawLineHeight);
  final String? fontSize =
      options.fontSize == null || options.fontSize!.isEmpty
          ? null
          : options.fontSize;
  if (injectedAlreadyNormalized &&
      affectsFont == options.affectsFont &&
      lineHeight == options.lineHeight &&
      fontSize == options.fontSize &&
      options.fontFamily == null &&
      options.fontWeight == null &&
      options.fontStyle == null) {
    return options;
  }
  return DecorationOptionsLike(
    description: options.description,
    className: options.className,
    glyphMarginClassName: options.glyphMarginClassName,
    stickiness: options.stickiness,
    collapseOnReplaceEdit: options.collapseOnReplaceEdit,
    affectsFont: affectsFont,
    overviewRuler: options.overviewRuler,
    minimap: options.minimap,
    lineNumberClassName: options.lineNumberClassName,
    isWholeLine: options.isWholeLine,
    showIfCollapsed: options.showIfCollapsed,
    zIndex: options.zIndex,
    hoverMessage: options.hoverMessage,
    hoverMessageCopyContent: options.hoverMessageCopyContent,
    after: after == null
        ? null
        : ModelDecorationInjectedTextOptions.from(after),
    before: before == null
        ? null
        : ModelDecorationInjectedTextOptions.from(before),
    lineHeight: lineHeight,
    fontSize: fontSize,
  );
}

bool _hasOverviewRulerColor(Object? overviewRuler) {
  if (overviewRuler == null) return false;
  if (overviewRuler is ModelDecorationOverviewRulerOptions) {
    return overviewRuler.color.isNotEmpty || overviewRuler.darkColor.isNotEmpty;
  }
  // Keep the `DecorationOptionsLike(overviewRuler: 'marker')` test shape
  // working: any non-null opaque value counts as "has a colour".
  return true;
}

bool _hasMinimapPosition(Object? minimap) {
  if (minimap == null) return false;
  if (minimap is ModelDecorationMinimapOptions) return minimap.position != 0;
  return true;
}

IntervalTree _treeForOptions(DecorationsTrees trees, DecorationOptionsLike options) =>
    trees.treeFor(options, hasInjectedText: options.hasInjectedText);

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

  /// 1:1: `getAll(host, ownerId, filterOutValidation, filterFontDecorations,
  /// overviewRulerOnly, onlyMarginDecorations)`.
  List<IntervalNode> getAll(
    DecorationHost host, [
    int ownerId = 0,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool filterInjectedTextDecorations = false,
    bool onlyMarginDecorations = false,
    bool overviewRulerOnly = false,
  ]) {
    final int versionId = host.getVersionId();
    final List<IntervalNode> result = <IntervalNode>[];
    for (final IntervalTree tree in <IntervalTree>[
      if (overviewRulerOnly)
        tree1
      else ...<IntervalTree>[
        tree0,
        tree1,
        if (!filterInjectedTextDecorations) injectedTextTree,
      ],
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

  /// 1:1: `getAllInjectedText(host, ownerId)` — injected-text decorations whose
  /// range is non-empty or which opt in to showing when collapsed.
  List<IntervalNode> getAllInjectedText(DecorationHost host,
      [int ownerId = 0]) {
    final int versionId = host.getVersionId();
    final List<IntervalNode> nodes =
        injectedTextTree.search(ownerId, false, false, versionId, false);
    for (final IntervalNode node in nodes) {
      _resolveNodeRange(host, node, versionId);
    }
    return nodes
        .where((IntervalNode node) =>
            node.options.showIfCollapsed || !node.range!.isEmptyRange())
        .toList();
  }

  /// 1:1: `getInjectedTextInInterval(host, start, end, ownerId)`.
  List<IntervalNode> getInjectedTextInInterval(
      DecorationHost host, int startOffset, int endOffset,
      [int ownerId = 0]) {
    final int versionId = host.getVersionId();
    final List<IntervalNode> nodes = injectedTextTree.intervalSearch(
        startOffset, endOffset, ownerId, false, false, versionId, false);
    for (final IntervalNode node in nodes) {
      _resolveNodeRange(host, node, versionId);
    }
    return nodes
        .where((IntervalNode node) =>
            node.options.showIfCollapsed || !node.range!.isEmptyRange())
        .toList();
  }

  /// 1:1: `getFontDecorationsInInterval(host, start, end, filterOwnerId)`.
  ///
  /// Upstream searches only the plain tree (`tree0`) and then filters
  /// `affectsFont`, so a font decoration carrying an overview-ruler colour or
  /// injected text is not returned here (it lives in `tree1` /
  /// `injectedTextTree`). The port keeps that quirk for parity.
  List<ModelDecoration> getFontDecorationsInInterval(
      DecorationHost host, int startOffset, int endOffset,
      [int ownerId = 0]) {
    final int versionId = host.getVersionId();
    final List<IntervalNode> nodes = tree0.intervalSearch(
        startOffset, endOffset, ownerId, false, false, versionId, false);
    for (final IntervalNode node in nodes) {
      _resolveNodeRange(host, node, versionId);
    }
    final List<ModelDecoration> result = <ModelDecoration>[];
    for (final IntervalNode node in nodes) {
      if (node.options.affectsFont) {
        result.add(ModelDecoration.fromNode(node));
      }
    }
    return result;
  }

  /// 1:1: `getAllCustomLineHeights(host, filterOwnerId)`.
  ///
  /// Searches all three trees and keeps decorations whose normalized
  /// `lineHeight` is a number (upstream: `typeof lineHeight === 'number'`).
  List<ModelDecoration> getAllCustomLineHeights(DecorationHost host,
      [int ownerId = 0]) {
    final int versionId = host.getVersionId();
    final List<IntervalNode> nodes = <IntervalNode>[];
    for (final IntervalTree tree in <IntervalTree>[
      tree0,
      tree1,
      injectedTextTree,
    ]) {
      final List<IntervalNode> found =
          tree.search(ownerId, false, false, versionId, false);
      for (final IntervalNode node in found) {
        _resolveNodeRange(host, node, versionId);
      }
      nodes.addAll(found);
    }
    return nodes
        .where((IntervalNode node) => node.options.lineHeight != null)
        .map(ModelDecoration.fromNode)
        .toList();
  }

  /// 1:1: `getCustomLineHeightsInInterval(host, start, end, filterOwnerId)`.
  List<ModelDecoration> getCustomLineHeightsInInterval(
      DecorationHost host, int startOffset, int endOffset,
      [int ownerId = 0]) {
    final int versionId = host.getVersionId();
    final List<IntervalNode> nodes = <IntervalNode>[];
    for (final IntervalTree tree in <IntervalTree>[
      tree0,
      tree1,
      injectedTextTree,
    ]) {
      final List<IntervalNode> found = tree.intervalSearch(
          startOffset, endOffset, ownerId, false, false, versionId, false);
      for (final IntervalNode node in found) {
        _resolveNodeRange(host, node, versionId);
      }
      nodes.addAll(found);
    }
    return nodes
        .where((IntervalNode node) => node.options.lineHeight != null)
        .map(ModelDecoration.fromNode)
        .toList();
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

  /// All nodes in every tree, in post-order (children before parents), with
  /// their absolute offsets resolved.
  ///
  /// Used by [applyEOLChange] and by [DecorationManager.getAllDecorations]
  /// callers that want a stable traversal.
  List<IntervalNode> collectNodesPostOrder() => <IntervalNode>[
        ...tree0.collectNodesPostOrder(),
        ...tree1.collectNodesPostOrder(),
        ...injectedTextTree.collectNodesPostOrder(),
      ];

  /// 1:1: `_onAfterEOLChange` — the line/column range of every decoration stays
  /// valid across an EOL change, but its absolute offsets do not: recompute
  /// them against the buffer's new EOL and refresh the version cache.
  ///
  /// Callers must call [ensureAllNodesHaveRanges] *before* changing the
  /// buffer's EOL so every node has a resolved range to map back from.
  void applyEOLChange(DecorationHost host, int versionId) {
    final List<IntervalNode> allNodes = collectNodesPostOrder();
    for (final IntervalNode node in allNodes) {
      Range? range = node.range;
      if (range == null) {
        _resolveNodeRange(host, node, host.getVersionId());
        range = node.range;
      }
      if (range == null) continue;
      final int delta = node.cachedAbsoluteStart - node.start;
      final int startOffset =
          host.getOffsetAt(range.startLineNumber, range.startColumn);
      final int endOffset =
          host.getOffsetAt(range.endLineNumber, range.endColumn);

      node.cachedAbsoluteStart = startOffset;
      node.cachedAbsoluteEnd = endOffset;
      node.cachedVersionId = versionId;

      node.start = startOffset - delta;
      node.end = endOffset - delta;

      recomputeMaxEnd(node);
    }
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
  final String _instanceId = '0';

  /// Legacy "decorations changed" listeners (no event payload).
  final List<void Function()> _changeListeners = <void Function()>[];

  /// Event-shaped listeners, 1:1 with `onDidChangeDecorations`.
  final List<void Function(ModelDecorationsChangedEvent)> _eventListeners =
      <void Function(ModelDecorationsChangedEvent)>[];

  // Deferred emission state (1:1 with `DidChangeDecorationsEmitter`).
  int _deferredCnt = 0;
  bool _shouldFireDeferred = false;
  bool _affectsMinimap = false;
  bool _affectsOverviewRuler = false;
  bool _affectsGlyphMargin = false;
  bool _affectsLineNumber = false;

  void addChangeListener(void Function() listener) =>
      _changeListeners.add(listener);

  void removeChangeListener(void Function() listener) =>
      _changeListeners.remove(listener);

  void addDecorationsChangedListener(
          void Function(ModelDecorationsChangedEvent) listener) =>
      _eventListeners.add(listener);

  void removeDecorationsChangedListener(
          void Function(ModelDecorationsChangedEvent) listener) =>
      _eventListeners.remove(listener);

  /// 1:1: `beginDeferredEmit()`.
  void beginDeferredEmit() => _deferredCnt++;

  /// 1:1: `endDeferredEmit()`.
  void endDeferredEmit() {
    _deferredCnt--;
    if (_deferredCnt == 0 && _shouldFireDeferred) {
      _doFire();
    }
  }

  /// 1:1: `checkAffectedAndFire(options)`.
  void _checkAffectedAndFire(DecorationOptionsLike options) {
    _affectsMinimap = _affectsMinimap || _hasMinimapPosition(options.minimap);
    _affectsOverviewRuler = _affectsOverviewRuler ||
        _hasOverviewRulerColor(options.overviewRuler);
    _affectsGlyphMargin =
        _affectsGlyphMargin || options.glyphMarginClassName != null;
    _affectsLineNumber =
        _affectsLineNumber || options.lineNumberClassName != null;
    _tryFire();
  }

  /// 1:1: `DidChangeDecorationsEmitter.fire()` — used when text edits shift
  /// decorations. Upstream sets the minimap, overview-ruler and glyph-margin
  /// flags; `affectsLineNumber` is *not* set here (and is sticky once a
  /// line-number decoration has been seen — see [_doFire]).
  void fireAllChanged() {
    _affectsMinimap = true;
    _affectsOverviewRuler = true;
    _affectsGlyphMargin = true;
    _tryFire();
  }

  void _tryFire() {
    if (_deferredCnt == 0) {
      _doFire();
    } else {
      _shouldFireDeferred = true;
    }
  }

  void _doFire() {
    final ModelDecorationsChangedEvent event = ModelDecorationsChangedEvent(
      affectsMinimap: _affectsMinimap,
      affectsOverviewRuler: _affectsOverviewRuler,
      affectsGlyphMargin: _affectsGlyphMargin,
      affectsLineNumber: _affectsLineNumber,
    );
    _shouldFireDeferred = false;
    _affectsMinimap = false;
    _affectsOverviewRuler = false;
    _affectsGlyphMargin = false;
    // Upstream `DidChangeDecorationsEmitter.doFire` deliberately does not reset
    // `_affectsLineNumber`: it is sticky once a `lineNumberClassName`
    // decoration has been seen, so later events keep reporting it.
    if (_changeListeners.isNotEmpty) {
      for (final void Function() listener
          in List<void Function()>.of(_changeListeners)) {
        listener();
      }
    }
    if (_eventListeners.isNotEmpty) {
      for (final void Function(ModelDecorationsChangedEvent) listener
          in List<void Function(ModelDecorationsChangedEvent)>.of(
              _eventListeners)) {
        listener(event);
      }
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
    beginDeferredEmit();
    try {
      return _deltaDecorationsImpl(ownerId, oldDecorationsIds, newDecorations);
    } finally {
      endDeferredEmit();
    }
  }

  List<String> _deltaDecorationsImpl(int ownerId,
      List<String> oldDecorationsIds, List<DecorationSpec> newDecorations) {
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
          _treeForOptions(trees, existing.options).delete(existing);
          _checkAffectedAndFire(existing.options);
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
        final Range range = _host.validateRangeRelaxed(spec.range);
        final int startOffset =
            _host.getOffsetAt(range.startLineNumber, range.startColumn);
        final int endOffset =
            _host.getOffsetAt(range.endLineNumber, range.endColumn);

        final DecorationOptionsLike options = _normalizeOptions(spec.options);
        node.ownerId = ownerId;
        node.reset(versionId, startOffset, endOffset, range);
        node.setOptions(options);

        trees
            .treeFor(options,
                hasInjectedText:
                    spec.hasInjectedText || options.hasInjectedText)
            .insert(node);

        result[newIndex] = node.id;
        newIndex++;
        _checkAffectedAndFire(options);
      } else {
        // No new decoration left: the old node is simply dropped.
        final IntervalNode? existing = node;
        if (existing != null) {
          decorations.remove(existing.id);
        }
      }
    }

    return result;
  }

  /// 1:1: `getDecorationOptions(decorationId)`.
  DecorationOptionsLike? getDecorationOptions(String decorationId) =>
      decorations[decorationId]?.options;

  /// 1:1: `getDecorationRange(id)`.
  Range? getDecorationRange(String decorationId) {
    final IntervalNode? node = decorations[decorationId];
    if (node == null) return null;
    return trees.getNodeRange(_host, node);
  }

  /// 1:1: `getDecorationsInRange(range, ownerId, filterOutValidation)`.
  ///
  /// Returns nodes so the legacy [Document.getDecorationsInRange] shape stays
  /// source-compatible; [getModelDecorationsInRange] wraps them as
  /// [ModelDecoration].
  List<IntervalNode> getDecorationsInRange(Range range,
      [int ownerId = 0,
      bool filterOutValidation = false,
      bool filterFontDecorations = false,
      bool onlyMarginDecorations = false]) {
    final int startOffset =
        _host.getOffsetAt(range.startLineNumber, range.startColumn);
    final int endOffset =
        _host.getOffsetAt(range.endLineNumber, range.endColumn);
    return trees.getDecorationsInInterval(_host, startOffset, endOffset,
        ownerId, filterOutValidation, filterFontDecorations, onlyMarginDecorations);
  }

  /// 1:1: `getDecorationsInRange(range, ownerId, filterOutValidation, ...)`.
  List<ModelDecoration> getModelDecorationsInRange(Range range,
      [int ownerId = 0,
      bool filterOutValidation = false,
      bool filterFontDecorations = false,
      bool onlyMarginDecorations = false]) {
    return getDecorationsInRange(range, ownerId, filterOutValidation,
            filterFontDecorations, onlyMarginDecorations)
        .map(ModelDecoration.fromNode)
        .toList();
  }

  /// 1:1: `getAllDecorations(ownerId, filterOutValidation)`.
  List<IntervalNode> getAllDecorations(
          [int ownerId = 0, bool filterOutValidation = false]) =>
      trees.getAll(_host, ownerId, filterOutValidation);

  /// 1:1: `getAllDecorations(ownerId, filterOutValidation, filterFontDecorations)`.
  List<ModelDecoration> getAllModelDecorations(
      [int ownerId = 0,
      bool filterOutValidation = false,
      bool filterFontDecorations = false]) {
    return trees
        .getAll(_host, ownerId, filterOutValidation, filterFontDecorations)
        .map(ModelDecoration.fromNode)
        .toList();
  }

  /// 1:1: `getOverviewRulerDecorations(ownerId, filterOutValidation,
  /// filterFontDecorations)`.
  List<ModelDecoration> getOverviewRulerDecorations(
      [int ownerId = 0,
      bool filterOutValidation = false,
      bool filterFontDecorations = false]) {
    return trees
        .getAll(_host, ownerId, filterOutValidation, filterFontDecorations,
            false, false, true)
        .map(ModelDecoration.fromNode)
        .toList();
  }

  /// 1:1: `getAllMarginDecorations(ownerId)`.
  List<ModelDecoration> getAllMarginDecorations([int ownerId = 0]) {
    return trees
        .getAll(_host, ownerId, false, false, false, true)
        .map(ModelDecoration.fromNode)
        .toList();
  }

  /// 1:1: `getInjectedTextDecorations(ownerId)`.
  List<ModelDecoration> getInjectedTextDecorations([int ownerId = 0]) {
    return trees
        .getAllInjectedText(_host, ownerId)
        .map(ModelDecoration.fromNode)
        .toList();
  }

  /// 1:1: `getInjectedTextInInterval(host, start, end, ownerId)` — raw-offset
  /// injected-text query used by `getLineInjectedText`.
  List<ModelDecoration> getInjectedTextInInterval(
      int startOffset, int endOffset, [int ownerId = 0]) {
    return trees
        .getInjectedTextInInterval(_host, startOffset, endOffset, ownerId)
        .map(ModelDecoration.fromNode)
        .toList();
  }

  /// 1:1: `getFontDecorationsInRange(range, ownerId)`.
  List<ModelDecoration> getFontDecorationsInRange(Range range,
      [int ownerId = 0]) {
    final int startOffset =
        _host.getOffsetAt(range.startLineNumber, range.startColumn);
    final int endOffset =
        _host.getOffsetAt(range.endLineNumber, range.endColumn);
    return trees.getFontDecorationsInInterval(
        _host, startOffset, endOffset, ownerId);
  }

  /// 1:1: `getCustomLineHeightsDecorations(ownerId)`.
  List<ModelDecoration> getCustomLineHeightsDecorations([int ownerId = 0]) =>
      trees.getAllCustomLineHeights(_host, ownerId);

  /// 1:1: `getCustomLineHeightsDecorationsInRange(range, ownerId)`.
  List<ModelDecoration> getCustomLineHeightsDecorationsInRange(Range range,
      [int ownerId = 0]) {
    final int startOffset =
        _host.getOffsetAt(range.startLineNumber, range.startColumn);
    final int endOffset =
        _host.getOffsetAt(range.endLineNumber, range.endColumn);
    return trees.getCustomLineHeightsInInterval(
        _host, startOffset, endOffset, ownerId);
  }

  /// 1:1: `getLineDecorations(lineNumber, ownerId, filterOutValidation,
  /// filterFontDecorations)`.
  List<ModelDecoration> getLineDecorations(
      int lineNumber,
      [int ownerId = 0,
      bool filterOutValidation = false,
      bool filterFontDecorations = false]) {
    if (lineNumber < 1 || lineNumber > _host.getLineCount()) {
      return const <ModelDecoration>[];
    }
    return getLinesDecorations(lineNumber, lineNumber, ownerId,
        filterOutValidation, filterFontDecorations);
  }

  /// 1:1: `getLinesDecorations(_startLineNumber, _endLineNumber, ownerId,
  /// filterOutValidation, filterFontDecorations, onlyMarginDecorations)`.
  List<ModelDecoration> getLinesDecorations(
      int startLineNumber,
      int endLineNumber,
      [int ownerId = 0,
      bool filterOutValidation = false,
      bool filterFontDecorations = false,
      bool onlyMarginDecorations = false]) {
    final int lineCount = _host.getLineCount();
    final int start = startLineNumber < lineCount ? startLineNumber : lineCount;
    final int end = endLineNumber < lineCount ? endLineNumber : lineCount;
    final int clampedStart = start < 1 ? 1 : start;
    final int clampedEnd = end < 1 ? 1 : end;
    final Range range = Range(clampedStart, 1, clampedEnd,
        _host.getLineMaxColumn(clampedEnd));
    return getModelDecorationsInRange(
        range, ownerId, filterOutValidation, filterFontDecorations,
        onlyMarginDecorations);
  }

  /// 1:1: `_changeDecorationImpl` — moves an existing decoration.
  void changeDecoration(String decorationId, IRange newRange) {
    final IntervalNode? node = decorations[decorationId];
    if (node == null) return;

    final Range range = _host.validateRangeRelaxed(newRange);
    final int startOffset =
        _host.getOffsetAt(range.startLineNumber, range.startColumn);
    final int endOffset =
        _host.getOffsetAt(range.endLineNumber, range.endColumn);

    final IntervalTree tree = _treeForOptions(trees, node.options);
    tree.delete(node);
    node.reset(_host.getVersionId(), startOffset, endOffset, range);
    tree.insert(node);
    _checkAffectedAndFire(node.options);
  }

  /// 1:1: `_changeDecorationOptionsImpl` — swaps options, moving the node to a
  /// different tree when injected-text/overview-ruler membership changed.
  void changeDecorationOptions(
      String decorationId, DecorationOptionsLike options) {
    final IntervalNode? node = decorations[decorationId];
    if (node == null) return;

    final DecorationOptionsLike normalized = _normalizeOptions(options);
    final DecorationOptionsLike oldOptions = node.options;
    final bool oldInjected = oldOptions.hasInjectedText;
    final bool newInjected = normalized.hasInjectedText;
    final bool oldOverview = oldOptions.overviewRuler != null;
    final bool newOverview = normalized.overviewRuler != null;

    _checkAffectedAndFire(oldOptions);
    _checkAffectedAndFire(normalized);

    if (oldInjected != newInjected ||
        (!newInjected && oldOverview != newOverview)) {
      _treeForOptions(trees, oldOptions).delete(node);
      node.setOptions(normalized);
      _treeForOptions(trees, normalized).insert(node);
    } else {
      node.setOptions(normalized);
    }
  }

  /// 1:1: `changeDecorations(callback, ownerId)`.
  ///
  /// Runs [callback] with a [DecorationChangeAccessor]; the event is deferred
  /// until the callback returns. Matching Upstream, a throwing callback is
  /// reported through `SemiLogger` and yields `null`, and the accessor is
  /// invalidated afterwards.
  T? changeDecorations<T>(
      T Function(DecorationChangeAccessor changeAccessor) callback,
      [int ownerId = 0]) {
    beginDeferredEmit();
    final DecorationChangeAccessor accessor =
        DecorationChangeAccessor(this, ownerId);
    try {
      return callback(accessor);
    } catch (error, stackTrace) {
      SemiLogger.e('changeDecorations callback failed',
          error: error, stackTrace: stackTrace);
      return null;
    } finally {
      accessor._invalidate();
      endDeferredEmit();
    }
  }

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
  ///
  /// Upstream drops the nodes without firing a decoration-change event.
  void removeAllDecorationsWithOwnerId(int ownerId) {
    final List<IntervalNode> nodes = <IntervalNode>[
      ...trees.tree0.collectNodesFromOwner(ownerId),
      ...trees.tree1.collectNodesFromOwner(ownerId),
      ...trees.injectedTextTree.collectNodesFromOwner(ownerId),
    ];

    for (final IntervalNode node in nodes) {
      decorations.remove(node.id);
      _treeForOptions(trees, node.options).delete(node);
    }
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

  /// 1:1: `_onBeforeEOLChange` — make sure every node has a line/column range
  /// before the buffer's EOL changes, so offsets can be recomputed after.
  void ensureAllNodesHaveRanges() => trees.ensureAllNodesHaveRanges(_host);

  /// 1:1: `_onAfterEOLChange` — recompute cached offsets from the preserved
  /// line/column ranges.
  void applyEOLChange(int versionId) => trees.applyEOLChange(_host, versionId);

  /// Releases listener registrations.
  void dispose() {
    _changeListeners.clear();
    _eventListeners.clear();
  }
}

/// 1:1: `IModelDecorationsChangeAccessor`.
///
/// Only valid for the duration of the [DecorationManager.changeDecorations]
/// callback; using it afterwards throws a [StateError] (Upstream installs
/// `invalidFunc`).
class DecorationChangeAccessor {
  DecorationChangeAccessor(this._manager, this.ownerId);

  final DecorationManager _manager;
  final int ownerId;
  bool _invalidated = false;

  void _checkValid() {
    if (_invalidated) {
      throw StateError('Invalid change accessor');
    }
  }

  void _invalidate() => _invalidated = true;

  /// 1:1: `addDecoration(range, options)`.
  String addDecoration(IRange range, DecorationOptionsLike options) {
    _checkValid();
    return _manager._deltaDecorationsImpl(ownerId, const <String>[], <DecorationSpec>[
      DecorationSpec(range: _toRange(range), options: options),
    ]).single;
  }

  /// 1:1: `changeDecoration(id, newRange)`.
  void changeDecoration(String id, IRange newRange) {
    _checkValid();
    _manager.changeDecoration(id, newRange);
  }

  /// 1:1: `changeDecorationOptions(id, newOptions)`.
  void changeDecorationOptions(String id, DecorationOptionsLike newOptions) {
    _checkValid();
    _manager.changeDecorationOptions(id, newOptions);
  }

  /// 1:1: `removeDecoration(id)`.
  void removeDecoration(String id) {
    _checkValid();
    _manager._deltaDecorationsImpl(ownerId, <String>[id], const <DecorationSpec>[]);
  }

  /// 1:1: `deltaDecorations(oldDecorations, newDecorations)`.
  List<String> deltaDecorations(
      List<String> oldDecorations, List<DecorationSpec> newDecorations) {
    _checkValid();
    if (oldDecorations.isEmpty && newDecorations.isEmpty) {
      return const <String>[];
    }
    return _manager._deltaDecorationsImpl(ownerId, oldDecorations, newDecorations);
  }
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
  /// tree). Also derived from `options.after`/`options.before` when the options
  /// carry them.
  final bool hasInjectedText;
}
