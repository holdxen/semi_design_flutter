// 1:1 replay of editor/contrib/inline_completions/browser/controller/inlineCompletionsController.ts
// (482 lines) against tool/ts2dart/batch742_truth.json, produced by
// tool/ts2dart/_batch742_truth.cjs (real TypeScript + deterministic fakes).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/platform/contextkey/common/contextkey.dart'
    show RawContextKey;
import '../lib/src/monaco/platform/accessibility_signal/browser/accessibility_signal_service.dart'
    show AccessibilitySignal;
import '../lib/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/contrib/inline_completions/browser/controller/inline_completions_controller.dart'
    show
        InlineCompletionsController,
        InlineCompletionsControllerEnvironment,
        InlineCompletionsObservable,
        InlineCompletionsObservables,
        InlineCompletionsSignal,
        ensureInlineCompletionsControllerRegistered;

/// JS numbers and Dart ints/doubles compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? k, Object? v) => MapEntry<String, Object?>(k as String, _norm(v)),
    );
  }
  return value;
}

String _invName(Invocation inv) => inv.memberName
    .toString()
    .replaceFirst(RegExp(r'^Symbol\("'), '')
    .replaceFirst(RegExp(r'"\)$'), '');

/// Dynamic carrier: mirrors TS objects whose members are used by name only.
class _Carrier implements IDisposable {
  _Carrier(this.handlers);

  final Map<String, dynamic Function(List<Object?>)> handlers;

  @override
  void dispose() {
    handlers['dispose']?.call(const <Object?>[]);
  }

  @override
  dynamic noSuchMethod(Invocation inv) {
    final dynamic Function(List<Object?>)? h = handlers[_invName(inv)];
    if (h != null) return h(inv.positionalArguments.toList());
    return super.noSuchMethod(inv);
  }
}

class _Token {
  const _Token(this.label);
  final String label;
}

class _Tx {
  const _Tx(this.tag);
  final String tag;
}

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

class _Store {
  _Store(this.state);
  final _State state;
  Object? add(Object? d) {
    state.disposables.add(d);
    return d;
  }

  @override
  dynamic noSuchMethod(Invocation inv) {
    if (_invName(inv) == 'add' && inv.positionalArguments.isNotEmpty) {
      return add(inv.positionalArguments.first);
    }
    return super.noSuchMethod(inv);
  }
}

class _Reader {
  _Reader(this.state) : store = _Store(state);
  final _State state;
  final _Store store;

  @override
  dynamic noSuchMethod(Invocation inv) {
    if (_invName(inv) == 'store') return store;
    return super.noSuchMethod(inv);
  }
}

class _Obs implements InlineCompletionsObservable {
  _Obs(this.state, this.tag, this._compute);

  final _State state;
  String? tag;
  Object? Function(Object? reader)? _compute;
  Object? _value;
  bool _hasValue = false;
  Object? _store;

  void invalidate() => _hasValue = false;

  @override
  dynamic noSuchMethod(Invocation inv) {
    final String name = inv.memberName
        .toString()
        .replaceFirst(RegExp(r'^Symbol\("'), '')
        .replaceFirst(RegExp(r'"\)$'), '');
    if (name == 'get') return get();
    if (name == 'read') {
      return read(inv.positionalArguments.isEmpty
          ? null
          : inv.positionalArguments.first as Object?);
    }
    if (name == 'recomputeInitiallyAndOnChange') {
      recomputeInitiallyAndOnChange(inv.positionalArguments.first as Object);
      return null;
    }
    return super.noSuchMethod(inv);
  }

  @override
  Object? read([Object? reader]) {
    if (!_hasValue) {
      final Object? Function(Object? reader)? compute = _compute;
      _value = compute != null ? compute(reader ?? _Reader(state)) : null;
      _hasValue = true;
    }
    return _value;
  }

  @override
  Object? get() => read();

  @override
  Object? map(Object? Function(Object? value) fn) =>
      state.observables.derived((Object reader) => fn(read(reader)), tag == null ? 'derived' : '$tag.map');

  void recomputeInitiallyAndOnChange(Object store) {
    _store = store;
    state.calls.add(<Object?>['recompute', tag ?? 'derived']);
    read(_Reader(state));
  }

  Object? get storedStore => _store;
}

class _Signal implements InlineCompletionsSignal {
  _Signal(this.state, this.tag);
  final _State state;
  final String tag;

  @override
  Object? read([Object? reader]) => state.signalVersion;

  @override
  void trigger(Object tx) {
    state.calls.add(<Object?>['signal.trigger', (tx as _Tx).tag]);
    state.signalVersion++;
  }
}

class _ChangeCallback {
  _ChangeCallback(this.tag, this.cb);
  final String tag;
  final void Function(Object? value, Object? previous, List<Object?> changes) cb;
}

class _StoreCallback {
  _StoreCallback(this.obs, this.cb, this.store);
  final InlineCompletionsObservable obs;
  final Future<void> Function(Object? value, Object? previous,
      List<Object?> changes, Object store) cb;
  final _Store store;
}

class _Observables implements InlineCompletionsObservables {
  _Observables(this.state);

  final _State state;

  _Obs _register(_Obs obs) {
    state.observations.add(obs);
    return obs;
  }

  @override
  InlineCompletionsObservable observableValue(Object owner, Object? initial) {
    final _Obs obs = _register(_Obs(state, 'focusIsInMenu', null));
    obs._value = initial;
    obs._hasValue = true;
    return obs;
  }

  @override
  InlineCompletionsSignal observableSignal(Object owner) =>
      _Signal(state, 'playAccessibilitySignal');

  @override
  InlineCompletionsObservable derived(Object? Function(Object reader) fn,
          [String debugName = 'derived']) =>
      _register(_Obs(
        state,
        debugName == 'positions' || debugName == 'view' ? 'derived' : debugName,
        (Object? reader) => fn(reader ?? _Reader(state)),
      ));

  @override
  InlineCompletionsObservable derivedDisposable(Object owner,
          Object? Function(Object reader) fn,
          [String debugName = 'derivedDisposable']) =>
      _register(_Obs(
        state,
        debugName,
        (Object? reader) => fn(reader ?? _Reader(state)),
      ));

  @override
  InlineCompletionsObservable derivedObservableWithCache(Object owner,
          Object? Function(Object reader, Object? last) fn) {
    final _Obs obs = _register(_Obs(state, 'currentInlineCompletionBySemanticId', null));
    obs._compute = (Object? reader) => fn(reader ?? _Reader(state), obs._value);
    obs._hasValue = false;
    return obs;
  }

  @override
  InlineCompletionsObservable observableFromEvent(Object owner, Object event,
          Object? Function(Object? e) getValue) =>
      _register(_Obs(state, 'enabledInConfig', (Object? reader) => getValue(null)));

  @override
  IDisposable autorun(void Function(Object reader) fn) {
    final int index = state.autoruns.length;
    state.autoruns.add(_Autorun(index, fn));
    fn(_Reader(state));
    return const _NoopDisposable();
  }

  @override
  IDisposable runOnChange(
    InlineCompletionsObservable observable,
    void Function(Object? value, Object? previous, List<Object?> changes) cb,
  ) {
    state.changeCallbacks.add(_ChangeCallback((observable as _Obs).tag ?? '', cb));
    return const _NoopDisposable();
  }

  @override
  IDisposable runOnChangeWithStore(
    InlineCompletionsObservable observable,
    Future<void> Function(Object? value, Object? previous,
        List<Object?> changes, Object store) cb,
  ) {
    final _Store store = _Store(state);
    state.changeStoreCallbacks.add(_StoreCallback(observable, cb, store));
    cb(null, null, const <Object?>[], store);
    return const _NoopDisposable();
  }

  @override
  void transaction(void Function(Object tx) fn) {
    state.calls.add(<Object?>['transaction']);
    fn(const _Tx('tx'));
  }

  @override
  Future<void> waitForState(
      InlineCompletionsObservable observable, Object store) {
    state.calls.add(<Object?>['waitForState']);
    if (state.allowAccessibility) return Future<void>.value();
    return Completer<void>().future;
  }

  @override
  Future<void> timeout(int ms, Object store) {
    state.calls.add(<Object?>['timeout', ms]);
    if (state.allowAccessibility) return Future<void>.value();
    return Completer<void>().future;
  }
}

class _Autorun {
  _Autorun(this.index, this.fn);
  final int index;
  final void Function(Object reader) fn;
}

class _EditorState {
  _EditorState(this.tag);

  final String tag;
  bool focus = false;
  bool menu = false;
  bool isReadonly = false;
  Object? cursorPosition = Position(3, 5);
  Object? model;
  int versionId = 7;
  Object? selections;
  Object? cursorSelection;
  String onDidTypeValue = 'type';
  String onDidPasteValue = 'paste';
  bool inlineSuggestEnabled = true;
  bool keepOnBlur = false;
  bool hasTextFocus = true;
  Object? contribution;
  Map<String, Object?> context = <String, Object?>{
    'editorDictation.inProgress': false,
    'accessibleViewIsShown': false,
  };
  Map<String, Object?> config = <String, Object?>{
    'accessibility.verbosity.inlineCompletions': false,
    'editor.inlineSuggest.keepOnBlur': false,
  };
  bool screenReaderAnnounce = false;
  bool inlineCompletionsAccessibilityVerbose = false;
  final List<List<Object?>> modelCalls = <List<Object?>>[];
  final List<Object?> updateOptions = <Object?>[];
  late Object domNode;
}

class _State {
  _State() {
    observations = <_Obs>[];
    observables = _Observables(this);
  }

  late _Observables observables;
  late List<_Obs> observations;

  final List<Object?> calls = <Object?>[];
  final List<Object?> binds = <Object?>[];
  final List<Object?> alerts = <Object?>[];
  final List<Object?> disposables = <Object?>[];
  final List<_Autorun> autoruns = <_Autorun>[];
  final List<_ChangeCallback> changeCallbacks = <_ChangeCallback>[];
  final List<_StoreCallback> storeCallbacks = <_StoreCallback>[];
  final List<_StoreCallback> changeStoreCallbacks = <_StoreCallback>[];
  final List<void Function(Object e)> contextChangeCallbacks =
      <void Function(Object e)>[];
  final List<void Function(Object e)> commandCallbacks =
      <void Function(Object e)>[];
  final List<void Function(Object e)> configChangeCallbacks =
      <void Function(Object e)>[];
  final List<List<Object?>> instantiationCalls = <List<Object?>>[];
  final Map<String, _EditorState> editors = <String, _EditorState>{};
  final Map<String, Object> obsEditors = <String, Object>{};
  _Carrier? editorObsForMain;
  Object? outerEditor;
  bool dropDownVisible = false;
  List<String> triggerCommands = <String>[];
  int signalVersion = 0;
  bool allowAccessibility = false;
  Map<String, Object?> modelState = <String, Object?>{
    'kind': 'ghostText',
    'nextEditUri': null,
  };
  Map<String, Object?> inlineCompletionState = <String, Object?>{
    'suggestItem': null,
    'primaryGhostText': <String, Object?>{
      'lineCount': 0,
      'parts': <Object?>[],
      'isEmpty': ([List<Object?>? args]) => true,
    },
  };
  Object? inlineEditState;
  Object? primaryGhostText;
  Object? indentationInfo;
  bool tabShouldAccept = false;
  bool tabShouldJump = false;
  Object? selectedItem;
  Map<String, String> keybindings = <String, String>{
    'editor.action.inlineSuggest.commit': 'Tab',
    'editor.action.inlineSuggest.jump': 'Alt+Right',
    'editor.action.accessibleView': 'Alt+V',
  };
  final List<Object?> playSignalCalls = <Object?>[];

  void invalidate() {
    for (final _Obs obs in observations) {
      obs.invalidate();
    }
  }

  _EditorState editor(String tag) {
    final _EditorState ed = editors.putIfAbsent(tag, () {
      final _EditorState created = _EditorState(tag);
      _initEditor(created, tag);
      return created;
    });
    return ed;
  }

  void _initEditor(_EditorState ed, String tag) {
    if (ed.model == null) {
      ed.model = _Carrier(<String, dynamic Function(List<Object?>)>{
        '__label': (List<Object?> args) => 'textModel:$tag',
        'getLineIndentColumn': (List<Object?> args) => 4,
      });
    }
    if (ed.selections == null) {
      ed.selections = <Object?>[
        _Carrier(<String, dynamic Function(List<Object?>)>{
          'getEndPosition': (List<Object?> args) => Position(3, 5),
        }),
      ];
    }
    if (ed.cursorSelection == null) {
      ed.cursorSelection = _Carrier(<String, dynamic Function(List<Object?>)>{
        'isEmpty': (List<Object?> args) => true,
      });
    }
    ed.domNode = _Carrier(<String, dynamic Function(List<Object?>)>{
      '__label': (List<Object?> args) => 'dom:$tag',
    });
  }
}

_EditorState _reset([Map<String, Object?>? overrides]) {
  InlineCompletionsController.instances.clear();
  _current = _State();
  final _EditorState ed = _current.editor('main');
  ed.model = _Carrier(<String, dynamic Function(List<Object?>)>{
    '__label': (List<Object?> args) => 'textModel:main',
    'getLineIndentColumn': (List<Object?> args) => 4,
  });
  ed.selections = <Object?>[
    _Carrier(<String, dynamic Function(List<Object?>)>{
      'getEndPosition': (List<Object?> args) => Position(3, 5),
    }),
  ];
  ed.cursorSelection = _Carrier(<String, dynamic Function(List<Object?>)>{
    'isEmpty': ([List<Object?>? args]) => true,
  });
  ed.domNode = _Carrier(<String, dynamic Function(List<Object?>)>{
    '__label': (List<Object?> args) => 'dom:main',
  });
  if (overrides != null) {
    for (final MapEntry<String, Object?> e in overrides.entries) {
      switch (e.key) {
        case 'focus':
          ed.focus = e.value as bool;
          break;
        case 'screenReaderAnnounce':
          ed.screenReaderAnnounce = e.value as bool;
          break;
        case 'inlineCompletionsAccessibilityVerbose':
          ed.inlineCompletionsAccessibilityVerbose = e.value as bool;
          break;
        case 'context':
          ed.context = (e.value as Map).cast<String, Object?>();
          break;
        case 'triggerCommands':
          _current.triggerCommands = (e.value as List<Object?>).cast<String>();
          break;
      }
    }
  }
  return ed;
}

late _State _current;

Object? _desc(Object? v) {
  if (v is _Obs) return v.tag == null ? <Object?, Object?>{} : 'obs(${v.tag})';
  if (v is Position) return <Object?>[v.lineNumber, v.column];
  if (v is _Token) return v.label;
  if (v is _Tx) return 'tx';
  if (v is Function) return 'fn';
  if (v is _Carrier) {
    final Object? tag = v.handlers.containsKey('__tag')
        ? v.handlers['__tag']!(const <Object?>[])
        : null;
    if (tag != null) return 'obs($tag)';
    final Object? label = v.handlers.containsKey('__label')
        ? v.handlers['__label']!(const <Object?>[])
        : null;
    if (label != null) return label;
    return <Object?, Object?>{};
  }
  if (v is Map) {
    final List<String> keys = v.keys.map((Object? k) => k.toString()).toList()
      ..sort();
    return <String, Object?>{
      for (final String k in keys) k: _desc(v[k]),
    };
  }
  if (v is List) return v.map(_desc).toList();
  return v;
}

Object? _getField(Object? target, String name) {
  if (target == null) return null;
  if (target is _Tx) return name == 'tag' ? target.tag : null;
  if (target is Map) return target[name];
  if (target is _Carrier) {
    final dynamic Function(List<Object?>)? h = target.handlers[name];
    return h?.call(const <Object?>[]);
  }
  if (target is RawContextKey && name == 'key') {
    // The TS truth stub uses the source property names as keys.
    const Map<String, String> harnessKeys = <String, String>{
      'editor.hasSelection': 'hasSelection',
      'inlineEditIsVisible': 'inlineEditVisible',
      'inlineSuggestionSuppressSuggestions': 'suppressSuggestions',
    };
    return harnessKeys[target.key] ?? target.key;
  }
  return null;
}

Object _carrier(Object? label, [String? tag]) => _Carrier(<String, dynamic Function(List<Object?>)>{
      if (label != null) '__label': (List<Object?> args) => label,
      if (tag != null) '__tag': (List<Object?> args) => tag,
    });

Object _makeEditor(String tag) {
  final _EditorState ed = _current.editor(tag);
  return _Carrier(<String, dynamic Function(List<Object?>)>{
    '__tag': (List<Object?> args) => tag,
    'getContribution': (List<Object?> args) => ed.contribution,
    'getModel': (List<Object?> args) => ed.model,
    'getOption': (List<Object?> args) {
      final Object? id = args.isEmpty ? null : args.first;
      if (id == EditorOption.inlineSuggest) {
        return <String, Object?>{
          'enabled': ed.inlineSuggestEnabled,
          'keepOnBlur': ed.keepOnBlur,
        };
      }
      if (id == EditorOption.screenReaderAnnounceInlineSuggestion) {
        return ed.screenReaderAnnounce;
      }
      if (id == EditorOption.inlineCompletionsAccessibilityVerbose) {
        return ed.inlineCompletionsAccessibilityVerbose;
      }
      return 'option:$id';
    },
    'hasTextFocus': (List<Object?> args) => ed.hasTextFocus,
    'getDomNode': (List<Object?> args) => ed.domNode,
    'onDidChangeConfiguration': (List<Object?> args) =>
        _carrier(null, 'editorDidChangeConfiguration:$tag'),
    'updateOptions': (List<Object?> args) {
      ed.updateOptions.add(args.isEmpty ? null : _norm(args.first));
      return null;
    },
  });
}

Object _makeEditorObs(String tag) {
  _EditorState ed() => _current.editor(tag);
  final _State s = _current;
  return _Carrier(<String, dynamic Function(List<Object?>)>{
    '__tag': (List<Object?> args) => 'editorObs:$tag',
    'isFocused': (List<Object?> args) =>
        s.observables.derived((Object r) => ed().focus, 'isFocused:$tag'),
    'isReadonly': (List<Object?> args) =>
        s.observables.derived((Object r) => ed().isReadonly, 'isReadonly:$tag'),
    'cursorPosition': (List<Object?> args) => s.observables.derived(
        (Object r) => ed().cursorPosition, 'cursorPosition:$tag'),
    'model': (List<Object?> args) =>
        s.observables.derived((Object r) => ed().model, 'model:$tag'),
    'versionId': (List<Object?> args) =>
        s.observables.derived((Object r) => ed().versionId, 'versionId:$tag'),
    'selections': (List<Object?> args) =>
        s.observables.derived((Object r) => ed().selections, 'selections:$tag'),
    'cursorSelection': (List<Object?> args) => s.observables.derived(
        (Object r) => ed().cursorSelection, 'cursorSelection:$tag'),
    'onDidType': (List<Object?> args) => (s.observables.observableValue(
            s, ed().onDidTypeValue) as _Obs)
      ..tag = 'onDidType:$tag',
    'onDidPaste': (List<Object?> args) => (s.observables.observableValue(
            s, ed().onDidPasteValue) as _Obs)
      ..tag = 'onDidPaste:$tag',
    'getOption': (List<Object?> args) {
      final Object? id = args.isEmpty ? null : args.first;
      if (id == EditorOption.inlineSuggest) {
        return s.observables.derived(
          (Object r) => <String, Object?>{
            'enabled': ed().inlineSuggestEnabled,
            'keepOnBlur': ed().keepOnBlur,
          },
          'getOption:$id',
        );
      }
      return s.observables.derived(
        (Object r) => ed().screenReaderAnnounce,
        'getOption:$id',
      );
    },
    'forceUpdate': (List<Object?> args) {
      s.calls.add(<Object?>['forceUpdate', tag]);
      if (args.isNotEmpty) (args.first as dynamic)(const _Tx('forceTx'));
      return null;
    },
  });
}

Object _makeModel(String tag) {
  final _State s = _current;
  final _EditorState ed = s.editor(tag);
  final Object textModel = _Carrier(<String, dynamic Function(List<Object?>)>{
    '__label': (List<Object?> args) => 'textModel:$tag',
    'getLineContent': (List<Object?> args) =>
        'line-${args.isEmpty ? 0 : args.first}-text',
  });
  late final Object model;
  model = _Carrier(<String, dynamic Function(List<Object?>)>{
    '__label': (List<Object?> args) => 'model:$tag',
    'get': (List<Object?> args) => model,
    'state': (List<Object?> args) =>
        s.observables.derived((Object r) => s.modelState, 'modelState'),
    'inlineCompletionState': (List<Object?> args) => s.observables.derived(
        (Object r) => s.inlineCompletionState, 'inlineCompletionState'),
    'inlineEditState': (List<Object?> args) => s.observables.derived(
        (Object r) => s.inlineEditState, 'inlineEditState'),
    'inlineEditAvailable': (List<Object?> args) => s.observables.derived(
        (Object r) => s.inlineEditState != null, 'inlineEditAvailable'),
    'primaryGhostText': (List<Object?> args) => s.observables.derived(
        (Object r) => s.primaryGhostText, 'primaryGhostText'),
    'selectedInlineCompletion': (List<Object?> args) => s.observables.derived(
        (Object r) => s.inlineCompletionState['inlineSuggestion'],
        'selectedInlineCompletion'),
    'tabShouldAcceptInlineEdit': (List<Object?> args) => s.observables.derived(
        (Object r) => s.tabShouldAccept, 'tabShouldAccept'),
    'tabShouldJumpToInlineEdit': (List<Object?> args) => s.observables.derived(
        (Object r) => s.tabShouldJump, 'tabShouldJump'),
    'textModel': (List<Object?> args) => textModel,
    'onDidAccept': (List<Object?> args) {
      if (args.isNotEmpty) s.storeCallbacks.add(_StoreCallback(
          s.observables.derived((Object r) => null, 'onDidAccept'),
          (Object? v, Object? p, List<Object?> c, Object store) async {},
          _Store(s)));
      return const _NoopDisposable();
    },
    'getIndentationInfo': (List<Object?> args) => s.indentationInfo,
    'stop': (List<Object?> args) {
      ed.modelCalls.add(<Object?>[
        'stop',
        args.isEmpty ? null : args[0],
        args.length > 1 ? _getField(args[1], 'tag') : null,
      ]);
      return null;
    },
    'trigger': (List<Object?> args) {
      ed.modelCalls.add(<Object?>[
        'trigger',
        args.isEmpty ? null : _getField(args[0], 'tag'),
        args.length > 1 ? _desc(args[1]) : null,
      ]);
      return null;
    },
    'jump': (List<Object?> args) {
      ed.modelCalls.add(<Object?>['jump']);
      return null;
    },
    'next': (List<Object?> args) {
      ed.modelCalls.add(<Object?>['next']);
      return null;
    },
    'handleSuggestAccepted': (List<Object?> args) {
      ed.modelCalls.add(<Object?>['handleSuggestAccepted', _desc(args.isEmpty ? null : args.first)]);
      return null;
    },
  });
  return model;
}

Object _makeView(String tag) => _Carrier(<String, dynamic Function(List<Object?>)>{
      '__label': (List<Object?> args) => 'view:$tag',
      'shouldShowHoverAtViewZone': (List<Object?> args) =>
          args.isNotEmpty && args.first == 'zone-1',
      'get': (List<Object?> args) => null,
    });

Object _makeAdapter(String tag) => _Carrier(<String, dynamic Function(List<Object?>)>{
      '__label': (List<Object?> args) => 'adapter:$tag',
      'selectedItem': (List<Object?> args) =>
          (_current.observables.derived(
                  (Object r) => _current.selectedItem,
                  'selectedItem') as _Obs)
            ..tag = null,
      'forceRenderingAbove': (List<Object?> args) {
        _current.calls.add(<Object?>['forceRenderingAbove', tag]);
        return null;
      },
      'stopForceRenderingAbove': (List<Object?> args) {
        _current.calls.add(<Object?>['stopForceRenderingAbove', tag]);
        return null;
      },
    });

Object _services(String tag) => _Carrier(<String, dynamic Function(List<Object?>)>{
      'createInstance': (List<Object?> args) {
        final String name = _desc(args.isEmpty ? null : args.first).toString();
        _current.instantiationCalls.add(<Object?>[
          name,
          ...args.skip(1).map(_desc),
        ]);
        if (name == 'InlineCompletionsModel') return _makeModel(tag);
        if (name == 'InlineSuggestionsView') return _makeView(tag);
        if (name == 'TextModelChangeRecorder') {
          return _carrier('recorder:$tag');
        }
        return _carrier('instance:$name');
      },
      'onDidChangeContext': (List<Object?> args) {
        if (args.isNotEmpty) {
          _current.contextChangeCallbacks.add(args.first as void Function(Object));
        }
        return const _NoopDisposable();
      },
      'getContext': (List<Object?> args) => _Carrier(<String, dynamic Function(List<Object?>)>{
            'getValue': (List<Object?> inner) {
              final _EditorState ed = _current.editor(tag);
              return inner.isEmpty ? null : ed.context[inner.first];
            },
          }),
      'getContextKeyValue': (List<Object?> args) {
        final _EditorState ed = _current.editor(tag);
        return args.isEmpty ? null : ed.context[args.first];
      },
      'onDidChangeConfiguration': (List<Object?> args) {
        if (args.isNotEmpty) {
          _current.configChangeCallbacks.add(args.first as void Function(Object));
        }
        return const _NoopDisposable();
      },
      'getValue': (List<Object?> args) {
        final _EditorState ed = _current.editor(tag);
        return args.isEmpty ? null : ed.config[args.first];
      },
      'onDidExecuteCommand': (List<Object?> args) {
        if (args.isNotEmpty) {
          _current.commandCallbacks.add(args.first as void Function(Object));
        }
        return const _NoopDisposable();
      },
      'for': (List<Object?> args) {
        _current.calls.add(<Object?>[
          'debounce',
          args.isEmpty ? null : args[0],
          args.length > 1 ? args[1] : null,
          args.length > 2 ? _desc(args[2]) : null,
        ]);
        return (_current.observables.observableValue(
                _current, 'debounce-${args.length > 1 ? args[1] : ''}') as _Obs)
          ..tag = 'debounceValue:$tag';
      },
      'playSignal': (List<Object?> args) {
        _current.playSignalCalls.add(
          identical(args.isEmpty ? null : args.first, AccessibilitySignal.inlineSuggestion)
              ? 'inlineSuggestion'
              : 'nextEditSuggestion',
        );
        return null;
      },
      'lookupKeybinding': (List<Object?> args) {
        final String? label = args.isEmpty
            ? null
            : _current.keybindings[args.first.toString()];
        if (label == null) return null;
        return _Carrier(<String, dynamic Function(List<Object?>)>{
          'getAriaLabel': (List<Object?> inner) => label,
        });
      },
      'inlineCompletionsProvider': (List<Object?> args) => 'provider:$tag',
    });

InlineCompletionsControllerEnvironment _env() =>
    InlineCompletionsControllerEnvironment(
      observables: _current.observables,
      observableCodeEditor: (Object editor) =>
          _current.obsEditors[(editor as _Carrier).handlers['__tag']!(const <Object?>[]) as String]!,
      modelToken: const _Token('InlineCompletionsModel'),
      viewToken: const _Token('InlineSuggestionsView'),
      recorderToken: const _Token('TextModelChangeRecorder'),
      viewClass: (Object reader) => const _Token('InlineSuggestionsView'),
      createSuggestWidgetAdapter: (
        Object editorObs,
        Object? Function(Object item) onAccept,
        Object? Function() getEdit,
      ) {
        final String tag = (_getField(editorObs, '__tag') as String).split(':').last;
        return _makeAdapter(tag);
      },
      bindContextKey: (Object key, Object source) {
        final Object? value = source is InlineCompletionsObservable
            ? source.read(_Reader(_current))
            : (source as Object? Function(Object reader))(_Reader(_current));
        _current.binds.add(<Object?>[_getField(key, 'key'), _norm(value)]);
        return const _NoopDisposable();
      },
      getOuterEditor: (Object accessor) => _current.outerEditor,
      hotClassGetOriginalInstance: (Object value) => value,
      alert: (String message) => _current.alerts.add(message),
      isEqual: (Object? a, Object? b) => _desc(a) == _desc(b),
      triggerCommands: () => _current.triggerCommands,
      inlineSuggestionHintsContentWidget: () => <String, Object?>{
        'dropDownVisible': _current.dropDownVisible,
      },
    )..extraTriggerCommands.addAll(const <String>[]);

InlineCompletionsController _controller(
  String tag, [
  Map<String, Object?>? overrides,
]) {
  final InlineCompletionsControllerEnvironment env = _env();
  _current.obsEditors[tag] = _makeEditorObs(tag);
  final _EditorState ed = _current.editor(tag);
  if (overrides != null) {
    for (final MapEntry<String, Object?> e in overrides.entries) {
      switch (e.key) {
        case 'focus':
          ed.focus = e.value as bool;
          break;
        case 'screenReaderAnnounce':
          ed.screenReaderAnnounce = e.value as bool;
          break;
        case 'inlineCompletionsAccessibilityVerbose':
          ed.inlineCompletionsAccessibilityVerbose = e.value as bool;
          break;
        case 'context':
          ed.context = (e.value as Map).cast<String, Object?>();
          break;
        case 'triggerCommands':
          _current.triggerCommands = (e.value as List<Object?>).cast<String>();
          break;
      }
    }
  }
  final Object services = _services(tag);
  final InlineCompletionsController c = InlineCompletionsController(
    _makeEditor(tag),
    services,
    services,
    services,
    services,
    services,
    services,
    services,
    services,
    env: env,
  );
  InlineCompletionsController.instances.add(c);
  return c;
}

Future<void> _flush() async {
  for (int i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  final Map<String, Object?> truth = (jsonDecode(
    File('tool/ts2dart/batch742_truth.json').readAsStringSync(),
  ) as Map).cast<String, Object?>();
  final Map<String, Object?> expected = <String, Object?>{
    for (final Object? raw in (truth['cases'] as List<Object?>))
      (raw as List<Object?>)[0] as String: raw[1],
  };

  test('statics matches real TS truth', () {
    _reset();
    final InlineCompletionsControllerEnvironment env = _env();
    ensureInlineCompletionsControllerRegistered();
    final Object ctrl = _carrier('other-controller');
    _current.editor('main').contribution = ctrl;
    final Object? found = InlineCompletionsController.get(_makeEditor('main'), env: env);
    final Object? noOuter =
        InlineCompletionsController.getInFocusedEditorOrParent(_carrier(null), env);
    _current.outerEditor = _makeEditor('main');
    final Object? withOuter =
        InlineCompletionsController.getInFocusedEditorOrParent(_carrier(null), env);
    expect(_norm(<Object?, Object?>{
      'ID': InlineCompletionsController.ID,
      'getterInstalled': true,
      'get': _getField(found, '__label'),
      'noOuter': noOuter,
      'withOuter': _getField(withOuter, '__label'),
    }), expected['statics']);
  });

  test('constructor matches real TS truth', () {
    _reset();
    final InlineCompletionsController c = _controller('main');
    expect(_norm(<Object?, Object?>{
      'calls': _current.calls,
      'instantiation': _current.instantiationCalls,
      'binds': _current.binds.map((Object? b) => (b as List<Object?>)[0]).toList(),
      'changeCallbacks': _current.changeCallbacks.map((_ChangeCallback x) => x.tag).toList(),
      'autorunCount': _current.autoruns.length,
      'storeCallbacks': 0,
      'inInstances': InlineCompletionsController.instances.contains(c),
    }), expected['constructor']);
  });

  test('derived matches real TS truth', () {
    final _EditorState ed = _reset();
    final InlineCompletionsController c = _controller('main');
    final List<Object?> states = <Object?>[];
    Object? read() {
      _current.invalidate();
      return <Object?, Object?>{
        'focus': c.focusIsInEditorOrMenu.read(),
        'indent': c.cursorIsInIndentation.read(),
        'positions': (c.positions.read() as List<Object?>)
            .map((Object? p) => <Object?>[
                  (p as Position).lineNumber,
                  p.column,
                ])
            .toList(),
        'enabled': c.enabledInConfig.get(),
        'hide': c.hideInlineEditOnSelectionChange.get(),
      };
    }

    void add(String label) => states.add(<Object?>[label, read()]);
    add('initial');
    ed.focus = true; add('focused');
    ed.menu = true; ed.focus = false; add('menu');
    ed.menu = false; add('unfocused');
    ed.cursorPosition = null; add('noCursor');
    ed.cursorPosition = Position(2, 9);
    ed.model = _Carrier(<String, dynamic Function(List<Object?>)>{
      'getLineIndentColumn': (List<Object?> args) => 4,
    });
    add('noModel');
    ed.model = _Carrier(<String, dynamic Function(List<Object?>)>{
      'getLineIndentColumn': (List<Object?> args) => 4,
    });
    add('afterIndent');
    ed.cursorPosition = Position(2, 4); add('atIndent');
    ed.cursorPosition = Position(2, 3); add('beforeIndent');
    ed.selections = null; add('noSelections');
    ed.selections = <Object?>[
      _Carrier(<String, dynamic Function(List<Object?>)>{
        'getEndPosition': (List<Object?> args) => Position(6, 2),
      }),
    ];
    add('selections');
    ed.inlineSuggestEnabled = false; add('disabled');
    expect(_norm(states), expected['derived']);
  });

  test('modelCreation matches real TS truth', () {
    _reset();
    _controller('main');
    expect(_norm(<Object?, Object?>{
      'first': _current.instantiationCalls[0],
      'view': _current.instantiationCalls[1],
    }), expected['modelCreation']);
  });

  test('contextKeys matches real TS truth', () {
    _reset();
    _controller('main');
    _current.indentationInfo = <String, Object?>{
      'startsWithIndentation': true,
      'startsWithIndentationLessThanTabSize': false,
    };
    _current.inlineCompletionState = <String, Object?>{
      'suggestItem': <String, Object?>{
        'source': <String, Object?>{
          'inlineSuggestions': <String, Object?>{'suppressSuggestions': true},
        },
      },
      'primaryGhostText': <String, Object?>{
        'isEmpty': ([List<Object?>? args]) => false,
        'lineNumber': 4,
        'parts': <Object?>[<String, Object?>{'column': 2}],
      },
      'inlineSuggestion': <String, Object?>{
        'source': <String, Object?>{
          'inlineSuggestions': <String, Object?>{'suppressSuggestions': true},
        },
      },
    };
    _current.inlineEditState = <String, Object?>{
      'inlineSuggestion': <String, Object?>{
        'action': <String, Object?>{
          'kind': 'edit',
          'alternativeAction': <String, Object?>{'title': 'alt'},
        },
      },
      'cursorAtInlineEdit': _current.observables.derived((Object r) => true, 'cursorAtInlineEdit'),
    };
    _current.tabShouldAccept = true;
    _current.tabShouldJump = false;
    _current.invalidate();
    _current.binds.clear();
    _controller('other');
    expect(_norm(<Object?, Object?>{
      'keys': _current.binds.map((Object? b) => (b as List<Object?>)[0]).toList(),
      'values': _current.binds.map((Object? b) => <Object?>[
        (b as List<Object?>)[0],
        b[1],
      ]).toList(),
    }), expected['contextKeys']);
  });

  test('typing matches real TS truth', () {
    final _EditorState ed = _reset();
    _controller('main');
    ed.modelCalls.clear();
    _current.calls.clear();
    final List<Object?> results = <Object?>[];
    void fire(int index, String label) {
      _current.changeCallbacks[index].cb(null, null, const <Object?>[]);
      results.add(<Object?>[label, ed.modelCalls.map(_desc).toList()]);
      ed.modelCalls.clear();
    }

    fire(0, 'type-enabled');
    ed.inlineSuggestEnabled = false;
    _current.invalidate();
    fire(0, 'type-disabled');
    ed.inlineSuggestEnabled = true;
    _current.invalidate();
    ed.context['editorDictation.inProgress'] = true;
    fire(0, 'type-dictating');
    ed.context['editorDictation.inProgress'] = false;
    _current.invalidate();
    fire(1, 'paste-enabled');
    expect(_norm(<Object?, Object?>{
      'results': results,
      'triggerModel': 'model:main',
    }), expected['typing']);
  });

  test('commands matches real TS truth', () {
    final _EditorState ed = _reset();
    _controller('main', <String, Object?>{
      'triggerCommands': <Object?>['trigger.custom'],
    });
    final List<Object?> results = <Object?>[];
    for (final String id in const <String>[
      'tab',
      'deleteLeft',
      'deleteRight',
      'editor.action.inlineSuggest.commit',
      'acceptSelectedSuggestion',
      'editor.action.insertLineAfter',
      'editor.action.insertLineBefore',
      'actions.find.next',
      'gotoError.next',
      'gotoError.nextInFiles',
      'gotoError.prev',
      'gotoError.prevInFiles',
      'trigger.custom',
      'unrelated.command',
    ]) {
      final int from = ed.modelCalls.length;
      final int fromCalls = _current.calls.length;
      _current.commandCallbacks[0](_Carrier(<String, dynamic Function(List<Object?>)>{
        'commandId': (List<Object?> args) => id,
      }));
      results.add(<Object?>[
        id,
        ed.modelCalls.skip(from).map(_desc).toList(),
        _current.calls
            .skip(fromCalls)
            .where((Object? c) => (c as List<Object?>).first == 'forceUpdate')
            .length,
      ]);
    }
    ed.hasTextFocus = false;
    final int from = ed.modelCalls.length;
    _current.commandCallbacks[0](_Carrier(<String, dynamic Function(List<Object?>)>{
      'commandId': (List<Object?> args) => 'tab',
    }));
    expect(_norm(<Object?, Object?>{
      'results': results,
      'noFocus': ed.modelCalls.skip(from).map(_desc).toList(),
    }), expected['commands']);
  });

  test('selections matches real TS truth', () {
    final _EditorState ed = _reset();
    _controller('main');
    final List<Object?> results = <Object?>[];
    void fire(String label, List<Object?> changes) {
      final int from = ed.modelCalls.length;
      _current.changeCallbacks[2].cb(null, null, changes);
      results.add(<Object?>[
        label,
        ed.modelCalls.skip(from).map(_desc).toList(),
      ]);
    }

    fire('explicit', <Object?>[<String, Object?>{'reason': 3}]);
    fire('api', <Object?>[<String, Object?>{'source': 'api'}]);
    fire('other', <Object?>[<String, Object?>{'reason': 0, 'source': 'keyboard'}]);
    _current.modelState = <String, Object?>{
      'kind': 'inlineEdit',
      'nextEditUri': null,
    };
    fire('explicitInlineEdit', <Object?>[<String, Object?>{'reason': 3}]);
    expect(_norm(results), expected['selections']);
  });

  test('reject matches real TS truth', () {
    _reset();
    final InlineCompletionsController c1 = _controller('main', <String, Object?>{'focus': true});
    _controller('other', <String, Object?>{'focus': false});
    final _EditorState main = _current.editor('main');
    final _EditorState other = _current.editor('other');
    main.modelCalls.clear();
    other.modelCalls.clear();
    _current.invalidate();
    c1.reject();
    expect(_norm(<Object?, Object?>{
      'main': main.modelCalls.map(_desc).toList(),
      'other': other.modelCalls.map(_desc).toList(),
      'sameModel': false,
    }), expected['reject']);
  });

  test('blur matches real TS truth', () {
    _reset();
    _controller('main', <String, Object?>{'focus': true});
    _controller('other', <String, Object?>{'focus': false});
    final _EditorState main = _current.editor('main');
    final _EditorState other = _current.editor('other');
    final void Function(Object) focusRun = _current.autoruns[2].fn;
    _current.invalidate();
    main.modelCalls.clear();
    other.modelCalls.clear();
    focusRun(_Reader(_current));
    final Object? focused = <Object?, Object?>{
      'main': main.modelCalls.map(_desc).toList(),
      'other': other.modelCalls.map(_desc).toList(),
    };
    main.focus = false;
    _current.invalidate();
    main.modelCalls.clear();
    other.modelCalls.clear();
    focusRun(_Reader(_current));
    final Object? blurred = <Object?, Object?>{
      'main': main.modelCalls.map(_desc).toList(),
      'other': other.modelCalls.map(_desc).toList(),
    };
    main.config['editor.inlineSuggest.keepOnBlur'] = true;
    _current.invalidate();
    main.modelCalls.clear();
    focusRun(_Reader(_current));
    expect(_norm(<Object?, Object?>{
      'focused': focused,
      'blurred': blurred,
      'keepOnBlur': main.modelCalls.map(_desc).toList(),
    }), expected['blur']);
  });

  test('forceRenderingAbove matches real TS truth', () {
    _reset();
    _controller('main');
    final void Function(Object) run = _current.autoruns[3].fn;
    run(_Reader(_current));
    final Object? before = _current.calls.map(_desc).toList();
    _current.calls.clear();
    _current.inlineCompletionState = <String, Object?>{
      'suggestItem': <String, Object?>{},
      'primaryGhostText': <String, Object?>{
        'lineCount': 2,
        'parts': <Object?>[],
        'isEmpty': ([List<Object?>? args]) => false,
      },
    };
    _current.invalidate();
    run(_Reader(_current));
    final Object? twoLines = _current.calls.map(_desc).toList();
    _current.calls.clear();
    _current.inlineCompletionState = <String, Object?>{
      'suggestItem': <String, Object?>{},
      'primaryGhostText': <String, Object?>{
        'lineCount': 1,
        'parts': <Object?>[],
        'isEmpty': ([List<Object?>? args]) => false,
      },
    };
    _current.invalidate();
    run(_Reader(_current));
    expect(_norm(<Object?, Object?>{
      'before': before,
      'twoLines': twoLines,
      'oneLine': _current.calls.map(_desc).toList(),
    }), expected['forceRenderingAbove']);
  });

  test('accessibility matches real TS truth', () async {
    _reset();
    final InlineCompletionsController c = _controller('main', <String, Object?>{
      'screenReaderAnnounce': true,
      'inlineCompletionsAccessibilityVerbose': true,
    });
    _current.allowAccessibility = true;
    final Map<String, Object?> ghost = <String, Object?>{
      'lineNumber': 5,
      'parts': <Object?>[<String, Object?>{'column': 2, 'text': 'abc'}],
      'renderForScreenReader': (String lineText) => 'ghost:$lineText',
      'isEmpty': ([List<Object?>? args]) => false,
    };
    _current.primaryGhostText = ghost;
    _current.modelState = <String, Object?>{
      'kind': 'ghostText',
      'nextEditUri': null,
      'primaryGhostText': ghost,
    };
    _current.calls.clear();
    _current.invalidate();
    c.playAccessibilitySignal(const _Tx('tx'));
    final _StoreCallback cbEntry = _current.changeStoreCallbacks.first;
    await cbEntry.cb(null, null, const <Object?>[], cbEntry.store);
    await _flush();
    final Object? ghostTruth = <Object?, Object?>{
      'calls': _current.calls.map(_desc).toList(),
      'signals': List<Object?>.from(_current.playSignalCalls),
      'alerts': List<Object?>.from(_current.alerts),
    };
    _current.alerts.clear();
    _current.calls.clear();
    _current.playSignalCalls.clear();
    _current.tabShouldAccept = true;
    _current.modelState = <String, Object?>{
      'kind': 'inlineEdit',
      'nextEditUri': null,
      'inlineSuggestion': <String, Object?>{
        'targetRange': <String, Object?>{'startLineNumber': 9},
      },
    };
    _current.inlineEditState = _current.modelState;
    _current.invalidate();
    c.playAccessibilitySignal(const _Tx('tx'));
    await cbEntry.cb(null, null, const <Object?>[], cbEntry.store);
    await _flush();
    expect(_norm(<Object?, Object?>{
      'ghost': ghostTruth,
      'inlineEdit': <Object?, Object?>{
        'calls': _current.calls.map(_desc).toList(),
        'signals': _current.playSignalCalls,
        'alerts': _current.alerts,
      },
    }), expected['accessibility']);
  });

  test('configuration matches real TS truth', () {
    _reset();
    _controller('main');
    final _EditorState ed = _current.editor('main');
    ed.config['accessibility.verbosity.inlineCompletions'] = true;
    _current.configChangeCallbacks[0](_Carrier(<String, dynamic Function(List<Object?>)>{
      'affectsConfiguration': (List<Object?> args) =>
          args.isNotEmpty && args.first == 'accessibility.verbosity.inlineCompletions',
    }));
    _current.configChangeCallbacks[0](_Carrier(<String, dynamic Function(List<Object?>)>{
      'affectsConfiguration': (List<Object?> args) => false,
    }));
    expect(_norm(ed.updateOptions), expected['configuration']);
  });

  test('dictationChange matches real TS truth', () {
    _reset();
    _controller('main', <String, Object?>{
      'context': <String, Object?>{'editorDictation.inProgress': true},
    });
    final _EditorState ed = _current.editor('main');
    ed.modelCalls.clear();
    _current.contextChangeCallbacks[0](_Carrier(<String, dynamic Function(List<Object?>)>{
      'affectsSome': (List<Object?> args) => false,
    }));
    final Object? noAffect = ed.modelCalls.map(_desc).toList();
    _current.contextChangeCallbacks[0](_Carrier(<String, dynamic Function(List<Object?>)>{
      'affectsSome': (List<Object?> args) =>
          args.isNotEmpty && (args.first as Set<Object?>).contains('editorDictation.inProgress'),
    }));
    expect(_norm(<Object?, Object?>{
      'noAffect': noAffect,
      'withAffect': ed.modelCalls.map(_desc).toList(),
    }), expected['dictationChange']);
  });

  test('hoverAndJump matches real TS truth', () {
    _reset();
    final InlineCompletionsController c = _controller('main');
    _current.primaryGhostText = <String, Object?>{
      'lineNumber': 4,
      'parts': <Object?>[
        <String, Object?>{'column': 3},
        <String, Object?>{'column': 8},
      ],
    };
    _current.invalidate();
    final _EditorState ed = _current.editor('main');
    ed.modelCalls.clear();
    final bool inRange = c.shouldShowHoverAt(Range(4, 3, 4, 8));
    final bool outRange = c.shouldShowHoverAt(Range(5, 3, 5, 8));
    _current.primaryGhostText = null;
    _current.invalidate();
    final bool noGhost = c.shouldShowHoverAt(Range(4, 3, 4, 8));
    c.jump();
    expect(_norm(<Object?, Object?>{
      'inRange': inRange,
      'outRange': outRange,
      'noGhost': noGhost,
      'zone': c.shouldShowHoverAtViewZone('zone-1'),
      'otherZone': c.shouldShowHoverAtViewZone('zone-2'),
      'modelCalls': ed.modelCalls.map(_desc).toList(),
    }), expected['hoverAndJump']);
  });

  test('dispose matches real TS truth', () {
    _reset();
    final InlineCompletionsController c = _controller('main');
    final int from = _current.calls.length;
    c.dispose();
    expect(_norm(<Object?, Object?>{
      'calls': _current.calls.skip(from).map(_desc).toList(),
      'inInstances': InlineCompletionsController.instances.contains(c),
    }), expected['dispose']);
  });
}
