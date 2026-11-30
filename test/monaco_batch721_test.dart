// 1:1 replay of floatingMenu.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/floating_menu/browser/floating_menu.dart'
    as fm;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch721_truth.json').readAsStringSync())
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

class _Element implements fm.FloatingElement {
  _Element(this.calls);
  final List<Object?> calls;
  @override
  void toggleClass(String name, bool force) => calls.add('toggle,$name,$force');
  @override
  void appendChild(Object child) {}
  @override
  set styleHeight(Object value) {}
}

class _Editor {
  _Editor(this.calls);
  final List<Object?> calls;
  final Object contextKeyService = <String, Object?>{};
  Object getOption(Object id) => true;
  Object getDomNode() => 'dom';
  void focus() {}
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  late Map<String, Object?> services;
  setUp(() {
    calls = <Object?>[];
    fm.floatingCreateElement = (String selector) => _Element(calls);
    services = <String, Object?>{
      'IInstantiationService': <String, Object?>{
        'createInstance': (Object type, Object arg1,
            [Object? arg2, Object? arg3, Object? arg4, Object? arg5, Object? arg6]) {
          if (type == fm.FloatingEditorToolbarWidget) {
            return fm.FloatingEditorToolbarWidget(
              arg1,
              arg2 ?? Object(),
              arg3 as fm.FloatingObservable<Object?>,
              arg4 as Object,
              arg5 as Object,
              arg6 as Object,
            );
          }
          return <String, Object?>{};
        },
      },
      'IKeybindingService': <String, Object?>{
        'lookupKeybinding': (Object id) => <String, Object?>{'getLabel': () => 'key'},
      },
      'IMenuService': <String, Object?>{
        'createMenu': (Object id, Object ctx) => <String, Object?>{
          'onDidChange': () => Object(),
          'getActions': () => <Object?>[
                <Object?>[
                  'g',
                  <Object?>[
                    <String, Object?>{'id': 'nav'},
                  ],
                ],
              ],
        },
      },
    };
    fm.floatingGetService = (String id) => services[id];
    fm.floatingObservableCodeEditor = (Object editor) => <String, Object?>{
          'model': fm.FloatingObservable<Object?>('file:///a'),
          'getOption': (Object id) => fm.FloatingObservable<bool>(true),
          'domNode': fm.FloatingObservable<Object?>('dom'),
          'createOverlayWidget': (Object opts) {
            calls.add('overlay,${(opts as Map<String, Object?>)['allowEditorOverflow']}');
            return <String, Object?>{'dispose': () {}};
          },
        };
  });

  List<Object?> strings() => calls.map((Object? c) => c.toString()).toList();

  test('constants', () {
    expect(
      <Object?>[
        <Object?>['val', fm.FloatingEditorToolbar.ID],
        <Object?>['val', 'widget'],
      ],
      equals(expected['constants']),
    );
  });

  test('toolbar', () {
    final _Editor editor = _Editor(calls);
    fm.FloatingEditorToolbar(
      editor,
      services['IInstantiationService'] as Object,
      services['IKeybindingService'] as Object,
      services['IMenuService'] as Object,
    );
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(strings())],
      ],
      equals(expected['toolbar']),
    );
  });

  test('widget', () {
    final fm.FloatingEditorToolbarWidget w = fm.FloatingEditorToolbarWidget(
      'content',
      <String, Object?>{},
      fm.FloatingObservable<Object?>('file:///a'),
      services['IInstantiationService'] as Object,
      services['IKeybindingService'] as Object,
      services['IMenuService'] as Object,
    );
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(<Object?>[
          w.hasActions.get(),
          calls.where((Object? c) => c.toString().startsWith('overlay')).length,
        ].map((Object? v) => v.toString()).toList())],
      ],
      equals(expected['widget']),
    );
  });
}
