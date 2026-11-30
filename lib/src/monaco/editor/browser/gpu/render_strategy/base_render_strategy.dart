// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/gpu/render_strategy/baseRenderStrategy.ts
// (36 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../common/view_event_handler.dart' show ViewEventHandler;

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
    this.context,
    this.viewGpuContext,
    this.device,
    this.glyphRasterizerMap,
  ) {
    (context as dynamic).addEventHandler(this);
  }

  // TS `protected readonly` fields have no Dart equivalent and subclasses in
  // other libraries cannot read `_`-prefixed members, so they are public here.
  final Object context;
  final Object viewGpuContext;
  final Object device;
  final Map<String, Object?> glyphRasterizerMap;

  /// 1:1: `get glyphRasterizer()`.
  Object? get glyphRasterizer => glyphRasterizerMap['value'];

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
