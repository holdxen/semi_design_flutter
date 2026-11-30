// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineEdits/inlineEditsViews/inlineEditsInsertionView.ts @bfbf12b
//   (334 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / `ObservableCodeEditor` / `IInstantiationService` /
//     `ILanguageService` are dynamic handles; optional `editorObs` injection.
//   * `GhostTextView` (view/ghostText/ghostTextView.ts, not ported yet) is a
//     pluggable `ghostTextViewFactory` (default: none → constObservable(false)
//     hover, no widget). This mirrors how inlineEditsNewUsers carries unported
//     views as opaque hooks.
//   * The `n` DOM builder is abstracted behind [InsertionViewDom] (default noop).
//   * Content-width measurement via tokenization/`renderLines` is a host hook
//     (`maxContentWidthInRangeHook`, default 0); geometry/state stay exact.
//   * `_state` / `_trimVertically` / `_maxPrefixTrim` / `_ghostText` /
//     `_overlayLayout` are public for truth replay.
//   * `reader.store` flatten subscription → single `observePosition` on a local
//     store; `modifiedBackgroundColor` is a ColorIdentifier string.
// ---------------------------------------------------------------------------

import '../../../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore;
import '../../../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        constObservable,
        derived,
        observableValue,
        recomputeInitiallyAndOnChange;
import '../../../../../../../platform/theme/common/color_utils.dart'
    show asCssVariable;
import '../../../../../../browser/observable_code_editor.dart'
    show ICodeEditorForObservableCodeEditor, observableCodeEditor;
import '../../../../../../common/core/2d/rect.dart' show Rect;
import '../../../../../../common/core/position.dart' show Position;
import '../../../../../../common/core/range.dart' show Range;
import '../../../../../../common/core/ranges/line_range.dart' show LineRange;
import '../../../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../../../common/viewModel/inline_decorations.dart'
    show InlineDecoration, InlineDecorationType;
import '../../../../../inlineCompletions/browser/model/ghost_text.dart' show GhostText, GhostTextPart;
import '../../../../../inlineCompletions/browser/model/provide_inline_completions.dart'
    show InlineCompletionEditorType;
import '../../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show IInlineEditsView, InlineEditClickEvent;
import '../theme.dart'
    show
        INLINE_EDITS_BORDER_RADIUS,
        getEditorBackgroundColor,
        getModifiedBorderColor,
        modifiedBackgroundColor;
import '../utils/utils.dart' show getPrefixTrim, mapOutFalsy;

const int BORDER_WIDTH = 1;
const int WIDGET_SEPARATOR_WIDTH = 1;
const int WIDGET_SEPARATOR_DIFF_EDITOR_WIDTH = 3;
const int BORDER_RADIUS = INLINE_EDITS_BORDER_RADIUS;
const int MAX_SAFE_INTEGER = 9007199254740991;

/// A buildable DOM node (or `null` element for the noop builder).
class InsertionViewNode {
  const InsertionViewNode(this.element);

  final Object? element;

  InsertionViewNode keepUpdated(Object store) => this;
}

/// 1:1: the `n` DOM builder surface used by this view.
abstract class InsertionViewDom {
  const InsertionViewDom();

  InsertionViewNode div(Map<String, Object?> attrs, List<Object?> children);

  static const InsertionViewDom noop = _NoopInsertionViewDom();
}

class _NoopInsertionViewDom extends InsertionViewDom {
  const _NoopInsertionViewDom();

  @override
  InsertionViewNode div(Map<String, Object?> attrs, List<Object?> children) =>
      const InsertionViewNode(null);
}

/// The insertion `_input` carrier.
class InsertionViewInput {
  InsertionViewInput({
    required this.lineNumber,
    required this.startColumn,
    required this.text,
    required this.editorType,
  });

  final int lineNumber;
  final int startColumn;
  final String text;
  final String editorType;
}

/// The normalized `_state` carrier.
class InsertionState {
  InsertionState(this.lineNumber, this.column, this.text);

  final int lineNumber;
  final int column;
  final String text;
}

/// The `_trimVertically` carrier.
class TrimVertically {
  TrimVertically(this.topOffset, this.contentHeight, this.linesTop, this.linesBottom);

  final num topOffset;
  final num contentHeight;
  final int linesTop;
  final int linesBottom;
}

/// 1:1: `export class InlineEditsInsertionView extends Disposable implements
/// IInlineEditsView`.
class InlineEditsInsertionView extends Disposable implements IInlineEditsView {
  InlineEditsInsertionView(
    this._editor,
    this._input,
    IObservable<String> tabAction, {
    dynamic instantiationService,
    dynamic languageService,
    dynamic editorObs,
    InsertionViewDom? dom,
    dynamic Function(dynamic editor, IObservable<dynamic> data,
            Map<String, Object?> options)? ghostTextViewFactory,
    num Function(dynamic editor, dynamic model, String text)?
        maxContentWidthInRangeHook,
    bool wireOverlay = true,
  }) : super() {
    _dom = dom ?? InsertionViewDom.noop;
    _ghostTextViewFactory = ghostTextViewFactory;
    _maxContentWidthInRangeHook = maxContentWidthInRangeHook;
    _tabAction = tabAction;

    final DisposableStore disposables = DisposableStore();
    register(disposables);
    _disposables = disposables;

    final dynamic ed = _editor;
    _editorObs =
        editorObs ?? observableCodeEditor(ed as ICodeEditorForObservableCodeEditor);

    _onDidClick = register(Emitter<InlineEditClickEvent>());
    onDidClick = _onDidClick.event;

    state = derived<InsertionState?, void>((IReader reader) {
      final InsertionViewInput? s = _input.read(reader);
      if (s == null) {
        return null;
      }

      final dynamic textModel = (_editor as dynamic).getModel();
      final String eol = textModel.getEOL() as String;

      if (s.startColumn == 1 &&
          s.lineNumber > 1 &&
          (textModel.getLineLength(s.lineNumber) as int) != 0 &&
          s.text.endsWith(eol) &&
          !s.text.startsWith(eol)) {
        final int endOfLineColumn =
            (textModel.getLineLength(s.lineNumber - 1) as int) + 1;
        return InsertionState(s.lineNumber - 1, endOfLineColumn,
            eol + s.text.substring(0, s.text.length - eol.length));
      }

      return InsertionState(s.lineNumber, s.startColumn, s.text);
    });

    trimVertically = derived<TrimVertically, void>((IReader reader) {
      final InsertionState? st = state.read(reader);
      if (st == null) {
        return TrimVertically(0, 0, 0, 0);
      }

      final String text = st.text;
      final num lineHeight = (_editor as dynamic)
          .getLineHeightForPosition(Position(st.lineNumber, 1)) as num;
      final String eol =
          ((_editor as dynamic).getModel() as dynamic).getEOL() as String;
      final int lineCount = text.split(eol).length;

      // Count leading/trailing blank lines so the overlay can be trimmed to the
      // actual inserted content.
      int linesTop = 0;
      int linesBottom = 0;
      if (text.trim() != '') {
        int i = 0;
        for (; i < text.length && text.startsWith(eol, i); i += eol.length) {
          linesTop += 1;
        }

        for (int j = text.length;
            j > i && text.endsWith(eol) && text.substring(j - eol.length) == eol;
            j -= eol.length) {
          linesBottom += 1;
        }
      }

      return TrimVertically(
        linesTop * lineHeight,
        (lineCount - linesTop - linesBottom) * lineHeight,
        linesTop,
        linesBottom,
      );
    });

    maxPrefixTrim = derived<Map<String, num>, void>((IReader reader) {
      final InsertionState? st = state.read(reader);
      if (st == null) {
        return <String, num>{'prefixLeftOffset': 0, 'prefixTrim': 0};
      }

      final dynamic textModel = (_editor as dynamic).getModel();
      final String eol = textModel.getEOL() as String;

      final TrimVertically trim = trimVertically.read(reader);

      final List<String> lines = st.text.split(eol);
      final List<String> modifiedLines = lines
          .sublist(trim.linesTop, lines.length - trim.linesBottom);
      if (trim.linesTop == 0) {
        modifiedLines[0] =
            (textModel.getLineContent(st.lineNumber) as String) + modifiedLines[0];
      }

      final LineRange originalRange = LineRange(
          st.lineNumber, st.lineNumber + (trim.linesTop > 0 ? 0 : 1));

      return getPrefixTrim(
          const <Range>[], originalRange, modifiedLines, _editor);
    });

    ghostText = derived<GhostText?, void>((IReader reader) {
      final InsertionState? st = state.read(reader);
      final Map<String, num> prefixTrim = maxPrefixTrim.read(reader);
      if (st == null) {
        return null;
      }

      final dynamic textModel = (_editor as dynamic).getModel();
      final String eol = textModel.getEOL() as String;
      final List<String> modifiedLines = st.text.split(eol);

      final List<InlineDecoration> inlineDecorations = <InlineDecoration>[];
      for (int i = 0; i < modifiedLines.length; i++) {
        final String line = modifiedLines[i];
        inlineDecorations.add(InlineDecoration(
          Range(i + 1, i == 0 ? 1 : (prefixTrim['prefixTrim']!.toInt() + 1),
              i + 1, line.length + 1),
          'modified-background',
          InlineDecorationType.Regular,
        ));
      }

      return GhostText(st.lineNumber, <GhostTextPart>[
        GhostTextPart(st.column, st.text, false, inlineDecorations),
      ]);
    });

    final dynamic factory = _ghostTextViewFactory;
    _ghostTextView = factory == null
        ? null
        : factory(
            _editor,
            derived<Map<String, Object?>?, void>((IReader reader) {
              final GhostText? gt = ghostText.read(reader);
              if (gt == null) {
                return null;
              }
              return <String, Object?>{
                'ghostText': gt,
                'handleInlineCompletionShown': (Object? data) {
                  // no-op for the insertion view.
                },
                'warning': null,
              };
            }),
            <String, Object?>{
              'extraClasses': <String>['inline-edit'],
              'isClickable': true,
              'shouldKeepCursorStable': true,
            },
          );

    if (_ghostTextView != null) {
      isHovered = (_ghostTextView as dynamic).isHovered as IObservable<bool>;
      register(((_ghostTextView as dynamic).onDidClick((dynamic e) {
        _onDidClick.fire(InlineEditClickEvent(e as dynamic));
      })) as dynamic);
    } else {
      isHovered = constObservable(false);
    }

    display = derived<String, void>((IReader reader) =>
        state.read(reader) != null ? 'block' : 'none');

    editorMaxContentWidthInRange = derived<num, void>((IReader reader) {
      final InsertionState? st = state.read(reader);
      if (st == null) {
        return 0;
      }
      (_editorObs as dynamic).versionId.read(reader);
      final dynamic textModel = (_editor as dynamic).getModel();
      final String eol = textModel.getEOL() as String;

      final String textBeforeInsertion = st.text.startsWith(eol)
          ? ''
          : (textModel.getValueInRange(Range(
                  st.lineNumber, 1, st.lineNumber, st.column)) as String);
      final String textAfterInsertion = textModel.getValueInRange(Range(
              st.lineNumber,
              st.column,
              st.lineNumber,
              (textModel.getLineLength(st.lineNumber) as int) + 1)) as String;
      final String text = textBeforeInsertion + st.text + textAfterInsertion;
      final List<String> lines = text.split(eol);

      final dynamic hook = _maxContentWidthInRangeHook;
      if (hook != null) {
        return hook(_editor, textModel, text);
      }

      // Host measurement (tokenization/renderLines) is deferred; default 0.
      num max = 0;
      for (final String line in lines) {
        final num w = line.length.toDouble();
        max = w > max ? w : max;
      }
      return max;
    });

    startLineOffset = trimVertically.map((TrimVertically v, IReader _) => v.topOffset);
    originalLines = state.map((InsertionState? s, IReader _) => s == null
        ? null
        : LineRange(s.lineNumber,
            ((_editor as dynamic).getModel() as dynamic).getLineCount() + 1 <
                    s.lineNumber + 2
                ? ((_editor as dynamic).getModel() as dynamic).getLineCount() + 1
                : s.lineNumber + 2));

    overlayLayout = derived<Map<String, Object?>?, void>((IReader reader) {
      ghostText.read(reader);
      final InsertionState? st = state.read(reader);
      if (st == null) {
        return null;
      }

      // Update the overlay when the position changes.
      ((_editorObs as dynamic).observePosition(
              observableValue<Position?, void>(
                  this, Position(st.lineNumber, st.column)),
              _disposables) as IObservable<Position?>)
          .read(reader);

      final dynamic editorLayout =
          ((_editorObs as dynamic).layoutInfo as IObservable<Object?>)
              .read(reader);
      final num horizontalScrollOffset =
          ((_editorObs as dynamic).scrollLeft as dynamic).read(reader) as num;
      final num verticalScrollbarWidth =
          ((_editorObs as dynamic).layoutInfoVerticalScrollbarWidth as dynamic)
              .read(reader) as num;

      final num right = (editorLayout.contentLeft as num) +
          editorMaxContentWidthInRange.read(reader) -
          horizontalScrollOffset;
      final num prefixLeftOffset = maxPrefixTrim.read(reader)['prefixLeftOffset'] ?? 0;
      final num left =
          (editorLayout.contentLeft as num) + prefixLeftOffset - horizontalScrollOffset;
      if (right <= left) {
        return null;
      }

      final TrimVertically trim = trimVertically.read(reader);
      final num topTrim = trim.topOffset;
      final num height = trim.contentHeight;

      final num scrollTop =
          ((_editorObs as dynamic).scrollTop as dynamic).read(reader) as num;
      final num top =
          ((_editor as dynamic).getTopForLineNumber(st.lineNumber) as num) -
              scrollTop +
              topTrim;
      final num bottom = top + height;

      final Rect overlay = Rect(left, top, right, bottom);

      return <String, Object?>{
        'overlay': overlay,
        'startsAtContentLeft': prefixLeftOffset == 0,
        'contentLeft': editorLayout.contentLeft,
        'minContentWidthRequired':
            prefixLeftOffset + overlay.width + verticalScrollbarWidth,
      };
    });
    if (wireOverlay) {
      recomputeInitiallyAndOnChange(overlayLayout, null);
    }

    modifiedOverlay = _buildModifiedOverlay();
    final InsertionViewNode view = _dom.div(<String, Object?>{
      'class': 'inline-edits-view',
      'style': <String, Object?>{
        'position': 'absolute',
        'overflow': 'visible',
        'top': '0px',
        'left': '0px',
        'display': display,
      },
    }, <Object?>[
      <Object?>[modifiedOverlay],
    ]);
    view.keepUpdated(this);
    _view = view;

    if (wireOverlay) {
      register(((_editorObs as dynamic).createOverlayWidget(<String, Object?>{
        'domNode': _view.element,
        'position': constObservable<Object?>(null),
        'allowEditorOverflow': false,
        'minContentWidthInPx': derived<num, void>((IReader reader) {
          final Map<String, Object?>? info = overlayLayout.read(reader);
          if (info == null) {
            return 0;
          }
          return info['minContentWidthRequired'] as num;
        }),
      })) as dynamic);
    }
  }

  final dynamic _editor;
  final IObservable<InsertionViewInput?> _input;
  late final IObservable<String> _tabAction;

  late final InsertionViewDom _dom;
  late final dynamic Function(dynamic editor, IObservable<dynamic> data,
      Map<String, Object?> options)? _ghostTextViewFactory;
  late final num Function(dynamic editor, dynamic model, String text)?
      _maxContentWidthInRangeHook;

  late final DisposableStore _disposables;
  late final dynamic _editorObs;

  late final Emitter<InlineEditClickEvent> _onDidClick;
  late final Event<InlineEditClickEvent> onDidClick;
  dynamic _ghostTextView;

  late final IObservable<InsertionState?> state;
  late final IObservable<TrimVertically> trimVertically;
  late final IObservable<Map<String, num>> maxPrefixTrim;
  late final IObservable<GhostText?> ghostText;
  late final IObservable<String> display;
  late final IObservable<num> editorMaxContentWidthInRange;
  late final IObservable<num> startLineOffset;
  late final IObservable<LineRange?> originalLines;
  late final IObservable<Map<String, Object?>?> overlayLayout;
  late final InsertionViewNode modifiedOverlay;
  late final InsertionViewNode _view;

  @override
  late final IObservable<bool> isHovered;

  @override
  IObservable<num>? get minEditorScrollHeight => null;

  InsertionViewNode _buildModifiedOverlay() {
    return _dom.div(<String, Object?>{
      'style': <String, Object?>{'pointerEvents': 'none'},
    }, <Object?>[
      derived<List<Object?>?, void>((IReader reader) {
        final Object? layoutValue = mapOutFalsy(overlayLayout).read(reader);
        if (layoutValue is! IObservable) {
          return null;
        }
        final Map<String, Object?> layoutInfo =
            layoutValue.read(reader) as Map<String, Object?>;

        // Overlay that hides the left-hand side of the original overlay when it
        // overflows to the left, for a smooth transition at content-left.
        final Rect overlayHider = Rect.fromLeftTopRightBottom(
          (layoutInfo['contentLeft'] as num) - BORDER_RADIUS - BORDER_WIDTH,
          (layoutInfo['overlay'] as Rect).top,
          layoutInfo['contentLeft'] as num,
          (layoutInfo['overlay'] as Rect).bottom,
        );

        final InsertionViewInput? input = _input.read(null);
        final int separatorWidth =
            input?.editorType == InlineCompletionEditorType.DiffEditor
                ? WIDGET_SEPARATOR_DIFF_EDITOR_WIDTH
                : WIDGET_SEPARATOR_WIDTH;
        final bool startsAtContentLeft =
            layoutInfo['startsAtContentLeft'] as bool;
        final Rect overlayRect = (layoutInfo['overlay'] as Rect)
            .withMargin(0, BORDER_WIDTH, BORDER_WIDTH,
                startsAtContentLeft ? 0 : BORDER_WIDTH)
            .intersectHorizontal(
                OffsetRange(overlayHider.left.toInt(), MAX_SAFE_INTEGER));
        final Rect underlayRect =
            overlayRect.withMargin(separatorWidth, separatorWidth);

        final Object? editorBackground =
            getEditorBackgroundColor(input?.editorType ?? InlineCompletionEditorType.TextEditor);
        return <Object?>[
          _dom.div(<String, Object?>{
            'class': 'originalUnderlayInsertion',
            'style': <String, Object?>{
              ...underlayRect.toStyles(),
              'borderRadius': BORDER_RADIUS,
              'border': '${BORDER_WIDTH + separatorWidth}px solid $editorBackground',
              'boxSizing': 'border-box',
            },
          }, const <Object?>[]),
          _dom.div(<String, Object?>{
            'class': 'originalOverlayInsertion',
            'style': <String, Object?>{
              ...overlayRect.toStyles(),
              'borderRadius': BORDER_RADIUS,
              'border': getModifiedBorderColor(_tabAction)
                  .map((String bc, IReader _) =>
                      '${BORDER_WIDTH}px solid ${asCssVariable(bc)}'),
              'boxSizing': 'border-box',
              'backgroundColor': asCssVariable(modifiedBackgroundColor),
            },
          }, const <Object?>[]),
          _dom.div(<String, Object?>{
            'class': 'originalOverlayHiderInsertion',
            'style': <String, Object?>{
              ...overlayHider.toStyles(),
              'backgroundColor': editorBackground,
            },
          }, const <Object?>[]),
        ];
      }),
    ]);
  }
}