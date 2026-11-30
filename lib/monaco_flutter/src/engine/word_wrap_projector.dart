// P2 of docs/monaco_flutter_引擎接管方案.md §4: word wrap, for free.
//
// The component layer renders one view line per model line, with monospace
// column math (`ViewportCoordinates`). Soft wrapping cannot be expressed that
// way at all — a long logical line has to become several rendered lines, with
// column ranges per piece.
//
// The engine already does this: `MonospaceLineBreaksComputerFactory` produces a
// `ModelLineProjectionData` per line, and `createModelLineProjection` turns that
// into a view-line-count plus a view↔model column mapping. This file exposes
// exactly that, without needing an `EditorConfiguration`, a DOM, or a full
// `ViewModel` — so the component layer can adopt wrapping independently of P3.

import 'package:semi_design_flutter/src/monaco/editor/common/config/font_info.dart'
    show FontInfo;
import 'package:semi_design_flutter/src/monaco/editor/common/model_line_projection_data.dart'
    show
        ILineBreaksComputerContext,
        ILineBreaksComputerFactory,
        ModelLineProjectionData;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_events.dart'
    show LineInjectedText;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/model_line_projection.dart'
    show IModelLineProjection, createModelLineProjection;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/monospace_line_breaks_computer.dart'
    show MonospaceLineBreaksComputerFactory;

/// The projected geometry of one model line.
class WrappedLine {
  const WrappedLine({
    required this.modelLineNumber,
    required this.firstViewLine,
    required this.viewLineCount,
  });

  final int modelLineNumber;

  /// 1-based index of this line's first view line.
  final int firstViewLine;

  /// How many view lines the model line occupies (>= 1).
  final int viewLineCount;
}

/// Projects model lines onto view lines using the engine's wrapping algorithm.
///
/// Mirrors `ViewModelLinesFromProjectedModel._constructLines` for the parts that
/// do not depend on folding, decorations, or the editor configuration.
class WordWrapProjector {
  WordWrapProjector({
    required this.wrappingColumn,
    int tabSize = 4,
    String wordBreak = 'normal',
    bool wrapOnEscapedLineFeeds = false,
    bool useTwoCellFullwidthCharacters = false,
  })  : _tabSize = tabSize,
        _wordBreak = wordBreak,
        _wrapOnEscapedLineFeeds = wrapOnEscapedLineFeeds,
        _useTwoCellFullwidth =
            useTwoCellFullwidthCharacters;

  /// Column at which to wrap; `0` means "do not wrap".
  final int wrappingColumn;
  final int _tabSize;
  final String _wordBreak;
  final bool _wrapOnEscapedLineFeeds;
  final bool _useTwoCellFullwidth;

  /// The engine factory. Uses the same break-before/after character sets as the
  /// editor defaults so wrapping breaks at the same places.
  static final MonospaceLineBreaksComputerFactory _factory =
      MonospaceLineBreaksComputerFactory(' \t-', ' \t-');

  /// Projects [lines] (index 0 = model line 1).
  ///
  /// Returns one [WrappedLine] per model line, in order. When [wrappingColumn]
  /// is `0` every line occupies exactly one view line.
  List<WrappedLine> project(List<String> lines, FontInfo fontInfo) {
    if (wrappingColumn <= 0) {
      return <WrappedLine>[
        for (int i = 0; i < lines.length; i++)
          WrappedLine(
              modelLineNumber: i + 1, firstViewLine: i + 1, viewLineCount: 1),
      ];
    }

    final List<ModelLineProjectionData?> breaks =
        _computeBreaks(lines, fontInfo);
    final List<WrappedLine> out = <WrappedLine>[];
    int nextViewLine = 1;
    for (int i = 0; i < lines.length; i++) {
      final IModelLineProjection projection =
          createModelLineProjection(breaks[i], true);
      final int count = projection.getViewLineCount();
      out.add(WrappedLine(
        modelLineNumber: i + 1,
        firstViewLine: nextViewLine,
        viewLineCount: count,
      ));
      nextViewLine += count;
    }
    return out;
  }

  /// Total view lines across [lines].
  int viewLineCount(List<String> lines, FontInfo fontInfo) {
    int total = 0;
    for (final WrappedLine line in project(lines, fontInfo)) {
      total += line.viewLineCount;
    }
    return total;
  }

  List<ModelLineProjectionData?> _computeBreaks(
      List<String> lines, FontInfo fontInfo) {
    final ILineBreaksComputerContext context = _ListLinesContext(lines);
    final ILineBreaksComputerFactory factory = _factory;
    final dynamic computer = factory.createLineBreaksComputer(
      context,
      fontInfo,
      _tabSize,
      wrappingColumn,
      // 1:1: `WrappingIndent.None` is 0 in the engine enum.
      0,
      _wordBreak,
      _wrapOnEscapedLineFeeds,
      _useTwoCellFullwidth,
    );
    for (int i = 0; i < lines.length; i++) {
      computer.addRequest(i + 1, null);
    }
    return (computer.finalize() as List).cast<ModelLineProjectionData?>();
  }
}

/// [ILineBreaksComputerContext] over a plain list of lines.
class _ListLinesContext implements ILineBreaksComputerContext {
  _ListLinesContext(this._lines);

  final List<String> _lines;

  @override
  String getLineContent(int lineNumber) {
    if (lineNumber < 1 || lineNumber > _lines.length) return '';
    return _lines[lineNumber - 1];
  }

  @override
  List<LineInjectedText>? getLineInjectedText(int lineNumber) => null;
}
