// Menu group ordering, separators and keybinding-label semantics for the
// floating editor toolbar (`contrib/floatingMenu`, MON-F-19, wave162).
//
// Upstream references (VS Code @ bfbf12b35b9, 1.148.0):
//   * `src/vs/platform/actions/common/actions.ts:18-29` `IMenuItem.group` /
//     `IMenuItem.order`; `:84-94` `IMenuGroup`;
//   * `src/vs/platform/actions/common/menuService.ts:338-343`
//     `MenuInfo.createActionGroups` filters items by `when`;
//     `:345-391` `MenuInfo.compareMenuItems` (falsy group last, `'navigation'`
//     first, lexical group order via `localeCompare`, `order || 0` ascending,
//     title tie-break); `:175-180` `groupMenuItems` groups adjacent items by
//     `group || ''`; `:228-230` drops empty groups;
//   * `src/vs/platform/actions/browser/menuEntryActionViewItem.ts:129-151`
//     `fillInActions` pushes `new Separator()` before a primary group when the
//     target already has actions and `useSeparatorsInPrimaryActions` is true
//     (`:134-136`), and before every secondary group (`:139-141`);
//   * `src/vs/base/common/actions.ts:241-254` `Separator.clean` removes
//     leading/trailing/consecutive separators;
//   * `src/vs/platform/actions/browser/toolbar.ts:218` applies `Separator.clean`;
//     `:422-431` `_updateToolbar` calls `getActionBarActions` with
//     `primaryGroup`, `shouldInlineSubmenu`, `useSeparatorsInPrimaryActions`;
//   * `src/vs/editor/contrib/floatingMenu/browser/floatingMenu.ts:79-95` filters
//     `Separator.ID` out of `primary` for `hasActions` / `isSingleButton` /
//     `menuPrimaryActionId`; `:139-142` passes `primaryGroup: () => true`,
//     `useSeparatorsInPrimaryActions: true`; `:122-131` `updateLabel` builds
//     `${label} (${keybindingLabel})`; `:132`
//     `keybindingNotRenderedWithLabel: true`;
//   * `src/vs/platform/actions/browser/menuEntryActionViewItem.ts:285-295` +
//     `src/vs/platform/keybinding/common/abstractKeybindingService.ts:428-440`
//     appends the keybinding label to `tooltip || label`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/controller/floating_menu.dart';

ContextKeyService _context({bool focused = true}) =>
    ContextKeyService(<String, Object?>{
      'editorTextFocus': focused,
      'textInputFocus': focused,
      'editorReadOnly': false,
      'writable': true,
    });

FloatingMenuAction _action(
  String id, {
  String? group,
  num? order,
  String? when,
  String? tooltip,
  String? keybindingLabel,
}) => FloatingMenuAction(
  id: id,
  label: 'Action $id',
  group: group,
  order: order,
  when: when,
  tooltip: tooltip,
  keybindingLabel: keybindingLabel,
);

List<String> _ids(ResolvedFloatingMenu resolved) =>
    resolved.actions.map((FloatingMenuAction a) => a.id).toList();

/// Display entries as a string: action ids and `|` for separators.
List<String> _entries(ResolvedFloatingMenu resolved) => <String>[
  for (final FloatingMenuEntry entry in resolved.entries)
    if (entry.isSeparator) '|' else entry.action!.id,
];

void main() {
  group('menu group ordering (MenuInfo.compareMenuItems)', () {
    test(
      'orders groups like upstream: navigation first, lexical, falsy last',
      () {
        // `menuService.ts:349-375`: falsy groups come last, 'navigation' first,
        // other groups sort lexically with localeCompare.
        final List<FloatingMenuAction> actions = <FloatingMenuAction>[
          _action('noGroupA'),
          _action('zeta', group: 'zeta'),
          _action('nav', group: 'navigation'),
          _action('alpha', group: 'alpha'),
          _action('noGroupB'),
        ];
        final ResolvedFloatingMenu resolved = resolveFloatingMenu(
          actions,
          _context(),
        );
        expect(_ids(resolved), <String>[
          'nav',
          'alpha',
          'zeta',
          'noGroupA',
          'noGroupB',
        ]);
        // The first visible action stays the primary one.
        expect(resolved.primaryId, 'nav');
      },
    );

    test(
      'lexical group order uses the ported localeCompare, not code units',
      () {
        // ICU order puts digits before letters and punctuation before digits
        // (`quick_access.dart` `localeCompare`); `'1_a'` < `'2_a'` < `'a'` and
        // `'_a'` sorts before `'1_a'`.
        final List<FloatingMenuAction> actions = <FloatingMenuAction>[
          _action('letters', group: 'a'),
          _action('two', group: '2_a'),
          _action('underscore', group: '_a'),
          _action('one', group: '1_a'),
        ];
        final ResolvedFloatingMenu resolved = resolveFloatingMenu(
          actions,
          _context(),
        );
        expect(_ids(resolved), <String>['underscore', 'one', 'two', 'letters']);
      },
    );

    test(
      'orders within a group by ascending order || 0 (null behaves as 0)',
      () {
        // `menuService.ts:377-384`: `const aPrio = a.order || 0`.
        final List<FloatingMenuAction> actions = <FloatingMenuAction>[
          _action('ten', group: 'g', order: 10),
          _action('two', group: 'g', order: 2),
          _action('late', group: 'g'),
          _action('one', group: 'g', order: 1),
        ];
        final ResolvedFloatingMenu resolved = resolveFloatingMenu(
          actions,
          _context(),
        );
        expect(_ids(resolved), <String>['late', 'one', 'two', 'ten']);
      },
    );

    test('equal orders keep the configured order (stable within a group)', () {
      // Upstream breaks equal-order ties by comparing command titles
      // (`menuService.ts:386-397`); the port keeps the configured order as the
      // deterministic analogue for lists without explicit title metadata.
      final List<FloatingMenuAction> actions = <FloatingMenuAction>[
        _action('b', group: 'g', order: 1),
        _action('a', group: 'g', order: 1),
        _action('c', group: 'g', order: 1),
      ];
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        actions,
        _context(),
      );
      expect(_ids(resolved), <String>['b', 'a', 'c']);
    });

    test('actions without group or order keep the configured order', () {
      final List<FloatingMenuAction> actions = <FloatingMenuAction>[
        _action('first'),
        _action('second'),
        _action('third'),
      ];
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        actions,
        _context(),
      );
      expect(_ids(resolved), <String>['first', 'second', 'third']);
      expect(resolved.primaryId, 'first');
    });

    test('when-hidden actions do not participate in ordering', () {
      // `MenuInfo.createActionGroups` filters by `when` before grouping
      // (`menuService.ts:338-343`); empty groups are dropped (`:228-230`).
      final List<FloatingMenuAction> actions = <FloatingMenuAction>[
        _action('hiddenNav', group: 'navigation', when: 'editorHasSelection'),
        _action('alpha', group: 'alpha'),
        _action('visibleNoGroup', when: 'editorTextFocus'),
      ];
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        actions,
        _context(),
      );
      expect(_ids(resolved), <String>['alpha', 'visibleNoGroup']);
      // The hidden navigation group leaves no leading separator behind.
      expect(_entries(resolved), <String>['alpha', '|', 'visibleNoGroup']);
    });

    test('group strings are compared verbatim (no trimming)', () {
      // `MenuInfo.compareMenuItems` compares `a.group || ''` as-is.
      final List<FloatingMenuAction> actions = <FloatingMenuAction>[
        _action('space', group: ' a'),
        _action('plain', group: 'a'),
      ];
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        actions,
        _context(),
      );
      // localeCompare puts the space variable before 'a'.
      expect(_ids(resolved), <String>['space', 'plain']);
      expect(_entries(resolved), <String>['space', '|', 'plain']);
    });
  });

  group('primary group separators (fillInActions + Separator.clean)', () {
    test('inserts one separator between distinct primary groups only', () {
      // `menuEntryActionViewItem.ts:134-136`: `if (target.length > 0 &&
      // useSeparatorsInPrimaryActions) target.push(new Separator())`.
      final List<FloatingMenuAction> actions = <FloatingMenuAction>[
        _action('a1', group: 'alpha'),
        _action('a2', group: 'alpha'),
        _action('z1', group: 'zeta'),
        _action('n1'),
        _action('n2'),
      ];
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        actions,
        _context(),
      );
      expect(_entries(resolved), <String>[
        'a1',
        'a2',
        '|',
        'z1',
        '|',
        'n1',
        'n2',
      ]);
      // Separators are not actions.
      expect(_ids(resolved), <String>['a1', 'a2', 'z1', 'n1', 'n2']);
    });

    test('a single group produces no separator', () {
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[
          _action('a', group: 'alpha'),
          _action('b', group: 'alpha'),
          _action('c', group: 'alpha'),
        ],
        _context(),
      );
      expect(_entries(resolved), <String>['a', 'b', 'c']);
      expect(
        resolved.entries.any((FloatingMenuEntry entry) => entry.isSeparator),
        isFalse,
      );
    });

    test('configs without group fields render no separators', () {
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[_action('a'), _action('b'), _action('c')],
        _context(),
      );
      expect(_entries(resolved), <String>['a', 'b', 'c']);
      expect(resolved.entries, hasLength(3));
    });

    test('useSeparatorsInPrimaryActions: false renders a flat list', () {
      // `floatingMenu.ts:81-82` filters `Separator.ID` out of `primary`.
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[
          _action('a', group: 'alpha'),
          _action('z', group: 'zeta'),
          _action('n'),
        ],
        _context(),
        useSeparatorsInPrimaryActions: false,
      );
      expect(_entries(resolved), <String>['a', 'z', 'n']);
      expect(
        resolved.entries.any((FloatingMenuEntry entry) => entry.isSeparator),
        isFalse,
      );
    });

    test('never leads or trails with a separator, even with hidden groups', () {
      // `Separator.clean` (`base/common/actions.ts:241-254`);
      // `toolbar.ts:218`.
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[
          _action('hiddenFirst', group: 'aaa', when: 'editorHasSelection'),
          _action('a', group: 'bbb'),
          _action('hiddenLast', group: 'zzz', when: 'editorHasSelection'),
        ],
        _context(),
      );
      expect(_entries(resolved), <String>['a']);
      expect(resolved.entries.first.isSeparator, isFalse);
      expect(resolved.entries.last.isSeparator, isFalse);
    });

    test('separators are ignored for hasActions and isSingleButton', () {
      // `floatingMenu.ts:79-85`: `primary.filter(a => a.id !== Separator.ID)`
      // feeds `hasActions`; `:95` computes `isSingleButton` from the filtered
      // list.
      final ResolvedFloatingMenu twoGroupsOneAction = resolveFloatingMenu(
        <FloatingMenuAction>[
          _action('a', group: 'alpha'),
          _action('hidden', group: 'zeta', when: 'editorHasSelection'),
        ],
        _context(),
      );
      expect(twoGroupsOneAction.entries, hasLength(1));
      expect(twoGroupsOneAction.actions, hasLength(1));
      expect(twoGroupsOneAction.hasActions, isTrue);
      expect(twoGroupsOneAction.isSingleButton, isTrue);

      final ResolvedFloatingMenu twoGroupsTwoActions = resolveFloatingMenu(
        <FloatingMenuAction>[
          _action('a', group: 'alpha'),
          _action('z', group: 'zeta'),
        ],
        _context(),
      );
      // entries: a, |, z -> three entries but two actions.
      expect(twoGroupsTwoActions.entries, hasLength(3));
      expect(twoGroupsTwoActions.actions, hasLength(2));
      expect(twoGroupsTwoActions.isSingleButton, isFalse);
      expect(
        twoGroupsTwoActions.isPrimary(twoGroupsTwoActions.actions[0]),
        isTrue,
      );
      expect(
        twoGroupsTwoActions.isPrimary(twoGroupsTwoActions.actions[1]),
        isFalse,
      );
    });

    test(
      'the primary action is the first action of the first non-empty group',
      () {
        final ResolvedFloatingMenu resolved = resolveFloatingMenu(
          <FloatingMenuAction>[
            _action('noGroup', order: 1),
            _action('z2', group: 'zeta', order: 2),
            _action('z1', group: 'zeta', order: 1),
            _action('nav', group: 'navigation', order: 5),
          ],
          _context(),
        );
        expect(_ids(resolved), <String>['nav', 'z1', 'z2', 'noGroup']);
        expect(resolved.primaryId, 'nav');
        expect(_entries(resolved), <String>[
          'nav',
          '|',
          'z1',
          'z2',
          '|',
          'noGroup',
        ]);
      },
    );

    test('entries are unmodifiable', () {
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[_action('a', group: 'alpha')],
        _context(),
      );
      expect(
        () => resolved.entries.add(const FloatingMenuEntry.separator()),
        throwsUnsupportedError,
      );
    });

    test('explicit entries passed to the constructor are kept as entries', () {
      final FloatingMenuAction a = _action('a', group: 'alpha');
      final FloatingMenuAction b = _action('b', group: 'zeta');
      final ResolvedFloatingMenu resolved = ResolvedFloatingMenu.withEntries(
        actions: <FloatingMenuAction>[a, b],
        primaryId: 'a',
        entries: <FloatingMenuEntry>[
          FloatingMenuEntry.action(a),
          const FloatingMenuEntry.separator(),
          FloatingMenuEntry.action(b),
        ],
      );
      expect(_entries(resolved), <String>['a', '|', 'b']);
      // Default constructor (no entries) derives one action entry per action.
      final ResolvedFloatingMenu plain = ResolvedFloatingMenu(
        actions: <FloatingMenuAction>[a, b],
        primaryId: 'a',
      );
      expect(_entries(plain), <String>['a', 'b']);
    });
  });

  group('FloatingMenuConfig.useSeparatorsInPrimaryActions', () {
    test('defaults to true (upstream floatingMenu.ts:141)', () {
      const FloatingMenuConfig config = FloatingMenuConfig();
      expect(config.useSeparatorsInPrimaryActions, isTrue);
    });

    test('can be turned off', () {
      const FloatingMenuConfig config = FloatingMenuConfig(
        useSeparatorsInPrimaryActions: false,
      );
      expect(config.useSeparatorsInPrimaryActions, isFalse);
    });
  });

  group('keybinding label and tooltip composition', () {
    test('label appends (keybinding) only when the label is non-empty', () {
      // `floatingMenu.ts:126-130`: `keybindingLabel ? `${label} (${kb})` :
      // label`.
      const FloatingMenuAction action = FloatingMenuAction(
        id: 'a',
        label: 'Alpha',
      );
      expect(floatingMenuActionLabel(action), 'Alpha');
      expect(
        floatingMenuActionLabel(action, keybindingLabel: 'Ctrl+K'),
        'Alpha (Ctrl+K)',
      );
      expect(
        floatingMenuActionLabel(action, keybindingLabel: ''),
        'Alpha',
        reason:
            'an empty keybinding label is falsy upstream and appends nothing',
      );
    });

    test('tooltip appends (keybinding) to tooltip || label', () {
      // `menuEntryActionViewItem.ts:285-295` + `appendKeybinding` at
      // `abstractKeybindingService.ts:428-440`.
      const FloatingMenuAction withTooltip = FloatingMenuAction(
        id: 'a',
        label: 'Alpha',
        tooltip: 'Alpha Tooltip',
      );
      const FloatingMenuAction withoutTooltip = FloatingMenuAction(
        id: 'b',
        label: 'Beta',
      );
      expect(floatingMenuActionTooltip(withTooltip), 'Alpha Tooltip');
      expect(
        floatingMenuActionTooltip(withTooltip, keybindingLabel: 'F1'),
        'Alpha Tooltip (F1)',
      );
      expect(floatingMenuActionTooltip(withoutTooltip), 'Beta');
      expect(
        floatingMenuActionTooltip(withoutTooltip, keybindingLabel: 'F1'),
        'Beta (F1)',
      );
    });

    test('an explicit empty tooltip falls back to the label like `tooltip || label`', () {
      const FloatingMenuAction action = FloatingMenuAction(
        id: 'a',
        label: 'Alpha',
        tooltip: '',
      );
      expect(floatingMenuActionTooltip(action), 'Alpha');
      expect(
        floatingMenuActionTooltip(action, keybindingLabel: 'F1'),
        'Alpha (F1)',
      );
    });

    test('tooltip and label with blank labels behave consistently', () {
      // Upstream guards the label assignment with `this.options.label &&
      // this.label` (`floatingMenu.ts:126`); the port's label text is always
      // assigned, so both empty-label cases compose the same way.
      const FloatingMenuAction blank = FloatingMenuAction(id: 'a', label: '');
      expect(floatingMenuActionLabel(blank), '');
      expect(floatingMenuActionLabel(blank, keybindingLabel: 'F1'), ' (F1)');
      expect(floatingMenuActionTooltip(blank), '');
      expect(floatingMenuActionTooltip(blank, keybindingLabel: 'F1'), ' (F1)');
    });
  });
}
