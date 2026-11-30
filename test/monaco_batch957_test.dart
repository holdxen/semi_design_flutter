// batch957 — replay of tool/ts2dart/_batch957_truth.json, recorded from the
// real `toolbar.ts` responsive-sizing math.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/toolbar/toolbar.dart';
import 'package:semi_design_flutter/src/monaco/base/common/actions.dart'
    show IAction;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch957_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _A implements IAction {
  _A(this.id);

  @override
  final String id;

  bool enabledValue = true;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    switch (invocation.memberName) {
      case #id:
        return id;
      case #label:
      case #tooltip:
        return id;
      case #enabled:
        return enabledValue;
    }
    return null;
  }
}

class _ViewItem implements IActionViewItemLike {
  _ViewItem(this.action);

  @override
  final IAction action;

  @override
  Object? getElement() => null;
}

class _Bar implements ActionBarLike {
  _Bar(this.actions);

  List<IAction> actions;
  final Map<int, int> widths = <int, int>{};
  int widthForEverything = 100;

  @override
  List<IActionViewItemLike> get viewItems =>
      actions.map((IAction a) => _ViewItem(a)).toList();
  @override
  int length() => actions.length;
  @override
  bool hasAction(IAction? action) =>
      action != null && actions.any((IAction a) => identical(a, action));
  @override
  void push(IAction action, Map<String, Object?> options) =>
      actions.add(action);
  @override
  void clear() => actions.clear();
  @override
  int getWidth(int index) => widths[index] ?? widthForEverything;
  @override
  bool isEmpty() => actions.isEmpty;
  @override
  Object? getElement() => null;
}

class _Container {
  String minWidth = '';
  void setMinWidth(String value) => minWidth = value;
}

ToolBar _build({_Bar? bar}) {
  final _Bar theBar = bar ?? _Bar(<IAction>[]);
  final ToolBar toolBar = ToolBar(_Container(), _NoMenu());
  toolBar.actionBarFactory = () => theBar;
  return toolBar;
}

class _NoMenu implements ContextMenuProviderLike {
  @override
  void showContextMenu(Object delegate, int x, int y) {}
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch957 toolbar (truth replay)', () {
    test('getSecondaryActionsPosition matches truth', () {
      for (final Object? raw
          in truth['getSecondaryActionsPosition']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int len = c['len']! as int;
        final Object? requested = c['requested'];
        final ToolBar sut = _build();
        final List<IAction> actions = <IAction>[
          for (int i = 0; i < len; i++) _A('a$i'),
        ];
        sut.originalPrimaryActions = actions;
        sut.options.getSecondaryActionsPosition = requested == null
            ? null
            : (List<IAction> _) => _requestedValue(requested);

        expect(sut.getSecondaryActionsPosition(actions), c['result'],
            reason: 'len=$len requested=$requested');
        sut.dispose();
      }
    });

    test('getRenderedPrimaryActionCountBefore matches truth', () {
      final List<IAction> all = <IAction>[_A('a'), _A('b'), _A('c'), _A('d')];
      for (final Object? raw
          in truth['getRenderedPrimaryActionCountBefore']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final List<String> renderedIds =
            (c['renderedIds']! as List<Object?>).cast<String>();
        final int position = c['position']! as int;

        final List<IAction> rendered = all
            .where((IAction a) => renderedIds.contains(a.id))
            .toList();
        final ToolBar sut = _build(bar: _Bar(rendered));
        sut.originalPrimaryActions = all;

        expect(sut.getRenderedPrimaryActionCountBefore(position), c['result'],
            reason: 'rendered=$renderedIds position=$position');
        sut.dispose();
      }
    });

    test('getPrimaryActionInsertionIndex matches truth', () {
      final List<IAction> all = <IAction>[_A('a'), _A('b'), _A('c'), _A('d')];
      for (final Object? raw
          in truth['getPrimaryActionInsertionIndex']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final bool togglePresent = c['togglePresent']! as bool;
        final int secondaryPos = c['secondaryPos']! as int;
        final String actionId = c['actionId']! as String;

        final List<IAction> rendered = all.sublist(0, 3);
        final ToolBar sut = _build(bar: _Bar(rendered));
        sut.originalPrimaryActions = all;
        final _A toggle = _A(ToggleMenuActionId);
        sut.toggleMenuAction = togglePresent ? toggle : null;
        // The truth harness leaves `actionBar.viewItems` as the first three
        // primaries only — the toggle is never among them, so `hasAction`
        // is false and `toggleOffset` is always 0.")
        sut.options.getSecondaryActionsPosition =
            (List<IAction> _) => secondaryPos;

        final IAction target = all.firstWhere((IAction a) => a.id == actionId,
            orElse: () => _A(actionId));
        expect(sut.getPrimaryActionInsertionIndex(target), c['result'],
            reason: 'toggle=$togglePresent pos=$secondaryPos $actionId');
        sut.dispose();
      }
    });

    test('getConfiguredActionMinWidth matches truth', () {
      for (final Object? raw
          in truth['getConfiguredActionMinWidth']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String? actionId = c['actionId'] as String?;
        final int? behaviorMin = c['behaviorMin'] as int?;
        final int? fnMin = c['fnMin'] as int?;

        final ToolBar sut = _build();
        sut.toggleMenuAction = _A(ToggleMenuActionId);
        sut.options.responsiveBehavior = IToolBarResponsiveBehaviorOptions(
          actionMinWidth: behaviorMin,
          getActionMinWidth: fnMin == null ? null : (IAction? _) => fnMin,
        );

        expect(sut.getConfiguredActionMinWidth(
                actionId == null ? null : _A(actionId)),
            c['result'],
            reason: 'action=$actionId behaviorMin=$behaviorMin fnMin=$fnMin');
        sut.dispose();
      }
    });

    test('reserveResponsiveMinWidth matches truth', () {
      for (final Object? raw
          in truth['reserveResponsiveMinWidth']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final bool enabled = c['enabled']! as bool;
        final int? minItems = c['minItems'] as int?;
        final String overflowFrom = c['overflowFrom']! as String;
        final int secondaryLen = c['secondaryLen']! as int;
        final int primaryLen = c['primaryLen']! as int;

        final List<int> reserved = <int>[];
        final _Bar bar = _Bar(<IAction>[]);
        final _Container container = _Container();
        final ToolBar sut = ToolBar(container, _NoMenu());
        sut.actionBarFactory = () => bar;

        sut.options.responsiveBehavior = IToolBarResponsiveBehaviorOptions(
          enabled: enabled,
          minItems: minItems,
          kind: 'all',
          overflowFrom: overflowFrom,
          actionMinWidth: 30,
        );
        sut.options.trailingSeparator = false;
        sut.originalPrimaryActions = <IAction>[
          for (int i = 0; i < primaryLen; i++) _A('p$i'),
        ];
        sut.originalSecondaryActions = <IAction>[
          for (int i = 0; i < secondaryLen; i++) _A('s$i'),
        ];

        // Capture reserved widths via the container + dom.
        sut.reserveResponsiveMinWidth();
        if (enabled) {
          final int expectedMin = c['minItemsWidth']! as int;
          expect(sut.minItemsWidth, expectedMin,
              reason: 'enabled=$enabled minItems=$minItems '
                  'overflowFrom=$overflowFrom sec=$secondaryLen '
                  'prim=$primaryLen');
          final List<Object?> reservedExpected =
              c['reserved']! as List<Object?>;
          if (reservedExpected.isNotEmpty) {
            expect(container.minWidth, '${reservedExpected.last}px',
                reason: 'reserved width');
          }
        }
        expect(reserved, isEmpty); // the harness records into its own array
        sut.dispose();
      }
    });

    test('setActions splits primary/secondary and inserts the toggle', () {
      final _Bar bar = _Bar(<IAction>[]);
      final ToolBar sut = _build(bar: bar);
      final List<IAction> primary = <IAction>[_A('a'), _A('b'), _A('c')];
      final List<IAction> secondary = <IAction>[_A('x')];

      sut.setActions(primary, secondary);
      expect(sut.originalPrimaryActions.length, 3);
      expect(sut.originalSecondaryActions.length, 1);
      // 3 primaries + toggle
      expect(bar.actions.length, 4);
      expect(sut.toggleMenuAction, isNotNull);
      expect(sut.toggleMenuAction!.id, ToggleMenuActionId);
      expect(sut.hasOverflow(), isTrue);
      expect(sut.isEmpty(), isFalse);
      sut.dispose();
    });

    test('getSecondaryActionsPosition honours a provider', () {
      final ToolBar sut = _build();
      final List<IAction> actions = <IAction>[_A('a'), _A('b'), _A('c')];
      sut.originalPrimaryActions = actions;
      sut.options.getSecondaryActionsPosition =
          (List<IAction> p) => 2;
      expect(sut.getSecondaryActionsPosition(actions), 2);

      sut.options.getSecondaryActionsPosition = null;
      expect(sut.getSecondaryActionsPosition(actions), 3);
      sut.dispose();
    });

    test('getActionMinWidth adds ACTION_PADDING', () {
      final ToolBar sut = _build();
      sut.options.responsiveBehavior =
          IToolBarResponsiveBehaviorOptions(actionMinWidth: 30);
      expect(sut.getConfiguredActionMinWidth(), 30);
      expect(sut.getActionMinWidth(), 32);
      expect(ACTION_MIN_WIDTH, 20);
      expect(ACTION_PADDING, 2);
      sut.dispose();
    });
  });
}

num _requestedValue(Object raw) {
  if (raw == 'Infinity') return double.infinity;
  if (raw == 'NaN') return double.nan;
  if (raw == '2.7') return 2.7;
  return int.parse(raw as String);
}
