// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/hintsWidget/inlineCompletionsHintsWidget.ts @bfbf12b (432 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `ICodeEditor`, the platform services, `InlineCompletionsModel`, the
//     workbench toolbar/menu base, keybinding/DOM helpers and icons are opaque
//     carriers reached through injectable hooks (those contributions are not
//     ported yet in this tree).
//   - `autorun` / `autorunWithStore` / `observableFromEvent` are seams so
//     recording fakes can replay the exact TS call order; all other
//     observables use the real ported observable implementation.
// ---------------------------------------------------------------------------

import '../../../../../base/common/arrays.dart' show equals;
import '../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, toDisposable;
import '../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        autorun,
        autorunWithStore,
        derived,
        derivedObservableWithCache,
        observableFromEvent;
import '../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/languages.dart' show InlineCompletionTriggerKind;
import '../../../../common/model.dart' show PositionAffinity;
import '../../../../browser/editor_browser.dart' show ContentWidgetPositionPreference;
import '../../../inlineCompletions/browser/controller/command_ids.dart'
    show showNextInlineSuggestionActionId, showPreviousInlineSuggestionActionId;

// ---------------------------------------------------------------------------
// Injectable seams (defaults recreate the TS behaviour).
// ---------------------------------------------------------------------------

/// 1:1: `observableFromEvent(owner, event, getValue)`.
IObservable<bool> Function(
  Object owner,
  Object event,
  bool Function(Object? args) getValue,
) hintsWidgetObservableFromEvent = (
  Object owner,
  Object event,
  bool Function(Object? args) getValue,
) =>
    observableFromEvent<bool, Object?>(owner, event as Function, getValue);

/// 1:1: `autorun(fn)` seam. The default is the real observable implementation.
IDisposable Function(void Function(IReader reader) fn) hintsWidgetAutorun =
    (void Function(IReader reader) fn) => autorun(fn);

/// 1:1: `autorunWithStore(fn)` seam.
IDisposable Function(void Function(IReader reader, DisposableStore store) fn)
    hintsWidgetAutorunWithStore =
    (void Function(IReader reader, DisposableStore store) fn) =>
        autorunWithStore(fn);

/// 1:1: `createHotClass(this)` seam for `InlineSuggestionHintsContentWidget.hot`.
Object Function(Object ctor) hintsWidgetCreateHotClass = (Object ctor) =>
    _HintsWidgetHot(ctor);

/// 1:1: `Class.hot.read(reader)` seam.
Object Function(Object hot, Object reader) hintsWidgetHotRead =
    (Object hot, Object reader) => (hot as _HintsWidgetHot).ctor;

/// 1:1: `new RunOnceScheduler(runner, delay)` seam.
dynamic Function(void Function() runner, int delay) hintsWidgetCreateScheduler =
    (void Function() runner, int delay) => _DefaultScheduler(runner, delay);

/// 1:1: `new Action(id, label, cssClass, enabled, run)` seam.
dynamic Function(String id, String label, Object? cssClass, bool enabled,
        [void Function()? run])
    hintsWidgetCreateAction =
    (String id, String label, Object? cssClass, bool enabled,
            [void Function()? run]) =>
        _DefaultAction(id, label, cssClass, enabled, run);

/// 1:1: `new Separator()` seam.
dynamic Function() hintsWidgetCreateSeparator = () =>
    <String, Object?>{'id': '___separator___'};

/// 1:1: `getActionBarActions(groups, primaryGroup, ...)` seam.
HintsActionBarActions Function(
  Object groups,
  bool Function(String group)? primaryGroup,
  bool? shouldInlineSubmenu,
  bool? useSeparatorsInPrimaryActions,
) hintsWidgetGetActionBarActions = (
  Object groups,
  bool Function(String group)? primaryGroup,
  bool? shouldInlineSubmenu,
  bool? useSeparatorsInPrimaryActions,
) {
  final List<Object?> primary = <Object?>[];
  final List<Object?> secondary = <Object?>[];
  for (final Object? group in groups as List<Object?>) {
    final List<Object?> actions = group as List<Object?>;
    final bool isPrimary = primaryGroup != null
        ? primaryGroup((group as dynamic).groupKey as String? ?? '')
        : false;
    (isPrimary ? primary : secondary).addAll(actions);
  }
  return HintsActionBarActions(primary, secondary);
};

/// 1:1: `action instanceof MenuItemAction` seam.
bool Function(Object action) hintsWidgetIsMenuItemAction = (Object action) =>
    action is HintsMenuItemAction;

/// 1:1: `WorkbenchToolBar` base constructor seam.
dynamic Function(
  Object container,
  Map<String, Object?> options,
  List<Object?> services,
) hintsWidgetCreateToolBarBase = (
  Object container,
  Map<String, Object?> options,
  List<Object?> services,
) =>
    <String, Object?>{
      'desc': _get(container, 'desc'),
      'options': options,
      'services': services,
    };

/// 1:1: `localize(key, message)` seam.
String Function(String key, String message) hintsWidgetLocalize =
    (String key, String message) => message;

/// 1:1: `dom.h(selector, attrs, children)` seam.
dynamic Function(String selector, Map<String, Object?>? attrs,
        List<Object?> children)
    hintsWidgetDomH = _defaultDomH;

/// 1:1: `dom.n.div(attrs, children)` seam.
dynamic Function(Map<String, Object?> attrs, List<Object?> children)
    hintsWidgetDomNDiv = _defaultDomNDiv;

/// 1:1: `renderMarkdown(markdown, options)` seam.
dynamic Function(Object markdown, Object? options) hintsWidgetRenderMarkdown =
    (Object markdown, Object? options) => <String, Object?>{
          'element': _makeElement('markdown'),
        };

/// 1:1: `getEditorMarkdownSanitizerConfig(editor)` seam.
Object? Function(Object editor) hintsWidgetGetEditorMarkdownSanitizerConfig =
    (Object editor) => <String, Object?>{'editor': true};

/// 1:1: `registerIcon(id, codicon, description)` seam.
dynamic Function(String id, Object codicon, String description)
    hintsWidgetRegisterIcon = (String id, Object codicon, String description) =>
        <String, Object?>{
          'id': id,
          'codicon': _get(codicon, 'id'),
          'description': description,
        };

/// 1:1: `Codicon.chevronRight` / `Codicon.chevronLeft` carriers.
Object hintsWidgetChevronRight = <String, Object?>{'id': 'chevron-right'};
Object hintsWidgetChevronLeft = <String, Object?>{'id': 'chevron-left'};

/// 1:1: `ThemeIcon.asClassName(icon)` seam.
String Function(Object icon) hintsWidgetThemeIconAsClassName =
    (Object icon) => 'codicon-${_get(icon, 'id')}';

/// 1:1: `OS` carrier.
Object hintsWidgetOS = <String, Object?>{
  'Linux': 0,
  'Mac': 1,
  'Windows': 2,
};

/// 1:1: `unthemedKeybindingLabelOptions` carrier.
Object hintsWidgetUnthemedKeybindingLabelOptions = <String, Object?>{};

/// 1:1: `new KeybindingLabel(container, OS, options)` seam.
dynamic Function(Object container, Object os, Object options)
    hintsWidgetCreateKeybindingLabel = (
  Object container,
  Object os,
  Object options,
) =>
    <String, Object?>{
      'container': _get(container, 'desc'),
    };

/// 1:1: `ActionViewItem` / `MenuEntryActionViewItem` constructor seams.
dynamic Function(dynamic action, Object? options)
    hintsWidgetCreateActionViewItem =
    (dynamic action, Object? options) =>
        _DefaultActionViewItem(action, options);
dynamic Function(dynamic action, Object? options)
    hintsWidgetCreateMenuEntryActionViewItem =
    (dynamic action, Object? options) =>
        _DefaultActionViewItem(action, options);

/// JS `undefined` sentinel: TS distinguishes `undefined` from `null`.
Object hintsWidgetUndefined = Object();

/// Recording seam for toolbar setter calls (idempotent calls included).
void Function(String method, List<Object?> actions) hintsWidgetToolbarSetterHook =
    (String method, List<Object?> actions) {};

/// 1:1: command id seams (the real ids are portable, tests may substitute).
String hintsWidgetPreviousActionId = showPreviousInlineSuggestionActionId;
String hintsWidgetNextActionId = showNextInlineSuggestionActionId;

// ---------------------------------------------------------------------------
// Result / carrier types for the seams above.
// ---------------------------------------------------------------------------

/// 1:1: `{ primary, secondary }` returned by `getActionBarActions`.
class HintsActionBarActions {
  const HintsActionBarActions(this.primary, this.secondary);

  final List<Object?> primary;
  final List<Object?> secondary;
}

/// 1:1: structural stand-in for `MenuItemAction` when no host registered one.
class HintsMenuItemAction {
  const HintsMenuItemAction(this.id);

  final String id;
}

class _HintsWidgetHot {
  const _HintsWidgetHot(this.ctor);

  final Object ctor;

  Object read(Object reader) => hintsWidgetHotRead(this, reader);
}

class _DefaultScheduler {
  _DefaultScheduler(this.runner, this.delay);

  final void Function() runner;
  final int delay;

  void schedule() {}
  void cancel() {}
  void dispose() {}
}

class _DefaultAction {
  _DefaultAction(this.id, this.label, this.cssClass, this.enabled, this._run);

  String id;
  String label;
  Object? cssClass;
  bool enabled;
  String tooltip = '';
  final void Function()? _run;

  void run() => _run?.call();
}

class _DefaultActionViewItem {
  _DefaultActionViewItem(this.action, this.options);

  final dynamic action;
  final Object? options;

  void render(Object container) {}
  void updateTooltip() {}
  void dispose() {}
  void setClass(String className) {}
}

// ---------------------------------------------------------------------------
// Dynamic carrier helpers (JS undefined returns null).
// ---------------------------------------------------------------------------
dynamic _get(Object? target, String name) {
  if (target == null) return null;
  if (target is Map) return target[name];
  try {
    return (target as dynamic).noSuchMethod(Invocation.getter(Symbol(name)));
  } catch (_) {
    return null;
  }
}

void _set(Object target, String name, Object? value) {
  if (target is Map) {
    target[name] = value;
    return;
  }
  try {
    (target as dynamic).noSuchMethod(Invocation.setter(Symbol(name), value));
  } catch (_) {
    // ignore: unported carrier
  }
}

dynamic _call(Object? target, String name, [List<Object?> args = const <Object?>[]]) {
  if (target == null) return null;
  if (target is Map) {
    final Object? fn = target[name];
    if (fn is Function) return Function.apply(fn as dynamic, args);
  }
  try {
    return (target as dynamic).noSuchMethod(
          Invocation.method(Symbol(name), args),
        );
  } catch (_) {
    return null;
  }
}

IDisposable _asDisposable(Object? value) {
  if (value is IDisposable) return value;
  return toDisposable(() => _call(value, 'dispose', const <Object?>[]));
}

Map<String, Object?> _makeElement(String desc) => <String, Object?>{
      'desc': desc,
      'className': '',
      'children': <Object?>[],
      'classListAdded': <Object?>[],
    };

dynamic _defaultDomH(
  String selector,
  Map<String, Object?>? attrs,
  List<Object?> children,
) {
  final int at = selector.indexOf('@');
  final String desc = at == -1 ? selector : selector.substring(0, at);
  final String? name = at == -1 ? null : selector.substring(at + 1);
  final Map<String, Object?> el = _makeElement(desc);
  if (attrs != null && attrs['className'] != null) {
    el['className'] = attrs['className'];
  }
  final Map<String, Object?> nodes = <String, Object?>{'root': el};
  for (final Object? child in children) {
    final Object? element = child is Map && child.containsKey('element')
        ? child['element']
        : child is Map && child.containsKey('root')
            ? child['root']
            : child;
    (el['children'] as List<Object?>).add(element);
    if (child is Map && child['namedAs'] != null) {
      nodes[child['namedAs']! as String] = element;
    }
  }
  if (name != null) {
    nodes['namedAs'] = name;
    nodes['element'] = el;
  }
  return nodes;
}

dynamic _defaultDomNDiv(
  Map<String, Object?> attrs,
  List<Object?> children,
) {
  final Map<String, Object?> el = _makeElement('div');
  if (attrs['class'] != null) el['className'] = attrs['class'];
  return <String, Object?>{
    'element': el,
    'keepUpdated': (Object store) {
      (store as dynamic).add(toDisposable(() {}));
      return null;
    },
    'readEffect': () => null,
  };
}

// ---------------------------------------------------------------------------
// `export class InlineCompletionsHintsWidget extends Disposable`
// ---------------------------------------------------------------------------
class InlineCompletionsHintsWidget extends Disposable {
  InlineCompletionsHintsWidget(
    this.editor,
    this.model,
    this.instantiationService,
  ) {
    alwaysShowToolbar = hintsWidgetObservableFromEvent(
      this,
      _get(editor, 'onDidChangeConfiguration'),
      (Object? args) =>
          _get(_call(editor, 'getOption', <Object?>[EditorOption.inlineSuggest]),
                  'showToolbar') ==
          'always',
    );
    sessionPosition = null;
    position = derived<Object?, Object?>(this, (IReader reader) {
      final Object? modelValue = model.read(reader);
      final Object? ghostObservable =
          modelValue == null ? null : _get(modelValue, 'primaryGhostText');
      final Object? ghostText = ghostObservable is IObservable<Object?>
          ? ghostObservable.read(reader)
          : null;

      if (!alwaysShowToolbar.read(reader) ||
          ghostText == null ||
          (_get(ghostText, 'parts') as List<Object?>).isEmpty) {
        sessionPosition = null;
        return null;
      }

      final List<Object?> parts = _get(ghostText, 'parts') as List<Object?>;
      final Object firstColumn = _get(parts[0], 'column') as Object;
      if (sessionPosition != null &&
          (sessionPosition as Position).lineNumber != _get(ghostText, 'lineNumber')) {
        sessionPosition = null;
      }

      final Position newPosition = Position(
        _get(ghostText, 'lineNumber') as int,
        _min(firstColumn as int,
            sessionPosition == null ? 9007199254740991 : (sessionPosition as Position).column),
      );
      sessionPosition = newPosition;
      return newPosition;
    });

    register(hintsWidgetAutorunWithStore((IReader reader, DisposableStore store) {
      final Object? modelValue = model.read(reader);
      if (modelValue == null || !alwaysShowToolbar.read(reader)) {
        return;
      }

      final IObservable<Object?> contentWidgetValue = derived<Object?, Object?>((IReader reader) {
        final Object contentWidget = (reader as dynamic).store.add(
              _call(instantiationService, 'createInstance', <Object?>[
                (InlineSuggestionHintsContentWidget.hot as dynamic).read(reader),
                editor,
                true,
                position,
                _get(modelValue, 'selectedInlineCompletionIndex'),
                _get(modelValue, 'inlineCompletionsCount'),
                _get(modelValue, 'activeCommands'),
                _get(modelValue, 'warning'),
                () {},
              ]),
            ) as Object;
        _call(editor, 'addContentWidget', <Object?>[contentWidget]);
        (reader as dynamic).store.add(toDisposable(
              () => _call(editor, 'removeContentWidget', <Object?>[contentWidget]),
            ));

        (reader as dynamic).store.add(hintsWidgetAutorun((IReader reader) {
          final Object? widgetPosition = position.read(reader);
          if (widgetPosition == null) {
            return;
          }
          final Object? triggerKindObservable = _get(modelValue, 'lastTriggerKind');
          final Object? triggerKind = triggerKindObservable is IObservable<Object?>
              ? triggerKindObservable.read(reader)
              : null;
          if (triggerKind != InlineCompletionTriggerKind.Explicit) {
            _call(modelValue, 'triggerExplicitly', const <Object?>[]);
          }
        }));
        return contentWidget;
      });

      final IObservable<bool> hadPosition =
          derivedObservableWithCache<bool>(this, (IReader reader, bool? lastValue) =>
              position.read(reader) != null || lastValue == true);
      store.add(hintsWidgetAutorun((IReader reader) {
        if (hadPosition.read(reader)) {
          contentWidgetValue.read(reader);
        }
      }));
    }));
  }

  /// 1:1: `private readonly alwaysShowToolbar;`
  late final IObservable<bool> alwaysShowToolbar;

  /// 1:1: `private sessionPosition: Position | undefined;`
  Position? sessionPosition;

  /// 1:1: `private readonly position;`
  late final IObservable<Object?> position;

  final Object editor;
  final IObservable<Object?> model;
  final dynamic instantiationService;
}

int _min(int a, int b) => a < b ? a : b;

// ---------------------------------------------------------------------------
// `const inlineSuggestionHintsNextIcon` / `...PreviousIcon`
// ---------------------------------------------------------------------------
final Object inlineSuggestionHintsNextIcon = hintsWidgetRegisterIcon(
  'inline-suggestion-hints-next',
  hintsWidgetChevronRight,
  hintsWidgetLocalize(
    'parameterHintsNextIcon',
    'Icon for show next parameter hint.',
  ),
);
final Object inlineSuggestionHintsPreviousIcon = hintsWidgetRegisterIcon(
  'inline-suggestion-hints-previous',
  hintsWidgetChevronLeft,
  hintsWidgetLocalize(
    'parameterHintsPreviousIcon',
    'Icon for show previous parameter hint.',
  ),
);

// ---------------------------------------------------------------------------
// `export class InlineSuggestionHintsContentWidget extends Disposable`
// ---------------------------------------------------------------------------
class InlineSuggestionHintsContentWidget extends Disposable {
  /// 1:1: `public static readonly hot = createHotClass(this);`
  static final Object hot =
      hintsWidgetCreateHotClass(InlineSuggestionHintsContentWidget);

  /// 1:1: `private static _dropDownVisible = false;`
  static bool _dropDownVisible = false;

  /// 1:1: `public static get dropDownVisible()`.
  static bool get dropDownVisible => _dropDownVisible;

  /// 1:1: `private static id = 0;`
  static int _id = 0;

  InlineSuggestionHintsContentWidget(
    this.editor,
    this.withBorder,
    this._position,
    this._currentSuggestionIdx,
    this._suggestionCount,
    this._extraCommands,
    this._warning,
    this._relayout,
    this._commandService,
    this.instantiationService,
    this.keybindingService,
    this._contextKeyService,
    this._menuService,
  ) {
    id = 'InlineSuggestionHintsContentWidget${InlineSuggestionHintsContentWidget._id++}';
    allowEditorOverflow = true;
    suppressMouseDown = false;

    _warningMessageContentNode = derived<Object?, Object?>((IReader reader) {
      final Object? warning = _warning.read(reader);
      if (warning == null) {
        return null;
      }
      final Object? message = _get(warning, 'message');
      if (message is String) {
        return message;
      }
      final Object rendered = hintsWidgetRenderMarkdown(
        message as Object,
        <String, Object?>{
          'sanitizerConfig': hintsWidgetGetEditorMarkdownSanitizerConfig(editor),
        },
      );
      (reader as dynamic).store.add(_asDisposable(rendered));
      return _get(rendered, 'element');
    });

    final Map<String, Object?> warningStyle = <String, Object?>{
      'maxWidth': 400,
      'margin': 4,
      'marginBottom': 4,
      'display': derived<Object?, Object?>((IReader reader) =>
          _warning.read(reader) != null ? 'block' : 'none'),
    };
    _warningMessageNode = hintsWidgetDomNDiv(
      <String, Object?>{'class': 'warningMessage', 'style': warningStyle},
      <Object?>[_warningMessageContentNode],
    );
    _warningStore = register(DisposableStore());
    _call(_warningMessageNode, 'keepUpdated', <Object?>[_warningStore]);

    nodes = hintsWidgetDomH(
      'div.inlineSuggestionsHints',
      <String, Object?>{
        'className': withBorder ? 'monaco-hover monaco-hover-content' : '',
      },
      <Object?>[
        _get(_warningMessageNode, 'element'),
        hintsWidgetDomH('div@toolBar', null, const <Object?>[]),
      ],
    );

    previousAction = register(_createCommandAction(
      hintsWidgetPreviousActionId,
      hintsWidgetLocalize('previous', 'Previous'),
      hintsWidgetThemeIconAsClassName(inlineSuggestionHintsPreviousIcon),
    ));
    availableSuggestionCountAction = register(hintsWidgetCreateAction(
      'inlineSuggestionHints.availableSuggestionCount',
      '',
      null,
      false,
    ));
    nextAction = register(_createCommandAction(
      hintsWidgetNextActionId,
      hintsWidgetLocalize('next', 'Next'),
      hintsWidgetThemeIconAsClassName(inlineSuggestionHintsNextIcon),
    ));

    inlineCompletionsActionsMenus = _call(
      _menuService,
      'createMenu',
      <Object?>[_MenuIdInlineCompletionsActions, _contextKeyService],
    );
    register(_asDisposable(inlineCompletionsActionsMenus));

    clearAvailableSuggestionCountLabelDebounced = register(
      hintsWidgetCreateScheduler(() {
        _set(availableSuggestionCountAction, 'label', '');
      }, 100),
    );
    disableButtonsDebounced = register(
      hintsWidgetCreateScheduler(() {
        _set(previousAction, 'enabled', false);
        _set(nextAction, 'enabled', false);
      }, 100),
    );

    register(hintsWidgetAutorun((IReader reader) {
      _warningMessageContentNode.read(reader);
      _call(_warningMessageNode, 'readEffect', <Object?>[reader]);
      _relayout();
    }));

    toolBar = _call(instantiationService, 'createInstance', <Object?>[
      CustomizedMenuWorkbenchToolBar,
      _get(nodes, 'toolBar'),
      _MenuIdInlineSuggestionToolbar,
      <String, Object?>{
        'menuOptions': <String, Object?>{'renderShortTitle': true},
        'toolbarOptions': <String, Object?>{
          'primaryGroup': (String g) => g.startsWith('primary'),
        },
        'actionViewItemProvider': (Object action, Object? options) {
          if (hintsWidgetIsMenuItemAction(action)) {
            return _call(instantiationService, 'createInstance', <Object?>[
              hintsWidgetCreateMenuEntryActionViewItem,
              action,
              null,
            ]);
          }
          if (identical(action, availableSuggestionCountAction)) {
            final dynamic a = hintsWidgetCreateActionViewItem(
              action,
              <String, Object?>{'label': true, 'icon': false},
            );
            _call(a, 'setClass', <Object?>['availableSuggestionCount']);
            return a;
          }
          return null;
        },
        'telemetrySource': 'InlineSuggestionToolbar',
      },
    ]);
    register(_asDisposable(toolBar));

    toolBar.setPrependedPrimaryActions(<Object?>[
      previousAction,
      availableSuggestionCountAction,
      nextAction,
    ]);

    register(toolBar.onDidChangeDropdownVisibility((Object e) {
      InlineSuggestionHintsContentWidget._dropDownVisible = e == true;
    }) as IDisposable);

    register(hintsWidgetAutorun((IReader reader) {
      _position.read(reader);
      _call(editor, 'layoutContentWidget', <Object?>[this]);
    }));

    register(hintsWidgetAutorun((IReader reader) {
      final Object? suggestionCount = _suggestionCount.read(reader);
      final Object? currentSuggestionIdx = _currentSuggestionIdx.read(reader);

      final bool countDefined = !identical(suggestionCount, hintsWidgetUndefined);
      if (countDefined) {
        clearAvailableSuggestionCountLabelDebounced.cancel();
        _set(availableSuggestionCountAction, 'label',
            '${(currentSuggestionIdx as int) + 1}/$suggestionCount');
      } else {
        clearAvailableSuggestionCountLabelDebounced.schedule();
      }

      if (countDefined && suggestionCount is int && suggestionCount > 1) {
        disableButtonsDebounced.cancel();
        _set(previousAction, 'enabled', true);
        _set(nextAction, 'enabled', true);
      } else {
        disableButtonsDebounced.schedule();
      }
    }));

    register(hintsWidgetAutorun((IReader reader) {
      final List<Object?> extraCommands = _extraCommands.read(reader) as List<Object?>;
      final List<Object?> extraActions = extraCommands.map<dynamic>((Object? c) {
        final Object? command = _get(c, 'command');
        final List<Object?>? args = _get(command, 'arguments') as List<Object?>?;
        return <String, Object?>{
          'class': null,
          'id': _get(command, 'id'),
          'enabled': true,
          'tooltip': _get(command, 'tooltip') ?? '',
          'label': _get(command, 'title'),
          'run': () => _call(_commandService, 'executeCommand', <Object?>[
                _get(command, 'id'),
                if (args != null) ...args,
              ]),
        };
      }).toList();

      final Object? actions =
          _call(inlineCompletionsActionsMenus, 'getActions', const <Object?>[]);
      if (actions is List) {
        for (final Object? group in actions) {
          if (group is List) {
            for (final Object? action in group) {
              if (hintsWidgetIsMenuItemAction(action as Object)) {
                extraActions.add(action);
              }
            }
          }
        }
      }

      if (extraActions.isNotEmpty) {
        extraActions.insert(0, hintsWidgetCreateSeparator());
      }
      toolBar.setAdditionalSecondaryActions(extraActions);
    }));
  }

  dynamic _createCommandAction(String commandId, String label, String iconClassName) {
    final dynamic action = hintsWidgetCreateAction(
      commandId,
      label,
      iconClassName,
      true,
      () => _call(_commandService, 'executeCommand', <Object?>[commandId]),
    );
    _set(action, 'tooltip',
        _call(keybindingService, 'appendKeybinding', <Object?>[
          label,
          commandId,
          _contextKeyService,
        ]));
    return action;
  }

  /// 1:1: `private readonly id;`
  late final String id;

  /// 1:1: `public readonly allowEditorOverflow;`
  late final bool allowEditorOverflow;

  /// 1:1: `public readonly suppressMouseDown;`
  late final bool suppressMouseDown;

  late final IObservable<Object?> _warningMessageContentNode;
  late final dynamic _warningMessageNode;
  late final DisposableStore _warningStore;
  late final dynamic nodes;
  late final dynamic previousAction;
  late final dynamic availableSuggestionCountAction;
  late final dynamic nextAction;
  late final dynamic toolBar;
  late final dynamic inlineCompletionsActionsMenus;
  late final dynamic clearAvailableSuggestionCountLabelDebounced;
  late final dynamic disableButtonsDebounced;

  final Object editor;
  final bool withBorder;
  final IObservable<Object?> _position;
  final IObservable<Object?> _currentSuggestionIdx;
  final IObservable<Object?> _suggestionCount;
  final IObservable<Object?> _extraCommands;
  final IObservable<Object?> _warning;
  final void Function() _relayout;
  final dynamic _commandService;
  final dynamic instantiationService;
  final dynamic keybindingService;
  final dynamic _contextKeyService;
  final dynamic _menuService;

  /// 1:1: `getId(): string`.
  String getId() => id;

  /// 1:1: `getDomNode(): HTMLElement`.
  Object getDomNode() => _get(nodes, 'root') as Object;

  /// 1:1: `getPosition(): IContentWidgetPosition | null`.
  Map<String, Object?> getPosition() => <String, Object?>{
        'position': _position.get(),
        'preference': <Object?>[
          ContentWidgetPositionPreference.ABOVE,
          ContentWidgetPositionPreference.BELOW,
        ],
        'positionAffinity': PositionAffinity.LeftOfInjectedText,
      };
}

const Object _MenuIdInlineCompletionsActions = 'InlineCompletionsActions';
const Object _MenuIdInlineSuggestionToolbar = 'InlineSuggestionToolbar';

// ---------------------------------------------------------------------------
// `class ActionViewItemWithClassName extends ActionViewItem`
// ---------------------------------------------------------------------------
class ActionViewItemWithClassName extends Disposable {
  ActionViewItemWithClassName(this.action, this.options) {
    _item = hintsWidgetCreateActionViewItem(action, options);
  }

  final dynamic action;
  final Object? options;
  late final dynamic _item;
  String? _className;

  /// 1:1: `setClass(className: string | undefined): void`.
  void setClass(String? className) {
    _className = className;
  }

  /// 1:1: `override render(container: HTMLElement): void`.
  void render(Object container) {
    _call(_item, 'render', <Object?>[container]);
    if (_className != null) {
      _call(_call(container, 'classList'), 'add', <Object?>[_className]);
    }
  }

  /// 1:1: `protected override updateTooltip(): void` (NOOP).
  void updateTooltip() {}

  @override
  void dispose() {
    _call(_item, 'dispose', const <Object?>[]);
    super.dispose();
  }
}

// ---------------------------------------------------------------------------
// `class StatusBarViewItem extends MenuEntryActionViewItem`
// ---------------------------------------------------------------------------
class StatusBarViewItem extends Disposable {
  StatusBarViewItem(this._action, this._keybindingService,
      this._contextKeyService) {
    _item = hintsWidgetCreateMenuEntryActionViewItem(_action, null);
  }

  final dynamic _action;
  final dynamic _keybindingService;
  final dynamic _contextKeyService;
  late final dynamic _item;

  /// 1:1: `protected override updateLabel()`.
  void updateLabel() {
    final Object? kb = _call(_keybindingService, 'lookupKeybinding', <Object?>[
      _get(_action, 'id'),
      _contextKeyService,
      true,
    ]);
    if (kb == null) {
      _call(_item, 'updateLabel', const <Object?>[]);
      return;
    }
    final dynamic label = _get(_item, 'label');
    if (label != null) {
      final Object div = hintsWidgetDomH('div.keybinding', null, const <Object?>[]);
      final dynamic k = hintsWidgetCreateKeybindingLabel(
        _get(div, 'root') as Object,
        hintsWidgetOS,
        hintsWidgetUnthemedKeybindingLabelOptions,
      );
      _call(k, 'set', <Object?>[kb]);
      _set(label, 'textContent', _get(_action, 'label'));
      _call(_call(label, 'appendChild'), 'call', <Object?>[_get(div, 'root')]);
      _call(_call(label, 'classList'), 'add', <Object?>[
        'inlineSuggestionStatusBarItemLabel',
      ]);
    }
  }

  /// 1:1: `protected override updateTooltip(): void` (NOOP).
  void updateTooltip() {}

  @override
  void dispose() {
    _call(_item, 'dispose', const <Object?>[]);
    super.dispose();
  }
}

// ---------------------------------------------------------------------------
// `export class CustomizedMenuWorkbenchToolBar extends WorkbenchToolBar`
// ---------------------------------------------------------------------------
class CustomizedMenuWorkbenchToolBar extends Disposable {
  CustomizedMenuWorkbenchToolBar(
    this.container,
    this.menuId,
    this.options2,
    this.menuService,
    this.contextKeyService,
    contextMenuService,
    keybindingService,
    commandService,
    telemetryService,
  ) {
    final Map<String, Object?> superOptions = <String, Object?>{'resetMenu': menuId};
    if (options2 != null) {
      superOptions.addAll(options2 ?? const <String, Object?>{});
    }
    _base = hintsWidgetCreateToolBarBase(container, superOptions, <Object?>[
      menuService,
      contextKeyService,
      contextMenuService,
      keybindingService,
      commandService,
      telemetryService,
    ]);
    register(toDisposable(() => _call(_base, 'dispose', const <Object?>[])));

    menu = _call(menuService, 'createMenu', <Object?>[
      menuId,
      contextKeyService,
      <String, Object?>{'emitEventsForSubmenuChanges': true},
    ]);
    register(_asDisposable(menu));

    additionalActions = <Object?>[];
    prependedPrimaryActions = <Object?>[];
    additionalPrimaryActions = <Object?>[];

    register(_asDisposable(_call(menu, 'onDidChange', <Object?>[
      () => updateToolbar(),
    ])));
    updateToolbar();
  }

  late final dynamic _base;
  late final dynamic menu;
  late List<Object?> additionalActions;
  late List<Object?> prependedPrimaryActions;
  late List<Object?> additionalPrimaryActions;

  final Object container;
  final Object menuId;
  final Map<String, Object?>? options2;
  final dynamic menuService;
  final dynamic contextKeyService;

  /// 1:1: `private updateToolbar(): void`.
  void updateToolbar() {
    final Object? menuOptions =
        _get(options2, 'menuOptions') as Object?;
    final Object? toolbarOptions = _get(options2, 'toolbarOptions');
    final HintsActionBarActions actions = hintsWidgetGetActionBarActions(
      _call(menu, 'getActions', <Object?>[menuOptions]) as Object,
      _get(toolbarOptions, 'primaryGroup') as bool Function(String)?,
      _get(toolbarOptions, 'shouldInlineSubmenu') as bool?,
      _get(toolbarOptions, 'useSeparatorsInPrimaryActions') as bool?,
    );

    final List<Object?> primary = actions.primary;
    final List<Object?> secondary = actions.secondary;
    secondary.addAll(additionalActions);
    primary.insertAll(0, prependedPrimaryActions);
    primary.addAll(additionalPrimaryActions);
    _call(_base, 'setActions', <Object?>[primary, secondary]);
  }

  /// 1:1: `WorkbenchToolBar.onDidChangeDropdownVisibility` (forwarded).
  IDisposable onDidChangeDropdownVisibility(void Function(Object e) handler) {
    return _asDisposable(_call(
      _base,
      'onDidChangeDropdownVisibility',
      <Object?>[handler],
    ));
  }

  /// 1:1: `setPrependedPrimaryActions(actions: IAction[]): void`.
  void setPrependedPrimaryActions(List<Object?> actions) {
    hintsWidgetToolbarSetterHook('setPrependedPrimaryActions', actions);
    if (equals<Object?>(
        prependedPrimaryActions, actions, (Object? a, Object? b) => identical(a, b))) {
      return;
    }
    prependedPrimaryActions = actions;
    updateToolbar();
  }

  /// 1:1: `setAdditionalPrimaryActions(actions: IAction[]): void`.
  void setAdditionalPrimaryActions(List<Object?> actions) {
    hintsWidgetToolbarSetterHook('setAdditionalPrimaryActions', actions);
    if (equals<Object?>(
        additionalPrimaryActions, actions, (Object? a, Object? b) => identical(a, b))) {
      return;
    }
    additionalPrimaryActions = actions;
    updateToolbar();
  }

  /// 1:1: `setAdditionalSecondaryActions(actions: IAction[]): void`.
  void setAdditionalSecondaryActions(List<Object?> actions) {
    hintsWidgetToolbarSetterHook('setAdditionalSecondaryActions', actions);
    if (equals<Object?>(
        additionalActions, actions, (Object? a, Object? b) => identical(a, b))) {
      return;
    }
    additionalActions = actions;
    updateToolbar();
  }
}
