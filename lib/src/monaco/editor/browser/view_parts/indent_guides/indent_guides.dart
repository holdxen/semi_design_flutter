// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/view_parts/indent_guides/indentGuides.ts
// (345 lines). Translated 1:1. Do not refactor.
// Adaptations: DOM nodes, RenderingContext and ViewContext are carried by
// `dynamic`; only the pure guide computation/rendering is replayed.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' show ArrayQueue;
import '../../../common/core/position.dart' show Position;
import '../../../common/text_model_guides.dart'
    show HorizontalGuidesState, IndentGuide;
import '../../view/dynamic_view_overlay.dart' show DynamicViewOverlay;

/// 1:1: `class IndentGuidesOverlay extends DynamicViewOverlay`.
class IndentGuidesOverlay extends DynamicViewOverlay {
  IndentGuidesOverlay(dynamic context) {
    _context = context;
    _primaryPosition = null;
    final dynamic options = context.configuration.options;
    final dynamic wrappingInfo = options.get('wrappingInfo');
    final dynamic fontInfo = options.get('fontInfo');
    _spaceWidth = fontInfo.spaceWidth as num;
    _maxIndentLeft = wrappingInfo.wrappingColumn == -1
        ? -1
        : (wrappingInfo.wrappingColumn as num) *
            (fontInfo.typicalHalfwidthCharacterWidth as num);
    _bracketPairGuideOptions = options.get('guides');
    _renderResult = null;
    context.addEventHandler(this);
  }

  late final dynamic _context;
  Position? _primaryPosition;
  num _spaceWidth = 0;
  List<String>? _renderResult;
  num _maxIndentLeft = -1;
  dynamic _bracketPairGuideOptions;

  @override
  void dispose() {
    _context.removeEventHandler(this);
    _renderResult = null;
    super.dispose();
  }

  /// 1:1: `onConfigurationChanged(e)`.
  bool onConfigurationChanged(dynamic e) {
    final dynamic options = _context.configuration.options;
    final dynamic wrappingInfo = options.get('wrappingInfo');
    final dynamic fontInfo = options.get('fontInfo');
    _spaceWidth = fontInfo.spaceWidth as num;
    _maxIndentLeft = wrappingInfo.wrappingColumn == -1
        ? -1
        : (wrappingInfo.wrappingColumn as num) *
            (fontInfo.typicalHalfwidthCharacterWidth as num);
    _bracketPairGuideOptions = options.get('guides');
    return true;
  }

  /// 1:1: `onCursorStateChanged(e)`.
  bool onCursorStateChanged(dynamic e) {
    final Position newPosition =
        (e.selections[0] as dynamic).getPosition() as Position;
    if (!(_primaryPosition?.equals(newPosition) ?? false)) {
      _primaryPosition = newPosition;
      return true;
    }
    return false;
  }

  /// 1:1: event handlers that always request a re-render.
  bool onDecorationsChanged(dynamic e) => true;
  bool onFlushed(dynamic e) => true;
  bool onLinesChanged(dynamic e) => true;
  bool onLinesDeleted(dynamic e) => true;
  bool onLinesInserted(dynamic e) => true;
  bool onScrollChanged(dynamic e) => true;
  bool onTokensChanged(dynamic e) => true;
  bool onZonesChanged(dynamic e) => true;

  @override
  void prepareRender(dynamic ctx) {
    if (_bracketPairGuideOptions.indentation == false &&
        _bracketPairGuideOptions.bracketPairs == false) {
      _renderResult = null;
      return;
    }

    final int visibleStartLineNumber =
        ctx.visibleRange.startLineNumber as int;
    final int visibleEndLineNumber = ctx.visibleRange.endLineNumber as int;
    final num scrollWidth = ctx.scrollWidth as num;

    final List<List<IndentGuide>> indents = getGuidesByLine(
      visibleStartLineNumber,
      visibleEndLineNumber + 1 > (_context.viewModel.getLineCount() as int)
          ? (_context.viewModel.getLineCount() as int)
          : visibleEndLineNumber + 1,
      _primaryPosition,
    );

    final List<String> output = <String>[];
    for (int lineNumber = visibleStartLineNumber;
        lineNumber <= visibleEndLineNumber;
        lineNumber++) {
      final int lineIndex = lineNumber - visibleStartLineNumber;
      final List<IndentGuide> indent = indents[lineIndex];
      String result = '';
      final dynamic startRange = ctx.visibleRangeForPosition(Position(lineNumber, 1));
      final num leftOffset = startRange == null ? 0 : startRange.left as num;
      for (final IndentGuide guide in indent) {
        final num left;
        if (guide.column == -1) {
          left = leftOffset + (guide.visibleColumn - 1) * _spaceWidth;
        } else {
          left = (ctx.visibleRangeForPosition(
                  Position(lineNumber, guide.column)) as dynamic).left as num;
        }
        if (left > scrollWidth || (_maxIndentLeft > 0 && left > _maxIndentLeft)) {
          break;
        }
        final String className = guide.horizontalLine != null
            ? (guide.horizontalLine!.top ? 'horizontal-top' : 'horizontal-bottom')
            : 'vertical';
        final num width;
        if (guide.horizontalLine != null) {
          final dynamic endRange = ctx.visibleRangeForPosition(
              Position(lineNumber, guide.horizontalLine!.endColumn));
          width = (endRange == null ? left + _spaceWidth : endRange.left as num) - left;
        } else {
          width = _spaceWidth;
        }
        result += '<div class="core-guide ${guide.className} $className" '
            'style="left:${left}px;width:${width}px"></div>';
      }
      output.add(result);
    }
    _renderResult = output;
  }

  /// 1:1: `getGuidesByLine(...)`.
  List<List<IndentGuide>> getGuidesByLine(int visibleStartLineNumber,
      int visibleEndLineNumber, Position? activeCursorPosition) {
    final bool bracketPairsEnabled =
        _bracketPairGuideOptions.bracketPairs != false;
    dynamic bracketGuides;
    if (bracketPairsEnabled) {
      final bool horizontal = _bracketPairGuideOptions.bracketPairsHorizontal ==
          true;
      final bool activeHorizontal =
          _bracketPairGuideOptions.bracketPairsHorizontal == 'active';
      bracketGuides = _context.viewModel.getBracketGuidesInRangeByLine(
        visibleStartLineNumber,
        visibleEndLineNumber,
        activeCursorPosition,
        <String, Object?>{
          'highlightActive':
              _bracketPairGuideOptions.highlightActiveBracketPair,
          'horizontalGuides': horizontal
              ? HorizontalGuidesState.Enabled
              : (activeHorizontal
                  ? HorizontalGuidesState.EnabledForActive
                  : HorizontalGuidesState.Disabled),
          'includeInactive': _bracketPairGuideOptions.bracketPairs == true,
        },
      );
    }

    dynamic indentGuides;
    if (_bracketPairGuideOptions.indentation == true) {
      indentGuides = _context.viewModel.getLinesIndentGuides(
          visibleStartLineNumber, visibleEndLineNumber);
    }

    int activeIndentStartLineNumber = 0;
    int activeIndentEndLineNumber = 0;
    int activeIndentLevel = 0;
    if (_bracketPairGuideOptions.highlightActiveIndentation != false &&
        activeCursorPosition != null) {
      final dynamic info = _context.viewModel.getActiveIndentGuide(
          activeCursorPosition.lineNumber,
          visibleStartLineNumber,
          visibleEndLineNumber);
      activeIndentStartLineNumber = info.startLineNumber as int;
      activeIndentEndLineNumber = info.endLineNumber as int;
      activeIndentLevel = info.indent as int;
    }

    final int indentSize =
        (_context.viewModel.model.getOptions().indentSize as num).toInt();
    final List<List<IndentGuide>> result = <List<IndentGuide>>[];
    for (int lineNumber = visibleStartLineNumber;
        lineNumber <= visibleEndLineNumber;
        lineNumber++) {
      final List<IndentGuide> lineGuides = <IndentGuide>[];
      result.add(lineGuides);
      final List<dynamic> bracketGuidesInLine = bracketGuides == null
          ? <dynamic>[]
          : (lineNumber - visibleStartLineNumber >= 0 &&
                  lineNumber - visibleStartLineNumber <
                      (bracketGuides as List<dynamic>).length
              ? (bracketGuides[lineNumber - visibleStartLineNumber]
                      as List<dynamic>? ??
                  <dynamic>[])
              : <dynamic>[]);
      final ArrayQueue<dynamic> queue = ArrayQueue<dynamic>(bracketGuidesInLine);
      final int indentGuidesInLine = indentGuides == null
          ? 0
          : (lineNumber - visibleStartLineNumber >= 0 &&
                  lineNumber - visibleStartLineNumber <
                      (indentGuides as List<dynamic>).length
              ? (indentGuides[lineNumber - visibleStartLineNumber] as int? ?? 0)
              : 0);

      for (int indentLvl = 1; indentLvl <= indentGuidesInLine; indentLvl++) {
        final int indentGuide = (indentLvl - 1) * indentSize + 1;
        final bool isActive =
            (_bracketPairGuideOptions.highlightActiveIndentation == 'always' ||
                    bracketGuidesInLine.isEmpty) &&
                activeIndentStartLineNumber <= lineNumber &&
                lineNumber <= activeIndentEndLineNumber &&
                indentLvl == activeIndentLevel;
        final List<dynamic>? taken = queue.takeWhile((dynamic g) =>
            (g.visibleColumn as int) < indentGuide);
        if (taken != null) {
          lineGuides.addAll(taken.cast<IndentGuide>());
        }
        final dynamic peeked = queue.peek();
        if (peeked == null ||
            peeked.visibleColumn != indentGuide ||
            peeked.horizontalLine != null) {
          lineGuides.add(IndentGuide(
            indentGuide,
            -1,
            'core-guide-indent lvl-${(indentLvl - 1) % 30}' +
                (isActive ? ' indent-active' : ''),
            null,
            -1,
            -1,
          ));
        }
      }
      final List<dynamic>? rest = queue.takeWhile((dynamic g) => true);
      if (rest != null) {
        lineGuides.addAll(rest.cast<IndentGuide>());
      }
    }
    return result;
  }

  @override
  String render(int startLineNumber, int lineNumber) {
    if (_renderResult == null) {
      return '';
    }
    final int lineIndex = lineNumber - startLineNumber;
    if (lineIndex < 0 || lineIndex >= _renderResult!.length) {
      return '';
    }
    return _renderResult![lineIndex];
  }
}
