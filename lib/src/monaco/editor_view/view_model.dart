// ViewModel: the projection from model lines to view lines.
//
// 1:1 reference: `src/vs/editor/common/viewModel/viewModelImpl.ts` plus
// `viewModelLines.ts`. This is the layer the current code is missing: today the
// viewport treats "model line" and "view line" as the same number, which is only
// true when nothing is folded and nothing wraps.
//
// What this layer owns:
//   * **folding** — a collapsed region hides its body, so one view line can stand
//     for several model lines;
//   * **wrapping** — a long model line splits across several view lines, so
//     several view lines can stand for one model line;
//   * **the mapping** between the two coordinate spaces, in both directions.
//
// What it does not own: pixels. `ViewLayout` turns view-line numbers into vertical
// offsets; this file only decides *which* view lines exist and what they contain.
//
// The two directions are the whole contract:
//   modelToView  → needed to scroll the caret into view after an edit
//   viewToModel  → needed to hit-test a click and to paint a row

import 'dart:math' as math;

import '../controller/editor_options.dart' show MonacoWrappingIndent;
import '../textbuffer/folding_model.dart' show FoldingRegion;
import '../textbuffer/document.dart' show DocumentContentChange;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'text_model.dart';
import 'view_zones.dart' show PositionAffinity;

// `FoldingRegion` is re-exported so a caller that only touches the view layer does not
// have to import the buffer package for it. There is exactly one class: the folding
// model's, which carries the collapsed flag. An earlier draft declared a second one here
// with the same name and no flag, and the two promptly disagreed about what a fold is.
export '../textbuffer/folding_model.dart' show FoldingRegion;

/// One view line: what a row shows and where it came from.
class ViewLine {
  ViewLine({
    required this.viewLineNumber,
    required this.modelLineNumber,
    required this.content,
    required this.startColumn,
    required this.endColumn,
    this.continuesWrappedLine = false,
    this.isCollapsedFoldStart = false,
    this.indent = 0,
  });

  /// 1-based index in view space. Mutable so an incremental identity update can
  /// shift the rows below an insertion without reallocating every row.
  int viewLineNumber;

  /// 1-based model line this row shows.
  int modelLineNumber;

  /// The text slice to render (a whole model line, or one wrap segment).
  final String content;

  /// Model columns of this row's **characters**, inclusive on both ends.
  ///
  /// The cursor columns of the row are one wider: `startColumn .. endColumn + 1`.
  /// That trailing position is the wrap boundary, and it is owned by *this* row,
  /// not the next one — a caret after `d` in `abcd` is drawn at the end of the
  /// first row. Monaco has the same rule and additionally records a
  /// `PositionAffinity` so an edit at the boundary knows which side to keep.
  final int startColumn;
  final int endColumn;

  /// Whether the *next* view line continues this same model line.
  final bool continuesWrappedLine;

  /// Whether this row is the visible head of a collapsed fold.
  final bool isCollapsedFoldStart;

  /// Visual indentation (in columns) prepended to a wrapped continuation row.
  final int indent;

  @override
  String toString() =>
      'ViewLine(v$viewLineNumber <- m$modelLineNumber, '
      '"${content.length > 12 ? '${content.substring(0, 12)}…' : content}")';
}

/// Projects model lines onto view lines.
///
/// Rebuilds eagerly on change: a projection of a 100k-line file with no folds and
/// no wrapping is just an identity list, and the eager rebuild is what makes the
/// mapping O(1) during paint. Incremental projection (Monaco's
/// `onModelLinesDeleted` / `LinesInserted`) is a later optimisation with the same
/// observable behaviour.
class ViewModel {
  ViewModel(this.model) {
    model.attach();
    model.onDidChangeContent(_onModelChanged);
    _rebuild();
  }

  final TextModel model;

  /// Wrap column in characters; `0` disables wrapping.
  ///
  /// 1:1: `EditorOption.wordWrapColumn` after the viewport has been divided by the
  /// character width.
  int get wrapColumn => _wrapColumn;
  int _wrapColumn = 0;

  MonacoWrappingIndent _wrappingIndent = MonacoWrappingIndent.none;
  int _tabSize = 4;

  void setWrappingIndent(MonacoWrappingIndent indent) {
    if (indent == _wrappingIndent) return;
    _wrappingIndent = indent;
    _dirty = true;
    _rebuild();
  }

  void setTabSize(int tabSize) {
    final int value = tabSize <= 0 ? 4 : tabSize;
    if (value == _tabSize) return;
    _tabSize = value;
    _dirty = true;
    _rebuild();
  }

  /// Sets the wrap column and rebuilds when it changed.
  ///
  /// 1:1: `ViewModel.setWrappingSettings`.
  void setWrapColumn(int column) {
    if (column == _wrapColumn) return;
    _wrapColumn = column < 0 ? 0 : column;
    _dirty = true;
    _rebuild();
  }

  /// The collapsed folds, keyed by their start line.
  final Map<int, FoldingRegion> _collapsed = <int, FoldingRegion>{};

  /// Arbitrary hidden model lines, keyed by their `source`
  /// (`HiddenAreasModel.hiddenAreas`, `viewModelImpl.ts:1395`).
  ///
  /// Unlike a collapsed fold this has **no visible head row**: the caller hides
  /// the whole range. The diff editor uses it for unchanged regions
  /// (`hideUnchangedRegionsFeature.ts` calls `setHiddenAreas` on both inner
  /// editors), where the first line of the range is hidden as well.
  ///
  /// One entry per caller: a `setHiddenAreas` call replaces only its own
  /// source's lines and leaves every other source untouched, exactly like
  /// upstream's `Map<unknown, Range[]>`. A caller that passes no `source`
  /// shares the `null` entry (upstream's `undefined` key).
  final Map<Object?, Set<int>> _hiddenAreaSources = <Object?, Set<int>>{};

  /// The union of every entry of [_hiddenAreaSources] — what the projection
  /// actually hides. Cached so [hiddenAreas] and `_rebuild` stay cheap and so
  /// "did the merged set change?" is a single comparison
  /// (`viewModelImpl.ts:601` compares the merged ranges by identity).
  Set<int> _hiddenAreaLines = const <int>{};

  /// Sets arbitrary hidden model line ranges and rebuilds when they changed.
  ///
  /// 1:1: `ViewModel.setHiddenAreas(areas, source, forceUpdate)`
  /// (`viewModelImpl.ts:599-633`). `areas` are 1-based model ranges
  /// `[startLineNumber, endLineNumberExclusive)`; every line inside them is
  /// projected away — it gets no view line of its own
  /// (`_modelToViewFirst[line] == -1`), and [modelToViewLine] maps it to the
  /// nearest visible line above, the same way a collapsed fold's body lines
  /// behave.
  ///
  /// [source] keys this caller's contribution (upstream's per-source
  /// `hiddenAreasModel`), so a second caller can replace its own ranges
  /// without disturbing the first one's.
  ///
  /// [forceUpdate] rebuilds even when nothing changed, for the upstream case
  /// documented at `viewModelImpl.ts:595-598` ("the model might have changed,
  /// which resets the hidden areas, but not the last cached value").
  ///
  /// Returns whether the line mapping changed — the boolean upstream gets from
  /// `viewModelLines.setHiddenAreas`, which gates `HiddenAreasChangedEvent`
  /// (`viewModelImpl.ts:630-632`): `false` means the visible projection is
  /// exactly what it was, even when [forceUpdate] forced a rebuild.
  bool setHiddenAreas(
    Iterable<({int startLineNumber, int endLineNumberExclusive})> areas, {
    Object? source,
    bool forceUpdate = false,
  }) {
    final Set<int> next = <int>{};
    for (final ({int startLineNumber, int endLineNumberExclusive}) area
        in areas) {
      for (
        int line = area.startLineNumber;
        line < area.endLineNumberExclusive;
        line++
      ) {
        next.add(line);
      }
    }
    final Set<int>? existing = _hiddenAreaSources[source];
    if (existing != null && _sameHiddenLines(existing, next)) {
      // This source's ranges are byte-identical to what it already had, so the
      // merged set cannot have moved either (`HiddenAreasModel.setHiddenAreas`
      // returns before setting `shouldRebuild`, and `getMergedRanges` then
      // hands back the same array). Only `forceUpdate` still rebuilds.
      if (!forceUpdate) return false;
      _dirty = true;
      _rebuild();
      return false;
    }
    _hiddenAreaSources[source] = next;
    final Set<int> merged = <int>{
      for (final Set<int> lines in _hiddenAreaSources.values) ...lines,
    };
    // `viewModelLines.ts:246-249` (`if (!hasVisibleLine) {
    // // Cannot have everything be hidden => reveal everything!
    // this.setHiddenAreas([]); }`): when the merged ranges cover every model
    // line, upstream reveals everything by clearing the effective hidden
    // ranges (`hiddenAreasDecorationIds`) while the per-source ranges stay
    // recorded. Mirror that: a stale range left over from a previous, longer
    // document cannot leave the current document with an empty projection.
    final Set<int> effective = _hidesEveryModelLine(merged)
        ? const <int>{}
        : merged;
    final bool changed = !_sameHiddenLines(_hiddenAreaLines, effective);
    if (!changed && !forceUpdate) return false;
    _hiddenAreaLines = effective;
    _dirty = true;
    _rebuild();
    return changed;
  }

  /// Whether [lines] covers every line of the current model (and the model has
  /// at least one line). Out-of-range line numbers cannot hide a line.
  bool _hidesEveryModelLine(Set<int> lines) {
    final int lineCount = model.getLineCount();
    if (lineCount <= 0 || lines.isEmpty) return false;
    for (int line = 1; line <= lineCount; line++) {
      if (!lines.contains(line)) return false;
    }
    return true;
  }

  /// The explicitly hidden model lines (see [setHiddenAreas]) — the merged
  /// union of every source.
  Set<int> get hiddenAreas => _hiddenAreaLines;

  /// 1:1: `ViewModel.getHiddenAreas()` (`viewModelImpl.ts:654-656` ->
  /// `viewModelLines.ts:172`): the merged explicit hidden areas as ranges.
  ///
  /// Upstream stores `normalizeLineRanges`' output (`viewModelLines.ts:1035-
  /// 1060`), which sorts the ranges, merges overlapping/adjacent runs and
  /// rewrites every run to `Range(start, 1, end, 1)` — so the columns are
  /// always `1..1` whatever the caller passed to [setHiddenAreas], and folded
  /// lines are *not* included (folding is not a hidden-area decoration).
  List<Range> getHiddenAreas() {
    if (_hiddenAreaLines.isEmpty) return const <Range>[];
    final List<int> lines = _hiddenAreaLines.toList()..sort();
    final List<Range> out = <Range>[];
    int start = lines.first;
    int end = lines.first;
    for (final int line in lines.skip(1)) {
      if (line == end + 1) {
        end = line;
        continue;
      }
      out.add(Range(start, 1, end, 1));
      start = line;
      end = line;
    }
    out.add(Range(start, 1, end, 1));
    return out;
  }

  static bool _sameHiddenLines(Set<int> a, Set<int> b) {
    if (a.length != b.length) return false;
    for (final int line in a) {
      if (!b.contains(line)) return false;
    }
    return true;
  }

  /// Sets the fold regions and rebuilds when the collapsed set changed.
  ///
  /// 1:1: `ViewModel.setHiddenAreas` driven by the folding model. Only *collapsed*
  /// regions matter for projection, so the API takes exactly those.
  void setCollapsedRegions(Iterable<FoldingRegion> regions) {
    final Map<int, FoldingRegion> next = <int, FoldingRegion>{};
    for (final FoldingRegion region in regions) {
      // The parameter means exactly what it says: these regions are collapsed. It does
      // not consult `region.isCollapsed`, because that flag lives on the folding model's
      // shared type and a caller passing a hand-built list would reasonably leave it at
      // its default — filtering on it turned every such list into "nothing is folded",
      // which is what broke nine existing tests when this was first written.
      if (region.endLine > region.startLine) next[region.startLine] = region;
    }
    if (_sameRegions(_collapsed, next)) return;
    _collapsed
      ..clear()
      ..addAll(next);
    _dirty = true;
    _rebuild();
  }

  /// The collapsed folds currently projected.
  List<FoldingRegion> get collapsedRegions =>
      List<FoldingRegion>.unmodifiable(_collapsed.values);

  static bool _sameRegions(
    Map<int, FoldingRegion> a,
    Map<int, FoldingRegion> b,
  ) {
    if (a.length != b.length) return false;
    for (final int key in a.keys) {
      if (!b.containsKey(key) || b[key] != a[key]) return false;
    }
    return true;
  }

  // ---------------------------------------------------------------------------
  // Projection
  // ---------------------------------------------------------------------------

  List<ViewLine> _lines = const <ViewLine>[];
  List<int> _modelToViewFirst = const <int>[];

  bool _dirty = true;

  /// Whether a rebuild is pending (the view uses this to know it must relayout).
  bool get isDirty => _dirty;

  /// Clears the dirty flag after the view has consumed the projection.
  void markClean() => _dirty = false;

  void _onModelChanged(TextModelContentChangedEvent event) {
    _dirty = true;
    // `viewModelImpl.ts:359-363` (`RawContentChangedType.Flush`):
    // `this._lines.onModelFlushed()` clears the hidden-area decorations, and
    // the flushed event is followed by `ViewFlushedEvent` — every view state
    // derived from model coordinates is dropped (a whole-document `setValue`
    // is a new document for the projection). The port's `ViewModel` outlives
    // a `Document.setValue` / controller `value=` replacement, so without this
    // reset the previous content's hidden ranges and folds are applied to the
    // new lines (a shorter document can end up with an empty projection, making
    // `_lineAt` call `.last` on an empty list).
    if (event.isFlush) {
      _hiddenAreaSources.clear();
      _hiddenAreaLines = const <int>{};
      _collapsed.clear();
      _rebuild();
      return;
    }
    // Fast path: with no folds and no wrapping, view lines are an identity
    // projection of model lines. A single change can then update only the
    // affected rows instead of rebuilding all 100k rows on every keystroke.
    // Multi-span edits, folds and wrapping still take the full rebuild path.
    if (_collapsed.isEmpty &&
        _hiddenAreaLines.isEmpty &&
        _wrapColumn == 0 &&
        event.changes.length == 1 &&
        _applyIdentityChange(event.changes.single)) {
      return;
    }
    _rebuild();
  }

  /// Incrementally updates the identity projection for one content change.
  ///
  /// Returns false (so the caller falls back to [_rebuild]) when the change's
  /// old-coordinate range is inconsistent with the current projection. That can
  /// happen when an event was built against an older model state.
  bool _applyIdentityChange(DocumentContentChange change) {
    final int oldLineCount = _lines.length;
    final int startLine = change.range.startLineNumber;
    final int endLine = change.range.endLineNumber;
    if (startLine < 1 || endLine < startLine || endLine > oldLineCount) {
      return false;
    }
    final String insertedText = change.text;
    int insertedNewlines = 0;
    for (int i = 0; i < insertedText.length; i++) {
      if (insertedText.codeUnitAt(i) == 0x0A) insertedNewlines++;
    }
    final int newEndLine = startLine + insertedNewlines;
    final int delta = newEndLine - endLine;
    final int newLineCount = model.getLineCount();
    if (newLineCount != oldLineCount + delta) return false;

    final List<ViewLine> replacement = <ViewLine>[];
    for (int line = startLine; line <= newEndLine; line++) {
      final String content = model.getLineContent(line);
      replacement.add(
        ViewLine(
          viewLineNumber: line,
          modelLineNumber: line,
          content: content,
          startColumn: 1,
          endColumn: content.length,
        ),
      );
    }

    if (delta == 0 && replacement.length == endLine - startLine + 1) {
      for (int i = 0; i < replacement.length; i++) {
        _lines[startLine - 1 + i] = replacement[i];
      }
    } else {
      _lines.removeRange(startLine - 1, endLine);
      _lines.insertAll(startLine - 1, replacement);
      // Rows below the edit keep their objects but shift both line numbers.
      // `viewLineNumber` is always index + 1 in the identity projection.
      for (int i = newEndLine; i < _lines.length; i++) {
        _lines[i]
          ..viewLineNumber = i + 1
          ..modelLineNumber = i + 1;
      }
      // In identity mode model line m maps to view line m. Rebuilding this
      // int list is far cheaper than rebuilding the ViewLine list.
      _modelToViewFirst = List<int>.generate(newLineCount + 1, (int i) => i);
    }
    return true;
  }

  void _rebuild() {
    final int modelLineCount = model.getLineCount();
    final List<ViewLine> lines = <ViewLine>[];
    final List<int> firstViewOfModel = List<int>.filled(modelLineCount + 1, -1);

    int viewLineNumber = 0;
    int modelLine = 1;

    while (modelLine <= modelLineCount) {
      // `setHiddenAreas`: the line is projected away completely (no head row).
      if (_hiddenAreaLines.contains(modelLine)) {
        firstViewOfModel[modelLine] = -1;
        modelLine++;
        continue;
      }
      final FoldingRegion? fold = _collapsed[modelLine];
      final bool isFoldHead = fold != null;

      firstViewOfModel[modelLine] = viewLineNumber + 1;

      final String content = model.getLineContent(modelLine);
      final List<({int start, int end, String text, int indent})> segments =
          _segment(content);

      for (int i = 0; i < segments.length; i++) {
        viewLineNumber++;
        lines.add(
          ViewLine(
            viewLineNumber: viewLineNumber,
            modelLineNumber: modelLine,
            content: segments[i].text,
            startColumn: segments[i].start,
            endColumn: segments[i].end,
            continuesWrappedLine: i < segments.length - 1,
            isCollapsedFoldStart: isFoldHead && i == 0,
            indent: segments[i].indent,
          ),
        );
      }

      if (isFoldHead) {
        // The fold's body lines have no view lines at all, so mark them as
        // mapping to the head (a click on the head region clamps there).
        for (
          int hidden = modelLine + 1;
          hidden <= fold.endLine && hidden <= modelLineCount;
          hidden++
        ) {
          firstViewOfModel[hidden] = -1;
        }
        modelLine = fold.endLine + 1;
        continue;
      }

      modelLine++;
    }

    _lines = lines;
    _modelToViewFirst = firstViewOfModel;
    // `viewModelLines.ts:441-447` (`_ensureAtLeastOneVisibleLine`): a model
    // with rows must never project to zero view lines. Folds and explicit
    // hidden areas can otherwise hide everything (`setCollapsedRegions` has no
    // upstream equivalent that checks this, and a stale range can outlive a
    // content change it was not meant for). When nothing is visible, reveal
    // the first model line, exactly like upstream.
    if (_lines.isEmpty && modelLineCount > 0) {
      final String content = model.getLineContent(1);
      _lines = <ViewLine>[
        ViewLine(
          viewLineNumber: 1,
          modelLineNumber: 1,
          content: content,
          startColumn: 1,
          endColumn: content.length,
        ),
      ];
      _modelToViewFirst[1] = 1;
    }
  }

  /// Splits [content] into wrap segments.
  ///
  /// 1:1: the monospace line-breaks computer's behaviour at its simplest — break
  /// at the column, preferring the last space before it. Empty content still yields
  /// one segment so an empty line occupies a row.
  List<({int start, int end, String text, int indent})> _segment(
    String content,
  ) {
    if (_wrapColumn <= 0 || content.length <= _wrapColumn) {
      return <({int start, int end, String text, int indent})>[
        (start: 1, end: content.length, text: content, indent: 0),
      ];
    }

    final int continuationIndent = _continuationIndent(content);
    final List<({int start, int end, String text, int indent})> out =
        <({int start, int end, String text, int indent})>[];
    int offset = 0;
    while (offset < content.length) {
      final int remaining = content.length - offset;
      final int indent = offset == 0 ? 0 : continuationIndent;
      final int available = math.max(1, _wrapColumn - indent);
      final int take = remaining <= available ? remaining : available;

      if (take == remaining) {
        out.add((
          start: offset + 1,
          end: content.length,
          text: content.substring(offset),
          indent: indent,
        ));
        break;
      }

      // Prefer breaking after a space inside the window.
      final int windowEnd = offset + take;
      int breakAt = windowEnd;
      for (int i = windowEnd - 1; i > offset; i--) {
        if (content.codeUnitAt(i) == 0x20) {
          breakAt = i + 1; // keep the space on the first segment
          break;
        }
      }
      if (breakAt <= offset) breakAt = windowEnd;

      out.add((
        start: offset + 1,
        end: breakAt,
        text: content.substring(offset, breakAt),
        indent: indent,
      ));
      offset = breakAt;
    }

    return out;
  }

  /// 1:1: `computeWrappedTextIndentLength`.
  int _continuationIndent(String content) {
    if (_wrappingIndent == MonacoWrappingIndent.none || _wrapColumn <= 0) {
      return 0;
    }
    int firstNonWhitespace = 0;
    while (firstNonWhitespace < content.length) {
      final int c = content.codeUnitAt(firstNonWhitespace);
      if (c == 0x20 || c == 0x09) {
        firstNonWhitespace++;
      } else {
        break;
      }
    }
    if (firstNonWhitespace == content.length) return 0;

    int width = 0;
    for (int i = 0; i < firstNonWhitespace; i++) {
      final int c = content.codeUnitAt(i);
      width += c == 0x09 ? _tabWidth(width) : 1;
    }
    final int additionalTabs = switch (_wrappingIndent) {
      MonacoWrappingIndent.deepIndent => 2,
      MonacoWrappingIndent.indent => 1,
      _ => 0,
    };
    for (int i = 0; i < additionalTabs; i++) {
      width += _tabWidth(width);
    }
    // Force sticking to the beginning when only the indentation would fit.
    if (width + 1 > _wrapColumn) return 0;
    return width;
  }

  int _tabWidth(int column) => _tabSize - (column % _tabSize);

  // ---------------------------------------------------------------------------
  // Queries
  // ---------------------------------------------------------------------------

  /// 1:1: `getLineCount()` — **view** lines.
  int getLineCount() => _lines.length;

  /// 1:1: `getLineContent(viewLineNumber)`.
  String getLineContent(int viewLineNumber) => _lineAt(viewLineNumber).content;

  /// The full projection of one view line.
  ViewLine getLine(int viewLineNumber) => _lineAt(viewLineNumber);

  ViewLine _lineAt(int viewLineNumber) {
    if (viewLineNumber < 1) return _lines.first;
    if (viewLineNumber > _lines.length) return _lines.last;
    return _lines[viewLineNumber - 1];
  }

  /// 1:1: `getModelLineNumber(viewLineNumber)`.
  int getModelLineNumber(int viewLineNumber) =>
      _lineAt(viewLineNumber).modelLineNumber;

  /// 1:1: `getViewLineNumberOfModelPosition(modelLineNumber, modelColumn)`.
  ///
  /// Returns the view line containing that model position. Hidden lines map to the
  /// nearest visible line above them, matching Monaco's behaviour when navigating
  /// into a fold.
  int modelToViewLine(int modelLineNumber, [int modelColumn = 1]) {
    final int clamped = modelLineNumber.clamp(1, model.getLineCount());

    // Find the nearest visible model line at or above the target.
    int line = clamped;
    while (line > 1 && _modelToViewFirst[line] < 0) {
      line--;
    }

    final int firstView = _modelToViewFirst[line];
    if (firstView < 0) {
      // Only possible for a fully collapsed document: fall back to view line 1.
      return 1;
    }

    // `line` may still be wrapped: pick the segment whose *cursor* range contains
    // the column. A segment's characters cover `[startColumn, endColumn]`, and its
    // trailing cursor position is `endColumn + 1` (see [ViewLine.endColumn]), so
    // the segment owns `[startColumn, endColumn + 1]`.
    int view = firstView;
    while (view < _lines.length &&
        _lines[view - 1].modelLineNumber == line &&
        modelColumn > _lines[view - 1].endColumn + 1) {
      view++;
    }
    if (view > _lines.length) view = _lines.length;
    if (_lines[view - 1].modelLineNumber != line) view--;
    return view;
  }

  /// 1:1: `convertViewPositionToModelPosition(position)`.
  ///
  /// A view line's cursor columns run `1 .. content.length + 1`, so the model
  /// column is `startColumn + (viewColumn - 1)`. For a wrapped row the position
  /// after its last character lands on the next segment's first column, which is
  /// consistent with [modelToViewLine] putting that column on the *next* row.
  Position viewToModelPosition(Position viewPosition) {
    final ViewLine line = _lineAt(viewPosition.lineNumber);
    final int columnOffset = (viewPosition.column - 1).clamp(
      0,
      line.content.length,
    );
    return Position(line.modelLineNumber, line.startColumn + columnOffset);
  }

  /// 1:1: `convertViewRangeToModelRange(range)`.
  Range viewToModelRange(Range viewRange) {
    final Position start = viewToModelPosition(
      Position(viewRange.startLineNumber, viewRange.startColumn),
    );
    final Position end = viewToModelPosition(
      Position(viewRange.endLineNumber, viewRange.endColumn),
    );
    return Range(start.lineNumber, start.column, end.lineNumber, end.column);
  }

  /// 1:1: `convertModelPositionToViewPosition(position, affinity)`.
  ///
  /// Without [affinity] (or with `PositionAffinity.left`), a wrap boundary
  /// keeps this port's default and stays on the preceding row. With
  /// `PositionAffinity.right` or `PositionAffinity.leftOfInjectedText`, a wrap
  /// boundary moves to column 1 of the following wrapped row, matching
  /// `modelLineProjectionData.ts:142-145` (`offsetInInputWithInjectionsToOutput
  /// Position` checks `affinity === PositionAffinity.Left` strictly; other
  /// affinities fall into the `else` branch). Injected-text offsets inside an
  /// unwrapped line are handled by the host column metrics, not here.
  Position modelToViewPosition(
    Position modelPosition, {
    PositionAffinity? affinity,
  }) {
    int viewLine = modelToViewLine(
      modelPosition.lineNumber,
      modelPosition.column,
    );
    if (affinity != null &&
        affinity != PositionAffinity.left &&
        modelPosition.column > 1 &&
        viewLine < viewLineCount) {
      final ViewLine current = _lineAt(viewLine);
      final ViewLine next = _lineAt(viewLine + 1);
      if (next.modelLineNumber == current.modelLineNumber &&
          current.endColumn + 1 == modelPosition.column) {
        viewLine += 1;
      }
    }
    final ViewLine line = _lineAt(viewLine);
    final int columnOffset = (modelPosition.column - line.startColumn).clamp(
      0,
      line.content.length,
    );
    return Position(viewLine, columnOffset + 1);
  }

  /// 1:1: `getVisibleRanges()` — one range per visible run of view lines.
  List<Range> getVisibleRanges() {
    if (_lines.isEmpty) return <Range>[Range(1, 1, 1, 1)];
    return <Range>[Range(1, 1, _lines.length, getLineMaxColumn(_lines.length))];
  }

  /// 1:1: `getLineMaxColumn(viewLineNumber)`.
  int getLineMaxColumn(int viewLineNumber) =>
      _lineAt(viewLineNumber).content.length + 1;

  /// Total view lines, i.e. what `ViewLayout` must position.
  int get viewLineCount => _lines.length;

  void dispose() {
    model.removeOnDidChangeContent(_onModelChanged);
  }

  /// The projection, for tests and for a later incremental renderer.
  List<ViewLine> get viewLines => List<ViewLine>.unmodifiable(_lines);
}
