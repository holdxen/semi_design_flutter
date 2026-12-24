// Behavior matrix for SemiTree plus coverage for the 33 Sass declarations
// (29 FIELDS + 4 MOTION + 0 INTERNAL) — the 18 HARDCODES provenance anchors
// live in the widget's `_TreeMetrics` / call sites. ★0 死变量；draggable 未移植
// → 5 条拖拽专用字段 widget 侧不消费（assertNotIn，docs 已标注）。
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

final _hostBody = ValueNotifier<Widget>(const SizedBox.shrink());

Widget host(Widget child, {TextDirection direction = TextDirection.ltr}) {
  _hostBody.value = KeyedSubtree(key: UniqueKey(), child: child);
  return SemiTheme(
    data: const SemiThemeData.light(),
    child: Directionality(
      textDirection: direction,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(1200, 900)),
        child: Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (context) => ValueListenableBuilder<Widget>(
                valueListenable: _hostBody,
                builder: (context, child, _) => Center(
                  child: SizedBox(width: 400, height: 600, child: child),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> pumpHost(
  WidgetTester tester,
  Widget child, {
  TextDirection direction = TextDirection.ltr,
}) async {
  await tester.binding.setSurfaceSize(const Size(1200, 1200));
  await tester.pumpWidget(host(child, direction: direction));
}

Future<TestGesture> startMouse(WidgetTester tester) async {
  final gesture = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
  await gesture.addPointer(location: Offset.zero);
  addTearDown(gesture.removePointer);
  return gesture;
}

/// 2-level fixture: A [B, C(disabled)] + D(leaf).
final data = <SemiTreeDefaultNode>[
  SemiTreeDefaultNode(
    key: 'a',
    label: 'A',
    children: [
      SemiTreeDefaultNode(key: 'b', label: 'B'),
      SemiTreeDefaultNode(key: 'c', label: 'C'),
    ],
  ),
  SemiTreeDefaultNode(key: 'd', label: 'D', isLeaf: true),
];

class _CustomTreeNode extends SemiTreeNodeData<_CustomTreeNode> {
  _CustomTreeNode({
    required super.key,
    required this.extra,
    super.label,
    super.children,
    super.isLeaf,
  });

  final int extra;
}

Future<void> pumpTree(WidgetTester tester, Widget tree) async {
  await tester.binding.setSurfaceSize(const Size(800, 600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(host(tree));
  await tester.pumpAndSettle();
}

Future<void> tapRow(
  WidgetTester tester,
  String label, {
  bool control = false,
  bool shift = false,
}) async {
  final keyboard = HardwareKeyboard.instance;
  if (control) {
    await keyboard.handleKeyEvent(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.controlLeft,
        logicalKey: LogicalKeyboardKey.controlLeft,
        timeStamp: Duration.zero,
      ),
    );
  }
  if (shift) {
    await keyboard.handleKeyEvent(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.shiftLeft,
        logicalKey: LogicalKeyboardKey.shiftLeft,
        timeStamp: Duration.zero,
      ),
    );
  }
  await tester.tap(find.text(label).first);
  await tester.pumpAndSettle();
  if (control) {
    await keyboard.handleKeyEvent(
      const KeyUpEvent(
        physicalKey: PhysicalKeyboardKey.controlLeft,
        logicalKey: LogicalKeyboardKey.controlLeft,
        timeStamp: Duration.zero,
      ),
    );
  }
  if (shift) {
    await keyboard.handleKeyEvent(
      const KeyUpEvent(
        physicalKey: PhysicalKeyboardKey.shiftLeft,
        logicalKey: LogicalKeyboardKey.shiftLeft,
        timeStamp: Duration.zero,
      ),
    );
  }
}

Finder expandArrow(String key) => find.byKey(ValueKey('tree-expand-$key'));

/// 行底色（block 模式）——最外层 AnimatedContainer；标题文字区底色（非 block）
/// 是最近层 AnimatedContainer（labelBg）。
/// 行状态底色。现在两种模式都走 `SemiTreeRowBackgroundPainter`，所以从
/// `CustomPaint.painter` 上读，而不是看 `AnimatedContainer.decoration`。
Color? rowBg(WidgetTester tester, String label) {
  final paints = find
      .ancestor(of: find.text(label), matching: find.byType(CustomPaint))
      .evaluate()
      .map((e) => e.widget as CustomPaint)
      .where((w) => w.painter is SemiTreeRowBackgroundPainter)
      .toList();
  if (paints.isEmpty) {
    return null;
  }
  return (paints.first.painter! as SemiTreeRowBackgroundPainter).rowColor;
}

/// 标题区底色：同样由 `SemiTreeRowBackgroundPainter` 画（`labelColor`）。
Color? labelBg(WidgetTester tester, String label) {
  final paints = find
      .ancestor(of: find.text(label), matching: find.byType(CustomPaint))
      .evaluate()
      .map((e) => (e.widget as CustomPaint).painter)
      .whereType<SemiTreeRowBackgroundPainter>()
      .toList();
  return paints.isEmpty ? null : paints.first.labelColor;
}

// -- theme field table -------------------------------------------------------

typedef _Patch = SemiTreeThemeData Function(Object value);
typedef _Read = Object? Function(SemiResolvedTreeThemeData data);
typedef _Default = Object? Function(SemiThemeData theme);

const _c = Color(0xFF010203);

final List<(String, Object, _Patch, _Read, _Default)> fields = [
  (
    r'$color-tree_option-text-default: var(--semi-color-text-0)',
    _c,
    (v) => SemiTreeThemeData(colorTreeOptionTextDefault: v as Color),
    (d) => d.colorTreeOptionTextDefault,
    (t) => t.colors.colorText0,
  ),
  (
    r'$color-tree_option-icon-default: var(--semi-color-text-2)',
    _c,
    (v) => SemiTreeThemeData(colorTreeOptionIconDefault: v as Color),
    (d) => d.colorTreeOptionIconDefault,
    (t) => t.colors.colorText2,
  ),
  (
    r'$color-tree_option-bg-hover: var(--semi-color-fill-0)',
    _c,
    (v) => SemiTreeThemeData(colorTreeOptionBgHover: v as Color),
    (d) => d.colorTreeOptionBgHover,
    (t) => t.colors.colorFill0,
  ),
  (
    r'$color-tree_option_selected-bg-default: var(--semi-color-fill-1)',
    _c,
    (v) => SemiTreeThemeData(colorTreeOptionSelectedBgDefault: v as Color),
    (d) => d.colorTreeOptionSelectedBgDefault,
    (t) => t.colors.colorFill1,
  ),
  (
    r'$color-tree_option-bg-active: var(--semi-color-primary-light-default)',
    _c,
    (v) => SemiTreeThemeData(colorTreeOptionBgActive: v as Color),
    (d) => d.colorTreeOptionBgActive,
    (t) => t.colors.colorPrimaryLightDefault,
  ),
  (
    r'$color-tree_option_disabled-text-default: var(--semi-color-disabled-text)',
    _c,
    (v) => SemiTreeThemeData(colorTreeOptionDisabledTextDefault: v as Color),
    (d) => d.colorTreeOptionDisabledTextDefault,
    (t) => t.colors.colorDisabledText,
  ),
  (
    r'$color-tree_option-icon-hover: var(--semi-color-text-0)',
    _c,
    (v) => SemiTreeThemeData(colorTreeOptionIconHover: v as Color),
    (d) => d.colorTreeOptionIconHover,
    (t) => t.colors.colorText0,
  ),
  (
    r'$color-tree_option-icon-active: var(--semi-color-black)',
    _c,
    (v) => SemiTreeThemeData(colorTreeOptionIconActive: v as Color),
    (d) => d.colorTreeOptionIconActive,
    (t) => t.colors.colorBlack,
  ),
  (
    r'$color-tree_option_loading-icon-default: var(--semi-color-primary)',
    _c,
    (v) => SemiTreeThemeData(colorTreeOptionLoadingIconDefault: v as Color),
    (d) => d.colorTreeOptionLoadingIconDefault,
    (t) => t.colors.colorPrimary,
  ),
  (
    r'$color-tree_option_draggable_insert-border-default: var(--semi-color-primary)',
    _c,
    (v) => SemiTreeThemeData(
      colorTreeOptionDraggableInsertBorderDefault: v as Color,
    ),
    (d) => d.colorTreeOptionDraggableInsertBorderDefault,
    (t) => t.colors.colorPrimary,
  ),
  (
    r'$font-tree_option_hightlight-fontWeight: $font-weight-bold',
    FontWeight.w300,
    (v) =>
        SemiTreeThemeData(fontTreeOptionHightlightFontWeight: v as FontWeight),
    (d) => d.fontTreeOptionHightlightFontWeight,
    (t) => t.typography.fontWeightBold,
  ),
  (
    r'$color-tree_option_hightlight-text: var(--semi-color-primary)',
    _c,
    (v) => SemiTreeThemeData(colorTreeOptionHightlightText: v as Color),
    (d) => d.colorTreeOptionHightlightText,
    (t) => t.colors.colorPrimary,
  ),
  (
    r'$radius-tree_checkbox_addon: var(--semi-border-radius-small)',
    101.0,
    (v) => SemiTreeThemeData(radiusTreeCheckboxAddon: v as double),
    (d) => d.radiusTreeCheckboxAddon,
    (t) => 3.0,
  ),
  (
    r'$spacing-tree_search_wrapper-paddingX: 12px',
    101.0,
    (v) => SemiTreeThemeData(spacingTreeSearchWrapperPaddingX: v as double),
    (d) => d.spacingTreeSearchWrapperPaddingX,
    (t) => 12.0,
  ),
  (
    r'$spacing-tree_search_wrapper-paddingY: 8px',
    101.0,
    (v) => SemiTreeThemeData(spacingTreeSearchWrapperPaddingY: v as double),
    (d) => d.spacingTreeSearchWrapperPaddingY,
    (t) => 8.0,
  ),
  (
    r'$spacing-tree_option_level-paddingLeft: 20px',
    101.0,
    (v) => SemiTreeThemeData(spacingTreeOptionLevelPaddingLeft: v as double),
    (d) => d.spacingTreeOptionLevelPaddingLeft,
    (t) => 20.0,
  ),
  (
    r'$spacing-tree_option_level1-paddingLeft: 8px',
    101.0,
    (v) => SemiTreeThemeData(spacingTreeOptionLevel1PaddingLeft: v as double),
    (d) => d.spacingTreeOptionLevel1PaddingLeft,
    (t) => 8.0,
  ),
  (
    r'$spacing-tree_optionList-paddingX: 0',
    101.0,
    (v) => SemiTreeThemeData(spacingTreeOptionListPaddingX: v as double),
    (d) => d.spacingTreeOptionListPaddingX,
    (t) => 0.0,
  ),
  (
    r'$spacing-tree_optionList-paddingY: 8px',
    101.0,
    (v) => SemiTreeThemeData(spacingTreeOptionListPaddingY: v as double),
    (d) => d.spacingTreeOptionListPaddingY,
    (t) => 8.0,
  ),
  (
    r'$spacing-tree_option-paddingTop: 4px',
    101.0,
    (v) => SemiTreeThemeData(spacingTreeOptionPaddingTop: v as double),
    (d) => d.spacingTreeOptionPaddingTop,
    (t) => 4.0,
  ),
  (
    r'$spacing-tree_option-paddingBottom: 4px',
    101.0,
    (v) => SemiTreeThemeData(spacingTreeOptionPaddingBottom: v as double),
    (d) => d.spacingTreeOptionPaddingBottom,
    (t) => 4.0,
  ),
  (
    r'$spacing-tree_icon-marginRight: 8px',
    101.0,
    (v) => SemiTreeThemeData(spacingTreeIconMarginRight: v as double),
    (d) => d.spacingTreeIconMarginRight,
    (t) => 8.0,
  ),
  (
    r'$spacing-tree_label_withIcon-marginRight: 8px',
    101.0,
    (v) => SemiTreeThemeData(spacingTreeLabelWithIconMarginRight: v as double),
    (d) => d.spacingTreeLabelWithIconMarginRight,
    (t) => 8.0,
  ),
  (
    r'$spacing-tree_option_draggable-paddingY: 2px',
    101.0,
    (v) => SemiTreeThemeData(spacingTreeOptionDraggablePaddingY: v as double),
    (d) => d.spacingTreeOptionDraggablePaddingY,
    (t) => 2.0,
  ),
  (
    r'$spacing-tree_option_draggable-paddingX: 0',
    101.0,
    (v) => SemiTreeThemeData(spacingTreeOptionDraggablePaddingX: v as double),
    (d) => d.spacingTreeOptionDraggablePaddingX,
    (t) => 0.0,
  ),
  (
    r'$width-tree_emptyIcon: $width-icon-small',
    101.0,
    (v) => SemiTreeThemeData(widthTreeEmptyIcon: v as double),
    (d) => d.widthTreeEmptyIcon,
    (t) => 12.0,
  ),
  (
    r'$width-tree_spinIcon: $width-icon-small',
    101.0,
    (v) => SemiTreeThemeData(widthTreeSpinIcon: v as double),
    (d) => d.widthTreeSpinIcon,
    (t) => 12.0,
  ),
  (
    r'$width-tree_option_draggable-border: 2px',
    101.0,
    (v) => SemiTreeThemeData(widthTreeOptionDraggableBorder: v as double),
    (d) => d.widthTreeOptionDraggableBorder,
    (t) => 2.0,
  ),
  (
    r'$width-tree_option_line: 1px',
    101.0,
    (v) => SemiTreeThemeData(widthTreeOptionLine: v as double),
    (d) => d.widthTreeOptionLine,
    (t) => 1.0,
  ),
  (
    r'$transition_duration-tree_option-bg: var(--semi-transition_duration-none)',
    const Duration(milliseconds: 1),
    (v) => SemiTreeThemeData(transitionDurationTreeOptionBg: v as Duration),
    (d) => d.transitionDurationTreeOptionBg,
    (t) => Duration.zero,
  ),
  (
    r'$transition_function-tree_option-bg: var(--semi-transition_function-easeIn)',
    Curves.easeOut,
    (v) => SemiTreeThemeData(transitionFunctionTreeOptionBg: v as Curve),
    (d) => d.transitionFunctionTreeOptionBg,
    (t) => Curves.easeIn,
  ),
  (
    r'$transition_delay-tree_option-bg: var(--semi-transition_delay-none)',
    const Duration(milliseconds: 2),
    (v) => SemiTreeThemeData(transitionDelayTreeOptionBg: v as Duration),
    (d) => d.transitionDelayTreeOptionBg,
    (t) => Duration.zero,
  ),
  (
    r'$transform_scale-tree-option: var(--semi-transform_scale-none)',
    const SemiTransform.scale(2, 3),
    (v) => SemiTreeThemeData(transformScaleTreeOption: v as SemiTransform),
    (d) => d.transformScaleTreeOption,
    (t) => const SemiTransform.scale(1, 1),
  ),
];

void main() {
  group('theme fields (33 = 29 FIELDS + 4 MOTION + 0 INTERNAL)', () {
    test('33 fields: merge, copyWith, resolve, equality, defaults', () {
      expect(fields, hasLength(33));
      for (final (sass, value, make, read, expected) in fields) {
        final patch = make(value);
        expect(const SemiTreeThemeData().merge(patch), patch, reason: sass);
        expect(patch.copyWith(), patch, reason: sass);
        expect(patch.copyWith().hashCode, patch.hashCode, reason: sass);
        expect(patch.merge(null), patch, reason: sass);
        expect(
          read(patch.resolve(const SemiThemeData.dark())),
          value,
          reason: sass,
        );
        final light = const SemiThemeData.light();
        expect(
          read(const SemiTreeThemeData().resolve(light)),
          expected(light),
          reason: sass,
        );
        final dark = const SemiThemeData.dark();
        expect(
          read(const SemiTreeThemeData().resolve(dark)),
          expected(dark),
          reason: sass,
        );
      }
    });

    test('every field carries its Sass provenance in the generated source', () {
      final source = File('lib/src/theme/semi_tree_theme_data.dart')
          .readAsStringSync();
      final names = <String>{};
      for (final (sass, _, _, _, _) in fields) {
        expect(source, contains(sass));
        names.add(sass.split(': ').first.substring(1));
      }
      expect(names, hasLength(33));
      // ★`hightlight` 错拼照抄。
      expect(source, contains('hightlight'));
      expect(source, contains('packages/semi-foundation/tree/variables.scss'));
      expect(source, contains('packages/semi-foundation/tree/animation.scss'));
      expect(source, contains('Generated by tool/generate_tree.py'));
    });

    test('the 18 HARDCODES anchors live in the widget source', () {
      final widgetSource = File('lib/src/components/semi_tree.dart')
          .readAsStringSync();
      const anchors = <String>[
        "EXPAND_ACTION: [false, 'click', 'doubleClick']",
        'JSON_KEY_SPLIT:',
        "'暂无数据'",
        "'搜索'",
        "aria-label='Filter Tree'",
        'aria-multiselectable',
        'role="treeitem"',
        'duration={200}',
        'DRAG_OFFSET = 0.45',
        'transform: rotate(270deg)',
        'transform: scale(scale(1,1))',
        'debounce(this.onSelect, 500',
        'isEnterPress',
        'IconSearch',
        'auto-wrapper',
        r'calc(($spacing-tree_option_level-paddingLeft / 2) * 0.8)',
        'var(--semi-color-text-3)',
        'user-select: none',
      ];
      expect(anchors, hasLength(18));
      for (final anchor in anchors) {
        expect(widgetSource, contains(anchor), reason: anchor);
      }
    });

    test('type coverage: 11 Color + 17 double + 1 FontWeight + 2 Duration + '
        '1 Curve + 1 SemiTransform = 33', () {
      final counts = <String, int>{};
      for (final (_, value, _, _, _) in fields) {
        final type = switch (value) {
          Curve() => 'Curve',
          SemiTransform() => 'SemiTransform',
          _ => value.runtimeType.toString(),
        };
        counts.update(type, (n) => n + 1, ifAbsent: () => 1);
      }
      expect(counts['Color'], 11);
      expect(counts['double'], 17);
      expect(counts['FontWeight'], 1);
      expect(counts['Duration'], 2);
      expect(counts['Curve'], 1);
      expect(counts['SemiTransform'], 1);
    });

    test('0 dead variables; the 5 draggable-only fields stay unconsumed', () {
      const draggableFields = [
        'colorTreeOptionDraggableInsertBorderDefault',
        'spacingTreeOptionDraggablePaddingY',
        'spacingTreeOptionDraggablePaddingX',
        'widthTreeOptionDraggableBorder',
      ];
      final widgetSource = File('lib/src/components/semi_tree.dart')
          .readAsStringSync();
      expect(widgetSource, isNot(contains('# dead variable')));
      for (final name in draggableFields) {
        expect(widgetSource, isNot(contains(name)), reason: name);
      }
      final docs = File('docs/semi_tree.md').readAsStringSync();
      expect(docs, contains('33 = 29 FIELDS + 4 MOTION + 0 INTERNAL'));
      expect(docs, contains('0 死变量'));
      expect(docs, contains('draggable 未移植'));
    });

    test('SemiComponentThemes wiring', () {
      const themes = SemiComponentThemes();
      expect(themes.tree, const SemiTreeThemeData());
      expect(
        themes.copyWith(tree: const SemiTreeThemeData(widthTreeEmptyIcon: 14)),
        const SemiComponentThemes(
          tree: SemiTreeThemeData(widthTreeEmptyIcon: 14),
        ),
      );
    });
  });

  group('behavior', () {
    testWidgets('generic tree callbacks retain custom node subtype', (
      tester,
    ) async {
      final customData = <_CustomTreeNode>[
        _CustomTreeNode(
          key: 'custom-root',
          label: 'Custom root',
          extra: 10,
          children: <_CustomTreeNode>[
            _CustomTreeNode(
              key: 'custom-child',
              label: 'Custom child',
              extra: 20,
              isLeaf: true,
            ),
          ],
        ),
      ];
      final typedValues = <int>[];
      await pumpHost(
        tester,
        SemiTree<_CustomTreeNode>(
          treeData: customData,
          onSelect: (key, selected, node) => typedValues.add(node.extra),
          onExpand: (keys, expanded, node) => typedValues.add(node.extra),
          renderLabelWithState: (state, node) =>
              Text('${node.label}:${node.extra}:${state.selected}'),
        ),
      );
      await tester.tap(expandArrow('custom-root'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom child:20:false'));
      await tester.pump();
      expect(typedValues, [10, 20]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('expands/collapses with motion, selects and logs changes', (
      tester,
    ) async {
      final changes = <Object?>[];
      final selects = <String>[];
      final expands = <String>[];
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          onChange: changes.add,
          onSelect: (key, selected, node) => selects.add('$key/$selected'),
          onExpand: (keys, expanded, node) =>
              expands.add('${node.key}/$expanded'),
        ),
      );
      await tester.pump();
      expect(find.text('B'), findsNothing);
      // 展开：运动块在场，200ms 后稳定。
      await tester.tap(expandArrow('a'));
      await tester.pump();
      expect(find.byType(SizeTransition), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('B'), findsOneWidget);
      expect(expands, ['a/true']);
      // 选择 B。
      await tester.tap(find.text('B'));
      await tester.pump();
      expect(selects, ['b/true']);
      expect(changes, ['b']);
      // 收起：被移除行播完离场。
      await tester.tap(expandArrow('a'));
      await tester.pump();
      expect(find.byType(SizeTransition), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('B'), findsNothing);
      expect(expands, ['a/true', 'a/false']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('disabledKeys controls selection independently of node data', (
      tester,
    ) async {
      final changes = <Object?>[];
      var keys = <String>{'b', 'c'};
      late StateSetter update;
      await pumpHost(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return SemiTree(
              treeData: data,
              disabledKeys: keys,
              defaultExpandedKeys: const {'a'},
              onChange: changes.add,
            );
          },
        ),
      );
      await tester.tap(find.text('B'));
      await tester.tap(find.text('C'));
      await tester.pump();
      expect(changes, isEmpty);

      // Reusing the same treeData: C can be selected despite its data flag.
      update(() => keys = <String>{});
      await tester.pump();
      await tester.tap(find.text('C'));
      await tester.pump();
      expect(changes, ['c']);
    });

    testWidgets('disabledKeys and tree-level disabled keep expansion', (
      tester,
    ) async {
      final changes = <Object?>[];
      await pumpHost(
        tester,
        SemiTree(treeData: data, disabledKeys: const {'a'}),
      );
      await tester.tap(expandArrow('a'));
      await tester.pumpAndSettle();
      expect(find.text('B'), findsOneWidget);
      await pumpHost(
        tester,
        SemiTree(treeData: data, disabled: true, onChange: changes.add),
      );
      await tester.tap(expandArrow('a'));
      await tester.pumpAndSettle();
      expect(find.text('B'), findsOneWidget);
      await tester.tap(find.text('B'));
      await tester.pump();
      expect(changes, isEmpty);
      await tester.tap(expandArrow('a'));
      await tester.pumpAndSettle();
      expect(find.text('B'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('controlled expandedKeys only notifies', (tester) async {
      final expands = <String>[];
      final expandKeys = <Set<String>>[];
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          expandedKeys: const {'a'},
          onExpand: (keys, expanded, node) {
            expandKeys.add(keys);
            expands.add('${node.key}/$expanded');
          },
        ),
      );
      await tester.pump();
      expect(find.text('B'), findsOneWidget);
      await tester.tap(expandArrow('a'));
      await tester.pump();
      // 内部不跟 props 变；B 仍在；★受控模式不播运动（否则会「收起又弹回」）。
      expect(find.text('B'), findsOneWidget);
      expect(find.byType(SizeTransition), findsNothing);
      expect(expands, ['a/false']);
      expect(expandKeys.single, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('controlled value keeps the rendered selection', (
      tester,
    ) async {
      final changes = <Object?>[];
      final resolved = const SemiTreeThemeData().resolve(
        const SemiThemeData.light(),
      );
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          value: 'a',
          labelEllipsis: true,
          onChange: changes.add,
        ),
      );
      await tester.pump();
      // 受控初值选中 A（关闭状态行也算选中底色）。
      expect(rowBg(tester, 'A'), resolved.colorTreeOptionBgActive);
      await tester.tap(find.text('D'));
      await tester.pump();
      expect(changes, ['d']);
      expect(rowBg(tester, 'A'), resolved.colorTreeOptionBgActive);
      expect(rowBg(tester, 'D'), isNot(resolved.colorTreeOptionBgActive));
      expect(tester.takeException(), isNull);
    });

    testWidgets('multiple related cascade paints checked/half states', (
      tester,
    ) async {
      final changes = <Object?>[];
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          disabledKeys: const {'c'},
          defaultExpandedKeys: const {'a'},
          multiple: true,
          onChange: changes.add,
        ),
      );
      await tester.pump();
      // 勾 B：B 全选，A 半选。
      await tester.tap(find.text('B'));
      await tester.pump();
      expect(changes.last, ['b']);
      var boxes = tester
          .widgetList<SemiCheckbox>(find.byType(SemiCheckbox))
          .toList();
      // 行序：A B C D。
      expect(boxes[1].checked, isTrue);
      expect(boxes[0].indeterminate, isTrue);
      // 勾 A：级联后代全选（含 disabled C——非严格禁用口径）；D 不在其子树。
      await tester.tap(find.text('A'));
      await tester.pump();
      boxes = tester
          .widgetList<SemiCheckbox>(find.byType(SemiCheckbox))
          .toList();
      expect(boxes.map((b) => b.checked), [true, true, true, false]);
      // autoMergeValue 去祖先 → 载荷只留 A（b/c 的父键已选）。
      expect(changes.last, ['a']);
      // 取消 A：全部取消。
      await tester.tap(find.text('A'));
      await tester.pump();
      boxes = tester
          .widgetList<SemiCheckbox>(find.byType(SemiCheckbox))
          .toList();
      expect(boxes.map((b) => b.checked), everyElement(isFalse));
      expect(tester.takeException(), isNull);
    });

    testWidgets('unRelated toggles independently', (tester) async {
      final changes = <Object?>[];
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          defaultExpandedKeys: const {'a'},
          multiple: true,
          checkRelation: SemiTreeCheckRelation.unRelated,
          onChange: changes.add,
        ),
      );
      await tester.pump();
      await tester.tap(find.text('B'));
      await tester.pump();
      expect(changes.last, ['b']);
      final boxes = tester
          .widgetList<SemiCheckbox>(find.byType(SemiCheckbox))
          .toList();
      expect(boxes[0].indeterminate, isFalse);
      expect(boxes[0].checked, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('leafOnly / autoMergeValue shape the onChange payload', (
      tester,
    ) async {
      final leafChanges = <Object?>[];
      final mergedChanges = <Object?>[];
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          multiple: true,
          checkRelation: SemiTreeCheckRelation.related,
          leafOnly: true,
          onChange: leafChanges.add,
        ),
      );
      await tester.pump();
      await tester.tap(find.text('A'));
      await tester.pump();
      expect(leafChanges.last, ['b', 'c']);
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          multiple: true,
          autoMergeValue: false,
          onChange: mergedChanges.add,
        ),
      );
      await tester.pump();
      await tester.tap(find.text('A'));
      await tester.pump();
      expect(mergedChanges.last, ['a', 'b', 'c']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('filter expands ancestors, highlights strings and can show '
        'only matches', (tester) async {
      final searches = <String>[];
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          filterTreeNode: true,
          onSearch: (input, expandedKeys) =>
              searches.add('$input/${expandedKeys.join(',')}'),
        ),
      );
      await tester.pump();
      await tester.enterText(
        find.descendant(
          of: find.byKey(SemiTree.searchInputKey),
          matching: find.byType(EditableText),
        ),
        'B',
      );
      await tester.pump();
      expect(searches.last, 'B/a');
      expect(find.text('B'), findsWidgets);
      expect(find.byType(SemiHighlight), findsOneWidget);
      // 非 showFilteredOnly：D 仍在。
      expect(find.text('D'), findsOneWidget);
      await pumpHost(
        tester,
        SemiTree(treeData: data, filterTreeNode: true, showFilteredOnly: true),
      );
      await tester.pump();
      await tester.enterText(
        find.descendant(
          of: find.byKey(SemiTree.searchInputKey),
          matching: find.byType(EditableText),
        ),
        'B',
      );
      await tester.pump();
      expect(find.text('D'), findsNothing);
      await tester.enterText(
        find.descendant(
          of: find.byKey(SemiTree.searchInputKey),
          matching: find.byType(EditableText),
        ),
        'ZZZ',
      );
      await tester.pump();
      expect(find.byKey(SemiTree.emptyKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('directory icons, tree icon and renderLabel', (tester) async {
      await pumpHost(tester, SemiTree(treeData: data, directory: true));
      await tester.pump();
      final icons = tester.widgetList<SemiIcon>(find.byType(SemiIcon)).toList();
      expect(icons.map((i) => i.data), contains(SemiIcons.folder));
      expect(icons.map((i) => i.data), contains(SemiIcons.file));
      await tester.tap(expandArrow('a'));
      await tester.pump(const Duration(milliseconds: 300));
      final expandedIcons = tester
          .widgetList<SemiIcon>(find.byType(SemiIcon))
          .map((i) => i.data);
      expect(expandedIcons, contains(SemiIcons.folderOpen));
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          icon: (node) => Text('icon-${node.key}'),
          renderLabel: (label, node, word) => Text('label-${node.key}'),
        ),
      );
      await tester.pump();
      expect(find.text('icon-a'), findsOneWidget);
      expect(find.text('label-a'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('showLine paints indent guide lines', (tester) async {
      await pumpHost(
        tester,
        SemiTree(treeData: data, showLine: true, defaultExpandedKeys: {'a'}),
      );
      await tester.pump();
      final painters = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.painter.runtimeType.toString())
          .where((name) => name.contains('TreeRowLinePainter'));
      expect(painters, isNotEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('virtualize builds a ListView and defaults to ellipsis', (
      tester,
    ) async {
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          defaultExpandedKeys: {'a'},
          virtualize: SemiTreeVirtualize(itemSize: 30),
        ),
      );
      await tester.pump();
      expect(find.byKey(SemiTree.listKey), findsOneWidget);
      final list = tester.widget<ListView>(find.byKey(SemiTree.listKey));
      expect(list.itemExtent, 30);
      // labelEllipsis 缺省跟随 virtualize（quirk）。
      final label = tester.widget<Text>(find.text('B'));
      expect(label.maxLines, 1);
      // 虚拟化不播运动。
      await tester.tap(expandArrow('a'));
      await tester.pump();
      expect(find.byType(SizeTransition), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('loadingKeys shows a spin until the caller removes the key', (
      tester,
    ) async {
      final treeData = <SemiTreeDefaultNode>[
        SemiTreeDefaultNode(
          key: 'lazy',
          label: 'Lazy',
          isLeaf: false,
          children: <SemiTreeDefaultNode>[
            SemiTreeDefaultNode(key: 'child', label: 'Child'),
          ],
        ),
      ];
      await pumpHost(
        tester,
        SemiTree(treeData: treeData, loadingKeys: const <String>{'lazy'}),
      );
      await tester.pump();
      expect(find.byType(SemiSpin), findsOneWidget);
      await pumpHost(tester, SemiTree(treeData: treeData));
      expect(find.byType(SemiSpin), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('controller.refresh observes in-place child mutations', (
      tester,
    ) async {
      final root = SemiTreeDefaultNode(
        key: 'root',
        label: 'Root',
        children: [],
      );
      final treeData = <SemiTreeDefaultNode>[root];
      final controller = SemiTreeController();
      await pumpHost(
        tester,
        SemiTree<SemiTreeDefaultNode>(
          treeData: treeData,
          controller: controller,
          defaultExpandedKeys: {'root'},
        ),
      );
      expect(find.text('Child'), findsNothing);

      root.children!.add(
        SemiTreeDefaultNode(key: 'child', label: 'Child', isLeaf: true),
      );
      controller.refresh();
      await tester.pump();
      expect(find.text('Child'), findsOneWidget);

      root.children!.clear();
      controller.refresh();
      await tester.pump();
      expect(find.text('Child'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('refresh called with parent setState reads the new treeData', (
      tester,
    ) async {
      var nodes = <SemiTreeDefaultNode>[
        SemiTreeDefaultNode(key: 'root', label: 'Root', isLeaf: true),
      ];
      final controller = SemiTreeController();
      late StateSetter update;
      await pumpHost(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return SemiTree<SemiTreeDefaultNode>(
              treeData: nodes,
              controller: controller,
              defaultExpandedKeys: {'root'},
            );
          },
        ),
      );
      expect(find.text('Child'), findsNothing);

      update(() {
        nodes = [
          SemiTreeDefaultNode(
            key: 'root',
            label: 'Root',
            children: [
              SemiTreeDefaultNode(key: 'child', label: 'Child', isLeaf: true),
            ],
          ),
        ];
        controller.refresh();
      });
      await tester.pump();
      expect(find.text('Child'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'visibleKeys strict hides descendants without visible ancestors',
      (tester) async {
        await pumpHost(
          tester,
          SemiTree<SemiTreeDefaultNode>(
            treeData: data,
            visibleKeys: {'b'},
            visibleKeysMode: SemiTreeVisibleKeysMode.strict,
          ),
        );
        await tester.pump();
        expect(find.text('A'), findsNothing);
        expect(find.text('B'), findsNothing);

        await pumpHost(
          tester,
          SemiTree<SemiTreeDefaultNode>(
            treeData: data,
            visibleKeys: {'b'},
            defaultExpandAll: true,
          ),
        );
        await tester.pump();
        expect(find.text('A'), findsOneWidget);
        expect(find.text('B'), findsOneWidget);
      },
    );

    testWidgets('hiddenKeys hides the whole subtree', (tester) async {
      await pumpHost(
        tester,
        SemiTree<SemiTreeDefaultNode>(
          treeData: data,
          defaultExpandAll: true,
          hiddenKeys: {'a'},
        ),
      );
      await tester.pump();
      expect(find.text('A'), findsNothing);
      expect(find.text('B'), findsNothing);
      expect(find.text('D'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('controller search filters without onSearch callback', (
      tester,
    ) async {
      final controller = SemiTreeController();
      var searches = 0;
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          filterTreeNode: true,
          controller: controller,
          onSearch: (_, _) => searches++,
        ),
      );
      controller.search('B');
      await tester.pumpAndSettle();
      expect(find.text('B'), findsWidgets);
      expect(find.text('D'), findsWidgets);
      expect(searches, 0);
      await pumpHost(tester, SemiTree(treeData: data));
      controller.search('A');
      await tester.pumpAndSettle();
      expect(find.text('A'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets('empty state honors emptyContent', (tester) async {
      await pumpHost(
        tester,
        const SemiTree<SemiTreeDefaultNode>(treeData: <SemiTreeDefaultNode>[]),
      );
      await tester.pump();
      expect(find.byKey(SemiTree.emptyKey), findsOneWidget);
      expect(find.text('暂无数据'), findsOneWidget);
      await pumpHost(
        tester,
        const SemiTree<SemiTreeDefaultNode>(
          treeData: <SemiTreeDefaultNode>[],
          emptyContent: '空',
        ),
      );
      await tester.pump();
      expect(find.text('空'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('expandAction click expands on row tap; doubleClick needs two '
        'taps and notifies', (tester) async {
      await pumpHost(
        tester,
        SemiTree(treeData: data, expandAction: SemiTreeExpandAction.click),
      );
      await tester.pump();
      await tester.tap(find.text('A'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('B'), findsOneWidget);

      final doubles = <String>[];
      final changes = <Object?>[];
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          expandAction: SemiTreeExpandAction.doubleClick,
          onDoubleClick: (node) => doubles.add(node.key),
          onChange: changes.add,
        ),
      );
      await tester.pump();
      await tester.tap(find.text('A'));
      expect(changes, ['a']); // 不等双击判定窗口。
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('B'), findsNothing);
      await tester.tap(find.text('A'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(doubles, ['a']);
      expect(find.text('B'), findsOneWidget);
      // 双击模式下第二次点击不重复选择（首次已选）。
      expect(changes, ['a']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('mouse click on a title does not trigger the parent tap', (
      tester,
    ) async {
      final changes = <Object?>[];
      var parentTaps = 0;
      const parentKey = ValueKey('tree-parent');
      await pumpTree(
        tester,
        GestureDetector(
          key: parentKey,
          behavior: HitTestBehavior.opaque,
          onTap: () => parentTaps++,
          child: SemiTree(treeData: data, onChange: changes.add),
        ),
      );

      await tester.tap(find.text('A'), kind: ui.PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(changes, ['a']);
      expect(parentTaps, 0);

      // 空白区域仍归外层处理，只拦截树节点本身的点击。
      await tester.tapAt(
        tester.getBottomRight(find.byKey(parentKey)) - const Offset(10, 10),
        kind: ui.PointerDeviceKind.mouse,
      );
      expect(parentTaps, 1);
      expect(changes, ['a']);
    });

    testWidgets('arrow and checkbox keep their taps in double-click mode', (
      tester,
    ) async {
      final selects = <String>[];
      final doubles = <String>[];
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          multiple: true,
          expandAction: SemiTreeExpandAction.doubleClick,
          onSelect: (key, selected, node) => selects.add(key),
          onDoubleClick: (node) => doubles.add(node.key),
        ),
      );
      await tester.pump();
      await tester.tap(expandArrow('a'));
      await tester.pumpAndSettle();
      expect(find.text('B'), findsOneWidget);
      expect(selects, isEmpty);
      await tester.tap(find.byKey(const ValueKey('tree-checkbox-a')));
      await tester.pump(const Duration(milliseconds: 70));
      expect(selects, ['a']);
      expect(find.text('B'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tap(expandArrow('a'));
      await tester.pumpAndSettle();
      expect(find.text('B'), findsNothing);
      expect(selects, ['a']);
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tap(find.text('A'));
      expect(selects, ['a', 'a']);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('A'));
      expect(doubles, ['a']);
      expect(selects, ['a', 'a', 'a']);
      await tester.pumpAndSettle();
      expect(find.text('B'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('serial row press highlights and cancellation clears it', (
      tester,
    ) async {
      final selects = <String>[];
      final resolved = const SemiTreeThemeData().resolve(
        const SemiThemeData.light(),
      );
      await pumpTree(
        tester,
        SemiTree(
          treeData: data,
          expandAction: SemiTreeExpandAction.doubleClick,
          onSelect: (key, _, _) => selects.add(key),
        ),
      );
      final press = await tester.startGesture(tester.getCenter(find.text('A')));
      await tester.pumpAndSettle();
      expect(rowBg(tester, 'A'), resolved.colorTreeOptionSelectedBgDefault);
      await press.cancel();
      await tester.pumpAndSettle();
      expect(rowBg(tester, 'A'), const Color(0x00000000));
      expect(selects, isEmpty);
    });

    testWidgets('right click reports the context menu callback', (
      tester,
    ) async {
      final menus = <String>[];
      await pumpHost(
        tester,
        SemiTree(
          treeData: data,
          expandAction: SemiTreeExpandAction.doubleClick,
          onContextMenu: (node) => menus.add(node.key),
        ),
      );
      await tester.pump();
      final right = await tester.createGesture(
        kind: ui.PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await right.down(tester.getCenter(find.text('D')));
      await tester.pump();
      expect(menus, isEmpty);
      await right.up();
      await tester.pump();
      expect(menus, ['d']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('blockNode false keeps the row background transparent and '
        'tints the label on hover', (tester) async {
      final gesture = await startMouse(tester);
      final resolved = const SemiTreeThemeData().resolve(
        const SemiThemeData.light(),
      );
      await pumpHost(tester, SemiTree(treeData: data, blockNode: false));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(find.text('D')));
      await tester.pump();
      // 行底色保持透明；标题文字区染 fill-0。
      expect(rowBg(tester, 'D'), const Color(0x00000000));
      expect(labelBg(tester, 'D'), resolved.colorTreeOptionBgHover);
      expect(tester.takeException(), isNull);
    });

    testWidgets('RTL mirrors the collapsed arrow rotation', (tester) async {
      await pumpHost(
        tester,
        SemiTree(treeData: data),
        direction: TextDirection.rtl,
      );
      await tester.pump();
      final icons = tester
          .widgetList<SemiIcon>(find.byType(SemiIcon))
          .where((icon) => icon.data == SemiIcons.treeTriangleDown);
      expect(icons, isNotEmpty);
      expect(icons.first.rotate, 90);
      expect(tester.takeException(), isNull);
    });
  });

  group('horizontal scroll', () {
    Color pixel(ByteData data, int width, int x, int y) {
      final o = (y * width + x) * 4;
      return Color.fromARGB(
        data.getUint8(o + 3),
        data.getUint8(o),
        data.getUint8(o + 1),
        data.getUint8(o + 2),
      );
    }

    Future<ByteData> snapshot(WidgetTester tester, Key key) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      late ByteData data;
      await tester.runAsync(() async {
        final ui.Image image = await boundary.toImage();
        data = (await image.toByteData())!;
      });
      return data;
    }

    List<SemiTreeDefaultNode> longData([int length = 200]) =>
        <SemiTreeDefaultNode>[
          SemiTreeDefaultNode(key: 'x', label: 'L' * length, isLeaf: true),
        ];

    // host 的 SizedBox(400x600) 是 tight 约束，内层 SizedBox 必须经 Align
    // 放松约束才能生效。
    Widget narrow(double width, double height, Widget child) => Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, height: height, child: child),
    );

    testWidgets('default rendering has no horizontal scroll', (tester) async {
      await pumpHost(tester, SemiTree(treeData: data));
      await tester.pump();
      expect(find.byKey(SemiTree.horizontalScrollKey), findsNothing);
      expect(find.byKey(SemiTree.listKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('long labels scroll horizontally', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpHost(
        tester,
        narrow(
          200,
          120,
          SemiTree(
            treeData: longData(),
            horizontalScroll: SemiTreeHorizontalScroll(controller: controller),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(SemiTree.horizontalScrollKey), findsOneWidget);
      expect(controller.position.maxScrollExtent, greaterThan(0));
      controller.jumpTo(120);
      await tester.pump();
      expect(controller.offset, greaterThan(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'row background keeps rounded corners after horizontal scroll',
      (tester) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        const boundaryKey = ValueKey('hscroll-boundary');
        await pumpHost(
          tester,
          narrow(
            160,
            120,
            RepaintBoundary(
              key: boundaryKey,
              child: SemiTree(
                treeData: longData(),
                defaultValue: 'x',
                horizontalScroll: SemiTreeHorizontalScroll(
                  controller: controller,
                  backgroundBorderRadius: 8,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        controller.jumpTo(80);
        await tester.pump();

        final data = await snapshot(tester, boundaryKey);
        // 行 top = 列表 paddingY(8)；视口左上角应保持圆角（透明），
        // 顶部 padding 区（无文字）中心应是选中底色。
        final center = pixel(data, 160, 120, 10);
        final corner = pixel(data, 160, 1, 9);
        expect(center.a, greaterThan(0));
        expect(corner.a, 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('label background path works under horizontal scroll', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpHost(
        tester,
        narrow(
          160,
          120,
          SemiTree(
            treeData: longData(120),
            defaultValue: 'x',
            blockNode: false,
            horizontalScroll: SemiTreeHorizontalScroll(controller: controller),
          ),
        ),
      );
      await tester.pump();
      controller.jumpTo(60);
      await tester.pump();
      final painters = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.painter.runtimeType.toString())
          .where((name) => name.contains('TreeRowBackgroundPainter'));
      expect(painters, isNotEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('multiple checkbox is intrinsic-safe under horizontal scroll', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpHost(
        tester,
        narrow(
          180,
          120,
          SemiTree(
            treeData: longData(120),
            multiple: true,
            horizontalScroll: SemiTreeHorizontalScroll(controller: controller),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      controller.jumpTo(40);
      await tester.pump();
      expect(controller.offset, greaterThan(0));
    });

    testWidgets('virtualized horizontal scroll honors explicit width', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final treeData = List<SemiTreeDefaultNode>.generate(
        30,
        (i) => SemiTreeDefaultNode(
          key: 'n$i',
          label: 'Node $i ${'L' * 40}',
          isLeaf: true,
        ),
      );
      await pumpHost(
        tester,
        narrow(
          160,
          160,
          SemiTree(
            treeData: treeData,
            virtualize: const SemiTreeVirtualize(itemSize: 30, width: 400),
            horizontalScroll: SemiTreeHorizontalScroll(controller: controller),
          ),
        ),
      );
      await tester.pump();
      final list = tester.widget<ListView>(find.byKey(SemiTree.listKey));
      expect(list.itemExtent, 30);
      controller.jumpTo(60);
      await tester.pump();
      expect(controller.offset, greaterThan(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('horizontal drag scrolls without selecting the row', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final selects = <String>[];
      await pumpHost(
        tester,
        narrow(
          180,
          120,
          SemiTree(
            treeData: longData(),
            horizontalScroll: SemiTreeHorizontalScroll(controller: controller),
            onSelect: (key, selected, node) => selects.add('$key/$selected'),
          ),
        ),
      );
      await tester.pump();
      final scrollRect = tester.getRect(
        find.byKey(SemiTree.horizontalScrollKey),
      );
      // 行位于列表顶部 paddingY(8) 起的首行，点/拖都落在行内。
      final rowPoint = Offset(scrollRect.left + 90, scrollRect.top + 20);
      await tester.dragFrom(rowPoint, const Offset(-90, 0));
      await tester.pump();
      expect(selects, isEmpty);
      expect(controller.offset, greaterThan(0));
      // 原地点击仍应选中。
      await tester.tapAt(rowPoint);
      await tester.pump();
      expect(selects, isNotEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('horizontal scroll works in RTL', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await pumpHost(
        tester,
        narrow(
          180,
          120,
          SemiTree(
            treeData: longData(),
            horizontalScroll: SemiTreeHorizontalScroll(controller: controller),
          ),
        ),
        direction: TextDirection.rtl,
      );
      await tester.pump();
      controller.jumpTo(80);
      await tester.pump();
      expect(controller.offset, greaterThan(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('empty state renders under horizontal scroll', (tester) async {
      await pumpHost(
        tester,
        narrow(
          160,
          100,
          const SemiTree<SemiTreeDefaultNode>(
            horizontalScroll: SemiTreeHorizontalScroll(),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('暂无数据'), findsOneWidget);
      expect(find.byKey(SemiTree.horizontalScrollKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group(
    'selectionMode / selectedKeys / controller / renderLabelWithState（新增能力）',
    () {
      testWidgets('multiple：行高亮多选，Ctrl 切换、Shift 连选、无复选框', (tester) async {
        final selected = <Set<String>>[];
        await pumpTree(
          tester,
          SemiTree(
            treeData: data,
            defaultExpandAll: true,
            selectionMode: SemiTreeSelectionMode.multiple,
            onSelectionChange: selected.add,
          ),
        );

        // 没有 checkbox。
        expect(find.byType(SemiCheckbox), findsNothing);

        // 普通点击：只选它。
        await tapRow(tester, 'B');
        expect(selected.last, <String>{'b'});

        // Ctrl 点击：切换（追加）。
        await tapRow(tester, 'D', control: true);
        expect(selected.last, <String>{'b', 'd'});

        // Ctrl 再点：移除。
        await tapRow(tester, 'D', control: true);
        expect(selected.last, <String>{'b'});

        // 重新点击 B 把锚点放回 B，再 Shift 点到 D（拍平顺序 a,b,c,d）。
        await tapRow(tester, 'B');
        await tapRow(tester, 'D', shift: true);
        expect(selected.last, containsAll(<String>{'b', 'c', 'd'}));
      });

      testWidgets('selectedKeys 受控：点击只回调，不改内部高亮', (tester) async {
        final changes = <Set<String>>[];
        await pumpTree(
          tester,
          SemiTree(
            treeData: data,
            defaultExpandAll: true,
            selectionMode: SemiTreeSelectionMode.multiple,
            selectedKeys: const <String>{'b'},
            onSelectionChange: changes.add,
          ),
        );

        await tapRow(tester, 'D');
        expect(changes.last, <String>{'d'});
        // 受控：B 仍然高亮（tree 不从回调里改态）。
        expect(rowBg(tester, 'B'), isNotNull);
      });

      testWidgets('selectedKeys 受控（单选）：点击只回调，不改内部高亮', (tester) async {
        final changes = <Set<String>>[];
        final resolved = const SemiTreeThemeData().resolve(
          const SemiThemeData.light(),
        );
        await pumpTree(
          tester,
          SemiTree(
            treeData: data,
            defaultExpandAll: true,
            selectedKeys: const <String>{'b'},
            onSelectionChange: changes.add,
          ),
        );

        await tapRow(tester, 'D');
        expect(changes, [
          <String>{'d'},
        ]);
        // 受控：B 保持选中底色，D 不被内部改成选中。
        expect(rowBg(tester, 'B'), resolved.colorTreeOptionBgActive);
        expect(rowBg(tester, 'D'), isNot(resolved.colorTreeOptionBgActive));
        expect(tester.takeException(), isNull);
      });

      testWidgets('selectedKeys 受控（checkbox）：点击只回调，不改内部勾选', (tester) async {
        final changes = <Set<String>>[];
        await pumpTree(
          tester,
          SemiTree(
            treeData: data,
            defaultExpandAll: true,
            multiple: true,
            selectedKeys: const <String>{'b'},
            onSelectionChange: changes.add,
          ),
        );

        await tapRow(tester, 'D');
        expect(changes, [
          <String>{'d'},
        ]);
        var boxes = tester
            .widgetList<SemiCheckbox>(find.byType(SemiCheckbox))
            .toList();
        // 行序：A B C D；受控时点击 D 不应改动内部 checked 状态。
        expect(boxes[3].checked, isFalse);

        // 第二次点击仍基于受控状态得到同样结果（若内部已翻转会变成空集）。
        await tapRow(tester, 'D');
        expect(changes.last, <String>{'d'});
        boxes = tester
            .widgetList<SemiCheckbox>(find.byType(SemiCheckbox))
            .toList();
        expect(boxes[3].checked, isFalse);
        expect(tester.takeException(), isNull);
      });

      testWidgets('renderLabelWithState 拿得到 selected / level / expanded', (
        tester,
      ) async {
        final seen = <String, SemiTreeRowState>{};
        await pumpTree(
          tester,
          SemiTree(
            treeData: data,
            defaultExpandAll: true,
            selectionMode: SemiTreeSelectionMode.multiple,
            selectedKeys: const <String>{'b'},
            renderLabelWithState: (state, node) {
              seen[node.key] = state;
              return Text('${node.key}${state.selected ? '*' : ''}');
            },
          ),
        );

        expect(seen['b']!.selected, isTrue);
        expect(seen['b']!.level, 1);
        expect(seen['a']!.level, 0);
        expect(seen['a']!.expanded, isTrue);
        expect(find.text('b*'), findsOneWidget);
      });

      testWidgets('emptyContent 不被行高裁剪（虚拟化）', (tester) async {
        await pumpTree(
          tester,
          SemiTree(
            treeData: <SemiTreeDefaultNode>[],
            virtualize: SemiTreeVirtualize(itemSize: 30),
            emptyContent: SizedBox(key: ValueKey('empty-probe'), height: 200),
          ),
        );

        expect(find.byKey(const ValueKey('empty-probe')), findsOneWidget);
        expect(
          tester.getSize(find.byKey(const ValueKey('empty-probe'))).height,
          200,
          reason: '空态内容高于 itemSize 时不能被压扁',
        );
      });

      testWidgets('expandIconSize：箭头图标与槽宽一起变大', (tester) async {
        await pumpTree(
          tester,
          SemiTree(treeData: data, defaultExpandAll: true, expandIconSize: 16),
        );

        // 图标本体 16，且槽宽也跟着放大（否则会被 12px 的槽裁掉）。
        final iconFinder = find.descendant(
          of: expandArrow('a'),
          matching: find.byType(SemiIcon),
        );
        final icon = tester.getSize(iconFinder);
        expect(icon.width, closeTo(16, 0.5));
        expect(
          tester.getSize(expandArrow('a')).width,
          greaterThanOrEqualTo(16),
        );
      });

      testWidgets('rowBorderRadius：block 模式的整行底色带圆角', (tester) async {
        await pumpTree(
          tester,
          SemiTree(
            treeData: data,
            defaultExpandAll: true,
            rowBorderRadius: 6,
            selectionMode: SemiTreeSelectionMode.multiple,
            selectedKeys: <String>{'b'},
          ),
        );

        // 选中行（B）的整行底色由 painter 绘制，直接读它的半径与颜色。
        final painters = find
            .ancestor(of: find.text('B'), matching: find.byType(CustomPaint))
            .evaluate()
            .map((e) => (e.widget as CustomPaint).painter)
            .whereType<SemiTreeRowBackgroundPainter>()
            .toList();
        expect(painters, isNotEmpty, reason: '选中行应当有背景 painter');
        expect(painters.first.rowRadius, 6);
        expect(painters.first.rowColor.a, greaterThan(0));
      });

      testWidgets('controller：expandAll / collapseAll / select 生效', (
        tester,
      ) async {
        final controller = SemiTreeController();
        final changes = <Set<String>>[];
        await pumpTree(
          tester,
          SemiTree(
            treeData: data,
            controller: controller,
            selectionMode: SemiTreeSelectionMode.multiple,
            onSelectionChange: changes.add,
          ),
        );

        expect(find.text('B'), findsNothing, reason: '默认折叠');

        controller.expandAll();
        await tester.pumpAndSettle();
        expect(find.text('B'), findsOneWidget);

        controller.collapseAll();
        await tester.pumpAndSettle();
        expect(find.text('B'), findsNothing);

        controller.select(const <String>['b', 'd']);
        await tester.pumpAndSettle();
        expect(changes.last, <String>{'b', 'd'});
      });
    },
  );
}
