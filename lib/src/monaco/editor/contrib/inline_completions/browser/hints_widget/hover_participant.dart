// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inline_completions/browser/hints_widget/hoverParticipant.ts @bfbf12b (181 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `ICodeEditor`, the platform services, `InlineCompletionsController`,
//     `InlineSuggestionHintsContentWidget` and `GhostTextView` are opaque
//     carriers reached through injectable hooks (those contributions are not
//     ported yet in this tree).
//   - DOM (`document.createElement`, `dom.$`, `dom.append`, `dom.reset`) is
//     carried through injectable hooks; element carriers are `dynamic`.
//   - `autorun` / `autorunWithStore` and `nls.localize` are seams so recording
//     fakes can replay the exact TS call order.
// ---------------------------------------------------------------------------

import '../../../../../base/common/html_content.dart' show MarkdownString;
import '../../../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable;
import '../../../../../base/common/observable.dart'
    show autorun, autorunWithStore, constObservable;
import '../../../../../nls.dart' show localize;
import '../../../../browser/editor_browser.dart' show MouseTargetType;
import '../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../common/core/range.dart' show Range;
import '../../../hover/browser/hover_types.dart'
    show
        HoverAnchor,
        HoverAnchorType,
        HoverForeignElementAnchor,
        IHoverPart,
        IRenderedHoverPart,
        IRenderedHoverParts,
        RenderedHoverParts;

/// 1:1: `InlineCompletionsController.get(editor)` carrier hook.
Object? Function(Object editor) hoverParticipantGetController =
    (Object editor) => null;

/// 1:1: `GhostTextView.getWarningWidgetContext(element)` carrier hook.
Object? Function(Object element) hoverParticipantGetWarningWidgetContext =
    (Object element) => null;

/// 1:1: `InlineSuggestionHintsContentWidget.hot.read(reader)` carrier hook.
Object Function(Object reader) hoverParticipantHintsWidgetHotRead =
    (Object reader) =>
        throw StateError('InlineSuggestionHintsContentWidget is not ported');

/// 1:1: `document.createElement(tag)` seam.
Object Function(String tag) hoverParticipantCreateElement = (String tag) =>
    <String, Object?>{
      'desc': tag,
      'className': tag,
      'attributes': <String, Object?>{},
      'children': <Object?>[],
    };

/// 1:1: `dom.$(selector, attrs?)` seam.
Object Function(String selector, [Map<String, Object?>? attributes])
    hoverParticipantDomDollar =
    (String selector, [Map<String, Object?>? attributes]) =>
        <String, Object?>{
          'desc': selector,
          'className': selector.startsWith('.') ? selector.substring(1) : selector,
          'attributes': attributes ?? <String, Object?>{},
          'children': <Object?>[],
        };

/// 1:1: `dom.append(parent, child)` seam.
Object Function(Object parent, Object child) hoverParticipantDomAppend =
    (Object parent, Object child) {
  final Object? children = _get(parent, 'children');
  if (children is List) children.add(child);
  return child;
};

/// 1:1: `dom.reset(element)` seam.
void Function(Object element) hoverParticipantDomReset = (Object element) {
  final Object? children = _get(element, 'children');
  if (children is List) children.clear();
};

/// 1:1: `autorun(fn)` seam (default is the real observable implementation).
IDisposable Function(void Function(Object reader) fn) hoverParticipantAutorun =
    (void Function(Object reader) fn) =>
        autorun((Object reader) => fn(reader));

/// 1:1: `autorunWithStore(fn)` seam (default is the real implementation).
IDisposable Function(void Function(Object reader, DisposableStore store) fn)
    hoverParticipantAutorunWithStore =
    (void Function(Object reader, DisposableStore store) fn) =>
        autorunWithStore(fn);

/// 1:1: `nls.localize(key, message)` seam.
String Function(String key, String message) hoverParticipantLocalize =
    (String key, String message) => localize(key, message);

/// 1:1: `new MarkdownString()` seam.
Object Function() hoverParticipantCreateMarkdownString =
    () => MarkdownString();

dynamic _get(Object? target, String name) {
  if (target == null) return null;
  if (target is Map) return target[name];
  return Function.apply((target as dynamic).noSuchMethod, <Object?>[
    Invocation.getter(Symbol(name)),
  ]);
}

void _set(Object target, String name, Object? value) {
  if (target is Map) {
    target[name] = value;
    return;
  }
  Function.apply((target as dynamic).noSuchMethod, <Object?>[
    Invocation.setter(Symbol(name), value),
  ]);
}

dynamic _call(Object? target, String name, [List<Object?> args = const <Object?>[]]) {
  if (target == null) return null;
  if (target is Map) {
    final Object? fn = target[name];
    if (fn is Function) return Function.apply(fn, args);
  }
  return Function.apply((target as dynamic).noSuchMethod, <Object?>[
    Invocation.method(Symbol(name), args),
  ]);
}

/// 1:1: `class InlineCompletionsHover implements IHoverPart`.
class InlineCompletionsHover implements IHoverPart {
  InlineCompletionsHover(this.owner, this.range, this.controller);

  @override
  final Object owner;

  @override
  final Range range;

  final Object controller;

  @override
  bool? get forceShowAtRange => null;

  @override
  bool? get isBeforeContent => null;

  @override
  bool isValidForHoverAnchor(HoverAnchor anchor) {
    return anchor.type == HoverAnchorType.Range &&
        range.startColumn <= anchor.range.startColumn &&
        range.endColumn >= anchor.range.endColumn;
  }
}

/// 1:1: `class InlineCompletionsHoverParticipant implements IEditorHoverParticipant<InlineCompletionsHover>`.
///
/// The participant interface is an erased carrier in this tree (its
/// `computeSync` carries an extra source argument on the Dart side), so the
/// class keeps the exact TS members without `implements`.
class InlineCompletionsHoverParticipant {
  InlineCompletionsHoverParticipant(
    this._editor,
    this.accessibilityService,
    this._instantiationService,
    this._telemetryService,
    this._markdownRendererService,
  );

  final Object _editor;
  final dynamic accessibilityService;
  final dynamic _instantiationService;
  final dynamic _telemetryService;
  final dynamic _markdownRendererService;

  /// 1:1: `public readonly hoverOrdinal: number = 4`.
  final int hoverOrdinal = 4;

  /// 1:1: `public readonly hideCopyButton: boolean = true`.
  final bool hideCopyButton = true;

  /// 1:1: `suggestHoverAnchor(mouseEvent: IEditorMouseEvent): HoverAnchor | null`.
  HoverAnchor? suggestHoverAnchor(Object mouseEvent) {
    final Object? controller = hoverParticipantGetController(_editor);
    if (controller == null) {
      return null;
    }

    final dynamic target = _get(mouseEvent, 'target');
    if (_get(target, 'type') == MouseTargetType.CONTENT_VIEW_ZONE) {
      // handle the case where the mouse is over the view zone
      final dynamic viewZoneData = _get(target, 'detail');
      if (_call(controller, 'shouldShowHoverAtViewZone',
              <Object?>[_get(viewZoneData, 'viewZoneId')]) ==
          true) {
        final Object? positionBefore = _get(viewZoneData, 'positionBefore');
        final Object? position = positionBefore ?? _get(viewZoneData, 'position');
        return HoverForeignElementAnchor(
          1000,
          this,
          Range.fromPositions(_call(_call(_editor, 'getModel', <Object?>[]),
              'validatePosition', <Object?>[position]) as dynamic),
          _get(_get(mouseEvent, 'event'), 'posx'),
          _get(_get(mouseEvent, 'event'), 'posy'),
          false,
        );
      }
    }
    if (_get(target, 'type') == MouseTargetType.CONTENT_EMPTY) {
      // handle the case where the mouse is over the empty portion of a line following ghost text
      if (_call(controller, 'shouldShowHoverAt', <Object?>[_get(target, 'range')]) ==
          true) {
        return HoverForeignElementAnchor(
          1000,
          this,
          _get(target, 'range') as Range,
          _get(_get(mouseEvent, 'event'), 'posx'),
          _get(_get(mouseEvent, 'event'), 'posy'),
          false,
        );
      }
    }
    if (_get(target, 'type') == MouseTargetType.CONTENT_TEXT) {
      // handle the case where the mouse is directly over ghost text
      final dynamic mightBeForeignElement =
          _get(_get(target, 'detail'), 'mightBeForeignElement');
      if (mightBeForeignElement == true &&
          _call(controller, 'shouldShowHoverAt', <Object?>[_get(target, 'range')]) ==
              true) {
        return HoverForeignElementAnchor(
          1000,
          this,
          _get(target, 'range') as Range,
          _get(_get(mouseEvent, 'event'), 'posx'),
          _get(_get(mouseEvent, 'event'), 'posy'),
          false,
        );
      }
    }
    if (_get(target, 'type') == MouseTargetType.CONTENT_WIDGET &&
        _get(target, 'element') != null) {
      final Object? ctx = hoverParticipantGetWarningWidgetContext(
          _get(target, 'element') as Object);
      if (ctx != null &&
          _call(controller, 'shouldShowHoverAt', <Object?>[_get(ctx, 'range')]) ==
              true) {
        return HoverForeignElementAnchor(
          1000,
          this,
          _get(ctx, 'range') as Range,
          _get(_get(mouseEvent, 'event'), 'posx'),
          _get(_get(mouseEvent, 'event'), 'posy'),
          false,
        );
      }
    }
    return null;
  }

  /// 1:1: `computeSync(anchor, lineDecorations): InlineCompletionsHover[]`.
  List<InlineCompletionsHover> computeSync(
    HoverAnchor anchor,
    List<Object> lineDecorations,
  ) {
    if (_get(
            _call(_editor, 'getOption', <Object?>[EditorOption.inlineSuggest]),
            'showToolbar') !=
        'onHover') {
      return <InlineCompletionsHover>[];
    }

    final Object? controller = hoverParticipantGetController(_editor);
    if (controller != null &&
        _call(controller, 'shouldShowHoverAt', <Object?>[anchor.range]) == true) {
      return <InlineCompletionsHover>[
        InlineCompletionsHover(this, anchor.range, controller),
      ];
    }
    return <InlineCompletionsHover>[];
  }

  /// 1:1: `renderHoverParts(context, hoverParts): IRenderedHoverParts<InlineCompletionsHover>`.
  IRenderedHoverParts<InlineCompletionsHover> renderHoverParts(
    Object context,
    List<InlineCompletionsHover> hoverParts,
  ) {
    final DisposableStore disposables = DisposableStore();
    final InlineCompletionsHover part = hoverParts[0];

    _call(_telemetryService, 'publicLog2', <Object?>['inlineCompletionHover.shown']);

    if (_call(accessibilityService, 'isScreenReaderOptimized', <Object?>[]) ==
            true &&
        _call(_editor, 'getOption', <Object?>[
              EditorOption.screenReaderAnnounceInlineSuggestion,
            ]) !=
            true) {
      disposables.add(renderScreenReaderText(context, part));
    }

    final dynamic controllerModel = _get(part.controller, 'model');
    final dynamic model = _call(controllerModel, 'get', <Object?>[]);
    final Object widgetNode = hoverParticipantCreateElement('div');
    _call(_get(context, 'fragment'), 'appendChild', <Object?>[widgetNode]);

    disposables.add(hoverParticipantAutorunWithStore((Object reader,
        DisposableStore store) {
      final Object ctor = hoverParticipantHintsWidgetHotRead(reader);
      final Object w = store.add(_call(_instantiationService, 'createInstance',
          <Object?>[
            ctor,
            _editor,
            false,
            constObservable<Object?>(null),
            _get(model, 'selectedInlineCompletionIndex'),
            _get(model, 'inlineCompletionsCount'),
            _get(model, 'activeCommands'),
            _get(model, 'warning'),
            () {
              _call(context, 'onContentsChanged', <Object?>[]);
            },
          ]) as IDisposable);
      _call(widgetNode, 'replaceChildren', <Object?>[_call(w, 'getDomNode', <Object?>[])]);
    }));

    _call(model, 'triggerExplicitly', <Object?>[]);

    final IRenderedHoverPart<InlineCompletionsHover> renderedHoverPart =
        _HoverParticipantRenderedPart(part, widgetNode, disposables);
    return RenderedHoverParts<InlineCompletionsHover>(
        <IRenderedHoverPart<InlineCompletionsHover>>[renderedHoverPart]);
  }

  /// 1:1: `getAccessibleContent(hoverPart: InlineCompletionsHover): string`.
  String getAccessibleContent(InlineCompletionsHover hoverPart) {
    return hoverParticipantLocalize(
        'hoverAccessibilityStatusBar', 'There are inline completions here');
  }

  /// 1:1: `private renderScreenReaderText(context, part): IDisposable`.
  IDisposable renderScreenReaderText(
    Object context,
    InlineCompletionsHover part,
  ) {
    final DisposableStore disposables = DisposableStore();
    final Object markdownHoverElement =
        hoverParticipantDomDollar('div.hover-row.markdown-hover');
    final Object hoverContentsElement = hoverParticipantDomAppend(
      markdownHoverElement,
      hoverParticipantDomDollar('div.hover-contents', <String, Object?>{
        'aria-live': 'assertive',
      }),
    );

    void render(String code) {
      final String inlineSuggestionAvailable = hoverParticipantLocalize(
          'inlineSuggestionFollows', 'Suggestion:');
      final Object renderedContents =
          disposables.add(_call(_markdownRendererService, 'render', <Object?>[
                (hoverParticipantCreateMarkdownString() as dynamic)
                    .appendText(inlineSuggestionAvailable)
                    .appendCodeblock('text', code),
                <String, Object?>{
                  'context': _editor,
                  'asyncRenderCallback': () {
                    _set(hoverContentsElement, 'className',
                        'hover-contents code-hover-contents');
                    _call(context, 'onContentsChanged', <Object?>[]);
                  },
                },
              ]) as IDisposable);
      _call(hoverContentsElement, 'replaceChildren',
          <Object?>[_get(renderedContents, 'element')]);
    }

    disposables.add(hoverParticipantAutorun((Object reader) {
      final dynamic model = _call(_get(part.controller, 'model'), 'read', <Object?>[reader]);
      final dynamic ghostText = model == null
          ? null
          : _call(_get(model, 'primaryGhostText'), 'read', <Object?>[reader]);
      if (ghostText != null) {
        final Object lineText = _call(
                _call(_editor, 'getModel', <Object?>[]),
                'getLineContent',
                <Object?>[_get(ghostText, 'lineNumber')]) as Object;
        render(_call(ghostText, 'renderForScreenReader', <Object?>[lineText]) as String);
      } else {
        hoverParticipantDomReset(hoverContentsElement);
      }
    }));

    _call(_get(context, 'fragment'), 'appendChild', <Object?>[markdownHoverElement]);
    return disposables;
  }
}

/// 1:1: the `renderedHoverPart` object literal inside `renderHoverParts`.
class _HoverParticipantRenderedPart
    implements IRenderedHoverPart<InlineCompletionsHover> {
  _HoverParticipantRenderedPart(this.hoverPart, this.hoverElement, this._disposables);

  @override
  final InlineCompletionsHover hoverPart;

  @override
  final Object hoverElement;

  final DisposableStore _disposables;

  @override
  void dispose() {
    _disposables.dispose();
  }
}
