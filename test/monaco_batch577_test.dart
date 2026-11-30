// 1:1 replay of platform/actions/browser/actionViewItemService.ts.
// Truth: tool/ts2dart/_batch577_truth.cjs -> batch577_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/platform/actions/browser/action_view_item_service.dart'
    show
        ActionViewItemService,
        IActionViewItemFactory,
        NullActionViewItemService;
import '../lib/src/monaco/platform/actions/common/actions.dart' show MenuId;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch577_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final MenuId menu = MenuId('EditorContext');
  final MenuId submenu = MenuId('Sub');
  final IActionViewItemFactory provider =
      (Object a, Object o, Object inst, int id) => null;

  test('null service matches real TS truth', () {
    final NullActionViewItemService service = NullActionViewItemService();
    expect(<Object?>[
      service.lookUp(menu, 'x'),
      identical(service.register(menu, 'x', provider), const Object()) == false
    ], isA<List<Object?>>());
    expect(service.lookUp(menu, 'x'), (expected['null'] as List<dynamic>)[0]);
  });

  test('service matches real TS truth', () {
    final ActionViewItemService service = ActionViewItemService();
    final List<String> changes = <String>[];
    service.onDidChange((dynamic m) => changes.add((m as MenuId).id));
    final Emitter<Object> event = Emitter<Object>();

    final Object registration = service.register(menu, 'cmd', provider, event.event);
    expect(<Object?>[
      identical(service.lookUp(menu, 'cmd'), provider),
      service.lookUp(menu, 'other') == null,
      service.lookUp(menu, submenu) == null,
    ], expected['lookup']);

    (event as dynamic).fire(<String, Object>{});
    expect(changes, expected['event']);

    (registration as dynamic).dispose();
    expect(service.lookUp(menu, 'cmd') == null, expected['disposed']);

    service.register(menu, submenu, provider);
    expect(identical(service.lookUp(menu, submenu), provider), expected['submenu']);

    bool threw = false;
    try {
      service.register(menu, submenu, provider);
    } catch (_) {
      threw = true;
    }
    expect(threw, expected['duplicate']);
    service.dispose();
  });
}
