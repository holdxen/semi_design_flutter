// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/view_parts/rulers_gpu/rulersGpu.ts
// (80 lines). Translated 1:1. Do not refactor.
//
// Adaptations: GPU shape/renderer types are opaque carriers.
// ---------------------------------------------------------------------------

import '../../../../base/common/color.dart' show Color;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/view_event_handler.dart' show ViewEventHandler;

/// 1:1: `IObjectCollectionBufferEntry<RectangleRendererEntrySpec>`.
abstract class IRectangleShape {
  void setRaw(List<Object?> data);
  void dispose();
}

/// 1:1: `ViewGpuContext` subset used here.
abstract class IViewGpuContext {
  Object readDevicePixelRatio();
  IRectangleShape register(List<Object?> data);
}

/// 1:1: `RulersGpu`.
class RulersGpu extends ViewEventHandler {
  RulersGpu(this._context, this._viewGpuContext) {
    _updateEntries();
  }

  final Object _context;
  final IViewGpuContext _viewGpuContext;
  final List<IRectangleShape> _gpuShapes = <IRectangleShape>[];

  @override
  bool onConfigurationChanged(Object e) {
    _updateEntries();
    return true;
  }

  void prepareRender(Object ctx) {}
  void render(Object ctx) {}

  void _updateEntries() {
    final IComputedOptions options = IComputedOptions((_context as dynamic).configuration.options);
    final List<dynamic> rulers = options.get(EditorOption.rulers) as List<dynamic>;
    final num typicalHalfwidthCharacterWidth =
        (options.get(EditorOption.fontInfo) as dynamic).typicalHalfwidthCharacterWidth as num;
    final num devicePixelRatio =
        _viewGpuContext.readDevicePixelRatio() as num;

    for (int i = 0; i < rulers.length; i++) {
      final dynamic ruler = rulers[i];
      final IRectangleShape? shape = i < _gpuShapes.length ? _gpuShapes[i] : null;
      final Color color = ruler.color != null
          ? Color.fromHex(ruler.color as String)
          : (options.themeColor ?? Color.white);
      final List<Object?> rulerData = <Object?>[
        ruler.column * typicalHalfwidthCharacterWidth * devicePixelRatio,
        0,
        _max(1, (devicePixelRatio).ceil()),
        0x1FFFFFFFFFFFFF,
        color.rgba.r / 255,
        color.rgba.g / 255,
        color.rgba.b / 255,
        color.rgba.a,
      ];
      if (shape == null) {
        _gpuShapes.add(_viewGpuContext.register(rulerData));
      } else {
        shape.setRaw(rulerData);
      }
    }
    while (_gpuShapes.length > rulers.length) {
      _gpuShapes.removeLast().dispose();
    }
  }
}

int _max(int a, int b) => a > b ? a : b;

/// Thin view over the erased computed-options/theme carrier.
class IComputedOptions {
  IComputedOptions(this._options);
  final Object _options;
  Object? get(Object id) => (_options as dynamic).get(id);
  Color? get themeColor {
    try {
      return (_options as dynamic).themeColor as Color?;
    } catch (_) {
      return null;
    }
  }
}
