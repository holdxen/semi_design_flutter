import 'package:flutter/widgets.dart';

import '../internal/data_grid/semi_types.dart';
import 'semi_cell_types.dart';

/// `PackedColor` (`button-cell.tsx:13`): a normal color and an optional hover
/// color.
@immutable
class SemiButtonTint {
  const SemiButtonTint(this.normal, [this.hover]);

  final Color normal;
  final Color? hover;

  Color at(double amount) => Color.lerp(normal, hover ?? normal, amount)!;
}

/// `ButtonCellProps` (`button-cell.tsx:15-23`).
@immutable
class SemiButtonCellData {
  const SemiButtonCellData({
    required this.title,
    this.onClick,
    this.backgroundColor,
    this.color,
    this.borderColor,
    this.borderRadius,
  });

  final String title;
  final void Function()? onClick;
  final SemiButtonTint? backgroundColor;
  final SemiButtonTint? color;
  final SemiButtonTint? borderColor;
  final double? borderRadius;
}

/// `ButtonCell` (`button-cell.tsx:25`).
class SemiButtonCell extends SemiCustomCell<SemiButtonCellData> {
  const SemiButtonCell({
    required SemiButtonCellData data,
    super.allowOverlay = false,
    super.lastUpdated,
    super.style,
    super.themeOverride,
    super.span,
    super.contentAlign,
    super.cursor,
    super.activationBehaviorOverride,
  }) : super(data: data, copyData: '', readonly: true);

  @override
  SemiButtonCell withSpan(SemiSpan span) => SemiButtonCell(
    data: data,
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

class _ButtonDrawState {
  const _ButtonDrawState({required this.hovered, required this.animationStart});

  final bool hovered;
  final int animationStart;
}

bool _isOverButton(
  SemiRectangle bounds,
  double? posX,
  double? posY,
  SemiDataGridTheme theme,
) {
  final x = (bounds.x + theme.cellHorizontalPadding + 1).floorToDouble();
  final y = (bounds.y + theme.cellVerticalPadding + 1).floorToDouble();
  final width = (bounds.width - theme.cellHorizontalPadding * 2 - 1)
      .ceilToDouble();
  final height = (bounds.height - theme.cellVerticalPadding * 2 - 1)
      .ceilToDouble();
  return posX != null &&
      posY != null &&
      posX + bounds.x >= x &&
      posX + bounds.x < x + width &&
      posY + bounds.y >= y &&
      posY + bounds.y < y + height;
}

/// `ButtonCell` renderer (`button-cell.tsx:43-132`).
class SemiButtonCellRenderer extends SemiCustomRenderer<SemiButtonCellData> {
  const SemiButtonCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.custom;

  @override
  bool get needsHover => true;

  @override
  bool get needsHoverPosition => true;

  @override
  bool isMatch(SemiCustomCell cell) => cell.data is SemiButtonCellData;

  @override
  void onSelect(SemiCellEventArgs args) => args.preventDefault?.call();

  @override
  SemiGridCell? onClick(SemiCellEventArgs args) {
    final cell = args.cell as SemiCustomCell<SemiButtonCellData>;
    if (_isOverButton(args.bounds, args.posX, args.posY, args.theme)) {
      cell.data.onClick?.call();
    }
    return null;
  }

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiCustomCell<SemiButtonCellData>;
    final data = cell.data;
    final theme = args.theme;
    final rect = args.rect;
    final x = (rect.x + theme.cellHorizontalPadding + 1).floorToDouble();
    final y = (rect.y + theme.cellVerticalPadding + 1).floorToDouble();
    final width = (rect.width - theme.cellHorizontalPadding * 2 - 1)
        .ceilToDouble();
    final height = (rect.height - theme.cellVerticalPadding * 2 - 1)
        .ceilToDouble();
    if (width <= 0 || height <= 0) return;

    final isHovered = _isOverButton(rect, args.hoverX, args.hoverY, theme);
    if (isHovered) args.overrideCursor?.call(SystemMouseCursors.click);

    var state = args.drawState as _ButtonDrawState?;
    state ??= const _ButtonDrawState(hovered: false, animationStart: 0);
    if (isHovered != state.hovered) {
      state = _ButtonDrawState(
        hovered: isHovered,
        animationStart: args.frameTime,
      );
      args.setDrawState?.call(state);
    }
    final progress = ((args.frameTime - state.animationStart) / 200).clamp(
      0.0,
      1.0,
    );
    final hoverAmount = isHovered ? progress : 1 - progress;
    if (progress < 1) args.requestAnimationFrame?.call();

    final radius = data.borderRadius ?? theme.roundingRadius ?? 0;
    if (data.backgroundColor != null) {
      args.canvas.drawPath(
        roundedRectPath(
          SemiRectangle(x: x, y: y, width: width, height: height),
          radius,
        ),
        Paint()..color = data.backgroundColor!.at(hoverAmount),
      );
    }
    if (data.borderColor != null) {
      args.canvas.drawPath(
        roundedRectPath(
          SemiRectangle(
            x: x + 0.5,
            y: y + 0.5,
            width: width - 1,
            height: height - 1,
          ),
          radius,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = data.borderColor!.at(hoverAmount),
      );
    }

    final textColor = (data.color ?? SemiButtonTint(theme.accentColor)).at(
      hoverAmount,
    );
    final painter = TextPainter(
      text: TextSpan(
        text: data.title,
        style: theme.baseTextStyle.copyWith(color: textColor),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    painter.paint(
      args.canvas,
      Offset(
        x + width / 2 - painter.width / 2,
        y + height / 2 - painter.height / 2,
      ),
    );
  }
}
