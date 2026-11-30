// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/color_picker/browser/standalone_color_picker/standaloneColorPickerController.ts
// (63 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the widget / editor / contribution interfaces are opaque
// carriers; context keys are injectable for replay.
// ---------------------------------------------------------------------------

import '../../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../../platform/contextkey/common/contextkey.dart'
    show IContextKey;
import '../../../../common/editor_context_keys.dart' show EditorContextKeys;

/// 1:1: `StandaloneColorPickerWidget` subset used here.
abstract class StandaloneColorPickerWidget {
  void focus();
  void hide();
  void updateEditor();
}

class StandaloneColorPickerController extends Disposable {
  StandaloneColorPickerController(
    this._editor,
    Object contextKeyService,
    this._instantiationService, [
    IContextKey<bool>? visibleKey,
    IContextKey<bool>? focusedKey,
  ])   : _standaloneColorPickerVisible = visibleKey ??
            EditorContextKeys.standaloneColorPickerVisible
                .bindTo(contextKeyService as dynamic),
        _standaloneColorPickerFocused = focusedKey ??
            EditorContextKeys.standaloneColorPickerFocused
                .bindTo(contextKeyService as dynamic);

  static const String ID = 'editor.contrib.standaloneColorPickerController';

  final Object _editor;
  final Object _instantiationService;
  StandaloneColorPickerWidget? _standaloneColorPickerWidget;
  final IContextKey<bool> _standaloneColorPickerVisible;
  final IContextKey<bool> _standaloneColorPickerFocused;

  void showOrFocus() {
    if (!( _editor as dynamic).hasModel()) {
      return;
    }
    if (!_standaloneColorPickerVisible.get_()!) {
      _standaloneColorPickerWidget =
          (_instantiationService as dynamic).createInstance(
              StandaloneColorPickerWidget,
              _editor,
              _standaloneColorPickerVisible,
              _standaloneColorPickerFocused) as StandaloneColorPickerWidget;
    } else if (!(_standaloneColorPickerFocused.get_() ?? false)) {
      _standaloneColorPickerWidget?.focus();
    }
  }

  void hide() {
    _standaloneColorPickerFocused.set(false);
    _standaloneColorPickerVisible.set(false);
    _standaloneColorPickerWidget?.hide();
    (_editor as dynamic).focus();
  }

  void insertColor() {
    _standaloneColorPickerWidget?.updateEditor();
    hide();
  }

  static StandaloneColorPickerController? get(Object editor) =>
      (editor as dynamic).getContribution(ID)
          as StandaloneColorPickerController?;
}
