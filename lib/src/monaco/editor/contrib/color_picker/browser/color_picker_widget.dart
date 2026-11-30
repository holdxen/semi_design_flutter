// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/colorPicker/browser/colorPickerWidget.ts
// (51 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/browser/dom.dart' as dom show DomElement, document, getWindow;
import '../../../../base/browser/pixel_ratio.dart' show PixelRatio;
import '../../../../base/browser/ui/widget.dart' show Widget;
import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../hover/browser/hover_types.dart'
    show IEditorHoverColorPickerWidget;
import '../../../../platform/theme/common/theme_service.dart'
    show IThemeServiceType;
import '../../colorPicker/browser/color_picker_model.dart' show ColorPickerModel;
import '../../colorPicker/browser/colorPickerParts/color_picker_body.dart' show ColorPickerBody;
import '../../colorPicker/browser/colorPickerParts/color_picker_header.dart' show ColorPickerHeader;

dom.DomElement _dollar(String selector) {
  final List<String> parts = selector.split('.');
  final dom.DomElement element = dom.document.createElement(parts.first);
  for (final String part in parts.skip(1)) {
    element.classList.add(part);
  }
  return element;
}

/// 1:1: `export class ColorPickerWidget`.
class ColorPickerWidget extends Widget implements IEditorHoverColorPickerWidget {
  ColorPickerWidget(
    Object container,
    this.model,
    this.pixelRatio,
    IThemeServiceType themeService,
    this.type, [
    Object? headerFactory,
    Object? bodyFactory,
  ]) : super() {
    register(PixelRatio.getInstance(dom.getWindow(container)).onDidChange(
        (Object e) => layout()));

    _domNode = _dollar('div.colorpicker-widget');
    (container as dom.DomElement).appendChild(_domNode);

    final Object hf = headerFactory ??
        (Object node, Object m, Object theme, String widgetType) =>
            ColorPickerHeader(
                node as dom.DomElement,
                m as ColorPickerModel,
                theme,
                widgetType);
    final Object bf = bodyFactory ??
        (Object node, Object m, double ratio, String widgetType) =>
            ColorPickerBody(
                node as dom.DomElement,
                m as ColorPickerModel,
                ratio,
                widgetType);
    header = (hf as dynamic)(_domNode, model, themeService, type);
    body = (bf as dynamic)(_domNode, model, pixelRatio, type);
    register(header as IDisposable);
    register(body as IDisposable);
  }

  static const String ID = 'editor.contrib.colorPickerWidget';

  late final dom.DomElement _domNode;

  late final Object header;
  late final Object body;

  final ColorPickerModel model;
  final double pixelRatio;
  final String type;

  String getId() => ID;

  void layout() => (body as dynamic).layout();

  dom.DomElement get domNode => _domNode;
}
