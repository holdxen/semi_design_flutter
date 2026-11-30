// 1:1 replay of inlineProgress.ts against TS truth.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_progress/browser/inline_progress.dart'
    as progress;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch696_truth.json').readAsStringSync())
        as Map<String, Object?>;

Map<String, List<Object?>> _cases() {
  final Map<String, List<Object?>> out = <String, List<Object?>>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> pair = raw as List<Object?>;
    out[pair[0] as String] =
        ((pair[1] as Map<String, Object?>)['asserts'] as List<Object?>)
            .cast<Object?>();
  }
  return out;
}

class _Decorations {
  final List<Object?> value = <Object?>[];
  List<Object?> set(List<Object?> edits) {
    value
      ..clear()
      ..addAll(edits);
    return List<Object?>.filled(edits.length, 'id');
  }

  void clear() => value.clear();
}

class _Editor {
  _Editor() : decorations = _Decorations();
  final List<Object> widgets = <Object>[];
  final List<String> layouts = <String>[];
  final _Decorations decorations;
  void addContentWidget(Object widget) => widgets.add(widget);
  void layoutContentWidget(Object widget) =>
      layouts.add((widget as progress.InlineProgressWidget).getId());
  void removeContentWidget(Object widget) => widgets.remove(widget);
  Object getOption(Object id) => 20;
  Object onDidChangeConfiguration(dynamic cb) => DisposableStub();
  Object createDecorationsCollection() => decorations;
}

class DisposableStub implements IDisposable {
  @override
  void dispose() {}
}

class _Instantiation {
  Object createInstance(Type type, List<Object?> args) {
    if (type == progress.InlineProgressWidget) {
      return progress.InlineProgressWidget(
        args[0] as String,
        args[1],
        args[2] as dynamic,
        args[3] as String,
        args[4],
      );
    }
    throw StateError('unexpected type $type');
  }
}

class _InstantiationBridge {
  _InstantiationBridge(this.inner);
  final _Instantiation inner;
  Object createInstance(Type type, Object arg1, Object arg2, Object arg3,
          Object arg4, Object arg5) =>
      inner.createInstance(type, <Object?>[arg1, arg2, arg3, arg4, arg5]);
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<progress.InlineProgressElement> elements;
  setUp(() {
    elements = <progress.InlineProgressElement>[];
    progress.inlineProgressCreateElement = (String selector) {
      final progress.InlineProgressElement e =
          progress.InlineProgressElement(selector);
      elements.add(e);
      return e;
    };
    progress.inlineProgressAddClickListener = (node, handler) {
      node.clickHandlers.add(handler);
      return null;
    };
  });

  test('show then clear', () async {
    final _Editor editor = _Editor();
    final progress.InlineProgressManager manager =
        progress.InlineProgressManager('test', editor, _InstantiationBridge(_Instantiation()));
    final Completer<String> completer = Completer<String>();
    final Future<String> running = manager.showWhile(
      Position(1, 1),
      'working',
      completer.future,
      _Delegate(),
      1,
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final List<Object?> actual = <Object?>[
      editor.widgets.length,
      editor.decorations.value.length,
      elements.length,
      (editor.widgets.single as progress.InlineProgressWidget).getId(),
      (((editor.widgets.single as progress.InlineProgressWidget).getPosition()
              as Map<String, Object?>)['preference'] as List<int>)[0],
    ];
    completer.complete('done');
    actual.add(await running);
    actual.add(editor.widgets.length);
    actual.add(editor.decorations.value.length);
    expect(
      actual.map((Object? v) => <Object?>['val', v.toString()]).toList(),
      equals(expected['show then clear']),
    );
    manager.dispose();
  });

  test('promise finishes before delay', () async {
    final _Editor editor = _Editor();
    final progress.InlineProgressManager manager =
        progress.InlineProgressManager('test', editor, _InstantiationBridge(_Instantiation()));
    final String result = await manager.showWhile(
      Position(1, 1),
      'fast',
      Future<String>.value('ok'),
      _Delegate(),
      50,
    );
    expect(
      <Object?>[result, editor.widgets.length, editor.decorations.value.length]
          .map((Object? v) => <Object?>['val', v.toString()])
          .toList(),
      equals(expected['promise finishes before delay']),
    );
    manager.dispose();
  });

  test('overlapping operations', () async {
    final _Editor editor = _Editor();
    final progress.InlineProgressManager manager =
        progress.InlineProgressManager('test', editor, _InstantiationBridge(_Instantiation()));
    final Completer<String> first = Completer<String>();
    final Future<String> runFirst = manager.showWhile(
      Position(1, 1), 'first', first.future, _Delegate(), 1);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final List<Object?> actual = <Object?>[editor.widgets.length];
    await manager.showWhile(
      Position(2, 1),
      'second',
      Future<String>.value('s'),
      _Delegate(),
      1,
    );
    actual.add(editor.widgets.length);
    actual.add(editor.decorations.value.length);
    first.complete('f');
    actual.add(await runFirst);
    actual.add(editor.widgets.length);
    expect(
      actual.map((Object? v) => <Object?>['val', v.toString()]).toList(),
      equals(expected['overlapping operations']),
    );
    manager.dispose();
  });

  test('click cancels', () async {
    final _Editor editor = _Editor();
    final progress.InlineProgressManager manager =
        progress.InlineProgressManager('test', editor, _InstantiationBridge(_Instantiation()));
    final Completer<String> completer = Completer<String>();
    final Future<String> running = manager.showWhile(
      Position(1, 1), 'cancel', completer.future, _Delegate(), 1);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final progress.InlineProgressElement root =
        elements.firstWhere((progress.InlineProgressElement e) =>
            e.selector == '.inline-progress-widget');
    root.clickHandlers.first(null);
    final int cancelled = (editor.widgets.single as progress.InlineProgressWidget)
        .delegate.cancelled;
    completer.complete('x');
    await running;
    expect(
      <Object?>[cancelled, editor.widgets.length]
          .map((Object? v) => <Object?>['val', v.toString()])
          .toList(),
      equals(expected['click cancels']),
    );
    manager.dispose();
  });
}

class _Delegate {
  int cancelled = 0;
  void cancel() => cancelled++;
}
