// View zones (WP3 P3): inter-line whitespace that takes vertical space without
// creating view lines.
//
// 1:1 reference: `src/vs/editor/browser/editorBrowser.ts` (`IViewZone`),
// `src/vs/editor/browser/viewParts/viewZones/viewZones.ts`
// (`_computeWhitespaceProps`, `_getZoneOrdinal`) and
// `src/vs/editor/common/viewLayout/linesLayout.ts` (`EditorWhitespace`).
//
// Where the pieces live:
//
//   * `ViewZoneSpec` is the **model-space declaration** a feature produces
//     (CodeLens row, diff spacer, collapsed band, custom widget). It is
//     immutable; `id` identifies it for updates/removals.
//   * `ViewZoneController` is the mutable collection + lifecycle owner
//     (`setZones` / `addOrUpdate` / `remove` / `clear` / `dispose`). It extends
//     `ChangeNotifier` and bumps `revision` whenever the declared set changes, so
//     the view can rebuild and `ViewLayout` can detect a relayout.
//   * `ResolvedViewZone` is the **view-space result**: the anchor model line has
//     been mapped to an `afterViewLine`, hidden-area policy applied, and the
//     content-space `top`/`height` computed by `ViewLayout`. It is what the
//     viewport renders and what hit testing sees.
//
// Semantics mirrored from upstream `_computeWhitespaceProps`:
//
//   * `afterModelLine == 0` places the zone before view line 1 and never counts
//     as hidden.
//   * `afterColumn == null` anchors at the end of `afterModelLine` (so on the
//     last wrapped row of that model line); an explicit `afterColumn` selects
//     the wrapped row containing that column according to [affinity]
//     (`PositionAffinity.left` = a wrap boundary belongs to the previous row,
//     `PositionAffinity.right` = it belongs to the next row).
//   * Visibility is decided by the model position *immediately after* the zone
//     (`zoneBeforeModelPosition`): if that position is inside a folded hidden
//     area, the zone has height 0 unless [ViewZoneSpec.showInHiddenAreas] is
//     true. A zone anchored to a hidden line maps to the end of the nearest
//     visible model line above it (the fold head) when it is shown.
//   * Height: `heightInPx` wins, then `heightInLines * defaultLineHeight`, then
//     the default line height (upstream `_heightInPixels`). Values are truncated
//     to whole pixels like upstream `LinesLayout.insertWhitespace`'s `| 0`.
//   * Ordinal: `ordinal ?? afterColumn ?? 10000`; zones are ordered by
//     `(afterViewLine, ordinal)` with declaration order as the stable tiebreak.
//   * `minWidthInPx` does not affect vertical layout but is surfaced through
//     `ViewLayout.minZoneWidth` so the viewport can widen its content width.
//
// Not implemented here: DOM/overlay widgets live in the viewport via
// `ViewZoneSpec.builder`; mouse capture policy is data on the spec
// ([ViewZoneHitPolicy]) and must be honoured by the pointer hit tester
// (`ViewLayout.locateContentY` returns the zone for it to branch on).

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetBuilder;

/// Position affinity for view anchors.
///
/// For [ViewZoneSpec] anchors, `left` keeps a wrap boundary with the previous
/// row (Monaco's default conversion) and `right` moves it to the next row
/// (`view_layout.dart` decides zones locally). [leftOfInjectedText] corresponds
/// to upstream `PositionAffinity.LeftOfInjectedText = 3` (`common/model.ts:1485`,
/// `standalone/standaloneEnums.ts:830`); content widgets consume it for
/// `:before` left-alignment (`contentWidgets.ts:432`). It is appended after
/// `right` so `left`/`right` enum indices stay unchanged.
enum PositionAffinity {
  /// A wrap boundary belongs to the preceding row (default).
  left,

  /// A wrap boundary belongs to the following row.
  right,

  /// Upstream `PositionAffinity.LeftOfInjectedText` (`= 3`): prefers the
  /// position left of injected text and left-aligns content widgets to `0`
  /// when the view position is at column 1.
  leftOfInjectedText,
}

/// What produced a zone; used by the viewport for default rendering decisions
/// and by tests/diagnostics to identify the feature.
enum ViewZoneKind {
  /// A CodeLens row placed before its model line (`MON-F-07`).
  codeLens,

  /// A diff spacer that keeps two panes aligned (`MON-F-13`).
  diffSpacer,

  /// A diff "N unchanged lines" collapsed band (`MON-F-13`).
  diffCollapsed,

  /// Any other caller-supplied zone.
  custom,
}

/// How pointer hits inside a zone are interpreted.
enum ViewZoneHitPolicy {
  /// The zone owns the hit: clicking it must not move the caret (upstream
  /// `suppressMouseDown: true`, used by CodeLens and diff spacers).
  capture,

  /// Clicks fall through to the nearest view line (the line the zone is
  /// anchored after; line 1 for a zone before the first line).
  nearestLine,

  /// Clicks fall through to the line *after* the zone (the next visible line),
  /// which is what text selection past an inter-line widget expects.
  passthrough,
}

/// A view zone declaration in model space.
///
/// See the file header for the resolution rules. Use [ViewZoneSpec.beforeLine]
/// for the common "reserve space above a model line" case (CodeLens), or
/// [ViewZoneSpec.afterLine] to place whitespace below a line.
class ViewZoneSpec {
  const ViewZoneSpec({
    required this.id,
    required this.afterModelLine,
    this.afterColumn,
    this.affinity = PositionAffinity.left,
    this.ordinal,
    this.showInHiddenAreas = false,
    this.heightInLines,
    this.heightInPx,
    this.minWidthInPx = 0,
    this.kind = ViewZoneKind.custom,
    this.hitPolicy = ViewZoneHitPolicy.nearestLine,
    this.builder,
  }) : assert(id != ''),
       assert(afterModelLine >= 0),
       assert(afterColumn == null || afterColumn >= 1),
       assert(heightInLines == null || heightInLines >= 0),
       assert(heightInPx == null || heightInPx >= 0),
       assert(minWidthInPx >= 0);

  /// Identity of this zone; updating a zone means reusing its [id].
  final String id;

  /// Model line the zone is anchored to: `0` means "before view line 1",
  /// otherwise the zone is inserted *after* this model line (at [afterColumn],
  /// or at the line's end when [afterColumn] is null).
  final int afterModelLine;

  /// Optional model column inside [afterModelLine] for wrapped lines. Null means
  /// the end of the model line (the last wrapped row).
  final int? afterColumn;

  /// Boundary affinity when [afterColumn] falls on a wrap boundary.
  final PositionAffinity affinity;

  /// Ordering among zones with the same resolved anchor; smaller comes first.
  /// Null defaults to `afterColumn ?? 10000` (upstream `_getZoneOrdinal`).
  final int? ordinal;

  /// Whether the zone still occupies its height when its anchor / the position
  /// immediately after it is inside a folded hidden area.
  ///
  /// Upstream exposes the same flag on `IViewZone`; diff spacers set it to true,
  /// CodeLens leaves it false.
  final bool showInHiddenAreas;

  /// Height in default line heights (used when [heightInPx] is null).
  final int? heightInLines;

  /// Height in pixels; wins over [heightInLines] when both are given.
  final double? heightInPx;

  /// Minimum content width the zone wants; merged into the viewport's content
  /// width so horizontally scrollable content can fit it.
  final double minWidthInPx;

  final ViewZoneKind kind;

  /// What a pointer hit inside the zone means; see [ViewZoneHitPolicy].
  final ViewZoneHitPolicy hitPolicy;

  /// Builds the widget rendered in the zone band. A null builder still reserves
  /// the vertical space (useful for spacers contributed by another widget).
  final WidgetBuilder? builder;

  /// Layout ordinal after applying the upstream default.
  int get effectiveOrdinal => ordinal ?? afterColumn ?? 10000;

  /// Total height of this zone for a layout with [defaultLineHeight].
  ///
  /// Mirrors upstream `_heightInPixels` + `insertWhitespace` truncation: `px`
  /// first, then lines, then the default line height; truncated to whole pixels
  /// and never negative.
  double heightFor(double defaultLineHeight) {
    final double raw;
    if (heightInPx != null) {
      raw = heightInPx!;
    } else if (heightInLines != null) {
      raw = heightInLines! * defaultLineHeight;
    } else {
      raw = defaultLineHeight;
    }
    if (!raw.isFinite || raw <= 0) return 0;
    return raw.floorToDouble();
  }

  /// Convenience constructor for a zone **above** model line [line], equivalent
  /// to upstream CodeLens (`afterLineNumber = line - 1`,
  /// `afterColumn = MAX_SAFE_SMALL_INTEGER`): anchored after the previous line
  /// at its end with a large ordinal so it sits as close as possible to [line].
  ///
  /// `line <= 1` becomes [afterModelLine] `0` (before the first line). Height,
  /// kind, hit policy and builder are passed through unchanged.
  factory ViewZoneSpec.beforeLine(
    int line, {
    required String id,
    double? heightInPx,
    int? heightInLines,
    double minWidthInPx = 0,
    ViewZoneKind kind = ViewZoneKind.custom,
    ViewZoneHitPolicy hitPolicy = ViewZoneHitPolicy.nearestLine,
    bool showInHiddenAreas = false,
    int? ordinal,
    WidgetBuilder? builder,
  }) {
    return ViewZoneSpec(
      id: id,
      afterModelLine: line <= 1 ? 0 : line - 1,
      afterColumn: null,
      ordinal: ordinal ?? beforeLineOrdinal,
      showInHiddenAreas: showInHiddenAreas,
      heightInLines: heightInLines,
      heightInPx: heightInPx,
      minWidthInPx: minWidthInPx,
      kind: kind,
      hitPolicy: hitPolicy,
      builder: builder,
    );
  }

  /// Convenience constructor for a zone **below** model line [line] (at its
  /// end). Equivalent to `afterModelLine: line`, `afterColumn: null`.
  factory ViewZoneSpec.afterLine(
    int line, {
    required String id,
    double? heightInPx,
    int? heightInLines,
    double minWidthInPx = 0,
    ViewZoneKind kind = ViewZoneKind.custom,
    ViewZoneHitPolicy hitPolicy = ViewZoneHitPolicy.nearestLine,
    bool showInHiddenAreas = false,
    int? ordinal,
    WidgetBuilder? builder,
  }) {
    return ViewZoneSpec(
      id: id,
      afterModelLine: line < 0 ? 0 : line,
      afterColumn: null,
      ordinal: ordinal,
      showInHiddenAreas: showInHiddenAreas,
      heightInLines: heightInLines,
      heightInPx: heightInPx,
      minWidthInPx: minWidthInPx,
      kind: kind,
      hitPolicy: hitPolicy,
      builder: builder,
    );
  }

  /// Default ordinal used by [ViewZoneSpec.beforeLine]; large enough to sort
  /// after ordinary zones anchored to the same line.
  static const int beforeLineOrdinal = 1 << 30;

  /// Copy with selected fields replaced (useful for height/ordinal updates while
  /// keeping the same [id]).
  ViewZoneSpec copyWith({
    int? afterModelLine,
    int? afterColumn,
    bool clearAfterColumn = false,
    PositionAffinity? affinity,
    int? ordinal,
    bool clearOrdinal = false,
    bool? showInHiddenAreas,
    int? heightInLines,
    bool clearHeightInLines = false,
    double? heightInPx,
    bool clearHeightInPx = false,
    double? minWidthInPx,
    ViewZoneKind? kind,
    ViewZoneHitPolicy? hitPolicy,
    WidgetBuilder? builder,
  }) {
    return ViewZoneSpec(
      id: id,
      afterModelLine: afterModelLine ?? this.afterModelLine,
      afterColumn: clearAfterColumn ? null : (afterColumn ?? this.afterColumn),
      affinity: affinity ?? this.affinity,
      ordinal: clearOrdinal ? null : (ordinal ?? this.ordinal),
      showInHiddenAreas: showInHiddenAreas ?? this.showInHiddenAreas,
      heightInLines: clearHeightInLines
          ? null
          : (heightInLines ?? this.heightInLines),
      heightInPx: clearHeightInPx ? null : (heightInPx ?? this.heightInPx),
      minWidthInPx: minWidthInPx ?? this.minWidthInPx,
      kind: kind ?? this.kind,
      hitPolicy: hitPolicy ?? this.hitPolicy,
      builder: builder ?? this.builder,
    );
  }

  /// Whether both specs occupy the same pixels: everything except [builder].
  ///
  /// Used by `ViewLayout` to decide whether zone geometry changed; a changed
  /// builder that leaves geometry alone only needs the widget layer to rebuild,
  /// not a relayout.
  bool sameGeometry(ViewZoneSpec other) {
    return id == other.id &&
        afterModelLine == other.afterModelLine &&
        afterColumn == other.afterColumn &&
        affinity == other.affinity &&
        ordinal == other.ordinal &&
        showInHiddenAreas == other.showInHiddenAreas &&
        heightInLines == other.heightInLines &&
        heightInPx == other.heightInPx &&
        minWidthInPx == other.minWidthInPx &&
        kind == other.kind &&
        hitPolicy == other.hitPolicy;
  }

  @override
  bool operator ==(Object other) =>
      other is ViewZoneSpec &&
      sameGeometry(other) &&
      identical(builder, other.builder);

  @override
  int get hashCode => Object.hash(
    id,
    afterModelLine,
    afterColumn,
    affinity,
    ordinal,
    showInHiddenAreas,
    heightInLines,
    heightInPx,
    minWidthInPx,
    kind,
    hitPolicy,
    builder,
  );

  @override
  String toString() =>
      'ViewZoneSpec($id, after: $afterModelLine'
      '${afterColumn == null ? '' : ':$afterColumn'}, '
      '${heightInPx != null ? 'px=$heightInPx' : 'lines=$heightInLines'})';
}

/// A view zone resolved into view-line coordinates and content-space pixels.
///
/// Produced by `ViewLayout`; immutable for the frame.
class ResolvedViewZone {
  const ResolvedViewZone({
    required this.spec,
    required this.afterViewLine,
    required this.top,
    required this.height,
    required this.inHiddenArea,
  });

  final ViewZoneSpec spec;

  /// View line the zone is anchored after; `0` means before view line 1.
  final int afterViewLine;

  /// Content-space top edge, already including padding and every line/zone
  /// above the zone.
  final double top;

  /// Occupied height; `0` when the zone is hidden by a folded region.
  final double height;

  /// Whether the zone was suppressed by a hidden area (height is then 0).
  final bool inHiddenArea;

  String get id => spec.id;
  ViewZoneKind get kind => spec.kind;
  ViewZoneHitPolicy get hitPolicy => spec.hitPolicy;
  double get minWidthInPx => spec.minWidthInPx;
  int get effectiveOrdinal => spec.effectiveOrdinal;

  /// Whether this zone occupies space and can be hit.
  bool get isVisible => height > 0;

  @override
  String toString() =>
      'ResolvedViewZone($id, afterViewLine: $afterViewLine, '
      'top: ${top.toStringAsFixed(1)}, height: $height'
      '${inHiddenArea ? ', hidden' : ''})';
}

/// Owns the set of live view zones and their lifecycle.
///
/// Features such as CodeLens or the diff pane submit their zones through
/// [setZones] (whole-set, idempotent for identical specs) or [addOrUpdate] /
/// [remove] (incremental). Listeners are notified and [revision] is bumped on
/// every effective change, including builder-only changes, so a view can rebuild
/// the zone widgets; `ViewLayout` records [revision] to decide whether to
/// relayout (and compares resolved geometry, so a builder-only change does not
/// force a relayout).
class ViewZoneController extends ChangeNotifier {
  ViewZoneController({Iterable<ViewZoneSpec> zones = const <ViewZoneSpec>[]}) {
    _zones = _normalise(zones);
    _revision = _zones.isEmpty ? 0 : 1;
  }

  List<ViewZoneSpec> _zones = const <ViewZoneSpec>[];
  int _revision = 0;

  /// The declared zones in submission order.
  ///
  /// Order is only a tiebreak for zones with the same anchor and ordinal; layout
  /// sorts by `(afterViewLine, effectiveOrdinal)`.
  List<ViewZoneSpec> get zones => _zones;

  /// Revision of the declared set; empty controller starts at 0 and a controller
  /// constructed with zones starts at 1.
  int get revision => _revision;

  bool get isEmpty => _zones.isEmpty;
  int get length => _zones.length;

  /// The zone with [id], if any.
  ViewZoneSpec? zoneById(String id) {
    for (final ViewZoneSpec zone in _zones) {
      if (zone.id == id) return zone;
    }
    return null;
  }

  /// Replaces the whole set (the "submit every frame" path).
  ///
  /// Throws [ArgumentError] when two zones share an id or an id is empty. No
  /// notification/revision bump happens when the set (including builders) is
  /// unchanged.
  void setZones(Iterable<ViewZoneSpec> zones) {
    final List<ViewZoneSpec> next = _normalise(zones);
    if (_sameZones(_zones, next)) return;
    _zones = next;
    _revision++;
    notifyListeners();
  }

  /// Adds [zone] or replaces the zone with the same id in place.
  ///
  /// The replacement keeps its position in [zones]; a new id is appended. A spec
  /// that is equal to the stored one is ignored.
  void addOrUpdate(ViewZoneSpec zone) {
    final List<ViewZoneSpec> next = _zones.toList();
    final int index = next.indexWhere((ViewZoneSpec z) => z.id == zone.id);
    if (index >= 0) {
      if (next[index] == zone) return;
      next[index] = zone;
    } else {
      next.add(zone);
    }
    _zones = List<ViewZoneSpec>.unmodifiable(next);
    _revision++;
    notifyListeners();
  }

  /// Removes the zone with [id]; returns false when it was not present.
  bool remove(String id) {
    final int index = _zones.indexWhere((ViewZoneSpec z) => z.id == id);
    if (index < 0) return false;
    final List<ViewZoneSpec> next = _zones.toList()..removeAt(index);
    _zones = List<ViewZoneSpec>.unmodifiable(next);
    _revision++;
    notifyListeners();
    return true;
  }

  /// Removes all zones.
  void clear() {
    if (_zones.isEmpty) return;
    _zones = const <ViewZoneSpec>[];
    _revision++;
    notifyListeners();
  }

  static List<ViewZoneSpec> _normalise(Iterable<ViewZoneSpec> zones) {
    final List<ViewZoneSpec> result = <ViewZoneSpec>[];
    final Set<String> seen = <String>{};
    for (final ViewZoneSpec zone in zones) {
      if (zone.id.isEmpty) {
        throw ArgumentError.value(
          zone.id,
          'id',
          'View zone id must not be empty',
        );
      }
      if (!seen.add(zone.id)) {
        throw ArgumentError.value(
          zone.id,
          'id',
          'Duplicate view zone id (ids must be unique)',
        );
      }
      result.add(zone);
    }
    return List<ViewZoneSpec>.unmodifiable(result);
  }

  static bool _sameZones(List<ViewZoneSpec> a, List<ViewZoneSpec> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  String toString() =>
      'ViewZoneController(${_zones.length} zones, rev: $_revision)';
}
