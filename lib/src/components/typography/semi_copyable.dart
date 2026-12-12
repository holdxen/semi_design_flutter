import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../localization/semi_localizations.dart';
import '../../theme/semi_icon_theme.dart';
import '../../theme/semi_typography_theme.dart';
import '../../theme/semi_typography_theme_data.dart';
import '../icon/semi_icon.dart';
import '../icon/semi_icons.dart';
import '../semi_tooltip.dart';

/// Called after a copy attempt with the text that was copied and whether the
/// clipboard write succeeded (upstream `onCopy(e, content, res)`).
typedef SemiCopyCallback = void Function(String content, bool success);

/// Builds the whole copy affordance (upstream `render(copied, doCopy, config)`).
typedef SemiCopyableBuilder = Widget Function(
  BuildContext context,
  bool copied,
  VoidCallback doCopy,
);

/// Upstream `CopyableConfig` (`packages/semi-ui/typography/title.tsx`), the
/// object form of `SemiText.copyable`.
@immutable
class SemiCopyableConfig {
  const SemiCopyableConfig({
    this.content,
    this.copyTip,
    this.successTip,
    this.icon,
    this.onCopy,
    this.builder,
    this.duration = const Duration(seconds: 3),
  });

  /// Text written to the clipboard; defaults to the text of the component.
  final String? content;

  /// Tooltip content of the copy icon (upstream `copyTip`); defaults to the
  /// localized "复制".
  final Widget? copyTip;

  /// Replaces the default tick and "复制成功" after a successful copy.
  final Widget? successTip;

  /// Replaces the default copy icon.
  final Widget? icon;

  /// Called after the clipboard write, with the copied text and its result.
  final SemiCopyCallback? onCopy;

  /// Replaces the whole affordance; [SemiCopyableBuilder]'s `doCopy` triggers
  /// the same copy.
  final SemiCopyableBuilder? builder;

  /// How long the success state stays (upstream `duration`, 3 seconds).
  final Duration duration;
}

/// Trailing copy affordance of the typography components: a copy icon that
/// writes [text] to the clipboard and shows a success state for
/// [SemiCopyableConfig.duration].
///
/// Port of upstream `packages/semi-ui/typography/copyable.tsx`. The tooltip
/// needs an [Overlay] ancestor when it is shown (`SemiApp` provides one).
class SemiCopyable extends StatefulWidget {
  const SemiCopyable({
    super.key,
    required this.text,
    this.config = const SemiCopyableConfig(),
    this.style,
  });

  /// The text shown by the typography; copied unless
  /// [SemiCopyableConfig.content] is set.
  final String text;

  final SemiCopyableConfig config;

  /// Resolved style of the text. The default icon takes its color, the
  /// success label its font.
  final TextStyle? style;

  @override
  State<SemiCopyable> createState() => _SemiCopyableState();
}

class _SemiCopyableState extends State<SemiCopyable> {
  bool _copied = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    final String content = widget.config.content ?? widget.text;
    bool success = true;
    try {
      await Clipboard.setData(ClipboardData(text: content));
    } catch (_) {
      success = false;
    }
    widget.config.onCopy?.call(content, success);
    // Upstream shows the success tip regardless of the result; a failed write
    // leaves the icon in place instead.
    if (!success || !mounted) return;
    _timer?.cancel();
    setState(() => _copied = true);
    _timer = Timer(widget.config.duration, () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final SemiCopyableConfig config = widget.config;
    if (config.builder != null) {
      return config.builder!(context, _copied, _copy);
    }
    final SemiResolvedTypographyThemeData t = SemiTypographyTheme.resolve(
      context,
    );
    final SemiLocalizations l10n = SemiLocalizations.of(context);
    final EdgeInsets inner = t.copyIconPadding;
    return Padding(
      // Upstream `margin-left` flips to the inline start in RTL (rtl.scss).
      padding: EdgeInsetsDirectional.fromSTEB(
        t.copyIconMarginLeft + inner.left,
        inner.top,
        inner.right,
        inner.bottom,
      ),
      child: _copied
          ? (config.successTip ?? _buildSuccessTip(t, l10n))
          : SemiTooltip(
              content: config.copyTip ?? Text(l10n.typographyCopy),
              child: _buildCopyButton(l10n),
            ),
    );
  }

  Widget _buildCopyButton(SemiLocalizations l10n) {
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _copy();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        label: l10n.typographyCopy,
        onTap: _copy,
        excludeSemantics: true,
        child: GestureDetector(
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onTap: _copy,
          child: SemiIconTheme(
            data: SemiIconThemeData(color: widget.style?.color),
            child:
                widget.config.icon ??
                const SemiIcon(SemiIcons.copy, excludeFromSemantics: true),
          ),
        ),
      ),
    );
  }

  Widget _buildSuccessTip(
    SemiResolvedTypographyThemeData t,
    SemiLocalizations l10n,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        SemiIconTheme(
          data: SemiIconThemeData(color: t.copiedIconColor),
          child: const SemiIcon(SemiIcons.tick, excludeFromSemantics: true),
        ),
        SizedBox(width: t.iconPrefixMarginRight),
        Flexible(
          child: Text(
            l10n.typographyCopied,
            style: widget.style?.copyWith(color: t.copiedTextColor),
          ),
        ),
      ],
    );
  }
}
