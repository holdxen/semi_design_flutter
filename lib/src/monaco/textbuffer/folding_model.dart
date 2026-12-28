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

/// One persisted fold entry: upstream `ILineMemento`, the element type of
/// `CollapseMemento` (`contrib/folding/browser/foldingModel.ts:21-26,34`).
///
/// [startLine]/[endLine] are the region saved at save time (1-based,
/// inclusive). A null [isCollapsed] restores as collapsed (upstream
/// `range.isCollapsed ?? true`); a null [source] restores as
/// [FoldingRegionSource.provider] (upstream `range.source ?? FoldSource.provider`).
///
/// [checksum] is the 6-digit line-content checksum [FoldingModel.getMemento]
/// writes (`_getLinesChecksum(startLine + 1, endLine)`). When present and
/// non-zero, [FoldingModel.applyMemento] skips the entry if the two lines at
/// those positions no longer hash to the same value, so a saved fold is not
/// restored over unrelated text.
class FoldingLineMemento {
  const FoldingLineMemento({
    required this.startLine,
    required this.endLine,
    this.isCollapsed,
    this.source,
    this.checksum,
  });

  /// First line of the saved region.
  final int startLine;

  /// Last line of the saved region.
  final int endLine;

  /// Saved collapse state; null means "restore collapsed" (upstream `?? true`).
  final bool? isCollapsed;

  /// Saved [FoldingRegionSource]; null means provider (upstream `?? provider`).
  final FoldingRegionSource? source;

  /// Optional content checksum over lines `startLine + 1` and `endLine`.
  final int? checksum;

  @override
  bool operator ==(Object other) =>
      other is FoldingLineMemento &&
      other.startLine == startLine &&
      other.endLine == endLine &&
      other.isCollapsed == isCollapsed &&
      other.source == source &&
      other.checksum == checksum;

  @override
  int get hashCode =>
      Object.hash(startLine, endLine, isCollapsed, source, checksum);

  @override
  String toString() =>
      'FoldingLineMemento($startLine..$endLine'
      '${isCollapsed == null ? '' : isCollapsed! ? ', collapsed' : ', expanded'}'
      '${source == null ? '' : ', $source'}'
      '${checksum == null ? '' : ', checksum: $checksum'})';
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
  /// [selectionStartLines] models upstream `toSelectedLines(selections)`: the
  /// 1-based start line of each selection. It feeds both selection checks
  /// `FoldingModel.update(newRegions, selection)` performs:
  ///
  ///  * `_currentFoldedOrManualRanges(selection)` uncollapses a current
  ///    collapsed range whose hidden area (`start + 1 .. end`) contains a
  ///    selection start line before it enters the merge as list B, so a fold
  ///    the cursor moved into is expanded even when its span is unchanged;
  ///  * `sanitizeAndMerge` keeps list A's changed-span range collapsed only
  ///    when B was collapsed and no selection starts inside
  ///    `start + 1 .. end + 1`.
  ///
  /// Inputs may arrive unsorted (the previous contract); they are sorted by
  /// start line before the merge, which upstream requires of its provider
  /// list.
  ///
  /// Ranges past the document end are DROPPED, not clamped: upstream
  /// `update` hands `FoldingRegions.sanitizeAndMerge` the model's line count
  /// (`foldingModel.ts:132-136`) and the merge rejects any range whose
  /// `endLineNumber > maxLineNumber` (`foldingRanges.ts:308,375-379`). The
  /// provider result (`collectSyntaxRanges`,
  /// `syntaxRangeProvider.ts:68-88`) and the indentation collector
  /// (`indentRangeProvider.ts`) never report a range past the model, so the
  /// merge's line-count guard drops the stale entries of list B — a tracked
  /// range left past EOF by a multi-line delete, or a memento entry — without
  /// clamping them. A range still accepted by the merge is inside the
  /// document, so its decoration range is legal.
  void setRegions(
    Iterable<FoldingRegion> newRegions, {
    Iterable<int>? selectionStartLines,
  }) {
    final int lineCount = _document.getLineCount();
    final List<int>? selection = selectionStartLines?.toList(growable: false);

    // Upstream `_currentFoldedOrManualRanges`: what must survive a provider
    // refresh — collapsed ranges and ranges whose source is not provider.
    final List<FoldingRegion> foldedOrManual = _currentFoldedOrManualRanges(
      selectionStartLines: selection,
    );

    // Upstream `update(regions: FoldingRegions, ...)`: the provider result is
    // already a `FoldingRegions` (`sanitizeRanges` dropped the entries that
    // were not valid line ranges), so the input is only start-sorted here;
    // `sanitizeAndMerge` applies the validity rules below.
    final List<FoldingRegion> incoming = <FoldingRegion>[
      for (final FoldingRegion region in newRegions)
        if (region.isFoldable) region,
    ];
    incoming.sort(_compareRegionsByStart);

    final List<FoldingRegion> merged = sanitizeAndMergeFoldingRegions(
      incoming,
      foldedOrManual,
      maxLineNumber: lineCount,
      selectionStartLines: selection,
    );

    _installRegions(merged);
  }

  /// Start-line order with outer before inner for equal starts (upstream
  /// `sanitizeRanges` sort: `startLineNumber - startLineNumber ||
  /// endLineNumber - endLineNumber` reversed for the equal-start keep).
  static int _compareRegionsByStart(FoldingRegion a, FoldingRegion b) {
    final int byStart = a.startLine.compareTo(b.startLine);
    if (byStart != 0) return byStart;
    return b.endLine.compareTo(a.endLine);
  }

  /// Upstream `FoldingModel._currentFoldedOrManualRanges(selection?)`
  /// (`foldingModel.ts:213-236`): the ranges a provider refresh must preserve
  /// — every collapsed range plus every range whose source is not provider.
  ///
  /// When [selectionStartLines] is given, a collapsed range whose hidden area
  /// (`start + 1 .. end`) contains a selection start line is returned
  /// uncollapsed. (Upstream checks `selection?.startsInside(decRange.startLineNumber
  /// + 1, decRange.endLineNumber)`; the +1 on the end is only in
  /// `sanitizeAndMerge`'s changed-span rule.)
  List<FoldingRegion> _currentFoldedOrManualRanges({
    Iterable<int>? selectionStartLines,
  }) {
    final List<FoldingRegion> foldedRanges = <FoldingRegion>[];
    for (final FoldingRegion region in regions()) {
      bool isCollapsed = region.isCollapsed;
      if (!isCollapsed && region.source == FoldingRegionSource.provider) {
        continue;
      }
      if (isCollapsed &&
          _selectionStartsInside(
            selectionStartLines,
            region.startLine + 1,
            region.endLine,
          )) {
        isCollapsed = false;
      }
      foldedRanges.add(
        isCollapsed == region.isCollapsed
            ? region
            : region.copyWith(isCollapsed: isCollapsed),
      );
    }
    return foldedRanges;
  }

  /// Whether any 1-based selection start line is in `[startLine, endLine]`.
  static bool _selectionStartsInside(
    Iterable<int>? selectionStartLines,
    int startLine,
    int endLine,
  ) {
    if (selectionStartLines == null) return false;
    for (final int line in selectionStartLines) {
      if (line >= startLine && line <= endLine) return true;
    }
    return false;
  }

  /// Installs [merged] as the model's regions: upstream `updatePost`
  /// (`foldingModel.ts:138-159`). The collapsed flag, kind and origin are
  /// stored per decoration id so they follow tracked ranges across edits.
  void _installRegions(List<FoldingRegion> merged) {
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
      ownerId,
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

  /// Upstream `FoldingModel.updatePost` (`foldingModel.ts:138-159`): installs
  /// [regions] as the model's complete region set, without merging them
  /// against the current ranges.
  ///
  /// This is the fresh-install half of `FoldingModel.update`; [setRegions]
  /// runs the merge and calls the same private install, while callers that
  /// already merged (the explicit host list after `sanitizeFoldingRanges`,
  /// [addManualRanges], `removeManualRanges`) install the result here.
  ///
  /// Upstream `updatePost` does not validate its argument, but its producers
  /// only hand it in-document ranges (`collectSyntaxRanges` filters
  /// `start > 0 && end > start && end <= nLines`,
  /// `syntaxRangeProvider.ts:77-81`; the indentation collector only sees
  /// model lines). This entry point therefore normalizes defensively: a
  /// range outside the document is clamped to it (a decoration range must
  /// stay legal for `deltaDecorations`), non-foldable entries and duplicate
  /// start lines are dropped (outer first, like `sanitizeRanges`). A
  /// same-level crossing is kept: `sanitizeRanges` can produce one and only
  /// [setRegions]' merge rejects crossings.
  void updatePost(Iterable<FoldingRegion> regions) {
    final int lineCount = _document.getLineCount();
    final List<FoldingRegion> normalized = <FoldingRegion>[];
    for (final FoldingRegion region in regions) {
      final FoldingRegion? clamped = _clampToDocument(region, lineCount);
      if (clamped != null && clamped.isFoldable) normalized.add(clamped);
    }
    normalized.sort(_compareRegionsByStart);
    final List<FoldingRegion> out = <FoldingRegion>[];
    int prevStartLine = 0;
    for (final FoldingRegion region in normalized) {
      if (region.startLine <= prevStartLine) continue;
      out.add(region);
      prevStartLine = region.startLine;
    }
    _installRegions(out);
  }

  /// Adds user-defined (manual) fold ranges on top of the current regions:
  /// upstream `FoldRangeFromSelectionAction` (`folding.ts:1124-1168`) and the
  /// host explicit list's manual ranges.
  ///
  /// The new ranges are list B of `sanitizeAndMerge` (the current regions are
  /// list A), so a user-defined range wins an equal start and a provider
  /// range it crosses past, while a manual range contained in a provider
  /// range keeps both. Entries outside the document or not foldable are
  /// dropped by the merge. The installed ranges are always
  /// [FoldingRegionSource.userDefined].
  void addManualRanges(Iterable<FoldingRegion> manualRanges) {
    final int lineCount = _document.getLineCount();
    final List<FoldingRegion> manual = <FoldingRegion>[];
    for (final FoldingRegion region in manualRanges) {
      if (!region.isFoldable) continue;
      if (region.startLine < 1 || region.endLine > lineCount) continue;
      manual.add(
        region.source == FoldingRegionSource.userDefined
            ? region
            : region.copyWith(source: FoldingRegionSource.userDefined),
      );
    }
    if (manual.isEmpty) return;
    manual.sort((FoldingRegion a, FoldingRegion b) {
      final int byStart = a.startLine.compareTo(b.startLine);
      if (byStart != 0) return byStart;
      return b.endLine.compareTo(a.endLine);
    });
    final List<FoldingRegion> merged = sanitizeAndMergeFoldingRegions(
      regions(),
      manual,
      maxLineNumber: lineCount,
    );
    _installRegions(merged);
  }

  /// Collapse-state memento for persistence: upstream `getMemento`
  /// (`foldingModel.ts:238-258`).
  ///
  /// Returns one [FoldingLineMemento] per currently collapsed range or range
  /// whose source is not provider, with the checksum over lines
  /// `start + 1` and `end`. Returns null when there is nothing to persist
  /// (upstream returns `undefined` for an empty array).
  List<FoldingLineMemento>? getMemento() {
    final List<FoldingRegion> foldedOrManualRanges =
        _currentFoldedOrManualRanges();
    final List<FoldingLineMemento> result = <FoldingLineMemento>[];
    final int maxLineNumber = _document.getLineCount();
    for (final FoldingRegion range in foldedOrManualRanges) {
      if (range.startLine >= range.endLine ||
          range.startLine < 1 ||
          range.endLine > maxLineNumber) {
        continue;
      }
      final int checksum = _linesChecksum(range.startLine + 1, range.endLine);
      result.add(
        FoldingLineMemento(
          startLine: range.startLine,
          endLine: range.endLine,
          isCollapsed: range.isCollapsed,
          source: range.source,
          checksum: checksum,
        ),
      );
    }
    return result.isNotEmpty ? result : null;
  }

  /// Applies persisted collapse state: upstream `applyMemento`
  /// (`foldingModel.ts:263-287`).
  ///
  /// Each entry must still describe a valid, multi-line region inside the
  /// document; entries outside the document or with `start >= end` are
  /// skipped. An entry whose [FoldingLineMemento.checksum] is present (and
  /// non-zero) is skipped unless the current lines at `start + 1` and `end`
  /// hash to the same value — a saved range is not restored over unrelated
  /// text. A missing [FoldingLineMemento.isCollapsed] restores as collapsed; a
  /// missing [FoldingLineMemento.source] restores as provider.
  ///
  /// The memento entries become list B of `sanitizeAndMerge` against the
  /// model's current provider ranges (list A), so a user-defined entry wins
  /// over provider ranges it overlaps, an expanded provider entry is
  /// recovered, and ranges not mentioned by the memento keep their current
  /// state. Like upstream, [state] is expected in start-line order (what
  /// [getMemento] produces); out-of-order entries are dropped by the merge.
  void applyMemento(Iterable<FoldingLineMemento> state) {
    final int maxLineNumber = _document.getLineCount();
    final List<FoldingRegion> rangesToRestore = <FoldingRegion>[];
    for (final FoldingLineMemento range in state) {
      if (range.startLine >= range.endLine ||
          range.startLine < 1 ||
          range.endLine > maxLineNumber) {
        continue;
      }
      final int checksum = _linesChecksum(range.startLine + 1, range.endLine);
      if (range.checksum == null ||
          range.checksum == 0 ||
          checksum == range.checksum) {
        rangesToRestore.add(
          FoldingRegion(
            startLine: range.startLine,
            endLine: range.endLine,
            isCollapsed: range.isCollapsed ?? true,
            source: range.source ?? FoldingRegionSource.provider,
          ),
        );
      }
    }

    final List<FoldingRegion> newRanges = sanitizeAndMergeFoldingRegions(
      regions(),
      rangesToRestore,
      maxLineNumber: maxLineNumber,
    );
    _installRegions(newRanges);
  }

  /// Upstream `_getLinesChecksum` (`foldingModel.ts:289-292`): hash of
  /// `lineContent(startLine) + lineContent(endLine)`, reduced to six digits.
  int _linesChecksum(int startLine, int endLine) {
    final int h = _stringHash(
      _document.getLineContent(startLine) + _document.getLineContent(endLine),
      0,
    );
    return _jsRemainder(h, 1000000);
  }

  /// Upstream `hash` (`base/common/hash.ts:21-53`): `stringHash` is
  /// `numberHash(149417, initial)` then `numberHash(charCode, hash)` per
  /// UTF-16 code unit, with `numberHash(v, h) = ((h << 5) - h + v) | 0`.
  /// Dart ints are 64-bit, so each step truncates to signed int32 to match
  /// JS `| 0`.
  static int _numberHash(int value, int initialHash) {
    final int result =
        ((initialHash << 5) - initialHash + value) & 0xFFFFFFFF;
    return result >= 0x80000000 ? result - 0x100000000 : result;
  }

  static int _stringHash(String s, int initialHash) {
    int hash = _numberHash(149417, initialHash);
    for (int i = 0; i < s.length; i++) {
      hash = _numberHash(s.codeUnitAt(i), hash);
    }
    return hash;
  }

  /// JS `%` truncates toward zero, while Dart's `%` is Euclidean; `hash(...)`
  /// can be a negative int32, so `hash % 1000000` may be negative upstream.
  static int _jsRemainder(int value, int divisor) {
    final int remainder = value.abs() % divisor;
    return value < 0 ? -remainder : remainder;
  }

  /// Removes manual folding ranges: upstream `removeManualRanges`
  /// (`foldingModel.ts:100-131`).
  ///
  /// A collapsed selection (upstream `Range.isEmpty`) finds the innermost range
  /// containing its start line, walks up past provider ranges to the nearest
  /// non-provider ancestor, and removes that range. When there is no such
  /// ancestor (the cursor is outside every range, or only inside provider
  /// ranges) every non-provider range is removed. A non-empty selection
  /// removes every non-provider range it intersects (inclusive line overlap).
  ///
  /// Provider ranges are always kept. Like upstream, "non-provider" includes
  /// both [FoldingRegionSource.userDefined] and
  /// [FoldingRegionSource.recovered] (the keep test is `source === provider`),
  /// and the surviving ranges are reinstalled through `updatePost` without a
  /// merge, preserving their current collapse state and tracked positions.
  void removeManualRanges(Iterable<IRange> ranges) {
    final List<FoldingRegion> current = regions();
    final List<IRange> selections = ranges.toList(growable: false);
    final List<int> parents = _parentIndexes(current);

    // Upstream `FoldingRegions.findRange`: last range starting at/before
    // `line`, otherwise walk the parent chain.
    int findRange(int line) {
      int low = 0;
      int high = current.length;
      if (high == 0) return -1;
      while (low < high) {
        final int mid = (low + high) >> 1;
        if (line < current[mid].startLine) {
          high = mid;
        } else {
          low = mid + 1;
        }
      }
      int index = low - 1;
      if (index >= 0) {
        if (current[index].endLine >= line) return index;
        index = parents[index];
        while (index != -1) {
          if (current[index].containsLine(line)) return index;
          index = parents[index];
        }
      }
      return -1;
    }

    final Set<int> rangeIndexesToRemove = <int>{};
    bool removeAll = false;
    for (final IRange range in selections) {
      if (Range.isEmpty(range)) {
        int index = findRange(range.startLineNumber);
        while (index != -1 &&
            current[index].source == FoldingRegionSource.provider) {
          index = parents[index];
        }
        if (index == -1) {
          removeAll = true;
        } else {
          rangeIndexesToRemove.add(index);
        }
      }
    }

    bool intersectsSelection(FoldingRegion foldRange) {
      for (final IRange range in selections) {
        if (!Range.isEmpty(range) &&
            !(range.startLineNumber > foldRange.endLine ||
                foldRange.startLine > range.endLineNumber)) {
          return true;
        }
      }
      return false;
    }

    final List<FoldingRegion> newFoldingRanges = <FoldingRegion>[];
    for (int i = 0; i < current.length; i++) {
      final FoldingRegion foldRange = current[i];
      if (foldRange.source == FoldingRegionSource.provider ||
          (!removeAll &&
              !rangeIndexesToRemove.contains(i) &&
              !intersectsSelection(foldRange))) {
        newFoldingRanges.add(foldRange);
      }
    }
    _installRegions(newFoldingRanges);
  }

  /// Parent index per region, mirroring upstream `FoldingRegions.ensureParentIndices`
  /// (`foldingRanges.ts:95-119`): the stack of enclosing ranges in start order.
  static List<int> _parentIndexes(List<FoldingRegion> regions) {
    final List<int> parents = <int>[];
    final List<int> stack = <int>[];
    for (int i = 0; i < regions.length; i++) {
      final FoldingRegion region = regions[i];
      while (stack.isNotEmpty && !region.containedBy(regions[stack.last])) {
        stack.removeLast();
      }
      parents.add(stack.isEmpty ? -1 : stack.last);
      stack.add(i);
    }
    return parents;
  }

  /// Clamps a range to the document's line bounds for the defensive
  /// normalization of [updatePost]'s input: upstream `updatePost`
  /// (`foldingModel.ts:138-159`) does not validate its `FoldingRegions`
  /// argument, but a decoration range must be legal for `deltaDecorations`.
  /// Upstream's own producers only hand it in-document ranges: a provider
  /// result is filtered `end <= nLines` (`syntaxRangeProvider.ts:77-81`), the
  /// indentation collector only sees lines of the model (`RangesCollector`),
  /// and `removeManualRanges` / `FoldRangeFromSelectionAction` /
  /// `applyMemento` keep ranges inside the model (`foldingModel.ts:222`,
  /// `folding.ts:1157-1161`). [setRegions] does NOT clamp: its upstream
  /// merge drops `end > maxLineNumber` instead (`foldingRanges.ts:375-379`).
  /// Returns null when no line range remains.
  static FoldingRegion? _clampToDocument(FoldingRegion region, int lineCount) {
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
