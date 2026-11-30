// 1:1 replay of common/services/markerDecorationsService.ts: empty service,
// initial markers, identity-based delta updates, suppression, truncation,
// transient model cleanup, decoration-range heuristics and severity/tag
// decoration options. Truth: _batch672_truth.cjs -> batch672_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange, Range;
import 'package:semi_design_flutter/src/monaco/editor/common/services/marker_decorations_service.dart'
    show MarkerDecorationsService;
import 'package:semi_design_flutter/src/monaco/platform/markers/common/markers.dart'
    show IMarker, IRelatedInformation, MarkerSeverity, MarkerTag;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch672_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = _loadTruth();

Map<String, Object?> _loadTruth() {
  final Map<String, Object?> t = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    t[entry[0] as String] = entry[1];
  }
  return t;
}

/// JSON.stringify drops `undefined`; normalize both sides the same way, and
/// map JS `Number.MAX_VALUE` onto Dart's largest int for range comparisons.
Object? norm(Object? v) {
  if (v is double && v == double.maxFinite) return double.maxFinite.toInt();
  if (v is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> e in v.entries)
        if (e.value != null) e.key as String: norm(e.value),
    };
  }
  if (v is List) return v.map(norm).toList();
  return v;
}

void expectTruth(String name, Object? actual) {
  expect(norm(actual), equals(norm(_t[name])), reason: name);
}

class _Disposable implements IDisposable {
  @override
  void dispose() {}
}

class _Emitter {
  final List<Function> _listeners = <Function>[];
  Function get event => (Function cb, [Object? thisArg]) {
        _listeners.add(thisArg == null ? cb : (Object? e) => cb(e));
        return _Disposable();
      };
  void fire(Object? e) {
    for (final Function l in _listeners.toList()) {
      l(e);
    }
  }
}

URI uri(String scheme, String path) => URI.parse('$scheme:/$path');

Object? rngObj(IRange r) => <String, Object?>{
      'startLineNumber': r.startLineNumber,
      'startColumn': r.startColumn,
      'endLineNumber': r.endLineNumber,
      'endColumn': r.endColumn,
    };

class _FakeMarker implements IMarker, IRange {
  _FakeMarker({
    required this.message,
    URI? resource,
    this.severity = MarkerSeverity.Error,
    List<int>? tags,
    this.startColumn = 1,
    this.endColumn = 2,
  })  : resource = resource ?? uri('file', 'a.ts'),
        tags = tags ?? <int>[];

  @override
  String owner = 'ts';
  @override
  URI resource;
  @override
  String message;
  @override
  int severity;
  @override
  List<int> tags;
  @override
  int startLineNumber = 1;
  @override
  int startColumn; // mutable: the source writes it in _createDecorationRange
  @override
  int endLineNumber = 1;
  @override
  int endColumn;
  @override
  Object? get code => null;
  @override
  String? get source => null;
  @override
  int? get modelVersionId => null;
  @override
  List<IRelatedInformation>? get relatedInformation => null;
  @override
  String? get origin => null;
}

class _FakeModel {
  _FakeModel(this.uri, [this.lines = const <String>['const value = 1;'],
    Map<int, (int, int)>? words])
      : words = words ?? <int, (int, int)>{};

  final URI uri;
  final List<String> lines;
  final Map<int, (int, int)> words;
  final Map<String, IRange> decs = <String, IRange>{};
  final List<Map<String, Object?>> calls = <Map<String, Object?>>[];
  int _id = 0;

  List<String> deltaDecorations(List<Object?> oldIds, List<Object?> newDecs) {
    calls.add(<String, Object?>{
      'oldIds': oldIds.toList(),
      'newDecorations': newDecs.map((Object? d) {
        final Map<String, Object?> dec = d as Map<String, Object?>;
        return <String, Object?>{
          'range': rngObj(dec['range'] as IRange),
          'options': dec['options'],
        };
      }).toList(),
    });
    for (final Object? id in oldIds) {
      decs.remove(id as String);
    }
    final List<String> ids = <String>[];
    for (final Object? d in newDecs) {
      final Map<String, Object?> dec = d as Map<String, Object?>;
      final String id = 'id${++_id}';
      decs[id] = dec['range'] as IRange;
      ids.add(id);
    }
    return ids;
  }

  IRange? getDecorationRange(String id) => decs[id];
  IRange validateRange(IRange r) => r;
  int getLineMaxColumn(int n) => lines[n - 1].length + 1;
  int getLineLastNonWhitespaceColumn(int n) =>
      lines[n - 1].trimRight().length + 1;
  int getLineFirstNonWhitespaceColumn(int n) =>
      lines[n - 1].length - lines[n - 1].trimLeft().length + 1;
  Object? getWordAtPosition(dynamic pos) {
    final (int, int)? w = words[(pos as dynamic).lineNumber];
    return w == null ? null : _FakeWord(w.$1, w.$2);
  }
}

class _FakeWord {
  _FakeWord(this.startColumn, this.endColumn);
  final int startColumn;
  final int endColumn;
}

class _FakeMarkerService {
  _FakeMarkerService([List<_FakeMarker>? markers])
      : markers = markers ?? <_FakeMarker>[];
  List<_FakeMarker> markers;
  bool truncated = false;
  final List<Map<String, Object?>> removed = <Map<String, Object?>>[];
  final _Emitter _em = _Emitter();

  IDisposable onMarkerChanged(Function cb) =>
      _em.event(cb) as IDisposable;
  List<_FakeMarker> read(Map<String, Object?> opts) {
    final URI resource = opts['resource'] as URI;
    final List<_FakeMarker> ms =
        markers
            .where((_FakeMarker m) => m.resource.toString() == resource.toString())
            .toList();
    final Object? take = opts['take'];
    return take == null ? ms : ms.take(take as int).toList();
  }

  bool isSourceTruncated(URI resource) => truncated;
  void remove(String owner, List<Object?> uris) => removed.add(<String, Object?>{
        'owner': owner,
        'uris': uris.map((Object? u) => u.toString()).toList(),
      });
  void fire() => _em.fire(markers.map((_FakeMarker m) => m.resource).toList());
}

class _FakeModelService {
  _FakeModelService([List<_FakeModel>? models])
      : models = models ?? <_FakeModel>[];
  List<_FakeModel> models;
  final _Emitter _added = _Emitter();
  final _Emitter _removed = _Emitter();

  List<_FakeModel> getModels() => models;
  IDisposable onModelAdded(Function cb) => _added.event(cb) as IDisposable;
  IDisposable onModelRemoved(Function cb) => _removed.event(cb) as IDisposable;
  void add(_FakeModel model) {
    models.add(model);
    _added.fire(model);
  }

  void remove(_FakeModel model) {
    models = models.where((_FakeModel m) => !identical(m, model)).toList();
    _removed.fire(model);
  }
}

class _ServiceHarness {
  _ServiceHarness({_FakeModel? model, List<_FakeMarker>? markers,
      bool truncated = false, bool withModel = true, String? scheme})
      : model = model ??
            _FakeModel(uri(scheme ?? 'file', scheme == null ? 'a.ts' : 'x')),
        markerService = _FakeMarkerService(markers) {
    markerService.truncated = truncated;
    modelService = _FakeModelService(withModel ? <_FakeModel>[this.model] : <_FakeModel>[]);
    service = MarkerDecorationsService(modelService, markerService);
    service.onDidChangeMarker((dynamic _) => events['marker'] = events['marker']! + 1);
    service.onDidChangeMarkerLimit(
        (dynamic _) => events['limit'] = events['limit']! + 1);
  }

  final _FakeModel model;
  late final _FakeModelService modelService;
  final _FakeMarkerService markerService;
  late final MarkerDecorationsService service;
  final Map<String, int> events = <String, int>{'marker': 0, 'limit': 0};
}

Map<String, Object?> observe(_ServiceHarness s) {
  final Map<String, String> ids = <String, String>{};
  s.model.decs.forEach((String id, IRange r) {
    ids[r.startColumn.toString()] = id;
  });
  final List<Object?> live = s.service
      .getLiveMarkers(s.model.uri)
      .map(((Range, IMarker) pair) => <String, Object?>{
            'range': rngObj(pair.$1),
            'owner': pair.$2.owner,
            'message': pair.$2.message,
          })
      .toList();
  final List<Object?> viaDecoration = ids.entries.map((MapEntry<String, String> e) {
    final IMarker? m = s.service.getMarker(s.model.uri, _FakeDecoration(e.value));
    return <String, Object?>{'key': e.key, 'marker': m?.owner};
  }).toList();
  final Object? limits = s.service.getMarkerLimits(s.model.uri);
  return <String, Object?>{
    'calls': s.model.calls.toList(),
    'live': live,
    'viaDecoration': viaDecoration,
    'events': Map<String, int>.from(s.events),
    'limits': limits == null
        ? null
        : <String, Object?>{
            'isMarkersSourceTruncated':
                (limits as dynamic).isMarkersSourceTruncated,
            if ((limits as dynamic).isMarkersTruncated != null)
              'isMarkersTruncated': (limits as dynamic).isMarkersTruncated,
          },
    'removed': s.markerService.removed,
  };
}

class _FakeDecoration {
  _FakeDecoration(this.id);
  final String id;
}

_FakeMarker marker({
  String message = 'm',
  URI? resource,
  int severity = MarkerSeverity.Error,
  List<int>? tags,
  int startColumn = 1,
  int endColumn = 2,
}) =>
    _FakeMarker(
        message: message,
        resource: resource,
        severity: severity,
        tags: tags,
        startColumn: startColumn,
        endColumn: endColumn);

void main() {
  test('empty service', () {
    final _ServiceHarness s = _ServiceHarness(withModel: false);
    final Map<String, Object?> actual = observe(s);
    actual['live'] = s.service.getLiveMarkers(uri('file', 'a.ts'));
    expectTruth('empty', actual);
  });

  test('no markers / initial markers', () {
    expectTruth('noMarkers', observe(_ServiceHarness(truncated: false)));
    expectTruth('twoMarkers', observe(_ServiceHarness(markers: <_FakeMarker>[
          marker(message: 'a'),
          marker(message: 'b', startColumn: 3, endColumn: 4),
        ])));
  });

  test('identity based delta updates', () {
    final _FakeMarker m1 = marker(message: 'a');
    final _FakeMarker m2 = marker(message: 'b');
    final _ServiceHarness s = _ServiceHarness(markers: <_FakeMarker>[m1]);
    s.markerService.markers = <_FakeMarker>[m1, m2];
    s.markerService.fire();
    final Map<String, Object?> afterAdd = observe(s);
    s.markerService.markers = <_FakeMarker>[m2];
    s.markerService.fire();
    expectTruth('identityUpdate', <String, Object?>{
      'afterAdd': afterAdd,
      'afterRemove': observe(s),
    });
  });

  test('suppression filtering', () {
    final _ServiceHarness s = _ServiceHarness(markers: <_FakeMarker>[
      marker(message: 'a', startColumn: 2, endColumn: 3),
      marker(message: 'b', startColumn: 8, endColumn: 9),
    ]);
    final Object d = s.service.addMarkerSuppression(s.model.uri, Range(1, 1, 1, 4));
    final Map<String, Object?> suppressed = observe(s);
    (d as dynamic).dispose();
    expectTruth('suppression', <String, Object?>{
      'suppressed': suppressed,
      'restored': observe(s),
    });
  });

  test('marker limit and source truncation', () {
    final List<_FakeMarker> many = List<_FakeMarker>.generate(
        5001, (int i) => marker(message: 'm$i'));
    final _ServiceHarness s = _ServiceHarness(markers: many);
    final Map<String, Object?> actual = observe(s);
    actual['liveCount'] = s.service.getLiveMarkers(s.model.uri).length;
    expectTruth('limit', actual);
    expectTruth(
        'sourceTruncated', observe(_ServiceHarness(truncated: true)));
  });

  test('transient model cleanup', () {
    final _ServiceHarness transient = _ServiceHarness(scheme: 'inmemory');
    transient.markerService.markers = <_FakeMarker>[
      marker(resource: uri('inmemory', 'x')),
    ];
    transient.markerService.fire();
    transient.modelService.remove(transient.model);
    expectTruth('removeTransient', observe(transient));

    final _ServiceHarness file =
        _ServiceHarness(model: _FakeModel(uri('file', 'x')));
    file.markerService.markers = <_FakeMarker>[marker(resource: uri('file', 'x'))];
    file.markerService.fire();
    file.modelService.remove(file.model);
    expectTruth('removeFile', observe(file));
  });

  test('decoration range heuristics', () {
    for (final String name in <String>['hint', 'emptyWord', 'maxColumn', 'normal']) {
      final int start;
      final int end;
      final int severity;
      switch (name) {
        case 'hint':
          start = 5; end = 5; severity = MarkerSeverity.Hint;
          break;
        case 'emptyWord':
          start = 5; end = 5; severity = MarkerSeverity.Error;
          break;
        case 'maxColumn':
          start = 1; end = double.maxFinite.toInt(); severity = MarkerSeverity.Error;
          break;
        default:
          start = 2; end = 5; severity = MarkerSeverity.Error;
      }
      final _FakeModel model = _FakeModel(
          uri('file', 'a.ts'), <String>['   const value = 1;'],
          <int, (int, int)>{1: (8, 13)});
      final _ServiceHarness s = _ServiceHarness(
          model: model,
          markers: <_FakeMarker>[
            marker(severity: severity, startColumn: start, endColumn: end),
          ]);
      final List<Object?> calls = (observe(s)['calls'] as List<Object?>);
      final List<Object?> newDecorations =
          (calls[0] as Map<String, Object?>)['newDecorations'] as List<Object?>;
      final Object? range =
          (newDecorations[0] as Map<String, Object?>)['range'];
      expectTruth('range:$name', range);
    }
  });

  test('severity and tag decoration options', () {
    for (final String name in <String>[
      'hint', 'hintUnnecessary', 'hintDeprecated', 'info', 'warning', 'error',
      'errorDeprecated',
    ]) {
      final int severity;
      final List<int> tags;
      switch (name) {
        case 'hint':
        case 'hintUnnecessary':
        case 'hintDeprecated':
          severity = MarkerSeverity.Hint;
          break;
        case 'info':
          severity = MarkerSeverity.Info;
          break;
        case 'warning':
          severity = MarkerSeverity.Warning;
          break;
        default:
          severity = MarkerSeverity.Error;
      }
      tags = name == 'hintUnnecessary'
          ? <int>[MarkerTag.Unnecessary]
          : (name == 'hintDeprecated' || name == 'errorDeprecated'
              ? <int>[MarkerTag.Deprecated]
              : <int>[]);
      final _ServiceHarness s = _ServiceHarness(markers: <_FakeMarker>[
        marker(severity: severity, tags: tags),
      ]);
      final List<Object?> calls = (observe(s)['calls'] as List<Object?>);
      final List<Object?> newDecorations =
          (calls[0] as Map<String, Object?>)['newDecorations'] as List<Object?>;
      final Object? options =
          (newDecorations[0] as Map<String, Object?>)['options'];
      expectTruth('options:$name', options);
    }
  });
}
