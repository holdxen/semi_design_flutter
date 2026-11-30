// 1:1 replay of platform/history/browser/contextScopedHistoryWidget.ts.
// Truth: tool/ts2dart/_batch611_truth.cjs -> batch611_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/platform/history/browser/context_scoped_history_widget.dart'
    show
        HistoryNavigationEnvironment,
        IHistoryContextKey,
        IHistoryNavigationContext,
        IHistoryNavigationWidget,
        registerAndCreateHistoryNavigationContext,
        registerHistoryNavigationKeybindings;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch611_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Key implements IHistoryContextKey {
  _Key(this.name, this.events);
  final String name;
  final List<Object?> events;
  @override
  void set(bool value) => events.add(<Object?>['set', name, value]);
}

class _Widget implements IHistoryNavigationWidget {
  _Widget(this.events);
  final List<Object?> events;
  final Emitter<Object> focus = Emitter<Object>();
  final Emitter<Object> blur = Emitter<Object>();
  @override
  Object get element => const <String, Object>{};
  @override
  Object get onDidFocus => focus.event;
  @override
  Object get onDidBlur => blur.event;
  @override
  void showPreviousValue() => events.add('prev');
  @override
  void showNextValue() => events.add('next');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('history navigation context matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final Map<String, Map<String, Object?>> rules =
        <String, Map<String, Object?>>{};
    final HistoryNavigationEnvironment env = HistoryNavigationEnvironment(
      bindKey: (String key, bool defaultValue) {
        events.add(<Object?>['bind', key, defaultValue]);
        return _Key(key, events);
      },
      isActiveElement: (Object element) => false,
      registerKeybindingRule: (Map<String, Object?> rule) {
        events.add(<Object?>[
          'rule',
          rule['id'],
          rule['primary'],
          rule['secondary'],
        ]);
        rules[rule['id'] as String] = rule;
      },
    );

    registerHistoryNavigationKeybindings(env);
    expect(events.where((Object? e) => e is List && e.first == 'rule').toList(),
        expected['keybindingRules']);

    events.clear();
    final _Widget widget = _Widget(events);
    final IHistoryNavigationContext ctx =
        registerAndCreateHistoryNavigationContext(env, widget);
    expect(events, expected['register']);

    events.clear();
    (widget.focus as dynamic).fire(<String, Object?>{});
    expect(events, expected['focus']);

    events.clear();
    (rules['history.showPrevious']!['handler'] as Function)(const Object());
    (rules['history.showNext']!['handler'] as Function)(const Object());
    expect(events, expected['handlers']);

    bool threw = false;
    try {
      registerAndCreateHistoryNavigationContext(env, widget);
    } catch (_) {
      threw = true;
    }
    expect(threw, expected['duplicate']);

    events.clear();
    (widget.blur as dynamic).fire(<String, Object?>{});
    expect(events, expected['blur']);

    events.clear();
    ctx.dispose();
    expect(events, expected['dispose']);
  });
}
