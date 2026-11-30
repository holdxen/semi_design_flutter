// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/selectBox/selectBoxNative.ts (194 lines).
// Translated 1:1. Do not refactor.
// Adaptations: DOM element creation/listeners go through injectable hooks.
// ---------------------------------------------------------------------------

import '../../../common/arrays.dart' as arrays;
import '../../../common/event.dart' show Emitter, Event;
import '../../../common/key_codes.dart' show KeyCode;
import '../../../common/lifecycle.dart' show Disposable;
import '../selectBox/select_box.dart'
    show
        ISelectBoxDelegate,
        ISelectBoxOptions,
        ISelectBoxStyles,
        ISelectData,
        ISelectOptionItem;

/// Minimal DOM option carrier.
class NativeOptionElement {
  NativeOptionElement(this.value);
  final String value;
  String text = '';
  bool disabled = false;
  final Map<String, String> attributes = <String, String>{};
  void setAttribute(String key, String value) => attributes[key] = value;
}

/// Minimal DOM select/container carrier.
class NativeSelectElement {
  NativeSelectElement(this.tag);
  final String tag;
  String className = '';
  String title = '';
  int selectedIndex = 0;
  bool disabled = false;
  int tabIndex = 0;
  final Map<String, String> attributes = <String, String>{};
  final Map<String, String> style = <String, String>{};
  final List<NativeOptionElement> options = <NativeOptionElement>[];
  final List<NativeSelectElement> children = <NativeSelectElement>[];
  final List<String> classNames = <String>[];
  final Map<String, List<void Function(dynamic)>> listeners =
      <String, List<void Function(dynamic)>>{};
  int focusCount = 0;
  int blurCount = 0;
  void setAttribute(String key, String value) => attributes[key] = value;
  void add(NativeOptionElement option) => options.add(option);
  void appendChild(NativeSelectElement child) => children.add(child);
  void focus() => focusCount++;
  void blur() => blurCount++;
}

/// Injectable `document.createElement`.
NativeSelectElement Function(String tag) selectBoxNativeCreateElement =
    (String tag) => NativeSelectElement(tag);

/// Injectable listener registration.
void Function(NativeSelectElement node, String type, void Function(dynamic) e)
    selectBoxNativeAddListener =
    (NativeSelectElement node, String type, void Function(dynamic) e) {
  (node.listeners[type] ??= <void Function(dynamic)>[]).add(e);
};

/// Platform hook (TS reads the `isMacintosh` constant).
bool selectBoxNativeIsMacintosh = false;

/// 1:1: `SelectBoxNative`.
class SelectBoxNative extends Disposable implements ISelectBoxDelegate {
  SelectBoxNative(
    List<ISelectOptionItem> options,
    int selected,
    this.styles, [
    ISelectBoxOptions? selectBoxOptions,
  ]) {
    _selectBoxOptions = selectBoxOptions ?? ISelectBoxOptions();
    this.options = <ISelectOptionItem>[];
    selectElement = selectBoxNativeCreateElement('select');
    selectElement.className = 'monaco-select-box';
    final String? ariaLabel = _selectBoxOptions.ariaLabel;
    if (ariaLabel != null) selectElement.setAttribute('aria-label', ariaLabel);
    final String? ariaDescription = _selectBoxOptions.ariaDescription;
    if (ariaDescription != null) {
      selectElement.setAttribute('aria-description', ariaDescription);
    }
    _onDidSelect = register(Emitter<ISelectData>());
    registerListeners();
    setOptions(options, selected);
  }

  late NativeSelectElement selectElement;
  late ISelectBoxOptions _selectBoxOptions;
  List<ISelectOptionItem> options = <ISelectOptionItem>[];
  int selected = 0;
  late final Emitter<ISelectData> _onDidSelect;
  ISelectBoxStyles styles;

  void registerListeners() {
    selectBoxNativeAddListener(selectElement, 'tap', (dynamic e) {
      selectElement.focus();
    });
    selectBoxNativeAddListener(selectElement, 'click', (dynamic e) {});
    selectBoxNativeAddListener(selectElement, 'change', (dynamic e) {
      selectElement.title = e.target.value as String;
      _onDidSelect.fire(ISelectData(
        e.target.value as String,
        e.target.selectedIndex as int,
      ));
    });
    selectBoxNativeAddListener(selectElement, 'keydown', (dynamic e) {
      bool showSelect = false;
      if (selectBoxNativeIsMacintosh) {
        if (e.keyCode == KeyCode.DownArrow ||
            e.keyCode == KeyCode.UpArrow ||
            e.keyCode == KeyCode.Space) {
          showSelect = true;
        }
      } else {
        if ((e.keyCode == KeyCode.DownArrow && e.altKey == true) ||
            e.keyCode == KeyCode.Space ||
            e.keyCode == KeyCode.Enter) {
          showSelect = true;
        }
      }
      if (showSelect) e.stopPropagation();
    });
  }

  @override
  Event<ISelectData> get onDidSelect => _onDidSelect.event;

  @override
  void setOptions(List<ISelectOptionItem> options, [int? newSelected]) {
    if (this.options.isEmpty || !arrays.equals(this.options, options)) {
      this.options = options;
      selectElement.options.clear();
      for (int i = 0; i < this.options.length; i++) {
        final ISelectOptionItem option = this.options[i];
        selectElement.add(createOption(
          option.text,
          i,
          option.isDisabled,
          option.isSeparator,
        ));
      }
    }
    if (newSelected != null) select(newSelected);
  }

  @override
  void select(int index) {
    if (options.isEmpty) {
      selected = 0;
    } else if (index >= 0 && index < options.length) {
      selected = index;
    } else if (index > options.length - 1) {
      select(options.length - 1);
    } else if (selected < 0) {
      selected = 0;
    }
    selectElement.selectedIndex = selected;
    if (selected < options.length &&
        options[selected].text.isNotEmpty) {
      selectElement.title = options[selected].text;
    } else {
      selectElement.title = '';
    }
  }

  @override
  void setAriaLabel(String label) {
    _selectBoxOptions = ISelectBoxOptions(
      useCustomDrawn: _selectBoxOptions.useCustomDrawn,
      ariaLabel: label,
      ariaDescription: _selectBoxOptions.ariaDescription,
      minBottomMargin: _selectBoxOptions.minBottomMargin,
      anchorPosition: _selectBoxOptions.anchorPosition,
      maxVisibleOptions: _selectBoxOptions.maxVisibleOptions,
      optionsAsChildren: _selectBoxOptions.optionsAsChildren,
      contextViewLayer: _selectBoxOptions.contextViewLayer,
      hideDisabledOptions: _selectBoxOptions.hideDisabledOptions,
      showOptionDescriptionHovers:
          _selectBoxOptions.showOptionDescriptionHovers,
    );
    selectElement.setAttribute('aria-label', label);
  }

  @override
  void focus() {
    selectElement.tabIndex = 0;
    selectElement.focus();
  }

  @override
  void blur() {
    selectElement.tabIndex = -1;
    selectElement.blur();
  }

  @override
  void setEnabled(bool enable) {
    selectElement.disabled = !enable;
  }

  @override
  void setFocusable(bool focusable) {
    selectElement.tabIndex = focusable ? 0 : -1;
  }

  @override
  void render(Object container) {
    final NativeSelectElement c = container as NativeSelectElement;
    c.classNames.add('select-container');
    c.appendChild(selectElement);
    setOptions(options, selected);
    applyStyles();
  }

  /// 1:1: `style(styles)`.
  void style(ISelectBoxStyles newStyles) {
    styles = newStyles;
    applyStyles();
  }

  /// 1:1: `applyStyles()`.
  void applyStyles() {
    selectElement.style['backgroundColor'] = styles.selectBackground ?? '';
    selectElement.style['color'] = styles.selectForeground ?? '';
    selectElement.style['borderColor'] = styles.selectBorder ?? '';
  }

  NativeOptionElement createOption(String value, int index, bool? disabled,
      bool? isSeparator) {
    final NativeOptionElement option = NativeOptionElement(value);
    option.text = value;
    option.disabled = disabled == true || isSeparator == true;
    if (isSeparator == true) option.setAttribute('role', 'separator');
    return option;
  }
}
