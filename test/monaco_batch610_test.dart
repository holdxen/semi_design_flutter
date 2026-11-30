// 1:1 replay of base/browser/ui/list/rowCache.ts.
// Truth: tool/ts2dart/_batch610_truth.cjs -> batch610_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/ui/list/row_cache.dart'
    show IRow, IRowDomNode, IRowRenderer, RowCache, RowCacheEnvironment;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch610_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _ClassList {
  _ClassList(this.events);
  final List<Object?> events;
  void remove(String token) {}
}

class _Node implements IRowDomNode {
  _Node(this.id, this.events);
  final String id;
  final List<Object?> events;
  @override
  Object get classList => _ClassList(events);
  @override
  void remove() => events.add(<Object?>['remove', id]);
}

class _Renderer implements IRowRenderer {
  _Renderer(this.events);
  final List<Object?> events;
  @override
  Object renderTemplate(Object domNode) {
    events.add(<Object?>['renderTemplate', (domNode as _Node).id]);
    return 'data';
  }

  @override
  void disposeTemplate(Object templateData) =>
      events.add(<Object?>['disposeTemplate', templateData]);
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('RowCache matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    int nodeId = 0;
    final RowCache<Object> cache = RowCache<Object>(
      <String, IRowRenderer>{'t': _Renderer(events)},
      RowCacheEnvironment(
        createElement: (String selector) {
          final _Node node = _Node('$selector#${nodeId++}', events);
          events.add(<Object?>['create', node.id]);
          return node;
        },
        removeNode: (IRowDomNode node) {
          events.add(<Object?>['removeClass', (node as _Node).id, 'scrolling']);
          node.remove();
        },
      ),
    );

    events.clear();
    final ({IRow row, bool isReusingConnectedDomNode}) a = cache.alloc('t');
    expect(<Object?>[a.isReusingConnectedDomNode, events], expected['alloc']);

    events.clear();
    cache.release(a.row);
    expect(events, expected['release']);

    events.clear();
    final ({IRow row, bool isReusingConnectedDomNode}) b = cache.alloc('t');
    expect(<Object?>[
      identical(b.row.domNode, a.row.domNode),
      b.isReusingConnectedDomNode,
      events,
    ], expected['reuse']);

    events.clear();
    cache.transact(() {
      cache.release(b.row);
      final ({IRow row, bool isReusingConnectedDomNode}) d = cache.alloc('t');
      events.add(<Object?>['reusedInTx', d.isReusingConnectedDomNode]);
    });
    expect(events, expected['transaction']);

    events.clear();
    cache.dispose();
    expect(events, expected['dispose']);

    bool threw = false;
    try {
      cache.transact(() => cache.transact(() {}));
    } catch (_) {
      threw = true;
    }
    expect(threw, expected['nested']);
  });
}
