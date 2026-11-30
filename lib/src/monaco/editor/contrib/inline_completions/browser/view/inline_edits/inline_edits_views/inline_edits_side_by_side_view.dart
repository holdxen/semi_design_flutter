// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineEdits/inlineEditsViews/inlineEditsSideBySideView.ts @bfbf12b
//   (634 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / `ObservableCodeEditor` / platform services are dynamic
//     handles; optional `editorObs` injection.
//   * The embedded preview `EmbeddedCodeEditorWidget`, the sticky-scroll
//     controller, hover tracker, DOM builder and `getWindow` are host hooks
//     (defaults: none / noop / 0). DOM overlay construction is delegated to
//     [SideBySideDom].
//   * `_previewEditorLayoutInfo`'s body is factored into the top-level
//     [computePreviewEditorLayout] so the pure geometry can be truth-replayed.
//   * `fitsInsideViewport` (static) is exposed and truth-replayed.
//   * Overlay sub-nodes are delegated to the host DOM builder (styled from the
//     layout); the browser-only painting is not re-implemented here.
// ---------------------------------------------------------------------------

import '../../../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        autorun,
        constObservable,
        derived,
        derivedObservableWithCache;
import '../../../../../../browser/observable_code_editor.dart'
    show ICodeEditorForObservableCodeEditor, ObservableCodeEditor,
        observableCodeEditor;
import '../../../../../../common/core/2d/rect.dart' show Rect;
import '../../../../../../common/core/position.dart' show Position;
import '../../../../../../common/core/ranges/line_range.dart' show LineRange;
import '../../../../../inlineCompletions/browser/view/inlineEdits/inline_edit_with_changes.dart' show InlineEditWithChanges;
import '../../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show IInlineEditsView, InlineEditClickEvent;
import '../theme.dart' show INLINE_EDITS_BORDER_RADIUS;
import '../utils/utils.dart' show getContentRenderWidth, maxContentWidthInRange;

const int HORIZONTAL_PADDING = 0;
const int VERTICAL_PADDING = 0;

const int BORDER_WIDTH = 1;
const int WIDGET_SEPARATOR_WIDTH = 1;
const int WIDGET_SEPARATOR_DIFF_EDITOR_WIDTH = 3;
const int BORDER_RADIUS = INLINE_EDITS_BORDER_RADIUS;
const int ORIGINAL_END_PADDING = 20;
const int MODIFIED_END_PADDING = 12;

/// 1:1: `InlineEditsSideBySideView.fitsInsideViewport` (static approximation).
bool fitsInsideViewport(dynamic editor, dynamic textModel,
    InlineEditWithChanges edit, IReader reader) {
  final dynamic editorObs =
      observableCodeEditor(editor as ICodeEditorForObservableCodeEditor);
  final num editorWidth =
      (editorObs.layoutInfoWidth as dynamic).read(reader) as num;
  final num editorContentLeft =
      (editorObs.layoutInfoContentLeft as dynamic).read(reader) as num;
  final num editorVerticalScrollbar =
      editor.getLayoutInfo().verticalScrollbarWidth;
  final dynamic minimap = (editorObs.layoutInfoMinimap as dynamic).read(reader);
  final num minimapWidth =
      (minimap.minimapLeft as num) != 0 ? minimap.minimapWidth as num : 0;

  final num maxOriginalContent = maxContentWidthInRange(
      editorObs as ObservableCodeEditor, edit.displayRange!, null);
  final num maxModifiedContent = edit.lineEdit.newLines.fold<num>(
      0,
      (num max, String line) => max > getContentRenderWidth(line, editor, textModel)
          ? max
          : getContentRenderWidth(line, editor, textModel));
  const int originalPadding = ORIGINAL_END_PADDING;
  const int modifiedPadding = MODIFIED_END_PADDING + 2 * BORDER_WIDTH;

  return maxOriginalContent +
          maxModifiedContent +
          originalPadding +
          modifiedPadding <
      editorWidth -
          editorContentLeft -
          editorVerticalScrollbar -
          minimapWidth;
}

/// 1:1: the `_previewEditorLayoutInfo` derived body (pure geometry).
Map<String, Object?>? computePreviewEditorLayout({
  required dynamic editorObs,
  required dynamic previewEditorObs,
  required dynamic previewContentWidthObs,
  required dynamic editorMaxContentWidthInRangeObs,
  required dynamic cursorPosIfTouchesEditObs,
  required dynamic originalVerticalStartPositionObs,
  required dynamic originalVerticalEndPositionObs,
  required dynamic editorDomContentRectObs,
  required LineRange originalLineRange,
  required LineRange modifiedLineRange,
  required Map<String, Object?> uiState,
  required num Function(dynamic containerDomNode) windowInnerWidth,
  required num Function(dynamic editorObs, Position pos, IReader? reader)
      getOffsetForPosFn,
  required IReader? reader,
}) {
  final num horizontalScrollOffset =
      (editorObs.scrollLeft as dynamic).read(reader) as num;

  final num editorContentMaxWidthInRange =
      editorMaxContentWidthInRangeObs.read(reader);
  final dynamic editorLayout = (editorObs.layoutInfo as dynamic).read(reader);
  final num previewContentWidth = previewContentWidthObs.read(reader);
  final num editorContentAreaWidth =
      (editorLayout.contentWidth as num) - (editorLayout.verticalScrollbarWidth as num);
  final dynamic editorBoundingClientRect = editorDomContentRectObs.read(reader);
  final num clientContentAreaRight =
      (editorLayout.contentLeft as num) +
          (editorLayout.contentWidth as num) +
          (editorBoundingClientRect.left as num);
  final num innerWidth = windowInnerWidth((editorObs as dynamic).editor == null
      ? null
      : ((editorObs as dynamic).editor as dynamic).getContainerDomNode());
  final num remainingWidthRightOfContent = innerWidth - clientContentAreaRight;
  final num remainingWidthRightOfEditor =
      innerWidth - (editorBoundingClientRect.right as num);
  final num desiredMinimumWidth =
      [(editorLayout.contentWidth as num) * 0.3, previewContentWidth, 100]
          .reduce((num a, num b) => a < b ? a : b);
  const int inEditorDisplacement = 0;
  final num maximumAvailableWidth = inEditorDisplacement + remainingWidthRightOfContent;

  final Position? cursorPos = cursorPosIfTouchesEditObs.read(reader);

  final num maxPreviewEditorLeft = _max(
    // starting from the content area right, moving left by displacement and by
    // at least the missing minimum desired width
    (editorContentAreaWidth +
            horizontalScrollOffset -
            inEditorDisplacement -
            _max(0, desiredMinimumWidth - maximumAvailableWidth)),
    // but do not cover the cursor, push it right again
    _min(
      cursorPos != null
          ? (getOffsetForPosFn(editorObs, cursorPos, reader) + 50)
          : 0,
      editorContentAreaWidth + horizontalScrollOffset,
    ),
  );
  final num previewEditorLeftInTextArea =
      _min(editorContentMaxWidthInRange + ORIGINAL_END_PADDING, maxPreviewEditorLeft);

  final num maxContentWidth =
      editorContentMaxWidthInRange + ORIGINAL_END_PADDING + previewContentWidth + 70;

  final num dist = maxPreviewEditorLeft - previewEditorLeftInTextArea;

  num desiredPreviewEditorScrollLeft;
  num codeRight;
  if (previewEditorLeftInTextArea > horizontalScrollOffset) {
    desiredPreviewEditorScrollLeft = 0;
    codeRight = (editorLayout.contentLeft as num) +
        previewEditorLeftInTextArea -
        horizontalScrollOffset;
  } else {
    desiredPreviewEditorScrollLeft =
        horizontalScrollOffset - previewEditorLeftInTextArea;
    codeRight = editorLayout.contentLeft as num;
  }

  final num selectionTop = originalVerticalStartPositionObs.read(reader) ??
      ((editorObs.editor.getTopForLineNumber(originalLineRange.startLineNumber) -
              editorObs.scrollTop.read(reader)) as num);
  final num selectionBottom = originalVerticalEndPositionObs.read(reader) ??
      ((editorObs.editor.getBottomForLineNumber(
                  originalLineRange.endLineNumberExclusive - 1) -
              editorObs.scrollTop.read(reader)) as num);

  final num codeLeft = (editorLayout.contentLeft as num) - horizontalScrollOffset;

  Rect codeRect = Rect.fromLeftTopRightBottom(
      codeLeft, selectionTop, codeRight, selectionBottom);
  final bool isInsertion = codeRect.height == 0;
  if (!isInsertion) {
    codeRect = codeRect.withMargin(VERTICAL_PADDING, HORIZONTAL_PADDING);
  }

  final List<num> previewLineHeights =
      ((previewEditorObs.observeLineHeightsForLineRange(modifiedLineRange) as dynamic)
              .read(reader) as List)
          .cast<num>();
  final num editHeight =
      previewLineHeights.fold<num>(0, (num acc, num h) => acc + h);
  final num codeHeight = selectionBottom - selectionTop;
  final num previewEditorHeight = _max(codeHeight, editHeight);

  final bool clipped = dist == 0;
  const int codeEditDist = 0;
  final num previewEditorWidth = _min(
      previewContentWidth + MODIFIED_END_PADDING,
      remainingWidthRightOfEditor +
          (editorLayout.width as num) -
          (editorLayout.contentLeft as num) -
          codeEditDist);

  Rect editRect = Rect.fromLeftTopWidthHeight(
      codeRect.right + codeEditDist, selectionTop, previewEditorWidth, previewEditorHeight);
  if (!isInsertion) {
    editRect = editRect
        .withMargin(VERTICAL_PADDING, HORIZONTAL_PADDING)
        .translateX(HORIZONTAL_PADDING + BORDER_WIDTH);
  } else {
    editRect = editRect
        .withMargin(VERTICAL_PADDING, HORIZONTAL_PADDING)
        .translateY(VERTICAL_PADDING);
  }

  return <String, Object?>{
    'codeRect': codeRect,
    'editRect': editRect,
    'codeScrollLeft': horizontalScrollOffset,
    'contentLeft': editorLayout.contentLeft,
    'isInsertion': isInsertion,
    'maxContentWidth': maxContentWidth,
    'shouldShowShadow': clipped,
    'desiredPreviewEditorScrollLeft': desiredPreviewEditorScrollLeft,
    'previewEditorWidth': previewEditorWidth,
  };
}

num _max(num a, num b) => a > b ? a : b;
num _min(num a, num b) => a < b ? a : b;

/// A buildable DOM node (or `null` element for the noop builder).
class SideBySideNode {
  const SideBySideNode(this.element);

  final Object? element;

  SideBySideNode keepUpdated(Object store) => this;
}

/// 1:1: the `n` DOM builder surface used by this view.
abstract class SideBySideDom {
  const SideBySideDom();

  SideBySideNode div(Map<String, Object?> attrs, List<Object?> children,
      {void Function(Object? element)? ref});
  SideBySideNode svg(Map<String, Object?> attrs, List<Object?> children);

  static const SideBySideDom noop = _NoopSideBySideDom();
}

class _NoopSideBySideDom extends SideBySideDom {
  const _NoopSideBySideDom();

  @override
  SideBySideNode div(Map<String, Object?> attrs, List<Object?> children,
          {void Function(Object? element)? ref}) =>
      const SideBySideNode(null);

  @override
  SideBySideNode svg(Map<String, Object?> attrs, List<Object?> children) =>
      const SideBySideNode(null);
}

/// 1:1: `export class InlineEditsSideBySideView extends Disposable`.
class InlineEditsSideBySideView extends Disposable
    implements IInlineEditsView {
  InlineEditsSideBySideView(
    this._editor,
    this._edit,
    this._previewTextModel,
    this._uiState,
    IObservable<String> tabAction, {
    dynamic instantiationService,
    dynamic themeService,
    dynamic userInteractionService,
    dynamic editorObs,
    SideBySideDom? dom,
    dynamic previewEditor,
    dynamic previewEditorObs,
    dynamic stickyScrollController,
    num Function(dynamic containerDomNode) windowInnerWidth =
        _defaultWindowInnerWidth,
    num Function(dynamic editorObs, Position pos, IReader? reader)
        getOffsetForPosFn = _defaultGetOffsetForPos,
    bool wireEmbedded = true,
  }) : super() {
    _tabAction = tabAction;
    _dom = dom ?? SideBySideDom.noop;
    _windowInnerWidth = windowInnerWidth;
    _getOffsetForPosFn = getOffsetForPosFn;

    final dynamic ed = _editor;
    _editorObs =
        editorObs ?? observableCodeEditor(ed as ICodeEditorForObservableCodeEditor);
    previewEditorRef = _dom.div(<String, Object?>{'class': 'preview'}, const <Object?>[]);
    this.previewEditor = previewEditor;
    _previewEditorObs = previewEditorObs ?? constObservable<Object?>(null);

    _onDidClick = register(Emitter<InlineEditClickEvent>());
    onDidClick = _onDidClick.event;

    display = derived<String, void>((IReader reader) =>
        _uiState.read(reader) != null ? 'block' : 'none');

    previewEditorWidth = derived<num, void>((IReader reader) {
      final InlineEditWithChanges? edit = _edit.read(reader);
      if (edit == null) {
        return 0;
      }
      return maxContentWidthInRange(
          _previewEditorObs as ObservableCodeEditor, edit.modifiedLineRange, reader);
    });

    cursorPosIfTouchesEdit = derived<Position?, void>((IReader reader) {
      final Position? cursorPos =
          ((_editorObs as dynamic).cursorPosition as dynamic).read(reader) as Position?;
      final InlineEditWithChanges? edit = _edit.read(reader);
      if (edit == null || cursorPos == null) {
        return null;
      }
      return edit.modifiedLineRange.contains(cursorPos.lineNumber)
          ? cursorPos
          : null;
    });

    originalStartPosition = derived<Position?, void>((IReader reader) {
      final InlineEditWithChanges? inlineEdit = _edit.read(reader);
      return inlineEdit == null
          ? null
          : Position(inlineEdit.originalLineRange.startLineNumber, 1);
    });
    originalEndPosition = derived<Position?, void>((IReader reader) {
      final InlineEditWithChanges? inlineEdit = _edit.read(reader);
      return inlineEdit == null
          ? null
          : Position(inlineEdit.originalLineRange.endLineNumberExclusive, 1);
    });
    originalVerticalStartPosition =
        ((_editorObs as dynamic).observePosition(originalStartPosition, _positionStore())
                as IObservable<Pointish?>)
            .map((Pointish? p, IReader _) => p?.y);
    originalVerticalEndPosition =
        ((_editorObs as dynamic).observePosition(originalEndPosition, _positionStore())
                as IObservable<Pointish?>)
            .map((Pointish? p, IReader _) => p?.y);

    originalDisplayRange = _edit.map(
        (InlineEditWithChanges? e, IReader _) => e?.displayRange);

    editorMaxContentWidthInRange = derived<num, void>((IReader reader) {
      final LineRange? originalDisplayRange = this.originalDisplayRange.read(reader);
      if (originalDisplayRange == null) {
        return 0;
      }
      (_editorObs as dynamic).versionId.read(reader);
      final IObservable<num> inner = derivedObservableWithCache<num>(this,
          (IReader r, num? lastValue) {
        final num maxWidth = maxContentWidthInRange(
            _editorObs as ObservableCodeEditor, originalDisplayRange, r);
        return _max(maxWidth, lastValue ?? 0);
      });
      return inner.read(reader);
    });

    editorDomContentRect =
        derived<Object?, void>((IReader reader) => _editorBoundingClientRect());

    previewEditorLayoutInfo =
        derived<Map<String, Object?>?, void>((IReader reader) {
      final InlineEditWithChanges? inlineEdit = _edit.read(reader);
      if (inlineEdit == null) {
        return null;
      }
      final Map<String, Object?>? state = _uiState.read(reader);
      if (state == null) {
        return null;
      }
      return computePreviewEditorLayout(
        editorObs: _editorObs,
        previewEditorObs: _previewEditorObs,
        previewContentWidthObs: previewEditorWidth,
        editorMaxContentWidthInRangeObs: editorMaxContentWidthInRange,
        cursorPosIfTouchesEditObs: cursorPosIfTouchesEdit,
        originalVerticalStartPositionObs: originalVerticalStartPosition,
        originalVerticalEndPositionObs: originalVerticalEndPosition,
        editorDomContentRectObs: editorDomContentRect,
        originalLineRange: inlineEdit.originalLineRange,
        modifiedLineRange: inlineEdit.modifiedLineRange,
        uiState: state,
        windowInnerWidth: _windowInnerWidth,
        getOffsetForPosFn: _getOffsetForPosFn,
        reader: reader,
      );
    });

    stickyScrollHeight = constObservable<num>(0); // ENABLE_OVERFLOW upstream false
    shouldOverflow = constObservable<bool>(false);

    shouldUpdatePreviewEditor = derived<void, void>((IReader reader) {
      display.read(reader);
      (_previewEditorObs as dynamic).model.read(reader);
      final Map<String, Object?>? uiState = _uiState.read(reader);
      final InlineEditWithChanges? edit = _edit.read(reader);
      if (uiState == null || edit == null) {
        return;
      }
      final LineRange range = edit.originalLineRange;
      final dynamic pe = previewEditor;
      if (pe == null) {
        return;
      }
      pe.setHiddenAreas(<Object?>[], null, true);
      pe.changeViewZones((dynamic changeAccessor) {
        final int reducedLinesCount = (range.endLineNumberExclusive -
                range.startLineNumber) -
            (uiState['newTextLineCount'] as int);
        if (reducedLinesCount > 0) {
          changeAccessor.addZone(<String, Object?>{
            'afterLineNumber': range.startLineNumber +
                (uiState['newTextLineCount'] as int) -
                1,
            'heightInLines': reducedLinesCount,
            'showInHiddenAreas': true,
          });
        }
      });
    });

    if (wireEmbedded) {
      // Mirror the two layout/style autoruns, guarded by the embedded editor.
      register(autorun((dynamic reader) {
        final Map<String, Object?>? layoutInfo = previewEditorLayoutInfo.read(reader);
        if (layoutInfo == null) {
          return;
        }
        final dynamic pe = previewEditor;
        if (pe != null) {
          final Rect editRect = layoutInfo['editRect']! as Rect;
          pe.layout(<String, Object?>{
            'height': editRect.height,
            'width': (layoutInfo['previewEditorWidth'] as num) + 15,
          });
        }
      }));
      register(autorun((dynamic reader) {
        final Map<String, Object?>? layoutInfo = previewEditorLayoutInfo.read(reader);
        if (layoutInfo == null) {
          return;
        }
        final dynamic pe = _previewEditorObs;
        if (pe != null && pe.editor != null) {
          (pe as dynamic).editor.setScrollLeft(
              layoutInfo['desiredPreviewEditorScrollLeft']);
        }
      }));
    }

    root = _buildRoot();
    register(((_editorObs as dynamic).createOverlayWidget(<String, Object?>{
      'domNode': root.element,
      'position': constObservable<Object?>(null),
      'allowEditorOverflow': false,
      'minContentWidthInPx': derived<num, void>((IReader reader) =>
          (previewEditorLayoutInfo.read(reader)?['maxContentWidth'] as num?) ?? 0),
    })) as dynamic);

    if (previewEditor != null) {
      (previewEditor as dynamic).setModel(_previewTextModel);
    }

    isHovered = userInteractionService == null
        ? constObservable(false)
        : ((userInteractionService as dynamic)
                .createHoverTracker(_editorContainerElement, _dummyStore())
            as IObservable<bool>);
  }

  final dynamic _editor;
  final IObservable<InlineEditWithChanges?> _edit;
  final dynamic _previewTextModel;
  final IObservable<Map<String, Object?>?> _uiState;
  late final IObservable<String> _tabAction;

  late final dynamic _editorObs;
  dynamic _previewEditorObs;
  late final SideBySideDom _dom;
  late final num Function(dynamic containerDomNode) _windowInnerWidth;
  late final num Function(dynamic editorObs, Position pos, IReader? reader)
      _getOffsetForPosFn;

  late final Emitter<InlineEditClickEvent> _onDidClick;
  late final Event<InlineEditClickEvent> onDidClick;

  late final IObservable<String> display;
  late final IObservable<num> previewEditorWidth;
  late final IObservable<Position?> cursorPosIfTouchesEdit;
  late final IObservable<Position?> originalStartPosition;
  late final IObservable<Position?> originalEndPosition;
  late final IObservable<num?> originalVerticalStartPosition;
  late final IObservable<num?> originalVerticalEndPosition;
  late final IObservable<LineRange?> originalDisplayRange;
  late final IObservable<num> editorMaxContentWidthInRange;
  late final IObservable<Object?> editorDomContentRect;
  late final IObservable<Map<String, Object?>?> previewEditorLayoutInfo;
  late final IObservable<num> stickyScrollHeight;
  late final IObservable<bool> shouldOverflow;
  late final IObservable<void> shouldUpdatePreviewEditor;
  late final SideBySideNode root;
  late final SideBySideNode previewEditorRef;
  late final IObservable<bool> isHovered;

  dynamic previewEditor;

  Object? _editorContainerElement;
  dynamic _dummyStoreValue;
  dynamic _dummyStore() => _dummyStoreValue ??= _DummyStore();
  dynamic _positionStoreValue;
  dynamic _positionStore() => _positionStoreValue ??= _DummyStore();

  SideBySideNode _buildRoot() {
    _editorContainerElement = null;
    final SideBySideNode editorContainer = _dom.div(<String, Object?>{
      'class': 'editorContainer',
      'style': <String, Object?>{
        'position': 'absolute',
        'overflow': 'hidden',
        'cursor': 'pointer',
      },
      'onmousedown': (Object? e) => (e as dynamic).preventDefault(),
      'onclick': (Object? e) =>
          _onDidClick.fire(InlineEditClickEvent.create(e as dynamic)),
    }, <Object?>[previewEditorRef]);
    _editorContainerElement = editorContainer.element;

    return _dom.div(<String, Object?>{
      'class': 'inline-edits-view',
      'data-tab': _tabAction,
      'style': <String, Object?>{
        'position': 'absolute',
        'overflow': 'visible',
        'top': '0px',
        'left': '0px',
        'display': display,
      },
    }, <Object?>[
      editorContainer,
      _dom.div(<String, Object?>{
        'class': 'originalOverlaySideBySide',
        'style': <String, Object?>{'pointerEvents': 'none'},
      }, const <Object?>[]),
      _dom.div(<String, Object?>{
        'class': 'modifiedOverlaySideBySide',
        'style': <String, Object?>{'pointerEvents': 'none'},
      }, const <Object?>[]),
    ]);
  }

  @override
  IObservable<num>? get minEditorScrollHeight => null;

  Object? _editorBoundingClientRect() {
    final dynamic ed = _editor;
    if (ed == null) {
      return null;
    }
    final dynamic dom = ed.getContainerDomNode();
    if (dom == null) {
      return null;
    }
    return (dom as dynamic).getBoundingClientRect();
  }
}

num _defaultWindowInnerWidth(dynamic containerDomNode) => 0;
num _defaultGetOffsetForPos(dynamic editorObs, Position pos, IReader? reader) => 0;

/// Minimal Point-ish carrier for observePosition results.
class Pointish {
  const Pointish(this.x, this.y);
  final num x;
  final num y;
}

/// Minimal store carrier for dynamic observePosition/hover calls.
class _DummyStore {
  void add(Object? o) {}
}