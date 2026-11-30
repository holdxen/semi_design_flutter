// 1:1 replay of editor/contrib/read_only_message/browser/contribution.ts.
// Truth: tool/ts2dart/_batch529_truth.cjs -> batch529_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/editor/contrib/read_only_message/browser/contribution.dart'
    show ReadOnlyMessageController;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch529_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _MessageController {
  _MessageController(this.events);
  final List<String> events;
  void showMessage(Object message, Object position) {
    final dynamic m = message;
    final dynamic p = position;
    final String value = m is String ? 'undefined' : m.value as String;
    events.add('show:$value:${p.lineNumber}:${p.column}');
  }
}

class _Editor {
  _Editor(this.events, this.simple, this.custom);
  final List<String> events;
  final bool simple;
  final Object? custom;
  final Emitter<void> _attempt = Emitter<void>();
  final _MessageController messageController = _MessageController(<String>[]);

  Object get onDidAttemptReadOnlyEdit => _attempt.event;
  Object? getContribution(String id) => messageController;
  bool hasModel() => true;
  bool get isSimpleWidget => simple;
  Object getOptions() => _Options(custom);
  Object getPosition() => _Position();

  void fire() => _attempt.fire(null);
}

class _Options {
  _Options(this.custom);
  final Object? custom;
  Object? get(Object id) => custom;
}

class _Position {
  int get lineNumber => 3;
  int get column => 5;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  void check(String name, bool simple, Object? custom) {
    final List<String> events = <String>[];
    final _Editor editor = _Editor(events, simple, custom);
    final ReadOnlyMessageController controller = ReadOnlyMessageController(editor);
    editor.fire();
    expect(editor.messageController.events, expected[name], reason: name);
    controller.dispose();
  }

  test('ReadOnlyMessageController matches real TS truth', () {
    check('editor', false, null);
    check('widget', true, null);
    check('custom', false, 'custom reason');
  });
}
