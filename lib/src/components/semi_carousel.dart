// SemiCarousel — 上游 packages/semi-ui/carousel/{index.tsx,CarouselArrow.tsx,
// CarouselIndicator.tsx} 与 packages/semi-foundation/carousel/{carousel.scss,
// foundation.ts} 的移植。
//
// 主题对账 **40 = 34 FIELDS + 6 MOTION + 0 INTERNAL**（variables.scss 34 声明：
// color 15、width 6、height 6、spacing 6、radius 1；animation.scss 6 声明：两组
// transition 三元组；`$module` 胶水与 rtl.scss 不计；datePicker
// `223 = 220 + 3 + 0` … steps `104 = 94 + 10 + 0`、upload `85 = 85 + 0 + 0`、
// skeleton `17 = 15 + 2 + 0`、tabs `144 = 121 + 23 + 0` 先例）。0 死变量。
//
// HARDCODES（另列，生成器锚点逐字留档）：
// - constants.ts `DEFAULT_ACTIVE_INDEX: 0` / `DEFAULT_INTERVAL: 2000` /
//   `DEFAULT_SPEED: 300`；枚举串 `ANIMATION_MAP: ['slide', 'fade']`、
//   `TYPE_MAP: ['columnar', 'line', 'dot']`、
//   `THEME_MAP: ['dark', 'primary', 'light']`、
//   `POSITION_MAP: ['left', 'center', 'right']`、
//   `ARROW_MAP: ['always', 'hover']`、`SIZE: ['small', 'medium']`、
//   `TRIGGER: ['click', 'hover']`
// - carousel.scss:380-405 slide keyframes `translateX(100%)` / `translateX(-100%)`
// - index.tsx:214 `transitionTimingFunction: 'ease'`（speed 毫秒）
// - carousel.scss:52 slide 非当前项 `visibility: hidden`；:31 fade `opacity: 0`
// - `IconChevronLeft` / `IconChevronRight`；aria-label="Previous index" /
//   aria-label="Next index"
// - rtl.scss:43 箭头翻转 `scaleX(-1)`
// - carousel.scss:363-372 hover 箭头 `opacity: 0`，`:hover` 恢复（&:hover）
// - index.tsx:197 400ms 防抖 `debounce(..., 400)`
// - 指示器项外边距 `:not(:last-child)`
// - index.tsx:250/270 `children.length > 1` 才渲染指示器/箭头
// - foundation.ts:118 `getSwitchingTime()` = interval + speed
import 'dart:async';

import 'package:flutter/widgets.dart';

import '../localization/semi_localizations.dart';
import '../theme/semi_carousel_theme.dart';
import '../theme/semi_carousel_theme_data.dart';
import 'icon/semi_icon.dart';
import 'icon/semi_icons.dart';

/// 切换动画（上游 `animation: 'slide' | 'fade'`，缺省 slide）。
enum SemiCarouselAnimation { slide, fade }

/// 指示器形态（上游 `indicatorType: 'columnar' | 'line' | 'dot'`，缺省 dot）。
enum SemiCarouselIndicatorType { columnar, line, dot }

/// 主题色（上游 `theme: 'dark' | 'primary' | 'light'`，缺省 light）。
enum SemiCarouselThemeColor { dark, primary, light }

/// 指示器位置（上游 `indicatorPosition: 'left' | 'center' | 'right'`）。
enum SemiCarouselIndicatorPosition { left, center, right }

/// 箭头显示时机（上游 `arrowType: 'always' | 'hover'`）。
enum SemiCarouselArrowType { always, hover }

/// 指示器尺寸（上游 `indicatorSize: 'small' | 'medium'`）。
enum SemiCarouselSize { small, medium }

/// 指示器触发（上游 `trigger: 'click' | 'hover'`）。
enum SemiCarouselTrigger { click, hover }

/// 滑动方向（上游 `slideDirection: 'left' | 'right'`，缺省 left）。
enum SemiCarouselDirection { left, right }

/// 命令式控制器（上游实例方法 next/prev/goTo/play/stop）。
class SemiCarouselController {
  _SemiCarouselState? _state;

  void _attach(_SemiCarouselState state) => _state = state;
  void _detach(_SemiCarouselState state) {
    if (_state == state) _state = null;
  }

  bool get isAttached => _state != null;

  void next() => _state?._next();
  void prev() => _state?._prev();
  void goTo(int index) => _state?._goTo(index);

  /// 手动播放（上游 `play()`：即使 `autoPlay: false` 也强制启动）。
  void play({Duration? interval}) => _state?._play(interval: interval);

  void stop() => _state?._stop();
}

/// 轮播（Semi Carousel）。
///
/// `slide`/`fade` 两种切换；`speed` 毫秒；可自动播放（`interval + speed`
/// 间隔、hover 400ms 防抖暂停）；`dot`/`line`/`columnar` 三种指示器（左侧/
/// 居中/右侧、small/medium、click/hover 触发）；两侧箭头（always/hover、三种
/// 主题色）；受控 [activeIndex] / 非受控 [defaultActiveIndex]；RTL 镜像。
///
/// 尺寸：内容区宽高 100%（CSS），Flutter 需要父级给出有界宽高（例如放在
/// [SizedBox] 里）。
class SemiCarousel extends StatefulWidget {
  const SemiCarousel({
    super.key,
    this.children = const <Widget>[],
    this.activeIndex,
    this.defaultActiveIndex = 0,
    this.animation = SemiCarouselAnimation.slide,
    this.autoPlay = true,
    this.autoPlayInterval = const Duration(milliseconds: 2000),
    this.hoverToPause = true,
    this.speed = const Duration(milliseconds: 300),
    this.theme = SemiCarouselThemeColor.light,
    this.showArrow = true,
    this.showIndicator = true,
    this.indicatorType = SemiCarouselIndicatorType.dot,
    this.indicatorSize = SemiCarouselSize.small,
    this.indicatorPosition = SemiCarouselIndicatorPosition.center,
    this.indicatorTrigger = SemiCarouselTrigger.click,
    this.arrowType = SemiCarouselArrowType.always,
    this.slideDirection = SemiCarouselDirection.left,
    this.prevArrowIcon,
    this.nextArrowIcon,
    this.controller,
    this.onChange,
    this.semanticLabel,
  });

  /// 轮播项。
  final List<Widget> children;

  /// 受控选中下标；非 null 即受控（交互只回调）。
  final int? activeIndex;

  /// 非受控初始下标（上游 `DEFAULT_ACTIVE_INDEX: 0`）。
  final int defaultActiveIndex;

  final SemiCarouselAnimation animation;

  /// 自动播放（受控时同样按间隔触发 onChange，由父级更新 activeIndex）。
  final bool autoPlay;

  /// 自动播放间隔（上游 `DEFAULT_INTERVAL: 2000`；实际切换间隔还要加 speed）。
  final Duration autoPlayInterval;

  /// hover 暂停（上游 autoPlay 为对象时的 `hoverToPause`，缺省 true）。
  final bool hoverToPause;

  /// 切换动画时长（上游 `DEFAULT_SPEED: 300`）。
  final Duration speed;

  final SemiCarouselThemeColor theme;
  final bool showArrow;
  final bool showIndicator;
  final SemiCarouselIndicatorType indicatorType;
  final SemiCarouselSize indicatorSize;
  final SemiCarouselIndicatorPosition indicatorPosition;
  final SemiCarouselTrigger indicatorTrigger;
  final SemiCarouselArrowType arrowType;
  final SemiCarouselDirection slideDirection;

  /// 自定义左右箭头图标（上游 `arrowProps.leftArrow/rightArrow.children`）。
  final Widget? prevArrowIcon;
  final Widget? nextArrowIcon;

  final SemiCarouselController? controller;

  /// 切换回调 `(activeIndex, preIndex)`。
  final void Function(int index, int preIndex)? onChange;

  /// 语义标签（`role="listbox"` 的头像说明位）。
  final String? semanticLabel;

  @override
  State<SemiCarousel> createState() => _SemiCarouselState();
}

class _SemiCarouselState extends State<SemiCarousel>
    with TickerProviderStateMixin {
  late int _activeIndex;
  bool _isReverse = false;
  bool _hovered = false;
  bool _forcePlay = false;
  Duration? _manualInterval;

  Timer? _timer;
  Timer? _hoverPauseTimer;
  Timer? _hoverResumeTimer;

  /// 当前挂载的 slide 记录：每项对应上游一个
  /// `.semi-carousel-content-item` 的动画/过渡状态（CSS keyframes /
  /// transition），保留到隐藏（slide）或透明（fade）完成为止。
  final Map<int, _SlideRecord> _slides = <int, _SlideRecord>{};

  int get _count => widget.children.length;

  bool get _controlled => widget.activeIndex != null;

  bool get _isSlide => widget.animation == SemiCarouselAnimation.slide;

  bool get _instant => widget.speed <= Duration.zero;

  Duration get _animDuration =>
      _instant ? const Duration(milliseconds: 1) : widget.speed;

  @override
  void initState() {
    super.initState();
    // Clamp here too: an out-of-range `defaultActiveIndex` would otherwise
    // render no slide at all (upstream renders only children whose index
    // matches, so an out-of-range default would be blank), and
    // `didUpdateWidget` only corrects later.
    // Clamp in both directions: JS `index % length` keeps the sign for a
    // negative index, which would also match no slide.
    final count = widget.children.length;
    final raw = widget.activeIndex ?? widget.defaultActiveIndex;
    _activeIndex = count == 0 ? 0 : ((raw % count) + count) % count;
    if (count > 0) {
      final record = _createRecord(_activeIndex)..current = true;
      // index.tsx:212 初始 isInit=true：不挂 slide-in class，首帧停在原位。
      record.motion.value = 1;
    }
    widget.controller?._attach(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scheduleAutoPlay());
  }

  @override
  void didUpdateWidget(SemiCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach(this);
      widget.controller?._attach(this);
    }
    if (widget.speed != oldWidget.speed) {
      for (final record in _slides.values) {
        record.motion.duration = _animDuration;
        record.visibility.duration = _animDuration;
      }
    }
    if (widget.children.length != oldWidget.children.length) {
      for (final record in _slides.values.toList()) {
        if (record.index >= _count) _removeRecord(record);
      }
    }
    if (_count == 0) {
      for (final record in _slides.values.toList()) {
        _removeRecord(record);
      }
      _activeIndex = 0;
    } else {
      if (oldWidget.animation != widget.animation || _slides.isEmpty) {
        _resetToCurrentAtRest();
      }
      if (widget.activeIndex != null &&
          widget.activeIndex != oldWidget.activeIndex) {
        final target = _validIndex(widget.activeIndex!);
        if (target != _activeIndex) {
          // 上游 getDerivedStateFromProps 不改 isReverse：外部改 activeIndex
          // 沿用上一次命令留下的方向（初始 false）。
          _transitionTo(target, reverse: _isReverse);
        }
      } else if (!_controlled && _activeIndex >= _count) {
        _activeIndex = _validIndex(_activeIndex);
        _resetToCurrentAtRest();
      }
    }
    if (oldWidget.autoPlay != widget.autoPlay ||
        oldWidget.autoPlayInterval != widget.autoPlayInterval ||
        oldWidget.children.length != widget.children.length) {
      _scheduleAutoPlay();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _hoverPauseTimer?.cancel();
    _hoverResumeTimer?.cancel();
    for (final record in _slides.values) {
      _disposeRecord(record);
    }
    _slides.clear();
    widget.controller?._detach(this);
    super.dispose();
  }

  int _validIndex(int index) =>
      _count == 0 ? 0 : ((index % _count) + _count) % _count;

  // -- CSS animation / transition bookkeeping --------------------------------

  _SlideRecord _createRecord(int index) {
    final record = _SlideRecord(
      index: index,
      motion: AnimationController(vsync: this, duration: _animDuration),
      visibility: AnimationController(vsync: this, duration: _animDuration),
    );
    record.motion.value = 1;
    // 用 value listener 而不是 status listener：CSS 填充终点在到达动画时长的
    // 那一帧即生效（Flutter 的 status 要到下一帧才翻到 completed）。
    record.motion.addListener(() => _onRecordTick(record));
    record.visibility.addListener(() => _onRecordTick(record));
    _slides[index] = record;
    return record;
  }

  void _disposeRecord(_SlideRecord record) {
    record.motion.dispose();
    record.visibility.dispose();
  }

  void _removeRecord(_SlideRecord record) {
    if (identical(_slides.remove(record.index), record)) {
      _disposeRecord(record);
    }
  }

  void _onRecordTick(_SlideRecord record) {
    if (!mounted || record.current) return;
    final done = _isSlide
        ? record.visibility.value >= 1.0
        : record.opacityTo == 0 && record.motion.value >= 1.0;
    if (!done) return;
    if (!identical(_slides.remove(record.index), record)) return;
    // 等当前帧结束再释放 controller，避免在自身通知回调里 dispose。
    WidgetsBinding.instance.addPostFrameCallback((_) => _disposeRecord(record));
    setState(() {});
  }

  /// CSS `ease` = cubic-bezier(0.25, 0.1, 0.25, 1.0)；Flutter `Curves.ease`
  /// 是同一条曲线（index.tsx:214 transition/animation-timing-function: ease）。
  double _eased(AnimationController controller) =>
      Curves.ease.transform(controller.value.clamp(0.0, 1.0));

  /// slide：keyframes 位移（以内容区宽度的比例表示 `translateX(%)`）。
  double _displayedDx(_SlideRecord record) {
    final p = _eased(record.motion);
    return record.dxFrom + (record.dxTo - record.dxFrom) * p;
  }

  /// fade：CSS `transition: opacity ease speed`。
  double _displayedOpacity(_SlideRecord record) {
    final p = _eased(record.motion);
    return (record.opacityFrom + (record.opacityTo - record.opacityFrom) * p)
        .clamp(0.0, 1.0);
  }

  /// 只留当前项并停在静止态（初始/动画类型切换/越界回退）。
  void _resetToCurrentAtRest() {
    if (_count == 0) return;
    for (final record in _slides.values.toList()) {
      if (record.index != _activeIndex) _removeRecord(record);
    }
    final existing = _slides[_activeIndex];
    if (existing == null) {
      final record = _createRecord(_activeIndex);
      record.current = true;
      record.motion.value = 1;
      return;
    }
    existing.current = true;
    existing.slideOut = false;
    existing.dxFrom = 0;
    existing.dxTo = 0;
    existing.opacityFrom = 1;
    existing.opacityTo = 1;
    existing.motion.stop();
    existing.motion.value = 1;
    existing.visibility.stop();
    existing.visibility.value = 0;
  }

  /// 对齐上游 `renderChildren`（index.tsx:200-260）+ carousel.scss：
  ///
  /// - slide：新当前项挂 `-slide-in`（keyframes 100% → 0），旧当前项挂
  ///   `-slide-out`（0 → -100%），二者同时播放，`animation: ease speed`。
  ///   移除 `-slide-out` 的旧项 transform 回落 `none`；`visibility: hidden`
  ///   经内联 `transition: all ease speed` 离散过渡，离场项保持可见到
  ///   `speed` 结束才隐藏（因此连点切换时更早的离场项会在原 deadline 前
  ///   仍停在原位，直到其 visibility 过渡完成）。
  /// - fade：所有项 `opacity: 0`，当前项 `opacity: 1`，经内联
  ///   `transition: all ease speed` 过渡；中断时从当前计算值重新开始完整
  ///   `speed` 过渡（CSS transition 语义）。
  void _transitionTo(int next, {required bool reverse}) {
    final previous = _activeIndex;
    _isReverse = reverse;
    if (next == previous) return;
    _activeIndex = next;

    if (_instant) {
      _finishInstant(next);
      return;
    }

    final rev = widget.slideDirection == SemiCarouselDirection.left
        ? reverse
        : !reverse;
    // 普通（非 reverse）keyframes：slide-in 100%→0，slide-out 0→-100%；
    // reverse：slide-in -100%→0，slide-out 0→100%。
    final inStart = rev ? -1.0 : 1.0;
    final outEnd = rev ? 1.0 : -1.0;

    for (final record in _slides.values.toList()) {
      if (record.index == next) continue;
      if (record.index == previous && record.current) {
        record.current = false;
        if (_isSlide) {
          record.slideOut = true;
          record.dxFrom = 0;
          record.dxTo = outEnd;
          record.motion.forward(from: 0);
          // visibility 离场过渡：speed 内保持可见，结束时才隐藏。
          record.visibility.forward(from: 0);
        } else {
          record.opacityFrom = _displayedOpacity(record);
          record.opacityTo = 0;
          record.motion.forward(from: 0);
        }
      } else if (_isSlide && record.slideOut) {
        // preIndex 前移：旧出项失去 `-slide-out` → animation 移除，transform
        // 回落 none（不动 visibility 过渡，继续到原定完成时刻）。
        record.slideOut = false;
        record.dxFrom = 0;
        record.dxTo = 0;
        record.motion.stop();
        record.motion.value = 0;
      }
      // fade 的旧出项（非当前）保持 opacity→0 过渡继续，不重启。
    }

    final incoming = _slides[next];
    if (incoming == null) {
      final record = _createRecord(next)..current = true;
      if (_isSlide) {
        record.dxFrom = inStart;
        record.dxTo = 0;
        record.visibility.value = 0;
        record.motion.forward(from: 0);
      } else {
        record.opacityFrom = 0;
        record.opacityTo = 1;
        record.motion.forward(from: 0);
      }
    } else {
      incoming.current = true;
      if (_isSlide) {
        incoming.slideOut = false;
        incoming.dxFrom = inStart;
        incoming.dxTo = 0;
        incoming.visibility.stop();
        incoming.visibility.value = 0;
        incoming.motion.forward(from: 0);
      } else {
        final from = _displayedOpacity(incoming);
        incoming.opacityFrom = from;
        incoming.opacityTo = 1;
        incoming.motion.forward(from: 0);
      }
    }
  }

  /// `speed: 0`：CSS duration 0s，动画/过渡立刻完成，离场项立即隐藏/透明。
  void _finishInstant(int next) {
    for (final record in _slides.values.toList()) {
      if (record.index != next) _removeRecord(record);
    }
    final record = _slides[next] ?? _createRecord(next);
    record.current = true;
    record.slideOut = false;
    record.dxFrom = 0;
    record.dxTo = 0;
    record.opacityFrom = 1;
    record.opacityTo = 1;
    record.motion.stop();
    record.motion.value = 1;
    record.visibility.stop();
    record.visibility.value = 0;
  }

  /// foundation.ts:118 `getSwitchingTime()` = interval + speed。
  Duration _switchingTime() =>
      (_manualInterval ?? widget.autoPlayInterval) + widget.speed;

  // -- commands --------------------------------------------------------------

  void _next() {
    final target = _validIndex(_activeIndex + 1);
    _select(target, reverse: false, restartAuto: true);
  }

  void _prev() {
    final target = _validIndex(_activeIndex - 1);
    _select(target, reverse: true, restartAuto: true);
  }

  void _goTo(int index) {
    final target = _validIndex(index);
    // foundation.ts:35-49：isReverse = 旧下标 > 归一化后的目标下标。
    _select(target, reverse: _activeIndex > target);
  }

  void _select(int target, {required bool reverse, bool restartAuto = false}) {
    final previous = _activeIndex;
    if (_controlled) {
      // foundation.ts:38-49 setIsReverse 先于 onChange 落在 state 上：受控时
      // 父级随后更新 activeIndex，didUpdateWidget 沿用这里的 _isReverse。
      _isReverse = reverse;
      if (target != previous) widget.onChange?.call(target, previous);
    } else if (target != previous) {
      setState(() {
        _transitionTo(target, reverse: reverse);
      });
      widget.onChange?.call(target, previous);
    } else {
      _isReverse = reverse;
    }
    if (restartAuto) _scheduleAutoPlay();
  }

  void _play({Duration? interval}) {
    _forcePlay = true;
    _manualInterval = interval;
    _scheduleAutoPlay();
  }

  void _stop() {
    _forcePlay = false;
    _manualInterval = null;
    _stopTimer();
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _scheduleAutoPlay() {
    if (!mounted) return;
    _stopTimer();
    if (_count <= 1) return;
    if (!widget.autoPlay && !_forcePlay) return;
    if (_hovered && widget.hoverToPause) return;
    _timer = Timer(_switchingTime(), _next);
  }

  void _handlePointerEnter() {
    setState(() => _hovered = true);
    _hoverResumeTimer?.cancel();
    if (!widget.hoverToPause) return;
    // 上游 debouncedMouseEnter 400ms 后暂停。
    _hoverPauseTimer?.cancel();
    _hoverPauseTimer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _stopTimer();
    });
  }

  void _handlePointerExit() {
    setState(() => _hovered = false);
    _hoverPauseTimer?.cancel();
    _hoverResumeTimer?.cancel();
    if (!widget.hoverToPause) return;
    _hoverResumeTimer = Timer(
      const Duration(milliseconds: 400),
      _scheduleAutoPlay,
    );
  }

  // -- build -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final t = SemiCarouselTheme.resolve(context);
    final count = _count;
    final showIndicator = widget.showIndicator && count > 1;
    final showArrow = widget.showArrow && count > 1;
    if (count == 0) return const SizedBox.shrink();
    return Semantics(
      label: widget.semanticLabel,
      child: MouseRegion(
        onEnter: (_) => _handlePointerEnter(),
        onExit: (_) => _handlePointerExit(),
        child: ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildContent(t),
              if (showIndicator) _buildIndicator(t),
              if (showArrow) ..._buildArrows(t),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(SemiResolvedCarouselThemeData theme) {
    final records = _slides.values.toList()
      ..sort((a, b) {
        // 内容项全为绝对定位；CSS 中当前项 z-index:1 在最上层，其余按 DOM
        // 顺序叠放。
        if (a.current != b.current) return a.current ? 1 : -1;
        return a.index.compareTo(b.index);
      });
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final record in records)
          if (_isSlide)
            Positioned.fill(
              key: ValueKey('carousel-slide-${record.index}'),
              child: AnimatedBuilder(
                animation: Listenable.merge([record.motion, record.visibility]),
                builder: (context, _) {
                  // CSS 中 slide 非当前项 visibility: hidden，不再绘制；
                  // 记录在状态回调里由父级移除。
                  if (!record.current && record.visibility.value >= 1) {
                    return const SizedBox.shrink();
                  }
                  return FractionalTranslation(
                    translation: Offset(_displayedDx(record), 0),
                    child: widget.children[record.index],
                  );
                },
              ),
            )
          else
            Positioned.fill(
              key: ValueKey('carousel-slide-${record.index}'),
              child: AnimatedBuilder(
                animation: record.motion,
                builder: (context, _) => Opacity(
                  opacity: _displayedOpacity(record),
                  child: widget.children[record.index],
                ),
              ),
            ),
      ],
    );
  }

  // -- indicator -------------------------------------------------------------

  Widget _buildIndicator(SemiResolvedCarouselThemeData theme) {
    final items = <Widget>[
      for (var i = 0; i < _count; i++)
        _IndicatorItem(
          key: ValueKey('carousel-indicator-$i'),
          active: i == _activeIndex,
          type: widget.indicatorType,
          size: widget.indicatorSize,
          colorTheme: widget.theme,
          trigger: widget.indicatorTrigger,
          t: theme,
          onActivate: () => _goTo(i),
        ),
    ];
    final row = switch (widget.indicatorType) {
      SemiCarouselIndicatorType.dot => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < items.length; i++)
            Padding(
              // `:not(:last-child) { margin-right: 8px }`。
              padding: EdgeInsetsDirectional.only(
                end: i == items.length - 1
                    ? 0
                    : theme.spacingCarouselIndicatorDotMarginX,
              ),
              child: items[i],
            ),
        ],
      ),
      SemiCarouselIndicatorType.line => SizedBox(
        width: theme.widthCarouselIndicatorLine,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              Expanded(child: items[i]),
              if (i != items.length - 1)
                SizedBox(width: theme.spacingCarouselIndicatorLineMarginX),
            ],
          ],
        ),
      ),
      SemiCarouselIndicatorType.columnar => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: EdgeInsetsDirectional.only(
                end: i == items.length - 1
                    ? 0
                    : theme.spacingCarouselIndicatorColumnarMarginX,
              ),
              child: items[i],
            ),
        ],
      ),
    };
    final padding = theme.spacingCarouselIndicatorPadding;
    return switch (widget.indicatorPosition) {
      SemiCarouselIndicatorPosition.left => Positioned(
        left: padding,
        bottom: padding,
        child: row,
      ),
      SemiCarouselIndicatorPosition.right => Positioned(
        right: padding,
        bottom: padding,
        child: row,
      ),
      SemiCarouselIndicatorPosition.center => Positioned(
        left: 0,
        right: 0,
        bottom: padding,
        child: Center(child: row),
      ),
    };
  }

  // -- arrows ----------------------------------------------------------------

  List<Widget> _buildArrows(SemiResolvedCarouselThemeData theme) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final strings = SemiLocalizations.of(context);
    final size = theme.widthCarouselArrow;
    final prev = _Arrow(
      key: const ValueKey('carousel-arrow-prev'),
      iconBuilder: (color) => widget.prevArrowIcon != null
          ? IconTheme.merge(
              data: IconThemeData(color: color, size: size),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: color, fontSize: size),
                child: widget.prevArrowIcon!,
              ),
            )
          : SemiIcon(SemiIcons.chevronLeft, customSize: size, color: color),
      semanticLabel: strings.previousCarouselItem(_activeIndex + 1),
      colorTheme: widget.theme,
      alwaysVisible: widget.arrowType == SemiCarouselArrowType.always,
      visible: _hovered,
      flip: rtl,
      side: rtl
          ? SemiCarouselIndicatorPosition.right
          : SemiCarouselIndicatorPosition.left,
      spacing: rtl
          ? theme.spacingCarouselArrowRight
          : theme.spacingCarouselArrowLeft,
      t: theme,
      onTap: _prev,
    );
    final next = _Arrow(
      key: const ValueKey('carousel-arrow-next'),
      iconBuilder: (color) => widget.nextArrowIcon != null
          ? IconTheme.merge(
              data: IconThemeData(color: color, size: size),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: color, fontSize: size),
                child: widget.nextArrowIcon!,
              ),
            )
          : SemiIcon(SemiIcons.chevronRight, customSize: size, color: color),
      semanticLabel: strings.nextCarouselItem(_activeIndex + 1),
      colorTheme: widget.theme,
      alwaysVisible: widget.arrowType == SemiCarouselArrowType.always,
      visible: _hovered,
      flip: rtl,
      side: rtl
          ? SemiCarouselIndicatorPosition.left
          : SemiCarouselIndicatorPosition.right,
      spacing: rtl
          ? theme.spacingCarouselArrowLeft
          : theme.spacingCarouselArrowRight,
      t: theme,
      onTap: _next,
    );
    return [prev, next];
  }
}

// -- per-slide animation record ----------------------------------------------

/// 一个 slide 的 CSS 动画/过渡状态。
///
/// 上游用 class + 内联 `transition/animation: ease speed` 驱动：
/// `-current` / `-slide-in` / `-slide-out` 及 `visibility` / `opacity`
/// 各自独立过渡；本记录用 [motion]（slide=transform keyframes，fade=opacity
/// transition）与 [visibility]（slide 的 `visibility` 过渡）复刻。
class _SlideRecord {
  _SlideRecord({
    required this.index,
    required this.motion,
    required this.visibility,
  });

  final int index;

  /// slide：当前 keyframes 位移插值（`dxFrom` → `dxTo`，单位=内容区宽度）；
  /// fade：opacity 过渡（`opacityFrom` → `opacityTo`）。两者共用曲线 ease。
  final AnimationController motion;

  /// slide 的 `visibility` 过渡：0 可见，1 已隐藏（speed 终点）。
  final AnimationController visibility;

  bool current = false;
  bool slideOut = false;
  double dxFrom = 0;
  double dxTo = 0;
  double opacityFrom = 1;
  double opacityTo = 1;
}

// -- indicator item ---------------------------------------------------------

class _IndicatorItem extends StatefulWidget {
  const _IndicatorItem({
    super.key,
    required this.active,
    required this.type,
    required this.size,
    required this.colorTheme,
    required this.trigger,
    required this.t,
    required this.onActivate,
  });

  final bool active;
  final SemiCarouselIndicatorType type;
  final SemiCarouselSize size;
  final SemiCarouselThemeColor colorTheme;
  final SemiCarouselTrigger trigger;
  final SemiResolvedCarouselThemeData t;
  final VoidCallback onActivate;

  @override
  State<_IndicatorItem> createState() => _IndicatorItemState();
}

class _IndicatorItemState extends State<_IndicatorItem> {
  bool _hovered = false;
  bool _pressed = false;

  Color get _background {
    final t = widget.t;
    final (base, hover, active) = switch (widget.colorTheme) {
      SemiCarouselThemeColor.dark => (
        t.colorCarouselIndicatorThemeDarkBgDefault,
        t.colorCarouselIndicatorThemeDarkBgHover,
        t.colorCarouselIndicatorThemeDarkBgActive,
      ),
      SemiCarouselThemeColor.primary => (
        t.colorCarouselIndicatorThemePrimaryBgDefault,
        t.colorCarouselIndicatorThemePrimaryBgHover,
        t.colorCarouselIndicatorThemePrimaryBgActive,
      ),
      SemiCarouselThemeColor.light => (
        t.colorCarouselIndicatorThemeLightBgDefault,
        t.colorCarouselIndicatorThemeLightBgHover,
        t.colorCarouselIndicatorThemeLightBgActive,
      ),
    };
    // CSS 顺序：base → active（选中）→ :hover → :active（后写者胜）。
    if (_pressed) return active;
    if (_hovered) return hover;
    if (widget.active) return active;
    return base;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final double? width;
    final double height;
    final BorderRadius? radius;
    switch (widget.type) {
      case SemiCarouselIndicatorType.dot:
        final side = widget.size == SemiCarouselSize.small
            ? t.widthCarouselIndicatorDotSmall
            : t.widthCarouselIndicatorDotMedium;
        width = side;
        height = side;
        // `border-radius: 50%`（radius token 存 50 百分比）。
        radius = BorderRadius.circular(
          side * t.radiusCarouselIndicatorDot / 100,
        );
      case SemiCarouselIndicatorType.line:
        width = null;
        height = widget.size == SemiCarouselSize.small
            ? t.heightCarouselIndicatorLineSmall
            : t.heightCarouselIndicatorLineMedium;
        radius = null;
      case SemiCarouselIndicatorType.columnar:
        width = widget.size == SemiCarouselSize.small
            ? t.widthCarouselIndicatorColumnarSmall
            : t.widthCarouselIndicatorColumnarMedium;
        final (normal, active) = widget.size == SemiCarouselSize.small
            ? (
                t.heightCarouselIndicatorColumnarSmallDefault,
                t.heightCarouselIndicatorColumnarSmallActive,
              )
            : (
                t.heightCarouselIndicatorColumnarMediumDefault,
                t.heightCarouselIndicatorColumnarMediumActive,
              );
        height = widget.active ? active : normal;
        radius = null;
    }
    Widget body = AnimatedContainer(
      duration: t.transitionDurationCarouselIndicatorBg,
      curve: t.transitionFunctionCarouselIndicatorBg,
      width: width,
      height: height,
      decoration: BoxDecoration(color: _background, borderRadius: radius),
    );
    // transition_delay（0ms）无 AnimatedContainer 对应，字段留档：
    // transitionDelayCarouselIndicatorBg。
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        setState(() => _hovered = true);
        if (widget.trigger == SemiCarouselTrigger.hover) {
          // CarouselIndicator.tsx:37-42 hover 触发立即切换（无防抖）。
          widget.onActivate();
        }
      },
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Listener(
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) {
          if (_pressed) setState(() => _pressed = false);
        },
        onPointerCancel: (_) {
          if (_pressed) setState(() => _pressed = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.trigger == SemiCarouselTrigger.click
              ? widget.onActivate
              : null,
          child: body,
        ),
      ),
    );
  }
}

// -- arrow ------------------------------------------------------------------

class _Arrow extends StatefulWidget {
  const _Arrow({
    super.key,
    required this.iconBuilder,
    required this.semanticLabel,
    required this.colorTheme,
    required this.alwaysVisible,
    required this.visible,
    required this.flip,
    required this.side,
    required this.spacing,
    required this.t,
    required this.onTap,
  });

  final Widget Function(Color? color) iconBuilder;
  final String semanticLabel;
  final SemiCarouselThemeColor colorTheme;
  final bool alwaysVisible;
  final bool visible;
  final bool flip;
  final SemiCarouselIndicatorPosition side;
  final double spacing;
  final SemiResolvedCarouselThemeData t;
  final VoidCallback onTap;

  @override
  State<_Arrow> createState() => _ArrowState();
}

class _ArrowState extends State<_Arrow> {
  bool _hovered = false;

  Color get _color {
    final t = widget.t;
    return switch (widget.colorTheme) {
      SemiCarouselThemeColor.dark =>
        _hovered
            ? t.colorCarouselArrowThemeDarkBgHover
            : t.colorCarouselArrowThemeDarkBgDefault,
      SemiCarouselThemeColor.primary =>
        _hovered
            ? t.colorCarouselArrowThemePrimaryBgHover
            : t.colorCarouselArrowThemePrimaryBgDefault,
      SemiCarouselThemeColor.light =>
        _hovered
            ? t.colorCarouselArrowThemeLightBgHover
            : t.colorCarouselArrowThemeLightBgDefault,
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    // rtl.scss:43 `transform: scaleX(-1)`。
    Widget flipIcon(Widget icon) =>
        widget.flip ? Transform.flip(flipX: true, child: icon) : icon;
    final opacity = widget.alwaysVisible || widget.visible ? 1.0 : 0.0;
    Widget arrow = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          button: true,
          label: widget.semanticLabel,
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: _color),
            duration: t.transitionDurationCarouselArrowBg,
            curve: t.transitionFuncitonCarouselArrowBg,
            builder: (context, color, child) =>
                flipIcon(widget.iconBuilder(color)),
          ),
        ),
      ),
    );
    // transition_delay（0ms）无对应参数，字段留档：
    // transitionDelayCarouselArrowBg。
    arrow = Opacity(opacity: opacity, child: arrow);
    final positioned = widget.side == SemiCarouselIndicatorPosition.left
        ? Positioned(
            left: widget.spacing,
            top: 0,
            bottom: 0,
            child: Align(alignment: Alignment.centerLeft, child: arrow),
          )
        : Positioned(
            right: widget.spacing,
            top: 0,
            bottom: 0,
            child: Align(alignment: Alignment.centerRight, child: arrow),
          );
    return positioned;
  }
}
