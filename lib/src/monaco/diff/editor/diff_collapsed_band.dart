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
//   * `DiffEditorPane` (the side-by-side editor renderer) renders it inside the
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
    required this.textStyle,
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
  final TextStyle textStyle;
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
  State<DiffCollapsedBandWidget> createState() => _DiffCollapsedBandWidgetState();
}

class _DiffCollapsedBandWidgetState extends State<DiffCollapsedBandWidget> {
  /// Height of the invisible top/bottom reveal strips; the centre stays the
  /// "unfold everything" target.
  double get _revealStripHeight => math.max(4, widget.metrics.lineHeight / 3);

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
    final double lineHeight = widget.metrics.lineHeight;
    final double labelFontSize = math.max(10, widget.metrics.fontSize - 1);
    final TextStyle labelStyle = widget.textStyle.copyWith(
      color: widget.theme.unchangedRegionForeground,
      fontSize: labelFontSize,
    );
    final bool persistent = band.fullyRevealed;
    final bool compact = band.compact;
    // Upstream compact disclosure variant (`variant: 'compact'`): the band
    // centre is a focusable `role=button` with `aria-expanded`, and breadcrumb
    // items are focusable buttons. The compact overlay (`compactMode`) has no
    // controls at all.
    final bool disclosure = widget.persistentCollapseControl && !compact;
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
      // 1:1: `CompactCollapsedCodeOverlayWidget` — a compact, non-interactive
      // "N hidden lines" overlay (12 px in upstream; the zone height keeps that,
      // clamped to the row height here so it never exceeds the placeholder).
      final double height = math.min(12, lineHeight);
      return Align(
        alignment: Alignment.center,
        child: SizedBox(
          width: double.infinity,
          height: height,
          child: IgnorePointer(
          child: Container(
            key: ValueKey<String>('diff-unchanged-band-${widget.side}'),
            decoration: BoxDecoration(
              color: widget.theme.unchangedRegionBackground,
              border: Border.symmetric(
                horizontal: BorderSide(color: widget.theme.border),
              ),
            ),
            padding: EdgeInsets.only(
              left: widget.showLineNumbers ? widget.gutterWidth : 0,
            ),
            alignment: Alignment.center,
            child: Text(
              visibleLabel,
              style: labelStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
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
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: activate,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: labelControl,
            ),
          ),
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

    // Structural note: `/cursor over the band` is asserted through the band
    // container's ancestor `MouseRegion`, so the pointing-hand region wraps the
    // keyed container (the previous in-pane overlay had the same nesting).
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Single tap unfolds (or collapses the persistent control). The label
        // separately binds double click (upstream `diff.hiddenLines.expandAll`:
        // "Double click to unfold"); keeping it on the label means the
        // top/bottom strips and breadcrumbs stay immediate (no double-tap arena
        // hold on them).
        onTap: activate,
        child: Container(
          key: ValueKey<String>('diff-unchanged-band-${widget.side}'),
          // 1:1: `.diff-hidden-lines .center` background + the two inset
          // shadows.
          decoration: BoxDecoration(
            color: widget.theme.unchangedRegionBackground,
            border: Border.symmetric(
              horizontal: BorderSide(color: widget.theme.border),
            ),
          ),
          child: Stack(
            children: <Widget>[
              // `style.css` `.monaco-editor .diff-hidden-lines .center`:
              //
              // ```css
              // box-shadow: inset 0 -5px 5px -7px var(--vscode-diffEditor-unchangedRegionShadow),
              //             inset 0 5px 5px -7px var(--vscode-diffEditor-unchangedRegionShadow);
              // ```
              //
              // Flutter decorations have no inset box-shadow, so the two inset
              // shadows become two short gradients anchored to the band's top
              // and bottom edges.
              ..._buildBandShadows(),
              Positioned.fill(
                // Monaco centres the label in the editor's *content* area: the
                // margin column is reserved for the fold control. Without the
                // left inset the label would drift left by half a gutter.
                child: Padding(
                  padding: EdgeInsets.only(
                    left: widget.showLineNumbers ? widget.gutterWidth : 0,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      // Both the label and the trail are flexible so a narrow
                      // pane never paints outside the band: the label
                      // ellipsizes only when a breadcrumb trail shares the
                      // row, and the trail scrolls horizontally when it has
                      // more items than fit.
                      Flexible(child: labelControl),
                      const SizedBox(width: 6),
                      // A painted chevron in a square the same height as the
                      // label is geometrically centred; the text glyph "⌄"
                      // sat on a different baseline and looked a couple of
                      // pixels high.
                      SizedBox(
                        width: labelFontSize,
                        height: labelFontSize,
                        child: CustomPaint(
                          key: ValueKey<String>(
                            'diff-unchanged-chevron-${widget.side}',
                          ),
                          painter: diffChevronPainter(
                            widget.theme.unchangedRegionForeground,
                            up: persistent,
                          ),
                        ),
                      ),
                      if (breadcrumbs.isNotEmpty) ...<Widget>[
                        const SizedBox(width: 8),
                        Text('|', style: labelStyle),
                        const SizedBox(width: 8),
                        Flexible(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: <Widget>[
                                for (
                                  int index = 0;
                                  index < breadcrumbs.length;
                                  index++
                                ) ...<Widget>[
                                  _buildBreadcrumbItem(
                                    band,
                                    breadcrumbs[index],
                                    index,
                                    labelStyle,
                                    focusable: disclosure,
                                  ),
                                  if (index != breadcrumbs.length - 1)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                      ),
                                      child: buildDiffBreadcrumbSeparator(
                                        size: labelFontSize + 1,
                                        color: widget
                                            .theme
                                            .unchangedRegionForeground,
                                      ),
                                    ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              // Upstream `hideUnchangedRegionsFeature.ts:319,352-353,388`
              // (`CollapsedCodeOverlayWidget` compact-control variant): the
              // fold/unfold icon painted in the line-number column
              // (`span.line-number-control`, absolutely positioned at
              // `lineNumbersLeft` / `lineNumbersWidth` inside `.first`, which
              // spans `layoutInfoContentLeft`). The port's compact-control
              // band keeps the whole band as the click target, so the icon is
              // informational (`aria-hidden`) and mirrors `isFullyRevealed`
              // (fold when fully revealed, unfold otherwise), like upstream's
              // `$(fold)` / `$(unfold)` label.
              if (disclosure && widget.showLineNumbers)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: widget.gutterWidth,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: Center(
                        child: CustomPaint(
                          key: ValueKey<String>(
                            'diff-unchanged-line-number-control-'
                            '${widget.side}',
                          ),
                          size: const Size(12, 12),
                          painter: diffChevronPainter(
                            widget.theme.unchangedRegionForeground,
                            up: persistent,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              // Upstream's `CollapsedCodeOverlayWidget` puts clickable strips
              // along the top and bottom of the overlay
              // (`diff.hiddenLines.top` / `.bottom`): clicking them reveals
              // only the top/bottom of the run (`showMoreAbove` /
              // `showMoreBelow`). The centre keeps this port's existing
              // "unfold the whole run" tap target.
              if (!persistent && widget.onRevealAbove != null)
                _buildRevealStrip(above: true, onTap: widget.onRevealAbove!),
              if (!persistent && widget.onRevealBelow != null)
                _buildRevealStrip(above: false, onTap: widget.onRevealBelow!),
            ],
          ),
        ),
      ),
    );
  }

  /// The two inset shadows of the unchanged-region overlay's centre row.
  ///
  /// 1:1 reference: `style.css`
  ///
  /// ```css
  /// .monaco-editor .diff-hidden-lines .center {
  ///   height: 24px;
  ///   box-shadow: inset 0 -5px 5px -7px var(--vscode-diffEditor-unchangedRegionShadow),
  ///               inset 0 5px 5px -7px var(--vscode-diffEditor-unchangedRegionShadow);
  /// }
  /// ```
  ///
  /// Flutter's `BoxDecoration` only draws *outer* shadows, so the two inset
  /// shadows become two gradients anchored to the band's top and bottom edges.
  /// The 5px length is clamped to half the band height and the `-7px` spread —
  /// which makes upstream's shadow a soft edge wash rather than an opaque bar —
  /// is emitted as the gradient's fade.
  List<Widget> _buildBandShadows() {
    final double bandHeight = widget.band.fullyRevealed
        ? 40
        : (widget.band.compact ? 12 : 24);
    final double shadowLength = math.min(5.0, bandHeight / 2);
    if (shadowLength <= 0) return const <Widget>[];
    final Color shadow = widget.theme.unchangedRegionShadow;
    final Color faded = shadow.withValues(alpha: 0);
    Widget gradient({required bool above}) => IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: above ? Alignment.topCenter : Alignment.bottomCenter,
            end: above ? Alignment.bottomCenter : Alignment.topCenter,
            colors: <Color>[shadow, faded],
          ),
        ),
      ),
    );
    return <Widget>[
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: shadowLength,
        child: gradient(above: true),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        height: shadowLength,
        child: gradient(above: false),
      ),
    ];
  }

  Widget _buildRevealStrip({
    required bool above,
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
      height: _revealStripHeight,
      child: Semantics(
        button: true,
        label: above ? 'Show more lines above' : 'Show more lines below',
        child: GestureDetector(
          key: ValueKey<String>(
            'diff-reveal-${above ? 'above' : 'below'}-${widget.side}-${widget.band.expandId}',
          ),
          behavior: HitTestBehavior.opaque,
          onTap: () => onTap(widget.band),
          onVerticalDragStart: (_) => _dragLineAccum = 0,
          onVerticalDragUpdate: (DragUpdateDetails details) {
            if (onRevealByLines == null) return;
            _dragLineAccum += details.delta.dy;
            final double lineHeight = widget.metrics.lineHeight;
            if (lineHeight <= 0) return;
            final int lines = (_dragLineAccum / lineHeight).truncate();
            if (lines == 0) return;
            _dragLineAccum -= lines * lineHeight;
            onRevealByLines(widget.band.expandId, above: above, deltaLines: lines);
          },
          onVerticalDragEnd: (_) => _dragLineAccum = 0,
          onVerticalDragCancel: () => _dragLineAccum = 0,
          child: const SizedBox.expand(),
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

/// The band's disclosure chevron, shared with the inline pane's overlay.
///
/// A painted chevron in a square the same height as the label is geometrically
/// centred, unlike the "⌄" glyph. `up` draws the "Collapse unchanged lines"
/// chevron for the persistent control.
CustomPainter diffChevronPainter(Color color, {required bool up}) =>
    _ChevronPainter(color, up: up);

class _ChevronPainter extends CustomPainter {
  const _ChevronPainter(this.color, {this.up = false});

  final Color color;

  /// Persistent collapse controls show an upward ("fold") chevron.
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final double from = up ? 0.62 : 0.38;
    final double to = up ? 0.38 : 0.62;
    final Path path = Path()
      ..moveTo(size.width * 0.2, size.height * from)
      ..lineTo(size.width * 0.5, size.height * to)
      ..lineTo(size.width * 0.8, size.height * from);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ChevronPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.up != up;
}
