// The "N hidden lines" collapsed-unchanged-region overlay widget.
//
// 1:1 reference: VS Code `bfbf12b35b9` (1.148.0),
// `src/vs/editor/browser/widget/diffEditor/features/hideUnchangedRegionsFeature.ts`
// (`CollapsedCodeOverlayWidget`) plus the stylesheet rules in
// `src/vs/editor/browser/widget/diffEditor/style.css`:
//
//   * `.monaco-editor .diff-hidden-lines .center` — the label/centre row, 24px
//     tall with the two inset `diffEditor.unchangedRegionShadow` shadows;
//   * `.diff-hidden-lines .top` / `.bottom` — the clickable reveal strips
//     (`showMoreAbove` / `showMoreBelow`) above/below the centre;
//   * `.diff-hidden-lines div.breadcrumb-item` — the outline breadcrumb trail
//     (`_modifiedOutlineSource`), rendered inside the centre row;
//   * the `variant: 'compact'` disclosure control (`disclosure-toggle`) and its
//     keyboard semantics.
//
// This widget is shared by both pane implementations:
//
//   * `DiffPane` (the inline/unified renderer) places it as a `Positioned`
//     overlay of one row in the synthetic display document;
//   * `DiffEditorPane` (the model-backed renderer) renders it inside the
//     collapsed band's **placeholder view zone** (`PlaceholderViewZone` in
//     upstream), whose height is 24 (band), 40 (compact control) or 12 (compact
//     overlay).
//
// Widget keys are kept identical to the previous in-pane implementation
// (`diff-unchanged-band-$side`, `diff-reveal-above-$side-$expandId`, ...) so the
// existing interaction tests keep addressing the same controls.

import 'dart:math' as math;

import 'package:flutter/services.dart'
    show KeyDownEvent, KeyEvent, LogicalKeyboardKey, SystemMouseCursors;
import 'package:flutter/widgets.dart';

import '../../codicon/codicon_data.dart';
import '../../codicon/codicon_widget.dart';
import '../../editor_view/editor_line_metrics.dart';
import 'diff_breadcrumb_icons.dart';
import 'diff_breadcrumbs.dart';
import 'diff_theme.dart';
import 'diff_view_model.dart';

class DiffCollapsedBandWidget extends StatefulWidget {
  const DiffCollapsedBandWidget({
    super.key,
    required this.band,
    required this.side,
    required this.metrics,
    required this.theme,
    required this.showLineNumbers,
    required this.gutterWidth,
    required this.persistentCollapseControl,
    required this.onExpand,
    this.onCollapse,
    this.onRevealAbove,
    this.onRevealBelow,
    this.onRevealByLines,
    this.breadcrumbsSource,
    this.onBreadcrumbTap,
  });

  /// The band's model (hidden ranges, reveal window, expansion id).
  final DiffCollapsedBand band;

  /// `original` / `modified` / `unified` — used for widget keys only.
  final String side;

  final EditorLineMetrics metrics;
  final SemiDiffTheme theme;

  /// Whether the gutter occupies [gutterWidth] on the left (the label is
  /// centred in the editor's *content* area like Monaco's overlay).
  final bool showLineNumbers;
  final double gutterWidth;

  /// `compactControl` variant: keep a "Collapse unchanged lines" disclosure
  /// control after the run was fully revealed.
  final bool persistentCollapseControl;

  final void Function(int expandId) onExpand;
  final void Function(int expandId)? onCollapse;
  final void Function(DiffCollapsedBand band)? onRevealAbove;
  final void Function(DiffCollapsedBand band)? onRevealBelow;
  final void Function(
    int expandId, {
    required bool above,
    required int deltaLines,
  })?
  onRevealByLines;

  final DiffEditorBreadcrumbsSource? breadcrumbsSource;
  final void Function(DiffCollapsedBand band, DiffBreadcrumbItem item)?
  onBreadcrumbTap;

  @override
  State<DiffCollapsedBandWidget> createState() =>
      _DiffCollapsedBandWidgetState();
}

class _DiffCollapsedBandWidgetState extends State<DiffCollapsedBandWidget> {
  bool _centerHovered = false;
  bool _centerFocused = false;

  /// Fractional vertical drag distance accumulated on a reveal strip.
  double _dragLineAccum = 0;

  /// Focusable compact-disclosure targets, keyed by side + band id, so the
  /// disclosure keeps focus when its collapsed/expanded state rebuilds.
  final Map<String, FocusNode> _bandFocusNodes = <String, FocusNode>{};
  final Map<String, FocusNode> _breadcrumbFocusNodes = <String, FocusNode>{};

  FocusNode _bandFocusNode(String side, int id) => _bandFocusNodes.putIfAbsent(
    '$side:$id',
    () => FocusNode(debugLabel: 'DiffBand-$side-$id'),
  );

  FocusNode _breadcrumbFocusNode(String side, int id, int index) =>
      _breadcrumbFocusNodes.putIfAbsent(
        '$side:$id:$index',
        () => FocusNode(debugLabel: 'DiffBreadcrumb-$side-$id-$index'),
      );

  @override
  void dispose() {
    for (final FocusNode node in _bandFocusNodes.values) {
      node.dispose();
    }
    for (final FocusNode node in _breadcrumbFocusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final DiffCollapsedBand band = widget.band;
    final bool persistent = band.fullyRevealed;
    final bool compact = band.compact;
    // Upstream compact disclosure variant (`variant: 'compact'`): the band
    // centre is a focusable `role=button` with `aria-expanded`, and breadcrumb
    // items are focusable buttons. The compact overlay (`compactMode`) has no
    // controls at all.
    final bool disclosure = widget.persistentCollapseControl && !compact;
    final bool centerActive = _centerHovered || _centerFocused;
    final double labelFontSize = compact || disclosure ? 11 : 13;
    final TextStyle labelStyle = TextStyle(
      color: compact
          ? widget.theme.codeLensForeground
          : disclosure
          ? (centerActive
                ? widget.theme.disclosureHoverForeground
                : widget.theme.disclosureForeground)
          : widget.theme.unchangedRegionForeground,
      fontSize: labelFontSize,
      height:
          (compact
              ? 11
              : disclosure
              ? 16
              : 14) /
          labelFontSize,
    );
    final String visibleLabel = persistent
        ? 'Collapse unchanged lines'
        : '${band.hiddenLineCount} hidden lines';
    final String semanticLabel = disclosure
        ? (persistent
              ? 'Collapse unchanged lines'
              : 'Show ${band.hiddenLineCount} hidden lines')
        : visibleLabel;
    final FocusNode? disclosureFocus = disclosure
        ? _bandFocusNode(widget.side, band.expandId)
        : null;

    if (compact) {
      // Compact mode is an 11px CodeLens-style divider in a 12px view zone.
      final Color rule = widget.theme.codeLensForeground.withValues(alpha: 0.5);
      return Align(
        alignment: Alignment.topCenter,
        child: IgnorePointer(
          child: SizedBox(
            key: ValueKey<String>('diff-unchanged-band-${widget.side}'),
            height: 11,
            child: Row(
              children: <Widget>[
                SizedBox(width: 20, child: _rule(rule)),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      visibleLabel,
                      style: labelStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                Expanded(child: _rule(rule)),
              ],
            ),
          ),
        ),
      );
    }

    // Upstream's `CollapsedCodeOverlayWidget` queries the **modified** hidden
    // range against the modified outline for every overlay, including the one
    // on the original pane (`hideUnchangedRegionsFeature.ts`: both widgets read
    // `_unchangedRegion.getHiddenModifiedRange(reader)`). The inline pane has
    // no separate original overlay either, so it also uses the modified range.
    final LineRange? hiddenRange = band.hiddenModifiedRange;
    final DiffEditorBreadcrumbsSource? source = widget.breadcrumbsSource;
    final List<DiffBreadcrumbItem> breadcrumbs =
        persistent || source == null || hiddenRange == null
        ? const <DiffBreadcrumbItem>[]
        : source.getBreadcrumbItems(hiddenRange);

    void activate({bool fromKeyboard = false}) {
      if (!fromKeyboard && disclosure && disclosureFocus != null) {
        disclosureFocus.requestFocus();
      }
      if (persistent) {
        final ValueChanged<int>? onCollapse = widget.onCollapse;
        if (onCollapse != null) {
          onCollapse(band.expandId);
        } else {
          widget.onExpand(band.expandId);
        }
      } else {
        widget.onExpand(band.expandId);
      }
    }

    KeyEventResult handleDisclosureKey(FocusNode node, KeyEvent event) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      final LogicalKeyboardKey key = event.logicalKey;
      if (key != LogicalKeyboardKey.enter &&
          key != LogicalKeyboardKey.numpadEnter &&
          key != LogicalKeyboardKey.space) {
        return KeyEventResult.ignored;
      }
      final bool hadFocus = disclosureFocus?.hasFocus ?? false;
      activate(fromKeyboard: true);
      if (hadFocus) {
        // The disclosure control stays in place across collapse/expand
        // (compact variant), so keep keyboard focus on it after the rebuild.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) disclosureFocus?.requestFocus();
        });
      }
      return KeyEventResult.handled;
    }

    Widget labelControl = Text(
      visibleLabel,
      style: labelStyle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (disclosure) {
      labelControl = Focus(
        key: ValueKey<String>('diff-unchanged-disclosure-${widget.side}'),
        focusNode: disclosureFocus,
        onKeyEvent: handleDisclosureKey,
        child: Semantics(
          button: true,
          expanded: persistent,
          label: semanticLabel,
          excludeSemantics: true,
          onTap: activate,
          child: labelControl,
        ),
      );
    } else {
      labelControl = Semantics(
        button: true,
        label: semanticLabel,
        excludeSemantics: true,
        onTap: activate,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: activate,
          child: labelControl,
        ),
      );
    }

    final Widget labels = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Flexible(child: labelControl),
        if (breadcrumbs.isNotEmpty) ...<Widget>[
          Text(disclosure ? ' · ' : '  |  ', style: labelStyle),
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (int index = 0; index < breadcrumbs.length; index++) ...[
                    _buildBreadcrumbItem(
                      band,
                      breadcrumbs[index],
                      index,
                      labelStyle,
                      focusable: disclosure,
                    ),
                    if (index != breadcrumbs.length - 1)
                      buildDiffBreadcrumbSeparator(
                        size: 16,
                        color: labelStyle.color!,
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
    final double gutter = widget.showLineNumbers ? widget.gutterWidth : 0;
    final Widget foldIcon = CodiconIcon(
      persistent ? Codicon.fold : Codicon.unfold,
      key: ValueKey<String>(
        'diff-unchanged-${disclosure ? 'line-number-control' : 'unfold'}-'
        '${widget.side}',
      ),
      size: 16,
      color: labelStyle.color,
    );
    final Widget content = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double inset = gutter.clamp(0.0, constraints.maxWidth);
        return Row(
          children: <Widget>[
            if (inset > 0)
              SizedBox(
                width: inset,
                child: Center(child: foldIcon),
              )
            else if (!disclosure)
              SizedBox(
                width: math.min(20, constraints.maxWidth),
                child: foldIcon,
              ),
            Expanded(
              child: disclosure
                  ? Row(
                      children: <Widget>[
                        Expanded(child: _rule(widget.theme.disclosureRule)),
                        Flexible(
                          flex: 8,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: labels,
                          ),
                        ),
                        Expanded(child: _rule(widget.theme.disclosureRule)),
                      ],
                    )
                  : Center(child: labels),
            ),
          ],
        );
      },
    );
    Widget center = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: disclosure ? (_) => setState(() => _centerHovered = true) : null,
      onExit: disclosure ? (_) => setState(() => _centerHovered = false) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: activate,
        child: Container(
          key: ValueKey<String>('diff-unchanged-band-${widget.side}'),
          decoration: BoxDecoration(
            color: disclosure
                ? (centerActive
                      ? widget.theme.disclosureHoverBackground
                      : const Color(0x00000000))
                : widget.theme.unchangedRegionBackground,
            borderRadius: disclosure ? BorderRadius.circular(6) : null,
          ),
          foregroundDecoration: disclosure && _centerFocused
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: widget.theme.focusBorder),
                )
              : null,
          clipBehavior: Clip.hardEdge,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (!disclosure)
                IgnorePointer(
                  child: CustomPaint(
                    painter: _BandInsetShadow(
                      widget.theme.unchangedRegionShadow,
                    ),
                  ),
                ),
              content,
            ],
          ),
        ),
      ),
    );
    if (disclosure) {
      center = Focus(
        canRequestFocus: false,
        onFocusChange: (bool value) => setState(() => _centerFocused = value),
        child: center,
      );
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // The disclosure is an 8/24/8 grid. The classic control has a single
        // 24px background, with reveal handles over its top and bottom edges.
        final double edge = math.min(
          disclosure ? 8 : 6,
          constraints.maxHeight / 3,
        );
        return Stack(
          children: <Widget>[
            Positioned.fill(
              left: disclosure ? 10 : 0,
              right: disclosure ? 10 : 0,
              top: disclosure ? edge : 0,
              bottom: disclosure ? edge : 0,
              child: center,
            ),
            if ((!persistent || disclosure) && widget.onRevealAbove != null)
              _buildRevealStrip(
                above: true,
                height: edge,
                onTap: widget.onRevealAbove!,
              ),
            if ((!persistent || disclosure) && widget.onRevealBelow != null)
              _buildRevealStrip(
                above: false,
                height: edge,
                onTap: widget.onRevealBelow!,
              ),
          ],
        );
      },
    );
  }

  Widget _rule(Color color) => Center(
    child: ColoredBox(
      color: color,
      child: const SizedBox(width: double.infinity, height: 1),
    ),
  );

  Widget _buildRevealStrip({
    required bool above,
    required double height,
    required void Function(DiffCollapsedBand band) onTap,
  }) {
    final void Function(
      int expandId, {
      required bool above,
      required int deltaLines,
    })?
    onRevealByLines = widget.onRevealByLines;
    return Positioned(
      left: 0,
      right: 0,
      top: above ? 0 : null,
      bottom: above ? null : 0,
      height: height,
      child: Semantics(
        button: true,
        label: above ? 'Show more lines above' : 'Show more lines below',
        child: GestureDetector(
          key: ValueKey<String>(
            'diff-reveal-${above ? 'above' : 'below'}-${widget.side}-${widget.band.expandId}',
          ),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (widget.band.fullyRevealed) {
              widget.onCollapse?.call(widget.band.expandId);
            } else {
              onTap(widget.band);
            }
          },
          onVerticalDragStart: (_) => _dragLineAccum = 0,
          onVerticalDragUpdate: (DragUpdateDetails details) {
            if (onRevealByLines == null) return;
            _dragLineAccum += details.delta.dy;
            final double lineHeight = widget.metrics.lineHeight;
            if (lineHeight <= 0) return;
            final int lines = (_dragLineAccum / lineHeight).truncate();
            if (lines == 0) return;
            _dragLineAccum -= lines * lineHeight;
            onRevealByLines(
              widget.band.expandId,
              above: above,
              deltaLines: lines,
            );
          },
          onVerticalDragEnd: (_) => _dragLineAccum = 0,
          onVerticalDragCancel: () => _dragLineAccum = 0,
          child: _RevealHandle(
            cursor: widget.band.fullyRevealed
                ? SystemMouseCursors.click
                : (above
                          ? widget.band.revealedTop
                          : widget.band.revealedBottom) >
                      0
                ? SystemMouseCursors.resizeUpDown
                : above
                ? SystemMouseCursors.resizeDown
                : SystemMouseCursors.resizeUp,
            color: widget.theme.focusBorder,
          ),
        ),
      ),
    );
  }

  Widget _buildBreadcrumbItem(
    DiffCollapsedBand band,
    DiffBreadcrumbItem item,
    int index,
    TextStyle style, {
    bool focusable = false,
  }) {
    final double iconSize = (style.fontSize ?? 12) + 2;
    final Widget? icon = buildDiffBreadcrumbKindIcon(
      item.kind,
      key: ValueKey<String>(
        'diff-breadcrumb-icon-${widget.side}-${band.expandId}-$index',
      ),
      size: iconSize,
      color: style.color,
    );
    final Widget label = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        if (icon != null) ...<Widget>[icon, const SizedBox(width: 3)],
        Text(item.name, style: style),
      ],
    );
    final Widget keyed = KeyedSubtree(
      key: ValueKey<String>(
        'diff-breadcrumb-${widget.side}-${band.expandId}-$index',
      ),
      child: label,
    );
    final void Function(DiffCollapsedBand band, DiffBreadcrumbItem item)?
    onTap = widget.onBreadcrumbTap;
    if (onTap == null) return keyed;
    final Widget tappable = Semantics(
      button: true,
      label: 'Go to ${item.name}',
      excludeSemantics: true,
      onTap: () => onTap(band, item),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(band, item),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: keyed,
        ),
      ),
    );
    if (!focusable) return tappable;
    // Upstream compact variant: `div.breadcrumb-item` is `tabIndex=0`,
    // `role=button`, `aria-label="Go to {name}"` and activates on Enter/Space.
    final FocusNode node = _breadcrumbFocusNode(
      widget.side,
      band.expandId,
      index,
    );
    return Focus(
      key: ValueKey<String>(
        'diff-breadcrumb-focus-${widget.side}-${band.expandId}-$index',
      ),
      focusNode: node,
      onKeyEvent: (FocusNode focusNode, KeyEvent event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final LogicalKeyboardKey key = event.logicalKey;
        if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter ||
            key == LogicalKeyboardKey.space) {
          onTap(band, item);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: tappable,
    );
  }
}

/// CSS inset shadow with a 5px offset and -7px spread: the unblurred
/// edges sit 2px outside the band rather than starting fully opaque inside it.
class _BandInsetShadow extends CustomPainter {
  const _BandInsetShadow(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect bounds = Offset.zero & size;
    final Paint paint = Paint()
      ..color = color
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5);
    canvas.save();
    canvas.clipRect(bounds);
    canvas.drawRect(Rect.fromLTRB(-10, -20, size.width + 10, -2), paint);
    canvas.drawRect(
      Rect.fromLTRB(-10, size.height + 2, size.width + 10, size.height + 20),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BandInsetShadow oldDelegate) =>
      oldDelegate.color != color;
}

class _RevealHandle extends StatefulWidget {
  const _RevealHandle({required this.cursor, required this.color});

  final MouseCursor cursor;
  final Color color;

  @override
  State<_RevealHandle> createState() => _RevealHandleState();
}

class _RevealHandleState extends State<_RevealHandle> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: widget.cursor,
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: Listener(
      onPointerDown: (_) => setState(() => _pressed = true),
      onPointerUp: (_) => setState(() => _pressed = false),
      onPointerCancel: (_) => setState(() => _pressed = false),
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          height: 4,
          width: double.infinity,
          color: widget.color.withValues(
            alpha: _hovered || _pressed ? widget.color.a : 0,
          ),
        ),
      ),
    ),
  );
}
