// Widget-level behaviour of primary menu group separators and keybinding
// labels/tooltips in the floating editor toolbar (`contrib/floatingMenu`,
// MON-F-19, wave162).
//
// Upstream references (VS Code @ bfbf12b35b9, 1.148.0):
//   * `src/vs/editor/contrib/floatingMenu/browser/floatingMenu.ts:79-95`
//     filters `Separator.ID` out of `primaryActions`, so separators never count
//     for `hasActions`, `isSingleButton` or `menuPrimaryActionId`;
//   * `floatingMenu.ts:139-142` passes `toolbarOptions: { primaryGroup: () =>
//     true, useSeparatorsInPrimaryActions: true }`;
//   * `src/vs/platform/actions/browser/menuEntryActionViewItem.ts:129-151`
//     pushes `new Separator()` before each primary group after the first;
//   * `src/vs/base/browser/ui/actionbar/actionbar.css:89-97` draws a horizontal
//     action-bar separator as a 1px x 16px block coloured
//     `--vscode-disabledForeground` with 4px horizontal margin;
//   * `src/vs/editor/contrib/floatingMenu/browser/floatingMenu.css:43-45`
//     `.actions-container { gap: 4px }`;
//   * `floatingMenu.ts:122-132` builds `${label} (${keybindingLabel})` and
//     passes `keybindingNotRenderedWithLabel: true`, so the keybinding is not
//     rendered as a separate span (`base/browser/ui/actionbar/actionViewItems.ts:
//     325-330`);
//   * `floatingMenu.ts:116-119` adds `primary` to the first primary action;
//   * `src/vs/platform/actions/browser/menuEntryActionViewItem.ts:285-295` +
//     `src/vs/platform/keybinding/common/abstractKeybindingService.ts:428-440`
//     append the keybinding to `tooltip || label` for the hover/aria text.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/floating_menu.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;

const ValueKey<String> _menuKey = ValueKey<String>('monaco-floating-menu');
const ValueKey<String> _singleKey = ValueKey<String>(
  'monaco-floating-menu-single',
);
const ValueKey<String> _multiKey = ValueKey<String>(
  'monaco-floating-menu-multi',
);

ValueKey<String> _actionKey(String id) =>
    ValueKey<String>('monaco-floating-menu-action-$id');

ValueKey<String> _separatorKey(int index) =>
    ValueKey<String>('monaco-floating-menu-separator-$index');

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  FloatingMenuConfig? floatingMenu,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'foo bar',
    options: MonacoEditorOptions(),
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 320,
          child: SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            theme: SemiCodeTheme.vs,
            floatingMenu: floatingMenu ?? const FloatingMenuConfig(),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return controller;
}

void _testLinux(String description, Future<void> Function(WidgetTester) body) {
  testWidgets(description, (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

Iterable<Semantics> _semantics(WidgetTester tester) =>
    tester.widgetList<Semantics>(find.byType(Semantics));

void main() {
  _testLinux('renders a separator between distinct primary groups', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      floatingMenu: const FloatingMenuConfig(
        actions: <FloatingMenuAction>[
          FloatingMenuAction(id: 'g.alpha1', label: 'Alpha 1', group: 'alpha'),
          FloatingMenuAction(id: 'g.alpha2', label: 'Alpha 2', group: 'alpha'),
          FloatingMenuAction(id: 'g.zeta', label: 'Zeta', group: 'zeta'),
          FloatingMenuAction(id: 'g.none', label: 'No Group'),
        ],
      ),
    );
    expect(find.byKey(_menuKey), findsOneWidget);
    expect(find.byKey(_multiKey), findsOneWidget);
    // Three distinct groups (`alpha`, `zeta`, falsy) -> two separators.
    expect(find.byKey(_separatorKey(0)), findsOneWidget);
    expect(find.byKey(_separatorKey(1)), findsOneWidget);
    expect(find.byKey(_separatorKey(2)), findsNothing);

    // The separator is a 1x16px block in `disabledForeground` with 4px
    // horizontal margin (`actionbar.css:89-97`).
    final Container separator = tester.widget<Container>(
      find.byKey(_separatorKey(0)),
    );
    expect(separator.constraints?.maxWidth, 1);
    expect(separator.constraints?.maxHeight, 16);
    expect(separator.margin, const EdgeInsets.symmetric(horizontal: 4));
    expect(separator.color, const Color(0x80616161));
    // Separator is not an action button.
    expect(
      find.descendant(
        of: find.byKey(_separatorKey(0)),
        matching: find.byType(GestureDetector),
      ),
      findsNothing,
    );
    expect(
      find.byKey(_actionKey('g.alpha1')),
      findsOneWidget,
      reason: 'separators do not replace actions',
    );
    // Primary is the first action of the first group, not a separator.
    expect(_menuKeyActions(tester), <String>[
      'g.alpha1',
      'g.alpha2',
      'g.zeta',
      'g.none',
    ]);
  });

  _testLinux('no separator within a single group or without groups', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      floatingMenu: const FloatingMenuConfig(
        actions: <FloatingMenuAction>[
          FloatingMenuAction(id: 'g.a', label: 'A', group: 'alpha'),
          FloatingMenuAction(id: 'g.b', label: 'B', group: 'alpha'),
        ],
      ),
    );
    expect(find.byKey(_separatorKey(0)), findsNothing);
    await _pumpEditor(
      tester,
      floatingMenu: const FloatingMenuConfig(
        actions: <FloatingMenuAction>[
          FloatingMenuAction(id: 'g.a', label: 'A'),
          FloatingMenuAction(id: 'g.b', label: 'B'),
        ],
      ),
    );
    expect(find.byKey(_separatorKey(0)), findsNothing);
  });

  _testLinux('separators do not count for single-button or action count', (
    WidgetTester tester,
  ) async {
    // Two groups but only one visible action (the zeta action is hidden by
    // `when`): upstream filters `Separator.ID` out before computing
    // `isSingleButton` (`floatingMenu.ts:79-95`), so this is the single-button
    // presentation with no separator.
    await _pumpEditor(
      tester,
      floatingMenu: const FloatingMenuConfig(
        actions: <FloatingMenuAction>[
          FloatingMenuAction(id: 'g.a', label: 'A', group: 'alpha'),
          FloatingMenuAction(
            id: 'g.hidden',
            label: 'Hidden',
            group: 'zeta',
            when: 'editorHasSelection',
          ),
        ],
      ),
    );
    expect(find.byKey(_singleKey), findsOneWidget);
    expect(find.byKey(_multiKey), findsNothing);
    expect(find.byKey(_separatorKey(0)), findsNothing);
    expect(find.byKey(_actionKey('g.a')), findsOneWidget);
  });

  _testLinux('useSeparatorsInPrimaryActions: false renders a flat row', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      floatingMenu: const FloatingMenuConfig(
        useSeparatorsInPrimaryActions: false,
        actions: <FloatingMenuAction>[
          FloatingMenuAction(id: 'g.alpha', label: 'Alpha', group: 'alpha'),
          FloatingMenuAction(id: 'g.zeta', label: 'Zeta', group: 'zeta'),
        ],
      ),
    );
    expect(find.byKey(_separatorKey(0)), findsNothing);
    expect(find.byKey(_multiKey), findsOneWidget);
    expect(find.byKey(_actionKey('g.alpha')), findsOneWidget);
    expect(find.byKey(_actionKey('g.zeta')), findsOneWidget);
  });

  _testLinux('default actions share one group: no separator', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);
    expect(find.byKey(_menuKey), findsOneWidget);
    expect(find.byKey(_separatorKey(0)), findsNothing);
  });

  _testLinux('group order decides button order and the primary highlight', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      floatingMenu: const FloatingMenuConfig(
        actions: <FloatingMenuAction>[
          FloatingMenuAction(id: 'g.none', label: 'None'),
          FloatingMenuAction(id: 'g.zeta', label: 'Zeta', group: 'zeta'),
          FloatingMenuAction(id: 'g.nav', label: 'Nav', group: 'navigation'),
        ],
      ),
    );
    expect(_menuKeyActions(tester), <String>['g.nav', 'g.zeta', 'g.none']);
    // The first action button in the visual row is the navigation action; it
    // has the primary button background and sits before the separator.
    final GestureDetector nav = tester.widget<GestureDetector>(
      find.byKey(_actionKey('g.nav')),
    );
    final BoxDecoration navDecoration =
        (nav.child! as Container).decoration! as BoxDecoration;
    expect(navDecoration.color, const Color(0xFF007ACC));
    final GestureDetector zeta = tester.widget<GestureDetector>(
      find.byKey(_actionKey('g.zeta')),
    );
    final BoxDecoration zetaDecoration =
        (zeta.child! as Container).decoration! as BoxDecoration;
    expect(zetaDecoration.color, const Color(0x00000000));
    // Separator sits between nav and zeta.
    expect(
      tester.getTopLeft(find.byKey(_separatorKey(0))).dx,
      greaterThan(tester.getTopLeft(find.byKey(_actionKey('g.nav'))).dx),
    );
    expect(
      tester.getTopLeft(find.byKey(_separatorKey(0))).dx,
      lessThan(tester.getTopLeft(find.byKey(_actionKey('g.zeta'))).dx),
    );
  });

  _testLinux('keybinding labels are one text, tooltips append the keybinding', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);
    // Default actions: Format Document is not wired (no formatter).
    // Inspect Tokens has no keybinding, tooltip is its alias.
    // Quick Command has F1; label becomes `显示并运行命令 (F1)` as a single Text
    // (no separate keybinding span: `keybindingNotRenderedWithLabel: true`).
    expect(
      find.descendant(
        of: find.byKey(_actionKey('editor.action.quickCommand')),
        matching: find.byType(Text),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(_actionKey('editor.action.quickCommand')),
              matching: find.byType(Text),
            ),
          )
          .data,
      '显示并运行命令 (F1)',
    );
    final Iterable<String?> tooltips = _semantics(tester)
        .map((Semantics s) => s.properties.tooltip);
    // `appendKeybinding('Command Palette', 'editor.action.quickCommand')`
    // (`abstractKeybindingService.ts:428-440`) -> "Command Palette (F1)".
    expect(tooltips, contains('Command Palette (F1)'));
    // Inspect Tokens has no keybinding upstream, so no suffix is appended.
    expect(tooltips, contains('Developer: Inspect Tokens'));
    expect(
      tooltips.any((String? t) => t == 'Developer: Inspect Tokens (F1)'),
      isFalse,
    );
  });

  _testLinux('an explicit keybinding label feeds both label and tooltip', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      floatingMenu: const FloatingMenuConfig(
        actions: <FloatingMenuAction>[
          FloatingMenuAction(
            id: 'test.labeled',
            label: 'Labeled',
            tooltip: 'Labeled Tooltip',
            keybindingLabel: 'Alt+L',
          ),
          FloatingMenuAction(
            id: 'test.plain',
            label: 'Plain',
            keybindingLabel: '',
          ),
        ],
      ),
    );
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(_actionKey('test.labeled')),
              matching: find.byType(Text),
            ),
          )
          .data,
      'Labeled (Alt+L)',
    );
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(_actionKey('test.plain')),
              matching: find.byType(Text),
            ),
          )
          .data,
      'Plain',
    );
    final Iterable<String?> tooltips = _semantics(tester)
        .map((Semantics s) => s.properties.tooltip);
    expect(tooltips, contains('Labeled Tooltip (Alt+L)'));
    expect(tooltips, contains('Plain'));
  });

  _testLinux('separators are not semantics buttons', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      floatingMenu: const FloatingMenuConfig(
        actions: <FloatingMenuAction>[
          FloatingMenuAction(id: 'g.a', label: 'A', group: 'alpha'),
          FloatingMenuAction(id: 'g.b', label: 'B', group: 'zeta'),
        ],
      ),
    );
    final Finder buttons = find.bySemanticsLabel(RegExp('.+'));
    // `find.bySemanticsLabel` traverses semantics; the separator has no label
    // and no button semantics.
    expect(buttons, findsWidgets);
    for (final Semantics s in _semantics(tester)) {
      if (s.properties.label == '') {
        expect(s.properties.button, isFalse);
      }
    }
    // Tapping where the separator sits does not invoke any action or hide it.
    await tester.tap(find.byKey(_separatorKey(0)), warnIfMissed: false);
    await tester.pump();
    expect(find.byKey(_separatorKey(0)), findsOneWidget);
    expect(find.byKey(_actionKey('g.a')), findsOneWidget);
    expect(find.byKey(_actionKey('g.b')), findsOneWidget);
  });
}

/// Visible action ids in row order (ignoring separators and non-action
/// descendants).
List<String> _menuKeyActions(WidgetTester tester) {
  final List<Element> actions = find
      .descendant(
        of: find.byKey(_menuKey),
        matching: find.byWidgetPredicate(
          (Widget widget) =>
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>).value.startsWith(
                'monaco-floating-menu-action-',
              ),
        ),
      )
      .evaluate()
      .toList();
  actions.sort(
    (Element a, Element b) => tester
        .getTopLeft(find.byElementPredicate((Element e) => e == a))
        .dx
        .compareTo(
          tester.getTopLeft(find.byElementPredicate((Element e) => e == b)).dx,
        ),
  );
  return <String>[
    for (final Element e in actions)
      (e.widget.key! as ValueKey<String>).value.substring(
        'monaco-floating-menu-action-'.length,
      ),
  ];
}
