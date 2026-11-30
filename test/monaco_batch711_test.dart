// 1:1 replay of inlayHintsLocations.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/inlay_hints/browser/inlay_hints_locations.dart'
    as ih;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch711_truth.json').readAsStringSync())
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

class _Service {
  _Service(this.map);
  final Map<String, Object?> map;
  @override
  dynamic noSuchMethod(Invocation inv) {
    final String name = inv.memberName.toString()
        .replaceFirst('Symbol("', '').replaceFirst('")', '');
    final Object? fn = map[name];
    if (fn is Function) return Function.apply(fn, inv.positionalArguments);
    return null;
  }
}

class _Accessor {
  _Accessor(this.services, this.calls);
  final Map<String, Object> services;
  final List<Object?> calls;
  Object get(String id) => services[id] as Object;
}

class _Part {
  // ignore: unused_element_parameter
  _Part(this.calls, {this.withLocation = true, this.withCommand = true});
  final List<Object?> calls;
  final bool withLocation;
  final bool withCommand;
  late final Object part;
  late final Object item;

  _Part.build(this.calls, {this.withLocation = true, this.withCommand = true}) {
    item = <String, Object?>{
      'resolve': ([Object? token]) async => calls.add('resolve'),
      'anchor': <String, Object?>{'range': <String, Object?>{'start': 1}},
      'provider': <String, Object?>{'displayName': 'provider'},
    };
    part = <String, Object?>{
      'location': withLocation
          ? <String, Object?>{
              'uri': 'file:///a.ts',
              'range': <String, Object?>{'start': 1},
            }
          : null,
      'command': withCommand
          ? <String, Object?>{
              'id': 'cmd',
              'title': 'cmd',
              'arguments': <Object?>[1, 2],
            }
          : null,
    };
  }
}

class _Editor {
  _Editor(this.calls);
  final List<Object?> calls;
  Object getOption(String id) => id == 'useShadowDOM' ? false : true;
  Object getDomNode() => 'dom';
  void focus() => calls.add('focus');
  Future<void> invokeWithinContext(Future<void> Function(Object a) fn) => fn(accessor!);
  Object? accessor;
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  late _Accessor accessor;
  setUp(() {
    calls = <Object?>[];
    ih.inlayEditorContextMenuItems = <Object?>[
      <String, Object?>{'command': <String, Object?>{'id': 'nav1'}},
      <String, Object?>{'command': <String, Object?>{'id': 'other'}},
      'separator',
    ];
    ih.inlaySymbolNavigationDelegates = () => <Object>[
      <String, Object?>{
        'desc': <String, Object?>{'id': 'nav1'},
        'runEditorCommand': (Object a, Object e, Object anchor, Object range) async =>
            calls.add('delegate.run'),
      },
      <String, Object?>{
        'desc': <String, Object?>{'id': 'nav2'},
        'runEditorCommand': (Object a) async => calls.add('delegate2'),
      },
    ];
    ih.inlayCreateAction = (String id, String label, Future<void> Function() run) =>
        <String, Object?>{'id': id, 'label': label, 'run': run};
    ih.inlayCreateSeparator = () => <String, Object?>{'separator': true};
    ih.inlayCreateDefinitionAction = (Map<String, Object?> options,
            Map<String, Object?> desc) {
      calls.add('DefinitionAction,${jsonEncode(options)}');
      return <String, Object?>{
          'options': options,
          'run': (Object a, Object anchor, Object range) async =>
              calls.add('definition.run,true,true'),
        };
    };
    ih.inlayGetDomNodePagePosition = (Object anchor) =>
        <String, Object?>{'left': 10, 'top': 20, 'height': 30};
    ih.inlayIsInPeek = (Object contextKeyService) => false;
    accessor = _Accessor(<String, Object>{
      'ITextModelService': _Service(<String, Object?>{
        'createModelReference': (Object uri) async {
          calls.add('ref,$uri');
          return <String, Object?>{
            'object': <String, Object?>{'textEditorModel': 'model'},
            'dispose': () => calls.add('ref.dispose'),
          };
        },
      }),
      'IContextMenuService': _Service(<String, Object?>{
        'showContextMenu': (Map<String, Object?> opts) async {
          calls.add('showMenu,${opts['autoSelectItem']},${opts['domForShadowRoot'] != null}');
          final List<Object?> actions =
              (opts['getActions'] as Function)() as List<Object?>;
          calls.add('actions,${actions.map((Object? a) {
            final Map<String, Object?> m = a as Map<String, Object?>;
            return m.containsKey('separator') ? '-' : '${m['id']}:${m['label']}';
          }).join('|')}');
          final Map<String, Object?> anchor =
              (opts['getAnchor'] as Function)() as Map<String, Object?>;
          calls.add('anchor,${anchor['x']},${anchor['y']}');
          (opts['onHide'] as Function)();
        },
      }),
      'ICommandService': _Service(<String, Object?>{
        'executeCommand': (Object id, List<Object?> args) async =>
            calls.add('executeCommand,$id,${args.length}'),
      }),
      'IInstantiationService': _Service(<String, Object?>{
        'invokeFunction': (Function fn) async => fn(accessor),
      }),
      'INotificationService': _Service(<String, Object?>{
        'notify': (Map<String, Object?> n) =>
            calls.add('notify,${n['severity']},${n['source']}'),
      }),
      'IContextKeyService': <String, Object?>{},
    }, calls);
  });

  _Part makePart({bool withLocation = true, bool withCommand = true}) =>
      _Part.build(calls, withLocation: withLocation, withCommand: withCommand);

  test('no location', () async {
    final _Editor editor = _Editor(calls)..accessor = accessor;
    final _Part p = makePart(withLocation: false);
    await ih.showGoToContextMenu(accessor, editor, 'anchor',
        <String, Object?>{'item': p.item, 'part': p.part});
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(calls.map((Object? c) => c.toString()).toList())],
      ],
      equals(expected['no location']),
    );
  });

  test('show context menu', () async {
    final _Editor editor = _Editor(calls)..accessor = accessor;
    final _Part p = makePart();
    await ih.showGoToContextMenu(accessor, editor, 'anchor',
        <String, Object?>{'item': p.item, 'part': p.part});
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(calls.map((Object? c) => c.toString()).toList())],
      ],
      equals(expected['show context menu']),
    );
  });

  test('goto definition with location', () async {
    final _Editor editor = _Editor(calls)..accessor = accessor;
    final _Part p = makePart();
    await ih.goToDefinitionWithLocation(
        accessor, <String, Object?>{'hasSideBySideModifier': false}, editor,
        (p.part as Map<String, Object?>)['location'] as Object);
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(calls.map((Object? c) => c.toString()).toList())],
      ],
      equals(expected['goto definition with location']),
    );
  });
}
