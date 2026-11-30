// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/view/viewLayer.ts @bfbf12b (630 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations:
//   - DOM objects are opaque carriers read via `as dynamic`; `FastDomNode`
//     is kept with its ported `DomElement` bound.
//   - Erased `ViewContext` is used structurally via `as dynamic`.
// ---------------------------------------------------------------------------

import '../../../base/browser/dom.dart' show document;
import '../../../base/browser/fast_dom_node.dart' show createFastDomNode;
import '../../../base/browser/trusted_types.dart' show createTrustedTypesPolicy;
import '../../../base/common/errors.dart' show BugIndicatingError;
import '../../common/config/editor_options.dart' show EditorOption;
import '../../common/core/string_builder.dart' show StringBuilder;
import '../../common/view_events.dart'
    show
        ViewConfigurationChangedEvent,
        ViewFlushedEvent,
        ViewLinesChangedEvent,
        ViewLinesDeletedEvent,
        ViewLinesInsertedEvent,
        ViewScrollChangedEvent,
        ViewTokensChangedEvent,
        ViewZonesChangedEvent;
import '../../common/view_layout/view_lines_viewport_data.dart' show ViewportData;
import '../../common/view_model/view_context.dart' show ViewContext;

/// Represents a visible line.
abstract class IVisibleLine implements ILine {
  Object? getDomNode();
  void setDomNode(Object domNode);

  /// Return false if the HTML should not be touched. Return true otherwise.
  bool renderLine(int lineNumber, int deltaTop, int lineHeight,
      ViewportData viewportData, StringBuilder sb);

  /// Layout the line.
  void layoutLine(int lineNumber, int deltaTop, int lineHeight);
}

abstract class ILine {
  void onContentChanged();
  void onTokensChanged();
}

abstract class ILineFactory<T extends ILine> {
  T createLine();
}

/// 1:1: `export class RenderedLinesCollection`
class RenderedLinesCollection<T extends ILine> {
  RenderedLinesCollection(this._lineFactory) {
    _set(1, <T>[]);
  }

  final ILineFactory<T> _lineFactory;
  late List<T> _lines;
  late int _rendLineNumberStart;

  /// Bridges for the port verification test (source members are private).
  void setForTest(int rendLineNumberStart, List<T> lines) =>
      _set(rendLineNumberStart, lines);

  ({int rendLineNumberStart, List<T> lines}) getForTest() => _get();

  void flush() => _set(1, <T>[]);

  void _set(int rendLineNumberStart, List<T> lines) {
    _lines = lines;
    _rendLineNumberStart = rendLineNumberStart;
  }

  ({int rendLineNumberStart, List<T> lines}) _get() =>
      (rendLineNumberStart: _rendLineNumberStart, lines: _lines);

  /// Inclusive line number that is inside this collection.
  int getStartLineNumber() => _rendLineNumberStart;

  /// Inclusive line number that is inside this collection.
  int getEndLineNumber() => _rendLineNumberStart + _lines.length - 1;

  int getCount() => _lines.length;

  T getLine(int lineNumber) {
    final int lineIndex = lineNumber - _rendLineNumberStart;
    if (lineIndex < 0 || lineIndex >= _lines.length) {
      throw BugIndicatingError('Illegal value for lineNumber');
    }
    return _lines[lineIndex];
  }

  /// Lines that were removed from this collection.
  List<T>? onLinesDeleted(int deleteFromLineNumber, int deleteToLineNumber) {
    if (getCount() == 0) {
      // no lines
      return null;
    }

    final int startLineNumber = getStartLineNumber();
    final int endLineNumber = getEndLineNumber();

    if (deleteToLineNumber < startLineNumber) {
      // deleting above the viewport
      final int deleteCnt = deleteToLineNumber - deleteFromLineNumber + 1;
      _rendLineNumberStart -= deleteCnt;
      return null;
    }

    if (deleteFromLineNumber > endLineNumber) {
      // deleted below the viewport
      return null;
    }

    // Record what needs to be deleted
    int deleteStartIndex = 0;
    int deleteCount = 0;
    for (int lineNumber = startLineNumber;
        lineNumber <= endLineNumber;
        lineNumber++) {
      final int lineIndex = lineNumber - _rendLineNumberStart;

      if (deleteFromLineNumber <= lineNumber &&
          lineNumber <= deleteToLineNumber) {
        // this is a line to be deleted
        if (deleteCount == 0) {
          // this is the first line to be deleted
          deleteStartIndex = lineIndex;
          deleteCount = 1;
        } else {
          deleteCount++;
        }
      }
    }

    // Adjust _rendLineNumberStart for lines deleted above
    if (deleteFromLineNumber < startLineNumber) {
      // Something was deleted above
      late final int deleteAboveCount;

      if (deleteToLineNumber < startLineNumber) {
        // the entire deleted lines are above
        deleteAboveCount = deleteToLineNumber - deleteFromLineNumber + 1;
      } else {
        deleteAboveCount = startLineNumber - deleteFromLineNumber;
      }

      _rendLineNumberStart -= deleteAboveCount;
    }

    final List<T> deleted = _lines.sublist(
        deleteStartIndex, deleteStartIndex + deleteCount);
    _lines.removeRange(deleteStartIndex, deleteStartIndex + deleteCount);
    return deleted;
  }

  bool onLinesChanged(int changeFromLineNumber, int changeCount) {
    final int changeToLineNumber = changeFromLineNumber + changeCount - 1;
    if (getCount() == 0) {
      // no lines
      return false;
    }

    final int startLineNumber = getStartLineNumber();
    final int endLineNumber = getEndLineNumber();

    bool someoneNotified = false;

    for (int changedLineNumber = changeFromLineNumber;
        changedLineNumber <= changeToLineNumber;
        changedLineNumber++) {
      if (changedLineNumber >= startLineNumber &&
          changedLineNumber <= endLineNumber) {
        // Notify the line
        _lines[changedLineNumber - _rendLineNumberStart].onContentChanged();
        someoneNotified = true;
      }
    }

    return someoneNotified;
  }

  List<T>? onLinesInserted(int insertFromLineNumber, int insertToLineNumber) {
    if (getCount() == 0) {
      // no lines
      return null;
    }

    final int insertCnt = insertToLineNumber - insertFromLineNumber + 1;
    final int startLineNumber = getStartLineNumber();
    final int endLineNumber = getEndLineNumber();

    if (insertFromLineNumber <= startLineNumber) {
      // inserting above the viewport
      _rendLineNumberStart += insertCnt;
      return null;
    }

    if (insertFromLineNumber > endLineNumber) {
      // inserting below the viewport
      return null;
    }

    if (insertCnt + insertFromLineNumber > endLineNumber) {
      // insert inside the viewport in such a way that all remaining lines are
      // pushed outside
      final int idx = insertFromLineNumber - _rendLineNumberStart;
      final List<T> deleted = _lines.sublist(idx);
      _lines.removeRange(idx, _lines.length);
      return deleted;
    }

    // insert inside the viewport, push out some lines, but not all remaining
    final List<T> newLines = <T>[];
    for (int i = 0; i < insertCnt; i++) {
      newLines.add(_lineFactory.createLine());
    }
    final int insertIndex = insertFromLineNumber - _rendLineNumberStart;
    final List<T> beforeLines = _lines.sublist(0, insertIndex);
    final List<T> afterLines =
        _lines.sublist(insertIndex, _lines.length - insertCnt);
    final List<T> deletedLines =
        _lines.sublist(_lines.length - insertCnt, _lines.length);

    _lines = <T>[...beforeLines, ...newLines, ...afterLines];

    return deletedLines;
  }

  bool onTokensChanged(List<({int fromLineNumber, int toLineNumber})> ranges) {
    if (getCount() == 0) {
      // no lines
      return false;
    }

    final int startLineNumber = getStartLineNumber();
    final int endLineNumber = getEndLineNumber();

    bool notifiedSomeone = false;
    for (final ({int fromLineNumber, int toLineNumber}) rng in ranges) {
      final int from = rng.fromLineNumber;
      final int to = rng.toLineNumber;

      if (to < startLineNumber || from > endLineNumber) {
        // range outside viewport
        continue;
      }

      final int fromLine = from < startLineNumber ? startLineNumber : from;
      final int toLine = to < endLineNumber ? to : endLineNumber;

      for (int lineNumber = fromLine; lineNumber <= toLine; lineNumber++) {
        final int lineIndex = lineNumber - _rendLineNumberStart;
        _lines[lineIndex].onTokensChanged();
        notifiedSomeone = true;
      }
    }

    return notifiedSomeone;
  }
}

/// 1:1: `export class VisibleLinesCollection`
class VisibleLinesCollection<T extends IVisibleLine> {
  VisibleLinesCollection(this._viewContext, this._lineFactory)
      : domNode = _createDomNode(),
        _linesCollection = RenderedLinesCollection<T>(_lineFactory);

  final ViewContext _viewContext;
  final ILineFactory<T> _lineFactory;

  final Object domNode;
  final RenderedLinesCollection<T> _linesCollection;

  static Object _createDomNode() {
    final Object domElement = document.createElement('div');
    final Object domNode = (createFastDomNode as dynamic)(domElement);
    (domNode as dynamic).setClassName('view-layer');
    (domNode as dynamic).setPosition('absolute');
    ((domNode as dynamic).domNode as dynamic).setAttribute('role', 'presentation');
    ((domNode as dynamic).domNode as dynamic).setAttribute('aria-hidden', 'true');
    return domNode;
  }

  // ---- begin view event handlers

  bool onConfigurationChanged(ViewConfigurationChangedEvent e) =>
      e.hasChanged(EditorOption.layoutInfo);

  bool onFlushed(ViewFlushedEvent e, [bool flushDom = false]) {
    // No need to clear the dom node because a full .innerHTML will occur in
    // ViewLayerRenderer._render, however the fallback mechanism in the GPU
    // renderer may cause this to be necessary.
    if (flushDom) {
      final int start = _linesCollection.getStartLineNumber();
      final int end = _linesCollection.getEndLineNumber();
      for (int i = start; i <= end; i++) {
        (_linesCollection.getLine(i).getDomNode() as dynamic)?.remove?.call();
      }
    }
    _linesCollection.flush();
    return true;
  }

  bool onLinesChanged(ViewLinesChangedEvent e) =>
      _linesCollection.onLinesChanged(e.fromLineNumber, e.count);

  bool onLinesDeleted(ViewLinesDeletedEvent e) {
    final List<T>? deleted = _linesCollection.onLinesDeleted(
        e.fromLineNumber, e.toLineNumber);
    if (deleted != null) {
      // Remove from DOM
      for (final T line in deleted) {
        (line.getDomNode() as dynamic)?.remove?.call();
      }
    }
    return true;
  }

  bool onLinesInserted(ViewLinesInsertedEvent e) {
    final List<T>? deleted = _linesCollection.onLinesInserted(
        e.fromLineNumber, e.toLineNumber);
    if (deleted != null) {
      // Remove from DOM
      for (final T line in deleted) {
        (line.getDomNode() as dynamic)?.remove?.call();
      }
    }
    return true;
  }

  bool onScrollChanged(ViewScrollChangedEvent e) => e.scrollTopChanged;

  bool onTokensChanged(ViewTokensChangedEvent e) =>
      _linesCollection.onTokensChanged(e.ranges);

  bool onZonesChanged(ViewZonesChangedEvent e) => true;

  // ---- end view event handlers

  int getStartLineNumber() => _linesCollection.getStartLineNumber();

  int getEndLineNumber() => _linesCollection.getEndLineNumber();

  T getVisibleLine(int lineNumber) => _linesCollection.getLine(lineNumber);

  void renderLines(ViewportData viewportData) {
    final ({int rendLineNumberStart, List<T> lines}) inp =
        _linesCollection._get();

    final ViewLayerRenderer<T> renderer = ViewLayerRenderer<T>(
        (domNode as dynamic).domNode as Object,
        _lineFactory,
        viewportData,
        _viewContext);

    final _RendererContext<T> ctx = _RendererContext<T>(
      rendLineNumberStart: inp.rendLineNumberStart,
      lines: inp.lines,
      linesLength: inp.lines.length,
    );

    final _RendererContext<T> resCtx = renderer.render(ctx,
        viewportData.startLineNumber,
        viewportData.endLineNumber,
        viewportData.relativeVerticalOffset);

    _linesCollection._set(resCtx.rendLineNumberStart, resCtx.lines);
  }
}

/// 1:1: `interface IRendererContext`
class _RendererContext<T extends IVisibleLine> {
  _RendererContext({
    required this.rendLineNumberStart,
    required this.lines,
    required this.linesLength,
  });

  int rendLineNumberStart;
  List<T> lines;
  int linesLength;
}

/// 1:1: `ViewLayerRenderer` (module-private).
class ViewLayerRenderer<T extends IVisibleLine> {
  ViewLayerRenderer(
    this._domNode,
    this._lineFactory,
    this._viewportData,
    this._viewContext,
  );

  static final Object? _ttPolicy = createTrustedTypesPolicy(
      'editorViewLayer', <String, Object?>{'createHTML': (String v) => v});

  final Object _domNode;
  final ILineFactory<T> _lineFactory;
  final ViewportData _viewportData;
  final ViewContext _viewContext;

  _RendererContext<T> render(_RendererContext<T> inContext,
      int startLineNumber, int stopLineNumber, List<num> deltaTop) {
    final _RendererContext<T> ctx = _RendererContext<T>(
      rendLineNumberStart: inContext.rendLineNumberStart,
      lines: inContext.lines.sublist(0),
      linesLength: inContext.linesLength,
    );

    if ((ctx.rendLineNumberStart + ctx.linesLength - 1 < startLineNumber) ||
        (stopLineNumber < ctx.rendLineNumberStart)) {
      // There is no overlap whatsoever
      ctx.rendLineNumberStart = startLineNumber;
      ctx.linesLength = stopLineNumber - startLineNumber + 1;
      ctx.lines = List<T>.filled(ctx.linesLength, _lineFactory.createLine());
      for (int x = startLineNumber; x <= stopLineNumber; x++) {
        ctx.lines[x - startLineNumber] = _lineFactory.createLine();
      }
      _finishRendering(ctx, true, deltaTop);
      return ctx;
    }

    // Update lines which will remain untouched
    _renderUntouchedLines(
      ctx,
      _maxI(startLineNumber - ctx.rendLineNumberStart, 0),
      _minI(stopLineNumber - ctx.rendLineNumberStart, ctx.linesLength - 1),
      deltaTop,
      startLineNumber,
    );

    if (ctx.rendLineNumberStart > startLineNumber) {
      // Insert lines before
      final int fromLineNumber = startLineNumber;
      final int toLineNumber =
          _minI(stopLineNumber, ctx.rendLineNumberStart - 1);
      if (fromLineNumber <= toLineNumber) {
        _insertLinesBefore(
            ctx, fromLineNumber, toLineNumber, deltaTop, startLineNumber);
        ctx.linesLength += toLineNumber - fromLineNumber + 1;
      }
    } else if (ctx.rendLineNumberStart < startLineNumber) {
      // Remove lines before
      final int removeCnt =
          _minI(ctx.linesLength, startLineNumber - ctx.rendLineNumberStart);
      if (removeCnt > 0) {
        _removeLinesBefore(ctx, removeCnt);
        ctx.linesLength -= removeCnt;
      }
    }

    ctx.rendLineNumberStart = startLineNumber;

    if (ctx.rendLineNumberStart + ctx.linesLength - 1 < stopLineNumber) {
      // Insert lines after
      final int fromLineNumber = ctx.rendLineNumberStart + ctx.linesLength;
      final int toLineNumber = stopLineNumber;

      if (fromLineNumber <= toLineNumber) {
        _insertLinesAfter(
            ctx, fromLineNumber, toLineNumber, deltaTop, startLineNumber);
        ctx.linesLength += toLineNumber - fromLineNumber + 1;
      }
    } else if (ctx.rendLineNumberStart + ctx.linesLength - 1 > stopLineNumber) {
      // Remove lines after
      final int fromLineNumber =
          _maxI(0, stopLineNumber - ctx.rendLineNumberStart + 1);
      final int toLineNumber = ctx.linesLength - 1;
      final int removeCnt = toLineNumber - fromLineNumber + 1;

      if (removeCnt > 0) {
        _removeLinesAfter(ctx, removeCnt);
        ctx.linesLength -= removeCnt;
      }
    }

    _finishRendering(ctx, false, deltaTop);

    return ctx;
  }

  void _renderUntouchedLines(_RendererContext<T> ctx, int startIndex,
      int endIndex, List<num> deltaTop, int deltaLN) {
    final int rendLineNumberStart = ctx.rendLineNumberStart;
    final List<T> lines = ctx.lines;

    for (int i = startIndex; i <= endIndex; i++) {
      final int lineNumber = rendLineNumberStart + i;
      lines[i].layoutLine(lineNumber, deltaTop[lineNumber - deltaLN] as int,
          _lineHeightForLineNumber(lineNumber));
    }
  }

  void _insertLinesBefore(_RendererContext<T> ctx, int fromLineNumber,
      int toLineNumber, List<num> deltaTop, int deltaLN) {
    final List<T> newLines = <T>[];
    int newLinesLen = 0;
    for (int lineNumber = fromLineNumber;
        lineNumber <= toLineNumber;
        lineNumber++) {
      newLines.add(_lineFactory.createLine());
      newLinesLen++;
    }
    ctx.lines = <T>[...newLines, ...ctx.lines];
  }

  void _removeLinesBefore(_RendererContext<T> ctx, int removeCount) {
    for (int i = 0; i < removeCount; i++) {
      final Object? lineDomNode = ctx.lines[i].getDomNode();
      (lineDomNode as dynamic)?.remove?.call();
    }
    ctx.lines.removeRange(0, removeCount);
  }

  void _insertLinesAfter(_RendererContext<T> ctx, int fromLineNumber,
      int toLineNumber, List<num> deltaTop, int deltaLN) {
    final List<T> newLines = <T>[];
    int newLinesLen = 0;
    for (int lineNumber = fromLineNumber;
        lineNumber <= toLineNumber;
        lineNumber++) {
      newLines.add(_lineFactory.createLine());
      newLinesLen++;
    }
    ctx.lines = <T>[...ctx.lines, ...newLines];
  }

  void _removeLinesAfter(_RendererContext<T> ctx, int removeCount) {
    final int removeIndex = ctx.linesLength - removeCount;

    for (int i = 0; i < removeCount; i++) {
      final Object? lineDomNode = ctx.lines[removeIndex + i].getDomNode();
      (lineDomNode as dynamic)?.remove?.call();
    }
    ctx.lines.removeRange(removeIndex, removeIndex + removeCount);
  }

  void _finishRenderingNewLines(_RendererContext<T> ctx, bool domNodeIsEmpty,
      Object newLinesHTML, List<bool> wasNew) {
    Object html = newLinesHTML;
    if (_ttPolicy != null) {
      html = (_ttPolicy as dynamic).createHTML(newLinesHTML) ?? newLinesHTML;
    }
    final Object? lastChild = (_domNode as dynamic).lastChild;
    if (domNodeIsEmpty || lastChild == null) {
      (_domNode as dynamic).innerHTML = html;
    } else {
      (lastChild as dynamic).insertAdjacentHTML('afterend', html);
    }

    Object? currChild = (_domNode as dynamic).lastChild;
    for (int i = ctx.linesLength - 1; i >= 0; i--) {
      final T line = ctx.lines[i];
      if (wasNew[i]) {
        line.setDomNode(currChild!);
        currChild = (currChild as dynamic).previousSibling;
      }
    }
  }

  void _finishRenderingInvalidLines(_RendererContext<T> ctx,
      Object invalidLinesHTML, List<bool> wasInvalid) {
    final Object hugeDomNode = document.createElement('div');

    Object html = invalidLinesHTML;
    if (_ttPolicy != null) {
      html = (_ttPolicy as dynamic).createHTML(invalidLinesHTML) ?? invalidLinesHTML;
    }
    (hugeDomNode as dynamic).innerHTML = html;

    for (int i = 0; i < ctx.linesLength; i++) {
      final T line = ctx.lines[i];
      if (wasInvalid[i]) {
        final Object source = (hugeDomNode as dynamic).firstChild;
        final Object lineDomNode = line.getDomNode()!;
        (lineDomNode as dynamic).replaceWith(source);
        line.setDomNode(source);
      }
    }
  }

  static final StringBuilder _sb = StringBuilder(100000);

  void _finishRendering(
      _RendererContext<T> ctx, bool domNodeIsEmpty, List<num> deltaTop) {
    final StringBuilder sb = _sb;
    final int linesLength = ctx.linesLength;
    final List<T> lines = ctx.lines;
    final int rendLineNumberStart = ctx.rendLineNumberStart;

    final List<bool> wasNew = <bool>[];
    {
      sb.reset();
      bool hadNewLine = false;

      for (int i = 0; i < linesLength; i++) {
        final T line = lines[i];
        wasNew.add(false);

        final Object? lineDomNode = line.getDomNode();
        if (lineDomNode != null) {
          // line is not new
          continue;
        }

        final int renderedLineNumber = i + rendLineNumberStart;
        final bool renderResult = line.renderLine(
            renderedLineNumber,
            deltaTop[i] as int,
            _lineHeightForLineNumber(renderedLineNumber),
            _viewportData,
            sb);
        if (!renderResult) {
          // line does not need rendering
          continue;
        }

        wasNew[i] = true;
        hadNewLine = true;
      }

      if (hadNewLine) {
        _finishRenderingNewLines(ctx, domNodeIsEmpty, sb.build(), wasNew);
      }
    }

    {
      sb.reset();

      bool hadInvalidLine = false;
      final List<bool> wasInvalid = <bool>[];

      for (int i = 0; i < linesLength; i++) {
        final T line = lines[i];
        wasInvalid.add(false);

        if (wasNew[i]) {
          // line was new
          continue;
        }

        final int renderedLineNumber = i + rendLineNumberStart;
        final bool renderResult = line.renderLine(
            renderedLineNumber,
            deltaTop[i] as int,
            _lineHeightForLineNumber(renderedLineNumber),
            _viewportData,
            sb);
        if (!renderResult) {
          // line does not need rendering
          continue;
        }

        wasInvalid[i] = true;
        hadInvalidLine = true;
      }

      if (hadInvalidLine) {
        _finishRenderingInvalidLines(ctx, sb.build(), wasInvalid);
      }
    }
  }

  int _lineHeightForLineNumber(int lineNumber) =>
      (_viewContext.viewLayout as dynamic)
          .getLineHeightForLineNumber(lineNumber) as int;
}

int _minI(int a, int b) => a < b ? a : b;
int _maxI(int a, int b) => a > b ? a : b;
