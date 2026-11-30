// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineEdits/inlineEditsViews/inlineEditsLineReplacementView.ts @bfbf12b
//   (389 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ObservableCodeEditor` / `ICodeEditor` / `ILanguageService` /
//     `IThemeService` are dynamic handles; optional `editorObs` injection.
//   * The `n` DOM builder is abstracted behind [LineReplacementDom] (default
//     noop); tokenization/`renderLines` per-line measurement is a host hook
//     (`renderLineHook`, default width 0).
//   * The `_layout` body is factored into the top-level
//     [computeLineReplacementLayout] so the pure geometry can be truth-replayed.
//   * `autorunDelta` view-zone wiring is guarded by `wireViewZones`.
//   * `rangesToBubbleRanges` is exported for truth replay.
// ---------------------------------------------------------------------------

import '../../../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, toDisposable;
import '../../../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        autorunDelta,
        constObservable,
        derived;
import '../../../../../../../platform/theme/common/color_utils.dart'
    show asCssVariable;
import '../../../../../../browser/observable_code_editor.dart'
    show ICodeEditorForObservableCodeEditor, ObservableCodeEditor,
        observableCodeEditor;
import '../../../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../../../common/core/2d/point.dart' show Point;
import '../../../../../../common/core/2d/rect.dart' show Rect;
import '../../../../../../common/core/range.dart' show Range;
import '../../../../../../common/core/ranges/line_range.dart' show LineRange;
import '../../../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../../../common/viewModel/inline_decorations.dart'
    show InlineDecoration, InlineDecorationType;
import '../../../../../inlineCompletions/browser/model/provide_inline_completions.dart'
    show InlineCompletionEditorType;
import '../../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show IInlineEditsView, InlineEditClickEvent;
import '../theme.dart'
    show
        INLINE_EDITS_BORDER_RADIUS,
        getEditorBackgroundColor,
        getEditorBlendedColor,
        getModifiedBorderColor,
        getOriginalBorderColor,
        modifiedChangedLineBackgroundColor,
        originalBackgroundColor;
import '../utils/utils.dart'
    show getEditorValidOverlayRect, getPrefixTrim, mapOutFalsy, rectToProps;

const int MAX_SAFE_INTEGER = 9007199254740991;
const String _scrollbarShadow = 'var(--vscode-scrollbar-shadow)';

/// 1:1: `export interface Replacement`.
class Replacement {
  Replacement(this.originalRange, this.modifiedRange);

  final Range originalRange;
  final Range modifiedRange;
}

/// The line-replacement `_edit` carrier.
class LineReplacementEdit {
  LineReplacementEdit(
      this.originalRange, this.modifiedRange, this.modifiedLines, this.replacements);

  final LineRange originalRange;
  final LineRange modifiedRange;
  final List<String> modifiedLines;
  final List<Replacement> replacements;
}

/// The `_modifiedLineElements` carrier.
class ModifiedLineElements {
  ModifiedLineElements(this.lines, this.requiredWidth);

  final List<Object?> lines;
  final num requiredWidth;
}

/// 1:1: `function rangesToBubbleRanges(ranges)`.
List<Range> rangesToBubbleRanges(List<Range> ranges) {
  final List<Range> result = <Range>[];
  final List<Range> work = List<Range>.of(ranges);
  while (work.isNotEmpty) {
    Range range = work.removeAt(0);
    if (range.startLineNumber != range.endLineNumber) {
      work.add(Range(range.startLineNumber + 1, 1, range.endLineNumber,
          range.endColumn));
      range = Range(range.startLineNumber, range.startColumn,
          range.startLineNumber, MAX_SAFE_INTEGER); // TODO: not correct
    }
    result.add(range);
  }
  return result;
}

/// 1:1: the `_layout` derived body (pure geometry).
Map<String, Object?>? computeLineReplacementLayout({
  required dynamic editorObs,
  required Map<String, num> maxPrefixTrim,
  required num requiredWidth,
  required LineReplacementEdit edit,
  required IReader? reader,
}) {
  final num prefixLeftOffset = maxPrefixTrim['prefixLeftOffset'] ?? 0;

  final List<num> originalLineHeights =
      ((editorObs.observeLineHeightsForLineRange(edit.originalRange) as dynamic)
              .read(reader) as List)
          .cast<num>();
  final int sliceEnd = edit.modifiedRange.length < originalLineHeights.length
      ? edit.modifiedRange.length
      : originalLineHeights.length;
  final List<num> modifiedLineHeights =
      originalLineHeights.sublist(0, sliceEnd).toList();
  while (modifiedLineHeights.length < edit.modifiedRange.length) {
    modifiedLineHeights.add(originalLineHeights[originalLineHeights.length - 1]);
  }

  final num contentLeft =
      ((editorObs.layoutInfoContentLeft as dynamic).read(reader) as num);
  final num verticalScrollbarWidth =
      ((editorObs.layoutInfoVerticalScrollbarWidth as dynamic).read(reader) as num);
  final num scrollLeft =
      ((editorObs.scrollLeft as dynamic).read(reader) as num);
  final num scrollTop =
      ((editorObs.scrollTop as dynamic).read(reader) as num);
  final num editorLeftOffset = contentLeft - scrollLeft;

  final dynamic editor = editorObs.editor;
  final dynamic textModel = editor.getModel();

  final List<num> originalLineWidths = edit.originalRange.mapToLineArray(
      (int line) => (editor.getOffsetForColumn(
                  line, (textModel.getLineMaxColumn(line) as int)) as num) -
          prefixLeftOffset);
  final num maxLineWidth = <num>[...originalLineWidths, requiredWidth]
      .reduce((num a, num b) => a > b ? a : b);

  final int startLineNumber = edit.originalRange.startLineNumber;
  final int endLineNumber = edit.originalRange.endLineNumberExclusive - 1;
  final num topOfOriginalLines =
      (editor.getTopForLineNumber(startLineNumber) as num) - scrollTop;
  final num bottomOfOriginalLines =
      (editor.getBottomForLineNumber(endLineNumber) as num) - scrollTop;

  // Box Widget positioning
  final Rect originalLinesOverlay = Rect.fromLeftTopWidthHeight(
    editorLeftOffset + prefixLeftOffset,
    topOfOriginalLines,
    maxLineWidth,
    bottomOfOriginalLines - topOfOriginalLines,
  );
  final Rect modifiedLinesOverlay = Rect.fromLeftTopWidthHeight(
    originalLinesOverlay.left,
    originalLinesOverlay.bottom,
    originalLinesOverlay.width,
    modifiedLineHeights.fold<num>(0, (num sum, num h) => sum + h),
  );
  final Rect background = Rect.hull(<Rect>[originalLinesOverlay, modifiedLinesOverlay]);

  final Rect lowerBackground = background
      .intersectVertical(OffsetRange(originalLinesOverlay.bottom.toInt(), MAX_SAFE_INTEGER));
  final Rect lowerText = Rect(
      lowerBackground.left, lowerBackground.top, lowerBackground.right, lowerBackground.bottom);

  return <String, Object?>{
    'originalLinesOverlay': originalLinesOverlay,
    'modifiedLinesOverlay': modifiedLinesOverlay,
    'background': background,
    'lowerBackground': lowerBackground,
    'lowerText': lowerText,
    'modifiedLineHeights': modifiedLineHeights,
    'minContentWidthRequired':
        prefixLeftOffset + maxLineWidth + verticalScrollbarWidth,
  };
}

/// A buildable DOM node (or `null` element for the noop builder).
class LineReplacementNode {
  const LineReplacementNode(this.element);

  final Object? element;

  LineReplacementNode keepUpdated(Object store) => this;
}

/// 1:1: the `n` DOM builder surface used by this view.
abstract class LineReplacementDom {
  const LineReplacementDom();

  LineReplacementNode div(Map<String, Object?> attrs, List<Object?> children);
  Object? createLineElement();

  static const LineReplacementDom noop = _NoopLineReplacementDom();
}

class _NoopLineReplacementDom extends LineReplacementDom {
  const _NoopLineReplacementDom();

  @override
  LineReplacementNode div(Map<String, Object?> attrs, List<Object?> children) =>
      const LineReplacementNode(null);

  @override
  Object? createLineElement() => null;
}

/// 1:1: `export class InlineEditsLineReplacementView extends Disposable
/// implements IInlineEditsView`.
class InlineEditsLineReplacementView extends Disposable
    implements IInlineEditsView {
  InlineEditsLineReplacementView(
    this._editor,
    this._edit,
    IObservable<String> editorType,
    IObservable<String> tabAction, {
    dynamic languageService,
    dynamic themeService,
    dynamic editorObs,
    LineReplacementDom? dom,
    num Function(String modLine, List<InlineDecoration> decorations,
            dynamic model, int lineNumber, Object? lineElement)? renderLineHook,
    bool wireViewZones = true,
  }) : super() {
    _themeService = themeService;
    _dom = dom ?? LineReplacementDom.noop;
    _renderLineHook = renderLineHook;
    _editorType = editorType;
    _tabAction = tabAction;

    final DisposableStore disposables = DisposableStore();
    register(disposables);
    _disposables = disposables;

    final dynamic ed = _editor;
    _editorObs =
        editorObs ?? observableCodeEditor(ed as ICodeEditorForObservableCodeEditor);

    _onDidClick = register(Emitter<InlineEditClickEvent>());
    onDidClick = _onDidClick.event;

    maxPrefixTrim = _edit.map((LineReplacementEdit? e, IReader reader) {
      if (e == null) {
        return null;
      }
      return getPrefixTrim(
        e.replacements
            .expand((Replacement r) => <Range>[r.originalRange, r.modifiedRange])
            .toList(),
        e.originalRange,
        e.modifiedLines,
        (_editorObs as dynamic).editor,
        reader,
      );
    });

    modifiedLineElements = derived<ModifiedLineElements?, void>((IReader reader) {
      final List<Object?> lines = <Object?>[];
      num requiredWidth = 0;

      final Map<String, num>? prefixTrim = maxPrefixTrim.read(reader);
      final LineReplacementEdit? edit = _edit.read(reader);
      if (edit == null || prefixTrim == null) {
        return null;
      }

      final num maxTrim = prefixTrim['prefixTrim'] ?? 0;
      final List<Range> modifiedBubbles = rangesToBubbleRanges(
              edit.replacements.map((Replacement r) => r.modifiedRange).toList())
          .map((Range r) => Range(r.startLineNumber, (r.startColumn - maxTrim).toInt(),
              r.endLineNumber, (r.endColumn - maxTrim).toInt()))
          .toList();

      final dynamic textModel = ((_editorObs as dynamic).model as dynamic).get();
      final int startLineNumber = edit.modifiedRange.startLineNumber;
      for (int i = 0; i < edit.modifiedRange.length; i++) {
        final Object? line = _dom.createLineElement();
        final int lineNumber = startLineNumber + i;
        final String modLine =
            edit.modifiedLines[i].substring(maxTrim.toInt());

        final List<InlineDecoration> decorations = <InlineDecoration>[];
        for (final Range modified
            in modifiedBubbles.where((Range b) => b.startLineNumber == lineNumber)) {
          final int validatedEndColumn =
              modified.endColumn < modLine.length + 1 ? modified.endColumn : modLine.length + 1;
          decorations.add(InlineDecoration(
              Range(1, modified.startColumn, 1, validatedEndColumn),
              'inlineCompletions-modified-bubble',
              InlineDecorationType.Regular));
        }

        final dynamic hook = _renderLineHook;
        final num minWidth = hook == null
            ? 0
            : hook(modLine, decorations, textModel, lineNumber, line);
        ((_editorObs as dynamic).getOption(EditorOption.fontInfo) as dynamic)
            .read(reader); // update when font info changes

        requiredWidth = minWidth > requiredWidth ? minWidth : requiredWidth;

        lines.add(line);
      }

      return ModifiedLineElements(lines, requiredWidth);
    });

    layout = derived<Map<String, Object?>?, void>((IReader reader) {
      final ModifiedLineElements? modifiedLines = modifiedLineElements.read(reader);
      final Map<String, num>? maxPrefix = maxPrefixTrim.read(reader);
      final LineReplacementEdit? edit = _edit.read(reader);
      if (modifiedLines == null || maxPrefix == null || edit == null) {
        return null;
      }

      return computeLineReplacementLayout(
        editorObs: _editorObs,
        maxPrefixTrim: maxPrefix,
        requiredWidth: modifiedLines.requiredWidth,
        edit: edit,
        reader: reader,
      );
    });

    viewZoneInfo = derived<Map<String, Object?>?, void>((IReader reader) {
      final bool shouldShowViewZone = (((_editorObs as dynamic)
                  .getOption(EditorOption.inlineSuggest) as dynamic)
              .map((Object? o, IReader _) =>
                  (o as dynamic).edits.allowCodeShifting == 'always')
              .read(reader)) as bool;
      if (!shouldShowViewZone) {
        return null;
      }

      final Map<String, Object?>? l = layout.read(reader);
      final LineReplacementEdit? edit = _edit.read(reader);
      if (l == null || edit == null) {
        return null;
      }

      final num viewZoneHeight = (l['lowerBackground'] as Rect).height;
      final int viewZoneLineNumber = edit.originalRange.endLineNumberExclusive;
      return <String, Object?>{
        'height': viewZoneHeight,
        'lineNumber': viewZoneLineNumber,
      };
    });

    minEditorScrollHeight = derived<num, void>((IReader reader) {
      final Object? layoutValue = mapOutFalsy(layout).read(reader);
      if (layoutValue is! IObservable || viewZoneInfo.read(reader) != null) {
        return 0;
      }
      final Map<String, Object?> l =
          layoutValue.read(reader) as Map<String, Object?>;
      final Rect lowerText = l['lowerText']! as Rect;
      return lowerText.bottom + (_editorObs as dynamic).editor.getScrollTop();
    });

    _div = _buildDiv();

    isHovered = ((_editorObs as dynamic).isTargetHovered(
            (dynamic e) => _isMouseOverWidget(e), _disposables) as IObservable<bool>?) ??
        constObservable(false);
    previousViewZoneInfo = null;

    register(toDisposable(() => ((_editorObs as dynamic).editor as dynamic)
        .changeViewZones((dynamic accessor) =>
            _removePreviousViewZone(accessor))));

    if (wireViewZones) {
      register(autorunDelta(viewZoneInfo,
          (dynamic change) {
        final Map<String, Object?>? lastValue = change.lastValue as Map<String, Object?>?;
        final Map<String, Object?>? newValue = change.newValue as Map<String, Object?>?;
        if (identical(lastValue, newValue) ||
            (lastValue?['height'] == newValue?['height'] &&
                lastValue?['lineNumber'] == newValue?['lineNumber'])) {
          return;
        }
        ((_editorObs as dynamic).editor as dynamic).changeViewZones((dynamic accessor) {
          _removePreviousViewZone(accessor);
          if (newValue == null) {
            return;
          }
          _addViewZone(newValue, accessor);
        });
      }));
    }

    register(((_editorObs as dynamic).createOverlayWidget(<String, Object?>{
      'domNode': _div.element,
      'minContentWidthInPx': derived<num, void>((IReader reader) =>
          (layout.read(reader)?['minContentWidthRequired'] as num?) ?? 0),
      'position': constObservable<Object?>(null),
      'allowEditorOverflow': false,
    })) as dynamic);
  }

  final dynamic _editor;
  final IObservable<LineReplacementEdit?> _edit;

  dynamic _themeService;
  late final LineReplacementDom _dom;
  late final num Function(String modLine, List<InlineDecoration> decorations,
      dynamic model, int lineNumber, Object? lineElement)? _renderLineHook;
  late final IObservable<String> _editorType;
  late final IObservable<String> _tabAction;

  late final DisposableStore _disposables;
  late final dynamic _editorObs;

  late final Emitter<InlineEditClickEvent> _onDidClick;
  late final Event<InlineEditClickEvent> onDidClick;

  late final IObservable<Map<String, num>?> maxPrefixTrim;
  late final IObservable<ModifiedLineElements?> modifiedLineElements;
  late final IObservable<Map<String, Object?>?> layout;
  late final IObservable<Map<String, Object?>?> viewZoneInfo;
  late final IObservable<num> minEditorScrollHeight;
  late final LineReplacementNode _div;
  late final IObservable<bool> isHovered;

  Map<String, Object?>? previousViewZoneInfo;

  LineReplacementNode _buildDiv() {
    final LineReplacementNode node = _dom.div(<String, Object?>{
      'class': 'line-replacement',
    }, <Object?>[
      derived<List<Object?>?, void>((IReader reader) {
        final Object? layoutValue = mapOutFalsy(layout).read(reader);
        final ModifiedLineElements? modifiedLineElements =
            this.modifiedLineElements.read(reader);
        if (layoutValue is! IObservable || modifiedLineElements == null) {
          return null;
        }

        final Map<String, Object?> layoutProps =
            layoutValue.read(reader) as Map<String, Object?>;
        final num contentLeft =
            ((_editorObs as dynamic).layoutInfoContentLeft as dynamic)
                .read(reader) as num;

        final int separatorWidth =
            _editorType.read(reader) == InlineCompletionEditorType.DiffEditor ? 3 : 1;

        for (int i = 0; i < modifiedLineElements.lines.length; i++) {
          final dynamic l = modifiedLineElements.lines[i];
          if (l != null) {
            l.style.width = '${(layoutProps['lowerText'] as Rect).width}px';
            l.style.height =
                '${(layoutProps['modifiedLineHeights'] as List<num>)[i]}px';
            l.style.position = 'relative';
          }
        }

        final String modifiedBorderColor =
            getModifiedBorderColor(_tabAction).read(reader);
        final String originalBorderColor =
            getOriginalBorderColor(_tabAction).read(reader);
        final Object? editorBackground = getEditorBackgroundColor(_editorType.read(reader));

        return <Object?>[
          _dom.div(<String, Object?>{
            'style': <String, Object?>{
              'position': 'absolute',
              ...rectToProps((IReader r) =>
                  getEditorValidOverlayRect(_editorObs as ObservableCodeEditor).read(r)),
              'overflow': 'hidden',
              'pointerEvents': 'none',
            },
          }, <Object?>[
            _dom.div(<String, Object?>{
              'class': 'borderAroundLineReplacement',
              'style': <String, Object?>{
                'position': 'absolute',
                ...rectToProps((IReader r) =>
                    (layoutProps['background'] as Rect)
                        .translateX(-contentLeft)
                        .withMargin(separatorWidth)),
                'borderRadius': '${INLINE_EDITS_BORDER_RADIUS}px',
                'border': '${separatorWidth + 1}px solid $editorBackground',
                'boxSizing': 'border-box',
                'pointerEvents': 'none',
              },
            }, const <Object?>[]),
            _dom.div(<String, Object?>{
              'class': 'originalOverlayLineReplacement',
              'style': <String, Object?>{
                'position': 'absolute',
                ...rectToProps((IReader r) =>
                    (layoutProps['background'] as Rect).translateX(-contentLeft)),
                'borderRadius': '${INLINE_EDITS_BORDER_RADIUS}px',
                'border': getEditorBlendedColor(originalBorderColor, _themeService)
                    .map((String c, IReader _) => '1px solid ${c.toString()}'),
                'pointerEvents': 'none',
                'boxSizing': 'border-box',
                'background': asCssVariable(originalBackgroundColor),
              },
            }, const <Object?>[]),
            _dom.div(<String, Object?>{
              'class': 'modifiedOverlayLineReplacement',
              'style': <String, Object?>{
                'position': 'absolute',
                ...rectToProps((IReader r) =>
                    (layoutProps['lowerBackground'] as Rect).translateX(-contentLeft)),
                'borderRadius':
                    '0 0 ${INLINE_EDITS_BORDER_RADIUS}px ${INLINE_EDITS_BORDER_RADIUS}px',
                'background': editorBackground,
                'boxShadow': '$_scrollbarShadow 0 6px 6px -6px',
                'border': '1px solid ${asCssVariable(modifiedBorderColor)}',
                'boxSizing': 'border-box',
                'overflow': 'hidden',
                'cursor': 'pointer',
                'pointerEvents': 'auto',
              },
              'onmousedown': (Object? e) => (e as dynamic).preventDefault(),
              'onclick': (Object? e) =>
                  _onDidClick.fire(InlineEditClickEvent.create(e as dynamic)),
            }, <Object?>[
              _dom.div(<String, Object?>{
                'style': <String, Object?>{
                  'position': 'absolute',
                  'top': 0,
                  'left': 0,
                  'width': '100%',
                  'height': '100%',
                  'background': asCssVariable(modifiedChangedLineBackgroundColor),
                },
              }, const <Object?>[]),
            ]),
            _dom.div(<String, Object?>{
              'class': 'modifiedLinesLineReplacement',
              'style': <String, Object?>{
                'position': 'absolute',
                'boxSizing': 'border-box',
                ...rectToProps((IReader r) =>
                    (layoutProps['lowerText'] as Rect).translateX(-contentLeft)),
                'fontFamily': ((_editorObs as dynamic).getOption(EditorOption.fontFamily)
                    as dynamic)
                    .read(reader),
                'fontSize': ((_editorObs as dynamic).getOption(EditorOption.fontSize)
                    as dynamic)
                    .read(reader),
                'fontWeight': ((_editorObs as dynamic).getOption(EditorOption.fontWeight)
                    as dynamic)
                    .read(reader),
                'pointerEvents': 'none',
                'whiteSpace': 'nowrap',
                'borderRadius':
                    '0 0 ${INLINE_EDITS_BORDER_RADIUS}px ${INLINE_EDITS_BORDER_RADIUS}px',
                'overflow': 'hidden',
              },
            }, <Object?>[...modifiedLineElements.lines]),
          ]),
        ];
      }),
    ]);
    node.keepUpdated(this);
    return node;
  }

  bool _isMouseOverWidget(dynamic e) {
    final Map<String, Object?>? l = layout.get();
    if (l == null) {
      return false;
    }
    final dynamic event = (e as dynamic).event;
    final dynamic relativePos = event.relativePos;
    return (l['lowerBackground'] as Rect)
        .containsPoint(Point(relativePos.x as num, relativePos.y as num));
  }

  // View Zones
  void _removePreviousViewZone(dynamic changeAccessor) {
    final Map<String, Object?>? prev = previousViewZoneInfo;
    if (prev == null) {
      return;
    }

    (changeAccessor as dynamic).removeZone(prev['id'] as String);

    final int? cursorLineNumber =
        ((_editorObs as dynamic).cursorLineNumber as dynamic).get() as int?;
    if (cursorLineNumber != null &&
        cursorLineNumber >= (prev['lineNumber'] as int)) {
      ((_editorObs as dynamic).editor as dynamic)
          .setScrollTop(((_editorObs as dynamic).scrollTop as dynamic).get() -
              (prev['height'] as num));
    }

    previousViewZoneInfo = null;
  }

  void _addViewZone(Map<String, Object?> viewZoneInfo, dynamic changeAccessor) {
    final dynamic activeViewZone = (changeAccessor as dynamic).addZone(<String, Object?>{
      'afterLineNumber': (viewZoneInfo['lineNumber'] as int) - 1,
      'heightInPx': viewZoneInfo['height'] as num,
      'domNode': _dom.createLineElement(),
    });

    previousViewZoneInfo = <String, Object?>{
      'height': viewZoneInfo['height'],
      'lineNumber': viewZoneInfo['lineNumber'],
      'id': activeViewZone,
    };

    final int? cursorLineNumber =
        ((_editorObs as dynamic).cursorLineNumber as dynamic).get() as int?;
    if (cursorLineNumber != null &&
        cursorLineNumber >= (viewZoneInfo['lineNumber'] as int)) {
      ((_editorObs as dynamic).editor as dynamic)
          .setScrollTop(((_editorObs as dynamic).scrollTop as dynamic).get() +
              (viewZoneInfo['height'] as num));
    }
  }
}