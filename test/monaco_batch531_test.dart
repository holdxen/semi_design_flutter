// 1:1 replay of symbolNavigation.ts.
// Truth: tool/ts2dart/_batch531_truth.cjs -> batch531_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/contrib/goto_symbol/browser/symbol_navigation.dart'
    show SymbolNavigationService;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch531_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Noop implements IDisposable {
  const _Noop();
  @override
  void dispose() {}
}

class _Key {
  _Key(this.events);
  final List<String> events;
  void set(bool value) => events.add('key:$value');
  void reset() => events.add('key:false');
}

class _ContextService {
  _ContextService(this.events);
  final List<String> events;
  Object createKey(String name) => _Key(events);
}

class _EditorService {
  _EditorService(this.events);
  final List<String> events;
  final Emitter<Object> _added = Emitter<Object>();

  Object get onCodeEditorAdd => _added.event;
  Object get onCodeEditorRemove => (dynamic l, [dynamic a, dynamic b]) => const _Noop();
  List<Object> listCodeEditors() => <Object>[];
  Object? getActiveCodeEditor() => null;
  Future<Object> openCodeEditor(Object input, Object source) async {
    final dynamic i = input;
    events.add('open:${(i['resource'] as URI).toString()}');
    return 'opened';
  }
}

class _Notification {
  _Notification(this.events);
  final List<String> events;
  Object status(String message) {
    events.add('status:$message');
    return _Status(events);
  }
}

class _Status {
  _Status(this.events);
  final List<String> events;
  void close() => events.add('closeStatus');
}

class _Keybinding {
  Object? lookupKeybinding(String id) => null;
}

class _RefModel {
  _RefModel(this.references);
  final List<_Reference> references;
}

class _AnchorParent {
  _AnchorParent(this.parent);
  final _RefModel parent;
}

class _Anchor {
  _Anchor(this.parent);
  final _AnchorParent parent;
}

class _Reference {
  _Reference(this.uri, this.range);
  final URI uri;
  final Range range;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  SymbolNavigationService service(List<String> events) => SymbolNavigationService(
        _ContextService(events),
        _EditorService(events),
        _Notification(events),
        _Keybinding(),
      );

  test('SymbolNavigationService matches real TS truth', () async {
    final List<String> resetEvents = <String>[];
    service(resetEvents).reset();
    expect(resetEvents, expected['reset'], reason: 'reset');

    final List<String> noModelEvents = <String>[];
    await service(noModelEvents).revealNext(Object());
    expect(noModelEvents, expected['revealNoModel'], reason: 'revealNoModel');

    final List<String> events = <String>[];
    final SymbolNavigationService nav = service(events);
    final List<_Reference> refs = <_Reference>[
      _Reference(URI.parse('file:///a'), Range(1, 1, 1, 2)),
      _Reference(URI.parse('file:///b'), Range(2, 1, 2, 2)),
    ];
    final Object refModel = _RefModel(refs);
    final Object anchor = _Anchor(_AnchorParent(refModel as _RefModel));
    nav.put(anchor);
    expect(events, expected['put'], reason: 'put');
    events.clear();
    final Object? result = await nav.revealNext(Object());
    expect(events, (expected['reveal'] as Map<String, Object?>)['events'],
        reason: 'reveal events');
    expect(result, (expected['reveal'] as Map<String, Object?>)['result'],
        reason: 'reveal result');
  });
}
