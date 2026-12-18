// The row container: lays the visible `EditorLineWidget`s out vertically and
// clips them to the viewport.
//
// Why a `MultiChildRenderObjectWidget` rather than a `Column` or a `ListView`:
//   * `Column` builds every row, which defeats virtualisation on a large file;
//   * `ListView` gives each row a `RenderSliver` and a recycled element, which
//     for fixed-height text rows is more machinery than needed, and it fights the
//     editor's own scroll model (the editor computes which rows exist, not the
//     scroll view).
//
// So the container owns the row list and their vertical offsets. Each row is a
// leaf: it sizes itself to its text and paints itself. That mirrors Monaco's
// `ViewLines` — it decides which rows exist, and each row draws itself.
//
// Each slot carries its own top edge and optional height. With no custom line
// heights the height is null and every row uses the container's fixed
// `lineHeight`; when `ViewLayout` later produces per-row heights, the same slot
// and render object accept them without changing the container contract.

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'editor_line_metrics.dart';

/// Carries the row's vertical offset from the container to the child.
///
/// `offset` is kept in sync with [offsetY] by the container's `performLayout`
/// (see `RenderEditorLinesViewport._syncSlotOffsets`): a child's *own* render
/// objects — and its `localToGlobal`, its hit-test box, and every pointer
/// position bridged through it — sit at the box origin, so without the offset
/// the painted position and the position the child reports disagree by exactly
/// that `offsetY`. [offsetY] stays the authoring value (it may go negative while
/// scrolling, which `offset` cannot).
class EditorLineParentData extends ContainerBoxParentData<RenderBox> {
  /// Top edge of the row, in the container's coordinate space.
  double offsetY = 0;

  /// Row height supplied by the slot, or null to use the container's fixed
  /// `lineHeight`.
  double? height;

  /// Whether this child is a view zone slot rather than a line row.
  ///
  /// Upstream renders view zones in the content-widget layer, which sits above
  /// `linesContent` in the DOM, so a press inside a zone hits the zone and not
  /// the line underneath. Rows and zones share this container in the port, so
  /// `hitTestChildren` consults this flag to keep the same order.
  bool isViewZone = false;

  @override
  String toString() =>
      'offsetY=$offsetY${height == null ? '' : ', height=$height'}'
      '${isViewZone ? ', zone' : ''}';
}

/// Lays out a list of already-materialised rows.
class EditorLinesViewport extends MultiChildRenderObjectWidget {
  const EditorLinesViewport({
    super.key,
    required this.lineHeight,
    required this.scrollOffset,
    required this.reversed,
    this.horizontalScrollOffset = 0,
    super.children,
  });

  /// Builds a viewport whose row height comes from resolved font metrics.
  EditorLinesViewport.fromMetrics({
    Key? key,
    required EditorLineMetrics metrics,
    required double scrollOffset,
    required bool reversed,
    double horizontalScrollOffset = 0,
    List<Widget> children = const <Widget>[],
  }) : this(
         key: key,
         lineHeight: metrics.lineHeight,
         scrollOffset: scrollOffset,
         reversed: reversed,
         horizontalScrollOffset: horizontalScrollOffset,
         children: children,
       );

  /// Fixed height of every row.
  final double lineHeight;

  /// Vertical scroll offset, subtracted when painting.
  final double scrollOffset;

  /// Horizontal scroll offset, subtracted from every row's paint position.
  ///
  /// Rows are laid out at their natural width starting at x=0; scrolling shifts them
  /// left rather than re-laying them out, which is what makes it a repaint-only
  /// operation.
  final double horizontalScrollOffset;

  /// Whether children are ordered bottom-up.
  final bool reversed;

  @override
  RenderEditorLinesViewport createRenderObject(BuildContext context) =>
      RenderEditorLinesViewport(
        lineHeight: lineHeight,
        scrollOffset: scrollOffset,
        reversed: reversed,
        horizontalScrollOffset: horizontalScrollOffset,
        textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderEditorLinesViewport renderObject,
  ) {
    renderObject
      ..lineHeight = lineHeight
      ..scrollOffset = scrollOffset
      ..horizontalScrollOffset = horizontalScrollOffset
      ..reversed = reversed
      ..textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
  }
}

/// Adds [EditorLineParentData] to children.
class _EditorLineParentDataWidget
    extends ParentDataWidget<EditorLineParentData> {
  const _EditorLineParentDataWidget({
    required this.offsetY,
    this.height,
    this.isViewZone = false,
    required super.child,
  });

  final double offsetY;
  final double? height;

  /// Whether the child is a view zone slot (hit-tested above the rows).
  final bool isViewZone;

  @override
  void applyParentData(RenderObject renderObject) {
    final Object parentData = renderObject.parentData!;
    if (parentData is EditorLineParentData) {
      // The zone flag takes part in the change check: a slot that switches
      // between a row and a zone at the same offset/height (e.g. a zone that
      // resolves to zero height) must still update the paint/hit order.
      if (parentData.offsetY != offsetY ||
          parentData.height != height ||
          parentData.isViewZone != isViewZone) {
        parentData.offsetY = offsetY;
        parentData.height = height;
        parentData.isViewZone = isViewZone;
        final RenderObject? targetParent = renderObject.parent;
        if (targetParent is RenderObject) targetParent.markNeedsLayout();
      }
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => EditorLinesViewport;
}

/// Places a row at a fixed vertical offset inside [EditorLinesViewport].
///
/// The offset is supplied in *content* coordinates (the same space the container's
/// children live in), so the container can scroll without rebuilding children.
class EditorLineSlot extends StatelessWidget {
  const EditorLineSlot({
    super.key,
    required this.offsetY,
    this.height,
    required this.child,
  });

  final double offsetY;

  /// Optional row height. Null means "use the container's `lineHeight`".
  final double? height;
  final Widget child;

  @override
  Widget build(BuildContext context) => _EditorLineParentDataWidget(
    offsetY: offsetY,
    height: height,
    child: child,
  );
}

/// Places a view zone (inter-line whitespace) at a content-space offset.
///
/// Zones use the same parent-data channel as rows: `ViewLayout` decides both the
/// `offsetY` (which already includes every line and zone above) and the
/// `height` (which may come from custom line heights). The row container treats
/// zone slots exactly like row slots for layout and painting — the difference is
/// semantic: a zone never creates a view line and never participates in line
/// numbering, folding or wrapping.
///
/// A zone slot's child receives tight height constraints of `height`; the
/// viewport wraps builders in a finite-width box so `Row`/`Wrap` layouts behave.
class EditorViewZoneSlot extends StatelessWidget {
  const EditorViewZoneSlot({
    super.key,
    required this.offsetY,
    required this.height,
    required this.child,
  });

  /// Content-space top edge from `ResolvedViewZone.top`.
  final double offsetY;

  /// Zone height from `ResolvedViewZone.height`; must be > 0 (hidden zones are
  /// not materialised).
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => _EditorLineParentDataWidget(
    offsetY: offsetY,
    height: height,
    isViewZone: true,
    child: child,
  );
}

/// The render object behind [EditorLinesViewport].
class RenderEditorLinesViewport extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, EditorLineParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, EditorLineParentData> {
  RenderEditorLinesViewport({
    required this._lineHeight,
    required this._scrollOffset,
    required this._reversed,
    this._horizontalScrollOffset = 0,
    this._textDirection = TextDirection.ltr,
  });

  double _lineHeight;
  double get lineHeight => _lineHeight;
  set lineHeight(double value) {
    if (value == _lineHeight) return;
    _lineHeight = value;
    markNeedsLayout();
  }

  double _scrollOffset;
  double get scrollOffset => _scrollOffset;
  set scrollOffset(double value) {
    if (value == _scrollOffset) return;
    _scrollOffset = value;
    // Scrolling moves existing children, so only a repaint is needed: the
    // children's static `offset` stays where `performLayout` put it and the
    // scroll delta is applied on top by `_slotPosition` (paint), hit testing
    // and `applyPaintTransform`.
    markNeedsPaint();
  }

  double _horizontalScrollOffset;
  double get horizontalScrollOffset => _horizontalScrollOffset;
  set horizontalScrollOffset(double value) {
    if (value == _horizontalScrollOffset) return;
    _horizontalScrollOffset = value;
    // Horizontal scrolling shifts existing children; no relayout.
    markNeedsPaint();
  }

  bool _reversed;
  bool get reversed => _reversed;
  set reversed(bool value) {
    if (value == _reversed) return;
    _reversed = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  /// Top edge (viewport coordinates) of the last view zone band the latest hit
  /// test walked into, and whether that zone's subtree accepted the point.
  ///
  /// Recorded so a consumer between this container and the rows' recognisers
  /// can tell a press that reached a row painted *inside* a zone band from one
  /// that hit a zone whose content ignores the pointer (rows painted over a
  /// `nearestLine` zone). Cleared at the start of every hit test, so a stale
  /// value never outlives the pointer event that produced it.
  double? lastZoneHitTop;
  double? lastZoneHitHeight;
  bool lastZoneHitAccepted = false;

  /// Number of children currently attached (rows, not lines).
  int get rowCount {
    int count = 0;
    RenderBox? child = firstChild;
    while (child != null) {
      count++;
      child = childAfter(child);
    }
    return count;
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! EditorLineParentData) {
      child.parentData = EditorLineParentData();
    }
  }

  @override
  void performLayout() {
    double maxWidth = 0;
    RenderBox? child = firstChild;
    while (child != null) {
      final EditorLineParentData parentData =
          child.parentData! as EditorLineParentData;
      // A slot may carry the height `ViewLayout` assigned to the row; otherwise
      // the container's fixed line height applies.
      final double rowHeight = parentData.height ?? _lineHeight;
      final BoxConstraints childConstraints = BoxConstraints(
        minHeight: rowHeight,
        maxHeight: rowHeight,
        // Rows size to their text; the viewport does not constrain width.
        minWidth: 0,
        maxWidth: double.infinity,
      );
      child.layout(childConstraints, parentUsesSize: true);
      // The offset arrives from the widget; keep it, but clamp to non-negative
      // so a stale slot cannot paint above the content box.
      if (parentData.offsetY < 0) parentData.offsetY = 0;
      if (child.size.width > maxWidth) maxWidth = child.size.width;
      child = childAfter(child);
    }

    // Height is the content extent, clamped into the parent's range. Using
    // `constrain` on the whole Size would let a tight (e.g. `SizedBox`) parent
    // stretch the box to its own height, which would make `rowAt` and the
    // virtualisation window wrong.
    final double contentHeight = _contentHeight();
    final double height = contentHeight < constraints.minHeight
        ? constraints.minHeight
        : (contentHeight > constraints.maxHeight
              ? constraints.maxHeight
              : contentHeight);
    final double width = maxWidth < constraints.minWidth
        ? constraints.minWidth
        : (maxWidth > constraints.maxWidth ? constraints.maxWidth : maxWidth);
    size = Size(width, height);
    _syncSlotOffsets();
  }

  /// Sets every slot's [ContainerBoxParentData.offset] to the position the
  /// container was placed at, so the child's own geometry agrees with it.
  ///
  /// The container itself is placed at `(0, 0)` in its parent (`Positioned.fill`
  /// in `EditorViewport`), so this reduces to the slot's content position:
  /// horizontal scroll on x, `offsetY - scrollOffset` on y. Children are
  /// *painted and hit-tested* at the same coordinates (see `paint` and
  /// `hitTestChildren`), so the row and zone subtrees end up with coherent
  /// `localToGlobal` values — which the pointer handling above this container
  /// relies on when it bridges a global pointer position into a row.
  void _syncSlotOffsets() {
    RenderBox? child = firstChild;
    while (child != null) {
      final EditorLineParentData parentData =
          child.parentData! as EditorLineParentData;
      // The *static* slot position: scrolling is applied on top of it at use
      // sites (`_slotPosition`), so a scroll stays a repaint-only operation.
      parentData.offset = Offset(0, parentData.offsetY);
      child = childAfter(child);
    }
  }

  /// Where [parentData]'s child currently sits, scrolling included.
  Offset _slotPosition(EditorLineParentData parentData) => Offset(
    -_horizontalScrollOffset,
    parentData.offset.dy - _scrollOffset,
  );

  /// Total content height implied by the tallest occupied slot.
  double _contentHeight() {
    double tallest = 0;
    RenderBox? child = firstChild;
    while (child != null) {
      final EditorLineParentData parentData =
          child.parentData! as EditorLineParentData;
      final double bottom = parentData.offsetY + child.size.height;
      if (bottom > tallest) tallest = bottom;
      child = childAfter(child);
    }
    return tallest;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // Upstream paints view zones in the content-widget layer, which sits above
    // `linesContent` in the DOM (`ViewContentWidget.container`), so a zone's
    // node covers whatever its band overlaps. This container holds both kinds
    // of slot, so rows paint first and zones paint over them — the paint and
    // the hit-test order (`hitTestChildren`, zones first) must agree, or a
    // press could land on a row the user cannot see.
    RenderBox? child = firstChild;
    while (child != null) {
      final EditorLineParentData parentData =
          child.parentData! as EditorLineParentData;
      if (!parentData.isViewZone) _paintSlot(context, offset, child, parentData);
      child = childAfter(child);
    }
    child = firstChild;
    while (child != null) {
      final EditorLineParentData parentData =
          child.parentData! as EditorLineParentData;
      if (parentData.isViewZone) _paintSlot(context, offset, child, parentData);
      child = childAfter(child);
    }
  }

  /// Paints [child] at its slot position unless it lies fully outside the box.
  ///
  /// The position is [ContainerBoxParentData.offset], the same value the child's
  /// own geometry uses, so what is painted and what is reported are one thing.
  void _paintSlot(
    PaintingContext context,
    Offset offset,
    RenderBox child,
    EditorLineParentData parentData,
  ) {
    final Offset slotOffset = _slotPosition(parentData);
    final double dy = slotOffset.dy;
    final double dx = slotOffset.dx;
    // Skip slots fully outside the viewport: they cost nothing to paint. The
    // horizontal test is one-sided because a row can start off-screen to the left
    // (scrolled past its first character) and still have visible text.
    if (dy + child.size.height > 0 &&
        dy < size.height &&
        dx + child.size.width > 0 &&
        dx < size.width) {
      context.paintChild(child, offset + slotOffset);
    }
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final EditorLineParentData parentData =
        child.parentData! as EditorLineParentData;
    // Matches `paint`: the child is painted at `parentData.offset`. Anything
    // else here makes `globalToLocal` (and therefore every pointer position a
    // descendant handler sees) disagree with the painted position.
    final Offset slotPosition = _slotPosition(parentData);
    transform.translateByDouble(
      slotPosition.dx,
      slotPosition.dy,
      0.0,
      1.0,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    lastZoneHitTop = null;
    lastZoneHitHeight = null;
    lastZoneHitAccepted = false;
    // Upstream paints view zones in a *separate* container above the lines
    // (`ViewContentWidget.container` / the content widgets of the view zone
    // layer, DOM order after `linesContent`), so a press inside a zone hits the
    // zone, not the line it replaces. The rows container here holds both, so the
    // zone slots are hit first (in reverse paint order, like the rows below);
    // a zone whose child ignores the pointer falls through to the rows.
    RenderBox? child = _reversed ? firstChild : lastChild;
    while (child != null) {
      final EditorLineParentData parentData =
          child.parentData! as EditorLineParentData;
      if (parentData.isViewZone) {
        final Offset childOffset = _slotPosition(parentData);
        final double top = childOffset.dy;
        final double bottom = top + child.size.height;
        final bool inBand =
            position.dy >= top &&
            position.dy < bottom &&
            position.dx >= childOffset.dx &&
            position.dx < childOffset.dx + child.size.width;
        if (inBand) {
          lastZoneHitTop = top;
          lastZoneHitHeight = child.size.height;
        }
        if (_hitChildAt(result, child, childOffset, position)) {
          if (inBand) lastZoneHitAccepted = true;
          return true;
        }
      }
      child = _reversed ? childAfter(child) : childBefore(child);
    }
    // Rows may overlap in a reversed list, so walk from the top-most down.
    //
    // Zone slots are skipped: they were offered the point above, and offering
    // it again here would hit the zone's *content* as if it were a row — a
    // press on a zone whose content ignores the pointer has to fall through to
    // the rows, never back into the zone.
    child = _reversed ? firstChild : lastChild;
    while (child != null) {
      final EditorLineParentData parentData =
          child.parentData! as EditorLineParentData;
      if (parentData.isViewZone) {
        child = _reversed ? childAfter(child) : childBefore(child);
        continue;
      }
      final Offset childOffset = _slotPosition(parentData);
      if (_hitChildAt(result, child, childOffset, position)) return true;
      child = _reversed ? childAfter(child) : childBefore(child);
    }
    return false;
  }

  /// Offers [position] (in this container's coordinates) to [child], which is
  /// laid out at [childOffset], and records the child's entries in [result]
  /// when it accepts the point.
  bool _hitChildAt(
    BoxHitTestResult result,
    RenderBox child,
    Offset childOffset,
    Offset position,
  ) {
    return child.hitTest(result, position: position - childOffset);
  }

  /// The row whose box contains [position] (viewport coordinates), if any.
  RenderBox? rowAt(Offset position) {
    RenderBox? child = lastChild;
    while (child != null) {
      final EditorLineParentData parentData =
          child.parentData! as EditorLineParentData;
      final double dy = _slotPosition(parentData).dy;
      if (position.dy >= dy && position.dy < dy + child.size.height) {
        return child;
      }
      child = childBefore(child);
    }
    return null;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DoubleProperty('lineHeight', _lineHeight));
    properties.add(DoubleProperty('scrollOffset', _scrollOffset));
    properties.add(
      DoubleProperty('horizontalScrollOffset', _horizontalScrollOffset),
    );
    properties.add(IntProperty('rowCount', rowCount));
  }
}
