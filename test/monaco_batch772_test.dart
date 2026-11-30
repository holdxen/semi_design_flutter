// 1:1 replay of editor/contrib/inline_completions/browser/view/inline_edits/inlineEditsNewUsers.ts
// (173 lines) against truth produced by tool/ts2dart/_batch772_truth.cjs (real
// TS + fake storage / configuration / observable / lifecycle / indicator /
// collapsed-view modules). Each case starts from a fresh _State; numbers are
// normalized with `toDouble()` recursively so JS numbers compare equal to
// Dart ints/doubles.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/errors.dart'
    show BugIndicatingError;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show IObservable, ISettableObservable, observableValue;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_new_users.dart'
    as target;

const String _key = 'inlineEditsGutterIndicatorUserKind';
const String _debugSetting = 'editor.inlineSuggest.edits.resetNewUserExperience';

final List<Object?> _truthCases =
    (jsonDecode(File('tool/ts2dart/batch772_truth.json').readAsStringSync())
            as Map)['cases'] as List<Object?>;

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

bool _bool(Map<Object?, Object?> map, String key) => map[key] == true;

String? _string(Map<Object?, Object?> map, String key) =>
    map[key] == null ? null : map[key] as String;

Future<void> _flush() => Future<void>.delayed(Duration.zero);

IDisposable _disposable(void Function() fn) => _FakeDisposable(fn);

class _FakeDisposable implements IDisposable {
  _FakeDisposable(this._fn);
  final void Function() _fn;
  bool _disposed = false;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _fn();
  }
}

class _FakeIdentity {
  _FakeIdentity(this.id);
  final String id;
}

class _FakeInlineCompletion {
  _FakeInlineCompletion(this.id) : identity = _FakeIdentity(id);
  final String id;
  final _FakeIdentity identity;
}

class _FakeInlineEdit {
  _FakeInlineEdit(this.id) : inlineCompletion = _FakeInlineCompletion(id);
  final String id;
  final _FakeInlineCompletion inlineCompletion;
}

class _FakeModel {
  _FakeModel(this.state, this.id) : inlineEdit = _FakeInlineEdit(id);

  final _State state;
  final String id;
  final _FakeInlineEdit inlineEdit;

  final List<void Function()> listeners = <void Function()>[];

  IDisposable onDidAccept(void Function() cb) {
    listeners.add(cb);
    return _disposable(() => listeners.remove(cb));
  }
}

class _FakeIndicator {
  _FakeIndicator(this.state, this.id, bool visible, bool hovered)
      : isVisible = observableValue<Object?, Object?>('isVisible:$id', visible),
        isHoveredOverIcon =
            observableValue<Object?, Object?>('isHoveredOverIcon:$id', hovered);

  final _State state;
  final String id;
  final ISettableObservable<Object?, Object?> isVisible;
  final ISettableObservable<Object?, Object?> isHoveredOverIcon;

  Future<void> triggerAnimation() async {
    state.journal.add(<Object?>['animation', id]);
  }
}

class _FakeCollapsedView {
  _FakeCollapsedView(this.state, bool visible)
      : isVisible =
            observableValue<Object?, Object?>('collapsedVisible', visible);

  final _State state;
  final ISettableObservable<Object?, Object?> isVisible;

  void triggerAnimation() {
    state.journal.add(<Object?>['collapsedAnimation']);
  }
}

class _FakeConfigEvent {
  _FakeConfigEvent(this.setting);
  final String setting;

  bool affectsConfiguration(String key, [Object? overrides]) => key == setting;
}

class _State {
  _State(Map<Object?, Object?> setup) {
    config[_debugSetting] = _bool(setup, 'configValue');
    final String? initialKind = _string(setup, 'initialUserKind');
    if (initialKind != null) storage[_key] = initialKind;

    final String? modelId = _string(setup, 'modelId');
    model = modelId == null ? null : _FakeModel(this, modelId);
    modelObs = observableValue<Object?, Object?>('model', model);

    final String? indicatorId = _string(setup, 'indicatorId');
    indicator = indicatorId == null
        ? null
        : _FakeIndicator(this, indicatorId, _bool(setup, 'indicatorVisible'),
            _bool(setup, 'hovered'));
    indicatorObs = observableValue<Object?, Object?>('indicator', indicator);

    collapsedView = _FakeCollapsedView(this, _bool(setup, 'collapsedVisible'));
  }

  final List<Object?> journal = <Object?>[];
  final Map<Object?, Object?> storage = <Object?, Object?>{};
  final Map<Object?, Object?> config = <Object?, Object?>{};
  final List<void Function(dynamic event)> configListeners =
      <void Function(dynamic event)>[];

  _FakeModel? model;
  _FakeIndicator? indicator;
  late final _FakeCollapsedView collapsedView;
  late final ISettableObservable<Object?, Object?> modelObs;
  late final ISettableObservable<Object?, Object?> indicatorObs;

  Object? get(String key, int scope, Object? fallback) {
    final Object? value = storage.containsKey(key) ? storage[key] : fallback;
    journal.add(<Object?>['storageGet', key, scope, fallback, value]);
    return value;
  }

  void store(String key, Object? value, int scope, int target) {
    storage[key] = value;
    journal.add(<Object?>['storageStore', key, value, scope, target]);
  }

  void remove(String key, int scope) {
    storage.remove(key);
    journal.add(<Object?>['storageRemove', key, scope]);
  }

  Object? getValue(String key) {
    final Object? value = config[key] == true;
    journal.add(<Object?>['configGetValue', key, value]);
    return value;
  }

  IDisposable onDidChangeConfiguration(void Function(dynamic event) cb) {
    configListeners.add(cb);
    journal.add(<Object?>['configOnDidChangeConfiguration']);
    return _disposable(() => configListeners.remove(cb));
  }

  void fireConfig(String setting, bool value) {
    config[setting] = value;
    journal.add(<Object?>['configFire', setting, value]);
    final _FakeConfigEvent event = _FakeConfigEvent(setting);
    for (final void Function(dynamic event) cb in configListeners.toList()) {
      cb(event);
    }
  }

  Future<void> timeout(int millis) async {
    journal.add(<Object?>['timeout', millis]);
  }
}

Future<void> _applyStep(
  _State state,
  target.InlineEditsOnboardingExperience instance,
  Map<Object?, Object?> step,
) async {
  switch (step['op']) {
    case 'setModel':
      final String? id = _string(step, 'model');
      state.model = id == null ? null : _FakeModel(state, id);
      state.modelObs.set(state.model, null, null);
      break;
    case 'setIndicator':
      final String? id = _string(step, 'indicator');
      state.indicator = id == null
          ? null
          : _FakeIndicator(
              state,
              id,
              _bool(step, 'visible'),
              false,
            );
      state.indicatorObs.set(state.indicator, null, null);
      break;
    case 'setIndicatorVisible':
      state.indicator?.isVisible.set(_bool(step, 'value'), null, null);
      break;
    case 'setHovered':
      state.indicator?.isHoveredOverIcon.set(_bool(step, 'value'), null, null);
      break;
    case 'accept':
      final _FakeModel? model = state.model;
      if (model != null) {
        for (final void Function() cb in model.listeners.toList()) {
          cb();
        }
      }
      break;
    case 'setCollapsedVisible':
      state.collapsedView.isVisible.set(_bool(step, 'value'), null, null);
      break;
    case 'fireConfig':
      state.fireConfig(_string(step, 'setting')!, _bool(step, 'value'));
      break;
    case 'dispose':
      instance.dispose();
      state.journal.add(<Object?>['dispose']);
      break;
    case 'setFirstTime':
      try {
        instance.setNewUserType(target.UserKind.firstTime);
      } on BugIndicatingError catch (e) {
        state.journal.add(<Object?>['bugIndicatingError', e.message]);
      }
      break;
    default:
      fail('unknown step: $step');
  }
  await _flush();
}

void main() {
  for (final Object? rawCase in _truthCases) {
    final Map<Object?, Object?> truthCase = rawCase as Map<Object?, Object?>;
    final String name = truthCase['name'] as String;
    final Map<Object?, Object?> setup =
        truthCase['setup'] as Map<Object?, Object?>;
    final List<Object?> steps = truthCase['steps'] as List<Object?>;

    test('batch772 $name', () async {
      final _State state = _State(setup);
      final target.InlineEditsOnboardingExperience instance =
          target.InlineEditsOnboardingExperience(
        state.modelObs as IObservable<Object?>,
        state.indicatorObs as IObservable<Object?>,
        state.collapsedView,
        state,
        state,
        timeoutFn: state.timeout,
      );
      await _flush();
      for (final Object? rawStep in steps) {
        await _applyStep(
          state,
          instance,
          rawStep as Map<Object?, Object?>,
        );
      }

      final Map<Object?, Object?> actual = <Object?, Object?>{
        'journal': state.journal,
        'snapshot': <Object?, Object?>{
          'storage': state.storage[_key],
          'setupDone': instance.setupDone.get() == true,
          'activeId': instance.activeCompletionId.get(),
        },
      };
      final Map<Object?, Object?> expected = <Object?, Object?>{
        'journal': truthCase['journal'],
        'snapshot': truthCase['snapshot'],
      };
      expect(_norm(actual), equals(_norm(expected)));
    });
  }
}
