// Marker hover participant: the diagnostics rows of the content hover.
//
// 1:1 port of the data half of
// `src/vs/editor/contrib/hover/browser/markerHoverParticipant.ts` (VS Code
// @ bfbf12b35b9):
//
//   * `MarkerHover` (`:41-56`): `owner`, `range`, `marker`, and
//     `isValidForHoverAnchor` — a Range anchor contained in the part range
//     (`anchor.type === HoverAnchorType.Range && range.startColumn <=
//     anchor.range.startColumn && range.endColumn >= anchor.range.endColumn`);
//   * `MarkerHoverParticipant.hoverOrdinal = 1` (`:66`), the first hover
//     participant (`ContentHoverWidgetWrapper` sorts participants by
//     `hoverOrdinal`: marker 1, markdown 3, unicode 5, inlay hints 6);
//   * `MarkerHoverParticipant.computeSync` (`:79-106`): for the anchor line,
//     each line decoration whose marker exists becomes a `MarkerHover` whose
//     range is clamped to the anchor line (`startColumn` = decoration start
//     column on that line else 1; `endColumn` = decoration end column on that
//     line else `maxColumn`);
//   * `MarkerHoverParticipant.renderHoverParts` (`:108-121`): parts sorted by
//     `MarkerSeverity.compare` (error 8 first, hint 1 last), equal severities
//     keep their input order; the first sorted part drives the status bar;
//   * `MarkerHoverParticipant._renderMarkerHover` (`:131-208`): severity icon
//     `SeverityIcon.className(MarkerSeverity.toSeverity(severity))` with
//     `role=img` and `aria-label=<getSeverityLabel(severity)>`, the message
//     (`white-space: pre-wrap`), the `source`/`code` details span (`source &&
//     code ? source(code) : source ? source : (code)`, or an
//     `a.code-link` opening `code.target`), and one related-information row
//     per entry (`${basename(resource)}(${startLineNumber}, ${startColumn}):
//     ` clickable, then the message);
//   * `MarkerHoverParticipant._renderMarkerStatusbar` (`:210-338`): the
//     `View Problem` action (severity Error/Warning/Info only, runs
//     `markerController.showAtMarker(marker)` then focuses the editor) and
//     `getAccessibleContent` (`:123-129`): `"{severity}: {message}"` plus the
//     `\n`-joined related-information lines.
//
// Upstream fixes the icon classes through
// `src/vs/base/browser/ui/severityIcon/severityIcon.ts:13-26`: hint maps via
// `Severity.Ignore` to `severity-ignore` + `codicon-info`, info/warning/error
// to `codicon-info` / `codicon-warning` / `codicon-error`.
//
// Port notes (differences from upstream, covered by tests):
//   * `MarkerData` in this port replaces `IMarker`'s line/column fields with a
//     `Range`, and has no `owner` / `resource`; the participant therefore takes
//     markers (`MarkerData`), not model decorations + `IMarkerDecorationsService`.
//   * The `MarkerHoverStatusBar` menu and the async quick-fix lookup need the
//     workbench menu / `CodeActionController`; the port models their
//     *rendered* result as [MarkerHoverStatusBarModel] so the widget layer can
//     draw the status bar (severity action, placeholder text, `Quick Fix...`
//     and the optional AI action) — the async code-action request itself lives
//     in the editor widget.
//   * `a.code-link` href and related-information clicks call an opener hook
//     instead of `IOpenerService` (the port has no opener service; the editor
//     forwards them to the host like `MarkerNavigationOverlay` does).
import '../textbuffer/range.dart';
import 'marker_service.dart';

/// 1:1: `getSeverityLabel` (`markerHoverParticipant.ts:37-39`):
/// `Hint` for hints, otherwise `MarkerSeverity.toString(severity)`
/// (Error / Warning / Info).
String markerHoverSeverityLabel(MarkerSeverity severity) => switch (severity) {
  MarkerSeverity.hint => 'Hint',
  MarkerSeverity.error => 'Error',
  MarkerSeverity.warning => 'Warning',
  MarkerSeverity.info => 'Info',
};

/// 1:1: `SeverityIcon.className(MarkerSeverity.toSeverity(severity))`
/// (`severityIcon.ts:13-26`), including the `severity-ignore` class for hints
/// (`Severity.Ignore`).
///
/// The returned string is the class list upstream adds to the
/// `span.marker-severity` element, e.g. `severity-ignore codicon
/// codicon-info` for a hint.
String markerHoverSeverityClassName(MarkerSeverity severity) =>
    switch (severity) {
      MarkerSeverity.hint => 'severity-ignore codicon codicon-info',
      MarkerSeverity.info => 'codicon codicon-info',
      MarkerSeverity.warning => 'codicon codicon-warning',
      MarkerSeverity.error => 'codicon codicon-error',
    };

/// The codicon name a severity icon renders (`Codicon.error` /
/// `Codicon.warning` / `Codicon.info`; a hint renders the info codicon like
/// `SeverityIcon.className` maps `Hint` through `Severity.Ignore`).
String markerHoverSeverityCodicon(MarkerSeverity severity) =>
    switch (severity) {
      MarkerSeverity.hint || MarkerSeverity.info => 'info',
      MarkerSeverity.warning => 'warning',
      MarkerSeverity.error => 'error',
    };

/// 1:1: `MarkerHover` (`markerHoverParticipant.ts:41-56`).
class MarkerHover {
  const MarkerHover({required this.range, required this.marker});

  /// The marker's range clamped to the anchor line
  /// (`computeSync`, `:89-102`).
  final Range range;

  /// The marker shown by this hover part (`marker`).
  final MarkerData marker;

  /// 1:1: `MarkerHover.isValidForHoverAnchor`: only a Range anchor contained
  /// in the part range answers (`:49-55`).
  bool isValidForHoverAnchor(Range anchor) =>
      range.startColumn <= anchor.startColumn &&
      range.endColumn >= anchor.endColumn;

  @override
  String toString() =>
      'MarkerHover(${marker.severity.name}: ${marker.message}, $range)';
}

/// `contentHoverComputer._getLineDecorations` (`contentHoverComputer.ts:29-65`)
/// for markers: the markers on the anchor line whose range contains the anchor
/// (`startColumn <= anchor.startColumn && anchor.endColumn <= endColumn`,
/// clamped to the line like the decoration range in `computeSync`), in marker
/// order.
///
/// The port has no `IMarkerDecorationsService`; the MarkerService's markers
/// for the document are the line decorations upstream reads
/// (`getLineDecorations(lineNumber)` filtered to the anchor). Whole-line
/// markers keep upstream's `isWholeLine` acceptance (the clamped range is the
/// whole line).
List<MarkerData> markerLineMarkersForAnchor({
  required Range anchor,
  required Iterable<MarkerData> markers,
  required int lineMaxColumn,
}) {
  final int lineNumber = anchor.startLineNumber;
  final List<MarkerData> result = <MarkerData>[];
  for (final MarkerData marker in markers) {
    final Range range = marker.range;
    if (range.startLineNumber > lineNumber ||
        range.endLineNumber < lineNumber) {
      continue;
    }
    final int startColumn = range.startLineNumber == lineNumber
        ? range.startColumn
        : 1;
    final int endColumn = range.endLineNumber == lineNumber
        ? range.endColumn
        : lineMaxColumn;
    // `contentHoverComputer._getLineDecorations` (`:58`).
    if (startColumn > anchor.startColumn || anchor.endColumn > endColumn) {
      continue;
    }
    result.add(marker);
  }
  return result;
}

/// 1:1: `MarkerHoverParticipant.computeSync` (`markerHoverParticipant.ts:79-106`).
///
/// [lineDecorations] are the markers that survived
/// `contentHoverComputer._getLineDecorations` (the caller filters them like
/// upstream's `lineDecorations`). The anchor range must be valid for the
/// document: its start line within `1..lineCount` and its columns within
/// `1..lineMaxColumn` (upstream `model.isValidRange(anchor.range)`).
///
/// Each marker becomes a [MarkerHover] on the anchor line: the start column
/// is the marker start column when the marker starts on that line, otherwise
/// 1; the end column is the marker end column when it ends on that line,
/// otherwise `lineMaxColumn`. A marker outside the anchor line is skipped.
List<MarkerHover> computeMarkerHovers({
  required Range anchor,
  required Iterable<MarkerData> lineDecorations,
  required int lineCount,
  int Function(int lineNumber)? lineMaxColumn,
}) {
  final int lineNumber = anchor.startLineNumber;
  if (lineNumber < 1 || lineNumber > lineCount) return const <MarkerHover>[];
  final int maxColumn = lineMaxColumn?.call(lineNumber) ?? anchor.endColumn;
  if (anchor.startColumn < 1 ||
      anchor.endColumn < anchor.startColumn ||
      anchor.endColumn > maxColumn ||
      anchor.endLineNumber < lineNumber) {
    return const <MarkerHover>[];
  }
  final List<MarkerHover> result = <MarkerHover>[];
  for (final MarkerData marker in lineDecorations) {
    final Range markerRange = marker.range;
    if (markerRange.startLineNumber > lineNumber ||
        markerRange.endLineNumber < lineNumber) {
      continue;
    }
    final int startColumn = markerRange.startLineNumber == lineNumber
        ? markerRange.startColumn
        : 1;
    final int endColumn = markerRange.endLineNumber == lineNumber
        ? markerRange.endColumn
        : maxColumn;
    result.add(
      MarkerHover(
        range: Range(lineNumber, startColumn, lineNumber, endColumn),
        marker: marker,
      ),
    );
  }
  return result;
}

/// 1:1: `renderHoverParts`'s sort (`markerHoverParticipant.ts:112`):
/// `MarkerSeverity.compare(a.marker.severity, b.marker.severity)` — error (8)
/// first, then warning (4), info (2), hint (1). Dart's `List.sort` is not
/// stable, so equal severities keep their input order explicitly (upstream's
/// test "preserves equal-severity order": `First warning` before
/// `Second warning`).
List<MarkerHover> sortMarkerHovers(Iterable<MarkerHover> hoverParts) {
  final List<MarkerHover> indexed = hoverParts.toList(growable: false);
  final List<int> order = List<int>.generate(indexed.length, (int i) => i)
    ..sort((int a, int b) {
      final int severity = MarkerSeverity.compare(
        indexed[a].marker.severity,
        indexed[b].marker.severity,
      );
      return severity != 0 ? severity : a.compareTo(b);
    });
  return <MarkerHover>[for (final int i in order) indexed[i]];
}

/// `basename()` (`base/common/resources.ts`): the last path segment, or the
/// whole resource when it has no path segments; query and fragment are part
/// of the label upstream (it strips a trailing slash only).
String markerHoverBasename(Uri uri) =>
    uri.pathSegments.isEmpty ? uri.toString() : uri.pathSegments.last;

/// 1:1: the related-information link label
/// (`markerHoverParticipant.ts:183`, and `MarkerHoverParticipant.
/// getAccessibleContent` `:126`):
/// `${basename(resource)}(${startLineNumber}, ${startColumn}): `.
///
/// The widget row shows `basename(line, column): ` as the clickable link and
/// the message next to it; accessible content joins
/// `label + message` with a newline between entries.
String markerHoverRelatedInformationLabel(MarkerRelatedInformation related) =>
    '${markerHoverBasename(related.resource)}'
    '(${related.range.startLineNumber}, ${related.range.startColumn}): ';

/// `getAccessibleContent`'s related-information block
/// (`markerHoverParticipant.ts:125-127`): one
/// `${basename(resource)}(${line}, ${column}): ${message}` line per entry,
/// joined with `\n`; empty when there is no related information.
String markerHoverRelatedInformationAccessibleContent(
  List<MarkerRelatedInformation> relatedInformation,
) => relatedInformation
    .map(
      (MarkerRelatedInformation related) =>
          '${markerHoverRelatedInformationLabel(related)}${related.message}',
    )
    .join('\n');

/// 1:1: `MarkerHoverParticipant.getAccessibleContent`
/// (`markerHoverParticipant.ts:123-129`):
/// `"{severity}: {message}"` (severity label through
/// [markerHoverSeverityLabel]: `Hint` / `Error` / `Warning` / `Info`) plus the
/// related-information block on its own line(s) when present:
///
/// ```text
/// Warning: First line
/// Second line
/// related.ts(2, 3): Related message
/// ```
String markerHoverAccessibleContent(MarkerHover hoverPart) {
  final MarkerData marker = hoverPart.marker;
  final String message =
      '${markerHoverSeverityLabel(marker.severity)}: ${marker.message}';
  if (marker.relatedInformation.isEmpty) return message;
  return '$message\n'
      '${markerHoverRelatedInformationAccessibleContent(marker.relatedInformation)}';
}

/// The plain-text details suffix of a marker: `source(code)` when both are
/// string code, `source` when only the source exists, `(code)` when only the
/// code exists (`markerHoverParticipant.ts:174`); a `{ value, target }` code
/// object renders as a link and contributes no plain suffix.
///
/// The related code object form is [MarkerCode]; the marker popup also defines
/// its own `MarkerCodeLink` shape.
String markerHoverDetailsText(MarkerData marker) {
  final String? source = marker.source;
  final String? sourceText = (source == null || source.isEmpty) ? null : source;
  final Object? code = marker.code;
  final String? codeText = code is String ? code : null;
  if (sourceText != null && codeText != null) return '$sourceText($codeText)';
  if (sourceText != null) return sourceText;
  if (codeText != null) return '($codeText)';
  return '';
}

/// The `{ value, target }` code object of a marker (`IMarkerData['code']`),
/// or null when the code is a plain string or absent
/// (`markerHoverParticipant.ts:149`).
MarkerCode? markerHoverCodeLink(MarkerData marker) {
  final Object? code = marker.code;
  return code is MarkerCode ? code : null;
}

/// 1:1: `MarkerHoverParticipant.hoverOrdinal` (`markerHoverParticipant.ts:66`).
///
/// `ContentHoverWidgetWrapper` sorts participants by `hoverOrdinal` (`:59`):
/// marker 1, markdown 3, unicode highlighter 5, inlay hints 6.
const int kMarkerHoverOrdinal = 1;

/// The `ordinal` every marker row carries in the port's rendered row list
/// (`MonacoHoverPart.ordinal`). One marker participant renders all marker
/// parts in severity order, before the markdown rows (whose `ordinal` counts
/// from 0); the sort key keeps the participant at `hoverOrdinal` 1 while
/// leaving provider ordinals untouched.
const int kMarkerHoverPartOrdinal = kMarkerHoverOrdinal;

/// One related-information entry as rendered by `_renderMarkerHover`
/// (`markerHoverParticipant.ts:178-200`): the clickable link label
/// (`label`, cyan when clicked) followed by the entry's message.
class MarkerHoverRelatedRow {
  const MarkerHoverRelatedRow({required this.label, required this.related});

  /// `${basename(resource)}(${startLineNumber}, ${startColumn}): ` — the
  /// `a` text upstream (`:183`).
  final String label;

  /// The entry whose click opens the related location (`:189-194`).
  final MarkerRelatedInformation related;

  /// The `span` text after the link (`:197`).
  String get message => related.message;
}

/// The related-information rows of a marker (`:178-200`), in marker order.
List<MarkerHoverRelatedRow> markerHoverRelatedRows(MarkerData marker) =>
    <MarkerHoverRelatedRow>[
      for (final MarkerRelatedInformation related in marker.relatedInformation)
        MarkerHoverRelatedRow(
          label: markerHoverRelatedInformationLabel(related),
          related: related,
        ),
    ];

/// The `div.marker-message` children of `_renderMarkerHover` after the
/// message itself (`:147-176`): either a plain details span
/// (`source(code)` / `source` / `(code)`, 60% opacity, padding-left 6px) or —
/// for a `{ value, target }` code object — `source` followed by the code link
/// `code.value`.
class MarkerHoverDetails {
  const MarkerHoverDetails({this.text = '', this.codeLink});

  /// The plain details suffix ([markerHoverDetailsText]); empty when there
  /// is nothing to show.
  final String text;

  /// The `a.code-link` (upstream `:155-162`): `code.value` linked to
  /// `code.target`; its `href` is `code.target.toString(true)`.
  final MarkerCode? codeLink;

  /// Whether a details element is rendered at all (`if (source || code)`,
  /// `:147`).
  bool get visible => text.isNotEmpty || codeLink != null;

  /// The source part of a code-link details element: upstream renders
  /// `span(source)` before the link when `source` is set (`:151-154`). For
  /// the plain form the source is already inside [text].
  String get codeLinkSource => codeLink == null
      ? ''
      : text.trim().isEmpty
      ? ''
      : text;
}

/// The details element _renderMarkerHover appends after the message
/// (`:147-176`).
MarkerHoverDetails markerHoverDetails(MarkerData marker) {
  final MarkerCode? link = markerHoverCodeLink(marker);
  if (link != null) {
    // A code object is a link: the plain suffix only keeps the source.
    final String source = marker.source ?? '';
    return MarkerHoverDetails(
      text: source,
      codeLink: MarkerCode(link.value, target: link.target),
    );
  }
  return MarkerHoverDetails(text: markerHoverDetailsText(marker));
}

/// The plain text a rendered marker hover row shows (the `div.marker` text
/// without the severity icon), used as the row's `innerText` equivalent and
/// the copy-button content when the row is not laid out yet.
///
/// Mirrors the DOM `innerText` of `_renderMarkerHover`: message, details
/// (`source(code)` for a string code; for a `{ value, target }` code object
/// `source` + `code.value` when a source exists), and one line per
/// related-information row (`label + message`). The related-information block
/// is therefore identical to [markerHoverAccessibleContent]'s.
String markerHoverRowInnerText(MarkerHover hoverPart) {
  final MarkerData marker = hoverPart.marker;
  final List<String> lines = <String>[marker.message];
  final MarkerHoverDetails details = markerHoverDetails(marker);
  if (details.codeLink != null) {
    final String source = details.text;
    final String code = details.codeLink!.value;
    if (source.isNotEmpty) lines.add('$source $code');
    if (source.isEmpty) lines.add(code);
  } else if (details.text.isNotEmpty) {
    lines.add(details.text);
  }
  for (final MarkerHoverRelatedRow row in markerHoverRelatedRows(marker)) {
    lines.add('${row.label}${row.message}');
  }
  return lines.join('\n');
}

// ---------------------------------------------------------------------------
// Status bar (`_renderMarkerStatusbar`, `markerHoverParticipant.ts:210-338`).
// ---------------------------------------------------------------------------

/// `localize('view problem', "View Problem")` (`:216`).
const String kMarkerHoverViewProblemLabel = 'View Problem';

/// `NextMarkerAction.ID` (`contrib/gotoError/browser/gotoError.ts:192-207`):
/// the command the `View Problem` action carries.
const String kMarkerHoverViewProblemCommandId = 'editor.action.marker.next';

/// `quickFixCommandId` (`contrib/codeAction/browser/codeAction.ts`):
/// `editor.action.quickFix`.
const String kMarkerHoverQuickFixCommandId = 'editor.action.quickFix';

/// `localize('quick fixes', "Quick Fix...")` (`:295`).
const String kMarkerHoverQuickFixLabel = 'Quick Fix...';

/// `localize('checkingForQuickFixes', "Checking for quick fixes...")` (`:264`).
const String kMarkerHoverCheckingForQuickFixesLabel =
    'Checking for quick fixes...';

/// `localize('noQuickFixes', "No quick fixes available")` (`:257`, `:278`).
const String kMarkerHoverNoQuickFixesLabel = 'No quick fixes available';

/// `MenuId.MarkerHoverStatusBar` (`platform/actions/common/actions.ts:369`),
/// the menu-contributed actions (for example inline chat "Fix") that follow
/// the quick fix action.
const String kMarkerHoverStatusBarMenuId = 'MarkerHoverParticipant.StatusBar';

/// Whether `_renderMarkerStatusbar` adds the `View Problem` action: only
/// for Error, Warning and Info markers (`:212`); a Hint gets no action.
bool markerHoverShowsViewProblem(MarkerSeverity severity) =>
    severity == MarkerSeverity.error ||
    severity == MarkerSeverity.warning ||
    severity == MarkerSeverity.info;

/// Where the status bar placeholder text comes from (`:253-285`):
///
///   * not checked yet (`checkingForQuickFixes` after the 200 ms timer) →
///     `Checking for quick fixes...`;
///   * the previous part's marker had the same key and no code actions →
///     the cached `No quick fixes available` text without re-querying;
///   * `&nbsp;` while the first lookup of a marker is still running (avoids
///     flicker, `String.fromCharCode(0xA0)` at `:267`).
enum MarkerHoverPlaceholder {
  /// Nothing known yet; the 200 ms timer switches it to [checking].
  pending,

  /// `Checking for quick fixes...` (`:264`).
  checking,

  /// `No quick fixes available` (`:257`/`:278`) — only when the menu actions
  /// list is empty (`if (menuActions.length === 0)`); otherwise the placeholder
  /// is hidden (`display: none`) or keeps the cached text.
  noQuickFixes,

  /// `&nbsp;` while the lookup runs and the previous marker had quick fixes.
  nbsp,

  /// Hidden (`display: none`): code actions exist, or the menu contributes
  /// actions and no quick fixes are available (`:280`).
  hidden,
}

/// Cached result of the previous marker lookup (`recentMarkerCodeActionsInfo`
/// at `:68`: `{ marker, hasCodeActions }`).
class MarkerHoverRecentCodeActions {
  const MarkerHoverRecentCodeActions({
    required this.markerKey,
    required this.hasCodeActions,
  });

  /// `IMarkerData.makeKey(marker)` — the identity the cache compares
  /// (`:254`: `if (IMarkerData.makeKey(recent.marker) === makeKey(marker))`).
  final String markerKey;

  /// `actions.validActions.length > 0`.
  final bool hasCodeActions;
}

/// The placeholder state `_renderMarkerStatusbar` computes synchronously
/// before the code-action lookup answers (`:251-268`).
///
/// [recent] is the cache from the previous hovered marker ([MarkerData.makeKey]
/// is the identity; an unknown code object cannot be keyed and behaves like a
/// cache miss) and is cleared (`:261`) when the key differs, so the next
/// marker starts from a clean state. [menuActionCount] is the number of
/// enabled `MarkerHoverStatusBar` menu actions.
///
/// When [recent] matches the marker and cached "no code actions", the result
/// is `No quick fixes available` (no menu actions) or hidden — the lookup is
/// still started upstream (`:269`) but its answer is the same. Otherwise the
/// 200 ms timer decides between [MarkerHoverPlaceholder.checking] and the
/// `&nbsp;` placeholder (`:264-268`).
MarkerHoverPlaceholder markerHoverInitialPlaceholder({
  required MarkerData marker,
  required MarkerHoverRecentCodeActions? recent,
  required int menuActionCount,
  bool timerElapsed = false,
}) {
  MarkerHoverRecentCodeActions? matching;
  if (recent != null) {
    try {
      matching = recent.markerKey == marker.makeKey() ? recent : null;
    } on ArgumentError {
      matching = null;
    }
  }
  if (matching != null && !matching.hasCodeActions) {
    // `:253-259`: a cached "no code actions" answer shows immediately, and
    // the timer is not scheduled (`updatePlaceholderDisposable` is None).
    return menuActionCount == 0
        ? MarkerHoverPlaceholder.noQuickFixes
        : MarkerHoverPlaceholder.hidden;
  }
  // `:264-268`: no cache (or the marker had code actions) — `&nbsp;` until
  // the 200 ms timer sets `Checking for quick fixes...`.
  return timerElapsed
      ? MarkerHoverPlaceholder.checking
      : MarkerHoverPlaceholder.nbsp;
}

/// The placeholder state after the code-action lookup answered
/// (`:271-285`).
///
/// [hasCodeActions] is `validActions.length > 0`; [menuActionCount] the
/// number of enabled `MarkerHoverStatusBar` menu actions. The action list is
/// kept as the returned [MarkerHoverStatusBarModel.placeholder].
MarkerHoverPlaceholder markerHoverResolvedPlaceholder({
  required bool hasCodeActions,
  required int menuActionCount,
}) {
  if (hasCodeActions) return MarkerHoverPlaceholder.hidden;
  return menuActionCount == 0
      ? MarkerHoverPlaceholder.noQuickFixes
      : MarkerHoverPlaceholder.hidden;
}

/// One status-bar action (`context.statusBar.addAction`, `:215-223`,
/// `:238-247`, `:294-308`, `:312-320`).
class MarkerHoverStatusBarAction {
  const MarkerHoverStatusBarAction({
    required this.label,
    required this.commandId,
    this.iconName,
    this.isQuickFix = false,
    this.isViewProblem = false,
    this.isAiAction = false,
  });

  /// The action's label (`label`): `View Problem`, `Quick Fix...`, a menu
  /// action label or an AI code action title.
  final String label;

  /// `commandId`: `editor.action.marker.next`, `editor.action.quickFix`, the
  /// menu action's id, or the AI action's command id.
  final String commandId;

  /// `iconClass` — `ThemeIcon.asClassName(Codicon.sparkle)` for an AI action
  /// (`:315`); null for the plain text actions.
  final String? iconName;

  /// The `Quick Fix...` action that opens the code-action menu.
  final bool isQuickFix;

  /// The `View Problem` action (hides the hover, calls
  /// `markerController.showAtMarker(marker)`, focuses the editor).
  final bool isViewProblem;

  /// The AI code action (`actions.validActions.find(a => a.action.isAI)`).
  final bool isAiAction;

  @override
  String toString() => 'MarkerHoverStatusBarAction($label, $commandId)';
}

/// What the status bar of one marker hover part renders, given the
/// synchronous state and the already-resolved code-action outcome.
class MarkerHoverStatusBarModel {
  const MarkerHoverStatusBarModel({
    required this.actions,
    required this.placeholder,
    this.placeholderText,
  });

  /// Actions in upstream order: `View Problem` (when the part is the first
  /// sorted part and its severity is Error/Warning/Info), then `Quick Fix...`
  /// and either the AI action or the menu actions.
  final List<MarkerHoverStatusBarAction> actions;

  /// The placeholder state (hidden when no placeholder is rendered).
  final MarkerHoverPlaceholder placeholder;

  /// The placeholder text, or null when the placeholder is hidden.
  final String? placeholderText;

  /// Whether `context.statusBar.hasContent` would be true upstream — the
  /// status bar row is only rendered when it has an action or visible text
  /// (`hoverWidget.ts` hides an empty `div.hover-row.status-bar`).
  bool get hasContent => actions.isNotEmpty || placeholderText != null;

  /// `renderMenuActions` (`:236-249`): one action per enabled
  /// `MenuItemAction` of `MenuId.MarkerHoverStatusBar`, in menu order.
  static List<MarkerHoverStatusBarAction> menuActions(
    Iterable<MarkerHoverMenuAction> enabledMenuActions,
  ) => <MarkerHoverStatusBarAction>[
    for (final MarkerHoverMenuAction action in enabledMenuActions)
      MarkerHoverStatusBarAction(label: action.label, commandId: action.id),
  ];
}

/// One enabled `MenuItemAction` of `MenuId.MarkerHoverStatusBar`
/// (`markerHoverParticipant.ts:230-233`).
class MarkerHoverMenuAction {
  const MarkerHoverMenuAction({required this.label, required this.id});

  /// `action.label`.
  final String label;

  /// `action.id`.
  final String id;
}

/// The resolved code-action outcome of `getCodeActions(result)`
/// (`markerHoverParticipant.ts:271-273`): `validActions.length > 0`, and the
/// first AI action (`actions.validActions.find(a => a.action.isAI)` at
/// `:310`).
class MarkerHoverCodeActionsOutcome {
  const MarkerHoverCodeActionsOutcome({
    this.hasCodeActions = false,
    this.aiActionLabel,
    this.aiActionCommandId,
  });

  /// `validActions.length > 0`: disabled actions do not count.
  final bool hasCodeActions;

  /// Title and command id of the first AI code action, if any
  /// (`aiCodeAction.action.title` / `aiCodeAction.action.command?.id ?? ''`).
  final String? aiActionLabel;
  final String? aiActionCommandId;
}

/// Computes the status-bar model `_renderMarkerStatusbar`
/// (`markerHoverParticipant.ts:210-338`) ends up with, given the rendered
/// hover parts' first sorted part, the read-only option, the resolved
/// code-action outcome and the enabled `MarkerHoverStatusBar` menu actions.
///
/// Port deviation: upstream resolves the code actions asynchronously
/// (`getCodeActions(marker)` → `validActions`), calls `onContentsChanged()`
/// when the `Quick Fix...` action appears and splits its work between the
/// read-only branch (menu actions only) and the writable branch. The port
/// computes the same final model synchronously from the outcome the widget
/// supplies; the widget layer renders it in the hover overlay's status bar.
MarkerHoverStatusBarModel markerHoverStatusBarModel({
  required bool showStatusBar,
  required MarkerHover firstPart,
  required bool readOnly,
  required List<MarkerHoverMenuAction> menuActions,
  MarkerHoverCodeActionsOutcome outcome = const MarkerHoverCodeActionsOutcome(),
}) {
  final List<MarkerHoverStatusBarAction> actions =
      <MarkerHoverStatusBarAction>[];
  if (showStatusBar && markerHoverShowsViewProblem(firstPart.marker.severity)) {
    actions.add(
      const MarkerHoverStatusBarAction(
        label: kMarkerHoverViewProblemLabel,
        commandId: kMarkerHoverViewProblemCommandId,
        isViewProblem: true,
      ),
    );
  }
  final List<MarkerHoverStatusBarAction> menu =
      MarkerHoverStatusBarModel.menuActions(menuActions);
  if (readOnly) {
    // `:333-335`: read-only renders the menu-contributed actions only.
    actions.addAll(menu);
    return MarkerHoverStatusBarModel(
      actions: actions,
      placeholder: MarkerHoverPlaceholder.hidden,
      placeholderText: null,
    );
  }
  final MarkerHoverPlaceholder placeholder = markerHoverResolvedPlaceholder(
    hasCodeActions: outcome.hasCodeActions,
    menuActionCount: menuActions.length,
  );
  if (outcome.hasCodeActions) {
    actions.add(
      const MarkerHoverStatusBarAction(
        label: kMarkerHoverQuickFixLabel,
        commandId: kMarkerHoverQuickFixCommandId,
        isQuickFix: true,
      ),
    );
    if (outcome.aiActionCommandId != null) {
      // `:310-320`: an AI action replaces the menu actions.
      actions.add(
        MarkerHoverStatusBarAction(
          label: outcome.aiActionLabel ?? '',
          commandId: outcome.aiActionCommandId!,
          iconName: 'sparkle',
          isAiAction: true,
        ),
      );
    } else {
      actions.addAll(menu);
    }
  } else if (menuActions.isNotEmpty) {
    actions.addAll(menu);
  }
  return MarkerHoverStatusBarModel(
    actions: actions,
    placeholder: placeholder,
    placeholderText: placeholder == MarkerHoverPlaceholder.noQuickFixes
        ? kMarkerHoverNoQuickFixesLabel
        : placeholder == MarkerHoverPlaceholder.checking
        ? kMarkerHoverCheckingForQuickFixesLabel
        : placeholder == MarkerHoverPlaceholder.nbsp
        ? '\u00A0'
        : null,
  );
}
