// 1:1 replay of editor/contrib/color_picker/browser/colorDetector.ts (322 lines)
// against truth produced by tool/ts2dart/_batch764_truth.cjs (real TS + fake
// editor / model / color provider / configuration / debounce / timer / CSS
// services). Each case starts from a fresh _State; numbers are normalized with
// `toDouble()` recursively so JS numbers compare equal to Dart ints/doubles.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/async.dart' as async;
import 'package:semi_design_flutter/src/monaco/base/common/cancellation.dart'
    show CancellationToken, CancellationTokenSource;
import 'package:semi_design_flutter/src/monaco/base/common/color.dart' show RGBA;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/contrib/color_picker/browser/color_detector.dart'
    as target;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch764_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  return value;
}

const int _colorDecorators = 26;
const int _colorDecoratorsLimit = 27;
const int _defaultColorDecorators = 171;
List<Object?> _descRange(Object? range) {
  if (range == null) return <Object?>[];
  final List<Object?> r = range as List<Object?>;
  return <Object?>[r[0], r[1], r[2], r[3]];
}

String _jsNumber(num value) {
  if (value is int) return value.toString();
  final double d = value.toDouble();
  if (d == d.roundToDouble() && d.abs() < 1e21) return d.round().toString();
  return d.toString();
}

Map<String, Object?> _describeColorData(Object? data) {
  if (data == null) return <String, Object?>{};
  final dynamic d = data;
  final dynamic r = d.colorInfo.range;
  final dynamic c = d.colorInfo.color;
  final RGBA rgba = RGBA(
    ((c.red as num) * 255).round(),
    ((c.green as num) * 255).round(),
    ((c.blue as num) * 255).round(),
    c.alpha as num,
  );
  return <String, Object?>{
    'range': <Object?>[r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn],
    'rgba': 'rgba(${_jsNumber(rgba.r)}, ${_jsNumber(rgba.g)}, '
        '${_jsNumber(rgba.b)}, ${_jsNumber(rgba.a)})',
    'provider': d.provider,
  };
}

Map<String, Object?> _describeDeltaDecoration(Object? decoration) {
  final Map<dynamic, dynamic> d = decoration as Map<dynamic, dynamic>;
  final Map<dynamic, dynamic>? options = d['options'] as Map<dynamic, dynamic>?;
  Map<String, Object?>? before;
  final Object? rawBefore = options == null ? null : options['before'];
  if (rawBefore != null) {
    final Map<dynamic, dynamic> b = rawBefore as Map<dynamic, dynamic>;
    before = <String, Object?>{
      'content': b['content'] == '\u00a0' ? 'nbsp' : b['content'],
      'inlineClassName': b['inlineClassName'],
      'inlineClassNameAffectsLetterSpacing':
          b['inlineClassNameAffectsLetterSpacing'],
      'attachedData': identical(b['attachedData'],
              target.ColorDecorationInjectedTextMarker)
          ? 'marker'
          : 'other',
      'widthInEm': b['widthInEm'],
    };
  }
  return <String, Object?>{
    'range': _descRange(d['range']),
    'options': <String, Object?>{
      'description': options == null ? null : options['description'],
      'tag': options == null ? null : options['tag'],
      'before': before,
    },
  };
}

// ---------------------------------------------------------------------------
// Recorded fakes.
// ---------------------------------------------------------------------------

class _Disposable implements IDisposable {
  _Disposable(this.state, this.name, this.callback);

  final _State state;
  final String name;
  final Function callback;
  bool _disposed = false;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final List<Function>? list = state.listeners[name];
    list?.remove(callback);
  }
}

class _Style {
  _Style(this.state);

  final _State state;

  void setProperty(String name, String value) {
    state.styleNode.props[name] = value;
    state.styleSets.add(<Object?>[name, value]);
  }

  void removeProperty(String name) {
    state.styleNode.props.remove(name);
    state.styleRemoves.add(name);
  }
}

class _StyleNode {
  _StyleNode(this.state) : style = _Style(state);

  final Map<String, String> props = <String, String>{};
  final _State state;
  final _Style style;
}

class _TimeoutTimer implements target.ColorDetectorTimeoutTimer {
  _TimeoutTimer(this.state);

  final _State state;
  bool _active = false;
  void Function()? _callback;

  @override
  void cancelAndSet(void Function() runner, num timeout) {
    state.timers.add(<Object?>['set', timeout]);
    _callback = runner;
    _active = true;
    state.timersObjects.add(this);
  }

  @override
  void cancel() {
    state.timers.add(<Object?>['cancel']);
    _active = false;
    _callback = null;
  }

  void fire() {
    if (!_active) return;
    state.timers.add(<Object?>['fire']);
    _active = false;
    final void Function()? cb = _callback;
    _callback = null;
    if (cb != null) cb();
  }
}

class _StopWatch implements target.ColorDetectorStopWatch {
  _StopWatch(this.state);

  final _State state;

  @override
  num elapsed() => state.elapsed;
}

class _ClassRef implements IDisposable {
  _ClassRef(this.state, this.className);

  final _State state;
  final String className;

  @override
  void dispose() => state.classRefs.add(<Object?>[className, 'dispose']);
}

class _RuleFactory implements target.ColorDetectorRuleFactory {
  _RuleFactory(this.state);

  final _State state;

  @override
  Object createClassNameRef(Map<String, Object?> options) {
    final String id = 'cr${state.nextClassId++}';
    state.classRefs.add(<Object?>[id, options['backgroundColor']]);
    return _ClassRef(state, id);
  }

  @override
  void dispose() {}
}

class _Cancelable implements async.CancelablePromise<List<Object?>> {
  _Cancelable(this.state, this.id, this.callback) {
    state.computes.add(<Object?>['create', id]);
    final CancellationToken token = CancellationTokenSource().token;
    _future = Future<List<Object?>>.microtask(() => callback(token)).then(
      (List<Object?> value) {
        state.computes.add(<Object?>['done', id]);
        return value;
      },
      onError: (Object error) {
        state.computes.add(<Object?>['rejected', id]);
        return <Object?>[];
      },
    );
  }

  final _State state;
  final int id;
  final target.ColorDetectorComputeCallback callback;
  late final Future<List<Object?>> _future;
  bool _cancelled = false;

  @override
  void cancel() {
    _cancelled = true;
    state.computes.add(<Object?>['cancel', id]);
  }

  bool get cancelledForReplay => _cancelled;

  @override
  Future<void> get done => _future.then((_) {});

  @override
  Future<R> then<R>(FutureOr<R> Function(List<Object?> value) action,
          {Function? onError}) =>
      _future.then(action, onError: onError);

  @override
  Future<List<Object?>> catchError(Function onError,
          {bool Function(Object error)? test}) =>
      _future.catchError(onError, test: test);

  @override
  Future<List<Object?>> whenComplete(FutureOr<void> Function() action) =>
      _future.whenComplete(action);

  @override
  Stream<List<Object?>> asStream() => _future.asStream();

  @override
  Future<List<Object?>> timeout(Duration timeLimit,
          {FutureOr<List<Object?>> Function()? onTimeout}) =>
      _future.timeout(timeLimit, onTimeout: onTimeout);
}

class _DebounceInformation {
  _DebounceInformation(this.state);

  final _State state;

  num get(Object model) {
    state.debounceGets.add(state.debounceMs);
    return state.debounceMs;
  }

  void update(Object model, num elapsed) =>
      state.debounceUpdates.add(elapsed);
}

class _DebounceService {
  _DebounceService(this.state);

  final _State state;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == Symbol('for')) {
      final List<Object?> args = invocation.positionalArguments;
      final Map<dynamic, dynamic> options = args[2] as Map<dynamic, dynamic>;
      state.debounceFor.add(<Object?>[
        identical(args[0], state.colorProvider),
        args[1],
        options['min'],
      ]);
      return _DebounceInformation(state);
    }
    return super.noSuchMethod(invocation);
  }
}

class _LanguageFeaturesService {
  _LanguageFeaturesService(this.colorProvider);

  final _ColorProvider colorProvider;
}

class _ColorProvider {
  _ColorProvider(this.state);

  final _State state;

  dynamic onDidChange(Function cb) =>
      state.listen('colorProvider.onDidChange', cb);

  bool has(Object model) {
    state.hasChecks++;
    return state.providerHas;
  }
}

class _ConfigurationService {
  _ConfigurationService(this.state);

  final _State state;

  Object? getValue(String key) {
    state.configGets.add(key);
    return state.configByLanguage[key];
  }
}

class _Model {
  _Model(this.state);

  final _State state;

  String getLanguageId() => state.languageId;

  List<Object?> getDecorationsInRange(Object range) {
    final dynamic r = range;
    state.rangeQueries.add(<Object?>[
      r.startLineNumber,
      r.startColumn,
      r.endLineNumber,
      r.endColumn,
    ]);
    final List<Object?> out = <Object?>[];
    state.decorationsInRange.forEach((String id, List<int>? rec) {
      if (rec == null) return;
      if (rec[0] <= (r.startLineNumber as int)
          && rec[2] >= (r.endLineNumber as int)
          && rec[1] <= (r.startColumn as int)
          && rec[3] >= (r.endColumn as int)) {
        out.add(_DecorationCarrier(id));
      }
    });
    return out;
  }
}

class _DecorationCarrier {
  _DecorationCarrier(this.id);

  final String id;
}

class _ChangeAccessor {
  _ChangeAccessor(this.state);

  final _State state;

  List<String> deltaDecorations(List<String> removeIds, List<Object?> additions) {
    final List<String> ids = additions
        .map((_) => 'dec${state.nextDecId++}')
        .toList();
    state.changeDecorations.add(<Object?>[
      removeIds.toList(),
      additions
          .map((Object? a) {
            final Map<dynamic, dynamic> m = a as Map<dynamic, dynamic>;
            return <String, Object?>{
              'range': _descRange(m['range']),
              'optionsTag': identical(m['options'],
                      target.ModelDecorationOptions.EMPTY)
                  ? 'EMPTY'
                  : 'other',
            };
          })
          .toList(),
      ids.toList(),
    ]);
    return ids;
  }
}

class _DecorationsCollection
    implements target.IColorDetectorDecorationsCollection {
  _DecorationsCollection(this.state);

  final _State state;
  final List<Object?> _decorations = <Object?>[];

  @override
  void set(List<Object?> decorations) {
    state.decoratorSets.add(
        decorations.map(_describeDeltaDecoration).toList());
    _decorations
      ..clear()
      ..addAll(decorations);
  }

  @override
  void clear() {
    state.decoratorSets.add(<Object?>[]);
    _decorations.clear();
  }

  @override
  bool has(Object decoration) =>
      _decorations.any((Object? d) => identical(d, decoration));

  @override
  List<Object?> truthSnapshot() =>
      _decorations.map(_describeDeltaDecoration).toList();

  List<Object?> get decorationsForReplay => _decorations;
}

class _Editor {
  _Editor(this.state) : model = _Model(state);

  final _State state;
  final _Model model;

  Object? getModel() => state.modelAvailable ? model : null;

  Object createDecorationsCollection() => _DecorationsCollection(state);

  dynamic onDidChangeModel(Function cb) =>
      state.listen('editor.onDidChangeModel', cb);

  dynamic onDidChangeModelLanguage(Function cb) =>
      state.listen('editor.onDidChangeModelLanguage', cb);

  dynamic onDidChangeConfiguration(Function cb) =>
      state.listen('editor.onDidChangeConfiguration', cb);

  dynamic onDidChangeModelContent(Function cb) =>
      state.listen('editor.onDidChangeModelContent', cb);

  Object? getOption(int key) => state.options[key];

  dynamic changeDecorations(Function cb) => cb(_ChangeAccessor(state));

  void removeDecorations(List<String> ids) =>
      state.removeDecorations.add(ids.toList());

  Object getContainerDomNode() => state.styleNode;

  Object? getContribution(String id) => state.contributions[id];
}

class _State {
  _State() {
    styleNode = _StyleNode(this);
    colorProvider = _ColorProvider(this);
    options = <int, Object?>{
      _colorDecorators: true,
      _colorDecoratorsLimit: 3,
      _defaultColorDecorators: 'auto',
    };
  }

  late final _StyleNode styleNode;
  late final _ColorProvider colorProvider;
  late final Map<int, Object?> options;

  int nextDecId = 1;
  int nextClassId = 1;
  int computeSeq = 0;
  String languageId = 'typescript';
  Map<String, Object?> configByLanguage = <String, Object?>{};
  bool modelAvailable = true;
  bool providerHas = true;
  int hasChecks = 0;
  List<Object?> colors = <Object?>[];
  bool deferColors = false;
  final List<void Function()> deferredResolvers = <void Function()>[];
  Map<String, List<int>?> decorationsInRange = <String, List<int>?>{};
  int debounceMs = 13;
  num elapsed = 7;

  final Map<String, List<Function>> listeners = <String, List<Function>>{};
  final List<Object?> listenerRegistrations = <Object?>[];
  final List<Object?> configGets = <Object?>[];
  final List<Object?> configChanges = <Object?>[];
  int providerChanges = 0;
  int contentChanges = 0;
  final List<Object?> timers = <Object?>[];
  final List<_TimeoutTimer> timersObjects = <_TimeoutTimer>[];
  final List<Object?> computes = <Object?>[];
  final List<Object?> getColorsCalls = <Object?>[];
  final List<Object?> debounceFor = <Object?>[];
  final List<Object?> debounceGets = <Object?>[];
  final List<Object?> debounceUpdates = <Object?>[];
  final List<Object?> changeDecorations = <Object?>[];
  final List<Object?> removeDecorations = <Object?>[];
  final List<Object?> decoratorSets = <Object?>[];
  final List<Object?> classRefs = <Object?>[];
  final List<Object?> styleSets = <Object?>[];
  final List<Object?> styleRemoves = <Object?>[];
  final List<Object?> errors = <Object?>[];
  final List<Object?> rangeQueries = <Object?>[];
  final Map<String, Object?> contributions = <String, Object?>{};
  int emitterFires = 0;

  IDisposable listen(String name, Function cb) {
    (listeners[name] ??= <Function>[]).add(cb);
    listenerRegistrations.add(name);
    return _Disposable(this, name, cb);
  }

  void fire(String name, [List<Object?> args = const <Object?>[]]) {
    for (final Function cb in (listeners[name] ?? <Function>[]).toList()) {
      Function.apply(cb, args);
    }
  }

  Object? configEventHasChanged(int key) => configChanges.contains(key);
}

target.ColorDetectorEnvironment _install(_State state) {
  return target.ColorDetectorEnvironment(
    createCancelablePromise: (target.ColorDetectorComputeCallback callback) =>
        _Cancelable(state, ++state.computeSeq, callback),
    createTimeoutTimer: () => _TimeoutTimer(state),
    createStopWatch: () => _StopWatch(state),
    getColors: (Object provider, Object model, CancellationToken token,
            String defaultEnablement) async {
      state.getColorsCalls
          .add(<Object?>[identical(provider, state.colorProvider), defaultEnablement]);
      if (!state.deferColors) {
        return Future<List<Object?>>.value(state.colors.toList());
      }
      final Completer<List<Object?>> completer = Completer<List<Object?>>();
      state.deferredResolvers.add(() {
        if (!completer.isCompleted) completer.complete(state.colors.toList());
      });
      return completer.future;
    },
    createRuleFactory: (Object editor) => _RuleFactory(state),
    onUnexpectedError: (Object? error) => state.errors.add(error.toString()),
  );
}

// ---------------------------------------------------------------------------
// Fixtures.
// ---------------------------------------------------------------------------

class _RangeCarrier {
  _RangeCarrier(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn);

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;
}

class _ColorCarrier {
  _ColorCarrier(this.red, this.green, this.blue, this.alpha);

  final num red;
  final num green;
  final num blue;
  final num alpha;
}

class _ColorInfoCarrier {
  _ColorInfoCarrier(this.range, this.color);

  final _RangeCarrier range;
  final _ColorCarrier color;
}

class _ColorDataCarrier {
  _ColorDataCarrier(this.colorInfo, this.provider);

  final _ColorInfoCarrier colorInfo;
  final String provider;
}

_ColorInfoCarrier _colorInfo(int line, int column, num red, num green,
        num blue, num alpha) =>
    _ColorInfoCarrier(
      _RangeCarrier(line, column, line, column + 6),
      _ColorCarrier(red, green, blue, alpha),
    );

Object _colorData(int line, int column, num red, num green, num blue,
        num alpha, [String provider = 'p1']) =>
    _ColorDataCarrier(
      _colorInfo(line, column, red, green, blue, alpha),
      provider,
    );

Map<String, Object?> _snapshotNow(_State state, target.ColorDetector detector,
        [Map<String, Object?> extra = const <String, Object?>{}]) =>
    <String, Object?>{
      'env': <String, Object?>{
        'listenerRegistrations': state.listenerRegistrations.toList(),
        'configGets': state.configGets.toList(),
        'configChanges': state.configChanges.toList(),
        'providerChanges': state.providerChanges,
        'contentChanges': state.contentChanges,
        'hasChecks': state.hasChecks,
        'timers': state.timers.toList(),
        'computes': state.computes.toList(),
        'getColorsCalls': state.getColorsCalls.toList(),
        'debounceFor': state.debounceFor.toList(),
        'debounceGets': state.debounceGets.toList(),
        'debounceUpdates': state.debounceUpdates.toList(),
        'changeDecorations': state.changeDecorations.toList(),
        'removeDecorations': state.removeDecorations.toList(),
        'decoratorSets': state.decoratorSets.toList(),
        'classRefs': state.classRefs.toList(),
        'styleSets': state.styleSets.toList(),
        'styleRemoves': state.styleRemoves.toList(),
        'errors': state.errors.toList(),
        'rangeQueries': state.rangeQueries.toList(),
      },
      'state': <String, Object?>{
        ...detector.truthSnapshot(),
        'limitReporter': <String, Object?>{
          'computed': detector.limitReporter.computed,
          'limited': detector.limitReporter.limited,
          'fires': state.emitterFires,
        },
        ...extra,
      },
    };

Future<Map<String, Object?>> _snapshot(_State state,
        target.ColorDetector detector,
        [Map<String, Object?> extra = const <String, Object?>{}]) async {
  await _flush();
  return _snapshotNow(state, detector, extra);
}

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
}

target.ColorDetector _makeDetector(_Editor editor, _State state) {
  final target.ColorDetector detector = target.ColorDetector(
    editor,
    _ConfigurationService(state),
    _LanguageFeaturesService(state.colorProvider),
    _DebounceService(state),
  );
  detector.limitReporter.onDidChange((_) {
    state.emitterFires++;
  });
  return detector;
}

class _ConfigChangeEvent {
  _ConfigChangeEvent(this.state);

  final _State state;

  bool hasChanged(int key) => state.configChanges.contains(key);
}

Future<Map<String, Object?>> _runCase(String name, _State state) async {
  final _Editor editor = _Editor(state);

  switch (name) {
    case 'constructorEnabled':
      state.colors = <Object?>[
        _colorData(1, 1, 1, 0, 0, 1),
        _colorData(3, 5, 0, 0.5, 1, 0.5),
      ];
      return await _snapshot(state, _makeDetector(editor, state));

    case 'constructorDisabled':
      state.options[_colorDecorators] = false;
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      return await _snapshot(state, _makeDetector(editor, state));

    case 'deprecatedConfigDisable':
      state.configByLanguage['typescript'] =
          <String, Object?>{'colorDecorators': <String, Object?>{'enable': false}};
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      return await _snapshot(state, _makeDetector(editor, state));

    case 'deprecatedConfigEnableTrue':
      state.configByLanguage['typescript'] =
          <String, Object?>{'colorDecorators': <String, Object?>{'enable': true}};
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      return await _snapshot(state, _makeDetector(editor, state));

    case 'deprecatedConfigNonObject':
      state.configByLanguage['typescript'] = 'not-an-object';
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      return await _snapshot(state, _makeDetector(editor, state));

    case 'noModel':
      state.modelAvailable = false;
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      return await _snapshot(state, _makeDetector(editor, state));

    case 'noColorProvider':
      state.providerHas = false;
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      return await _snapshot(state, _makeDetector(editor, state));

    case 'limitTruncation':
      state.options[_colorDecoratorsLimit] = 2;
      state.colors = <Object?>[
        _colorData(1, 1, 1, 0, 0, 1),
        _colorData(2, 1, 0, 1, 0, 1),
        _colorData(3, 1, 0, 0, 1, 1),
        _colorData(4, 1, 1, 1, 0, 1),
        _colorData(5, 1, 0.2, 0.4, 0.6, 1),
      ];
      return await _snapshot(state, _makeDetector(editor, state));

    case 'rgbaRoundingAndAlpha':
      state.colors = <Object?>[
        _colorData(2, 3, 0.5001, 0.9999, 0.0049, 0.12345),
        _colorData(4, 7, 1, 0, 0, 0.9996),
      ];
      return await _snapshot(state, _makeDetector(editor, state));

    case 'modelContentTimer':
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      final target.ColorDetector detector = _makeDetector(editor, state);
      await _flush();
      state.fire('editor.onDidChangeModelContent');
      final Map<String, Object?> timerState =
          await _snapshot(state, detector, <String, Object?>{'stage': 'beforeFire'});
      state.timersObjects.last.fire();
      return await _snapshot(state, detector, <String, Object?>{
        'timerState': timerState,
      });

    case 'timerCancelledOnModelChange':
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      final target.ColorDetector detector = _makeDetector(editor, state);
      await _flush();
      state.fire('editor.onDidChangeModelContent');
      state.fire('editor.onDidChangeModel');
      return await _snapshot(state, detector);

    case 'modelChangeRecompute':
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      final target.ColorDetector detector = _makeDetector(editor, state);
      await _flush();
      state.colors = <Object?>[_colorData(2, 1, 0, 1, 0, 1)];
      state.fire('editor.onDidChangeModel');
      return await _snapshot(state, detector);

    case 'modelLanguageChangeRecompute':
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      final target.ColorDetector detector = _makeDetector(editor, state);
      await _flush();
      state.colors = <Object?>[];
      state.fire('editor.onDidChangeModelLanguage');
      return await _snapshot(state, detector);

    case 'providerChangeRecompute':
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      final target.ColorDetector detector = _makeDetector(editor, state);
      await _flush();
      state.providerHas = false;
      state.fire('colorProvider.onDidChange');
      return await _snapshot(state, detector);

    case 'configEnableToggle':
      state.options[_colorDecorators] = false;
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      final target.ColorDetector detector = _makeDetector(editor, state);
      await _flush();
      state.options[_colorDecorators] = true;
      state.configChanges.add(_colorDecorators);
      state.fire('editor.onDidChangeConfiguration',
          <Object?>[_ConfigChangeEvent(state)]);
      await _flush();
      state.configChanges.clear();
      state.configChanges.add(_colorDecorators);
      state.options[_colorDecorators] = false;
      state.fire('editor.onDidChangeConfiguration',
          <Object?>[_ConfigChangeEvent(state)]);
      return await _snapshot(state, detector);

    case 'configLimitChange':
      state.options[_colorDecoratorsLimit] = 3;
      state.colors = <Object?>[
        _colorData(1, 1, 1, 0, 0, 1),
        _colorData(2, 1, 0, 1, 0, 1),
        _colorData(3, 1, 0, 0, 1, 1),
      ];
      final target.ColorDetector detector = _makeDetector(editor, state);
      await _flush();
      state.options[_colorDecoratorsLimit] = 1;
      state.configChanges.add(_colorDecoratorsLimit);
      state.fire('editor.onDidChangeConfiguration',
          <Object?>[_ConfigChangeEvent(state)]);
      return await _snapshot(state, detector);

    case 'stopCancelsPendingCompute':
      state.deferColors = true;
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      final target.ColorDetector detector = _makeDetector(editor, state);
      state.fire('editor.onDidChangeModelContent');
      state.timersObjects.last.fire();
      state.timersObjects.last.fire();
      state.fire('editor.onDidChangeModel');
      final Map<String, Object?> beforeResolve = _snapshotNow(
          state, detector, <String, Object?>{'stage': 'beforeResolve'});
      for (final void Function() resolve in state.deferredResolvers.toList()) {
        resolve();
      }
      return await _snapshot(state, detector, <String, Object?>{
        'beforeResolve': beforeResolve,
      });

    case 'getColorData':
      state.colors = <Object?>[_colorData(2, 1, 1, 0, 0, 1)];
      final target.ColorDetector detector = _makeDetector(editor, state);
      await _flush();
      state.decorationsInRange['dec1'] = <int>[2, 1, 2, 7];
      state.decorationsInRange['dec2'] = <int>[5, 1, 5, 7];
      final Object? found = detector.getColorData(Position(2, 3));
      final Object? missing = detector.getColorData(Position(9, 1));
      state.modelAvailable = false;
      final Object? noModel = detector.getColorData(Position(2, 3));
      return await _snapshot(state, detector, <String, Object?>{
        'getColorData': _describeColorData(found),
        'getColorDataMissing': missing == null ? null : 'non-null',
        'getColorDataNoModel': noModel == null ? null : 'non-null',
      });

    case 'isColorDecoration':
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      final target.ColorDetector detector = _makeDetector(editor, state);
      await _flush();
      final _DecorationsCollection collection =
          detector.colorDecoratorIdsForReplay as _DecorationsCollection;
      final Object own = collection.decorationsForReplay.first as Object;
      final Object foreign = <String, Object?>{
        'range': <Object?>[9, 1, 9, 2],
      };
      return await _snapshot(state, detector, <String, Object?>{
        'isOwn': detector.isColorDecoration(own),
        'isForeign': detector.isColorDecoration(foreign),
      });

    case 'disposeRemovesDecorations':
      state.colors = <Object?>[_colorData(1, 1, 1, 0, 0, 1)];
      final target.ColorDetector detector = _makeDetector(editor, state);
      await _flush();
      detector.dispose();
      return await _snapshot(state, detector);

    case 'staticGet':
      state.colors = <Object?>[];
      final target.ColorDetector detector = _makeDetector(editor, state);
      state.contributions[target.ColorDetector.ID] = detector;
      final target.ColorDetector? found = target.ColorDetector.get(editor);
      return await _snapshot(state, detector, <String, Object?>{
        'staticGetId': found == null ? null : target.ColorDetector.ID,
        'staticGetSame': identical(found, detector),
        'idConstant': target.ColorDetector.ID,
        'recomputeTime': target.ColorDetector.RECOMPUTE_TIME,
        'markerIsObject': true,
      });

    case 'limitReporterOnlyFiresOnChange':
      state.emitterFires += 0; // detector reporter has not fired
      final target.DecoratorLimitReporter reporter =
          target.DecoratorLimitReporter();
      reporter.onDidChange((_) {
        state.emitterFires++;
      });
      reporter.update(0, false);
      reporter.update(4, 2);
      reporter.update(4, 2);
      reporter.update(4, false);
      reporter.update(0, false);
      return await _snapshot(state, _makeDetector(editor, state), <String, Object?>{
        'reporter': <String, Object?>{
          'computed': reporter.computed,
          'limited': reporter.limited,
          'fires': state.emitterFires,
        },
      });

    default:
      throw StateError('unknown truth case: $name');
  }
}

void main() {
  final List<Object?> cases = _truth['cases']! as List<Object?>;
  for (final Object? raw in cases) {
    final List<Object?> entry = raw as List<Object?>;
    final String name = entry[0] as String;
    final Object? expected = _norm(jsonDecode(
      (((entry[1] as Map<String, Object?>)['asserts'] as List<Object?>)[0]
              as List<Object?>)[1] as String,
    ));

    test('case: $name', () async {
      final _State state = _State();
      target.colorDetectorEnvironment = _install(state);
      final Object? actual = _norm(await _runCase(name, state));
      expect(actual, equals(expected), reason: name);
    });
  }
}
