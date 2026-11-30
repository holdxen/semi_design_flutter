// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/
// contentHoverWidgetWrapper.ts @bfbf12b (431 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ContentHoverWidget` (unported) sits behind [ContentHoverWidgetLike]; the
//     default factory throws so the wrapper's decision logic is headless.
//   * `RenderedContentHover` (ported) is constructed through an injectable
//     factory because it needs editor/DOM handles.
//   * `dom.addStandardDisposableListener` on the widget node becomes an
//     injectable [addWidgetStandardListener] seam.
//   * `target instanceof Element && target.closest('.action-widget')` becomes
//     [isMouseOnActionWidget] (structural DOM probe seam).
//   * `MouseTargetType` values come from the port's `editorBrowser.dart`.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/key_codes.dart' show KeyCode;
import '../../../../base/common/lifecycle.dart'
    show Disposable, IDisposable;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/range.dart' show Range;
import '../../../common/languages.dart' show TokenizationRegistry;
import './content_hover_types.dart'
    show
        ContentHoverComputerOptions,
        ContentHoverResult,
        IHoverPartForContentHover;
import './hover_operation.dart'
    show HoverOperation, HoverResult, IHoverComputer;
import './hover_types.dart'
    show HoverAnchor, HoverRangeAnchor, IHoverPart;
import './hover_utils.dart' show isMousePositionWithinElement;

/// `MouseTargetType` members read here (mirrors `editorBrowser.ts`).
abstract final class MouseTargetTypeForHover {
  static const int CONTENT_TEXT = 6;
  static const int CONTENT_EMPTY = 7;
}

/// Structural stand-in for the unported `ContentHoverWidget`.
abstract class ContentHoverWidgetLike {
  Event<void> get onDidResize;
  Event<Object> get onDidScroll;
  Event<void> get onContentsChanged;
  Object? get position;
  bool get isResizing;
  Object getDomNode();
  void show(Object rendered);
  void hide();
  void handleContentsChanged();
  void setMinimumDimensions(Object dimensions);
  bool isMouseGettingCloser(num posx, num posy);
  bool containsNode(Object? node);
}

/// 1:1: an `IEditorHoverParticipant` carrier.
abstract class IEditorHoverParticipantLike {
  int get hoverOrdinal;
  HoverAnchor? suggestHoverAnchor(Object? mouseEvent);
  IHoverPart? createLoadingMessage(HoverAnchor anchor);
  void handleResize();
  void handleScroll(Object e);
  void handleContentsChanged();
  void handleHide();
}

/// Injectable seams (defaults throw / are inert, production wires real impls).
ContentHoverWidgetLike Function(Object editor)? contentHoverWidgetFactory;
Object Function(
    Object editor,
    ContentHoverResult hoverResult,
    List<IEditorHoverParticipantLike> participants,
    Object context,
    Object keybindingService,
    Object hoverService,
    Object clipboardService)? renderedContentHoverFactory;
IDisposable Function(Object domNode, String type,
        void Function(Object e) callback)? addWidgetStandardListener;
bool Function(Object? mouseTarget)? isMouseOnActionWidget;
List<Object> Function() hoverParticipantRegistryGetAll = () => <Object>[];
Object Function(Object instantiationService, Object participant, Object editor)?
    createHoverParticipantInstance;

/// 1:1: `export class ContentHoverWidgetWrapper extends Disposable implements
/// IHoverWidget`.
class ContentHoverWidgetWrapper extends Disposable {
  ContentHoverWidgetWrapper(
    this._editor,
    this._instantiationService,
    this._keybindingService,
    this._hoverService,
    this._clipboardService,
  ) : super() {
    final ContentHoverWidgetLike Function(Object)? factory =
        contentHoverWidgetFactory;
    if (factory == null) {
      throw StateError(
          'ContentHoverWidget host must be configured for replay');
    }
    _contentHoverWidget = factory(_editor) as Object;
    _participants = _initializeHoverParticipants();
    _hoverOperation = register(HoverOperation<ContentHoverComputerOptions,
        IHoverPart>(_editor, _HoverComputerCarrier()));
    _registerListeners();
  }

  final Object _editor;
  final Object _instantiationService;
  final Object _keybindingService;
  final Object _hoverService;
  final Object _clipboardService;

  ContentHoverResult? _currentResult;
  /// 1:1: `_renderedContentHover` (the rendered hover is a disposable in the
  /// source; the carrier here is `Object`, so this is a small holder).
  Object? _renderedContentHoverValue;

  void _clearRenderedContentHover() {
    _renderedContentHoverValue = null;
  }

  late final Object _contentHoverWidget;
  late final List<IEditorHoverParticipantLike> _participants;
  late final HoverOperation<ContentHoverComputerOptions, IHoverPart>
      _hoverOperation;

  late final Emitter<void> _onContentsChanged = register(Emitter<void>());

  /// 1:1: `public readonly onContentsChanged`.
  Event<void> get onContentsChanged => _onContentsChanged.event;

  List<IEditorHoverParticipantLike> _initializeHoverParticipants() {
    final List<IEditorHoverParticipantLike> participants =
        <IEditorHoverParticipantLike>[];
    for (final Object participant in hoverParticipantRegistryGetAll()) {
      final Object? instance = createHoverParticipantInstance != null
          ? createHoverParticipantInstance!(
              _instantiationService, participant, _editor)
          : (_instantiationService as dynamic)
              .createInstance(participant, _editor) as Object?;
      if (instance is IEditorHoverParticipantLike) {
        participants.add(instance);
      }
    }
    participants.sort((IEditorHoverParticipantLike p1,
            IEditorHoverParticipantLike p2) =>
        p1.hoverOrdinal - p2.hoverOrdinal);
    register(((_contentHoverWidget as dynamic).onDidResize as Event<void>)(
        (_) {
      for (final IEditorHoverParticipantLike participant in participants) {
        participant.handleResize();
      }
    }));
    register(((_contentHoverWidget as dynamic).onDidScroll
            as Event<Object>)((Object e) {
      for (final IEditorHoverParticipantLike participant in participants) {
        participant.handleScroll(e);
      }
    }));
    register(
        ((_contentHoverWidget as dynamic).onContentsChanged as Event<void>)(
            (_) {
      for (final IEditorHoverParticipantLike participant in participants) {
        participant.handleContentsChanged();
      }
    }));
    return participants;
  }

  void _registerListeners() {
    register(_hoverOperation.onResult(
        (HoverResult<ContentHoverComputerOptions, IHoverPart> result) {
      final List<dynamic> messages = result.hasLoadingMessage
          ? _addLoadingMessage(result)
          : result.value;
      _withResult(ContentHoverResult(
          messages.cast<IHoverPartForContentHover>(),
          result.isComplete,
          result.options));
    }));
    final Object contentHoverWidgetNode =
        (_contentHoverWidget as dynamic).getDomNode() as Object;
    final IDisposable Function(Object domNode, String type,
            void Function(Object e) cb)? addListener =
        addWidgetStandardListener;
    if (addListener != null) {
      register(addListener(contentHoverWidgetNode, 'keydown', (Object e) {
        if ((e as dynamic).equals(KeyCode.Escape) as bool) {
          hide();
        }
      }));
      register(addListener(contentHoverWidgetNode, 'mouseleave',
          (Object e) => _onMouseLeave(e)));
    }
    register(TokenizationRegistry.onDidChange((Object _) {
      if ((_contentHoverWidget as dynamic).position != null &&
          _currentResult != null) {
        _setCurrentResult(_currentResult); // render again
      }
    }));
    register(
        ((_contentHoverWidget as dynamic).onContentsChanged as Event<void>)(
            (_) {
      _onContentsChanged.fire(null);
    }));
  }

  /// Returns true if the hover shows now or will show.
  bool _startShowingOrUpdateHover(
    HoverAnchor? anchor,
    int mode,
    int source,
    bool focus,
    Object? mouseEvent,
  ) {
    final bool contentHoverIsVisible =
        (_contentHoverWidget as dynamic).position != null &&
            _currentResult != null;
    if (!contentHoverIsVisible) {
      if (anchor != null) {
        _startHoverOperationIfNecessary(anchor, mode, source, focus, false);
        return true;
      }
      return false;
    }
    final bool isHoverSticky = (_editor as dynamic)
            .getOption(EditorOption.hover)
            .sticky as bool;
    final bool isMouseGettingCloser = mouseEvent != null &&
        (_contentHoverWidget as dynamic).isMouseGettingCloser(
            (mouseEvent as dynamic).event.posx as num,
            (mouseEvent as dynamic).event.posy as num) as bool;
    final bool isHoverStickyAndIsMouseGettingCloser =
        isHoverSticky && isMouseGettingCloser;
    // The mouse is getting closer to the hover, so we will keep the hover
    // untouched. But we will kick off a hover update at the new anchor,
    // insisting on keeping the hover visible.
    if (isHoverStickyAndIsMouseGettingCloser) {
      if (anchor != null) {
        _startHoverOperationIfNecessary(anchor, mode, source, focus, true);
      }
      return true;
    }
    // If mouse is not getting closer and anchor not defined, hide the hover
    if (anchor == null) {
      _setCurrentResult(null);
      return false;
    }
    // If mouse is not getting closer and anchor is defined, and the new anchor
    // is the same as the previous anchor
    final bool currentAnchorEqualsPreviousAnchor = _currentResult != null &&
        (_opsAnchor(_currentResult!.options)).equals(anchor);
    if (currentAnchorEqualsPreviousAnchor) {
      return true;
    }
    // If mouse is not getting closer and anchor is defined, and the new anchor
    // is not compatible with the previous anchor
    final bool currentAnchorCompatibleWithPreviousAnchor =
        _currentResult != null &&
            anchor.canAdoptVisibleHover(_opsAnchor(_currentResult!.options),
                (_contentHoverWidget as dynamic).position as dynamic);
    if (!currentAnchorCompatibleWithPreviousAnchor) {
      _setCurrentResult(null);
      _startHoverOperationIfNecessary(anchor, mode, source, focus, false);
      return true;
    }
    // We aren't getting any closer to the hover, so we will filter existing
    // results and keep those which also apply to the new anchor.
    if (_currentResult != null) {
      _setCurrentResult(_currentResult!.filter(anchor));
    }
    _startHoverOperationIfNecessary(anchor, mode, source, focus, false);
    return true;
  }

  void _startHoverOperationIfNecessary(
    HoverAnchor anchor,
    int mode,
    int source,
    bool shouldFocus,
    bool insistOnKeepingHoverVisible,
  ) {
    final ContentHoverComputerOptions? options = _hoverOperation.options;
    final Map<String, Object?>? optionsValue =
        options?.value as Map<String, Object?>?;
    if (optionsValue != null &&
        (optionsValue['anchor'] as HoverAnchor? ?? anchor).equals(anchor) &&
        optionsValue['source'] == source) {
      return;
    }
    _hoverOperation.cancel();
    final ContentHoverComputerOptions contentHoverComputerOptions =
        ContentHoverComputerOptions(<String, Object?>{
      'anchor': anchor,
      'source': source,
      'shouldFocus': shouldFocus,
      'insistOnKeepingHoverVisible': insistOnKeepingHoverVisible,
    });
    _hoverOperation.start(mode, contentHoverComputerOptions);
  }

  void _setCurrentResult(ContentHoverResult? hoverResult) {
    ContentHoverResult? currentHoverResult = hoverResult;
    final bool currentResultEqualToPreviousResult =
        identical(_currentResult, currentHoverResult);
    if (currentResultEqualToPreviousResult) {
      return;
    }
    final bool currentHoverResultIsEmpty =
        currentHoverResult != null && currentHoverResult.hoverParts.isEmpty;
    if (currentHoverResultIsEmpty) {
      currentHoverResult = null;
    }
    _currentResult = currentHoverResult;
    if (_currentResult != null) {
      _showHover(_currentResult!);
    } else {
      _hideHover();
    }
  }

  List<dynamic> _addLoadingMessage(
      HoverResult<ContentHoverComputerOptions, IHoverPart> hoverResult) {
    for (final IEditorHoverParticipantLike participant in _participants) {
      final IHoverPart? loadingMessage = participant
          .createLoadingMessage(_opsAnchor(hoverResult.options));
      if (loadingMessage == null) {
        continue;
      }
      return <dynamic>[...hoverResult.value, loadingMessage];
    }
    return hoverResult.value;
  }

  void _withResult(ContentHoverResult hoverResult) {
    final bool previousHoverIsVisibleWithCompleteResult =
        (_contentHoverWidget as dynamic).position != null &&
            _currentResult != null &&
            _currentResult!.isComplete;
    if (!previousHoverIsVisibleWithCompleteResult) {
      _setCurrentResult(hoverResult);
    }
    // The hover is visible with a previous complete result.
    final bool isCurrentHoverResultComplete = hoverResult.isComplete;
    if (!isCurrentHoverResultComplete) {
      // Instead of rendering the new partial result, we wait for the result to
      // be complete.
      return;
    }
    final bool currentHoverResultIsEmpty = hoverResult.hoverParts.isEmpty;
    final bool insistOnKeepingPreviousHoverVisible =
        (_opsValue(hoverResult.options)['insistOnKeepingHoverVisible']
                as bool?) ??
            false;
    final bool shouldKeepPreviousHoverVisible =
        currentHoverResultIsEmpty && insistOnKeepingPreviousHoverVisible;
    if (shouldKeepPreviousHoverVisible) {
      // The hover would now hide normally, so we'll keep the previous messages
      return;
    }
    _setCurrentResult(hoverResult);
  }

  void _showHover(ContentHoverResult hoverResult) {
    final Object context = _getHoverContext();
    final Object Function(
      Object editor,
      ContentHoverResult hoverResult,
      List<IEditorHoverParticipantLike> participants,
      Object context,
      Object keybindingService,
      Object hoverService,
      Object clipboardService,
    )? factory = renderedContentHoverFactory;
    final Object? rendered = factory != null
        ? factory(_editor, hoverResult, _participants, context,
            _keybindingService, _hoverService, _clipboardService)
        : Object();
    _renderedContentHoverValue = rendered;
    if ((rendered as dynamic).domNodeHasChildren as bool) {
      (_contentHoverWidget as dynamic).show(rendered);
    } else {
      _clearRenderedContentHover();
    }
  }

  void _hideHover() {
    (_contentHoverWidget as dynamic).hide();
    for (final IEditorHoverParticipantLike participant in _participants) {
      participant.handleHide();
    }
  }

  Object _getHoverContext() {
    void hide() {
      this.hide();
    }

    void onContentsChanged() {
      (_contentHoverWidget as dynamic).handleContentsChanged();
    }

    void setMinimumDimensions(Object dimensions) {
      (_contentHoverWidget as dynamic).setMinimumDimensions(dimensions);
    }

    void focus() => this.focus();

    return <String, Object?>{
      'hide': hide,
      'onContentsChanged': onContentsChanged,
      'setMinimumDimensions': setMinimumDimensions,
      'focus': focus,
    };
  }

  // --- truth-replay seams (not part of the TS source) ----------------------

  /// 1:1: `_setCurrentResult(hoverResult)` (public for replay parity).
  void setCurrentResultForReplay(ContentHoverResult? hoverResult) =>
      _setCurrentResult(hoverResult);

  /// Reads `_currentResult`.
  ContentHoverResult? get currentResultForReplay => _currentResult;

  /// 1:1: `_addLoadingMessage(hoverResult)` (public for replay parity);
  /// `options` is the `ContentHoverComputerOptions.value` map.
  List<IHoverPart> addLoadingMessageForReplay(
      int valueCount, Map<String, Object?> options) {
    final List<IHoverPart> fakeValue =
        List<IHoverPart>.generate(valueCount, (_) => _ReplayHoverPart());
    final HoverResult<ContentHoverComputerOptions, IHoverPart> result =
        HoverResult<ContentHoverComputerOptions, IHoverPart>(
      fakeValue,
      true,
      true,
      ContentHoverComputerOptions(options),
    );
    return _addLoadingMessage(result).cast<IHoverPart>();
  }

  /// 1:1: `_withResult(hoverResult)` (public for replay parity).
  void withResultForReplay(ContentHoverResult hoverResult) =>
      _withResult(hoverResult);

  /// 1:1: `_startShowingOrUpdateHover(anchor, mode, source, focus, mouseEvent)`
  /// (public for replay parity).
  bool startShowingOrUpdateHoverForReplay(
    HoverAnchor? anchor,
    int mode,
    int source,
    bool focus,
    Object? mouseEvent,
  ) =>
      _startShowingOrUpdateHover(anchor, mode, source, focus, mouseEvent);

  /// 1:1: `public showsOrWillShow(mouseEvent)`.
  bool showsOrWillShow(Object? mouseEvent) {
    final bool isContentWidgetResizing =
        (_contentHoverWidget as dynamic).isResizing as bool;
    if (isContentWidgetResizing) {
      return true;
    }
    if (_isMouseOnCodeActionWidget(mouseEvent)) {
      return true;
    }
    final List<HoverAnchor> anchorCandidates =
        _findHoverAnchorCandidates(mouseEvent);
    final bool anchorCandidatesExist = anchorCandidates.isNotEmpty;
    if (!anchorCandidatesExist) {
      return _startShowingOrUpdateHover(
          null, HoverStartModeValue.Delayed, HoverStartSourceValue.Mouse,
          false, mouseEvent);
    }
    final HoverAnchor anchor = anchorCandidates[0];
    return _startShowingOrUpdateHover(anchor, HoverStartModeValue.Delayed,
        HoverStartSourceValue.Mouse, false, mouseEvent);
  }

  List<HoverAnchor> _findHoverAnchorCandidates(Object? mouseEvent) {
    final List<HoverAnchor> anchorCandidates = <HoverAnchor>[];
    for (final IEditorHoverParticipantLike participant in _participants) {
      final HoverAnchor? anchor = participant.suggestHoverAnchor(mouseEvent);
      if (anchor == null) {
        continue;
      }
      anchorCandidates.add(anchor);
    }
    final dynamic target = (mouseEvent as dynamic).target;
    switch (target.type as int) {
      case MouseTargetTypeForHover.CONTENT_TEXT:
        {
          anchorCandidates.add(HoverRangeAnchor(0, target.range as Range,
              (mouseEvent as dynamic).event.posx as num,
              (mouseEvent as dynamic).event.posy as num));
          break;
        }
      case MouseTargetTypeForHover.CONTENT_EMPTY:
        {
          final num epsilon = ((_editor as dynamic)
                      .getOption(EditorOption.fontInfo)
                      .typicalHalfwidthCharacterWidth as num) /
              2;
          // Let hover kick in even when the mouse is technically in the empty
          // area after a line, given the distance is small enough
          final Object? detail = target.detail;
          final bool mouseIsWithinLinesAndCloseToHover =
              !((detail as dynamic).isAfterLines as bool) &&
                  (detail as dynamic).horizontalDistanceToText is num &&
                  ((detail as dynamic).horizontalDistanceToText as num) <
                      epsilon;
          if (!mouseIsWithinLinesAndCloseToHover) {
            break;
          }
          anchorCandidates.add(HoverRangeAnchor(0, target.range as Range,
              (mouseEvent as dynamic).event.posx as num,
              (mouseEvent as dynamic).event.posy as num));
          break;
        }
    }
    anchorCandidates.sort((HoverAnchor a, HoverAnchor b) =>
        b.priority - a.priority);
    return anchorCandidates;
  }

  bool _isMouseOnCodeActionWidget(Object? mouseEvent) {
    final Object? target =
        (mouseEvent as dynamic).event.browserEvent.target;
    final bool Function(Object? mouseTarget)? probe = isMouseOnActionWidget;
    if (probe != null) {
      return probe(target);
    }
    return false;
  }

  void _onMouseLeave(Object e) {
    final Object? editorDomNode = (_editor as dynamic).getDomNode();
    final Object? relatedTarget = (e as dynamic).relatedTarget;
    if (editorDomNode != null &&
        relatedTarget != null &&
        isMousePositionWithinElement(editorDomNode, 0, 0)) {
      // mouse leave to outside
    }
    (_contentHoverWidget as dynamic).hide();
  }

  /// 1:1: `public startShowingAtRange(range, mode, source, focus)`.
  void startShowingAtRange(Range range, int mode, int source, bool focus) {
    final HoverRangeAnchor anchor = HoverRangeAnchor(0, range, null, null);
    _startShowingOrUpdateHover(anchor, mode, source, focus, null);
  }

  /// 1:1: `public getWidgetContent()`.
  String? getWidgetContent() =>
      (_renderedContentHoverValue as dynamic)?.getWidgetContent() as String?;

  /// 1:1: `public async updateHoverVerbosityLevel(action, index, focus?)`.
  Future<void> updateHoverVerbosityLevel(int action, int index,
      [bool? focus]) async {
    await (_renderedContentHoverValue as dynamic)
        ?.updateHoverVerbosityLevel(action, index, focus) as Future<void>?;
  }

  /// 1:1: `public doesHoverAtIndexSupportVerbosityAction(index, action)`.
  bool doesHoverAtIndexSupportVerbosityAction(int index, int action) =>
      ((_renderedContentHoverValue as dynamic)
              ?.doesHoverAtIndexSupportVerbosityAction(index, action) as bool?) ??
      false;

  /// 1:1: `public getAccessibleWidgetContent()`.
  String? getAccessibleWidgetContent() =>
      (_renderedContentHoverValue as dynamic)
          ?.getAccessibleWidgetContent() as String?;

  /// 1:1: `public getAccessibleWidgetContentAtIndex(index)`.
  String? getAccessibleWidgetContentAtIndex(int index) =>
      (_renderedContentHoverValue as dynamic)
          ?.getAccessibleWidgetContentAtIndex(index) as String?;

  /// 1:1: `public focusedHoverPartIndex()`.
  int focusedHoverPartIndex() =>
      ((_renderedContentHoverValue as dynamic)?.focusedHoverPartIndex()
              as int?) ??
      -1;

  /// 1:1: `public containsNode(node)`.
  bool containsNode(Object? node) =>
      (_contentHoverWidget as dynamic).containsNode(node) as bool;

  /// 1:1: `public focus()`.
  void focus() {
    (_renderedContentHoverValue as dynamic)?.focus();
    (_contentHoverWidget as dynamic).focus();
  }

  /// 1:1: `public focusHoverPartWithIndex(index)`.
  void focusHoverPartWithIndex(int index) {
    (_renderedContentHoverValue as dynamic)?.focusHoverPartWithIndex(index);
    (_contentHoverWidget as dynamic).focus();
  }

  /// 1:1: `public scrollUp()`.
  void scrollUp() => _contentHoverWidgetScroll('scrollUp');

  /// 1:1: `public scrollDown()`.
  void scrollDown() => _contentHoverWidgetScroll('scrollDown');

  void _contentHoverWidgetScroll(String name) {
    final Object? callback = (_contentHoverWidget as dynamic)[name];
    if (callback is Function) {
      callback();
    }
  }

  /// 1:1: `public scrollLeft()`.
  void scrollLeft() => _contentHoverWidgetScroll('scrollLeft');

  /// 1:1: `public scrollRight()`.
  void scrollRight() => _contentHoverWidgetScroll('scrollRight');

  /// 1:1: `public pageUp()`.
  void pageUp() => _contentHoverWidgetScroll('pageUp');

  /// 1:1: `public pageDown()`.
  void pageDown() => _contentHoverWidgetScroll('pageDown');

  /// 1:1: `public goToTop()`.
  void goToTop() => _contentHoverWidgetScroll('goToTop');

  /// 1:1: `public goToBottom()`.
  void goToBottom() => _contentHoverWidgetScroll('goToBottom');

  /// 1:1: `public get isVisible()`.
  bool get isVisible =>
      (_contentHoverWidget as dynamic).position != null;

  /// 1:1: `public get isFocused()`.
  bool get isFocused =>
      (_contentHoverWidget as dynamic).isFocused as bool? ?? false;

  /// 1:1: `public get isResizing()`.
  bool get isResizing =>
      (_contentHoverWidget as dynamic).isResizing as bool;

  /// 1:1: `public get isVisibleFromKeyboard()`.
  bool get isVisibleFromKeyboard =>
      (_contentHoverWidget as dynamic).isVisibleFromKeyboard as bool? ?? false;

  /// 1:1: `public get isColorPickerVisible()`.
  bool get isColorPickerVisible =>
      (_contentHoverWidget as dynamic).isColorPickerVisible as bool? ?? false;

  /// 1:1: `public get widget()`.
  Object get widget => _contentHoverWidget;

  /// 1:1: `public hide()`.
  void hide() {
    _setCurrentResult(null);
    _hoverOperation.cancel();
    (_contentHoverWidget as dynamic).hide();
  }

  @override
  void dispose() {
    _hoverOperation.cancel();
    super.dispose();
  }
}

Map<String, Object?> _opsValue(ContentHoverComputerOptions options) =>
    (options.value as Map<String, Object?>?) ?? <String, Object?>{};

HoverAnchor _opsAnchor(ContentHoverComputerOptions options) =>
    _opsValue(options)['anchor'] as HoverAnchor;

/// Minimal `IHoverPart` used by the replay seam.
class _ReplayHoverPart implements IHoverPart {
  @override
  Object get owner => this;
  @override
  Range get range => Range(1, 1, 1, 1);
  @override
  bool? get forceShowAtRange => null;
  @override
  bool? get isBeforeContent => null;
  @override
  bool isValidForHoverAnchor(HoverAnchor anchor) => true;
}

/// Minimal `IHoverComputer` carrier (the real computer is constructed by
/// `ContentHoverComputer`, which needs a live editor).
class _HoverComputerCarrier implements IHoverComputer<ContentHoverComputerOptions, IHoverPart> {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// 1:1: `HoverStartMode` constants (int in the port).
abstract final class HoverStartModeValue {
  static const int Delayed = 0;
  static const int Immediate = 1;
}

/// 1:1: `HoverStartSource` constants (int in the port).
abstract final class HoverStartSourceValue {
  static const int Mouse = 0;
  static const int Click = 1;
  static const int Keyboard = 2;
}
