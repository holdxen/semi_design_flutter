// 1:1 replay of editor/contrib/hover/browser/hoverCopyButton.ts.
// Truth: tool/ts2dart/_batch540_truth.cjs -> batch540_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/codicons.dart' show Codicon;
import '../lib/src/monaco/editor/contrib/hover/browser/hover_copy_button.dart'
    show
        HoverCopyButton,
        HoverCopyButtonEnvironment,
        ISimpleButton,
        SimpleButtonOptions;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch540_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Container {
  _Container(this.events);
  final List<Object?> events;
  Object get classList => _ClassList(events);
  void appendChild(Object node) => events.add('append:buttonDom');
}

class _ClassList {
  _ClassList(this.events);
  final List<Object?> events;
  void add(String token) => events.add('class:$token');
}

class _Button implements ISimpleButton {
  _Button(this.options, this.events);
  final SimpleButtonOptions options;
  final List<Object?> events;
  @override
  Object get domNode => const <String, Object>{'id': 'buttonDom'};
  @override
  void dispose() {}
}

class _Clipboard {
  _Clipboard(this.events);
  final List<Object?> events;
  Future<void> writeText(String text) async => events.add('write:$text');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  for (final MapEntry<String, Object?> entry in expected.entries) {
    test('HoverCopyButton ${entry.key} matches real TS truth', () async {
      final List<Object?> events = <Object?>[];
      SimpleButtonOptions? options;
      final HoverCopyButtonEnvironment env = HoverCopyButtonEnvironment(
        createButton: (SimpleButtonOptions o, Object hoverService) {
          options = o;
          events.add('button:${o.label}:${(o.icon as dynamic).id}:${o.className}');
          return _Button(o, events);
        },
        statusFn: (String msg) => events.add('status:$msg'),
      );
      final HoverCopyButton button = HoverCopyButton(
        _Container(events),
        () => entry.key == 'content' ? 'hello' : '',
        _Clipboard(events),
        const <String, Object>{},
        env,
      );
      events.add('trigger');
      options!.onTrigger();
      // Yield to the clipboard future chain.
      await Future<void>.delayed(Duration.zero);
      expect(events, entry.value, reason: entry.key);
      button.dispose();
    });
  }

  test('Codicon.copy is the copy icon', () {
    expect(Codicon['copy'], isNotNull);
  });
}
