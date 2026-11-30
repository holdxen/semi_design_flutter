// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/contentHoverController.ts
// @bfbf12b (435 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ContentHoverWidgetWrapper` (unported) is an injected **host** behind
//     [ContentHoverWidgetWrapperLike]; the default factory throws so the
//     controller's own logic stays headless-testable.
//   * `isHTMLElement(relatedTarget)` becomes [isHTMLElementLike] (a structural
//     check on the injected DOM handle).
//   * `IEditorMouseEvent` / `IPartialEditorMouseEvent` / `IScrollEvent` are read
//     dynamically (the port's editor carriers are erased).
//   * `InlineSuggestionHintsContentWidget.dropDownVisible` is read through an
//     injectable seam because that widget is unported.
//   * `isOnColorDecorator`, `shouldShowHover`, `isMousePositionWithinElement`,
//     `isTriggerModifierPressed`, `isModifierKey`, `ResultKind` and the hover
//     action ids all come from their existing ports.
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart' show RunOnceScheduler;
import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/key_codes.dart' show isModifierKey, KeyCode;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import '../../../../platform/keybinding/common/keybinding_resolver.dart'
    show ResultKind;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/range.dart' show Range;
import '../../color_picker/browser/hover_color_picker/hover_color_picker.dart'
    show isOnColorDecorator;
import './hover_action_ids.dart'
    show
        DECREASE_HOVER_VERBOSITY_ACTION_ID,
        INCREASE_HOVER_VERBOSITY_ACTION_ID,
        SHOW_OR_FOCUS_HOVER_ACTION_ID;
import './hover_utils.dart'
    show
        HoverMouseFlags,
        IEditorMouseEventForHover,
        isMousePositionWithinElement,
        isTriggerModifierPressed,
        shouldShowHover;

// sticky hover widget which doesn't disappear on focus out and such
const bool _sticky = false
    // || Boolean("true") // done "weirdly" so that a lint warning prevents you
    // from pushing this
    ;

/// Coerces an event-subscription handle produced through `dynamic` into the
/// `IDisposable` that `Disposable.register` requires.
IDisposable _asDisposable(Object? value) {
  if (value is IDisposable) {
    return value;
  }
  return _VoidDisposable();
}

class _VoidDisposable implements IDisposable {
  @override
  void dispose() {}
}

/// 1:1: `IHoverSettings`.
class IHoverSettings {
  const IHoverSettings({
    required this.enabled,
    required this.sticky,
    required this.hidingDelay,
  });

  final String enabled; // 'on' | 'off' | 'onKeyboardModifier'
  final bool sticky;
  final int hidingDelay;
}

/// Structural stand-in for the unported `ContentHoverWidgetWrapper`.
abstract class ContentHoverWidgetWrapperLike {
  Event<void> get onContentsChanged;
  bool get isVisible;
  bool get isFocused;
  bool get isResizing;
  bool get isVisibleFromKeyboard;
  bool get isColorPickerVisible;

  Object getDomNode();
  bool containsNode(Object? node);
  bool showsOrWillShow(Object mouseEvent);
  void hide();
  Object get widget;
  /// `HoverStartMode` / `HoverStartSource` are int constants in the port.
  void startShowingAtRange(Range range, int mode, int source, bool focus);
  int focusedHoverPartIndex();
  bool doesHoverAtIndexSupportVerbosityAction(int index, int action);
  void updateHoverVerbosityLevel(int action, int index, [bool? focus]);
  void focus();
  void focusHoverPartWithIndex(int index);
  void scrollUp();
  void scrollDown();
  void scrollLeft();
  void scrollRight();
  void pageUp();
  void pageDown();
  void goToTop();
  void goToBottom();
  String? getWidgetContent();
  String? getAccessibleWidgetContent();
  String? getAccessibleWidgetContentAtIndex(int index);
}

/// Injectable factory for the content widget wrapper (mirrors
/// `instantiationService.createInstance(ContentHoverWidgetWrapper, editor)`).
ContentHoverWidgetWrapperLike Function(Object editor)? contentHoverWidgetFactory;

/// Injectable `InlineSuggestionHintsContentWidget.dropDownVisible` read.
bool Function() inlineSuggestionHintsDropDownVisible = () => false;

/// Structural `isHTMLElement` stand-in for the injected DOM handle.
bool Function(Object? node) isHTMLElementLike = (Object? node) =>
    node != null && !(node is String) && !(node is num) && !(node is bool);

/// 1:1: `export class ContentHoverController extends Disposable implements
/// IEditorContribution`.
class ContentHoverController extends Disposable {
  ContentHoverController(
    this._editor,
    this._contextMenuService,
    this._instantiationService,
    this._keybindingService,
  ) : super() {
    _reactToEditorMouseMoveRunner = register(RunOnceScheduler(() {
      if (_mouseMoveEvent != null) {
        _reactToEditorMouseMove(_mouseMoveEvent!);
      }
    }, 0));
    register(_asDisposable(
        (_contextMenuService as dynamic).onDidShowContextMenu(() {
      hideContentHover();
      _ignoreMouseEvents = true;
    })));
    register(_asDisposable(
        (_contextMenuService as dynamic).onDidHideContextMenu(() {
      _ignoreMouseEvents = false;
    })));
    _hookListeners();
    register(_asDisposable(
        (_editor as dynamic).onDidChangeConfiguration((Object? e) {
      final dynamic change = e;
      if (change.hasChanged(EditorOption.hover) as bool) {
        _unhookListeners();
        _hookListeners();
      }
    })));
  }

  final Object _editor;
  final Object _contextMenuService;
  // Kept for fidelity with the source's DI field; the wrapper is created via
  // `contentHoverWidgetFactory` in this port (see the header note).
  // ignore: unused_field
  final Object _instantiationService;
  final Object _keybindingService;

  late final Emitter<void> _onHoverContentsChanged = register(Emitter<void>());

  /// 1:1: `public readonly onHoverContentsChanged`.
  Event<void> get onHoverContentsChanged => _onHoverContentsChanged.event;

  /// 1:1: `public static readonly ID`.
  static const String ID = 'editor.contrib.contentHover';

  /// 1:1: `public shouldKeepOpenOnEditorMouseMoveOrLeave`.
  bool shouldKeepOpenOnEditorMouseMoveOrLeave = false;

  final DisposableStore _listenersStore = DisposableStore();

  ContentHoverWidgetWrapperLike? _contentWidget;

  Object? _mouseMoveEvent;
  late final RunOnceScheduler _reactToEditorMouseMoveRunner;

  late IHoverSettings _hoverSettings;
  bool _isMouseDown = false;

  bool _ignoreMouseEvents = false;

  // --- truth-replay seams (not part of the TS source) ----------------------

  /// 1:1: `_shouldRescheduleHoverComputation()` (public for replay parity).
  bool shouldRescheduleHoverComputation() => _shouldRescheduleHoverComputation();

  /// 1:1: `_isPotentialKeyboardShortcut(e)` (public for replay parity).
  bool isPotentialKeyboardShortcut(Object? e) => _isPotentialKeyboardShortcut(e);

  /// 1:1: `_shouldKeepHoverWidgetVisible(mouseEvent)` (public for replay parity).
  bool shouldKeepHoverWidgetVisible(Object? mouseEvent) =>
      _shouldKeepHoverWidgetVisible(mouseEvent);

  /// Installs the hover settings the way `_hookListeners` does.
  void installHoverSettings(
          {required String enabled, required bool sticky, required int hidingDelay}) =>
      _hoverSettings = IHoverSettings(
          enabled: enabled, sticky: sticky, hidingDelay: hidingDelay);

  /// Installs the content widget host (bypasses the factory seam).
  void installContentWidget(ContentHoverWidgetWrapperLike? widget) {
    _contentWidget = widget;
  }

  /// Sets `_ignoreMouseEvents` (driven by context-menu events in the source).
  void installIgnoreMouseEvents(bool value) {
    _ignoreMouseEvents = value;
  }

  /// 1:1: `static get(editor)`.
  static ContentHoverController? get(Object editor) =>
      (editor as dynamic).getContribution(ContentHoverController.ID)
          as ContentHoverController?;

  void _hookListeners() {
    final dynamic hoverOpts =
        (_editor as dynamic).getOption(EditorOption.hover);
    _hoverSettings = IHoverSettings(
      enabled: hoverOpts.enabled as String,
      sticky: hoverOpts.sticky as bool,
      hidingDelay: hoverOpts.hidingDelay as int,
    );
    if (hoverOpts.enabled == 'off') {
      _cancelSchedulerAndHide();
    }
    _listenersStore.add(
        (_editor as dynamic).onMouseDown((Object? e) => _onEditorMouseDown(e)));
    _listenersStore
        .add((_editor as dynamic).onMouseUp(() => _onEditorMouseUp()));
    _listenersStore.add(
        (_editor as dynamic).onMouseMove((Object? e) => _onEditorMouseMove(e)));
    _listenersStore
        .add((_editor as dynamic).onKeyDown((Object? e) => _onKeyDown(e)));
    _listenersStore.add(
        (_editor as dynamic).onMouseLeave((Object? e) => _onEditorMouseLeave(e)));
    _listenersStore.add((_editor as dynamic)
        .onDidChangeModel(() => _cancelSchedulerAndHide()));
    _listenersStore.add((_editor as dynamic)
        .onDidChangeModelContent(() => _cancelScheduler()));
    _listenersStore.add((_editor as dynamic)
        .onDidScrollChange((Object? e) => _onEditorScrollChanged(e)));
  }

  void _unhookListeners() {
    _listenersStore.clear();
  }

  void _cancelSchedulerAndHide() {
    _cancelScheduler();
    hideContentHover();
  }

  void _cancelScheduler() {
    _mouseMoveEvent = null;
    _reactToEditorMouseMoveRunner.cancel();
  }

  void _onEditorScrollChanged(Object? e) {
    if (_ignoreMouseEvents) {
      return;
    }
    final dynamic event = e;
    if ((event.scrollTopChanged as bool) ||
        (event.scrollLeftChanged as bool)) {
      hideContentHover();
    }
  }

  void _onEditorMouseDown(Object? mouseEvent) {
    if (_ignoreMouseEvents) {
      return;
    }
    _isMouseDown = true;
    final bool shouldKeepHoverWidgetVisible =
        _shouldKeepHoverWidgetVisible(mouseEvent);
    if (shouldKeepHoverWidgetVisible) {
      return;
    }
    hideContentHover();
  }

  bool _shouldKeepHoverWidgetVisible(Object? mouseEvent) =>
      _isMouseOnContentHoverWidget(mouseEvent) ||
      _isContentWidgetResizing() ||
      isOnColorDecorator(mouseEvent!);

  bool _isMouseOnContentHoverWidget(Object? mouseEvent) {
    final ContentHoverWidgetWrapperLike? widget = _contentWidget;
    if (widget == null || !(widget.getDomNode() as dynamic).isConnected) {
      return false;
    }
    return widget.containsNode((mouseEvent as dynamic).event.target) ||
        isMousePositionWithinElement(widget.getDomNode(),
            (mouseEvent as dynamic).event.posx as num,
            (mouseEvent as dynamic).event.posy as num);
  }

  void _onEditorMouseUp() {
    if (_ignoreMouseEvents) {
      return;
    }
    _isMouseDown = false;
  }

  void _onEditorMouseLeave(Object? mouseEvent) {
    if (_ignoreMouseEvents) {
      return;
    }
    if (shouldKeepOpenOnEditorMouseMoveOrLeave) {
      return;
    }
    _cancelScheduler();
    final Object? relatedTarget =
        (mouseEvent as dynamic).event.browserEvent.relatedTarget;
    if (isHTMLElementLike(relatedTarget) &&
        (_contentWidget?.containsNode(relatedTarget) ?? false)) {
      return;
    }
    final bool shouldKeepHoverWidgetVisible =
        _shouldKeepHoverWidgetVisible(mouseEvent);
    if (shouldKeepHoverWidgetVisible) {
      return;
    }
    if (_sticky) {
      return;
    }
    hideContentHover();
  }

  bool _shouldKeepCurrentHover(Object? mouseEvent) {
    final ContentHoverWidgetWrapperLike? contentWidget = _contentWidget;
    if (contentWidget == null) {
      return false;
    }
    final bool isHoverSticky = _hoverSettings.sticky;
    bool isMouseOnStickyContentHoverWidget(
        Object? mouseEvent, bool isHoverSticky) {
      final bool isMouseOnContentHoverWidget =
          _isMouseOnContentHoverWidget(mouseEvent);
      return isHoverSticky && isMouseOnContentHoverWidget;
    }

    bool isMouseOnColorPickerOrChoosingColor(Object? mouseEvent) {
      final bool isColorPickerVisible = contentWidget.isColorPickerVisible;
      final bool isMouseOnContentHoverWidget =
          _isMouseOnContentHoverWidget(mouseEvent);
      final bool isMouseOnHoverWithColorPicker =
          isColorPickerVisible && isMouseOnContentHoverWidget;
      final bool isMaybeChoosingColor =
          isColorPickerVisible && _isMouseDown;
      return isMouseOnHoverWithColorPicker || isMaybeChoosingColor;
    }

    // TODO@aiday-mar verify if the following is necessary code
    bool isTextSelectedWithinContentHoverWidget(
        Object? mouseEvent, bool sticky) {
      final Object? view = (mouseEvent as dynamic).event.browserEvent.view;
      if (view == null) {
        return false;
      }
      final Object? selection = (view as dynamic).getSelection();
      return sticky &&
          contentWidget.containsNode((view as dynamic).document.activeElement) &&
          !((selection as dynamic)?.isCollapsed as bool? ?? true);
    }

    final bool isFocused = contentWidget.isFocused;
    final bool isResizing = contentWidget.isResizing;
    final bool isStickyAndVisibleFromKeyboard =
        _hoverSettings.sticky && contentWidget.isVisibleFromKeyboard;

    return shouldKeepOpenOnEditorMouseMoveOrLeave ||
        isFocused ||
        isResizing ||
        isStickyAndVisibleFromKeyboard ||
        isMouseOnStickyContentHoverWidget(mouseEvent, isHoverSticky) ||
        isMouseOnColorPickerOrChoosingColor(mouseEvent) ||
        isTextSelectedWithinContentHoverWidget(mouseEvent, isHoverSticky);
  }

  void _onEditorMouseMove(Object? mouseEvent) {
    if (_ignoreMouseEvents) {
      return;
    }
    // When the user is dragging to select text (mouse down started outside the
    // hover widget), hide the hover and suppress any new hover computation to
    // avoid covering the selection.
    if (_isMouseDown && !_shouldKeepHoverWidgetVisible(mouseEvent)) {
      _cancelSchedulerAndHide();
      return;
    }
    _mouseMoveEvent = mouseEvent;
    final bool shouldKeepCurrentHover = _shouldKeepCurrentHover(mouseEvent);
    if (shouldKeepCurrentHover) {
      _reactToEditorMouseMoveRunner.cancel();
      return;
    }
    final bool shouldRescheduleHoverComputation =
        _shouldRescheduleHoverComputation();
    if (shouldRescheduleHoverComputation) {
      if (!_reactToEditorMouseMoveRunner.isScheduled()) {
        _reactToEditorMouseMoveRunner.schedule(_hoverSettings.hidingDelay);
      }
      return;
    }
    _reactToEditorMouseMove(mouseEvent);
  }

  bool _shouldRescheduleHoverComputation() {
    final int hidingDelay = _hoverSettings.hidingDelay;
    final bool isContentHoverWidgetVisible =
        _contentWidget?.isVisible ?? false;
    // If the mouse is not over the widget, and if sticky is on,
    // then give it a grace period before reacting to the mouse event
    return isContentHoverWidgetVisible &&
        _hoverSettings.sticky &&
        hidingDelay > 0;
  }

  void _reactToEditorMouseMove(Object? mouseEvent) {
    if (shouldShowHover(
      _hoverSettings.enabled,
      (_editor as dynamic).getOption(EditorOption.multiCursorModifier)
          as String,
      mouseEvent as IEditorMouseEventForHover,
    )) {
      final ContentHoverWidgetWrapperLike contentWidget =
          _getOrCreateContentWidget();
      if (contentWidget.showsOrWillShow(mouseEvent)) {
        return;
      }
    }
    if (_sticky) {
      return;
    }
    hideContentHover();
  }

  void _onKeyDown(Object? e) {
    if (_ignoreMouseEvents || _contentWidget == null) {
      return;
    }

    if (_hoverSettings.enabled == 'onKeyboardModifier' &&
        isTriggerModifierPressed(
          (_editor as dynamic).getOption(EditorOption.multiCursorModifier)
              as String,
          (e as dynamic).event as HoverMouseFlags,
        ) &&
        _mouseMoveEvent != null) {
      if (!_contentWidget!.isVisible) {
        _contentWidget!.showsOrWillShow(_mouseMoveEvent!);
      }
      return;
    }

    final bool isPotentialKeyboardShortcut = _isPotentialKeyboardShortcut(e);
    final bool isModifierKeyPressed =
        isModifierKey((e as dynamic).keyCode as int);
    if (isPotentialKeyboardShortcut || isModifierKeyPressed) {
      return;
    }
    if (_contentWidget!.isFocused &&
        (e as dynamic).keyCode == KeyCode.Tab) {
      return;
    }
    hideContentHover();
  }

  bool _isPotentialKeyboardShortcut(Object? e) {
    if (!((_editor as dynamic).hasModel() as bool) ||
        _contentWidget == null) {
      return false;
    }
    final dynamic resolvedKeyboardEvent =
        (_keybindingService as dynamic).softDispatch(
            e, (_editor as dynamic).getDomNode());
    final bool moreChordsAreNeeded =
        (resolvedKeyboardEvent.kind as int) == ResultKind.MoreChordsNeeded;
    final bool isHoverAction =
        (resolvedKeyboardEvent.kind as int) == ResultKind.KbFound &&
            ((resolvedKeyboardEvent.commandId as String) ==
                    SHOW_OR_FOCUS_HOVER_ACTION_ID ||
                (resolvedKeyboardEvent.commandId as String) ==
                    INCREASE_HOVER_VERBOSITY_ACTION_ID ||
                (resolvedKeyboardEvent.commandId as String) ==
                    DECREASE_HOVER_VERBOSITY_ACTION_ID) &&
            _contentWidget!.isVisible;
    return moreChordsAreNeeded || isHoverAction;
  }

  /// 1:1: `public hideContentHover()`.
  void hideContentHover() {
    if (_sticky) {
      return;
    }
    if (inlineSuggestionHintsDropDownVisible()) {
      return;
    }
    _contentWidget?.hide();
  }

  /// Cancels pending and visible hover work when its editor is hidden.
  void cancel() {
    _cancelScheduler();
    _contentWidget?.hide();
  }

  ContentHoverWidgetWrapperLike _getOrCreateContentWidget() {
    if (_contentWidget == null) {
      final ContentHoverWidgetWrapperLike Function(Object)?
          factory = contentHoverWidgetFactory;
      if (factory == null) {
        throw StateError(
            'ContentHoverWidgetWrapper host must be configured for replay');
      }
      _contentWidget = factory(_editor);
      _listenersStore.add(_contentWidget!.onContentsChanged(
          () => _onHoverContentsChanged.fire(null)));
    }
    return _contentWidget!;
  }

  /// 1:1: `public showContentHover(range, mode, source, focus)`.
  void showContentHover(
    Range range,
    int mode,
    int source,
    bool focus,
  ) {
    _getOrCreateContentWidget()
        .startShowingAtRange(range, mode, source, focus);
  }

  bool _isContentWidgetResizing() {
    final ContentHoverWidgetWrapperLike? widget = _contentWidget;
    if (widget == null) {
      return false;
    }
    return (widget.widget as dynamic).isResizing as bool;
  }

  /// 1:1: `public focusedHoverPartIndex()`.
  int focusedHoverPartIndex() =>
      _getOrCreateContentWidget().focusedHoverPartIndex();

  /// 1:1: `public doesHoverAtIndexSupportVerbosityAction(index, action)`.
  bool doesHoverAtIndexSupportVerbosityAction(int index, int action) =>
      _getOrCreateContentWidget()
          .doesHoverAtIndexSupportVerbosityAction(index, action);

  /// 1:1: `public updateHoverVerbosityLevel(action, index, focus?)`.
  void updateHoverVerbosityLevel(int action, int index,
      [bool? focus]) {
    _getOrCreateContentWidget()
        .updateHoverVerbosityLevel(action, index, focus);
  }

  /// 1:1: `public focus()`.
  void focus() => _contentWidget?.focus();

  /// 1:1: `public focusHoverPartWithIndex(index)`.
  void focusHoverPartWithIndex(int index) =>
      _contentWidget?.focusHoverPartWithIndex(index);

  /// 1:1: `public scrollUp()`.
  void scrollUp() => _contentWidget?.scrollUp();

  /// 1:1: `public scrollDown()`.
  void scrollDown() => _contentWidget?.scrollDown();

  /// 1:1: `public scrollLeft()`.
  void scrollLeft() => _contentWidget?.scrollLeft();

  /// 1:1: `public scrollRight()`.
  void scrollRight() => _contentWidget?.scrollRight();

  /// 1:1: `public pageUp()`.
  void pageUp() => _contentWidget?.pageUp();

  /// 1:1: `public pageDown()`.
  void pageDown() => _contentWidget?.pageDown();

  /// 1:1: `public goToTop()`.
  void goToTop() => _contentWidget?.goToTop();

  /// 1:1: `public goToBottom()`.
  void goToBottom() => _contentWidget?.goToBottom();

  /// 1:1: `public getWidgetContent()`.
  String? getWidgetContent() => _contentWidget?.getWidgetContent();

  /// 1:1: `public getAccessibleWidgetContent()`.
  String? getAccessibleWidgetContent() =>
      _contentWidget?.getAccessibleWidgetContent();

  /// 1:1: `public getAccessibleWidgetContentAtIndex(index)`.
  String? getAccessibleWidgetContentAtIndex(int index) =>
      _contentWidget?.getAccessibleWidgetContentAtIndex(index);

  /// 1:1: `public get isColorPickerVisible()`.
  bool? get isColorPickerVisible => _contentWidget?.isColorPickerVisible;

  /// 1:1: `public get isHoverVisible()`.
  bool? get isHoverVisible => _contentWidget?.isVisible;

  @override
  void dispose() {
    super.dispose();
    _unhookListeners();
    _listenersStore.dispose();
    final ContentHoverWidgetWrapperLike? widget = _contentWidget;
    if (widget is Disposable) {
      (widget as Disposable).dispose();
    }
  }
}
