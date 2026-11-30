// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/toolbar/toolbar.ts @bfbf12b
// (851 lines). Translated 1:1 for the parts that are not menu-widget bound:
//   * the responsive-sizing math (`reserveResponsiveMinWidth`,
//     `getTrailingSeparatorWidth`, `getSecondaryActionsPosition`,
//     `getRenderedPrimaryActionCountBefore`, `getToggleMenuActionInsertionIndex`,
//     `getPrimaryActionInsertionIndex`, `getConfiguredActionMinWidth`,
//     `getActionMinWidth`, `getAvailableWidth`, `reserveMinWidth`)
//   * the `setActions` primary/secondary split + toggle-menu insertion
//   * `ActionBar` bookkeeping the toolbar queries (length / hasAction / widths)
//
// Adaptations (no algorithm/control-flow change):
//   * The `ActionBar` and the dropdown menu are host seams
//     ([ActionBarLike] / [ContextMenuProviderLike]).
//   * `DOM.getWindow(element).getComputedStyle(element).display` is the
//     [elementDisplayProvider] seam.
//   * `element.getBoundingClientRect().width` is [boundingClientRectWidthProvider].
//   * `container.style.minWidth` / `element.style.minWidth` go through
//     [ToolBarDom].
//   * `AnchorAlignment` is the port's constant holder.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../common/actions.dart' show IAction, IActionRunner;
import '../actionbar/actionbar.dart' show ActionsOrientation;

/// 1:1: `IActionViewItem` surface the toolbar queries.
abstract class IActionViewItemLike {
  IAction get action;
  Object? getElement();
}

/// 1:1: `ACTION_MIN_WIDTH` / `ACTION_PADDING`.
const int ACTION_MIN_WIDTH = 20;
const int ACTION_PADDING = 2;

/// 1:1: `AnchorAlignment`.
abstract final class AnchorAlignment {
  static const int LEFT = 0;
  static const int RIGHT = 1;
}

/// 1:1: `IToolBarResponsiveBehaviorOptions`.
class IToolBarResponsiveBehaviorOptions {
  IToolBarResponsiveBehaviorOptions({
    this.enabled,
    this.kind,
    this.overflowFrom,
    this.minItems,
    this.actionMinWidth,
    this.getActionMinWidth,
    this.allowOverflow,
    this.getOverflowAction,
    this.getAvailableWidth,
    this.reserveMinWidth,
  });

  bool? enabled;

  /// `'all' | 'some'`.
  String? kind;

  /// `'start' | 'end'`.
  String? overflowFrom;
  int? minItems;
  int? actionMinWidth;
  int Function(IAction? action)? getActionMinWidth;
  Object? allowOverflow;
  Object? getOverflowAction;
  int Function()? getAvailableWidth;
  bool? reserveMinWidth;
}

/// 1:1: `IToolBarOptions`.
class IToolBarOptions {
  IToolBarOptions({
    this.orientation,
    this.responsiveBehavior,
    this.trailingSeparator,
    this.getKeyBinding,
    this.getSecondaryActionsPosition,
    this.anchorAlignmentProvider,
  });

  int? orientation;
  IToolBarResponsiveBehaviorOptions? responsiveBehavior;
  bool? trailingSeparator;
  Object? Function(IAction action)? getKeyBinding;
  num Function(List<IAction> primaryActions)? getSecondaryActionsPosition;
  int Function()? anchorAlignmentProvider;
}

/// 1:1: `IContextMenuProvider` seam.
abstract class ContextMenuProviderLike {
  void showContextMenu(Object delegate, int x, int y);
}

/// 1:1: the toolbar's composer DOM surface.
abstract class ToolBarDom {
  void setMinWidth(String value);
}

class InMemoryToolBarDom implements ToolBarDom {
  String minWidth = '';

  @override
  void setMinWidth(String value) => minWidth = value;
}

/// Injectable DOM measurements.
String Function(Object element) elementDisplayProvider =
    (Object element) => 'block';
int Function(Object element) boundingClientRectWidthProvider =
    (Object element) => 0;

/// 1:1: `IActionBar` surface the toolbar queries.
abstract class ActionBarLike {
  List<IActionViewItemLike> get viewItems;
  int length();
  bool hasAction(IAction? action);
  void push(IAction action, Map<String, Object?> options);
  void clear();
  int getWidth(int index);
  bool isEmpty();
  Object? getElement();
}

/// 1:1: `export class ToolBar extends Disposable`.
class ToolBar extends Disposable {
  ToolBar(
    this.container,
    this.contextMenuProvider,
    [IToolBarOptions? options]
  ) : super() {
    this.options = options ?? IToolBarOptions(orientation: ActionsOrientation.HORIZONTAL);
    _onDidChangeDropdownVisibility = register(Emitter<bool>());
    onDidChangeDropdownVisibility =
        _onDidChangeDropdownVisibility.event;
    // Lazily created on first use so a host can install `actionBarFactory`
    // right after construction (the `ActionBar` widget is unported).
    element = _LazyActionBar(this);
  }

  final Object container;
  final ContextMenuProviderLike contextMenuProvider;
  late final IToolBarOptions options;

  late final Emitter<bool> _onDidChangeDropdownVisibility;

  /// 1:1: `get onDidChangeDropdownVisibility()`.
  late final Event<bool> onDidChangeDropdownVisibility;

  /// 1:1: `private readonly actionBar` (created lazily through the host).
  ActionBarLike get actionBar => _actionBar ??= _createActionBar();
  ActionBarLike? _actionBar;

  /// 1:1: `private readonly element` (the action bar's DOM node).
  late final ActionBarLike element;

  late final ToolBarDom dom = InMemoryToolBarDom();

  List<IAction> originalPrimaryActions = <IAction>[];
  List<IAction> originalSecondaryActions = <IAction>[];

  IAction? toggleMenuAction;
  int minItemsWidth = 0;

  /// Inject the action-bar implementation (the unported `ActionBar` widget).
  ActionBarLike Function()? actionBarFactory;

  ActionBarLike _createActionBar() {
    final ActionBarLike Function()? factory = actionBarFactory;
    if (factory == null) {
      throw StateError('ActionBar host must be configured for replay');
    }
    return factory();
  }

  IActionRunner? _actionRunner;
  set actionRunner(IActionRunner? actionRunner) =>
      _actionRunner = actionRunner;
  IActionRunner? get actionRunner => _actionRunner;

  Object? get context => null;
  set context(Object? value) {}

  /// 1:1: `getElement()`.
  Object getElement() => element;

  void focus([int? index]) {}

  void setFocusable(bool focusable) {}

  /// 1:1: `getItemsWidth()`.
  int getItemsWidth() {
    int width = 0;
    for (int i = 0, len = actionBar.length(); i < len; i++) {
      width += actionBar.getWidth(i);
    }
    return width;
  }

  Object? getItemAction(Object indexOrElement) {
    if (indexOrElement is int) {
      final List<IActionViewItemLike> items = actionBar.viewItems;
      return indexOrElement < items.length ? items[indexOrElement].action : null;
    }
    return null;
  }

  int getItemWidth(int index) => actionBar.getWidth(index);

  /// 1:1: `getUnshrunkItemWidth(index)`.
  int getUnshrunkItemWidth(int index) {
    final Object? element = actionBar.viewItems.length > index
        ? actionBar.viewItems[index].getElement()
        : null;
    if (element != null) {
      return boundingClientRectWidthProvider(element) + ACTION_PADDING;
    }
    return 0;
  }

  int getItemsLength() => actionBar.length();

  /// 1:1: `hasPrimaryAction(id)`.
  bool hasPrimaryAction(String id) => originalPrimaryActions.any(
      (IAction a) => a.id == id && (a as dynamic).enabled != false);

  /// 1:1: `hasOverflow()`.
  bool hasOverflow() =>
      originalSecondaryActions.isNotEmpty ||
      actionBar.length() < originalPrimaryActions.length - 1;

  /// 1:1: `setAriaLabel(label)`.
  void setAriaLabel(String label) {
    (element as dynamic).setAttribute?.call('aria-label', label);
  }

  /// 1:1: `relayout()`.
  void relayout() {
    (element as dynamic).relayout?.call();
  }

  /// 1:1: `setActions(primaryActions, secondaryActions?)`.
  void setActions(List<IAction> primaryActions,
      [List<IAction>? secondaryActions]) {
    originalPrimaryActions = List<IAction>.of(primaryActions);
    originalSecondaryActions = List<IAction>.of(secondaryActions ?? <IAction>[]);

    final int secondaryActionsPosition =
        getSecondaryActionsPosition(originalPrimaryActions);
    final List<IAction> primaryActionsToRender = secondaryActionsPosition !=
            originalPrimaryActions.length
        ? originalPrimaryActions.sublist(0, secondaryActionsPosition)
        : originalPrimaryActions;
    final List<IAction> secondaryActionsToRender = secondaryActionsPosition !=
            originalPrimaryActions.length
        ? <IAction>[
            ...originalSecondaryActions,
            ...originalPrimaryActions.sublist(secondaryActionsPosition),
          ]
        : originalSecondaryActions;

    actionBar.clear();

    for (final IAction action in primaryActionsToRender) {
      actionBar.push(action, <String, Object?>{
        'icon': true,
        'label': true,
        'keybinding': getKeybindingLabel(action),
      });
    }

    if (secondaryActionsToRender.isNotEmpty) {
      toggleMenuAction = IActionImpl(
        id: 'toolbar.toggle.more',
        label: 'More Actions',
        enabled: true,
      );
      actionBar.push(toggleMenuAction!, <String, Object?>{
        'icon': true,
        'label': true,
        'keybinding': getKeybindingLabel(toggleMenuAction!),
      });
    } else {
      toggleMenuAction = null;
    }

    reserveResponsiveMinWidth();
  }

  /// 1:1: `isEmpty()`.
  bool isEmpty() => actionBar.isEmpty();

  // ---- responsive sizing ------------------------------------------------

  /// 1:1: `reserveResponsiveMinWidth()`.
  void reserveResponsiveMinWidth() {
    final IToolBarResponsiveBehaviorOptions? responsive =
        options.responsiveBehavior;
    if (responsive?.enabled != true) {
      return;
    }
    if (responsive!.minItems != null) {
      final int itemCount = responsive.minItems!;
      final List<IAction> requiredActions = overflowFromStart
          ? originalPrimaryActions.sublist(
              _max(0, originalPrimaryActions.length - itemCount))
          : originalPrimaryActions.sublist(
              0, _min(itemCount, originalPrimaryActions.length));
      final int primaryActionsMinWidth = requiredActions.fold<int>(0,
          (int total, IAction action) => total + getActionMinWidth(action));

      // Account for overflow menu
      int overflowWidth = 0;
      if (originalSecondaryActions.isNotEmpty ||
          itemCount < originalPrimaryActions.length) {
        overflowWidth = ACTION_MIN_WIDTH + ACTION_PADDING;
      }

      final int separatorWidth = getTrailingSeparatorWidth();
      minItemsWidth = primaryActionsMinWidth + overflowWidth + separatorWidth;
      reserveMinWidth(minItemsWidth);
    } else {
      final int minimumActionWidth = originalPrimaryActions.isNotEmpty
          ? getActionMinWidth(originalPrimaryActions[0])
          : ACTION_MIN_WIDTH + ACTION_PADDING;
      minItemsWidth = 0;
      reserveMinWidth(minimumActionWidth);
    }
  }

  /// The width of the trailing separator, which takes none while hidden, such
  /// as by its container's styles.
  ///
  /// 1:1: `getTrailingSeparatorWidth()`.
  int getTrailingSeparatorWidth() {
    if (options.trailingSeparator != true || actionBar.isEmpty()) {
      return 0;
    }
    final int index = actionBar.length() - 1;
    final Object? element = actionBar.viewItems.length > index
        ? actionBar.viewItems[index].getElement()
        : null;
    if (element != null && elementDisplayProvider(element) == 'none') {
      return 0;
    }
    return actionBar.getWidth(index) + ACTION_PADDING;
  }

  /// 1:1: `get overflowFromStart()`.
  bool get overflowFromStart =>
      options.responsiveBehavior?.kind == 'all' &&
      options.responsiveBehavior?.overflowFrom == 'start';

  /// 1:1: `getSecondaryActionsPosition(primaryActions?)`.
  int getSecondaryActionsPosition(
      [List<IAction>? primaryActionsArg]) {
    final List<IAction> primaryActions =
        primaryActionsArg ?? originalPrimaryActions;
    final num requestedPosition =
        options.getSecondaryActionsPosition?.call(primaryActions) ??
            primaryActions.length;
    // 1:1: `Number.isFinite(p) ? Math.max(0, Math.min(len, Math.trunc(p)))
    //        : len` — NaN and ±Infinity fall through to `len`.
    final bool finite = !requestedPosition.isNaN &&
        !requestedPosition.isInfinite;
    return finite
        ? _max(
            0, _min(primaryActions.length, requestedPosition.truncate()))
        : primaryActions.length;
  }

  /// 1:1: `getRenderedPrimaryActionCountBefore(position)`.
  int getRenderedPrimaryActionCountBefore(int position) {
    final Set<IAction> renderedActions = actionBar.viewItems
        .map((IActionViewItemLike item) => item.action)
        .toSet();
    return originalPrimaryActions
        .sublist(0, _min(position, originalPrimaryActions.length))
        .fold<int>(0, (int count, IAction action) =>
            count + (renderedActions.contains(action) ? 1 : 0));
  }

  /// 1:1: `getToggleMenuActionInsertionIndex()`.
  int getToggleMenuActionInsertionIndex() =>
      getRenderedPrimaryActionCountBefore(getSecondaryActionsPosition());

  /// 1:1: `getPrimaryActionInsertionIndex(action)`.
  int getPrimaryActionInsertionIndex(IAction action) {
    final int actionPosition = originalPrimaryActions.indexOf(action);
    if (actionPosition == -1) {
      return actionBar.length();
    }

    final int toggleOffset = actionBar.hasAction(toggleMenuAction) &&
            getSecondaryActionsPosition() <= actionPosition
        ? 1
        : 0;
    return getRenderedPrimaryActionCountBefore(actionPosition) + toggleOffset;
  }

  /// 1:1: `getKeybindingLabel(action)`.
  String? getKeybindingLabel(IAction action) {
    final Object? key = options.getKeyBinding?.call(action);
    if (key == null) {
      return null;
    }
    return (key as dynamic).getLabel() as String?;
  }

  /// 1:1: `getConfiguredActionMinWidth(action?)`.
  int getConfiguredActionMinWidth([IAction? action]) {
    if (action?.id == 'toolbar.toggle.more') {
      return ACTION_MIN_WIDTH;
    }

    final IAction? effectiveAction = action ?? toggleMenuAction;
    return options.responsiveBehavior?.getActionMinWidth?.call(
            effectiveAction) ??
        options.responsiveBehavior?.actionMinWidth ??
        ACTION_MIN_WIDTH;
  }

  /// 1:1: `getActionMinWidth(action?)`.
  int getActionMinWidth([IAction? action]) =>
      getConfiguredActionMinWidth(action) + ACTION_PADDING;

  /// 1:1: `getAvailableWidth()`.
  int getAvailableWidth() {
    if (options.responsiveBehavior?.getAvailableWidth != null) {
      return options.responsiveBehavior!.getAvailableWidth!();
    }
    return boundingClientRectWidthProvider(element);
  }

  /// 1:1: `reserveMinWidth(width)`.
  void reserveMinWidth(int width) {
    if (options.responsiveBehavior?.reserveMinWidth == false) {
      return;
    }
    (container as dynamic).setMinWidth?.call('${width}px');
    dom.setMinWidth('${width}px');
  }

  /// 1:1: `applyResponsiveActionMinWidths()`.
  void applyResponsiveActionMinWidths() {
    if (options.responsiveBehavior?.enabled != true) {
      return;
    }
    for (final IActionViewItemLike item in actionBar.viewItems) {
      final int minWidth = getActionMinWidth(item.action) - ACTION_PADDING;
      (item as dynamic).setActionMinWidth?.call(minWidth);
    }
  }
}

/// Minimal `IAction` implementation (the port's `Action` needs DI).
class IActionImpl implements IAction {
  IActionImpl({
    required this.id,
    required this.label,
    this.enabled = true,
    this.checked,
  });

  final String id;
  final String label;
  bool enabled;
  bool? checked;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    switch (invocation.memberName) {
      case #id:
        return id;
      case #label:
      case #tooltip:
        return label;
      case #enabled:
        return enabled;
      case #checked:
        return checked;
      case #cssClass:
      case #alt:
      case #keybinding:
      case #menuKeybinding:
      case #menuActions:
      case #secondary:
      case #classValue:
        return null;
    }
    return null;
  }
}

/// Forwards to the lazily created bar (keeps `element = actionBar` semantics).
class _LazyActionBar implements ActionBarLike {
  _LazyActionBar(this._toolBar);

  final ToolBar _toolBar;

  ActionBarLike get _bar => _toolBar.actionBar;

  @override
  List<IActionViewItemLike> get viewItems => _bar.viewItems;
  @override
  int length() => _bar.length();
  @override
  bool hasAction(IAction? action) => _bar.hasAction(action);
  @override
  void push(IAction action, Map<String, Object?> options) =>
      _bar.push(action, options);
  @override
  void clear() => _bar.clear();
  @override
  int getWidth(int index) => _bar.getWidth(index);
  @override
  bool isEmpty() => _bar.isEmpty();
  @override
  Object? getElement() => _bar.getElement();
}

int _max(int a, int b) => a > b ? a : b;
int _min(int a, int b) => a < b ? a : b;

/// 1:1: `ToggleMenuAction.ID`.
const String ToggleMenuActionId = 'toolbar.toggle.more';
