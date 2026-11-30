// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/hoverAccessibleViews.ts
// (256 lines). Translated 1:1. Do not refactor.
// Adaptations: services, hover controller and providers are dynamic carriers.
// ---------------------------------------------------------------------------

const int accessibleViewTypeView = 0;
const int accessibleViewTypeHelp = 1;
const String accessibleViewProviderIdHover = 'hover';

dynamic Function(String id) hoverAccessibleGetService = (String id) => null;

Object? _invoke(Object? obj, String key, List<Object?> args) {
  if (obj == null) return null;
  if (obj is Map && obj[key] is Function) {
    return Function.apply(obj[key] as Function, args);
  }
  try {
    return Function.apply((obj as dynamic).noSuchMethod as Function, args);
  } catch (_) {
    return null;
  }
}
dynamic Function(dynamic editor)? hoverControllerFactory;
dynamic Function(Type type, List<Object?> args)? hoverCreateInstance;

Object? Function() hoverAccessibleExtensionHoverContent = () => null;

/// Erased accessible-view implementation surface.
class HoverAccessibleViewImplementation {
  HoverAccessibleViewImplementation({
    required this.type,
    required this.priority,
    required this.name,
    required this.when,
    required this.providerFactory,
  });
  final int type;
  final int priority;
  final String name;
  final Object? when;
  final Object? Function(Object accessor) providerFactory;
  Object? getProvider(Object accessor) => providerFactory(accessor);
}

dynamic _getEditor(Object accessor) {
  final dynamic service = hoverAccessibleGetService('ICodeEditorService');
  if (service == null) return null;
  final Object? active = _invoke(service, 'getActiveCodeEditor', const <Object?>[]);
  final Object? focused = _invoke(service, 'getFocusedCodeEditor', const <Object?>[]);
  return active ?? focused;
}

dynamic _getHoverController(dynamic editor) {
  if (editor == null) return null;
  if (hoverControllerFactory != null) return hoverControllerFactory!(editor);
  try {
    return (editor as dynamic).hoverController;
  } catch (_) {
    return null;
  }
}

final HoverAccessibleViewImplementation HoverAccessibleView =
    HoverAccessibleViewImplementation(
  type: accessibleViewTypeView,
  priority: 95,
  name: 'hover',
  when: 'hoverFocused',
  providerFactory: (Object accessor) {
    final dynamic editor = _getEditor(accessor);
    if (editor == null) throw StateError('No active or focused code editor');
    final dynamic hoverController = _getHoverController(editor);
    if (hoverController == null) return null;
    final Object? keybindingService =
        hoverAccessibleGetService('IKeybindingService');
    final Object? instantiation =
        hoverAccessibleGetService('IInstantiationService');
    if (instantiation == null) return null;
    return _invoke(instantiation, 'createInstance', <Object?>[
      HoverAccessibleViewProvider,
      keybindingService,
      editor,
      hoverController,
    ]);
  },
);

final HoverAccessibleViewImplementation HoverAccessibilityHelp =
    HoverAccessibleViewImplementation(
  type: accessibleViewTypeHelp,
  priority: 100,
  name: 'hover',
  when: 'hoverVisible',
  providerFactory: (Object accessor) {
    final dynamic editor = _getEditor(accessor);
    if (editor == null) throw StateError('No active or focused code editor');
    final dynamic hoverController = _getHoverController(editor);
    if (hoverController == null) return null;
    final Object? instantiation =
        hoverAccessibleGetService('IInstantiationService');
    if (instantiation == null) return null;
    return _invoke(instantiation, 'createInstance', <Object?>[
      HoverAccessibilityHelpProvider,
      hoverController,
    ]);
  },
);

/// Base provider surface.
class HoverAccessibleViewProviderBase {
  HoverAccessibleViewProviderBase(this._editor, this._hoverController);
  // ignore: unused_field
  final dynamic _editor;
  final dynamic _hoverController;
  int _focusedHoverPartIndex = -1;

  void onOpen() {
    final dynamic c = _hoverController;
    if (c == null) return;
    c.shouldKeepOpenOnEditorMouseMoveOrLeave = true;
    _focusedHoverPartIndex = c.focusedHoverPartIndex() as int;
    try {
      c.onHoverContentsChanged((dynamic e) {});
    } catch (_) {}
  }

  void onClose() {
    final dynamic c = _hoverController;
    if (c == null) return;
    if (_focusedHoverPartIndex == -1) {
      c.focus();
    } else {
      c.focusHoverPartWithIndex(_focusedHoverPartIndex);
    }
    _focusedHoverPartIndex = -1;
    c.shouldKeepOpenOnEditorMouseMoveOrLeave = false;
  }

  String provideContent() {
    final dynamic c = _hoverController;
    return (c?.getAccessibleWidgetContent() ?? '').toString();
  }

  Map<String, Object?> get options => <String, Object?>{
        'type': accessibleViewTypeView,
        'id': accessibleViewProviderIdHover,
      };
}

class HoverAccessibilityHelpProvider extends HoverAccessibleViewProviderBase {
  HoverAccessibilityHelpProvider(dynamic hoverController)
      : super(null, hoverController);
}

class HoverAccessibleViewProvider extends HoverAccessibleViewProviderBase {
  HoverAccessibleViewProvider(
    Object keybindingService,
    dynamic editor,
    dynamic hoverController,
  ) : super(editor, hoverController);
}

final HoverAccessibleViewImplementation ExtHoverAccessibleView =
    HoverAccessibleViewImplementation(
  type: accessibleViewTypeView,
  priority: 90,
  name: 'extension-hover',
  when: null,
  providerFactory: (Object accessor) {
    final dynamic contextView =
        hoverAccessibleGetService('IContextViewService');
    dynamic element;
    if (contextView != null) {
      element = _invoke(contextView, 'getContextViewElement', const <Object?>[]);
    }
    if (element != null) {
      final Object? classList = _invoke(element, 'classList', const <Object?>[]);
      if (_invoke(classList, 'contains', <Object?>['accessible-view-container']) == true) {
        return null;
      }
    }
    if (hoverAccessibleExtensionHoverContent() == null) return null;
    return <String, Object?>{'type': 'extension-hover'};
  },
);
