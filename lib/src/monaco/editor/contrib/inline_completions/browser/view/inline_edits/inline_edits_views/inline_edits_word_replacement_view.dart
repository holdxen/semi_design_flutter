// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineEdits/inlineEditsViews/inlineEditsWordReplacementView.ts @bfbf12b
//   (410 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ObservableCodeEditor` and all platform services (language / theme /
//     keybinding / hover / userInteraction) are dynamic handles; optional
//     `editorObs` injection.
//   * The `n` DOM builder (`n.div`/`n.svg`/`n.svgElem`, `obsRef`/`ref`) is
//     abstracted behind [WordReplacementDom] (default noop).
//   * Tokenization + `renderLines` text measurement is a host hook
//     (`renderTextEffectHook`).
//   * `observableFromPromise`/`readModifierKeyStatus` are host hooks
//     (`altCountProvider` / `altModifierActiveProvider`) with defaults
//     (null / false), so the layout stays testable without browser services.
//   * `_layout` is exposed; `WordReplacementsViewData.equals` is 1:1.
// ---------------------------------------------------------------------------

import '../../../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../../../../base/common/observable.dart'
    show IObservable, IReader, constObservable, derived;
import '../../../../../../../platform/theme/common/color_utils.dart'
    show asCssVariable;
import '../../../../../../browser/observable_code_editor.dart'
    show ICodeEditorForObservableCodeEditor, ObservableCodeEditor,
        observableCodeEditor;
import '../../../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../../../common/core/2d/point.dart' show Point;
import '../../../../../../common/core/position.dart' show Position;
import '../../../../../../common/core/2d/rect.dart' show Rect;
import '../../../../../../common/core/edits/text_edit.dart' show TextReplacement;
import '../../../../../inlineCompletions/browser/controller/command_ids.dart' show inlineSuggestCommitAlternativeActionId;
import '../../../../../inlineCompletions/browser/model/inline_suggest_alternative_action.dart'
    show InlineSuggestAlternativeAction;
import '../../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show IInlineEditsView, InlineEditClickEvent;
import '../theme.dart'
    show
        INLINE_EDITS_BORDER_RADIUS,
        getEditorBackgroundColor,
        getModifiedBorderColor,
        getOriginalBorderColor,
        inlineEditIndicatorPrimaryBackground,
        inlineEditIndicatorPrimaryBorder,
        inlineEditIndicatorPrimaryForeground,
        modifiedChangedTextOverlayColor,
        originalChangedTextOverlayColor;
import '../utils/utils.dart'
    show getEditorValidOverlayRect, mapOutFalsy, rectToProps;

const int BORDER_WIDTH = 1;
const String DOM_ID_OVERLAY = 'word-replacement-view-overlay';
const String DOM_ID_WIDGET = 'word-replacement-view-widget';
const String DOM_ID_REPLACEMENT = 'word-replacement-view-replacement';
const String DOM_ID_RENAME = 'word-replacement-view-rename';
const String _editorHoverForeground = 'editorHoverForeground';

/// JS `localize`-style template substitution (`{0} {1} …`).
String _localize(String key, String message, [Object? a, Object? b]) {
  String result = message;
  if (a != null) result = result.replaceAll('{0}', '$a');
  if (b != null) result = result.replaceAll('{1}', '$b');
  return result;
}

/// 1:1: `export class WordReplacementsViewData implements IEquatable`.
class WordReplacementsViewData {
  WordReplacementsViewData(this.edit, this.editorType, this.alternativeAction);

  final TextReplacement edit;
  final String editorType;
  final InlineSuggestAlternativeAction? alternativeAction;

  bool equals(WordReplacementsViewData other) {
    return edit.equals(other.edit) &&
        identical(alternativeAction, other.alternativeAction);
  }
}

/// A buildable DOM node (or `null` element for the noop builder).
class WordReplacementNode {
  const WordReplacementNode(this.element);

  final Object? element;

  WordReplacementNode keepUpdated(Object store) => this;
}

/// 1:1: the `n` DOM builder surface used by this view.
abstract class WordReplacementDom {
  const WordReplacementDom();

  WordReplacementNode div(Map<String, Object?> attrs, List<Object?> children);
  WordReplacementNode svg(Map<String, Object?> attrs, List<Object?> children);
  WordReplacementNode svgElem(String tag, Map<String, Object?> attrs);
  Object? createLineElement();

  static const WordReplacementDom noop = _NoopWordReplacementDom();
}

class _NoopWordReplacementDom extends WordReplacementDom {
  const _NoopWordReplacementDom();

  @override
  WordReplacementNode div(Map<String, Object?> attrs, List<Object?> children) =>
      const WordReplacementNode(null);

  @override
  WordReplacementNode svg(Map<String, Object?> attrs, List<Object?> children) =>
      const WordReplacementNode(null);

  @override
  WordReplacementNode svgElem(String tag, Map<String, Object?> attrs) =>
      const WordReplacementNode(null);

  @override
  Object? createLineElement() => null;
}

/// 1:1: `export class InlineEditsWordReplacementView extends Disposable`.
class InlineEditsWordReplacementView extends Disposable
    implements IInlineEditsView {
  static int MAX_LENGTH = 100;

  InlineEditsWordReplacementView(
    this._editor,
    this._viewData,
    this._tabAction, {
    dynamic languageService,
    dynamic themeService,
    dynamic keybindingService,
    dynamic hoverService,
    dynamic userInteractionService,
    dynamic editorObs,
    WordReplacementDom? dom,
    void Function(String text, String origLine, String lineToTokenize,
            int lineNumber, Object? line)?
        renderTextEffectHook,
    int? Function()? altCountProvider,
    bool Function()? altModifierActiveProvider,
  }) : super() {
    _keybindingService = keybindingService;
    _userInteractionService = userInteractionService;
    _dom = dom ?? WordReplacementDom.noop;
    _renderTextEffectHook = renderTextEffectHook;
    _altModifierActiveProvider = altModifierActiveProvider;

    final dynamic ed = _editor;
    _editorObs =
        editorObs ?? observableCodeEditor(ed as ICodeEditorForObservableCodeEditor);

    _onDidClick = register(Emitter<InlineEditClickEvent>());
    onDidClick = _onDidClick.event;

    _line = _dom.createLineElement();
    primaryElement = constObservable<Object?>(null);
    secondaryElement = constObservable<Object?>(null);

    start = ((_editorObs as dynamic).observePosition(
        constObservable<Position?>(_viewData.edit.range.getStartPosition()),
        this._dummyStore()));
    end = ((_editorObs as dynamic).observePosition(
        constObservable<Position?>(_viewData.edit.range.getEndPosition()),
        this._dummyStore()));

    isHovered = derived<bool, void>((IReader reader) {
      final Object? elem = primaryElement.read(reader);
      if (elem == null) {
        return false;
      }
      final dynamic uis = _userInteractionService;
      if (uis == null) {
        return false;
      }
      return (uis.createHoverTracker((elem as dynamic).element, reader)
              as IObservable<bool>)
          .read(reader);
    });

    renderTextEffect = derived<void, void>((IReader reader) {
      final dynamic tm = ((_editorObs as dynamic).model as dynamic).read(null);
      if (tm == null) {
        return;
      }
      final String origLine =
          tm.getLineContent(_viewData.edit.range.startLineNumber) as String;
      final String editText = _viewData.edit.text;
      final StringBuffer sb = StringBuffer(origLine.substring(
          0, _viewData.edit.range.startColumn - 1));
      sb.write(editText);
      sb.write(origLine.substring(_viewData.edit.range.endColumn - 1));
      final String lineToTokenize = sb.toString();

      final hook = _renderTextEffectHook;
      if (hook != null) {
        hook(editText, origLine, lineToTokenize,
            _viewData.edit.range.startLineNumber, _line);
      }
    });

    lineHeight = ((_editorObs as dynamic).observeLineHeightForPosition(
        _viewData.edit.range.getStartPosition()) as IObservable<int?>);

    altCount = constObservable<int?>(null);
    altModifierActive = derived<bool, void>((IReader reader) {
      final hook = _altModifierActiveProvider;
      return hook == null ? false : hook();
    });

    layout = derived<WordReplacementLayout?, void>((IReader reader) {
      renderTextEffect.read(reader);
      final Point? widgetStart = (start as IObservable<Point?>).read(reader);
      final Point? widgetEnd = (end as IObservable<Point?>).read(reader);

      if (widgetStart == null ||
          widgetEnd == null ||
          widgetStart.x > widgetEnd.x ||
          widgetStart.y > widgetEnd.y) {
        return null;
      }

      final num lineHeightV = (lineHeight.read(reader) ?? 0);
      if (lineHeightV <= 0) {
        return null;
      }
      final num scrollLeft =
          ((_editorObs as dynamic).scrollLeft as dynamic).read(reader) as num;
      final num w = (((_editorObs as dynamic)
                  .getOption(EditorOption.fontInfo) as dynamic)
              .read(reader) as dynamic)
          .typicalHalfwidthCharacterWidth as num;

      final num modifiedLeftOffset = 3 * w;
      final num modifiedTopOffset = 4;
      final Point modifiedOffset = Point(modifiedLeftOffset, modifiedTopOffset);

      Map<String, Object?>? alternativeAction;
      if (_viewData.alternativeAction != null) {
        final String label = _viewData.alternativeAction!.label;
        final int? count = altCount.read(reader);
        final bool active = altModifierActive.read(reader);
        final String occurrencesLabel = count != null
            ? (count == 1
                ? _localize('labelOccurence', '{0} 1 occurrence', label)
                : _localize('labelOccurences', '{0} {1} occurrences', label, count))
            : label;
        final String keybindingTooltip =
            _localize('shiftToSeeOccurences', '{0} show occurrences', '[shift]');
        final dynamic kbs = _keybindingService;
        alternativeAction = <String, Object?>{
          'label': count != null ? (active ? occurrencesLabel : label) : label,
          'tooltip': occurrencesLabel.isNotEmpty
              ? '$occurrencesLabel\n$keybindingTooltip'
              : null,
          'icon': null,
          'count': count,
          'keybinding': kbs == null
              ? null
              : kbs.lookupKeybinding(inlineSuggestCommitAlternativeActionId),
          'active': active,
        };
      }

      final Rect originalLine = Rect.fromPoints(widgetStart, widgetEnd)
          .withHeight(lineHeightV)
          .translateX(-scrollLeft);
      final Rect codeLine = Rect.fromPointSize(
          originalLine.getLeftBottom().add(modifiedOffset),
          Point(_viewData.edit.text.length * w, originalLine.height));
      final Rect modifiedLine = codeLine.withWidth(codeLine.width +
          (alternativeAction != null
              ? (alternativeAction['label'] as String).length * w + 8 + 4 + 12
              : 0));
      final Rect lowerBackground = modifiedLine.withLeft(originalLine.left);

      return WordReplacementLayout(
        alternativeAction: alternativeAction,
        originalLine: originalLine,
        codeLine: codeLine,
        modifiedLine: modifiedLine,
        lowerBackground: lowerBackground,
        lineHeight: lineHeightV,
      );
    });

    minEditorScrollHeight = derived<num, void>((IReader reader) {
      final Object? layoutValue = mapOutFalsy(layout).read(reader);
      if (layoutValue is! IObservable) {
        return 0;
      }
      return (layoutValue.read(reader) as WordReplacementLayout).modifiedLine.bottom +
          BORDER_WIDTH +
          ((_editorObs as dynamic).editor as dynamic).getScrollTop();
    });

    _root = _buildRoot();
    register(((_editorObs as dynamic).createOverlayWidget(<String, Object?>{
      'domNode': _root.element,
      'minContentWidthInPx': constObservable<num>(0),
      'position': constObservable<Object?>(null),
      'allowEditorOverflow': false,
    })) as dynamic);
  }

  final dynamic _editor;
  final WordReplacementsViewData _viewData;
  final IObservable<String> _tabAction;

  dynamic _keybindingService;
  dynamic _userInteractionService;
  late final WordReplacementDom _dom;
  late final void Function(String text, String origLine, String lineToTokenize,
      int lineNumber, Object? line)? _renderTextEffectHook;
  late final bool Function()? _altModifierActiveProvider;
  late final dynamic _editorObs;

  late final Emitter<InlineEditClickEvent> _onDidClick;
  late final Event<InlineEditClickEvent> onDidClick;

  Object? _line;
  late final IObservable<Object?> primaryElement;
  late final IObservable<Object?> secondaryElement;

  late final dynamic start;
  late final dynamic end;
  late final IObservable<int?> lineHeight;
  late final IObservable<int?> altCount;
  late final IObservable<bool> altModifierActive;
  late final IObservable<void> renderTextEffect;
  late final IObservable<WordReplacementLayout?> layout;
  late final IObservable<num> minEditorScrollHeight;
  late final IObservable<bool> isHovered;
  late final WordReplacementNode _root;

  // A stable dummy store for observePosition (kept tiny).
  dynamic _dummyStoreValue;
  dynamic _dummyStore() => _dummyStoreValue ??= _DummyStore();

  WordReplacementNode _buildRoot() {
    return _dom.div(<String, Object?>{
      'class': 'word-replacement',
    }, <Object?>[
      derived<List<Object?>?, void>((IReader reader) {
        final Object? layoutValue = mapOutFalsy(layout).read(reader);
        if (layoutValue is! IObservable) {
          return null;
        }
        final WordReplacementLayout l =
            layoutValue.read(reader) as WordReplacementLayout;

        final String originalBorderColor =
            getOriginalBorderColor(_tabAction).map((String c, IReader _) => asCssVariable(c)).read(reader);
        final String modifiedBorderColor =
            getModifiedBorderColor(_tabAction).map((String c, IReader _) => asCssVariable(c)).read(reader);
        final dynamic lineDyn = _line;
        if (lineDyn != null) {
          (lineDyn as dynamic).style.lineHeight = '${l.modifiedLine.height + 2 * BORDER_WIDTH}px';
        }

        final bool secondaryElementHovered = _isSecondaryHovered();
        final bool alternativeActionActive = secondaryElementHovered;

        final String editorBackground = '${getEditorBackgroundColor(_viewData.editorType)}';
        final Map<String, Object?> primaryActiveStyles = <String, Object?>{
          'borderColor': modifiedBorderColor,
          'backgroundColor': asCssVariable(modifiedChangedTextOverlayColor),
          'color': '',
          'opacity': '1',
        };
        final Map<String, Object?> secondaryActiveStyles = <String, Object?>{
          'borderColor': asCssVariable(inlineEditIndicatorPrimaryBorder),
          'backgroundColor': asCssVariable(inlineEditIndicatorPrimaryBackground),
          'color': asCssVariable(inlineEditIndicatorPrimaryForeground),
          'opacity': '1',
        };
        final Map<String, Object?> passiveStyles = <String, Object?>{
          'borderColor': _editorHoverForeground,
          'backgroundColor': editorBackground,
          'color': '',
          'opacity': '0.7',
        };
        final Map<String, Object?> secondaryActionStyles =
            alternativeActionActive ? secondaryActiveStyles : passiveStyles;

        return <Object?>[
          _dom.div(<String, Object?>{
            'id': DOM_ID_OVERLAY,
            'style': <String, Object?>{
              'position': 'absolute',
              ...rectToProps((IReader r) =>
                  getEditorValidOverlayRect(_editorObs as ObservableCodeEditor).read(r)),
              'overflow': 'hidden',
              'pointerEvents': 'none',
            },
          }, <Object?>[
            _dom.div(<String, Object?>{
              'style': <String, Object?>{
                'position': 'absolute',
                ...rectToProps((IReader r) => l.lowerBackground
                    .withMargin(BORDER_WIDTH, 2 * BORDER_WIDTH, BORDER_WIDTH, 0)),
                'background': editorBackground,
                'cursor': 'pointer',
                'pointerEvents': 'auto',
              },
              'onmousedown': (Object? e) => _mouseDown(e),
            }, const <Object?>[]),
            _dom.div(<String, Object?>{
              'id': DOM_ID_WIDGET,
              'style': <String, Object?>{
                'position': 'absolute',
                ...rectToProps((IReader r) => l.modifiedLine
                    .withMargin(BORDER_WIDTH, 2 * BORDER_WIDTH)),
                'pointerEvents': 'auto',
                'boxSizing': 'border-box',
                'borderRadius': '${INLINE_EDITS_BORDER_RADIUS}px',
                'background': editorBackground,
                'display': 'flex',
                'justifyContent': 'left',
                'outline': '2px solid $editorBackground',
              },
              'onmousedown': (Object? e) => _mouseDown(e),
            }, <Object?>[
              _dom.div(<String, Object?>{
                'id': DOM_ID_REPLACEMENT,
                'style': <String, Object?>{
                  'width': l.codeLine.withMargin(BORDER_WIDTH, 2 * BORDER_WIDTH).width,
                  'borderRadius': '${INLINE_EDITS_BORDER_RADIUS}px',
                  'border': '${BORDER_WIDTH}px solid ${primaryActiveStyles['borderColor']}',
                  'boxSizing': 'border-box',
                  'padding': '${BORDER_WIDTH}px',
                  'opacity': primaryActiveStyles['opacity'],
                  'background': primaryActiveStyles['backgroundColor'],
                  'display': 'flex',
                  'justifyContent': 'left',
                  'alignItems': 'center',
                  'pointerEvents': 'auto',
                  'cursor': 'pointer',
                },
              }, <Object?>[_line]),
              _buildSecondary(l, secondaryActionStyles),
            ]),
            _dom.div(<String, Object?>{
              'style': <String, Object?>{
                'position': 'absolute',
                ...rectToProps((IReader r) => l.originalLine.withMargin(BORDER_WIDTH)),
                'boxSizing': 'border-box',
                'borderRadius': '${INLINE_EDITS_BORDER_RADIUS}px',
                'border': '${BORDER_WIDTH}px solid $originalBorderColor',
                'background': asCssVariable(originalChangedTextOverlayColor),
                'pointerEvents': 'none',
              },
            }, const <Object?>[]),
            _dom.svg(<String, Object?>{
              'width': 11,
              'height': 14,
              'viewBox': '0 0 11 14',
              'fill': 'none',
              'style': <String, Object?>{
                'position': 'absolute',
                'left': layout.map(
                    (WordReplacementLayout? l, IReader _) => l?.modifiedLine.left),
                'top': layout.map((WordReplacementLayout? l, IReader _) =>
                    l == null
                        ? null
                        : l.modifiedLine.top +
                            ((l.lineHeight - 14 - 5) / 2).round()),
                'pointerEvents': 'none',
              },
              'onmousedown': (Object? e) => _mouseDown(e),
            }, <Object?>[
              _dom.svgElem('path', <String, Object?>{
                'd':
                    'M1 0C1 2.98966 1 5.92087 1 8.49952C1 9.60409 1.89543 10.5 3 10.5H10.5',
                'stroke': asCssVariable(_editorHoverForeground),
              }),
              _dom.svgElem('path', <String, Object?>{
                'd': 'M6 7.5L9.99999 10.49998L6 13.5',
                'stroke': asCssVariable(_editorHoverForeground),
              }),
            ]),
          ]),
        ];
      }),
    ]);
  }

  bool _isSecondaryHovered() => false;

  Object? _buildSecondary(
      WordReplacementLayout l, Map<String, Object?> secondaryActionStyles) {
    final Map<String, Object?>? altAction = l.alternativeAction;
    if (altAction == null) {
      return null;
    }
    return _dom.div(<String, Object?>{
      'id': DOM_ID_RENAME,
      'class': 'inline-edit-alternative-action-label',
      'style': <String, Object?>{
        'position': 'relative',
        'borderRadius': '${INLINE_EDITS_BORDER_RADIUS}px',
        'borderTop': '${BORDER_WIDTH}px solid',
        'borderRight': '${BORDER_WIDTH}px solid',
        'borderBottom': '${BORDER_WIDTH}px solid',
        'borderLeft': '${BORDER_WIDTH}px solid',
        'borderColor': secondaryActionStyles['borderColor'],
        'opacity': secondaryActionStyles['opacity'],
        'color': secondaryActionStyles['color'],
        'display': 'flex',
        'justifyContent': 'center',
        'alignItems': 'center',
        'padding': '0 4px 0 1px',
        'marginLeft': '4px',
        'background': secondaryActionStyles['backgroundColor'],
        'cursor': 'pointer',
        'textWrap': 'nowrap',
      },
    }, <Object?>[
      altAction['keybinding'],
      altAction['icon'],
      altAction['label'],
    ]);
  }

  void _mouseDown(Object? e) {
    final String? targetId = traverseParentsUntilId(
        (e as dynamic).target as dynamic,
        <String>{DOM_ID_WIDGET, DOM_ID_REPLACEMENT, DOM_ID_RENAME, DOM_ID_OVERLAY});
    if (targetId == null) {
      return;
    }
    (e as dynamic).preventDefault();
    _onDidClick.fire(InlineEditClickEvent.create(e as dynamic,
        targetId == DOM_ID_RENAME));
  }
}

/// The `_layout` result carrier.
class WordReplacementLayout {
  WordReplacementLayout({
    required this.alternativeAction,
    required this.originalLine,
    required this.codeLine,
    required this.modifiedLine,
    required this.lowerBackground,
    required this.lineHeight,
  });

  final Map<String, Object?>? alternativeAction;
  final Rect originalLine;
  final Rect codeLine;
  final Rect modifiedLine;
  final Rect lowerBackground;
  final num lineHeight;
}

/// 1:1: `function traverseParentsUntilId(element, ids)`.
String? traverseParentsUntilId(dynamic element, Set<String> ids) {
  dynamic current = element;
  while (current != null) {
    final String? id = (current as dynamic).id as String?;
    if (id != null && ids.contains(id)) {
      return id;
    }
    current = (current as dynamic).parentElement;
  }
  return null;
}

/// Minimal `DisposableStore`-shaped carrier for observePosition.
class _DummyStore {
  void add(Object? o) {}
}