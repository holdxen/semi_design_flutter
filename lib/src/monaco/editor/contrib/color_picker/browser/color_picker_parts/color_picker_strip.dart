// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/colorPicker/browser/colorPickerParts/colorPickerStrip.ts
// (128 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../../base/browser/dom.dart' as dom
    show DomElement, EventType, addDisposableListener, document, getDomNodePagePosition;
import '../../../../../base/browser/global_pointer_move_monitor.dart'
    show GlobalPointerMoveMonitor;
import '../../../../../base/common/color.dart' show Color, ColorFormatCSS, RGBA;
import '../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../colorPicker/browser/color_picker_model.dart' show ColorPickerModel;
import '../../../colorPicker/browser/color_picker_participant_utils.dart' show ColorPickerWidgetType;

dom.DomElement _append(dom.DomElement parent, Object child) {
  parent.append(child);
  return child as dom.DomElement;
}

dom.DomElement _dollar(String selector) {
  final List<String> parts = selector.split('.');
  final dom.DomElement element = dom.document.createElement(parts.first);
  for (final String part in parts.skip(1)) {
    element.classList.add(part);
  }
  return element;
}

/// 1:1: `export abstract class Strip`.
abstract class Strip extends Disposable {
  Strip(this.container, this.model, this.type) : super() {
    if (type == ColorPickerWidgetType.Standalone) {
      domNode = _append(container, _dollar('div.standalone-strip'));
      overlay = _append(domNode, _dollar('div.standalone-overlay'));
    } else {
      domNode = _append(container, _dollar('div.strip'));
      overlay = _append(domNode, _dollar('div.overlay'));
    }
    slider = _append(domNode, _dollar('div.slider'));
    slider.style['top'] = '0px';

    monitor = register(GlobalPointerMoveMonitor());
    _onDidChange = register(Emitter<double>());
    onDidChange = _onDidChange.event;
    _onColorFlushed = register(Emitter<void>());
    onColorFlushed = _onColorFlushed.event;

    register(dom.addDisposableListener(
        domNode, dom.EventType.POINTER_DOWN, (Object e) => onPointerDown(e)));
    register(model.onDidChangeColor((Color color) => onDidChangeColor(color)));
    layout();
  }

  final dom.DomElement container;
  final ColorPickerModel model;
  final String type;

  late final dom.DomElement domNode;
  late final dom.DomElement overlay;
  late final dom.DomElement slider;
  late final GlobalPointerMoveMonitor monitor;
  late final Emitter<double> _onDidChange;
  late final Event<double> onDidChange;
  late final Emitter<void> _onColorFlushed;
  late final Event<void> onColorFlushed;

  int height = 0;

  void layout() {
    height = domNode.offsetHeight - slider.offsetHeight;
    final double value = getValue(model.color);
    updateSliderPosition(value);
  }

  void onDidChangeColor(Color color) {
    final double value = getValue(color);
    updateSliderPosition(value);
  }

  void onPointerDown(Object event) {
    final dynamic e = event;
    final Object? target = e.target;
    if (target == null) return;
    // TS `e.target instanceof Element`: DOM carriers are element-like.
    final dom.DomElement targetElement = target as dom.DomElement;
    final Object origin = dom.getDomNodePagePosition(domNode);
    domNode.classList.add('grabbing');

    if (!identical(targetElement, slider)) {
      onDidChangeTop((e.offsetY as num).toDouble());
    }
    monitor.startMonitoring(targetElement, e.pointerId as int, e.buttons as int,
        (Object ev) => onDidChangeTop(
            ((ev as dynamic).pageY as num).toDouble() -
                ((origin as dynamic).top as num)),
        ([Object? browserEvent]) {});

    late final IDisposable pointerUpListener;
    pointerUpListener = dom.addDisposableListener(
      targetElement.ownerDocument!,
      dom.EventType.POINTER_UP,
      (Object ev) {
        _onColorFlushed.fire(null);
        pointerUpListener.dispose();
        monitor.stopMonitoring(true);
        domNode.classList.remove('grabbing');
      },
      true,
    );
    register(pointerUpListener);
  }

  void onDidChangeTop(num top) {
    final double value =
        (1 - (top / height)).clamp(0, 1).toDouble();
    updateSliderPosition(value);
    _onDidChange.fire(value);
  }

  void updateSliderPosition(double value) {
    final num top = (1 - value) * height;
    slider.style['top'] =
        '${top is double && top == top.roundToDouble() ? top.toInt() : top}px';
  }

  double getValue(Color color);
}

/// 1:1: `export class OpacityStrip`.
class OpacityStrip extends Strip {
  OpacityStrip(dom.DomElement container, ColorPickerModel model, String type)
      : super(container, model, type) {
    domNode.classList.add('opacity-strip');
    onDidChangeColor(model.color);
  }

  @override
  void onDidChangeColor(Color color) {
    super.onDidChangeColor(color);
    final int r = color.rgba.r;
    final int g = color.rgba.g;
    final int b = color.rgba.b;
    final Color opaque = Color(RGBA(r, g, b, 1));
    final Color transparent = Color(RGBA(r, g, b, 0));
    overlay.style['background'] =
        'linear-gradient(to bottom, ${ColorFormatCSS.format(opaque)} 0%, ${ColorFormatCSS.format(transparent)} 100%)';
  }

  @override
  double getValue(Color color) => color.hsva.a;
}

/// 1:1: `export class HueStrip`.
class HueStrip extends Strip {
  HueStrip(dom.DomElement container, ColorPickerModel model, String type)
      : super(container, model, type) {
    domNode.classList.add('hue-strip');
  }

  @override
  double getValue(Color color) => 1 - (color.hsva.h / 360);
}
