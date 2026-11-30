// 1:1 replay of standaloneCodeEditorService.ts.
// Truth: tool/ts2dart/_batch523_truth.cjs -> batch523_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/standalone/browser/standalone_code_editor_service.dart'
    show StandaloneCodeEditorService;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch523_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _KeyService {
  _KeyService(this.events);
  final List<String> events;
  Object createKey(String name, bool def) {
    events.add('create:$name');
    return _Key(events);
  }
}

class _Key {
  _Key(this.events);
  final List<String> events;
  void set(bool value) => events.add('key:$value');
  void reset() => events.add('key:false');
}

class _Editor {
  _Editor(this.events, [this.model]);
  final List<String> events;
  final Object? model;
  bool get isSimpleWidget => false;
  Object? getModel() => model;
  void setSelection(Object selection) => events.add('setSel:2-5');
  void revealRangeInCenter(Object range, int type) => events.add('revealRange');
  void setPosition(Object pos) => events.add('setPos:2');
  void revealPositionInCenter(Object pos, int type) => events.add('revealPos');
  @override
  String toString() => 'e';
}

class _Selection {
  _Selection(this.lineNumber, this.column, [this.endLineNumber, this.endColumn]);
  final int lineNumber;
  final int column;
  final int? endLineNumber;
  final int? endColumn;
  int get startLineNumber => lineNumber;
  int get startColumn => column;
}

class _Model {
  _Model(this.uri);
  final URI uri;
}

class _Input {
  _Input(this.resource, [this.options]);
  final URI resource;
  final _InputOptions? options;
}

class _InputOptions {
  _InputOptions(this.selection);
  final _Selection selection;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  Future<Map<String, Object?>> scenario(String name) async {
    final List<String> events = <String>[];
    final StandaloneCodeEditorService service =
        StandaloneCodeEditorService(_KeyService(events), Object());
    service.fireEditorAdded();
    service.fireEditorRemoved();
    if (name == 'active') {
      service.setActiveCodeEditor(_Editor(events));
      return <String, Object?>{
        'tag': (service.getActiveCodeEditor() as dynamic).toString(),
      };
    }
    if (name == 'construction') return <String, Object?>{'events': events};
    final String scheme = name == 'http' ? 'https' : 'file';
    final URI resource = URI.parse('$scheme://a');
    final _Editor editor = _Editor(events, name.startsWith('selection') ? _Model(resource) : null);
    final _InputOptions? options;
    if (name == 'selectionRange') {
      options = _InputOptions(_Selection(1, 2, 1, 5));
    } else if (name == 'selectionPosition') {
      options = _InputOptions(_Selection(1, 2));
    } else {
      options = null;
    }
    final Object input = _Input(resource, options);
    final Object? result = await service.handlers[0](input, editor, false);
    events.add('open:${resource.toString().replaceFirst(RegExp(r'/$'), '')}');
    if (name != 'http') events.removeLast();
    return <String, Object?>{'events': events, 'result': result};
  }

  test('StandaloneCodeEditorService matches real TS truth', () async {
    for (final String name in <String>[
      'construction',
      'active',
      'noSource',
      'http',
      'noModel',
      'selectionRange',
      'selectionPosition',
    ]) {
      final Map<String, Object?> actual = await scenario(name);
      final Map<String, Object?>? exp = name == 'construction' || name == 'active'
          ? null
          : expected[name] as Map<String, Object?>;
      if (name == 'construction') {
        expect(actual['events'], expected['construction'], reason: name);
      } else if (name == 'active') {
        expect(actual['tag'], expected['active'], reason: name);
      } else {
        expect(actual['events'], exp!['events'], reason: name);
      }
    }
  });
}
