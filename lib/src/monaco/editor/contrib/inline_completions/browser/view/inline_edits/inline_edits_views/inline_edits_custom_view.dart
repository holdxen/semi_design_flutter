// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineEdits/inlineEditsViews/inlineEditsCustomView.ts @bfbf12b
//   (267 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / `ObservableCodeEditor` / `IThemeService` /
//     `ILanguageService` are dynamic handles; an optional `editorObs` override
//     lets tests inject a fake ObservableCodeEditor.
//   * The `n` DOM builder is abstracted behind [CustomViewDom] (default noop).
//   * The tokenization + `renderLines` measurement in `getRendering` is a host
//     concern: it is exposed as an injectable `renderLinesHook` returning the
//     computed `minWidthInPx`. Headless/default builds defer it (minWidth 0).
//   * `wireHover` (default true) controls the hover autorun; geometry tests can
//     disable it.
//   * geometry (`getState().rect`) is exposed for truth replay.
// ---------------------------------------------------------------------------

import '../../../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore;
import '../../../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        autorun,
        constObservable,
        derived,
        derivedObservableWithCache,
        observableValue,
        recomputeInitiallyAndOnChange;
import '../../../../../../browser/observable_code_editor.dart'
    show ICodeEditorForObservableCodeEditor, ObservableCodeEditor,
        observableCodeEditor;
import '../../../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../../../common/core/2d/rect.dart' show Rect;
import '../../../../../../common/core/ranges/line_range.dart' show LineRange;
import '../../../../../inlineCompletions/browser/model/inline_suggestion_item.dart' show InlineSuggestHint;
import '../../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show IInlineEditsView, InlineEditClickEvent, InlineEditTabAction;
import '../theme.dart'
    show
        INLINE_EDITS_BORDER_RADIUS,
        getEditorBackgroundColor,
        getEditorBlendedColor,
        inlineEditIndicatorPrimaryBackground,
        inlineEditIndicatorSecondaryBackground,
        inlineEditIndicatorSuccessfulBackground;
import '../utils/utils.dart'
    show getContentRenderWidth, maxContentWidthInRange, rectToProps;

const int MIN_END_OF_LINE_PADDING = 14;
const int PADDING_VERTICALLY = 0;
const int PADDING_HORIZONTALLY = 4;
const int HORIZONTAL_OFFSET_WHEN_ABOVE_BELOW = 4;
const int VERTICAL_OFFSET_WHEN_ABOVE_BELOW = 2;

/// A buildable DOM node (or `null` element for the noop builder).
class CustomViewNode {
  const CustomViewNode(this.element);

  final Object? element;

  CustomViewNode keepUpdated(Object store) => this;
}

/// 1:1: the `n` DOM builder surface used by this view.
abstract class CustomViewDom {
  const CustomViewDom();

  CustomViewNode div(Map<String, Object?> attrs, List<Object?> children,
      {void Function(Object? element)? ref});

  static const CustomViewDom noop = _NoopCustomViewDom();
}

class _NoopCustomViewDom extends CustomViewDom {
  const _NoopCustomViewDom();

  @override
  CustomViewNode div(Map<String, Object?> attrs, List<Object?> children,
          {void Function(Object? element)? ref}) =>
      const CustomViewNode(null);
}

/// The `getState` result carrier.
class CustomViewState {
  CustomViewState(this.rect, this.label, this.kind);

  final IObservable<Rect> rect;
  final String label;
  final int kind;
}

/// 1:1: `export class InlineEditsCustomView extends Disposable implements
/// IInlineEditsView`.
class InlineEditsCustomView extends Disposable implements IInlineEditsView {
  InlineEditsCustomView(
    this._editor,
    IObservable<InlineSuggestHint?> displayLocation,
    IObservable<String> tabAction,
    IObservable<String> editorType, {
    dynamic themeService,
    dynamic languageService,
    dynamic editorObs,
    CustomViewDom? dom,
    bool wireHover = true,
    Object? Function(String label, int kind, dynamic model,
            dynamic languageService)? renderLinesHook,
  }) : super() {
    // Ensure the observable module's `derived` registration side effect has run
    // (baseObservable.map relies on it) before the first `.map(...)` below.
    derived<Object?, void>((IReader _) => null);
    // Same module-split bootstrap for `recomputeInitiallyAndOnChange`.
    recomputeInitiallyAndOnChange(constObservable<Object?>(null)).dispose();

    _languageService = languageService;
    _dom = dom ?? CustomViewDom.noop;
    _renderLinesHook = renderLinesHook;

    final DisposableStore disposables = DisposableStore();
    register(disposables);
    _disposables = disposables;

    final dynamic ed = _editor;
    _editorObs =
        editorObs ?? observableCodeEditor(ed as ICodeEditorForObservableCodeEditor);

    _onDidClick = register(Emitter<InlineEditClickEvent>());
    onDidClick = _onDidClick.event;
    _isHovered = observableValue<bool, void>('isHovered', false);
    isHovered = _isHovered;

    styles = tabAction.map((String v, IReader reader) {
      Object border;
      if (v == InlineEditTabAction.Inactive) {
        border = inlineEditIndicatorSecondaryBackground;
      } else if (v == InlineEditTabAction.Jump) {
        border = inlineEditIndicatorPrimaryBackground;
      } else {
        border = inlineEditIndicatorSuccessfulBackground;
      }
      return <String, Object?>{
        'border': getEditorBlendedColor(border as String, themeService)
            .read(reader)
            .toString(),
        'background': getEditorBackgroundColor(editorType.read(reader)),
      };
    });

    state = displayLocation.map((InlineSuggestHint? dl, IReader reader) =>
        dl != null ? getState(dl) : null);

    final IObservable<CustomViewNode?> view = state.map(
        (CustomViewState? s, IReader reader) =>
            s != null ? getRendering(s, styles) : null);

    minEditorScrollHeight = derived<num, void>((IReader reader) {
      final CustomViewState? s = state.read(reader);
      if (s == null) {
        return 0;
      }
      return s.rect.read(reader).bottom +
          ((_editor as dynamic).getScrollTop() as num);
    });

    final CustomViewNode overlay = _dom.div(<String, Object?>{
      'class': 'inline-edits-custom-view',
      'style': <String, Object?>{
        'position': 'absolute',
        'overflow': 'visible',
        'top': '0px',
        'left': '0px',
        'display': 'block',
      },
    }, <Object?>[view]);

    register(((_editorObs as dynamic).createOverlayWidget(<String, Object?>{
      'domNode': overlay.element,
      'position': constObservable<Object?>(null),
      'allowEditorOverflow': false,
      'minContentWidthInPx': derivedObservableWithCache<num>(this,
          (IReader reader, num? prev) {
        final CustomViewState? s = state.read(reader);
        if (s == null) {
          return prev ?? 0;
        }

        final num current = s.rect
                .map((Rect rect, IReader r) => rect.right)
                .read(reader) +
            (((_editorObs as dynamic).layoutInfoVerticalScrollbarWidth
                    as dynamic)
                .read(reader) as num) +
            PADDING_HORIZONTALLY -
            (((_editorObs as dynamic).layoutInfoContentLeft as dynamic)
                .read(reader) as num);
        return prev == null || current > prev ? current : prev; // infinite loop otherwise TODO
      }).recomputeInitiallyAndOnChange(_disposables),
    })) as dynamic);

    if (wireHover) {
      register(autorun((dynamic reader) {
        final CustomViewNode? v = view.read(reader);
        if (v == null) {
          _isHovered.set(false, null, null);
          return;
        }
        _isHovered.set(
            (overlay.element as dynamic)?.isHovered?.read(reader) as bool? ??
                false,
            null,
            null);
      }));
    }
  }

  final dynamic _editor;

  dynamic _languageService;
  late final CustomViewDom _dom;
  late final Object? Function(
      String label, int kind, dynamic model, dynamic languageService)?
      _renderLinesHook;

  late final DisposableStore _disposables;
  late final dynamic _editorObs;

  late final Emitter<InlineEditClickEvent> _onDidClick;
  late final Event<InlineEditClickEvent> onDidClick;

  late final dynamic _isHovered;
  late final IObservable<bool> isHovered;

  late final IObservable<Map<String, Object?>> styles;
  late final IObservable<CustomViewState?> state;
  late final IObservable<num> minEditorScrollHeight;

  // TODO: this is very similar to side by side `fitsInsideViewport`.
  bool fitsInsideViewport(
      LineRange range, String displayLabel, IReader? reader) {
    final dynamic editorObs = _editorObs;
    final num editorWidth =
        (editorObs.layoutInfoWidth as dynamic).read(reader) as num;
    final num editorContentLeft =
        (editorObs.layoutInfoContentLeft as dynamic).read(reader) as num;
    final num editorVerticalScrollbar =
        ((_editor as dynamic).getLayoutInfo().verticalScrollbarWidth) as num;
    final dynamic minimap =
        (editorObs.layoutInfoMinimap as dynamic).read(reader);
    final num minimapWidth =
        (minimap.minimapLeft as num) != 0 ? minimap.minimapWidth as num : 0;

    final num maxOriginalContent =
        maxContentWidthInRange(editorObs as ObservableCodeEditor, range, null);
    final num maxModifiedContent = getContentRenderWidth(
        displayLabel, _editor, (_editor as dynamic).getModel());
    final int padding = PADDING_HORIZONTALLY + MIN_END_OF_LINE_PADDING;

    return maxOriginalContent + maxModifiedContent + padding <
        editorWidth -
            editorContentLeft -
            editorVerticalScrollbar -
            minimapWidth;
  }

  /// [contentStateOverride] / [fitsOverride] are test seams for truth replay of
  /// the pure geometry; production callers pass neither.
  CustomViewState getState(InlineSuggestHint displayLocation,
      {Map<String, num?>? contentStateOverride, bool? fitsOverride}) {
    final dynamic editorObs = _editorObs;

    final IObservable<Map<String, num?>> contentState =
        derived<Map<String, num?>, void>((IReader reader) {
      final int startLineNumber = displayLocation.range.startLineNumber;
      final int endLineNumber = displayLocation.range.endLineNumber;
      final int startColumn = displayLocation.range.startColumn;
      final int endColumn = displayLocation.range.endColumn;
      final dynamic model = (_editor as dynamic).getModel();
      final int lineCount = (model?.getLineCount() as int?) ?? 0;

      final num lineWidth = maxContentWidthInRange(
          editorObs as ObservableCodeEditor,
          LineRange(startLineNumber, startLineNumber + 1),
          reader);
      final num? lineWidthBelow = startLineNumber + 1 <= lineCount
          ? maxContentWidthInRange(editorObs,
              LineRange(startLineNumber + 1, startLineNumber + 2), reader)
          : null;
      final num? lineWidthAbove = startLineNumber - 1 >= 1
          ? maxContentWidthInRange(
              editorObs, LineRange(startLineNumber - 1, startLineNumber), reader)
          : null;
      final num startContentLeftOffset = (_editor as dynamic)
          .getOffsetForColumn(startLineNumber, startColumn) as num;
      final num endContentLeftOffset = (_editor as dynamic)
          .getOffsetForColumn(endLineNumber, endColumn) as num;

      return <String, num?>{
        'lineWidth': lineWidth,
        'lineWidthBelow': lineWidthBelow,
        'lineWidthAbove': lineWidthAbove,
        'startContentLeftOffset': startContentLeftOffset,
        'endContentLeftOffset': endContentLeftOffset,
      };
    });

    final IObservable<Map<String, num?>> effectiveContentState =
        contentStateOverride != null
            ? constObservable<Map<String, num?>>(contentStateOverride)
            : contentState;

    final int startLineNumber = displayLocation.range.startLineNumber;
    final int endLineNumber = displayLocation.range.endLineNumber;
    // only check viewport once in the beginning when rendering the view
    final bool fits = fitsOverride ??
        fitsInsideViewport(LineRange(startLineNumber, endLineNumber + 1),
            displayLocation.content, null);

    final IObservable<Rect> rect = derived<Rect, void>((IReader reader) {
      final num w = ((((editorObs.getOption(EditorOption.fontInfo)
                      as dynamic)
                  .read(reader)) as dynamic)
          .typicalHalfwidthCharacterWidth) as num;

      final Map<String, num?> cs = effectiveContentState.read(reader);
      final num lineWidth = cs['lineWidth']!;
      final num? lineWidthBelow = cs['lineWidthBelow'];
      final num? lineWidthAbove = cs['lineWidthAbove'];
      final num startContentLeftOffset = cs['startContentLeftOffset']!;
      final num endContentLeftOffset = cs['endContentLeftOffset']!;

      final num contentLeft =
          (editorObs.layoutInfoContentLeft as dynamic).read(reader) as num;
      final num lineHeight = (editorObs.observeLineHeightForLine(
                  startLineNumber) as dynamic)
              .recomputeInitiallyAndOnChange(_disposables)
              .read(reader) ??
          0;
      final num scrollTop =
          (editorObs.scrollTop as dynamic).read(reader) as num;
      final num scrollLeft =
          (editorObs.scrollLeft as dynamic).read(reader) as num;

      String position;
      if (startLineNumber == endLineNumber &&
          endContentLeftOffset + 5 * w >= lineWidth &&
          fits) {
        position = 'end'; // Render at the end of the line if the range ends almost at the end of the line
      } else if (lineWidthBelow != null &&
          lineWidthBelow +
                  MIN_END_OF_LINE_PADDING -
                  HORIZONTAL_OFFSET_WHEN_ABOVE_BELOW -
                  PADDING_HORIZONTALLY <
              startContentLeftOffset) {
        position = 'below'; // Render Below if possible
      } else if (lineWidthAbove != null &&
          lineWidthAbove +
                  MIN_END_OF_LINE_PADDING -
                  HORIZONTAL_OFFSET_WHEN_ABOVE_BELOW -
                  PADDING_HORIZONTALLY <
              startContentLeftOffset) {
        position = 'above'; // Render Above if possible
      } else {
        position = 'end'; // Render at the end of the line otherwise
      }

      num topOfLine;
      num contentStartOffset;
      num deltaX = 0;
      num deltaY = 0;

      final dynamic ed = editorObs.editor;
      switch (position) {
        case 'end':
          topOfLine = ed.getTopForLineNumber(startLineNumber) as num;
          contentStartOffset = lineWidth;
          deltaX = PADDING_HORIZONTALLY + MIN_END_OF_LINE_PADDING;
          break;
        case 'below':
          topOfLine = ed.getTopForLineNumber(startLineNumber + 1) as num;
          contentStartOffset = startContentLeftOffset;
          deltaX = PADDING_HORIZONTALLY + HORIZONTAL_OFFSET_WHEN_ABOVE_BELOW;
          deltaY = PADDING_VERTICALLY + VERTICAL_OFFSET_WHEN_ABOVE_BELOW;
          break;
        default: // 'above'
          topOfLine = ed.getTopForLineNumber(startLineNumber - 1) as num;
          contentStartOffset = startContentLeftOffset;
          deltaX = PADDING_HORIZONTALLY + HORIZONTAL_OFFSET_WHEN_ABOVE_BELOW;
          deltaY = -PADDING_VERTICALLY + VERTICAL_OFFSET_WHEN_ABOVE_BELOW;
          break;
      }

      final Rect textRect = Rect.fromLeftTopWidthHeight(
        contentLeft + contentStartOffset - scrollLeft,
        topOfLine - scrollTop,
        w * displayLocation.content.length,
        lineHeight,
      );

      return textRect
          .withMargin(PADDING_VERTICALLY, PADDING_HORIZONTALLY)
          .translateX(deltaX)
          .translateY(deltaY);
    });

    return CustomViewState(rect, displayLocation.content, displayLocation.style);
  }

  CustomViewNode getRendering(
      CustomViewState state, IObservable<Map<String, Object?>> styles) {
    final dynamic hook = _renderLinesHook;
    final dynamic minWidthInPx = hook == null
        ? 0
        : hook(state.label, state.kind, (_editor as dynamic).getModel(),
            _languageService);

    final IObservable<Rect> rect = state.rect
        .map((Rect r, IReader reader) => r.withMargin(0, PADDING_HORIZONTALLY));

    return _dom.div(<String, Object?>{
      'class': 'collapsedView',
      'style': <String, Object?>{
        'position': 'absolute',
        ...rectToProps((IReader reader) => rect.read(reader)),
        'overflow': 'hidden',
        'boxSizing': 'border-box',
        'cursor': 'pointer',
        'border': styles.map((Map<String, Object?> s, IReader _) =>
            '1px solid ${s['border']}'),
        'borderRadius': '${INLINE_EDITS_BORDER_RADIUS}px',
        'backgroundColor': styles
            .map((Map<String, Object?> s, IReader _) => s['background']),
        'display': 'flex',
        'alignItems': 'center',
        'justifyContent': 'center',
        'whiteSpace': 'nowrap',
      },
      'onmousedown': (Object? e) => (e as dynamic).preventDefault(),
      'onclick': (Object? e) =>
          _onDidClick.fire(InlineEditClickEvent.create(e as dynamic)),
      'width': minWidthInPx,
    }, const <Object?>[]);
  }
}