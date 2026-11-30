// Port of vscode/src/vs/editor/contrib/hover/browser/markerHoverParticipant.ts @bfbf12b (352 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `ICodeEditor`, `IModelDecoration`, `IMarker`, `ILanguageFeaturesService`,
//     `IMarkerDecorationsService`, `IOpenerService`, `IContextKeyService` and
//     the DOM carriers are opaque objects supplied by the host.
//   - Every external module call (dom / nls / SeverityIcon / MarkerSeverity /
//     arrays / resources / lifecycle / async / codeAction / gotoError / menu /
//     opener / themables) goes through the injectable
//     [MarkerHoverParticipantEnvironment] so the flow can be replayed headlessly.
//   - Erased TS interfaces (`IEditorHoverParticipant`, `IRenderedHoverPart`)
//     become local carriers; `RenderedHoverParts` is reused from the real port.
//   - `markerCodeActionTrigger` is a file-local constant built once, mirroring
//     the TS module-level const.
// ---------------------------------------------------------------------------

import '../../../../base/browser/dom.dart' show IDomNodePagePosition;
import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../common/core/range.dart' show Range;
import '../../../common/languages.dart' show CodeActionTriggerType;
import '../../code_action/common/types.dart'
    show
        CodeActionFilter,
        CodeActionKind,
        CodeActionTrigger,
        CodeActionTriggerSource;
import './hover_types.dart'
    show
        HoverAnchor,
        HoverAnchorType,
        IEditorHoverRenderContext,
        IHoverPart,
        IRenderedHoverPart,
        IRenderedHoverParts,
        RenderedHoverParts;

/// 1:1: `dom.$(selector)` seam.
typedef MarkerHoverCreateElement = Object Function(String selector);

/// 1:1: `dom.append(parent, child)` seam.
typedef MarkerHoverAppend = Object Function(Object parent, Object child);

/// 1:1: `element.classList.add(...classes)` seam.
typedef MarkerHoverClassListAdd = void Function(
    Object element, List<String> classes);

/// 1:1: `element.setAttribute(name, value)` seam.
typedef MarkerHoverSetAttribute = void Function(
    Object element, String name, String value);

/// 1:1: `element.style.x = value` / `element.innerText` / `textContent` /
/// `className` / `.href` seam (name is the property name).
typedef MarkerHoverSetProperty = void Function(
    Object element, String name, Object? value);

/// 1:1: `dom.addDisposableListener(element, type, handler)` seam.
typedef MarkerHoverAddListener = Object Function(
    Object element, String type, void Function(Object event) handler);

/// 1:1: `dom.getDomNodePagePosition(element)` seam.
typedef MarkerHoverGetPagePosition = IDomNodePagePosition Function(
    Object element);

/// 1:1: `editor.applyFontInfo(element)` seam.
typedef MarkerHoverApplyFontInfo = void Function(Object editor, Object element);

/// 1:1: `nls.localize(key, message, args)` seam.
typedef MarkerHoverLocalize = String Function(
    String key, String message, [List<Object?> args]);

/// 1:1: `SeverityIcon.className(severity)` seam (already maps MarkerSeverity
/// through `MarkerSeverity.toSeverity`).
typedef MarkerHoverSeverityIconClassName = String Function(int severity);

/// 1:1: `MarkerSeverity.toString(severity)` seam.
typedef MarkerHoverSeverityToString = String Function(int severity);

/// 1:1: `MarkerSeverity.compare(a, b)` seam.
typedef MarkerHoverSeverityCompare = int Function(int a, int b);

/// 1:1: `isNonEmptyArray(obj)` seam.
typedef MarkerHoverIsNonEmptyArray = bool Function(Object? obj);

/// 1:1: `basename(resource)` seam.
typedef MarkerHoverBasename = String Function(Object resource);

/// 1:1: `new DisposableStore()` seam.
typedef MarkerHoverCreateStore = Object Function();

/// 1:1: `DisposableStore.add(item)` seam.
typedef MarkerHoverStoreAdd = Object Function(Object store, Object item);

/// 1:1: `disposable.dispose()` seam.
typedef MarkerHoverDispose = void Function(Object disposable);

/// 1:1: `toDisposable(fn)` seam.
typedef MarkerHoverToDisposable = Object Function(void Function() fn);

/// 1:1: `disposableTimeout(fn, ms, store)` seam.
typedef MarkerHoverDisposableTimeout = Object Function(
    void Function() fn, int ms, Object store);

/// 1:1: `createCancelablePromise(compute)` seam.
typedef MarkerHoverCreateCancelablePromise = Object Function(
    Future<Object> Function(Object token) compute);

/// 1:1: `promise.cancel()` seam.
typedef MarkerHoverCancelPromise = void Function(Object promise);

/// 1:1: `promise.then(onFulfilled, onRejected)` seam.
typedef MarkerHoverPromiseThen = void Function(
    Object promise, void Function(Object value) onFulfilled, void Function(Object error) onRejected);

/// 1:1: `onUnexpectedError(error)` seam.
typedef MarkerHoverOnUnexpectedError = void Function(Object error);

/// 1:1: `getCodeActions(provider, model, range, trigger, progress, token)` seam.
typedef MarkerHoverGetCodeActions = Future<Object> Function(
    Object provider, Object model, Object range, Object trigger, Object progress, Object token);

/// 1:1: `CodeActionSet.validActions` seam.
typedef MarkerHoverValidActions = List<Object> Function(Object actionSet);

/// 1:1: `actionSet.dispose()` seam (distinct from generic dispose).
typedef MarkerHoverDisposeActionSet = void Function(Object actionSet);

/// 1:1: `MarkerController.get(editor)` seam.
typedef MarkerHoverMarkerControllerGet = Object? Function(Object editor);

/// 1:1: `markerController.showAtMarker(marker)` seam.
typedef MarkerHoverShowAtMarker = void Function(Object controller, Object marker);

/// 1:1: `NextMarkerAction.ID` seam.
typedef MarkerHoverNextMarkerActionId = String Function();

/// 1:1: `CodeActionController.get(editor)` seam.
typedef MarkerHoverCodeActionControllerGet = Object? Function(Object editor);

/// 1:1: `controller.showCodeActions(trigger, actions, coords)` seam.
typedef MarkerHoverShowCodeActions = void Function(
    Object controller, Object trigger, Object actions, IDomNodePagePosition coords);

/// 1:1: `controller.applyCodeAction(item, a, b, reason)` seam.
typedef MarkerHoverApplyCodeAction = void Function(
    Object controller, Object item, bool a, bool b, String reason);

/// 1:1: `menuService.getMenuActions(menuId, ctx)` seam; each entry is
/// `[group, actions]`.
typedef MarkerHoverGetMenuActions = List<List<Object>> Function(
    Object menuService, Object menuId, Object contextKeyService);

/// 1:1: `action instanceof MenuItemAction` seam.
typedef MarkerHoverIsMenuItemAction = bool Function(Object action);

/// 1:1: `action.enabled` seam.
typedef MarkerHoverMenuItemEnabled = bool Function(Object action);

/// 1:1: `action.label` seam.
typedef MarkerHoverMenuItemLabel = String Function(Object action);

/// 1:1: `action.id` seam.
typedef MarkerHoverMenuItemId = String Function(Object action);

/// 1:1: `action.class` seam.
typedef MarkerHoverMenuItemClass = String? Function(Object action);

/// 1:1: `action.run()` seam.
typedef MarkerHoverMenuItemRun = void Function(Object action);

/// 1:1: `IMarkerData.makeKey(marker)` seam.
typedef MarkerHoverMakeKey = String Function(Object marker);

/// 1:1: `ThemeIcon.asClassName(Codicon.sparkle)` seam.
typedef MarkerHoverSparkleClass = String Function();

/// 1:1: `openerService.open(uri, options)` seam.
typedef MarkerHoverOpenerOpen = Future<Object> Function(
    Object opener, Object uri, [Map<String, Object?>? options]);

/// 1:1: `statusBar.addAction({label, commandId, iconClass, run})` seam.
typedef MarkerHoverStatusBarAddAction = void Function(
    Object statusBar,
    String label,
    String commandId,
    String? iconClass,
    void Function(Object target) run);

/// 1:1: `statusBar.append(element)` seam.
typedef MarkerHoverStatusBarAppend = Object Function(
    Object statusBar, Object element);

/// 1:1: `CodeActionSet` carries `validActions` and `dispose()`. The environment
/// supplies these as functions so headless fakes can record them.
class MarkerHoverParticipantEnvironment {
  MarkerHoverParticipantEnvironment({
    required this.createElement,
    required this.append,
    required this.classListAdd,
    required this.setAttribute,
    required this.setProperty,
    required this.addListener,
    required this.getPagePosition,
    required this.applyFontInfo,
    required this.localize,
    required this.severityIconClassName,
    required this.severityToString,
    required this.severityCompare,
    required this.isNonEmptyArray,
    required this.basename,
    required this.createStore,
    required this.storeAdd,
    required this.dispose,
    required this.toDisposable,
    required this.disposableTimeout,
    required this.createCancelablePromise,
    required this.cancelPromise,
    required this.promiseThen,
    required this.onUnexpectedError,
    required this.getCodeActions,
    required this.validActions,
    required this.disposeActionSet,
    required this.markerControllerGet,
    required this.showAtMarker,
    required this.nextMarkerActionId,
    required this.codeActionControllerGet,
    required this.showCodeActions,
    required this.applyCodeAction,
    required this.getMenuActions,
    required this.isMenuItemAction,
    required this.menuItemEnabled,
    required this.menuItemLabel,
    required this.menuItemId,
    required this.menuItemClass,
    required this.menuItemRun,
    required this.makeKey,
    required this.sparkleClass,
    required this.openerOpen,
    required this.statusBarAddAction,
    required this.statusBarAppend,
    required this.hintSeverity,
    required this.errorSeverity,
    required this.warningSeverity,
    required this.infoSeverity,
    required this.readOnlyOption,
    required this.markerHoverStatusBarMenuId,
  });

  final MarkerHoverCreateElement createElement;
  final MarkerHoverAppend append;
  final MarkerHoverClassListAdd classListAdd;
  final MarkerHoverSetAttribute setAttribute;
  final MarkerHoverSetProperty setProperty;
  final MarkerHoverAddListener addListener;
  final MarkerHoverGetPagePosition getPagePosition;
  final MarkerHoverApplyFontInfo applyFontInfo;
  final MarkerHoverLocalize localize;
  final MarkerHoverSeverityIconClassName severityIconClassName;
  final MarkerHoverSeverityToString severityToString;
  final MarkerHoverSeverityCompare severityCompare;
  final MarkerHoverIsNonEmptyArray isNonEmptyArray;
  final MarkerHoverBasename basename;
  final MarkerHoverCreateStore createStore;
  final MarkerHoverStoreAdd storeAdd;
  final MarkerHoverDispose dispose;
  final MarkerHoverToDisposable toDisposable;
  final MarkerHoverDisposableTimeout disposableTimeout;
  final MarkerHoverCreateCancelablePromise createCancelablePromise;
  final MarkerHoverCancelPromise cancelPromise;
  final MarkerHoverPromiseThen promiseThen;
  final MarkerHoverOnUnexpectedError onUnexpectedError;
  final MarkerHoverGetCodeActions getCodeActions;
  final MarkerHoverValidActions validActions;
  final MarkerHoverDisposeActionSet disposeActionSet;
  final MarkerHoverMarkerControllerGet markerControllerGet;
  final MarkerHoverShowAtMarker showAtMarker;
  final MarkerHoverNextMarkerActionId nextMarkerActionId;
  final MarkerHoverCodeActionControllerGet codeActionControllerGet;
  final MarkerHoverShowCodeActions showCodeActions;
  final MarkerHoverApplyCodeAction applyCodeAction;
  final MarkerHoverGetMenuActions getMenuActions;
  final MarkerHoverIsMenuItemAction isMenuItemAction;
  final MarkerHoverMenuItemEnabled menuItemEnabled;
  final MarkerHoverMenuItemLabel menuItemLabel;
  final MarkerHoverMenuItemId menuItemId;
  final MarkerHoverMenuItemClass menuItemClass;
  final MarkerHoverMenuItemRun menuItemRun;
  final MarkerHoverMakeKey makeKey;
  final MarkerHoverSparkleClass sparkleClass;
  final MarkerHoverOpenerOpen openerOpen;
  final MarkerHoverStatusBarAddAction statusBarAddAction;
  final MarkerHoverStatusBarAppend statusBarAppend;

  final int hintSeverity;
  final int errorSeverity;
  final int warningSeverity;
  final int infoSeverity;
  final int readOnlyOption;
  final Object markerHoverStatusBarMenuId;
}

/// 1:1: the anonymous rendered-part object created inside `_renderMarkerHover`.
class _RenderedMarkerHoverPart implements IRenderedHoverPart<MarkerHover> {
  _RenderedMarkerHoverPart(this.hoverPart, this.hoverElement, this._disposeFn);

  @override
  final MarkerHover hoverPart;
  @override
  final Object hoverElement;
  final void Function() _disposeFn;

  @override
  void dispose() => _disposeFn();
}

/// 1:1: `export class MarkerHover implements IHoverPart`.
class MarkerHover implements IHoverPart {
  MarkerHover(this.owner, this.range, this.marker);

  @override
  final Object owner;
  @override
  final Range range;
  final Object marker;

  @override
  bool? get forceShowAtRange => null;
  @override
  bool? get isBeforeContent => null;

  /// 1:1: `public isValidForHoverAnchor(anchor)`.
  @override
  bool isValidForHoverAnchor(HoverAnchor anchor) {
    final dynamic a = anchor;
    return anchor.type == HoverAnchorType.Range &&
        range.startColumn <= a.range.startColumn &&
        range.endColumn >= a.range.endColumn;
  }
}

/// 1:1: `const markerCodeActionTrigger: CodeActionTrigger`.
CodeActionTrigger _markerCodeActionTrigger(MarkerHoverParticipantEnvironment env) =>
    CodeActionTrigger(
      type: CodeActionTriggerType.Invoke,
      filter: CodeActionFilter(include: CodeActionKind.QuickFix),
      triggerAction: CodeActionTriggerSource.QuickFixHover,
    );

/// 1:1: `function getSeverityLabel(severity)`.
String _getSeverityLabel(MarkerHoverParticipantEnvironment env, int severity) =>
    severity == env.hintSeverity
        ? env.localize('hint', 'Hint')
        : env.severityToString(severity);

/// 1:1: `export class MarkerHoverParticipant implements IEditorHoverParticipant<MarkerHover>`.
class MarkerHoverParticipant {
  MarkerHoverParticipant(this._editor, this._env);

  /// 1:1: `public readonly hoverOrdinal: number = 1`.
  final int hoverOrdinal = 1;

  bool? get hideCopyButton => null;

  /// 1:1: `private recentMarkerCodeActionsInfo: { marker; hasCodeActions } | undefined`.
  Object? _recentMarkerCodeActionsInfo;

  final Object _editor;
  final MarkerHoverParticipantEnvironment _env;

  /// 1:1: `public computeSync(anchor, lineDecorations)`.
  List<MarkerHover> computeSync(
    HoverAnchor anchor,
    List<Object> lineDecorations,
    Object source,
  ) {
    final dynamic editor = _editor;
    final dynamic a = anchor;
    if (!editor.hasModel() ||
        (anchor.type != HoverAnchorType.Range && a.supportsMarkerHover != true)) {
      return <MarkerHover>[];
    }

    final Object model = editor.getModel();
    final dynamic dmodel = model;
    final dynamic anchorRange = anchor.range;
    if (!dmodel.isValidRange(anchor.range)) {
      return <MarkerHover>[];
    }
    final int lineNumber = anchorRange.startLineNumber;
    final int maxColumn = dmodel.getLineMaxColumn(lineNumber) as int;
    final List<MarkerHover> result = <MarkerHover>[];
    for (final Object d in lineDecorations) {
      final dynamic dd = d;
      final dynamic drange = dd.range;
      final int startColumn = drange.startLineNumber == lineNumber
          ? drange.startColumn
          : 1;
      final int endColumn = drange.endLineNumber == lineNumber
          ? drange.endColumn
          : maxColumn;

      final Object? marker = _envGetMarker(model, d);
      if (marker == null) {
        continue;
      }

      final Range range = Range(
        anchorRange.startLineNumber,
        startColumn,
        anchorRange.startLineNumber,
        endColumn,
      );
      result.add(MarkerHover(this, range, marker));
    }
    return result;
  }

  Object? _envGetMarker(Object model, Object decoration) {
    // `@IMarkerDecorationsService` is supplied through the editor carrier.
    final dynamic editor = _editor;
    final Object service = editor.markerDecorationsService as Object;
    return (service as dynamic).getMarker(
        (model as dynamic).uri, decoration) as Object?;
  }

  Object createLoadingMessage(HoverAnchor anchor) => Object();

  /// 1:1: `public renderHoverParts(context, hoverParts)`.
  IRenderedHoverParts<MarkerHover> renderHoverParts(
    IEditorHoverRenderContext context,
    List<MarkerHover> hoverParts,
  ) {
    if (hoverParts.isEmpty) {
      return RenderedHoverParts<MarkerHover>(<IRenderedHoverPart<MarkerHover>>[]);
    }
    final List<MarkerHover> sortedHoverParts = List<MarkerHover>.from(hoverParts)
      ..sort((MarkerHover a, MarkerHover b) =>
          _env.severityCompare(
            (a.marker as dynamic).severity as int,
            (b.marker as dynamic).severity as int,
          ));
    final List<IRenderedHoverPart<MarkerHover>> renderedHoverParts =
        <IRenderedHoverPart<MarkerHover>>[];
    for (final MarkerHover hoverPart in sortedHoverParts) {
      final IRenderedHoverPart<MarkerHover> renderedMarkerHover =
          _renderMarkerHover(hoverPart);
      _env.append(context.fragment, renderedMarkerHover.hoverElement);
      renderedHoverParts.add(renderedMarkerHover);
    }
    final IDisposable disposables =
        _renderMarkerStatusbar(context, sortedHoverParts[0]) as IDisposable;
    return RenderedHoverParts<MarkerHover>(renderedHoverParts, disposables);
  }

  /// 1:1: `public getAccessibleContent(hoverPart)`.
  String getAccessibleContent(MarkerHover hoverPart) {
    final dynamic marker = hoverPart.marker;
    final Object? related = marker.relatedInformation;
    final String? relatedInformation = _env.isNonEmptyArray(related)
        ? (related as List<Object?>)
            .map((Object? r) {
              final dynamic info = r;
              return '${_env.basename(info.resource)}(${info.startLineNumber}, ${info.startColumn}): ${info.message}';
            })
            .join('\n')
        : null;
    final List<String> parts = <String>[
      _env.localize('diagnosticMessage', '{0}: {1}', <Object?>[
        _getSeverityLabel(_env, marker.severity as int),
        marker.message,
      ]),
      ?relatedInformation,
    ];
    return parts.where((String value) => value.isNotEmpty).join('\n');
  }

  /// 1:1: `private _renderMarkerHover(markerHover)`.
  IRenderedHoverPart<MarkerHover> _renderMarkerHover(MarkerHover markerHover) {
    final Object store = _env.createStore();
    final Object hoverElement = _env.createElement('div.hover-row');
    final Object markerContainer =
        _env.append(hoverElement, _env.createElement('div.marker.hover-contents'));
    final dynamic marker = markerHover.marker;
    final Object? source = marker.source;
    final Object? code = marker.code;
    final Object? relatedInformation = marker.relatedInformation;
    final int severity = marker.severity as int;

    _env.applyFontInfo(_editor, markerContainer);
    final Object severityIcon =
        _env.append(markerContainer, _env.createElement('span.marker-severity'));
    _env.classListAdd(
      severityIcon,
      _env.severityIconClassName(severity).split(' '),
    );
    _env.setAttribute(severityIcon, 'role', 'img');
    _env.setAttribute(
        severityIcon, 'aria-label', _getSeverityLabel(_env, severity));
    final Object markerElement =
        _env.append(markerContainer, _env.createElement('div.marker-message'));
    final Object messageElement = _env.append(markerElement, _env.createElement('span'));
    _env.setProperty(messageElement, 'whiteSpace', 'pre-wrap');
    _env.setProperty(messageElement, 'innerText', marker.message);

    if (source != null || code != null) {
      // Code has link
      if (code != null && code is! String) {
        final dynamic codeObj = code;
        final Object sourceAndCodeElement = _env.createElement('span');
        if (source != null) {
          final Object sourceElement =
              _env.append(sourceAndCodeElement, _env.createElement('span'));
          _env.setProperty(sourceElement, 'innerText', source);
        }
        final Object codeLink = _env.append(
            sourceAndCodeElement, _env.createElement('a.code-link'));
        _env.setAttribute(codeLink, 'href', codeObj.target.toString());
        _env.storeAdd(
          store,
          _env.addListener(codeLink, 'click', (Object event) {
            final dynamic e = event;
            final dynamic opener = (_editor as dynamic).openerService;
            opener.open(codeObj.target);
            e.preventDefault();
            e.stopPropagation();
          }),
        );
        final Object codeElement = _env.append(codeLink, _env.createElement('span'));
        _env.setProperty(codeElement, 'innerText', codeObj.value);
        final Object detailsElement =
            _env.append(markerElement, sourceAndCodeElement);
        _env.setProperty(detailsElement, 'opacity', '0.6');
        _env.setProperty(detailsElement, 'paddingLeft', '6px');
      } else {
        final Object detailsElement =
            _env.append(markerElement, _env.createElement('span'));
        _env.setProperty(detailsElement, 'opacity', '0.6');
        _env.setProperty(detailsElement, 'paddingLeft', '6px');
        final String text = source != null && code != null
            ? '$source($code)'
            : source != null
                ? source as String
                : '($code)';
        _env.setProperty(detailsElement, 'innerText', text);
      }
    }

    if (_env.isNonEmptyArray(relatedInformation)) {
      for (final Object item in (relatedInformation as List<Object>)) {
        final dynamic info = item;
        final Object relatedInfoContainer =
            _env.append(markerElement, _env.createElement('div'));
        _env.setProperty(relatedInfoContainer, 'marginTop', '8px');
        final Object a = _env.append(relatedInfoContainer, _env.createElement('a'));
        _env.setProperty(
          a,
          'innerText',
          '${_env.basename(info.resource)}(${info.startLineNumber}, ${info.startColumn}): ',
        );
        _env.setProperty(a, 'cursor', 'pointer');
        _env.storeAdd(
          store,
          _env.addListener(a, 'click', (Object event) {
            final dynamic e = event;
            e.stopPropagation();
            e.preventDefault();
            final dynamic opener = (_editor as dynamic).openerService;
            if (opener != null) {
              final Map<String, Object?> editorOptions = <String, Object?>{
                'selection': <String, Object?>{
                  'startLineNumber': info.startLineNumber,
                  'startColumn': info.startColumn,
                },
              };
              _env.openerOpen(opener, info.resource, <String, Object?>{
                'fromUserGesture': true,
                'editorOptions': editorOptions,
              }).catchError((Object error) {
                _env.onUnexpectedError(error);
                return Object();
              });
            }
          }),
        );
        final Object messageEl =
            _env.append(relatedInfoContainer, _env.createElement('span'));
        _env.setProperty(messageEl, 'innerText', info.message);
        _env.applyFontInfo(_editor, messageEl);
      }
    }

    return _RenderedMarkerHoverPart(
      markerHover,
      hoverElement,
      () => _env.dispose(store),
    );
  }

  /// 1:1: `private _renderMarkerStatusbar(context, markerHover)`.
  Object _renderMarkerStatusbar(
    IEditorHoverRenderContext context,
    MarkerHover markerHover,
  ) {
    final Object store = _env.createStore();
    final dynamic marker = markerHover.marker;
    final int severity = marker.severity as int;
    if (severity == _env.errorSeverity ||
        severity == _env.warningSeverity ||
        severity == _env.infoSeverity) {
      final Object? markerController = _env.markerControllerGet(_editor);
      if (markerController != null) {
        _env.statusBarAddAction(
          context.statusBar,
          _env.localize('view problem', 'View Problem'),
          _env.nextMarkerActionId(),
          null,
          (Object target) {
            (context as dynamic).hide();
            _env.showAtMarker(markerController, marker);
            (_editor as dynamic).focus();
          },
        );
      }
    }

    // Menu-contributed actions (e.g. fix with inline chat)
    final List<Object> menuActions = <Object>[];
    final Object menuService = (_editor as dynamic).menuService as Object;
    final Object contextKeyService =
        (_editor as dynamic).contextKeyService as Object;
    for (final List<Object> group in _env.getMenuActions(
        menuService, _env.markerHoverStatusBarMenuId, contextKeyService)) {
      for (final Object action in group[1] as List<Object>) {
        if (_env.isMenuItemAction(action) && _env.menuItemEnabled(action)) {
          menuActions.add(action);
        }
      }
    }
    void renderMenuActions() {
      for (final Object action in menuActions) {
        _env.statusBarAddAction(
          context.statusBar,
          _env.menuItemLabel(action),
          _env.menuItemId(action),
          _env.menuItemClass(action),
          (Object target) {
            (context as dynamic).hide();
            (_editor as dynamic).setSelection(
                Range.lift(markerHover.range) as Object);
            _env.menuItemRun(action);
          },
        );
      }
    }

    final bool readOnly =
        (_editor as dynamic).getOption(_env.readOnlyOption) as bool;
    if (!readOnly) {
      final Object quickfixPlaceholderElement =
          _env.statusBarAppend(context.statusBar, _env.createElement('div'));
      final Object? recent = _recentMarkerCodeActionsInfo;
      if (recent != null) {
        final dynamic r = recent;
        if (_env.makeKey(r.marker) == _env.makeKey(marker)) {
          if (r.hasCodeActions != true) {
            if (menuActions.isEmpty) {
              _env.setProperty(quickfixPlaceholderElement, 'textContent',
                  _env.localize('noQuickFixes', 'No quick fixes available'));
            }
          }
        } else {
          _recentMarkerCodeActionsInfo = null;
        }
      }
      final Object? recentNow = _recentMarkerCodeActionsInfo;
      final bool hasNoActionsBefore =
          recentNow != null && (recentNow as dynamic).hasCodeActions != true;
      final Object updatePlaceholderDisposable = hasNoActionsBefore
          ? _env.toDisposable(() {})
          : _env.disposableTimeout(() {
              _env.setProperty(quickfixPlaceholderElement, 'textContent',
                  _env.localize('checkingForQuickFixes', 'Checking for quick fixes...'));
            }, 200, store);
      if ((_envGetProperty(quickfixPlaceholderElement, 'textContent') as String?)
              ?.isEmpty ??
          true) {
        _env.setProperty(quickfixPlaceholderElement, 'textContent',
            String.fromCharCode(0xA0)); // &nbsp;
      }
      final Object codeActionsPromise = _getCodeActions(marker);
      _env.storeAdd(store, _env.toDisposable(() => _env.cancelPromise(codeActionsPromise)));
      _env.promiseThen(
        codeActionsPromise,
        (Object value) {
          _env.dispose(updatePlaceholderDisposable);
          final List<Object> actions = _env.validActions(value);
          _recentMarkerCodeActionsInfo = <String, Object?>{
            'marker': marker,
            'hasCodeActions': actions.isNotEmpty,
          };
          if (actions.isEmpty) {
            _env.disposeActionSet(value);
            if (menuActions.isEmpty) {
              _env.setProperty(quickfixPlaceholderElement, 'textContent',
                  _env.localize('noQuickFixes', 'No quick fixes available'));
            } else {
              _env.setProperty(quickfixPlaceholderElement, 'display', 'none');
            }
            renderMenuActions();
            return;
          }
          _env.setProperty(quickfixPlaceholderElement, 'display', 'none');

          bool showing = false;
          _env.storeAdd(
            store,
            _env.toDisposable(() {
              if (!showing) {
                _env.disposeActionSet(value);
              }
            }),
          );

          _env.statusBarAddAction(
            context.statusBar,
            _env.localize('quick fixes', 'Quick Fix...'),
            'editor.action.quickFix',
            null,
            (Object target) {
              showing = true;
              final Object? controller = _env.codeActionControllerGet(_editor);
              final IDomNodePagePosition elementPosition =
                  _env.getPagePosition(target);
              (controller as dynamic).showCodeActions(
                _markerCodeActionTrigger(_env),
                value,
                <String, Object?>{
                  'x': elementPosition.left,
                  'y': elementPosition.top,
                  'width': elementPosition.width,
                  'height': elementPosition.height,
                },
              );
            },
          );

          Object? aiCodeAction;
          for (final Object action in actions) {
            if ((action as dynamic).action.isAI == true) {
              aiCodeAction = action;
              break;
            }
          }
          if (aiCodeAction != null) {
            final dynamic ai = aiCodeAction;
            _env.statusBarAddAction(
              context.statusBar,
              ai.action.title as String,
              ai.action.command?.id ?? '',
              _env.sparkleClass(),
              (Object target) {
                final Object? controller = _env.codeActionControllerGet(_editor);
                _env.applyCodeAction(controller as Object, aiCodeAction as Object,
                    false, false, 'fromProblemsHover');
              },
            );
          } else {
            renderMenuActions();
          }

          (context as dynamic).onContentsChanged();
        },
        (Object error) => _env.onUnexpectedError(error),
      );
    } else {
      renderMenuActions();
    }
    return store;
  }

  Object? _envGetProperty(Object element, String name) {
    final dynamic e = element;
    if (e.props is Map) return (e.props as Map)[name];
    return null;
  }

  /// 1:1: `private getCodeActions(marker)`.
  Object _getCodeActions(Object marker) {
    final dynamic editor = _editor;
    final Object model = editor.getModel();
    final dynamic m = marker;
    return _env.createCancelablePromise((Object token) {
      final Object provider = (_editor as dynamic).languageFeaturesService
          .codeActionProvider as Object;
      final Object progress = (_editor as dynamic).progressService as Object;
      return _env.getCodeActions(
        provider,
        model,
        Range(m.startLineNumber as int, m.startColumn as int,
            m.endLineNumber as int, m.endColumn as int),
        _markerCodeActionTrigger(_env),
        progress,
        token,
      );
    });
  }
}
