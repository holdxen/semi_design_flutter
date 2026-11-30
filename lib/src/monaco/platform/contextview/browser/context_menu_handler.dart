// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/contextview/browser/contextMenuHandler.ts
// (181 lines). Translated 1:1. Do not refactor.
// Adaptations: DOM/Menu/ActionRunner/services are injectable hooks/carriers.
// ---------------------------------------------------------------------------

import '../../../base/common/lifecycle.dart' show IDisposable;

/// Minimal DOM carrier.
class ContextMenuElement {
  ContextMenuElement(this.className);
  String className;
  final Map<String, String> style = <String, String>{};
  final List<ContextMenuElement> children = <ContextMenuElement>[];
  ContextMenuElement? parentElement;
  bool removed = false;
  ContextMenuElement appendChild(ContextMenuElement child) {
    child.parentElement = this;
    children.add(child);
    return child;
  }
  void remove() => removed = true;
  void focus() {}
}

/// Minimal menu carrier.
abstract class ContextMenuMenu {
  void onDidCancel(void Function() cb);
  void onDidBlur(void Function() cb);
  int indexOfAction(Object action);
  void focus(int index);
  void dispose();
}

/// Minimal action runner carrier.
abstract class ContextMenuActionRunner {
  void onWillRun(void Function(Object e) cb, Object? thisArg, Object? store);
  void onDidRun(void Function(Object e) cb, Object? thisArg, Object? store);
}

/// Injectable DOM hooks.
ContextMenuElement Function(String selector) contextMenuCreateElement =
    (String selector) => ContextMenuElement(selector);

Object Function(Object node, String type, void Function(dynamic) handler)
    contextMenuAddListener =
    (Object node, String type, void Function(dynamic) handler) => Object();

ContextMenuElement Function() contextMenuGetActiveElement =
    () => ContextMenuElement('active');
Object Function(ContextMenuElement element) contextMenuGetWindow =
    (ContextMenuElement element) => Object();
bool Function(ContextMenuElement ancestor, ContextMenuElement node)
    contextMenuIsAncestor = (ContextMenuElement ancestor, ContextMenuElement node) {
  ContextMenuElement? cur = node;
  while (cur != null) {
    if (identical(cur, ancestor)) return true;
    cur = cur.parentElement;
  }
  return false;
};
bool Function(Object? value) contextMenuIsHTMLElement =
    (Object? value) => value is ContextMenuElement;

/// Injectable factories.
typedef ContextMenuMenuFactory = ContextMenuMenu Function(
  ContextMenuElement container,
  List<Object> actions,
  Map<String, Object?> options,
  Object styles,
);

ContextMenuMenuFactory createContextMenuMenu = (
  ContextMenuElement container,
  List<Object> actions,
  Map<String, Object?> options,
  Object styles,
) {
  throw UnimplementedError('Menu implementation is not ported');
};

ContextMenuActionRunner Function() createContextMenuActionRunner =
    () => throw UnimplementedError('ActionRunner is not ported');

Object? Function(Object delegate, List<Object> actions)
    contextMenuGetAutoSelectItem = (Object delegate, List<Object> actions) => 0;

bool Function(Object domPosition) contextMenuIsPopoverDOMPosition =
    (Object domPosition) => domPosition == 'popover';

Object Function(Object group) contextMenuGetMenuActionGroupTitle =
    (Object group) => group;

final Object contextMenuDefaultStyles = 'styles';

/// 1:1: `IContextMenuHandlerOptions`.
class ContextMenuHandlerOptions {
  ContextMenuHandlerOptions({this.blockMouse = true});
  bool blockMouse;
}

/// 1:1: `ContextMenuHandler`.
class ContextMenuHandler {
  ContextMenuHandler(
    this.contextViewService,
    this.telemetryService,
    this.notificationService,
    this.keybindingService,
  );

  final dynamic contextViewService;
  final dynamic telemetryService;
  final dynamic notificationService;
  final dynamic keybindingService;

  ContextMenuElement? focusToReturn;
  ContextMenuElement? lastContainer;
  bool lastHostedAsPopover = false;
  ContextMenuElement? block;
  Object? blockDisposable;
  ContextMenuHandlerOptions options = ContextMenuHandlerOptions();

  void configure(ContextMenuHandlerOptions newOptions) => options = newOptions;

  /// 1:1: `showContextMenu(delegate)`.
  bool showContextMenu(Object delegate) {
    final dynamic d = delegate;
    final List<Object> actions = (d.getActions() as List<Object>);
    if (actions.isEmpty) return false;

    focusToReturn = contextMenuGetActiveElement();
    ContextMenuMenu? menu;

    final Object? shadowRootElement = contextMenuIsHTMLElement(d.domForShadowRoot)
        ? d.domForShadowRoot as Object
        : null;

    contextViewService.showContextView(
      <String, Object?>{
        'getAnchor': () => d.getAnchor(),
        'canRelayout': false,
        'anchorAlignment': d.anchorAlignment,
        'anchorAxisAlignment': d.anchorAxisAlignment,
        'closeAnimation': d.closeAnimation,
        'layer': d.layer,
        'hostAsPopover': d.hostAsPopover,
        'render': (ContextMenuElement container, Object? context) {
          lastContainer = container;
          final Object? domPosition = context is Map
              ? context['domPosition']
              : context == null
                  ? null
                  : (context as dynamic).domPosition as Object?;
          lastHostedAsPopover = domPosition != null &&
              contextMenuIsPopoverDOMPosition(domPosition);
          final String className = d.getMenuClassName != null
              ? (d.getMenuClassName() as String? ?? '')
              : '';
          if (className.isNotEmpty) {
            container.className += ' $className';
          }
          if (options.blockMouse && !lastHostedAsPopover) {
            block = container.appendChild(
                contextMenuCreateElement('.context-view-block'));
            block!.className = '.context-view-block';
            block!.style['position'] = 'fixed';
            block!.style['cursor'] = 'initial';
            block!.style['left'] = '0';
            block!.style['top'] = '0';
            block!.style['width'] = '100%';
            block!.style['height'] = '100%';
            block!.style['zIndex'] = '-1';
            if (blockDisposable is IDisposable) {
              (blockDisposable as IDisposable).dispose();
            }
            blockDisposable = contextMenuAddListener(
                block!, 'mousedown', (dynamic e) => e.stopPropagation());
          }
          final ContextMenuActionRunner actionRunner =
              d.actionRunner as ContextMenuActionRunner? ??
                  createContextMenuActionRunner();
          actionRunner.onWillRun(
              (Object e) => onActionRun(e, d.skipTelemetry != true),
              this,
              null);
          actionRunner.onDidRun(onDidActionRun, this, null);
          menu = createContextMenuMenu(
            container,
            actions,
            <String, Object?>{
              'actionViewItemProvider': d.getActionViewItem,
              'context':
                  d.getActionsContext != null ? d.getActionsContext() : null,
              'actionRunner': actionRunner,
              'getKeyBinding': d.getKeyBinding ??
                  ((Object a) => keybindingService.lookupKeybinding((a as dynamic).id as String)),
              'getGroupTitle': contextMenuGetMenuActionGroupTitle,
            },
            contextMenuDefaultStyles,
          );
          menu!.onDidCancel(() => contextViewService.hideContextView(true));
          menu!.onDidBlur(() => contextViewService.hideContextView(true));
          final Object targetWindow = contextMenuGetWindow(container);
          contextMenuAddListener(targetWindow, 'blur', (dynamic e) =>
              contextViewService.hideContextView(true));
          contextMenuAddListener(targetWindow, 'mousedown', (dynamic e) {});
          return _CombinedDisposable(<Object?>[menu]);
        },
        'focus': () {
          final Object? selection =
              contextMenuGetAutoSelectItem(delegate, actions);
          if (selection is int) {
            final int index = menu?.indexOfAction(actions[selection]) ?? -1;
            menu?.focus(index >= 0 ? index : selection);
          } else {
            menu?.focus(selection as int? ?? -1);
          }
        },
        'onHide': (bool? didCancel) {
          d.onHide?.call(didCancel == true);
          if (block != null) {
            block!.remove();
            block = null;
          }
          if (blockDisposable is IDisposable) {
            (blockDisposable as IDisposable).dispose();
          }
          blockDisposable = null;
          final ContextMenuElement active = contextMenuGetActiveElement();
          if (!lastHostedAsPopover &&
              lastContainer != null &&
              (identical(active, lastContainer) ||
                  contextMenuIsAncestor(lastContainer!, active))) {
            focusToReturn?.focus();
          }
          lastContainer = null;
          lastHostedAsPopover = false;
        },
      },
      shadowRootElement,
      shadowRootElement != null,
      d.useWindowContainerForShadowRoot ?? false,
    );
    return true;
  }

  /// 1:1: `onActionRun(e, logTelemetry)`.
  void onActionRun(Object e, bool logTelemetry) {
    if (logTelemetry) {
      telemetryService.publicLog2('workbenchActionExecuted', <String, Object?>{
        'id': _actionId(e),
        'from': 'contextMenu',
      });
    }
    contextViewService.hideContextView(false);
  }

  /// 1:1: `onDidActionRun(e)`.
  void onDidActionRun(Object e) {
    final Object? error = e is Map ? e['error'] : (e as dynamic).error;
    if (error != null && error != 'cancel') {
      notificationService.error(error);
    }
  }
}

String _actionId(Object e) {
  final Object? action = e is Map ? e['action'] : (e as dynamic).action;
  if (action is Map) return action['id'].toString();
  return (action as dynamic).id as String;
}

class _CombinedDisposable implements IDisposable {
  _CombinedDisposable(this.items);
  final List<Object?> items;
  @override
  void dispose() {
    for (final Object? item in items) {
      if (item is IDisposable) item.dispose();
    }
  }
}
