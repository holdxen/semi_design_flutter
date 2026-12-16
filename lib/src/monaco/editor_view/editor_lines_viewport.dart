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
/// Extends [ContainerBoxParentData] because the container mixins require it —
/// `offset` itself is unused (the row's position lives in [offsetY] so it can be
/// negative while scrolling without fighting the parent-data API).
class EditorLineParentData extends ContainerBoxParentData<RenderBox> {
  /// Top edge of the row, in the container's coordinate space.
  double offsetY = 0;

  /// Row height supplied by the slot, or null to use the container's fixed
  /// `lineHeight`.
  double? height;

  @override
  String toString() =>
      'offsetY=$offsetY${height == null ? '' : ', height=$height'}';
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
    required super.child,
  });

  final double offsetY;
  final double? height;

  @override
  void applyParentData(RenderObject renderObject) {
    final Object parentData = renderObject.parentData!;
    if (parentData is EditorLineParentData) {
      if (parentData.offsetY != offsetY || parentData.height != height) {
        parentData.offsetY = offsetY;
        parentData.height = height;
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
    // Scrolling moves existing children, so only a repaint is needed.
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
  }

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
    RenderBox? child = firstChild;
    while (child != null) {
      final EditorLineParentData parentData =
          child.parentData! as EditorLineParentData;
      final double dy = parentData.offsetY - _scrollOffset;
      final double dx = -_horizontalScrollOffset;
      // Skip rows fully outside the viewport: they cost nothing to paint. The
      // horizontal test is one-sided because a row can start off-screen to the left
      // (scrolled past its first character) and still have visible text.
      if (dy + child.size.height > 0 &&
          dy < size.height &&
          dx + child.size.width > 0 &&
          dx < size.width) {
        context.paintChild(child, Offset(offset.dx + dx, offset.dy + dy));
      }
      child = childAfter(child);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    // Rows may overlap in a reversed list, so walk from the top-most down.
    RenderBox? child = _reversed ? firstChild : lastChild;
    Offset local = position;
    while (child != null) {
      final EditorLineParentData parentData =
          child.parentData! as EditorLineParentData;
      final Offset childOffset = Offset(
        -_horizontalScrollOffset,
        parentData.offsetY - _scrollOffset,
      );
      final bool hit = result.addWithPaintOffset(
        offset: childOffset,
        position: local,
        hitTest: (BoxHitTestResult r, Offset transformed) =>
            child!.hitTest(r, position: transformed),
      );
      if (hit) return true;
      child = _reversed ? childAfter(child) : childBefore(child);
    }
    return false;
  }

  /// The row whose box contains [position] (viewport coordinates), if any.
  RenderBox? rowAt(Offset position) {
    RenderBox? child = lastChild;
    while (child != null) {
      final EditorLineParentData parentData =
          child.parentData! as EditorLineParentData;
      final double dy = parentData.offsetY - _scrollOffset;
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
