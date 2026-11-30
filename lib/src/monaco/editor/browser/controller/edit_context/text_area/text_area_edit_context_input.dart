// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/controller/editContext/textArea/
// textAreaEditContextInput.ts @bfbf12b (796 lines). Translated 1:1.
//
// Adaptations:
//   - DOM objects are opaque carriers read via `as dynamic`.
//   - Erased interfaces are local structural contracts.
//   - Services are `Object` and read via `as dynamic`.
// ---------------------------------------------------------------------------

import '../../../../../base/browser/browser.dart' as browser;
import '../../../../../base/browser/dom.dart' as dom;
import '../../../../../base/browser/event.dart' show DomEmitter;
import '../../../../../base/browser/keyboard_event.dart'
    show IKeyboardEvent, StandardKeyboardEvent;
import '../../../../../base/browser/performance.dart' show inputLatency;
import '../../../../../base/common/async.dart' show RunOnceScheduler;
import '../../../../../base/common/event.dart'
    show Emitter, Event, eventRunAndSubscribe;
import '../../../../../base/common/key_codes.dart' show KeyCode;
import '../../../../../base/common/lifecycle.dart'
    show Disposable, IDisposable, MutableDisposable;
import '../../../../../base/common/platform.dart' show OperatingSystem;
import '../../../../../base/common/strings.dart' as strings;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/selection.dart' show Selection;
import '../../../../common/viewModel/view_context.dart' show ViewContext;
import '../../editContext/clipboard_utils.dart'
    show
        ClipboardStoredMetadata,
        CopyOptions,
        IClipboardCopyEvent,
        IClipboardPasteEvent,
        InMemoryClipboardMetadataManager,
        createClipboardCopyEvent,
        createClipboardPasteEvent;
import '../../editContext/textArea/text_area_edit_context_state.dart'
    show ITextAreaWrapper, ITypeData, TextAreaState, debugComposition;

/// 1:1: `namespace TextAreaSyntethicEvents`
class TextAreaSyntethicEvents {
  static const String Tap = '-monaco-textarea-synthetic-tap';
}

/// 1:1: `interface ICompositionData`
class ICompositionData {
  ICompositionData({required this.data});
  final String data;
}

/// 1:1: `interface IPasteData`
class IPasteData {
  IPasteData({required this.text, required this.metadata});
  final String text;
  final ClipboardStoredMetadata? metadata;
}

/// 1:1: `interface ITextAreaInputHost`
abstract class ITextAreaInputHost {
  ViewContext get context;
  TextAreaState getScreenReaderContent();
  Position deduceModelPosition(
      Position viewAnchorPosition, int deltaOffset, int lineFeedCnt);
}

/// 1:1: `interface ICompositionStartEvent`
class ICompositionStartEvent {
  ICompositionStartEvent({required this.data});
  final String data;
}

/// 1:1: `interface ICompleteTextAreaWrapper`
abstract class ICompleteTextAreaWrapper implements ITextAreaWrapper {
  Event<Object> get onKeyDown;
  Event<Object> get onKeyPress;
  Event<Object> get onKeyUp;
  Event<Object> get onCompositionStart;
  Event<Object> get onCompositionUpdate;
  Event<Object> get onCompositionEnd;
  Event<Object> get onBeforeInput;
  Event<Object> get onInput;
  Event<Object> get onCut;
  Event<Object> get onCopy;
  Event<Object> get onPaste;
  Event<Object> get onFocus;
  Event<Object> get onBlur;
  Event<void> get onSyntheticTap;
  Object get ownerDocument;
  void setIgnoreSelectionChangeTime(String reason);
  int getIgnoreSelectionChangeTime();
  void resetSelectionChangeTime();
  bool hasFocus();
}

/// 1:1: `interface IBrowser`
class IBrowser {
  IBrowser({
    required this.isAndroid,
    required this.isFirefox,
    required this.isChrome,
    required this.isSafari,
  });

  final bool isAndroid;
  final bool isFirefox;
  final bool isChrome;
  final bool isSafari;
}

/// 1:1: `class CompositionContext`
class CompositionContext {
  CompositionContext() : _lastTypeTextLength = 0;

  int _lastTypeTextLength;

  ITypeData handleCompositionUpdate(String? text) {
    text = text ?? '';
    final ITypeData typeInput = ITypeData(
      text: text,
      replacePrevCharCnt: _lastTypeTextLength,
      replaceNextCharCnt: 0,
      positionDelta: 0,
    );
    _lastTypeTextLength = text.length;
    return typeInput;
  }
}

/// 1:1: `export class TextAreaInput`
class TextAreaInput extends Disposable {
  TextAreaInput(
    this._host,
    this._textArea,
    this._OS,
    this._browser,
    Object accessibilityService,
    Object logService,
  ) : super() {
    _onFocus = register(Emitter<void>());
    onFocus = _onFocus.event;
    _onBlur = register(Emitter<void>());
    onBlur = _onBlur.event;
    _onKeyDown = register(Emitter<IKeyboardEvent>());
    onKeyDown = _onKeyDown.event;
    _onKeyUp = register(Emitter<IKeyboardEvent>());
    onKeyUp = _onKeyUp.event;
    _onCut = register(Emitter<void>());
    onCut = _onCut.event;
    _onPaste = register(Emitter<IPasteData>());
    onPaste = _onPaste.event;
    _onWillCopy = register(Emitter<IClipboardCopyEvent>());
    onWillCopy = _onWillCopy.event;
    _onWillCut = register(Emitter<IClipboardCopyEvent>());
    onWillCut = _onWillCut.event;
    _onWillPaste = register(Emitter<IClipboardPasteEvent>());
    onWillPaste = _onWillPaste.event;
    _onType = register(Emitter<ITypeData>());
    onType = _onType.event;
    _onCompositionStart = register(Emitter<ICompositionStartEvent>());
    onCompositionStart = _onCompositionStart.event;
    _onCompositionUpdate = register(Emitter<ICompositionData>());
    onCompositionUpdate = _onCompositionUpdate.event;
    _onCompositionEnd = register(Emitter<void>());
    onCompositionEnd = _onCompositionEnd.event;
    _onSelectionChangeRequest = register(Emitter<Selection>());
    onSelectionChangeRequest = _onSelectionChangeRequest.event;

    _asyncTriggerCut =
        register(RunOnceScheduler(() => _onCut.fire(null), 0));
    _asyncFocusGainWriteScreenReaderContent =
        register(MutableDisposable<RunOnceScheduler>());
    _textAreaState = TextAreaState.EMPTY;
    _selectionChangeListener = null;
    _accessibilityService = accessibilityService;
    _logService = logService;
    if ((_accessibilityService as dynamic).isScreenReaderOptimized() as bool) {
      writeNativeTextAreaContent('ctor');
    }
    register(eventRunAndSubscribe<Object>(
        (_accessibilityService as dynamic).onDidChangeScreenReaderOptimized as Event<Object>,
        (Object? _) {
      if ((_accessibilityService as dynamic).isScreenReaderOptimized() as bool &&
          _asyncFocusGainWriteScreenReaderContent.value == null) {
        // Don't use register() here - the MutableDisposable handles cleanup.
        _asyncFocusGainWriteScreenReaderContent.value = RunOnceScheduler(
            () => writeNativeTextAreaContent('asyncFocusGain'), 0);
      } else {
        _asyncFocusGainWriteScreenReaderContent.clear();
      }
    }));
    _hasFocus = false;
    _currentComposition = null;

    IKeyboardEvent? lastKeyDown;

    register(_textArea.onKeyDown((Object e) {
      final IKeyboardEvent keyEvent = StandardKeyboardEvent(e as dynamic);
      if (keyEvent.keyCode == KeyCode.KEY_IN_COMPOSITION ||
          (_currentComposition != null &&
              keyEvent.keyCode == KeyCode.Backspace)) {
        // Stop propagation for keyDown events if the IME is processing input
        (e as dynamic).stopPropagation?.call();
      }

      if (keyEvent.equals(KeyCode.Escape)) {
        // Prevent default always for `Esc`, otherwise it will generate a keypress
        (e as dynamic).preventDefault?.call();
      }

      lastKeyDown = keyEvent;
      _onKeyDown.fire(keyEvent);
    }));

    register(_textArea.onKeyUp((Object e) {
      _onKeyUp.fire(StandardKeyboardEvent(e as dynamic));
    }));

    register(_textArea.onCompositionStart((Object e) {
      if (debugComposition) print('[compositionstart] $e');

      final CompositionContext currentComposition = CompositionContext();
      if (_currentComposition != null) {
        // simply reset the composition context
        _currentComposition = currentComposition;
        return;
      }
      _currentComposition = currentComposition;

      final String data = (e as dynamic).data as String;
      if (_OS == OperatingSystem.Macintosh &&
          lastKeyDown != null &&
          lastKeyDown!.equals(KeyCode.KEY_IN_COMPOSITION) &&
          _textAreaState.selectionStart == _textAreaState.selectionEnd &&
          _textAreaState.selectionStart > 0 &&
          _textAreaState.value
                  .substring(_textAreaState.selectionStart - 1,
                      _textAreaState.selectionStart) ==
              data &&
          ((lastKeyDown as dynamic).code == 'ArrowRight' ||
              (lastKeyDown as dynamic).code == 'ArrowLeft')) {
        // Handling long press case on Chromium/Safari macOS + arrow key
        currentComposition.handleCompositionUpdate('x');
        _onCompositionStart.fire(ICompositionStartEvent(data: data));
        return;
      }

      if (_browser.isAndroid) {
        // On Android, entering composition mode edits the current word; pretend
        // the current word was selected.
        _onCompositionStart.fire(ICompositionStartEvent(data: data));
        return;
      }

      _onCompositionStart.fire(ICompositionStartEvent(data: data));
    }));

    register(_textArea.onCompositionUpdate((Object e) {
      if (debugComposition) print('[compositionupdate] $e');
      final CompositionContext? currentComposition = _currentComposition;
      if (currentComposition == null) {
        // should not be possible to receive a 'compositionupdate' without 'compositionstart'
        return;
      }
      if (_browser.isAndroid) {
        final TextAreaState newState =
            TextAreaState.readFromTextArea(_textArea, _textAreaState);
        final ITypeData typeInput = TextAreaState.deduceAndroidCompositionInput(
            _textAreaState, newState);
        _textAreaState = newState;
        _onType.fire(typeInput);
        _onCompositionUpdate.fire(ICompositionData(data: (e as dynamic).data as String));
        return;
      }
      final ITypeData typeInput = currentComposition.handleCompositionUpdate(
          (e as dynamic).data as String?);
      _textAreaState =
          TextAreaState.readFromTextArea(_textArea, _textAreaState);
      _onType.fire(typeInput);
      _onCompositionUpdate
          .fire(ICompositionData(data: (e as dynamic).data as String));
    }));

    register(_textArea.onCompositionEnd((Object e) {
      if (debugComposition) print('[compositionend] $e');
      final CompositionContext? currentComposition = _currentComposition;
      if (currentComposition == null) {
        // On iOS 13.2, Chinese system IME randomly triggers an additional
        // compositionend event with empty data.
        return;
      }
      _currentComposition = null;

      if (_browser.isAndroid) {
        final TextAreaState newState =
            TextAreaState.readFromTextArea(_textArea, _textAreaState);
        final ITypeData typeInput = TextAreaState.deduceAndroidCompositionInput(
            _textAreaState, newState);
        _textAreaState = newState;
        _onType.fire(typeInput);
        _onCompositionEnd.fire(null);
        return;
      }

      final ITypeData typeInput = currentComposition.handleCompositionUpdate(
          (e as dynamic).data as String?);
      _textAreaState =
          TextAreaState.readFromTextArea(_textArea, _textAreaState);
      _onType.fire(typeInput);
      _onCompositionEnd.fire(null);
    }));

    register(_textArea.onInput((Object e) {
      if (debugComposition) print('[input] $e');

      // Pretend here we touched the text area, as the `input` event will most
      // likely result in a `selectionchange` event which we want to ignore.
      _textArea.setIgnoreSelectionChangeTime('received input event');

      if (_currentComposition != null) {
        return;
      }

      final TextAreaState newState =
          TextAreaState.readFromTextArea(_textArea, _textAreaState);
      final ITypeData typeInput = TextAreaState.deduceInput(
          _textAreaState, newState, _OS == OperatingSystem.Macintosh);

      if (typeInput.replacePrevCharCnt == 0 && typeInput.text.length == 1) {
        // one character was typed
        if (strings.isHighSurrogate(typeInput.text.codeUnitAt(0)) ||
            typeInput.text.codeUnitAt(0) == 0x7f /* Delete */) {
          // Ignore invalid input but keep it around for next time
          return;
        }
      }

      _textAreaState = newState;
      if (typeInput.text != '' ||
          typeInput.replacePrevCharCnt != 0 ||
          typeInput.replaceNextCharCnt != 0 ||
          typeInput.positionDelta != 0) {
        // https://w3c.github.io/input-events/#interface-InputEvent-Attributes
        if ((e as dynamic).inputType == 'insertFromPaste') {
          _onPaste.fire(IPasteData(
            text: typeInput.text,
            metadata: InMemoryClipboardMetadataManager.INSTANCE
                .get(typeInput.text),
          ));
        } else {
          _onType.fire(typeInput);
        }
      }
    }));

    // --- Clipboard operations

    register(_textArea.onCut((Object e) {
      (_logService as dynamic).trace('TextAreaInput#onCut', e);

      // Fire onWillCut event to allow interception
      final IClipboardCopyEvent cutEvent = createClipboardCopyEvent(
          e as dynamic, true, _host.context as Object, _logService, _browser.isFirefox);
      _onWillCut.fire(cutEvent);
      if (cutEvent.isHandled) {
        // Event was handled externally, skip default processing
        return;
      }

      // Pretend here we touched the text area.
      _textArea.setIgnoreSelectionChangeTime('received cut event');

      cutEvent.ensureClipboardGetsEditorData();
      _asyncTriggerCut.schedule();
    }));

    register(_textArea.onCopy((Object e) {
      (_logService as dynamic).trace('TextAreaInput#onCopy', e);

      // Workaround for an Electron bug where execCommand('copy') does not
      // always fire a clipboard event.
      CopyOptions.electronBugWorkaroundCopyEventHasFired = true;

      final IClipboardCopyEvent copyEvent = createClipboardCopyEvent(
          e as dynamic, false, _host.context as Object, _logService, _browser.isFirefox);
      _onWillCopy.fire(copyEvent);
      if (copyEvent.isHandled) {
        // Event was handled externally, skip default processing
        return;
      }

      copyEvent.ensureClipboardGetsEditorData();
    }));

    register(_textArea.onPaste((Object e) {
      (_logService as dynamic).trace('TextAreaInput#onPaste', e);

      // Fire onWillPaste event to allow interception
      final IClipboardPasteEvent pasteEvent = createClipboardPasteEvent(e as dynamic);
      _onWillPaste.fire(pasteEvent);
      if ((pasteEvent as dynamic).isHandled as bool) {
        // Event was handled externally, skip default processing
        return;
      }

      // Pretend here we touched the text area.
      _textArea.setIgnoreSelectionChangeTime('received paste event');

      (e as dynamic).preventDefault?.call();

      (_logService as dynamic).trace('TextAreaInput#onPaste with id : ',
          (pasteEvent as dynamic).metadata?.id,
          ' with text.length: ',
          (pasteEvent as dynamic).text.length);
      if (((pasteEvent as dynamic).text as String).isEmpty) {
        return;
      }

      (_logService as dynamic).trace('TextAreaInput#onPaste (before onPaste)');
      _onPaste.fire(IPasteData(
        text: (pasteEvent as dynamic).text as String,
        metadata: (pasteEvent as dynamic).metadata as ClipboardStoredMetadata?,
      ));
    }));

    register(_textArea.onFocus((Object e) {
      final bool hadFocus = _hasFocus;

      _setHasFocus(true);

      if ((_accessibilityService as dynamic).isScreenReaderOptimized() as bool &&
          _browser.isSafari &&
          !hadFocus &&
          _hasFocus) {
        // When "tabbing into" the textarea, Safari will always move the
        // selection at offset 0 in the textarea.
        if (_asyncFocusGainWriteScreenReaderContent.value == null) {
          _asyncFocusGainWriteScreenReaderContent.value = RunOnceScheduler(
              () => writeNativeTextAreaContent('asyncFocusGain'), 0);
        }
        _asyncFocusGainWriteScreenReaderContent.value!.schedule();
      }
    }));

    register(_textArea.onBlur((Object e) {
      if (_currentComposition != null) {
        // compositionend is not triggered when the editor is taken off-dom
        // during a composition (microsoft/monaco-editor#112621)
        _currentComposition = null;
        writeNativeTextAreaContent('blurWithoutCompositionEnd');
        _onCompositionEnd.fire(null);
      }
      _setHasFocus(false);
    }));

    register(_textArea.onSyntheticTap((void e) {
      if (_browser.isAndroid && _currentComposition != null) {
        _currentComposition = null;
        writeNativeTextAreaContent('tapWithoutCompositionEnd');
        _onCompositionEnd.fire(null);
      }
    }));
  }

  late final Emitter<void> _onFocus;
  late final Event<void> onFocus;
  late final Emitter<void> _onBlur;
  late final Event<void> onBlur;
  late final Emitter<IKeyboardEvent> _onKeyDown;
  late final Event<IKeyboardEvent> onKeyDown;
  late final Emitter<IKeyboardEvent> _onKeyUp;
  late final Event<IKeyboardEvent> onKeyUp;
  late final Emitter<void> _onCut;
  late final Event<void> onCut;
  late final Emitter<IPasteData> _onPaste;
  late final Event<IPasteData> onPaste;
  late final Emitter<IClipboardCopyEvent> _onWillCopy;
  late final Event<IClipboardCopyEvent> onWillCopy;
  late final Emitter<IClipboardCopyEvent> _onWillCut;
  late final Event<IClipboardCopyEvent> onWillCut;
  late final Emitter<IClipboardPasteEvent> _onWillPaste;
  late final Event<IClipboardPasteEvent> onWillPaste;
  late final Emitter<ITypeData> _onType;
  late final Event<ITypeData> onType;
  late final Emitter<ICompositionStartEvent> _onCompositionStart;
  late final Event<ICompositionStartEvent> onCompositionStart;
  late final Emitter<ICompositionData> _onCompositionUpdate;
  late final Event<ICompositionData> onCompositionUpdate;
  late final Emitter<void> _onCompositionEnd;
  late final Event<void> onCompositionEnd;
  late final Emitter<Selection> _onSelectionChangeRequest;
  late final Event<Selection> onSelectionChangeRequest;

  late final RunOnceScheduler _asyncTriggerCut;
  late final MutableDisposable<RunOnceScheduler>
      _asyncFocusGainWriteScreenReaderContent;
  /// 1:1: `private _textAreaState: TextAreaState` (mutable).
  late TextAreaState _textAreaState;

  TextAreaState get textAreaState => _textAreaState;

  IDisposable? _selectionChangeListener;
  /// 1:1: `private _hasFocus: boolean` (mutable: set in the ctor, by
  /// `_initializeFromTest`, and by `_setHasFocus`).
  late bool _hasFocus;
  late CompositionContext? _currentComposition;
  final ITextAreaInputHost _host;
  final ICompleteTextAreaWrapper _textArea;
  /// 1:1: `OperatingSystem` — held as the int constant the port defines
  /// (`OperatingSystem.Macintosh` etc. are ints in `base/common/platform.dart`).
  final int _OS;
  final IBrowser _browser;
  late final Object _accessibilityService;
  late final Object _logService;

  /// 1:1: `_initializeFromTest`
  void initializeFromTest() {
    _hasFocus = true;
    _textAreaState = TextAreaState.readFromTextArea(_textArea, null);
  }

  IDisposable _installSelectionChangeListener() {
    // selectionchange events often come multiple times for a single logical
    // change, so throttle bursts in a short period of time.
    int previousSelectionChangeEventTime = 0;
    return dom.addDisposableListener(
        _textArea.ownerDocument as dynamic,
        'selectionchange',
        (Object e) {
      inputLatency.onSelectionChange();

      if (!_hasFocus) {
        return;
      }
      if (_currentComposition != null) {
        return;
      }
      if (!_browser.isChrome) {
        // Support only for Chrome until testing happens on other browsers
        return;
      }

      final int now = DateTime.now().millisecondsSinceEpoch;

      final int delta1 = now - previousSelectionChangeEventTime;
      previousSelectionChangeEventTime = now;
      if (delta1 < 5) {
        // received another `selectionchange` event within 5ms of the previous
        return;
      }

      final int delta2 = now - _textArea.getIgnoreSelectionChangeTime();
      _textArea.resetSelectionChangeTime();
      if (delta2 < 100) {
        // received a `selectionchange` event within 100ms since we touched the
        // textarea => ignore it, since we caused it
        return;
      }

      if (_textAreaState.selection == null) {
        // Cannot correlate a position in the textarea with a position in the editor...
        return;
      }

      final String newValue = _textArea.getValue();
      if (_textAreaState.value != newValue) {
        // Cannot correlate a position in the textarea with a position in the editor...
        return;
      }

      final int newSelectionStart = _textArea.getSelectionStart();
      final int newSelectionEnd = _textArea.getSelectionEnd();
      if (_textAreaState.selectionStart == newSelectionStart &&
          _textAreaState.selectionEnd == newSelectionEnd) {
        // Nothing to do...
        return;
      }

      final ({Position? anchor, int delta, int lineFeedCnt}) startPos =
          _textAreaState.deduceEditorPosition(newSelectionStart);
      final Position newSelectionStartPosition = _host.deduceModelPosition(
          startPos.anchor!, startPos.delta, startPos.lineFeedCnt);

      final ({Position? anchor, int delta, int lineFeedCnt}) endPos =
          _textAreaState.deduceEditorPosition(newSelectionEnd);
      final Position newSelectionEndPosition = _host.deduceModelPosition(
          endPos.anchor!, endPos.delta, endPos.lineFeedCnt);

      final Selection newSelection = Selection(
        newSelectionStartPosition.lineNumber,
        newSelectionStartPosition.column,
        newSelectionEndPosition.lineNumber,
        newSelectionEndPosition.column,
      );

      _onSelectionChangeRequest.fire(newSelection);
    });
  }

  @override
  void dispose() {
    super.dispose();
    if (_selectionChangeListener != null) {
      _selectionChangeListener!.dispose();
      _selectionChangeListener = null;
    }
  }

  void focusTextArea() {
    // Setting _hasFocus and writing the screen reader content will result in a
    // focus() and setSelectionRange() in the textarea.
    _setHasFocus(true);

    // If the editor is off DOM, focus cannot be really set, so let's double
    // check that we have managed to set the focus.
    refreshFocusState();
  }

  bool isFocused() => _hasFocus;

  void refreshFocusState() => _setHasFocus(_textArea.hasFocus());

  void _setHasFocus(bool newHasFocus) {
    if (_hasFocus == newHasFocus) {
      // no change
      return;
    }
    _hasFocus = newHasFocus;

    if (_selectionChangeListener != null) {
      _selectionChangeListener!.dispose();
      _selectionChangeListener = null;
    }
    if (_hasFocus) {
      _selectionChangeListener = _installSelectionChangeListener();
    }

    if (_hasFocus) {
      writeNativeTextAreaContent('focusgain');
    }

    if (_hasFocus) {
      _onFocus.fire(null);
    } else {
      _onBlur.fire(null);
    }
  }

  void _setAndWriteTextAreaState(String reason, TextAreaState textAreaState) {
    late TextAreaState state = textAreaState;
    if (!_hasFocus) {
      state = state.collapseSelection();
    }
    if (!state.isWrittenToTextArea(_textArea, _hasFocus)) {
      (_logService as dynamic).trace('writeTextAreaState(reason: $reason)');
    }
    state.writeToTextArea(reason, _textArea, _hasFocus);
    _textAreaState = state;
  }

  void writeNativeTextAreaContent(String reason) {
    if (((!((_accessibilityService as dynamic).isScreenReaderOptimized() as bool)) &&
            reason == 'render') ||
        _currentComposition != null) {
      // Do not write to the text on render unless a screen reader is being
      // used #192278, and never during composition.
      return;
    }
    _setAndWriteTextAreaState(reason, _host.getScreenReaderContent());
  }
}

/// 1:1: `export class TextAreaWrapper`
class TextAreaWrapper extends Disposable implements ICompleteTextAreaWrapper {
  TextAreaWrapper(this._actual) : super() {
    _ignoreSelectionChangeTime = 0;
    onKeyDown = register(DomEmitter<Object>(_actual as dynamic, 'keydown')).event;
    onKeyPress = register(DomEmitter<Object>(_actual as dynamic, 'keypress')).event;
    onKeyUp = register(DomEmitter<Object>(_actual as dynamic, 'keyup')).event;
    onCompositionStart =
        register(DomEmitter<Object>(_actual as dynamic, 'compositionstart')).event;
    onCompositionUpdate =
        register(DomEmitter<Object>(_actual as dynamic, 'compositionupdate')).event;
    onCompositionEnd =
        register(DomEmitter<Object>(_actual as dynamic, 'compositionend')).event;
    onBeforeInput = register(DomEmitter<Object>(_actual as dynamic, 'beforeinput')).event;
    onInput = register(DomEmitter<Object>(_actual as dynamic, 'input')).event;
    onCut = register(DomEmitter<Object>(_actual as dynamic, 'cut')).event;
    onCopy = register(DomEmitter<Object>(_actual as dynamic, 'copy')).event;
    onPaste = register(DomEmitter<Object>(_actual as dynamic, 'paste')).event;
    onFocus = register(DomEmitter<Object>(_actual as dynamic, 'focus')).event;
    onBlur = register(DomEmitter<Object>(_actual as dynamic, 'blur')).event;

    _onSyntheticTap = register(Emitter<void>());
    onSyntheticTap = _onSyntheticTap.event;

    register(onKeyDown((Object e) => inputLatency.onKeyDown()));
    register(onBeforeInput((Object e) => inputLatency.onBeforeInput()));
    register(onInput((Object e) => inputLatency.onInput()));
    register(onKeyUp((Object e) => inputLatency.onKeyUp()));
    register(dom.addDisposableListener(
        _actual as dynamic, TextAreaSyntethicEvents.Tap, (Object e) => _onSyntheticTap.fire(null)));
  }

  final Object _actual;
  late int _ignoreSelectionChangeTime;
  late final Emitter<void> _onSyntheticTap;

  @override
  late final Event<Object> onKeyDown;
  @override
  late final Event<Object> onKeyPress;
  @override
  late final Event<Object> onKeyUp;
  @override
  late final Event<Object> onCompositionStart;
  @override
  late final Event<Object> onCompositionUpdate;
  @override
  late final Event<Object> onCompositionEnd;
  @override
  late final Event<Object> onBeforeInput;
  @override
  late final Event<Object> onInput;
  @override
  late final Event<Object> onCut;
  @override
  late final Event<Object> onCopy;
  @override
  late final Event<Object> onPaste;
  @override
  late final Event<Object> onFocus;
  @override
  late final Event<Object> onBlur;
  @override
  late final Event<void> onSyntheticTap;

  @override
  Object get ownerDocument => (_actual as dynamic).ownerDocument as Object;

  @override
  bool hasFocus() {
    final Object? shadowRoot = dom.getShadowRoot(_actual as dynamic);
    if (shadowRoot != null) {
      return (shadowRoot as dynamic).activeElement == _actual;
    } else if (((_actual as dynamic).isConnected as bool)) {
      return dom.getActiveElement() == _actual;
    } else {
      return false;
    }
  }

  @override
  void setIgnoreSelectionChangeTime(String reason) {
    _ignoreSelectionChangeTime = DateTime.now().millisecondsSinceEpoch;
  }

  @override
  int getIgnoreSelectionChangeTime() => _ignoreSelectionChangeTime;

  @override
  void resetSelectionChangeTime() {
    _ignoreSelectionChangeTime = 0;
  }

  @override
  String getValue() => (_actual as dynamic).value as String;

  @override
  void setValue(String reason, String value) {
    final Object textArea = _actual;
    if ((textArea as dynamic).value == value) {
      // No change
      return;
    }
    setIgnoreSelectionChangeTime('setValue');
    (textArea as dynamic).value = value;
  }

  @override
  int getSelectionStart() =>
      (_actual as dynamic).selectionDirection == 'backward'
          ? (_actual as dynamic).selectionEnd as int
          : (_actual as dynamic).selectionStart as int;

  @override
  int getSelectionEnd() =>
      (_actual as dynamic).selectionDirection == 'backward'
          ? (_actual as dynamic).selectionStart as int
          : (_actual as dynamic).selectionEnd as int;

  @override
  void setSelectionRange(
      String reason, int selectionStart, int selectionEnd) {
    final Object textArea = _actual;

    Object? activeElement;
    final Object? shadowRoot = dom.getShadowRoot(textArea as dynamic);
    if (shadowRoot != null) {
      activeElement = (shadowRoot as dynamic).activeElement as Object?;
    } else {
      activeElement = dom.getActiveElement();
    }
    final Object activeWindow = dom.getWindow(activeElement as dynamic);

    final bool currentIsFocused = activeElement == textArea;
    final int currentSelectionStart =
        (textArea as dynamic).selectionStart as int;
    final int currentSelectionEnd =
        (textArea as dynamic).selectionEnd as int;

    if (currentIsFocused &&
        currentSelectionStart == selectionStart &&
        currentSelectionEnd == selectionEnd) {
      // No change
      // Firefox iframe bug https://github.com/microsoft/monaco-editor/issues/643#issuecomment-367871377
      if (browser.isFirefox && (activeWindow as dynamic).parent != activeWindow) {
        (textArea as dynamic).focus();
      }
      return;
    }

    if (currentIsFocused) {
      // No need to focus, only need to change the selection range
      setIgnoreSelectionChangeTime('setSelectionRange');
      (textArea as dynamic).setSelectionRange(selectionStart, selectionEnd);
      if (browser.isFirefox && (activeWindow as dynamic).parent != activeWindow) {
        (textArea as dynamic).focus();
      }
      return;
    }

    // If the focus is outside the textarea, browsers will try really hard to
    // reveal the textarea. Here, we try to undo the browser's desperate reveal.
    try {
      final Object scrollState = dom.saveParentsScrollTop(textArea as dynamic);
      setIgnoreSelectionChangeTime('setSelectionRange');
      (textArea as dynamic).focus();
      (textArea as dynamic).setSelectionRange(selectionStart, selectionEnd);
      dom.restoreParentsScrollTop(textArea as dynamic, scrollState as dynamic);
    } catch (e) {
      // Sometimes IE throws when setting selection (e.g. textarea is off-DOM)
    }
  }
}

