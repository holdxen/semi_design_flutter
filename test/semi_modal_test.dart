// Behavior matrix for SemiModal plus coverage for the 81 Sass declarations
// (63 FIELDS + 18 MOTION + 0 INTERNAL) — the 8 HARDCODES provenance anchors
// live in the widget's call sites. ★0 死变量（modal.scss/rtl.scss 逐条消费）。
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/overlay/dialog_engine/helper/dialog_proxy.dart';
import 'package:semi_design_flutter/src/overlay/dialog_engine/helper/smart_dialog_test_state.dart';
import 'package:semi_design_flutter/src/overlay/dialog_engine/widget/animation/mask_animation.dart';

/// 宿主 body 经 ValueListenable 交换（Overlay.initialEntries 重建不换内容）。
final _body = ValueNotifier<Widget>(const SizedBox.shrink());

Widget _host({
  SemiModalThemeData? patch,
  SemiThemeData theme = const SemiThemeData.light(),
}) {
  Widget app = SemiTheme(
    data: theme,
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(1200, 900)),
        child: Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (context) => ValueListenableBuilder<Widget>(
                valueListenable: _body,
                builder: (context, value, _) => Center(child: value),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (patch != null) {
    app = SemiModalTheme(data: patch, child: app);
  }
  return app;
}

Future<void> pumpHost(
  WidgetTester tester, {
  SemiModalThemeData? patch,
  SemiThemeData? theme,
}) async {
  addTearDown(() async {
    // 引擎的 display/least-loading 计时器要冲掉（上游 disposeSmartDialogApp
    // 双冲洗次序：存活时冲 → 卸载 → reset → 再冲）。
    await tester.pump(const Duration(seconds: 3));
    _body.value = const SizedBox.shrink();
    await tester.pump();
    DialogProxy.instance.resetForTest();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
  });
  await tester.binding.setSurfaceSize(const Size(1200, 900));
  await tester.pumpWidget(
    _host(patch: patch, theme: theme ?? const SemiThemeData.light()),
  );
  await tester.pump();
  // 裸宿主无 SemiApp/observer——手动绑定（引擎逃生口）。
  DialogProxy.instance.bind(tester.state<OverlayState>(find.byType(Overlay)));
  await tester.pump();
}

/// 换 body（同类型位置复用 State——didUpdateWidget 路径）。
Future<void> setModal(WidgetTester tester, Widget modal) async {
  _body.value = modal;
  await tester.pump();
  await tester.pump();
}

/// 弹层入场泵帧（引擎 insert 1 帧 + 内容 1 帧）。
Future<void> pumpOpen(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

Future<void> pumpClosed(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  // DebounceUtils/MonitorWidgetHelper 的计时器要在 _verifyInvariants（teardown
  // 前）之前清掉——体内收尾清理（上游 SmartDialogTestState.reset 先例）。
  SmartDialogTestState.reset();
  await tester.pump(const Duration(seconds: 3));
  await tester.pump();
}

SemiResolvedModalThemeData resolve() =>
    const SemiModalThemeData().resolve(const SemiThemeData.light());

void main() {
  group('theme fields (81 = 63 FIELDS + 18 MOTION + 0 INTERNAL)', () {
    test('81 fields: merge, copyWith, resolve, equality, defaults', () {
      final light = const SemiThemeData.light();
      final t = const SemiModalThemeData().resolve(light);
      expect(t.colorModalBg, light.colors.colorBg2);
      expect(t.colorModalMaskBg, light.colors.colorOverlayBg);
      expect(t.colorModalMainText, light.colors.colorText0);
      expect(t.colorModalInfoIcon, light.colors.colorInfo);
      expect(t.colorModalPrimaryIcon, light.colors.colorPrimary);
      expect(t.colorModalSuccessIcon, light.colors.colorSuccess);
      expect(t.colorModalDangerIcon, light.colors.colorDanger);
      expect(t.colorModalWarningIcon, light.colors.colorWarning);
      expect(t.colorModalContentBorder, light.colors.colorBorder);
      expect(t.colorModalHeaderBg, const Color(0x00000000));
      expect(t.colorModalFooterBg, const Color(0x00000000));
      expect(t.colorModalHeaderBorder, const Color(0x00000000));
      expect(t.colorModalFooterBorder, const Color(0x00000000));
      expect(t.spacingModalMarginY, 80);
      expect(t.spacingModalMarginX, 'auto');
      expect(t.spacingModalMaskTop, 0);
      expect(t.spacingModalContentWithiconMarginLeft, 36);
      expect(t.spacingModalIconWrapperMarginRight, 12);
      expect(t.spacingModalContentPaddingX, 24);
      expect(t.spacingModalHeaderMarginY, 24);
      expect(t.spacingModalBodyWrapperMarginY, 24);
      expect(t.spacingModalFooterMarginY, 24);
      expect(t.spacingModalFooterButtonMarginLeft, 12);
      expect(t.spacingModalConfirmHeaderMarginBottom, 8);
      expect(t.widthModalTitle, 100);
      expect(t.heightModalContent, 'max-content');
      expect(t.widthModalContentBorder, 1);
      expect(t.widthModalSmall, 448);
      expect(t.widthModalMedium, 684);
      expect(t.widthModalLarge, 920);
      expect(t.widthModalFullWidth, 'calc(100vw - 64px)');
      expect(t.radiusModalContent, light.radius.borderRadiusLarge.value);
      expect(t.radiusModalContentFullscreen, 0);
      expect(
        t.radiusModalFooter,
        const BorderRadius.vertical(bottom: Radius.circular(5)),
      );
      expect(t.fontModalHeaderFontSize, light.typography.fontSizeRegular);
      expect(t.fontModalHeaderFontWeight, FontWeight.w600);
      expect(t.widthModalHeaderBorder, 0);
      expect(t.widthModalFooterBorder, 0);
      expect(t.shadowModalContent, light.shadows.shadowElevated);
      expect(t.filterModalMaskBg, 'none');
      expect(t.filterModalContentBg, 'none');
      expect(t.animationDurationModalShow, const Duration(milliseconds: 120));
      expect(t.animationDurationModalHide, const Duration(milliseconds: 120));
      expect(
        t.animationDurationModalMaskShow,
        const Duration(milliseconds: 90),
      );
      expect(
        t.animationDurationModalMaskHide,
        const Duration(milliseconds: 90),
      );
      expect(t.animationDelayModalShow, Duration.zero);
      expect(t.animationTransformScaleModalContentOpen.scaleX, 0.7);
      expect(t.animationTransformScaleModalContentClose.scaleX, 0.7);
      expect(t.animationOpacityModalContentOpen, 0);
      expect(t.animationOpacityModalContentClose, 0);
      expect(t.animationOpacityModalMaskOpen, 0);
      expect(t.animationOpacityModalMaskClose, 0);

      // copyWith / merge / equality。
      const patch = SemiModalThemeData(widthModalSmall: 500);
      expect(const SemiModalThemeData().copyWith(), const SemiModalThemeData());
      expect(
        const SemiModalThemeData().merge(null),
        const SemiModalThemeData(),
      );
      expect(
        patch
            .merge(const SemiModalThemeData(widthModalLarge: 1))
            .widthModalSmall,
        500,
      );
      expect(patch, const SemiModalThemeData(widthModalSmall: 500));
      expect(patch, isNot(const SemiModalThemeData()));
      expect(
        patch.hashCode,
        const SemiModalThemeData(widthModalSmall: 500).hashCode,
      );
    });

    test('every field carries its Sass provenance in the generated source', () {
      final source = File('lib/src/theme/semi_modal_theme_data.dart')
          .readAsStringSync();
      const declarations = [
        r'$color-modal-bg: var(--semi-color-bg-2)',
        r'$color-modal_mask-bg: var(--semi-color-overlay-bg)',
        r'$color-modal_main-text: var(--semi-color-text-0)',
        r'$color-modal_info-icon: var(--semi-color-info)',
        r'$color-modal_primary-icon: var(--semi-color-primary)',
        r'$color-modal_success-icon: var(--semi-color-success)',
        r'$color-modal_danger-icon: var(--semi-color-danger)',
        r'$color-modal_warning-icon: var(--semi-color-warning)',
        r'$color-modal_content-border: var(--semi-color-border)',
        r'$color-modal_header-bg: transparent',
        r'$color-modal_footer-bg: transparent',
        r'$spacing-modal-marginY: 80px',
        r'$spacing-modal-marginX: auto',
        r'$spacing-modal_mask-top: 0',
        r'$spacing-modal_mask-right: 0',
        r'$spacing-modal_mask-bottom: 0',
        r'$spacing-modal_mask-left: 0',
        r'$spacing-modal_content_withicon-marginLeft: 36px',
        r'$spacing-modal_icon_wrapper-marginRight: $spacing-base-tight',
        r'$spacing-modal_wrap-top: 0',
        r'$spacing-modal_wrap-right: 0',
        r'$spacing-modal_wrap-bottom: 0',
        r'$spacing-modal_wrap-left: 0',
        r'$spacing-modal_title-margin: 0',
        r'$spacing-modal_content-paddingY: 0',
        r'$spacing-modal_content-paddingX: 24px',
        r'$spacing-modal_header-marginY: 24px',
        r'$spacing-modal_header-marginX: 0',
        r'$spacing-modal_header-paddingY: 0',
        r'$spacing-modal_header-paddingX: 0',
        r'$spacing-modal_body_wrapper-marginY: 24px',
        r'$spacing-modal_body_wrapper-marginX: 0',
        r'$spacing-modal_body-margin: 0',
        r'$spacing-modal_body-padding: 0',
        r'$spacing-modal_footer-marginY: 24px',
        r'$spacing-modal_footer-marginX: 0',
        r'$spacing-modal_footer-paddingY:0',
        r'$spacing-modal_footer-paddingX: 0',
        r'$spacing-modal_footer_button-marginLeft: $spacing-base-tight',
        r'$spacing-modal_footer_button-marginRight: 0',
        r'$spacing-modal_confirm_header-marginBottom: 8px',
        r'$spacing-modal_confirm_icon_wrapper-marginRight: $spacing-base-tight',
        r'$spacing-modal_content_fullscreen-top: 0px',
        r'$width-modal_title: 100%',
        r'$width-modal_content: 100%',
        r'$height-modal_content: max-content',
        r'$width-modal_content-border: 1px',
        r'$width-modal_small: 448px',
        r'$width-modal_medium: 684px',
        r'$width-modal_large: 920px',
        r'$width-modal_full_width: calc(100vw - 64px)',
        r'$radius-modal_content: var(--semi-border-radius-large)',
        r'$radius-modal_content_fullscreen: 0',
        r'$radius-modal_footer: 0 0 5px 5px',
        r'$font-modal_header-fontSize: $font-size-regular',
        r'$font-modal_header-fontWeight: $font-weight-bold',
        r'$color-modal_header-border:transparent',
        r'$width-modal_header-border:0',
        r'$color-modal_footer-border:transparent',
        r'$width-modal_footer-border:0',
        r'$shadow-modal_content: var(--semi-shadow-elevated)',
        r'$filter-modal_mask-bg: none',
        r'$filter-modal_content-bg: none',
        r'$animation_duration-modal-show: 120ms',
        r'$animation_function-modal-show: cubic-bezier(0.215, 0.61, 0.355, 1)',
        r'$animation_delay-modal-show: 0ms',
        r'$animation_duration-modal-hide: 120ms',
        r'$animation_function-modal-hide: cubic-bezier(0.215, 0.61, 0.355, 1)',
        r'$animation_delay-modal-hide: 0ms',
        r'$animation_duration-modal_mask-show: 90ms',
        r'$animation_function-modal_mask-show: cubic-bezier(0.215, 0.61, 0.355, 1)',
        r'$animation_delay-modal_mask-show: 0ms',
        r'$animation_duration-modal_mask-hide: 90ms',
        r'$animation_function-modal_mask-hide: cubic-bezier(0.215, 0.61, 0.355, 1)',
        r'$animation_delay-modal_mask-hide: 0ms',
        r'$animation_transform_scale-modal_content-open: 0.7',
        r'$animation_opacity-modal_content-open : 0',
        r'$animation_transform_scale-modal_content-close: 0.7',
        r'$animation_opacity-modal_content-close: 0',
        r'$animation_opacity-modal_mask-open: 0',
        r'$animation_opacity-modal_mask-close: 0',
      ];
      expect(declarations, hasLength(81));
      for (final decl in declarations) {
        expect(source, contains(decl), reason: decl);
      }
      expect(source, contains('Generated by tool/generate_modal.py'));
    });

    test('the 8 HARDCODES anchors live in the widget source', () {
      final widgetSource = File('lib/src/components/semi_modal.dart')
          .readAsStringSync();
      const anchors = <String>[
        '@include font-size-regular',
        'margin: auto',
        'align-items: flex-start',
        'overflow: auto',
        'calc(100vw - 64px)',
        r'$width-icon-extra-large',
        'text-align: right',
        r'$z-modal-mask',
      ];
      expect(anchors, hasLength(8));
      for (final anchor in anchors) {
        expect(widgetSource, contains(anchor), reason: anchor);
      }
    });

    test('0 dead variables: docs carry the accounting', () {
      final docs = File('docs/semi_modal.md').readAsStringSync();
      expect(docs, contains('81 = 63 FIELDS + 18 MOTION + 0 INTERNAL'));
      expect(docs, contains('0 死变量'));
    });

    test('SemiComponentThemes wiring', () {
      const themes = SemiComponentThemes();
      expect(themes.modal, const SemiModalThemeData());
      expect(
        themes.copyWith(modal: const SemiModalThemeData(widthModalSmall: 80)),
        const SemiComponentThemes(
          modal: SemiModalThemeData(widthModalSmall: 80),
        ),
      );
    });
  });

  group('behavior', () {
    testWidgets('dark mode: border and inset highlight stay adjacent '
        '(no 1px background gap between them)', (tester) async {
      await pumpHost(tester, theme: const SemiThemeData.dark());
      await setModal(
        tester,
        SemiModal(
          visible: true,
          motion: false,
          width: 300,
          mask: false,
          hasCancel: false,
          closable: false,
          content: const SizedBox(height: 40),
          // 只截内容盒（border/inset 都在盒内，外层投影不影响取样）。
          modalRender: (child) => RepaintBoundary(
            key: const ValueKey('modal-edge-capture'),
            child: child,
          ),
        ),
      );
      await pumpOpen(tester);

      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('modal-edge-capture')),
      );
      late ByteData bytes;
      late int width;
      late int height;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 4);
        width = image.width;
        height = image.height;
        bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        image.dispose();
      });

      int luminance(int x, int y) {
        final i = (y * width + x) * 4;
        return (bytes.getUint8(i) +
                bytes.getUint8(i + 1) +
                bytes.getUint8(i + 2)) ~/
            3;
      }

      // 中段左边框（DPR 4）：逻辑 0~1px = border，1~2px = inset 高光，
      // 2~3px = 底色。旧实现把高光二次内缩成 border → 底色 → 高光。
      final y = height ~/ 2;
      final border = luminance(2, y);
      final highlight = luminance(6, y);
      final background = luminance(10, y);
      expect(highlight, greaterThan(background + 3));
      expect(border, greaterThan(background + 3));
      expect((highlight - border).abs(), lessThan(10));

      // 收尾：visible → false 走引擎关闭（保持 SemiModal 挂载，避免卸载期
      // dispose 触发 dismiss 的锁定树异常）。
      await setModal(tester, const SemiModal(visible: false, motion: false));
      await pumpClosed(tester);
    });
    testWidgets('declarative visible drives show/dismiss; title + content '
        'render', (tester) async {
      await pumpHost(tester);
      await setModal(
        tester,
        const SemiModal(
          visible: false,
          motion: false,
          title: '标题',
          content: Text('body'),
        ),
      );
      expect(find.text('body'), findsNothing);

      await setModal(
        tester,
        const SemiModal(
          visible: true,
          motion: false,
          title: '标题',
          content: Text('body'),
        ),
      );
      await pumpOpen(tester);
      expect(find.text('标题'), findsOneWidget);
      expect(find.text('body'), findsOneWidget);
      expect(find.text('确定'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);

      await setModal(
        tester,
        const SemiModal(
          visible: false,
          motion: false,
          title: '标题',
          content: Text('body'),
        ),
      );
      await pumpClosed(tester);
      expect(find.text('body'), findsNothing);
    });

    testWidgets('closing follows the hide keyframes (immediate fade + shrink, '
        'not a reversed show curve)', (tester) async {
      await pumpHost(tester);
      await setModal(
        tester,
        const SemiModal(visible: true, title: '标题', content: Text('body')),
      );
      await pumpOpen(tester);
      await tester.pump(const Duration(milliseconds: 200));

      await setModal(tester, const SemiModal(visible: false, motion: true));
      // visible 翻转后按 20ms + 60ms 采样（含引擎首帧启动延迟，落在 hide 中段）。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 60));
      final contentOpacity = tester
          .widget<Opacity>(
            find.byKey(const ValueKey('semi-modal-content-opacity')),
          )
          .opacity;
      final contentScale = tester
          .widget<Transform>(
            find.byKey(const ValueKey('semi-modal-content-scale')),
          )
          .transform
          .entry(0, 0);
      // CSS hide 中段约 opacity 0.13 / scale 0.74；反放 show 曲线约 0.87 / 0.96。
      expect(contentOpacity, lessThan(0.65));
      expect(contentScale, lessThan(0.9));

      await pumpClosed(tester);
    });

    testWidgets('theme duration overrides drive content and mask show/hide', (
      tester,
    ) async {
      await pumpHost(
        tester,
        patch: const SemiModalThemeData(
          animationDurationModalShow: Duration(milliseconds: 100),
          animationDurationModalHide: Duration(milliseconds: 300),
          animationDurationModalMaskShow: Duration(milliseconds: 50),
          animationDurationModalMaskHide: Duration(milliseconds: 200),
        ),
      );
      await setModal(
        tester,
        const SemiModal(visible: true, title: '标题', content: Text('body')),
      );
      await pumpOpen(tester);
      // 蒙层 show 时长跟随 mask-show token。
      expect(
        tester.widget<MaskAnimation>(find.byType(MaskAnimation)).controller.duration,
        const Duration(milliseconds: 50),
      );
      await tester.pump(const Duration(milliseconds: 200));

      await setModal(
        tester,
        const SemiModal(visible: false, motion: true),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      // 关闭已开始：蒙层 duration 切到 mask-hide token。
      expect(
        tester.widget<MaskAnimation>(find.byType(MaskAnimation)).controller.duration,
        const Duration(milliseconds: 200),
      );
      await tester.pump(const Duration(milliseconds: 150));
      final contentOpacity = tester
          .widget<Opacity>(
            find.byKey(const ValueKey('semi-modal-content-opacity')),
          )
          .opacity;
      // hide 300ms：中段仍有可见度；若误用 show=100ms 早已归零。
      expect(contentOpacity, greaterThan(0.05));

      await tester.pump(const Duration(milliseconds: 300));
      await pumpClosed(tester);
    });

    testWidgets('mask fade consumes the 90ms mask token and its easing curve', (
      tester,
    ) async {
      await pumpHost(tester);
      await setModal(
        tester,
        const SemiModal(visible: true, title: '标题', content: Text('body')),
      );
      await pumpOpen(tester);
      final mask = tester.widget<MaskAnimation>(find.byType(MaskAnimation));
      expect(mask.controller.duration, const Duration(milliseconds: 90));
      // cubic-bezier(0.215,0.61,0.355,1) 在 0.5 处 ≈0.87（线性是 0.5）。
      expect(mask.curve.transform(0.5), greaterThan(0.8));

      await setModal(tester, const SemiModal(visible: false, motion: true));
      await pumpClosed(tester);
    });

    testWidgets('motion: true (default) animates content in', (tester) async {
      await pumpHost(tester);
      await setModal(
        tester,
        const SemiModal(visible: true, title: '标题', content: Text('body')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('body'), findsOneWidget);
      await pumpClosed(tester);
      expect(find.text('body'), findsNothing);
    });

    testWidgets('mask click / Esc / close button notify onCancel; declarative '
        'does not self-close', (tester) async {
      var cancels = 0;
      await pumpHost(tester);
      await setModal(
        tester,
        SemiModal(
          visible: true,
          motion: false,
          title: '标题',
          content: const Text('body'),
          onCancel: () => cancels++,
        ),
      );
      await pumpOpen(tester);

      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
      expect(cancels, 1);
      expect(find.text('body'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(cancels, 2);

      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is SemiButton && w.child == null && w.icon != null,
        ),
      );
      await tester.pump();
      expect(cancels, 3);
      await pumpClosed(tester);
    });

    testWidgets('离场动画期立即停用 Esc 并归还焦点；重开后恢复（引擎路）', (
      tester,
    ) async {
      await pumpHost(tester);
      final pageFocus = FocusNode(debugLabel: 'modal-page-focus');
      addTearDown(pageFocus.dispose);
      var cancels = 0;

      Widget tree({required bool visible}) => Stack(
        children: [
          Focus(
            autofocus: true,
            focusNode: pageFocus,
            child: const SizedBox(width: 120, height: 40),
          ),
          SemiModal(
            visible: visible,
            motion: true,
            title: '离场焦点',
            content: const Text('modal-body'),
            onCancel: () => cancels++,
          ),
        ],
      );

      Future<void> setTree(Widget next) async {
        _body.value = next;
        await tester.pump();
        await tester.pump();
      }

      await setTree(tree(visible: true));
      await pumpOpen(tester);
      await tester.pump(const Duration(milliseconds: 250));
      expect(pageFocus.hasPrimaryFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(cancels, 1);

      await setTree(tree(visible: false));
      // 120ms 离场动画尚未结束：内容盒还在树上，但键盘/焦点必须已经
      // 按 visible=false 失活（不能等到 dispose）。
      expect(find.text('离场焦点'), findsOneWidget);
      expect(pageFocus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(cancels, 1, reason: '离场动画期 Esc 不得再触发 onCancel');

      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('离场焦点'), findsOneWidget, reason: '关闭动画仍在进行');
      await pumpClosed(tester);
      expect(find.text('离场焦点'), findsNothing);
      expect(pageFocus.hasPrimaryFocus, isTrue);

      // 重开：焦点重新进入弹层、Esc 重新生效。
      // pumpClosed 里的 SmartDialogTestState.reset 会解绑 DialogProxy。
      DialogProxy.instance.bind(
        tester.state<OverlayState>(find.byType(Overlay)),
      );
      await tester.pump();
      await setTree(tree(visible: true));
      await pumpOpen(tester);
      await tester.pump(const Duration(milliseconds: 250));
      expect(pageFocus.hasPrimaryFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(cancels, 2);

      await setTree(tree(visible: false));
      await pumpClosed(tester);
      _body.value = const SizedBox.shrink();
      await tester.pump();
    });

    testWidgets('离场动画期立即停用 Esc 并归还焦点；重开后恢复（区域路）', (
      tester,
    ) async {
      await pumpHost(tester);
      final pageFocus = FocusNode(debugLabel: 'modal-region-page-focus');
      addTearDown(pageFocus.dispose);
      var cancels = 0;

      Widget tree({required bool visible}) => SizedBox(
        width: 480,
        height: 360,
        child: SemiModalRegion(
          child: Stack(
            children: [
              Focus(
                autofocus: true,
                focusNode: pageFocus,
                child: const SizedBox(width: 120, height: 40),
              ),
              SemiModal(
                visible: visible,
                motion: true,
                title: '区域离场焦点',
                content: const Text('region-modal-body'),
                onCancel: () => cancels++,
              ),
            ],
          ),
        ),
      );

      Future<void> setTree(Widget next) async {
        _body.value = next;
        await tester.pump();
        await tester.pump();
      }

      await setTree(tree(visible: true));
      await pumpOpen(tester);
      await tester.pump(const Duration(milliseconds: 250));
      expect(pageFocus.hasPrimaryFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(cancels, 1);

      await setTree(tree(visible: false));
      expect(find.text('区域离场焦点'), findsOneWidget);
      expect(pageFocus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(cancels, 1, reason: '区域离场动画期 Esc 不得再触发 onCancel');

      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('区域离场焦点'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      await tester.pump();
      expect(find.text('区域离场焦点'), findsNothing);
      expect(pageFocus.hasPrimaryFocus, isTrue);

      await setTree(tree(visible: true));
      await pumpOpen(tester);
      await tester.pump(const Duration(milliseconds: 250));
      expect(pageFocus.hasPrimaryFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(cancels, 2);

      await setTree(tree(visible: false));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      await tester.pump();
      _body.value = const SizedBox.shrink();
      await tester.pump();
    });

    testWidgets('onOk notifies; hasCancel hides cancel; okText/okType apply', (
      tester,
    ) async {
      var oks = 0;
      await pumpHost(tester);
      await setModal(
        tester,
        SemiModal(
          visible: true,
          motion: false,
          title: '标题',
          content: const Text('body'),
          okText: '好的',
          okType: SemiButtonType.danger,
          hasCancel: false,
          onOk: () => oks++,
        ),
      );
      await pumpOpen(tester);
      expect(find.text('好的'), findsOneWidget);
      expect(find.text('取消'), findsNothing);
      await tester.tap(find.text('好的'));
      await tester.pump();
      expect(oks, 1);
      await pumpClosed(tester);
    });

    // Upstream `ModalFoundation` (modalFoundation.ts:71-110) puts the footer
    // ok/cancel through `debounce(fn, 100, {leading: true, trailing: false})`
    // and cancels the pending call only when the *action target* changes.
    // Double-pressing ok inside 100ms therefore notifies once; pressing cancel
    // after ok (different target) still lets the later press through.
    testWidgets('ok/cancel are debounced per action target', (tester) async {
      var oks = 0;
      var cancels = 0;
      await pumpHost(tester);
      await setModal(
        tester,
        SemiModal(
          visible: true,
          motion: false,
          title: '标题',
          content: const Text('body'),
          onOk: () => oks++,
          onCancel: () => cancels++,
        ),
      );
      await pumpOpen(tester);
      await tester.tap(find.text('确定'));
      await tester.tap(find.text('确定'));
      await tester.pump();
      expect(oks, 1, reason: 'second ok press inside 100ms is swallowed');
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.text('确定'));
      await tester.pump();
      expect(oks, 2, reason: 'a press after the window notifies again');
      await tester.tap(find.text('取消'));
      await tester.pump();
      expect(cancels, 1, reason: 'a different target is not debounced away');
      await pumpClosed(tester);
    });

    testWidgets('size widths: small 448 / medium 684 / large 920 / fullWidth '
        'viewport - 64', (tester) async {
      await pumpHost(tester);
      Future<void> widthOf(SemiModalSize size) async {
        await setModal(
          tester,
          SemiModal(
            visible: true,
            motion: false,
            size: size,
            title: 't',
            content: const Text('body'),
          ),
        );
        await pumpOpen(tester);
      }

      final contentBox = find.byKey(const ValueKey('semi-modal-box'));
      await widthOf(SemiModalSize.small);
      expect(tester.getSize(contentBox).width, resolve().widthModalSmall);
      await widthOf(SemiModalSize.medium);
      expect(tester.getSize(contentBox).width, resolve().widthModalMedium);
      await widthOf(SemiModalSize.large);
      expect(tester.getSize(contentBox).width, resolve().widthModalLarge);
      await widthOf(SemiModalSize.fullWidth);
      expect(tester.getSize(contentBox).width, 1200 - 64);
      await pumpClosed(tester);
    });

    testWidgets('fullScreen fills the viewport and drops the top margin', (
      tester,
    ) async {
      await pumpHost(tester);
      await setModal(
        tester,
        const SemiModal(
          visible: true,
          motion: false,
          fullScreen: true,
          title: '全屏',
          content: Text('body'),
        ),
      );
      await pumpOpen(tester);
      // 上游 isFullScreen：width/height 100% + margin unset（top 走
      // `$spacing-modal_content_fullscreen-top` = 0）。
      final box = tester.getRect(find.byKey(const ValueKey('semi-modal-box')));
      expect(box.width, 1200);
      expect(box.height, 900);
      expect(box.top, 0);
      // `-body { flex: 1 1 auto }`：定高容器里 body 吃满余量，footer 贴底
      // （距底 = footer marginY 24）。
      final ok = tester.getRect(
        find
            .ancestor(of: find.text('确定'), matching: find.byType(SemiButton))
            .first,
      );
      expect(box.bottom - ok.bottom, resolve().spacingModalFooterMarginY);
      await pumpClosed(tester);
    });

    testWidgets('header and footer carry the upstream default margins', (
      tester,
    ) async {
      await pumpHost(tester);
      final t = resolve();
      await setModal(
        tester,
        const SemiModal(
          visible: true,
          motion: false,
          title: '标题',
          content: Text('body'),
        ),
      );
      await pumpOpen(tester);
      // `margin: $spacing-modal_header-marginY $spacing-modal_header-marginX`
      // 与 `margin: $spacing-modal_footer-marginY ...`（24/0 上下同）。
      final headerMargin = EdgeInsetsDirectional.only(
        top: t.spacingModalHeaderMarginY,
        bottom: t.spacingModalHeaderMarginY,
        start: t.spacingModalHeaderMarginX,
        end: t.spacingModalHeaderMarginX,
      );
      final footerMargin = EdgeInsetsDirectional.only(
        top: t.spacingModalFooterMarginY,
        bottom: t.spacingModalFooterMarginY,
        start: t.spacingModalFooterMarginX,
        end: t.spacingModalFooterMarginX,
      );
      // header/footer 的 margin 数值相同（24/0）——按槽位归属定位。
      expect(
        find.ancestor(
          of: find.text('标题'),
          matching: find.byWidgetPredicate(
            (w) => w is Container && w.margin == headerMargin,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: find.text('取消'),
          matching: find.byWidgetPredicate(
            (w) => w is Container && w.margin == footerMargin,
          ),
        ),
        findsOneWidget,
      );
      await pumpClosed(tester);
    });

    testWidgets('confirm header keeps the top margin and overrides only the '
        'bottom', (tester) async {
      await pumpHost(tester);
      final t = resolve();
      final handle = SemiModal.confirm(
        title: '标题',
        content: const Text('body'),
        motion: false,
      );
      await pumpOpen(tester);
      await pumpOpen(tester);
      // confirm 仅覆写 `margin-bottom`（8），顶部 24 保持。
      final confirmHeaderMargin = EdgeInsetsDirectional.only(
        top: t.spacingModalHeaderMarginY,
        bottom: t.spacingModalConfirmHeaderMarginBottom,
        start: t.spacingModalHeaderMarginX,
        end: t.spacingModalHeaderMarginX,
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is Container && w.margin == confirmHeaderMargin,
        ),
        findsOneWidget,
      );
      handle.destroy();
      await pumpClosed(tester);
    });

    testWidgets('custom header and footer replace the defaults', (
      tester,
    ) async {
      await pumpHost(tester);
      await setModal(
        tester,
        const SemiModal(
          visible: true,
          motion: false,
          header: Text('custom-header'),
          footer: Text('custom-footer'),
          content: Text('body'),
        ),
      );
      await pumpOpen(tester);
      expect(find.text('custom-header'), findsOneWidget);
      expect(find.text('custom-footer'), findsOneWidget);
      expect(find.text('确定'), findsNothing);
      expect(find.text('取消'), findsNothing);
      await pumpClosed(tester);
    });

    testWidgets('confirm family renders; ok auto-closes; async ok shows '
        'loading then closes; cancel auto-closes', (tester) async {
      await pumpHost(tester);

      // async ok：loading 至 Future 完成后关闭。
      var okCalls = 0;
      final handle = SemiModal.confirm(
        title: '标题',
        content: const Text('body'),
        motion: false,
        onOk: () async {
          okCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        },
      );
      await pumpOpen(tester);
      await pumpOpen(tester);
      expect(find.text('body'), findsOneWidget);
      expect(find.text('确定'), findsOneWidget);

      await tester.tap(find.text('确定'));
      await tester.pump();
      expect(find.text('body'), findsOneWidget);
      expect(okCalls, 1);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('body'), findsNothing);

      // 取消自动关闭。
      final second = SemiModal.confirm(
        title: '标题',
        content: const Text('body'),
        motion: false,
      );
      await pumpOpen(tester);
      await pumpOpen(tester);
      await tester.tap(find.text('取消'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('body'), findsNothing);
      handle.destroy();
      second.destroy();
      await pumpClosed(tester);
    });

    testWidgets('handle update re-renders; destroy closes', (tester) async {
      await pumpHost(tester);
      final handle = SemiModal.confirm(
        title: '旧标题',
        content: const Text('body'),
        motion: false,
      );
      await pumpOpen(tester);
      await pumpOpen(tester);
      expect(find.text('旧标题'), findsOneWidget);

      handle.update(title: '新标题');
      await tester.pump();
      expect(find.text('新标题'), findsOneWidget);

      handle.destroy();
      await pumpClosed(tester);
      expect(find.text('新标题'), findsNothing);
    });

    testWidgets('confirm variants inject the official typed icons', (
      tester,
    ) async {
      await pumpHost(tester);
      final theme = const SemiModalThemeData().resolve(
        const SemiThemeData.light(),
      );
      final cases = <(String, SemiModalHandle Function(), SemiIconData, Color)>[
        (
          'confirm',
          () => SemiModal.confirm(
            title: '标题',
            content: const Text('body'),
            motion: false,
          ),
          SemiIcons.helpCircle,
          theme.colorModalPrimaryIcon,
        ),
        (
          'info',
          () => SemiModal.info(
            title: '标题',
            content: const Text('body'),
            motion: false,
          ),
          SemiIcons.infoCircle,
          theme.colorModalInfoIcon,
        ),
        (
          'success',
          () => SemiModal.success(
            title: '标题',
            content: const Text('body'),
            motion: false,
          ),
          SemiIcons.tickCircle,
          theme.colorModalSuccessIcon,
        ),
        (
          'warning',
          () => SemiModal.warning(
            title: '标题',
            content: const Text('body'),
            motion: false,
          ),
          SemiIcons.alertTriangle,
          theme.colorModalWarningIcon,
        ),
        (
          'error',
          () => SemiModal.error(
            title: '标题',
            content: const Text('body'),
            motion: false,
          ),
          SemiIcons.alertCircle,
          theme.colorModalDangerIcon,
        ),
      ];
      for (final (name, show, data, color) in cases) {
        final handle = show();
        await pumpOpen(tester);
        final typed = tester
            .widgetList<SemiIcon>(find.byType(SemiIcon))
            .where((icon) => icon.data == data)
            .toList();
        expect(typed, hasLength(1), reason: name);
        expect(typed.single.size, SemiIconSize.extraLarge, reason: name);
        expect(typed.single.color, color, reason: name);
        // 图标槽宽 24（margin 在槽外，body 的 36 缩进 = 24 + 12 对齐）。
        expect(
          tester.getSize(find.byWidget(typed.single)),
          const Size(24, 24),
          reason: name,
        );
        handle.destroy();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
      }
      // error 变体：okType 缺省 danger。
      final error = SemiModal.error(
        title: '标题',
        content: const Text('body'),
        motion: false,
      );
      await pumpOpen(tester);
      final okButton = tester.widget<SemiButton>(
        find.ancestor(of: find.text('确定'), matching: find.byType(SemiButton)),
      );
      expect(okButton.type, SemiButtonType.danger);
      error.destroy();
      await pumpClosed(tester);
    });

    testWidgets('custom icon overrides the typed default; '
        'SemiModalEmptySlot suppresses it', (tester) async {
      await pumpHost(tester);
      final handle = SemiModal.confirm(
        title: '标题',
        content: const Text('body'),
        motion: false,
        icon: const SizedBox(
          key: ValueKey('custom-confirm-icon'),
          width: 8,
          height: 8,
        ),
      );
      await pumpOpen(tester);
      expect(find.byKey(const ValueKey('custom-confirm-icon')), findsOneWidget);
      expect(
        tester
            .widgetList<SemiIcon>(find.byType(SemiIcon))
            .where((icon) => icon.data == SemiIcons.helpCircle),
        isEmpty,
      );
      handle.destroy();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final noIcon = SemiModal.confirm(
        title: '标题',
        content: const Text('body'),
        motion: false,
        icon: const SemiModalEmptySlot(),
      );
      await pumpOpen(tester);
      // 只剩右上角关闭钮的 SemiIcon。
      expect(find.byType(SemiIcon), findsOneWidget);
      noIcon.destroy();
      await pumpClosed(tester);
    });

    testWidgets('a local theme patch drives modal colors and metrics', (
      tester,
    ) async {
      await pumpHost(
        tester,
        patch: const SemiModalThemeData(
          colorModalBg: Color(0xFF00FF00),
          widthModalSmall: 300,
        ),
      );
      await setModal(
        tester,
        const SemiModal(
          visible: true,
          motion: false,
          title: 't',
          content: Text('body'),
        ),
      );
      await pumpOpen(tester);
      final contentBox = find.byKey(const ValueKey('semi-modal-box'));
      expect(tester.getSize(contentBox).width, 300);
      await pumpClosed(tester);
    });
  });

  group('region mask (getPopupContainer scope)', () {
    // 区域在 1200×900 表面的确定位置（Stack > Positioned 显式摆放）。
    const regionRect = Rect.fromLTWH(100, 150, 400, 300);

    Widget regionTree({required Widget child, Widget? outside}) => Stack(
      children: [
        Positioned(
          left: regionRect.left,
          top: regionRect.top,
          child: SizedBox(
            width: regionRect.width,
            height: regionRect.height,
            child: SemiModalRegion(child: child),
          ),
        ),
        if (outside != null) Positioned(left: 900, top: 400, child: outside),
      ],
    );

    testWidgets('mask covers only the region; outside stays tappable; '
        'visible flip dismisses the layer', (tester) async {
      var outsideTaps = 0;
      Widget buildTree({required bool visible}) => regionTree(
        outside: GestureDetector(
          key: const ValueKey('outside'),
          onTap: () => outsideTaps++,
          child: const Text('outside'),
        ),
        child: SemiModal(
          visible: visible,
          motion: false,
          title: '标题',
          content: const Text('body'),
        ),
      );
      await pumpHost(tester);
      await setModal(tester, buildTree(visible: true));
      await pumpOpen(tester);
      final mask = find.byKey(const ValueKey('semi-modal-region-mask'));
      expect(mask, findsOneWidget);
      // ★遮罩只铺区域（modal.scss:210-216 `.semi-modal-popup` absolute 语义）。
      expect(tester.getRect(mask), regionRect);
      // 区域外无蒙层——点击命中底层。
      await tester.tap(find.byKey(const ValueKey('outside')));
      await tester.pump();
      expect(outsideTaps, 1);
      await setModal(tester, buildTree(visible: false));
      await tester.pump(const Duration(milliseconds: 250));
      expect(mask, findsNothing);
    });

    testWidgets('region entrance survives a long gap after mounting', (
      tester,
    ) async {
      await pumpHost(tester);
      await setModal(
        tester,
        regionTree(
          child: const SemiModal(
            visible: true,
            title: '标题',
            content: Text('body'),
          ),
        ),
      );
      final mask = find.byKey(const ValueKey('semi-modal-region-mask'));
      expect(mask, findsOneWidget);
      final fade = find.ancestor(of: mask, matching: find.byType(Opacity));
      final content = find.byKey(const ValueKey('semi-modal-content-opacity'));
      final scale = find.byKey(const ValueKey('semi-modal-content-scale'));
      double opacity(Finder finder) => tester.widget<Opacity>(finder).opacity;
      double contentScale() =>
          tester.widget<Transform>(scale).transform.entry(0, 0);

      expect(opacity(content), 0);
      expect(opacity(fade), 0);
      expect(contentScale(), 0.7);
      // 挂载后下一帧来迟，不应把这段时间算进入场动效。
      await tester.pump(const Duration(milliseconds: 250));
      expect(opacity(content), 0);
      expect(opacity(fade), 0);
      expect(contentScale(), 0.7);

      await tester.pump(const Duration(milliseconds: 16));
      expect(opacity(content), allOf(greaterThan(0), lessThan(1)));
      expect(opacity(fade), allOf(greaterThan(0), lessThan(1)));
      expect(contentScale(), allOf(greaterThan(0.7), lessThan(1)));

      // 蒙层仍按独立的 90ms 时长结束，内容按 120ms 时长结束。
      await tester.pump(const Duration(milliseconds: 84));
      expect(opacity(fade), 1);
      expect(opacity(content), lessThan(1));
      await tester.pump(const Duration(milliseconds: 20));
      expect(opacity(content), 1);
      expect(contentScale(), 1);

      await setModal(
        tester,
        regionTree(child: const SemiModal(visible: false, motion: true)),
      );
      await pumpClosed(tester);
    });

    testWidgets('mask click notifies onCancel; declarative does not '
        'self-close', (tester) async {
      var cancels = 0;
      await pumpHost(tester);
      await setModal(
        tester,
        regionTree(
          child: SemiModal(
            visible: true,
            motion: false,
            width: 200,
            title: '标题',
            content: const Text('body'),
            onCancel: () => cancels++,
          ),
        ),
      );
      await pumpOpen(tester);
      // 区域内内容盒之外的蒙层点击（内容盒横向 200..400，点 x=110 必中蒙层）。
      await tester.tapAt(const Offset(110, 440));
      await tester.pump();
      expect(cancels, 1);
      expect(find.text('body'), findsOneWidget);
    });

    testWidgets('maskFixed: true keeps the full-window mask', (tester) async {
      var cancels = 0;
      await pumpHost(tester);
      await setModal(
        tester,
        regionTree(
          child: SemiModal(
            visible: true,
            motion: false,
            maskFixed: true,
            title: '标题',
            content: const Text('body'),
            onCancel: () => cancels++,
          ),
        ),
      );
      await pumpOpen(tester);
      // 引擎路——区域层无蒙层（modal.scss:218-222 `.semi-modal-fixed`）。
      expect(
        find.byKey(const ValueKey('semi-modal-region-mask')),
        findsNothing,
      );
      // 全窗蒙层：远在区域外的点击也触发 onCancel。
      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
      expect(cancels, 1);
      await pumpClosed(tester);
    });

    testWidgets('confirm family scopes to the region via its context', (
      tester,
    ) async {
      late BuildContext regionCtx;
      await pumpHost(tester);
      await setModal(
        tester,
        regionTree(
          child: Builder(
            builder: (context) {
              regionCtx = context;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      final handle = SemiModal.confirm(
        context: regionCtx,
        title: '确认',
        content: const Text('内容'),
      );
      await pumpOpen(tester);
      final mask = find.byKey(const ValueKey('semi-modal-region-mask'));
      expect(mask, findsOneWidget);
      expect(tester.getRect(mask), regionRect);
      expect(find.text('内容'), findsOneWidget);
      handle.destroy();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(mask, findsNothing);
    });

    testWidgets('handle update re-renders the region layer; afterClose '
        'fires on close', (tester) async {
      var afterClosed = 0;
      late BuildContext regionCtx;
      await pumpHost(tester);
      await setModal(
        tester,
        regionTree(
          child: Builder(
            builder: (context) {
              regionCtx = context;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      final handle = SemiModal.confirm(
        context: regionCtx,
        title: '旧标题',
        content: const Text('内容'),
        afterClose: () => afterClosed++,
      );
      await pumpOpen(tester);
      handle.update(title: '新标题');
      await tester.pump();
      await tester.pump();
      expect(find.text('新标题'), findsOneWidget);
      handle.destroy();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(afterClosed, 1);
    });
  });
}
