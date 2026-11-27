// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/history/browser/contextScopedHistoryWidget.ts
// (139 lines). Translated 1:1. Do not refactor.
//
// Adaptations: context keys, DOM focus, widgets and keybinding registry are
// injectable narrow carriers.
// ---------------------------------------------------------------------------

import '../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable, toDisposable;

/// 1:1: history navigation widget subset.
abstract class IHistoryNavigationWidget {
  Object get element;
  Object get onDidFocus;
  Object get onDidBlur;
  void showPreviousValue();
  void showNextValue();
}

/// 1:1: bound context key subset.
abstract class IHistoryContextKey {
  void set(bool value);
}

/// 1:1: context result.
class IHistoryNavigationContext implements IDisposable {
  IHistoryNavigationContext(this.forwards, this.backwards, this._dispose);
  final IHistoryContextKey forwards;
  final IHistoryContextKey backwards;
  final void Function() _dispose;
  @override
  void dispose() => _dispose();
}

/// 1:1: environment.
class HistoryNavigationEnvironment {
  HistoryNavigationEnvironment({
    required this.bindKey,
    required this.isActiveElement,
    required this.registerKeybindingRule,
  });
  final IHistoryContextKey Function(String key, bool defaultValue) bindKey;
  final bool Function(Object element) isActiveElement;
  final void Function(Map<String, Object?> rule) registerKeybindingRule;
}

const String historyNavigationVisibleKey = 'suggestWidgetVisible';
const String _focusKey = 'historyNavigationWidgetFocus';
const String _forwardsKey = 'historyNavigationForwardsEnabled';
const String _backwardsKey = 'historyNavigationBackwardsEnabled';

final List<IHistoryNavigationWidget> _widgets = <IHistoryNavigationWidget>[];
IHistoryNavigationWidget? _lastFocusedWidget;

/// 1:1: `registerAndCreateHistoryNavigationContext`.
IHistoryNavigationContext registerAndCreateHistoryNavigationContext(
  HistoryNavigationEnvironment env,
  IHistoryNavigationWidget widget,
) {
  if (_widgets.contains(widget)) {
    throw StateError('Cannot register the same widget multiple times');
  }
  _widgets.add(widget);
  final DisposableStore store = DisposableStore();
  final IHistoryContextKey focus = env.bindKey(_focusKey, false);
  final IHistoryContextKey forwards = env.bindKey(_forwardsKey, true);
  final IHistoryContextKey backwards = env.bindKey(_backwardsKey, true);

  void onDidFocus() {
    focus.set(true);
    _lastFocusedWidget = widget;
  }

  void onDidBlur() {
    focus.set(false);
    if (identical(_lastFocusedWidget, widget)) {
      _lastFocusedWidget = null;
    }
  }

  if (env.isActiveElement(widget.element)) {
    onDidFocus();
  }
  store.add((widget.onDidFocus as dynamic)((Object _) => onDidFocus()));
  store.add((widget.onDidBlur as dynamic)((Object _) => onDidBlur()));
  store.add(toDisposable(() {
    _widgets.remove(widget);
    onDidBlur();
  }));

  return IHistoryNavigationContext(forwards, backwards, store.dispose);
}

/// 1:1: keybinding rules registration.
void registerHistoryNavigationKeybindings(HistoryNavigationEnvironment env) {
  env.registerKeybindingRule(<String, Object?>{
    'id': 'history.showPrevious',
    'weight': 90,
    'primary': 16,
    'secondary': <Object>[528],
    'handler': (Object accessor) => _lastFocusedWidget?.showPreviousValue(),
  });
  env.registerKeybindingRule(<String, Object?>{
    'id': 'history.showNext',
    'weight': 90,
    'primary': 18,
    'secondary': <Object>[530],
    'handler': (Object accessor) => _lastFocusedWidget?.showNextValue(),
  });
}
