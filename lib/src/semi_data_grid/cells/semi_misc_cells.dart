// Ports of the remaining core cell renderers:
// - `cells/bubble-cell.tsx`
// - `cells/loading-cell.tsx`
// - `cells/protected-cell.tsx`
// - `cells/row-id-cell.tsx`
// - `cells/markdown-cell.tsx`
// - `cells/uri-cell.tsx`
// - `cells/drilldown-cell.tsx`
// - `cells/new-row-cell.tsx`
// - `cells/marker-cell.tsx`
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../common/semi_math.dart';
import '../common/semi_utils.dart';
import '../internal/data_grid/render/semi_draw_checkbox.dart';
import '../internal/data_grid/render/semi_draw_text.dart';
import '../internal/data_grid/semi_sprite_manager.dart';
import '../internal/data_grid_overlay_editor/private/semi_bubbles_overlay_editor.dart';
import '../internal/data_grid_overlay_editor/private/semi_drilldown_overlay_editor.dart';
import '../internal/data_grid_overlay_editor/private/semi_markdown_overlay_editor.dart';
import '../internal/data_grid_overlay_editor/private/semi_uri_overlay_editor.dart';
import '../internal/growing_entry/semi_growing_entry.dart';
import 'semi_cell_types.dart';

/// `makeAccessibilityStringForArray` (`common/utils.tsx`).
String makeAccessibilityStringForArray(List<String> data) => data.join(', ');

// ---------------------------------------------------------------------------
// BubbleCell (`bubble-cell.tsx`)
// ---------------------------------------------------------------------------

class SemiBubbleCellRenderer extends SemiCellRenderer {
  const SemiBubbleCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.bubble;

  @override
  double? measure(
    SemiGridCell cell,
    SemiDataGridTheme theme,
    SemiTextMetrics metrics,
  ) {
    final data = (cell as SemiBubbleCell).data;
    if (data.isEmpty) return theme.cellHorizontalPadding * 2;
    var bubblesWidth = 0.0;
    for (final s in data) {
      bubblesWidth +=
          metrics.width(s, theme.baseTextStyle) +
          theme.bubblePadding * 2 +
          theme.bubbleMargin;
    }
    return bubblesWidth + 2 * theme.cellHorizontalPadding - theme.bubbleMargin;
  }

  @override
  void draw(SemiDrawCellArgs args) =>
      drawBubbles(args, (args.cell as SemiBubbleCell).data);

  /// `drawBubbles` (`bubble-cell.tsx:36-80`).
  void drawBubbles(SemiDrawCellArgs args, List<String> data) {
    final rect = args.rect;
    final theme = args.theme;
    final canvas = args.canvas;
    final metrics = args.metrics ?? SemiTextMetrics();
    final w = rect.width;
    final h = rect.height;

    var renderX = rect.x + theme.cellHorizontalPadding;

    final renderBoxes = <({double x, double width})>[];
    for (final s in data) {
      if (renderX > rect.x + w) break;
      final textWidth = metrics.width(s, theme.baseTextStyle);
      renderBoxes.add((x: renderX, width: textWidth));
      renderX += textWidth + theme.bubblePadding * 2 + theme.bubbleMargin;
    }

    final bubbles = Path();
    for (final box in renderBoxes) {
      bubbles.addPath(
        roundedRectPath(
          SemiRectangle(
            x: box.x,
            y: rect.y + (h - theme.bubbleHeight) / 2,
            width: box.width + theme.bubblePadding * 2,
            height: theme.bubbleHeight,
          ),
          theme.roundingRadius ?? theme.bubbleHeight / 2,
        ),
        Offset.zero,
      );
    }
    canvas.drawPath(
      bubbles,
      Paint()
        ..color = args.highlighted
            ? theme.bgBubbleSelected
            : theme.bgBubble,
    );

    for (var i = 0; i < renderBoxes.length; i++) {
      final box = renderBoxes[i];
      final style = theme.baseTextStyle.copyWith(color: theme.textBubble);
      final painter = metrics.painter(data[i], style);
      painter.paint(
        canvas,
        Offset(box.x + theme.bubblePadding, rect.y + h / 2 - painter.height / 2),
      );
    }
  }

  /// `provideEditor` (`bubble-cell.tsx:24-26`).
  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor(
      (props) => SemiBubblesOverlayEditor(
        bubbles: (props.value as SemiBubbleCell).data,
        theme: props.theme,
      ),
    );
  }

  @override
  String getAccessibilityString(SemiGridCell cell) =>
      makeAccessibilityStringForArray((cell as SemiBubbleCell).data);
}

// ---------------------------------------------------------------------------
// LoadingCell (`loading-cell.tsx`)
// ---------------------------------------------------------------------------

/// `getRandomNumber` (`loading-cell.tsx:7-16`): xorshift seeded by position so
/// skeletons stay stable across frames.
double getLoadingRandomNumber(int x, int y) {
  var seed = x * 49632 + y * 325176;
  seed ^= seed << 13;
  seed ^= seed >> 17;
  seed ^= seed << 5;
  return (seed / 0xFFFFFFFF) * 2;
}

class SemiLoadingCellRenderer extends SemiCellRenderer {
  const SemiLoadingCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.loading;

  @override
  double? measure(
    SemiGridCell cell,
    SemiDataGridTheme theme,
    SemiTextMetrics metrics,
  ) => 120;

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiLoadingCell;
    final skeletonWidth = cell.skeletonWidth;
    if (skeletonWidth == null || skeletonWidth == 0) return;

    final rect = args.rect;
    final theme = args.theme;
    var width = skeletonWidth;
    final variability = cell.skeletonWidthVariability;
    if (variability != null && variability > 0) {
      width += (getLoadingRandomNumber(args.col, args.row) * variability)
          .roundToDouble();
    }

    final hpad = theme.cellHorizontalPadding;
    if (width + hpad * 2 >= rect.width) {
      width = rect.width - hpad * 2 - 1;
    }
    final rectHeight =
        cell.skeletonHeight ??
        math.min(18.0, rect.height - 2 * theme.cellVerticalPadding);

    args.canvas.drawPath(
      roundedRectPath(
        SemiRectangle(
          x: rect.x + hpad,
          y: rect.y + (rect.height - rectHeight) / 2,
          width: width,
          height: rectHeight,
        ),
        theme.roundingRadius ?? 3,
      ),
      Paint()..color = theme.bgCellMedium,
    );
  }
}

// ---------------------------------------------------------------------------
// ProtectedCell (`protected-cell.tsx`)
// ---------------------------------------------------------------------------

class SemiProtectedCellRenderer extends SemiCellRenderer {
  const SemiProtectedCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.protected;

  @override
  void draw(SemiDrawCellArgs args) {
    final rect = args.rect;
    final theme = args.theme;
    final canvas = args.canvas;
    final paint = Paint()
      ..color = theme.borderColor
      ..strokeWidth = 1;

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(rect.x, rect.y, rect.width, rect.height));
    // Upstream draws 45° hatching every 6px; the star overlay is drawn on top
    // by the same renderer.
    for (var x = rect.x - rect.height; x < rect.x + rect.width; x += 6) {
      canvas.drawLine(
        Offset(x, rect.y),
        Offset(x + rect.height, rect.y + rect.height),
        paint,
      );
    }
    canvas.restore();

    final star = Path()
      ..moveTo(rect.x + rect.width / 2, rect.y + rect.height / 2 - 5)
      ..lineTo(rect.x + rect.width / 2 + 1.4, rect.y + rect.height / 2 - 1.4)
      ..lineTo(rect.x + rect.width / 2 + 5, rect.y + rect.height / 2 - 1.4)
      ..lineTo(rect.x + rect.width / 2 + 2.2, rect.y + rect.height / 2 + 0.8)
      ..lineTo(rect.x + rect.width / 2 + 3.2, rect.y + rect.height / 2 + 5)
      ..lineTo(rect.x + rect.width / 2, rect.y + rect.height / 2 + 2.4)
      ..lineTo(rect.x + rect.width / 2 - 3.2, rect.y + rect.height / 2 + 5)
      ..lineTo(rect.x + rect.width / 2 - 2.2, rect.y + rect.height / 2 + 0.8)
      ..lineTo(rect.x + rect.width / 2 - 5, rect.y + rect.height / 2 - 1.4)
      ..lineTo(rect.x + rect.width / 2 - 1.4, rect.y + rect.height / 2 - 1.4)
      ..close();
    canvas.drawPath(star, Paint()..color = theme.textLight);
  }
}

// ---------------------------------------------------------------------------
// RowIDCell (`row-id-cell.tsx`)
// ---------------------------------------------------------------------------

class SemiRowIdCellRenderer extends SemiCellRenderer {
  const SemiRowIdCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.rowID;

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiRowIdCell;
    final theme = args.theme;
    final metrics = args.metrics ?? SemiTextMetrics();
    final painter = metrics.painter(
      cell.data,
      theme.baseTextStyle.copyWith(color: theme.textMedium),
      maxWidth: math.max(1, args.rect.width - theme.cellHorizontalPadding * 2),
      ellipsis: true,
    );
    painter.paint(
      args.canvas,
      Offset(
        args.rect.x + theme.cellHorizontalPadding,
        args.rect.y + args.rect.height / 2 - painter.height / 2,
      ),
    );
  }

  /// `provideEditor` (`row-id-cell.tsx:16-34`). The upstream widget sets
  /// `disabled={value.readonly !== false}`, so the entry is read-only unless
  /// `readonly: false` is passed explicitly.
  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor((props) {
      final value = props.value as SemiRowIdCell;
      return SemiGrowingEntry(
        value: value.data,
        highlight: props.isHighlighted,
        autoFocus: !value.readonly,
        disabled: value.readonly != false,
        validatedSelection: null,
        onChange: (text) => props.onChange(value.copyWith(data: text)),
      );
    });
  }

  @override
  double? measure(
    SemiGridCell cell,
    SemiDataGridTheme theme,
    SemiTextMetrics metrics,
  ) =>
      metrics.width((cell as SemiRowIdCell).data, theme.baseTextStyle) +
      theme.cellHorizontalPadding * 2;

  @override
  String getAccessibilityString(SemiGridCell cell) =>
      (cell as SemiRowIdCell).data;
}

// ---------------------------------------------------------------------------
// MarkdownCell (`markdown-cell.tsx`)
// ---------------------------------------------------------------------------

class SemiMarkdownCellRenderer extends SemiCellRenderer {
  const SemiMarkdownCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.markdown;

  /// Canvas side of the markdown renderer draws the raw text; the rendered
  /// markdown preview lives in the overlay editor upstream (`MarkdownDiv`).
  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiMarkdownCell;
    drawTextCell(args, cell.data, contentAlign: cell.contentAlign);
  }

  /// `provideEditor` (`markdown-cell.tsx:23-44`).
  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor((props) {
      final value = props.value as SemiMarkdownCell;
      return SemiMarkdownOverlayEditor(
        value: value,
        targetWidth: props.target.width,
        forceEditMode: props.forceEditMode,
        validatedSelection: null,
        onChange: (text) => props.onChange(value.copyWith(data: text)),
        onFinishedEditing: (newValue) =>
            props.onFinishedEditing(newValue, null),
      );
    });
  }

  @override
  SemiGridCell? onDelete(SemiGridCell cell) =>
      (cell as SemiMarkdownCell).copyWith(data: '');

  @override
  SemiGridCell? onPaste(
    String toPaste,
    SemiGridCell cell,
    SemiPasteDetails details,
  ) {
    final markdown = cell as SemiMarkdownCell;
    if (toPaste == markdown.data) return null;
    return markdown.copyWith(data: toPaste);
  }

  @override
  String getAccessibilityString(SemiGridCell cell) =>
      (cell as SemiMarkdownCell).data;
}

// ---------------------------------------------------------------------------
// UriCell (`uri-cell.tsx`)
// ---------------------------------------------------------------------------

class SemiUriCellRenderer extends SemiCellRenderer {
  const SemiUriCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.uri;

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiUriCell;
    final theme = args.theme;
    final metrics = args.metrics ?? SemiTextMetrics();
    final display = cell.displayData ?? cell.data;
    final style = theme.baseTextStyle.copyWith(color: theme.linkColor);
    final painter = metrics.painter(
      display,
      style,
      maxWidth: math.max(1, args.rect.width - theme.cellHorizontalPadding * 2),
      ellipsis: true,
    );
    final dx = switch (cell.contentAlign) {
      SemiContentAlign.right =>
        args.rect.x + args.rect.width - theme.cellHorizontalPadding - painter.width,
      SemiContentAlign.center =>
        args.rect.x + args.rect.width / 2 - painter.width / 2,
      _ => args.rect.x + theme.cellHorizontalPadding,
    };
    final dy = args.rect.y + args.rect.height / 2 - painter.height / 2;

    // `if (overrideCursor !== undefined && isLinky && hoverX !== undefined)`
    // (`uri-cell.tsx:71-77`): hovering the link text switches to a pointer.
    final hoverX = args.hoverX;
    final hoverY = args.hoverY;
    final override = args.overrideCursor;
    if (override != null &&
        cell.hoverEffect &&
        cell.onClickUri != null &&
        hoverX != null &&
        hoverY != null) {
      final cellX = dx - args.rect.x;
      final cellY = dy - args.rect.y;
      if (hoverX >= cellX - 4 &&
          hoverX <= cellX - 4 + painter.width + 8 &&
          hoverY >= cellY - 4 &&
          hoverY <= cellY - 4 + painter.height + 8) {
        override(SystemMouseCursors.click);
      }
    }

    painter.paint(args.canvas, Offset(dx, dy));
    args.canvas.drawLine(
      Offset(dx, dy + painter.height - 1),
      Offset(dx + painter.width, dy + painter.height - 1),
      Paint()
        ..color = theme.linkColor
        ..strokeWidth = 1,
    );
  }

  @override
  double? measure(
    SemiGridCell cell,
    SemiDataGridTheme theme,
    SemiTextMetrics metrics,
  ) {
    final uri = cell as SemiUriCell;
    return metrics.width(uri.displayData ?? uri.data, theme.baseTextStyle) +
        theme.cellHorizontalPadding * 2;
  }

  /// `provideEditor` (`uri-cell.tsx:130-151`).
  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    final uriCell = cell as SemiUriCell;
    return SemiComponentEditor((props) {
      final value = props.value as SemiUriCell;
      return SemiUriOverlayEditor(
        uri: value.data,
        preview: value.displayData ?? value.data,
        readonly: value.readonly,
        forceEditMode: props.forceEditMode ||
            (uriCell.hoverEffect && uriCell.onClickUri != null),
        validatedSelection: null,
        // Upstream writes only `data` (`uri-cell.tsx:146-148`); the preview
        // comes from `displayData`, so it has to follow the edit.
        onChange: (text) =>
            props.onChange(value.copyWith(data: text, displayData: text)),
      );
    });
  }

  @override
  SemiGridCell? onDelete(SemiGridCell cell) =>
      (cell as SemiUriCell).copyWith(data: '', displayData: '');

  @override
  bool get needsHoverPosition => true;

  /// `needsHover` is a predicate upstream (`needsHover: uriCell =>
  /// uriCell.hoverEffect === true`, `uri-cell.tsx:68`).
  @override
  bool needsHoverFor(SemiGridCell cell) =>
      cell is SemiUriCell && cell.hoverEffect;

  /// `isOverLinkText` (`uri-cell.tsx:36-59`): the link only counts as
  /// clickable when the cell opts into `hoverEffect` *and* has a callback,
  /// and the pointer has to sit inside the text box grown by 4px per side.
  bool _isOverLinkText(SemiCellEventArgs e) {
    final cell = e.cell;
    if (cell is! SemiUriCell) return false;
    if (!cell.hoverEffect || cell.onClickUri == null) return false;

    final bounds = e.bounds;
    final text = cell.displayData ?? cell.data;
    final metrics = SemiTextMetrics();
    final painter = metrics.painter(text, e.theme.baseTextStyle);
    final textWidth = painter.width;
    final textHeight = painter.height;

    // `getTextRect` (`uri-cell.tsx:17-33`): x is relative to the cell.
    double x = e.theme.cellHorizontalPadding;
    if (cell.contentAlign == SemiContentAlign.right) {
      x = bounds.width - textWidth - e.theme.cellHorizontalPadding;
    } else if (cell.contentAlign == SemiContentAlign.center) {
      x = bounds.width / 2 - textWidth / 2;
    }
    final y = bounds.height / 2 - textHeight / 2;

    return pointInRect(
      SemiRectangle(
        x: x - 4,
        y: y - 4,
        width: textWidth + 8,
        height: textHeight + 8,
      ),
      e.posX,
      e.posY,
    );
  }

  /// `onSelect` (`uri-cell.tsx:104-108`): clicking the link text must not
  /// move the selection.
  @override
  void onSelect(SemiCellEventArgs args) {
    if (_isOverLinkText(args)) args.preventDefault?.call();
  }

  /// `onClick` (`uri-cell.tsx:109-116`).
  @override
  SemiGridCell? onClick(SemiCellEventArgs args) {
    if (_isOverLinkText(args)) {
      (args.cell as SemiUriCell).onClickUri?.call(
        args.location,
        (args.cell as SemiUriCell).data,
      );
    }
    return null;
  }

  @override
  SemiGridCell? onPaste(
    String toPaste,
    SemiGridCell cell,
    SemiPasteDetails details,
  ) {
    final uri = cell as SemiUriCell;
    if (toPaste == uri.data) return null;
    return uri.copyWith(
      data: toPaste,
      displayData: details.formattedString ?? uri.displayData,
    );
  }

  @override
  String getAccessibilityString(SemiGridCell cell) =>
      (cell as SemiUriCell).data;
}

// ---------------------------------------------------------------------------
// DrilldownCell (`drilldown-cell.tsx`)
// ---------------------------------------------------------------------------

class SemiDrilldownCellRenderer extends SemiCellRenderer {
  const SemiDrilldownCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.drilldown;

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiDrilldownCell;
    final rect = args.rect;
    final theme = args.theme;
    final metrics = args.metrics ?? SemiTextMetrics();
    final canvas = args.canvas;
    var renderX = rect.x + theme.cellHorizontalPadding;

    for (final item in cell.data) {
      if (renderX > rect.x + rect.width) break;
      final textWidth = metrics.width(item.text, theme.baseTextStyle);
      final pillWidth = textWidth + theme.bubblePadding * 2;

      canvas.drawPath(
        roundedRectPath(
          SemiRectangle(
            x: renderX,
            y: rect.y + (rect.height - theme.bubbleHeight) / 2,
            width: pillWidth,
            height: theme.bubbleHeight,
          ),
          theme.roundingRadius ?? theme.bubbleHeight / 2,
        ),
        Paint()..color = theme.bgBubble,
      );
      canvas.drawPath(
        roundedRectPath(
          SemiRectangle(
            x: renderX,
            y: rect.y + (rect.height - theme.bubbleHeight) / 2,
            width: pillWidth,
            height: theme.bubbleHeight,
          ),
          theme.roundingRadius ?? theme.bubbleHeight / 2,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = theme.drilldownBorder,
      );
      final painter = metrics.painter(
        item.text,
        theme.baseTextStyle.copyWith(color: theme.textBubble),
      );
      painter.paint(
        canvas,
        Offset(
          renderX + theme.bubblePadding,
          rect.y + rect.height / 2 - painter.height / 2,
        ),
      );
      renderX += pillWidth + theme.bubbleMargin;
    }
  }

  /// `provideEditor` (`drilldown-cell.tsx:33-36`).
  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor((props) {
      final value = props.value as SemiDrilldownCell;
      return SemiDrilldownOverlayEditor(
        drilldowns: value.data,
        theme: props.theme,
      );
    });
  }

  @override
  double? measure(
    SemiGridCell cell,
    SemiDataGridTheme theme,
    SemiTextMetrics metrics,
  ) {
    final drilldown = cell as SemiDrilldownCell;
    var width = 0.0;
    for (final item in drilldown.data) {
      width +=
          metrics.width(item.text, theme.baseTextStyle) +
          theme.bubblePadding * 2 +
          theme.bubbleMargin;
    }
    return width + 2 * theme.cellHorizontalPadding - theme.bubbleMargin;
  }

  @override
  String getAccessibilityString(SemiGridCell cell) => (cell as SemiDrilldownCell)
      .data
      .map((d) => d.text)
      .join(', ');
}

// ---------------------------------------------------------------------------
// MarkerCell (`marker-cell.tsx`)
// ---------------------------------------------------------------------------

class SemiMarkerCellRenderer extends SemiCellRenderer {
  const SemiMarkerCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.marker;

  @override
  bool get needsHover => true;

  @override
  bool get needsHoverPosition => true;

  /// `measure: () => 44` (`marker-cell.tsx:10`).
  @override
  double? measure(
    SemiGridCell cell,
    SemiDataGridTheme theme,
    SemiTextMetrics metrics,
  ) => 44;

  @override
  void draw(SemiDrawCellArgs args) {
    // `drawMarkerRowCell` (`marker-cell.tsx:51-109`).
    final cell = args.cell as SemiMarkerCell;
    final rect = args.rect;
    final theme = args.theme;
    final canvas = args.canvas;
    final hover = args.hoverAmount;

    final drawCheckbox =
        cell.markerKind == SemiMarkerKind.checkbox ||
        cell.markerKind == SemiMarkerKind.both ||
        (cell.markerKind == SemiMarkerKind.checkboxVisible && hover > 0);
    final drawNumber =
        cell.markerKind == SemiMarkerKind.number ||
        cell.markerKind == SemiMarkerKind.both;

    if (drawCheckbox) {
      // A checkbox that is not checked ramps in with hover; a checked one is
      // always opaque (`checkedboxAlpha`). The drag handle pushes the box
      // right so the grip has room (`offsetAmount`).
      // `checkedboxAlpha` (`marker-cell.tsx:62`): checked is always opaque,
      // `checkbox-visible` ramps 0.6→1 with hover, the rest ramps 0→1.
      final checked = cell.checked == SemiBooleanValue.checked;
      final alpha = checked
          ? 1.0
          : cell.markerKind == SemiMarkerKind.checkboxVisible
          ? 0.6 + 0.4 * hover
          : hover;
      if (alpha > 0) {
        final offsetAmount = cell.drawHandle
            ? 7 * (checked ? hover : 1.0)
            : 0.0;
        canvas.saveLayer(
          Rect.fromLTWH(rect.x, rect.y, rect.width, rect.height),
          Paint()
            ..color = const Color(0xFFFFFFFF).withValues(alpha: alpha),
        );
        drawCheckboxShape(
          canvas,
          theme,
          cell.checked,
          cell.drawHandle ? rect.x + offsetAmount : rect.x,
          rect.y,
          cell.drawHandle ? rect.width - offsetAmount : rect.width,
          rect.height,
          style: cell.checkboxStyle,
          highlighted: args.highlighted,
          hoverX: args.hoverX ?? -20,
          hoverY: args.hoverY ?? -20,
        );
        canvas.restore();

        if (cell.drawHandle) {
          // Grip: two columns of three 2×2 dots, visible with hover
          // (`marker-cell.tsx:84-95`).
          if (hover > 0) {
            final paint = Paint()
              ..color = theme.textLight.withValues(alpha: hover);
            for (final xOffset in const [3.0, 6.0]) {
              for (final yOffset in const [-5.0, -1.0, 3.0]) {
                canvas.drawRect(
                  Rect.fromLTWH(
                    rect.x + xOffset,
                    rect.y + rect.height / 2 + yOffset,
                    2,
                    2,
                  ),
                  paint,
                );
              }
            }
          }
        }
      }
    }
    if (drawNumber &&
        (cell.markerKind == SemiMarkerKind.number ||
            cell.checked == SemiBooleanValue.unchecked)) {
      final metrics = args.metrics ?? SemiTextMetrics();
      var alpha = 1.0;
      if (cell.markerKind == SemiMarkerKind.both) alpha = 1 - hover;
      if (alpha > 0) {
        // `const text = index.toString()` (`marker-cell.tsx:106`) where
        // `index` is `cell.row`, already offset by `rowMarkerStartIndex`.
        final painter = metrics.painter(
          '${cell.row}',
          theme.markerTextStyle.copyWith(
            color: theme.textLight.withValues(alpha: alpha),
          ),
        );
        painter.paint(
          canvas,
          Offset(
            rect.x + rect.width / 2 - painter.width / 2,
            rect.y + rect.height / 2 - painter.height / 2,
          ),
        );
      }
    }
  }
}

/// Shared box drawing used by both the boolean cell and the marker cell; keeps
/// `drawCheckbox`'s import in this file explicit.
void drawCheckboxShape(
  Canvas canvas,
  SemiDataGridTheme theme,
  SemiBooleanValue checked,
  double x,
  double y,
  double width,
  double height, {
  SemiMarkerCheckboxStyle style = SemiMarkerCheckboxStyle.square,
  bool highlighted = false,
  double hoverX = -20,
  double hoverY = -20,
}) => drawCheckbox(
  canvas,
  theme,
  checked,
  x,
  y,
  width,
  height,
  style: style,
  highlighted: highlighted,
  hoverX: hoverX,
  hoverY: hoverY,
);

/// `getSquareXPosFromAlign` is also used by the marker's hit test.
bool isOverMarkerCheckbox({
  required SemiMarkerCell cell,
  required double posX,
  required double posY,
  required SemiRectangle bounds,
  required SemiDataGridTheme theme,
}) {
  final width = bounds.width;
  final height = bounds.height;
  final maxWidth = theme.checkboxMaxSize;
  final checkBoxWidth = getSquareWidth(
    maxWidth,
    height,
    theme.cellVerticalPadding,
  );
  final x = getSquareXPosFromAlign(
    SemiContentAlign.center,
    bounds.x,
    width,
    theme.cellHorizontalPadding,
    checkBoxWidth,
  );
  final bb = getSquareBb(x, (bounds.y + height / 2).floorToDouble(), checkBoxWidth);
  return pointIsWithinBb(bounds.x + posX, bounds.y + posY, bb);
}

// ---------------------------------------------------------------------------
// NewRowCell (`new-row-cell.tsx`)
// ---------------------------------------------------------------------------

class SemiNewRowCellRenderer extends SemiCellRenderer {
  const SemiNewRowCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.newRow;

  @override
  bool get needsHover => true;

  @override
  void draw(SemiDrawCellArgs args) {
    // `drawNewRowCell` (`new-row-cell.tsx:14-58`).
    final cell = args.cell as SemiNewRowCell;
    final rect = args.rect;
    final theme = args.theme;
    final metrics = args.metrics ?? SemiTextMetrics();
    final canvas = args.canvas;
    final hover = args.hoverAmount;

    // The tinted hover plate, one pixel in so the grid lines survive.
    if (hover > 0) {
      canvas.drawRect(
        Rect.fromLTWH(rect.x + 1, rect.y + 1, rect.width, rect.height - 2),
        Paint()
          ..color = theme.bgHeaderHovered.withValues(alpha: hover),
      );
    }

    // `const alwaysShowIcon = data !== ""` — a hint pins the icon opaque.
    final alwaysShowIcon = cell.hint.isNotEmpty;
    var textX = 0.0;

    final icon = cell.icon;
    final spriteManager = args.spriteManager;
    if (icon != null && spriteManager != null) {
      const padding = 8.0;
      final size = rect.height - padding;
      spriteManager.drawSprite(
        icon,
        SemiSpriteVariant.normal,
        canvas,
        rect.x + padding / 2,
        rect.y + padding / 2,
        size,
        theme,
        alwaysShowIcon ? 1 : hover,
      );
      textX = size;
    } else {
      // No sprite: the plus is drawn as two rounded 2px strokes, growing in
      // from 12px as the row fades in.
      textX = 24;
      final finalLineSize = 12.0;
      final lineSize = alwaysShowIcon ? finalLineSize : hover * finalLineSize;
      final xTranslate = alwaysShowIcon ? 0.0 : (1 - hover) * finalLineSize * 0.5;
      final padPlus = theme.cellHorizontalPadding + 4;
      if (lineSize > 0) {
        final cx = rect.x + padPlus + xTranslate + lineSize * 0.5;
        final cy = rect.y + rect.height / 2;
        final half = lineSize * 0.5;
        final paint = Paint()
          ..color = theme.bgIconHeader
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(cx - half, cy),
          Offset(cx + half, cy),
          paint,
        );
        canvas.drawLine(
          Offset(cx, cy - half),
          Offset(cx, cy + half),
          paint,
        );
      }
    }

    final hint = cell.hint;
    if (hint.isEmpty) return;
    final painter = metrics.painter(
      hint,
      theme.baseTextStyle.copyWith(color: theme.textMedium),
      maxWidth: math.max(
        1,
        rect.right - theme.cellHorizontalPadding - textX - rect.x,
      ),
      ellipsis: true,
    );
    painter.paint(
      canvas,
      Offset(
        rect.x + textX + theme.cellHorizontalPadding + 0.5,
        rect.y + rect.height / 2 - painter.height / 2,
      ),
    );
  }

  /// `measure: () => 200` (`new-row-cell.tsx:9`).
  @override
  double? measure(
    SemiGridCell cell,
    SemiDataGridTheme theme,
    SemiTextMetrics metrics,
  ) => 200;
}
