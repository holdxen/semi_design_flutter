import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../internal/data_grid/semi_types.dart';
import 'semi_cell_types.dart';

/// `StarCellProps` (`star-cell.tsx:6-9`).
@immutable
class SemiStarCellData {
  const SemiStarCellData({this.rating = 0});

  final double rating;

  SemiStarCellData copyWith({double? rating}) =>
      SemiStarCellData(rating: rating ?? this.rating);
}

/// `StarCell` (`star-cell.tsx:11`).
class SemiStarCell extends SemiCustomCell<SemiStarCellData> {
  const SemiStarCell({
    required SemiStarCellData data,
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
  SemiStarCell withSpan(SemiSpan span) => SemiStarCell(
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

const _starPoints = <(double, double)>[
  (50, 5),
  (61.23, 39.55),
  (97.55, 39.55),
  (68.16, 60.9),
  (79.39, 95.45),
  (50, 74.1),
  (20.61, 95.45),
  (31.84, 60.9),
  (2.45, 39.55),
  (38.77, 39.55),
];

Path _starPath(Offset center, double size) {
  final path = Path();
  for (var i = 0; i < _starPoints.length; i++) {
    final (px, py) = _starPoints[i];
    final x = (px - 50) * (size / 100) + center.dx;
    final y = (py - 50) * (size / 100) + center.dy;
    if (i == 0) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
  }
  path.close();
  return path;
}

/// `StarCell` renderer (`star-cell.tsx:100-125`).
class SemiStarCellRenderer extends SemiCustomRenderer<SemiStarCellData> {
  const SemiStarCellRenderer();

  @override
  SemiCellKind get kind => SemiCellKind.custom;

  @override
  bool get needsHover => true;

  @override
  bool isMatch(SemiCustomCell cell) => cell.data is SemiStarCellData;

  @override
  SemiStarCellData? onPasteData(String toPaste, SemiStarCellData data) {
    final parsed = int.tryParse(toPaste);
    return SemiStarCellData(rating: parsed == null ? 0 : parsed.toDouble());
  }

  @override
  void draw(SemiDrawCellArgs args) {
    final cell = args.cell as SemiCustomCell<SemiStarCellData>;
    final theme = args.theme;
    final rect = args.rect;
    final rating = cell.data.rating;
    final stars = math.min(5, rating.ceil());
    var drawX = rect.x + theme.cellHorizontalPadding + 8;
    final paint = Paint()
      ..color = theme.textDark.withValues(alpha: 0.6 + 0.4 * args.hoverAmount);
    for (var i = 0; i < stars; i++) {
      args.canvas.drawPath(
        _starPath(Offset(drawX, rect.y + rect.height / 2), 16),
        paint,
      );
      drawX += 18;
    }
  }

  @override
  SemiEditorProvider? provideEditor(SemiGridCell cell, SemiItem location) {
    return SemiComponentEditor((props) {
      final value = props.value as SemiCustomCell<SemiStarCellData>;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++)
            GestureDetector(
              onTap: () => props.onChange(
                value.copyWith(data: value.data.copyWith(rating: i + 1.0)),
              ),
              child: Padding(
                padding: const EdgeInsets.only(right: 2),
                child: CustomPaint(
                  size: const Size(16, 16),
                  painter: _StarPainter(
                    color: value.data.rating >= i + 1
                        ? props.theme.textDark
                        : props.theme.textLight,
                  ),
                ),
              ),
            ),
        ],
      );
    });
  }
}

class _StarPainter extends CustomPainter {
  const _StarPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      _starPath(Offset(size.width / 2, size.height / 2), size.width),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_StarPainter oldDelegate) => oldDelegate.color != color;
}
