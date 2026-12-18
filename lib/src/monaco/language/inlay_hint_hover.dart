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
// the caller passes the already-computed location hovers in, and that is
// reported as a hook.
import '../controller/editor_options.dart' show MonacoMultiCursorModifier;
import '../textbuffer/range.dart' show Range;
import 'code_lens.dart' show MonacoCommand;
import 'hover.dart' show MonacoHoverPart;
import 'inlay_hint.dart';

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
  /// [labelLocationHoverBaseOrdinal] + index.
  ///
  /// Emission order matches upstream (item tooltip, double-click hint, part
  /// tooltip, link hint, location hovers); the ordinals are what the hover
  /// widget sorts by, so callers may render in ordinal order instead.
  static List<MonacoHoverPart> computeParts({
    required RenderedInlayHintLabelPart part,
    required MonacoMultiCursorModifier multiCursorModifier,
    required bool isMacintosh,
    List<String> labelLocationHovers = const <String>[],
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
    final List<MonacoHoverPart> result = <MonacoHoverPart>[
      ?itemTooltip,
      ?doubleClick,
      ?partTooltip,
      if (linkHint != null)
        MonacoHoverPart(
          contents: linkHint,
          ordinal: linkHintOrdinal,
          range: item.anchor.range,
        ),
      for (int i = 0; i < labelLocationHovers.length; i++)
        MonacoHoverPart(
          contents: labelLocationHovers[i],
          ordinal: labelLocationHoverBaseOrdinal + i,
          range: item.anchor.range,
        ),
    ];
    return result;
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

  static MonacoHoverPart? _markdownPart(
    String? contents,
    Range range,
    int ordinal,
  ) {
    if (contents == null || contents.isEmpty) return null;
    return MonacoHoverPart(contents: contents, ordinal: ordinal, range: range);
  }
}
