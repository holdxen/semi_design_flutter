// 1:1 replay of contextmenu.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/contextmenu/browser/contextmenu.dart'
    as cm;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch718_truth.json').readAsStringSync())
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

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  late Map<String, Object?> editor;
  late Map<String, Function> listeners;

  Map<String, Object?> makeEditor() => <String, Object?>{
        'onContextMenu': (Object cb) { listeners['onContextMenu'] = cb as Function; return Object(); },
        'onMouseWheel': (Object cb) { listeners['onMouseWheel'] = cb as Function; return Object(); },
        'onKeyDown': (Object cb) { listeners['onKeyDown'] = cb as Function; return Object(); },
        'getOption': (Object id) => true,
        'hasModel': () => true,
        'getModel': () => <String, Object?>{'uri': 'file:///a.ts'},
        'getPosition': () => '1:1',
        'getSelection': () => <String, Object?>{'containsPosition': (Object p) => false},
        'getSelections': () => <Object?>[
              <String, Object?>{'containsPosition': (Object p) => false},
            ],
        'setPosition': (Object p) => calls.add('setPosition,$p'),
        'focus': () => calls.add('focus'),
        'getDomNode': () => <String, Object?>{'className': 'editor'},
        'getOverflowWidgetsDomNode': () => <String, Object?>{'className': 'overflow'},
        'getScrolledVisiblePosition': (Object p) =>
            <String, Object?>{'left': 5, 'top': 6, 'height': 7},
        'revealPosition': (Object p, Object s) => calls.add('reveal'),
        'render': () => calls.add('render'),
      };

  setUp(() {
    calls = <Object?>[];
    listeners = <String, Function>{};
    editor = makeEditor();
    cm.contextMenuGetPagePosition = (Object anchor) =>
        <String, Object?>{'left': 10, 'top': 20, 'height': 30};
    cm.contextMenuCreateSeparator = () => <String, Object?>{'separator': true};
    cm.contextMenuCreateSubmenuAction =
        (String id, String label, List<Object?> actions) => <String, Object?>{
          'id': id,
          'label': label,
          'actions': actions,
          'submenu': true,
        };
  });

  cm.ContextMenuController makeController() => cm.ContextMenuController(
        editor,
        <String, Object?>{
          'showContextMenu': (Map<String, Object?> opts) {
            calls.add('show,${opts['domForShadowRoot'] != null},'
                '${opts['useWindowContainerForShadowRoot']},'
                '${((opts['getActions'] as Function)() as List<Object?>)
                    .map((Object? a) => (a as Map<String, Object?>).containsKey('separator')
                        ? '-'
                        : (a.containsKey('submenu')
                            ? 'sub'
                            : a['id']))
                    .join('|')}');
            (opts['onHide'] as Function)(true);
          },
        },
        <String, Object?>{
          'getContextViewElement': () => <String, Object?>{},
          'hideContextView': () => calls.add('hideContextView'),
        },
        <String, Object?>{},
        <String, Object?>{
          'lookupKeybinding': (Object id) => id == 'a'
              ? <String, Object?>{'getLabel': () => 'key'}
              : null,
        },
        <String, Object?>{
          'getMenuActions': (Object? id, Object ctx, Object args) {
            calls.add('getMenuActions,${id ?? ''}');
            if (id == 'nested') {
              return <Object?>[
                <Object?>[
                  'n',
                  <Object?>[<String, Object?>{'id': 'n1', 'label': 'N1'}],
                ],
              ];
            }
            return <Object?>[
              <Object?>[
                'g1',
                <Object?>[<String, Object?>{'id': 'a', 'label': 'A'}],
              ],
              <Object?>[
                'g2',
                <Object?>[
                  <String, Object?>{
                    'id': 'sub',
                    'label': 'Sub',
                    'submenuItem': true,
                    'item': <String, Object?>{'submenu': 'nested'},
                  },
                  <String, Object?>{'id': 'b', 'label': 'B'},
                ],
              ],
            ];
          },
        },
        <String, Object?>{
          'updateValue': (Object k, Object v) => calls.add('update,$k,$v'),
        },
        <String, Object?>{
          'getWorkspace': () => <String, Object?>{},
        },
      );

  List<Object?> strings() => calls.map((Object? c) => c.toString()).toList();

  test('constructor', () {
    makeController();
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(listeners.keys.toList()..sort())],
      ],
      equals(expected['constructor']),
    );
  });

  test('show context menu', () {
    makeController().showContextMenu();
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(strings())],
      ],
      equals(expected['show context menu']),
    );
  });

  test('context menu event', () {
    makeController();
    listeners['onContextMenu']!(<String, Object?>{
      'target': <String, Object?>{
        'type': 1,
        'position': '2:3',
        'detail': <String, Object?>{},
      },
      'event': <String, Object?>{
        'preventDefault': () => calls.add('preventDefault'),
        'stopPropagation': () => calls.add('stopPropagation'),
      },
    });
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(strings())],
      ],
      equals(expected['context menu event']),
    );
  });

  test('keydown and wheel', () {
    final cm.ContextMenuController c = makeController();
    listeners['onKeyDown']!(<String, Object?>{
      'keyCode': 1,
      'preventDefault': () {},
      'stopPropagation': () {},
    });
    listeners['onMouseWheel']!(<String, Object?>{
      'srcElement': <String, Object?>{},
    });
    final List<Object?> first = strings();
    c.dispose();
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(first)],
        <Object?>['vals', jsonEncode(strings())],
      ],
      equals(expected['keydown and wheel']),
    );
  });
}
