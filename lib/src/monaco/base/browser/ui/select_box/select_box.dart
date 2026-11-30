// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/select_box/selectBox.ts (152 lines).
// Translated 1:1. Do not refactor.
// Adaptations: the two pending concrete delegates are supplied through an
// injectable factory; erased style interfaces are local carriers.
// ---------------------------------------------------------------------------

import '../../../common/event.dart' show Event;
import '../../../common/lifecycle.dart' show IDisposable;
import '../../../common/layout.dart' show AnchorPosition;
import '../../markdown_renderer.dart' show MarkdownActionHandler;
import '../contextview/contextview.dart' show IContextViewProvider;
import '../widget.dart' show Widget;

/// 1:1: `IListStyles` (pending listWidget.ts) — erased carrier.
abstract class IListStyles {}

/// 1:1: `unthemedListStyles` (pending listWidget.ts) — erased carrier.
const Map<String, Object?> unthemedListStyles = <String, Object?>{
  'listBackground': '#252526',
  'listForeground': '#CCCCCC',
  'listFocusBackground': '#094771',
  'listFocusForeground': '#FFFFFF',
};

/// 1:1: `ISelectBoxDelegate`.
abstract class ISelectBoxDelegate implements IDisposable {
  Event<ISelectData> get onDidSelect;
  void setOptions(List<ISelectOptionItem> options, [int? selected]);
  void select(int index);
  void setAriaLabel(String label);
  void focus();
  void blur();
  void setFocusable(bool focusable);
  void setEnabled(bool enabled);
  void render(Object container);
}

/// 1:1: `ISelectBoxOptions`.
class ISelectBoxOptions {
  const ISelectBoxOptions({
    this.useCustomDrawn,
    this.ariaLabel,
    this.ariaDescription,
    this.minBottomMargin,
    this.anchorPosition,
    this.maxVisibleOptions,
    this.optionsAsChildren,
    this.contextViewLayer,
    this.hideDisabledOptions,
    this.showOptionDescriptionHovers,
  });

  final bool? useCustomDrawn;
  final String? ariaLabel;
  final String? ariaDescription;
  final num? minBottomMargin;
  final AnchorPosition? anchorPosition;
  final int? maxVisibleOptions;
  final bool? optionsAsChildren;
  final int? contextViewLayer;
  final bool? hideDisabledOptions;
  final bool? showOptionDescriptionHovers;
}

/// 1:1: `ISelectOptionItem`.
class ISelectOptionItem {
  const ISelectOptionItem({
    required this.text,
    this.detail,
    this.decoratorRight,
    this.description,
    this.descriptionIsMarkdown,
    this.descriptionMarkdownActionHandler,
    this.isDisabled,
    this.isSeparator,
  });

  final String text;
  final String? detail;
  final String? decoratorRight;
  final String? description;
  final bool? descriptionIsMarkdown;
  final MarkdownActionHandler? descriptionMarkdownActionHandler;
  final bool? isDisabled;
  final bool? isSeparator;
}

/// 1:1: `SeparatorSelectOption`.
const ISelectOptionItem SeparatorSelectOption = ISelectOptionItem(
  text: '─────────',
  isDisabled: true,
  isSeparator: true,
);

/// 1:1: `ISelectBoxStyles`.
abstract class ISelectBoxStyles implements IListStyles {
  String? get selectBackground;
  String? get selectListBackground;
  String? get selectForeground;
  String? get decoratorRightForeground;
  String? get selectBorder;
  String? get selectListBorder;
  String? get focusBorder;
}

/// 1:1: `unthemedSelectBoxStyles`.
final Map<String, Object?> unthemedSelectBoxStyles =
    Map<String, Object?>.unmodifiable(<String, Object?>{
  ...unthemedListStyles,
  'selectBackground': '#3C3C3C',
  'selectForeground': '#F0F0F0',
  'selectBorder': '#3C3C3C',
  'decoratorRightForeground': null,
  'selectListBackground': null,
  'selectListBorder': null,
  'focusBorder': null,
});

/// 1:1: `ISelectData`.
class ISelectData {
  ISelectData(this.selected, this.index);
  final String selected;
  final int index;
}

/// Platform hook — TS reads the `isMacintosh` constant at module load.
bool selectBoxIsMacintosh = false;

/// Delegate factory — the two concrete implementations are pending ports.
typedef SelectBoxDelegateFactory = ISelectBoxDelegate Function(
  List<ISelectOptionItem> options,
  int selected,
  IContextViewProvider contextViewProvider,
  ISelectBoxStyles styles,
  ISelectBoxOptions? selectBoxOptions,
);

SelectBoxDelegateFactory createSelectBoxDelegate = (
  List<ISelectOptionItem> options,
  int selected,
  IContextViewProvider contextViewProvider,
  ISelectBoxStyles styles,
  ISelectBoxOptions? selectBoxOptions,
) {
  throw UnimplementedError('SelectBoxDelegate implementation is not ported');
};

/// 1:1: `class SelectBox extends Widget`.
class SelectBox extends Widget implements ISelectBoxDelegate {
  SelectBox(
    List<ISelectOptionItem> options,
    int selected,
    IContextViewProvider contextViewProvider,
    ISelectBoxStyles styles, [
    ISelectBoxOptions? selectBoxOptions,
  ]) {
    final bool useCustom = selectBoxOptions?.useCustomDrawn == true;
    selectBoxDelegate = createSelectBoxDelegate(
      options,
      selected,
      contextViewProvider,
      styles,
      selectBoxOptions,
    );
    register(selectBoxDelegate);
    // 1:1: TS chooses the native delegate when `isMacintosh && !useCustomDrawn`.
    _useNative = selectBoxIsMacintosh && !useCustom;
  }

  late final ISelectBoxDelegate selectBoxDelegate;
  late final bool _useNative;

  /// Mirrors the TS branch for replay purposes.
  bool get usesNativeDelegate => _useNative;

  @override
  Event<ISelectData> get onDidSelect => selectBoxDelegate.onDidSelect;

  @override
  void setOptions(List<ISelectOptionItem> options, [int? selected]) =>
      selectBoxDelegate.setOptions(options, selected);

  @override
  void select(int index) => selectBoxDelegate.select(index);

  @override
  void setAriaLabel(String label) => selectBoxDelegate.setAriaLabel(label);

  @override
  void focus() => selectBoxDelegate.focus();

  @override
  void blur() => selectBoxDelegate.blur();

  @override
  void setFocusable(bool focusable) =>
      selectBoxDelegate.setFocusable(focusable);

  @override
  void setEnabled(bool enabled) => selectBoxDelegate.setEnabled(enabled);

  @override
  void render(Object container) => selectBoxDelegate.render(container);
}
