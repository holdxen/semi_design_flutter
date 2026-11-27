// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/gpu/raster/raster.ts
// (83 lines). Translated 1:1. Type-only module.
// ---------------------------------------------------------------------------

/// 1:1: `IBoundingBox`.
abstract class IBoundingBox {
  num get left;
  num get top;
  num get right;
  num get bottom;
}

/// 1:1: `BoundingBox` carrier used by the atlas ports.
class BoundingBox implements IBoundingBox {
  const BoundingBox({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });
  @override
  final num left;
  @override
  final num top;
  @override
  final num right;
  @override
  final num bottom;
}

/// 1:1: `OriginOffset` carrier.
class OriginOffset {
  const OriginOffset({required this.x, required this.y});
  final num x;
  final num y;
}

/// 1:1: DOM `OffscreenCanvas` carrier.
class OffscreenCanvas {
  OffscreenCanvas(this.handle);
  final Object handle;
}

/// 1:1: DOM `TextMetrics` carrier.
class TextMetrics {
  const TextMetrics({
    this.alphabeticBaseline = 0,
    this.width = 0,
    this.fontBoundingBoxAscent = 0,
    this.fontBoundingBoxDescent = 0,
  });
  final num alphabeticBaseline;
  final num width;
  final num fontBoundingBoxAscent;
  final num fontBoundingBoxDescent;
}

/// 1:1: `IRasterizedGlyph`.
abstract class IRasterizedGlyph {
  OffscreenCanvas get source;
  IBoundingBox get boundingBox;
  OriginOffset get originOffset;
  num get fontBoundingBoxAscent;
  num get fontBoundingBoxDescent;
}

/// 1:1: `IGlyphRasterizer`.
abstract class IGlyphRasterizer {
  int get id;
  String get cacheKey;
  IRasterizedGlyph rasterizeGlyph(
    String chars,
    int tokenMetadata,
    int decorationStyleSetId,
    List<String> colorMap,
  );
  TextMetrics getTextMetrics(String text);
}

/// 1:1: concrete `RasterizedGlyph` carrier used by atlas tests.
class RasterizedGlyph implements IRasterizedGlyph {
  RasterizedGlyph({
    required this.source,
    required this.boundingBox,
    required this.originOffset,
    required this.fontBoundingBoxAscent,
    required this.fontBoundingBoxDescent,
  });

  @override
  OffscreenCanvas source;
  @override
  IBoundingBox boundingBox;
  @override
  OriginOffset originOffset;
  @override
  num fontBoundingBoxAscent;
  @override
  num fontBoundingBoxDescent;
}
