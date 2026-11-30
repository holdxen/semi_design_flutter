// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/glyphHoverWidget.ts
// (212 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/browser/dom.dart' as dom
    show DomElement, addDisposableListener, document, getDomNodePagePosition;
import '../../../../base/browser/ui/hover/hover_widget.dart'
    show HoverWidget;
import '../../../../base/common/lifecycle.dart' show Disposable, DisposableStore;
import '../../../browser/editor_browser.dart' show MouseTargetType;
import '../../../common/config/editor_options.dart' show EditorOption;
import './hover_operation.dart'
    show HoverOperation, HoverResult, HoverStartMode;
import './hover_types.dart' show IHoverWidget;
import './glyph_hover_computer.dart'
    show GlyphHoverComputer, IHoverMessage, LaneOrLineNumber;
import './hover_utils.dart' show isMousePositionWithinElement;

/// 1:1: `class GlyphHoverWidget`.
class _HoverComputerOptions {
  _HoverComputerOptions(this.lineNumber, this.laneOrLine);
  final int lineNumber;
  final LaneOrLineNumber laneOrLine;
}

class GlyphHoverWidget extends Disposable implements IHoverWidget {
  GlyphHoverWidget(Object editor, Object markdownRendererService,
      [Object? hoverWidget]) : _editor = editor {
    _hover = hoverWidget as HoverWidget? ?? HoverWidget(true);
    register(_hover);
    _hover.containerDomNode.classList.toggle('hidden', !_isVisible);

    _hoverOperation = register(HoverOperation<Object, Object>(
        editor, GlyphHoverComputer(editor as dynamic) as dynamic));
    register(_hoverOperation.onResult((Object result) =>
        _withResult(result as HoverResult<Object, Object>)));
    register((editor as dynamic).onDidChangeModelDecorations(
        (Object e) => _onModelDecorationsChanged()));
    register(dom.addDisposableListener(_hover.containerDomNode, 'mouseleave',
        (Object e) => _onMouseLeave(e)));
    (editor as dynamic).addOverlayWidget(this);
  }

  static const String ID = 'editor.contrib.modesGlyphHoverWidget';

  final Object _editor;
  late final HoverWidget _hover;
  late final HoverOperation<Object, Object> _hoverOperation;
  final DisposableStore _renderDisposables = DisposableStore();
  bool _isVisible = false;
  List<IHoverMessage> _messages = <IHoverMessage>[];
  Object? _hoverComputerOptions;

  void _onModelDecorationsChanged() {
    if (_isVisible && _hoverComputerOptions != null) {
      _hoverOperation.cancel();
      hide();
    }
  }

  @override
  void dispose() {
    _hoverComputerOptions = null;
    (_editor as dynamic).removeOverlayWidget(this);
    super.dispose();
  }

  String getId() => ID;

  Object getDomNode() => _hover.containerDomNode;

  Object? getPosition() => null;

  bool showsOrWillShow(Object mouseEvent) {
    final dynamic target = (mouseEvent as dynamic).target;
    if (target.type == MouseTargetType.GUTTER_GLYPH_MARGIN &&
        target.detail.glyphMarginLane != null) {
      _startShowingAt(target.position.lineNumber as int,
          target.detail.glyphMarginLane as LaneOrLineNumber);
      return true;
    }
    if (target.type == MouseTargetType.GUTTER_LINE_NUMBERS) {
      _startShowingAt(target.position.lineNumber as int, 'lineNo');
      return true;
    }
    return false;
  }

  void _startShowingAt(int lineNumber, LaneOrLineNumber laneOrLine) {
    final dynamic opts = _hoverComputerOptions;
    if (opts != null && opts.lineNumber == lineNumber && opts.laneOrLine == laneOrLine) {
      return;
    }
    _hoverOperation.cancel();
    hide();
    _hoverComputerOptions = _HoverComputerOptions(lineNumber, laneOrLine);
    _hoverOperation.start(HoverStartMode.Delayed, _hoverComputerOptions as Object);
  }

  void hide() {
    _hoverComputerOptions = null;
    _hoverOperation.cancel();
    if (!_isVisible) return;
    _isVisible = false;
    _hover.containerDomNode.classList.toggle('hidden', !_isVisible);
  }

  void _withResult(HoverResult<Object, Object> result) {
    _messages = (result.value as List<dynamic>).cast<IHoverMessage>();
    if (_messages.isNotEmpty) {
      final dynamic opts = result.options;
      _renderMessages(opts.lineNumber as int, opts.laneOrLine as LaneOrLineNumber, _messages);
    } else {
      hide();
    }
  }

  void _renderMessages(int lineNumber, LaneOrLineNumber laneOrLine,
      List<IHoverMessage> messages) {
    _renderDisposables.clear();
    final dom.DomElement fragment = dom.document.createElement('div');
    for (final IHoverMessage _ in messages) {
      final dom.DomElement row = dom.document.createElement('div');
      final dom.DomElement contents = dom.document.createElement('div');
      row.appendChild(contents);
      fragment.appendChild(row);
    }
    _hover.contentsDomNode.textContent = '';
    _hover.contentsDomNode.appendChild(fragment);
    _showAt(lineNumber, laneOrLine);
  }

  void _showAt(int lineNumber, LaneOrLineNumber laneOrLine) {
    if (!_isVisible) {
      _isVisible = true;
      _hover.containerDomNode.classList.toggle('hidden', !_isVisible);
    }
    final Object layoutInfo = (_editor as dynamic).getLayoutInfo();
    final int topForLineNumber =
        (_editor as dynamic).getTopForLineNumber(lineNumber) as int;
    final int scrollTop = (_editor as dynamic).getScrollTop() as int;
    final int lineHeight = (_editor as dynamic).getOption(EditorOption.lineHeight) as int;
    final int nodeHeight = _hover.containerDomNode.clientHeight;
    final num top = topForLineNumber - scrollTop - ((nodeHeight - lineHeight) / 2);
    final int left = (layoutInfo as dynamic).glyphMarginLeft +
        (layoutInfo as dynamic).glyphMarginWidth +
        (laneOrLine == 'lineNo' ? (layoutInfo as dynamic).lineNumbersWidth : 0);
    final int maxTop = (layoutInfo as dynamic).height - nodeHeight;
    final int constrainedTop = top.round().clamp(0, maxTop);
    final bool fixed =
        (_editor as dynamic).getOption(EditorOption.fixedOverflowWidgets) as bool;
    if (fixed) {
      final Object? editorDomNode = (_editor as dynamic).getDomNode();
      if (editorDomNode != null) {
        final Object rect = dom.getDomNodePagePosition(editorDomNode as dom.DomElement);
        _hover.containerDomNode.style['position'] = 'fixed';
        _hover.containerDomNode.style['left'] = '${(rect as dynamic).left + left}px';
        _hover.containerDomNode.style['top'] = '${(rect as dynamic).top + constrainedTop}px';
      }
    } else {
      _hover.containerDomNode.style['position'] = 'absolute';
      _hover.containerDomNode.style['left'] = '${left}px';
      _hover.containerDomNode.style['top'] = '${constrainedTop}px';
    }
    _hover.containerDomNode.style['zIndex'] = '11';
  }

  void _onMouseLeave(Object e) {
    final Object? editorDomNode = (_editor as dynamic).getDomNode();
    final bool outside = editorDomNode == null ||
        !isMousePositionWithinElement(editorDomNode as dom.DomElement,
            (e as dynamic).x as num, (e as dynamic).y as num);
    if (outside) hide();
  }
}
