// Marker navigation widget (`contrib/gotoError/browser/gotoErrorWidget.ts`).
//
// This is the view half of the gotoError contribution: the popup
// (`MarkerNavigationWidget`, a `PeekViewWidget` zone widget upstream) plus the
// `MessageWidget` it hosts. The data half (`MarkerController.navigate` /
// `showAtMarker`, `MarkerList`) lives in `controller/marker_navigation.dart`.
//
// Upstream shape reproduced here:
//   * `PeekViewWidget` with `showArrow: true`, `showFrame: true`,
//     `isAccessible: true`, `frameWidth: 1`; frame and arrow are painted with
//     `editorMarkerNavigation{Error,Warning,Info}.background` and the head with
//     `.headerBackground`, while the body uses `editorMarkerNavigation.background`;
//   * head: severity codicon (`SeverityIcon.className` → `error` / `warning` /
//     `info`, hint maps through `Severity.Ignore` to the info icon), file
//     basename title (`peekViewTitleLabel.foreground`), the
//     "`{0} of {1} problem(s)`" description (`peekViewTitleDescription.foreground`),
//     and the `TitleMenu` next/previous actions (`arrowDown` / `arrowUp`);
//   * body (`MessageWidget`): the message split into lines, a `.details` span
//     with `source` and `code` (`(code)` text, or an `a.code-link` whose click
//     opens `code.target`), then the `relatedInformation` block
//     (`filename(startLine, startColumn): message` links that open the related
//     resource);
//   * `showStale()`: the `stale` class (upstream `.marker-widget > .stale`
//     paints at `opacity: 0.6` and italic).
//
// Anchor tracking (`ZoneWidget`):
//   * `ZoneWidget.show(range, height)` stores the anchor range in
//     `_positionMarkerId`, an `IEditorDecorationsCollection` with
//     `ModelDecorationOptions.EMPTY` (default stickiness
//     `AlwaysGrowsWhenTypingAtEdges`), and its `position` getter returns
//     `_positionMarkerId.getRange(0)?.getStartPosition()`;
//   * `PeekViewWidget.showAtMarker` calls `super.show(position, ...)` with a
//     collapsed position, and the marker popup keeps the default
//     `keepEditorSelection: false`, so `ZoneWidget._showImpl` also runs
//     `editor.setSelection(where)`.
// The popup is therefore anchored at a *tracked* position: editing above it
// moves the anchor with the text, the anchor only disappears when its range is
// deleted. [MarkerNavigationAnchor] reproduces that decoration layer on top of
// the document's `setTrackedRange`, and the editor view keeps it alive for the
// lifetime of the popup (set on show, cleared on close / model change /
// dispose).
//
// Deviation: this port's data half (`MarkerList.find`) keys its marker-change
// lookup on the position recorded by the last navigation instead of the
// decoration range, so an edit between navigations does not re-point the popup
// by itself (upstream's `gotoError.ts` passes `this._widget.position` here).
//
// Deviations: the popup is an overlay inside the editor viewport instead of a
// view zone, so it is positioned below the anchor line (or above it when the
// viewport has no room below) instead of pushing the following lines down, and
// the message/related block is not clipped to the upstream 17-line scroll
// height (`markerNavigationHeightInLines` still reports that upstream budget);
// the arrow therefore points up when placed below and down when placed above.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../codicon/codicon_widget.dart';
import '../controller/marker_navigation.dart';
import '../language/marker_service.dart';
import '../textbuffer/document.dart';
import '../textbuffer/interval_tree.dart' show TrackedRangeStickiness;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'semi_code_view.dart' show SemiCodeTheme;

/// `IMarkerData['code']` object form: `{ value, target }`.
///
/// Upstream `MessageWidget.update` renders a string code as `(code)` text and
/// this object form as a link whose click calls `openerService.open(code.target)`.
class MarkerCodeLink {
  const MarkerCodeLink({required this.value, required this.target});

  /// Code shown inside the parentheses (`code.value`).
  final String value;

  /// Resource the `a.code-link` href points at (`code.target`).
  final Uri target;
}

/// `SeverityIcon.className(MarkerSeverity.toSeverity(severity))`.
///
/// Upstream maps `Hint` through `Severity.Ignore` to `codicon.info` plus the
/// `severity-ignore` class; the other severities use their own codicon.
String markerNavigationSeverityCodicon(MarkerSeverity severity) {
  switch (severity) {
    case MarkerSeverity.error:
      return 'error';
    case MarkerSeverity.warning:
      return 'warning';
    case MarkerSeverity.info:
    case MarkerSeverity.hint:
      return 'info';
  }
}

/// Head description: upstream `showAtMarker`'s
/// `"{0} of {1} problems"` / `"{0} of {1} problem"` (singular only when
/// `markerCount === 1`).
String markerNavigationIndexLabel(int index, int total) =>
    total > 1 ? '$index of $total problems' : '$index of $total problem';

/// Severity label used by `MessageWidget.getAriaLabel` and the body icon.
String markerNavigationSeverityLabel(MarkerSeverity severity) {
  switch (severity) {
    case MarkerSeverity.error:
      return 'Error';
    case MarkerSeverity.warning:
      return 'Warning';
    case MarkerSeverity.info:
      return 'Info';
    case MarkerSeverity.hint:
      return 'Hint';
  }
}

/// Severity foreground used for the body icon: the `severityIcon` CSS rules
/// (`problemsErrorIcon.foreground`, `problemsWarningIcon.foreground`,
/// `problemsInfoIcon.foreground`).
Color markerNavigationSeverityColor(
  SemiCodeTheme theme,
  MarkerSeverity severity,
) {
  switch (severity) {
    case MarkerSeverity.error:
      return theme.color(
        'problemsErrorIcon.foreground',
        fallback: const Color(0xFFF14C4C),
      );
    case MarkerSeverity.warning:
      return theme.color(
        'problemsWarningIcon.foreground',
        fallback: const Color(0xFFCCA700),
      );
    case MarkerSeverity.info:
      return theme.color(
        'problemsInfoIcon.foreground',
        fallback: const Color(0xFF59A4F9),
      );
    case MarkerSeverity.hint:
      return theme.color(
        'problemsInfoIcon.foreground',
        fallback: const Color(0xFF59A4F9),
      );
  }
}

/// Frame + head colors for the popup, resolved like
/// `MarkerNavigationWidget._applyTheme`.
({Color frame, Color header, Color body}) markerNavigationColors(
  SemiCodeTheme theme,
  MarkerSeverity severity,
) {
  final String severityKey = switch (severity) {
    MarkerSeverity.error => 'Error',
    MarkerSeverity.warning => 'Warning',
    MarkerSeverity.info || MarkerSeverity.hint => 'Info',
  };
  final int fallbackFrame = switch (severity) {
    MarkerSeverity.error => 0xFFF14C4C,
    MarkerSeverity.warning => 0xFFCCA700,
    MarkerSeverity.info || MarkerSeverity.hint => 0xFF59A4F9,
  };
  final Color frame = theme.color(
    'editorMarkerNavigation$severityKey.background',
    fallback: Color(fallbackFrame),
  );
  final Color header = theme.color(
    'editorMarkerNavigation$severityKey.headerBackground',
    fallback: frame.withValues(alpha: 0.1),
  );
  final Color body = theme.color(
    'editorMarkerNavigation.background',
    fallback: theme.colors.background,
  );
  return (frame: frame, header: header, body: body);
}

/// Upstream `MessageWidget._lines` after a marker update: the message lines,
/// plus one blank line for the related-information block and one per related
/// diagnostic.
int markerNavigationMessageLineCount(MarkerData marker) {
  int lines = _splitLines(marker.message).length;
  final List<MarkerRelatedInformation> related = marker.relatedInformation;
  if (related.isNotEmpty) {
    lines += 1;
    lines += related.length;
  }
  return lines;
}

/// `MessageWidget.getHeightInLines()` → `MarkerNavigationWidget`
/// `computeRequiredHeight()` (`3 + min(17, lines)`).
int markerNavigationHeightInLines(MarkerData marker) =>
    3 + math.min(17, markerNavigationMessageLineCount(marker));

/// Upstream `MessageWidget.getAriaLabel`: `"{severity}: {message} at {line}:{column}. "`
/// prefixed by the target line's content when the line exists.
String markerNavigationAriaLabel(MarkerData marker, {String? lineContent}) {
  final String message =
      '${markerNavigationSeverityLabel(marker.severity)}: '
      '${marker.message} at ${marker.range.startLineNumber}:'
      '${marker.range.startColumn}.';
  return lineContent == null ? message : '$lineContent, $message';
}

/// Upstream `MessageWidget`: `source` then `(code)` for a string code.
///
/// The object form (`{ value, target }`) is reported separately through
/// [markerNavigationCodeLink]; this getter returns only the plain-text part so
/// the headless `(code)` rendering stays testable.
String markerNavigationDetailsText(MarkerData marker) {
  final String source = marker.source ?? '';
  final Object? code = marker.code;
  if (code is String) {
    return '$source($code)';
  }
  return source;
}

/// The `{ value, target }` form of `IMarkerData['code']`, or null.
MarkerCodeLink? markerNavigationCodeLink(MarkerData marker) {
  final Object? code = marker.code;
  if (code is MarkerCodeLink) return code;
  return null;
}

/// Upstream related-information link label:
/// `${labelService.getUriBasenameLabel(resource)}(startLine, startColumn): `.
String markerNavigationRelatedLabel(MarkerRelatedInformation related) =>
    '${_basename(related.resource)}'
    '(${related.range.startLineNumber}, ${related.range.startColumn}): ';

/// Upstream `basename()` (`base/common/resources.ts`): the last path segment,
/// or the whole resource label when it has no path segments.
String _basename(Uri uri) =>
    uri.pathSegments.isEmpty ? uri.toString() : uri.pathSegments.last;

/// `splitLines` (`base/common/strings.ts`): splits on `\r\n`, `\r` and `\n`.
List<String> _splitLines(String value) => value.split(RegExp(r'\r\n|\r|\n'));

/// The popup anchor as a tracked decoration (`ZoneWidget._positionMarkerId`).
///
/// `ZoneWidget.show` ends with
/// `_positionMarkerId.set([{ range, options: ModelDecorationOptions.EMPTY }])`,
/// and `ZoneWidget.position` reads it back as
/// `getRange(0)?.getStartPosition()`. `ModelDecorationOptions.EMPTY` leaves the
/// stickiness at its default `AlwaysGrowsWhenTypingAtEdges`, which is what the
/// range is tracked with here.
///
/// The popup follows the text while the document is edited, and the anchor is
/// dropped only when the tracked range is deleted (upstream then has no
/// `widget.position` and `gotoError.ts`'s marker-change handler simply returns,
/// leaving the widget where the `changeViewZones` callback put it).
class MarkerNavigationAnchor {
  MarkerNavigationAnchor(this._document);

  final Document _document;
  String? _decorationId;

  /// The tracked range id, or null while no anchor is shown.
  String? get decorationId => _decorationId;

  /// Whether an anchor decoration is currently tracked.
  bool get isTracking => _decorationId != null;

  /// `_positionMarkerId.set([{ range, options: EMPTY }])`.
  ///
  /// A collapsed position is lifted the way `Range.fromPositions` keeps it;
  /// the upstream call passes the *lifted* range from `ZoneWidget.show`.
  void show(Range range) {
    _decorationId = _document.setTrackedRange(
      _decorationId,
      range,
      TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges,
    );
  }

  /// `_positionMarkerId.clear()`: the anchor and its decoration go away.
  void clear() {
    final String? id = _decorationId;
    if (id == null) return;
    _decorationId = null;
    _document.setTrackedRange(
      id,
      null,
      TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges,
    );
  }

  /// `_positionMarkerId.getRange(0)`: the tracked range after any edits.
  Range? get range {
    final String? id = _decorationId;
    return id == null ? null : _document.getTrackedRange(id);
  }

  /// Whether [position] lies inside the current tracked range.
  ///
  /// `ZoneWidget.show` only re-`set`s the collection when the widget is shown
  /// again; the host uses this to leave the decoration alone on model changes
  /// while the popup is open and only re-point it when the popup itself moved.
  bool tracks(Position position) {
    final Range? tracked = range;
    if (tracked == null) return false;
    return Range.containsPosition(tracked, position);
  }

  /// `ZoneWidget.position`: the tracked range start, or null.
  Position? get position => range?.getStartPosition();
}

/// How the popup is drawn relative to the anchor line.
class MarkerNavigationGeometry {
  const MarkerNavigationGeometry({
    required this.anchorRowTop,
    required this.anchorLineHeight,
    required this.anchorColumnLeft,
    required this.viewportWidth,
    required this.viewportHeight,
  });

  /// Top of the anchor line in viewport coordinates (`lineTop - scrollTop`).
  final double anchorRowTop;

  /// Height of the anchor line (the arrow is one third of it).
  final double anchorLineHeight;

  /// Left edge of the anchor column in viewport coordinates
  /// (`(column - 1) * charWidth - scrollLeft`).
  final double anchorColumnLeft;

  final double viewportWidth;
  final double viewportHeight;
}

/// Result of [markerNavigationPlacement].
class MarkerNavigationPlacement {
  const MarkerNavigationPlacement({
    required this.top,
    required this.left,
    required this.width,
    required this.placeAbove,
  });

  final double top;
  final double left;
  final double width;

  /// True when the popup is drawn above the anchor line (the arrow then points
  /// down); false when it is drawn below (the arrow points up, like the
  /// upstream zone-widget arrow, which is a `border-bottom-color` triangle).
  final bool placeAbove;
}

/// Overlay placement of the popup: prefer below the anchor line (the upstream
/// zone widget is inserted after the line), flip above when the viewport has no
/// room below, clamp inside the viewport and align to the anchor column.
MarkerNavigationPlacement markerNavigationPlacement({
  required MarkerNavigationGeometry geometry,
  required double estimatedHeight,
}) {
  final double width = math.min(
    360.0,
    math.max(160.0, geometry.viewportWidth - 16),
  );
  final double below = geometry.anchorRowTop + geometry.anchorLineHeight + 4;
  final double above = geometry.anchorRowTop - estimatedHeight - 4;
  final bool placeAbove =
      below + estimatedHeight > geometry.viewportHeight && above >= 0;
  final double rawTop = placeAbove ? above : below;
  final double top = rawTop.clamp(
    0.0,
    math.max(
      0.0,
      geometry.viewportHeight -
          math.min(estimatedHeight, geometry.viewportHeight),
    ),
  );
  final double left = geometry.anchorColumnLeft.clamp(
    8.0,
    math.max(8.0, geometry.viewportWidth - width - 8),
  );
  return MarkerNavigationPlacement(
    top: top,
    left: left,
    width: width,
    placeAbove: placeAbove,
  );
}

/// Rough pixel height of the popup, used only for overlay placement (the real
/// height comes from layout). Upstream sizes the zone widget from
/// [markerNavigationHeightInLines] × line height; the overlay keeps the same
/// row budget with the fixed row heights used by the head/body layout.
double markerNavigationEstimatedHeight(MarkerData marker) {
  const double head = 30;
  const double row = 18;
  const double padding = 16;
  // Upstream caps the message/related block at 17 lines
  // (`computeRequiredHeight() = 3 + min(17, _lines)`).
  final int blockLines = math.min(17, markerNavigationMessageLineCount(marker));
  final bool hasDetails =
      markerNavigationDetailsText(marker).isNotEmpty ||
      markerNavigationCodeLink(marker) != null;
  return head + blockLines * row + (hasDetails ? row : 0) + row + padding;
}

/// The marker navigation popup (`MarkerNavigationWidget`).
///
/// The host passes the already-resolved [geometry] (the editor view owns the
/// layout and scroll state) and wires the actions to the controller:
/// [onNext] / [onPrevious] map to `editor.action.marker.next` / `.prev` (the
/// `TitleMenu` arrow actions), [onOpenRelatedInformation] to
/// `onDidSelectRelatedInformation`, [onOpenCodeLink] to
/// `openerService.open(code.target)` and [onClose] to
/// `closeMarkersNavigation`.
class MarkerNavigationOverlay extends StatelessWidget {
  const MarkerNavigationOverlay({
    super.key,
    required this.navigation,
    required this.title,
    required this.theme,
    required this.geometry,
    this.onClose,
    this.onNext,
    this.onPrevious,
    this.onOpenRelatedInformation,
    this.onOpenCodeLink,
  });

  /// Popup state from `MarkerNavigationController`.
  final MarkerNavigationState navigation;

  /// `basename(model.uri)`: the editor's document basename.
  final String title;

  final SemiCodeTheme theme;
  final MarkerNavigationGeometry geometry;

  final VoidCallback? onClose;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  final void Function(MarkerRelatedInformation related)?
  onOpenRelatedInformation;

  final void Function(MarkerCodeLink link)? onOpenCodeLink;

  @override
  Widget build(BuildContext context) {
    final MarkerData marker = navigation.coordinate.marker;
    final ({Color frame, Color header, Color body}) colors =
        markerNavigationColors(theme, marker.severity);
    final MarkerNavigationPlacement placement = markerNavigationPlacement(
      geometry: geometry,
      estimatedHeight: markerNavigationEstimatedHeight(marker),
    );
    final bool stale = navigation.stale;
    final Color primaryForeground = theme.color(
      'peekViewTitleLabel.foreground',
      fallback: theme.colors.foreground,
    );
    final Color secondaryForeground = theme.color(
      'peekViewTitleDescription.foreground',
      fallback: primaryForeground.withValues(alpha: 0.75),
    );
    final Color linkForeground = theme.color(
      'textLink.activeForeground',
      fallback: const Color(0xFF006AB1),
    );
    final double arrowHeight = math.max(1, geometry.anchorLineHeight / 3);
    final double arrowLeft = (geometry.anchorColumnLeft - placement.left).clamp(
      8.0,
      math.max(8.0, placement.width - 8.0 - arrowHeight),
    );
    final Widget arrow = _MarkerNavigationArrow(
      height: arrowHeight,
      color: colors.frame,
      pointsUp: !placement.placeAbove,
    );
    return Positioned(
      key: const ValueKey<String>('monaco-marker-navigation-positioned'),
      left: placement.left,
      top: placement.top,
      child: Semantics(
        container: true,
        liveRegion: true,
        label: markerNavigationAriaLabel(marker),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (!placement.placeAbove)
              Padding(
                padding: EdgeInsets.only(left: arrowLeft),
                child: arrow,
              ),
            Material(
              color: colors.body,
              elevation: 4,
              borderRadius: BorderRadius.circular(3),
              clipBehavior: Clip.antiAlias,
              child: Container(
                key: const ValueKey<String>('monaco-marker-navigation'),
                width: placement.width,
                decoration: BoxDecoration(
                  border: Border.all(color: colors.frame),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Opacity(
                  opacity: stale ? 0.6 : 1,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _buildHead(
                        marker,
                        colors.header,
                        primaryForeground,
                        secondaryForeground,
                      ),
                      _buildBody(
                        marker,
                        stale,
                        primaryForeground,
                        secondaryForeground,
                        linkForeground,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (placement.placeAbove)
              Padding(
                padding: EdgeInsets.only(left: arrowLeft),
                child: arrow,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHead(
    MarkerData marker,
    Color headerBackground,
    Color primaryForeground,
    Color secondaryForeground,
  ) {
    return Container(
      color: headerBackground,
      padding: const EdgeInsets.fromLTRB(8, 3, 4, 3),
      child: Row(
        children: <Widget>[
          // `_fillTitleIcon` + `SeverityIcon.className(_severity)`:
          // a severity codicon in the title, with `margin-right: 4px`.
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: CodiconIcon.byName(
              markerNavigationSeverityCodicon(marker.severity),
              key: const ValueKey<String>('monaco-marker-severity-icon'),
              size: 14,
              color: markerNavigationSeverityColor(theme, marker.severity),
            ),
          ),
          Expanded(
            child: Text(
              title,
              key: const ValueKey<String>('monaco-marker-title'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: primaryForeground,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            markerNavigationIndexLabel(
              navigation.coordinate.index,
              navigation.coordinate.total,
            ),
            key: const ValueKey<String>('monaco-marker-index'),
            style: TextStyle(color: secondaryForeground, fontSize: 11),
          ),
          // `TitleMenu` actions: `marker-navigation-next` (`Codicon.arrowDown`)
          // and `marker-navigation-previous` (`Codicon.arrowUp`), group
          // `navigation`, orders 1 and 2.
          _MarkerNavigationTitleAction(
            key: const ValueKey<String>('monaco-marker-previous'),
            codicon: 'arrow-up',
            color: secondaryForeground,
            tooltip: 'Go to Previous Problem (Error, Warning, Info)',
            onPressed: onPrevious,
          ),
          _MarkerNavigationTitleAction(
            key: const ValueKey<String>('monaco-marker-next'),
            codicon: 'arrow-down',
            color: secondaryForeground,
            tooltip: 'Go to Next Problem (Error, Warning, Info)',
            onPressed: onNext,
          ),
          _MarkerNavigationTitleAction(
            key: const ValueKey<String>('monaco-marker-navigation-close'),
            codicon: 'close',
            color: primaryForeground,
            tooltip: 'Close (Escape)',
            onPressed: onClose,
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    MarkerData marker,
    bool stale,
    Color primaryForeground,
    Color secondaryForeground,
    Color linkForeground,
  ) {
    final String details = markerNavigationDetailsText(marker);
    final MarkerCodeLink? codeLink = markerNavigationCodeLink(marker);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 4, right: 6),
                child: CodiconIcon.byName(
                  markerNavigationSeverityCodicon(marker.severity),
                  size: 14,
                  color: markerNavigationSeverityColor(theme, marker.severity),
                ),
              ),
              Expanded(
                child: Text(
                  marker.message,
                  key: const ValueKey<String>('monaco-marker-message'),
                  style: TextStyle(
                    color: primaryForeground,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
          if (details.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              details,
              key: const ValueKey<String>('monaco-marker-details'),
              style: TextStyle(color: secondaryForeground, fontSize: 11),
            ),
          ],
          if (codeLink != null) ...<Widget>[
            const SizedBox(height: 4),
            GestureDetector(
              key: const ValueKey<String>('monaco-marker-code-link'),
              behavior: HitTestBehavior.opaque,
              onTap: onOpenCodeLink == null
                  ? null
                  : () => onOpenCodeLink!(codeLink),
              child: Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    const TextSpan(text: '('),
                    TextSpan(
                      text: codeLink.value,
                      style: TextStyle(
                        decoration: TextDecoration.underline,
                        color: linkForeground,
                      ),
                    ),
                    const TextSpan(text: ')'),
                  ],
                  style: TextStyle(color: secondaryForeground, fontSize: 11),
                ),
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            'Line ${marker.range.startLineNumber}, '
            'Column ${marker.range.startColumn}',
            key: const ValueKey<String>('monaco-marker-location'),
            style: TextStyle(color: secondaryForeground, fontSize: 11),
          ),
          if (marker.relatedInformation.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Column(
              key: const ValueKey<String>('monaco-marker-related'),
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final MarkerRelatedInformation related
                    in marker.relatedInformation)
                  _buildRelatedRow(
                    related,
                    secondaryForeground,
                    linkForeground,
                  ),
              ],
            ),
          ],
          if (stale) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              'This problem is no longer available.',
              key: const ValueKey<String>('monaco-marker-stale'),
              style: TextStyle(
                color: secondaryForeground,
                fontSize: 11,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRelatedRow(
    MarkerRelatedInformation related,
    Color secondaryForeground,
    Color linkForeground,
  ) {
    final int index = navigation.coordinate.marker.relatedInformation.indexOf(
      related,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: GestureDetector(
        key: ValueKey<String>('monaco-marker-related-$index'),
        behavior: HitTestBehavior.opaque,
        onTap: onOpenRelatedInformation == null
            ? null
            : () => onOpenRelatedInformation!(related),
        child: Text.rich(
          TextSpan(
            style: TextStyle(color: secondaryForeground, fontSize: 11),
            children: <InlineSpan>[
              TextSpan(
                text: markerNavigationRelatedLabel(related),
                style: TextStyle(color: linkForeground),
              ),
              TextSpan(text: related.message),
            ],
          ),
        ),
      ),
    );
  }
}

class _MarkerNavigationTitleAction extends StatelessWidget {
  const _MarkerNavigationTitleAction({
    required super.key,
    required this.codicon,
    required this.color,
    required this.tooltip,
    required this.onPressed,
  });

  final String codicon;
  final Color color;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Tooltip(
          message: tooltip,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: CodiconIcon.byName(codicon, size: 14, color: color),
          ),
        ),
      ),
    );
  }
}

/// The upstream zone-widget arrow: a triangle one third of the line height,
/// `border-bottom-color` painted with the frame colour, pointing up at the
/// marker when the widget is below the line.
class _MarkerNavigationArrow extends StatelessWidget {
  const _MarkerNavigationArrow({
    required this.height,
    required this.color,
    required this.pointsUp,
  });

  final double height;
  final Color color;
  final bool pointsUp;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const ValueKey<String>('monaco-marker-arrow'),
      width: height * 2,
      height: height,
      child: CustomPaint(
        painter: _MarkerNavigationArrowPainter(
          color: color,
          pointsUp: pointsUp,
        ),
      ),
    );
  }
}

class _MarkerNavigationArrowPainter extends CustomPainter {
  const _MarkerNavigationArrowPainter({
    required this.color,
    required this.pointsUp,
  });

  final Color color;
  final bool pointsUp;

  @override
  void paint(Canvas canvas, Size size) {
    final Path path = Path();
    if (pointsUp) {
      path
        ..moveTo(0, size.height)
        ..lineTo(size.width / 2, 0)
        ..lineTo(size.width, size.height);
    } else {
      path
        ..moveTo(0, 0)
        ..lineTo(size.width / 2, size.height)
        ..lineTo(size.width, 0);
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_MarkerNavigationArrowPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.pointsUp != pointsUp;
}
