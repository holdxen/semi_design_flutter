// SemiModal — 上游 packages/semi-ui/modal/{Modal.tsx,ModalContent.tsx,
// ConfirmModal.tsx,confirm.tsx,useModal} 与 packages/semi-foundation/modal/
// {modal.scss,variables.scss,animation.scss,rtl.scss,modalFoundation.ts,
// modalContentFoundation.ts} 的移植；弹层底座为 vendored flutter_smart_dialog
// 引擎（lib/src/overlay/dialog_engine，PROVENANCE.md）。
//
// 主题对账 **81 = 63 FIELDS + 18 MOTION + 0 INTERNAL**（variables.scss 63
// 声明 + animation.scss 18 声明；`$module: #{$prefix}-modal` 类名胶水不计，
// steps `104 = 94 + 10 + 0`、tabs `144 = 121 + 23 + 0` 先例）。★0 死变量。
// quirks：`$spacing-modal_footer-paddingY:0` 等冒号后无空格四条、
// `$animation_opacity-modal_content-open : 0` 冒号前空格、
// `$radius-modal_footer: 0 0 5px 5px;;` 双分号——theme provenance 逐字留档。
//
// HARDCODES（另列，生成器锚点逐字留档）：
// - modal.scss `@include font-size-regular`（根字号 14）
// - modal.scss `.semi-modal-centered { margin: auto }`（居中覆写）
// - modal.scss `align-items: flex-start` + auto margin 居中技巧
// - modal.scss wrap `overflow: auto`
// - variables.scss `$width-modal_full_width: calc(100vw - 64px)`
// - modal.scss `width: $width-icon-extra-large`（图标槽 24）
// - modal.scss footer `text-align: right`
// - modal.scss mask `z-index: $z-modal-mask`（引擎插入序表达）
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../localization/semi_localizations.dart';
import '../overlay/dialog_engine/flutter_smart_dialog.dart';
import '../overlay/dialog_engine/kit/view_utils.dart' show ViewUtils;
import '../theme/semi_modal_theme.dart';
import '../theme/semi_modal_theme_data.dart';
import '../theme/semi_theme_data.dart';
import 'semi_button.dart';
import 'semi_inset_shadow.dart';
import 'icon/semi_icon.dart';
import 'icon/semi_icon_data.dart';
import 'icon/semi_icons.dart';
import 'typography/semi_title.dart';

/// 上游 `strings.SIZE`（constants.ts）。
enum SemiModalSize { small, medium, large, fullWidth }

/// 上游 `ConfirmProps['type']`（confirm.tsx）。
enum SemiModalConfirmType { confirm, info, success, warning, error }

/// 命令式句柄（上游 `Modal.confirm()` 返回 `{ destroy, update }`）。
class SemiModalHandle {
  SemiModalHandle._(this._destroy, this._update);

  final VoidCallback _destroy;
  final void Function(_ModalConfig Function(_ModalConfig)) _update;

  /// 关闭（上游 `destroy` —— 走关闭动画后卸载）。
  void destroy() => _destroy();

  /// 就地更新配置（上游 `update`）。
  void update({
    Object? title,
    Object? content,
    Widget? icon,
    String? okText,
    String? cancelText,
    SemiButtonType? okType,
    bool? hasCancel,
    FutureOr<void> Function()? onOk,
    FutureOr<void> Function()? onCancel,
    double? width,
    double? height,
    SemiModalSize? size,
    bool? centered,
    bool? maskClosable,
    bool? closeOnEsc,
    bool? fullScreen,
    bool? draggable,
  }) => _update(
    (c) => c.copyWith(
      title: title,
      content: content,
      icon: icon,
      okText: okText,
      cancelText: cancelText,
      okType: okType,
      hasCancel: hasCancel,
      onOk: onOk,
      onCancel: onCancel,
      width: width,
      height: height,
      size: size,
      centered: centered,
      maskClosable: maskClosable,
      closeOnEsc: closeOnEsc,
      fullScreen: fullScreen,
      draggable: draggable,
    ),
  );
}

/// 区域遮罩容器（上游 `getPopupContainer` 容器 + `position: relative` 的
/// Flutter 形态——DOM 回调在 Flutter 的等价物是就近 scope；modal.scss:210-216
/// `.semi-modal-popup`：mask/wrap 由 `position: fixed` 切 `absolute`，只铺
/// 容器 + `overflow: hidden`）。
///
/// [SemiModal] 位于本容器内（命令式族传入本区域内的 `context`）时只遮罩本
/// 区域；`maskFixed: true` 仍走全窗（modal.scss:218-222 `.semi-modal-fixed`）。
/// 区域内不锁页面滚动（上游 body overflow 锁只在挂 body 时生效，Modal.tsx:
/// 141-151）；区域内 tooltip 等其他弹层不受影响（专用 scope 不劫持 ambient
/// Overlay 路由）。容器需有界（同上游 `position: relative` 容器需有尺寸）。
class SemiModalRegion extends StatefulWidget {
  const SemiModalRegion({super.key, required this.child});

  final Widget child;

  /// 最近的区域容器 state（无则 null——弹层路由判据）。
  static _SemiModalRegionState? _maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<_SemiModalRegionState>();

  /// 在 [context] 最近的区域容器里弹出一层，遮罩只盖该区域。
  ///
  /// 给「不走路由、又想拿到返回值」的对话框用：[builder] 收到一个
  /// `onResult` 回调，弹层调用它结束 [SemiModalLayerHandle.result] 并播关闭
  /// 动画；取消时传 `null`。返回的句柄在弹层可见期间有效，可用于刷新内容
  /// 或程序化关闭。
  ///
  /// [context] 不在任何 [SemiModalRegion] 内时返回 `null`，调用方应退回
  /// 路由或全窗方式。
  ///
  /// 弹层本身只是叠在区域上的一个子节点，内容（包括 [SemiModal] 的遮罩
  /// 与焦点）由 [builder] 决定；同一时刻多个弹层的键盘焦点由
  /// `SemiModal` 的全局仲裁选出唯一顶层。
  static SemiModalLayerHandle<T>? showLayer<T extends Object?>(
    BuildContext context, {
    required Widget Function(ValueChanged<T?> onResult) builder,
  }) {
    return _maybeOf(context)?.showLayer<T>(builder: builder);
  }

  @override
  State<SemiModalRegion> createState() => _SemiModalRegionState();
}

class _SemiModalRegionState extends State<SemiModalRegion> {
  final List<Widget> _layers = <Widget>[];

  void _insert(Widget layer) {
    // 打开弹层可能发生在祖先 build 期（SemiModal 在深树里 didChangeDependencies
    // → post-frame 已规避；区域层自身再兜一层同引擎 addSafeUse 相位检查）。
    ViewUtils.addSafeUse(() {
      if (mounted) setState(() => _layers.add(layer));
    });
  }

  void _remove(Widget layer) {
    if (!mounted) return;
    ViewUtils.addSafeUse(() {
      if (mounted) setState(() => _layers.remove(layer));
    });
  }

  SemiModalLayerHandle<T>? showLayer<T extends Object?>({
    required Widget Function(ValueChanged<T?> onResult) builder,
  }) {
    final host = _RegionDialogHost<T>(builder: builder, onDone: _remove);
    _insert(host);
    return SemiModalLayerHandle<T>._(host.result, host._close);
  }

  @override
  Widget build(BuildContext context) {
    // `overflow: hidden`（modal.scss:214 popup 模式 wrap/mask）——弹层不越界。
    return ClipRect(
      child: Stack(
        children: <Widget>[
          widget.child,
          for (final layer in _layers) Positioned.fill(child: layer),
        ],
      ),
    );
  }
}

/// [SemiModalRegion.showLayer] 返回的弹层句柄。
class SemiModalLayerHandle<T extends Object?> {
  SemiModalLayerHandle._(this.result, this._close);

  /// 弹层的结果：弹层调用 `onResult(value)` 时完成，取消时为 `null`；
  /// 区域在弹层关闭前被销毁时同样完成成 `null`，调用方不会永远挂住。
  final Future<T?> result;

  final VoidCallback _close;

  /// 不带结果地关闭弹层（等价于取消）。
  void close() => _close();
}

/// [SemiModalRegion.showLayer] 的弹层宿主：持有结果的 Future，并在弹层
/// 结束后把自己从区域里摘掉。
///
/// 结果只接受一次：`onResult` 被重复调用（连点、Esc 与按钮竞争）时只有
/// 第一次生效。拿到结果后先完成 Future，再请求 builder 里挂载的 [SemiModal]
/// 播完关闭动画，最后由区域卸载本层。
// `StatefulWidget` 约定不可变，但宿主必须持有可变的 State 引用与结果
// Future：`showLayer` 返回的句柄要在弹层挂载后调 `_close`，结果也要跨重建
// 保持同一个 Future。字段只在挂载/卸载时写，语义上仍是「每个宿主一份」。
// ignore: must_be_immutable
class _RegionDialogHost<T extends Object?> extends StatefulWidget {
  _RegionDialogHost({required this.builder, required this.onDone});

  final Widget Function(ValueChanged<T?> onResult) builder;
  final ValueChanged<Widget> onDone;

  final Completer<T?> _completer = Completer<T?>();

  Future<T?> get result => _completer.future;

  void _close() => _state?._finish(null);

  _RegionDialogHostState<T>? _state;

  @override
  State<_RegionDialogHost<T>> createState() => _RegionDialogHostState<T>();
}

/// Coordinates the close animation of [SemiModal]s created inside a
/// [SemiModalRegion.showLayer] builder. The builder's modals render through
/// their own region layers, so the host cannot animate them directly; it asks
/// each registered modal to run its normal animated dismissal and waits for
/// them before removing its own wrapper layer.
class _RegionDialogCloseCoordinator {
  final Map<Object, Future<void> Function()> _closers =
      <Object, Future<void> Function()>{};

  void register(Object owner, Future<void> Function() close) {
    _closers[owner] = close;
  }

  void unregister(Object owner) {
    _closers.remove(owner);
  }

  Future<void> closeAll() async {
    final closers = _closers.values.toList(growable: false);
    _closers.clear();
    if (closers.isEmpty) return;
    await Future.wait([for (final close in closers) close()]);
  }
}

class _RegionDialogCloseScope extends InheritedWidget {
  const _RegionDialogCloseScope({
    required this.coordinator,
    required super.child,
  });

  final _RegionDialogCloseCoordinator coordinator;

  @override
  bool updateShouldNotify(_RegionDialogCloseScope oldWidget) =>
      !identical(coordinator, oldWidget.coordinator);
}

class _RegionDialogHostState<T extends Object?>
    extends State<_RegionDialogHost<T>> {
  final _RegionDialogCloseCoordinator _closeCoordinator =
      _RegionDialogCloseCoordinator();
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    widget._state = this;
  }

  void _finish(T? value) {
    if (!mounted) {
      // 区域已经不在：直接给调用方答复，由宿主的 dispose 收尾。
      if (!widget._completer.isCompleted) widget._completer.complete(null);
      return;
    }
    if (_finishing) return;
    _finishing = true;
    if (!widget._completer.isCompleted) widget._completer.complete(value);
    unawaited(_finishClose());
  }

  Future<void> _finishClose() async {
    await _closeCoordinator.closeAll();
    if (!mounted) return;
    widget.onDone(widget);
  }

  @override
  void dispose() {
    if (!widget._completer.isCompleted) widget._completer.complete(null);
    widget._state = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _RegionDialogCloseScope(
      coordinator: _closeCoordinator,
      child: widget.builder(_finish),
    );
  }
}

/// 上游 `header={null}` / `footer={null}` 的「显式空槽」哨兵（JS props 键存在
/// 即覆盖缺省渲染——Dart `Widget?` 无法区分「未传」与「显式 null」，以此表达）。
/// header 槽：无标题行、body 走直通分支（不进 body-wrapper、无 closer——上游
/// renderBody `hasHeader` quirk）；footer 槽：无 footer 节点（无
/// `semi-modal-footer` 边距包裹）。
class SemiModalEmptySlot extends StatelessWidget {
  const SemiModalEmptySlot({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// 对话框（Semi Modal）。
///
/// 两态 API：
/// * 声明式——`visible` 驱动显隐（上游 `<Modal visible>` 语义：onOk/onCancel
///   只通知，是否关闭由使用方改 `visible`；回调返回 `Future` 时按钮自动
///   loading 至完成）；
/// * 命令式——[SemiModal.confirm]/[info]/[success]/[warning]/[error]
///   （上游 `Modal.confirm()` 一族：内部管理显隐，onOk/onCancel 返回
///   `Future` 时按钮 loading、完成后自动关闭，返回 [SemiModalHandle]）。
///
/// 弹层由 vendored 引擎承载（tag/队列/遮罩/动画）；蒙层点击与 Esc 走
/// [onCancel]（上游 `maskClosable`/`closeOnEsc` 语义）。
class SemiModal extends StatefulWidget {
  const SemiModal({
    super.key,
    this.visible = false,
    this.title,
    this.content,
    this.icon,
    this.header,
    this.footer,
    this.contentPadding,
    this.width,
    this.height,
    this.size = SemiModalSize.small,
    this.centered = false,
    this.mask = true,
    this.maskClosable = true,
    this.maskFixed = false,
    this.closable = true,
    this.closeIcon,
    this.closeOnEsc = true,
    this.hasCancel = true,
    this.okText,
    this.okType = SemiButtonType.primary,
    this.cancelText,
    this.confirmLoading,
    this.cancelLoading,
    this.onOk,
    this.onCancel,
    this.afterClose,
    this.motion = true,
    this.fullScreen = false,
    this.footerFill = false,
    this.draggable = false,
    this.modalRender,
  });

  /// 显隐（声明式）。
  final bool visible;

  /// 标题：String | Widget（null 且无 [header] 时不渲染 header）。
  final Object? title;

  /// 内容：String | Widget（上游 `children`/`content`）。
  final Object? content;

  /// 标题前图标（有 [header] 时无效）。
  ///
  /// 声明式 null → 无图标；命令式 shortcut（confirm/info/success/warning/
  /// error）不传时按 type 自动注入官方默认图标；传 [SemiModalEmptySlot] 表示
  /// 显式关闭默认图标（等价上游 `icon: null`）。
  final Widget? icon;

  /// 自定义 header（整体替换标题行）。
  final Widget? header;

  /// 自定义 footer（整体替换按钮行）。
  final Widget? footer;

  /// 内容盒 padding（缺省 modal.scss `-content` 的
  /// `$spacing-modal_content-paddingY/X` 0/24；UserGuide 的
  /// `.#{$prefix}-modal-content { padding: 0 }` 覆写落点）。
  final EdgeInsets? contentPadding;

  final double? width;
  final double? height;

  /// 上游 `size`（`small` 448 / `medium` 684 / `large` 920 / `full-width`
  /// = `calc(100vw - 64px)`，视口 - 64）。
  final SemiModalSize size;

  /// 垂直居中（`.semi-modal-centered { margin: auto }`）。
  final bool centered;

  /// 蒙层显隐。
  final bool mask;

  /// 蒙层点击触发 [onCancel]（声明式不自关；命令式关闭）。
  final bool maskClosable;

  /// 区域内仍走全窗遮罩（上游 `maskFixed`，modal.scss:218-222
  /// `.semi-modal-fixed`）——[SemiModalRegion] 内默认只遮区域。
  final bool maskFixed;

  /// 右上角关闭按钮（点击触发 [onCancel]）。
  final bool closable;
  final Widget? closeIcon;

  /// Esc 触发 [onCancel]。
  final bool closeOnEsc;

  /// 是否渲染取消按钮。
  final bool hasCancel;

  /// 确定按钮文案（缺省 locale「确定」）。
  final String? okText;

  /// 确定按钮类型（上游 `okType`，`error` 变体缺省 `danger`）。
  final SemiButtonType okType;

  /// 取消按钮文案（缺省 locale「取消」）。
  final String? cancelText;

  /// 确定/取消 loading（null 时按钮 loading 跟随回调返回的 `Future`）。
  final bool? confirmLoading;
  final bool? cancelLoading;

  final FutureOr<void> Function()? onOk;
  final FutureOr<void> Function()? onCancel;

  /// 关闭动画结束后回调（上游 `afterClose`）。
  final VoidCallback? afterClose;

  /// 弹层切换动效（120ms scale 0.7→1 + fade，modal.scss keyframes）。
  final bool motion;

  /// 全屏（radius 0、无描边、铺满）。
  final bool fullScreen;

  /// footer 按钮通栏（`footerFill`，按钮 `block`）。
  final bool footerFill;

  /// 是否可拖拽（Flutter 增强，上游 Semi Modal 无此能力）。
  ///
  /// 开启后 **header 区域** 作为拖拽手柄（body 保持滚动/输入手势不被抢占），
  /// 拖动经 `Transform.translate` 应用偏移并做边界 clamp（留边、不越出可视
  /// 区域）。`fullScreen` 时自动禁用。
  final bool draggable;

  /// 对话框节点包装（上游 `modalRender`）。
  final Widget Function(Widget)? modalRender;

  // -- 命令式（confirm.tsx with* 一族） ------------------------------------

  /// `Modal.confirm`（图标 help-circle，primary 色）。
  static SemiModalHandle confirm({
    BuildContext? context,
    Object? title,
    Object? content,
    Widget? icon,
    String? okText,
    String? cancelText,
    SemiButtonType? okType,
    bool? hasCancel,
    FutureOr<void> Function()? onOk,
    FutureOr<void> Function()? onCancel,
    double? width,
    double? height,
    SemiModalSize? size,
    bool? centered,
    bool? maskClosable,
    bool maskFixed = false,
    bool? closeOnEsc,
    bool fullScreen = false,
    VoidCallback? afterClose,
    bool motion = true,
    bool footerFill = false,
    bool draggable = false,
  }) => _showConfirm(
    SemiModalConfirmType.confirm,
    context,
    title: title,
    content: content,
    icon: icon,
    okText: okText,
    cancelText: cancelText,
    okType: okType,
    hasCancel: hasCancel,
    onOk: onOk,
    onCancel: onCancel,
    width: width,
    height: height,
    size: size,
    centered: centered,
    maskClosable: maskClosable,
    maskFixed: maskFixed,
    closeOnEsc: closeOnEsc,
    fullScreen: fullScreen,
    afterClose: afterClose,
    motion: motion,
    footerFill: footerFill,
    draggable: draggable,
  );

  /// `Modal.info`（图标 info-circle，info 色）。
  static SemiModalHandle info({
    BuildContext? context,
    Object? title,
    Object? content,
    Widget? icon,
    String? okText,
    String? cancelText,
    SemiButtonType? okType,
    bool? hasCancel,
    FutureOr<void> Function()? onOk,
    FutureOr<void> Function()? onCancel,
    double? width,
    double? height,
    SemiModalSize? size,
    bool? centered,
    bool? maskClosable,
    bool maskFixed = false,
    bool? closeOnEsc,
    bool fullScreen = false,
    VoidCallback? afterClose,
    bool motion = true,
    bool footerFill = false,
    bool draggable = false,
  }) => _showConfirm(
    SemiModalConfirmType.info,
    context,
    title: title,
    content: content,
    icon: icon,
    okText: okText,
    cancelText: cancelText,
    okType: okType,
    hasCancel: hasCancel,
    onOk: onOk,
    onCancel: onCancel,
    width: width,
    height: height,
    size: size,
    centered: centered,
    maskClosable: maskClosable,
    maskFixed: maskFixed,
    closeOnEsc: closeOnEsc,
    fullScreen: fullScreen,
    afterClose: afterClose,
    motion: motion,
    footerFill: footerFill,
    draggable: draggable,
  );

  /// `Modal.success`（图标 tick-circle，success 色）。
  static SemiModalHandle success({
    BuildContext? context,
    Object? title,
    Object? content,
    Widget? icon,
    String? okText,
    String? cancelText,
    SemiButtonType? okType,
    bool? hasCancel,
    FutureOr<void> Function()? onOk,
    FutureOr<void> Function()? onCancel,
    double? width,
    double? height,
    SemiModalSize? size,
    bool? centered,
    bool? maskClosable,
    bool maskFixed = false,
    bool? closeOnEsc,
    bool fullScreen = false,
    VoidCallback? afterClose,
    bool motion = true,
    bool footerFill = false,
    bool draggable = false,
  }) => _showConfirm(
    SemiModalConfirmType.success,
    context,
    title: title,
    content: content,
    icon: icon,
    okText: okText,
    cancelText: cancelText,
    okType: okType,
    hasCancel: hasCancel,
    onOk: onOk,
    onCancel: onCancel,
    width: width,
    height: height,
    size: size,
    centered: centered,
    maskClosable: maskClosable,
    maskFixed: maskFixed,
    closeOnEsc: closeOnEsc,
    fullScreen: fullScreen,
    afterClose: afterClose,
    motion: motion,
    footerFill: footerFill,
    draggable: draggable,
  );

  /// `Modal.warning`（图标 alert-triangle，warning 色）。
  static SemiModalHandle warning({
    BuildContext? context,
    Object? title,
    Object? content,
    Widget? icon,
    String? okText,
    String? cancelText,
    SemiButtonType? okType,
    bool? hasCancel,
    FutureOr<void> Function()? onOk,
    FutureOr<void> Function()? onCancel,
    double? width,
    double? height,
    SemiModalSize? size,
    bool? centered,
    bool? maskClosable,
    bool maskFixed = false,
    bool? closeOnEsc,
    bool fullScreen = false,
    VoidCallback? afterClose,
    bool motion = true,
    bool footerFill = false,
    bool draggable = false,
  }) => _showConfirm(
    SemiModalConfirmType.warning,
    context,
    title: title,
    content: content,
    icon: icon,
    okText: okText,
    cancelText: cancelText,
    okType: okType,
    hasCancel: hasCancel,
    onOk: onOk,
    onCancel: onCancel,
    width: width,
    height: height,
    size: size,
    centered: centered,
    maskClosable: maskClosable,
    maskFixed: maskFixed,
    closeOnEsc: closeOnEsc,
    fullScreen: fullScreen,
    afterClose: afterClose,
    motion: motion,
    footerFill: footerFill,
    draggable: draggable,
  );

  /// `Modal.error`（图标 alert-circle，danger 色；`okType` 缺省 `danger`）。
  static SemiModalHandle error({
    BuildContext? context,
    Object? title,
    Object? content,
    Widget? icon,
    String? okText,
    String? cancelText,
    SemiButtonType? okType,
    bool? hasCancel,
    FutureOr<void> Function()? onOk,
    FutureOr<void> Function()? onCancel,
    double? width,
    double? height,
    SemiModalSize? size,
    bool? centered,
    bool? maskClosable,
    bool maskFixed = false,
    bool? closeOnEsc,
    bool fullScreen = false,
    VoidCallback? afterClose,
    bool motion = true,
    bool footerFill = false,
    bool draggable = false,
  }) => _showConfirm(
    SemiModalConfirmType.error,
    context,
    title: title,
    content: content,
    icon: icon,
    okText: okText,
    cancelText: cancelText,
    okType: okType ?? SemiButtonType.danger,
    hasCancel: hasCancel,
    onOk: onOk,
    onCancel: onCancel,
    width: width,
    height: height,
    size: size,
    centered: centered,
    maskClosable: maskClosable,
    maskFixed: maskFixed,
    closeOnEsc: closeOnEsc,
    fullScreen: fullScreen,
    afterClose: afterClose,
    motion: motion,
    footerFill: footerFill,
    draggable: draggable,
  );

  static int _seq = 0;

  static SemiModalHandle _showConfirm(
    SemiModalConfirmType type,
    BuildContext? context, {
    Object? title,
    Object? content,
    Widget? icon,
    String? okText,
    String? cancelText,
    SemiButtonType? okType,
    bool? hasCancel,
    FutureOr<void> Function()? onOk,
    FutureOr<void> Function()? onCancel,
    double? width,
    double? height,
    SemiModalSize? size,
    bool? centered,
    bool? maskClosable,
    bool maskFixed = false,
    bool? closeOnEsc,
    bool fullScreen = false,
    VoidCallback? afterClose,
    required bool motion,
    required bool footerFill,
    required bool draggable,
  }) {
    final tag = 'semi-modal-confirm-${_seq++}';
    final controller = SmartDialogController();
    // host ← → state 循环引用：闭包延迟解引用（事件/帧回调才会触发）。
    late final _ConfirmState state;
    final host = SemiModal._installEntry(
      tag: tag,
      controller: controller,
      // 上游 `getPopupContainer` 非 body → 区域层（maskFixed 强制全窗）。
      region: maskFixed
          ? null
          : (context == null ? null : SemiModalRegion._maybeOf(context)),
      theme: _resolveTheme(context),
      centered: centered ?? false,
      mask: true,
      motion: motion,
      afterClose: afterClose,
      onMask: () => state.handleMask(),
      builder: (dragOffset, visible) => state.build(dragOffset, visible),
    );
    state = _ConfirmState(
      type: type,
      host: host,
      config: _ModalConfig(
        title: title,
        content: content,
        icon: icon,
        okText: okText,
        cancelText: cancelText,
        okType: okType,
        hasCancel: hasCancel,
        onOk: onOk,
        onCancel: onCancel,
        width: width,
        height: height,
        size: size,
        centered: centered,
        maskClosable: maskClosable,
        closeOnEsc: closeOnEsc,
        fullScreen: fullScreen,
        motion: motion,
        footerFill: footerFill,
        draggable: draggable,
      ),
    );
    return SemiModalHandle._(state.destroy, state.update);
  }

  /// 主题解析锚点：命令式 API 可选带 context；缺省亮色 token
  /// （`SemiThemeData.light()` resolve）。
  static SemiResolvedModalThemeData _resolveTheme(BuildContext? context) {
    if (context != null) return SemiModalTheme.resolve(context);
    return const SemiModalThemeData().resolve(const SemiThemeData.light());
  }

  /// 弹层入库（统一入口）：`region` 非空走区域层（只遮 [SemiModalRegion]——
  /// 上游 `getPopupContainer` 非 body 路径），否则引擎全窗。返回承载句柄
  /// （refresh/dismiss）。引擎路动画用 `animationBuilder` 精确消费
  /// `animation_transform_scale-modal_content-open: 0.7` +
  /// `animation_opacity-modal_content-open : 0`（★冒号前空格 quirk）+
  /// 120ms `cubic-bezier(0.215, 0.61, 0.355, 1)`（show 正放 / hide 反放）。
  static _ModalHost _installEntry({
    required String tag,
    required SmartDialogController controller,
    required _SemiModalRegionState? region,
    required SemiResolvedModalThemeData theme,
    required bool centered,
    required bool mask,
    required bool motion,
    required VoidCallback? afterClose,
    required VoidCallback onMask,
    required Widget Function(
      ValueNotifier<Offset> dragOffset,
      ValueListenable<bool> visible,
    )
    builder,
  }) {
    final t = theme;
    if (region == null) {
      // 每次入库一对[可见信号]：隐藏开始即置 false，内容盒里的焦点会话
      // 立刻停用 Esc/焦点，不必等关闭动画结束卸载。
      final visible = ValueNotifier<bool>(true);
      unawaited(() async {
        // 拖拽位移挪到动画/缩放层之外：内容盒拖出原布局盒后，只有最外层的
        // 命中测试不再按内容盒尺寸裁剪（`RenderTransform.hitTest` 自身不做
        // 尺寸判断），按钮等才会跟着位移继续可点。
        final dragOffset = ValueNotifier<Offset>(Offset.zero);
        try {
          await SmartDialog.show<void>(
            tag: tag,
            controller: controller,
            // 遮罩点击只走 onMask（上游 maskClosable → onCancel），关闭权在
            // 调用方/句柄——`clickMaskDismiss` 恒 false。mask: false → 透明蒙层。
            clickMaskDismiss: false,
            onMask: onMask,
            maskColor: mask ? t.colorModalMaskBg : const Color(0x00000000),
            // `margin: auto` / `align-items: flex-start` 居中语义由 alignment
            // 表达；非 centered 距顶 marginY 80（spacingModalMarginY 在内容盒
            // 上消费）。
            alignment: centered ? Alignment.center : Alignment.topCenter,
            useAnimation: motion,
            animationTime: t.animationDurationModalShow,
            closeAnimationTime: t.animationDurationModalHide,
            // 蒙层独立 token（animation.scss mask-show/hide：90ms + 同曲线）。
            maskAnimationTime: t.animationDurationModalMaskShow,
            maskCloseAnimationTime: t.animationDurationModalMaskHide,
            maskAnimationCurve: t.animationFunctionModalMaskShow,
            // 内容 show/hide 按各自 keyframes 正向消费（hide 不是 show 的反放：
            // CSS 隐藏以同一曲线从 opacity 1/scale 1 走到 0/0.7，反放会把曲线
            // 方向也倒过来，表现为先几乎不动、最后突然消失）。
            animationBuilder: motion
                ? (controller, child, param) => _ModalDragTranslate(
                    dragOffset: dragOffset,
                    child: _SemiModalMotion(
                      controller: controller,
                      showCurve: t.animationFunctionModalShow,
                      hideCurve: t.animationFunctionModalHide,
                      showScale:
                          t.animationTransformScaleModalContentOpen.scaleX,
                      showOpacity: t.animationOpacityModalContentOpen,
                      hideScale:
                          t.animationTransformScaleModalContentClose.scaleX,
                      hideOpacity: t.animationOpacityModalContentClose,
                      child: child,
                    ),
                  )
                : null,
            builder: (_) => motion
                ? builder(dragOffset, visible)
                : _ModalDragTranslate(
                    dragOffset: dragOffset,
                    child: builder(dragOffset, visible),
                  ),
          );
        } finally {
          dragOffset.dispose();
        }
        afterClose?.call();
      }());
      return _EngineHost(tag, controller, visible);
    }
    final visible = ValueNotifier<bool>(true);
    final key = GlobalKey<_RegionModalLayerState>();
    late final _RegionModalLayer layer;
    layer = _RegionModalLayer(
      key: key,
      theme: t,
      centered: centered,
      mask: mask,
      motion: motion,
      onMask: onMask,
      builder: (dragOffset) => builder(dragOffset, visible),
    );
    region._insert(layer);
    return _RegionHost(region, layer, key, afterClose, visible);
  }

  @override
  State<SemiModal> createState() => _SemiModalState();
}

/// 弹层承载句柄（全窗引擎 vs 区域层——上游 `getPopupContainer` 双路径）。
abstract class _ModalHost {
  /// 就地刷新内容（update/按钮 loading 态）。
  void refresh();

  /// 关闭（[force] 跳过关闭动画——dispose 语义）。
  Future<void> dismiss({bool force = false});
}

class _EngineHost implements _ModalHost {
  _EngineHost(this._tag, this._controller, this._visible);

  final String _tag;
  final SmartDialogController _controller;
  final ValueNotifier<bool> _visible;

  @override
  void refresh() => _controller.refresh();

  @override
  Future<void> dismiss({bool force = false}) {
    // 上游 7cc5e4c03：visible=false 即 destroy 键盘监听/还焦点，不等离场
    // 动画卸载。先通知内容盒，再交给引擎播关闭动画。
    _visible.value = false;
    return SmartDialog.dismiss<void>(tag: _tag, force: force);
  }
}

class _RegionHost implements _ModalHost {
  _RegionHost(
    this._region,
    this._layer,
    this._key,
    this._afterClose,
    this._visible,
  );

  final _SemiModalRegionState _region;
  final _RegionModalLayer _layer;
  final GlobalKey<_RegionModalLayerState> _key;
  final VoidCallback? _afterClose;
  final ValueNotifier<bool> _visible;
  bool _closed = false;

  @override
  void refresh() =>
      ViewUtils.addSafeUse(() => _key.currentState?._markNeedsContent());

  @override
  Future<void> dismiss({bool force = false}) async {
    if (_closed) return;
    _closed = true;
    _visible.value = false;
    if (!force) {
      // 关闭动画后卸层（层在中途被卸载时落空即出）。
      try {
        await _key.currentState?._animateOut();
      } catch (_) {}
    }
    _region._remove(_layer);
    _afterClose?.call();
  }
}

/// 区域层（modal.scss:210-216 `.semi-modal-popup`：mask/内容只铺容器 + 独立
/// 120ms scale 0.7→1 + fade——同引擎路 animationBuilder）。
class _RegionModalLayer extends StatefulWidget {
  const _RegionModalLayer({
    super.key,
    required this.theme,
    required this.centered,
    required this.mask,
    required this.motion,
    required this.onMask,
    required this.builder,
  });

  final SemiResolvedModalThemeData theme;
  final bool centered;
  final bool mask;
  final bool motion;
  final VoidCallback onMask;
  final Widget Function(ValueNotifier<Offset> dragOffset) builder;

  @override
  State<_RegionModalLayer> createState() => _RegionModalLayerState();
}

class _RegionModalLayerState extends State<_RegionModalLayer>
    with TickerProviderStateMixin {
  /// 拖拽位移：内容盒的 header 手势写入，本层在动画/缩放外平移内容。
  ///
  /// 必须挂在缩放/不透明度的外层：`Transform.translate` 只改写自身的命中
  /// 测试，祖先 RenderBox 仍按「未平移时」的尺寸决定是否继续向下命中；放在
  /// 内容盒内部（Opacity / Transform.scale 之下）时，拖出原布局盒的部分就
  /// 接不到指针事件。
  final ValueNotifier<Offset> _dragOffset = ValueNotifier<Offset>(Offset.zero);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.theme.animationDurationModalShow,
  );
  late final AnimationController _maskController = AnimationController(
    vsync: this,
    duration: widget.theme.animationDurationModalMaskShow,
  );
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    if (widget.motion) {
      // 在 build 中启动会用挂载帧的时间戳计时，下一帧来迟时可能跳过整个入场。
      // 在 post-frame 启动，让两个 ticker 都从第一次 tick 开始计时。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _closing) return;
        unawaited(_controller.forward());
        unawaited(_maskController.forward());
      });
    } else {
      _controller.value = 1;
      _maskController.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _maskController.dispose();
    _dragOffset.dispose();
    super.dispose();
  }

  void _markNeedsContent() {
    if (mounted) setState(() {});
  }

  Future<void> _animateOut() async {
    if (!widget.motion || !mounted) return;
    _closing = true;
    // 蒙层与内容各自消费 hide 时长 token（同时反放；层在内容结束后卸载）。
    _maskController.duration = widget.theme.animationDurationModalMaskHide;
    _controller.duration = widget.theme.animationDurationModalHide;
    unawaited(_maskController.reverse());
    try {
      await _controller.reverse().orCancel;
    } catch (_) {
      // TickerCanceled——反放中途被卸载。
    }
  }

  Widget _buildMask() {
    return GestureDetector(
      key: const ValueKey('semi-modal-region-mask'),
      behavior: HitTestBehavior.opaque,
      onTap: widget.onMask,
      child: ColoredBox(
        color: widget.mask
            ? widget.theme.colorModalMaskBg
            : const Color(0x00000000),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    Widget content = widget.builder(_dragOffset);
    if (widget.motion) {
      content = _SemiModalMotion(
        controller: _controller,
        showCurve: t.animationFunctionModalShow,
        hideCurve: t.animationFunctionModalHide,
        showScale: t.animationTransformScaleModalContentOpen.scaleX,
        showOpacity: t.animationOpacityModalContentOpen,
        hideScale: t.animationTransformScaleModalContentClose.scaleX,
        hideOpacity: t.animationOpacityModalContentClose,
        child: content,
      );
    }
    content = _ModalDragTranslate(dragOffset: _dragOffset, child: content);
    Widget mask = Positioned.fill(child: _buildMask());
    if (widget.motion) {
      mask = Positioned.fill(
        child: AnimatedBuilder(
          animation: _maskController,
          builder: (context, child) {
            final value = _maskController.value.clamp(0.0, 1.0);
            final reverse = _maskController.status == AnimationStatus.reverse;
            final progress = reverse
                ? t.animationFunctionModalMaskHide.transform(1.0 - value)
                : t.animationFunctionModalMaskShow.transform(value);
            final opacity = reverse
                ? 1.0 - (1.0 - t.animationOpacityModalMaskClose) * progress
                : t.animationOpacityModalMaskOpen +
                      (1.0 - t.animationOpacityModalMaskOpen) * progress;
            return Opacity(opacity: opacity.clamp(0.0, 1.0), child: child);
          },
          child: _buildMask(),
        ),
      );
    }
    return Stack(
      children: [
        // 蒙层（mask: false → 透明仍占位接点击，同引擎 `clickMaskDismiss: false`
        // 的 onMask 语义）；90ms 独立 fade（animation.scss mask keyframes）。
        mask,
        Positioned.fill(
          child: Align(
            alignment: widget.centered ? Alignment.center : Alignment.topCenter,
            child: content,
          ),
        ),
      ],
    );
  }
}

/// 拖拽平移：监听位移并包一层 `Transform.translate`。
///
/// 必须放在内容盒的缩放/淡入动效之外、对齐层之内——`RenderTransform`
/// 的命中测试不按自身尺寸裁剪，子树的命中会跟着平移走；若放在按内容盒
/// 尺寸约束的祖先（Opacity / Transform.scale）之下，拖出原布局盒的部分
/// 会因祖先 `size.contains` 失败而接不到指针事件（按钮点击/悬停全部失效）。
class _ModalDragTranslate extends StatelessWidget {
  const _ModalDragTranslate({required this.dragOffset, required this.child});

  final ValueListenable<Offset> dragOffset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Offset>(
      valueListenable: dragOffset,
      child: child,
      builder: (context, offset, child) =>
          Transform.translate(offset: offset, child: child),
    );
  }
}

/// Semi Modal 内容动效（CSS keyframes 正/反向语义，非“反放同一条曲线”）。
///
/// * show：progress = curveShow(value)，scale/opacity 从 open 初值走到 1；
/// * hide：progress = curveHide(1 − value)，从 1 正向走到 close 终值（对应
///   `-content-keyframe-hide`），而不是把 show 曲线倒放。
class _SemiModalMotion extends StatelessWidget {
  const _SemiModalMotion({
    required this.controller,
    required this.showCurve,
    required this.hideCurve,
    required this.showScale,
    required this.showOpacity,
    required this.hideScale,
    required this.hideOpacity,
    required this.child,
  });

  final AnimationController controller;
  final Curve showCurve;
  final Curve hideCurve;
  final double showScale;
  final double showOpacity;
  final double hideScale;
  final double hideOpacity;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, child) {
        final value = controller.value.clamp(0.0, 1.0);
        final reverse = controller.status == AnimationStatus.reverse;
        final progress = reverse
            ? hideCurve.transform(1.0 - value)
            : showCurve.transform(value);
        final scale = reverse
            ? 1.0 - (1.0 - hideScale) * progress
            : showScale + (1.0 - showScale) * progress;
        final opacity = reverse
            ? 1.0 - (1.0 - hideOpacity) * progress
            : showOpacity + (1.0 - showOpacity) * progress;
        return Opacity(
          key: const ValueKey('semi-modal-content-opacity'),
          opacity: opacity.clamp(0.0, 1.0),
          child: Transform.scale(
            key: const ValueKey('semi-modal-content-scale'),
            scale: scale,
            child: child,
          ),
        );
      },
    );
  }
}

class _SemiModalState extends State<SemiModal> {
  static int _seq = 0;
  late final String _tag = 'semi-modal-${_seq++}';
  final SmartDialogController _controller = SmartDialogController();
  _ModalHost? _host;
  bool _open = false;
  bool _okPending = false;
  bool _cancelPending = false;
  bool _closingAfterResult = false;
  _RegionDialogCloseCoordinator? _resultCloseCoordinator;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // initState 里不能 dependOnInheritedWidget（主题解析）——首同步放这里。
    _sync();
    _bindResultCloseScope();
  }

  /// Registers this modal with an enclosing `showLayer` host so that the host
  /// can wait for this modal's close animation before removing its wrapper.
  void _bindResultCloseScope() {
    final coordinator = context
        .dependOnInheritedWidgetOfExactType<_RegionDialogCloseScope>()
        ?.coordinator;
    if (identical(coordinator, _resultCloseCoordinator)) return;
    _resultCloseCoordinator?.unregister(this);
    _resultCloseCoordinator = coordinator;
    coordinator?.register(this, _dismissAfterResult);
  }

  @override
  void didUpdateWidget(SemiModal oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
    if (_open) _host?.refresh();
  }

  void _sync() {
    // 引擎 show/dismiss 走 post-frame（build 相位 dismiss 会 markNeedsBuild
    // during build，触发生命周期竞态）。
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncNow());
  }

  void _syncNow() {
    if (!mounted || _closingAfterResult) return;
    if (widget.visible && !_open) {
      _open = true;
      _host = SemiModal._installEntry(
        tag: _tag,
        controller: _controller,
        // 上游 `getPopupContainer` 非 body → 区域层（maskFixed 强制全窗）。
        region: widget.maskFixed ? null : SemiModalRegion._maybeOf(context),
        theme: SemiModalTheme.resolve(context),
        centered: widget.centered,
        mask: widget.mask,
        motion: widget.motion,
        afterClose: widget.afterClose,
        onMask: () {
          if (widget.maskClosable) _notify(widget.onCancel, ok: false);
        },
        builder: _buildContent,
      );
    } else if (!widget.visible && _open) {
      _open = false;
      unawaited(_host?.dismiss());
      _host = null;
    }
  }

  Future<void> _dismissAfterResult() async {
    if (!_open) return;
    _closingAfterResult = true;
    _open = false;
    final host = _host;
    _host = null;
    await host?.dismiss();
  }

  /// 声明式：只通知（上游 handleOk/handleCancel + promise 时按钮 loading），
  /// 关闭权在使用方（改 `visible`）。
  Future<void> _notify(
    FutureOr<void> Function()? callback, {
    required bool ok,
  }) async {
    final result = callback?.call();
    if (result is Future<void>) {
      setState(() => ok ? _okPending = true : _cancelPending = true);
      _host?.refresh();
      try {
        await result;
      } catch (_) {}
      if (!mounted) return;
      setState(() => ok ? _okPending = false : _cancelPending = false);
      _host?.refresh();
    }
  }

  @override
  void dispose() {
    _resultCloseCoordinator?.unregister(this);
    _resultCloseCoordinator = null;
    if (_open) {
      _open = false;
      unawaited(_host?.dismiss(force: true));
      _host = null;
    }
    super.dispose();
  }

  Widget _buildContent(
    ValueNotifier<Offset> dragOffset,
    ValueListenable<bool> visible,
  ) {
    final content = _ModalContent(
      config: _ModalConfig.fromWidget(widget),
      onClose: () {
        if (widget.closable) _notify(widget.onCancel, ok: false);
      },
      onOk: widget.onOk == null ? null : () => _notify(widget.onOk, ok: true),
      onCancel: () => _notify(widget.onCancel, ok: false),
      confirmLoading: widget.confirmLoading ?? _okPending,
      cancelLoading: widget.cancelLoading ?? _cancelPending,
      dragOffset: dragOffset,
      visible: visible,
    );
    final wrapped = widget.modalRender?.call(content) ?? content;
    return wrapped;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// 命令式 confirm 族的内部状态（ConfirmModal.tsx 的可见性/loading 语义）。
class _ConfirmState {
  _ConfirmState({required this.type, required this.host, required this.config});

  final SemiModalConfirmType type;
  final _ModalHost host;
  _ModalConfig config;
  bool confirmPending = false;
  bool cancelPending = false;

  void handleMask() {
    if (config.maskClosable ?? true) unawaited(handleCancel());
  }

  void destroy() {
    unawaited(host.dismiss());
  }

  void update(_ModalConfig Function(_ModalConfig) merge) {
    config = merge(config);
    host.refresh();
  }

  Future<void> handleOk() async {
    final result = config.onOk?.call();
    if (result is Future<void>) {
      confirmPending = true;
      host.refresh();
      try {
        await result;
      } catch (_) {
        confirmPending = false;
        host.refresh();
        return;
      }
      confirmPending = false;
    }
    await host.dismiss();
  }

  Future<void> handleCancel() async {
    final result = config.onCancel?.call();
    if (result is Future<void>) {
      cancelPending = true;
      host.refresh();
      try {
        await result;
      } catch (_) {
        cancelPending = false;
        host.refresh();
        return;
      }
      cancelPending = false;
    }
    await host.dismiss();
  }

  Widget build(
    ValueNotifier<Offset> dragOffset,
    ValueListenable<bool> visible,
  ) => _ModalContent(
    config: config,
    type: type,
    onClose: handleCancel,
    onOk: handleOk,
    onCancel: handleCancel,
    confirmLoading: confirmPending,
    cancelLoading: cancelPending,
    dragOffset: dragOffset,
    visible: visible,
  );
}

/// 声明式/命令式共享的配置快照（上游 ModalReactProps 子集）。
class _ModalConfig {
  const _ModalConfig({
    this.title,
    this.content,
    this.icon,
    this.header,
    this.footer,
    this.contentPadding,
    this.okText,
    this.cancelText,
    this.okType,
    this.hasCancel,
    this.onOk,
    this.onCancel,
    this.width,
    this.height,
    this.size,
    this.centered,
    this.maskClosable,
    this.closeOnEsc,
    this.closable = true,
    this.fullScreen = false,
    this.motion = true,
    this.footerFill = false,
    this.draggable = false,
  });

  factory _ModalConfig.fromWidget(SemiModal w) => _ModalConfig(
    title: w.title,
    content: w.content,
    icon: w.icon,
    header: w.header,
    footer: w.footer,
    contentPadding: w.contentPadding,
    okText: w.okText,
    cancelText: w.cancelText,
    okType: w.okType,
    hasCancel: w.hasCancel,
    onOk: w.onOk,
    onCancel: w.onCancel,
    width: w.width,
    height: w.height,
    size: w.size,
    centered: w.centered,
    maskClosable: w.maskClosable,
    closeOnEsc: w.closeOnEsc,
    closable: w.closable,
    fullScreen: w.fullScreen,
    motion: w.motion,
    footerFill: w.footerFill,
    draggable: w.draggable,
  );

  final Object? title;
  final Object? content;
  final Widget? icon;
  final Widget? header;
  final Widget? footer;
  final EdgeInsets? contentPadding;
  final String? okText;
  final String? cancelText;
  final SemiButtonType? okType;
  final bool? hasCancel;
  final FutureOr<void> Function()? onOk;
  final FutureOr<void> Function()? onCancel;
  final double? width;
  final double? height;
  final SemiModalSize? size;
  final bool? centered;
  final bool? maskClosable;
  final bool? closeOnEsc;
  final bool closable;
  final bool fullScreen;
  final bool motion;
  final bool footerFill;
  final bool draggable;

  _ModalConfig copyWith({
    Object? title,
    Object? content,
    Widget? icon,
    Widget? header,
    Widget? footer,
    EdgeInsets? contentPadding,
    String? okText,
    String? cancelText,
    SemiButtonType? okType,
    bool? hasCancel,
    FutureOr<void> Function()? onOk,
    FutureOr<void> Function()? onCancel,
    double? width,
    double? height,
    SemiModalSize? size,
    bool? centered,
    bool? maskClosable,
    bool? closeOnEsc,
    bool? closable,
    bool? fullScreen,
    bool? draggable,
  }) => _ModalConfig(
    title: title ?? this.title,
    content: content ?? this.content,
    icon: icon ?? this.icon,
    header: header ?? this.header,
    footer: footer ?? this.footer,
    contentPadding: contentPadding ?? this.contentPadding,
    okText: okText ?? this.okText,
    cancelText: cancelText ?? this.cancelText,
    okType: okType ?? this.okType,
    hasCancel: hasCancel ?? this.hasCancel,
    onOk: onOk ?? this.onOk,
    onCancel: onCancel ?? this.onCancel,
    width: width ?? this.width,
    height: height ?? this.height,
    size: size ?? this.size,
    centered: centered ?? this.centered,
    maskClosable: maskClosable ?? this.maskClosable,
    closeOnEsc: closeOnEsc ?? this.closeOnEsc,
    closable: closable ?? this.closable,
    fullScreen: fullScreen ?? this.fullScreen,
    motion: motion,
    footerFill: footerFill,
    draggable: draggable ?? this.draggable,
  );
}

/// 对话框内容盒（modal.scss `.semi-modal-content` 及其 header/body/footer）。
class _ModalContent extends StatefulWidget {
  const _ModalContent({
    required this.config,
    required this.onClose,
    required this.onOk,
    required this.onCancel,
    required this.dragOffset,
    this.type,
    required this.confirmLoading,
    required this.cancelLoading,
    required this.visible,
  });

  final _ModalConfig config;
  final VoidCallback onClose;
  final FutureOr<void> Function()? onOk;
  final FutureOr<void> Function()? onCancel;

  /// 拖拽位移：头部手势写入，承载层在缩放动画外读取并平移内容盒。
  final ValueNotifier<Offset> dragOffset;
  final SemiModalConfirmType? type;
  final bool confirmLoading;
  final bool cancelLoading;

  /// `visible` 的 Flutter 形态：内容盒随离场动画仍挂载时，焦点会话据此
  /// 立即停用 Esc 并归还焦点（上游 ModalContent 的 `visible` prop）。
  final ValueListenable<bool> visible;

  @override
  State<_ModalContent> createState() => _ModalContentState();
}

class _ModalContentState extends State<_ModalContent> {
  /// 拖拽位移（[SemiModal.draggable] 打开时 header 手势累加，
  /// 由承载层经 [dragOffset] 在动画外做 `Transform.translate`）。
  ///
  /// 手势起点时缓存内容盒的「自然」（未平移）左上角与尺寸，之后用指针对
  /// 位置相对起点的总位移直接求值（绝对定位 + clamp），不再每帧
  /// `localToGlobal()` 回读上一帧渲染结果累加——那会把上一帧尚未提交的
  /// 位移/夹取误差带进下一帧，抵边时出现"粘住/滞后"的不跟手感。
  Offset _dragOffset = Offset.zero;

  Offset? _dragStartOffset;
  Offset? _dragOriginTopLeft;
  Size? _dragBoxSize;

  /// 起手瞬间的累计平移量。`_dragOriginTopLeft` 记录起手时的**屏幕**左上角
  /// （含平移），`_handleDragUpdate` 求出的 `Offset(left, top) - origin` 是相对
  /// 起手屏幕位置的偏移；再加回 `_dragBaseOffset` 才是相对自然位置的绝对平移。
  /// 夹取作用于「屏幕位置」（`desired = origin + 指针位移`），因此边界不会随
  /// 已有平移量漂移（此前把 `origin` 剥成自然位置、又把 `_dragBaseOffset` 叠在
  /// `next` 上，导致夹取后的绝对位置被平移两次，越拖越远）。
  Offset _dragBaseOffset = Offset.zero;

  /// 写入位移：视觉平移由承载层监听 [dragOffset] 完成，
  /// 本 State 只在手势计算里保留一份当前值。
  void _updateDragOffset(Offset next) {
    if (next == _dragOffset) return;
    _dragOffset = next;
    widget.dragOffset.value = next;
  }

  // Upstream `ModalFoundation` wraps footer callbacks in a 100ms
  // `debounce(..., { leading: true, trailing: false })` and cancels the
  // pending call when the *target* changes (`modalFoundation.ts:71-110`).
  // Flutter button presses are discrete taps, so the port mirrors the
  // observable contract: a re-press on the same action target inside 100ms is
  // swallowed, while pressing the other action first cancels that pending
  // timer (its leading call already fired, so nothing is lost).
  static const Duration _actionDebounce = Duration(milliseconds: 100);
  String? _lastActionTarget;
  Timer? _actionTimer;

  void _runDebounced(String target, VoidCallback action) {
    final sameTarget = target == _lastActionTarget;
    if (!sameTarget) {
      _actionTimer?.cancel();
      _actionTimer = null;
    }
    _lastActionTarget = target;
    if (sameTarget && _actionTimer != null) {
      // Leading edge already fired for this target and the window is open.
      return;
    }
    action();
    _actionTimer = Timer(_actionDebounce, () {
      _actionTimer = null;
      _lastActionTarget = null;
    });
  }

  @override
  void dispose() {
    _actionTimer?.cancel();
    super.dispose();
  }

  /// 内容盒锚点（clamp 量取尺寸/位置用；不改变渲染节点——`ValueKey` 仍在其
  /// 子 Container 上供测试查找）。`findRenderObject()` 落到该 Container。
  final GlobalKey _boxKey = GlobalKey();

  static const double _dragMargin = 8;

  bool get _draggable => widget.config.draggable && !widget.config.fullScreen;

  static bool _isBodyWrapper(_ModalConfig config, Widget? header) =>
      config.header == null && header == null;

  static Widget _slot(Object? value) => switch (value) {
    null => const SizedBox.shrink(),
    final Widget w => w,
    _ => Text(value.toString()),
  };

  /// 拖拽可用边界：区域模式 = [SemiModalRegion] 区域（`getPopupContainer`
  /// scope 的 Flutter 形态）；否则 = 全窗。clamp 让内容盒始终留边可见。
  Rect _dragBounds(BuildContext context) {
    final region = SemiModalRegion._maybeOf(context);
    if (region != null) {
      final rb = region.context.findRenderObject();
      if (rb is RenderBox && rb.hasSize) {
        return rb.localToGlobal(Offset.zero) & rb.size;
      }
    }
    return Offset.zero & MediaQuery.sizeOf(context);
  }

  void _handleDragStart(DragStartDetails details) {
    _dragStartOffset = details.globalPosition;
    _dragBaseOffset = _dragOffset;
    final box = _boxKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      // 起手时的屏幕左上角（含当前平移）——夹取直接作用于屏幕坐标，
      // 边界不随已有平移量漂移。
      _dragOriginTopLeft = box.localToGlobal(Offset.zero);
      _dragBoxSize = box.size;
    } else {
      _dragOriginTopLeft = null;
      _dragBoxSize = null;
    }
  }

  void _resetDrag() {
    _dragStartOffset = null;
    _dragOriginTopLeft = null;
    _dragBoxSize = null;
    _dragBaseOffset = Offset.zero;
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    final start = _dragStartOffset;
    final origin = _dragOriginTopLeft;
    final size = _dragBoxSize;
    if (start == null || origin == null || size == null || !mounted) {
      final box = _boxKey.currentContext?.findRenderObject();
      if (start == null || box is! RenderBox || !box.hasSize) {
        _updateDragOffset(_dragOffset + details.delta);
        return;
      }
      _dragOriginTopLeft = box.localToGlobal(Offset.zero);
      _dragBoxSize = box.size;
      return;
    }
    // 以「起手时的屏幕位置 + 指针总位移」求目标屏幕左上角（绝对、无累积）。
    final desired = origin + (details.globalPosition - start);
    double left = desired.dx;
    double top = desired.dy;
    // 夹取后指针越过边界的「溢出量」必须丢弃：否则指针在墙外继续外推时
    // 目标位置一直停在极限，反向拖动要先抵消掉这段溢出才跟手，表现为抵边
    // 后「粘住/滞后」。做法是把 `_dragStartOffset` 沿被夹取的轴回补溢出量，
    // 让后续帧的指针位移从墙面重新起算。
    Offset startAdjust = Offset.zero;
    final bounds = _dragBounds(context);
    // 夹取区间：内容盒放得下时「四边留 8px」；内容盒比可用区域还大时退到
    // 「至少留一条 8px 可见」——该区间恒非空（minLeft ≤ maxLeft），不会
    // 来回抖（抖动只发生在 min > max 的退化 clamp 上）。此前大盒轴直接
    // 不夹取，长内容弹层会被整个拖出屏幕且再也拖不回来。
    double minLeft, maxLeft;
    if (bounds.width >= size.width + _dragMargin * 2) {
      minLeft = bounds.left + _dragMargin;
      maxLeft = bounds.right - size.width - _dragMargin;
    } else {
      minLeft = bounds.left - size.width + _dragMargin;
      maxLeft = bounds.right - _dragMargin;
    }
    final clampedLeft = left.clamp(minLeft, maxLeft).toDouble();
    startAdjust += Offset(left - clampedLeft, 0);
    left = clampedLeft;
    double minTop, maxTop;
    if (bounds.height >= size.height + _dragMargin * 2) {
      minTop = bounds.top + _dragMargin;
      maxTop = bounds.bottom - size.height - _dragMargin;
    } else {
      minTop = bounds.top - size.height + _dragMargin;
      maxTop = bounds.bottom - _dragMargin;
    }
    final clampedTop = top.clamp(minTop, maxTop).toDouble();
    startAdjust += Offset(0, top - clampedTop);
    top = clampedTop;
    if (startAdjust != Offset.zero) {
      _dragStartOffset = start + startAdjust;
    }
    // `Offset(left, top) - origin` 是相对「起手屏幕位置」的偏移；加回起手时的
    // 累计平移量 `_dragBaseOffset` 得到相对自然位置的绝对平移。夹取作用于屏幕
    // 位置（`desired`），故边界恒定、不随已有平移量漂移。
    final next = Offset(left, top) - origin + _dragBaseOffset;
    _updateDragOffset(next);
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final onClose = widget.onClose;
    final t = SemiModalTheme.resolve(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final isConfirm = widget.type != null;
    // `@include font-size-regular`（modal.scss 根字号 14）；标题实际走
    // Typography.Title heading 5（font-modal_header-* 被 Title 类覆盖——
    // CSS specificity quirk 照抄，两 token 注释引用）。
    // 命令式 shortcut（confirm/info/success/warning/error）不传 icon 时按 type
    // 注入官方默认图标（confirm.tsx `with*` 的 icon 缺省）：
    // confirm→help-circle/primary、info→info-circle/info、success→tick-circle/
    // success、warning→alert-triangle/warning、error→alert-circle/danger，尺寸
    // extra-large（24）。传 `SemiModalEmptySlot()` 表示显式无图标（等价上游
    // `icon: null`——Dart 的 `Widget?` 无法区分“未传”与“显式 null”）。
    final icon = switch (config.icon) {
      SemiModalEmptySlot() => null,
      final Widget customIcon => customIcon,
      _ => widget.type == null ? null : _typedConfirmIcon(t, widget.type!),
    };
    final iconSlot = icon == null
        ? null
        : Padding(
            // `.semi-modal-icon-wrapper { width: 24px; margin-right: 12px }`
            // （confirm 用 `-confirm_icon_wrapper`）——margin 在槽外；槽宽合计
            // 36，与 body `margin-left: 36` 对齐。
            padding: EdgeInsetsDirectional.only(
              end: isConfirm
                  ? t.spacingModalConfirmIconWrapperMarginRight
                  : t.spacingModalIconWrapperMarginRight,
            ),
            child: SizedBox(
              // `width: $width-icon-extra-large`（图标槽 24）。
              width: 24,
              child: icon,
            ),
          );
    // `closable: false` 时不渲染关闭按钮（上游 `closable` 语义；此前只拦了 Esc）。
    final Widget? closer = config.closable
        ? SemiButton(
            null,
            icon: const SemiIcon(SemiIcons.close),
            type: SemiButtonType.tertiary,
            variant: SemiButtonVariant.borderless,
            size: SemiButtonSize.small,
            semanticsLabel: SemiLocalizations.of(context).close,
            onPressed: onClose,
          )
        : null;

    final hasHeader = config.title != null || isConfirm;
    final Widget? header = hasHeader
        ? Container(
            // `margin: $spacing-modal_header-marginY`（confirm 走
            // `$spacing-modal_confirm_header-marginBottom`）。
            margin: EdgeInsetsDirectional.only(
              top: t.spacingModalHeaderMarginY,
              bottom: isConfirm
                  // confirm 仅覆写 `margin-bottom`（顶部 24 保持）。
                  ? t.spacingModalConfirmHeaderMarginBottom
                  : t.spacingModalHeaderMarginY,
              start: t.spacingModalHeaderMarginX,
              end: t.spacingModalHeaderMarginX,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ?iconSlot,
                Expanded(
                  // 上游 `Typography.Title heading 5`（String 走 SemiTitle；
                  // Widget 原样）。
                  child: switch (config.title) {
                    final Widget w => w,
                    _ => SemiTitle(config.title?.toString() ?? '', heading: 5),
                  },
                ),
                ?closer,
              ],
            ),
          )
        : null;

    final body = Padding(
      // `.semi-modal-withIcon { margin-left: 36px }`。
      padding: EdgeInsetsDirectional.only(
        start: icon != null ? t.spacingModalContentWithiconMarginLeft : 0,
      ),
      child: _slot(config.content),
    );
    final footer = _buildFooter(context, t, rtl);
    // 自定义 header 整体替换标题行（上游 `'header' in props` 分支）；
    // [SemiModalEmptySlot] = `header={null}` 显式空（无 header 行、body 直通、
    // 无 closer——上游 renderBody `hasHeader` quirk）。
    final Widget? headerAreaBase = switch (config.header) {
      SemiModalEmptySlot() => null,
      final Widget customHeader => Padding(
        padding: EdgeInsetsDirectional.only(
          top: t.spacingModalHeaderMarginY,
          bottom: t.spacingModalHeaderMarginY,
        ),
        child: customHeader,
      ),
      _ => header,
    };
    // 拖拽手柄：仅 header 区域（body 保持滚动/输入手势不被抢占）。
    Widget? headerArea = headerAreaBase;
    if (_draggable && headerArea != null) {
      headerArea = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: _handleDragStart,
        onPanUpdate: _handleDragUpdate,
        onPanEnd: (_) => _resetDrag(),
        onPanCancel: _resetDrag,
        // 手势在手势竞技场里胜出后立刻接管，不等 kTouchSlop 之外的二次确认。
        dragStartBehavior: DragStartBehavior.down,
        child: headerArea,
      );
    }

    // `-content` 是 Container：Flutter 会把 decoration 的边框宽计入子节点
    // padding（container.dart `_paddingIncludingDecoration`），SemiInsetShadow
    // 的本盒因此已是 padding-box（border-box 去掉 1px 边框）。画师不能再按
    // borderWidth 二次内缩，圆角取 padding-box 圆角（外圆角 − 边框宽）；
    // 否则暗色 shadow-elevated 的 inset 高光与显式边框之间会露出 1px 底色，
    // 看起来像两条分离的 border（亮色 shadow-elevated 无 inset 层，不复现）。
    final radiusModalContent = config.fullScreen
        ? t.radiusModalContentFullscreen
        : t.radiusModalContent;
    final widthModalContentBorder = config.fullScreen
        ? 0.0
        : t.widthModalContentBorder;
    final radiusModalContentInset = math.max(
      0.0,
      radiusModalContent - widthModalContentBorder,
    );

    final boxContainer = Container(
      key: const ValueKey('semi-modal-box'),
      // 上游 `isFullScreen` 最后覆写 `width/height: 100%`（优先于 width/
      // height props）——铺满视口。
      width: config.fullScreen
          ? MediaQuery.sizeOf(context).width
          : (config.width ?? _sizeWidth(t, context)),
      height: config.fullScreen
          ? MediaQuery.sizeOf(context).height
          : config.height,
      decoration: BoxDecoration(
        color: t.colorModalBg,
        // `-content-fullScreen { border: none }`（占位的 1px 透明边也会
        // 把内容挤偏 1px——全屏直接不描边）。
        border: config.fullScreen
            ? null
            : Border.all(
                color: t.colorModalContentBorder,
                width: widthModalContentBorder,
              ),
        borderRadius: BorderRadius.circular(radiusModalContent),
        // inset 层走 SemiInsetShadow 画师（见差异清单）。
        boxShadow: t.shadowModalContent.toDropBoxShadows(),
      ),
      clipBehavior: Clip.antiAlias,
      child: SemiInsetShadow(
        shadows: t.shadowModalContent,
        // Container 已内缩到 padding-box——环贴本盒边缘（不再 deflate），
        // 圆角同步收窄。
        borderRadius: BorderRadius.circular(radiusModalContentInset),
        borderWidth: 0,
        child: Padding(
          padding:
              config.contentPadding ??
              EdgeInsets.symmetric(
                vertical: t.spacingModalContentPaddingY,
                horizontal: t.spacingModalContentPaddingX,
              ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?headerArea,
              if (_isBodyWrapper(config, header))
                // 无 header 时 body-wrapper：icon + body + closer 行。
                Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: t.spacingModalBodyWrapperMarginY,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ?iconSlot,
                      Expanded(child: _slot(config.content)),
                      ?closer,
                    ],
                  ),
                )
              else if (config.fullScreen || config.height != null)
                // `-body { flex: 1 1 auto }`：定高容器（`-content-fullScreen
                // { height: 100% }` / `-content-height-set`）里 body 吃满余量，
                // footer 被推到容器底部（`marginY` 24 距底）。
                Expanded(child: body)
              else
                body,
              ?footer,
            ],
          ),
        ),
      ),
    );

    final box = KeyedSubtree(key: _boxKey, child: boxContainer);

    // 非 centered：距容器顶 marginY 80（`margin: 80px auto`）。
    final Widget placed;
    if (config.fullScreen) {
      // `-content-fullScreen { margin: unset; top:
      // $spacing-modal_content_fullscreen-top }`（0）。
      placed = Padding(
        padding: EdgeInsetsDirectional.only(
          top: t.spacingModalContentFullscreenTop,
        ),
        child: box,
      );
    } else if (config.centered == true) {
      placed = box;
    } else {
      // 非 centered：距容器顶 marginY 80（`margin: 80px auto`）。
      placed = Padding(
        padding: EdgeInsetsDirectional.only(top: t.spacingModalMarginY),
        child: box,
      );
    }
    // 上游 `role="dialog" aria-modal="true"` → Semantics container 语义。
    //
    // 焦点会话自己知道「当前是不是最上层」：非最上层时它在内部同时关掉
    // 焦点与语义，被盖住的对话框不再是「第二个模态」，键盘（Tab/Esc/Enter）
    // 与读屏都只会落在最上层。
    // region 层画在 home route 内容里；engine 层画在根 Navigator 的 overlay 上，
    // 后者永远更高。把承载路径折成一个 z-rank，跨栈混用时焦点也能对上视觉顺序。
    final zRank = SemiModalRegion._maybeOf(context) == null ? 1 : 0;
    return _ModalFocusSession(
      zRank: zRank,
      closeOnEsc: config.closeOnEsc == true,
      onEscape: onClose,
      visible: widget.visible,
      child: Semantics(container: true, child: placed),
    );
  }

  /// shortcut 默认图标（ConfirmModal.tsx：SemiIcon clone `size: extra-large` +
  /// `semi-modal-{type}-icon` 配色类）。
  Widget _typedConfirmIcon(
    SemiResolvedModalThemeData t,
    SemiModalConfirmType type,
  ) => switch (type) {
    SemiModalConfirmType.confirm => SemiIcon(
      SemiIcons.helpCircle,
      size: SemiIconSize.extraLarge,
      color: t.colorModalPrimaryIcon,
    ),
    SemiModalConfirmType.info => SemiIcon(
      SemiIcons.infoCircle,
      size: SemiIconSize.extraLarge,
      color: t.colorModalInfoIcon,
    ),
    SemiModalConfirmType.success => SemiIcon(
      SemiIcons.tickCircle,
      size: SemiIconSize.extraLarge,
      color: t.colorModalSuccessIcon,
    ),
    SemiModalConfirmType.warning => SemiIcon(
      SemiIcons.alertTriangle,
      size: SemiIconSize.extraLarge,
      color: t.colorModalWarningIcon,
    ),
    SemiModalConfirmType.error => SemiIcon(
      SemiIcons.alertCircle,
      size: SemiIconSize.extraLarge,
      color: t.colorModalDangerIcon,
    ),
  };

  double? _sizeWidth(SemiResolvedModalThemeData t, BuildContext context) {
    final size = widget.config.size ?? SemiModalSize.small;
    return switch (size) {
      SemiModalSize.small => t.widthModalSmall,
      SemiModalSize.medium => t.widthModalMedium,
      SemiModalSize.large => t.widthModalLarge,
      // `calc(100vw - 64px)`：视口宽 - 64。
      SemiModalSize.fullWidth => MediaQuery.sizeOf(context).width - 64,
    };
  }

  Widget? _buildFooter(
    BuildContext context,
    SemiResolvedModalThemeData t,
    bool rtl,
  ) {
    final config = widget.config;
    // [SemiModalEmptySlot] = `footer={null}` 显式空（无 footer 节点——上游
    // `'footer' in props ? footer : renderFooter()` 覆盖缺省按钮行）。
    final strings = SemiLocalizations.of(context);
    if (config.footer is SemiModalEmptySlot) return null;
    if (config.footer case final Widget customFooter) {
      return Container(
        margin: EdgeInsetsDirectional.only(
          top: t.spacingModalFooterMarginY,
          bottom: t.spacingModalFooterMarginY,
          start: t.spacingModalFooterMarginX,
          end: t.spacingModalFooterMarginX,
        ),
        child: customFooter,
      );
    }
    final okType = config.okType ?? SemiButtonType.primary;
    final showCancel = config.hasCancel ?? true;
    // 上游默认 footer：ok 恒渲染（onOk 缺省 noop）+ cancel 按 hasCancel。
    final buttons = <Widget>[
      if (showCancel)
        SemiButton(
          config.cancelText ?? strings.cancel,
          type: SemiButtonType.tertiary,
          loading: widget.cancelLoading,
          block: config.footerFill,
          // Upstream `handleCancel` -> debounced notifyCancel.
          onPressed: () {
            final notify = widget.onCancel;
            if (notify == null) return;
            _runDebounced('cancel', () => notify());
          },
        ),
      if (showCancel)
        // footer 按钮 `margin-left: 12`（RTL 翻为 margin-right）。
        SizedBox(width: t.spacingModalFooterButtonMarginLeft),
      SemiButton(
        config.okText ?? strings.modalOk,
        type: okType,
        loading: widget.confirmLoading,
        block: config.footerFill,
        // Upstream `handleOk` -> debounced notifyOk.
        onPressed: () {
          final notify = widget.onOk;
          if (notify == null) return;
          _runDebounced('ok', () => notify());
        },
      ),
    ];
    return Container(
      margin: EdgeInsetsDirectional.only(
        top: t.spacingModalFooterMarginY,
        bottom: t.spacingModalFooterMarginY,
        start: t.spacingModalFooterMarginX,
        end: t.spacingModalFooterMarginX,
      ),
      // `text-align: right`（rtl.scss 翻为 left）。
      child: Row(
        mainAxisAlignment: rtl
            ? MainAxisAlignment.start
            : MainAxisAlignment.end,
        children: config.footerFill
            ? [for (final b in buttons) Expanded(child: b)]
            : buttons,
      ),
    );
  }
}

/// 单个弹层的键盘焦点会话。
///
/// 取代旧实现里内容盒上的 `Focus(autofocus: true)`，补齐三件 modal 必须有的
/// 事：
///
/// 1. **全局只有最上层能拿焦点**：所有弹层（区域层、全窗引擎层、不同
///    `SemiModalRegion`、被路由 push 上来的弹层）都注册进
///    [_ModalFocusArbiter]，按挂载顺序最后一个就是最上层；非最上层由
///    [ExcludeFocus]/[ExcludeSemantics] 挡住焦点与读屏。
/// 2. **Tab 锁在弹层内**：用 [FocusScope] 而不是普通 `Focus`。焦点遍历以
///    `nearestScope` 为界，弹层内部 `Tab` 闭环，不会走到弹层后面的页面。
/// 3. **关闭后还焦点**：记下成为顶层之前的 primary focus，顶层卸载时还回去
///    （嵌套弹窗就是还给下面那层里的控件，最后一个弹窗还给页面）。
///
/// Esc 也从内容盒挪到这里：焦点可能停在 scope 本身（还没有任何子控件拿到
/// 焦点），这时只有 scope 节点上的 `onKeyEvent` 能收到按键。
class _ModalFocusSession extends StatefulWidget {
  const _ModalFocusSession({
    required this.zRank,
    required this.closeOnEsc,
    required this.onEscape,
    required this.visible,
    required this.child,
  });

  /// 承载路径的视觉高度：region 层为 0，全窗引擎层为 1。
  ///
  /// engine 弹层挂在根 Navigator 的 overlay 上，而 region 弹层是 home route
  /// 内容的一部分，前者永远画在后者之上。跨栈同时存在时，只看挂载顺序会
  /// 得出反向结果（后挂载的 region 层其实在下面），所以排序用
  /// `(zRank, 挂载顺序)`：先比 zRank，再比先后。
  final int zRank;

  /// 与旧实现一致：只有 `config.closeOnEsc == true` 时 Esc 才生效。
  final bool closeOnEsc;

  /// Esc 按下时的动作（旧实现调 `onClose`）。
  final VoidCallback onEscape;

  /// 弹层是否仍可见。隐藏开始即为 false（内容盒可能还在播离场动画）：
  /// 焦点会话立即停用键盘、让出焦点，并退出顶层仲裁。
  final ValueListenable<bool> visible;

  final Widget child;

  @override
  State<_ModalFocusSession> createState() => _ModalFocusSessionState();
}

class _ModalFocusSessionState extends State<_ModalFocusSession> {
  final FocusScopeNode _scopeNode = FocusScopeNode(
    debugLabel: 'SemiModal.focusScope',
  );

  /// 本层成为顶层之前的 primary focus（关闭后还给它）。
  FocusNode? _previousFocus;

  /// 本层是否曾经/正在持有焦点。不能在 `dispose` 里读 `_scopeNode.hasFocus`：
  /// 子节点先于父 State 卸载，轮到我们时 FocusScope 已经 detach，`hasFocus`
  /// 会变 false；用监听器记录最后一次状态。
  bool _hadFocus = false;
  bool _activationScheduled = false;

  /// 当前是否是全局最上层。由 [_ModalFocusArbiter] 的回调刷新。
  bool _active = false;

  /// 当前是否可见（监听 [widget.visible]）。与 [_active] 分开：隐藏后
  /// 立即失活，不等离场动画结束 dispose。
  bool _visible = true;
  bool _registered = false;

  @override
  void initState() {
    super.initState();
    _scopeNode.addListener(_handleFocusChange);
    _visible = widget.visible.value;
    widget.visible.addListener(_handleVisibleChanged);
    if (_visible) {
      _active = _ModalFocusArbiter.register(this);
      _registered = true;
      if (_active) {
        _rememberPreviousFocus();
        _scheduleFocus();
      }
    }
  }

  @override
  void didUpdateWidget(covariant _ModalFocusSession oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.visible, widget.visible)) {
      oldWidget.visible.removeListener(_handleVisibleChanged);
      widget.visible.addListener(_handleVisibleChanged);
      _applyVisible(widget.visible.value);
    }
  }

  /// 隐藏开始（宿主在启动离场动画前置 `visible.value = false`）——
  /// 上游 ModalContent 在 visible false 当刻 `foundation.destroy()`：
  /// 停止键盘处理、退出焦点栈、还焦点给上一层/页面。旧实现在整个离场
  /// 动画期仍持有 Esc 与焦点，直到 dispose 才释放。
  void _handleVisibleChanged() {
    if (!mounted) return;
    _applyVisible(widget.visible.value);
  }

  void _applyVisible(bool visible) {
    if (visible == _visible) return;
    _visible = visible;
    if (visible) {
      _registerAndActivate();
    } else {
      _deactivateForHide();
    }
    _markNeedsBuildSafely();
  }

  void _registerAndActivate() {
    if (!_registered) {
      _registered = true;
      _active = _ModalFocusArbiter.register(this);
    } else {
      _active = _ModalFocusArbiter.isTop(this);
    }
    if (_active) {
      _rememberPreviousFocus();
      _scheduleFocus();
    }
  }

  void _deactivateForHide() {
    if (_registered) {
      _registered = false;
      _ModalFocusArbiter.unregister(this);
    }
    _active = false;
    _restorePreviousFocus();
  }

  /// 隐藏/卸载共用的还焦点逻辑。隐藏时调用后把 [_hadFocus] 清零，避免
  /// 动画结束真正 dispose 又还一次（可能抢走新弹层的焦点）。
  void _restorePreviousFocus() {
    final previous = _previousFocus;
    final wasFocused = _hadFocus;
    _hadFocus = false;
    if (!wasFocused) return;
    _scopeNode.unfocus(disposition: UnfocusDisposition.scope);
    if (previous != null &&
        previous.context != null &&
        previous.context!.mounted &&
        previous.canRequestFocus) {
      previous.requestFocus();
    }
  }

  /// visible 信号可能来自 build/布局期（如 dispose 强关）——树锁定阶段
  /// 不能直接 setState，推迟到 post-frame；逻辑字段已同步生效，Esc 守卫
  /// 不依赖这一帧重建。
  void _markNeedsBuildSafely() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  /// 栈顺序变化（自己入栈 / 有更新的一层入栈 / 顶层被关闭）。
  void _onStackOrderChanged() {
    if (!mounted) {
      return;
    }
    if (!_visible) return;
    final active = _ModalFocusArbiter.isTop(this);
    if (active == _active) {
      return;
    }
    setState(() => _active = active);
    if (active) {
      // 上一层关闭后本层升为顶层：恢复它上次的焦点（没有则落在 scope 上）。
      _rememberPreviousFocus();
      _scheduleFocus();
    }
  }

  void _handleFocusChange() {
    if (mounted) {
      _hadFocus = _visible && _scopeNode.hasFocus;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 标签页用 Offstage/TickerMode 隐藏：隐藏期间焦点会被别处拿走，重新
    // 显示时若本层仍是全局顶层，把焦点要回来——否则 Esc/Tab 会落到页面
    // 或别的标签上。`TickerMode` 是 inherited widget，显示/隐藏切换会走到
    // 这里；没有 TickerMode 祖先时 `of` 返回 true，不影响首帧激活。
    if (_visible &&
        _registered &&
        _active &&
        TickerMode.valuesOf(context).enabled &&
        _ModalFocusArbiter.isTop(this) &&
        !_scopeNode.hasFocus) {
      _scheduleFocus();
    }
  }

  void _rememberPreviousFocus() {
    final current = FocusManager.instance.primaryFocus;
    if (current != null && current != _scopeNode && !_scopeNode.hasFocus) {
      _previousFocus = current;
    }
  }

  void _scheduleFocus() {
    if (_activationScheduled) {
      return;
    }
    _activationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _activationScheduled = false;
      if (!mounted || !_visible || !_registered || !_active) {
        return;
      }
      if (!_ModalFocusArbiter.isTop(this)) {
        return;
      }
      if (!_scopeNode.canRequestFocus) {
        return;
      }
      // FocusScopeNode.requestFocus 会优先恢复它记住的 focusedChild；
      // 新建的层没有 focusedChild，于是焦点落在 scope 自身（Esc 可用）。
      _scopeNode.requestFocus();
    });
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (_visible &&
        _active &&
        event is KeyDownEvent &&
        widget.closeOnEsc &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onEscape();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    widget.visible.removeListener(_handleVisibleChanged);
    _scopeNode.removeListener(_handleFocusChange);
    if (_registered) {
      _registered = false;
      _ModalFocusArbiter.unregister(this);
    }
    final previous = _previousFocus;
    // 只有本层确实拿到过焦点、且之前的焦点还活着时才还焦点；否则（例如本层
    // 被新顶层盖住后又被程序关闭）焦点应留给新的顶层。
    if (_hadFocus &&
        previous != null &&
        previous.context != null &&
        previous.context!.mounted &&
        previous.canRequestFocus) {
      previous.requestFocus();
    }
    _scopeNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _active && _visible;
    return ExcludeSemantics(
      excluding: !enabled,
      child: ExcludeFocus(
        excluding: !enabled,
        child: FocusScope(
          node: _scopeNode,
          onKeyEvent: _handleKey,
          child: widget.child,
        ),
      ),
    );
  }
}

/// 全局弹层栈：只负责「谁是当前最上层」。
///
/// 弹层的视觉顺序本来就是「后挂载的在上面」：区域层是 `Stack` 里后插入的
/// 子节点，引擎层是后插入的 overlay entry，路由弹层也是后 push 的 entry。
/// 所以这里按**挂载顺序**记一个栈，不关心它来自哪条承载路径——跨标签页的
/// 多个 `SemiModalRegion`、区域层与全窗引擎层混用，都能排出同一个顺序。
///
/// 通知一律走微任务：注册可能发生在 build/树锁定期间（例如一个弹层在
/// `initState` 里挂载、另一个在 unmount 里卸载），同步回调里 `setState`
/// 会撞 “widget tree was locked”。
abstract final class _ModalFocusArbiter {
  static final List<_ModalFocusSessionState> _sessions =
      <_ModalFocusSessionState>[];

  /// 入栈；返回自己是不是当前最上层。
  static bool register(_ModalFocusSessionState session) {
    _sessions.add(session);
    _notifySoon();
    return identical(_sessions.last, session);
  }

  /// 出栈。
  static void unregister(_ModalFocusSessionState session) {
    _sessions.remove(session);
    _notifySoon();
  }

  /// 是否是当前最上层。
  ///
  /// 先比 [zRank][_ModalFocusSession.zRank]（engine 层永远高于 region 层），
  /// 同 rank 再比挂载先后。
  static bool isTop(_ModalFocusSessionState session) {
    if (_sessions.isEmpty) {
      return false;
    }
    var top = _sessions.first;
    for (final candidate in _sessions.skip(1)) {
      if (candidate.widget.zRank >= top.widget.zRank) {
        top = candidate;
      }
    }
    return identical(top, session);
  }

  static void _notifySoon() {
    scheduleMicrotask(() {
      for (final session in List<_ModalFocusSessionState>.of(_sessions)) {
        session._onStackOrderChanged();
      }
    });
  }
}
