// 1:1 replay of editorNavigationQuickAccess.ts provider behavior.
// Truth: tool/ts2dart/_batch475_truth.cjs -> batch475_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/cancellation.dart'
    show CancellationToken, CancellationTokenSource;
import '../lib/src/monaco/base/common/event.dart' show Event;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/contrib/quick_access/browser/editor_navigation_quick_access.dart'
    show
        AbstractEditorNavigationQuickAccessProvider,
        IEditorNavigationQuickAccessOptions,
        IQuickAccessTextEditorContext;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch475_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

class _Provider extends AbstractEditorNavigationQuickAccessProvider {
  _Provider([IEditorNavigationQuickAccessOptions? options])
      : super(options ?? IEditorNavigationQuickAccessOptions());

  @override
  Event<void> get onDidActiveTextEditorControlChange =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
          const _NoopDisposable();

  @override
  Object? get activeTextEditorControl => null;

  @override
  IDisposable provideWithTextEditor(IQuickAccessTextEditorContext context,
          Object picker, CancellationToken token, [Object? runOptions]) =>
      const _NoopDisposable();

  @override
  IDisposable provideWithoutTextEditor(Object picker, CancellationToken token) =>
      const _NoopDisposable();
}

class _Picker {
  Object? canAcceptInBackground;
  Object? matchOnLabel;
  Object? matchOnDescription;
  Object? matchOnDetail;
  Object? sortByLabel;
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  test('quick access provider matches the real TS results', () {
    final picker = _Picker();
    _Provider(IEditorNavigationQuickAccessOptions(canAcceptInBackground: true))
        .provide(picker, CancellationTokenSource().token);
    final Map<String, Object?> pickerFlags = <String, Object?>{
      'canAcceptInBackground': picker.canAcceptInBackground,
      'matchOnLabel': picker.matchOnLabel,
      'matchOnDescription': picker.matchOnDescription,
      'matchOnDetail': picker.matchOnDetail,
      'sortByLabel': picker.sortByLabel,
    };

    final List<List<Object?>> calls = <List<Object?>>[];
    final Object editor = _FakeEditor(calls);
    final _Provider provider = _Provider();
    provider.addDecorations(editor, Range(1, 1, 1, 2));
    final List<List<Object?>> afterAdd = calls
        .map((List<Object?> c) => <Object?>[
              c[0],
              (c[1] as List).toList(),
              (c[2] as List).toList(),
            ])
        .toList();
    provider.clearDecorations(editor);
    final List<List<Object?>> finalCalls = calls
        .map((List<Object?> c) => <Object?>[
              c[0],
              (c[1] as List).toList(),
              (c[2] as List).toList(),
            ])
        .toList();

    final Map<String, Object?> actual = <String, Object?>{
      'pickerFlags': pickerFlags,
      'decorations': <String, Object?>{
        'afterAdd': afterAdd,
        'final': finalCalls,
      },
    };

    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}

class _FakeEditor {
  _FakeEditor(this.calls);
  final List<List<Object?>> calls;

  void changeDecorations(void Function(Object accessor) fn) =>
      fn(_Accessor(calls));
}

class _Accessor {
  _Accessor(this.calls);
  final List<List<Object?>> calls;

  List<String> deltaDecorations(List<String> delete, List<Object?> adds) {
    calls.add(<Object?>[
      'delta',
      delete.toList(),
      adds
          .map((Object? a) =>
              ((a as Map)['options'] as Map)['description'] as String)
          .toList(),
    ]);
    return <String>['rangeHighlight', 'overviewRuler'];
  }
}
