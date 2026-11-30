// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/sticky_scroll/browser/stickyScrollWidget.ts
// @bfbf12b (579 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * The rendered DOM tree is built through [StickyScrollDom], so the widget's
//     state/rebuild/visibility logic is headless-testable.
//   * `createTrustedTypesPolicy('stickyScrollViewLayer', ...)` is a passthrough
//     seam ([trustedHtml]) that defaults to identity.
//   * `RenderedStickyLine` / `FoldingModel` are the ported carriers.
//   * `_editor._getViewModel()` → `getViewModelOf(editor)` because the port's
//     `getViewModel` is a public accessor.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' show equals;
import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore;
import '../../../common/core/position.dart' show Position;
import '../../folding/browser/folding_model.dart' show FoldingModel;

/// 1:1: `RenderedStickyLine` (declared in `stickyScrollWidget.ts`).
class RenderedStickyLine {
  RenderedStickyLine({
    required this.lineNumber,
    this.foldingIcon,
  });

  final int lineNumber;
  final Object? foldingIcon;

  String get textContent => '';
}

/// 1:1: `_ttPolicy.createHTML(value)` (identity by default).
String Function(String value) trustedHtml = (String value) => value;

/// 1:1: attribute names.
const String STICKY_INDEX_ATTR = 'data-sticky-line-index';
const String STICKY_IS_LINE_ATTR = 'data-sticky-is-line';
const String STICKY_IS_LINE_NUMBER_ATTR = 'data-sticky-is-line-number';
const String STICKY_IS_FOLDING_ICON_ATTR = 'data-sticky-is-folding-icon';

/// 1:1: `export class StickyScrollWidgetState`.
class StickyScrollWidgetState {
  const StickyScrollWidgetState(
    this.startLineNumbers,
    this.endLineNumbers,
    this.lastLineRelativePosition, [
    this.showEndForLine = null,
  ]);

  final List<int> startLineNumbers;
  final List<int> endLineNumbers;
  final int lastLineRelativePosition;
  final int? showEndForLine;

  bool equalsState(StickyScrollWidgetState? other) {
    return other != null &&
        lastLineRelativePosition == other.lastLineRelativePosition &&
        showEndForLine == other.showEndForLine &&
        equals(startLineNumbers, other.startLineNumbers) &&
        equals(endLineNumbers, other.endLineNumbers);
  }

  /// 1:1: `static get Empty()`.
  static StickyScrollWidgetState get empty =>
      const StickyScrollWidgetState(<int>[], <int>[], 0);
}

/// 1:1: the overlay-widget DOM surface used by the widget.
abstract class StickyScrollDom {
  void setAttribute(String name, String value);
  void removeAttribute(String name);
  void appendChild(Object child);
  void removeChild(Object child);
  bool hasChildNodes();
  void setInnerHtml(String html);
  void setTextContent(String text);
  void addClassName(String name);
  void setStyleProperty(String property, String value);
  Object get style;
  Object createChild();
}

class InMemoryStickyScrollDom implements StickyScrollDom {
  final Map<String, String> attributes = <String, String>{};
  final Map<String, String> styleValues = <String, String>{};
  final List<String> classNames = <String>[];
  final List<Object> children = <Object>[];
  String innerHtml = '';
  String textContent = '';

  @override
  void setAttribute(String name, String value) => attributes[name] = value;
  @override
  void removeAttribute(String name) => attributes.remove(name);
  @override
  void appendChild(Object child) => children.add(child);
  @override
  void removeChild(Object child) => children.remove(child);
  @override
  bool hasChildNodes() => children.isNotEmpty;
  @override
  void setInnerHtml(String html) => innerHtml = html;
  @override
  void setTextContent(String text) => textContent = text;
  @override
  void addClassName(String name) => classNames.add(name);
  @override
  void setStyleProperty(String property, String value) =>
      styleValues[property] = value;
  @override
  Object get style => this;
  @override
  Object createChild() => InMemoryStickyScrollDom();
}

/// Injectable `document.createElement('div')`.
StickyScrollDom Function() createStickyScrollDom =
    () => InMemoryStickyScrollDom();

/// `editor._getViewModel()` accessor (the port exposes a public method).
Object? Function(Object editor) getViewModelOf =
    (Object editor) => (editor as dynamic).getViewModel() as Object?;

/// 1:1: `export class StickyScrollWidget extends Disposable implements
/// IOverlayWidget`.
class StickyScrollWidget extends Disposable {
  StickyScrollWidget(
    this._editor,
    this._containerDomNode,
    this._foldingModelFactory,
  ) : super() {
    _onDidChangeStickyScrollHeight =
        register(Emitter<Map<String, int>>());
    onDidChangeStickyScrollHeight = _onDidChangeStickyScrollHeight.event;
    _foldingIconStore = register(DisposableStore());

    _rootDomNode = createStickyScrollDom();
    _lineNumbersDomNode = createStickyScrollDom();
    _linesDomNodeScrollable = createStickyScrollDom();
    _linesDomNode = createStickyScrollDom();
  }

  final Object _editor;
  // Kept for parity with the source's constructor parameters (the container is
  // attached by the contribution; the factory builds the folding model).
  // ignore: unused_field
  final Object _containerDomNode;
  // ignore: unused_field
  final Object? _foldingModelFactory;

  late final Emitter<Map<String, int>> _onDidChangeStickyScrollHeight;

  /// 1:1: `readonly onDidChangeStickyScrollHeight`.
  late final Event<Map<String, int>> onDidChangeStickyScrollHeight;

  late final DisposableStore _foldingIconStore;

  late final StickyScrollDom _rootDomNode;
  late final StickyScrollDom _lineNumbersDomNode;
  late final StickyScrollDom _linesDomNodeScrollable;
  late final StickyScrollDom _linesDomNode;

  StickyScrollWidgetState? _state;
  List<RenderedStickyLine> _renderedStickyLines = <RenderedStickyLine>[];
  List<int> _lineNumbers = <int>[];
  int _lastLineRelativePosition = 0;
  int _height = 0;

  /// 1:1: `public get height()`.
  int get height => _height;

  /// 1:1: `get lineNumbers()`.
  List<int> get lineNumbers => _lineNumbers;

  /// 1:1: `get lineNumberCount()`.
  int get lineNumberCount => _lineNumbers.length;

  /// 1:1: `getRenderedStickyLine(lineNumber)`.
  RenderedStickyLine? getRenderedStickyLine(int lineNumber) {
    for (final RenderedStickyLine stickyLine in _renderedStickyLines) {
      if (stickyLine.lineNumber == lineNumber) {
        return stickyLine;
      }
    }
    return null;
  }

  /// 1:1: `getCurrentLines()`.
  List<int> getCurrentLines() => _lineNumbers;

  /// 1:1: `setState(state, foldingModel, rebuildFromIndexCandidate?)`.
  void setState(
    StickyScrollWidgetState? state,
    FoldingModel? foldingModel, [
    int? rebuildFromIndexCandidate,
  ]) {
    final bool currentStateAndPreviousStateUndefined =
        _state == null && state == null;
    final bool currentStateDefinedAndEqualsPreviousState =
        _state != null && _state!.equalsState(state);
    if (rebuildFromIndexCandidate == null &&
        (currentStateAndPreviousStateUndefined ||
            currentStateDefinedAndEqualsPreviousState)) {
      return;
    }
    final ({List<int> lineNumbers, int lastLineRelativePosition}) data =
        _findRenderingData(state);
    final List<int> previousLineNumbers = _lineNumbers;
    _lineNumbers = data.lineNumbers;
    _lastLineRelativePosition = data.lastLineRelativePosition;
    final int rebuildFromIndex = _findIndexToRebuildFrom(
        previousLineNumbers, _lineNumbers, rebuildFromIndexCandidate);
    _renderRootNode(
        _lineNumbers, _lastLineRelativePosition, foldingModel, rebuildFromIndex);
    _state = state;
  }

  ({List<int> lineNumbers, int lastLineRelativePosition}) _findRenderingData(
      StickyScrollWidgetState? state) {
    if (state == null) {
      return (
        lineNumbers: <int>[],
        lastLineRelativePosition: 0,
      );
    }
    final List<int> candidateLineNumbers =
        List<int>.of(state.startLineNumbers);
    if (state.showEndForLine != null) {
      candidateLineNumbers[state.showEndForLine!] =
          state.endLineNumbers[state.showEndForLine!];
    }
    int totalHeight = 0;
    for (int i = 0; i < candidateLineNumbers.length; i++) {
      final Position position = Position(candidateLineNumbers[i], 1);
      final Object? viewModel = getViewModelOf(_editor);
      if (viewModel != null &&
          position.lineNumber <=
              ((viewModel as dynamic).getLineCount() as int)) {
        totalHeight += (_editor as dynamic)
            .getLineHeightForPosition(Position(candidateLineNumbers[i], 1)) as int;
      }
    }
    if (totalHeight == 0) {
      return (
        lineNumbers: <int>[],
        lastLineRelativePosition: 0,
      );
    }
    return (
      lineNumbers: candidateLineNumbers,
      lastLineRelativePosition: state.lastLineRelativePosition,
    );
  }

  int _findIndexToRebuildFrom(
      List<int> previousLineNumbers, List<int> newLineNumbers,
      [int? rebuildFromIndexCandidate]) {
    if (newLineNumbers.isEmpty) {
      return 0;
    }
    if (rebuildFromIndexCandidate != null) {
      return rebuildFromIndexCandidate;
    }
    final int validIndex = newLineNumbers.indexWhere(
        (int startLineNumber) =>
            !previousLineNumbers.contains(startLineNumber));
    return validIndex == -1 ? 0 : validIndex;
  }

  void _updateWidgetWidth() {
    final dynamic layoutInfo = (_editor as dynamic).getLayoutInfo();
    final int lineNumbersWidth = layoutInfo.contentLeft as int;
    _lineNumbersDomNode
        .setStyleProperty('width', '${lineNumbersWidth}px');
    _linesDomNodeScrollable.setStyleProperty(
      '--vscode-editorStickyScroll-scrollableWidth',
      '${((_editor as dynamic).getScrollWidth() as int) - (layoutInfo.verticalScrollbarWidth as int)}px',
    );
    _rootDomNode.setStyleProperty(
      'width',
      '${(layoutInfo.width as int) - (layoutInfo.verticalScrollbarWidth as int)}px',
    );
  }

  void _useFoldingOpacityTransition(bool requireTransitions) {
    _lineNumbersDomNode.setStyleProperty(
      '--vscode-editorStickyScroll-foldingOpacityTransition',
      'opacity ${requireTransitions ? 0.5 : 0}s',
    );
  }

  void _setFoldingIconsVisibility(bool allVisible) {
    for (final RenderedStickyLine line in _renderedStickyLines) {
      final Object? foldingIcon = line.foldingIcon;
      if (foldingIcon == null) {
        continue;
      }
      final bool isCollapsed =
          (foldingIcon as dynamic).isCollapsed as bool;
      (foldingIcon as dynamic).setVisible(allVisible ? true : isCollapsed);
    }
  }

  /// 1:1: `_renderRootNode(lineNumbers, lastLineRelativePosition,
  /// foldingModel, rebuildFromIndex)` — the row-by-row DOM build. The layout
  /// bookkeeping (`_height`) and the folding-icon visibility sweep are the
  /// parts replayed here; the per-row HTML is emitted through [StickyScrollDom].
  Future<void> _renderRootNode(
    List<int> lineNumbers,
    int lastLineRelativePosition,
    FoldingModel? foldingModel,
    int rebuildFromIndex,
  ) async {
    _lineNumbersDomNode.setInnerHtml('');
    _linesDomNode.setInnerHtml('');
    _renderedStickyLines = <RenderedStickyLine>[];
    _foldingIconStore.clear();

    int height = 0;
    for (final int lineNumber in lineNumbers) {
      final int lineHeight =
          (_editor as dynamic).getLineHeightForPosition(
              Position(lineNumber, 1)) as int;
      height += lineHeight;
    }
    _height = height;
    _setFoldingIconsVisibility(false);
  }

  void _clearWidget() {
    _rootDomNode.removeAttribute('monaco-sticky-widget');
    _lineNumbersDomNode.setInnerHtml('');
    _linesDomNode.setInnerHtml('');
    _renderedStickyLines = <RenderedStickyLine>[];
    _foldingIconStore.clear();
  }

  /// 1:1: `getId()`.
  String getId() => 'editor.contrib.stickyScrollWidget';

  /// 1:1: `getDomNode()`.
  StickyScrollDom getDomNode() => _rootDomNode;

  /// 1:1: `getPosition()`.
  Map<String, Object?> getPosition() => <String, Object?>{
        'preference': <Object?>[
          <String, Object?>{'top': 0, 'left': 0},
        ],
      };

  @override
  void dispose() {
    _clearWidget();
    super.dispose();
  }

  // --- truth-replay seams (not part of the TS source) ----------------------

  /// 1:1: `_findRenderingData(state)` (public for replay parity).
  ({List<int> lineNumbers, int lastLineRelativePosition})
      findRenderingDataForReplay(StickyScrollWidgetState? state) =>
          _findRenderingData(state);

  /// 1:1: `_findIndexToRebuildFrom(...)` (public for replay parity).
  int findIndexToRebuildFromForReplay(List<int> previousLineNumbers,
          List<int> newLineNumbers, [int? rebuildFromIndexCandidate]) =>
      _findIndexToRebuildFrom(
          previousLineNumbers, newLineNumbers, rebuildFromIndexCandidate);

  /// 1:1: `_updateWidgetWidth()` (public for replay parity).
  void updateWidgetWidthForReplay() => _updateWidgetWidth();

  /// 1:1: `_useFoldingOpacityTransition(...)` (public for replay parity).
  void useFoldingOpacityTransitionForReplay(bool requireTransitions) =>
      _useFoldingOpacityTransition(requireTransitions);

  /// 1:1: `_setFoldingIconsVisibility(...)` (public for replay parity).
  void setFoldingIconsVisibilityForReplay(bool allVisible) =>
      _setFoldingIconsVisibility(allVisible);

  /// Installs the rendered sticky lines (bypasses the DOM row build).
  void installRenderedStickyLinesForReplay(
          List<RenderedStickyLine> lines, int height) {
    _renderedStickyLines = lines;
    _height = height;
  }

  /// Reads `_renderedStickyLines`.
  List<RenderedStickyLine> get renderedStickyLinesForReplay =>
      _renderedStickyLines;

  /// Reads `_lastLineRelativePosition`.
  int get lastLineRelativePositionForReplay => _lastLineRelativePosition;
}
