// batch942 — replay of tool/ts2dart/_batch942_truth.json, recorded from the
// real `abstractCodeEditorService.ts` `ModelTransientSettingWatcher`,
// `RefCountedStyleSheet` and `GlobalStyleSheet` classes.
//
// The Dart side drives the **real port** and compares every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/browser/services/abstract_code_editor_service.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch942_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakeModel {
  final List<void Function()> _listeners = <void Function()>[];

  Object onWillDispose(void Function() fn) {
    _listeners.add(fn);
    return _NoopDisposable();
  }

  void fireWillDispose() {
    for (final void Function() fn in _listeners) {
      fn();
    }
  }
}

class _NoopDisposable implements IDisposable {
  @override
  void dispose() {}
}

/// Minimal concrete service so the sheet's parent callbacks work.
class _FakeService extends AbstractCodeEditorService {
  final List<String> removedEditorIds = <String>[];

  @override
  dynamic getActiveCodeEditor() => null;

  @override
  void removeEditorStyleSheets(String editorId) {
    removedEditorIds.add(editorId);
    super.removeEditorStyleSheets(editorId);
  }
}

class _StyleElement {
  final List<String> rules = <String>[];
  bool removed = false;
  bool get isRemoved => removed;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch942 abstractCodeEditorService (truth replay)', () {
    test('ModelTransientSettingWatcher matches truth', () {
      final List<String> removed = <String>[];
      final ModelTransientSettingWatcher watcher = ModelTransientSettingWatcher(
        'file:///a.ts',
        _FakeModel(),
        removeWatcher: (ModelTransientSettingWatcher w) => removed.add(w.uri),
      );

      for (final Object? raw in truth['watcher']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String step = c['step']! as String;

        switch (step) {
          case 'set-a':
            watcher.set('a', 1);
          case 'set-b':
            watcher.set('b', 'x');
          case 'overwrite-a':
            watcher.set('a', 2);
          case 'set-null':
            watcher.set('c', null);
        }

        final Object? keysRaw = c['keys'];
        final List<Object?> expectedKeys =
            keysRaw == null ? <Object?>[] : (keysRaw as List<Object?>);
        expect(watcher.keys(), expectedKeys.cast<String>(),
            reason: '$step.keys');

        if (step == 'set-a' ||
            step == 'set-b' ||
            step == 'overwrite-a' ||
            step == 'set-null') {
          final Object? expectedGet = c['get'];
          final String key = step == 'set-a' || step == 'overwrite-a'
              ? 'a'
              : step == 'set-b'
                  ? 'b'
                  : 'c';
          expect(watcher.get(key), expectedGet, reason: '$step.get');
        }
      }
      expect(watcher.get('zzz'), isNull);
    });

    test('ModelTransientSettingWatcher registers a dispose callback', () {
      final List<String> removed = <String>[];
      final _FakeModel model = _FakeModel();
      ModelTransientSettingWatcher(
        'file:///b.ts',
        model,
        removeWatcher: (ModelTransientSettingWatcher w) => removed.add(w.uri),
      );
      model.fireWillDispose();
      expect(removed, <String>['file:///b.ts']);
    });

    test('RefCountedStyleSheet ref/unref matches truth', () {
      final _FakeService parent = _FakeService();
      final _StyleElement element = _StyleElement();
      final RefCountedStyleSheet sheet =
          RefCountedStyleSheet(parent, 'editor-1', element);

      final List<Object?> steps = truth['sheets']! as List<Object?>;
      for (final Object? raw in steps) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String step = c['step']! as String;

        switch (step) {
          case 'ref-twice':
            sheet.ref();
            sheet.ref();
          case 'unref-once':
            sheet.unref();
          case 'unref-twice':
            sheet.unref();
          case 'insert-rule':
            sheet.insertRule('.sel', 'color: red;');
        }

        if (c['refCount'] != null) {
          expect(sheet.refCount, c['refCount'], reason: '$step.refCount');
        }
        if (c['removed'] != null && step != 'insert-rule') {
          expect(element.isRemoved, c['removed'], reason: '$step.removed');
        }
        if (c['parentRemoved'] != null) {
          expect(parent.removedEditorIds, c['parentRemoved'],
              reason: '$step.parentRemoved');
        }
        if (step == 'insert-rule') {
          expect(element.rules, c['rules'], reason: 'insert-rule.rules');
        }
      }
    });

    test('GlobalStyleSheet ref/unref are no-ops and rules are applied', () {
      final _StyleElement element = _StyleElement();
      final GlobalStyleSheet sheet = GlobalStyleSheet(element);
      sheet.ref();
      sheet.unref();
      sheet.insertRule('.g', 'color: blue;');
      expect(element.isRemoved, isFalse);
      expect(element.rules, <String>['.g { color: blue; }']);
    });
  });
}
