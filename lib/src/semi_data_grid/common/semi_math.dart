// Port of `packages/core/src/common/math.ts` (the pieces the editor needs).
import 'package:flutter/foundation.dart';

import '../internal/data_grid/semi_geometry.dart';
import '../internal/data_grid/semi_types.dart';

/// `combineRects` (`math.ts:62-68`).
SemiRectangle combineRects(SemiRectangle a, SemiRectangle b) {
  final x = mathMin(a.x, b.x);
  final y = mathMin(a.y, b.y);
  final width = mathMax(a.x + a.width, b.x + b.width) - x;
  final height = mathMax(a.y + a.height, b.y + b.height) - y;
  return SemiRectangle(x: x, y: y, width: width, height: height);
}

double mathMin(double a, double b) => a < b ? a : b;
double mathMax(double a, double b) => a > b ? a : b;

/// `pointInRect` (`math.ts:58-60`).
bool pointInRect(SemiRectangle rect, double x, double y) =>
    x >= rect.x &&
    x <= rect.x + rect.width &&
    y >= rect.y &&
    y <= rect.y + rect.height;

/// `rectContains` (`math.ts:70-72`).
bool rectContains(SemiRectangle a, SemiRectangle b) =>
    a.x <= b.x &&
    a.y <= b.y &&
    a.x + a.width >= b.x + b.width &&
    a.y + a.height >= b.y + b.height;

/// `hugRectToTarget` (`math.ts:80-116`): pulls an off-screen rectangle back
/// to the viewport and quantizes it to [mod] so dashed outlines stay cheap
/// and their dash phase is stable across frames.
SemiRectangle? hugRectToTarget(
  SemiRectangle rect,
  double width,
  double height,
  double mod,
) {
  if (rect.x > width ||
      rect.y > height ||
      (rect.x < 0 &&
          rect.y < 0 &&
          rect.x + rect.width > width &&
          rect.y + rect.height > height)) {
    return null;
  }

  if (rect.x >= 0 &&
      rect.y >= 0 &&
      rect.x + rect.width <= width &&
      rect.y + rect.height <= height) {
    return rect;
  }

  const leftMax = -4.0;
  const topMax = -4.0;
  final rightMax = width + 4;
  final bottomMax = height + 4;

  final leftOverflow = leftMax - rect.x;
  final rightOverflow = rect.x + rect.width - rightMax;
  final topOverflow = topMax - rect.y;
  final bottomOverflow = rect.y + rect.height - bottomMax;

  final left = leftOverflow > 0
      ? rect.x + (leftOverflow / mod).floorToDouble() * mod
      : rect.x;
  final right = rightOverflow > 0
      ? rect.x + rect.width - (rightOverflow / mod).floorToDouble() * mod
      : rect.x + rect.width;
  final top = topOverflow > 0
      ? rect.y + (topOverflow / mod).floorToDouble() * mod
      : rect.y;
  final bottom = bottomOverflow > 0
      ? rect.y + rect.height - (bottomOverflow / mod).floorToDouble() * mod
      : rect.y + rect.height;

  return SemiRectangle(
    x: left,
    y: top,
    width: right - left,
    height: bottom - top,
  );
}

class SemiSplitRect {
  const SemiSplitRect(this.rect, this.clip);

  final SemiRectangle rect;
  final SemiRectangle clip;
}

/// `splitRectIntoRegions` (`math.ts:123-358`): cuts a highlight range into
/// the sticky panes and the scrolling pane so each drawn segment is clipped
/// to its own viewport.
List<SemiSplitRect> splitRectIntoRegions(
  SemiRectangle rect,
  (int, int, int, int) splitIndices,
  double width,
  double height,
  (double, double, double, double) splitLocations,
) {
  final (lSplit, tSplit, rSplit, bSplit) = splitIndices;
  final (lClip, tClip, rClip, bClip) = splitLocations;
  final inX = rect.x;
  final inY = rect.y;
  final inW = rect.width;
  final inH = rect.height;
  final result = <SemiSplitRect>[];
  if (inW <= 0 || inH <= 0) return result;

  final inRight = inX + inW;
  final inBottom = inY + inH;
  final isOverLeft = inX < lSplit;
  final isOverTop = inY < tSplit;
  final isOverRight = inRight > rSplit;
  final isOverBottom = inBottom > bSplit;

  final isOverCenterVert =
      (inX >= lSplit && inX < rSplit) ||
      (inRight > lSplit && inRight <= rSplit) ||
      (inX < lSplit && inRight > rSplit);
  final isOverCenterHoriz =
      (inY >= tSplit && inY < bSplit) ||
      (inBottom > tSplit && inBottom <= bSplit) ||
      (inY < tSplit && inBottom > bSplit);
  final isOverCenter = isOverCenterVert && isOverCenterHoriz;

  void add(
    double x,
    double y,
    double right,
    double bottom,
    SemiRectangle clip,
  ) {
    result.add(
      SemiSplitRect(
        SemiRectangle(
          x: x,
          y: y,
          width: mathMax(0, right - x),
          height: mathMax(0, bottom - y),
        ),
        clip,
      ),
    );
  }

  if (isOverCenter) {
    final x = mathMax(inX, lSplit.toDouble());
    final y = mathMax(inY, tSplit.toDouble());
    final right = mathMin(inRight, rSplit.toDouble());
    final bottom = mathMin(inBottom, bSplit.toDouble());
    add(
      x,
      y,
      right,
      bottom,
      SemiRectangle(
        x: lClip,
        y: tClip,
        width: rClip - lClip + 1,
        height: bClip - tClip + 1,
      ),
    );
  }

  if (isOverLeft && isOverTop) {
    add(
      inX,
      inY,
      mathMin(inRight, lSplit.toDouble()),
      mathMin(inBottom, tSplit.toDouble()),
      SemiRectangle(x: 0, y: 0, width: lClip + 1, height: tClip + 1),
    );
  }
  if (isOverTop && isOverCenterVert) {
    add(
      mathMax(inX, lSplit.toDouble()),
      inY,
      mathMin(inRight, rSplit.toDouble()),
      mathMin(inBottom, tSplit.toDouble()),
      SemiRectangle(
        x: lClip,
        y: 0,
        width: rClip - lClip + 1,
        height: tClip + 1,
      ),
    );
  }
  if (isOverTop && isOverRight) {
    add(
      mathMax(inX, rSplit.toDouble()),
      inY,
      inRight,
      mathMin(inBottom, tSplit.toDouble()),
      SemiRectangle(
        x: rClip,
        y: 0,
        width: width - rClip + 1,
        height: tClip + 1,
      ),
    );
  }
  if (isOverLeft && isOverCenterHoriz) {
    add(
      inX,
      mathMax(inY, tSplit.toDouble()),
      mathMin(inRight, lSplit.toDouble()),
      mathMin(inBottom, bSplit.toDouble()),
      SemiRectangle(
        x: 0,
        y: tClip,
        width: lClip + 1,
        height: bClip - tClip + 1,
      ),
    );
  }
  if (isOverRight && isOverCenterHoriz) {
    add(
      mathMax(inX, rSplit.toDouble()),
      mathMax(inY, tSplit.toDouble()),
      inRight,
      mathMin(inBottom, bSplit.toDouble()),
      SemiRectangle(
        x: rClip,
        y: tClip,
        width: width - rClip + 1,
        height: bClip - tClip + 1,
      ),
    );
  }
  if (isOverLeft && isOverBottom) {
    add(
      inX,
      mathMax(inY, bSplit.toDouble()),
      mathMin(inRight, lSplit.toDouble()),
      inBottom,
      SemiRectangle(
        x: 0,
        y: bClip,
        width: lClip + 1,
        height: height - bClip + 1,
      ),
    );
  }
  if (isOverBottom && isOverCenterVert) {
    add(
      mathMax(inX, lSplit.toDouble()),
      mathMax(inY, bSplit.toDouble()),
      mathMin(inRight, rSplit.toDouble()),
      inBottom,
      SemiRectangle(
        x: lClip,
        y: bClip,
        width: rClip - lClip + 1,
        height: height - bClip + 1,
      ),
    );
  }
  if (isOverRight && isOverBottom) {
    add(
      mathMax(inX, rSplit.toDouble()),
      mathMax(inY, bSplit.toDouble()),
      inRight,
      inBottom,
      SemiRectangle(
        x: rClip,
        y: bClip,
        width: width - rClip + 1,
        height: height - bClip + 1,
      ),
    );
  }

  return result;
}

/// `getClosestRect` (`math.ts:5-43`): the rectangle that grows [rect] toward
/// `[px, py]` along the nearest allowed edge. Returns null when the point is
/// already inside the rectangle.
SemiRectangle? getClosestRect(
  SemiRectangle rect,
  int px,
  int py,
  SemiFillHandleDirection allowedDirections,
) {
  if (allowedDirections == SemiFillHandleDirection.any) {
    return combineRects(
      rect,
      SemiRectangle(x: px.toDouble(), y: py.toDouble(), width: 1, height: 1),
    );
  }
  var x = px;
  var y = py;
  if (allowedDirections == SemiFillHandleDirection.vertical) x = rect.x.toInt();
  if (allowedDirections == SemiFillHandleDirection.horizontal) {
    y = rect.y.toInt();
  }

  if (itemIsInRect(SemiItem(x, y), rect)) return null;

  final distanceToLeft = x - rect.x;
  final distanceToRight = rect.x + rect.width - x;
  final distanceToTop = y - rect.y + 1;
  final distanceToBottom = rect.y + rect.height - y;

  final unlimited = 1 << 30;
  final minDistance = mathMin(
    mathMin(
      allowedDirections == SemiFillHandleDirection.vertical
          ? unlimited.toDouble()
          : distanceToLeft,
      allowedDirections == SemiFillHandleDirection.vertical
          ? unlimited.toDouble()
          : distanceToRight,
    ),
    mathMin(
      allowedDirections == SemiFillHandleDirection.horizontal
          ? unlimited.toDouble()
          : distanceToTop,
      allowedDirections == SemiFillHandleDirection.horizontal
          ? unlimited.toDouble()
          : distanceToBottom,
    ),
  );

  if (minDistance == distanceToBottom) {
    return SemiRectangle(
      x: rect.x,
      y: rect.y + rect.height,
      width: rect.width,
      height: y - rect.y - rect.height + 1,
    );
  }
  if (minDistance == distanceToTop) {
    return SemiRectangle(
      x: rect.x,
      y: y.toDouble(),
      width: rect.width,
      height: rect.y - y,
    );
  }
  if (minDistance == distanceToRight) {
    return SemiRectangle(
      x: rect.x + rect.width,
      y: rect.y,
      width: x - rect.x - rect.width + 1,
      height: rect.height,
    );
  }
  return SemiRectangle(
    x: x.toDouble(),
    y: rect.y,
    width: rect.x - x,
    height: rect.height,
  );
}

/// `FillPatternEventArgs` (`event-args.ts:124-127`).
@immutable
class SemiFillPatternArgs {
  const SemiFillPatternArgs({
    required this.patternSource,
    required this.fillDestination,
    required this.preventDefault,
  });

  final SemiRectangle patternSource;
  final SemiRectangle fillDestination;
  final void Function() preventDefault;
}
