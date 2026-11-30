// ---------------------------------------------------------------------------
// Port of
// vscode/src/vs/editor/browser/controller/edit_context/native/screenReaderContentSimple.ts
// @bfbf12b (215 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - DOM / accessibility / view context / strategy are `dynamic` carriers
//     reached through injectable hooks so the content can be replayed headless.
// ---------------------------------------------------------------------------

import '../../../../common/core/position.dart' show IPosition, Position;
import '../../../../common/core/selection.dart' show Selection;

/// 1:1: `AccessibilitySupport.Unknown`.
const int accessibilitySupportUnknown = 0;

/// 1:1: `EndOfLineSequence.CRLF`.
const int endOfLineSequenceCRLF = 1;

/// 1:1: `FastDomNode<HTMLElement>` carrier.
class ScreenReaderFastDomNode {
  ScreenReaderFastDomNode(this.domNode);

  final Object domNode;
}

/// 1:1: `MutableDisposable`.
class ScreenReaderMutableDisposable {
  Object? value;

  void dispose() {
    if (value is Function) (value as Function)();
    value = null;
  }
}

/// 1:1: `SimplePagedScreenReaderStrategy.fromEditorSelection` result.
class SimpleScreenReaderContentState {
  SimpleScreenReaderContentState({
    required this.value,
    required this.selectionStart,
    required this.selectionEnd,
    required this.selection,
    required this.startPositionWithinEditor,
    required this.newlineCountBeforeSelection,
  });

  String value;
  int selectionStart;
  int selectionEnd;
  Selection selection;
  Position startPositionWithinEditor;
  int newlineCountBeforeSelection;
}

/// 1:1: `getActiveWindow().document` carrier.
class ScreenReaderDocument {
  Object? activeElement;
  Object? Function()? getSelection;
}

class ScreenReaderWindow {
  final ScreenReaderDocument document = ScreenReaderDocument();
}

final ScreenReaderWindow screenReaderActiveWindow = ScreenReaderWindow();

/// 1:1: `SimplePagedScreenReaderStrategy` hook.
SimpleScreenReaderContentState Function(
  Object viewModel,
  Selection selection,
  int linesPerPage,
  bool trimLongText,
) screenReaderStrategyFromSelection = (
  Object viewModel,
  Selection selection,
  int linesPerPage,
  bool trimLongText,
) =>
    throw UnimplementedError();

/// 1:1: `IME.enabled`.
bool screenReaderImeEnabled = true;

/// 1:1: `Date.now()`.
int Function() screenReaderNow = () => DateTime.now().millisecondsSinceEpoch;

/// 1:1: `addDisposableListener(node, 'selectionchange', listener)`.
Object Function(Object node, void Function() listener)
    screenReaderAddSelectionChangeListener = (Object node, void Function() listener) => Object();

/// 1:1: `new globalThis.Range()` hook.
Object Function() screenReaderCreateDomRange = () => <String, Object?>{};

void _setBaseAndExtent(Object selection, List<Object?> args) {
  if (selection is Map) {
    final Object? fn = selection['setBaseAndExtent'];
    if (fn is Function) Function.apply(fn, args);
    return;
  }
  (selection as dynamic).setBaseAndExtent(args[0], args[1], args[2], args[3]);
}

int _selectionRangeCount(Object selection) => selection is Map
    ? selection['rangeCount'] as int
    : (selection as dynamic).rangeCount as int;

String _selectionDirection(Object selection) => selection is Map
    ? selection['direction'] as String
    : (selection as dynamic).direction as String;

Object _selectionGetRangeAt(Object selection, int index) {
  if (selection is Map) {
    final Object? fn = selection['getRangeAt'];
    if (fn is Function) return fn(index) as Object;
  }
  return (selection as dynamic).getRangeAt(index) as Object;
}

Object? _optionGet(Object options, String key) {
  if (options is Map) {
    final Object? getter = options['get'];
    if (getter is Function) return getter(key);
    return options[key];
  }
  return (options as dynamic).get(key);
}

/// 1:1: `class SimpleScreenReaderContent`.
class SimpleScreenReaderContent {
  SimpleScreenReaderContent(
    this._domNode,
    this._context,
    this._viewController,
    this._accessibilityService,
  ) {
    final Object configuration = (_context as dynamic).configuration;
    final Object options = configuration is Map
        ? configuration['options'] as Object
        : (configuration as dynamic).options as Object;
    onConfigurationChanged(options);
  }

  final ScreenReaderFastDomNode _domNode;
  final Object _context;
  final Object _viewController;
  final Object _accessibilityService;

  final ScreenReaderMutableDisposable _selectionChangeListener =
      ScreenReaderMutableDisposable();
  int _accessibilityPageSize = 1;
  int _ignoreSelectionChangeTime = 0;
  SimpleScreenReaderContentState? _state;

  SimpleScreenReaderContentState? get state => _state;
  int get accessibilityPageSize => _accessibilityPageSize;
  Object? get selectionChangeListenerValue => _selectionChangeListener.value;

  /// 1:1: `updateScreenReaderContent(primarySelection)`.
  void updateScreenReaderContent(Selection primarySelection) {
    final Object domNode = _domNode.domNode;
    final Object? focusedElement = screenReaderActiveWindow.document.activeElement;
    if (focusedElement == null || focusedElement != domNode) return;

    final bool isScreenReaderOptimized =
        (_accessibilityService as dynamic).isScreenReaderOptimized() as bool;
    if (isScreenReaderOptimized) {
      _state = _getScreenReaderContentState(primarySelection);
      if ((domNode as dynamic).textContent != _state!.value) {
        _setIgnoreSelectionChangeTime('setValue');
        (domNode as dynamic).textContent = _state!.value;
      }
      final Object? selection =
          screenReaderActiveWindow.document.getSelection?.call();
      if (selection == null) return;
      final Object? data = _getScreenReaderRange(
          _state!.selectionStart, _state!.selectionEnd);
      if (data == null) return;
      _setIgnoreSelectionChangeTime('setRange');
      final Map<String, Object?> dataMap = data as Map<String, Object?>;
      _setBaseAndExtent(selection, <Object?>[
        dataMap['anchorNode'],
        dataMap['anchorOffset'],
        dataMap['focusNode'],
        dataMap['focusOffset'],
      ]);
    } else {
      _state = null;
      _setIgnoreSelectionChangeTime('setValue');
      (domNode as dynamic).textContent = '';
    }
  }

  /// 1:1: `updateScrollTop(primarySelection)`.
  void updateScrollTop(Selection primarySelection) {
    final SimpleScreenReaderContentState? state = _state;
    if (state == null) return;
    final Object viewLayout = (_context as dynamic).viewModel.viewLayout;
    final int startLine = state.startPositionWithinEditor.lineNumber;
    final int stateOffset =
        (viewLayout as dynamic).getVerticalOffsetForLineNumber(startLine) as int;
    final int positionOffset = (viewLayout as dynamic)
        .getVerticalOffsetForLineNumber(primarySelection.positionLineNumber) as int;
    (_domNode.domNode as dynamic).scrollTop = positionOffset - stateOffset;
  }

  /// 1:1: `onFocusChange(newFocusValue)`.
  void onFocusChange(bool newFocusValue) {
    if (newFocusValue) {
      _selectionChangeListener.value = _setSelectionChangeListener();
    } else {
      _selectionChangeListener.value = null;
    }
  }

  /// 1:1: `onConfigurationChanged(options)`.
  void onConfigurationChanged(Object options) {
    _accessibilityPageSize = _optionGet(options, 'accessibilityPageSize') as int;
  }

  /// Truth-replay probe (not part of the TS surface).
  Map<String, Object?>? screenReaderRangeForTest(int start, int end) =>
      _getScreenReaderRange(start, end);

  /// Truth-replay probe (not part of the TS surface).
  String editorSelectionForTest(
    SimpleScreenReaderContentState state,
    String direction,
    Object range,
  ) =>
      _getEditorSelectionFromDomRange(_context, state, direction, range).toString();

  void onWillCut() => _setIgnoreSelectionChangeTime('onCut');
  void onWillPaste() => _setIgnoreSelectionChangeTime('onWillPaste');

  void _setIgnoreSelectionChangeTime(String reason) {
    _ignoreSelectionChangeTime = screenReaderNow();
  }

  Object _setSelectionChangeListener() {
    int previousSelectionChangeEventTime = 0;
    return screenReaderAddSelectionChangeListener(
      (_domNode.domNode as dynamic).ownerDocument,
      () {
        final bool isScreenReaderOptimized =
            (_accessibilityService as dynamic).isScreenReaderOptimized() as bool;
        if (_state == null || !isScreenReaderOptimized || !screenReaderImeEnabled) {
          return;
        }
        final Object? activeElement = screenReaderActiveWindow.document.activeElement;
        final bool isFocused = activeElement == _domNode.domNode;
        if (!isFocused) return;
        final Object? selection =
            screenReaderActiveWindow.document.getSelection?.call();
        if (selection == null) return;
        final int rangeCount = _selectionRangeCount(selection);
        if (rangeCount == 0) return;
        final Object range = _selectionGetRangeAt(selection, 0);

        final int now = screenReaderNow();
        final int delta1 = now - previousSelectionChangeEventTime;
        previousSelectionChangeEventTime = now;
        if (delta1 < 5) return;
        final int delta2 = now - _ignoreSelectionChangeTime;
        _ignoreSelectionChangeTime = 0;
        if (delta2 < 100) return;

        (_viewController as dynamic).setSelection(_getEditorSelectionFromDomRange(
          _context,
          _state!,
          _selectionDirection(selection),
          range,
        ));
      },
    );
  }

  SimpleScreenReaderContentState _getScreenReaderContentState(
      Selection primarySelection) {
    final SimpleScreenReaderContentState state = screenReaderStrategyFromSelection(
      (_context as dynamic).viewModel,
      primarySelection,
      _accessibilityPageSize,
      (_accessibilityService as dynamic).getAccessibilitySupport() ==
          accessibilitySupportUnknown,
    );
    final Object? endPosition =
        (_context as dynamic).viewModel.model.getPositionAt(double.infinity);
    String value = state.value;
    final IPosition endPos = endPosition as IPosition;
    if (endPos.column == 1 &&
        primarySelection.getEndPosition().equals(endPos)) {
      value += '\n';
    }
    state.value = value;
    return state;
  }

  Map<String, Object?>? _getScreenReaderRange(
      int selectionOffsetStart, int selectionOffsetEnd) {
    final Object? textContent = (_domNode.domNode as dynamic).firstChild;
    if (textContent == null) return null;
    final Object range = screenReaderCreateDomRange();
    if (range is Map) {
      range['_start'] = textContent;
      range['_startOffset'] = selectionOffsetStart;
      range['_end'] = textContent;
      range['_endOffset'] = selectionOffsetEnd;
    } else {
      (range as dynamic).setStart(textContent, selectionOffsetStart);
      (range as dynamic).setEnd(textContent, selectionOffsetEnd);
    }
    return <String, Object?>{
      'anchorNode': textContent,
      'anchorOffset': selectionOffsetStart,
      'focusNode': textContent,
      'focusOffset': selectionOffsetEnd,
    };
  }

  /// 1:1: `_getEditorSelectionFromDomRange(...)`.
  Selection _getEditorSelectionFromDomRange(
    Object context,
    SimpleScreenReaderContentState state,
    String direction,
    Object range,
  ) {
    final Object viewModel = (context as dynamic).viewModel;
    final Object model = (viewModel as dynamic).model;
    final Object coordinatesConverter = (viewModel as dynamic).coordinatesConverter;
    final Object modelStart = (coordinatesConverter as dynamic)
        .convertViewPositionToModelPosition(state.startPositionWithinEditor);
    final int offsetOfStart =
        (model as dynamic).getOffsetAt(modelStart) as int;

    int startOffset = (range is Map ? range['startOffset'] : (range as dynamic).startOffset) as int;
    int endOffset = (range is Map ? range['endOffset'] : (range as dynamic).endOffset) as int;
    startOffset += offsetOfStart;
    endOffset += offsetOfStart;

    if ((model as dynamic).getEndOfLineSequence() == endOfLineSequenceCRLF) {
      final ScreenReaderPositionOffsetTransformer transformer =
          ScreenReaderPositionOffsetTransformer(state.value);
      final Position startInText = transformer.getPosition(
          range is Map ? range['startOffset'] as int : (range as dynamic).startOffset as int);
      final Position endInText = transformer.getPosition(
          range is Map ? range['endOffset'] as int : (range as dynamic).endOffset as int);
      startOffset += startInText.lineNumber - 1;
      endOffset += endInText.lineNumber - 1;
    }

    final Position positionOfSelectionStart =
        (model as dynamic).getPositionAt(startOffset) as Position;
    final Position positionOfSelectionEnd =
        (model as dynamic).getPositionAt(endOffset) as Position;
    final Position selectionStart =
        direction == 'forward' ? positionOfSelectionStart : positionOfSelectionEnd;
    final Position selectionEnd =
        direction == 'forward' ? positionOfSelectionEnd : positionOfSelectionStart;
    return Selection.fromPositions(selectionStart, end: selectionEnd);
  }
}

/// 1:1: `PositionOffsetTransformer` surface used for CRLF handling.
class ScreenReaderPositionOffsetTransformer {
  ScreenReaderPositionOffsetTransformer(this._text);

  final String _text;

  Position getPosition(int offset) {
    final String prefix = _text.substring(0, offset);
    final int lineNumber = prefix.split('\n').length;
    final int column = prefix.length - prefix.lastIndexOf('\n');
    return Position(lineNumber, column);
  }
}
