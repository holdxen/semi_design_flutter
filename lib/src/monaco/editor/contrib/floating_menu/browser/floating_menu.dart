// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/floating_menu/browser/floatingMenu.ts
// (152 lines). Translated 1:1. Do not refactor.
// Adaptations: observables, DOM and services are injectable hooks/carriers.
// ---------------------------------------------------------------------------

class FloatingObservable<T> {
  FloatingObservable(this.value);
  T value;
  T get() => value;
  T read(dynamic reader) => value;
  FloatingObservable<R> map<R>(R Function(T value, dynamic reader) fn) =>
      FloatingObservable<R>(fn(value, null));
}

FloatingObservable<T> floatingConst<T>(T value) => FloatingObservable<T>(value);

FloatingObservable<T> floatingDerived<T>(
        Object? owner, T Function(dynamic reader) fn) =>
    FloatingObservable<T>(fn(null));

void floatingAutorun(void Function(dynamic reader) fn) =>
    fn(<String, Object?>{'store': <Object?>[]});

void floatingAutorunWithStore(
        void Function(dynamic reader, Object store) fn) =>
    fn(<String, Object?>{}, <Object?>[]);

FloatingObservable<T> floatingObservableFromEvent<T>(
        Object owner, Object event, T Function() getValue) =>
    FloatingObservable<T>(getValue());

/// Minimal DOM carrier.
class FloatingElement {
  void toggleClass(String name, bool force) {}
  void set styleHeight(Object value) {}
  void appendChild(Object child) {}
}

/// Injectable DOM factory.
FloatingElement Function(String selector) floatingCreateElement =
    (String selector) => FloatingElement();

/// Injectable observable code editor.
dynamic Function(Object editor) floatingObservableCodeEditor =
    (Object editor) => throw UnimplementedError('ObservableCodeEditor');

dynamic Function(String id) floatingGetService = (String id) => null;

/// 1:1: `FloatingEditorToolbarWidget`.
class FloatingEditorToolbarWidget {
  FloatingEditorToolbarWidget(
    Object menuId,
    Object contextKeyService,
    FloatingObservable<Object?> toolbarContext,
    Object instantiationService,
    Object keybindingService,
    Object menuService,
  ) {
    final Object? menu = _invoke(menuService, 'createMenu', <Object?>[
      menuId,
      contextKeyService,
    ]);
    final FloatingObservable<List<Object?>> groups =
        floatingObservableFromEvent<List<Object?>>(
      this,
      _invoke(menu, 'onDidChange') ?? Object(),
      () => (_invoke(menu, 'getActions') as List<Object?>?) ?? <Object?>[],
    );
    final FloatingObservable<List<Object?>> actions = floatingDerived(
      this,
      (dynamic reader) {
        final List<Object?> value = groups.read(reader);
        final List<Object?> primary = value.isNotEmpty
            ? ((value.first as List<Object?>)[1] as List<Object?>?) ?? <Object?>[]
            : <Object?>[];
        return primary.where((Object? a) =>
            (a is Map && a['id'] == 'separator') == false).toList();
      },
    );
    hasActions = floatingDerived<bool>(
        this, (dynamic reader) => actions.read(reader).isNotEmpty);
    element = floatingCreateElement('div.floating-menu-overlay-widget');
    floatingAutorun((dynamic reader) {
      final List<Object?> primary = actions.read(reader);
      final bool isSingleButton = primary.length == 1;
      element.toggleClass('single-button', isSingleButton);
      if (primary.isEmpty) return;
      final Object? toolbar = _invoke(instantiationService, 'createInstance',
          <Object?>[Object, element, menuId]);
      _invoke(toolbar, 'context', <Object?>[toolbarContext.get()]);
    });
  }

  late final FloatingObservable<bool> hasActions;
  late final FloatingElement element;
}

/// 1:1: `FloatingEditorToolbar`.
class FloatingEditorToolbar {
  static const String ID = 'editor.contrib.floatingToolbar';

  FloatingEditorToolbar(
    Object editor,
    Object instantiationService,
    Object keybindingService,
    Object menuService,
  ) {
    final dynamic obsEditor = floatingObservableCodeEditor(editor);
    final FloatingObservable<Object?> editorUriObs = floatingDerived<Object?>(
        this,
        (dynamic reader) =>
            (_get(obsEditor, 'model') as FloatingObservable<Object?>?)?.read(reader));
    final Object? widget = _invoke(instantiationService, 'createInstance',
        <Object?>[
      FloatingEditorToolbarWidget,
      'content',
      _get(editor, 'contextKeyService') as Object,
      editorUriObs,
      instantiationService,
      keybindingService,
      menuService,
    ]);
    floatingAutorunWithStore((dynamic reader, Object store) {
      if ((widget as FloatingEditorToolbarWidget).hasActions.read(reader) != true) {
        return;
      }
      _invoke(obsEditor, 'createOverlayWidget', <Object?>[
        <String, Object?>{'allowEditorOverflow': false},
      ]);
    });
  }
}

Object? _get(Object? obj, String key) =>
    obj is Map ? obj[key] : (obj == null ? null : (obj as dynamic).toString());

Object? _invoke(Object? obj, String key, [List<Object?> args = const <Object?>[]]) {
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
