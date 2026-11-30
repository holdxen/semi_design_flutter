// 1:1 replay of inlineCompletions/model/changeRecorder.ts.
// Truth: tool/ts2dart/_batch515_truth.cjs -> batch515_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/contrib/inline_completions/browser/model/change_recorder.dart'
    show TextModelChangeRecorder;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch515_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Reason {
  _Reason(this.key, this.source);
  final String key;
  final String source;
  String toKey(int max) => key;
  Object get metadata => <String, Object?>{'source': source};
}

class _Model {
  _Model(this.uri);
  final URI uri;
  int getVersionId() => 7;
}

class _Editor {
  _Editor(this.scheme, this.calls);
  final String scheme;
  final List<String> calls;
  final Emitter<Object> _content = Emitter<Object>();

  Object get onDidChangeModelContent => _content.event;
  Object getModel() => _Model(URI.parse('$scheme:///a.ts'));

  void fireContent() => _content.fire(_Content(<Object>[
        _Reason('reason1', 'inlineSuggestion.accept'),
        _Reason('reason2', 'snippet'),
      ]));
}

class _Content {
  _Content(this.detailedReasons);
  final List<Object> detailedReasons;
}

class _Logger {
  _Logger(this.level, this.calls);
  final int level;
  final List<String> calls;
  final Emitter<Object> _levelChanged = Emitter<Object>();

  Object get onDidChangeLogLevel => _levelChanged.event;
  int getLevel() => level;
  void trace(String message) => calls.add('trace:$message');
}

class _LoggerService {
  _LoggerService(this.logger);
  final _Logger logger;
  Object createLogger(Object id, [Object? options]) => logger;
}

class _StructuredLogger implements IDisposable {
  _StructuredLogger(this.calls);
  final List<String> calls;
  Object get isEnabled => _Enabled();
  bool log(Object data) {
    calls.add('structured:${(data as Map<String, Object?>)['sourceId']}');
    return true;
  }

  @override
  void dispose() {}
}

class _Enabled {
  bool read(Object reader) => false;
}

class _InstantiationService {
  _InstantiationService(this.calls);
  final List<String> calls;
  Object createInstance(Object type, [Object? key]) => _StructuredLogger(calls);
}

List<String> _scenario(String name) {
  final List<String> calls = <String>[];
  final String scheme = name == 'outputScheme' ? 'output' : 'file';
  final int level = name == 'trace' ? 1 : 0;
  final _Editor editor = _Editor(scheme, calls);
  final _Logger logger = _Logger(level, calls);
  final TextModelChangeRecorder recorder = TextModelChangeRecorder(
    editor,
    _InstantiationService(calls),
    _LoggerService(logger),
  );
  editor.fireContent();
  recorder.dispose();
  return calls;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  for (final String name in <String>['trace', 'off', 'outputScheme']) {
    test('changeRecorder $name matches real TS truth', () {
      expect(_scenario(name),
          expected[name],
          reason: name);
    });
  }
}
