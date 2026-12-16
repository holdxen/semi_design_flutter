import 'package:flutter/widgets.dart';

import '../internal/data_grid/semi_types.dart';
import 'semi_cell_types.dart';

const double _depthShift = 16;

/// `TreeViewCellProps` (`tree-view-cell.tsx:11-18`).
@immutable
class SemiTreeViewCellData {
  const SemiTreeViewCellData({
    required this.text,
    required this.isOpen,
    required this.canOpen,
    required this.depth,
    this.onClickOpener,
  });

  final String text;
  final bool isOpen;
  final bool canOpen;
  final int depth;
  final SemiTreeViewCell? Function(SemiTreeViewCell cell)? onClickOpener;

  SemiTreeViewCellData copyWith({
    String? text,
    bool? isOpen,
    bool? canOpen,
    int? depth,
  }) => SemiTreeViewCellData(
    text: text ?? this.text,
    isOpen: isOpen ?? this.isOpen,
    canOpen: canOpen ?? this.canOpen,
    depth: depth ?? this.depth,
    onClickOpener: onClickOpener,
  );
}

/// `TreeViewCell` (`tree-view-cell.tsx:20`).
class SemiTreeViewCell extends SemiCustomCell<SemiTreeViewCellData> {
  const SemiTreeViewCell({
    required SemiTreeViewCellData data,
    bool readonly = true,
    super.allowOverlay = false,
    super.lastUpdated,
    super.style,
    super.themeOverride,
    super.span,
    super.contentAlign,
    super.cursor,
    super.activationBehaviorOverride,
  }) : super(data: data, copyData: '', readonly: readonly);

  @override
  SemiTreeViewCell withSpan(SemiSpan span) => SemiTreeViewCell(
    data: data,
    readonly: readonly,
    allowOverlay: allowOverlay,
    lastUpdated: lastUpdated,
    style: style,
    themeOverride: themeOverride,
    span: span,
    contentAlign: contentAlign,
    cursor: cursor,
    activationBehaviorOverride: activationBehaviorOverride,
  );
}

bool _isOverIcon(
  double posX,
  double posY,
  double inset,
  SemiDataGridTheme theme,
  double height,
) {
  return posX >= inset + theme.cellHorizontalPadding - 4 &&
      posX <= inset + theme.cellHorizontalPadding + 18 &&
      posY >= height / 2 - 9 &&
      posY <= height / 2 + 9;
}

/// `TreeViewCell` renderer (`tree-view-cell.tsx:22-87`).
class SemiTreeViewCellRenderer
    extends SemiCustomRenderer<SemiTreeViewCellData> {
  const SemiTreeViewCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.custom;

  @override
  bool get needsHover => true;

  @override
  bool get needsHoverPosition => true;

  @override
  bool isMatch(SemiCustomCell cell) => cell.data is SemiTreeViewCellData;

  @override
  double? measure(
    SemiGridCell cell,
    SemiDataGridTheme theme,
    SemiTextMetrics metrics,
  ) {
    final data = (cell as SemiCustomCell<SemiTreeViewCellData>).data;
    return metrics.width(data.text, theme.baseTextStyle) +
        theme.cellHorizontalPadding * 2 +
        (data.depth + 2) * _depthShift;
  }

  @override
  SemiGridCell? onClick(SemiCellEventArgs args) {
    final cell = args.cell as SemiCustomCell<SemiTreeViewCellData>;
    final data = cell.data;
    if (!data.canOpen || data.onClickOpener == null) return null;
    final inset = data.depth * _depthShift;
    if (_isOverIcon(
      args.posX,
      args.posY,
      inset,
      args.theme,
      args.bounds.height,
    )) {
      return data.onClickOpener!(cell as SemiTreeViewCell);
    }
    return null;
  }

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiCustomCell<SemiTreeViewCellData>;
    final data = cell.data;
    final theme = args.theme;
    final rect = args.rect;
    final inset = data.depth * _depthShift;
    final midLine = rect.y + rect.height / 2;

    if (data.canOpen) {
      final overIcon = _isOverIcon(
        args.hoverX ?? 0,
        args.hoverY ?? 0,
        inset,
        theme,
        rect.height,
      );
      final path = Path();
      if (data.isOpen) {
        path
          ..moveTo(inset + rect.x + theme.cellHorizontalPadding, midLine - 2.5)
          ..lineTo(
            inset + rect.x + theme.cellHorizontalPadding + 5,
            midLine + 2.5,
          )
          ..lineTo(
            inset + rect.x + theme.cellHorizontalPadding + 10,
            midLine - 2.5,
          );
      } else {
        path
          ..moveTo(
            inset + rect.x + theme.cellHorizontalPadding + 2.5,
            midLine - 5,
          )
          ..lineTo(inset + rect.x + theme.cellHorizontalPadding + 7.5, midLine)
          ..lineTo(
            inset + rect.x + theme.cellHorizontalPadding + 2.5,
            midLine + 5,
          );
      }
      args.canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = overIcon ? theme.textMedium : theme.textLight,
      );
      if (overIcon) args.overrideCursor?.call(SystemMouseCursors.click);
    }

    final metrics = args.metrics ?? SemiTextMetrics();
    final painter = metrics.painter(
      data.text,
      theme.baseTextStyle.copyWith(color: theme.textDark),
    );
    painter.paint(
      args.canvas,
      Offset(
        16 + rect.x + inset + theme.cellHorizontalPadding + 0.5,
        midLine - painter.height / 2,
      ),
    );
  }
}
