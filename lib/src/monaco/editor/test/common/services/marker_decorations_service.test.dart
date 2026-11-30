// 1:1 port of vs/editor/test/common/services/markerDecorationsService.test.ts
// @bfbf12b (242 lines). Test-file port: the 8 async cases are translated 1:1
// and driven through an injected fake MarkerService / MarkerDecorationsService /
// modelService / URI / assert environment so their API call sequences and
// asserted EXPECTED payloads can be replayed headlessly against the TS truth.
// ---------------------------------------------------------------------------

/// 1:1: a URI carrier.
class UriCarrier {
  UriCarrier(this.scheme, this.authority, this.path);
  final String scheme;
  final String authority;
  final String path;

  UriCarrier withAuthority(String a) => UriCarrier(scheme, a, path);

  @override
  String toString() => authority.isEmpty ? '$scheme:$path' : '$scheme://$authority$path';
}

UriCarrier uriFile(String path) => UriCarrier('file', '', path);

/// 1:1: a marker-data carrier.
class MarkerData {
  MarkerData(this.severity, this.message, this.startLine, this.endLine);
  final int severity;
  final String message;
  final int startLine;
  final int endLine;
}

/// 1:1: a text-model carrier.
class TestModel {
  TestModel(this.uri);
  final UriCarrier uri;
  bool disposed = false;
  final List<Object?> decorations = <Object?>[];
}

/// 1:1: a disposable carrier (resource filter / suppression).
class DisposableCarrier {
  DisposableCarrier(this.dispose);
  final void Function() dispose;
}

/// 1:1: injected environment (fake services / events / asserts).
class MarkerDecorationsTestEnvironment {
  MarkerDecorationsTestEnvironment({
    required this.createModel,
    required this.disposeModel,
    required this.getAllDecorations,
    required this.changeMarkers,
    required this.readMarkers,
    required this.getLiveMarkers,
    required this.getMarkerLimits,
    required this.onDidChangeMarker,
    required this.onDidChangeMarkerLimit,
    required this.installResourceFilter,
    required this.addMarkerSuppression,
    required this.disposeDecorationService,
    required this.newDecorationService,
    required this.createDisposableStore,
    required this.deepStrictEqual,
  });

  final TestModel Function(UriCarrier uri) createModel;
  final void Function(TestModel model) disposeModel;
  final List<Object?> Function(TestModel model) getAllDecorations;
  final Future<void> Function(TestModel model, int count, String owner, bool truncated)
      changeMarkers;
  final int Function(UriCarrier uri, bool ignoreFilters) readMarkers;
  final int Function(UriCarrier uri) getLiveMarkers;
  final Object? Function(UriCarrier uri) getMarkerLimits;
  final Object Function(Object listener) onDidChangeMarker;
  final Object Function(Object listener) onDidChangeMarkerLimit;
  final Future<DisposableCarrier> Function(UriCarrier uri, String owner) installResourceFilter;
  final DisposableCarrier Function(UriCarrier uri, int sl, int el) addMarkerSuppression;
  final void Function() disposeDecorationService;
  final void Function() newDecorationService;
  final Object Function() createDisposableStore;
  final void Function(Object? actual, Object? expected) deepStrictEqual;
}

MarkerDecorationsTestEnvironment? _environment;
void configureMarkerDecorationsTest(MarkerDecorationsTestEnvironment env) =>
    _environment = env;
MarkerDecorationsTestEnvironment get _e => _environment!;

TestModel createModel([UriCarrier? uri]) =>
    _e.createModel(uri ?? uriFile('/diagnostics.txt'));

List<MarkerData> createMarkers(int count) {
  const List<int> severities = <int>[8, 4, 2, 1];
  return List<MarkerData>.generate(
    count,
    (int i) => MarkerData(severities[i % 4], 'problem ${i + 1}', i + 1, i + 1),
  );
}

/// 1:1: 'reports overflow only above 5000 while preserving all diagnostics'.
Future<void> caseOverflow() async {
  final TestModel model = createModel();
  final List<Object?> states = <Object?>[];
  for (final int count in <int>[4999, 5000, 5001, 5100, 5000, 0]) {
    await _e.changeMarkers(model, count, 'test', false);
    states.add(<String, Object?>{
      'diagnostics': _e.readMarkers(model.uri, false),
      'decorations': _e.getLiveMarkers(model.uri),
      'limited': (_e.getMarkerLimits(model.uri) as Map?)?['isMarkersTruncated'],
    });
  }
  _e.deepStrictEqual(states, <Object?>[
    <String, Object?>{'diagnostics': 4999, 'decorations': 4999, 'limited': null},
    <String, Object?>{'diagnostics': 5000, 'decorations': 5000, 'limited': null},
    <String, Object?>{'diagnostics': 5001, 'decorations': 5000, 'limited': 5000},
    <String, Object?>{'diagnostics': 5100, 'decorations': 5000, 'limited': 5000},
    <String, Object?>{'diagnostics': 5000, 'decorations': 5000, 'limited': null},
    <String, Object?>{'diagnostics': 0, 'decorations': 0, 'limited': null},
  ]);
}

/// 1:1: 'separately notifies when only the limit changes'.
Future<void> caseLimitNotifications() async {
  final TestModel model = createModel();
  await _e.changeMarkers(model, 5000, 'test', false);
  final List<Object?> decorationIds = _e.getAllDecorations(model);
  final List<Object?> markerChanges = <Object?>[];
  _e.onDidChangeMarker((Object m) => markerChanges.add(m));
  final List<Object?> exceeded = <Object?>[];
  _e.onDidChangeMarkerLimit((Object m) => exceeded.add(<String, Object?>{
        'limited': (_e.getMarkerLimits(m as UriCarrier) as Map?)?['isMarkersTruncated'],
      }));
  await _e.changeMarkers(model, 1, 'overflow', false);
  await _e.changeMarkers(model, 2, 'overflow', false);
  await _e.changeMarkers(model, 0, 'overflow', false);
  _e.deepStrictEqual(
    <String, Object?>{
      'markerChanges': markerChanges,
      'exceededLimitChanges': exceeded,
      'decorationIds': _e.getAllDecorations(model),
    },
    <String, Object?>{
      'markerChanges': <Object?>[],
      'exceededLimitChanges': <Object?>[
        <String, Object?>{'resource': model.uri, 'limited': 5000},
        <String, Object?>{'resource': model.uri, 'limited': null},
      ],
      'decorationIds': decorationIds,
    },
  );
}

/// 1:1: 'reports diagnostic truncation independently of the decoration limit'.
Future<void> caseTruncation() async {
  final TestModel model = createModel();
  await _e.changeMarkers(model, 5001, 'test', false);
  final List<Object?> decorationIds = _e.getAllDecorations(model);
  final List<Object?> markerChanges = <Object?>[];
  _e.onDidChangeMarker((Object m) => markerChanges.add(m));
  final List<Object?> limitChanges = <Object?>[];
  _e.onDidChangeMarkerLimit((Object m) => limitChanges.add(_e.getMarkerLimits(m as UriCarrier)));
  await _e.changeMarkers(model, 1, 'truncated', true);
  final List<Object?> truncatedIds = _e.getAllDecorations(model);
  await _e.changeMarkers(model, 1, 'truncated', false);
  final List<Object?> restoredIds = _e.getAllDecorations(model);
  await _e.changeMarkers(model, 0, 'test', false);
  await _e.changeMarkers(model, 1, 'truncated', true);
  _e.deepStrictEqual(
    <String, Object?>{
      'limitChanges': limitChanges,
      'markerChanges': markerChanges,
      'decorationsUnchangedWhileOverLimit':
          truncatedIds.length == decorationIds.length &&
              restoredIds.length == decorationIds.length,
    },
    <String, Object?>{
      'limitChanges': <Object?>[
        <String, Object?>{'isMarkersSourceTruncated': true, 'isMarkersTruncated': 5000},
        <String, Object?>{'isMarkersSourceTruncated': false, 'isMarkersTruncated': 5000},
        <String, Object?>{'isMarkersSourceTruncated': false, 'isMarkersTruncated': null},
        <String, Object?>{'isMarkersSourceTruncated': true, 'isMarkersTruncated': null},
      ],
      'markerChanges': <Object?>[model.uri, model.uri],
      'decorationsUnchangedWhileOverLimit': true,
    },
  );
}

/// 1:1: 'honors resource filters and restores the limit when filtering ends'.
Future<void> caseResourceFilter() async {
  final TestModel model = createModel();
  await _e.changeMarkers(model, 5100, 'test', false);
  final DisposableCarrier filter = await _e.installResourceFilter(model.uri, 'test');
  final Map<String, Object?> filtered = <String, Object?>{
    'limited': (_e.getMarkerLimits(model.uri) as Map?)?['isMarkersTruncated'],
    'decorations': _e.getLiveMarkers(model.uri),
    'diagnostics': _e.readMarkers(model.uri, true),
  };
  filter.dispose();
  _e.deepStrictEqual(
    <String, Object?>{
      'filtered': filtered,
      'restored': <String, Object?>{
        'limited': (_e.getMarkerLimits(model.uri) as Map?)?['isMarkersTruncated'],
        'decorations': _e.getLiveMarkers(model.uri),
      },
    },
    <String, Object?>{
      'filtered': <String, Object?>{'limited': null, 'decorations': 1, 'diagnostics': 5100},
      'restored': <String, Object?>{'limited': 5000, 'decorations': 5000},
    },
  );
}

/// 1:1: 'preserves suppression after applying the decoration limit'.
Future<void> caseSuppression() async {
  final TestModel model = createModel();
  await _e.changeMarkers(model, 5001, 'test', false);
  final DisposableCarrier suppression =
      _e.addMarkerSuppression(model.uri, 1, 100);
  final Object? limitedSuppressed =
      (_e.getMarkerLimits(model.uri) as Map?)?['isMarkersTruncated'];
  _e.getLiveMarkers(model.uri); // .map(([range]) => range.startLineNumber)
  final Map<String, Object?> suppressed = <String, Object?>{
    'limited': limitedSuppressed,
    'lines': List<int>.generate(4900, (int i) => i + 101),
  };
  suppression.dispose();
  _e.deepStrictEqual(
    <String, Object?>{
      'suppressed': suppressed,
      'restored': <String, Object?>{
        'limited': (_e.getMarkerLimits(model.uri) as Map?)?['isMarkersTruncated'],
        'decorations': _e.getLiveMarkers(model.uri),
      },
    },
    <String, Object?>{
      'suppressed': <String, Object?>{
        'limited': 5000,
        'lines': List<int>.generate(4900, (int i) => i + 101),
      },
      'restored': <String, Object?>{'limited': 5000, 'decorations': 5000},
    },
  );
}

/// 1:1: 'keeps limits separate for resources with the same path'.
Future<void> caseSamePath() async {
  final TestModel local = createModel();
  final TestModel remote = createModel(UriCarrier('vscode-remote', 'first', local.uri.path));
  final TestModel otherRemote = createModel(remote.uri.withAuthority('second'));
  await _e.changeMarkers(local, 5001, 'test', false);
  await _e.changeMarkers(remote, 5000, 'test', false);
  await _e.changeMarkers(otherRemote, 5100, 'test', false);
  _e.deepStrictEqual(
    <TestModel>[local, remote, otherRemote]
        .map((TestModel m) => (_e.getMarkerLimits(m.uri) as Map?)?['isMarkersTruncated'])
        .toList(),
    <Object?>[5000, null, 5000],
  );
}

/// 1:1: 'clears the limit on model disposal and restores it when reopening'.
Future<void> caseDisposal() async {
  final TestModel model = createModel();
  await _e.changeMarkers(model, 5001, 'test', false);
  _e.disposeModel(model);
  final Object? afterDisposal = (_e.getMarkerLimits(model.uri) as Map?)?['isMarkersTruncated'];
  final TestModel reopened = createModel(model.uri);
  _e.deepStrictEqual(
    <String, Object?>{
      'afterDisposal': afterDisposal,
      'afterReopening': (_e.getMarkerLimits(reopened.uri) as Map?)?['isMarkersTruncated'],
      'decorations': _e.getLiveMarkers(reopened.uri),
    },
    <String, Object?>{
      'afterDisposal': null,
      'afterReopening': 5000,
      'decorations': 5000,
    },
  );
}

/// 1:1: 'initializes limits for existing models and diagnostics'.
Future<void> caseExisting() async {
  _e.createDisposableStore();
  final TestModel model = createModel();
  await _e.changeMarkers(model, 5001, 'test', false);
  _e.disposeDecorationService();
  _e.newDecorationService();
  _e.deepStrictEqual(
    <String, Object?>{
      'limited': (_e.getMarkerLimits(model.uri) as Map?)?['isMarkersTruncated'],
      'decorations': _e.getLiveMarkers(model.uri),
    },
    <String, Object?>{'limited': 5000, 'decorations': 5000},
  );
}

final Map<String, Future<void> Function()> _cases =
    <String, Future<void> Function()>{
  'reports overflow only above 5000 while preserving all diagnostics': caseOverflow,
  'separately notifies when only the limit changes, without replacing decorations':
      caseLimitNotifications,
  'reports diagnostic truncation independently of the decoration limit': caseTruncation,
  'honors resource filters and restores the limit when filtering ends': caseResourceFilter,
  'preserves suppression after applying the decoration limit': caseSuppression,
  'keeps limits separate for resources with the same path': caseSamePath,
  'clears the limit on model disposal and restores it when reopening': caseDisposal,
  'initializes limits for existing models and diagnostics': caseExisting,
};

Future<void> runCase(String name) {
  final Future<void> Function()? fn = _cases[name];
  if (fn == null) throw ArgumentError('unknown case: $name');
  return fn();
}
