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

class _Editor {
  _Editor(this.calls, this.scheme);
  final List<String> calls;
  final String scheme;
  final Emitter<Object> _content = Emitter<Object>();

  Object get onDidChangeModelContent => _content.event;
  Object getModel() => _Model(scheme);
  void fire() => _content.fire(_Content(<Object>[
        _Reason('reason1', 'inlineSuggestion.accept'),
        _Reason('reason2', 'snippet'),
      ]));
}

class _Content {
  _Content(this.detailedReasons);
  final List<Object> detailedReasons;
}

class _Model {
  _Model(this.scheme);
  final String scheme;
  URI get uri => URI.parse('$scheme:///a.ts');
  int getVersionId() => 7;
}

class _Logger {
  _Logger(this.level, this.calls);
  final int level;
  final List<String> calls;
  final Emitter<Object> _changed = Emitter<Object>();
  Object get onDidChangeLogLevel => _changed.event;
  int getLevel() => level;
  void trace(String message) => calls.add('trace:$message');
}

class _LoggerService {
  _LoggerService(this.logger);
  final _Logger logger;
  Object createLogger(Object id, [Object? options]) => logger;
}

class _Structured implements IDisposable {
  _Structured(this.calls);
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

class _Inst {
  _Inst(this.calls);
  final List<String> calls;
  Object createInstance(Object type, [Object? key]) => _Structured(calls);
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  void check(String name, String scheme, int level) {
    final List<String> calls = <String>[];
    final _Editor editor = _Editor(calls, scheme);
    final TextModelChangeRecorder recorder = TextModelChangeRecorder(
      editor,
      _Inst(calls),
      _LoggerService(_Logger(level, calls)),
    );
    editor.fire();
    recorder.dispose();
    expect(calls, expected[name], reason: name);
  }

  test('TextModelChangeRecorder matches real TS truth', () {
    check('trace', 'file', 1);
    check('off', 'file', 0);
    check('outputScheme', 'output', 1);
  });
}
