// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/colorPicker/browser/colorPickerParts/colorPickerHeader.ts
// (95 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../../base/browser/dom.dart' as dom
    show DomElement, EventType, addDisposableListener, document;
import '../../../../../base/common/color.dart' show Color, ColorFormatCSS;
import '../../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../../platform/theme/common/color_registry.dart'
    show editorHoverBackground;
import '../../../colorPicker/browser/color_picker_model.dart' show ColorPickerModel;
import '../../../colorPicker/browser/color_picker_participant_utils.dart' show ColorPickerWidgetType;
import '../../../colorPicker/browser/colorPickerParts/color_picker_close_button.dart' show CloseButton;

dom.DomElement _append(dom.DomElement parent, Object child) {
  parent.append(child);
  return child as dom.DomElement;
}

/// TS `dom.$` helper: the Dart DOM port has no selector shorthand, so create
/// the element with `document.createElement` and assign the class names.
dom.DomElement _dollar(String selector) {
  final List<String> parts = selector.split('.');
  final dom.DomElement element = dom.document.createElement(parts.first);
  element.className = parts.skip(1).join(' ');
  return element;
}

/// 1:1: `export class ColorPickerHeader`.
class ColorPickerHeader extends Disposable {
  ColorPickerHeader(
    dom.DomElement container,
    this.model,
    Object themeService,
    this.type,
  ) : super() {
    _domNode = _append(container, _dollar('div.colorpicker-header'));
    _domNode.tabIndex = 0;

    _pickedColorNode = _append(_domNode, _dollar('div.picked-color'));
    _append(_pickedColorNode, _dollar('span.codicon.codicon-color-mode'));
    _pickedColorPresentation = _append(
        _pickedColorNode, dom.document.createElement('span'));
    _pickedColorPresentation.classList.add('picked-color-presentation');

    final String tooltip = 'Click to toggle color options (rgb/hsl/hex)';
    _pickedColorNode.setAttribute('title', tooltip);

    _originalColorNode = _append(_domNode, _dollar('div.original-color'));
    _originalColorNode.style['backgroundColor'] =
        ColorFormatCSS.format(model.originalColor);

    backgroundColor =
        (themeService as dynamic).getColorTheme().getColor(editorHoverBackground) ??
            Color.white;
    register((themeService as dynamic).onDidColorThemeChange((Object theme) {
      backgroundColor = (theme as dynamic).getColor(editorHoverBackground) ??
          Color.white;
    }));

    register(dom.addDisposableListener(
        _pickedColorNode, dom.EventType.CLICK, (Object e) {
      model.selectNextColorPresentation();
    }));
    register(dom.addDisposableListener(
        _originalColorNode, dom.EventType.CLICK, (Object e) {
      model.color = model.originalColor;
      model.flushColor();
    }));
    register(model.onDidChangeColor((Color color) => onDidChangeColor(color)));
    register(model.onDidChangePresentation((Object? e) =>
        onDidChangePresentation()));

    _pickedColorNode.style['backgroundColor'] =
        ColorFormatCSS.format(model.color);
    _pickedColorNode.classList.toggle(
      'light',
      model.color.rgba.a < 0.5 ? backgroundColor.isLighter() : model.color.isLighter(),
    );

    onDidChangeColor(model.color);

    if (type == ColorPickerWidgetType.Standalone) {
      _domNode.classList.add('standalone-colorpicker');
      _closeButton = register(CloseButton(_domNode));
    }
  }

  late final dom.DomElement _domNode;
  late final dom.DomElement _pickedColorNode;
  late final dom.DomElement _pickedColorPresentation;
  late final dom.DomElement _originalColorNode;
  CloseButton? _closeButton;
  late Color backgroundColor;

  final ColorPickerModel model;
  final String type;

  dom.DomElement get domNode => _domNode;
  CloseButton? get closeButton => _closeButton;
  dom.DomElement get pickedColorNode => _pickedColorNode;
  dom.DomElement get originalColorNode => _originalColorNode;

  void onDidChangeColor(Color color) {
    _pickedColorNode.style['backgroundColor'] = ColorFormatCSS.format(color);
    _pickedColorNode.classList.toggle(
      'light',
      color.rgba.a < 0.5 ? backgroundColor.isLighter() : color.isLighter(),
    );
    onDidChangePresentation();
  }

  void onDidChangePresentation() {
    _pickedColorPresentation.textContent =
        model.presentation.label;
  }
}
