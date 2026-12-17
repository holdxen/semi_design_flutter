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
//
// The provider receives the model, model position and a cancellation token;
// providers are consulted in priority order; all non-null results are merged.
// Rendering is intentionally left to the widget layer (SemiCodeEditor).
import '../controller/editor_options.dart';
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

/// 1:1: `editor.hover.enabled` (`'on' | 'off' | 'onKeyboardModifier'`).
enum MonacoHoverEnabled { on, off, onKeyboardModifier }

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
/// the `hoverHighlight` decoration.
class MonacoHoverPart {
  const MonacoHoverPart({
    required this.contents,
    required this.ordinal,
    this.range,
  });

  /// Markdown/plain text shown to the user.
  final String contents;

  /// Optional model range the hover applies to.
  final Range? range;

  /// Provider index in registry (priority) order.
  final int ordinal;
}

class MonacoHover {
  const MonacoHover({
    required this.contents,
    this.range,
    this.parts = const <MonacoHoverPart>[],
  });

  /// Markdown/plain text shown to the user.
  final String contents;

  /// Optional model range the hover applies to.
  final Range? range;

  /// Per-provider results (`MarkdownHover[]` upstream). Empty when this hover
  /// was built directly by a host instead of through [HoverService].
  final List<MonacoHoverPart> parts;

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

class HoverService {
  HoverService([LanguageFeatureRegistry<HoverProvider>? registry])
    : registry = registry ?? LanguageFeatureRegistry<HoverProvider>();

  final LanguageFeatureRegistry<HoverProvider> registry;

  /// Upstream `editor.hover.*` backing values. The editor widget reads delay,
  /// hidingDelay, sticky, above and enabled from here.
  MonacoHoverOptions options = const MonacoHoverOptions();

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
    for (final HoverProvider provider in registry.providersFor(
      controller.languageId,
    )) {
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
          parts.add(
            MonacoHoverPart(
              contents: result.contents,
              range: result.range,
              ordinal: providerOrdinal,
            ),
          );
          range ??= result.range;
        }
      } catch (_) {
        // A failing provider must not take down other hover providers.
        continue;
      }
    }
    if (contents.isEmpty) return null;
    // Note: upstream `getHover.ts isValid` drops results without a range. This
    // port keeps the range optional so existing providers (and the documented
    // `MonacoHover` contract) keep working; [MonacoHover.highlightRange] simply
    // has no highlight for those results.
    return MonacoHover(
      contents: contents.join('\n\n---\n\n'),
      range: range,
      parts: parts,
    );
  }
}
