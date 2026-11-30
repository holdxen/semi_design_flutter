// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineEdits/inlineEditsViews/longDistanceHint/inlineEditsLongDistanceHint.ts
//   @bfbf12b (589 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / `ObservableCodeEditor` / services are dynamic handles.
//   * `LongDistancePreviewEditor` is injected (`previewEditorFactory`), the DOM
//     (`n.div`) is abstracted behind [LongDistanceHintDom], and the styled
//     widget content is a host hook (`widgetContentFactory`). Debug overlays are
//     no-ops.
//   * `debouncedObservable2` is a host hook (`debounced`), default identity.
//   * Pure helpers (`lengthsToOffsetRanges`, `stackSizesDown`, `scrollToReveal`)
//     are 1:1 and truth-replayed.
// ---------------------------------------------------------------------------

import '../../../../../../../../base/common/event.dart' show Event, eventNone;
import '../../../../../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        autorun,
        constObservable,
        derived;
import '../../../../../../../browser/observable_code_editor.dart'
    show ICodeEditorForObservableCodeEditor, ObservableCodeEditor,
        observableCodeEditor;
import '../../../../../../../common/core/2d/point.dart' show Point;
import '../../../../../../../common/core/2d/rect.dart' show Rect;
import '../../../../../../../common/core/2d/size.dart' show Size2D;
import '../../../../../../../common/core/position.dart' show Position;
import '../../../../../../../common/core/ranges/line_range.dart' show LineRange;
import '../../../../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../../../../common/diff/range_mapping.dart'
    show DetailedLineRangeMapping;
import '../../../../../../inlineCompletions/browser/model/text_model_value_reference.dart'
    show TextModelValueReference;
import '../../../../../../inlineCompletions/browser/view/inlineEdits/inline_edit_with_changes.dart' show InlineEditWithChanges;
import '../../../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show IInlineEditsView, InlineEditClickEvent;
import '../../../../../../inlineCompletions/browser/view/inlineEdits/inlineEditsViews/longDistanceHint/long_distnace_widget_placement.dart'
    show
        ContinuousLineSizes,
        WidgetLayoutConstants,
        WidgetOutline,
        WidgetPlacementContext,
        splitIntoContinuousLineRanges;
import '../../../../../../inlineCompletions/browser/view/inlineEdits/utils/flex_box_layout.dart'
    show IFlexBoxPartGrowthRule, IFlexBoxPartExtensionRule, distributeFlexBoxLayout;
import '../../utils/utils.dart' show getContentSizeOfLines;
import '../../theme.dart'
    show
        getEditorBackgroundColor,
        getEditorBlendedColor,
        inlineEditIndicatorPrimaryBackground,
        inlineEditIndicatorSecondaryBackground,
        inlineEditIndicatorSuccessfulBackground;

const int BORDER_RADIUS = 6;
const int MAX_WIDGET_WIDTH_EMPTY_SPACE = 425;
const int MAX_WIDGET_WIDTH_OVERLAY = 375;
const int MIN_WIDGET_WIDTH = 250;

final WidgetLayoutConstants DEFAULT_WIDGET_LAYOUT_CONSTANTS =
    WidgetLayoutConstants(
  previewEditorMargin: 4,
  widgetPadding: 8,
  widgetBorder: 1,
  lowerBarHeight: 0,
  minWidgetWidth: MIN_WIDGET_WIDTH,
);

/// 1:1: `export interface ILongDistanceHint`.
class ILongDistanceHint {
  ILongDistanceHint({required this.lineNumber, required this.isVisible});

  final int lineNumber;
  final bool isVisible;
}

/// 1:1: `export interface ILongDistanceViewState`.
class ILongDistanceViewState {
  ILongDistanceViewState({
    required this.hint,
    required this.newTextLineCount,
    required this.edit,
    required this.diff,
    required this.nextCursorPosition,
    required this.editorType,
    required this.target,
    required this.model,
    required this.inlineSuggestInfo,
  });

  final ILongDistanceHint hint;
  final int newTextLineCount;
  final InlineEditWithChanges edit;
  final List<DetailedLineRangeMapping> diff;
  final Position? nextCursorPosition;
  final String editorType;
  final TextModelValueReference target;
  final dynamic model;
  final dynamic inlineSuggestInfo;
}

/// 1:1: `function lengthsToOffsetRanges(lengths, initialOffset = 0)`.
List<OffsetRange> lengthsToOffsetRanges(List<num> lengths,
    [num initialOffset = 0]) {
  final List<OffsetRange> result = <OffsetRange>[];
  num offset = initialOffset;
  for (final num length in lengths) {
    result.add(OffsetRange(offset.toInt(), (offset + length).toInt()));
    offset += length;
  }
  return result;
}

/// 1:1: `function stackSizesDown(at, sizes, alignment = 'left')`.
List<Rect> stackSizesDown(Point at, List<Size2D> sizes,
    [String alignment = 'left']) {
  final List<Rect> rects = <Rect>[];
  num offset = 0;
  for (final Size2D s in sizes) {
    rects.add(Rect.fromLeftTopWidthHeight(
      at.x + (alignment == 'left' ? 0 : -s.width),
      at.y + offset,
      s.width,
      s.height,
    ));
    offset += s.height;
  }
  return rects;
}

/// 1:1: `export function scrollToReveal(currentScrollPosition, windowWidth, contentRangeToReveal)`.
Map<String, num> scrollToReveal(num currentScrollPosition, num windowWidth,
    OffsetRange contentRangeToReveal) {
  final OffsetRange visibleRange = OffsetRange(
      currentScrollPosition.toInt(),
      (currentScrollPosition + windowWidth).toInt());
  if (visibleRange.containsRange(contentRangeToReveal)) {
    return <String, num>{'newScrollPosition': currentScrollPosition};
  }
  if (contentRangeToReveal.length > windowWidth) {
    return <String, num>{'newScrollPosition': contentRangeToReveal.start};
  }
  if (contentRangeToReveal.endExclusive > visibleRange.endExclusive) {
    return <String, num>{
      'newScrollPosition': contentRangeToReveal.endExclusive - windowWidth
    };
  }
  if (contentRangeToReveal.start < visibleRange.start) {
    return <String, num>{'newScrollPosition': contentRangeToReveal.start};
  }
  return <String, num>{'newScrollPosition': currentScrollPosition};
}

/// 1:1: `export function drawEditorWidths(e, reader)` (debug helper).
void drawEditorWidths(dynamic e, IReader reader,
    {void Function(Map<String, Rect> rects, Object? domNode)? debugHook}) {
  final dynamic layoutInfo = (e as dynamic).getLayoutInfo();
  final OffsetRange contentLeft =
      OffsetRange(0, layoutInfo.contentLeft as int);
  final OffsetRange trueContent = OffsetRange.ofStartAndLength(
      layoutInfo.contentLeft as int,
      (layoutInfo.contentWidth as num) -
          (layoutInfo.verticalScrollbarWidth as num) as int);
  final dynamic minimapInfo = layoutInfo.minimap;
  final OffsetRange minimap = OffsetRange.ofStartAndLength(
      trueContent.endExclusive, minimapInfo.minimapWidth as int);
  final OffsetRange verticalScrollbar = OffsetRange.ofStartAndLength(
      minimap.endExclusive, layoutInfo.verticalScrollbarWidth as int);

  final OffsetRange r = OffsetRange(0, 200);
  debugHook?.call(<String, Rect>{
    'contentLeft': Rect.fromRanges(contentLeft, r),
    'trueContent': Rect.fromRanges(trueContent, r),
    'minimap': Rect.fromRanges(minimap, r),
    'verticalScrollbar': Rect.fromRanges(verticalScrollbar, r),
  }, (e as dynamic).getDomNode());
}

/// A buildable DOM node (or `null` element for the noop builder).
class LongDistanceHintNode {
  const LongDistanceHintNode(this.element);

  final Object? element;

  LongDistanceHintNode keepUpdated(Object store) => this;
}

/// 1:1: the `n` DOM builder surface used by this view.
abstract class LongDistanceHintDom {
  const LongDistanceHintDom();

  LongDistanceHintNode div(Map<String, Object?> attrs, List<Object?> children);

  static const LongDistanceHintDom noop = _NoopLongDistanceHintDom();
}

class _NoopLongDistanceHintDom extends LongDistanceHintDom {
  const _NoopLongDistanceHintDom();

  @override
  LongDistanceHintNode div(Map<String, Object?> attrs, List<Object?> children) =>
      const LongDistanceHintNode(null);
}

/// 1:1: `export class InlineEditsLongDistanceHint extends Disposable`.
class InlineEditsLongDistanceHint extends Disposable
    implements IInlineEditsView {
  InlineEditsLongDistanceHint(
    this._editor,
    this._viewState,
    dynamic previewTextModel,
    IObservable<String> tabAction, {
    dynamic instantiationService,
    dynamic themeService,
    dynamic previewEditor,
    dynamic previewEditorFactory,
    LongDistanceHintDom? dom,
    dynamic editorObs,
    IObservable<Object?> Function(IObservable<Object?> src,
            num Function(Object? last, Object? next) delay)? debounced,
    LongDistanceHintNode Function(Map<String, Object?> layout,
            Map<String, Object?> styles)? widgetContentFactory,
  }) : super() {
    _tabAction = tabAction;
    _themeService = themeService;
    _dom = dom ?? LongDistanceHintDom.noop;
    _widgetContentFactory = widgetContentFactory;

    final dynamic ed = _editor;
    _editorObs = editorObs ??
        observableCodeEditor(ed as ICodeEditorForObservableCodeEditor);

    styles = derived<Map<String, String>, void>((IReader reader) {
      final String v = _tabAction.read(reader);
      Object border;
      if (v == 'inactive') {
        border = inlineEditIndicatorSecondaryBackground;
      } else if (v == 'jump') {
        border = inlineEditIndicatorPrimaryBackground;
      } else {
        border = inlineEditIndicatorSuccessfulBackground;
      }
      final String borderColor =
          getEditorBlendedColor(border as String, _themeService)
              .read(reader)
              .toString();
      final dynamic vs = _viewState.read(reader);
      final Object? editorType =
          vs == null ? 'textEditor' : (vs as ILongDistanceViewState).editorType;
      return <String, String>{
        'border': borderColor,
        'background': '${getEditorBackgroundColor(editorType)}',
      };
    });

    final dynamic pe = previewEditor ??
        (previewEditorFactory == null ? null : previewEditorFactory());
    _previewEditor = pe;

    hintTextPosition = derived<Position?, void>((IReader reader) {
      final ILongDistanceViewState? viewState = _viewState.read(reader);
      return viewState == null
          ? null
          : Position(viewState.hint.lineNumber, 9007199254740991);
    });

    lineSizesAroundHintPosition = derived<List<ContinuousLineSizes>, void>(
        (IReader reader) {
      final ILongDistanceViewState? viewState = _viewState.read(reader);
      final Position? p = hintTextPosition.read(reader);
      if (viewState == null || p == null) {
        return <ContinuousLineSizes>[];
      }

      final dynamic model = (_editorObs as dynamic).model.read(reader);
      if (model == null) {
        return <ContinuousLineSizes>[];
      }
      final LineRange? range = LineRange.ofLength(p.lineNumber, 1)
          .addMargin(5, 5)
          .intersect(LineRange.ofLength(1, model.getLineCount() as int));
      if (range == null) {
        return <ContinuousLineSizes>[];
      }

      final List<Size2D> sizes = getContentSizeOfLines(
          _editorObs as ObservableCodeEditor, range, reader);
      final int top = ((_editorObs as dynamic).observeTopForLineNumber(
              range.startLineNumber) as dynamic)
          .read(reader) as int;

      return splitIntoContinuousLineRanges(
          range, sizes, top, _editorObs, reader);
    });

    final IObservable<Object?> hintVisible = derived<Object?, void>(
        (IReader reader) => _viewState.read(reader)?.hint.isVisible);
    isVisibleDelayed =
        debounced == null ? hintVisible : debounced(hintVisible, (last, next) {
      return last == true && next == false ? 200 : 0;
    });

    previewEditorLayoutInfo =
        derived<Map<String, Object?>?, void>((IReader reader) {
      final ILongDistanceViewState? viewState = _viewState.read(reader);
      if (viewState == null || isVisibleDelayed.read(reader) != true) {
        return null;
      }

      final List<ContinuousLineSizes> continousLineRanges =
          lineSizesAroundHintPosition.read(reader);
      if (continousLineRanges.isEmpty) {
        return null;
      }

      final num editorScrollTop =
          ((_editorObs as dynamic).scrollTop as dynamic).read(reader) as num;
      final num editorScrollLeft =
          ((_editorObs as dynamic).scrollLeft as dynamic).read(reader) as num;
      final dynamic editorLayout =
          ((_editorObs as dynamic).layoutInfo as dynamic).read(reader);

      final dynamic previewContentHeight =
          (_previewEditor as dynamic)?.contentHeight?.read(reader);
      final dynamic previewEditorContentLayout =
          (_previewEditor as dynamic)?.horizontalContentRangeInPreviewEditorToShow?.read(reader);
      if (previewContentHeight == null || previewEditorContentLayout == null) {
        return null;
      }

      final num editorTrueContentWidth =
          (editorLayout.contentWidth as num) - (editorLayout.verticalScrollbarWidth as num);
      final num editorTrueContentRight =
          (editorLayout.contentLeft as num) + editorTrueContentWidth;

      final int? c =
          ((_editorObs as dynamic).cursorLineNumber as dynamic).read(reader) as int?;
      if (c == null) {
        return null;
      }

      final WidgetLayoutConstants layoutConstants =
          DEFAULT_WIDGET_LAYOUT_CONSTANTS;
      const int extraGutterMarginToAvoidScrollBar = 2;
      final num previewEditorHeight = (previewContentHeight as num) + extraGutterMarginToAvoidScrollBar;

      WidgetOutline? possibleWidgetOutline;
      WidgetPlacementContext? lastPlacementContext;

      int endOfLinePadding(int lineNumber) =>
          lineNumber == viewState.hint.lineNumber ? 40 : 20;

      for (final ContinuousLineSizes continousLineRange in continousLineRanges) {
        final WidgetPlacementContext placementContext = WidgetPlacementContext(
            continousLineRange, editorTrueContentWidth.toInt(), endOfLinePadding);
        lastPlacementContext = placementContext;

        possibleWidgetOutline = placementContext.tryFindWidgetOutline(
          viewState.hint.lineNumber,
          previewEditorHeight.toInt(),
          editorTrueContentRight.toInt(),
          layoutConstants,
        );
        if (possibleWidgetOutline != null) {
          break;
        }
      }

      String position = 'empty-space';
      if (possibleWidgetOutline == null) {
        position = 'overlay';
        final num maxAvailableWidth = _min(
            (editorLayout.width as num) - (editorLayout.contentLeft as num),
            MAX_WIDGET_WIDTH_OVERLAY.toDouble());

        final WidgetPlacementContext fallbackPlacementContext =
            lastPlacementContext ??
                WidgetPlacementContext(continousLineRanges[0],
                    editorTrueContentWidth.toInt(), endOfLinePadding);

        final OffsetRange horizontal = OffsetRange.ofStartAndLength(
            (editorTrueContentRight - maxAvailableWidth).toInt(),
            maxAvailableWidth.toInt());
        final OffsetRange vertical = fallbackPlacementContext
            .getWidgetVerticalOutline(viewState.hint.lineNumber + 2,
                previewEditorHeight.toInt(), layoutConstants)
            .delta(10);
        possibleWidgetOutline =
            WidgetOutline(horizontal, vertical);
      }

      final WidgetOutline outline = possibleWidgetOutline;
      final Rect rectAvailableSpace = Rect.fromRanges(
              outline.horizontalWidgetRange, outline.verticalWidgetRange)
          .translateX(-editorScrollLeft)
          .translateY(-editorScrollTop);

      const int previewEditorMargin = 4;
      const int widgetPadding = 8;
      const int widgetBorder = 1;
      const int lowerBarHeight = 0;
      final num maxWidgetWidthUpperBound = position == 'overlay'
          ? MAX_WIDGET_WIDTH_OVERLAY.toDouble()
          : MAX_WIDGET_WIDTH_EMPTY_SPACE.toDouble();
      final num contentBasedWidgetWidth =
          (previewEditorContentLayout['maxEditorWidth'] as num) +
              previewEditorMargin +
              widgetPadding;
      final num maxWidgetWidth = _min(
          maxWidgetWidthUpperBound,
          _max(contentBasedWidgetWidth, layoutConstants.minWidgetWidth.toDouble()));

      final Map<String, num>? layout = distributeFlexBoxLayout(
        rectAvailableSpace.width,
        <String, Object>{
          'spaceBefore': const IFlexBoxPartGrowthRule(
              min: 0, max: 10, priority: 1),
          'content': IFlexBoxPartGrowthRule(
            min: 50,
            rules: <IFlexBoxPartExtensionRule>[
              IFlexBoxPartExtensionRule(max: 150, priority: 2),
              IFlexBoxPartExtensionRule(max: maxWidgetWidth, priority: 1),
            ],
          ),
          'spaceAfter': const IFlexBoxPartGrowthRule(min: 10),
        },
      );
      if (layout == null) {
        return null;
      }

      final List<OffsetRange> ranges = lengthsToOffsetRanges(<num>[
        layout['spaceBefore']!,
        layout['content']!,
        layout['spaceAfter']!,
      ], rectAvailableSpace.left);
      final Rect spaceBeforeRect = rectAvailableSpace.withHorizontalRange(ranges[0]);
      final Rect widgetRect = rectAvailableSpace.withHorizontalRange(ranges[1]);
      final Rect spaceAfterRect = rectAvailableSpace.withHorizontalRange(ranges[2]);

      final Rect previewEditorRect = widgetRect
          .withMargin(-widgetPadding - widgetBorder - previewEditorMargin)
          .withMargin(0, 0, -lowerBarHeight, 0);

      final num previewEditorContentWidth =
          previewEditorRect.width - (previewEditorContentLayout['nonContentWidth'] as num);
      final num maxPrefferedRangeLength = previewEditorContentWidth * 0.8;
      final OffsetRange preferred =
          previewEditorContentLayout['preferredRangeToReveal'] as OffsetRange;
      final OffsetRange preferredRangeToReveal = preferred
              .intersect(OffsetRange.ofStartAndLength(
                  preferred.start, maxPrefferedRangeLength.toInt())) ??
          preferred;
      final Map<String, num> desiredPreviewEditorScrollLeft = scrollToReveal(
          previewEditorContentLayout['indentationEnd'] as num,
          previewEditorContentWidth,
          preferredRangeToReveal);

      return <String, Object?>{
        'codeEditorSize': previewEditorRect.getSize(),
        'codeScrollLeft': editorScrollLeft,
        'contentLeft': editorLayout.contentLeft,
        'widgetRect': widgetRect,
        'previewEditorMargin': previewEditorMargin,
        'widgetPadding': widgetPadding,
        'widgetBorder': widgetBorder,
        'lowerBarHeight': lowerBarHeight,
        'desiredPreviewEditorScrollLeft': desiredPreviewEditorScrollLeft['newScrollPosition'],
        // keep space rects for host painting
        'spaceBeforeRect': spaceBeforeRect,
        'spaceAfterRect': spaceAfterRect,
      };
    });

    view = _dom.div(<String, Object?>{
      'class': 'inline-edits-view',
      'style': <String, Object?>{
        'position': 'absolute',
        'overflow': 'visible',
        'top': '0px',
        'left': '0px',
        'display': derived<String, void>((IReader reader) =>
            previewEditorLayoutInfo.read(reader) != null ? 'block' : 'none'),
      },
    }, <Object?>[
      derived<List<Object?>, void>((IReader reader) {
        final Map<String, Object?>? l = previewEditorLayoutInfo.read(reader);
        if (l == null) {
          return <Object?>[];
        }
        final LongDistanceHintNode Function(Map<String, Object?>,
            Map<String, Object?>)? factory = _widgetContentFactory;
        if (factory == null) {
          return <Object?>[];
        }
        return <Object?>[factory(l, <String, Object?>{
          'border': styles.read(reader)['border'],
          'background': styles.read(reader)['background'],
        })];
      }),
    ]);
    view.keepUpdated(this);

    register(((_editorObs as dynamic).createOverlayWidget(<String, Object?>{
      'domNode': view.element,
      'position': constObservable<Object?>(null),
      'allowEditorOverflow': false,
      'minContentWidthInPx': constObservable<num>(0),
    })) as dynamic);

    if (pe != null) {
      register(autorun((dynamic reader) {
        final Map<String, Object?>? layoutInfo =
            previewEditorLayoutInfo.read(reader);
        if (layoutInfo == null) {
          return;
        }
        (pe as dynamic).layout(
            (layoutInfo['codeEditorSize'] as dynamic).toDimension(),
            layoutInfo['desiredPreviewEditorScrollLeft']);
      }));
    }
  }

  final dynamic _editor;
  final IObservable<ILongDistanceViewState?> _viewState;
  late final IObservable<String> _tabAction;
  dynamic _themeService;
  late final LongDistanceHintDom _dom;
  late final LongDistanceHintNode Function(
      Map<String, Object?>, Map<String, Object?>)? _widgetContentFactory;

  late final dynamic _editorObs;
  dynamic _previewEditor;

  late final IObservable<Map<String, String>> styles;
  late final IObservable<Position?> hintTextPosition;
  late final IObservable<List<ContinuousLineSizes>> lineSizesAroundHintPosition;
  late final IObservable<Object?> isVisibleDelayed;
  late final IObservable<Map<String, Object?>?> previewEditorLayoutInfo;
  late final LongDistanceHintNode view;

  @override
  Event<InlineEditClickEvent> get onDidClick => eventNone;

  @override
  IObservable<bool> get isHovered => constObservable(false);

  @override
  IObservable<num>? get minEditorScrollHeight => null;
}

num _max(num a, num b) => a > b ? a : b;
num _min(num a, num b) => a < b ? a : b;