import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../internal/data_grid/semi_types.dart';
import 'semi_cell_types.dart';

/// `RangeCellProps` (`range-cell.tsx:24-32`).
@immutable
class SemiRangeCellData {
  const SemiRangeCellData({
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    this.label,
    this.measureLabel,
    this.color,
  });

  final double value;
  final double min;
  final double max;
  final double step;
  final String? label;
  final String? measureLabel;
  final Color? color;

  SemiRangeCellData copyWith({double? value}) => SemiRangeCellData(
    value: value ?? this.value,
    min: min,
    max: max,
    step: step,
    label: label,
    measureLabel: measureLabel,
    color: color,
  );
}

/// `RangeCell` (`range-cell.tsx:34`).
class SemiRangeCell extends SemiCustomCell<SemiRangeCellData> {
  const SemiRangeCell({
    required SemiRangeCellData data,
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
  SemiRangeCell withSpan(SemiSpan span) => SemiRangeCell(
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

/// `RangeCell` renderer (`range-cell.tsx:44-166`).
class SemiRangeCellRenderer extends SemiCustomRenderer<SemiRangeCellData> {
  const SemiRangeCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.custom;

  @override
  bool isMatch(SemiCustomCell cell) => cell.data is SemiRangeCellData;

  @override
  SemiRangeCellData? onPasteData(String toPaste, SemiRangeCellData data) {
    final parsed = double.tryParse(toPaste);
    final value = parsed == null
        ? data.value
        : parsed.clamp(data.min, data.max).toDouble();
    return data.copyWith(value: value);
  }

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiCustomCell<SemiRangeCellData>;
    final data = cell.data;
    final theme = args.theme;
    final rect = args.rect;
    final metrics = args.metrics ?? SemiTextMetrics();
    final x = rect.x + theme.cellHorizontalPadding;
    final yMid = rect.y + rect.height / 2;
    final rangeSize = data.max - data.min;
    final fillRatio = rangeSize == 0
        ? 0.0
        : (data.value - data.min) / rangeSize;

    final labelStyle = theme.baseTextStyle.copyWith(
      fontSize: (theme.baseFontSize * 0.9),
    );
    final labelHeight = theme.baseFontSize * 0.9;
    final rangeHeight = labelHeight / 2;
    var labelWidth = 0.0;
    TextPainter? labelPainter;
    if (data.label != null) {
      labelPainter = metrics.painter(
        data.label!,
        labelStyle.copyWith(color: theme.textDark),
      );
      labelWidth =
          metrics.width(data.measureLabel ?? data.label!, labelStyle) +
          theme.cellHorizontalPadding;
    }
    final rangeWidth =
        rect.width - theme.cellHorizontalPadding * 2 - labelWidth;
    if (rangeWidth >= rangeHeight) {
      final fillColor = data.color ?? theme.accentColor;
      args.canvas.drawPath(
        roundedRectPath(
          SemiRectangle(
            x: x,
            y: yMid - rangeHeight / 2,
            width: rangeWidth,
            height: rangeHeight,
          ),
          rangeHeight / 2,
        ),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(x, yMid),
            Offset(x + rangeWidth, yMid),
            [fillColor, fillColor, theme.bgBubble, theme.bgBubble],
            [
              0.0,
              fillRatio.clamp(0.0, 1.0).toDouble(),
              fillRatio.clamp(0.0, 1.0).toDouble(),
              1.0,
            ],
          ),
      );
      args.canvas.drawPath(
        roundedRectPath(
          SemiRectangle(
            x: x + 0.5,
            y: yMid - rangeHeight / 2 + 0.5,
            width: rangeWidth - 1,
            height: rangeHeight - 1,
          ),
          (rangeHeight - 1) / 2,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = theme.accentLight,
      );
    }
    if (labelPainter != null) {
      labelPainter.paint(
        args.canvas,
        Offset(
          rect.x +
              rect.width -
              theme.cellHorizontalPadding -
              labelPainter.width,
          yMid - labelPainter.height / 2,
        ),
      );
    }
  }

  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor((props) {
      final value = props.value as SemiCustomCell<SemiRangeCellData>;
      final data = value.data;
      final divisions = data.step > 0
          ? ((data.max - data.min) / data.step).round()
          : null;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 160,
            child: Slider(
              value: data.value.clamp(data.min, data.max).toDouble(),
              min: data.min,
              max: data.max,
              divisions: divisions == null || divisions <= 0 ? null : divisions,
              onChanged: value.readonly
                  ? null
                  : (next) => props.onChange(
                      value.copyWith(data: data.copyWith(value: next)),
                    ),
            ),
          ),
          Text(data.value.toString()),
        ],
      );
    });
  }
}
