import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../theme/semi_theme.dart';
import '../../theme/semi_icon_theme.dart';
import 'semi_icon_data.dart';

/// SVG icon. [customSize] overrides enum sizes; null [size] resolves theme then 16.
/// Rotation in degrees adds to the optional 600ms linear spin.
class SemiIcon extends StatefulWidget {
  const SemiIcon(
    this.data, {
    super.key,
    this.size,
    this.customSize,
    this.color,
    this.rotate = 0,
    this.spin = false,
    this.semanticsLabel,
    this.excludeFromSemantics = false,
    this.fills,
  }) : assetName = null,
       svgSource = null,
       package = null,
       assert(rotate > -double.infinity && rotate < double.infinity),
       assert(
         customSize == null || (customSize > 0 && customSize < double.infinity),
       );
  const SemiIcon.asset(
    String asset, {
    super.key,
    this.package,
    this.size,
    this.customSize,
    this.color,
    this.rotate = 0,
    this.spin = false,
    this.semanticsLabel,
    this.excludeFromSemantics = false,
    this.fills,
  }) : data = null,
       assetName = asset,
       svgSource = null,
       assert(rotate > -double.infinity && rotate < double.infinity),
       assert(
         customSize == null || (customSize > 0 && customSize < double.infinity),
       );
  const SemiIcon.svg(
    String svg, {
    super.key,
    this.size,
    this.customSize,
    this.color,
    this.rotate = 0,
    this.spin = false,
    this.semanticsLabel,
    this.excludeFromSemantics = false,
    this.fills,
  }) : data = null,
       assetName = null,
       svgSource = svg,
       package = null,
       assert(rotate > -double.infinity && rotate < double.infinity),
       assert(
         customSize == null || (customSize > 0 && customSize < double.infinity),
       );
  final SemiIconData? data;
  final String? assetName, svgSource, package, semanticsLabel;
  final SemiIconSize? size;
  final double? customSize;
  final Color? color;
  final double rotate;
  final bool spin, excludeFromSemantics;

  /// 上游图标 `fill` 属性（字符串或颜色数组，`Icon.tsx` cloneElement 注入）：
  /// 仅 `semi-icons` 里通过 `getFillColor(fill, n)` 重染的 AI 渐变图标消费
  /// （8 个两色 Level2 + 8 个四色 Level3 + `ai_loading`）。数组顺序与上游
  /// cloneElement 传入顺序一致；映射规则见 `_GradientIconColorMapper`。
  final List<Color>? fills;

  /// 复制为带 `fills` 的同款图标（保留 key/其它参数，便于按钮注入）。
  SemiIcon withFills(List<Color>? fills) {
    if (data != null) {
      return SemiIcon(
        data!,
        key: key,
        size: size,
        customSize: customSize,
        color: color,
        rotate: rotate,
        spin: spin,
        semanticsLabel: semanticsLabel,
        excludeFromSemantics: excludeFromSemantics,
        fills: fills,
      );
    }
    if (assetName != null) {
      return SemiIcon.asset(
        assetName!,
        key: key,
        package: package,
        size: size,
        customSize: customSize,
        color: color,
        rotate: rotate,
        spin: spin,
        semanticsLabel: semanticsLabel,
        excludeFromSemantics: excludeFromSemantics,
        fills: fills,
      );
    }
    return SemiIcon.svg(
      svgSource!,
      key: key,
      size: size,
      customSize: customSize,
      color: color,
      rotate: rotate,
      spin: spin,
      semanticsLabel: semanticsLabel,
      excludeFromSemantics: excludeFromSemantics,
      fills: fills,
    );
  }

  @override
  State<SemiIcon> createState() => _SemiIconState();
}

class _SemiIconState extends State<SemiIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  void _sync() {
    final animate =
        widget.spin &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (animate && !_spin.isAnimating) _spin.repeat();
    if (!animate) {
      _spin.stop();
      _spin.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SemiIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  /// 解析当前图标是否消费 `fills`（仅已知 AI 渐变异色图标；普通图标的
  /// `fill` prop 在上游落到 `<svg>` 根属性、不改变 path 的 currentColor）。
  ColorMapper? _gradientColorMapper(Color currentColor) {
    final fills = widget.fills;
    if (fills == null) return null;
    String? name = widget.data?.name;
    final assetName = widget.assetName;
    if (name == null && assetName != null) {
      final base = assetName.split('/').last;
      name = base.endsWith('.svg') ? base.substring(0, base.length - 4) : base;
    }
    if (name == null) return null;
    final int? kind = _fourStopGradientIcons.contains(name)
        ? 4
        : _twoStopGradientIcons.contains(name)
        ? 2
        : null;
    if (kind == null) return null;
    return _GradientIconColorMapper(
      kind: kind,
      stops: _resolveGradientFills(fills, kind),
      currentColor: currentColor,
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final theme = SemiIconTheme.of(context);
    final text = DefaultTextStyle.of(context);
    // DefaultTextStyle's root fallback is a debug style, not a host color.
    final host = text == const DefaultTextStyle.fallback()
        ? null
        : text.style.color;
    final color =
        w.color ??
        theme.color ??
        host ??
        SemiTheme.of(context).colors.colorText0;
    final size =
        w.customSize ??
        theme.customSize ??
        switch (w.size ?? theme.size ?? SemiIconSize.normal) {
          SemiIconSize.extraSmall => 8.0,
          SemiIconSize.small => 12.0,
          SemiIconSize.normal => 16.0,
          SemiIconSize.large => 20.0,
          SemiIconSize.extraLarge => 24.0,
          SemiIconSize.inherit => text.style.fontSize ?? 16.0,
        };
    final svgTheme = SvgTheme(currentColor: color);
    final mapper = _gradientColorMapper(color);
    final picture = w.svgSource != null
        ? SvgPicture.string(
            w.svgSource!,
            width: size,
            height: size,
            theme: svgTheme,
            colorMapper: mapper,
            excludeFromSemantics: true,
          )
        : SvgPicture.asset(
            w.data?.asset ?? w.assetName!,
            package: w.data?.package ?? w.package,
            width: size,
            height: size,
            theme: svgTheme,
            colorMapper: mapper,
            excludeFromSemantics: true,
          );
    return Semantics(
      label: w.excludeFromSemantics ? null : w.semanticsLabel ?? w.data?.name,
      image:
          !w.excludeFromSemantics &&
          (w.semanticsLabel != null || w.data != null),
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _spin,
        child: picture,
        builder: (context, child) => Transform.rotate(
          angle: w.rotate * math.pi / 180 + _spin.value * 2 * math.pi,
          child: child,
        ),
      ),
    );
  }
}

// -- upstream semi-icons `fill` (getFillColor) support ------------------------

/// 上游 `packages/semi-icons/src/icons/*` 里消费 `getFillColor(fill, 4)` 的图标
/// （AI Level3 系列 + AiLoading）。
const Set<String> _fourStopGradientIcons = {
  'ai_edit_level_3',
  'ai_image_level_3',
  'ai_stroked_level_3',
  'ai_loading',
  'ai_bell_level_3',
  'ai_search_level_3',
  'ai_wand_level_3',
  'ai_file_level_3',
  'ai_filled_level_3',
};

/// 消费 `getFillColor(fill, 2)` 的两色图标（AI Level2 系列）。
const Set<String> _twoStopGradientIcons = {
  'ai_edit_level_2',
  'ai_image_level_2',
  'ai_stroked_level_2',
  'ai_bell_level_2',
  'ai_search_level_2',
  'ai_file_level_2',
  'ai_wand_level_2',
  'ai_filled_level_2',
};

/// `semi-icons/src/utils.ts` `getFillColor(fill, num)` 的逐字移植：
/// - 少于 num：循环补齐，**不反转**（原实现提前 return）；
/// - 多于 num：截断前 num；
/// - 恰好 num：直接使用；
/// - 之后 num == 4 时反转（Level3 按 stop 顺序取倒序）。
List<Color> _resolveGradientFills(List<Color> fills, int num) {
  if (fills.isEmpty) return List<Color>.filled(num, const Color(0x00000000));
  if (fills.length < num) {
    return [for (var i = 0; i < num; i++) fills[i % fills.length]];
  }
  final result = fills.length > num
      ? fills.sublist(0, num)
      : List<Color>.of(fills);
  if (num == 4) return result.reversed.toList();
  return result;
}

/// 把 `fills` 注入烘焙在图标 SVG 资产里的默认渐变/主色（上游运行时用
/// `fill` prop 重写 stopColor / path fill；资产是上游默认配色）：
/// - 4 stop（Level3/ai_loading）：按 stop 源色映射到 `getFillColor(fill,4)`；
/// - 2 色（Level2）：`rgb(166,71,255)` 主色 path → fills[0]，`currentColor`
///   副色 path → fills[1]（资产里 `currentColor` 解析为图标 color）。
class _GradientIconColorMapper extends ColorMapper {
  const _GradientIconColorMapper({
    required this.kind,
    required this.stops,
    required this.currentColor,
  });

  final int kind;
  final List<Color> stops;

  /// 资产的 `currentColor` 解析结果（两色图标副色 path 的源色）。
  final Color currentColor;

  static const _fourStopSources = <Color>[
    Color(0xFFE945FF), // rgb(233,69,255)
    Color(0xFFA647FF), // rgb(166,71,255)
    Color(0xFF6B61FF), // rgb(107,97,255)
    Color(0xFF2E8CFF), // rgb(46,140,255)
  ];
  static const _twoColorPrimarySource = Color(0xFFA647FF);

  static bool _sameRgb(Color a, Color b) =>
      (a.toARGB32() & 0x00FFFFFF) == (b.toARGB32() & 0x00FFFFFF);

  @override
  Color substitute(
    String? id,
    String elementName,
    String attributeName,
    Color color,
  ) {
    if (kind == 4) {
      if (elementName == 'stop' && attributeName == 'stop-color') {
        for (var i = 0; i < _fourStopSources.length; i++) {
          if (_sameRgb(color, _fourStopSources[i])) return stops[i];
        }
      }
      return color;
    }
    if (elementName == 'path' && attributeName == 'fill') {
      if (_sameRgb(color, _twoColorPrimarySource)) return stops[0];
      if (_sameRgb(color, currentColor)) return stops[1];
    }
    return color;
  }

  @override
  bool operator ==(Object other) =>
      other is _GradientIconColorMapper &&
      kind == other.kind &&
      currentColor == other.currentColor &&
      listEquals(stops, other.stops);

  @override
  int get hashCode => Object.hash(kind, currentColor, Object.hashAll(stops));
}
