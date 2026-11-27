// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/gpu/renderStrategy/baseRenderStrategy.ts
// (36 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../common/viewEventHandler.dart' show ViewEventHandler;

/// 1:1: `IGpuRenderStrategy` subset used here (opaque carrier).
abstract class IGpuRenderStrategy {
  String get type;
  String get wgsl;
  List<Object> get bindGroupEntries;
  void reset();
  int update(Object viewportData, Object viewLineOptions);
  void draw(Object pass, Object viewportData);
}

/// 1:1: `export abstract class BaseRenderStrategy`.
abstract class BaseRenderStrategy extends ViewEventHandler
    implements IGpuRenderStrategy {
  BaseRenderStrategy(
    this._context,
    this._viewGpuContext,
    this._device,
    this._glyphRasterizer,
  ) {
    (_context as dynamic).addEventHandler(this);
  }

  final Object _context;
  // protected readonly fields kept for subclass fidelity
  // ignore: unused_field
  final Object _viewGpuContext;
  // ignore: unused_field
  final Object _device;
  final Map<String, Object?> _glyphRasterizer;

  /// 1:1: `get glyphRasterizer()`.
  Object? get glyphRasterizer => _glyphRasterizer['value'];

  @override
  String get type;
  @override
  String get wgsl;
  @override
  List<Object> get bindGroupEntries;

  @override
  void reset();
  @override
  int update(Object viewportData, Object viewLineOptions);
  @override
  void draw(Object pass, Object viewportData);
}
