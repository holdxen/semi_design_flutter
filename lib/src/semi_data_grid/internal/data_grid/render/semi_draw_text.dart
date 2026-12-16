// Port of `drawTextCell` (`packages/core/src/internal/data-grid/render/
// data-grid-lib.ts:447-606`).
//
// Flutter differences, all local to this file:
// - `ctx.textAlign`/`textBaseline` have no direct equivalent; alignment is
//   applied by translating the `TextPainter`, vertical centering uses
//   `(rect.height - painter.height) / 2` (which is exactly what the canvas
//   `middle` baseline + `getMiddleCenterBias` combination achieved).
// - `canvas-hypertxt`'s `split` is replaced by `TextPainter` greedy wrapping
//   with an explicit `maxLines`, derived from the available height.
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../cells/semi_cell_types.dart';

final RegExp _rtl = RegExp(r'[\u0591-\u07FF\uFB1D-\uFDFD\uFE70-\uFEFC]');

/// `direction` (`common/utils.tsx:174-176`).
bool isRtlText(String value) => _rtl.hasMatch(value);

/// `truncateString` (`data-grid-lib.ts:495-507`).
///
/// The `/4` factor is upstream's cheap "average glyph is 4px" guard; it is
/// intentionally kept because `TextPainter` clipping is a different visual
/// result (web clips at the last whole glyph, this trims before measuring).
String truncateString(String data, double w) {
  if (data.contains('\n')) {
    data = data.split(RegExp(r'\r?\n')).first;
  }
  final max = w / 4;
  if (data.length > max) {
    data = data.substring(0, max.toInt());
  }
  return data;
}

/// `drawTextCell` (`data-grid-lib.ts:549-606`).
void drawTextCell(
  SemiDrawCellArgs args,
  String data, {
  SemiContentAlign? contentAlign,
  bool allowWrapping = false,
  bool hyperWrapping = false,
  Color? color,
}) {
  final rect = args.rect;
  final theme = args.theme;
  var text = data;
  if (!allowWrapping) text = truncateString(text, rect.width);
  if (text.isEmpty) return;

  final style = color == null
      ? theme.baseTextStyle
      : theme.baseTextStyle.copyWith(color: color);
  final metrics = args.metrics ?? SemiTextMetrics();
  final rtl = isRtlText(text);
  final align = contentAlign ?? (rtl ? SemiContentAlign.right : null);
  final direction = rtl ? TextDirection.rtl : TextDirection.ltr;

  if (allowWrapping) {
    final maxWidth = (rect.width - theme.cellHorizontalPadding * 2).clamp(
      1.0,
      double.infinity,
    );
    final lineHeight = theme.baseFontSize * theme.lineHeight;
    final maxLines =
        ((rect.height - theme.cellVerticalPadding * 2) / lineHeight)
            .floor()
            .clamp(1, 10000);
    final painter = metrics.painter(
      text,
      style,
      maxWidth: maxWidth,
      maxLines: maxLines,
      textAlign: switch (align) {
        SemiContentAlign.right => TextAlign.right,
        SemiContentAlign.center => TextAlign.center,
        _ => TextAlign.left,
      },
      textDirection: direction,
    );

    final x = rect.x + theme.cellHorizontalPadding;
    final optimalY = rect.y + rect.height / 2 - painter.height / 2;
    final y = optimalY < rect.y + theme.cellVerticalPadding
        ? rect.y + theme.cellVerticalPadding
        : optimalY;

    final mustClip = painter.height + theme.cellVerticalPadding > rect.height;
    if (mustClip) {
      args.canvas.save();
      args.canvas.clipRect(
        Rect.fromLTWH(rect.x, rect.y, rect.width, rect.height),
      );
    }
    painter.paint(args.canvas, Offset(x, y));
    if (mustClip) args.canvas.restore();
    return;
  }

  final painter = metrics.painter(
    text,
    style,
    maxWidth: double.infinity,
    textDirection: direction,
  );

  final textWidth = painter.width;
  final dx = switch (align) {
    SemiContentAlign.right =>
      rect.x + rect.width - (theme.cellHorizontalPadding + 0.5) - textWidth,
    SemiContentAlign.center => rect.x + rect.width / 2 - textWidth / 2,
    _ => rect.x + theme.cellHorizontalPadding + 0.5,
  };
  final dy = rect.y + rect.height / 2 - painter.height / 2;
  painter.paint(args.canvas, Offset(dx, dy));
}

/// `drawTextCellExternal` (`data-grid-lib.ts:446-468`).
void drawTextCellExternal(
  SemiDrawCellArgs args,
  String data, {
  SemiContentAlign? contentAlign,
  bool allowWrapping = false,
}) {
  drawTextCell(
    args,
    data,
    contentAlign: contentAlign,
    allowWrapping: allowWrapping,
    hyperWrapping: args.hyperWrapping,
  );
}

/// `getMeasuredTextCache` / `measure` helpers used by column auto-sizing.
double measureTextWidth(
  String text,
  SemiDataGridTheme theme,
  SemiTextMetrics metrics,
) => metrics.width(text, theme.baseTextStyle);

/// `drawEditHoverIndicator` (`render/draw-edit-hover-indicator.ts`).
///
/// The pill is sized from the measured text, not the cell: unless
/// `fullSize` is set it only covers the text plus padding, and it defaults to
/// the theme's `textDark` at 10% rather than a solid cell fill.
void drawEditHoverIndicator(
  SemiDrawCellArgs args,
  String data,
  SemiHoverEffectTheme? hoverEffectTheme,
) {
  final rect = args.rect;
  final theme = args.theme;
  final amount = args.hoverAmount;
  if (amount <= 0) return;

  final canvas = args.canvas;
  final bg = hoverEffectTheme?.bgColor ?? theme.textDark.withValues(alpha: 0.1);
  final full = hoverEffectTheme?.fullSize ?? false;
  final padX = theme.cellHorizontalPadding;
  final padY = theme.cellVerticalPadding;

  final SemiRectangle r;
  if (full) {
    r = SemiRectangle(
      x: rect.x + padX / 2,
      y: rect.y + padY / 2 + 1,
      width: rect.width - padX,
      height: rect.height - padY - 1,
    );
  } else {
    final painter = (args.metrics ?? SemiTextMetrics()).painter(
      data,
      theme.baseTextStyle,
    );
    // Canvas exposes `actualBoundingBoxAscent`; Flutter's text metrics expose
    // the font ascent instead. Using the line ascent keeps the same
    // `ascent * 2.5` pill height and stays within the cell.
    final lineMetrics = painter.computeLineMetrics();
    final ascent = lineMetrics.isEmpty
        ? painter.height
        : lineMetrics.first.ascent;
    final maxHeight = rect.height - padY;
    final h = math.min(maxHeight, ascent * 2.5);
    r = SemiRectangle(
      x: rect.x + padX / 2,
      y: rect.y + (rect.height - h) / 2 + 1,
      width: painter.width + padX * 3,
      height: h - 1,
    );
  }

  if (r.width <= 0 || r.height <= 0) return;
  canvas.drawPath(
    roundedRectPath(r, theme.roundingRadius ?? 4),
    Paint()..color = bg.withValues(alpha: bg.a * amount),
  );
  args.overrideCursor?.call(SystemMouseCursors.text);
}
