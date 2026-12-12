import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../localization/semi_localizations.dart';
import '../../theme/semi_context_menu_theme.dart';
import '../../theme/semi_dropdown_theme_data.dart';
import '../../theme/semi_theme.dart';
import '../icon/semi_icon.dart';
import '../icon/semi_icons.dart';
import '../semi_menu_surface.dart';

// Local metrics, not generated CSS variable tokens: upstream Typography is
// plain DOM text and the browser owns selection, so there is no Semi token
// for the selection band, the handles or the menu gap.
abstract final class _Metrics {
  /// Selection band tint. Mirrors `_InputMetrics.selectionHighlight`
  /// (`semi_input.dart`): the Semi primary at 40% alpha.
  static const double selectionAlpha = 0.4;

  /// Touch handle box (the painted teardrop plus its interactive padding).
  static const double handleSize = 22;

  /// Gap between the selection edge and the menu (`kSemiContextMenuAnchorGap`
  /// is the pointer-anchored equivalent in `semi_context_menu.dart`).
  static const double menuGap = 4;

  /// Distance kept between the menu and the viewport edges (the default
  /// margin of `semiPositionAtPoint`).
  static const double menuMargin = 8;
}

/// Makes the text inside [child] selectable and copyable without Material.
///
/// This is a port extension: upstream Typography renders plain DOM text and
/// leaves selection to the browser, so there is no upstream behaviour to
/// mirror. The widget wraps [child] in a widgets-layer [SelectableRegion]:
///
/// * the selection menu is the [SemiMenuSurface]/[SemiMenuRow] pair shared
///   with [SemiContextMenu] and offers copy and select-all;
/// * the selection band uses the Semi primary, like [SemiInput];
/// * touch handles are painted without Material or Cupertino themes.
///
/// Selection needs an [Overlay] ancestor (asserted by [SelectableRegion]) and
/// keyboard shortcuts need the host's `DefaultTextEditingShortcuts`
/// ([SemiApp] provides both). On the web the framework hands right-click to
/// the browser's own menu unless the application disables it with
/// `BrowserContextMenu.disableContextMenu()`, in which case this menu shows.
class SemiTextSelection extends StatefulWidget {
  const SemiTextSelection({super.key, required this.child, this.onCopy});

  /// The subtree whose [Text] descendants become selectable.
  final Widget child;

  /// Called with the plain text handed to the system clipboard, for both the
  /// selection menu and the platform copy shortcut.
  ///
  /// Fires when the copy is triggered; the clipboard write itself is
  /// asynchronous. It is not called when nothing is selected.
  final ValueChanged<String>? onCopy;

  @override
  State<SemiTextSelection> createState() => _SemiTextSelectionState();
}

class _SemiTextSelectionState extends State<SemiTextSelection> {
  late final Action<CopySelectionTextIntent> _copyAction =
      _SemiCopySelectionAction(this);

  /// Plain text of the current selection. [SelectableRegionState] does not
  /// expose its selected content, so it is tracked through
  /// [SelectableRegion.onSelectionChanged], which the region reports after
  /// every selection change.
  String _selectedText = '';

  void _handleSelectionChanged(SelectedContent? content) {
    _selectedText = content?.plainText ?? '';
  }

  /// Copy row: the region's own button item keeps the per-platform follow-up
  /// (clear the selection on Android, hide the menu elsewhere).
  void _copyFromMenu(ContextMenuButtonItem item) {
    final String text = _selectedText;
    item.onPressed?.call();
    if (text.isNotEmpty) widget.onCopy?.call(text);
  }

  Widget _buildMenu(
    BuildContext context,
    SelectableRegionState region,
    SemiResolvedDropdownThemeData theme,
    SemiLocalizations l10n,
  ) {
    // Consumed once: reading `contextMenuAnchors` clears the right-click point.
    final TextSelectionToolbarAnchors anchors = region.contextMenuAnchors;
    ContextMenuButtonItem? copy;
    ContextMenuButtonItem? selectAll;
    for (final ContextMenuButtonItem item in region.contextMenuButtonItems) {
      if (item.type == ContextMenuButtonType.copy) {
        copy = item;
      } else if (item.type == ContextMenuButtonType.selectAll) {
        selectAll = item;
      }
    }
    final ContextMenuButtonItem? copyItem = copy;
    final ContextMenuButtonItem? selectAllItem = selectAll;
    return TapRegion(
      // The region, its handles and the menu wrapper all use this group, so
      // only presses outside all of them dismiss the menu.
      groupId: SelectableRegion,
      onTapOutside: (_) => region.hideToolbar(),
      child: CustomSingleChildLayout(
        // The framework's toolbar wrapper puts this subtree at the global
        // origin, so the global anchors can be used as-is.
        delegate: _SemiSelectionMenuLayout(
          above: anchors.primaryAnchor - const Offset(0, _Metrics.menuGap),
          below:
              (anchors.secondaryAnchor ?? anchors.primaryAnchor) +
              const Offset(0, _Metrics.menuGap),
        ),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          role: SemanticsRole.menu,
          child: SemiMenuSurface(
            theme: theme,
            scrollable: false,
            children: <Widget>[
              SemiMenuRow(
                theme: theme,
                name: l10n.typographyCopy,
                icon: const SemiIcon(
                  SemiIcons.copy,
                  excludeFromSemantics: true,
                ),
                role: SemanticsRole.menuItem,
                disabled: copyItem == null,
                onTap: copyItem == null ? null : () => _copyFromMenu(copyItem),
              ),
              SemiMenuRow(
                theme: theme,
                name: l10n.typographySelectAll,
                role: SemanticsRole.menuItem,
                disabled: selectAllItem == null,
                onTap: selectAllItem?.onPressed,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color selectionColor = SemiTheme.of(context).colors.colorPrimary
        .withValues(alpha: _Metrics.selectionAlpha);
    // Resolved here rather than in the menu builder: the menu lives in the
    // root overlay, which only carries the themes captured at show time.
    final SemiResolvedDropdownThemeData theme = SemiContextMenuTheme.resolve(
      context,
    );
    final SemiLocalizations l10n = SemiLocalizations.of(context);
    return DefaultSelectionStyle(
      selectionColor: selectionColor,
      child: Actions(
        // The region registers its copy action as overridable, so this entry
        // replaces it for shortcuts; `callingAction` is the region's own copy.
        actions: <Type, Action<Intent>>{CopySelectionTextIntent: _copyAction},
        child: SelectableRegion(
          selectionControls: semiTextSelectionControls,
          contextMenuBuilder: (context, region) =>
              _buildMenu(context, region, theme, l10n),
          onSelectionChanged: _handleSelectionChanged,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Overrides the region's copy shortcut so [SemiTextSelection.onCopy] also
/// fires for keyboard copies. `callingAction` is the region's default copy.
class _SemiCopySelectionAction extends Action<CopySelectionTextIntent> {
  _SemiCopySelectionAction(this._owner);

  final _SemiTextSelectionState _owner;

  @override
  Object? invoke(CopySelectionTextIntent intent) {
    final String text = _owner._selectedText;
    // Nothing selected: the region's own action would replace the clipboard
    // contents with an empty string, so the shortcut does nothing instead.
    if (text.isEmpty) return null;
    final Action<CopySelectionTextIntent>? regionCopy = callingAction;
    if (regionCopy != null) {
      regionCopy.invoke(intent);
    } else {
      // Invoked on this scope directly instead of through the region's action.
      Clipboard.setData(ClipboardData(text: text));
    }
    _owner.widget.onCopy?.call(text);
    return null;
  }
}

/// Puts the menu above [above] when it fits there, below [below] otherwise,
/// and keeps it inside the viewport. `semiPositionAtPoint` is the
/// pointer-anchored equivalent in `semi_anchor_popup.dart`.
class _SemiSelectionMenuLayout extends SingleChildLayoutDelegate {
  const _SemiSelectionMenuLayout({required this.above, required this.below});

  final Offset above;
  final Offset below;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final double maxLeft = math.max(
      _Metrics.menuMargin,
      size.width - childSize.width - _Metrics.menuMargin,
    );
    final double maxTop = math.max(
      _Metrics.menuMargin,
      size.height - childSize.height - _Metrics.menuMargin,
    );
    final double top = above.dy - childSize.height >= _Metrics.menuMargin
        ? above.dy - childSize.height
        : below.dy;
    return Offset(
      (above.dx - childSize.width / 2).clamp(_Metrics.menuMargin, maxLeft),
      top.clamp(_Metrics.menuMargin, maxTop),
    );
  }

  @override
  bool shouldRelayout(_SemiSelectionMenuLayout oldDelegate) =>
      oldDelegate.above != above || oldDelegate.below != below;
}

/// Selection handles for [SemiTextSelection] (no Material or Cupertino
/// dependency). The mixin leaves the menu to `contextMenuBuilder`.
final TextSelectionControls semiTextSelectionControls =
    _SemiTextSelectionControls();

class _SemiTextSelectionControls extends TextSelectionControls
    with TextSelectionHandleControls {
  /// Desktop has no handles; touch platforms get the teardrop below.
  bool get _showsHandles => switch (defaultTargetPlatform) {
    TargetPlatform.android ||
    TargetPlatform.fuchsia ||
    TargetPlatform.iOS => true,
    TargetPlatform.linux ||
    TargetPlatform.macOS ||
    TargetPlatform.windows => false,
  };

  @override
  Size getHandleSize(double textLineHeight) =>
      _showsHandles ? const Size.square(_Metrics.handleSize) : Size.zero;

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) {
    if (!_showsHandles) return Offset.zero;
    return switch (type) {
      TextSelectionHandleType.collapsed => const Offset(
        _Metrics.handleSize / 2,
        -4,
      ),
      TextSelectionHandleType.left => const Offset(_Metrics.handleSize, 0),
      TextSelectionHandleType.right => Offset.zero,
    };
  }

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) {
    if (!_showsHandles) return const SizedBox.shrink();
    final Widget handle = SizedBox.square(
      dimension: _Metrics.handleSize,
      child: CustomPaint(
        painter: _SemiSelectionHandlePainter(
          color: SemiTheme.of(context).colors.colorPrimary,
        ),
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.translucent,
        ),
      ),
    );
    // The teardrop points up-left; rotate it to the selection edge it marks.
    return switch (type) {
      TextSelectionHandleType.left => Transform.rotate(
        angle: math.pi / 2,
        child: handle,
      ),
      TextSelectionHandleType.right => handle,
      TextSelectionHandleType.collapsed => Transform.rotate(
        angle: math.pi / 4,
        child: handle,
      ),
    };
  }
}

/// A circle with a square in its top-left quadrant, so the tip sits on the
/// handle's top-left corner (the point the overlay aligns with the selection).
class _SemiSelectionHandlePainter extends CustomPainter {
  const _SemiSelectionHandlePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double radius = size.width / 2;
    final Path path = Path()
      ..addOval(Rect.fromCircle(center: Offset(radius, radius), radius: radius))
      ..addRect(Rect.fromLTWH(0, 0, radius, radius));
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SemiSelectionHandlePainter oldDelegate) =>
      oldDelegate.color != color;
}
