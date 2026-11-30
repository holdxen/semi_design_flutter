// Port of vscode/src/vs/platform/quickinput/browser/tree/quickInputTreeRenderer.ts @bfbf12b (198 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - DOM nodes, `TriStateCheckbox`, `IconLabel`, `ToolBar` and the context
//     menu / theme services are dynamic carriers supplied by the injectable
//     [QuickInputTreeRendererEnvironment]; no browser-only code is baked in.
//   - `Emitter`, `Event.filter`, `Disposable` and `DisposableStore` are the
//     existing 1:1 ports from base/common/event.dart and lifecycle.dart.
//   - `truthSnapshot` exposes internal state for truth replay only.
// ---------------------------------------------------------------------------

import '../../../../base/browser/dom.dart' as dom;
import '../../../../base/common/event.dart' as event;
import '../../../../base/common/lifecycle.dart' as lifecycle;
import '../../../../base/common/uri.dart' as uri;
import '../../../theme/browser/default_styles.dart' as default_styles;
import '../../../theme/common/color_utils.dart' as color_utils;
import '../../../theme/common/theme.dart' as theme;
import '../../common/quick_input.dart' as quick_input;
import '../quick_input_utils.dart' as quick_input_utils;
import './quick_input_tree.dart' show IQuickTreeFilterData;

/// Injectable environment for everything the TS module reaches through DOM or
/// service singletons. Hosts may install headless recording fakes.
class QuickInputTreeRendererEnvironment {
  QuickInputTreeRendererEnvironment({
    required this.createElement,
    required this.dollar,
    required this.append,
    required this.prepend,
    required this.isAncestorOfActiveElement,
    required this.createCheckbox,
    required this.createIconLabel,
    required this.createToolBar,
    required this.createToggleActionViewItemProvider,
    required this.asCssUrl,
    required this.asCssVariable,
    required this.themeIsDark,
    required this.escape,
    required this.reviveUri,
    required this.defaultCheckboxStyles,
  });

  factory QuickInputTreeRendererEnvironment.defaultEnvironment() =>
      QuickInputTreeRendererEnvironment(
        createElement: (String tag) => dom.document.createElement(tag),
        dollar: (String selector) => dom.$(selector),
        append: (Object parent, Object child) =>
            dom.append(parent as dom.DomElement, <Object>[child as dom.DomElement])!,
        prepend: (Object parent, Object child) =>
            dom.prepend(parent as dom.DomElement, child as dom.DomElement),
        isAncestorOfActiveElement: (Object element) =>
            dom.isAncestorOfActiveElement(element as dom.DomElement),
        createCheckbox: (String label, Object? checked, Map<String, Object?> styles) =>
            _DefaultCheckbox(label, checked, styles),
        createIconLabel: (Object container, Map<String, Object?> options) =>
            _DefaultIconLabel(container, options),
        createToolBar: (Object container, Object? contextMenuService,
                Map<String, Object?> options) =>
            _DefaultToolBar(container, options),
        createToggleActionViewItemProvider: (Map<String, Object?> styles) =>
            (Object item) => <String, Object?>{'toggleStyles': styles},
        asCssUrl: (Object? value) =>
            value == null ? "url('')" : "url('$value')",
        asCssVariable: (String id) => color_utils.asCssVariable(id),
        themeIsDark: (Object scheme) {
          if (scheme is theme.ColorScheme) return theme.isDark(scheme);
          return scheme == 'dark' || scheme == 'hc-dark';
        },
        escape: (String html) => html.replaceAllMapped(
              RegExp(r'[<>&]'),
              (Match m) => m.group(0) == '<'
                  ? '&lt;'
                  : m.group(0) == '>'
                      ? '&gt;'
                      : '&amp;',
            ),
        reviveUri: (Object? data) => uri.URI.revive(data),
        defaultCheckboxStyles:
            Map<String, Object?>.from(default_styles.defaultCheckboxStyles),
      );

  /// 1:1: `document.createElement(tag)`.
  final Object Function(String tag) createElement;

  /// 1:1: `dom.$(selector)`.
  final Object Function(String selector) dollar;

  /// 1:1: `dom.append(parent, child)`.
  final Object Function(Object parent, Object child) append;

  /// 1:1: `dom.prepend(parent, child)`.
  final Object Function(Object parent, Object child) prepend;

  /// 1:1: `dom.isAncestorOfActiveElement(ancestor)`.
  final bool Function(Object element) isAncestorOfActiveElement;

  /// 1:1: `new TriStateCheckbox(label, checked, styles)`.
  final dynamic Function(String label, Object? checked, Map<String, Object?> styles)
      createCheckbox;

  /// 1:1: `new IconLabel(container, options)`.
  final dynamic Function(Object container, Map<String, Object?> options)
      createIconLabel;

  /// 1:1: `new ToolBar(container, contextMenuService, options)`.
  final dynamic Function(Object container, Object? contextMenuService,
      Map<String, Object?> options) createToolBar;

  /// 1:1: `createToggleActionViewItemProvider(styles)`.
  final Object Function(Map<String, Object?> styles)
      createToggleActionViewItemProvider;

  /// 1:1: `cssJs.asCSSUrl(uri)`.
  final String Function(Object? uri) asCssUrl;

  /// 1:1: `asCssVariable(id)`.
  final String Function(String id) asCssVariable;

  /// 1:1: `isDark(themeService.getColorTheme().type)`.
  final bool Function(Object themeType) themeIsDark;

  /// 1:1: `escape(html)`.
  final String Function(String html) escape;

  /// 1:1: `URI.revive(icon)`.
  final Object? Function(Object? data) reviveUri;

  /// 1:1: `defaultCheckboxStyles` from theme/browser/defaultStyles.ts.
  final Map<String, Object?> defaultCheckboxStyles;
}

/// Module-level environment; the host may replace it before constructing
/// renderers (mirrors the injectable `dom` / service imports of the TS file).
QuickInputTreeRendererEnvironment quickInputTreeRendererEnvironment =
    QuickInputTreeRendererEnvironment.defaultEnvironment();

/// Minimal headless `TriStateCheckbox` used by the default environment.
class _DefaultCheckbox {
  _DefaultCheckbox(this.label, this.checked, this.styles) {
    domNode = dom.document.createElement('input');
  }

  final String label;
  Object? checked;
  final Map<String, Object?> styles;
  late final dom.DomElement domNode;
  bool disabled = false;
  final List<void Function(dynamic)> _handlers = <void Function(dynamic)>[];

  void disable() {
    disabled = true;
  }

  lifecycle.IDisposable onChange(void Function(dynamic e) handler) {
    _handlers.add(handler);
    return lifecycle.toDisposable(() => _handlers.remove(handler));
  }

  void fireChange() {
    for (final void Function(dynamic) handler in _handlers.toList()) {
      handler(<String, Object?>{});
    }
  }
}

/// Minimal headless `IconLabel` used by the default environment.
class _DefaultIconLabel {
  _DefaultIconLabel(this.container, this.options);

  final Object container;
  final Map<String, Object?> options;
  String? label;
  String? description;
  Map<String, Object?>? lastOptions;

  void setLabel(String label, String? description, Map<String, Object?> options) {
    this.label = label;
    this.description = description;
    lastOptions = options;
  }
}

/// Minimal headless `ToolBar` used by the default environment.
class _DefaultToolBar {
  _DefaultToolBar(this.container, this.options) {
    element = dom.document.createElement('div');
  }

  final Object container;
  final Map<String, Object?> options;
  late final dom.DomElement element;
  List<Object?> primary = <Object?>[];
  List<Object?> secondary = <Object?>[];

  Object getElement() => element;

  void setActions(List<Object?> primary, [List<Object?>? secondary]) {
    this.primary = primary;
    this.secondary = secondary ?? <Object?>[];
  }
}

/// 1:1: `export interface IQuickTreeTemplateData`.
class IQuickTreeTemplateData {
  IQuickTreeTemplateData({
    required this.entry,
    required this.checkbox,
    required this.icon,
    required this.label,
    required this.actionBar,
    required this.toDisposeElement,
    required this.toDisposeTemplate,
  });

  final dynamic entry;
  final dynamic checkbox;
  final dynamic icon;
  final dynamic label;
  final dynamic actionBar;
  final lifecycle.DisposableStore toDisposeElement;
  final lifecycle.DisposableStore toDisposeTemplate;
}

/// 1:1: `export class QuickInputCheckboxStateHandler<T> extends Disposable`.
class QuickInputCheckboxStateHandler<T extends quick_input.IQuickTreeItem>
    extends lifecycle.Disposable {
  QuickInputCheckboxStateHandler() {
    _onDidChangeCheckboxState =
        register(event.Emitter<quick_input.IQuickTreeCheckboxEvent<T>>());
    onDidChangeCheckboxState = _onDidChangeCheckboxState.event;
  }

  late final event.Emitter<quick_input.IQuickTreeCheckboxEvent<T>>
      _onDidChangeCheckboxState;
  late final event.Event<quick_input.IQuickTreeCheckboxEvent<T>>
      onDidChangeCheckboxState;

  /// 1:1: `setCheckboxState(node, checked)`.
  void setCheckboxState(T node, Object checked) {
    _onDidChangeCheckboxState.fire(
      quick_input.IQuickTreeCheckboxEvent<T>(item: node, checked: checked),
    );
  }

  /// Replay aid: TS `_onDidChangeCheckboxState.hasListeners()`.
  bool hasCheckboxStateListeners() => _onDidChangeCheckboxState.hasListeners();
}

/// 1:1: `export class QuickInputTreeRenderer<T extends IQuickTreeItem>`.
class QuickInputTreeRenderer<T extends quick_input.IQuickTreeItem>
    extends lifecycle.Disposable {
  static const String ID = 'quickInputTreeElement';

  String templateId = ID;

  final dynamic _hoverDelegate;
  final event.Emitter<quick_input.IQuickTreeItemButtonEvent<T>>
      _buttonTriggeredEmitter;
  final event.Event<quick_input.IQuickTreeCheckboxEvent<T>> onCheckedEvent;
  final QuickInputCheckboxStateHandler<T> _checkboxStateHandler;
  final Map<String, Object?> _toggleStyles;
  final Object? _contextMenuService;
  final Object? _themeService;
  final QuickInputTreeRendererEnvironment _environment;

  late final event.Emitter<void> _onDidDisposeFocusedElement;

  /// 1:1: `onDidDisposeFocusedElement` event.
  late final event.Event<void> onDidDisposeFocusedElement;

  QuickInputTreeRenderer(
    this._hoverDelegate,
    this._buttonTriggeredEmitter,
    this.onCheckedEvent,
    this._checkboxStateHandler,
    this._toggleStyles,
    this._contextMenuService,
    this._themeService, [
    QuickInputTreeRendererEnvironment? environment,
  ])  : _environment = environment ?? quickInputTreeRendererEnvironment,
        super() {
    _onDidDisposeFocusedElement = register(event.Emitter<void>());
    onDidDisposeFocusedElement = _onDidDisposeFocusedElement.event;
  }

  /// 1:1: `renderTemplate(container)`.
  IQuickTreeTemplateData renderTemplate(Object container) {
    final lifecycle.DisposableStore store = lifecycle.DisposableStore();

    final dynamic entry = _environment.append(
      container,
      _environment.dollar('.quick-input-tree-entry'),
    );

    final dynamic checkbox = store.add(_environment.createCheckbox(
      '',
      false,
      <String, Object?>{
        ..._environment.defaultCheckboxStyles,
        'size': 15,
      },
    ));
    entry.appendChild(checkbox.domNode);

    final dynamic checkboxLabel = _environment.append(
      entry,
      _environment.dollar('label.quick-input-tree-label'),
    );
    final dynamic rows = _environment.append(
      checkboxLabel,
      _environment.dollar('.quick-input-tree-rows'),
    );
    final dynamic row1 = _environment.append(
      rows,
      _environment.dollar('.quick-input-tree-row'),
    );
    final dynamic icon = _environment.prepend(
      row1,
      _environment.dollar('.quick-input-tree-icon'),
    );
    final dynamic label = store.add(_environment.createIconLabel(
      row1,
      <String, Object?>{
        'supportHighlights': true,
        'supportDescriptionHighlights': true,
        'supportIcons': true,
        'hoverDelegate': _hoverDelegate,
      },
    ));
    final dynamic actionBar = store.add(_environment.createToolBar(
      entry,
      _contextMenuService,
      <String, Object?>{
        'actionViewItemProvider':
            _environment.createToggleActionViewItemProvider(_toggleStyles),
        'hoverDelegate': _hoverDelegate,
        'icon': true,
        'label': false,
      },
    ));
    actionBar.getElement().classList.add('quick-input-tree-entry-action-bar');

    return IQuickTreeTemplateData(
      toDisposeTemplate: store,
      entry: entry,
      checkbox: checkbox,
      icon: icon,
      label: label,
      actionBar: actionBar,
      toDisposeElement: lifecycle.DisposableStore(),
    );
  }

  /// 1:1: `renderElement(node, index, templateData, details)`.
  void renderElement(Object node, int index, IQuickTreeTemplateData templateData,
      [Object? details]) {
    final lifecycle.DisposableStore store = templateData.toDisposeElement;
    final dynamic quickTreeItem = (node as dynamic).element;

    if (quickTreeItem.pickable == false) {
      templateData.checkbox.domNode.style.display = 'none';
    } else {
      final dynamic checkbox = templateData.checkbox;
      checkbox.domNode.style.display = '';
      checkbox.checked = quickTreeItem.checked ?? false;
      store.add(event.eventFilter<quick_input.IQuickTreeCheckboxEvent<T>>(
        onCheckedEvent,
        (quick_input.IQuickTreeCheckboxEvent<T> e) =>
            identical(e.item, quickTreeItem),
      )((dynamic e) {
        checkbox.checked = e.checked;
      }));
      if (quickTreeItem.disabled == true) {
        checkbox.disable();
      }
      store.add(checkbox.onChange((dynamic e) {
        _checkboxStateHandler.setCheckboxState(
          quickTreeItem as T,
          checkbox.checked,
        );
      }));
    }

    if (quickTreeItem.iconPath != null) {
      final dynamic iconPath = quickTreeItem.iconPath;
      final dynamic colorTheme = (_themeService as dynamic).getColorTheme();
      final dynamic icon = _environment.themeIsDark(colorTheme.type)
          ? iconPath.dark
          : (iconPath.light ?? iconPath.dark);
      templateData.icon.className = 'quick-input-tree-icon';
      templateData.icon.style.backgroundImage =
          _environment.asCssUrl(_environment.reviveUri(icon));
    } else {
      templateData.icon.style.backgroundImage = '';
      templateData.icon.className = quickTreeItem.iconClass != null
          ? 'quick-input-tree-icon ${quickTreeItem.iconClass}'
          : '';
    }
    templateData.icon.style.color = quickTreeItem.iconColor != null
        ? _environment.asCssVariable(quickTreeItem.iconColor.id)
        : '';

    final IQuickTreeFilterData? filterData =
        (node as dynamic).filterData as IQuickTreeFilterData?;
    final Object? matches = filterData?.labelHighlights;
    final Object? descriptionMatches = filterData?.descriptionHighlights;

    Object? descriptionTitle;
    if (quickTreeItem.description != null) {
      descriptionTitle = <String, Object?>{
        'markdown': <String, Object?>{
          'value': _environment.escape(quickTreeItem.description as String),
          'supportThemeIcons': true,
        },
        'markdownNotSupportedFallback': quickTreeItem.description,
      };
    }

    templateData.label.setLabel(
      quickTreeItem.label,
      quickTreeItem.description,
      <String, Object?>{
        'matches': matches,
        'descriptionMatches': descriptionMatches,
        'extraClasses': quickTreeItem.iconClasses,
        'italic': quickTreeItem.italic,
        'strikethrough': quickTreeItem.strikethrough,
        'labelEscapeNewLines': true,
        'descriptionTitle': descriptionTitle,
      },
    );

    final List<quick_input.IQuickInputButton>? buttons = quickTreeItem.buttons;
    if (buttons != null && buttons.isNotEmpty) {
      final quick_input_utils.QuickInputActions actions =
          quick_input_utils.quickInputButtonsToActionArrays(
        buttons,
        'quick-input-tree',
        (quick_input.IQuickInputButton button) {
          _buttonTriggeredEmitter.fire(
            quick_input.IQuickTreeItemButtonEvent<T>(
              item: quickTreeItem as T,
              button: button,
            ),
          );
          return null;
        },
      );
      templateData.actionBar.setActions(actions.primary, actions.secondary);
      templateData.entry.classList.add('has-actions');
    } else {
      templateData.actionBar.setActions(<Object?>[]);
      templateData.entry.classList.remove('has-actions');
    }
  }

  /// 1:1: `disposeElement(element, index, templateData, details)`.
  void disposeElement(Object element, int index,
      IQuickTreeTemplateData templateData, [Object? details]) {
    if (_environment.isAncestorOfActiveElement(templateData.entry)) {
      _onDidDisposeFocusedElement.fire(null);
    }
    templateData.toDisposeElement.clear();
    templateData.actionBar.setActions(<Object?>[]);
  }

  /// 1:1: `disposeTemplate(templateData)`.
  void disposeTemplate(IQuickTreeTemplateData templateData) {
    templateData.toDisposeElement.dispose();
    templateData.toDisposeTemplate.dispose();
  }

  /// Replay aid: mirrors `Emitter.hasListeners()` on the private emitter.
  bool hasDisposeFocusedListeners() =>
      _onDidDisposeFocusedElement.hasListeners();

  /// Replay aid: exported snapshot of the private/derived state.
  Map<String, Object?> truthSnapshot() => <String, Object?>{
        'staticId': ID,
        'rendererTemplateId': templateId,
      };
}
