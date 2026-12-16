import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../internal/data_grid/semi_types.dart';
import 'semi_cell_types.dart';

/// `SpinnerCellProps` (`spinner-cell.tsx:5-7`).
@immutable
class SemiSpinnerCellData {
  const SemiSpinnerCellData();
}

/// `SpinnerCell` (`spinner-cell.tsx:9`): a custom cell with no user data.
class SemiSpinnerCell extends SemiCustomCell<SemiSpinnerCellData> {
  const SemiSpinnerCell({
    bool readonly = true,
    super.allowOverlay = false,
    super.lastUpdated,
    super.style,
    super.themeOverride,
    super.span,
    super.contentAlign,
    super.cursor,
    super.activationBehaviorOverride,
  }) : super(
         data: const SemiSpinnerCellData(),
         copyData: '',
         readonly: readonly,
       );

  @override
  SemiSpinnerCell withSpan(SemiSpan span) => SemiSpinnerCell(
    readonly: isReadonly,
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

/// `SpinnerCell` renderer (`spinner-cell.tsx:11-32`).
class SemiSpinnerCellRenderer extends SemiCustomRenderer<SemiSpinnerCellData> {
  const SemiSpinnerCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.custom;

  @override
  bool isMatch(SemiCustomCell cell) => cell.data is SemiSpinnerCellData;

  @override
  void draw(SemiDrawCellArgs args) {
    final rect = args.rect;
    final theme = args.theme;
    final progress = (args.frameTime % 1000) / 1000.0;
    final radius = math.min(12.0, rect.height / 6);
    final center = Offset(rect.x + rect.width / 2, rect.y + rect.height / 2);
    args.canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      math.pi * 2 * progress,
      math.pi * 1.5,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = theme.textMedium,
    );
    args.requestAnimationFrame?.call();
  }
}
