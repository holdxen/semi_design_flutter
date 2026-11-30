// 1:1 replay of base/browser/ui/findinput/findInputToggles.ts.
// Truth: tool/ts2dart/_batch588_truth.cjs -> batch588_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/key_codes.dart' show KeyCode;
import '../lib/src/monaco/base/browser/ui/findinput/find_input_toggles.dart'
    show
        CaseSensitiveToggle,
        FindInputTogglesEnvironment,
        IKeyboardEventForToggles,
        IToggleDomNode,
        IFindInputToggleOpts,
        RegexToggle,
        WholeWordsToggle,
        navigateToggles;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch588_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _KeyEvent implements IKeyboardEventForToggles {
  _KeyEvent(this.key);
  final int key;
  @override
  bool equals(int keyCode) => key == keyCode;
}

class _Node implements IToggleDomNode {
  _Node(this.id, this.events);
  final String id;
  final List<Object?> events;
  @override
  void focus() => events.add('focus:$id');
  @override
  void blur() => events.add('blur:$id');
}

class _DomNode {
  _DomNode(this.activeElement);
  Object activeElement;
  Object get ownerDocument => this;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('navigateToggles matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final List<_Node> nodes = <_Node>[
      _Node('a', events),
      _Node('b', events),
      _Node('c', events)
    ];
    final FindInputTogglesEnvironment env = FindInputTogglesEnvironment(
      stopPropagation: (IKeyboardEventForToggles e, bool immediate) =>
          events.add('stop:$immediate'),
    );
    final Map<String, int> keys = <String, int>{
      'right': KeyCode.RightArrow,
      'left': KeyCode.LeftArrow,
      'escape': KeyCode.Escape,
      'other': 1
    };
    for (final MapEntry<String, int> entry in keys.entries) {
      events.clear();
      navigateToggles(_KeyEvent(entry.value), _DomNode(nodes[1]),
          () => nodes.cast<IToggleDomNode>(), () => events.add('focusInput'), env);
      expect(events, expected[entry.key], reason: entry.key);
    }
    events.clear();
    navigateToggles(_KeyEvent(KeyCode.RightArrow), _DomNode(const <String, Object>{}),
        () => nodes.cast<IToggleDomNode>(), () {}, env);
    expect(events, expected['notFound']);
  });

  test('toggle labels match real TS truth', () {
    final IFindInputToggleOpts opts = IFindInputToggleOpts(
      appendTitle: ' (Ctrl+F)',
      isChecked: true,
      inputActiveOptionBorder: 'b',
      inputActiveOptionForeground: 'f',
      inputActiveOptionBackground: 'bg',
    );
    expect(<Object?>[
      CaseSensitiveToggle(opts).title,
      WholeWordsToggle(opts).title,
      RegexToggle(opts).title,
    ], expected['toggles']);
  });
}
