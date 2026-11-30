// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/unicode_highlighter/browser/bannerController.ts
// (104 lines). Translated 1:1. Do not refactor.
//
// Adaptations: DOM, ActionBar/Link and renderer are injectable carriers.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show Disposable;

/// 1:1: DOM element subset used here.
abstract class IBannerElement {
  String get id;
  set tabIndex(int value);
  set innerText(String value);
  Map<String, Object?> get attributes;
  void setAttribute(String key, Object value);
  IBannerElement appendChild(IBannerElement child);
  void clear();
}

/// 1:1: banner item.
class IBannerItem {
  IBannerItem({
    required this.id,
    this.icon,
    required this.message,
    this.actions,
    this.ariaLabel,
    this.onClose,
  });
  final String id;
  final Object? icon;
  final Object message;
  final List<Map<String, Object?>>? actions;
  final String? ariaLabel;
  final void Function()? onClose;
}

/// 1:1: action bar subset.
abstract class IBannerActionBar {
  void push(Object action, [Map<String, Object?> options = const <String, Object?>{}]);
  void setFocusable(bool value);
}

/// 1:1: environment.
class BannerControllerEnvironment {
  BannerControllerEnvironment({
    required this.createElement,
    required this.append,
    required this.clearNode,
    required this.createActionBar,
    required this.createAction,
    required this.createLink,
    required this.renderMarkdown,
    required this.iconSelector,
    required this.iconClassName,
    required this.closeIcon,
  });
  final IBannerElement Function(String selector) createElement;
  final IBannerElement Function(IBannerElement parent, IBannerElement child) append;
  final void Function(IBannerElement node) clearNode;
  final IBannerActionBar Function(IBannerElement container) createActionBar;
  final Object Function(String id, String title, String className, bool enabled,
      void Function() callback) createAction;
  final void Function(IBannerElement container, Map<String, Object?> descriptor)
      createLink;
  final IBannerElement Function(Object message) renderMarkdown;
  final String Function(Object icon) iconSelector;
  final String Function(Object icon) iconClassName;
  final Object closeIcon;
}

const int _bannerElementHeight = 26;

/// 1:1: `BannerController`.
class BannerController extends Disposable {
  BannerController(this._editor, this._env) {
    _banner = _Banner(_env);
  }

  final Object _editor;
  final BannerControllerEnvironment _env;
  late final _Banner _banner;

  void hide() {
    (_editor as dynamic).setBanner(null, 0);
    _banner.clear();
  }

  void show(IBannerItem item) {
    _banner.show(IBannerItem(
      id: item.id,
      icon: item.icon,
      message: item.message,
      actions: item.actions,
      ariaLabel: item.ariaLabel,
      onClose: () {
        hide();
        item.onClose?.call();
      },
    ));
    (_editor as dynamic).setBanner(_banner.element, _bannerElementHeight);
  }
}

class _Banner {
  _Banner(this._env) {
    element = _env.createElement('div.editor-banner');
    element.tabIndex = 0;
  }

  final BannerControllerEnvironment _env;
  late final IBannerElement element;
  IBannerActionBar? actionBar;

  String? _getAriaLabel(IBannerItem item) {
    if (item.ariaLabel != null) return item.ariaLabel;
    if (item.message is String) return item.message as String;
    return null;
  }

  IBannerElement _getBannerMessage(Object message) {
    if (message is String) {
      final IBannerElement el = _env.createElement('span');
      el.innerText = message;
      return el;
    }
    return _env.renderMarkdown(message);
  }

  void clear() => _env.clearNode(element);

  void show(IBannerItem item) {
    _env.clearNode(element);
    final String? ariaLabel = _getAriaLabel(item);
    if (ariaLabel != null) element.setAttribute('aria-label', ariaLabel);

    final IBannerElement iconContainer =
        _env.append(element, _env.createElement('div.icon-container'));
    iconContainer.setAttribute('aria-hidden', 'true');
    if (item.icon != null) {
      iconContainer.appendChild(
          _env.createElement('div${_env.iconSelector(item.icon!)}'));
    }

    final IBannerElement messageContainer =
        _env.append(element, _env.createElement('div.message-container'));
    messageContainer.setAttribute('aria-hidden', 'true');
    messageContainer.appendChild(_getBannerMessage(item.message));

    final IBannerElement actionsContainer =
        _env.append(element, _env.createElement('div.message-actions-container'));
    if (item.actions != null) {
      for (final Map<String, Object?> action in item.actions!) {
        _env.createLink(actionsContainer, <String, Object?>{...action, 'tabIndex': -1});
      }
    }

    final IBannerElement actionBarContainer =
        _env.append(element, _env.createElement('div.action-container'));
    actionBar = _env.createActionBar(actionBarContainer);
    actionBar!.push(
      _env.createAction('banner.close', 'Close Banner',
          _env.iconClassName(_env.closeIcon), true, item.onClose ?? () {}),
      <String, Object?>{'icon': true, 'label': false},
    );
    actionBar!.setFocusable(false);
  }
}
