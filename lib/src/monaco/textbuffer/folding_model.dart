// Folding regions that survive editing.
//
// A fold is a *range of lines*, and a range of lines is exactly what an edit can
// invalidate. Storing `(startLine, endLine)` as plain ints means inserting one line above
// a fold silently moves it: the user folds a function, types above it, and the fold now
// covers the wrong body.
//
// So a fold is a **tracked decoration**. `Document.deltaDecorations` already moves and
// grows ranges correctly under edits — insert above shifts the range, insert inside grows
// it — and `folding_model_test.dart` verifies exactly that. This file wraps the mechanism
// in a folding-specific API.
//
// What this is *not*: a folding provider. Deciding which ranges are foldable needs
// indentation analysis or a brace matcher (Monaco's `FoldingModel`), which is a separate
// concern with its own heuristics. This file owns "a fold exists, it is collapsed, and it
// stays where the user put it".
//
// The collapsed flag is keyed by **decoration id**, not by line. The id is the one thing
// the decoration tree keeps stable as ranges move, so a collapsed fold stays collapsed
// when lines are inserted above it.

import 'decorations.dart';
import 'document.dart';
import 'interval_tree.dart' show DecorationOptionsLike, TrackedRangeStickiness;
import 'range.dart';

/// Mirrors upstream `FoldingRangeKind` (the values a folding-range provider can
/// attach to a range). The names match the upstream strings, so a
/// `language/folding_range.dart` `FoldingRangeKind` maps onto this enum by
/// index.
///
/// The enum lives here, next to the region it describes, because a fold range
/// is view-model data: the `textbuffer` layer must not depend on the language
/// feature layer.
enum FoldingRegionKind { comment, imports, region }

/// One folding region, in model coordinates.
///
/// A snapshot: the authoritative range lives in the decoration tree, which is what follows
/// edits. [FoldingModel.regions] returns fresh snapshots.
class FoldingRegion {
  const FoldingRegion({
    required this.startLine,
    required this.endLine,
    this.isCollapsed = false,
    this.kind,
    this.isManual = false,
  });

  /// First model line of the region; stays visible when collapsed.
  final int startLine;

  /// Last model line of the region; hidden when collapsed.
  final int endLine;

  final bool isCollapsed;

  /// Upstream `FoldingRangeKind`, when the range provider declared one.
  ///
  /// Drives `editor.foldAllBlockComments`, `editor.foldAllMarkerRegions`,
  /// `editor.unfoldAllMarkerRegions` and `editor.toggleImportFold`.
  final FoldingRegionKind? kind;

  /// True for a range the user created (`editor.createFoldingRangeFromSelection`,
  /// upstream `FoldSource.userDefined`).
  ///
  /// Manual ranges outlive a provider refresh (upstream `sanitizeAndMerge`: a
  /// user-defined range wins over provider ranges it overlaps) and are the
  /// only ranges `editor.removeManualFoldingRanges` removes.
  final bool isManual;

  /// Whether this region hides anything at all. A one-line region is not a fold.
  bool get isFoldable => endLine > startLine;

  /// Whether [line] is inside this region (upstream `containsLine`).
  bool containsLine(int line) => startLine <= line && line <= endLine;

  /// Whether this region is (or coincides with) [other]'s span (upstream
  /// `containedBy`).
  bool containedBy(FoldingRegion other) =>
      other.startLine <= startLine && other.endLine >= endLine;

  /// A copy with individual fields replaced.
  FoldingRegion copyWith({
    int? startLine,
    int? endLine,
    bool? isCollapsed,
    FoldingRegionKind? kind,
    bool? isManual,
  }) => FoldingRegion(
    startLine: startLine ?? this.startLine,
    endLine: endLine ?? this.endLine,
    isCollapsed: isCollapsed ?? this.isCollapsed,
    kind: kind ?? this.kind,
    isManual: isManual ?? this.isManual,
  );

  @override
  bool operator ==(Object other) =>
      other is FoldingRegion &&
      other.startLine == startLine &&
      other.endLine == endLine &&
      other.isCollapsed == isCollapsed &&
      other.kind == kind &&
      other.isManual == isManual;

  @override
  int get hashCode =>
      Object.hash(startLine, endLine, isCollapsed, kind, isManual);

  @override
  String toString() =>
      'FoldingRegion($startLine..$endLine'
      '${isCollapsed ? ', collapsed' : ''})';
}

/// Owns a document's folding regions and their collapsed state.
///
/// One instance per document. The *ranges* are tracked by the document; the *collapsed
/// flags* live here, because "is this fold open" is view state the model has no opinion
/// about.
class FoldingModel {
  FoldingModel(this._document) {
    // Two listener shapes: content changes carry an event, decoration changes do not.
    _document.addContentListener(_onContentChanged);
    _document.addDecorationListener(_onDecorationsChanged);
  }

  final Document _document;

  /// Owner id for this model's decorations, so they can be cleared without touching a
  /// host's own decorations.
  static const int ownerId = 0xF01D;

  /// Decoration id → collapsed.
  final Map<String, bool> _collapsed = <String, bool>{};

  /// Decoration ids in creation order, paired with nothing else: the ranges are read
  /// back from the document, which is what keeps them current.
  List<String> _decorationIds = const <String>[];

  /// Cached snapshot; invalidated on any document change.
  List<FoldingRegion>? _cache;

  void _onContentChanged(DocumentContentChangedEvent _) => _cache = null;

  void _onDecorationsChanged() => _cache = null;

  /// Declares the foldable regions, replacing any previous set.
  ///
  /// A provider calls this after analysing the document. Regions that still start on the
  /// same line as a previously collapsed fold stay collapsed: that is what stops a fold
  /// from popping open every time the user types inside it.
  ///
  /// Single-line regions are dropped — they hide nothing.
  void setRegions(Iterable<FoldingRegion> newRegions) {
    final List<FoldingRegion> incoming = newRegions
        .where((FoldingRegion r) => r.isFoldable)
        .toList(growable: false);

    // Remember which start lines were collapsed before the ids are thrown away. The
    // state has to be captured from the *current* tracked ranges, not from `incoming`:
    // a provider re-derives candidates from text and does not know which were collapsed.
    final Set<int> previouslyCollapsed = <int>{
      for (final FoldingRegion r in regions())
        if (r.isCollapsed) r.startLine,
    };

    _document.removeDecorationsWithOwnerId(ownerId);
    _decorationIds = const <String>[];
    _collapsed.clear();
    _cache = null;

    if (incoming.isEmpty) return;

    // The decoration ranges must be built against the current document, so
    // `_rangeOf` clamps to the real line count.
    final List<DecorationSpec> specs = <DecorationSpec>[
      for (final FoldingRegion region in incoming)
        DecorationSpec(
          range: _rangeOf(region),
          options: const DecorationOptionsLike(
            // Typing at a fold's edges must not swallow the newline that ends it, which
            // is why the range does not grow when the user types just after it.
            stickiness: TrackedRangeStickiness.neverGrowsWhenTypingAtEdges,
          ),
        ),
    ];

    final List<String> ids = _document.deltaDecorations(
      const <String>[],
      specs,
    );
    _decorationIds = List<String>.unmodifiable(ids);

    // Restore the collapsed state. Matching is by start line, and `incoming` is ordered
    // the same as `ids` because `deltaDecorations` preserves input order.
    for (int i = 0; i < ids.length && i < incoming.length; i++) {
      if (previouslyCollapsed.contains(incoming[i].startLine)) {
        _collapsed[ids[i]] = true;
      }
    }
  }

  /// Current regions, ordered by start line.
  List<FoldingRegion> regions() {
    final List<FoldingRegion>? cached = _cache;
    if (cached != null) return cached;

    final List<FoldingRegion> out = <FoldingRegion>[];
    for (final String id in _decorationIds) {
      final Range? range = _document.getDecorationRange(id);
      if (range == null) continue;
      out.add(
        FoldingRegion(
          startLine: range.startLineNumber,
          endLine: range.endLineNumber,
          isCollapsed: _collapsed[id] ?? false,
        ),
      );
    }
    out.sort(
      (FoldingRegion a, FoldingRegion b) => a.startLine.compareTo(b.startLine),
    );

    _cache = out;
    return out;
  }

  /// Only the collapsed regions, which is what the view projection consumes.
  List<FoldingRegion> collapsedRegions() => <FoldingRegion>[
    for (final FoldingRegion r in regions())
      if (r.isCollapsed) r,
  ];

  /// Whether the region starting at [startLine] is collapsed.
  bool isCollapsed(int startLine) {
    for (final FoldingRegion r in regions()) {
      if (r.startLine == startLine) return r.isCollapsed;
    }
    return false;
  }

  /// Collapses or expands the region starting at [startLine].
  ///
  /// Returns false when there is no fold there.
  bool setCollapsed(int startLine, {required bool collapsed}) {
    return _update(startLine, () => collapsed);
  }

  /// Toggles the region at [startLine]; returns the new state, or null when absent.
  bool? toggle(int startLine) {
    bool? result;
    _update(startLine, () {
      final bool next = !isCollapsed(startLine);
      result = next;
      return next;
    });
    return result;
  }

  /// Applies [decide] to the region at [startLine].
  bool _update(int startLine, bool Function() decide) {
    final List<FoldingRegion> current = regions();
    for (int i = 0; i < _decorationIds.length && i < current.length; i++) {
      if (current[i].startLine != startLine) continue;
      final String id = _decorationIds[i];
      final bool next = decide();
      if (next) {
        _collapsed[id] = true;
      } else {
        _collapsed.remove(id);
      }
      _cache = null;
      return true;
    }
    return false;
  }

  /// Collapses every region — a "fold all" command.
  void collapseAll() {
    for (final String id in _decorationIds) {
      _collapsed[id] = true;
    }
    _cache = null;
  }

  /// Expands every region — an "unfold all" command.
  void expandAll() {
    _collapsed.clear();
    _cache = null;
  }

  void dispose() {
    _document.removeContentListener(_onContentChanged);
    _document.removeDecorationListener(_onDecorationsChanged);
    _document.removeDecorationsWithOwnerId(ownerId);
  }

  /// The decoration range covering a line range.
  ///
  /// The end column is `maxColumn` so the range covers the whole last line. A range that
  /// stopped at column 1 would leave the rest of its final line outside the fold, and an
  /// edit in that tail could then split the decoration.
  Range _rangeOf(FoldingRegion region) {
    final int lineCount = _document.getLineCount();
    final int first = region.startLine < 1 ? 1 : region.startLine;
    final int last = region.endLine > lineCount ? lineCount : region.endLine;
    return Range(first, 1, last, _document.getLineMaxColumn(last));
  }
}
