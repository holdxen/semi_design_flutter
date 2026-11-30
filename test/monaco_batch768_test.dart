// 1:1 replay of editor/browser/widget/multi_diff_editor/virtualizedItemManager.ts
// (296 lines) against truth produced by tool/ts2dart/_batch768_truth.cjs
// (real TS + fake errors / event / lifecycle / observable / offsetRange /
// scroll-view modules + fake editor, template, binding and delegate carriers).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/multi_diff_editor/virtualized_item_manager.dart'
    as target;

typedef Item = Map<String, dynamic>;
typedef Manager = target.VirtualizedItemManager<Item, _FakeBinding, _FakeTemplate>;
typedef Managed = target.ManagedVirtualizedItem<Item, _FakeBinding, _FakeTemplate>;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch768_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// Recursive normalization: every JSON number becomes a double so integer and
/// floating-point decodings of the same value compare equal. Named carriers
/// collapse to their replay label; references collapse to their object label.
Object? _norm(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is String || value is bool) return value;
  if (value is Function) return 'fn';
  if (value is List) return value.map((Object? v) => _norm(v)).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) => MapEntry<String, Object?>('$key', _norm(v)),
    );
  }
  if (value is target.ReplayReference) {
    return <String, Object?>{'object': _norm(value.object)};
  }
  try {
    final Object? name = (value as dynamic).name;
    if (name is String) return name;
  } catch (_) {
    // No name carrier.
  }
  // The binding context handed to `template.bind` has no name: its truth
  // payload is `{ initialSize: <number> }` (function members are erased).
  try {
    final Object? initialSize = (value as dynamic).initialSize;
    if (initialSize is num) {
      return <String, Object?>{'initialSize': _norm(initialSize)};
    }
  } catch (_) {
    // Not a binding context.
  }
  return value;
}

// ---------------------------------------------------------------------------
// Recorded fakes (mirroring the truth harness `env`).
// ---------------------------------------------------------------------------
class _State {
  int disposableCounter = 0;
  int bindingCounter = 0;
  int templateCounter = 0;

  final List<Object?> registers = <Object?>[];
  final List<Object?> storeAdds = <Object?>[];
  final List<Object?> disposals = <Object?>[];
  final List<Object?> autoruns = <Object?>[];
  final List<Object?> reads = <Object?>[];
  final List<Object?> obsSets = <Object?>[];
  final List<Object?> transactions = <Object?>[];
  final List<Object?> emitterFires = <Object?>[];
  final List<Object?> emitterDisposals = <Object?>[];
  final List<Object?> eventRegistrations = <Object?>[];
  final List<Object?> errors = <Object?>[];
  final List<Object?> templateCalls = <Object?>[];
  final List<Object?> bindingCalls = <Object?>[];
  final List<Object?> bindingDisposals = <Object?>[];
  final List<Object?> templateDisposals = <Object?>[];
  final List<Object?> delegateHooks = <Object?>[];
  final List<Object?> scrollAnchorCalls = <Object?>[];
  final List<Object?> mappedRegisters = <Object?>[];
  final List<Object?> acquireCalls = <Object?>[];
  final List<Object?> poolOps = <Object?>[];
}

class _ReplayDisposable {
  _ReplayDisposable(this.s, this.name, this.action);

  final _State s;
  final String name;
  final void Function()? action;
  bool _disposed = false;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    action?.call();
  }
}

class _OffsetRange {
  _OffsetRange(this.start, this.end);

  final num start;
  final num end;
  String get name => 'range:$start:$end';
}

class _ViewContext implements target.IVirtualizedItemBindingContext {
  _ViewContext(this.s);

  final _State s;

  String get name => 'viewContext';

  @override
  num get initialSize => 0;

  @override
  void runWithScrollAnchor(
    num Function() getItemOffset,
    void Function(dynamic tx) update,
  ) {
    final num offset = getItemOffset();
    s.scrollAnchorCalls.add(<Object?>['runWithScrollAnchor', _norm(offset)]);
    update((dynamic tx) =>
        s.scrollAnchorCalls.add(<Object?>['updateTx', _norm(tx)]));
  }
}

class _RenderContext {
  _RenderContext(this.s);

  final _State s;
  final String name = 'renderContext';

  void runWithScrollAnchor(
    num Function() getItemOffset,
    void Function(dynamic tx) update,
  ) {
    s.scrollAnchorCalls
        .add(<Object?>['renderContext', _norm(getItemOffset())]);
    update((dynamic tx) =>
        s.scrollAnchorCalls.add(<Object?>['renderContextTx', _norm(tx)]));
  }
}

class _SimpleContext implements target.IVirtualizedItemBindingContext {
  _SimpleContext(this.initialSize);

  @override
  final num initialSize;

  @override
  void runWithScrollAnchor(
    num Function() getItemOffset,
    void Function(dynamic tx) update,
  ) {}
}

class _FakeBinding extends target.VirtualizedItemBinding<Item> {
  _FakeBinding(this.s, Item item, this.opts, this._bindContext) : super(item) {
    name = 'binding${++s.bindingCounter}';
    size = target.ObservableValue<num>((opts['size'] ?? 100) as num);
    maxScroll = target.ObservableValue<Map<String, dynamic>>(
      <String, dynamic>{'maxScroll': opts['maxScroll'] ?? 0},
    );
    shouldKeepAlive = target.ObservableValue<bool>(opts['keepAlive'] == true);
  }

  final _State s;
  final Map<String, dynamic> opts;
  final target.IVirtualizedItemBindingContext _bindContext;

  @override
  late final target.IObservableLike size;
  @override
  late final target.IObservableLike maxScroll;
  @override
  late final target.IObservableLike shouldKeepAlive;

  @override
  void render(dynamic renderedRange, num scrollOffset, num width,
      dynamic renderedViewport) {
    s.bindingCalls.add(<Object?>[
      name,
      'render',
      _norm(renderedRange),
      scrollOffset,
      width,
      _norm(renderedViewport),
    ]);
    if (opts['callAnchor'] == true) {
      _bindContext.runWithScrollAnchor(
        () => 42,
        (dynamic tx) => s.scrollAnchorCalls
            .add(<Object?>['bindingUpdateTx', _norm(tx)]),
      );
    }
  }

  @override
  void hide() => s.bindingCalls.add(<Object?>[name, 'hide']);

  @override
  void dispose() {
    if (opts['noFireOnDispose'] == true) {
      s.bindingDisposals.add('$name:noFire');
      return;
    }
    super.dispose();
    s.bindingDisposals.add(name);
  }
}

class _FakeTemplate
    extends target.VirtualizedItemTemplate<Item, _FakeBinding> {
  _FakeTemplate(this.s, this.opts) : super() {
    name = 'template${++s.templateCounter}';
  }

  final _State s;
  final Map<String, dynamic> opts;

  @override
  _FakeBinding createBinding(
    Item item,
    target.IVirtualizedItemBindingContext context,
  ) {
    s.templateCalls.add(<Object?>[
      name,
      'createBinding',
      _norm(item),
      _norm(context),
    ]);
    if (opts['throwOnBind'] == true) {
      throw target.BugIndicatingError('bind failed');
    }
    final Item boundItem = (opts['bindingForItem'] as Item?) ?? item;
    return _FakeBinding(s, boundItem, opts, context);
  }

  @override
  void dispose() {
    super.dispose();
    s.templateDisposals.add(name);
  }
}

class _FakeDelegate
    extends target.IVirtualizedItemDelegate<Item, _FakeBinding, _FakeTemplate> {
  _FakeDelegate(this.s, this.opts);

  final _State s;
  final Map<String, dynamic> opts;

  @override
  Object? getId(Item item) => item['id'];

  @override
  String getTemplateId(Item item) => (item['template'] as String?) ?? 'default';

  @override
  target.IObservableLike getUnboundSize(Item item) =>
      target.ObservableValue<num>((item['size'] ?? 10) as num);

  @override
  _FakeTemplate createTemplate(String templateId, dynamic context) {
    final _FakeTemplate template = _FakeTemplate(s, opts);
    s.templateCalls.add(<Object?>['createTemplate', templateId, _norm(context)]);
    if (opts['prebound'] == true) {
      template.bind(<String, dynamic>{'id': 'prebound'}, _SimpleContext(1));
    }
    return template;
  }

  @override
  void onDidBind(_FakeBinding binding, dynamic tx) => s.delegateHooks
      .add(<Object?>['onDidBind', _norm(binding), _norm(tx)]);

  @override
  void onWillUnbind(_FakeBinding binding, dynamic tx) => s.delegateHooks
      .add(<Object?>['onWillUnbind', _norm(binding), _norm(tx)]);
}

class _Bundle {
  _Bundle(this.manager, this.itemsObs, this.delegate);

  final Manager manager;
  final target.ObservableValue<List<dynamic>> itemsObs;
  final _FakeDelegate delegate;
}

// ---------------------------------------------------------------------------
// Harness helpers.
// ---------------------------------------------------------------------------
void _installHooks(_State s) {
  target.resetReplayState();
  target.storeAddHook = (String id, Object? d) =>
      s.storeAdds.add(<Object?>[id, _norm(d)]);
  target.readHook = (String id, String name) =>
      s.reads.add(<Object?>[id, name]);
  target.setHook = (String name, Object? value, Object? tx) => s.obsSets
      .add(<Object?>[name, _norm(value), tx == null ? null : _norm(tx)]);
  target.autorunRunHook = (String id) => s.autoruns.add(id);
  target.registerHook = (Object? value) => s.registers.add(_norm(value));
  target.toDisposableHook = (void Function() fn) => _ReplayDisposable(
        s,
        'toDisposable${++s.disposableCounter}',
        fn,
      );
  target.transactionHook = (String name) => s.transactions.add(name);
  target.emitterFireHook = (String name, Object? value) =>
      s.emitterFires.add(<Object?>[name, _norm(value)]);
  target.emitterDisposeHook = (String name) => s.emitterDisposals.add(name);
  target.eventRegisterHook = (String name, int count) =>
      s.eventRegistrations.add(<Object?>[name, count]);
  target.mappedRegisterHook = (String name) => s.mappedRegisters.add(name);
  target.errorHook = (String kind, Object? error) =>
      s.errors.add(<Object?>[kind, _norm(error)]);
}

_Bundle _makeManager(_State s, List<Item> items, [Map<String, dynamic>? opts]) {
  final target.ObservableValue<List<dynamic>> itemsObs =
      target.ObservableValue<List<dynamic>>(items);
  final _ViewContext context = _ViewContext(s);
  final _FakeDelegate delegate = _FakeDelegate(s, opts ?? <String, dynamic>{});
  final Manager manager = Manager(itemsObs, context, delegate);
  return _Bundle(manager, itemsObs, delegate);
}

Item _item(String id, [Map<String, dynamic> extra = const <String, dynamic>{}]) =>
    <String, dynamic>{'id': id, ...extra};

Managed _getItem(Manager manager, int index) =>
    manager.virtualizedItems.get()[index] as Managed;

Map<String, Object?> _itemState(Managed m) => <String, Object?>{
      'template': _norm(m.template.get()),
      'binding': _norm(m.binding.get()),
      'size': _norm(m.size.get()),
      'maxScroll': _norm(m.maxScroll.get()),
    };

void _render(_State s, Managed m, [Map<String, dynamic> opts = const <String, dynamic>{}]) {
  final _OffsetRange range =
      _OffsetRange((opts['start'] ?? 0) as num, (opts['end'] ?? 10) as num);
  final _OffsetRange viewport =
      _OffsetRange((opts['vs'] ?? 0) as num, (opts['ve'] ?? 20) as num);
  final num scrollOffset = (opts['scrollOffset'] ?? 0) as num;
  final num width = (opts['width'] ?? 80) as num;
  if (opts['noContext'] == true) {
    m.render(range, scrollOffset, width, viewport);
  } else {
    m.render(
      range,
      scrollOffset,
      width,
      viewport,
      opts['context'] ?? _RenderContext(s),
    );
  }
}

void _recordThrown(_State s, void Function() fn) {
  try {
    fn();
  } catch (error) {
    s.errors.add(<Object?>['thrown', _norm(error)]);
  }
}

Map<String, Object?> _snapshot(
  Manager manager,
  _State s, [
  Map<String, Object?> extra = const <String, Object?>{},
]) {
  final Map<String, Object?> state = <String, Object?>{
    'virtualizedItems': _norm(manager.virtualizedItems.get()),
    ...extra,
  };
  return <String, Object?>{
    'env': <String, Object?>{
      'registers': s.registers,
      'storeAdds': s.storeAdds,
      'disposals': s.disposals,
      'autoruns': s.autoruns,
      'autorunRuns': target.replayAutorunRuns,
      'reads': s.reads,
      'obsSets': s.obsSets,
      'transactions': s.transactions,
      'emitterFires': s.emitterFires,
      'emitterDisposals': s.emitterDisposals,
      'eventRegistrations': s.eventRegistrations,
      'errors': s.errors,
      'templateCalls': s.templateCalls,
      'bindingCalls': s.bindingCalls,
      'bindingDisposals': s.bindingDisposals,
      'templateDisposals': s.templateDisposals,
      'delegateHooks': s.delegateHooks,
      'scrollAnchorCalls': s.scrollAnchorCalls,
      'mappedRegisters': s.mappedRegisters,
      'acquireCalls': s.acquireCalls,
      'poolOps': s.poolOps,
    },
    'state': state,
  };
}

Map<String, Object?> _runCase(String name, _State s) {
  switch (name) {
    case 'constructAndMapItems':
      final Manager manager =
          _makeManager(s, <Item>[_item('a'), _item('b')]).manager;
      return _snapshot(manager, s, <String, Object?>{
        'm0': _itemState(_getItem(manager, 0)),
        'm1': _itemState(_getItem(manager, 1)),
      });

    case 'renderCreatesBinding':
      final Manager manager =
          _makeManager(s, <Item>[_item('a', <String, dynamic>{'size': 25})])
              .manager;
      final Managed m = _getItem(manager, 0);
      _render(s, m, <String, dynamic>{
        'start': 1,
        'end': 11,
        'scrollOffset': 7,
        'width': 90,
        'vs': 2,
        've': 22,
      });
      return _snapshot(manager, s, <String, Object?>{'m0': _itemState(m)});

    case 'renderReusesBinding':
      final Manager manager = _makeManager(s, <Item>[_item('a')]).manager;
      final Managed m = _getItem(manager, 0);
      _render(s, m, <String, dynamic>{'end': 10});
      _render(s, m, <String, dynamic>{'end': 20, 'scrollOffset': 5});
      return _snapshot(manager, s, <String, Object?>{'m0': _itemState(m)});

    case 'hideClearsBinding':
      final Manager manager = _makeManager(s, <Item>[_item('a')]).manager;
      final Managed m = _getItem(manager, 0);
      _render(s, m);
      m.hide();
      return _snapshot(manager, s, <String, Object?>{'m0': _itemState(m)});

    case 'hideKeepsBindingWhenKeepAlive':
      final Manager manager = _makeManager(
        s,
        <Item>[_item('a')],
        <String, dynamic>{'keepAlive': true},
      ).manager;
      final Managed m = _getItem(manager, 0);
      _render(s, m);
      m.hide();
      return _snapshot(manager, s, <String, Object?>{'m0': _itemState(m)});

    case 'rebindAfterHide':
      final Manager manager = _makeManager(s, <Item>[_item('a')]).manager;
      final Managed m = _getItem(manager, 0);
      _render(s, m, <String, dynamic>{'end': 12});
      m.hide();
      m.rebind();
      return _snapshot(manager, s, <String, Object?>{'m0': _itemState(m)});

    case 'rebindWithoutRenderIsNoop':
      final Manager manager = _makeManager(s, <Item>[_item('a')]).manager;
      final Managed m = _getItem(manager, 0);
      m.rebind();
      return _snapshot(manager, s, <String, Object?>{'m0': _itemState(m)});

    case 'bindFailureRetriedOnce':
      final Manager manager = _makeManager(
        s,
        <Item>[_item('a')],
        <String, dynamic>{'throwOnBind': true},
      ).manager;
      final Managed m = _getItem(manager, 0);
      _render(s, m);
      _render(s, m);
      return _snapshot(manager, s, <String, Object?>{'m0': _itemState(m)});

    case 'wrongItemBindingRejected':
      final Manager manager = _makeManager(
        s,
        <Item>[_item('a')],
        <String, dynamic>{'bindingForItem': _item('other')},
      ).manager;
      final Managed m = _getItem(manager, 0);
      _recordThrown(s, () => _render(s, m));
      return _snapshot(manager, s, <String, Object?>{'m0': _itemState(m)});

    case 'boundTemplateFromPoolRejected':
      final Manager manager = _makeManager(
        s,
        <Item>[_item('a')],
        <String, dynamic>{'prebound': true},
      ).manager;
      final Managed m = _getItem(manager, 0);
      _recordThrown(s, () => _render(s, m));
      return _snapshot(manager, s, <String, Object?>{'m0': _itemState(m)});

    case 'templateDoubleBindRejected':
      final Manager manager = _makeManager(s, <Item>[_item('a')]).manager;
      final Managed m = _getItem(manager, 0);
      _render(s, m);
      final dynamic template = m.template.get();
      _recordThrown(s, () => template.bind(
            _item('b'),
            _SimpleContext(5),
          ));
      return _snapshot(manager, s, <String, Object?>{'m0': _itemState(m)});

    case 'bindingDisposeClearsTemplate':
      final Manager manager = _makeManager(s, <Item>[_item('a')]).manager;
      final Managed m = _getItem(manager, 0);
      _render(s, m);
      final dynamic template = m.template.get();
      (m.binding.get() as dynamic).dispose();
      return _snapshot(manager, s, <String, Object?>{
        'm0': _itemState(m),
        'templateCurrentBinding': _norm(template.currentBinding.get()),
      });

    case 'poolReuseAndCap':
      final Manager manager = _makeManager(s, <Item>[]).manager;
      final List<target.ReplayReference<_FakeTemplate>> refs =
          <target.ReplayReference<_FakeTemplate>>[];
      for (int i = 0; i < 6; i++) {
        final target.ReplayReference<_FakeTemplate> ref =
            manager.acquire(_item('a'));
        refs.add(ref);
        s.acquireCalls.add(<Object?>['acquire', 'a']);
        ref.dispose();
        s.poolOps.add(<Object?>['release', i]);
      }
      for (final target.ReplayReference<_FakeTemplate> ref in refs) {
        ref.dispose();
      }
      return _snapshot(manager, s);

    case 'managerDisposeDisposesPools':
      final Manager manager = _makeManager(s, <Item>[
        _item('a', <String, dynamic>{'template': 't1'}),
        _item('b', <String, dynamic>{'template': 't2'}),
      ]).manager;
      _render(s, _getItem(manager, 0));
      _render(s, _getItem(manager, 1));
      manager.dispose();
      return _snapshot(manager, s, <String, Object?>{
        'm0': _itemState(_getItem(manager, 0)),
        'm1': _itemState(_getItem(manager, 1)),
      });

    case 'itemsChangeRecompute':
      final _Bundle bundle =
          _makeManager(s, <Item>[_item('a')]);
      bundle.itemsObs
          .set(<dynamic>[_item('b'), _item('c')], null);
      final Manager manager = bundle.manager;
      return _snapshot(manager, s, <String, Object?>{
        'm0': _itemState(_getItem(manager, 0)),
        'm1': _itemState(_getItem(manager, 1)),
      });

    case 'runWithScrollAnchor':
      final Manager manager = _makeManager(
        s,
        <Item>[_item('a')],
        <String, dynamic>{'callAnchor': true},
      ).manager;
      final Managed m = _getItem(manager, 0);
      _render(s, m);
      return _snapshot(manager, s, <String, Object?>{'m0': _itemState(m)});

    case 'runWithScrollAnchorWithoutContext':
      final Manager manager = _makeManager(
        s,
        <Item>[_item('a')],
        <String, dynamic>{'callAnchor': true},
      ).manager;
      final Managed m = _getItem(manager, 0);
      _recordThrown(s, () => _render(s, m, <String, dynamic>{'noContext': true}));
      return _snapshot(manager, s, <String, Object?>{'m0': _itemState(m)});

    case 'delegateHooksRecorded':
      final Manager manager = _makeManager(s, <Item>[_item('a')]).manager;
      final Managed m = _getItem(manager, 0);
      _render(s, m);
      m.hide();
      return _snapshot(manager, s, <String, Object?>{'m0': _itemState(m)});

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
      final Object? actual = _norm(_runCase(name, state));
      expect(actual, equals(expected), reason: name);
    });
  }
}
