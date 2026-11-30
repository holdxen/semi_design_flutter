// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/modes/... (colorPicker pointer
// monitor test): editor/contrib/color_picker/test/browser/
// colorPickerPointerMonitor.test.ts (62 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../base/browser/dom.dart' as dom
    show DomElement, DomEvent, document;
import '../../../base/common/color.dart' show Color;
import '../../../base/common/lifecycle.dart'
    show
        DisposableTracker,
        IDisposable,
        setDisposableTracker;
import '../../contrib/color_picker/browser/color_picker_model.dart'
    show ColorPickerModel, IColorPresentation;
import '../../contrib/color_picker/browser/color_picker_participant_utils.dart'
    show ColorPickerWidgetType;
import '../../contrib/color_picker/browser/color_picker_parts/color_picker_saturation_box.dart'
    show
        IColorPickerModelForSaturationBox,
        ISaturationCanvas,
        ISaturationContext,
        ISaturationGradient,
        ISaturationNode,
        ISaturationPointerMonitor,
        SaturationBox,
        SaturationBoxDomEnvironment,
        SaturationPointerEvent;
import '../../contrib/color_picker/browser/color_picker_parts/color_picker_strip.dart'
    show HueStrip, OpacityStrip;

class _Node implements ISaturationNode {
  _Node(this.className);
    String className;
  @override
  final Map<String, String> style = <String, String>{};
  @override
  int get offsetWidth => 200;
  @override
  int get offsetHeight => 200;
  @override
  List<ISaturationNode> get children => _children;
  final List<ISaturationNode> _children = <ISaturationNode>[];
  final Map<String, List<void Function(Object)>> _listeners =
      <String, List<void Function(Object)>>{};

  @override
  ISaturationNode appendChild(ISaturationNode child) {
    _children.add(child);
    return child;
  }

  @override
  IDisposable addListener(String type, void Function(Object event) listener) {
    final List<void Function(Object)> list =
        _listeners.putIfAbsent(type, () => <void Function(Object)>[]);
    list.add(listener);
    return _RemoveListener(list, listener);
  }

  void fire(String type, Object event) {
    for (final void Function(Object) cb in List<void Function(Object)>.of(_listeners[type] ?? <void Function(Object)>[])) {
      cb(event);
    }
  }
}

class _RemoveListener implements IDisposable {
  _RemoveListener(this.list, this.listener);
  final List<void Function(Object)> list;
  final void Function(Object) listener;
  @override
  void dispose() => list.remove(listener);
}

class _Gradient implements ISaturationGradient {
  @override
  void addColorStop(double offset, String color) {}
}

class _Context implements ISaturationContext {
  @override
  ISaturationGradient createLinearGradient(int x0, int y0, int x1, int y1) =>
      _Gradient();
  @override
  void rect(int x, int y, int width, int height) {}
  @override
  set fillStyle(Object value) {}
  @override
  void fill() {}
}

class _Canvas extends _Node implements ISaturationCanvas {
  _Canvas() : super('canvas');
  @override
  int width = 200;
  @override
  int height = 200;
  @override
  ISaturationContext getContext(String kind) => _Context();
}

class _Monitor implements ISaturationPointerMonitor {
  @override
  bool isMonitoring() => false;
  @override
  void startMonitoring(ISaturationNode initialElement, int pointerId, int buttons,
      void Function(Object event) cb, [void Function(Object? event)? stop]) {}
  @override
  void stopMonitoring(bool invokeStopCallback) {}
}

class _ModelAdapter implements IColorPickerModelForSaturationBox {
  _ModelAdapter(this.model);
  final ColorPickerModel model;
  @override
  Color get color => model.color;
  @override
  IDisposable onDidChangeColor(void Function(Color color) listener) =>
      model.onDidChangeColor(listener);
}

SaturationBoxDomEnvironment _environment() => SaturationBoxDomEnvironment(
      createNode: (String description) => _Node(description.replaceFirst('.', '')),
      createCanvas: () => _Canvas(),
      getDomNodePagePosition: (ISaturationNode node) => (left: 0.0, top: 0.0),
      getOwnerDocument: (ISaturationNode node) => node,
    );

class _Control {
  _Control(this.name, this.selector, this.create);

  final String name;
  final String selector;
  final IDisposable Function(ColorPickerModel model) create;
}

IDisposable _saturation(Object container, ColorPickerModel model) =>
    SaturationBox(container as dynamic, _ModelAdapter(model), 1, _environment(), _Monitor());

IDisposable _hue(Object container, ColorPickerModel model) =>
    HueStrip(container as dynamic, model, ColorPickerWidgetType.Hover);

IDisposable _opacity(Object container, ColorPickerModel model) =>
    OpacityStrip(container as dynamic, model, ColorPickerWidgetType.Hover);

SaturationPointerEvent _pointer(Object target) => SaturationPointerEvent(
      target: target,
      pointerId: 1,
      buttons: 1,
      offsetX: 10,
      offsetY: 10,
      pageX: 10,
      pageY: 10,
    );

void runAll() {
  final List<_Control> controls = <_Control>[
    _Control('saturation box', 'saturation-wrap', (ColorPickerModel model) =>
        _saturation(_Node('container'), model)),
    _Control('hue strip', 'strip', (ColorPickerModel model) =>
        _hue(dom.document.createElement('div'), model)),
    _Control('opacity strip', 'strip', (ColorPickerModel model) =>
        _opacity(dom.document.createElement('div'), model)),
  ];

  for (final _Control control in controls) {
    final DisposableTracker tracker = DisposableTracker();
    setDisposableTracker(tracker);
    final ColorPickerModel model = ColorPickerModel(
      Color.red,
      <IColorPresentation>[IColorPresentation('x')],
      0,
    );
    // The real test disposes the fixture through a DisposableStore; here the
    // control is owned explicitly and released at the end of the case.
    final IDisposable widget = control.create(model);
    int flushed = 0;
    final IDisposable listener =
        (widget as dynamic).onColorFlushed((Object? e) => flushed++);
    final int initialCount = tracker.getTrackedDisposables().length;

    for (int i = 0; i < 5; i++) {
      if (control.name == 'saturation box') {
        final _Node target = (widget as dynamic).domNode as _Node;
        target.fire('pointerdown', _pointer(target));
        target.fire('pointerup', _pointer(target));
      } else {
        final dom.DomElement target = (widget as dynamic).domNode as dom.DomElement;
        target.dispatchEvent(
            'pointerdown',
            dom.DomEvent('pointerdown', target: target)
              ..pointerId = 1
              ..buttons = 1);
        dom.document.dispatchEvent(
            'pointerup', dom.DomEvent('pointerup', target: dom.document));
      }
    }

    if (tracker.getTrackedDisposables().length != initialCount || flushed != 5) {
      throw StateError(
        '${control.name}: tracked=${tracker.getTrackedDisposables().length}/'
        '$initialCount flushed=$flushed',
      );
    }
    listener.dispose();
    widget.dispose();
    setDisposableTracker(null);
  }
}
