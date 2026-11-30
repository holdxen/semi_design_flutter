// 1:1 replay of editor/browser/widget/multi_diff_editor/multiDiffEditorWidget.ts
// (285 lines) against truth produced by tool/ts2dart/_batch758_truth.cjs
// (real TS + fake DOM / editor / view-model / services / observable modules).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/multi_diff_editor/multi_diff_editor_widget.dart'
    as target;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch758_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// Recursive normalization: every JSON number becomes a double so integer and
/// floating-point decodings of the same value compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is target.ObservableValue) return 'obs:${value.name}';
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  final String? marker = _marker(value);
  if (marker != null) return marker;
  return value;
}

String? _marker(Object? o) {
  if (o == null) return null;
  if (o is Map) {
    final Object? v = o['name'];
    return v is String ? v : null;
  }
  try {
    final Object? v = (o as dynamic).name;
    return v is String ? v : null;
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------------------
// Recorded fakes
// ---------------------------------------------------------------------------

class _Named {
  const _Named(this.name);

  final String name;
}

class _Obs {
  _Obs(this.name, this.value, this._s);

  final String name;
  final _State _s;
  dynamic value;

  dynamic get() => value;

  dynamic read([dynamic reader]) => value;

  void set(dynamic v, [dynamic tx]) {
    _s.sets.add(<Object?>[name, _norm(v), tx == null ? null : _norm(tx)]);
    value = v;
  }
}

class _Reader {
  dynamic store = const _Named('store');

  dynamic read(dynamic observable) => (observable as dynamic).get();
}

class _FakeDisposable implements IDisposable {
  @override
  void dispose() {}
}

class _FakeEditor {
  _FakeEditor(this._s, this.name);

  final _State _s;
  final String name;

  bool hasTextFocus() {
    final bool v = _s.focusMode == (name.endsWith(':original') ? 'original' : 'modified');
    _s.editorCalls.add(<Object?>[name, 'hasTextFocus', v]);
    return v;
  }

  void focus() {
    _s.editorCalls.add(<Object?>[name, 'focus']);
  }
}

class _FakeControl {
  _FakeControl(this._s, this.id);

  final _State _s;
  final String id;

  String get name => 'control:$id';

  _FakeEditor getOriginalEditor() => _FakeEditor(_s, 'editor:$id:original');

  _FakeEditor getModifiedEditor() => _FakeEditor(_s, 'editor:$id:modified');
}

class _FakeImpl implements IDisposable {
  _FakeImpl(this._s, this.ctorName) : id = 'impl${++_s.implCounter}' {
    activeControl = _Obs('activeControl:$id', null, _s)
      ..set(_FakeControl(_s, id), null);
    visibleDiffItems = _Obs('visibleDiffItems:$id', _s.visibleItems, _s);
    _s.impls.add(this);
  }

  final _State _s;
  final String ctorName;
  final String id;
  String get name => id;
  final List<Object?> calls = <Object?>[];
  late final _Obs activeControl;
  late final _Obs visibleDiffItems;
  Object get layoutDebugState => _Named('debug:$id');
  bool _disposed = false;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    calls.add(<Object?>['dispose']);
    _s.disposals.add(id);
  }

  Object get viewState => _Named(_s.viewState);

  Object getViewState() {
    calls.add(<Object?>['getViewState']);
    return viewState;
  }

  void setPreserveFocusOnLoad(bool value) {
    calls.add(<Object?>['setPreserveFocusOnLoad', value]);
  }

  void setViewState(Object? viewState, [dynamic tx]) {
    calls.add(<Object?>[
      'setViewState',
      _norm(viewState),
      tx == null ? null : _norm(tx),
    ]);
  }

  void clearPendingRestorationState() {
    calls.add(<Object?>['clearPendingRestorationState']);
  }

  bool focus() {
    calls.add(<Object?>['focus']);
    return _s.implFocusResult;
  }

  void reveal(Object? resource, [Object? options]) {
    calls.add(<Object?>['reveal', _norm(resource), _norm(options)]);
  }

  Object tryGetCodeEditor(Object? resource) {
    calls.add(<Object?>['tryGetCodeEditor', _norm(resource)]);
    return <String, Object?>{
      'diffEditor': _Named('diffEditor:$id'),
      'editor': _Named('codeEditor:$id'),
    };
  }

  Object getRootElement() {
    calls.add(<Object?>['getRootElement']);
    return _Named('root:$id');
  }

  Object getContextKeyService() {
    calls.add(<Object?>['getContextKeyService']);
    return _Named('ctxKey:$id');
  }

  Object getScopedInstantiationService() {
    calls.add(<Object?>['getScopedInstantiationService']);
    return _Named('scopedInst:$id');
  }

  void resetWidthBasedLayout() {
    calls.add(<Object?>['resetWidthBasedLayout']);
  }

  Object findDocumentDiffItem(Object? resource) {
    calls.add(<Object?>['findDocumentDiffItem', _norm(resource)]);
    return _Named('docDiff:$id');
  }

  void goToNextChange() {
    calls.add(<Object?>['goToNextChange']);
  }

  void goToPreviousChange() {
    calls.add(<Object?>['goToPreviousChange']);
  }
}

const Object _absent = Object();

class _Service {
  _Service(this._s);

  final _State _s;

  Object createInstance(
    Object ctor,
    Object? arg1, [
    Object? arg2 = _absent,
    Object? arg3 = _absent,
    Object? arg4 = _absent,
    Object? arg5 = _absent,
    Object? arg6 = _absent,
    Object? arg7 = _absent,
    Object? arg8 = _absent,
    Object? arg9 = _absent,
  ]) {
    final List<Object?> args = <Object?>[
      arg1,
      arg2,
      arg3,
      arg4,
      arg5,
      arg6,
      arg7,
      arg8,
      arg9,
    ];
    while (args.isNotEmpty && identical(args.last, _absent)) {
      args.removeLast();
    }
    final String name = _marker(ctor) ?? '';
    _s.creates.add(<Object?>[name, ...args.map(_norm)]);
    if (name == 'MultiDiffEditorViewModel') {
      return _Named('vm${++_s.vmCounter}');
    }
    return _FakeImpl(_s, name);
  }
}

class _Options {
  const _Options(this.variant);

  final String variant;
  final Object diffEditorOptions = const _Named('dopts');
}

class _PreserveOpts {
  const _PreserveOpts(this.preserveFocus, this.viewState);

  final bool? preserveFocus;
  final Object? viewState;
}

class _InlineOpts {
  const _InlineOpts(this.useInlineViewWhenSpaceIsLimited);

  final bool useInlineViewWhenSpaceIsLimited;
}

class _State {
  int implCounter = 0;
  int vmCounter = 0;
  final List<Object?> creates = <Object?>[];
  final List<Object?> hotReads = <Object?>[];
  final List<void Function(dynamic)> autoruns = <void Function(dynamic)>[];
  int transactions = 0;
  final List<Object?> sets = <Object?>[];
  final List<Object?> mutableSets = <Object?>[];
  int mutableClears = 0;
  final List<Object?> disposals = <Object?>[];
  final List<Object?> editorCalls = <Object?>[];
  final List<Object?> eventRegistrations = <Object?>[];
  final List<_FakeImpl> impls = <_FakeImpl>[];
  Object? implCtor;
  String? activeControl;
  List<Object?> visibleItems = <Object?>[];
  String viewState = 'vs0';
  String focusMode = 'none';
  bool implFocusResult = true;
}

void _installHooks(_State s) {
  target.Derived.resetCounter();
  target.observableSetHook = (String name, Object? value, Object? tx) {
    s.sets.add(<Object?>[name, _norm(value), tx == null ? null : _norm(tx)]);
  };
  target.transactionHook = (void Function(dynamic tx) fn) {
    s.transactions++;
    fn(const _Named('tx'));
  };
  target.mutableDisposableSetHook =
      (Object? value) => s.mutableSets.add(_norm(value));
  target.mutableDisposableClearHook = () => s.mutableClears++;
  target.mutableDisposableDisposeHook =
      () => s.disposals.add('mutableDisposable');
  target.autorunHook = (void Function(dynamic reader) fn) {
    s.autoruns.add(fn);
    fn(_Reader());
    return _FakeDisposable();
  };
  target.hotReloadableExportHook = (Object? value, dynamic reader) {
    s.hotReads.add(_norm(_marker(value)));
    if (_marker(value) == 'MultiDiffEditorWidgetImpl' && s.implCtor != null) {
      return s.implCtor;
    }
    return value;
  };
  target.eventFromObservableLightHook = (dynamic observable) {
    s.eventRegistrations.add(_norm((observable as dynamic).name as String));
    return (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
        _FakeDisposable();
  };
  target.variantConfigurationHook =
      (dynamic variant) => _Named('cfg:$variant');
}

target.MultiDiffEditorWidget _makeWidget(_State s, [String variant = 'cards']) {
  return target.MultiDiffEditorWidget(
    const _Named('element'),
    const _Named('factory'),
    _Options(variant),
    _Service(s),
  );
}

Map<String, Object?> _snapshot(_State s, target.MultiDiffEditorWidget w) {
  final dynamic apiImpl = w.widgetImpl.get();
  return <String, Object?>{
    'creates': s.creates,
    'hotReads': s.hotReads,
    'autoruns': s.autoruns.length,
    'transactions': s.transactions,
    'sets': s.sets,
    'mutable': <String, Object?>{
      'sets': s.mutableSets,
      'clears': s.mutableClears,
    },
    'disposals': s.disposals,
    'editorCalls': s.editorCalls,
    'eventRegistrations': s.eventRegistrations,
    'observables': <String, Object?>{
      'dimension': _norm(w.dimension.get()),
      'viewModel': _norm(w.viewModel.get()),
      'diffLayoutOptions': _norm(w.diffLayoutOptions.get()),
      'paddingBottomPx': _norm(w.paddingBottomPx.get()),
      'widgetImplValue': _norm(w.widgetImplValue.get()),
    },
    'impls': s.impls
        .map((_FakeImpl i) => <String, Object?>{
              'id': i.id,
              'ctorName': i.ctorName,
              'calls': i.calls,
              'activeControl': _norm(i.activeControl.get()),
              'visibleDiffItems': _norm(i.visibleDiffItems.get()),
            })
        .toList(),
    'widget': <String, Object?>{
      'variant': w.variant,
      'activeControl': _norm(w.getActiveControl()),
      'visibleDiffItems': _norm(w.visibleDiffItems.get()),
      'debugState': _norm((apiImpl as dynamic).layoutDebugState),
    },
  };
}

Map<String, Object?> _runCase(String name, _State s) {
  switch (name) {
    case 'constructorDefaults':
      return _snapshot(s, _makeWidget(s));

    case 'constructorNoCardsNonCompact':
      return _snapshot(s, _makeWidget(s, 'noCardsNonCompact'));

    case 'hotReloadReplacesImpl':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      s.implCtor = const _Named('ImplReloaded');
      s.autoruns[0](_Reader());
      return _snapshot(s, w);

    case 'hotReloadFocusOriginal':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      s.focusMode = 'original';
      w.setViewModel(
        const _Named('vmA'),
        const _PreserveOpts(null, _Named('vsRestore')),
      );
      s.implCtor = const _Named('ImplReloaded');
      s.autoruns[0](_Reader());
      return _snapshot(s, w);

    case 'hotReloadFocusModified':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      s.focusMode = 'modified';
      s.implCtor = const _Named('ImplReloaded');
      s.autoruns[0](_Reader());
      return _snapshot(s, w);

    case 'setVariantSame':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.setVariant('cards');
      return _snapshot(s, w);

    case 'setVariantDifferent':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.setVariant('noCards');
      return _snapshot(s, w);

    case 'reveal':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.reveal(const _Named('res1'), <String, Object?>{
        'range': const _Named('range1'),
        'highlight': true,
      });
      return _snapshot(s, w);

    case 'revealWithoutOptions':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.reveal(const _Named('res2'));
      return _snapshot(s, w);

    case 'createViewModel':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      final Object vm = w.createViewModel(const _Named('model1'));
      return <String, Object?>{
        ..._snapshot(s, w),
        'created': _norm(vm),
      };

    case 'setViewModelWithViewState':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.setViewModel(
        const _Named('vmA'),
        const _PreserveOpts(true, _Named('vsRestore')),
      );
      return _snapshot(s, w);

    case 'setViewModelWithoutViewState':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.setViewModel(const _Named('vmB'));
      return _snapshot(s, w);

    case 'setViewModelAfterDispose':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.dispose();
      w.setViewModel(const _Named('vmC'), const _PreserveOpts(true, null));
      return _snapshot(s, w);

    case 'layout':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.layout(<String, Object?>{'width': 100, 'height': 200});
      return _snapshot(s, w);

    case 'setRenderSideBySideFalseThenTrue':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.setRenderSideBySide(false);
      w.setRenderSideBySide(true);
      return _snapshot(s, w);

    case 'setRenderSideBySideWithInlineOption':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.setRenderSideBySide(false, const _InlineOpts(true));
      return _snapshot(s, w);

    case 'setViewModeSideBySide':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.setViewMode('sideBySide');
      return _snapshot(s, w);

    case 'setViewModeInline':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.setViewMode('inline');
      return _snapshot(s, w);

    case 'setDiffLayoutOptionsAutomatic':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.setDiffLayoutOptions('automatic');
      return _snapshot(s, w);

    case 'setDiffLayoutOptionsAutomaticNoRepeatReset':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.setDiffLayoutOptions('automatic');
      w.setDiffLayoutOptions('automatic', 'on');
      return _snapshot(s, w);

    case 'toggleRenderSideBySide':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.toggleRenderSideBySide();
      w.toggleRenderSideBySide();
      return _snapshot(s, w);

    case 'setDiffWordWrap':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.setRenderSideBySide(true);
      w.setDiffWordWrap('inherit');
      return _snapshot(s, w);

    case 'setPaddingBottom':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.setPaddingBottom(42);
      return _snapshot(s, w);

    case 'derivedActiveControlAndVisibleItems':
      s.activeControl = 'controlExternal';
      s.visibleItems = <Object?>[const _Named('vi1'), const _Named('vi2')];
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      final Object? active = _norm(w.getActiveControl());
      final Object? visible = _norm(w.visibleDiffItems.get());
      return <String, Object?>{
        ..._snapshot(s, w),
        'active': active,
        'visible': visible,
      };

    case 'forwardingMethods':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      final Map<String, Object?> results = <String, Object?>{
        'focus': w.focus(),
        'viewState': _norm(w.getViewState()),
        'debugState': _norm(w.getLayoutDebugState()),
        'codeEditor': _norm(w.tryGetCodeEditor(const _Named('resF'))),
        'rootElement': _norm(w.getRootElement()),
        'ctxKey': _norm(w.getContextKeyService()),
        'scopedInst': _norm(w.getScopedInstantiationService()),
        'docDiff': _norm(w.findDocumentDiffItem(const _Named('resD'))),
      };
      w.setViewState(const _Named('vsSet'));
      w.resetWidthBasedLayout();
      w.goToNextChange();
      w.goToPreviousChange();
      return <String, Object?>{
        ..._snapshot(s, w),
        'results': results,
      };

    case 'dispose':
      final target.MultiDiffEditorWidget w = _makeWidget(s);
      w.dispose();
      return _snapshot(s, w);

    default:
      throw StateError('unknown truth case: $name');
  }
}

void main() {
  final List<Object?> cases = _truth['cases']! as List<Object?>;
  for (final Object? raw in cases) {
    final List<Object?> entry = raw as List<Object?>;
    final String name = entry[0] as String;
    final Object? expected = _norm(jsonDecode(
      (((entry[1] as Map<String, Object?>)['asserts'] as List<Object?>)[0]
              as List<Object?>)[1] as String,
    ));

    test('case: $name', () {
      final _State state = _State();
      _installHooks(state);
      final Map<String, Object?> actual =
          _norm(_runCase(name, state)) as Map<String, Object?>;
      expect(actual, equals(expected), reason: name);
    });
  }
}
