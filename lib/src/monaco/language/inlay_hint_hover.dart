// Inlay-hint hover contents.
//
// Upstream reference (`bfbf12b35b9`):
// `src/vs/editor/contrib/inlayHints/browser/inlayHintsHover.ts`
// (`InlayHintsHover.computeAsync`), which emits `MarkdownHover`s for
//   (1)  the hint tooltip                        → ordinal 0
//   (1.2) "Double-click to insert" when textEdits → ordinal 10001
//   (2)  the label part tooltip                  → ordinal 1
//   (2.2) the link hint (definition / command)   → ordinal 10000
//   (3)  the part location's own hover results   → ordinals 2 + result ordinal
//
// The port produces [MonacoHoverPart] values (contents + ordinal + range) so the
// editor's hover widget can render/sort them like any other markdown hover
// participant. Resolving the part's `location` model and querying its hover
// providers needs the model resolver service, which the port does not have:
// [InlayHintsHover.computePartsAsync] takes an [InlayHintLocationHoverResolver]
// hook that supplies the location's hover results (contents + provider
// ordinal); `computeParts` still accepts already-computed contents for a
// synchronous caller. The hook is reported to the host (SemiCodeEditor).
import '../controller/editor_options.dart' show MonacoMultiCursorModifier;
import '../textbuffer/range.dart' show Range;
import 'code_lens.dart' show MonacoCommand;
import 'hover.dart' show MonacoHoverPart;
import 'markdown_string.dart';
import 'inlay_hint.dart';
import 'language_features.dart'
    show CancellationToken, CancellationTokenSource;
import 'navigation.dart' show MonacoLocation;

/// One hover result obtained for a label part's `location` target.
///
/// Upstream `_resolveInlayHintLabelPartHover` iterates
/// `getHoverProviderResultsAsAsyncIterable(hoverProvider, model, position,
/// token)` and for each non-empty result emits
/// `new MarkdownHover(this, part.item.anchor.range, item.hover.contents, false,
/// 2 + item.ordinal)`. [ordinal] is that result's `item.ordinal` (the hover
/// provider's registry index); [contents] is the text the port's hover model
/// carries (`MonacoHoverPart.contents`).
class InlayHintLocationHover {
  const InlayHintLocationHover({
    required this.contents,
    required this.ordinal,
  });

  final String contents;
  final int ordinal;

  @override
  String toString() => 'InlayHintLocationHover($ordinal, "$contents")';
}

/// The host hook that resolves the hover results of a part's `location`
/// (`_resolveInlayHintLabelPartHover`).
///
/// Upstream creates a model reference for `location.uri`, returns early when
/// `hoverProvider.has(model)` is false, and queries the hover providers at
/// `(range.startLineNumber, range.startColumn)`. The port has no
/// `ITextModelService` / multi-model hover registry, so the host supplies the
/// already-resolved results: a same-document resolver can call
/// `HoverService.provideHover(controller: controller, position: ...)` and map
/// its `parts` to `InlayHintLocationHover(contents: part.contents, ordinal:
/// part.ordinal)`. Return an empty list when the target model has no hover
/// provider (upstream's early return); throwing loses only the location
/// hovers (provider failures are isolated upstream).
typedef InlayHintLocationHoverResolver =
    Future<List<InlayHintLocationHover>> Function(
      MonacoLocation location,
      CancellationToken token,
    );

/// 1:1: `InlayHintsHover`.
abstract final class InlayHintsHover {
  /// `new MarkdownHover(this, anchor.range, [itemTooltip], false, 0)`.
  static const int itemTooltipOrdinal = 0;

  /// `... [partTooltip], false, 1`.
  static const int partTooltipOrdinal = 1;

  /// `... [new MarkdownString().appendText(localize('hint.dbl', ...))], 10001`.
  static const int doubleClickHintOrdinal = 10001;

  /// `... [linkHint], 10000`.
  static const int linkHintOrdinal = 10000;

  /// `... [item.hover.contents], 2 + item.ordinal` — the base of the part
  /// location's own hovers.
  static const int labelLocationHoverBaseOrdinal = 2;

  /// `localize('hint.dbl', "Double-click to insert")`.
  static const String doubleClickHintText = 'Double-click to insert';

  /// 1:1: `computeAsync` without the location-hover resolution.
  ///
  /// [labelLocationHovers] are the hover *contents* of the part's `location`,
  /// already fetched by the caller; they are emitted with
  /// [labelLocationHoverBaseOrdinal] + index (the legacy string-only shape).
  /// [labelLocationHoverResults] carry each result's own provider ordinal, so
  /// they are emitted with [labelLocationHoverBaseOrdinal] + `result.ordinal`
  /// — upstream's `2 + item.ordinal`. Non-empty contents only
  /// (`isEmptyMarkdownString` upstream).
  ///
  /// Emission order matches upstream (item tooltip, double-click hint, part
  /// tooltip, link hint, location hovers); the ordinals are what the hover
  /// widget sorts by, so callers may render in ordinal order instead.
  static List<MonacoHoverPart> computeParts({
    required RenderedInlayHintLabelPart part,
    required MonacoMultiCursorModifier multiCursorModifier,
    required bool isMacintosh,
    List<String> labelLocationHovers = const <String>[],
    List<InlayHintLocationHover> labelLocationHoverResults =
        const <InlayHintLocationHover>[],
  }) {
    final InlayHintItem item = part.item;
    final InlayHintLabelPart labelPart = part.part;
    final MonacoHoverPart? itemTooltip = _markdownPart(
      item.hint.tooltip,
      item.anchor.range,
      itemTooltipOrdinal,
    );
    final MonacoHoverPart? doubleClick = item.hint.hasTextEdits
        ? MonacoHoverPart(
            contents: doubleClickHintText,
            ordinal: doubleClickHintOrdinal,
            range: item.anchor.range,
          )
        : null;
    final MonacoHoverPart? partTooltip = _markdownPart(
      labelPart.tooltip,
      item.anchor.range,
      partTooltipOrdinal,
    );
    final String? linkHint = linkHintText(
      labelPart,
      multiCursorModifier: multiCursorModifier,
      isMacintosh: isMacintosh,
    );
    final List<InlayHintLocationHover> locationHovers =
        <InlayHintLocationHover>[
      for (int i = 0; i < labelLocationHovers.length; i++)
        InlayHintLocationHover(contents: labelLocationHovers[i], ordinal: i),
      ...labelLocationHoverResults,
    ];
    final List<MonacoHoverPart> result = <MonacoHoverPart>[
      ?itemTooltip,
      ?doubleClick,
      ?partTooltip,
      if (linkHint != null)
        MonacoHoverPart(
          contents: linkHint,
          // `inlayHintsHover.ts:135`: the command hint is constructed with
          // `{ isTrusted: true }`, so its `command:` link activates.
          markdown: linkHintTextForCommand(linkHint, labelPart),
          ordinal: linkHintOrdinal,
          range: item.anchor.range,
        ),
      for (final InlayHintLocationHover hover in locationHovers)
        if (hover.contents.isNotEmpty)
          MonacoHoverPart(
            contents: hover.contents,
            ordinal: labelLocationHoverBaseOrdinal + hover.ordinal,
            range: item.anchor.range,
          ),
    ];
    return result;
  }

  /// 1:1: `_resolveInlayHintLabelPartHover` — the part's `location` hover
  /// results, filtered to non-empty contents (`isEmptyMarkdownString`).
  ///
  /// Returns no results when the part has no `location`, no resolver was
  /// supplied, the target model has no hover provider (the resolver returns
  /// an empty list), or the token was cancelled. A throwing resolver loses
  /// only the location hovers.
  static Future<List<InlayHintLocationHover>> resolveLabelPartLocationHovers({
    required RenderedInlayHintLabelPart part,
    InlayHintLocationHoverResolver? resolver,
    CancellationToken? token,
  }) async {
    final MonacoLocation? location = part.part.location;
    if (location == null || resolver == null) {
      return const <InlayHintLocationHover>[];
    }
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    if (effectiveToken.isCancelled) {
      return const <InlayHintLocationHover>[];
    }
    List<InlayHintLocationHover> results;
    try {
      results = await resolver(location, effectiveToken);
    } catch (_) {
      return const <InlayHintLocationHover>[];
    }
    if (effectiveToken.isCancelled) {
      return const <InlayHintLocationHover>[];
    }
    return <InlayHintLocationHover>[
      for (final InlayHintLocationHover result in results)
        if (result.contents.isNotEmpty) result,
    ];
  }

  /// 1:1: the `(3)` branch's hover parts — each result anchored on
  /// `part.item.anchor.range` with ordinal `2 + result.ordinal`.
  static List<MonacoHoverPart> labelLocationHoverParts({
    required RenderedInlayHintLabelPart part,
    required List<InlayHintLocationHover> results,
  }) =>
      <MonacoHoverPart>[
        for (final InlayHintLocationHover result in results)
          if (result.contents.isNotEmpty)
            MonacoHoverPart(
              contents: result.contents,
              ordinal: labelLocationHoverBaseOrdinal + result.ordinal,
              range: part.item.anchor.range,
            ),
      ];

  /// 1:1: `computeAsync` — resolves the hint item, then the part location's
  /// own hover results through [resolveLabelLocationHovers], and emits the
  /// same parts as [computeParts] (location results with `2 + ordinal`).
  ///
  /// Upstream awaits `part.item.resolve(token)` first; a cancelled token
  /// yields no parts at all. Without a resolver (or without a `location`) only
  /// the synchronous parts are produced — the host hook is what
  /// [SemiCodeEditor] still has to wire (model reference + target hover
  /// providers).
  static Future<List<MonacoHoverPart>> computePartsAsync({
    required RenderedInlayHintLabelPart part,
    required MonacoMultiCursorModifier multiCursorModifier,
    required bool isMacintosh,
    InlayHintLocationHoverResolver? resolveLabelLocationHovers,
    CancellationToken? token,
    List<String> labelLocationHovers = const <String>[],
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    await part.item.resolve(effectiveToken);
    if (effectiveToken.isCancelled) return const <MonacoHoverPart>[];
    final List<InlayHintLocationHover> locationHovers =
        await resolveLabelPartLocationHovers(
      part: part,
      resolver: resolveLabelLocationHovers,
      token: effectiveToken,
    );
    if (effectiveToken.isCancelled) return const <MonacoHoverPart>[];
    return computeParts(
      part: part,
      multiCursorModifier: multiCursorModifier,
      isMacintosh: isMacintosh,
      labelLocationHovers: labelLocationHovers,
      labelLocationHoverResults: locationHovers,
    );
  }

  /// 1:1: the keyboard label used by the link hint:
  /// `useMetaKey = editor.multiCursorModifier === 'altKey'`, then
  /// `cmd + click` / `ctrl + click` (meta) or `option + click` / `alt + click`.
  static String linkKeybindingLabel({
    required MonacoMultiCursorModifier multiCursorModifier,
    required bool isMacintosh,
  }) {
    final bool useMetaKey =
        multiCursorModifier == MonacoMultiCursorModifier.altKey;
    if (useMetaKey) {
      return isMacintosh ? 'cmd + click' : 'ctrl + click';
    }
    return isMacintosh ? 'option + click' : 'alt + click';
  }

  /// 1:1: the `(2.2)` branch of `computeAsync`:
  /// * both location and command → "Go to Definition (kb), right click for more";
  /// * location only → "Go to Definition (kb)";
  /// * command only → `[Execute Command](command:... "title") (kb)`.
  static String? linkHintText(
    InlayHintLabelPart part, {
    required MonacoMultiCursorModifier multiCursorModifier,
    required bool isMacintosh,
  }) {
    final String kb = linkKeybindingLabel(
      multiCursorModifier: multiCursorModifier,
      isMacintosh: isMacintosh,
    );
    if (part.location != null && part.command != null) {
      return 'Go to Definition ($kb), right click for more';
    }
    if (part.location != null) {
      return 'Go to Definition ($kb)';
    }
    final MonacoCommand? command = part.command;
    if (command == null) return null;
    // Upstream: `new MarkdownString('[...](${asCommandLink(part.command)}
    // "${part.command.title}") (${kb})', { isTrusted: true })`.
    return '[Execute Command](${asCommandLink(command)} "${command.title}") '
        '($kb)';
  }

  /// The [MonacoMarkdownString] for the trusted command-link hint (null when
  /// the hint is a location-only / plain sentence, not a `command:` link).
  static MonacoMarkdownString? linkHintTextForCommand(
    String? linkHint,
    InlayHintLabelPart part,
  ) {
    if (linkHint == null) return null;
    if (part.location != null || part.command == null) return null;
    return MonacoMarkdownString(linkHint, isTrusted: true);
  }

  static MonacoHoverPart? _markdownPart(
    String? contents,
    Range range,
    int ordinal,
  ) {
    if (contents == null || contents.isEmpty) return null;
    return MonacoHoverPart(contents: contents, ordinal: ordinal, range: range);
  }
}
