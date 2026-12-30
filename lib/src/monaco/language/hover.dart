// Hover providers, their options, and one feature service that merges them.
//
// Upstream layout (`src/vs/editor/contrib/hover/browser/`):
// - `getHover.ts` runs every registered provider and validates each result
//   (`isValid`: the hover must carry both a non-empty `contents` and a
//   `range`), then yields it as a `HoverProviderResult`.
// - `markdownHoverParticipant.ts` turns each result into a `MarkdownHover`
//   (one rendered `.hover-row` per result, `ordinal` = provider index, range =
//   the provider range) and renders the parts sorted by `ordinal`.
// - `contentHoverRendered.ts` paints one `hoverHighlight` decoration over the
//   union (`Range.plusRange`) of all hover-part ranges.
// - `contentHoverController.ts` / `hoverOperation.ts` / `hoverUtils.ts` own
//   the `editor.hover.*` option semantics (delay, hidingDelay, sticky, above,
//   enabled).
// - `markdownHoverParticipant.ts` renders one increase/decrease verbosity
//   action per hover part whose result sets `canIncreaseVerbosity` /
//   `canDecreaseVerbosity`. The actions
//   (`editor.action.increaseHoverVerbosityLevel`,
//   `editor.action.decreaseHoverVerbosityLevel`, `hoverActions.ts`) re-query
//   that part's provider with `HoverContext.verbosityRequest` =
//   `{ verbosityDelta, previousHover }` (`common/languages.ts`) and replace the
//   part with the new result.
//
// The provider receives the model, model position and a cancellation token;
// providers are consulted in priority order; all non-null results are merged.
// Rendering is intentionally left to the widget layer (SemiCodeEditor).
//
// Copy / accessible text:
// - `hoverCopyButton.ts` `HoverCopyButton` is installed on every rendered
//   hover row (`contentHoverRendered.ts` `_createListenersForPart`) and copies
//   the row's text to the clipboard, announcing "Copied to clipboard".
// - `markdownHoverParticipant.ts` `getCopyContent` /
//   `getAccessibleContent` define *what* that text is; the functions at the
//   end of this file port them, and the widget layer renders the button.
import '../controller/editor_options.dart';
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';
import 'marker_hover.dart';
import 'markdown_string.dart';

/// 1:1: `editor.hover.enabled` (`'on' | 'off' | 'onKeyboardModifier'`).
enum MonacoHoverEnabled { on, off, onKeyboardModifier }

/// 1:1: `HoverVerbosityAction` (`src/vs/editor/common/languages.ts`).
///
/// `MarkdownHoverParticipant` adds one increase and one decrease action to a
/// hover part when the provider result sets `canIncreaseVerbosity` /
/// `canDecreaseVerbosity` (`markdownHoverParticipant.ts` `_renderHoverPart`).
enum MonacoHoverVerbosityAction { increase, decrease }

/// 1:1: `HoverContext` (`src/vs/editor/common/languages.ts`).
///
/// The optional fourth argument of upstream
/// `HoverProvider.provideHover(model, position, token, context)`; it is only
/// passed while a verbosity action re-queries the provider
/// (`MarkdownRenderedHoverParts._fetchHover`).
class MonacoHoverContext {
  const MonacoHoverContext({this.verbosityRequest});

  /// The verbosity delta and the provider's previous hover for the position.
  final MonacoHoverVerbosityRequest? verbosityRequest;
}

/// 1:1: `HoverVerbosityRequest` (`src/vs/editor/common/languages.ts`).
///
/// A provider receives this in [MonacoHoverContext.verbosityRequest] and either
/// returns a more/less detailed hover or `null` when the requested verbosity is
/// not available.
class MonacoHoverVerbosityRequest {
  const MonacoHoverVerbosityRequest({
    required this.verbosityDelta,
    required this.previousHover,
  });

  /// The delta by which to increase/decrease the hover verbosity level.
  ///
  /// Upstream starts at `+1` for an increase and `-1` for a decrease and adds
  /// the delta of the still-running operation it supersedes
  /// (`MarkdownRenderedHoverParts._fetchHover`).
  final int verbosityDelta;

  /// The provider's previous hover for the same position (`previousHover` in
  /// upstream `HoverVerbosityRequest`).
  final MonacoHover previousHover;
}

/// The `editor.hover` option group.
///
/// Mirrors upstream `EditorHover` in
/// `src/vs/editor/common/config/editorOptions.ts`: `enabled: 'on'`,
/// `delay: 300`, `hidingDelay: 300`, `sticky: true`, `above: true`,
/// `showLongLineWarning: true`. The editor widget reads the values from the
/// `HoverService` it was given; `showLongLineWarning` is stored for parity but
/// the long-line warnings it gates are not ported yet.
class MonacoHoverOptions {
  const MonacoHoverOptions({
    this.enabled = MonacoHoverEnabled.on,
    this.delay = 300,
    this.hidingDelay = 300,
    this.sticky = true,
    this.above = true,
    this.showLongLineWarning = true,
  }) : assert(delay >= 0 && delay <= 10000),
       assert(hidingDelay >= 0);

  /// `editor.hover.enabled`.
  final MonacoHoverEnabled enabled;

  /// `editor.hover.delay` in milliseconds (upstream range 0..10000).
  final int delay;

  /// `editor.hover.hidingDelay` in milliseconds.
  final int hidingDelay;

  /// `editor.hover.sticky`: keep the hover visible while the mouse is over it.
  final bool sticky;

  /// `editor.hover.above`: prefer showing hovers above the line.
  final bool above;

  /// `editor.hover.showLongLineWarning`.
  final bool showLongLineWarning;

  /// 1:1: `hoverUtils.shouldShowHover` — `'on'` always shows, `'off'` never
  /// shows, `'onKeyboardModifier'` requires the trigger modifier, i.e. the
  /// inverse of `editor.multiCursorModifier`.
  bool shouldShowHover({
    required MonacoMultiCursorModifier multiCursorModifier,
    required bool ctrlKey,
    required bool metaKey,
    required bool altKey,
  }) {
    switch (enabled) {
      case MonacoHoverEnabled.on:
        return true;
      case MonacoHoverEnabled.off:
        return false;
      case MonacoHoverEnabled.onKeyboardModifier:
        // 1:1: `hoverUtils.isTriggerModifierPressed`: with the Alt multi-cursor
        // modifier the trigger is Ctrl/Cmd, otherwise it is Alt.
        return multiCursorModifier == MonacoMultiCursorModifier.altKey
            ? ctrlKey || metaKey
            : altKey;
    }
  }
}

/// One provider result, rendered as its own hover row.
///
/// Upstream `MarkdownHover`: the `ordinal` is the provider index in registry
/// order (rendered parts are sorted by it), the range is the provider range
/// (`Hover.range`, required by upstream `getHover.ts isValid`) and is used for
/// the `hoverHighlight` decoration. The verbosity flags come from the
/// provider result (`Hover.canIncreaseVerbosity` /
/// `Hover.canDecreaseVerbosity`) and are what upstream
/// `HoverSource.supportsVerbosityAction` reads.
class MonacoHoverPart {
  const MonacoHoverPart({
    required this.contents,
    required this.ordinal,
    this.range,
    this.markdown,
    this.provider,
    this.sourceHover,
    this.canIncreaseVerbosity = false,
    this.canDecreaseVerbosity = false,
    this.copyContent,
    this.markerHover,
  });

  /// Markdown/plain text shown to the user.
  final String contents;

  /// The `IMarkdownString` with its rendering flags when the hover part came
  /// from a `MarkdownString`-carrying source (`Hover.contents` entries are
  /// `IMarkdownString`s upstream, `common/languages.ts` `Hover`; the long-line
  /// warning and the inlay-hint command link are `isTrusted: true`). Null for
  /// parts built from a plain [contents] string, which render with all flags
  /// off ([MonacoMarkdownString(contents)]).
  ///
  /// The widget layer passes this to `parseMonacoMarkdownString`, so
  /// `supportHtml` / `supportAlertSyntax` / `supportThemeIcons` / `isTrusted`
  /// / `baseUri` travel provider → part → renderer.
  final MonacoMarkdownString? markdown;

  /// The markdown string to render for this part: [markdown] when present,
  /// otherwise a plain [MonacoMarkdownString] over [contents].
  MonacoMarkdownString get markdownContents =>
      markdown ?? MonacoMarkdownString(contents);

  /// Optional model range the hover applies to.
  final Range? range;

  /// Provider index in registry (priority) order.
  final int ordinal;

  /// The provider that produced this part.
  ///
  /// Upstream `HoverSource` keeps the provider next to the result so a
  /// verbosity action can re-query the exact provider that owns the part.
  /// Null for parts a host builds directly (`HoverService` fills it in).
  final HoverProvider? provider;

  /// The provider's original result (`HoverSource.hover` upstream), when this
  /// part was produced by [HoverService].
  ///
  /// Kept so [MonacoHoverVerbosityRequest.previousHover] is the exact object a
  /// provider returned (including any parts it built itself), not a lossy
  /// reconstruction. Null for parts a host builds directly.
  final MonacoHover? sourceHover;

  /// 1:1: `Hover.canIncreaseVerbosity` (`common/languages.ts`).
  final bool canIncreaseVerbosity;

  /// 1:1: `Hover.canDecreaseVerbosity` (`common/languages.ts`).
  final bool canDecreaseVerbosity;

  /// 1:1: `MarkdownHover.copyContent` (`markdownHoverParticipant.ts`): the text
  /// `HoverCopyButton` copies for this row instead of the row's accessible
  /// text (`getCopyContent` = `copyContent ?? getAccessibleContent`).
  ///
  /// Null for provider-built rows (a `Hover` has no `copyContent`); a host
  /// that builds a part directly may set it, like upstream's participants.
  final String? copyContent;

  /// The marker hover part this row renders (`MarkerHover`), when the row
  /// comes from the synchronous marker hover participant
  /// (`MarkerHoverParticipant.computeSync`, `markerHoverParticipant.ts:79-106`).
  ///
  /// Provider rows, the unicode participant rows and inlay-hint rows leave it
  /// null. The overlay builds a `div.marker.hover-contents` row
  /// (`_renderMarkerHover`) for a non-null value instead of markdown, and
  /// `getAccessibleContent` for such a row is
  /// `markerHoverAccessibleContent(markerHover)` (`:123-129`).
  final MarkerHover? markerHover;

  /// 1:1: `HoverSource.supportsVerbosityAction`
  /// (`markdownHoverParticipant.ts`).
  bool supportsVerbosityAction(MonacoHoverVerbosityAction action) {
    switch (action) {
      case MonacoHoverVerbosityAction.increase:
        return canIncreaseVerbosity;
      case MonacoHoverVerbosityAction.decrease:
        return canDecreaseVerbosity;
    }
  }

  /// The provider result this part was built from, used for
  /// [MonacoHoverVerbosityRequest.previousHover].
  ///
  /// Upstream `HoverSource.hover` holds the provider's own `Hover`, not the
  /// merged editor hover, so a verbosity request sees the provider's previous
  /// result. Host-built parts without [sourceHover] fall back to a hover built
  /// from this part's contents/range/flags.
  MonacoHover get providerHover =>
      sourceHover ??
      MonacoHover(
        contents: contents,
        markdown: markdown,
        range: range,
        canIncreaseVerbosity: canIncreaseVerbosity,
        canDecreaseVerbosity: canDecreaseVerbosity,
      );
}

class MonacoHover {
  const MonacoHover({
    required this.contents,
    this.markdown,
    this.range,
    this.parts = const <MonacoHoverPart>[],
    this.canIncreaseVerbosity = false,
    this.canDecreaseVerbosity = false,
  });

  /// Markdown/plain text shown to the user.
  final String contents;

  /// The same content as an `IMarkdownString` with its flags when the result
  /// carries them (`Hover.contents` is `IMarkdownString[]` upstream; the port
  /// joins the entries into [contents] and renders [markdown] when the
  /// provider supplied flags). Null means the plain [contents] string with all
  /// flags off.
  final MonacoMarkdownString? markdown;

  /// Optional model range the hover applies to.
  final Range? range;

  /// Per-provider results (`MarkdownHover[]` upstream). Empty when this hover
  /// was built directly by a host instead of through [HoverService].
  final List<MonacoHoverPart> parts;

  /// 1:1: `Hover.canIncreaseVerbosity` (`common/languages.ts`): the merged
  /// result can show an "increase hover verbosity" action.
  ///
  /// [HoverService] ORs every provider result into this flag so the widget
  /// layer can decide whether to render the action without inspecting the
  /// parts.
  final bool canIncreaseVerbosity;

  /// 1:1: `Hover.canDecreaseVerbosity` (`common/languages.ts`).
  final bool canDecreaseVerbosity;

  /// The decoration range painted while the hover is visible.
  ///
  /// 1:1: `RenderedContentHoverParts._createEditorDecorations`:
  /// `Range.plusRange` of every hover part's range. Null-range parts are
  /// skipped; falls back to [range] when [parts] is empty.
  Range? get highlightRange {
    Range? highlight;
    for (final MonacoHoverPart part in parts) {
      final Range? partRange = part.range;
      if (partRange == null) continue;
      highlight = highlight == null ? partRange : highlight.plus(partRange);
    }
    return highlight ?? range;
  }
}

abstract interface class HoverProvider {
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  );
}

/// The port's model of upstream `HoverProvider`'s optional `HoverContext`
/// argument.
///
/// Upstream (`common/languages.ts`) has a single method
/// `provideHover(model, position, token, context?)`, and only providers that
/// honor `context.verbosityRequest` return a different result. A Dart override
/// cannot add an optional parameter to [HoverProvider.provideHover], so the
/// capability is a separate interface: [HoverService] calls
/// [provideHoverWithVerbosity] only for providers that implement it and
/// passes a [MonacoHoverContext] carrying
/// [MonacoHoverVerbosityRequest.verbosityDelta] and the previous provider
/// hover. Providers that implement only [HoverProvider] never see a delta and
/// keep their plain result.
abstract interface class HoverVerbosityProvider implements HoverProvider {
  /// Re-computes the hover for [position] with the requested verbosity.
  ///
  /// Mirrors upstream `provider.provideHover(model, hoverPosition, token,
  /// { verbosityRequest: { verbosityDelta, previousHover } })`
  /// (`markdownHoverParticipant.ts` `_fetchHover`): return `null` when the
  /// requested verbosity is unavailable.
  Future<MonacoHover?> provideHoverWithVerbosity(
    Document model,
    Position position,
    CancellationToken token,
    MonacoHoverContext context,
  );
}

class HoverService {
  HoverService([LanguageFeatureRegistry<HoverProvider>? registry])
    : registry = registry ?? LanguageFeatureRegistry<HoverProvider>();

  final LanguageFeatureRegistry<HoverProvider> registry;

  /// Upstream `editor.hover.*` backing values. The editor widget reads delay,
  /// hidingDelay, sticky, above and enabled from here.
  MonacoHoverOptions options = const MonacoHoverOptions();

  /// `HIDE_LONG_LINE_WARNING_HOVER_ACTION_ID` (`hoverContribution.ts`): once the
  /// user pressed "Don't Show Again" the long-line warnings stop. Upstream
  /// persists this through `editor.hover.showLongLineWarning = false`; the port
  /// keeps it on the service (the host can serialize it alongside the options).
  bool _suppressLongLineWarning = false;

  /// Suppresses the long-line hover warnings (the "Don't Show Again" action).
  void hideLongLineWarning() => _suppressLongLineWarning = true;

  /// Whether the long-line hover warnings are still shown.
  bool get showsLongLineWarning => !_suppressLongLineWarning;

  /// 1:1: `MarkdownRenderedHoverParts._ongoingHoverOperations`
  /// (`markdownHoverParticipant.ts`): the still-running verbosity operation per
  /// provider, so a new request can cancel it and accumulate its delta.
  final Map<HoverProvider, _OngoingHoverVerbosityOperation>
  _ongoingVerbosityOperations =
      <HoverProvider, _OngoingHoverVerbosityOperation>{};

  Future<MonacoHover?> provideHover({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<String> contents = <String>[];
    final List<MonacoHoverPart> parts = <MonacoHoverPart>[];
    Range? range;
    int ordinal = 0;
    bool canIncreaseVerbosity = false;
    bool canDecreaseVerbosity = false;
    // `MarkdownHoverParticipant.computeSync` (`markdownHoverParticipant.ts`
    // :100-148): before any provider runs, a hover anchored on a line that
    // `editor.stopRenderingLineAfter` truncates gets a synthetic warning part
    // (`index = 1000`, before the provider parts) while
    // `editor.hover.showLongLineWarning` is on.
    if (showsLongLineWarning) {
      final int? stopRenderingLineAfter =
          _stopRenderingLineAfter(controller);
      final int lineLength =
          controller.model.getLineLength(position.lineNumber);
      if (stopRenderingLineAfter != null &&
          stopRenderingLineAfter >= 0 &&
          lineLength > stopRenderingLineAfter &&
          position.column - 1 >= stopRenderingLineAfter) {
        // `markdownHoverParticipant.ts:120-132`: the warning markdown is
        // `{ value, isTrusted: true }` whose link is
        // `[Don't Show Again](command:...)`, so the `command:` link activates.
        const String longLineWarning =
            'Rendering paused for long line for performance reasons. '
            'This can be configured via `editor.stopRenderingLineAfter`. '
            '[Don\'t Show Again](command:$kHideLongLineWarningActionId)';
        parts.add(
          MonacoHoverPart(
            contents: longLineWarning,
            markdown: const MonacoMarkdownString(
              longLineWarning,
              isTrusted: true,
            ),
            ordinal: ordinal++,
            range: Range(
              position.lineNumber,
              stopRenderingLineAfter + 1,
              position.lineNumber,
              stopRenderingLineAfter + 2,
            ),
            copyContent: 'Rendering paused for long line for performance '
                'reasons. This can be configured via '
                '`editor.stopRenderingLineAfter`.',
          ),
        );
      }
    }
    // Candidate-scoring selection: upstream's
    // `getHoverProviderResultsAsAsyncIterable` feeds this loop from
    // `registry.ordered(model, recursive)` (`getHover.ts:37-39`), which scores
    // every registration against the model's URI/language/synchronicity
    // (`languageFeatureRegistry.ts:171-203`) and returns them in
    // `_compareByScoreAndTime` order (`:210-232`). The default `recursive` is
    // `false` for the production `_executeHoverProvider` command
    // (`getHover.ts:51-54`); `recursive = true` only suppresses the exclusive
    // selector takeover (`:191-203`), which the candidate path already models.
    // The loop keeps upstream's ordinal = index within that ordered list
    // (`providers.map((provider, index) => executeProvider(provider, index,
    // …))`, `getHover.ts:40`), so a language-id-only `providersFor` would both
    // mis-score scheme/glob selectors and hand out ordinals for providers the
    // ordered list excluded.
    for (final HoverProvider provider in registry
        .providersForCandidate(controller.languageFeatureCandidate)) {
      if (effectiveToken.isCancelled) break;
      final int providerOrdinal = ordinal++;
      try {
        final MonacoHover? result = await provider.provideHover(
          controller.model,
          position,
          effectiveToken,
        );
        if (result != null &&
            result.contents.isNotEmpty &&
            !effectiveToken.isCancelled) {
          contents.add(result.contents);
          canIncreaseVerbosity =
              canIncreaseVerbosity || result.canIncreaseVerbosity;
          canDecreaseVerbosity =
              canDecreaseVerbosity || result.canDecreaseVerbosity;
          parts.add(
            MonacoHoverPart(
              contents: result.contents,
              markdown: result.markdown,
              range: result.range,
              ordinal: providerOrdinal,
              provider: provider,
              sourceHover: result,
              canIncreaseVerbosity: result.canIncreaseVerbosity,
              canDecreaseVerbosity: result.canDecreaseVerbosity,
            ),
          );
          range ??= result.range;
        }
      } catch (_) {
        // A failing provider must not take down other hover providers.
        continue;
      }
    }
    // Upstream pushes the long-line warning *before* any provider runs, so a
    // hover anchored on a truncated line shows the warning even when no
    // provider returns anything. `contents` is the joined provider text; when
    // only the synthetic warning exists it is the warning text.
    final String joinedContents = contents.isEmpty
        ? parts.map((MonacoHoverPart part) => part.contents).join('\n\n---\n\n')
        : contents.join('\n\n---\n\n');
    if (joinedContents.isEmpty && parts.isEmpty) return null;
    // Note: upstream `getHover.ts isValid` drops results without a range. This
    // port keeps the range optional so existing providers (and the documented
    // `MonacoHover` contract) keep working; [MonacoHover.highlightRange] simply
    // has no highlight for those results.
    return MonacoHover(
      contents: joinedContents,
      range: range,
      parts: parts,
      canIncreaseVerbosity: canIncreaseVerbosity,
      canDecreaseVerbosity: canDecreaseVerbosity,
    );
  }

  /// `editor.stopRenderingLineAfter` as the controller resolves it
  /// (`MoveLinesCommand`/`SemiCodeEditor` read the same effective value).
  int? _stopRenderingLineAfter(MonacoEditorController controller) {
    final Object? value = controller.options.optionValue('stopRenderingLineAfter');
    return value is int ? value : null;
  }

  /// `HIDE_LONG_LINE_WARNING_HOVER_ACTION_ID` (`hoverActionIds.ts:24`,
  /// `hoverContribution.ts:39`): the command the "Don't Show Again" link in
  /// the long-line warning runs.
  static const String kHideLongLineWarningActionId =
      'editor.action.hideLongLineWarningHover';

  /// Whether [hover] can run the [action] verbosity action.
  ///
  /// 1:1: `MarkdownRenderedHoverParts.doesMarkdownHoverAtIndexSupportVerbosityAction`
  /// (`markdownHoverParticipant.ts`): the rendered part must exist and its
  /// provider result must set the matching capability flag.
  bool supportsVerbosityAction(
    MonacoHover hover,
    MonacoHoverVerbosityAction action, {
    int partIndex = 0,
  }) {
    if (partIndex < 0 || partIndex >= hover.parts.length) return false;
    return hover.parts[partIndex].supportsVerbosityAction(action);
  }

  /// Re-computes one hover part at a higher/lower verbosity.
  ///
  /// Mirrors upstream `MarkdownRenderedHoverParts.updateMarkdownHoverPartVerbosityLevel`
  /// / `_fetchHover` (`markdownHoverParticipant.ts`), which
  /// `ContentHoverController.updateHoverVerbosityLevel` drives from the
  /// `editor.action.increaseHoverVerbosityLevel` /
  /// `editor.action.decreaseHoverVerbosityLevel` actions (`hoverActions.ts`):
  ///
  ///   * only the part at [partIndex] is re-queried; the other provider results
  ///     are kept and merged again;
  ///   * a part whose result does not set the capability flag, or whose
  ///     provider does not implement [HoverVerbosityProvider], yields `null`
  ///     (upstream `supportsVerbosityAction` gate);
  ///   * a still-running operation for the same provider is cancelled and its
  ///     delta is added to this request's delta;
  ///   * the new result replaces the part's contents, keeps the original part
  ///     range/ordinal (upstream `new MarkdownHover(..., initialHoverPart.range,
  ///     newHover.contents, ...)`);
  ///   * a failing provider, a request superseded by a newer one and an empty
  ///     result yield `null`, leaving the caller's hover untouched
  ///     (`onUnexpectedExternalError` / `if (!newHover) return undefined`).
  ///
  /// Two deliberate deviations from upstream's `_fetchHover` (reported as
  /// MON-F-27 differences): a result that arrives after its request was
  /// superseded is dropped (upstream only cancels the old token and applies
  /// whatever the provider resolves), and a result with empty contents is
  /// dropped (the port reuses `getHover.ts isValid`'s non-empty-contents rule
  /// for the update).
  ///
  /// `editor.action.showHover` / `editor.action.showDefinitionPreviewHover`
  /// do **not** pass a verbosity delta upstream (`hoverActions.ts`
  /// `ShowOrFocusHoverAction` / `ShowDefinitionPreviewHoverAction` only show
  /// the hover at the cursor); the delta comes exclusively from the verbosity
  /// actions above.
  Future<MonacoHover?> updateHoverVerbosityLevel({
    required MonacoEditorController controller,
    required Position position,
    required MonacoHover hover,
    required MonacoHoverVerbosityAction action,
    int partIndex = 0,
  }) async {
    if (partIndex < 0 || partIndex >= hover.parts.length) return null;
    final MonacoHoverPart part = hover.parts[partIndex];
    // Upstream `_fetchHover` is only reached after
    // `supportsVerbosityAction(action)` returned true.
    if (!part.supportsVerbosityAction(action)) return null;
    final HoverProvider? provider = part.provider;
    if (provider is! HoverVerbosityProvider) return null;

    int verbosityDelta = action == MonacoHoverVerbosityAction.increase ? 1 : -1;
    final _OngoingHoverVerbosityOperation? ongoing =
        _ongoingVerbosityOperations[provider];
    if (ongoing != null) {
      // 1:1: `_fetchHover`: `ongoingHoverOperation.tokenSource.cancel();
      // verbosityDelta += ongoingHoverOperation.verbosityDelta;`
      ongoing.tokenSource.cancel();
      verbosityDelta += ongoing.verbosityDelta;
    }
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    final _OngoingHoverVerbosityOperation operation =
        _OngoingHoverVerbosityOperation(verbosityDelta, tokenSource);
    _ongoingVerbosityOperations[provider] = operation;

    MonacoHover? result;
    bool cancelled = false;
    try {
      result = await provider.provideHoverWithVerbosity(
        controller.model,
        position,
        tokenSource.token,
        MonacoHoverContext(
          verbosityRequest: MonacoHoverVerbosityRequest(
            verbosityDelta: verbosityDelta,
            previousHover: part.providerHover,
          ),
        ),
      );
    } catch (_) {
      // 1:1: `onUnexpectedExternalError(e); ... return hover` — a failing
      // verbosity provider must not break the visible hover.
      result = null;
    } finally {
      // `CancellationTokenSource.dispose()` also cancels the token in this
      // port, so remember the cancellation state before disposing.
      cancelled = tokenSource.isCancelled;
      tokenSource.dispose();
      // Upstream deletes the entry unconditionally; this port only clears its
      // own entry so a superseded operation cannot remove the operation that
      // replaced it.
      if (identical(_ongoingVerbosityOperations[provider], operation)) {
        _ongoingVerbosityOperations.remove(provider);
      }
    }

    if (result == null || result.contents.isEmpty || cancelled) {
      return null;
    }

    // 1:1: `MarkdownRenderedHoverParts._updateRenderedHoverPart`: render the
    // provider result in place of the old part, with the original range and
    // ordinal, then merge the parts again.
    final List<MonacoHoverPart> updatedParts = <MonacoHoverPart>[
      ...hover.parts,
    ];
    updatedParts[partIndex] = MonacoHoverPart(
      contents: result.contents,
      markdown: result.markdown,
      range: part.range,
      ordinal: part.ordinal,
      provider: provider,
      sourceHover: result,
      canIncreaseVerbosity: result.canIncreaseVerbosity,
      canDecreaseVerbosity: result.canDecreaseVerbosity,
    );
    bool canIncreaseVerbosity = false;
    bool canDecreaseVerbosity = false;
    final List<String> contents = <String>[];
    for (final MonacoHoverPart updated in updatedParts) {
      contents.add(updated.contents);
      canIncreaseVerbosity =
          canIncreaseVerbosity || updated.canIncreaseVerbosity;
      canDecreaseVerbosity =
          canDecreaseVerbosity || updated.canDecreaseVerbosity;
    }
    return MonacoHover(
      contents: contents.join('\n\n---\n\n'),
      range: hover.range,
      parts: updatedParts,
      canIncreaseVerbosity: canIncreaseVerbosity,
      canDecreaseVerbosity: canDecreaseVerbosity,
    );
  }
}

/// One in-flight [HoverService.updateHoverVerbosityLevel] call.
class _OngoingHoverVerbosityOperation {
  _OngoingHoverVerbosityOperation(this.verbosityDelta, this.tokenSource);

  final int verbosityDelta;
  final CancellationTokenSource tokenSource;
}

// ---------------------------------------------------------------------------
// Copy button and accessible text (`hoverCopyButton.ts`,
// `markdownHoverParticipant.ts`, `contentHoverRendered.ts`).
// ---------------------------------------------------------------------------

/// Localized label and tooltip of the hover copy button:
/// `localize('hover.copy', "Copy")` (`hoverCopyButton.ts`, passed to
/// `SimpleButton` as its `label`, which is the button's `aria-label`).
const String monacoHoverCopyLabel = 'Copy';

/// `aria.status` text after a successful copy:
/// `localize('hover.copied', "Copied to clipboard")`
/// (`HoverCopyButton._copyContent`).
const String monacoHoverCopiedAnnouncement = 'Copied to clipboard';

/// `Codicon.copy`, the icon `HoverCopyButton` is built with.
const String monacoHoverCopyIcon = 'copy';

/// 1:1: `MarkdownRenderedHoverParts.getCopyContent`
/// (`markdownHoverParticipant.ts`):
/// `hoverPart.copyContent ?? this.getAccessibleContent(hoverPart)`.
///
/// [accessibleContent] is the caller-supplied `getAccessibleContent` result:
/// it measures the *rendered* row (`hoverElement.innerText`, whitespace runs
/// collapsed), which lives in the widget layer in this port. Returns `null` for
/// an index that is not a rendered row, which is what keeps `HoverCopyButton`
/// off such a row (`contentHoverRendered.ts` `_createListenersForPart` only
/// installs the button on a rendered hover part and reads this same value).
String? monacoHoverCopyContent(
  List<MonacoHoverPart> parts,
  int index,
  String? accessibleContent,
) {
  if (index < 0 || index >= parts.length) return null;
  return parts[index].copyContent ?? accessibleContent;
}

/// `HoverCopyButton._copyContent`: `if (content) { await
/// this._clipboardService.writeText(content); status(...); }` — an empty part
/// writes nothing and announces nothing.
bool monacoHoverCopiesContent(String? content) =>
    content != null && content.isNotEmpty;

/// 1:1: `MarkdownRenderedHoverParts.getAccessibleContent`
/// (`markdownHoverParticipant.ts`):
/// `renderedHoverPart.hoverElement.innerText.replace(/[^\S\n\r]+/gu, ' ')`.
///
/// [innerText] stands in for the DOM `innerText` of the rendered row; the
/// whitespace collapse is upstream's expression verbatim (newlines and returns
/// are kept, everything else in `[^\S\n\r]` collapses to one space).
String monacoHoverAccessibleContent(String innerText) =>
    innerText.replaceAll(RegExp('[^\\S\\n\\r]+'), ' ');
