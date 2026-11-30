// 1:1 replay of editor/contrib/suggest/browser/suggestWidgetStatus.ts.
// Truth: tool/ts2dart/_batch573_truth.cjs -> batch573_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart'
    show IDisposable, toDisposable;
import '../lib/src/monaco/editor/contrib/suggest/browser/suggest_widget_status.dart'
    show
        IActionBar,
        IStatusElement,
        IStatusMenu,
        MenuItemAction,
        SuggestWidgetStatus,
        SuggestWidgetStatusEnvironment,
        SuggestWidgetStatusOptions;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch573_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _PlainAction {
  _PlainAction(this.label);
  final String label;
}

class _Element implements IStatusElement {
  _Element(this.id, this.events);
  @override
  final String id;
  final List<Object?> events;
  @override
  void addClass(String token) => events.add('class:$id:$token');
  @override
  IStatusElement appendChild(IStatusElement child) {
    events.add('append:$id:${child.id}');
    return child;
  }

  @override
  void remove() => events.add('remove:$id');
}

class _Bar implements IActionBar {
  _Bar(this.tag, this.provider, this.events);
  final String tag;
  final Object? Function(Object) provider;
  final List<Object?> events;
  @override
  IStatusElement get domNode => _Element('${tag}Dom', events);
  @override
  void clear() => events.add('clear:$tag');
  @override
  void push(List<Object> actions) {
    events.add('push:$tag:${jsonEncode(actions.map((a) => a is MenuItemAction ? a.label : (a as _PlainAction).label).toList())}');
    for (final Object action in actions) {
      final Object? v = provider(action);
      if (v != null) {
        final Map<String, Object?> vm = v as Map<String, Object?>;
        events.add('view:${vm['kind']}:${(vm['action'] as MenuItemAction).label}');
      }
    }
  }

  @override
  void dispose() => events.add('dispose:$tag');
}

class _Menu implements IStatusMenu {
  _Menu(this.events);
  final List<Object?> events;
  void Function()? callback;
  @override
  List<(String, List<Object>)> getActions() => <(String, List<Object>)>[
        ('left', <Object>[MenuItemAction('a'), _PlainAction('plain')]),
        ('right', <Object>[MenuItemAction('b')]),
      ];
  @override
  IDisposable onDidChange(void Function() cb) {
    callback = cb;
    return toDisposable(() {});
  }

  @override
  void dispose() => events.add('menuClear');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  (SuggestWidgetStatus, List<Object?>, _Menu) mk(
      SuggestWidgetStatusOptions? options) {
    final List<Object?> events = <Object?>[];
    int barCount = 0;
    final _Menu menu = _Menu(events);
    final SuggestWidgetStatusEnvironment env = SuggestWidgetStatusEnvironment(
      createElement: (String selector) =>
          _Element(selector.replaceFirst('.', ''), events),
      createActionBar: (IStatusElement element,
          Object? Function(Object action) provider) {
        final String tag = barCount++ == 0 ? 'left' : 'right';
        events.add('bar:$tag');
        return _Bar(tag, provider, events);
      },
      createMenu: (Object menuId) => menu,
      createViewItem: (String type, Object action, Object? opts) =>
          <String, Object?>{'kind': type, 'action': action},
    );
    final SuggestWidgetStatus bar = SuggestWidgetStatus(
      _Element('container', events),
      Object(),
      options,
      const <String, Object>{},
      const <String, Object>{},
      const <String, Object>{},
      env,
    );
    return (bar, events, menu);
  }

  test('status bar matches real TS truth', () {
    final (SuggestWidgetStatus bar, List<Object?> events, _Menu menu) =
        mk(null);
    expect(events, expected['ctor']);

    events.clear();
    bar.show();
    expect(events, expected['show']);

    events.clear();
    menu.callback!();
    expect(events, expected['menuChange']);

    events.clear();
    bar.hide();
    expect(events, expected['hide']);

    events.clear();
    bar.dispose();
    expect(events, expected['dispose']);

    final (SuggestWidgetStatus icons, List<Object?> iconEvents, _Menu iconMenu) =
        mk(SuggestWidgetStatusOptions(showIconsNoKeybindings: true));
    icons.show();
    iconMenu.callback!();
    expect(iconEvents, expected['icons']);
  });
}
