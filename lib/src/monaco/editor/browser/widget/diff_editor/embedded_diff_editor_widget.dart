// 1:1 port of
// vscode/src/vs/editor/browser/widget/diff_editor/embeddedDiffEditorWidget.ts
// File-local carriers and replay configurators mirror the truth harness seams.

import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../base/common/objects.dart' show mixin;

final _ReplayState _S = _ReplayState();

class _ReplayState {
  final List<Object?> events = <Object?>[];
  final List<Object?> updates = <Object?>[];
  Object? superOptions;
  List<Object?>? serviceArgs;
  int registrations = 0;
  _ReplayParent? parent;
  EmbeddedDiffEditorWidget? widget;

  void emit(String kind, [Map<String, Object?>? data]) {
    events.add(<String, Object?>{
      'kind': kind,
      ...?data,
    });
  }

  void reset() {
    events.clear();
    updates.clear();
    superOptions = null;
    serviceArgs = null;
    registrations = 0;
    parent = null;
    widget = null;
  }
}

/// File-local replay carrier for the erased `DiffEditorWidget` base.
class DiffEditorWidget {
  DiffEditorWidget(
    Object? domElement,
    Object? options,
    Object? codeEditorWidgetOptions,
    Object? contextKeyService,
    Object? instantiationService,
    Object? codeEditorService,
    Object? accessibilitySignalService,
    Object? editorProgressService,
  ) {
    _S.superOptions = _stable(options);
    _S.serviceArgs = <Object?>[
      contextKeyService,
      instantiationService,
      codeEditorService,
      accessibilitySignalService,
      editorProgressService,
    ].map(_stable).toList();
    _S.emit('super.construct', <String, Object?>{
      'domElement': _stable(domElement),
      'options': _S.superOptions,
      'widgetOptions': _stable(codeEditorWidgetOptions),
      'services': _S.serviceArgs,
    });
  }

  IDisposable register(IDisposable disposable) {
    _S.registrations++;
    _S.emit('super.register', <String, Object?>{
      'disposable': _stable(disposable),
    });
    return disposable;
  }

  void updateOptions(Map<String, Object?>? options) {
    final Object? copy = _stable(options);
    _S.updates.add(copy);
    _S.emit('super.updateOptions', <String, Object?>{'options': copy});
  }
}

class _LabeledDisposable implements IDisposable {
  const _LabeledDisposable(this.label);

  final String label;

  @override
  void dispose() {}
}

class _ReplayParent {
  _ReplayParent(this.label, Map<String, Object?> rawOptions)
      : _rawOptions = rawOptions;

  final String label;
  Map<String, Object?> _rawOptions;
  final List<void Function(Object?)> listeners =
      <void Function(Object?)>[];

  Map<String, Object?> getRawOptions() {
    _S.emit('parent.getRawOptions', <String, Object?>{
      'options': _stable(_rawOptions),
    });
    return _rawOptions;
  }

  Object onDidChangeConfiguration(void Function(Object?) listener) {
    listeners.add(listener);
    _S.emit('parent.onDidChangeConfiguration', <String, Object?>{
      'listenerCount': listeners.length,
    });
    return const _LabeledDisposable('configurationListener');
  }

  void setRawOptions(Map<String, Object?> options) {
    _rawOptions = options;
  }

  void fire(Object? event) {
    _S.emit('parent.fire', <String, Object?>{'event': _stable(event)});
    for (final void Function(Object?) listener in listeners.toList()) {
      listener(event);
    }
  }
}

Map<String, Object?> _parentRawOptions(Object parentEditor) =>
    (parentEditor as dynamic).getRawOptions() as Map<String, Object?>;

/// 1:1: `export class EmbeddedDiffEditorWidget extends DiffEditorWidget`.
class EmbeddedDiffEditorWidget extends DiffEditorWidget {
  EmbeddedDiffEditorWidget(
    Object? domElement,
    Map<String, Object?> options,
    Object? codeEditorWidgetOptions,
    Object parentEditor,
    Object? contextKeyService,
    Object? instantiationService,
    Object? codeEditorService,
    Object? accessibilitySignalService,
    Object? editorProgressService,
  ) : super(
          domElement,
          _parentRawOptions(parentEditor),
          codeEditorWidgetOptions,
          contextKeyService,
          instantiationService,
          codeEditorService,
          accessibilitySignalService,
          editorProgressService,
        ) {
    _parentEditor = parentEditor;
    _overwriteOptions = options;

    super.updateOptions(_overwriteOptions);

    _parentConfigurationListener =
        (parentEditor as dynamic).onDidChangeConfiguration(
      (dynamic e) => _onParentConfigurationChanged(e),
    ) as IDisposable;
    register(_parentConfigurationListener);
  }

  late final Object _parentEditor;
  late final Map<String, Object?> _overwriteOptions;
  late final IDisposable _parentConfigurationListener;

  /// 1:1: `getParentEditor(): ICodeEditor`.
  Object getParentEditor() => _parentEditor;

  /// 1:1: `_onParentConfigurationChanged(e: ConfigurationChangedEvent): void`.
  void _onParentConfigurationChanged(Object? e) {
    super.updateOptions(_parentRawOptions(_parentEditor));
    super.updateOptions(_overwriteOptions);
  }

  /// 1:1: `override updateOptions(newOptions: IEditorOptions): void`.
  @override
  void updateOptions(Map<String, Object?>? newOptions) {
    _S.emit('objects.mixin', <String, Object?>{
      'overwrite': true,
      'source': _stable(newOptions),
    });
    mixin(_overwriteOptions, newOptions, true);
    super.updateOptions(_overwriteOptions);
  }
}

Object? _stable(Object? value) {
  if (value == null || value is String || value is num || value is bool) {
    return value;
  }
  if (value is _ReplayParent) return value.label;
  if (value is _LabeledDisposable) return value.label;
  if (value is Map) {
    final Map<String, Object?> result = <String, Object?>{};
    final List<String> keys = value.keys
        .map((Object? key) => key.toString())
        .toList()
      ..sort();
    for (final String key in keys) {
      result[key] = _stable(value[key]);
    }
    return result;
  }
  if (value is List) return value.map(_stable).toList();
  return value.toString();
}

Map<String, Object?>? _map(Object? value) {
  if (value is! Map) return null;
  final Map<Object?, Object?> source = value.cast<Object?, Object?>();
  return <String, Object?>{
    for (final MapEntry<Object?, Object?> entry in source.entries)
      entry.key as String: _mapValue(entry.value),
  };
}

Object? _mapValue(Object? value) {
  if (value is Map) return _map(value);
  if (value is List) return value.map(_mapValue).toList();
  return value;
}

Map<String, Object?> _snapshot(String label) {
  final _ReplayState state = _S;
  final Map<String, Object?> value = <String, Object?>{
    'label': label,
    'trace': state.events.toList(),
    'state': <String, Object?>{
      'superOptions': state.superOptions,
      'serviceArgs': state.serviceArgs ?? <Object?>[],
      'updates': state.updates.toList(),
      'registrations': state.registrations,
      'listeners': state.parent?.listeners.length ?? 0,
      'parent': state.widget == null
          ? null
          : _stable(state.widget!.getParentEditor()),
      'overwriteOptions': state.widget == null
          ? null
          : _stable(state.widget!._overwriteOptions),
      'rawOptions':
          state.parent == null ? null : _stable(state.parent!._rawOptions),
    },
  };
  state.events.clear();
  return value;
}

Map<String, Object?> _runScenario(Map<String, dynamic> config) {
  _S.reset();
  final List<Object?> snapshots = <Object?>[];
  for (final Object? rawStep in (config['steps'] as List?) ?? <Object?>[]) {
    final Map<String, Object?> step = _map(rawStep) ?? <String, Object?>{};

    if (step.containsKey('construct')) {
      final Map<String, Object?> spec =
          _map(step['construct']) ?? <String, Object?>{};
      _S.parent = _ReplayParent(
        (spec['parent'] as String?) ?? 'parent',
        _map(spec['rawOptions']) ?? <String, Object?>{},
      );
      final List<Object?> given =
          (spec['services'] as List?)?.cast<Object?>() ?? <Object?>[];
      final List<Object?> services = <Object?>[
        for (int i = 0; i < 5; i++) i < given.length ? given[i] : null,
      ];
      _S.widget = EmbeddedDiffEditorWidget(
        spec['dom'] ?? 'dom',
        _map(spec['options']) ?? <String, Object?>{},
        spec['widgetOptions'] ?? 'widgetOptions',
        _S.parent!,
        services[0],
        services[1],
        services[2],
        services[3],
        services[4],
      );
    }
    if (step.containsKey('setParentOptions')) {
      final Map<String, Object?> options =
          _map(step['setParentOptions']) ?? <String, Object?>{};
      _S.parent!.setRawOptions(options);
      _S.emit('setParentOptions', <String, Object?>{
        'options': _stable(options),
      });
    }
    if (step.containsKey('fireConfig')) {
      final Object event =
          _map((step['fireConfig'] as Map?)?['event']) ?? <String, Object?>{};
      _S.parent!.fire(event);
    }
    if (step['getParentEditor'] == true) {
      final Object parent = _S.widget!.getParentEditor();
      _S.emit('getParentEditor', <String, Object?>{
        'parent': _stable(parent),
      });
    }
    if (step.containsKey('updateOptions')) {
      _S.widget!.updateOptions(_map(step['updateOptions']));
    }
    snapshots.add(_snapshot(step['label'] as String));
  }
  return <String, Object?>{'snapshots': snapshots};
}

Map<String, Object?> replayScenario(
    String category, Map<String, dynamic> config) {
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>['EmbeddedDiffEditorWidget'],
      };
    case 'scenario':
      return _runScenario(config);
    default:
      throw StateError('unknown category $category');
  }
}
