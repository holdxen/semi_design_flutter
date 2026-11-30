// Port of vscode/src/vs/editor/contrib/color_picker/browser/standalone_color_picker/standaloneColorPickerWidget.ts @bfbf12b (230 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - DOM, Emitter, MutableDisposable, context keys, instantiation service,
//     editor events, hover status bar, color picker participant/widget and
//     worker/language services are opaque objects routed through the injectable
//     [StandaloneColorPickerWidgetEnvironment] so the flow can be replayed
//     headlessly.
//   - Erased TS interfaces (`IContentWidget`, `IContentWidgetPosition`,
//     `IEditorHoverRenderContext`, `IRange`) become local carriers.
//   - The class extends a file-local [ScpWidgetDisposable] carrier mirroring
//     the real `Disposable` base (`register`/`dispose`).
// ---------------------------------------------------------------------------

/// 1:1: DOM seams.
typedef ScpCreateElement = Object Function(String tag);
typedef ScpCreateDocumentFragment = Object Function();
typedef ScpAppendChild = void Function(Object parent, Object child);
typedef ScpClassListAdd = void Function(Object element, List<String> classes);
typedef ScpSetStyle = void Function(Object element, String name, String value);
typedef ScpSetTabIndex = void Function(Object element, int value);
typedef ScpFocus = void Function(Object element);
typedef ScpTrackFocus = Object Function(Object element);
typedef ScpFocusOnDidBlur = Object Function(Object tracker, void Function(Object? e) handler);
typedef ScpFocusOnDidFocus = Object Function(Object tracker, void Function(Object? e) handler);

/// 1:1: Emitter / MutableDisposable seams.
typedef ScpCreateEmitter = Object Function();
typedef ScpEmitterFire = void Function(Object emitter, Object value);
typedef ScpEmitterSubscribe = Object Function(Object emitter, void Function(Object value) handler);
typedef ScpCreateMutableDisposable = Object Function();
typedef ScpMutableSetValue = void Function(Object mutable, Object? value);
typedef ScpMutableClear = void Function(Object mutable);

/// 1:1: context key seam (`set(value)`).
typedef ScpContextKeySet = void Function(Object key, Object? value);

/// 1:1: instantiation seam (`createInstance(StandaloneColorPickerParticipant, editor)`).
typedef ScpCreateParticipant = Object Function(Object editor);

/// 1:1: editor seams.
typedef ScpGetViewModelPosition = Object? Function(Object editor);
typedef ScpGetSelection = Object? Function(Object editor);
typedef ScpGetSelections = List<Object>? Function(Object editor);
typedef ScpOnDidChangeCursorPosition = Object Function(Object editor, void Function() handler);
typedef ScpOnMouseMove = Object Function(Object editor, void Function(Object e) handler);
typedef ScpAddContentWidget = void Function(Object editor, Object widget);
typedef ScpRemoveContentWidget = void Function(Object editor, Object widget);
typedef ScpEditorFocus = void Function(Object editor);
typedef ScpGetOptionAbove = bool Function(Object editor);
typedef ScpGetLayoutInfo = Map<String, num> Function(Object editor);
typedef ScpHasModel = bool Function(Object editor);
typedef ScpSetSelection = void Function(Object editor, Object? range);
typedef ScpLayoutContentWidget = void Function(Object editor, Object widget);
typedef ScpIsColorDecoration = bool Function(Object mouseEvent);

/// 1:1: participant seams.
typedef ScpCreateColorHover = Future<Map<String, Object?>?> Function(
    Object participant, Object colorInfo, Object provider, Object colorProviderRegistry);
typedef ScpRenderHoverParts = Map<String, Object?>? Function(
    Object participant, Object context, List<Object> hoverParts);
typedef ScpUpdateEditorModel = Object Function(
    Object participant, Object colorHover, List<Object> selections);

/// 1:1: color provider / worker seams.
typedef ScpCreateDefaultColorProvider = Object Function(Object workerService);

/// 1:1: hover status bar seam.
typedef ScpCreateStatusBar = Object Function(Object keybindingService, Object hoverService);

/// 1:1: module environment.
class StandaloneColorPickerWidgetEnvironment {
  StandaloneColorPickerWidgetEnvironment({
    required this.createElement,
    required this.createDocumentFragment,
    required this.appendChild,
    required this.classListAdd,
    required this.setStyle,
    required this.setTabIndex,
    required this.focus,
    required this.trackFocus,
    required this.focusOnDidBlur,
    required this.focusOnDidFocus,
    required this.createEmitter,
    required this.emitterFire,
    required this.emitterSubscribe,
    required this.createMutableDisposable,
    required this.mutableSetValue,
    required this.mutableClear,
    required this.contextKeySet,
    required this.createParticipant,
    required this.getViewModelPosition,
    required this.getSelection,
    required this.getSelections,
    required this.onDidChangeCursorPosition,
    required this.onMouseMove,
    required this.addContentWidget,
    required this.removeContentWidget,
    required this.editorFocus,
    required this.getOptionAbove,
    required this.getLayoutInfo,
    required this.hasModel,
    required this.setSelection,
    required this.layoutContentWidget,
    required this.isColorDecoration,
    required this.createColorHover,
    required this.renderHoverParts,
    required this.updateEditorModel,
    required this.createDefaultColorProvider,
    required this.createStatusBar,
  });

  final ScpCreateElement createElement;
  final ScpCreateDocumentFragment createDocumentFragment;
  final ScpAppendChild appendChild;
  final ScpClassListAdd classListAdd;
  final ScpSetStyle setStyle;
  final ScpSetTabIndex setTabIndex;
  final ScpFocus focus;
  final ScpTrackFocus trackFocus;
  final ScpFocusOnDidBlur focusOnDidBlur;
  final ScpFocusOnDidFocus focusOnDidFocus;
  final ScpCreateEmitter createEmitter;
  final ScpEmitterFire emitterFire;
  final ScpEmitterSubscribe emitterSubscribe;
  final ScpCreateMutableDisposable createMutableDisposable;
  final ScpMutableSetValue mutableSetValue;
  final ScpMutableClear mutableClear;
  final ScpContextKeySet contextKeySet;
  final ScpCreateParticipant createParticipant;
  final ScpGetViewModelPosition getViewModelPosition;
  final ScpGetSelection getSelection;
  final ScpGetSelections getSelections;
  final ScpOnDidChangeCursorPosition onDidChangeCursorPosition;
  final ScpOnMouseMove onMouseMove;
  final ScpAddContentWidget addContentWidget;
  final ScpRemoveContentWidget removeContentWidget;
  final ScpEditorFocus editorFocus;
  final ScpGetOptionAbove getOptionAbove;
  final ScpGetLayoutInfo getLayoutInfo;
  final ScpHasModel hasModel;
  final ScpSetSelection setSelection;
  final ScpLayoutContentWidget layoutContentWidget;
  final ScpIsColorDecoration isColorDecoration;
  final ScpCreateColorHover createColorHover;
  final ScpRenderHoverParts renderHoverParts;
  final ScpUpdateEditorModel updateEditorModel;
  final ScpCreateDefaultColorProvider createDefaultColorProvider;
  final ScpCreateStatusBar createStatusBar;
}

/// 1:1: module environment (mutable seam used by truth replay).
StandaloneColorPickerWidgetEnvironment standaloneColorPickerWidgetEnvironment =
    _defaultStandaloneColorPickerWidgetEnvironment();

StandaloneColorPickerWidgetEnvironment
    _defaultStandaloneColorPickerWidgetEnvironment() => throw StateError(
        'standaloneColorPickerWidgetEnvironment must be injected by the host');

/// 1:1: file-local disposable carrier (`Disposable` base).
class ScpWidgetDisposable {
  final List<Object> _disposables = <Object>[];

  T register<T>(T disposable) {
    _disposables.add(disposable as Object);
    return disposable;
  }

  void dispose() {
    for (final Object d in _disposables) {
      (d as dynamic).dispose();
    }
    _disposables.clear();
  }
}

/// 1:1: `class StandaloneColorPickerResult`.
class StandaloneColorPickerResult {
  StandaloneColorPickerResult(this.value, this.foundInEditor);
  final Object value;
  final bool foundInEditor;
}

/// 1:1: constants.
// ignore: constant_identifier_names
const int PADDING = 8;
// ignore: constant_identifier_names
const int CLOSE_BUTTON_WIDTH = 22;

/// 1:1: `export class StandaloneColorPickerWidget extends Disposable implements IContentWidget`.
class StandaloneColorPickerWidget extends ScpWidgetDisposable {
  StandaloneColorPickerWidget(
    this._editor,
    this._standaloneColorPickerVisible,
    this._standaloneColorPickerFocused,
    Object instantiationService,
    this._keybindingService,
    this._languageFeaturesService,
    this._editorWorkerService,
    this._hoverService,
    Object? startSelectionOverride,
  ) {
    final StandaloneColorPickerWidgetEnvironment env =
        standaloneColorPickerWidgetEnvironment;
    env.contextKeySet(_standaloneColorPickerVisible, true);
    _standaloneColorPickerParticipant =
        register(env.createParticipant(_editor));
    _position = env.getViewModelPosition(_editor);
    final Object? editorSelection = env.getSelection(_editor);
    _selections = env.getSelections(_editor) ?? <Object>[];
    final Object selection = editorSelection ??
        <String, Object?>{
          'startLineNumber': 0,
          'endLineNumber': 0,
          'endColumn': 0,
          'startColumn': 0,
        };

    final Object focusTracker = register(env.trackFocus(_body));
    register(env.focusOnDidBlur(focusTracker, (_) => hide()));
    register(env.focusOnDidFocus(focusTracker, (_) => focus()));
    register(env.onDidChangeCursorPosition(_editor, () {
      if (!_selectionSetInEditor) {
        hide();
      } else {
        _selectionSetInEditor = false;
      }
      _selections = env.getSelections(_editor) ?? <Object>[];
    }));
    register(env.onMouseMove(_editor, (Object e) {
      if (env.isColorDecoration(e)) {
        hide();
      }
    }));
    register(env.emitterSubscribe(_onResult, (Object result) {
      final StandaloneColorPickerResult r = result as StandaloneColorPickerResult;
      _render(r.value, r.foundInEditor);
    }));
    if (startSelectionOverride == null) {
      _start(selection);
    }
    env.setStyle(_body, 'zIndex', '50');
    env.addContentWidget(_editor, this);
  }

  // ignore: constant_identifier_names
  static const String ID = 'editor.contrib.standaloneColorPickerWidget';
  final bool allowEditorOverflow = true;

  Object? _position;
  late final Object _standaloneColorPickerParticipant;
  late final Object _body = standaloneColorPickerWidgetEnvironment.createElement('div');
  Object? _colorHover;
  bool _selectionSetInEditor = false;
  late final List<Object> _selections;

  late final Object _onResult = register(
      standaloneColorPickerWidgetEnvironment.createEmitter());
  Object get onResult => _onResult;

  late final Object _renderedHoverParts = register(
      standaloneColorPickerWidgetEnvironment.createMutableDisposable());
  late final Object _renderedStatusBar = register(
      standaloneColorPickerWidgetEnvironment.createMutableDisposable());

  final Object _editor;
  final Object _standaloneColorPickerVisible;
  final Object _standaloneColorPickerFocused;
  final Object _keybindingService;
  final Object _languageFeaturesService;
  final Object _editorWorkerService;
  final Object _hoverService;

  /// 1:1: `public updateEditor()`.
  void updateEditor() {
    if (_colorHover != null) {
      standaloneColorPickerWidgetEnvironment.updateEditorModel(
          _standaloneColorPickerParticipant, _colorHover!, _selections);
    }
  }

  /// 1:1: `public getId()`.
  String getId() => ID;

  /// 1:1: `public getDomNode()`.
  Object getDomNode() => _body;

  /// 1:1: `public getPosition()`.
  Map<String, Object?>? getPosition() {
    final StandaloneColorPickerWidgetEnvironment env =
        standaloneColorPickerWidgetEnvironment;
    if (_position == null) {
      return null;
    }
    final bool positionPreference = env.getOptionAbove(_editor);
    return <String, Object?>{
      'position': _position,
      'secondaryPosition': _position,
      'preference': positionPreference
          ? <Object?>[1, 2]
          : <Object?>[2, 1],
      'positionAffinity': 2,
    };
  }

  /// 1:1: `public hide()`.
  void hide() {
    final StandaloneColorPickerWidgetEnvironment env =
        standaloneColorPickerWidgetEnvironment;
    dispose();
    env.contextKeySet(_standaloneColorPickerVisible, false);
    env.contextKeySet(_standaloneColorPickerFocused, false);
    env.removeContentWidget(_editor, this);
    env.editorFocus(_editor);
  }

  /// 1:1: `public focus()`.
  void focus() {
    standaloneColorPickerWidgetEnvironment.contextKeySet(
        _standaloneColorPickerFocused, true);
    standaloneColorPickerWidgetEnvironment.focus(_body);
  }

  /// 1:1: `private async _start(selection)`.
  Future<void> _start(Object selection) async {
    final Map<String, Object?>? computeAsyncResult =
        await computeAsync(selection);
    if (computeAsyncResult == null) {
      return;
    }
    standaloneColorPickerWidgetEnvironment.emitterFire(
      _onResult,
      StandaloneColorPickerResult(
        computeAsyncResult['result'] as Object,
        computeAsyncResult['foundInEditor'] as bool,
      ),
    );
  }

  /// 1:1: `private async _computeAsync(range)`.
  Future<Map<String, Object?>?> computeAsync(Object range) async {
    final StandaloneColorPickerWidgetEnvironment env =
        standaloneColorPickerWidgetEnvironment;
    if (!env.hasModel(_editor)) {
      return null;
    }
    final Object colorInfo = <String, Object?>{
      'range': range,
      'color': <String, Object?>{
        'red': 0,
        'green': 0,
        'blue': 0,
        'alpha': 1,
      },
    };
    final Object provider = env.createDefaultColorProvider(_editorWorkerService);
    final Map<String, Object?>? result = await env.createColorHover(
      _standaloneColorPickerParticipant,
      colorInfo,
      provider,
      _languageFeaturesService,
    );
    if (result == null) {
      return null;
    }
    return <String, Object?>{
      'result': result['colorHover'],
      'foundInEditor': result['foundInEditor'],
    };
  }

  /// 1:1: expose `_start` for headless truth replay.
  Future<void> start(Object selection) => _start(selection);

  /// 1:1: `private _render(colorHover, foundInEditor)`.
  void render(Object colorHover, bool foundInEditor) =>
      _render(colorHover, foundInEditor);

  void _render(Object colorHover, bool foundInEditor) {
    final StandaloneColorPickerWidgetEnvironment env =
        standaloneColorPickerWidgetEnvironment;
    final Object fragment = env.createDocumentFragment();
    env.mutableSetValue(
      _renderedStatusBar,
      register(env.createStatusBar(_keybindingService, _hoverService)),
    );

    final Object context = <String, Object?>{
      'fragment': fragment,
      'statusBar': _renderedStatusBar,
      'onContentsChanged': () {},
      'setMinimumDimensions': (Object dim) {},
      'hide': () => hide(),
      'focus': () => focus(),
    };

    _colorHover = colorHover;
    final Map<String, Object?>? rendered =
        env.renderHoverParts(_standaloneColorPickerParticipant, context, <Object>[
      colorHover,
    ]);
    env.mutableSetValue(_renderedHoverParts, rendered);
    if (rendered == null) {
      env.mutableClear(_renderedStatusBar);
      env.mutableClear(_renderedHoverParts);
      return;
    }
    final Object colorPicker = rendered['colorPicker'] as Object;
    env.classListAdd(_body, <String>['standalone-colorpicker-body']);
    final Map<String, num> layout = env.getLayoutInfo(_editor);
    env.setStyle(
        _body,
        'maxHeight',
        '${(layout['height']! / 4 > 250 ? layout['height']! / 4 : 250).round()}px');
    env.setStyle(
        _body,
        'maxWidth',
        '${(layout['width']! * 0.66 > 500 ? layout['width']! * 0.66 : 500).round()}px');
    env.setTabIndex(_body, 0);
    env.appendChild(_body, fragment);
    (colorPicker as dynamic).layout();

    final Object colorPickerBody = (colorPicker as dynamic).body as Object;
    final int saturationBoxWidth =
        ((colorPickerBody as dynamic).saturationBox as dynamic).domNode.clientWidth as int;
    final int widthOfOriginalColorBox = ((colorPickerBody as dynamic).domNode.clientWidth as int) -
        saturationBoxWidth -
        CLOSE_BUTTON_WIDTH -
        PADDING;
    final Object? enterButton = (colorPickerBody as dynamic).enterButton as Object?;
    if (enterButton != null) {
      (enterButton as dynamic).onClicked(() {
        updateEditor();
        hide();
      });
    }
    final Object colorPickerHeader = (colorPicker as dynamic).header as Object;
    final Object pickedColorNode =
        (colorPickerHeader as dynamic).pickedColorNode as Object;
    (pickedColorNode as dynamic).style.width = '${saturationBoxWidth + PADDING}px';
    final Object originalColorNode =
        (colorPickerHeader as dynamic).originalColorNode as Object;
    (originalColorNode as dynamic).style.width = '$widthOfOriginalColorBox px';
    final Object? closeButton = (colorPickerHeader as dynamic).closeButton as Object?;
    if (closeButton != null) {
      (closeButton as dynamic).onClicked(() => hide());
    }
    if (foundInEditor) {
      final Object? enterButton = (colorPickerBody as dynamic).enterButton;
      if (enterButton != null) {
        (enterButton as dynamic).button.textContent = 'Replace';
      }
      _selectionSetInEditor = true;
      env.setSelection(_editor, (colorHover as dynamic).range as Object?);
    }
    env.layoutContentWidget(_editor, this);
  }
}

