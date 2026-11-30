// 1:1 replay of findOptionsWidget.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/contrib/find/browser/find_options_widget.dart'
    as fw;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch704_truth.json').readAsStringSync())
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

class _State {
  _State() : emitter = _Emitter();
  bool matchCase = false;
  bool wholeWord = false;
  bool isRegex = false;
  bool isRevealed = false;
  final _Emitter emitter;
  dynamic get onFindReplaceStateChange => emitter.event;
  void change(Map<String, Object?> delta, bool compute) {
    matchCase = delta['matchCase'] as bool? ?? matchCase;
    wholeWord = delta['wholeWord'] as bool? ?? wholeWord;
    isRegex = delta['isRegex'] as bool? ?? isRegex;
    emitter.fire(delta);
  }
}

class _D implements IDisposable {
  @override
  void dispose() {}
}

class _Emitter {
  final List<Function> listeners = <Function>[];
  dynamic get event => (Function listener) {
        listeners.add(listener);
        return _D();
      };
  void fire(Object value) {
    for (final Function l in listeners) l(value);
  }
}

class _Keybindings {
  String appendKeybinding(String label, String id) => label + id;
}

class _Editor {
  final List<Object> overlays = <Object>[];
  void addOverlayWidget(Object widget) => overlays.add(widget);
  void removeOverlayWidget(Object widget) => overlays.remove(widget);
  Object getOption(Object id) => 20;
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<fw.FindOptionsElement> created;
  late _State state;
  late _Editor editor;
  setUp(() {
    created = <fw.FindOptionsElement>[];
    state = _State();
    editor = _Editor();
    fw.findOptionsCreateElement = (String tag) {
      final fw.FindOptionsElement e = fw.FindOptionsElement(tag);
      created.add(e);
      return e;
    };
    fw.findOptionsCreateToggle = (String kind, Map<String, Object?> options) {
      final fw.FindOptionsToggle t = fw.FindOptionsToggle(kind, options);
      t.domNode = fw.findOptionsCreateElement('div');
      return t;
    };
    fw.findOptionsAddListener = (node, type, handler) {
      (node.listeners[type] ??= <void Function(dynamic)>[]).add(handler);
    };
    fw.findOptionsAsCssVariable = (String name) => name;
  });

  fw.FindOptionsWidget create() =>
      fw.FindOptionsWidget(editor, state, _Keybindings());

  test('constructor', () {
    final fw.FindOptionsWidget w = create();
    final fw.FindOptionsElement root = created.first;
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          root.tag,
          root.className,
          root.style['display'],
          root.style['top'],
          root.style['zIndex'],
          root.attributes['role'],
          root.attributes['aria-hidden'],
          (created.length - 1).toString(),
          editor.overlays.length.toString(),
          w.getId(),
        ])],
        <Object?>['val', root.children.length.toString()],
      ],
      equals(expected['constructor']),
    );
  });

  test('toggle changes state', () {
    final fw.FindOptionsWidget w = create();
    w.caseSensitive.fireChange();
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          state.matchCase.toString(),
          state.wholeWord.toString(),
          state.isRegex.toString(),
        ])],
      ],
      equals(<Object?>[expected['toggle changes state']![0]]),
    );
    w.wholeWords.fireChange();
    w.regex.fireChange();
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          state.matchCase.toString(),
          state.wholeWord.toString(),
          state.isRegex.toString(),
        ])],
      ],
      equals(<Object?>[expected['toggle changes state']![1]]),
    );
    w.dispose();
  });

  test('state change updates toggles', () {
    final fw.FindOptionsWidget w = create();
    state.matchCase = true;
    state.isRegex = true;
    state.emitter.fire(<String, Object?>{'matchCase': true, 'isRegex': true});
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          w.caseSensitive.checked.toString(),
          w.wholeWords.checked.toString(),
          w.regex.checked.toString(),
        ])],
      ],
      equals(expected['state change updates toggles']),
    );
    w.dispose();
  });

  test('reveal and hide', () {
    final fw.FindOptionsWidget w = create();
    final fw.FindOptionsElement root = created.first;
    w.highlightFindOptions();
    expect(
      <Object?>[
        <Object?>['val', root.style['display']],
        <Object?>['val', w.hideSoonForReplay.isScheduled().toString()],
      ],
      equals(expected['reveal and hide']!.sublist(0, 2)),
    );
    root.listeners['mouseover']!.first(null);
    expect(
      <Object?>['val', root.style['display']],
      equals(expected['reveal and hide']![2]),
    );
    root.listeners['mouseleave']!.first(null);
    expect(
      <Object?>['val', root.style['display']],
      equals(expected['reveal and hide']![3]),
    );
    w.dispose();
    expect(
      <Object?>['val', editor.overlays.length.toString()],
      equals(expected['reveal and hide']![4]),
    );
  });
}
