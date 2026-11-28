// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/controller/pointerHandler.ts
// @bfbf12b (157 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `ViewContext` / `ViewController` / `IPointerHandlerHelper` / DOM events
//     are `dynamic` carriers; browser/platform detection and listener
//     registration are injectable hooks so the handlers can be replayed.
// ---------------------------------------------------------------------------

/// 1:1: `EventType` values from touch.ts.
const String pointerEventTypeTap = 'tap';
const String pointerEventTypeChange = 'change';
const String pointerEventTypeContextmenu = 'contextmenu';

/// 1:1: `MouseTargetType.CONTENT_TEXT`.
const int mouseTargetTypeContentText = 1;

/// 1:1: platform/browser feature switches.
bool pointerHandlerIsIOS = false;
bool pointerHandlerIsAndroid = false;
bool pointerHandlerIsMobile = false;
bool browserFeaturesPointerEvents = true;
bool mainWindowTouchEvent = false;

/// 1:1: `Gesture.addTarget(node)`.
Object Function(Object node) pointerHandlerAddGestureTarget = (Object node) => Object();

/// 1:1: `dom.addDisposableListener(node, type, listener)`.
Object Function(Object node, String type, void Function(Object event) listener)
    pointerHandlerAddListener = (
  Object node,
  String type,
  void Function(Object event) listener,
) =>
    Object();

/// 1:1: `document.createEvent('CustomEvent')`.
Object Function(String kind) pointerHandlerCreateEvent = (String kind) => <String, Object?>{};

Object? _get(Object object, String key) => object is Map ? object[key] : null;

void _callVoid(Object object, String key) {
  if (object is Map) {
    final Object? fn = object[key];
    if (fn is Function) fn();
  }
}

/// 1:1: `EditorMouseEvent`.
class PointerEditorMouseEvent {
  PointerEditorMouseEvent(this.browserEvent, this.useTestPosition, this.viewDomNode);

  final Object browserEvent;
  final bool useTestPosition;
  final Object viewDomNode;
}

/// 1:1: `EditorPointerEventFactory` surface.
class PointerEventFactory {
  PointerEventFactory(this.viewDomNode);

  final Object viewDomNode;
  void Function(PointerEditorMouseEvent e)? onPointerMoveCallback;
  void Function(PointerEditorMouseEvent e)? onPointerUpCallback;
  void Function(PointerEditorMouseEvent e)? onPointerLeaveCallback;
  void Function(PointerEditorMouseEvent e, int pointerId)? onPointerDownCallback;

  Object onPointerMove(Object node, void Function(PointerEditorMouseEvent e) cb) {
    onPointerMoveCallback = cb;
    return Object();
  }

  Object onPointerUp(Object node, void Function(PointerEditorMouseEvent e) cb) {
    onPointerUpCallback = cb;
    return Object();
  }

  Object onPointerLeave(Object node, void Function(PointerEditorMouseEvent e) cb) {
    onPointerLeaveCallback = cb;
    return Object();
  }

  Object onPointerDown(
      Object node, void Function(PointerEditorMouseEvent e, int pointerId) cb) {
    onPointerDownCallback = cb;
    return Object();
  }
}

/// 1:1: minimal `MouseHandler` surface used by the pointer handlers.
class PointerMouseHandler {
  PointerMouseHandler(this.context, this.viewController, this.viewHelper);

  final Object context;
  final Object viewController;
  final Object viewHelper;
  final List<Object?> calls = <Object?>[];

  Object _register(Object disposable) {
    calls.add(<Object?>['register']);
    return disposable;
  }

  Object? _createMouseTarget(PointerEditorMouseEvent e, bool useTestPosition) =>
      pointerHandlerCreateMouseTarget(e);

  void _onMouseDown(PointerEditorMouseEvent e, int pointerId) {
    calls.add(<Object?>['mouseDown', _get(e.browserEvent, 'pointerType'), pointerId]);
  }

  void _onMouseMove(PointerEditorMouseEvent e) => calls.add(<Object?>['mouseMove']);
  void _onMouseUp(PointerEditorMouseEvent e) => calls.add(<Object?>['mouseUp']);
  void _onMouseLeave(PointerEditorMouseEvent e) => calls.add(<Object?>['mouseLeave']);
  void _onContextMenu(PointerEditorMouseEvent e, bool fromKeyboard) =>
      calls.add(<Object?>['contextMenu', fromKeyboard]);

  Object? getTargetAtClientPoint(int clientX, int clientY) =>
      <String, Object?>{'x': clientX, 'y': clientY};

  void dispose() {}
}

Object? Function(PointerEditorMouseEvent e) pointerHandlerCreateMouseTarget =
    (PointerEditorMouseEvent e) => null;

/// 1:1: `class PointerEventHandler extends MouseHandler`.
class PointerEventHandler extends PointerMouseHandler {
  PointerEventHandler(
    Object context,
    Object viewController,
    Object viewHelper,
  )   : _lastPointerType = 'mouse',
        super(context, viewController, viewHelper) {
    _register(pointerHandlerAddGestureTarget((viewHelper as dynamic).linesContentDomNode));
    _register(pointerHandlerAddListener(
      (viewHelper as dynamic).linesContentDomNode,
      pointerEventTypeTap,
      (Object e) => onTap(e),
    ));
    _register(pointerHandlerAddListener(
      (viewHelper as dynamic).linesContentDomNode,
      pointerEventTypeChange,
      (Object e) => onChange(e),
    ));
    _register(pointerHandlerAddListener(
      (viewHelper as dynamic).linesContentDomNode,
      pointerEventTypeContextmenu,
      (Object e) => _onContextMenu(
        PointerEditorMouseEvent(e, false, (viewHelper as dynamic).viewDomNode),
        false,
      ),
    ));

    _register(pointerHandlerAddListener(
      (viewHelper as dynamic).linesContentDomNode,
      'pointerdown',
      (Object e) {
        final String pointerType = _get(e, 'pointerType') as String;
        if (pointerType == 'mouse') {
          _lastPointerType = 'mouse';
          return;
        }
        _lastPointerType = pointerType == 'touch' ? 'touch' : 'pen';
      },
    ));

    pointerEventFactory = PointerEventFactory((viewHelper as dynamic).viewDomNode);
    _register(pointerEventFactory.onPointerMove(
        (viewHelper as dynamic).viewDomNode,
        (PointerEditorMouseEvent e) => _onMouseMove(e)));
    _register(pointerEventFactory.onPointerUp(
        (viewHelper as dynamic).viewDomNode,
        (PointerEditorMouseEvent e) => _onMouseUp(e)));
    _register(pointerEventFactory.onPointerLeave(
        (viewHelper as dynamic).viewDomNode,
        (PointerEditorMouseEvent e) => _onMouseLeave(e)));
    _register(pointerEventFactory.onPointerDown(
        (viewHelper as dynamic).viewDomNode,
        (PointerEditorMouseEvent e, int pointerId) =>
            _onPointerDown(e, pointerId)));
  }

  String _lastPointerType;
  late final PointerEventFactory pointerEventFactory;

  void onTap(Object event) {
    final Object? initialTarget = _get(event, 'initialTarget');
    if (initialTarget == null ||
        (viewHelper as dynamic).linesContentDomNode.contains(initialTarget) != true) {
      return;
    }
    _callVoid(event, 'preventDefault');
    (viewHelper as dynamic).focusTextArea();
    _dispatchGesture(event, false);
  }

  void onChange(Object event) {
    if (_lastPointerType == 'touch') {
      ((context as dynamic).viewModel.viewLayout as dynamic).deltaScrollNow(
        -(_get(event, 'translationX') as num),
        -(_get(event, 'translationY') as num),
      );
    }
    if (_lastPointerType == 'pen') {
      _dispatchGesture(event, true);
    }
  }

  void _dispatchGesture(Object event, bool inSelectionMode) {
    final Object? target = _createMouseTarget(
      PointerEditorMouseEvent(event, false, (viewHelper as dynamic).viewDomNode),
      false,
    );
    final Object? position = target == null ? null : _get(target, 'position');
    if (position != null) {
      final int mouseColumn = _get(position, 'column') as int;
      final int targetType = target == null ? -1 : _get(target, 'type') as int;
      final Object? detail = target == null ? null : _get(target, 'detail');
      final Object? injectedText =
          detail == null ? null : _get(detail, 'injectedText');
      (viewController as dynamic).dispatchMouse(<String, Object?>{
        'position': position,
        'mouseColumn': mouseColumn,
        'startedOnLineNumbers': false,
        'revealType': 0,
        'mouseDownCount': _get(event, 'tapCount'),
        'inSelectionMode': inSelectionMode,
        'altKey': false,
        'ctrlKey': false,
        'metaKey': false,
        'shiftKey': false,
        'leftButton': false,
        'middleButton': false,
        'onInjectedText':
            targetType == mouseTargetTypeContentText && injectedText != null,
      });
    }
  }

  void _onPointerDown(PointerEditorMouseEvent e, int pointerId) =>
      _onMouseDown(e, pointerId);

  @override
  void _onMouseDown(PointerEditorMouseEvent e, int pointerId) {
    if (_get(e.browserEvent, 'pointerType') == 'touch') return;
    super._onMouseDown(e, pointerId);
  }
}

/// 1:1: `class TouchHandler extends MouseHandler`.
class TouchHandler extends PointerMouseHandler {
  TouchHandler(Object context, Object viewController, Object viewHelper)
      : super(context, viewController, viewHelper) {
    _register(pointerHandlerAddGestureTarget((viewHelper as dynamic).linesContentDomNode));
    _register(pointerHandlerAddListener(
      (viewHelper as dynamic).linesContentDomNode,
      pointerEventTypeTap,
      (Object e) => onTap(e),
    ));
    _register(pointerHandlerAddListener(
      (viewHelper as dynamic).linesContentDomNode,
      pointerEventTypeChange,
      (Object e) => onChange(e),
    ));
    _register(pointerHandlerAddListener(
      (viewHelper as dynamic).linesContentDomNode,
      pointerEventTypeContextmenu,
      (Object e) => _onContextMenu(
        PointerEditorMouseEvent(e, false, (viewHelper as dynamic).viewDomNode),
        false,
      ),
    ));
  }

  void onTap(Object event) {
    _callVoid(event, 'preventDefault');
    (viewHelper as dynamic).focusTextArea();
    final Object? target = _createMouseTarget(
      PointerEditorMouseEvent(event, false, (viewHelper as dynamic).viewDomNode),
      false,
    );
    final Object? position = target == null ? null : _get(target, 'position');
    if (position != null) {
      final Object customEvent = pointerHandlerCreateEvent('CustomEvent');
      if (customEvent is Map) {
        customEvent['type'] = 'tap-event';
      } else {
        (customEvent as dynamic).type = 'tap-event';
      }
      (viewHelper as dynamic).dispatchTextAreaEvent(customEvent);
      (viewController as dynamic).moveTo(position, 0);
    }
  }

  void onChange(Object event) {
    ((context as dynamic).viewModel.viewLayout as dynamic).deltaScrollNow(
      -(_get(event, 'translationX') as num),
      -(_get(event, 'translationY') as num),
    );
  }
}

/// 1:1: `export class PointerHandler extends Disposable`.
class PointerHandler {
  PointerHandler(Object context, Object viewController, Object viewHelper) {
    final bool isPhone = pointerHandlerIsIOS ||
        (pointerHandlerIsAndroid && pointerHandlerIsMobile);
    if (isPhone && browserFeaturesPointerEvents) {
      handler = PointerEventHandler(context, viewController, viewHelper);
    } else if (mainWindowTouchEvent) {
      handler = TouchHandler(context, viewController, viewHelper);
    } else {
      handler = PointerMouseHandler(context, viewController, viewHelper);
    }
  }

  late final PointerMouseHandler handler;

  /// 1:1: `getTargetAtClientPoint(clientX, clientY)`.
  Object? getTargetAtClientPoint(int clientX, int clientY) =>
      handler.getTargetAtClientPoint(clientX, clientY);
}
