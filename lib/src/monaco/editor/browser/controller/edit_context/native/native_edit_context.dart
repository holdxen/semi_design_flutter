// Port of vscode/src/vs/editor/browser/controller/editContext/native/nativeEditContext.ts @bfbf12b (624 lines). Translated 1:1. Do not refactor.
//
// Adaptations (mechanical only; no refactoring of the algorithm):
//   - Browser DOM, `EditContext`, `FastDomNode`, focus tracker, screen reader
//     support, IME, clipboard, keyboard and input-latency surfaces are carried
//     as `dynamic` and reached through the injectable
//     [NativeEditContextPlatform] hooks; Dart has no browser bindings.
//   - Module-level registrations are lazy: the platform defaults resolve the
//     registry / IME / position-to-offset singletons only when first used, and
//     this file performs no top-level side effects.
//   - TS object literals are `Map<String, Object?>`; `DOMRect` is a dynamic
//     carrier created by [NativeEditContextPlatform.createDomRect].
//   - `AbstractEditContext`'s three Emitters are reproduced verbatim;
//     `register`/`dispose` come from the 1:1 `Disposable` port.
//   - `Position.delta(0, 1)` (JS positional) is `Position(lineNumber, column + 1)`.

import '../../../../../base/browser/browser.dart' show isFirefox;
import '../../../../../base/browser/dom.dart' as dom;
import '../../../../../base/browser/performance.dart' show inputLatency;
import '../../../../../base/browser/window.dart' show CodeWindow;
import '../../../../../base/browser/keyboard_event.dart'
    show KeyboardEvent, StandardKeyboardEvent;
import '../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../base/common/ime.dart' show IME;
import '../../../../../base/common/key_codes.dart' show KeyCode;
import '../../../../../base/common/lifecycle.dart' show IDisposable, Disposable;
import '../../../../../base/common/strings.dart'
    show isHighSurrogate, isLowSurrogate;
import '../../../../../platform/log/common/log.dart' show ILogServiceType;
import '../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show Range;
import '../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../common/core/selection.dart' show Selection;
import '../../../../common/core/text/position_to_offset.dart'
    show ensureDependenciesAreSet, PositionOffsetTransformer;
import '../../../../common/model.dart' show EndOfLinePreference;
import '../../../../../base/browser/fast_dom_node.dart' as fdn;
import '../../editContext/clipboard_utils.dart'
    show CopyOptions, createClipboardCopyEvent, createClipboardPasteEvent;
import '../../editContext/native/edit_context_factory.dart' show EditContext, EditContextWindow;
import '../../editContext/native/native_edit_context_registry.dart' show NativeEditContextRegistry;
import '../../editContext/native/native_edit_context_utils.dart'
    show FocusTracker, ITypeData, editContextAddDisposableListener;
import '../../editContext/native/screen_reader_support.dart'
    show ScreenReaderSupport, ScreenReaderSupportFastDomNode;

/// 1:1: `enum CompositionClassName`.
class CompositionClassName {
  static const String none = 'edit-context-composition-none';
  static const String secondary = 'edit-context-composition-secondary';
  static const String primary = 'edit-context-composition-primary';

  const CompositionClassName._();
}

/// 1:1: `interface ITextUpdateEvent`.
class ITextUpdateEvent {
  ITextUpdateEvent({
    required this.text,
    required this.selectionStart,
    required this.selectionEnd,
    required this.updateRangeStart,
    required this.updateRangeEnd,
  });

  final String text;
  final int selectionStart;
  final int selectionEnd;
  final int updateRangeStart;
  final int updateRangeEnd;
}

/// 1:1: the object returned by `_getNewEditContextState`.
class _EditContextState {
  _EditContextState({
    required this.text,
    required this.selectionStartOffset,
    required this.selectionEndOffset,
    required this.editContextPrimarySelection,
  });

  final String text;
  final int selectionStartOffset;
  final int selectionEndOffset;
  final Selection editContextPrimarySelection;
}

/// Injectable surface for the browser/DOM dependencies of [NativeEditContext].
///
/// The default implementations delegate to the 1:1 ported helpers; tests can
/// replace individual hooks to replay the TypeScript truth exactly.
class NativeEditContextPlatform {
  NativeEditContextPlatform({
    Object Function(String tag)? createElement,
    Object Function(Object node)? windowOf,
    int Function(Object window)? windowIdOf,
    Object Function(Object window)? createEditContext,
    void Function(Object node, Object editContext)? attachEditContext,
    Object Function(
            Object logService, Object node, void Function(bool) onFocusChange)?
        createFocusTracker,
    Object Function(Object instantiationService, Object domNode, Object context,
            Object viewController)?
        createScreenReaderSupport,
    IDisposable Function(
            Object node, String type, void Function(Object event) handler)?
        addDomListener,
    IDisposable Function(
            Object target, String type, void Function(Object event) handler)?
        addEditContextListener,
    IDisposable Function(String ownerID, Object context)? register,
    IDisposable Function(void Function() callback)? onImeChange,
    bool Function()? imeEnabled,
    bool Function()? firefox,
    void Function()? onSelectionChange,
    void Function()? onBeforeInput,
    void Function()? onInput,
    void Function()? onKeyUp,
    void Function()? onKeyDown,
    Object Function(Object event, bool isCut, Object context, Object logService,
            bool isFirefox)?
        createCopyEvent,
    Object Function(Object event)? createPasteEvent,
    Object Function(Object event)? createKeyboardEvent,
    int? keyCodeInComposition,
    bool Function(int charCode)? highSurrogate,
    bool Function(int charCode)? lowSurrogate,
    Object Function(num x, num y, num width, num height)? createDomRect,
    Object Function(String text)? createPositionOffsetTransformer,
    Object? Function(Object node)? shadowRootOf,
  })  : createElement = createElement ?? _defaultCreateElement,
        windowOf = windowOf ?? _defaultWindowOf,
        windowIdOf = windowIdOf ?? ((Object w) => dom.getWindowId(w as CodeWindow)),
        createEditContext = createEditContext ?? _defaultCreateEditContext,
        attachEditContext = attachEditContext ?? _defaultAttachEditContext,
        createFocusTracker = createFocusTracker ?? _defaultCreateFocusTracker,
        createScreenReaderSupport =
            createScreenReaderSupport ?? _defaultCreateScreenReaderSupport,
        addDomListener = addDomListener ?? _defaultAddDomListener,
        addEditContextListener =
            addEditContextListener ?? _defaultAddEditContextListener,
        register = register ?? _defaultRegister,
        onImeChange = onImeChange ?? _defaultOnImeChange,
        imeEnabled = imeEnabled ?? _defaultImeEnabled,
        firefox = firefox ?? _defaultFirefox,
        onSelectionChange = onSelectionChange ?? _defaultOnSelectionChange,
        onBeforeInput = onBeforeInput ?? _defaultOnBeforeInput,
        onInput = onInput ?? _defaultOnInput,
        onKeyUp = onKeyUp ?? _defaultOnKeyUp,
        onKeyDown = onKeyDown ?? _defaultOnKeyDown,
        createCopyEvent = createCopyEvent ?? _defaultCreateCopyEvent,
        createPasteEvent = createPasteEvent ?? _defaultCreatePasteEvent,
        createKeyboardEvent = createKeyboardEvent ?? _defaultCreateKeyboardEvent,
        keyCodeInComposition = keyCodeInComposition ?? KeyCode.KEY_IN_COMPOSITION,
        highSurrogate = highSurrogate ?? isHighSurrogate,
        lowSurrogate = lowSurrogate ?? isLowSurrogate,
        createDomRect = createDomRect ?? _defaultCreateDomRect,
        createPositionOffsetTransformer =
            createPositionOffsetTransformer ?? _defaultCreateTransformer,
        shadowRootOf = shadowRootOf ?? _defaultShadowRootOf;

  Object Function(String tag) createElement;
  Object Function(Object node) windowOf;
  int Function(Object window) windowIdOf;
  Object Function(Object window) createEditContext;
  void Function(Object node, Object editContext) attachEditContext;
  Object Function(Object logService, Object node,
      void Function(bool) onFocusChange) createFocusTracker;
  Object Function(Object instantiationService, Object domNode, Object context,
      Object viewController) createScreenReaderSupport;
  IDisposable Function(
      Object node, String type, void Function(Object event) handler) addDomListener;
  IDisposable Function(Object target, String type,
      void Function(Object event) handler) addEditContextListener;
  IDisposable Function(String ownerID, Object context) register;
  IDisposable Function(void Function() callback) onImeChange;
  bool Function() imeEnabled;
  bool Function() firefox;
  void Function() onSelectionChange;
  void Function() onBeforeInput;
  void Function() onInput;
  void Function() onKeyUp;
  void Function() onKeyDown;
  Object Function(Object event, bool isCut, Object context, Object logService,
      bool isFirefox) createCopyEvent;
  Object Function(Object event) createPasteEvent;
  Object Function(Object event) createKeyboardEvent;
  int keyCodeInComposition;
  bool Function(int charCode) highSurrogate;
  bool Function(int charCode) lowSurrogate;
  Object Function(num x, num y, num width, num height) createDomRect;
  Object Function(String text) createPositionOffsetTransformer;
  Object? Function(Object node) shadowRootOf;
}

Object? _defaultShadowRootOf(Object node) =>
    dom.getShadowRoot(node as dom.DomNode);

Object _defaultCreateElement(String tag) => dom.document.createElement(tag);

Object _defaultWindowOf(Object node) => dom.getWindow(node);

Object _defaultCreateEditContext(Object window) =>
    EditContext.create(window as EditContextWindow);

void _defaultAttachEditContext(Object node, Object editContext) {
  (node as dynamic).editContext = editContext;
}

Object _defaultCreateFocusTracker(Object logService, Object node,
        void Function(bool) onFocusChange) =>
    FocusTracker(logService as ILogServiceType, node as dom.DomElement,
        onFocusChange);

Object _defaultCreateScreenReaderSupport(Object instantiationService,
        Object domNode, Object context, Object viewController) =>
    ScreenReaderSupport(
      domNode as ScreenReaderSupportFastDomNode,
      context,
      viewController,
      (instantiationService as dynamic).keybindingService,
      (instantiationService as dynamic).accessibilityService,
    );

IDisposable _defaultAddDomListener(
        Object node, String type, void Function(Object event) handler) =>
    dom.addDisposableListener(
        node as dom.DomNode, type, handler as void Function(dom.DomEvent));

IDisposable _defaultAddEditContextListener(
        Object target, String type, void Function(Object event) handler) =>
    editContextAddDisposableListener(
        target as dom.DomNode, type, handler as void Function(dom.DomEvent));

IDisposable _defaultRegister(String ownerID, Object context) =>
    NativeEditContextRegistry.register(ownerID, context);

IDisposable _defaultOnImeChange(void Function() callback) =>
    IME.onDidChange((Object? _) => callback());

bool _defaultImeEnabled() => IME.enabled;

bool _defaultFirefox() => isFirefox;

void _defaultOnSelectionChange() => inputLatency.onSelectionChange();

void _defaultOnBeforeInput() => inputLatency.onBeforeInput();

void _defaultOnInput() => inputLatency.onInput();

void _defaultOnKeyUp() => inputLatency.onKeyUp();

void _defaultOnKeyDown() => inputLatency.onKeyDown();

Object _defaultCreateCopyEvent(Object event, bool isCut, Object context,
        Object logService, bool isFirefox) =>
    createClipboardCopyEvent(
        event as dynamic, isCut, context, logService, isFirefox);

Object _defaultCreatePasteEvent(Object event) =>
    createClipboardPasteEvent(event as dynamic);

Object _defaultCreateKeyboardEvent(Object event) =>
    StandardKeyboardEvent(event as KeyboardEvent);

Object _defaultCreateDomRect(num x, num y, num width, num height) =>
    dom.DomRect(
        left: x.toDouble(),
        top: y.toDouble(),
        width: width.toDouble(),
        height: height.toDouble());

Object _defaultCreateTransformer(String text) {
  // 1:1 module-init side effect, resolved lazily here (no top-level register).
  ensureDependenciesAreSet();
  return PositionOffsetTransformer(text);
}

/// Default platform. Hooks are resolved lazily by the constructors above.
final NativeEditContextPlatform nativeEditContextPlatform =
    NativeEditContextPlatform();

/// 1:1: `export class NativeEditContext extends AbstractEditContext`.
class NativeEditContext extends Disposable {
  NativeEditContext(
    String ownerID,
    dynamic context,
    dynamic overflowGuardContainer,
    this._viewController,
    this._visibleRangeProvider,
    Object instantiationService,
    this.logService, {
    NativeEditContextPlatform? platform,
  })  : _context = context,
        _platform = platform ?? nativeEditContextPlatform {
    // 1:1: AbstractEditContext / ViewPart constructor.
    register(_onWillCopy);
    register(_onWillCut);
    register(_onWillPaste);
    (_context as dynamic).addEventHandler(this);

    domNode = fdn.FastDomNode<fdn.DomElement>(
        _platform.createElement('div') as fdn.DomElement);
    domNode.setClassName('native-edit-context');
    _imeTextArea = fdn.FastDomNode<fdn.DomElement>(
        _platform.createElement('textarea') as fdn.DomElement);
    _imeTextArea.setClassName('ime-text-area');
    _imeTextArea.setAttribute('readonly', 'true');
    _imeTextArea.setAttribute('tabindex', '-1');
    _imeTextArea.setAttribute('aria-hidden', 'true');
    domNode.setAttribute('autocorrect', 'off');
    domNode.setAttribute('autocapitalize', 'off');
    domNode.setAttribute('autocomplete', 'off');
    domNode.setAttribute('spellcheck', 'false');

    _updateDomAttributes();

    (overflowGuardContainer as dynamic).appendChild(domNode);
    (overflowGuardContainer as dynamic).appendChild(_imeTextArea);
    _parent = (overflowGuardContainer as dynamic).domNode;

    _focusTracker = register(_platform.createFocusTracker(
        logService, domNode.domNode, (bool newFocusValue) {
      logService.trace(
          'NativeEditContext#handleFocusChange : ', <Object?>[newFocusValue]);
      (_screenReaderSupport as dynamic).handleFocusChange(newFocusValue);
      (_context as dynamic).viewModel.setHasFocus(newFocusValue);
    }) as IDisposable);

    final Object window = _platform.windowOf(domNode.domNode);
    _editContext = _platform.createEditContext(window);
    setEditContextOnDomNode();

    _screenReaderSupport = register(_platform.createScreenReaderSupport(
        instantiationService, domNode, _context, _viewController) as IDisposable);

    register(_platform.addDomListener(domNode.domNode, 'copy', (Object e) {
      logService.trace('NativeEditContext#copy');
      // Workaround for an Electron bug: execCommand('copy') does not always fire.
      CopyOptions.electronBugWorkaroundCopyEventHasFired = true;
      final Object copyEvent = _platform.createCopyEvent(
          e, false, _context, logService, _platform.firefox());
      _onWillCopy.fire(copyEvent);
      if ((copyEvent as dynamic).isHandled as bool) {
        return;
      }
      (copyEvent as dynamic).ensureClipboardGetsEditorData();
    }));
    register(_platform.addDomListener(domNode.domNode, 'cut', (Object e) {
      logService.trace('NativeEditContext#cut');
      final Object cutEvent = _platform.createCopyEvent(
          e, true, _context, logService, _platform.firefox());
      _onWillCut.fire(cutEvent);
      if ((cutEvent as dynamic).isHandled as bool) {
        return;
      }
      (_screenReaderSupport as dynamic).onWillCut();
      (cutEvent as dynamic).ensureClipboardGetsEditorData();
      logService.trace('NativeEditContext#cut (before viewController.cut)');
      (_viewController as dynamic).cut();
    }));
    register(_platform.addDomListener(
        domNode.domNode, 'selectionchange', (Object e) {
      _platform.onSelectionChange();
    }));

    register(_platform.addDomListener(
        domNode.domNode, 'keyup', (Object e) => _onKeyUp(e)));
    register(_platform.addDomListener(
        domNode.domNode, 'keydown', (Object e) => _onKeyDown(e)));
    register(_platform.addDomListener(
        _imeTextArea.domNode, 'keyup', (Object e) => _onKeyUp(e)));
    register(_platform.addDomListener(
        _imeTextArea.domNode, 'keydown', (Object e) => _onKeyDown(e)));
    register(_platform.addDomListener(
        domNode.domNode, 'beforeinput', (Object e) {
      _platform.onBeforeInput();
      final String inputType = (e as dynamic).inputType as String;
      if (inputType == 'insertParagraph' || inputType == 'insertLineBreak') {
        _onType(_viewController,
            ITypeData(text: '\n', replacePrevCharCnt: 0, replaceNextCharCnt: 0, positionDelta: 0));
      }
    }));
    register(_platform.addDomListener(domNode.domNode, 'paste', (Object e) {
      logService.trace('NativeEditContext#paste');
      final Object pasteEvent = _platform.createPasteEvent(e);
      _onWillPaste.fire(pasteEvent);
      if ((pasteEvent as dynamic).isHandled as bool) {
        (e as dynamic).preventDefault();
        return;
      }
      (e as dynamic).preventDefault();
      final Object? clipboardData = (e as dynamic).clipboardData;
      if (clipboardData == null) {
        return;
      }
      logService.trace('NativeEditContext#paste with id : ',
          <Object?>[(pasteEvent as dynamic).metadata?.id,
                   (pasteEvent as dynamic).text.length]);
      final String text = (pasteEvent as dynamic).text as String;
      if (text.isEmpty) {
        return;
      }
      bool isBlock = false;
      bool pasteOnNewLine = false;
      List<String>? multicursorText;
      String? mode;
      final Object? metadata = (pasteEvent as dynamic).metadata;
      if (metadata != null) {
        final bool emptySelectionClipboard = (_options() as dynamic).get(
                EditorOption.emptySelectionClipboard) as bool? ??
            false;
        isBlock = (metadata as dynamic).isBlock == true;
        pasteOnNewLine = emptySelectionClipboard &&
            (metadata as dynamic).isFromEmptySelection == true;
        final Object? multi = (metadata as dynamic).multicursorText;
        multicursorText = multi == null ? null : (multi as List<String>);
        mode = (metadata as dynamic).mode as String?;
      }
      logService.trace('NativeEditContext#paste (before viewController.paste)');
      (_viewController as dynamic).paste(
          text, pasteOnNewLine, multicursorText, mode, isBlock);
    }));

    // Edit context events.
    register(_platform.addEditContextListener(
        _editContext, 'textformatupdate', (Object e) => _handleTextFormatUpdate(e)));
    register(_platform.addEditContextListener(
        _editContext, 'characterboundsupdate', (Object e) => _updateCharacterBounds(e)));
    String? highSurrogateCharacter;
    register(_platform.addEditContextListener(_editContext, 'textupdate', (Object e) {
      _platform.onInput();
      final String text = (e as dynamic).text as String;
      if (text.length == 1) {
        final int charCode = text.codeUnitAt(0);
        if (_platform.highSurrogate(charCode)) {
          highSurrogateCharacter = text;
          return;
        }
        if (_platform.lowSurrogate(charCode) && highSurrogateCharacter != null) {
          final ITextUpdateEvent textUpdateEvent = ITextUpdateEvent(
            text: highSurrogateCharacter! + text,
            selectionEnd: (e as dynamic).selectionEnd as int,
            selectionStart: (e as dynamic).selectionStart as int,
            updateRangeStart: ((e as dynamic).updateRangeStart as int) - 1,
            updateRangeEnd: ((e as dynamic).updateRangeEnd as int) - 1,
          );
          highSurrogateCharacter = null;
          _emitTypeEvent(_viewController, textUpdateEvent);
          return;
        }
      }
      _emitTypeEvent(
        _viewController,
        ITextUpdateEvent(
          text: text,
          selectionEnd: (e as dynamic).selectionEnd as int,
          selectionStart: (e as dynamic).selectionStart as int,
          updateRangeStart: (e as dynamic).updateRangeStart as int,
          updateRangeEnd: (e as dynamic).updateRangeEnd as int,
        ),
      );
    }));
    register(_platform.addEditContextListener(
        _editContext, 'compositionstart', (Object e) {
      _updateEditContext();
      (_viewController as dynamic).compositionStart();
      (_context as dynamic).viewModel.onCompositionStart();
    }));
    register(_platform.addEditContextListener(
        _editContext, 'compositionend', (Object e) {
      _updateEditContext();
      (_viewController as dynamic).compositionEnd();
      (_context as dynamic).viewModel.onCompositionEnd();
    }));

    bool reenableTracking = false;
    register(_platform.addDomListener(
        _imeTextArea.domNode, 'blur', (Object e) {
      final Object? relatedTarget = (e as dynamic).relatedTarget;
      if (reenableTracking &&
          relatedTarget != null &&
          !identical(relatedTarget, domNode.domNode)) {
        reenableTracking = false;
        (_focusTracker as dynamic).resume();
      }
    }));
    register(_platform.onImeChange(() {
      if (_platform.imeEnabled() && reenableTracking) {
        reenableTracking = false;
        (_focusTracker as dynamic).resume();
        final Object? shadowRoot = _platform.shadowRootOf(_imeTextArea.domNode);
        final Object? activeElement = shadowRoot != null
            ? (shadowRoot as dynamic).activeElement
            : (_imeTextArea.domNode as dynamic).ownerDocument?.activeElement;
        if (identical(activeElement, _imeTextArea.domNode)) {
          domNode.focus();
        }
      }
      if (!_platform.imeEnabled() && isFocused()) {
        (_focusTracker as dynamic).pause();
        _imeTextArea.focus();
        reenableTracking = true;
      }
    }));

    register(_platform.register(ownerID, this));
    register((((_context as dynamic).viewModel.model as dynamic)
        .onDidChangeContent((Object e) {
      bool doChange = false;
      for (final Object change in (e as dynamic).changes as List<Object>) {
        final Object range = (change as dynamic).range;
        if ((range as dynamic).startLineNumber <=
                _editContextPrimarySelection.endLineNumber &&
            (range as dynamic).endLineNumber >=
                _editContextPrimarySelection.startLineNumber) {
          doChange = true;
          break;
        }
      }
      if (doChange) {
        _updateEditContext();
      }
    })) as IDisposable);
  }

  final dynamic _context;
  final NativeEditContextPlatform _platform;
  final Object _viewController;
  final Object _visibleRangeProvider;
  final ILogServiceType logService;

  /// 1:1: `public readonly domNode: FastDomNode<HTMLDivElement>`.
  late final fdn.FastDomNode<fdn.DomElement> domNode;
  late final fdn.FastDomNode<fdn.DomElement> _imeTextArea;
  dynamic _editContext;
  dynamic _screenReaderSupport;
  dynamic _parent;
  dynamic _parentBounds;
  dynamic _focusTracker;
  dynamic _linesVisibleRanges;

  OffsetRange _previousEditContextSelection = OffsetRange(0, 0);
  String _previousEditContextText = '';
  Selection _editContextPrimarySelection = Selection(1, 1, 1, 1);
  List<String> _decorations = <String>[];
  Selection _primarySelection = Selection(1, 1, 1, 1);
  int _targetWindowId = -1;
  num _scrollTop = 0;
  num _scrollLeft = 0;

  // 1:1: AbstractEditContext's three Emitters.
  final Emitter<Object> _onWillCopy = Emitter<Object>();
  late final Event<Object> onWillCopy = _onWillCopy.event;
  final Emitter<Object> _onWillCut = Emitter<Object>();
  late final Event<Object> onWillCut = _onWillCut.event;
  final Emitter<Object> _onWillPaste = Emitter<Object>();
  late final Event<Object> onWillPaste = _onWillPaste.event;

  Object _options() => (_context as dynamic).configuration.options as Object;

  /// Observability of the source fields [num scroll] mirrored for replay.
  num get scrollLeft => _scrollLeft;
  num get scrollTop => _scrollTop;

  @override
  void dispose() {
    // Force blue the dom node so one can write in a pane with no native
    // edit context after disposal.
    (domNode.domNode as dynamic).editContext = null;
    (domNode.domNode as dynamic).blur();
    (domNode.domNode as dynamic).remove();
    (_imeTextArea.domNode as dynamic).remove();
    super.dispose();
  }

  /// 1:1: `public setAriaOptions(options)`.
  void setAriaOptions(Object options) {
    (_screenReaderSupport as dynamic).setAriaOptions(options);
  }

  /// 1:1: `public getLastRenderData(): Position | null`.
  Position? getLastRenderData() => _primarySelection.getPosition();

  void onBeforeRender(Object viewportData) {
    _parentBounds = (_parent as dynamic).getBoundingClientRect();
  }

  void prepareRender(Object ctx) {
    (_screenReaderSupport as dynamic).prepareRender(ctx);
    _updateSelectionAndControlBoundsData(ctx);
  }

  void render(Object ctx) {
    (_screenReaderSupport as dynamic).render(ctx);
    _updateSelectionAndControlBounds();
  }

  bool onCursorStateChanged(Object e) {
    final List<Object?> selections =
        (e as dynamic).modelSelections as List<Object?>;
    _primarySelection = selections.isNotEmpty
        ? selections[0] as Selection
        : Selection(1, 1, 1, 1);
    (_screenReaderSupport as dynamic).onCursorStateChanged(e);
    _updateEditContext();
    return true;
  }

  bool onConfigurationChanged(Object e) {
    (_screenReaderSupport as dynamic).onConfigurationChanged(e);
    _updateDomAttributes();
    return true;
  }

  bool onDecorationsChanged(Object e) => true;

  bool onFlushed(Object e) => true;

  bool onLinesChanged(Object e) => true;

  bool onLinesDeleted(Object e) => true;

  bool onLinesInserted(Object e) => true;

  bool onScrollChanged(Object e) {
    _scrollLeft = (e as dynamic).scrollLeft as num;
    _scrollTop = (e as dynamic).scrollTop as num;
    return true;
  }

  bool onZonesChanged(Object e) => true;

  void handleWillPaste() {
    logService.trace('NativeEditContext#handleWillPaste');
    _prepareScreenReaderForPaste();
  }

  void _prepareScreenReaderForPaste() {
    (_screenReaderSupport as dynamic).onWillPaste();
  }

  void handleWillCopy() {
    logService.trace('NativeEditContext#handleWillCopy');
    logService.trace('NativeEditContext#isFocused : ',
        <Object?>[identical(domNode.domNode, dom.getActiveElement())]);
  }

  void writeScreenReaderContent() {
    (_screenReaderSupport as dynamic).writeScreenReaderContent();
  }

  bool isFocused() => (_focusTracker as dynamic).isFocused as bool;

  void focus() {
    (_focusTracker as dynamic).focus();
    refreshFocusState();
  }

  void refreshFocusState() {
    (_focusTracker as dynamic).refreshFocusState();
  }

  // Workaround for https://github.com/microsoft/vscode/issues/229825.
  void setEditContextOnDomNode() {
    final Object targetWindow = _platform.windowOf(domNode.domNode);
    final int targetWindowId = _platform.windowIdOf(targetWindow);
    if (_targetWindowId != targetWindowId) {
      _platform.attachEditContext(domNode.domNode, _editContext);
      _targetWindowId = targetWindowId;
    }
  }

  // --- Private methods ---

  void _onKeyUp(Object e) {
    _platform.onKeyUp();
    (_viewController as dynamic)
        .emitKeyUp(_platform.createKeyboardEvent(e));
  }

  void _onKeyDown(Object e) {
    _platform.onKeyDown();
    final Object standardKeyboardEvent = _platform.createKeyboardEvent(e);
    if ((standardKeyboardEvent as dynamic).keyCode ==
        _platform.keyCodeInComposition) {
      (standardKeyboardEvent as dynamic).stopPropagation();
    }
    (_viewController as dynamic).emitKeyDown(standardKeyboardEvent);
  }

  void _updateDomAttributes() {
    final Object options = _options();
    domNode.setAttribute('tabindex',
        '${(options as dynamic).get(EditorOption.tabIndex)}');
  }

  void _updateEditContext() {
    final _EditContextState? editContextState = _getNewEditContextState();
    if (editContextState == null) {
      return;
    }
    final String newText = editContextState.text.isEmpty ? ' ' : editContextState.text;
    if (newText != _previousEditContextText) {
      (_editContext as dynamic).updateText(
          0, _previousEditContextText.length, newText);
      _previousEditContextText = newText;
    }
    if (editContextState.selectionStartOffset !=
            _previousEditContextSelection.start ||
        editContextState.selectionEndOffset !=
            _previousEditContextSelection.endExclusive) {
      (_editContext as dynamic).updateSelection(
          editContextState.selectionStartOffset,
          editContextState.selectionEndOffset);
    }
    _editContextPrimarySelection = editContextState.editContextPrimarySelection;
    _previousEditContextSelection = OffsetRange(
        editContextState.selectionStartOffset,
        editContextState.selectionEndOffset);
  }

  void _emitTypeEvent(Object viewController, ITextUpdateEvent e) {
    if (_editContext == null) {
      return;
    }
    final int selectionEndOffset = _previousEditContextSelection.endExclusive;
    final int selectionStartOffset = _previousEditContextSelection.start;
    _previousEditContextSelection = OffsetRange(e.selectionStart, e.selectionEnd);

    int replaceNextCharCnt = 0;
    int replacePrevCharCnt = 0;
    if (e.updateRangeEnd > selectionEndOffset) {
      replaceNextCharCnt = e.updateRangeEnd - selectionEndOffset;
    }
    if (e.updateRangeStart < selectionStartOffset) {
      replacePrevCharCnt = selectionStartOffset - e.updateRangeStart;
    }
    final String editContextText = (_editContext as dynamic).text as String;
    String text = '';
    if (selectionStartOffset < e.updateRangeStart) {
      text += _jsSubstring(editContextText, selectionStartOffset, e.updateRangeStart);
    }
    text += e.text;
    if (selectionEndOffset > e.updateRangeEnd) {
      text += _jsSubstring(editContextText, e.updateRangeEnd, selectionEndOffset);
    }
    int positionDelta = 0;
    if (e.selectionStart == e.selectionEnd &&
        selectionStartOffset == selectionEndOffset) {
      positionDelta = e.selectionStart - (e.updateRangeStart + e.text.length);
    }
    _onType(
      viewController,
      ITypeData(
        text: text,
        replacePrevCharCnt: replacePrevCharCnt,
        replaceNextCharCnt: replaceNextCharCnt,
        positionDelta: positionDelta,
      ),
    );
  }

// JS String.substring clamps the range to the string and swaps reversed args.
String _jsSubstring(String text, int start, int end) {
  final int len = text.length;
  int a = start < 0 ? 0 : (start > len ? len : start);
  int b = end < 0 ? 0 : (end > len ? len : end);
  if (a > b) {
    final int tmp = a;
    a = b;
    b = tmp;
  }
  return text.substring(a, b);
}

  void _onType(Object viewController, ITypeData typeInput) {
    if (typeInput.replacePrevCharCnt != 0 ||
        typeInput.replaceNextCharCnt != 0 ||
        typeInput.positionDelta != 0) {
      (viewController as dynamic).compositionType(
          typeInput.text,
          typeInput.replacePrevCharCnt,
          typeInput.replaceNextCharCnt,
          typeInput.positionDelta);
    } else {
      (viewController as dynamic).type(typeInput.text);
    }
  }

  _EditContextState? _getNewEditContextState() {
    final Selection editContextPrimarySelection = _primarySelection;
    final Object model = (_context as dynamic).viewModel.model as Object;
    if (!((model as dynamic).isValidRange(editContextPrimarySelection) as bool)) {
      return null;
    }
    final int primarySelectionStartLine =
        editContextPrimarySelection.startLineNumber;
    final int primarySelectionEndLine =
        editContextPrimarySelection.endLineNumber;
    final int endColumnOfEndLineNumber =
        (model as dynamic).getLineMaxColumn(primarySelectionEndLine) as int;
    final Range rangeOfText = Range(primarySelectionStartLine, 1,
        primarySelectionEndLine, endColumnOfEndLineNumber);
    final String text = (model as dynamic).getValueInRange(
        rangeOfText, EndOfLinePreference.TextDefined) as String;
    final int selectionStartOffset =
        editContextPrimarySelection.startColumn - 1;
    final int selectionEndOffset =
        text.length + editContextPrimarySelection.endColumn -
            endColumnOfEndLineNumber;
    return _EditContextState(
      text: text,
      selectionStartOffset: selectionStartOffset,
      selectionEndOffset: selectionEndOffset,
      editContextPrimarySelection: editContextPrimarySelection,
    );
  }

  Position _editContextStartPosition() =>
      Position(_editContextPrimarySelection.startLineNumber, 1);

  void _handleTextFormatUpdate(Object e) {
    if (_editContext == null) {
      return;
    }
    final List<Object?> formats =
        ((e as dynamic).getTextFormats() as List).cast<Object?>();
    final Position editContextStartPosition = _editContextStartPosition();
    final List<Object?> decorations = <Object?>[];
    for (final Object? f in formats) {
      final Object textModel = (_context as dynamic).viewModel.model as Object;
      final int offsetOfEditContextText =
          (textModel as dynamic).getOffsetAt(editContextStartPosition) as int;
      final Object startPositionOfDecoration = (textModel as dynamic)
          .getPositionAt(offsetOfEditContextText + (f as dynamic).rangeStart);
      final Object endPositionOfDecoration = (textModel as dynamic)
          .getPositionAt(offsetOfEditContextText + (f as dynamic).rangeEnd);
      final Range decorationRange = Range.fromPositions(
          startPositionOfDecoration as Position, end: endPositionOfDecoration as Position);
      final String thickness =
          ((f as dynamic).underlineThickness as String).toLowerCase();
      String decorationClassName = CompositionClassName.none;
      switch (thickness) {
        case 'thin':
          decorationClassName = CompositionClassName.secondary;
          break;
        case 'thick':
          decorationClassName = CompositionClassName.primary;
          break;
      }
      decorations.add(<String, Object?>{
        'range': decorationRange,
        'options': <String, Object?>{
          'description': 'textFormatDecoration',
          'inlineClassName': decorationClassName,
        },
      });
    }
    _decorations = ((_context as dynamic).viewModel.model as dynamic)
        .deltaDecorations(_decorations, decorations).cast<String>();
  }

  void _updateSelectionAndControlBoundsData(Object ctx) {
    final Object viewSelection = (_context as dynamic)
        .viewModel.coordinatesConverter
        .convertModelRangeToViewRange(_primarySelection);
    if (_primarySelection.isEmpty()) {
      _linesVisibleRanges =
          (ctx as dynamic).visibleRangeForPosition((viewSelection as dynamic).getStartPosition());
    } else {
      _linesVisibleRanges = null;
    }
  }

  void _updateSelectionAndControlBounds() {
    final Object options = _options();
    final num contentLeft =
        ((options as dynamic).get(EditorOption.layoutInfo) as dynamic).contentLeft as num;

    final Object viewSelection = (_context as dynamic)
        .viewModel.coordinatesConverter
        .convertModelRangeToViewRange(_primarySelection);
    final num verticalOffsetStart = (_context as dynamic)
        .viewLayout
        .getVerticalOffsetForLineNumber((viewSelection as dynamic).startLineNumber) as num;
    final num verticalOffsetEnd = (_context as dynamic)
        .viewLayout
        .getVerticalOffsetAfterLineNumber((viewSelection as dynamic).endLineNumber) as num;

    // !!! Make sure this doesn't force an extra layout by using the cached
    // parent bounds read in onBeforeRender.
    final dynamic parentBounds = _parentBounds;
    final num top = parentBounds.top + verticalOffsetStart - _scrollTop;
    final num height = verticalOffsetEnd - verticalOffsetStart;
    num left = parentBounds.left + contentLeft - _scrollLeft;
    late final num width;

    if (_primarySelection.isEmpty()) {
      if (_linesVisibleRanges != null) {
        left += (_linesVisibleRanges as dynamic).left as num;
      }
      width = 0;
    } else {
      width = parentBounds.width - contentLeft;
    }

    final Object selectionBounds =
        _platform.createDomRect(left, top, width, height);
    (_editContext as dynamic).updateSelectionBounds(selectionBounds);
    (_editContext as dynamic).updateControlBounds(selectionBounds);
  }

  void _updateCharacterBounds(Object e) {
    final Object options = _options();
    final num typicalHalfWidthCharacterWidth = ((options as dynamic)
            .get(EditorOption.fontInfo) as dynamic)
        .typicalHalfwidthCharacterWidth as num;
    final num contentLeft =
        ((options as dynamic).get(EditorOption.layoutInfo) as dynamic).contentLeft as num;
    final dynamic parentBounds = _parentBounds;

    final List<Object> characterBounds = <Object>[];
    final Object offsetTransformer = _platform
        .createPositionOffsetTransformer((_editContext as dynamic).text as String);
    final int rangeEnd = (e as dynamic).rangeEnd as int;
    for (int offset = (e as dynamic).rangeStart as int;
        offset < rangeEnd;
        offset++) {
      final Object editContextStartPosition =
          (offsetTransformer as dynamic).getPosition(offset);
      final int textStartLineOffsetWithinEditor =
          _editContextPrimarySelection.startLineNumber - 1;
      final Position characterStartPosition = Position(
          textStartLineOffsetWithinEditor +
              (editContextStartPosition as dynamic).lineNumber as int,
          (editContextStartPosition as dynamic).column as int);
      // 1:1: characterStartPosition.delta(0, 1).
      final Position characterEndPosition = Position(
          characterStartPosition.lineNumber, characterStartPosition.column + 1);
      final Range characterModelRange =
          Range.fromPositions(characterStartPosition, end: characterEndPosition);
      final Object characterViewRange = (_context as dynamic)
          .viewModel.coordinatesConverter
          .convertModelRangeToViewRange(characterModelRange);
      final List<Object?> characterLinesVisibleRanges =
          ((_visibleRangeProvider as dynamic).linesVisibleRangesForRange(
                      characterViewRange, true) as List?)?.cast<Object?>() ??
              <Object?>[];
      final int lineNumber = (characterViewRange as dynamic).startLineNumber as int;
      final num characterVerticalOffset = (_context as dynamic)
          .viewLayout
          .getVerticalOffsetForLineNumber(lineNumber) as num;
      final num top = parentBounds.top + characterVerticalOffset - _scrollTop;

      num left = 0;
      num width = typicalHalfWidthCharacterWidth;
      if (characterLinesVisibleRanges.isNotEmpty) {
        for (final Object? visibleRange
            in ((characterLinesVisibleRanges[0] as dynamic).ranges as List)) {
          left = (visibleRange as dynamic).left as num;
          width = (visibleRange as dynamic).width as num;
          break;
        }
      }
      final num lineHeight = (_context as dynamic)
          .viewLayout
          .getLineHeightForLineNumber(lineNumber) as num;
      characterBounds.add(_platform.createDomRect(
          parentBounds.left + contentLeft + left - _scrollLeft,
          top,
          width,
          lineHeight));
    }
    (_editContext as dynamic)
        .updateCharacterBounds((e as dynamic).rangeStart, characterBounds);
  }
}
