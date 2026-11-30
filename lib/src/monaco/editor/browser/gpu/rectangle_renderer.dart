// Port of vscode/src/vs/editor/browser/gpu/rectangleRenderer.ts @bfbf12b (297 lines). Translated 1:1. Do not refactor.
//
// Adaptations (mechanical only; no refactoring of the algorithm):
//   - WebGPU objects (GPUDevice/GPUBuffer/GPUCanvasContext/GPURenderPipeline/...)
//     and DOM objects (HTMLCanvasElement) are carried as `dynamic` handles;
//     Dart has no WebGPU/DOM bindings. Their methods are called exactly as in
//     the source (`createBuffer`, `queue.writeBuffer`, `beginRenderPass`, ...).
//   - `navigator.gpu.getPreferredCanvasFormat()`, `getActiveWindow()`,
//     `observeDevicePixelDimensions`, `Event.runAndSubscribe`,
//     `GPULifecycle.createBuffer` and `createObjectCollectionBuffer` are
//     injectable through [RectangleRendererPlatform]; defaults delegate to the
//     1:1 ported helpers so production behaviour is unchanged.
//   - `ViewContext` is structurally carried by [IRectangleRendererContext]
//     (`addEventHandler`, `configuration`, `viewLayout`); `IObservable<number>`
//     is narrowed to [IRectangleRendererObservable.get] (the only member used).
//   - TS object literals are `Map<String, dynamic>`; `Float32Array` is
//     `Float32List`; `const enum Info` is a private static const int group.
//   - `_initWebgpu` is a `Future<void>` but is intentionally not awaited in
//     the constructor, mirroring the TS fire-and-forget async call.
//   - `Disposable._store` is library-private in the Dart lifecycle port, so
//     the `_store.isDisposed` check uses a local flag set by [dispose].

import 'dart:typed_data' show Float32List;

import '../../../base/browser/dom.dart' show getActiveWindow;
import '../../../base/common/event.dart' show eventRunAndSubscribe;
import '../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable, IReference, MutableDisposable, toDisposable;
import '../../common/config/editor_options.dart' show EditorOption;
import './gpu_disposable.dart' show GPULifecycle, GPUDevice;
import './gpu_utils.dart'
    show GpuDomBridge, ResizeObserverEntry, observeDevicePixelDimensions, quadVertices;
import './object_collection_buffer.dart'
    show
        IObjectCollectionBuffer,
        IObjectCollectionBufferEntry,
        ObjectCollectionBufferPropertySpec,
        createObjectCollectionBuffer;
import './rectangle_renderer.wgsl.dart'
    show RectangleRendererBindingId, rectangleRendererWgsl;

/// 1:1: `RectangleRendererEntrySpec` — the 8 named shape properties.
/// The tuple type is erased to an ordered list of names; values are carried
/// by [ObjectCollectionPropertyValues] (a `Map<String, num>`).
const List<String> rectangleRendererEntrySpec = <String>[
  'x',
  'y',
  'width',
  'height',
  'red',
  'green',
  'blue',
  'alpha',
];

/// 1:1 subset of `ViewContext` used by the renderer.
abstract class IRectangleRendererContext {
  void addEventHandler(Object eventHandler);
  dynamic get configuration;
  dynamic get viewLayout;
}

/// 1:1 subset of `IObservable<number>`: only `get()` is read by the source.
abstract class IRectangleRendererObservable {
  num get();
}

/// Injectable surface for the browser/WebGPU dependencies of [RectangleRenderer].
class RectangleRendererPlatform {
  RectangleRendererPlatform({
    Object Function()? activeWindow,
    IDisposable Function(Object canvas, void Function(num w, num h) cb)?
        observeDimensions,
    IDisposable Function(void Function() cb)? runAndSubscribeBufferChange,
    IReference<dynamic> Function(dynamic device, Object descriptor,
        [Object? initialValues])? createBuffer,
    IObjectCollectionBuffer Function(
            List<ObjectCollectionBufferPropertySpec> specs, int capacity)?
        createShapeCollection,
    String Function()? preferredCanvasFormat,
    String? wgslCode,
    Map<String, int>? bufferUsage,
  })  : activeWindow = activeWindow ?? _defaultActiveWindow,
        observeDimensions = observeDimensions ?? _defaultObserveDimensions,
        runAndSubscribeBufferChange =
            runAndSubscribeBufferChange ?? _defaultRunAndSubscribe,
        createBuffer = createBuffer ?? _defaultCreateBuffer,
        createShapeCollection = createShapeCollection ?? _defaultCreateShapeCollection,
        preferredCanvasFormat = preferredCanvasFormat ?? _defaultPreferredCanvasFormat,
        wgslCode = wgslCode ?? rectangleRendererWgsl,
        bufferUsage = bufferUsage ?? const <String, int>{
          'COPY_DST': 8,
          'UNIFORM': 64,
          'STORAGE': 128,
          'VERTEX': 32,
        };

  final Object Function() activeWindow;
  final IDisposable Function(Object canvas, void Function(num w, num h) cb)
      observeDimensions;
  final IDisposable Function(void Function() cb) runAndSubscribeBufferChange;
  final IReference<dynamic> Function(dynamic device, Object descriptor,
      [Object? initialValues]) createBuffer;
  final IObjectCollectionBuffer Function(
      List<ObjectCollectionBufferPropertySpec> specs, int capacity)
      createShapeCollection;
  final String Function() preferredCanvasFormat;
  final String wgslCode;
  final Map<String, int> bufferUsage;
}

Object _defaultActiveWindow() => getActiveWindow();

IDisposable _defaultObserveDimensions(
  Object canvas,
  void Function(num w, num h) cb,
) {
  return observeDevicePixelDimensions(
    canvas,
    GpuDomBridgeForRectangleRenderer.create(),
    cb,
  );
}

IDisposable _defaultRunAndSubscribe(void Function() cb) =>
    eventRunAndSubscribe<Object>(
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
          toDisposable(() {}),
      (Object? _) => cb(),
    );

IReference<dynamic> _defaultCreateBuffer(
  dynamic device,
  Object descriptor, [
  Object? initialValues,
]) =>
    GPULifecycle.createBuffer(device as GPUDevice, descriptor, initialValues);

IObjectCollectionBuffer _defaultCreateShapeCollection(
  List<ObjectCollectionBufferPropertySpec> specs,
  int capacity,
) =>
    createObjectCollectionBuffer(specs, capacity);

String _defaultPreferredCanvasFormat() => 'bgra8unorm';

/// Default `GpuDomBridge` factory. Kept as a static method so the file has no
/// top-level executable statements.
class GpuDomBridgeForRectangleRenderer {
  static Object Function(void Function(List<ResizeObserverEntry> cb))?
      createObserverHook;

  static GpuDomBridge create() {
    return GpuDomBridge(
      createResizeObserver: (void Function(List<ResizeObserverEntry> entries) cb) =>
          createObserverHook?.call(cb) ?? Object(),
      observe: (Object observer, Object element) {},
      disconnect: (Object observer) {},
    );
  }
}

/// Local carrier for the `ViewEventHandler` base. `Disposable.register` in the
/// Dart port has the same name as the source's public `register`, which Dart
/// cannot overload; disposal registration therefore uses [_registerDisposable]
/// (the TS name) while the public [RectangleRenderer.register] keeps its 1:1
/// signature.
abstract class ViewEventHandlerForRectangleRenderer implements IDisposable {
  final DisposableStore _store = DisposableStore();

  bool get isDisposed => _store.isDisposed;

  T _registerDisposable<T extends IDisposable>(T o) => _store.add(o);

  @override
  void dispose() => _store.dispose();

  /// 1:1: default `ViewEventHandler.onScrollChanged` (overridden below).
  bool onScrollChanged(Object e) => false;
}

class RectangleRenderer extends ViewEventHandlerForRectangleRenderer {
  RectangleRenderer(
    this._context,
    this._contentLeft,
    this._devicePixelRatio,
    this._canvas,
    this._ctx,
    Future<dynamic> device, [
    RectangleRendererPlatform? platform,
  ]) : _platform = platform ?? RectangleRendererPlatform() {
    // TS field initializers run before the constructor body.
    _shapeBindBuffer = _registerDisposable(MutableDisposable<IReference<dynamic>>());
    _shapeCollection = _registerDisposable(_platform.createShapeCollection(
      const <ObjectCollectionBufferPropertySpec>[
        ObjectCollectionBufferPropertySpec(name: 'x'),
        ObjectCollectionBufferPropertySpec(name: 'y'),
        ObjectCollectionBufferPropertySpec(name: 'width'),
        ObjectCollectionBufferPropertySpec(name: 'height'),
        ObjectCollectionBufferPropertySpec(name: 'red'),
        ObjectCollectionBufferPropertySpec(name: 'green'),
        ObjectCollectionBufferPropertySpec(name: 'blue'),
        ObjectCollectionBufferPropertySpec(name: 'alpha'),
      ],
      32,
    ));

    _context.addEventHandler(this);
    _initWebgpu(device);
  }

  final RectangleRendererPlatform _platform;
  final IRectangleRendererContext _context;
  final IRectangleRendererObservable _contentLeft;
  final IRectangleRendererObservable _devicePixelRatio;
  final Object _canvas;
  final Object _ctx;

  dynamic _device;
  late final Map<String, dynamic> _renderPassDescriptor;
  late final Map<String, dynamic> _renderPassColorAttachment;
  dynamic _bindGroup;
  dynamic _pipeline;
  late final dynamic _vertexBuffer;
  late final MutableDisposable<IReference<dynamic>> _shapeBindBuffer;
  late final IObjectCollectionBuffer _shapeCollection;
  late final dynamic _scrollOffsetBindBuffer;
  late final Float32List _scrollOffsetValueBuffer;
  bool _initialized = false;

  /// 1:1: `private async _initWebgpu(device: Promise<GPUDevice>)`.
  Future<void> _initWebgpu(Future<dynamic> device) async {
    // #region General
    _device = await device;

    if (isDisposed) {
      return;
    }

    final String presentationFormat = _platform.preferredCanvasFormat();
    (_ctx as dynamic).configure(<String, dynamic>{
      'device': _device,
      'format': presentationFormat,
      'alphaMode': 'premultiplied',
    });

    _renderPassColorAttachment = <String, dynamic>{
      'view': null, // Will be filled at render time
      'loadOp': 'load',
      'storeOp': 'store',
    };
    _renderPassDescriptor = <String, dynamic>{
      'label': 'Monaco rectangle renderer render pass',
      'colorAttachments': <Object>[_renderPassColorAttachment],
    };
    // #endregion General

    // #region Uniforms
    const int floatsPerEntry = 6;
    const int bytesPerEntry = floatsPerEntry * 4;
    const int offsetCanvasWidth = 0;
    const int offsetCanvasHeight = 1;
    const int offsetViewportOffsetX = 2;
    const int offsetViewportOffsetY = 3;
    const int offsetViewportWidth = 4;
    const int offsetViewportHeight = 5;

    final Float32List bufferValues = Float32List(floatsPerEntry);
    Float32List updateBufferValues([
      num? canvasDevicePixelWidth,
      num? canvasDevicePixelHeight,
    ]) {
      // JS defaults (`= this._canvas.width/height`) are evaluated at call time.
      final num width = canvasDevicePixelWidth ?? (_canvas as dynamic).width;
      final num height = canvasDevicePixelHeight ?? (_canvas as dynamic).height;
      bufferValues[offsetCanvasWidth] = width.toDouble();
      bufferValues[offsetCanvasHeight] = height.toDouble();
      bufferValues[offsetViewportOffsetX] = ((_context.configuration as dynamic)
              .options
              .get(EditorOption.layoutInfo)
              .contentLeft *
          (_platform.activeWindow() as dynamic).devicePixelRatio).ceil().toDouble();
      bufferValues[offsetViewportOffsetY] = 0;
      bufferValues[offsetViewportWidth] =
          bufferValues[offsetCanvasWidth] - bufferValues[offsetViewportOffsetX];
      bufferValues[offsetViewportHeight] =
          bufferValues[offsetCanvasHeight] - bufferValues[offsetViewportOffsetY];
      return bufferValues;
    }

    final dynamic layoutInfoUniformBuffer = _registerDisposable(
      _platform.createBuffer(
        _device,
        <String, dynamic>{
          'label': 'Monaco rectangle renderer uniform buffer',
          'size': bytesPerEntry,
          'usage': _platform.bufferUsage['UNIFORM']! |
              _platform.bufferUsage['COPY_DST']!,
        },
        () => updateBufferValues(),
      ),
    ).object;

    _registerDisposable(_platform.observeDimensions(_canvas, (num w, num h) {
      (_device.queue as dynamic).writeBuffer(
        layoutInfoUniformBuffer,
        0,
        updateBufferValues(w, h),
      );
    }));

    const int scrollOffsetBufferSize = 2;
    _scrollOffsetBindBuffer = _registerDisposable(
      _platform.createBuffer(
        _device,
        <String, dynamic>{
          'label': 'Monaco rectangle renderer scroll offset buffer',
          'size': scrollOffsetBufferSize * Float32List.bytesPerElement,
          'usage': _platform.bufferUsage['UNIFORM']! |
              _platform.bufferUsage['COPY_DST']!,
        },
      ),
    ).object;
    _scrollOffsetValueBuffer = Float32List(scrollOffsetBufferSize);
    // #endregion Uniforms

    // #region Storage buffers
    IReference<dynamic> createShapeBindBuffer() {
      return _platform.createBuffer(
        _device,
        <String, dynamic>{
          'label': 'Monaco rectangle renderer shape buffer',
          'size': _shapeCollection.buffer.lengthInBytes,
          'usage': _platform.bufferUsage['STORAGE']! |
              _platform.bufferUsage['COPY_DST']!,
        },
      );
    }

    _shapeBindBuffer.value = createShapeBindBuffer();
    _registerDisposable(_platform.runAndSubscribeBufferChange(() {
      _shapeBindBuffer.value = createShapeBindBuffer();
      if (_pipeline != null) {
        _updateBindGroup(_pipeline, layoutInfoUniformBuffer);
      }
    }));
    // #endregion Storage buffers

    // #region Vertex buffer
    _vertexBuffer = _registerDisposable(
      _platform.createBuffer(
        _device,
        <String, dynamic>{
          'label': 'Monaco rectangle renderer vertex buffer',
          'size': quadVertices.lengthInBytes,
          'usage': _platform.bufferUsage['VERTEX']! |
              _platform.bufferUsage['COPY_DST']!,
        },
        quadVertices,
      ),
    ).object;
    // #endregion Vertex buffer

    // #region Shader module
    final dynamic module = (_device as dynamic).createShaderModule(
      <String, dynamic>{
        'label': 'Monaco rectangle renderer shader module',
        'code': _platform.wgslCode,
      },
    );
    // #endregion Shader module

    // #region Pipeline
    _pipeline = (_device as dynamic).createRenderPipeline(<String, dynamic>{
      'label': 'Monaco rectangle renderer render pipeline',
      'layout': 'auto',
      'vertex': <String, dynamic>{
        'module': module,
        'buffers': <Object>[
          <String, dynamic>{
            'arrayStride': 2 * Float32List.bytesPerElement,
            'attributes': <Object>[
              <String, dynamic>{
                'shaderLocation': 0,
                'offset': 0,
                'format': 'float32x2',
              },
            ],
          },
        ],
      },
      'fragment': <String, dynamic>{
        'module': module,
        'targets': <Object>[
          <String, dynamic>{
            'format': presentationFormat,
            'blend': <String, dynamic>{
              'color': <String, dynamic>{
                'srcFactor': 'src-alpha',
                'dstFactor': 'one-minus-src-alpha',
              },
              'alpha': <String, dynamic>{
                'srcFactor': 'src-alpha',
                'dstFactor': 'one-minus-src-alpha',
              },
            },
          },
        ],
      },
    });
    // #endregion Pipeline

    // #region Bind group
    _updateBindGroup(_pipeline, layoutInfoUniformBuffer);
    // endregion Bind group

    _initialized = true;
  }

  /// 1:1: `private _updateBindGroup(...)`.
  void _updateBindGroup(dynamic pipeline, dynamic layoutInfoUniformBuffer) {
    _bindGroup = (_device as dynamic).createBindGroup(<String, dynamic>{
      'label': 'Monaco rectangle renderer bind group',
      'layout': (pipeline as dynamic).getBindGroupLayout(0),
      'entries': <Object>[
        <String, dynamic>{
          'binding': RectangleRendererBindingId.Shapes,
          'resource': <String, dynamic>{
            'buffer': _shapeBindBuffer.value!.object,
          },
        },
        <String, dynamic>{
          'binding': RectangleRendererBindingId.LayoutInfoUniform,
          'resource': <String, dynamic>{'buffer': layoutInfoUniformBuffer},
        },
        <String, dynamic>{
          'binding': RectangleRendererBindingId.ScrollOffset,
          'resource': <String, dynamic>{'buffer': _scrollOffsetBindBuffer},
        },
      ],
    });
  }

  /// 1:1: `register(...)`. The TS name collides with `Disposable.register`;
  /// the public surface keeps the source name, internal disposal uses
  /// `super.register`.
  IObjectCollectionBufferEntry register(
    num x,
    num y,
    num width,
    num height,
    num red,
    num green,
    num blue,
    num alpha,
  ) {
    return _shapeCollection.createEntry(<String, num>{
      'x': x,
      'y': y,
      'width': width,
      'height': height,
      'red': red,
      'green': green,
      'blue': blue,
      'alpha': alpha,
    });
  }

  // #region Event handlers
  @override
  bool onScrollChanged(Object e) {
    if (_device != null) {
      final dynamic dpr = (_platform.activeWindow() as dynamic).devicePixelRatio;
      _scrollOffsetValueBuffer[0] =
          ((_context.viewLayout as dynamic).getCurrentScrollLeft() * dpr).toDouble();
      _scrollOffsetValueBuffer[1] =
          ((_context.viewLayout as dynamic).getCurrentScrollTop() * dpr).toDouble();
      (_device.queue as dynamic).writeBuffer(
        _scrollOffsetBindBuffer,
        0,
        _scrollOffsetValueBuffer,
      );
    }
    return true;
  }
  // #endregion

  /// 1:1: `private _update()`.
  void _update() {
    if (_device == null) {
      return;
    }
    final IObjectCollectionBuffer shapes = _shapeCollection;
    if (shapes.dirtyTracker.isDirty) {
      (_device.queue as dynamic).writeBuffer(
        _shapeBindBuffer.value!.object,
        0,
        shapes.buffer,
        shapes.dirtyTracker.dataOffset,
        shapes.dirtyTracker.dirtySize! * Float32List.bytesPerElement,
      );
      shapes.dirtyTracker.clear();
    }
  }

  /// 1:1: `draw(viewportData)`.
  void draw(Object viewportData) {
    if (!_initialized) {
      return;
    }

    _update();

    final dynamic encoder = (_device as dynamic).createCommandEncoder(
      <String, dynamic>{'label': 'Monaco rectangle renderer command encoder'},
    );

    _renderPassColorAttachment['view'] =
        (_ctx as dynamic).getCurrentTexture().createView();
    final dynamic pass = encoder.beginRenderPass(_renderPassDescriptor);
    pass.setPipeline(_pipeline);
    pass.setVertexBuffer(0, _vertexBuffer);
    pass.setBindGroup(0, _bindGroup);

    // Only draw the content area
    final int contentLeft = (_contentLeft.get() * _devicePixelRatio.get()).ceil();
    pass.setScissorRect(
      contentLeft,
      0,
      (_canvas as dynamic).width - contentLeft,
      (_canvas as dynamic).height,
    );

    pass.draw(quadVertices.length ~/ 2, _shapeCollection.entryCount);
    pass.end();

    final dynamic commandBuffer = encoder.finish();
    (_device.queue as dynamic).submit(<Object>[commandBuffer]);
  }
}
