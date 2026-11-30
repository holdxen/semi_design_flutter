// 1:1 replay of editor/browser/widget/multi_diff_editor/multiDiffEditorViewModel.ts
// (242 lines) against truth produced by tool/ts2dart/_batch748_truth.cjs
// (real TS + fake lifecycle/observable/editor/model/service modules).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/multi_diff_editor/model.dart'
    show DiffItemSource, IDocumentDiffItem, IMultiDiffEditorModel;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/multi_diff_editor/multi_diff_editor_view_model.dart'
    show
        constObservable,
        DiffEditorOptions,
        DiffEditorViewModel,
        DocumentDiffItemViewModel,
        IInstantiationService,
        ITextModelService,
        LastTemplateData,
        MultiDiffEditorViewModel,
        ObservableValue,
        RefCounted;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch748_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) => MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  return value;
}

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();

  @override
  void dispose() {}
}

class _State {
  final List<Object?> synthetic = <Object?>[];
  final List<Object?> optionCreates = <Object?>[];
  final List<Object?> optionUpdates = <Object?>[];
  final List<Object?> diffVMCreates = <Object?>[];
  final List<Object?> itemCreates = <Object?>[];
  int waitsForState = 0;
  int timeouts = 0;
  int nextId = 1;

  Map<String, Object?> snapshot() => <String, Object?>{
        'synthetic': synthetic,
        'optionCreates': optionCreates,
        'optionUpdates': optionUpdates,
        'diffVMCreates': diffVMCreates,
        'itemCreates': itemCreates,
        'waitsForState': waitsForState,
        'timeouts': timeouts,
      };
}

class _FakeOptions implements DiffEditorOptions {
  _FakeOptions(this.options, this.state);

  final Object? options;
  final _State state;

  @override
  void updateOptions(Object? options) => state.optionUpdates.add(options);
}

class _FakeDiffViewModel implements DiffEditorViewModel {
  _FakeDiffViewModel(this.args, this.options);

  final Object? args;
  final Object? options;

  @override
  Future<void> waitForDiff() async {}
}

class _FakeInstantiationService implements IInstantiationService {
  _FakeInstantiationService(this.state);

  final _State state;

  @override
  dynamic createInstance(dynamic ctor, List<Object?> args) {
    if (ctor == DocumentDiffItemViewModel) {
      state.itemCreates.add(<Object?>[
        (args[0] as RefCounted<IDocumentDiffItem>).object is _FakeDoc
            ? ((args[0] as RefCounted<IDocumentDiffItem>).object as _FakeDoc).id
            : null,
        args[2],
        args[3],
      ]);
      // TS: the 6th constructor parameter is DI-injected by createInstance.
      return DocumentDiffItemViewModel(
        args[0] as RefCounted<IDocumentDiffItem>,
        args[1] as MultiDiffEditorViewModel,
        args[2],
        args[3],
        args[4],
        this,
      );
    }
    if (ctor == DiffEditorOptions) {
      final _FakeOptions options = _FakeOptions(args[0], state);
      state.optionCreates.add(options.options);
      return options;
    }
    if (ctor == DiffEditorViewModel) {
      state.diffVMCreates.add(<Object?>[
        (args[0] as Map<String, Object?>).map<String, Object?>(
          (String k, Object? v) => MapEntry<String, Object?>(
            k,
            v == null
                ? null
                : v is String
                    ? v
                    : (v as dynamic).id.toString(),
          ),
        ),
        (args[1] as _FakeOptions).options,
      ]);
      return _FakeDiffViewModel(args[0], args[1]);
    }
    throw StateError('unknown ctor: $ctor');
  }
}

class _FakeTextModelService implements ITextModelService {
  _FakeTextModelService(this.state);

  final _State state;

  @override
  Future<dynamic> createSyntheticDocument(String content, Object? language) async {
    final String id = 'synthetic:${state.nextId++}';
    state.synthetic.add(<Object?>[content, language, id]);
    return _SyntheticResult(id);
  }
}

class _SyntheticResult {
  _SyntheticResult(this.id);

  final String id;

  Object? get object => _SyntheticObject(id);
}

class _SyntheticObject {
  _SyntheticObject(this.id);

  final String id;

  Object? get textEditorModel => id;
}

class _FakeDoc implements IDocumentDiffItem {
  _FakeDoc(
    this.id, {
    this.hasOriginal = true,
    this.noOriginalTextModel = false,
    this._options,
    this.optionsDidChange = false,
  });

  final String id;
  final bool hasOriginal;
  final bool noOriginalTextModel;
  final Object? _options;
  final bool optionsDidChange;
  final List<dynamic> handlers = <dynamic>[];

  @override
  DiffItemSource? get original => !hasOriginal
      ? null
      : DiffItemSource(
          URI.parse('original:/$id'),
          noOriginalTextModel ? null : 'orig:$id',
        );

  @override
  DiffItemSource? get modified => DiffItemSource(
        URI.parse('modified:/$id'),
        'mod:$id',
      );

  @override
  Object? get options => _options;

  @override
  Map<String, Object?>? get contextKeys => null;

  @override
  Event<void>? get onOptionsDidChange => !optionsDidChange
      ? null
      : (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
          handlers.add(listener);
          return const _NoopDisposable();
        };

  void fireOptions() {
    for (final dynamic handler in handlers) {
      handler(null);
    }
  }
}

class _FakeModel implements IMultiDiffEditorModel {
  _FakeModel(this.documents, [this.contextKeys]);

  @override
  final Object documents;

  @override
  final Map<String, Object?>? contextKeys;
}

/// Every replay case gets fresh fakes and fresh injected hooks.
class _Env {
  _Env() {
    insta = _FakeInstantiationService(state);
    textService = _FakeTextModelService(state);
    MultiDiffEditorViewModel.waitForStateHook =
        (dynamic observable, bool Function(dynamic) predicate) async {
      state.waitsForState++;
      await Future<void>.value();
    };
    MultiDiffEditorViewModel.timeoutHook = (int ms, dynamic token) async {
      state.timeouts++;
      await Future<void>.value();
    };
  }

  final _State state = _State();
  late final _FakeInstantiationService insta;
  late final _FakeTextModelService textService;

  RefCounted<IDocumentDiffItem> makeDoc(String id, [_FakeDoc? doc]) =>
      RefCounted<IDocumentDiffItem>(doc ?? _FakeDoc(id));

  Future<MultiDiffEditorViewModel> makeVM(
    Object documents, [
    Map<String, Object?>? contextKeys,
  ]) async {
    final MultiDiffEditorViewModel vm = MultiDiffEditorViewModel(
      _FakeModel(
        ObservableValue<dynamic>(documents),
        contextKeys ?? <String, Object?>{'k': 1},
      ),
      insta,
      textService,
    );
    await settle();
    return vm;
  }
}

Future<void> settle() async {
  for (int i = 0; i < 6; i++) {
    await Future<void>.value();
  }
  await Future<void>.delayed(Duration.zero);
  for (int i = 0; i < 3; i++) {
    await Future<void>.value();
  }
}

String? _id(DocumentDiffItemViewModel? item) {
  if (item == null) return null;
  return (item.documentDiffItem as _FakeDoc).id;
}

Map<String, Object?> _details(DocumentDiffItemViewModel item) {
  final LastTemplateData data = item.lastTemplateData.get();
  return <String, Object?>{
    'id': _id(item),
    'key': item.getKey(),
    'originalUri': item.originalUri?.toString(),
    'modifiedUri': item.modifiedUri?.toString(),
    'isBinary': item.isBinary,
    'isActive': item.isActive.get(),
    'isFirst': item.isFirst.get(),
    'isAlive': item.isAlive.get(),
    'isFocused': item.isFocused.get(),
    'expandedHeight': data.expandedContentHeight,
    'selections': data.selections,
    'documentOptions': item.documentDiffItem.options,
    'diffOptions': ((item.diffEditorViewModelRef.object as _FakeDiffViewModel)
        .options as _FakeOptions)
        .options,
  };
}

Map<String, Object?> snapshot(
  MultiDiffEditorViewModel vm, {
  bool details = false,
  Map<String, Object?> extra = const <String, Object?>{},
  _State? state,
}) {
  final List<DocumentDiffItemViewModel> items = vm.items.get();
  final Map<String, Object?> out = <String, Object?>{
    'isLoading': vm.isLoading.get(),
    'items': items.map(_id).toList(),
    'collapsed': items.map((DocumentDiffItemViewModel i) => i.collapsed.get()).toList(),
    'focused': _id(vm.focusedDiffItem.get()),
    'active': _id(vm.activeDiffItem.get()),
    'contextKeys': vm.contextKeys,
    ...extra,
  };
  if (details) {
    out['details'] = items.map(_details).toList();
  }
  if (state != null) out['env'] = state.snapshot();
  return out;
}

Future<Map<String, Object?>> runCase(String name, _Env env) async {
  switch (name) {
    case 'initial':
      final MultiDiffEditorViewModel vm = await env.makeVM(<Object?>[
        env.makeDoc('a'),
        env.makeDoc('b'),
      ]);
      return snapshot(vm, details: true, state: env.state);

    case 'collapseAll':
      final MultiDiffEditorViewModel vm = await env.makeVM(<Object?>[
        env.makeDoc('a'),
        env.makeDoc('b'),
        env.makeDoc('c'),
      ]);
      vm.collapseAll();
      return snapshot(vm, state: env.state);

    case 'expandAll':
      final MultiDiffEditorViewModel vm = await env.makeVM(<Object?>[
        env.makeDoc('a'),
        env.makeDoc('b'),
      ]);
      vm.collapseAll();
      vm.expandAll();
      return snapshot(vm, state: env.state);

    case 'collapseOneExpandOther':
      final MultiDiffEditorViewModel vm = await env.makeVM(<Object?>[
        env.makeDoc('a'),
        env.makeDoc('b'),
        env.makeDoc('c'),
      ]);
      vm.collapseAll();
      final List<DocumentDiffItemViewModel> items = vm.items.get();
      vm.expand(items[0]);
      vm.collapse(items[2]);
      return snapshot(vm, state: env.state);

    case 'focusFirst':
      final MultiDiffEditorViewModel vm = await env.makeVM(<Object?>[
        env.makeDoc('a'),
        env.makeDoc('b'),
      ]);
      vm.items.get()[0].setIsFocused(constObservable(true), null);
      return snapshot(vm, details: true, state: env.state);

    case 'focusSecond':
      final MultiDiffEditorViewModel vm = await env.makeVM(<Object?>[
        env.makeDoc('a'),
        env.makeDoc('b'),
      ]);
      vm.items.get()[1].setIsFocused(constObservable(true), null);
      return snapshot(vm, details: true, state: env.state);

    case 'activeCacheFallback':
      final MultiDiffEditorViewModel vm = await env.makeVM(<Object?>[
        env.makeDoc('a'),
        env.makeDoc('b'),
      ]);
      final List<DocumentDiffItemViewModel> items = vm.items.get();
      items[0].setIsFocused(constObservable(true), null);
      await settle();
      items[1].setActive(null);
      items[0].setIsFocused(constObservable(false), null);
      return snapshot(vm, details: true, state: env.state);

    case 'binaryAndSynthetic':
      final MultiDiffEditorViewModel vm = await env.makeVM(<Object?>[
        env.makeDoc('binary', _FakeDoc('binary', noOriginalTextModel: true)),
        env.makeDoc('noOriginal', _FakeDoc('noOriginal', hasOriginal: false)),
        env.makeDoc('plain'),
      ]);
      return snapshot(vm, details: true, state: env.state);

    case 'loading':
      final MultiDiffEditorViewModel vm = await env.makeVM('loading');
      return snapshot(vm, details: true, state: env.state);

    case 'waitForDiffOr1s':
      final MultiDiffEditorViewModel vm = await env.makeVM(<Object?>[
        env.makeDoc('a'),
        env.makeDoc('b'),
      ]);
      bool awaited = false;
      await vm.waitForDiffOr1s();
      awaited = true;
      return snapshot(vm, extra: <String, Object?>{'awaited': awaited}, state: env.state);

    case 'waitForDiffOr1sLoading':
      final MultiDiffEditorViewModel vm = await env.makeVM('loading');
      bool awaited = false;
      await vm.waitForDiffOr1s();
      awaited = true;
      return snapshot(vm, extra: <String, Object?>{'awaited': awaited}, state: env.state);

    case 'dispose':
      final MultiDiffEditorViewModel vm = await env.makeVM(<Object?>[
        env.makeDoc('a'),
        env.makeDoc('b'),
      ]);
      final List<DocumentDiffItemViewModel> items = vm.items.get();
      vm.dispose();
      return snapshot(
        vm,
        details: true,
        extra: <String, Object?>{
          'aliveAfterDispose': items
              .map((DocumentDiffItemViewModel i) => i.isAlive.get())
              .toList(),
        },
        state: env.state,
      );

    case 'optionsDidChange':
      final MultiDiffEditorViewModel vm = await env.makeVM(<Object?>[
        env.makeDoc('a', _FakeDoc(
          'a',
          options: <String, Object?>{'lineDecorationsWidth': 7},
          optionsDidChange: true,
        )),
        env.makeDoc('b'),
      ]);
      (vm.items.get()[0].documentDiffItem as _FakeDoc).fireOptions();
      return snapshot(vm, extra: <String, Object?>{'fired': true}, state: env.state);

    case 'lastTemplateDataAndContextKeys':
      final MultiDiffEditorViewModel vm = await env.makeVM(<Object?>[
        env.makeDoc('a'),
      ], <String, Object?>{'k1': 'v1', 'k2': 2});
      final DocumentDiffItemViewModel item = vm.items.get()[0];
      item.lastTemplateData.set(
        LastTemplateData(
          expandedContentHeight: 720,
          selections: <Object?>[
            <String, Object?>{'startLine': 1, 'startColumn': 2},
          ],
        ),
        null,
      );
      return snapshot(vm, details: true, state: env.state);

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

    test('case: $name', () async {
      final Map<String, Object?> actual = await runCase(name, _Env());
      expect(_norm(actual), equals(expected), reason: name);
    });
  }
}
