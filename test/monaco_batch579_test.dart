// 1:1 replay of platform/contextview/browser/contextViewService.ts.
// Truth: tool/ts2dart/_batch579_truth.cjs -> batch579_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter, Event;
import '../lib/src/monaco/platform/contextview/browser/context_view_service.dart'
    show
        ContextViewHandler,
        ContextViewService,
        ContextViewServiceEnvironment,
        IContextView,
        ILayoutServiceForContextView;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch579_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Node {
  _Node(this.id);
  final String id;
}

class _View implements IContextView {
  _View(this.events);
  final List<Object?> events;
  @override
  void setContainer(Object? container, int position) =>
      events.add(<Object?>['setContainer', (container as _Node).id, position]);
  @override
  void show(Object delegate) =>
      events.add(<Object?>['show', (delegate as _Delegate).name]);
  @override
  void layout() => events.add('layout');
  @override
  void hide(Object? data) => events.add(<Object?>['hide', data]);
  @override
  Object getViewElement() => _Node('view');
  @override
  void dispose() {}
}

class _Delegate {
  _Delegate(this.name, [this.hostAsPopover = false]);
  final String name;
  final bool hostAsPopover;
}

class _Layout implements ILayoutServiceForContextView {
  _Layout(this.events);
  final List<Object?> events;
  final _Node main = _Node('main');
  final _Node active = _Node('active');
  @override
  Object get mainContainer => main;
  @override
  Object get activeContainer => active;
  @override
  Object getContainer(Object? window) => main;
  @override
  final Emitter<Object> _layoutEmitter = Emitter<Object>();
  @override
  Event<Object> get onDidLayoutContainer => _layoutEmitter.event;
}

void main() {
  test('contextViewService matches real TS truth', () {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final List<Object?> events = <Object?>[];
  final _Layout layout = _Layout(events);
  final ContextViewServiceEnvironment env = ContextViewServiceEnvironment(
    createContextView: (Object container, int position, Object Function(Object owner) fallback) =>
        _View(events),
  );
  final ContextViewHandler handler = ContextViewHandler(layout, env);
  events.clear();
  handler.layout();
  expect(events, expected['layout']);

  final _Node other = _Node('other');
  final Map<String, List<Object?>> cases = <String, List<Object?>>{
    'noContainer': <Object?>[_Delegate('d')],
    'absolute': <Object?>[_Delegate('d'), layout.main],
    'fixed': <Object?>[_Delegate('d'), other],
    'fixedShadow': <Object?>[_Delegate('d'), other, true],
    'popover': <Object?>[_Delegate('d', true), other, false],
    'popoverShadow': <Object?>[_Delegate('d', true), other, true],
    'windowContainer': <Object?>[_Delegate('d'), other, false, true],
  };
  for (final MapEntry<String, List<Object?>> entry in cases.entries) {
    events.clear();
    final Object open = Function.apply(
        handler.showContextView, entry.value) as Object;
    expect(events, expected['show:${entry.key}'], reason: 'show ${entry.key}');
    events.clear();
    (open as dynamic).close();
    expect(events, expected['close:${entry.key}'], reason: 'close ${entry.key}');
  }

  events.clear();
  handler.hideContextView('data');
  expect(events, expected['hide']);

  final ContextViewService service = ContextViewService(layout, env);
  expect((service.getContextViewElement() as _Node).id, expected['element']);
  });
}
