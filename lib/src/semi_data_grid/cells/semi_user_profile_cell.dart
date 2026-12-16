import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../internal/data_grid/semi_types.dart';
import '../internal/growing_entry/semi_growing_entry.dart';
import 'semi_cell_types.dart';

/// `UserProfileCellProps` (`user-profile-cell.tsx:9-15`).
@immutable
class SemiUserProfileCellData {
  const SemiUserProfileCellData({
    required this.image,
    required this.initial,
    required this.tint,
    this.name,
  });

  final String image;
  final String initial;
  final Color tint;
  final String? name;

  SemiUserProfileCellData copyWith({String? name}) => SemiUserProfileCellData(
    image: image,
    initial: initial,
    tint: tint,
    name: name ?? this.name,
  );
}

/// `UserProfileCell` (`user-profile-cell.tsx:17`).
class SemiUserProfileCell extends SemiCustomCell<SemiUserProfileCellData> {
  const SemiUserProfileCell({
    required SemiUserProfileCellData data,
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
  SemiUserProfileCell withSpan(SemiSpan span) => SemiUserProfileCell(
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

/// `UserProfileCell` renderer (`user-profile-cell.tsx:19-98`).
class SemiUserProfileCellRenderer
    extends SemiCustomRenderer<SemiUserProfileCellData> {
  const SemiUserProfileCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.custom;

  @override
  bool isMatch(SemiCustomCell cell) => cell.data is SemiUserProfileCellData;

  @override
  SemiUserProfileCellData? onPasteData(
    String toPaste,
    SemiUserProfileCellData data,
  ) => data.copyWith(name: toPaste);

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiCustomCell<SemiUserProfileCellData>;
    final data = cell.data;
    final theme = args.theme;
    final rect = args.rect;
    final padX = theme.cellHorizontalPadding;
    final radius = math.min(12.0, rect.height / 2 - theme.cellVerticalPadding);
    final center = Offset(rect.x + padX + radius, rect.y + rect.height / 2);

    args.canvas.drawCircle(
      center,
      radius,
      Paint()..color = data.tint.withValues(alpha: 0.2),
    );

    final initial = data.initial.isEmpty ? '' : data.initial[0];
    final initialPainter = TextPainter(
      text: TextSpan(
        text: initial,
        style: theme.baseTextStyle.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    initialPainter.paint(
      args.canvas,
      Offset(
        center.dx - initialPainter.width / 2,
        center.dy - initialPainter.height / 2,
      ),
    );

    final image = args.imageLoader?.loadOrGetImage(
      data.image,
      args.col,
      args.row,
    );
    if (image != null) {
      args.canvas.save();
      args.canvas.clipPath(
        Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
      );
      args.canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromCircle(center: center, radius: radius),
        Paint(),
      );
      args.canvas.restore();
    }

    if (data.name != null) {
      final metrics = args.metrics ?? SemiTextMetrics();
      final namePainter = metrics.painter(
        data.name!,
        theme.baseTextStyle.copyWith(color: theme.textDark),
      );
      namePainter.paint(
        args.canvas,
        Offset(
          rect.x + padX + radius * 2 + padX,
          rect.y + rect.height / 2 - namePainter.height / 2,
        ),
      );
    }
  }

  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor((props) {
      final value = props.value as SemiCustomCell<SemiUserProfileCellData>;
      return SemiGrowingEntry(
        value: value.data.name ?? '',
        autoFocus: true,
        disabled: value.readonly,
        highlight: props.isHighlighted,
        onChange: (text) => props.onChange(
          value.copyWith(data: value.data.copyWith(name: text)),
        ),
      );
    });
  }
}
