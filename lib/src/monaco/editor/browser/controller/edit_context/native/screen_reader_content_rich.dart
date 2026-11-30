// ---------------------------------------------------------------------------
// Port of
// vscode/src/vs/editor/browser/controller/edit_context/native/screenReaderContentRich.ts
// @bfbf12b (399 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - DOM / view line rendering / accessibility / services are `dynamic`
//     carriers reached through injectable hooks so the rich content can be
//     replayed headless.
// ---------------------------------------------------------------------------

import '../../../../common/core/range.dart' show Range;
import '../../../../common/core/selection.dart' show Selection;

const String richScreenReaderLineNumberAttribute = 'data-line-number';

class RichScreenReaderMutableDisposable {
  Object? value;
}

class RichScreenReaderFastDomNode {
  RichScreenReaderFastDomNode(this.domNode);

  final Object domNode;
}

class RichLineInterval {
  RichLineInterval(this.startLine, this.endLine);

  final int startLine;
  final int endLine;

  List<Object?> toJson() => <Object?>[startLine, endLine];
}

class RichScreenReaderState {
  RichScreenReaderState(this.value, this.intervals);

  final String value;
  final List<RichLineInterval> intervals;

  bool equals(RichScreenReaderState other) => value == other.value;

  static RichScreenReaderState get NULL =>
      RichScreenReaderState('', <RichLineInterval>[]);
}

class RichCharacterMapping {
  RichCharacterMapping(this.getDomPosition);

  final RichDomPosition Function(int offset) getDomPosition;
}

class RichDomPosition {
  RichDomPosition(this.partIndex, this.charIndex);

  final int partIndex;
  final int charIndex;
}

class RichRenderedScreenReaderLine {
  RichRenderedScreenReaderLine(this.domNode, this.characterMapping);

  final Object domNode;
  final RichCharacterMapping characterMapping;
}

bool richScreenReaderImeEnabled = true;
int Function() richScreenReaderNow = () => DateTime.now().millisecondsSinceEpoch;

final richScreenReaderActiveDocument = _RichDomDocument();

class _RichDomDocument {
  Object? activeElement;
  Object? Function()? getSelection;
}

Object Function(Object node) richScreenReaderAddListener =
    (Object node) => Object();

Object Function() richScreenReaderCreateElement = () => <String, Object?>{};

String Function(int lineNumber) richScreenReaderLineHeight =
    (int lineNumber) => '15px';

String Function(Object context, int lineNumber) richScreenReaderRenderLineHtml =
    (Object context, int lineNumber) => 'line$lineNumber';

RichCharacterMapping Function(Object context, int lineNumber)
    richScreenReaderLineMapping = (Object context, int lineNumber) =>
        RichCharacterMapping((int offset) =>
            RichDomPosition(offset % 2, offset));

Object? _getProperty(Object object, String key) =>
    object is Map ? object[key] : (object as dynamic).noSuchMethod(Invocation.getter(Symbol(key)));

void _setProperty(Object object, String key, Object? value) {
  if (object is Map) {
    object[key] = value;
  } else {
    (object as dynamic).noSuchMethod(
        Invocation.setter(Symbol(key), value));
  }
}

Object? _callMethod(Object object, String key, List<Object?> args) {
  if (object is Map) {
    final Object? fn = object[key];
    if (fn is Function) return Function.apply(fn, args);
    return null;
  }
  return Function.apply((object as dynamic).noSuchMethod,
      <Object?>[Invocation.method(Symbol(key), args)]);
}

int Function(RichCharacterMapping mapping, Object node, int offset)
    richScreenReaderColumnOfNodeOffset =
    (RichCharacterMapping mapping, Object node, int offset) => offset + 1;

Object? _read(Object value, String key) =>
    value is Map ? value[key] : (value as dynamic).noSuchMethod(Invocation.getter(Symbol(key)));

Object? _option(Object options, String key) {
  if (options is Map) {
    final Object? getter = options['get'];
    if (getter is Function) return getter(key);
    return options[key];
  }
  return (options as dynamic).get(key);
}

void _setBaseAndExtent(Object selection, List<Object?> args) {
  if (selection is Map) {
    final Object? fn = selection['setBaseAndExtent'];
    if (fn is Function) Function.apply(fn, args);
    return;
  }
  (selection as dynamic).setBaseAndExtent(args[0], args[1], args[2], args[3]);
}

/// 1:1: `RichPagedScreenReaderStrategy`.
class RichPagedScreenReaderStrategy {
  int _pageOfLine(int lineNumber, int linesPerPage) =>
      ((lineNumber - 1) / linesPerPage).floor();

  RichLineInterval _rangeForPage(
      Object model, int page, int linesPerPage) {
    final int offset = page * linesPerPage;
    final int start = offset + 1;
    final int lineCount = _read(model, 'getLineCount') is Function
        ? Function.apply((_read(model, 'getLineCount') as Function), <Object?>[]) as int
        : _read(model, 'lineCount') as int;
    final int end = offset + linesPerPage < lineCount
        ? offset + linesPerPage
        : lineCount;
    return RichLineInterval(start, end);
  }

  RichScreenReaderState fromEditorSelection(
    Object model,
    Selection selection,
    int linesPerPage,
  ) {
    final int startPage = _pageOfLine(selection.startLineNumber, linesPerPage);
    final RichLineInterval startRange = _rangeForPage(model, startPage, linesPerPage);
    final int endPage = _pageOfLine(selection.endLineNumber, linesPerPage);
    final RichLineInterval endRange = _rangeForPage(model, endPage, linesPerPage);
    final List<RichLineInterval> intervals = <RichLineInterval>[
      RichLineInterval(startRange.startLine, startRange.endLine),
    ];
    if (startPage + 1 < endPage) {
      intervals.add(RichLineInterval(endRange.startLine, endRange.endLine));
    }

    final StringBuffer value = StringBuffer();
    for (final RichLineInterval interval in intervals) {
      for (int line = interval.startLine; line <= interval.endLine; line++) {
        final Object? getter = _read(model, 'getLineContent');
        final String content = getter is Function
            ? Function.apply(getter, <Object?>[line]) as String
            : 'line-$line';
        value.writeln(content);
      }
    }
    return RichScreenReaderState(value.toString(), intervals);
  }
}

/// 1:1: `export class RichScreenReaderContent`.
class RichScreenReaderContent {
  RichScreenReaderContent(
    this._domNode,
    this._context,
    this._viewController,
    this._accessibilityService,
  ) {
    onConfigurationChanged((_context as dynamic).configuration.options);
  }

  final RichScreenReaderFastDomNode _domNode;
  final Object _context;
  final Object _viewController;
  final Object _accessibilityService;
  final RichScreenReaderMutableDisposable _selectionChangeListener =
      RichScreenReaderMutableDisposable();

  int _accessibilityPageSize = 1;
  int _ignoreSelectionChangeTime = 0;
  RichScreenReaderState _state = RichScreenReaderState.NULL;
  final RichPagedScreenReaderStrategy _strategy = RichPagedScreenReaderStrategy();
  final Map<int, RichRenderedScreenReaderLine> _renderedLines =
      <int, RichRenderedScreenReaderLine>{};
  Selection _renderedSelection = Selection(1, 1, 1, 1);

  RichScreenReaderState get state => _state;
  int get accessibilityPageSize => _accessibilityPageSize;
  Selection get renderedSelection => _renderedSelection;
  Map<int, RichRenderedScreenReaderLine> get renderedLines => _renderedLines;
  Object? get selectionChangeListenerValue => _selectionChangeListener.value;

  void updateScreenReaderContent(Selection primarySelection) {
    final Object? focusedElement = richScreenReaderActiveDocument.activeElement;
    if (focusedElement == null || focusedElement != _domNode.domNode) return;
    final bool optimized =
        (_accessibilityService as dynamic).isScreenReaderOptimized() as bool;
    if (optimized) {
      final RichScreenReaderState state =
          _getScreenReaderContentLineIntervals(primarySelection);
      if (!_state.equals(state)) {
        _state = state;
        _renderedLines.clear();
        _renderedLines.addAll(_renderScreenReaderContent(state));
      }
      if (!_renderedSelection.equalsSelection(primarySelection)) {
        _renderedSelection = primarySelection;
        _setSelectionOnScreenReaderContent(
            _context, _renderedLines, primarySelection);
      }
    } else {
      _state = RichScreenReaderState.NULL;
      _setIgnoreSelectionChangeTime('setValue');
      _setProperty(_domNode.domNode, 'textContent', '');
    }
  }

  void updateScrollTop(Selection primarySelection) {
    final List<RichLineInterval> intervals = _state.intervals;
    if (intervals.isEmpty) return;
    final Object viewModel = _read(_context, 'viewModel') as Object;
    final Object viewLayout = _read(viewModel, 'viewLayout') as Object;
    final int startLine = intervals.first.startLine;
    final int stateOffset =
        _callMethod(viewLayout, 'getVerticalOffsetForLineNumber', <Object?>[startLine]) as int;
    final int positionOffset = _callMethod(viewLayout,
        'getVerticalOffsetForLineNumber', <Object?>[primarySelection.positionLineNumber]) as int;
    _setProperty(_domNode.domNode, 'scrollTop', positionOffset - stateOffset);
  }

  void onFocusChange(bool newFocusValue) {
    _selectionChangeListener.value =
        newFocusValue ? _setSelectionChangeListener() : null;
  }

  void onConfigurationChanged(Object options) =>
      _accessibilityPageSize = _option(options, 'accessibilityPageSize') as int;

  void onWillCut() => _setIgnoreSelectionChangeTime('onCut');
  void onWillPaste() => _setIgnoreSelectionChangeTime('onWillPaste');

  void _setIgnoreSelectionChangeTime(String reason) =>
      _ignoreSelectionChangeTime = richScreenReaderNow();

  Object _setSelectionChangeListener() =>
      richScreenReaderAddListener(_getProperty(_domNode.domNode, 'ownerDocument') as Object);

  /// 1:1: listener body (called by the injected host).
  void onSelectionChange() {
    final Object? activeElement = richScreenReaderActiveDocument.activeElement;
    if (activeElement == null || activeElement != _domNode.domNode) return;
    final bool optimized =
        (_accessibilityService as dynamic).isScreenReaderOptimized() as bool;
    if (!optimized || !richScreenReaderImeEnabled) return;
    final int now = richScreenReaderNow();
    final int delta1 = now - _selectionChangeTime;
    _selectionChangeTime = now;
    if (delta1 < 5) return;
    final int delta2 = now - _ignoreSelectionChangeTime;
    _ignoreSelectionChangeTime = 0;
    if (delta2 < 100) return;
    final Selection? selection = _getEditorSelectionFromDomRange();
    if (selection == null) return;
    _callMethod(_viewController, 'setSelection', <Object?>[selection]);
  }

  int _selectionChangeTime = 0;

  Map<int, RichRenderedScreenReaderLine> _renderScreenReaderContent(
      RichScreenReaderState state) {
    final List<Object> nodes = <Object>[];
    final Map<int, RichRenderedScreenReaderLine> renderedLines =
        <int, RichRenderedScreenReaderLine>{};
    for (final RichLineInterval interval in state.intervals) {
      for (int lineNumber = interval.startLine;
          lineNumber <= interval.endLine;
          lineNumber++) {
        final RichRenderedScreenReaderLine renderedLine =
            _renderLine(lineNumber);
        renderedLines[lineNumber] = renderedLine;
        nodes.add(renderedLine.domNode);
      }
    }
    _setIgnoreSelectionChangeTime('setValue');
    if (_domNode.domNode is Map) {
      (_domNode.domNode as Map)['replaced'] = nodes;
    } else {
      (_domNode.domNode as dynamic).replaceChildren(nodes);
    }
    return renderedLines;
  }

  RichRenderedScreenReaderLine _renderLine(int viewLineNumber) {
    final String html = richScreenReaderRenderLineHtml(_context, viewLineNumber);
    final RichCharacterMapping mapping =
        richScreenReaderLineMapping(_context, viewLineNumber);
    final Object domNode = richScreenReaderCreateElement();
    final String height = richScreenReaderLineHeight(viewLineNumber);
    if (domNode is Map) {
      domNode['innerHTML'] = html;
      (domNode['attrs'] as Map)[richScreenReaderLineNumberAttribute] =
          '$viewLineNumber';
      (domNode['style'] as Map)['lineHeight'] = height;
      (domNode['style'] as Map)['height'] = height;
    } else {
      (domNode as dynamic).innerHTML = html;
    }
    return RichRenderedScreenReaderLine(domNode, mapping);
  }

  void _setSelectionOnScreenReaderContent(
    Object context,
    Map<int, RichRenderedScreenReaderLine> renderedLines,
    Selection viewSelection,
  ) {
    final Object? selection = richScreenReaderActiveDocument.getSelection?.call();
    if (selection == null) return;
    final int startLineNumber = viewSelection.startLineNumber;
    final int endLineNumber = viewSelection.endLineNumber;
    final RichRenderedScreenReaderLine? startRenderedLine =
        renderedLines[startLineNumber];
    final RichRenderedScreenReaderLine? endRenderedLine =
        renderedLines[endLineNumber];
    if (startRenderedLine == null || endRenderedLine == null) return;

    final Object viewModel = _read(context, 'viewModel') as Object;
    final Object model = _read(viewModel, 'model') as Object;
    final Object converter = _read(viewModel, 'coordinatesConverter') as Object;
    final Object modelStartRange = _callMethod(converter,
        'convertViewRangeToModelRange', <Object?>[
          Range(startLineNumber, 1, startLineNumber,
              viewSelection.selectionStartColumn),
        ]) as Object;
    final Object modelEndRange = _callMethod(converter,
        'convertViewRangeToModelRange', <Object?>[
          Range(endLineNumber, 1, endLineNumber, viewSelection.positionColumn),
        ]) as Object;
    final int startCount = _callMethod(model, 'getCharacterCountInRange',
        <Object?>[modelStartRange]) as int;
    final int endCount = _callMethod(model, 'getCharacterCountInRange',
        <Object?>[modelEndRange]) as int;
    final RichDomPosition startDomPosition =
        startRenderedLine.characterMapping.getDomPosition(startCount);
    final RichDomPosition endDomPosition =
        endRenderedLine.characterMapping.getDomPosition(endCount);

    final Object? startDomNode = _firstChild(startRenderedLine.domNode);
    final Object? endDomNode = _firstChild(endRenderedLine.domNode);
    if (startDomNode == null || endDomNode == null) return;
    final Object? startNode = _item(startDomNode, startDomPosition.partIndex);
    final Object? endNode = _item(endDomNode, endDomPosition.partIndex);
    if (startNode == null || endNode == null) return;
    final Object? startText = _firstChild(startNode);
    final Object? endText = _firstChild(endNode);
    if (startText == null || endText == null) return;

    _setIgnoreSelectionChangeTime('setRange');
    _setBaseAndExtent(selection, <Object?>[
      startText,
      viewSelection.startColumn == 1 ? 0 : startDomPosition.charIndex + 1,
      endText,
      viewSelection.endColumn == 1 ? 0 : endDomPosition.charIndex + 1,
    ]);
  }

  Object? _firstChild(Object node) => node is Map
      ? node['firstChild'] as Object?
      : (node as dynamic).firstChild as Object?;

  Object? _item(Object node, int index) {
    if (node is Map) {
      final Object? children = node['childNodes'];
      if (children is Map) {
        final Object? fn = children['item'];
        if (fn is Function) return fn(index) as Object?;
      }
      return null;
    }
    return (node as dynamic).childNodes.item(index) as Object?;
  }

  RichScreenReaderState _getScreenReaderContentLineIntervals(
          Selection primarySelection) =>
      _strategy.fromEditorSelection(
        _read(_context, 'viewModel') as Object,
        primarySelection,
        _accessibilityPageSize,
      );

  Selection? _getEditorSelectionFromDomRange() {
    if (_renderedLines.isEmpty) return null;
    final Object? selection = richScreenReaderActiveDocument.getSelection?.call();
    if (selection == null) return null;
    final int rangeCount = _read(selection, 'rangeCount') as int;
    if (rangeCount == 0) return null;
    final Object range = _read(selection, 'getRangeAt') is Function
        ? Function.apply((_read(selection, 'getRangeAt') as Function), <Object?>[0]) as Object
        : _read(selection, 'range') as Object;

    final Object? startContainer = _read(range, 'startContainer');
    final Object? endContainer = _read(range, 'endContainer');
    if (startContainer == null || endContainer == null) return null;
    final Object? startSpan = _read(startContainer, 'parentElement');
    final Object? endSpan = _read(endContainer, 'parentElement');
    if (startSpan == null || endSpan == null) return null;
    final Object? startLine = _parent(_parent(startSpan));
    final Object? endLine = _parent(_parent(endSpan));
    if (startLine == null || endLine == null) return null;
    final Object? startAttr = _attribute(startLine, richScreenReaderLineNumberAttribute);
    final Object? endAttr = _attribute(endLine, richScreenReaderLineNumberAttribute);
    if (startAttr == null || endAttr == null) return null;
    final int startLineNumber = int.parse('$startAttr');
    final int endLineNumber = int.parse('$endAttr');
    final RichCharacterMapping? startMapping =
        _renderedLines[startLineNumber]?.characterMapping;
    final RichCharacterMapping? endMapping =
        _renderedLines[endLineNumber]?.characterMapping;
    if (startMapping == null || endMapping == null) return null;
    final int startColumn = richScreenReaderColumnOfNodeOffset(
      startMapping,
      startSpan,
      _read(range, 'startOffset') as int,
    );
    final int endColumn = richScreenReaderColumnOfNodeOffset(
      endMapping,
      endSpan,
      _read(range, 'endOffset') as int,
    );
    final String direction = _read(selection, 'direction') as String;
    if (direction == 'forward') {
      return Selection(startLineNumber, startColumn, endLineNumber, endColumn);
    }
    return Selection(endLineNumber, endColumn, startLineNumber, startColumn);
  }

  Object? _parent(Object? node) => node == null ? null : _read(node, 'parentElement');

  Object? _attribute(Object node, String key) {
    if (node is Map) {
      final Object? attrs = node['attrs'];
      if (attrs is Map) return attrs[key];
      return null;
    }
    return (node as dynamic).getAttribute(key) as Object?;
  }

  Selection? editorSelectionFromDomRangeForTest() =>
      _getEditorSelectionFromDomRange();

  void setSelectionOnContentForTest(
    Map<int, RichRenderedScreenReaderLine> lines,
    Selection selection,
  ) =>
      _setSelectionOnScreenReaderContent(_context, lines, selection);

  RichScreenReaderState intervalsForTest(Selection selection) =>
      _getScreenReaderContentLineIntervals(selection);

  Map<int, RichRenderedScreenReaderLine> renderContentForTest(
          RichScreenReaderState state) =>
      _renderScreenReaderContent(state);
}
