// 1:1 replay of multiDiffEditorLogging.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Emitter, Event;
import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show IObservable, observableValue;
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
import 'package:semi_design_flutter/src/monaco/platform/log/common/log.dart'
    show ILogServiceType, LogLevel;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/multi_diff_editor/multi_diff_editor_logging.dart'
    as logging;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch694_truth.json').readAsStringSync())
        as Map<String, Object?>;

class _FakeLogService implements ILogServiceType {
  _FakeLogService(this.level);
  int level;
  final List<String> traces = <String>[];
  final Emitter<int> _emitter = Emitter<int>();
  @override
  Event<int> get onDidChangeLogLevel => _emitter.event;
  @override
  int getLevel() => level;
  @override
  void setLevel(int value) => level = value;
  @override
  void trace(String message, [List<Object?> args = const <Object?>[]]) =>
      traces.add(message);
  @override
  void debug(String message, [List<Object?> args = const <Object?>[]]) {}
  @override
  void info(String message, [List<Object?> args = const <Object?>[]]) {}
  @override
  void warn(Object message, [List<Object?> args = const <Object?>[]]) {}
  @override
  void error(Object message, [List<Object?> args = const <Object?>[]]) {}
  @override
  void flush() {}
  @override
  void dispose() => _emitter.dispose();
}

IObservable<T> _obs<T>(T value) =>
    observableValue<T, Object?>('test', value);

class _ViewModel {
  _ViewModel(this.isLoading);
  final IObservable<bool> isLoading;
}

class _Item implements logging.ILoggedDiffItem {
  _Item(this.key, this.label, bool collapsed, num height)
      : collapsed = _obs(collapsed),
        contentHeight = _obs(height);
  final String key;
  final String label;
  @override
  final IObservable<bool> collapsed;
  @override
  final IObservable<num> contentHeight;
  @override
  String getKey() => key;
  @override
  String getLabel() => label;
}

Map<String, List<Object?>> _cases() {
  final Map<String, List<Object?>> out = <String, List<Object?>>{};
  final Map<String, Object?> raw = _truth;
  for (final Object? entry in (raw['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    out[pair[0] as String] =
        ((pair[1] as Map<String, Object?>)['asserts'] as List<Object?>)
            .cast<Object?>();
  }
  return out;
}

List<Object?> _vals(List<Object?> values) =>
    <Object?>['vals', jsonEncode(values)];

void main() {
  final Map<String, List<Object?>> expected = _cases();

  test('official logging helpers replayed against TS truth', () {
    final List<Object?> formatUriActual = <Object?>[
      logging.formatUri(null),
      logging.formatUri(URI.parse('file:///a/b.txt')),
      logging.formatUri(URI.parse('changes-multi-diff-source:?x=1')),
      logging.formatUri(URI.parse('file:///')),
    ].map((Object? v) => <Object?>['val', v.toString()]).toList();
    expect(formatUriActual, equals(expected['formatUri']));

    final List<Object?> formatKeyActual = <Object?>[
      logging.formatDiffItemKey(null),
      logging.formatDiffItemKey(
          jsonEncode(<Object?>['file:///a.txt', 'file:///b.txt'])),
      logging.formatDiffItemKey(
          jsonEncode(<Object?>[
            'file:///a.txt',
            null,
          ])),
      logging.formatDiffItemKey('not-json'),
    ].map((Object? v) => <Object?>['val', v.toString()]).toList();
    expect(formatKeyActual, equals(expected['formatDiffItemKey']));
  });

  test('logger replayed against TS truth', () {
    final _FakeLogService disabled = _FakeLogService(LogLevel.Info);
    logging.MultiDiffEditorLogger(disabled).log('hello', <String, Object?>{'a': 1});
    expect(<Object?>[_vals(disabled.traces)], equals(expected['log disabled']));

    final _FakeLogService enabled = _FakeLogService(LogLevel.Trace);
    final logging.MultiDiffEditorLogger logger =
        logging.MultiDiffEditorLogger(enabled);
    logger.log('plain');
    logger.log('data', <String, Object?>{
      'str': 'x',
      'num': 1.234,
      'uri': URI.parse('file:///a/b.txt'),
      'arr': <Object?>[1, 'a'],
      'obj': <String, Object?>{'k': 1},
      'undef': null,
    });
    expect(<Object?>[_vals(enabled.traces)],
        equals(expected['log data formatting']));

    final _FakeLogService stateDisabled = _FakeLogService(LogLevel.Info);
    logging.MultiDiffEditorLogger(stateDisabled).logStateChanges(
      logging.ILoggedEditorState(
        viewModel: _obs<dynamic>(null),
        items: _obs<List<logging.ILoggedDiffItem>>(
            <logging.ILoggedDiffItem>[]),
        spaceBetweenPx: 4,
        getScrollTop: () => 12,
        isPreserveFocusOnLoad: () => true,
      ),
    );
    expect(<Object?>[_vals(stateDisabled.traces)],
        equals(expected['logStateChanges disabled']));

    final _FakeLogService emptyLog = _FakeLogService(LogLevel.Trace);
    logging.MultiDiffEditorLogger(emptyLog).logStateChanges(
      logging.ILoggedEditorState(
        viewModel: _obs<dynamic>(null),
        items: _obs<List<logging.ILoggedDiffItem>>(
            <logging.ILoggedDiffItem>[]),
        spaceBetweenPx: 4,
        getScrollTop: () => 12,
        isPreserveFocusOnLoad: () => true,
      ),
    );
    expect(<Object?>[_vals(emptyLog.traces)],
        equals(expected['logStateChanges enabled empty']));

    final _FakeLogService itemsLog = _FakeLogService(LogLevel.Trace);
    logging.MultiDiffEditorLogger(itemsLog).logStateChanges(
      logging.ILoggedEditorState(
        viewModel: _obs<dynamic>(_ViewModel(_obs(false))),
        items: _obs<List<logging.ILoggedDiffItem>>(<logging.ILoggedDiffItem>[
          _Item('k1', 'a.txt', false, 20),
          _Item('k2', 'b.txt', true, 30),
        ]),
        spaceBetweenPx: 4,
        getScrollTop: () => 12,
        isPreserveFocusOnLoad: () => true,
      ),
    );
    expect(<Object?>[_vals(itemsLog.traces)],
        equals(expected['logStateChanges enabled with items']));
  });
}
