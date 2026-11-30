// Replay test for batch783: menuEntryActionViewItem.ts.
// Feeds the recorded TS truth (journal + result) into the Dart port with an
// equivalent headless environment and asserts exact payload equality.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/platform/actions/browser/menu_entry_action_view_item.dart'
    as sut;

// ---- Opaque fake carriers --------------------------------------------------

class _Separator {
  // ignore: unused_element_parameter
  const _Separator({this.id = 'separator'});
  final String id;
}

class _Submenu {
  _Submenu(this.actions);
  final List<Object> actions;
}

class _Action {
  // ignore: unused_element_parameter
  _Action(this.id, {this.separator = false, this.checked = false});
  final String id;
  final bool separator;
  final bool checked;
}

String _idOf(Object a) {
  if (a is _Separator) return 'separator';
  if (a is _SubmenuItem) return a.actionId;
  if (a is _Action) return a.id;
  return a.toString();
}

// ---- Fake environment ------------------------------------------------------

class _Env {
  _Env();
  final List<Object?> journal = <Object?>[];
  final Map<String, Object?> storage = <String, Object?>{};
  final Map<String, Object> instaCreated = <String, Object>{};

  sut.MenuEntryEnvironment build() => sut.MenuEntryEnvironment(
        getInstance: () => Object(),
        modifierKeyStatus: (Object emitter) =>
            const sut.ModifierStatus(),
        newSeparator: () => const _Separator(),
        separatorClean: (List<Object> actions) => _separatorClean(actions),
        arrayIs: (Object value) => value is List<Object>,
        isSubmenuAction: (Object action) => action is _Submenu,
        submenuActions: (Object action) {
          if (action is _Submenu) return action.actions;
          if (action is _SubmenuItem) return action.actions;
          return <Object>[];
        },
        storageGet: (Object storage, String key, int scope) => this.storage[key],
        storageStore: (Object storage, String key, Object value, int scope, int target) {
          this.storage[key] = value;
          journal.add(<Object?>['store', key, value]);
        },
        createInstance: (Object insta, Type type, Object action, Object options) {
          final String id = _idOf(action);
          final Object created = _Action(id);
          instaCreated[id] = created;
          journal.add(<Object?>['createInstance', id]);
          return created;
        },
        actionId: (Object action) => _idOf(action),
        actionSubmenuId: (Object action) => action is _SubmenuItem ? action.id : _idOf(action),
        actionLabel: (Object action) => _idOf(action),
        actionEnabled: (Object action) => true,
        actionChecked: (Object? action) => action is _Action && action.checked,
        isMenuItemAction: (Object action) => action is _Action && !action.separator,
        getLabel: (Object? kb) => kb as String?,
        appendKeybinding: (Object service, String tooltip, String id, Object ctx) => tooltip,
        lookupKeybinding: (Object service, String id, Object? ctx) => null,
        onDidExecuteCommand: (Object service, void Function(Object e) handler) =>
            Object(),
        onWillRun: (Object runner, void Function(Object e) handler) {
          journal.add(<Object?>['onWillRun']);
          return Object();
        },
        clearDisposables: (Object store) {
          journal.add(<Object?>['clearDisposables']);
        },
        registerDisposable: (Object store, Object d) => d,
        newMutableDisposable: () => Object(),
        setMutableValue: (Object mutable, Object? value) {},
        newDisposableStore: () => Object(),
        actionRunner: () => Object(),
        addClass: (Object el, List<String> classes) {},
        toggleClass: (Object el, String className, bool force) {},
        removeClass: (Object el, List<String> classes) {},
        setText: (Object? label, String text) {},
        getText: (Object? label) => null,
        renderActionItem: (Object item, Object container) {},
        setActionRunner: (Object item, Object runner) {},
        dispose: (Object d) {},
        localize: (Object key, String template, List<Object?> args) {
          String s = template;
          for (int i = 0; i < args.length; i++) {
            s = s.replaceAll('{$i}', args[i].toString());
          }
          return s;
        },
        modifierLabel: () => 'Alt',
        iconClasses: (Object icon) => <String>['codicon', 'codicon-$icon'],
        isThemeIcon: (Object? icon) => false,
        isToggleInfo: (Object? toggled) => toggled != null,
        toggledIcon: (Object? toggled) => null,
        asCSSUrl: (Object icon) => 'url($icon)',
        isDark: (Object themeType) => false,
        getThemeType: (Object themeService) => Object(),
        onThemeChange: (Object service, void Function() handler) => Object(),
        replaceEnter: (String label) => label,
        elementMatches: (Object item, Object action) => true,
        isMotionReduced: (Object service) => false,
        eventSubscribe: (Object emitter, void Function(Object? e) handler) => Object(),
      );

  List<Object> _separatorClean(List<Object> actions) {
    journal.add(<Object?>[
      'separatorClean',
      actions.map((Object a) => _idOf(a)).toList(),
    ]);
    final List<Object> out = <Object>[];
    for (final Object a in actions) {
      if (a is _Separator) {
        if (out.isNotEmpty && out.last is! _Separator) out.add(a);
      } else {
        out.add(a);
      }
    }
    if (out.isNotEmpty && out.last is _Separator) out.removeLast();
    return out;
  }
}

// ---- Payload helpers -------------------------------------------------------

List<Object> _groups(List<Object> spec) => spec
    .map((Object g) {
      final List<Object> pair = g as List<Object>;
      return <Object>[
        pair[0],
        (pair[1] as List<Object>)
            .map((Object a) => a is Map<String, Object?>
                ? _Action(a['id'] as String,
                    checked: a['checked'] as bool? ?? false)
                : a)
            .toList(),
      ];
    })
    .toList();

// A drop-in _SubmenuItemAction carrier for the dropdown cases.
class _SubmenuItem {
  _SubmenuItem(this.id, this.actions);
  final String id;
  final List<Object> actions;
  String get actionId => 'submenuitem.$id';
}

// ---- Main ------------------------------------------------------------------

Object? _normalize(Object? v) {
  if (v == null) return null;
  if (v is String || v is num || v is bool) return v;
  if (v is List<Object?>) return v.map((Object? x) => _normalize(x)).toList();
  if (v is List<Object>) return v.map((Object? x) => _normalize(x)).toList();
  if (v is Map<String, Object?>) {
    return v.map((String k, Object? value) =>
        MapEntry<String, Object?>(k, _normalize(value)));
  }
  if (v is _Separator) return <String, Object?>{'id': v.id};
  if (v is _Action) return <String, Object?>{'id': v.id};
  return v.toString();
}

void main() {
  final File truthFile = File(
      'tool/ts2dart/batch783_truth.json');
  final Map<String, Object?> truthDoc =
      jsonDecode(truthFile.readAsStringSync()) as Map<String, Object?>;
  final List<Object?> truthCases = truthDoc['cases'] as List<Object?>;
  final Map<String, Map<String, Object?>> expected =
      <String, Map<String, Object?>>{};
  for (final Object? raw in truthCases) {
    final List<Object?> pair = raw as List<Object?>;
    expected[pair[0] as String] = pair[1] as Map<String, Object?>;
  }

  Map<String, Object?> runCase(Object? Function(_Env env) fn) {
    final _Env e = _Env();
    sut.menuEntryActionViewItemEnvironment = e.build();
    final Object? result = fn(e);
    return <String, Object?>{
      'journal': e.journal,
      'result': _normalize(result),
    };
  }



  group('batch783 replay', () {
    test('flat_context_navigation_primary', () {
      final Map<String, Object?> actual = runCase((_Env e) {
        final List<Object> groups = _groups(<Object>[
          <Object>[
            'navigation',
            <Object>[
              <String, Object?>{'id': 'nav1'},
              <String, Object?>{'id': 'nav2'},
            ],
          ],
          <Object>[
            '1_edit',
            <Object>[<String, Object?>{'id': 'edit1'}],
          ],
        ]);
        final List<Object> flat =
            sut.getFlatContextMenuActions(groups);
        return <String, Object?>{
          'ids': flat.map((Object a) => _idOf(a)).toList(),
        };
      });
      expect(actual, expected['flat_context_navigation_primary']);
    });

    test('context_primary_secondary', () {
      final Map<String, Object?> actual = runCase((_Env e) {
        final List<Object> groups = _groups(<Object>[
          <Object>[
            'navigation',
            <Object>[<String, Object?>{'id': 'nav'}],
          ],
          <Object>[
            '1_edit',
            <Object>[<String, Object?>{'id': 'edit'}],
          ],
          <Object>[
            '2_other',
            <Object>[<String, Object?>{'id': 'other'}],
          ],
        ]);
        final sut.PrimaryAndSecondaryActions r =
            sut.getContextMenuActions(groups);
        return <String, Object?>{
          'primary': r.primary.map((Object a) => _idOf(a)).toList(),
          'secondary': r.secondary.map((Object a) => _idOf(a)).toList(),
        };
      });
      expect(actual, expected['context_primary_secondary']);
    });

    test('flat_context_custom_primary_group', () {
      final Map<String, Object?> actual = runCase((_Env e) {
        final List<Object> groups = _groups(<Object>[
          <Object>[
            'navigation',
            <Object>[<String, Object?>{'id': 'nav'}],
          ],
          <Object>[
            'foo',
            <Object>[<String, Object?>{'id': 'foo1'}],
          ],
        ]);
        final List<Object> flat =
            sut.getFlatContextMenuActions(groups, 'foo');
        return <String, Object?>{
          'ids': flat.map((Object a) => _idOf(a)).toList(),
        };
      });
      expect(actual, expected['flat_context_custom_primary_group']);
    });

    test('actionbar_primary_separators', () {
      final Map<String, Object?> actual = runCase((_Env e) {
        final List<Object> groups = _groups(<Object>[
          <Object>[
            'navigation',
            <Object>[
              <String, Object?>{'id': 'a'},
              <String, Object?>{'id': 'b'},
            ],
          ],
          <Object>[
            '1_edit',
            <Object>[<String, Object?>{'id': 'c'}],
          ],
        ]);
        final sut.PrimaryAndSecondaryActions r = sut.getActionBarActions(
          groups,
          null,
          null,
          true,
        );
        return <String, Object?>{
          'primary': r.primary.map((Object a) => _idOf(a)).toList(),
          'secondary': r.secondary.map((Object a) => _idOf(a)).toList(),
        };
      });
      expect(actual, expected['actionbar_primary_separators']);
    });

    test('flat_actionbar_inline_submenu', () {
      final Map<String, Object?> actual = runCase((_Env e) {
        final _Submenu sub = _Submenu(<Object>[
          _Action('s1'),
          _Action('s2'),
        ]);
        final List<Object> groups = <Object>[
          <Object>['navigation', <Object>[sub, _Action('a')]],
        ];
        final List<Object> flat = sut.getFlatActionBarActions(
          groups,
          null,
          (Object action, String group, int groupSize) =>
              identical(action, sub) && groupSize > 0,
          false,
        );
        return <String, Object?>{
          'ids': flat.map((Object a) => _idOf(a)).toList(),
        };
      });
      expect(actual, expected['flat_actionbar_inline_submenu']);
    });

    test('fill_actionbar_no_inline', () {
      final Map<String, Object?> actual = runCase((_Env e) {
        final _Submenu sub = _Submenu(<Object>[
          _Action('s1'),
          _Action('s2'),
        ]);
        final List<Object> groups = <Object>[
          <Object>['navigation', <Object>[sub, _Action('a')]],
        ];
        final sut.PrimaryAndSecondaryActions target =
            sut.PrimaryAndSecondaryActions();
        sut.fillInActionBarActions(groups, target);
        return <String, Object?>{
          'primary': target.primary
              .map((Object a) =>
                  a is _Submenu ? '[submenu]' : _idOf(a))
              .toList(),
          'secondary': target.secondary.map((Object a) => _idOf(a)).toList(),
        };
      });
      expect(actual, expected['fill_actionbar_no_inline']);
    });

    // Dropdown cases: construct through the real port with fake services.
    // ignore: no_leading_underscores_for_local_identifiers
    sut.DropdownWithDefaultActionViewItem _makeDropdown(
      _Env e, {
      required bool toggle,
      String? persisted,
      bool exclude = false,
      bool excludeFromDropdown = false,
    }) {
      final _Action first = _Action('first', checked: true);
      final _Action second = _Action('second');
      final _SubmenuItem sub = _SubmenuItem(
        'test.menu',
        <Object>[first, second],
      );
      if (persisted != null) {
        e.storage['test.menu_lastActionId'] = persisted;
      }
      final Object storage = Object();
      final Object insta = Object();
      final Object cmd = Object();
      return sut.DropdownWithDefaultActionViewItem(
        sub,
        sut.IDropdownWithDefaultActionViewItemOptions(
          togglePrimaryAction: toggle,
          excludePrimaryActionFromDropdown: excludeFromDropdown,
        ),
        e.build(),
        storageService: storage,
        instaService: insta,
        commandService: cmd,
      );
    }

    test('dropdown_default_first_action', () {
      final Map<String, Object?> actual = runCase((_Env e) {
        final sut.DropdownWithDefaultActionViewItem item = _makeDropdown(
          e,
          toggle: true,
        );
        return <String, Object?>{'defaultActionId': item.defaultActionId};
      });
      expect(actual, expected['dropdown_default_first_action']);
    });

    test('dropdown_persisted_known_action', () {
      final Map<String, Object?> actual = runCase((_Env e) {
        final sut.DropdownWithDefaultActionViewItem item = _makeDropdown(
          e,
          toggle: true,
          persisted: 'second',
        );
        return <String, Object?>{'defaultActionId': item.defaultActionId};
      });
      expect(actual, expected['dropdown_persisted_known_action']);
    });

    test('dropdown_persisted_unknown_falls_back', () {
      final Map<String, Object?> actual = runCase((_Env e) {
        final sut.DropdownWithDefaultActionViewItem item = _makeDropdown(
          e,
          toggle: true,
          persisted: 'removed',
        );
        return <String, Object?>{'defaultActionId': item.defaultActionId};
      });
      expect(actual, expected['dropdown_persisted_unknown_falls_back']);
    });

    test('dropdown_no_toggle_ignores_persisted', () {
      final Map<String, Object?> actual = runCase((_Env e) {
        final sut.DropdownWithDefaultActionViewItem item = _makeDropdown(
          e,
          toggle: false,
          persisted: 'second',
        );
        return <String, Object?>{'defaultActionId': item.defaultActionId};
      });
      expect(actual, expected['dropdown_no_toggle_ignores_persisted']);
    });

    test('dropdown_exclude_primary_ids', () {
      final Map<String, Object?> actual = runCase((_Env e) {
        final sut.DropdownWithDefaultActionViewItem item = _makeDropdown(
          e,
          toggle: true,
          excludeFromDropdown: true,
        );
        return <String, Object?>{
          'defaultActionId': item.defaultActionId,
          'dropdownIds': item.dropdownActions().map((Object a) => _idOf(a)).toList(),
        };
      });
      expect(actual, expected['dropdown_exclude_primary_ids']);
    });
  });
}
