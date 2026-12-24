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

/// Upstream `FoldSource` (`contrib/folding/browser/foldingRanges.ts:15-19`):
/// where a folding range came from.
///
///  * [provider] — declared by a folding-range provider;
///  * [userDefined] — a manual range the user created
///    (`editor.createFoldingRangeFromSelection`); it survives provider
///    refreshes and is the only kind `removeManualFoldingRanges` removes;
///  * [recovered] — a previously collapsed provider range that no provider
///    returned this refresh: `FoldingRegions.sanitizeAndMerge` keeps it so a
///    fold does not pop open when a provider momentarily stops reporting it.
enum FoldingRegionSource { provider, userDefined, recovered }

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
    bool isManual = false,
    FoldingRegionSource? source,
  }) : source =
           source ??
           (isManual
               ? FoldingRegionSource.userDefined
               : FoldingRegionSource.provider);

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

  /// Upstream `FoldRange.source`: the range's origin. [isManual] is the
  /// `userDefined` projection of this field.
  final FoldingRegionSource source;

  /// True for a range the user created (`editor.createFoldingRangeFromSelection`,
  /// upstream `FoldSource.userDefined`).
  ///
  /// Manual ranges outlive a provider refresh (upstream `sanitizeAndMerge`: a
  /// user-defined range wins over provider ranges it overlaps) and are the
  /// only ranges `editor.removeManualFoldingRanges` removes.
  bool get isManual => source == FoldingRegionSource.userDefined;

  /// True for a previously collapsed provider range kept by
  /// `sanitizeAndMerge` (upstream `FoldSource.recovered`).
  bool get isRecovered => source == FoldingRegionSource.recovered;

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
    FoldingRegionSource? source,
  }) => FoldingRegion(
    startLine: startLine ?? this.startLine,
    endLine: endLine ?? this.endLine,
    isCollapsed: isCollapsed ?? this.isCollapsed,
    kind: kind ?? this.kind,
    source:
        source ??
        (isManual == null
            ? this.source
            : isManual
            ? FoldingRegionSource.userDefined
            : this.source == FoldingRegionSource.userDefined
            ? FoldingRegionSource.provider
            : this.source),
  );

  @override
  bool operator ==(Object other) =>
      other is FoldingRegion &&
      other.startLine == startLine &&
      other.endLine == endLine &&
      other.isCollapsed == isCollapsed &&
      other.kind == kind &&
      other.source == source;

  @override
  int get hashCode =>
      Object.hash(startLine, endLine, isCollapsed, kind, source);

  @override
  String toString() =>
      'FoldingRegion($startLine..$endLine'
      '${isCollapsed ? ', collapsed' : ''})';
}

/// Upstream `FoldingRegions.sanitizeAndMerge`
/// (`contrib/folding/browser/foldingRanges.ts:301-398`): the pure two-list merge
/// `FoldingModel.update` runs before installing the new region set.
///
/// [rangesA] is the fresh provider list; [rangesB] is the current folded or
/// manual list (upstream `_currentFoldedOrManualRanges`). Each input must be
/// pre-sorted on its start line, like upstream; invalid entries are discarded
/// by the merge itself. [maxLineNumber] is the model's line count
/// (`Number.MAX_VALUE` upstream when omitted).
///
/// The rules mirror the upstream doc comment:
///  * invalid entries are dropped: `end <= start`, a start not strictly after
///    the previous accepted start, `end > maxLineNumber`, or an entry that
///    crosses an enclosing accepted range;
///  * a user-defined [rangesB] entry wins over a provider [rangesA] entry it
///    overlaps, and whenever both lists start on the same line;
///  * when both lists start on the same line and B is not user-defined, A's
///    range is used; it stays collapsed only when B was collapsed and the span
///    is unchanged or [selectionStartLines] does not start inside it
///    (upstream `selection?.startsInside(start + 1, end + 1)`);
///  * a collapsed B provider range without a same-start A entry becomes
///    [FoldingRegionSource.recovered];
///  * equal start lines in A keep only the first.
///
/// [selectionStartLines] models upstream `toSelectedLines(selections)`; only
/// each selection's `startLineNumber` is consulted.
///
/// The inputs are not mutated (unlike upstream, which writes `isCollapsed` and
/// `source` onto the chosen range object): the result holds fresh
/// [FoldingRegion]s with the chosen range's `kind` and source.
List<FoldingRegion> sanitizeAndMergeFoldingRegions(
  List<FoldingRegion> rangesA,
  List<FoldingRegion> rangesB, {
  int? maxLineNumber,
  Iterable<int>? selectionStartLines,
}) {
  bool startsInside(int startLine, int endLine) {
    final Iterable<int>? lines = selectionStartLines;
    if (lines == null) return false;
    for (final int line in lines) {
      if (line >= startLine && line <= endLine) return true;
    }
    return false;
  }

  int indexA = 0;
  int indexB = 0;
  FoldingRegion? nextA = indexA < rangesA.length ? rangesA[indexA] : null;
  FoldingRegion? nextB = indexB < rangesB.length ? rangesB[indexB] : null;

  final List<FoldingRegion> stackedRanges = <FoldingRegion>[];
  FoldingRegion? topStackedRange;
  int prevLineNumber = 0;
  final List<FoldingRegion> resultRanges = <FoldingRegion>[];

  while (nextA != null || nextB != null) {
    FoldingRegion? useRange;
    if (nextB != null &&
        (nextA == null || nextA.startLine >= nextB.startLine)) {
      if (nextA != null && nextA.startLine == nextB.startLine) {
        if (nextB.source == FoldingRegionSource.userDefined) {
          // A user-defined range (possibly unfolded) takes precedence.
          useRange = nextB;
        } else {
          // A previously folded or recovered range: keep the new range's span
          // and stay collapsed when the span is unchanged or the selection
          // does not start inside its hidden area.
          useRange = nextA.copyWith(
            isCollapsed:
                nextB.isCollapsed &&
                (nextA.endLine == nextB.endLine ||
                    !startsInside(nextA.startLine + 1, nextA.endLine + 1)),
            source: FoldingRegionSource.provider,
          );
        }
        indexA++;
        nextA = indexA < rangesA.length ? rangesA[indexA] : null;
      } else {
        useRange = nextB;
        if (nextB.isCollapsed && nextB.source == FoldingRegionSource.provider) {
          // A previously collapsed range the new provider list no longer
          // reports: keep it as recovered.
          useRange = nextB.copyWith(source: FoldingRegionSource.recovered);
        }
      }
      indexB++;
      nextB = indexB < rangesB.length ? rangesB[indexB] : null;
    } else {
      // nextA is next. The user folded B set takes precedence: look ahead in B
      // for an upcoming user-defined range that crosses nextA's end.
      int scanIndex = indexB;
      FoldingRegion? prescanB = nextB;
      while (true) {
        if (prescanB == null || prescanB.startLine > nextA!.endLine) {
          useRange = nextA;
          break; // no conflict, use this nextA
        }
        if (prescanB.source == FoldingRegionSource.userDefined &&
            prescanB.endLine > nextA.endLine) {
          // A user-defined range wins; nextA is skipped.
          break;
        }
        scanIndex++;
        prescanB = scanIndex < rangesB.length ? rangesB[scanIndex] : null;
      }
      indexA++;
      nextA = indexA < rangesA.length ? rangesA[indexA] : null;
    }

    final FoldingRegion? range = useRange;
    if (range != null) {
      while (topStackedRange != null &&
          topStackedRange.endLine < range.startLine) {
        topStackedRange = stackedRanges.isEmpty
            ? null
            : stackedRanges.removeLast();
      }
      if (range.endLine > range.startLine &&
          range.startLine > prevLineNumber &&
          (maxLineNumber == null || range.endLine <= maxLineNumber) &&
          (topStackedRange == null ||
              topStackedRange.endLine >= range.endLine)) {
        resultRanges.add(range);
        prevLineNumber = range.startLine;
        if (topStackedRange != null) {
          stackedRanges.add(topStackedRange);
        }
        topStackedRange = range;
      }
    }
  }
  return resultRanges;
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

  /// Decoration id → range kind (upstream `FoldRange.type`), kept so the
  /// sanitized merge and [regions] do not lose a provider's `comment`/`imports`
  /// /`region` classification.
  final Map<String, FoldingRegionKind> _kinds = <String, FoldingRegionKind>{};

  /// Decoration id → origin (upstream `FoldSource`: provider / userDefined /
  /// recovered). Stored per decoration id so it survives the range moving.
  final Map<String, FoldingRegionSource> _sources =
      <String, FoldingRegionSource>{};

  /// Decoration ids in creation order, paired with nothing else: the ranges are read
  /// back from the document, which is what keeps them current.
  List<String> _decorationIds = const <String>[];

  /// Cached snapshot; invalidated on any document change.
  List<FoldingRegion>? _cache;

  void _onContentChanged(DocumentContentChangedEvent _) => _cache = null;

  void _onDecorationsChanged() => _cache = null;

  /// Declares the foldable regions from a provider, merging them with the
  /// current folded or manual ranges like upstream `FoldingModel.update` ->
  /// `FoldingRegions.sanitizeAndMerge`.
  ///
  /// A provider calls this after analysing the document. The new list is first
  /// sanitized (invalid, out-of-order, duplicate-start and crossing ranges are
  /// dropped) and merged with the ranges that are currently collapsed or whose
  /// source is not provider: a region that still starts on the same line as a
  /// previously collapsed fold stays collapsed, and a manual range wins over
  /// provider ranges it overlaps. That is what stops a fold from popping open
  /// every time the user types inside it, and keeps manual folds across
  /// provider refreshes.
  ///
  /// Inputs may arrive unsorted (the previous contract); they are sorted by
  /// start line before the merge, which upstream requires of its provider
  /// list. A stale range past the document end is clamped (the previous
  /// contract; upstream `sanitizeAndMerge` drops it) so the decoration range
  /// stays legal; ranges that become single-line after clamping hide nothing
  /// and are dropped.
  void setRegions(Iterable<FoldingRegion> newRegions) {
    final int lineCount = _document.getLineCount();

    // Upstream `_currentFoldedOrManualRanges`: what must survive a provider
    // refresh — collapsed ranges and ranges whose source is not provider.
    final List<FoldingRegion> foldedOrManual = <FoldingRegion>[
      for (final FoldingRegion region in regions())
        if (region.isCollapsed || region.source != FoldingRegionSource.provider)
          region,
    ];

    final List<FoldingRegion> incoming = <FoldingRegion>[];
    for (final FoldingRegion region in newRegions) {
      if (!region.isFoldable) continue;
      final FoldingRegion? clamped = _clampIncomingRegion(region, lineCount);
      if (clamped != null && clamped.isFoldable) incoming.add(clamped);
    }
    incoming.sort((FoldingRegion a, FoldingRegion b) {
      final int byStart = a.startLine.compareTo(b.startLine);
      if (byStart != 0) return byStart;
      return b.endLine.compareTo(a.endLine);
    });

    final List<FoldingRegion> merged = sanitizeAndMergeFoldingRegions(
      incoming,
      foldedOrManual,
      maxLineNumber: lineCount,
    );

    _document.removeDecorationsWithOwnerId(ownerId);
    _decorationIds = const <String>[];
    _collapsed.clear();
    _kinds.clear();
    _sources.clear();
    _cache = null;

    if (merged.isEmpty) return;

    // The decoration ranges must be built against the current document, so
    // `_rangeOf` clamps to the real line count.
    final List<DecorationSpec> specs = <DecorationSpec>[
      for (final FoldingRegion region in merged)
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

    // `merged` is ordered the same as `ids` because `deltaDecorations`
    // preserves input order.
    for (int i = 0; i < ids.length && i < merged.length; i++) {
      final FoldingRegion region = merged[i];
      if (region.isCollapsed) _collapsed[ids[i]] = true;
      _sources[ids[i]] = region.source;
      final FoldingRegionKind? kind = region.kind;
      if (kind != null) _kinds[ids[i]] = kind;
    }
  }

  /// Clamps a candidate to the document's line bounds (the port's tolerance
  /// for a stale provider, kept from the previous `setRegions`: upstream
  /// `sanitizeAndMerge` would drop it, but a decoration range must stay
  /// legal). Returns null when no line range remains.
  static FoldingRegion? _clampIncomingRegion(
    FoldingRegion region,
    int lineCount,
  ) {
    if (lineCount <= 0) return null;
    final int first = region.startLine < 1 ? 1 : region.startLine;
    final int last = region.endLine > lineCount ? lineCount : region.endLine;
    if (first > lineCount || last < first) return null;
    if (first == region.startLine && last == region.endLine) return region;
    return region.copyWith(startLine: first, endLine: last);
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
          kind: _kinds[id],
          source: _sources[id] ?? FoldingRegionSource.provider,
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
