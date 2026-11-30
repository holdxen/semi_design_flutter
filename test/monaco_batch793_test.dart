// Replay test for batch793: languageService.test.ts (test-file port).
// Mirrors tool/ts2dart/_batch793_truth.cjs: a journaling fake LanguageService /
// URI / model-service / store implements the same selection/emitter semantics
// as the TS truth fake, drives the 1:1-translated test bodies, and compares the
// recorded call sequence + asserted EXPECTED payloads against JSON produced
// from the REAL TS test body.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/services/language_service.test.dart'
    as sut;

// ---------------------------------------------------------------------------
// Journaling fakes (mirror the truth harness).
// ---------------------------------------------------------------------------
class _Env {
  final List<Object?> calls = <Object?>[];
  final List<Object?> asserts = <Object?>[];
}

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is String || v is num || v is bool) return v;
  if (v is List) return v.map(_norm).toList();
  if (v is Map<String, Object?>) {
    return v.map<String, Object?>((String k, Object? value) => MapEntry(k, _norm(value)));
  }
  return v.toString();
}

class _Emitter {
  final List<void Function(String)> listeners = <void Function(String)>[];

  Object subscribe(void Function(String) listener) {
    listeners.add(listener);
    final _Emitter self = this;
    return _Subscription(() {
      final int i = self.listeners.indexOf(listener);
      if (i >= 0) self.listeners.removeAt(i);
    });
  }

  void fire(String value) {
    for (final void Function(String) l in listeners.toList()) {
      l(value);
    }
  }

  int get size => listeners.length;
}

class _Subscription {
  _Subscription(this._dispose);
  final void Function() _dispose;
  void dispose() => _dispose();
}

class _Selection {
  _Selection(this.service, String id) : languageId = id;
  final _Service service;
  String languageId;
}

class _Service {
  _Service(this._env);
  final _Env _env;
  final _Emitter emitter = _Emitter();
  final List<_Selection> selections = <_Selection>[];

  _Selection make(String id) {
    final _Selection s = _Selection(this, id);
    selections.add(s);
    return s;
  }

  void applyLanguages(List<sut.LanguageExtensionPoint> languages) {
    final List<Object?> ids = languages.map((sut.LanguageExtensionPoint l) => l.id).toList();
    _env.calls.add(<Object?>['setLanguages', ids]);
    for (final _Selection s in selections) {
      sut.LanguageExtensionPoint? match;
      for (final sut.LanguageExtensionPoint l in languages) {
        if (l.id == s.languageId || l.id == 'testLanguageSelection') {
          match = l;
          break;
        }
      }
      s.languageId = match != null ? match.id : 'plaintext';
      emitter.fire(s.languageId);
    }
  }
}

class _Mutable {
  Object? value;
}

class _Model {
  _Model(this.uri);
  final sut.UriCarrier uri;
}

class _ModelService {}

class _Services {
  _Services(this.languageService, this.modelService);
  final Object languageService;
  final Object modelService;
}

sut.LanguageServiceTestEnvironment _buildEnv(_Env env) {
  const String plaintext = 'plaintext';
  return sut.LanguageServiceTestEnvironment(
    plainTextLanguageId: plaintext,
    newLanguageService: () => _Service(env),
    newTestLanguageService: () => _Service(env),
    createById: (Object service, String id) {
      env.calls.add(<Object?>['createById', id]);
      return (service as _Service).make(id);
    },
    createByMimeType: (Object service, String mime) {
      env.calls.add(<Object?>['createByMimeType', mime]);
      return (service as _Service).make(mime);
    },
    createByFilepathOrFirstLine:
        (Object service, sut.UriCarrier resource, String? firstLine) {
      env.calls.add(<Object?>[
        'createByFilepath',
        resource.value,
        firstLine,
      ]);
      return (service as _Service).make(resource.value);
    },
    setLanguages: (Object service, List<sut.LanguageExtensionPoint> languages) =>
        (service as _Service).applyLanguages(languages),
    disposeLanguageService: (Object service) {
      env.calls.add(<Object?>['lsDispose']);
    },
    selectionLanguageId: (Object selection) => (selection as _Selection).languageId,
    subscribe: (Object selection, sut.SelectionListener listener) {
      final _Selection s = selection as _Selection;
      env.calls.add(<Object?>['sub', s.languageId]);
      return s.service.emitter.subscribe(listener);
    },
    disposeSubscription: (Object subscription) =>
        (subscription as _Subscription).dispose(),
    newMutableDisposable: () => _Mutable(),
    setMutable: (Object mutable, Object subscription) {
      env.calls.add(<Object?>['mutableSet']);
      (mutable as _Mutable).value = subscription;
    },
    clearMutable: (Object mutable) {
      final _Mutable m = mutable as _Mutable;
      if (m.value != null) (m.value as _Subscription).dispose();
      m.value = null;
      env.calls.add(<Object?>['mutableClear']);
    },
    newDisposableStore: () => Object(),
    storeAdd: (Object store, Object value) => value,
    createModelServices: () {
      final Object ls = _Service(env);
      final _ModelService ms = _ModelService();
      return _Services(ls, ms);
    },
    serviceGet: (Object services, String token) => token == 'ILanguageService'
        ? (services as _Services).languageService
        : (services as _Services).modelService,
    createModel: (Object modelService, String text, Object selection,
        sut.UriCarrier resource) {
      env.calls.add(<Object?>['createModel', resource.value]);
      return _Model(resource);
    },
    disposeModel: (Object model) =>
        env.calls.add(<Object?>['disposeModel', (model as _Model).uri.value]),
    getModelsLength: (Object modelService) => 0,
    getListenerCount: (Object service) => (service as _Service).emitter.size,
    strictEqual: (Object? actual, Object? expected) =>
        env.asserts.add(<Object?>['strictEqual', 'EXPECTED', _norm(expected)]),
    deepStrictEqual: (Object? actual, Object? expected) =>
        env.asserts.add(<Object?>['deepStrictEqual', 'EXPECTED', _norm(expected)]),
    assertOk: (bool value) => env.asserts.add(<Object?>['ok', 'EXPECTED']),
  );
}

Object? _runCase(String name) {
  final _Env env = _Env();
  sut.configureLanguageServiceTest(_buildEnv(env));
  sut.runCase(name);
  return <String, Object?>{
    'calls': env.calls,
    'asserts': env.asserts,
  };
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch793_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = pair[1];
  }

  group('batch793 replay', () {
    for (final String name in byName.keys) {
      test(name, () {
        expect(_runCase(name), equals(byName[name]), reason: name);
      });
    }
  });
}
