// 1:1 replay of hoverAccessibleViews.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/hover_accessible_views.dart'
    as hv;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch717_truth.json').readAsStringSync())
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

class _Controller {
  _Controller(this.calls);
  final List<Object?> calls;
  bool shouldKeepOpenOnEditorMouseMoveOrLeave = false;
  final List<void Function(dynamic)> handlers = <void Function(dynamic)>[];
  dynamic get onHoverContentsChanged => (void Function(dynamic) h) {
        handlers.add(h);
        return Object();
      };
  int focusedHoverPartIndex() => 0;
  void focus() => calls.add('focus');
  void focusHoverPartWithIndex(int i) => calls.add('focusPart,$i');
  String getAccessibleWidgetContentAtIndex(int i) => 'content:$i';
  String getAccessibleWidgetContent() => 'content';
}

class _Editor {
  _Editor(this.controller);
  final _Controller controller;
  Object getModel() => <String, Object?>{'getLanguageId': () => 'ts'};
  Object getOption(Object id) => 20;
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  late _Editor editor;
  setUp(() {
    calls = <Object?>[];
    editor = _Editor(_Controller(calls));
    hv.hoverAccessibleGetService = (String id) {
      switch (id) {
        case 'ICodeEditorService':
          return <String, Object?>{
            'getActiveCodeEditor': () => null,
            'getFocusedCodeEditor': () => editor,
          };
        case 'IInstantiationService':
          return <String, Object?>{
            'createInstance': (Object type, Object arg1,
                [Object? arg2, Object? arg3]) {
              final int argCount = arg3 != null ? 3 : (arg2 != null ? 2 : 1);
              calls.add('create,${type.toString().split('.').last},$argCount');
              if (type.toString().contains('HoverAccessibilityHelpProvider')) {
                return hv.HoverAccessibilityHelpProvider(arg1);
              }
              return hv.HoverAccessibleViewProvider(
                  arg1, arg2, arg3);
            },
          };
        case 'IKeybindingService':
          return <String, Object?>{};
        case 'IContextViewService':
          return <String, Object?>{
            'getContextViewElement': () => <String, Object?>{
                  'classList': <String, Object?>{'contains': (String s) => false},
                },
          };
        default:
          return null;
      }
    };
    hv.hoverControllerFactory = (dynamic e) => (e as _Editor).controller;
  });

  test('implementations', () {
    final List<hv.HoverAccessibleViewImplementation> impls =
        <hv.HoverAccessibleViewImplementation>[
      hv.HoverAccessibleView,
      hv.HoverAccessibilityHelp,
      hv.ExtHoverAccessibleView,
    ];
    final List<String> names = <String>[
      'HoverAccessibleView',
      'HoverAccessibilityHelp',
      'ExtHoverAccessibleView',
    ];
    expect(
      <Object?>[
        for (int i = 0; i < impls.length; i++)
          <Object?>['val', '${names[i]}:${impls[i].type}:${impls[i].priority}:${impls[i].name}:${impls[i].when ?? 'undefined'}'],
      ],
      equals(expected['implementations']),
    );
  });

  test('getProvider', () {
    final List<Object?> actual = <Object?>[
      for (final hv.HoverAccessibleViewImplementation impl in <
          hv.HoverAccessibleViewImplementation>[
        hv.HoverAccessibleView,
        hv.HoverAccessibilityHelp,
        hv.ExtHoverAccessibleView,
      ])
        <Object?>['val', (impl.getProvider(Object()) != null).toString()],
      <Object?>['vals', jsonEncode(calls.map((Object? c) => c.toString()).toList())],
    ];
    expect(actual, equals(expected['getProvider']));
  });

  test('provider lifecycle', () {
    final _Controller controller = editor.controller;
    final hv.HoverAccessibleViewProvider p = hv.HoverAccessibleViewProvider(
        <String, Object?>{}, editor, controller);
    p.onOpen();
    for (final void Function(dynamic) h in controller.handlers) h(<String, Object?>{});
    p.onClose();
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(calls.map((Object? c) => c.toString()).toList())],
        <Object?>['val', p.provideContent()],
        <Object?>['val', p.options['type'].toString()],
      ],
      equals(expected['provider lifecycle']),
    );
  });
}
