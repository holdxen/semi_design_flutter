// 1:1 replay of editor/browser/gpu/rectangleRenderer.ts (297 lines) against
// truth produced by tool/ts2dart/_batch737_truth.cjs (real TS + GPU/DOM fakes).
import 'dart:async' show Completer;
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable, IReference;
import 'package:semi_design_flutter/src/monaco/editor/browser/gpu/buffer_dirty_tracker.dart'
    show IBufferDirtyTrackerReader;
import 'package:semi_design_flutter/src/monaco/editor/browser/gpu/object_collection_buffer.dart'
    show
        IObjectCollectionBuffer,
        IObjectCollectionBufferEntry,
        ObjectCollectionBufferPropertySpec,
        ObjectCollectionPropertyValues;
import 'package:semi_design_flutter/src/monaco/editor/browser/gpu/rectangle_renderer.dart'
    show
        IRectangleRendererContext,
        IRectangleRendererObservable,
        RectangleRenderer,
        RectangleRendererPlatform;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch737_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) => MapEntry<String, Object?>(key as String, _norm(v)),
    );
  }
  return value;
}

class _State {
  final List<List<Object?>> calls = <List<Object?>>[];
  final List<Object> handlers = <Object>[];
  final List<void Function(num w, num h)> observeCallbacks =
      <void Function(num w, num h)>[];
  final List<void Function()> bufferChangeCallbacks = <void Function()>[];
  num dpr = 2;
  num contentLeft = 10;
  int canvasWidth = 800;
  int canvasHeight = 600;
  num scrollLeft = 120;
  num scrollTop = 240;
  String format = 'bgra8unorm';
  int bufferCounter = 0;
}

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

class _Window {
  const _Window(this.devicePixelRatio);
  final num devicePixelRatio;
}

class _Canvas {
  _Canvas(this.state);
  final _State state;
  int get width => state.canvasWidth;
  int get height => state.canvasHeight;
}

class _View {
  const _View(this.label);
  final String label;
}

class _Ctx {
  _Ctx(this.state);
  final _State state;
  void configure(Object descriptor) {
    final Map<String, dynamic> d = descriptor as Map<String, dynamic>;
    state.calls.add(<Object?>['ctx.configure', d['format'], d['alphaMode']]);
  }

  Object getCurrentTexture() => _Texture(state);
}

class _Texture {
  const _Texture(this.state);
  final _State state;
  Object createView() => const _View('canvas-view');
}

class _FakeBuffer {
  const _FakeBuffer(this.label, this.size, this.usage);
  final String label;
  final int size;
  final int usage;
}

class _BufferRef implements IReference<dynamic> {
  const _BufferRef(this.buffer);
  final _FakeBuffer buffer;
  @override
  dynamic get object => buffer;
  @override
  void dispose() {}
}

class _FakePipeline {
  const _FakePipeline(this.label);
  final String label;
  Object getBindGroupLayout(int index) => _View('layout:$index');
}

class _FakeBindGroup {
  const _FakeBindGroup(this.label);
  final String label;
}

class _FakeCommandBuffer {
  const _FakeCommandBuffer(this.label);
  final String label;
}

class _Pass {
  _Pass(this.state);
  final _State state;
  void setPipeline(Object p) =>
      state.calls.add(<Object?>['pass.setPipeline', (p as _FakePipeline).label]);
  void setVertexBuffer(int slot, Object b) => state.calls
      .add(<Object?>['pass.setVertexBuffer', slot, (b as _FakeBuffer).label]);
  void setBindGroup(int slot, Object g) => state.calls
      .add(<Object?>['pass.setBindGroup', slot, (g as _FakeBindGroup).label]);
  void setScissorRect(num x, num y, num w, num h) =>
      state.calls.add(<Object?>['pass.setScissorRect', x, y, w, h]);
  void draw(num vertexCount, num instanceCount) =>
      state.calls.add(<Object?>['pass.draw', vertexCount, instanceCount]);
  void end() => state.calls.add(<Object?>['pass.end']);
}

class _Encoder {
  _Encoder(this.state);
  final _State state;
  Object beginRenderPass(Object descriptor) {
    final Map<String, dynamic> d = descriptor as Map<String, dynamic>;
    state.calls
        .add(<Object?>['encoder.beginRenderPass', d['label']]);
    return _Pass(state);
  }

  Object finish() {
    state.calls.add(<Object?>['encoder.finish']);
    return const _FakeCommandBuffer('commandBuffer');
  }
}

class _Queue {
  _Queue(this.state);
  final _State state;

  void writeBuffer(
    Object buffer,
    int offset,
    Object values, [
    int? dataOffset,
    int? byteLength,
  ]) {
    final List<Object?> args = <Object?>[
      'queue.writeBuffer',
      (buffer as _FakeBuffer).label,
      offset,
      _summarize(values),
    ];
    if (dataOffset != null) args.add(dataOffset);
    if (byteLength != null) args.add(byteLength);
    state.calls.add(args);
  }

  void submit(List<Object> list) {
    state.calls.add(<Object?>[
      'queue.submit',
      list.map((Object b) => (b as _FakeCommandBuffer).label).toList(),
    ]);
  }
}

Object _summarize(Object values) {
  if (values is Float32List) {
    return <Object?>[
      '<Float32Array>',
      values.length,
      values.take(6).toList(),
    ];
  }
  if (values is ByteBuffer) {
    return <String, Object?>{'byteLength': values.lengthInBytes};
  }
  return values;
}

class _Device {
  _Device(this.state) : queue = _Queue(state);
  final _State state;
  final _Queue queue;

  Object createBuffer(Object descriptor) {
    final Map<String, dynamic> d = descriptor as Map<String, dynamic>;
    final _FakeBuffer buffer =
        _FakeBuffer(d['label'] as String, d['size'] as int, d['usage'] as int);
    state.bufferCounter++;
    state.calls.add(<Object?>[
      'createBuffer',
      buffer.label,
      buffer.size,
      buffer.usage,
    ]);
    return buffer;
  }

  Object createShaderModule(Object descriptor) {
    final Map<String, dynamic> d = descriptor as Map<String, dynamic>;
    state.calls
        .add(<Object?>['createShaderModule', d['label'], d['code']]);
    return _View(d['label'] as String);
  }

  Object createRenderPipeline(Object descriptor) {
    final Map<String, dynamic> d = descriptor as Map<String, dynamic>;
    final Map<String, dynamic> vertex = d['vertex'] as Map<String, dynamic>;
    final Map<String, dynamic> buffer =
        (vertex['buffers'] as List<Object>).first as Map<String, dynamic>;
    final Map<String, dynamic> target =
        ((d['fragment'] as Map<String, dynamic>)['targets'] as List<Object>)
            .first as Map<String, dynamic>;
    state.calls.add(<Object?>[
      'createRenderPipeline',
      d['label'],
      d['layout'],
      buffer['arrayStride'],
      target['format'],
      target['blend'],
    ]);
    return _FakePipeline(d['label'] as String);
  }

  Object createBindGroup(Object descriptor) {
    final Map<String, dynamic> d = descriptor as Map<String, dynamic>;
    final List<Object?> entries = (d['entries'] as List<Object>)
        .map((Object entry) {
      final Map<String, dynamic> e = entry as Map<String, dynamic>;
      final Map<String, dynamic> resource = e['resource'] as Map<String, dynamic>;
      return <Object?>[e['binding'], (resource['buffer'] as _FakeBuffer).label];
    }).toList();
    state.calls.add(<Object?>['createBindGroup', d['label'], entries]);
    return _FakeBindGroup(d['label'] as String);
  }

  Object createCommandEncoder(Object descriptor) {
    final Map<String, dynamic> d = descriptor as Map<String, dynamic>;
    state.calls.add(<Object?>['createCommandEncoder', d['label']]);
    return _Encoder(state);
  }
}

class _FakeEntry implements IObjectCollectionBufferEntry {
  _FakeEntry(this.specs, this.data);
  final List<ObjectCollectionBufferPropertySpec> specs;
  final Map<String, num> data;

  List<num> get values => specs.map((ObjectCollectionBufferPropertySpec s) => data[s.name]!).toList();

  @override
  void set(String propertyName, num value) => data[propertyName] = value;

  @override
  num get(String propertyName) => data[propertyName]!;

  @override
  void setRaw(List<num> data) {
    for (int i = 0; i < data.length && i < specs.length; i++) {
      this.data[specs[i].name] = data[i];
    }
  }

  @override
  void dispose() {}
}

class _FakeDirtyTracker implements IBufferDirtyTrackerReader {
  _FakeDirtyTracker(this.collection);
  final _FakeCollection collection;
  @override
  bool get isDirty => collection.entryCount > 0 && !_cleared;
  @override
  int? get dataOffset => 0;
  @override
  int? get dirtySize => collection.entryCount;
  @override
  void clear() {
    _cleared = true;
  }

  bool _cleared = false;
}

class _FakeCollection implements IObjectCollectionBuffer {
  _FakeCollection(this.state, this.specs, this.capacity) {
    _buffer = Float32List(capacity * specs.length).buffer;
    _dirtyTracker = _FakeDirtyTracker(this);
  }
  final _State state;
  final List<ObjectCollectionBufferPropertySpec> specs;
  final int capacity;
  late final _FakeDirtyTracker _dirtyTracker;

  late final ByteBuffer _buffer;
  @override
  ByteBuffer get buffer => _buffer;
  @override
  Float32List get view => Float32List(0);
  @override
  int get bufferUsedSize => viewUsedSize * Float32List.bytesPerElement;
  @override
  int get viewUsedSize => entryCount * specs.length;
  @override
  int get entryCount => _entries.length;
  @override
  IBufferDirtyTrackerReader get dirtyTracker => _dirtyTracker;
  @override
  Event<void> get onDidChange =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
          const _NoopDisposable();
  @override
  Event<void> get onDidChangeBuffer =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
          const _NoopDisposable();
  final List<_FakeEntry> _entries = <_FakeEntry>[];

  @override
  IObjectCollectionBufferEntry createEntry(ObjectCollectionPropertyValues data) {
    state.calls.add(<Object?>['createEntry', specs.map((ObjectCollectionBufferPropertySpec s) => data[s.name]).toList()]);
    final _FakeEntry entry = _FakeEntry(specs, Map<String, num>.from(data));
    _entries.add(entry);
    return entry;
  }

  @override
  void dispose() {}
}

class _Observable implements IRectangleRendererObservable {
  const _Observable(this.value);
  final num Function() value;
  @override
  num get() => value();
}

class _Configuration {
  _Configuration(this.state);
  final _State state;
  _Options get options => _Options(state);
}

class _Options {
  _Options(this.state);
  final _State state;
  Object? get(Object id) => id == EditorOption.layoutInfo
      ? _LayoutInfo(state.contentLeft)
      : null;
}

class _LayoutInfo {
  const _LayoutInfo(this.contentLeft);
  final num contentLeft;
}

class _ViewLayout {
  _ViewLayout(this.state);
  final _State state;
  num getCurrentScrollLeft() => state.scrollLeft;
  num getCurrentScrollTop() => state.scrollTop;
}

class _Context implements IRectangleRendererContext {
  _Context(this.state);
  final _State state;
  @override
  void addEventHandler(Object eventHandler) => state.handlers.add(eventHandler);
  @override
  dynamic get configuration => _Configuration(state);
  @override
  dynamic get viewLayout => _ViewLayout(state);
}

class _Harness {
  _Harness({
    Map<String, Object?> overrides = const <String, Object?>{},
    Future<dynamic>? devicePromise,
  }) {
    // Fresh fake state for every case (global counters reset).
    final _State s = _State();
    for (final MapEntry<String, Object?> e in overrides.entries) {
      switch (e.key) {
        case 'dpr':
          s.dpr = e.value! as num;
        case 'contentLeft':
          s.contentLeft = e.value! as num;
        case 'scrollLeft':
          s.scrollLeft = e.value! as num;
        case 'scrollTop':
          s.scrollTop = e.value! as num;
        case 'format':
          s.format = e.value! as String;
      }
    }
    state = s;
    final _Device device = _Device(s);
    final RectangleRendererPlatform platform = RectangleRendererPlatform(
      activeWindow: () => _Window(s.dpr),
      observeDimensions: (Object canvas, void Function(num w, num h) cb) {
        s.observeCallbacks.add(cb);
        s.calls.add(<Object?>['observeDevicePixelDimensions']);
        return const _NoopDisposable();
      },
      runAndSubscribeBufferChange: (void Function() cb) {
        s.bufferChangeCallbacks.add(cb);
        cb(); // Event.runAndSubscribe fires the callback immediately
        return const _NoopDisposable();
      },
      createBuffer: (dynamic dev, Object descriptor, [Object? initialValues]) {
        final _FakeBuffer buffer = dev.createBuffer(descriptor) as _FakeBuffer;
        if (initialValues != null) {
          final Object values = initialValues is Function
              ? initialValues() as Object
              : initialValues;
          dev.queue.writeBuffer(buffer, 0, values);
        }
        return _BufferRef(buffer);
      },
      createShapeCollection: (
        List<ObjectCollectionBufferPropertySpec> specs,
        int capacity,
      ) =>
          _FakeCollection(s, specs, capacity),
      preferredCanvasFormat: () => s.format,
      wgslCode: 'wgsl-rectangle-renderer',
    );
    renderer = RectangleRenderer(
      _Context(s),
      _Observable(() => s.contentLeft),
      _Observable(() => s.dpr),
      _Canvas(s),
      _Ctx(s),
      devicePromise ?? Future<dynamic>.value(device),
      platform,
    );
  }

  late final _State state;
  late final RectangleRenderer renderer;

  Future<void> flush() async {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<Map<String, Object?>> _replay(String name) async {
  switch (name) {
    case 'init':
      final _Harness h = _Harness();
      await h.flush();
      return <String, Object?>{
        'calls': h.state.calls,
        'handlers': h.state.handlers.length,
        'initialized': h.state.calls.isNotEmpty,
      };
    case 'dprObserver':
      final _Harness h = _Harness(overrides: <String, Object?>{
        'dpr': 1.5,
        'contentLeft': 10.2,
      });
      await h.flush();
      final int from = h.state.calls.length;
      h.state.observeCallbacks[0](640, 480);
      return <String, Object?>{'calls': h.state.calls.sublist(from)};
    case 'shapeRecreate':
      final _Harness h = _Harness();
      await h.flush();
      final int from = h.state.calls.length;
      h.state.bufferChangeCallbacks[0]();
      return <String, Object?>{'calls': h.state.calls.sublist(from)};
    case 'register':
      final _Harness h = _Harness();
      await h.flush();
      final int from = h.state.calls.length;
      final IObjectCollectionBufferEntry entry =
          h.renderer.register(1, 2, 3, 4, 0.1, 0.2, 0.3, 0.5);
      return <String, Object?>{
        'calls': h.state.calls.sublist(from),
        'entry': (entry as _FakeEntry).values,
      };
    case 'scroll':
      final _Harness h = _Harness();
      await h.flush();
      final int from = h.state.calls.length;
      final bool result = h.renderer.onScrollChanged(Object());
      return <String, Object?>{
        'result': result,
        'calls': h.state.calls.sublist(from),
      };
    case 'drawEmpty':
      final _Harness h = _Harness();
      await h.flush();
      final int from = h.state.calls.length;
      h.renderer.draw(Object());
      return <String, Object?>{'calls': h.state.calls.sublist(from)};
    case 'drawWithEntries':
      final _Harness h = _Harness();
      await h.flush();
      h.renderer.register(1, 2, 3, 4, 0.1, 0.2, 0.3, 0.5);
      h.renderer.register(5, 6, 7, 8, 0.9, 0.8, 0.7, 1);
      final int from = h.state.calls.length;
      h.renderer.draw(Object());
      return <String, Object?>{'calls': h.state.calls.sublist(from)};
    case 'beforeInit':
      final _Harness h = _Harness(
        devicePromise: Completer<dynamic>().future,
      );
      final bool result = h.renderer.onScrollChanged(Object());
      h.renderer.draw(Object());
      return <String, Object?>{'result': result, 'calls': h.state.calls};
    case 'disposedDuringInit':
      final _Harness h = _Harness();
      h.renderer.dispose();
      await h.flush();
      return <String, Object?>{
        'calls': h.state.calls,
        'handled': h.state.handlers.length,
        'initialized': h.state.calls.isNotEmpty,
      };
    default:
      throw StateError('Unknown truth case: $name');
  }
}

void main() {
  final List<Object?> cases = (_truth['cases'] as List<Object?>?) ?? <Object?>[];
  for (final Object? raw in cases) {
    final List<Object?> entry = raw as List<Object?>;
    final String name = entry[0] as String;
    final Map<String, Object?> expected = (entry[1] as Map).cast<String, Object?>();
    test('rectangleRenderer.ts / $name', () async {
      final Map<String, Object?> actual = await _replay(name);
      expect(actual.keys, equals(expected.keys), reason: '$name keys');
      for (final String key in expected.keys) {
        expect(
          _norm(actual[key]),
          equals(_norm(expected[key])),
          reason: '$name.$key',
        );
      }
    });
  }
}
