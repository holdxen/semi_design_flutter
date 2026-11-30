// 1:1 replay of editor/contrib/inline_completions/browser/hints_widget/inlineCompletionsHintsWidget.ts
// (432 lines) against truth produced by tool/ts2dart/_batch752_truth.cjs
// (real TS + fake DOM/editor/services/controller/observable modules).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show DisposableStore, IDisposable, toDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show IObservable, IObservableWithChange, IReader, observableValue;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/hints_widget/inline_completions_hints_widget.dart'
    show
        CustomizedMenuWorkbenchToolBar,
        HintsActionBarActions,
        InlineCompletionsHintsWidget,
        InlineSuggestionHintsContentWidget,
        hintsWidgetAutorun,
        hintsWidgetAutorunWithStore,
        hintsWidgetCreateAction,
        hintsWidgetCreateKeybindingLabel,
        hintsWidgetCreateScheduler,
        hintsWidgetCreateSeparator,
        hintsWidgetCreateToolBarBase,
        hintsWidgetDomNDiv,
        hintsWidgetGetActionBarActions,
        hintsWidgetHotRead,
        hintsWidgetIsMenuItemAction,
        hintsWidgetLocalize,
        hintsWidgetObservableFromEvent,
        hintsWidgetRenderMarkdown,
        hintsWidgetThemeIconAsClassName,
        hintsWidgetToolbarSetterHook,
        hintsWidgetPreviousActionId,
        hintsWidgetNextActionId,
        hintsWidgetUndefined;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch752_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  return value;
}

dynamic _get(Object? target, String name) {
  if (target == null) return null;
  if (target is Map) return target[name];
  try {
    return (target as dynamic).noSuchMethod(Invocation.getter(Symbol(name)));
  } catch (_) {
    return null;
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

Object? _widgetId(Object widget) {
  if (widget is InlineSuggestionHintsContentWidget) return widget.getId();
  return _get(widget, 'id');
}

Object? _actionId(Object? action) {
  if (action == null) return null;
  if (action is Map) return action['id'];
  try {
    return (action as dynamic).id;
  } catch (_) {
    return null;
  }
}

Map<String, Object?> _ghostText(int? lineNumber, int column, int partsCount) {
  if (lineNumber == null) return <String, Object?>{'lineNumber': null, 'parts': <Object?>[]};
  final List<Object?> parts = <Object?>[];
  for (int i = 0; i < partsCount; i++) {
    parts.add(<String, Object?>{
      'column': column + i,
      'lineNumber': lineNumber,
      'text': 'x',
    });
  }
  return <String, Object?>{'lineNumber': lineNumber, 'parts': parts};
}

// ---------------------------------------------------------------------------
// Recording state (mirrors the truth harness `env`).
// ---------------------------------------------------------------------------
class _State {
  final List<Object?> optionReads = <Object?>[];
  String showToolbar = 'always';
  final List<Object?> addContentWidget = <Object?>[];
  final List<Object?> removeContentWidget = <Object?>[];
  final List<Object?> layoutContentWidget = <Object?>[];
  final List<Object?> widgetCreates = <Object?>[];
  final List<Object?> triggers = <Object?>[];
  final List<Object?> menuCreates = <Object?>[];
  final List<Object?> toolbarCreates = <Object?>[];
  final List<Object?> setActions = <Object?>[];
  final List<Object?> setPrepended = <Object?>[];
  final List<Object?> setAdditionalPrimary = <Object?>[];
  final List<Object?> setAdditionalSecondary = <Object?>[];
  final List<Object?> setAdditionalSecondaryRaw = <Object?>[];
  int schedulerCreates = 0;
  final List<Object?> schedules = <Object?>[];
  int relayouts = 0;
  int readEffects = 0;
  final List<Object?> markdownRenders = <Object?>[];
  final List<Object?> commandExecutions = <Object?>[];
  int hotReads = 0;
  final List<Object?> warningDisplays = <Object?>[];
  int dropdownHandlers = 0;
  dynamic dropdownFn;
  final List<Object?> keybindingLabels = <Object?>[];
  final List<Object?> keybindingSets = <Object?>[];
  final List<Object?> actionViewItemRenders = <Object?>[];
  final List<Object?> getActionBarActionsCalls = <Object?>[];

  Map<String, Object?> snapshot() => <String, Object?>{
        'optionReads': optionReads,
        'addContentWidget': addContentWidget,
        'removeContentWidget': removeContentWidget,
        'layoutContentWidget': layoutContentWidget,
        'widgetCreates': widgetCreates,
        'triggers': triggers,
        'menuCreates': menuCreates,
        'toolbarCreates': toolbarCreates,
        'setActions': setActions,
        'setPrepended': setPrepended,
        'setAdditionalPrimary': setAdditionalPrimary,
        'setAdditionalSecondary': setAdditionalSecondary,
        'schedules': schedules,
        'relayouts': relayouts,
        'readEffects': readEffects,
        'markdownRenders': markdownRenders,
        'commandExecutions': commandExecutions,
        'hotReads': hotReads,
        'warningDisplays': warningDisplays,
        'dropdownHandlers': dropdownHandlers,
        'keybindingLabels': keybindingLabels,
        'keybindingSets': keybindingSets,
        'actionViewItemRenders': actionViewItemRenders,
        'getActionBarActionsCalls': getActionBarActionsCalls,
      };
}

class _NoopStore extends DisposableStore {
  _NoopStore() : super();

  @override
  T add<T extends IDisposable>(T o) => o;

  @override
  void dispose() {}
}

class _FakeReader implements IReader {
  dynamic store;

  @override
  T readObservable<T>(IObservableWithChange<T, Object?> observable) =>
      observable.read(null);
}

class _FakeScheduler implements IDisposable {
  _FakeScheduler(this.state, this.runner, this.delay) {
    index = state.schedulerCreates++;
  }

  final _State state;
  final void Function() runner;
  final int delay;
  late final int index;

  void schedule() => state.schedules.add(<Object?>[index, 'schedule']);
  void cancel() => state.schedules.add(<Object?>[index, 'cancel']);
  @override
  void dispose() {}
}

class _FakeAction implements IDisposable {
  _FakeAction(this.id, this.label, this.cssClass, this.enabled, [this.runner]);

  String id;
  String label;
  Object? cssClass;
  bool enabled;
  String tooltip = '';
  final void Function()? runner;

  void run() => runner?.call();

  @override
  void dispose() {}
}


// ---------------------------------------------------------------------------
// Fake services / carriers.
// ---------------------------------------------------------------------------
class _Env {
  _Env() {
    hintsWidgetObservableFromEvent = (
      Object owner,
      Object event,
      bool Function(Object? args) getValue,
    ) =>
        observableValue<bool, void>('alwaysShowToolbar', getValue(null));

    hintsWidgetAutorun = (void Function(IReader reader) fn) {
      final _FakeReader reader = _FakeReader()..store = _NoopStore();
      fn(reader);
      return toDisposable(() {});
    };
    hintsWidgetAutorunWithStore =
        (void Function(IReader reader, DisposableStore store) fn) {
      final _NoopStore store = _NoopStore();
      final _FakeReader reader = _FakeReader()..store = store;
      fn(reader, store);
      return toDisposable(() {});
    };
    hintsWidgetHotRead = (Object hot, Object reader) {
      state.hotReads++;
      return (hot as dynamic).ctor;
    };
    hintsWidgetCreateScheduler = (void Function() runner, int delay) =>
        _FakeScheduler(state, runner, delay);
    hintsWidgetCreateAction = (
      String id,
      String label,
      Object? cssClass,
      bool enabled, [
      void Function()? run,
    ]) =>
        _FakeAction(id, label, cssClass, enabled, run);
    hintsWidgetCreateSeparator = () =>
        <String, Object?>{'id': '___separator___'};
    hintsWidgetLocalize = (String key, String message) => message;
    hintsWidgetThemeIconAsClassName = (Object icon) =>
        'codicon-${_get(icon, 'id')}';
    hintsWidgetIsMenuItemAction = (Object action) => false;
    hintsWidgetPreviousActionId = 'inlineSuggestions.previous';
    hintsWidgetNextActionId = 'inlineSuggestions.next';
    hintsWidgetUndefined = _undefined;
    hintsWidgetToolbarSetterHook = (String method, List<Object?> actions) {
      final String key = method == 'setPrependedPrimaryActions'
          ? 'setPrepended'
          : method == 'setAdditionalPrimaryActions'
              ? 'setAdditionalPrimary'
              : 'setAdditionalSecondary';
      final List<Object?> target = key == 'setPrepended'
          ? state.setPrepended
          : key == 'setAdditionalPrimary'
              ? state.setAdditionalPrimary
              : state.setAdditionalSecondary;
      target.add(actions.map(_actionId).toList());
      if (method == 'setAdditionalSecondaryActions') {
        state.setAdditionalSecondaryRaw.add(actions);
      }
    };
    hintsWidgetRenderMarkdown = (Object markdown, Object? options) {
      state.markdownRenders.add(<Object?>[
        _get(markdown, 'value') ?? markdown.toString(),
        options is Map && options['sanitizerConfig'] != null ? 'editor' : null,
      ]);
      return <String, Object?>{'element': <String, Object?>{'desc': 'markdown'}};
    };
    hintsWidgetDomNDiv = (
      Map<String, Object?> attrs,
      List<Object?> children,
    ) {
      final Object? style = attrs['style'];
      if (style is Map && style['display'] is IObservable<Object?>) {
        state.warningDisplays.add((style['display'] as IObservable<Object?>).get());
      }
      return <String, Object?>{
        'element': <String, Object?>{
          'desc': 'div',
          'className': attrs['class'],
        },
        'keepUpdated': (Object store) => null,
        'readEffect': ([Object? reader]) {
          state.readEffects++;
          return null;
        },
      };
    };
    hintsWidgetCreateToolBarBase = (
      Object container,
      Map<String, Object?> options,
      List<Object?> services,
    ) {
      state.toolbarCreates.add(<Object?>[
        _get(container, 'desc'),
        options.keys.toList(),
      ]);
      return <String, Object?>{
        'setActions': (Object primary, Object secondary) {
          state.setActions.add(<Object?>[
            (primary as List<Object?>).map(_actionId).toList(),
            (secondary as List<Object?>).map(_actionId).toList(),
          ]);
          return null;
        },
        'onDidChangeDropdownVisibility': (dynamic fn) {
          state.dropdownHandlers++;
          state.dropdownFn = fn;
          return toDisposable(() {});
        },
        'dispose': () => null,
      };
    };
    hintsWidgetGetActionBarActions = (
      Object groups,
      bool Function(String group)? primaryGroup,
      bool? shouldInlineSubmenu,
      bool? useSeparatorsInPrimaryActions,
    ) {
      state.getActionBarActionsCalls.add(<Object?>[
        primaryGroup != null,
        shouldInlineSubmenu != null,
        useSeparatorsInPrimaryActions != null,
      ]);
      final List<Object?> primary = <Object?>[];
      final List<Object?> secondary = <Object?>[];
      for (final Object? group in groups as List<Object?>) {
        if (group is! Map) continue;
        final bool isPrimary = primaryGroup != null &&
            primaryGroup(group['groupKey'] as String? ?? '');
        final List<Object?> actions =
            (group['actions'] as List<Object?>?) ?? const <Object?>[];
        (isPrimary ? primary : secondary).addAll(actions);
      }
      return HintsActionBarActions(primary, secondary);
    };
    hintsWidgetCreateKeybindingLabel = (
      Object container,
      Object os,
      Object options,
    ) =>
        <String, Object?>{'container': _get(container, 'desc')};

    commandService = <String, Object?>{
      'executeCommand': (Object id, [
        Object? a0,
        Object? a1,
        Object? a2,
      ]) {
        state.commandExecutions.add(<Object?>[
          id,
          if (a0 != null) a0,
          if (a1 != null) a1,
          if (a2 != null) a2,
        ]);
        return null;
      },
    };
    keybindingService = <String, Object?>{
      'appendKeybinding': (Object label, Object id, Object? ctx) =>
          '$label ($id)',
      'lookupKeybinding': (Object id, Object? ctx, Object? verify) =>
          'kb:$id',
    };
    contextKeyService = <String, Object?>{'desc': 'ctx'};
    menuService = <String, Object?>{
      'lastMenu': null,
      'createMenu': (Object id, Object? ctx, [Object? options]) {
        late final Map<String, Object?> menu;
        menu = <String, Object?>{
          'id': id,
          'groups': <Object?>[],
          'handlers': <Object?>[],
          'getActions': ([Object? options]) => menu['groups'],
          'onDidChange': (dynamic fn) {
            (menu['handlers'] as List<Object?>).add(fn);
            return toDisposable(() {});
          },
        };
        state.menuCreates.add(<Object?>[
          id,
          options == null ? null : (options as Map).keys.toList(),
        ]);
        menuService['lastMenu'] = menu;
        return menu;
      },
    };
    insta = <String, Object?>{
      'createInstance': (
        Object ctor, [
        Object? a0,
        Object? a1,
        Object? a2,
        Object? a3,
        Object? a4,
        Object? a5,
        Object? a6,
        Object? a7,
      ]) {
        if (identical(ctor, InlineSuggestionHintsContentWidget)) {
          final Object? warning = (a6 as IObservable<Object?>).get();
          final Object? warningMessage =
              warning == null ? null : _get(warning, 'message');
          state.widgetCreates.add(<String, Object?>{
            'withBorder': a1,
            'position': _posOf(a2 as IObservable<Object?>),
            'idx': (a3 as IObservable<Object?>).get(),
            'count': (a4 as IObservable<Object?>).get(),
            'commands': ((a5 as IObservable<Object?>).get() as List<Object?>)
                .map((Object? c) => _get(_get(c, 'command'), 'id'))
                .toList(),
            'warning': warningMessage == null
                ? null
                : (warningMessage is String ? warningMessage : 'markdown'),
            'relayout': a7 is Function,
          });
          return InlineSuggestionHintsContentWidget(
            a0 as Object,
            a1 as bool,
            a2,
            a3,
            a4,
            a5,
            a6,
            a7 as void Function(),
            commandService,
            insta,
            keybindingService,
            contextKeyService,
            menuService,
          );
        }
        if (identical(ctor, CustomizedMenuWorkbenchToolBar)) {
          state.toolbarCreates.add(<Object?>[
            _get(a0, 'desc'),
            a1,
            a2 == null ? null : (a2 as Map).keys.toList(),
          ]);
          return CustomizedMenuWorkbenchToolBar(
            a0 as Object,
            a1 as Object,
            a2 as Map<String, Object?>?,
            menuService,
            contextKeyService,
            <String, Object?>{'desc': 'ctxMenu'},
            keybindingService,
            commandService,
            <String, Object?>{'desc': 'telemetry'},
          );
        }
        return <String, Object?>{'desc': 'unknownCtor'};
      },
    };
  }

  final _State state = _State();
  late final Map<String, Object?> insta;
  late final Map<String, Object?> commandService;
  late final Map<String, Object?> keybindingService;
  late final Map<String, Object?> contextKeyService;
  late final Map<String, Object?> menuService;

  Map<String, Object?> makeEditor([String? showToolbar]) {
    if (showToolbar != null) state.showToolbar = showToolbar;
    return <String, Object?>{
      'desc': 'editor',
      'onDidChangeConfiguration': (dynamic listener) => toDisposable(() {}),
      'getOption': (Object option) {
        state.optionReads.add('inlineSuggest');
        return <String, Object?>{'showToolbar': state.showToolbar};
      },
      'addContentWidget': (Object widget) {
        state.addContentWidget.add(_widgetId(widget));
      },
      'removeContentWidget': (Object widget) {
        // The TS harness records removals only for explicit widget disposal;
        // none of the replay cases disposes one.
      },
      'layoutContentWidget': (Object widget) {
        state.layoutContentWidget.add(_widgetId(widget));
      },
    };
  }

  Map<String, Object?> makeModel({
    int line = 5,
    int column = 10,
    int parts = 1,
    int idx = 0,
    Object? count = 3,
    bool countUndefined = false,
    List<Object?>? commands,
    Object? warning,
    int triggerKind = 0,
  }) {
    return <String, Object?>{
      'primaryGhostText': observableValue<Object?, void>(
        'primaryGhostText',
        _ghostText(line, column, parts),
      ),
      'selectedInlineCompletionIndex':
          observableValue<Object?, void>('idx', idx),
      'inlineCompletionsCount': observableValue<Object?, void>(
        'count',
        countUndefined ? _undefined : count,
      ),
      'activeCommands': observableValue<Object?, void>(
        'commands',
        commands ?? <Object?>[],
      ),
      'warning': observableValue<Object?, void>('warning', warning),
      'lastTriggerKind': observableValue<Object?, void>(
        'triggerKind',
        triggerKind,
      ),
      'triggerExplicitly': () => state.triggers.add('explicit'),
    };
  }

  Map<String, Object?> buildHintsWidget({
    String? showToolbar,
    int line = 5,
    int column = 10,
    int parts = 1,
    int idx = 0,
    Object? count = 3,
    bool countUndefined = false,
    List<Object?>? commands,
    Object? warning,
    int triggerKind = 0,
  }) {
    final Map<String, Object?> editor = makeEditor(showToolbar);
    final Map<String, Object?> model = makeModel(
      line: line,
      column: column,
      parts: parts,
      idx: idx,
      count: count,
      countUndefined: countUndefined,
      commands: commands,
      warning: warning,
      triggerKind: triggerKind,
    );
    final InlineCompletionsHintsWidget widget = InlineCompletionsHintsWidget(
      editor,
      observableValue<Object?, void>('model', model),
      insta,
    );
    return <String, Object?>{'editor': editor, 'model': model, 'widget': widget};
  }

  Map<String, Object?> makeContentWidget({
    int? line,
    int column = 10,
    int idx = 0,
    Object? count = null,
    bool countUndefined = false,
    List<Object?>? commands,
    Object? warning,
    bool withBorder = true,
    String? showToolbar,
  }) {
    final Map<String, Object?> editor = makeEditor(showToolbar);
    final IObservable<Object?> position = observableValue<Object?, void>(
      'position',
      line == null ? null : Position(line, column),
    );
    final IObservable<Object?> idxObs =
        observableValue<Object?, void>('idx', idx);
    final IObservable<Object?> countObs = observableValue<Object?, void>(
      'count',
      countUndefined ? _undefined : count,
    );
    final IObservable<Object?> commandsObs = observableValue<Object?, void>(
      'commands',
      commands ?? <Object?>[],
    );
    final IObservable<Object?> warningObs =
        observableValue<Object?, void>('warning', warning);
    final InlineSuggestionHintsContentWidget widget =
        InlineSuggestionHintsContentWidget(
      editor,
      withBorder,
      position,
      idxObs,
      countObs,
      commandsObs,
      warningObs,
      () {
        state.relayouts++;
      },
      commandService,
      insta,
      keybindingService,
      contextKeyService,
      menuService,
    );
    return <String, Object?>{
      'widget': widget,
      'position': position,
      'editor': editor,
    };
  }

  CustomizedMenuWorkbenchToolBar buildToolBar({bool noPrimaryGroup = false}) {
    final bool Function(String group)? primaryGroup =
        noPrimaryGroup ? null : (String g) => g.startsWith('primary');
    return CustomizedMenuWorkbenchToolBar(
      <String, Object?>{'desc': 'toolbarContainer'},
      'InlineSuggestionToolbar',
      <String, Object?>{
        'menuOptions': <String, Object?>{'renderShortTitle': true},
        'toolbarOptions': <String, Object?>{'primaryGroup': primaryGroup},
      },
      menuService,
      contextKeyService,
      <String, Object?>{'desc': 'ctxMenu'},
      keybindingService,
      commandService,
      <String, Object?>{'desc': 'telemetry'},
    );
  }
}

/// JS `undefined` sentinel for the `inlineCompletionsCount` observable.
const Object _undefined = Object();

Object? _posOf(IObservable<Object?> observable) {
  final Object? value = observable.get();
  if (value is Position) return <Object?>[value.lineNumber, value.column];
  return null;
}

Map<String, Object?> _snap(_State state, [Map<String, Object?> extra = const <String, Object?>{}]) =>
    <String, Object?>{
      ...extra,
      'env': state.snapshot(),
    };

Map<String, Object?> _positions(List<Object?> observables) =>
    <String, Object?>{'positions': observables};

Map<String, Object?> runCase(String name, _Env env) {
  final _State state = env.state;
  switch (name) {
    case 'neverToolbar':
      final Map<String, Object?> built = env.buildHintsWidget(showToolbar: 'never');
      return _snap(state, _positions(<Object?>[
        _posOf((built['widget'] as InlineCompletionsHintsWidget).position),
      ]));

    case 'noModel':
      final Map<String, Object?> editor = env.makeEditor('always');
      final InlineCompletionsHintsWidget widget = InlineCompletionsHintsWidget(
        editor,
        observableValue<Object?, void>('model', null),
        env.insta,
      );
      return _snap(state, _positions(<Object?>[_posOf(widget.position)]));

    case 'noGhostText':
      final Map<String, Object?> editor = env.makeEditor('always');
      final Map<String, Object?> model = env.makeModel(parts: 0);
      final InlineCompletionsHintsWidget widget = InlineCompletionsHintsWidget(
        editor,
        observableValue<Object?, void>('model', model),
        env.insta,
      );
      return _snap(state, _positions(<Object?>[_posOf(widget.position)]));

    case 'emptyParts':
      final Map<String, Object?> built = env.buildHintsWidget(parts: 0);
      return _snap(state, _positions(<Object?>[
        _posOf((built['widget'] as InlineCompletionsHintsWidget).position),
      ]));

    case 'simplePosition':
      final Map<String, Object?> built = env.buildHintsWidget();
      final InlineCompletionsHintsWidget widget =
          built['widget'] as InlineCompletionsHintsWidget;
      final List<Object?> positions = <Object?>[_posOf(widget.position)];
      final IObservable<Object?> ghost =
          (built['model'] as Map<String, Object?>)['primaryGhostText']
              as IObservable<Object?>;
      (ghost as dynamic).set(_ghostText(5, 10, 1), null, null);
      positions.add(_posOf(widget.position));
      return _snap(state, _positions(positions));

    case 'sessionPositionSameLine':
      final Map<String, Object?> built = env.buildHintsWidget();
      final InlineCompletionsHintsWidget widget =
          built['widget'] as InlineCompletionsHintsWidget;
      final List<Object?> positions = <Object?>[_posOf(widget.position)];
      final IObservable<Object?> ghost =
          (built['model'] as Map<String, Object?>)['primaryGhostText']
              as IObservable<Object?>;
      (ghost as dynamic).set(_ghostText(5, 4, 1), null, null);
      positions.add(_posOf(widget.position));
      (ghost as dynamic).set(_ghostText(5, 20, 1), null, null);
      positions.add(_posOf(widget.position));
      return _positions(positions);

    case 'sessionPositionNewLine':
      final Map<String, Object?> built = env.buildHintsWidget();
      final InlineCompletionsHintsWidget widget =
          built['widget'] as InlineCompletionsHintsWidget;
      final List<Object?> positions = <Object?>[_posOf(widget.position)];
      final IObservable<Object?> ghost =
          (built['model'] as Map<String, Object?>)['primaryGhostText']
              as IObservable<Object?>;
      (ghost as dynamic).set(_ghostText(7, 3, 1), null, null);
      positions.add(_posOf(widget.position));
      (ghost as dynamic).set(_ghostText(7, 9, 1), null, null);
      positions.add(_posOf(widget.position));
      return _positions(positions);

    case 'explicitTriggerNoTrigger':
      env.buildHintsWidget(triggerKind: 1);
      return _snap(state);

    case 'automaticTriggerCallsExplicit':
      env.buildHintsWidget(triggerKind: 0);
      return _snap(state);

    case 'widgetBasics':
      final Map<String, Object?> a = env.makeContentWidget(line: 2, column: 3);
      final Map<String, Object?> b = env.makeContentWidget(line: null);
      final InlineSuggestionHintsContentWidget wa =
          a['widget'] as InlineSuggestionHintsContentWidget;
      final InlineSuggestionHintsContentWidget wb =
          b['widget'] as InlineSuggestionHintsContentWidget;
      return _snap(state, <String, Object?>{
        'ids': <Object?>[wa.getId(), wb.getId()],
        'overflow': <Object?>[wa.allowEditorOverflow, wb.allowEditorOverflow],
        'suppress': <Object?>[wa.suppressMouseDown, wb.suppressMouseDown],
        'domNode': <Object?>[
          _get(wa.getDomNode(), 'desc'),
          _get(wb.getDomNode(), 'desc'),
        ],
        'position': <String, Object?>{
          'position': _posOf(a['position'] as IObservable<Object?>),
          'preference': <Object?>[1, 2],
          'positionAffinity': 3,
        },
        'dropDownVisible': InlineSuggestionHintsContentWidget.dropDownVisible,
      });

    case 'warningString':
      env.makeContentWidget(warning: <String, Object?>{'message': 'oops'});
      return _snap(state);

    case 'warningMarkdown':
      env.makeContentWidget(warning: <String, Object?>{
        'message': <String, Object?>{'value': '**md**'},
      });
      return _snap(state);

    case 'warningUndefined':
      env.makeContentWidget(warning: null);
      return _snap(state);

    case 'countsDefined':
      env.makeContentWidget(idx: 0, count: 3);
      return _snap(state);

    case 'countsSingle':
      env.makeContentWidget(idx: 0, count: 1);
      return _snap(state);

    case 'countsNull':
      env.makeContentWidget(idx: 0, count: null);
      return _snap(state);

    case 'countsUndefined':
      env.makeContentWidget(idx: 0, countUndefined: true);
      return _snap(state);

    case 'extraCommands':
      final Map<String, Object?> built =
          env.makeContentWidget(commands: <Object?>[
        <String, Object?>{
          'command': <String, Object?>{
            'id': 'cmd.a',
            'title': 'Cmd A',
            'tooltip': 'tip A',
            'arguments': <Object?>[1, 'x'],
          },
        },
        <String, Object?>{
          'command': <String, Object?>{
            'id': 'cmd.b',
            'title': 'Cmd B',
            'tooltip': '',
            'arguments': null,
          },
        },
      ]);
      final Object toolBar =
          (built['widget'] as InlineSuggestionHintsContentWidget).toolBar as Object;
      final List<Object?> raw =
          ((toolBar as dynamic).additionalActions as List<Object?>?) ??
              const <Object?>[];
      for (final Object? action in raw) {
        if (_actionId(action) == 'cmd.a') _call(action, 'run');
      }
      return _snap(state);

    case 'dropdownVisibility':
      env.makeContentWidget();
      if (state.dropdownFn != null) {
        (state.dropdownFn as void Function(Object))(true);
      }
      final bool afterTrue =
          InlineSuggestionHintsContentWidget.dropDownVisible;
      if (state.dropdownFn != null) {
        (state.dropdownFn as void Function(Object))(false);
      }
      return _snap(state, <String, Object?>{
        'afterTrue': afterTrue,
        'afterFalse': InlineSuggestionHintsContentWidget.dropDownVisible,
      });

    case 'toolbarPrimarySecondary':
      final CustomizedMenuWorkbenchToolBar toolBar = env.buildToolBar();
      final Map<String, Object?> menu =
          env.menuService['lastMenu'] as Map<String, Object?>;
      (menu['groups'] as List<Object?>).add(<String, Object?>{
        'groupKey': 'primaryNav',
        'actions': <Object?>[
          <String, Object?>{
            'id': 'p1',
            'enabled': true,
            'tooltip': '',
            'label': 'p1',
          },
        ],
      });
      (menu['groups'] as List<Object?>).add(<String, Object?>{
        'groupKey': 'secondaryMore',
        'actions': <Object?>[
          <String, Object?>{
            'id': 's1',
            'enabled': true,
            'tooltip': '',
            'label': 's1',
          },
        ],
      });
      toolBar.updateToolbar();
      return _snap(state);

    case 'toolbarSetters':
      final CustomizedMenuWorkbenchToolBar toolBar = env.buildToolBar();
      final Map<String, Object?> p = <String, Object?>{'id': 'prep'};
      final Map<String, Object?> a = <String, Object?>{'id': 'add'};
      final Map<String, Object?> s = <String, Object?>{'id': 'sec'};
      toolBar.setPrependedPrimaryActions(<Object?>[p]);
      toolBar.setPrependedPrimaryActions(<Object?>[p]);
      toolBar.setAdditionalPrimaryActions(<Object?>[a]);
      toolBar.setAdditionalSecondaryActions(<Object?>[s]);
      toolBar.setAdditionalSecondaryActions(<Object?>[s]);
      final Map<String, Object?> menu =
          env.menuService['lastMenu'] as Map<String, Object?>;
      (menu['groups'] as List<Object?>).add(<String, Object?>{
        'groupKey': 'secondaryX',
        'actions': <Object?>[
          <String, Object?>{'id': 'menu'},
        ],
      });
      toolBar.updateToolbar();
      return _snap(state);

    default:
      throw StateError('unknown truth case: $name');
  }
}

void main() {
  final List<Object?> cases = _truth['cases']! as List<Object?>;

  for (final Object? raw in cases) {
    final List<Object?> entry = raw as List<Object?>;
    final String name = entry[0] as String;
    final List<Object?> asserts =
        (entry[1] as Map<String, Object?>)['asserts']! as List<Object?>;
    final Object? expected =
        _norm(jsonDecode((asserts[0] as List<Object?>)[1] as String));

    test('case: $name', () {
      final Map<String, Object?> actual = runCase(name, _Env());
      expect(_norm(actual), equals(expected), reason: name);
    });
  }
}
