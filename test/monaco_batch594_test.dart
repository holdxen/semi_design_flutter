// 1:1 replay of platform/contextview/browser/contextMenuService.ts.
// Truth: tool/ts2dart/_batch594_truth.cjs -> batch594_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/platform/contextkey/common/contextkey.dart'
    show IContextKeyServiceType;
import '../lib/src/monaco/platform/actions/common/actions.dart' show MenuId;
import '../lib/src/monaco/platform/contextview/browser/context_menu_service.dart'
    show ContextMenuService, ContextMenuServiceEnvironment, IContextMenuHandler;
import '../lib/src/monaco/platform/contextview/browser/context_view.dart'
    show IContextMenuMenuDelegate;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch594_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Handler implements IContextMenuHandler {
  _Handler(this.events);
  final List<Object?> events;
  Object? delegate;
  @override
  void configure(Object options) => events.add(<Object?>['configure', options]);
  @override
  bool showContextMenu(Object delegate) {
    events.add(<Object?>['show']);
    this.delegate = delegate;
    return true;
  }

  void fireHide() => ((delegate as Map<String, Object?>)['onHide']! as Function)(true);
}

class _MenuService {
  List<Object> getMenuActions(Object menuId, Object? cks, Object? opts) =>
      <Object>['a', 'b'];
}

class _MenuDelegate implements IContextMenuMenuDelegate {
  _MenuDelegate(this.menuId, this.getActions);
  @override
  final MenuId menuId;
  @override
  final List<Object> Function() getActions;
  @override
  IContextKeyServiceType? get contextKeyService => null;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('context menu service matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    late _Handler handler;
    final ContextMenuServiceEnvironment env = ContextMenuServiceEnvironment(
      createHandler: () {
        events.add(<Object?>['handlerCtor', 4]);
        handler = _Handler(events);
        return handler;
      },
      resetKeyStatus: () => events.add('resetKeys'),
      flatActions: (Object menu) => (menu as List<Object>)
          .map((Object a) => <String, Object?>{'flat': a})
          .toList(),
      joinActions: (List<Object> a, List<Object> b) => <Object>[
        ...a,
        <String, Object?>{'separator': true},
        ...b,
      ],
    );
    final ContextMenuService service =
        ContextMenuService(_MenuService(), env);
    final List<int> shown = <int>[];
    final List<int> hidden = <int>[];
    service.onDidShowContextMenu((dynamic _) => shown.add(1));
    service.onDidHideContextMenu((dynamic _) => hidden.add(1));

    events.clear();
    service.configure(<String, Object?>{'blockForShadows': true});
    expect(events, expected['configure']);

    events.clear();
    service.showContextMenu(<String, Object?>{'getAnchor': () => Object()});
    expect(<Object?>[events, shown.toList(), hidden.toList()], expected['plain']);

    final _MenuDelegate menuDelegate = _MenuDelegate(MenuId.forId('M'), () => <Object>['x']);
    final Object transformed = service.transformForTest(menuDelegate);
    final List<Object> Function() getActions =
        (transformed as Map<String, Object?>)['getActions']! as List<Object> Function();
    final List<Object> actions = getActions();
    expect(actions.map((Object a) => a is String ? a : (a as Map).containsKey('flat') ? a['flat'] : 'sep').toList(),
        (expected['transform'] as List<dynamic>)[0]);

    events.clear();
    service.showContextMenu(menuDelegate);
    expect(<Object?>[
      events.where((Object? e) => e.toString() != '[handlerCtor, 4]').toList(),
      shown.toList(),
      hidden.toList(),
    ], expected['menuShow']);

    events.clear();
    handler.fireHide();
    expect(<Object?>[
      events.where((Object? e) => e == 'resetKeys').toList(),
      hidden.toList(),
    ], expected['hide']);
  });
}
