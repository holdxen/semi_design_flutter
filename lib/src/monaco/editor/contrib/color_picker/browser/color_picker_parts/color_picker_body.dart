// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/colorPicker/browser/colorPickerParts/colorPickerBody.ts
// (99 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../../base/browser/dom.dart' as dom show DomElement, document;
import '../../../../../base/common/color.dart' show Color, HSVA;
import '../../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../colorPicker/browser/color_picker_model.dart' show ColorPickerModel;
import '../../../colorPicker/browser/color_picker_participant_utils.dart' show ColorPickerWidgetType;
import '../../../colorPicker/browser/colorPickerParts/color_picker_insert_button.dart' show InsertButton;
import '../../../colorPicker/browser/colorPickerParts/color_picker_saturation_box.dart'
    show
        IColorPickerModelForSaturationBox,
        ISaturationNode,
        SaturationBox;
import '../../../colorPicker/browser/colorPickerParts/color_picker_strip.dart' show HueStrip, OpacityStrip, Strip;

dom.DomElement _dollar(String selector) {
  final List<String> parts = selector.split('.');
  final dom.DomElement element = dom.document.createElement(parts.first);
  for (final String part in parts.skip(1)) {
    element.classList.add(part);
  }
  return element;
}

void _append(dom.DomElement parent, dom.DomElement child) {
  parent.append(child);
}

/// Adapter from the Dart DOM element to the injected saturation-node contract.
class _DomNodeAdapter implements ISaturationNode {
  _DomNodeAdapter(this.node);
  final dom.DomElement node;
  @override
  String get className => node.className;
  @override
  set className(String value) => node.className = value;
  @override
  Map<String, String> get style => node.style;
  @override
  int get offsetWidth => node.offsetWidth;
  @override
  int get offsetHeight => node.offsetHeight;
  @override
  List<ISaturationNode> get children => <ISaturationNode>[];
  @override
  ISaturationNode appendChild(ISaturationNode child) => child;
  @override
  IDisposable addListener(String type, void Function(Object event) listener) =>
      const _NoopDisposable();
}

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

/// Adapter from ColorPickerModel to the saturation-box model contract.
class _ModelAdapter implements IColorPickerModelForSaturationBox {
  _ModelAdapter(this.model);
  final ColorPickerModel model;
  @override
  Color get color => model.color;
  @override
  IDisposable onDidChangeColor(void Function(Color color) listener) =>
      model.onDidChangeColor(listener);
}

/// 1:1: `export class ColorPickerBody`.
class ColorPickerBody extends Disposable {
  ColorPickerBody(
    dom.DomElement container,
    this.model,
    this.pixelRatio,
    this.type, [
    Object? domEnvironment,
    Object? pointerMonitor,
  ]) : super() {
    domNode = _dollar('div.colorpicker-body');
    _append(container, domNode);

    saturationBox = register(SaturationBox(
      _DomNodeAdapter(domNode),
      _ModelAdapter(model),
      pixelRatio,
      domEnvironment as dynamic,
      pointerMonitor as dynamic,
    ));
    register(saturationBox.onDidChange((Object e) =>
        onDidSaturationValueChange(e as Map<String, double>)));
    register(saturationBox.onColorFlushed((Object? e) => flushColor()));

    opacityStrip = register(OpacityStrip(domNode, model, type));
    register(opacityStrip.onDidChange((double a) => onDidOpacityChange(a)));
    register(opacityStrip.onColorFlushed((Object? e) => flushColor()));

    hueStrip = register(HueStrip(domNode, model, type));
    register(hueStrip.onDidChange((double value) => onDidHueChange(value)));
    register(hueStrip.onColorFlushed((Object? e) => flushColor()));

    if (type == ColorPickerWidgetType.Standalone) {
      insertButton = register(InsertButton(domNode));
      domNode.classList.add('standalone-colorpicker');
    }
  }

  late final dom.DomElement domNode;
  late final SaturationBox saturationBox;
  late final Strip opacityStrip;
  late final Strip hueStrip;
  InsertButton? insertButton;

  final ColorPickerModel model;
  final double pixelRatio;
  final String type;

  InsertButton? get enterButton => insertButton;

  void flushColor() => model.flushColor();

  void onDidSaturationValueChange(Map<String, double> e) {
    final HSVA hsva = model.color.hsva;
    model.color = Color(HSVA(hsva.h, e['s']!, e['v']!, hsva.a));
  }

  void onDidOpacityChange(double a) {
    final HSVA hsva = model.color.hsva;
    model.color = Color(HSVA(hsva.h, hsva.s, hsva.v, a));
  }

  void onDidHueChange(double value) {
    final HSVA hsva = model.color.hsva;
    final double h = (1 - value) * 360;
    model.color =
        Color(HSVA(h == 360 ? 0 : h, hsva.s, hsva.v, hsva.a));
  }

  void layout() {
    saturationBox.layout();
    opacityStrip.layout();
    hueStrip.layout();
  }
}
