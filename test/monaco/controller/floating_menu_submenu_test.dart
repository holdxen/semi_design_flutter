// Submenu entries, group-title and overflow behaviour of the floating editor
// toolbar (`contrib/floatingMenu`, MON-F-19, wave175).
//
// Upstream references (VS Code @ bfbf12b35b9, 1.148.0):
//   * `src/vs/platform/actions/common/actions.ts:31-46` `ISubmenuItem`
//     (title/submenu/icon/when/toggled/group/order — no `enablement`);
//     `:642-654` `SubmenuItemAction` (id `submenuitem.<menuId>`, label =
//     title); `:273-294` `base/common/actions.ts` `SubmenuAction.enabled`
//     hard-coded `true` (`:279`);
//   * `src/vs/platform/actions/common/menuService.ts:189-192` child menu
//     filtered by `when` + sorted; `:220-225` a submenu item becomes one
//     `SubmenuItemAction` whose children are the child groups flattened with
//     `Separator.join` (`:222`) and which is **dropped when the flattened
//     result is empty** (`:223`);
//   * `src/vs/platform/actions/browser/menuEntryActionViewItem.ts:109-165`
//     `fillInActions` inserts only `Separator`s between groups (`:134-141`) —
//     no titles; `src/vs/platform/actions/common/actions.ts:87-94`
//     `IMenuGroup.title`: "Toolbars do not show it"; `getMenuActionGroupTitle`
//     (`:756-758`) is read only by context-menu renderers
//     (`platform/contextview/browser/contextMenuHandler.ts:99`,
//     `workbench/services/contextmenu/electron-browser/contextmenuService.ts:
//     235`);
//   * overflow: `contrib/floatingMenu/browser/floatingMenu.ts:134` passes
//     `hiddenItemStrategy: Ignore` and `:139-142` passes only
//     `primaryGroup`/`useSeparatorsInPrimaryActions` — no `overflowBehavior`
//     (`platform/actions/browser/toolbar.ts:78-83,192-212`) and no
//     `responsiveBehavior` (`base/browser/ui/toolbar/toolbar.ts:83-97,
//     200-211,342-351`), so neither the `...` toggle (`toolbar.ts:324-329`)
//     nor width-based overflow ever engages for `MenuId.EditorContent`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/controller/floating_menu.dart';

ContextKeyService _context() => ContextKeyService(<String, Object?>{
  'editorTextFocus': true,
  'textInputFocus': true,
  'editorReadOnly': false,
  'writable': true,
});

FloatingMenuAction _plain(
  String id, {
  String? group,
  num? order,
  String? when,
}) => FloatingMenuAction(
  id: id,
  label: 'Action $id',
  group: group,
  order: order,
  when: when,
);

FloatingMenuAction _submenu(
  String id, {
  String? group,
  num? order,
  String? when,
  String? enablement,
  required List<FloatingMenuAction> children,
}) => FloatingMenuAction(
  id: id,
  label: 'Menu $id',
  group: group,
  order: order,
  when: when,
  enablement: enablement,
  submenu: children,
);

List<String> _ids(ResolvedFloatingMenu resolved) =>
    resolved.actions.map((FloatingMenuAction a) => a.id).toList();

/// Display entries as a string: action ids and `|` for separators.
List<String> _entries(ResolvedFloatingMenu resolved) => <String>[
  for (final FloatingMenuEntry entry in resolved.entries)
    if (entry.isSeparator) '|' else entry.action!.id,
];

void main() {
  group('submenu entries (ISubmenuItem / SubmenuItemAction)', () {
    test('a submenu is ONE toolbar button sorted by its own group/order', () {
      // `menuService.ts:220-225` pushes a single `SubmenuItemAction` into the
      // parent menu's group; its children never appear in the parent menu.
      final List<FloatingMenuAction> actions = <FloatingMenuAction>[
        _plain('first', group: 'a'),
        _submenu(
          'sub.more',
          group: 'z',
          children: <FloatingMenuAction>[
            _plain('child.one'),
            _plain('child.two'),
          ],
        ),
        _plain('second', group: 'a'),
      ];
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        actions,
        _context(),
      );

      expect(_ids(resolved), <String>['first', 'second', 'sub.more']);
      expect(_entries(resolved), <String>['first', 'second', '|', 'sub.more']);
      // Exactly one button: `hasActions`/`isSingleButton` count the submenu
      // itself, never its children (`floatingMenu.ts:79-95`).
      expect(resolved.hasActions, isTrue);
      expect(resolved.isSingleButton, isFalse);
      expect(resolved.primaryId, 'first');
    });

    test('a single submenu action is the single primary button', () {
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[
          _submenu(
            'sub.only',
            children: <FloatingMenuAction>[_plain('child.one')],
          ),
        ],
        _context(),
      );
      expect(resolved.isSingleButton, isTrue);
      expect(resolved.primaryId, 'sub.only');
      expect(resolved.isPrimary(resolved.actions.single), isTrue);
    });

    test('a submenu whose children are all `when`-hidden is dropped entirely '
        '(menuService.ts:223)', () {
      // The referenced menu yields no actions after `when` filtering, so
      // upstream never pushes the `SubmenuItemAction` (`:223`) — not even
      // as a disabled or empty button.
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[
          _plain('visible'),
          _submenu(
            'sub.empty',
            children: <FloatingMenuAction>[
              _plain('gone', when: 'unknownContextKey'),
              _plain('goneToo', when: 'unknownContextKey'),
            ],
          ),
        ],
        _context(),
      );
      expect(_ids(resolved), <String>['visible']);
    });

    test(
      'a submenu whose children are all filtered out by isVisible is dropped '
      'too',
      () {
        // The port's host-predicate surface (`isVisible`) is ANDed with
        // `when` in `isAvailable`, so it feeds the same emptiness check.
        final ResolvedFloatingMenu resolved = resolveFloatingMenu(
          <FloatingMenuAction>[
            _submenu(
              'sub.hidden',
              children: <FloatingMenuAction>[
                FloatingMenuAction(
                  id: 'child.gone',
                  label: 'Gone',
                  isVisible: () => false,
                ),
              ],
            ),
          ],
          _context(),
        );
        expect(resolved.hasActions, isFalse);
      },
    );

    test('a nested empty submenu does not count as a visible child', () {
      // `createActionGroups` recurses (`menuService.ts:221`): a child submenu
      // with no visible grandchildren is itself dropped, so it cannot keep the
      // outer submenu alive.
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[
          _submenu(
            'sub.outer',
            children: <FloatingMenuAction>[
              _submenu(
                'sub.inner',
                children: <FloatingMenuAction>[
                  _plain('gone', when: 'unknownContextKey'),
                ],
              ),
            ],
          ),
        ],
        _context(),
      );
      expect(resolved.hasActions, isFalse);
    });

    test('the submenu entry itself still obeys its own `when`', () {
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[
          _submenu(
            'sub.gated',
            when: 'unknownContextKey',
            children: <FloatingMenuAction>[_plain('child.one')],
          ),
        ],
        _context(),
      );
      expect(resolved.hasActions, isFalse);
    });

    test('the submenu button is always enabled despite enablement '
        '(SubmenuAction.enabled = true, base/common/actions.ts:279)', () {
      // `ISubmenuItem` has no `enablement` field (`actions.ts:31-46`), so
      // upstream can never disable the button; a host-provided enablement
      // on a submenu entry is ignored.
      final FloatingMenuAction action = _submenu(
        'sub.enabled',
        enablement: 'unknownContextKey',
        children: <FloatingMenuAction>[_plain('child.one')],
      );
      expect(action.isActionEnabled(_context()), isTrue);
      // A plain action still honours enablement (control case).
      expect(
        FloatingMenuAction(
          id: 'plain.gated',
          label: 'Gated',
          enablement: 'unknownContextKey',
        ).isActionEnabled(_context()),
        isFalse,
      );
    });

    test('submenus stay invisible when the host marks them unavailable', () {
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[
          FloatingMenuAction(
            id: 'sub.predicated',
            label: 'Predicated',
            isVisible: () => false,
            submenu: <FloatingMenuAction>[_plain('child.one')],
          ),
        ],
        _context(),
      );
      expect(resolved.hasActions, isFalse);
    });
  });

  group('submenu children (resolveFloatingMenuSubmenu)', () {
    test('children resolve as their own menu with separators between groups '
        '(Separator.join, menuService.ts:222)', () {
      final FloatingMenuAction menu = _submenu(
        'sub.groups',
        children: <FloatingMenuAction>[
          _plain('child.b', group: 'b'),
          _plain('child.a1', group: 'a', order: 1),
          _plain('child.a2', group: 'a', order: 2),
          _plain('child.c', group: 'c'),
        ],
      );
      final ResolvedFloatingMenu resolved = resolveFloatingMenuSubmenu(
        menu,
        _context(),
      );
      // Child groups sort like any menu (`menuService.ts:189-192`), and the
      // groups are joined with separators — `Separator.join` inserts one
      // between non-empty groups (`base/common/actions.ts:223-236`).
      expect(_ids(resolved), <String>[
        'child.a1',
        'child.a2',
        'child.b',
        'child.c',
      ]);
      expect(_entries(resolved), <String>[
        'child.a1',
        'child.a2',
        '|',
        'child.b',
        '|',
        'child.c',
      ]);
      // Separators in the child menu are independent of the toolbar's
      // `useSeparatorsInPrimaryActions`: `resolveFloatingMenuSubmenu`
      // always joins groups (`menuService.ts:222`, not `fillInActions`).
      expect(
        resolveFloatingMenu(
          menu.submenu!,
          _context(),
          useSeparatorsInPrimaryActions: false,
        ).entries.where((FloatingMenuEntry e) => e.isSeparator),
        isEmpty,
        reason: 'control: the flag only affects the top-level menu',
      );
    });

    test('children honour `when` (menuService.ts:190)', () {
      final ResolvedFloatingMenu resolved = resolveFloatingMenuSubmenu(
        _submenu(
          'sub.filtered',
          children: <FloatingMenuAction>[
            _plain('child.visible'),
            _plain('child.gone', when: 'unknownContextKey'),
          ],
        ),
        _context(),
      );
      expect(_ids(resolved), <String>['child.visible']);
      // One group only → no separator (`Separator.join` over a single group).
      expect(_entries(resolved), <String>['child.visible']);
    });

    test('resolveFloatingMenuSubmenu rejects a non-submenu entry', () {
      expect(
        () => resolveFloatingMenuSubmenu(_plain('plain'), _context()),
        throwsArgumentError,
      );
    });
  });

  group('group titles are not modelled (pinned deviation)', () {
    test('the toolbar path yields only actions and separators, never titles '
        '(IMenuGroup.title: "Toolbars do not show it", actions.ts:87-94)', () {
      // Upstream `fillInActions` inserts `Separator`s between primary
      // groups (`menuEntryActionViewItem.ts:134-141`) and nothing else;
      // `getMenuActionGroupTitle` is consumed only by context-menu
      // renderers (`contextMenuHandler.ts:99`, `contextmenuService.ts:235`).
      // The port's entry model has exactly two kinds — action and
      // separator — so a group title has nowhere to live; this pins that
      // the residual "IMenuGroup 标题" item is an upstream-no-consumer
      // finding for `MenuId.EditorContent`, not a missing feature.
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[
          _plain('nav.one', group: 'navigation'),
          _plain('other.one', group: 'zz'),
          _plain('falsy.one'),
        ],
        _context(),
      );
      // Exactly five entries: three actions and two separators — no third
      // kind of entry (a title) can appear anywhere in the sequence.
      expect(resolved.entries, hasLength(5));
      // Two group boundaries → exactly two separators.
      expect(_entries(resolved), <String>[
        'nav.one',
        '|',
        'other.one',
        '|',
        'falsy.one',
      ]);
    });
  });

  group('no overflow (pinned deviation)', () {
    test(
      'every available primary action renders — no cap, no hidden bucket',
      () {
        // `floatingMenu.ts:139-142` passes no `overflowBehavior.maxItems`
        // (`toolbar.ts:192-212`) and no `responsiveBehavior`
        // (`toolbar.ts:200-211`), and `primaryGroup: () => true` leaves the
        // secondary bucket empty so the `...` toggle
        // (`base/browser/ui/toolbar/toolbar.ts:324-329`) never appears.
        // The port therefore renders every action regardless of count.
        final List<FloatingMenuAction> actions = <FloatingMenuAction>[
          for (int i = 0; i < 40; i++) _plain('action.$i', group: 'g$i'),
        ];
        final ResolvedFloatingMenu resolved = resolveFloatingMenu(
          actions,
          _context(),
        );
        expect(resolved.actions, hasLength(40));
        // 40 groups → 39 separators, 40 action entries, nothing dropped.
        expect(
          resolved.entries.where((FloatingMenuEntry e) => e.isSeparator),
          hasLength(39),
        );
        expect(resolved.unresolvedCodiconIds, isEmpty);
      },
    );
  });

  group('submenu trigger labels (SubmenuEntryActionViewItem)', () {
    test('the trigger renders title only, never `label (keybinding)`', () {
      // `DropdownMenuActionViewItem.renderLabel`
      // (`base/browser/ui/dropdown/dropdownActionViewItem.ts:127-148`) draws
      // the action label/class only; the keybinding provider feeds the
      // dropdown's ROWS (`:105-110`), not the trigger, and the trigger's id
      // is `submenuitem.<menuId>` (`actions.ts:652`), which no command
      // keybinding resolves anyway. The port's widget passes a null
      // keybinding label for submenu entries; the model documents the
      // composition for it.
      final FloatingMenuAction menu = _submenu(
        'editor.action.quickCommand',
        children: <FloatingMenuAction>[_plain('child.one')],
      );
      // The widget passes a null keybinding label for submenu entries, so the
      // rendered trigger text is the bare title (control: a plain action with
      // a keybinding label would compose `label (keybinding)`).
      expect(floatingMenuActionLabel(menu), menu.label);
      expect(floatingMenuActionTooltip(menu), menu.label);
      expect(
        floatingMenuActionLabel(
          _plain('editor.action.quickCommand'),
          keybindingLabel: '⌘⇧P',
        ),
        'Action editor.action.quickCommand (⌘⇧P)',
        reason: 'control: plain actions still compose the keybinding',
      );
    });
  });
}
