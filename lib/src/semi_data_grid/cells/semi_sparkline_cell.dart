import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../internal/data_grid/semi_types.dart';
import 'semi_cell_types.dart';

enum SemiSparklineKind { line, bar, area }

/// `SparklineCellProps` (`sparkline-cell.tsx:5-14`).
@immutable
class SemiSparklineCellData {
  const SemiSparklineCellData({
    required this.values,
    required this.yAxis,
    this.graphKind = SemiSparklineKind.area,
    this.displayValues,
    this.color,
    this.hideAxis = false,
  });

  final List<double> values;
  final List<String>? displayValues;
  final List<double> yAxis;
  final SemiSparklineKind graphKind;
  final Color? color;
  final bool hideAxis;
}

/// `SparklineCell` (`sparkline-cell.tsx:16`).
class SemiSparklineCell extends SemiCustomCell<SemiSparklineCellData> {
  const SemiSparklineCell({
    required SemiSparklineCellData data,
    bool readonly = false,
    super.allowOverlay,
    super.lastUpdated,
    super.style,
    super.themeOverride,
    super.span,
    super.contentAlign,
    super.cursor,
    super.activationBehaviorOverride,
  }) : super(data: data, copyData: '', readonly: readonly);

  @override
  SemiSparklineCell withSpan(SemiSpan span) => SemiSparklineCell(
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

/// `SparklineCell` renderer (`sparkline-cell.tsx:18-140`).
class SemiSparklineCellRenderer
    extends SemiCustomRenderer<SemiSparklineCellData> {
  const SemiSparklineCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.custom;

  @override
  bool get needsHover => true;

  @override
  bool get needsHoverPosition => true;

  @override
  bool isMatch(SemiCustomCell cell) => cell.data is SemiSparklineCellData;

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiCustomCell<SemiSparklineCellData>;
    final data = cell.data;
    final theme = args.theme;
    final rect = args.rect;
    if (data.yAxis.isEmpty || data.values.isEmpty) return;
    final minY = data.yAxis.first;
    final maxY = data.yAxis.last;
    final delta = maxY - minY;
    var values = [
      for (final value in data.values)
        delta == 0 ? 0.5 : ((value - minY) / delta).clamp(0.0, 1.0),
    ];
    final padX = theme.cellHorizontalPadding;
    final drawX = padX + rect.x;
    final y = rect.y + 3;
    final height = rect.height - 6;
    final width = rect.width - padX * 2;
    final zeroY = maxY <= 0
        ? y
        : minY >= 0
        ? y + height
        : y + height * (maxY / delta);

    if (!data.hideAxis && minY <= 0 && maxY >= 0) {
      args.canvas.drawLine(
        Offset(drawX, zeroY),
        Offset(drawX + width, zeroY),
        Paint()
          ..color = theme.textLight.withValues(alpha: 0.4)
          ..strokeWidth = 1,
      );
    }

    final color = data.color ?? theme.accentColor;
    if (data.graphKind == SemiSparklineKind.bar) {
      final margin = 2.0;
      final spacing = (values.length - 1) * margin;
      final barWidth = (width - spacing) / values.length;
      final path = Path();
      var x = drawX;
      for (final value in values) {
        final barY = y + height - value * height;
        path
          ..moveTo(x, zeroY)
          ..lineTo(x + barWidth, zeroY)
          ..lineTo(x + barWidth, barY)
          ..lineTo(x, barY);
        x += barWidth + margin;
      }
      args.canvas.drawPath(path, Paint()..color = color);
      return;
    }

    var displayValues = data.displayValues;
    if (values.length == 1) {
      values = [values[0], values[0]];
      if (displayValues != null) {
        displayValues = [displayValues[0], displayValues[0]];
      }
    }
    final xStep = (rect.width - 16) / (values.length - 1);
    final points = [
      for (var ind = 0; ind < values.length; ind++)
        Offset(drawX + xStep * ind, y + height - values[ind] * height),
    ];
    final path = Path()..moveTo(points[0].dx, points[0].dy);
    var i = 0;
    if (points.length > 2) {
      for (i = 1; i < points.length - 2; i++) {
        final xControl = (points[i].dx + points[i + 1].dx) / 2;
        final yControl = (points[i].dy + points[i + 1].dy) / 2;
        path.quadraticBezierTo(points[i].dx, points[i].dy, xControl, yControl);
      }
    }
    path.quadraticBezierTo(
      points[i].dx,
      points[i].dy,
      points[i + 1].dx,
      points[i + 1].dy,
    );
    args.canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 + args.hoverAmount * 0.5
        ..color = color,
    );

    if (data.graphKind == SemiSparklineKind.area) {
      final area = Path.from(path)
        ..lineTo(rect.x + rect.width - padX, zeroY)
        ..lineTo(rect.x + padX, zeroY)
        ..close();
      args.canvas.drawPath(
        area,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, y),
            Offset(0, y + height * 1.4),
            [
              color.withValues(alpha: 0.2 + 0.2 * args.hoverAmount),
              color.withValues(alpha: 0),
            ],
            [0, 1],
          ),
      );
    }

    final hoverX = args.hoverX;
    if (hoverX != null &&
        (data.graphKind == SemiSparklineKind.line ||
            data.graphKind == SemiSparklineKind.area) &&
        displayValues != null) {
      final closest = ((hoverX - padX) / xStep)
          .round()
          .clamp(0, values.length - 1)
          .toInt();
      final markerX = drawX + closest * xStep;
      args.canvas.drawLine(
        Offset(markerX, rect.y + 1),
        Offset(markerX, rect.y + rect.height),
        Paint()
          ..color = theme.textLight
          ..strokeWidth = 1,
      );
      final painter = TextPainter(
        text: TextSpan(
          text: displayValues[closest],
          style: theme.baseTextStyle.copyWith(
            fontSize: 8,
            color: theme.textMedium,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        args.canvas,
        Offset(drawX, rect.y + theme.cellVerticalPadding),
      );
    }
  }
}
