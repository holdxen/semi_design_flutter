// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/hoverCopyButton.ts
// (48 lines). Translated 1:1. Do not refactor.
//
// Adaptations: SimpleButton / clipboard / hover service / aria status are
// narrow injectable carriers so the controller can be replayed headlessly.
// ---------------------------------------------------------------------------

import '../../../../base/browser/ui/aria/aria.dart' show status;
import '../../../../base/common/codicons.dart' show Codicon;
import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../../nls.dart' show localize;

/// 1:1: `SimpleButtonOpts` subset used here.
class SimpleButtonOptions {
  SimpleButtonOptions({
    required this.label,
    required this.icon,
    required this.onTrigger,
    required this.className,
  });
  final String label;
  final Object icon;
  final void Function() onTrigger;
  final String className;
}

/// 1:1: `SimpleButton` subset used here.
abstract class ISimpleButton implements IDisposable {
  Object get domNode;
  void dispose();
}

/// 1:1: environment for the injected collaborators.
class HoverCopyButtonEnvironment {
  HoverCopyButtonEnvironment({
    required this.createButton,
    void Function(String message)? statusFn,
  }) : _statusFn = statusFn;

  final ISimpleButton Function(SimpleButtonOptions options, Object hoverService)
      createButton;
  final void Function(String message)? _statusFn;

  void _status(String message) {
    final void Function(String message)? f = _statusFn;
    if (f != null) {
      f(message);
    } else {
      status(message);
    }
  }
}

/// A button that appears in hover parts to copy their content to the clipboard.
class HoverCopyButton extends Disposable {
  HoverCopyButton(
    this._container,
    this._getContent,
    this._clipboardService,
    this._hoverService, [
    HoverCopyButtonEnvironment? environment,
  ])  : _env = environment ?? _defaultEnvironment() {
    (_container as dynamic).classList.add('hover-row-with-copy');

    _button = register(_env.createButton(
      SimpleButtonOptions(
        label: localize(0, 'Copy'),
        icon: Codicon['copy']!,
        onTrigger: () => _copyContent(),
        className: 'hover-copy-button',
      ),
      _hoverService,
    ));

    (_container as dynamic).appendChild(_button.domNode);
  }

  static HoverCopyButtonEnvironment _defaultEnvironment() =>
      HoverCopyButtonEnvironment(
        createButton: (SimpleButtonOptions options, Object hoverService) =>
            throw UnimplementedError(
                'SimpleButton must be supplied by the host environment'),
      );

  final Object _container;
  final String Function() _getContent;
  final Object _clipboardService;
  final Object _hoverService;
  final HoverCopyButtonEnvironment _env;

  late final ISimpleButton _button;

  Future<void> _copyContent() async {
    final String content = _getContent();
    if (content.isNotEmpty) {
      await (_clipboardService as dynamic).writeText(content);
      _env._status(localize(0, 'Copied to clipboard'));
    }
  }
}
