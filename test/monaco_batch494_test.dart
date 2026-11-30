// 1:1 replay of markerSelectionStatus.ts.
// Truth: tool/ts2dart/_batch494_truth.cjs -> batch494_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/platform/contextkey/common/contextkey.dart'
    show IContextKey, IContextKeyServiceType;
import '../lib/src/monaco/editor/contrib/goto_error/browser/marker_selection_status.dart'
    show MarkerSelectionStatus;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch494_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Key implements IContextKey<bool> {
  _Key(this.events);
  final List<String> events;
  @override
  void set(bool value) => events.add('set:$value');
  @override
  void reset() => events.add('reset');
  @override
  bool? get_() => null;
}

class _KeyService implements IContextKeyServiceType {
  _KeyService(this.events);

  final List<String> events;

  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.memberName == #createKey) {
      return _Key(events);
    }
    return super.noSuchMethod(inv);
  }
}

class _Disposable implements IDisposable {
  _Disposable(this.onDispose);
  final void Function() onDispose;
  @override
  void dispose() => onDispose();
}

Map<String, dynamic> _scenario(Map<String, dynamic> opts) {
  final List<String> events = <String>[];
  final List<String> calls = <String>[];
  final URI uri = URI.parse('file:///a.ts');
  final Map<String, void Function()> listeners = <String, void Function()>{};
  final List<void Function(List<dynamic>)> markerListeners =
      <void Function(List<dynamic>)>[];
  Object? model;
  Object? selection;

  final Object editor = _Editor(
    getModel: () => model,
    getSelection: () => selection,
    onSelection: (void Function() cb) {
      listeners['sel'] = cb;
      return _Disposable(() => calls.add('disposeSel'));
    },
    onModel: (void Function() cb) {
      listeners['model'] = cb;
      return _Disposable(() => calls.add('disposeModel'));
    },
  );
  final Object markerService = _MarkerService(
    markers: (opts['markers'] as List<dynamic>?) ?? <dynamic>[],
    onRead: (int severities) => calls.add('read:$severities'),
    onChange: (void Function(List<dynamic>) cb) {
      markerListeners.add(cb);
      return _Disposable(() => calls.add('disposeMarkers'));
    },
  );

  final MarkerStatusHelper helper = MarkerStatusHelper(editor, markerService,
      _KeyService(events));
  final Map<String, dynamic> out = <String, dynamic>{
    'initial': events.toList(),
  };
  final Map<String, void Function()> fns = <String, void Function()>{
    'setModel': () => model = opts['model'] ?? _Model(uri),
    'setSelection': () => selection = opts['selection'],
    'fireSel': () => listeners['sel']!(),
    'fireModel': () => listeners['model']!(),
    'fireMarkers': () {
      final List<dynamic> uris = (opts['uris'] as List<dynamic>?) ?? <dynamic>[];
      for (final void Function(List<dynamic>) cb in markerListeners) {
        cb(uris);
      }
    },
    'clearEvents': () => events.clear(),
  };
  for (final dynamic step in (opts['steps'] as List<dynamic>?) ?? <dynamic>[]) {
    fns[step as String]!();
  }
  out['after'] = events.toList();
  helper.dispose();
  out['dispose'] = events.toList();
  out['calls'] = calls;
  return out;
}

class _Editor {
  _Editor({
    required this.getModel,
    required this.getSelection,
    required this.onSelection,
    required this.onModel,
  });

  final Object? Function() getModel;
  final Object? Function() getSelection;
  final IDisposable Function(void Function()) onSelection;
  final IDisposable Function(void Function()) onModel;

  dynamic noSuchMethod(Invocation inv) {
    switch (inv.memberName.toString()) {
      case 'Symbol("getModel")':
        return getModel();
      case 'Symbol("getSelection")':
        return getSelection();
      case 'Symbol("onDidChangeCursorSelection")':
        return onSelection(inv.positionalArguments[0] as void Function());
      case 'Symbol("onDidChangeModel")':
        return onModel(inv.positionalArguments[0] as void Function());
      default:
        return super.noSuchMethod(inv);
    }
  }
}

class _Model {
  _Model(this.uri);
  final URI uri;
}

class _MarkerService {
  _MarkerService({
    required this.markers,
    required this.onRead,
    required this.onChange,
  });

  final List<dynamic> markers;
  final void Function(int) onRead;
  final IDisposable Function(void Function(List<dynamic>)) onChange;

  dynamic noSuchMethod(Invocation inv) {
    switch (inv.memberName.toString()) {
      case 'Symbol("read")':
        final Map<String, Object?> filter =
            inv.positionalArguments[0] as Map<String, Object?>;
        onRead((filter['severities'] as int));
        return markers;
      case 'Symbol("onMarkerChanged")':
        return onChange(inv.positionalArguments[0] as void Function(List<dynamic>));
      default:
        return super.noSuchMethod(inv);
    }
  }
}

/// Wrapper so the test can pass a fake context key service while keeping the
/// production constructor signature intact.
class MarkerStatusHelper {
  MarkerStatusHelper(Object editor, Object markerService, Object keyService)
      : _inner = MarkerSelectionStatus(editor, keyService, markerService);

  final MarkerSelectionStatus _inner;
  void dispose() => _inner.dispose();
}

class _Marker {
  _Marker(this.startLineNumber, this.startColumn, this.endLineNumber, this.endColumn);
  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;
}

_Marker _marker(int l1, int c1, int l2, int c2) => _Marker(l1, c1, l2, c2);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      (raw as List<dynamic>)[0] as String: raw[1],
  };

  URI uri(String path) => URI.parse(path);

  void check(String name, Map<String, dynamic> opts) {
    expect(_scenario(opts), expected[name], reason: name);
  }

  test('MarkerSelectionStatus matches real TS truth', () {
    check('intersecting', <String, dynamic>{
      'markers': <dynamic>[_marker(2, 1, 2, 10)],
      'steps': <dynamic>['setModel', 'setSelection', 'fireSel'],
      'selection': Selection(2, 3, 2, 5),
    });
    check('noIntersection', <String, dynamic>{
      'markers': <dynamic>[_marker(5, 1, 5, 10)],
      'steps': <dynamic>['setModel', 'setSelection', 'fireSel'],
      'selection': Selection(2, 3, 2, 5),
    });
    check('noModel', <String, dynamic>{
      'markers': <dynamic>[_marker(2, 1, 2, 10)],
      'steps': <dynamic>['fireSel'],
    });
    check('markerChangedSameUri', <String, dynamic>{
      'markers': <dynamic>[_marker(2, 1, 2, 10)],
      'steps': <dynamic>['setModel', 'setSelection', 'fireSel', 'clearEvents', 'fireMarkers'],
      'selection': Selection(2, 3, 2, 5),
      'uris': <dynamic>[uri('file:///a.ts')],
    });
    check('markerChangedOtherUri', <String, dynamic>{
      'markers': <dynamic>[_marker(2, 1, 2, 10)],
      'steps': <dynamic>['setModel', 'setSelection', 'fireSel', 'clearEvents', 'fireMarkers'],
      'selection': Selection(2, 3, 2, 5),
      'uris': <dynamic>[uri('file:///b.ts')],
    });
  });
}
