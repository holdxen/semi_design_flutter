// Inlay-hint rendering as real injected text on the model.
//
// Upstream reference (`bfbf12b35b9`): the decoration half of
// `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts`
// (`_updateHintsDecorators`, `_getLayoutInfo`, `fixSpace`,
// `_MAX_DECORATORS`, `InlayHintDecorationRenderInfo`, `_fillInColors`).
//
// This is the port's answer to "can inlay hints be folded/wrapped as injected
// text instead of an overlay?" — yes: a hint is one `before`/`after` decoration
// on its anchor range whose `ModelDecorationInjectedTextOptions` carries the
// label, the cursor stops and the whitespace width. The model then exposes the
// runs through `Document.getInjectedTextInInterval` /
// `TextModel.getLineInjectedText`, `LineInjectedText.applyInjectedText` builds
// the rendered line, and [InjectedTextProjection] answers the column mapping
// and caret-movement questions.
//
// Mapped from upstream:
//  * `paddingLeft` / `paddingRight` become width-only injections
//    (`content: ''` plus `widthInEm = ((fontSize / 3) | 0) / editorFontSize`),
//    with the trailing one asking for a right cursor stop;
//  * each label part is its own injection, `attachedData` is a
//    [RenderedInlayHintLabelPart] so hover / the link gesture can find the part
//    (upstream `RenderedInlayHintLabelPart(item, index)`);
//  * a label space/tab becomes a no-break space ([fixInlayHintSpace]) so the
//    hint never wraps inside itself;
//  * the last part without `paddingRight` gets
//    [InjectedTextCursorStops.right], everything else [InjectedTextCursorStops.none]
//    (upstream `isLast && !item.hint.paddingRight ? Right : None`);
//  * a line's labels are trimmed to `maximumLength` with a trailing `…`
//    (`currentLineInfo.totalLen` bookkeeping), and the decoration list stops
//    after [maxDecorations] injections;
//  * `_getLayoutInfo` resolves the effective font size / family and
//    `isUniform` exactly as upstream does;
//  * `_updateHintsDecorators`' per-part `CssProperties` (font size/family,
//    vertical align, unicode bidi, cursor, active-link underline/colour and the
//    `editor.inlayHints.padding` box with its per-corner border radius) are
//    computed into [InlayHintCssProperties] next to the decoration; the port
//    has no DOM/CSS, so a host style hook applies those values to the row;
//  * `_update`'s `RenderMode` is [InlayHintRenderMode]: when `invisible` the
//    decoration is still created but carries no `before`/`after` injection;
//  * `widthInEm` is an em measurement against the *editor* font size:
//    [injectedTextWidthInPixelsForRun] is the exact pixel width and
//    [injectedTextCellsForRun] converts it with a host text measurement
//    (falling back to the supplied `charWidth` only when unavailable).
//
// Not ported here (they need editor state, reported as hooks): the
// `_cursorInfo` fixed-length pass (it keeps the caret from jumping while
// typing), the accessibility `getInlayHintsForLine` view, and applying
// [InlayHintCssProperties] / a host `measureText` in the row renderer
// (`EditorViewport` / `MonacoEditorView`) and feeding the hovered
// `activePart` / trigger-modifier state and [InlayHintRenderMode] from
// `SemiCodeEditor`.
import '../controller/editor_options.dart'
    show MonacoInlayHintsEnabled, monacoDefaultFontFamily;
import '../language/inlay_hint.dart';
import '../textbuffer/decorations.dart'
    show DecorationSpec, ModelDecoration, ModelDecorationInjectedTextOptions;
import '../textbuffer/document.dart';
import '../textbuffer/interval_tree.dart'
    show DecorationOptionsLike, TrackedRangeStickiness;
import '../textbuffer/line_injected_text.dart';
import 'font_family.dart' show resolveMonacoFontFamily;

/// Sentinel attached to a padding whitespace injection.
///
/// 1:1: `InlayHintsController._whitespaceData` — the fixed-length pass checks
/// `opts.attachedData !== InlayHintsController._whitespaceData` to skip
/// whitespace runs.
class InlayHintWhitespaceData {
  const InlayHintWhitespaceData();

  @override
  String toString() => 'InlayHintWhitespaceData';
}

/// The shared padding-whitespace payload.
const InlayHintWhitespaceData inlayHintWhitespaceData =
    InlayHintWhitespaceData();

/// 1:1: `InlayHintsController`'s private `RenderMode` (`Normal`, `Invisible`).
///
/// In `Invisible` mode `_updateHintsDecorators` still creates the decoration
/// (and its metadata) but leaves `[item.anchor.direction]` undefined, so no
/// injected text exists for the row, the hit test or the caret projection.
enum InlayHintRenderMode { normal, invisible }

/// 1:1: `_update()`'s `_activeRenderMode` for the current modifier state.
///
/// `enabled === 'on'` → always normal, `'off'` → always invisible,
/// `'onUnlessPressed'` → invisible while `Alt+Ctrl` (macOS `Ctrl+Option`) is
/// held, `'offUnlessPressed'` → normal only while it is held
/// (`e.altKey && e.ctrlKey && !(e.shiftKey || e.metaKey)`).
InlayHintRenderMode inlayHintRenderModeFor(
  MonacoInlayHintsEnabled enabled, {
  bool altKey = false,
  bool ctrlKey = false,
  bool shiftKey = false,
  bool metaKey = false,
}) =>
    enabled.showsInlayHints(
      altKey: altKey,
      ctrlKey: ctrlKey,
      shiftKey: shiftKey,
      metaKey: metaKey,
    )
        ? InlayHintRenderMode.normal
        : InlayHintRenderMode.invisible;

/// 1:1: `InlayHintsController._getLayoutInfo()`.
class InlayHintLayoutInfo {
  const InlayHintLayoutInfo({
    required this.fontSize,
    required this.fontFamily,
    required this.padding,
    required this.isUniform,
    required this.editorFontSize,
    required this.editorFontFamily,
  });

  /// Resolves the option values like upstream `_getLayoutInfo`:
  /// `fontSize` falls back to the editor font size when it is unset (`0`), or
  /// below `5`, or above the editor font size; `fontFamily` falls back when it
  /// is empty; `isUniform` is true only when no padding is requested and the
  /// resolved font matches the editor font.
  factory InlayHintLayoutInfo.resolve({
    int fontSize = 0,
    String fontFamily = '',
    bool padding = false,
    required int editorFontSize,
    required String editorFontFamily,
  }) {
    int resolvedFontSize = fontSize;
    if (resolvedFontSize == 0 ||
        resolvedFontSize < 5 ||
        resolvedFontSize > editorFontSize) {
      resolvedFontSize = editorFontSize;
    }
    final String resolvedFontFamily =
        fontFamily.isEmpty ? editorFontFamily : fontFamily;
    final bool isUniform = !padding &&
        resolvedFontFamily == editorFontFamily &&
        resolvedFontSize == editorFontSize;
    return InlayHintLayoutInfo(
      fontSize: resolvedFontSize,
      fontFamily: resolvedFontFamily,
      padding: padding,
      isUniform: isUniform,
      editorFontSize: editorFontSize,
      editorFontFamily: editorFontFamily,
    );
  }

  final int fontSize;
  final String fontFamily;
  final bool padding;
  final bool isUniform;

  /// `editor.fontSize` — the denominator of the injected `widthInEm`.
  final int editorFontSize;

  /// `editor.fontFamily`.
  final String editorFontFamily;

  /// 1:1: `const widthInPixels = (fontSize / 3) | 0;` — the pixel width one
  /// padding half reserves (computed from the *resolved hint* font size).
  int get whitespaceWidthInPixels => (fontSize / 3).floor();

  /// 1:1: `widthInEm = widthInPixels / editorFontSize;` — the em width of one
  /// padding half.
  double get whitespaceWidthInEm {
    final int widthInPixels = whitespaceWidthInPixels;
    return editorFontSize <= 0 ? 0 : widthInPixels / editorFontSize;
  }

  /// 1:1: the `CssProperties` object `_updateHintsDecorators` builds for one
  /// label part (`inlayHintsController.ts:607-674`).
  ///
  /// [isFirst] / [isLastOrTooLong] are the loop's `isFirst` and
  /// `isLast || tooLong`, which drive the `padding` / `borderRadius` box when
  /// `editor.inlayHints.padding` is on. [activePart] is the hovered label part
  /// (`_activeInlayHintPart?.part`): only a link part (`command || location`)
  /// gets the underline, and only with [hasTriggerModifier] the active-link
  /// colour and pointer cursor. Parts that carry `textEdits` always get
  /// `cursor: default`.
  InlayHintCssProperties labelPartCssProperties({
    required InlayHintItem item,
    required int partIndex,
    required bool isFirst,
    required bool isLastOrTooLong,
    RenderedInlayHintLabelPart? activePart,
    bool hasTriggerModifier = false,
  }) {
    final InlayHintLabelPart labelPart = item.hint.parts[partIndex];
    final bool isActiveLink = activePart != null &&
        identical(activePart.item, item) &&
        activePart.index == partIndex &&
        labelPart.isLink;
    final int quarter = (fontSize / 4).floor();
    final int pad = quarter < 1 ? 1 : quarter;

    String? padding;
    String? borderRadius;
    if (this.padding) {
      if (isFirst && isLastOrTooLong) {
        // only element
        padding = '1px ${pad}px';
        borderRadius = '${quarter}px';
      } else if (isFirst) {
        // first element
        padding = '1px 0 1px ${pad}px';
        borderRadius = '${quarter}px 0 0 ${quarter}px';
      } else if (isLastOrTooLong) {
        // last element
        padding = '1px ${pad}px 1px 0';
        borderRadius = '0 ${quarter}px ${quarter}px 0';
      } else {
        padding = '1px 0 1px 0';
      }
    }

    String? cursor;
    if (item.hint.hasTextEdits) cursor = 'default';
    String? textDecoration;
    String foregroundColorId = inlayHintForegroundColorId(item.hint.kind);
    if (isActiveLink) {
      textDecoration = 'underline';
      if (hasTriggerModifier) {
        cursor = 'pointer';
        foregroundColorId = activeLinkForegroundColorId;
      }
    }
    return InlayHintCssProperties(
      fontSize: fontSize,
      fontFamily: fontFamily,
      fontFamilyFallback: editorDefaultFontFamilyFallback(),
      verticalAlign: isUniform ? 'baseline' : 'middle',
      unicodeBidi: 'isolate',
      cursor: cursor,
      textDecoration: textDecoration,
      padding: padding,
      borderRadius: borderRadius,
      foregroundColorId: foregroundColorId,
      backgroundColorId: inlayHintBackgroundColorId(item.hint.kind),
      isActiveLink: isActiveLink,
      hasTriggerModifier: hasTriggerModifier,
      hasTextEdits: item.hint.hasTextEdits,
    );
  }

  @override
  String toString() => 'InlayHintLayoutInfo($fontSize, $fontFamily, '
      'padding: $padding, uniform: $isUniform)';
}

/// 1:1: the resolved `CssProperties` `_updateHintsDecorators` computes for one
/// inlay-hint label part.
///
/// The port has no DOM/CSS engine: upstream writes these values into inline
/// `style` on the injected label span (`fontSize`, `fontFamily`, ...). The
/// values here are already resolved against the layout and theme, so a host
/// style hook can build a Flutter `TextStyle` / padding box from them:
///  * `fontSize` (px) / `fontFamily` / `fontFamilyFallback` → `TextStyle`;
///  * `verticalAlign` (`baseline` when uniform, else `middle`) and
///    `unicodeBidi: 'isolate'`;
///  * `cursor` (`default` for double-click text edits, `pointer` on an active
///    link with the trigger modifier);
///  * `textDecoration: 'underline'` on the active link part;
///  * `padding` / `borderRadius` when `editor.inlayHints.padding` is on (the
///    CSS four-value shorthand strings);
///  * `foregroundColorId` / `backgroundColorId` — registered theme colour ids
///    (`inlayHintForegroundColorId` / `inlayHintBackgroundColorId`, and
///    `editorLink.activeForeground` for an active link with the trigger).
class InlayHintCssProperties {
  const InlayHintCssProperties({
    required this.fontSize,
    required this.fontFamily,
    required this.fontFamilyFallback,
    required this.verticalAlign,
    required this.unicodeBidi,
    required this.cursor,
    required this.textDecoration,
    required this.padding,
    required this.borderRadius,
    required this.foregroundColorId,
    required this.backgroundColorId,
    required this.isActiveLink,
    required this.hasTriggerModifier,
    required this.hasTextEdits,
  });

  /// `fontSize: `${fontSize}px`` — the resolved hint font size.
  final int fontSize;

  /// The value of upstream's `--code-editorInlayHintsFontFamily` CSS variable:
  /// `options.fontFamily || editor.fontFamily`.
  final String fontFamily;

  /// `${EDITOR_FONT_DEFAULTS.fontFamily}` — the CSS fallback list appended
  /// after [fontFamily] (`fontInfo.ts:222-236`).
  final List<String> fontFamilyFallback;

  /// `verticalAlign: isUniform ? 'baseline' : 'middle'`.
  final String verticalAlign;

  /// `unicodeBidi: 'isolate'`.
  final String unicodeBidi;

  /// `'default'` when the hint has `textEdits`; `'pointer'` on an active link
  /// part with the trigger modifier; otherwise null.
  final String? cursor;

  /// `'underline'` for the active label-part link, otherwise null.
  final String? textDecoration;

  /// The `padding` shorthand (e.g. `1px 4px`) or null when
  /// `editor.inlayHints.padding` is off.
  final String? padding;

  /// The `borderRadius` shorthand (e.g. `4px 0 0 4px`) or null.
  final String? borderRadius;

  /// The resolved `color` theme id.
  final String foregroundColorId;

  /// The resolved `backgroundColor` theme id.
  final String backgroundColorId;

  /// Whether this part is the hovered label part and a link
  /// (`command || location`).
  final bool isActiveLink;

  /// Whether the click trigger modifier was held for the active link
  /// (`_activeInlayHintPart.hasTriggerModifier`).
  final bool hasTriggerModifier;

  /// `isNonEmptyArray(item.hint.textEdits)`.
  final bool hasTextEdits;

  @override
  String toString() => 'InlayHintCssProperties($fontSize px, $fontFamily, '
      'padding: $padding, color: $foregroundColorId)';
}

/// 1:1: `EDITOR_FONT_DEFAULTS.fontFamily` (`fontInfo.ts:222-236`) parsed into
/// the CSS fallback list appended after the resolved inlay font family
/// (`fontFamily: var(--code-editorInlayHintsFontFamily), ${EDITOR_FONT_DEFAULTS.fontFamily}`).
List<String> editorDefaultFontFamilyFallback() {
  final ({String family, List<String> fallback}) resolved =
      resolveMonacoFontFamily(monacoDefaultFontFamily());
  return <String>[resolved.family, ...resolved.fallback];
}

/// One planned injected-text decoration (upstream
/// `InlayHintDecorationRenderInfo` without the class-name ref).
class InlayHintDecorationSpec {
  const InlayHintDecorationSpec({
    required this.item,
    required this.decoration,
    required this.direction,
    required this.content,
    required this.cursorStops,
    this.attachedData,
    this.widthInEm,
    this.cssProperties,
  });

  final InlayHintItem item;
  final DecorationSpec decoration;
  final InlayHintAnchorDirection direction;

  /// The injected content (already passed through [fixInlayHintSpace]).
  final String content;

  /// [InjectedTextCursorStops] value carried on the options.
  final int cursorStops;

  /// [RenderedInlayHintLabelPart] for a label part, [inlayHintWhitespaceData]
  /// for padding.
  final Object? attachedData;

  /// Non-null for width-only (whitespace) injections.
  final double? widthInEm;

  /// 1:1: the `CssProperties` of a label-part injection; null for padding
  /// whitespace (upstream styles the whitespace with a fixed `width` only).
  final InlayHintCssProperties? cssProperties;

  @override
  String toString() =>
      'InlayHintDecorationSpec($direction, "$content", stops $cursorStops)';
}

/// A decoded injected run found by [InlayHintsInjectionLayer.hitTest].
class InlayHintInjectedTextHit {
  const InlayHintInjectedTextHit({
    required this.injectedText,
    required this.item,
    this.part,
    this.isWhitespace = false,
    this.cssProperties,
  });

  final LineInjectedText injectedText;
  final InlayHintItem item;

  /// The label part when the run carries one; null for padding.
  final RenderedInlayHintLabelPart? part;

  final bool isWhitespace;

  /// The label part's resolved CSS properties (null for padding runs).
  final InlayHintCssProperties? cssProperties;

  @override
  String toString() => 'InlayHintInjectedTextHit($item, $part, '
      'whitespace: $isWhitespace)';
}

/// 1:1: `fixSpace(str)` — `str.replace(/[ \t]/g, '\xa0')`.
String fixInlayHintSpace(String text) =>
    text.replaceAll(RegExp('[ \t]'), '\u00a0');

/// Measures the advance width in logical pixels of [text] in the host's editor
/// row font — the Flutter counterpart of the canvas `measureText` / `FontInfo`
/// measurement Monaco does. The layer queries it for `' '` (the character a
/// width-only padding run materialises).
typedef InlayHintTextMeasure = double Function(String text);

/// The exact pixel width upstream's fixed-width injected text reserves.
///
/// `widthInEm` is an em measurement against the *editor* font size
/// (`fontInfo.fontSize`), not the resolved hint font size the padding was
/// computed from: upstream lays a fixed-width run out in
/// `widthInEm * fontInfo.fontSize` pixels
/// (`monospaceLineBreaksComputer.ts:421/452`, `inlayHintsController.ts:565-566`).
/// This is the exact value the character-grid materialisation approximates.
double injectedTextWidthInPixelsForRun(
  LineInjectedText run, {
  required double fontSize,
}) {
  final double? widthInEm = run.options.widthInEm;
  if (widthInEm == null || widthInEm <= 0 || fontSize <= 0) {
    return 0;
  }
  return widthInEm * fontSize;
}

/// The character cells one injected run occupies on the ported character grid.
///
/// Upstream paints a width-only run in a box of `widthInEm * editorFontSize`
/// pixels. The port's rows lay text out on a character grid, so the run (the
/// `paddingLeft` / `paddingRight` whitespace) is materialised as space cells
/// covering that exact pixel width:
/// `ceil(widthInPixels / measuredSpaceWidth)`.
///
/// The cell advance comes from the host's [measureText] when available (the
/// real font metrics of the row's font); [charWidth] is only the fallback when
/// no measurer is supplied or it cannot produce a positive finite advance.
/// The row renderer and the column mapping must agree on the cell count, which
/// is why the rule lives next to the layer that creates the runs.
int injectedTextCellsForRun(
  LineInjectedText run, {
  required double fontSize,
  required double charWidth,
  InlayHintTextMeasure? measureText,
}) {
  final double widthInPixels = injectedTextWidthInPixelsForRun(
    run,
    fontSize: fontSize,
  );
  if (widthInPixels <= 0) return 0;
  double cellWidth = charWidth;
  if (measureText != null) {
    try {
      final double measured = measureText(' ');
      if (measured.isFinite && measured > 0) {
        cellWidth = measured;
      }
    } catch (_) {
      // Measurement unavailable: fall back to the supplied char width.
    }
  }
  if (!cellWidth.isFinite || cellWidth <= 0) return 0;
  return (widthInPixels / cellWidth).ceil();
}

/// 1:1: `_fillInColors` — the registered theme colour ids per [InlayHintKind]
/// (`platform/theme/common/colors/editorColors.ts:206-228`: the JS constant
/// `editorInlayHintTypeForeground` is registered as
/// `'editorInlayHint.typeForeground'`, and so on).
String inlayHintForegroundColorId(InlayHintKind kind) => switch (kind) {
      InlayHintKind.parameter => 'editorInlayHint.parameterForeground',
      InlayHintKind.type => 'editorInlayHint.typeForeground',
      InlayHintKind.other => 'editorInlayHint.foreground',
    };

/// 1:1: `_fillInColors` — the background theme colour ids per [InlayHintKind].
String inlayHintBackgroundColorId(InlayHintKind kind) => switch (kind) {
      InlayHintKind.parameter => 'editorInlayHint.parameterBackground',
      InlayHintKind.type => 'editorInlayHint.typeBackground',
      InlayHintKind.other => 'editorInlayHint.background',
    };

/// 1:1: `colors.editorActiveLinkForeground` — registered as
/// `'editorLink.activeForeground'` (`editorColors.ts:114`); the active link
/// part's `color` when the trigger modifier is held.
const String activeLinkForegroundColorId = 'editorLink.activeForeground';

/// Applies inlay hints to a model's line as **real** injected text.
///
/// The layer owns its decorations through `ownerId`, so it can replace or
/// remove them without touching other decoration providers, and every read-back
/// goes through the model's injected-text tree
/// (`Document.getInjectedTextInInterval`) rather than an overlay list.
class InlayHintsInjectionLayer {
  InlayHintsInjectionLayer({required this.document, this.ownerId = 0});

  /// 1:1: `InlayHintsController._MAX_DECORATORS`.
  static const int maxDecorations = 1500;

  /// 1:1: `InlayHintsController._decorationsMetadata` keys — the last applied
  /// decoration ids.
  final List<String> decorationIds = <String>[];

  final Document document;

  /// Decoration owner id; upstream uses the editor's default owner.
  final int ownerId;

  final Map<String, InlayHintDecorationSpec> _metadata =
      <String, InlayHintDecorationSpec>{};

  /// 1:1: the metadata of one applied decoration.
  InlayHintDecorationSpec? decorationMetadata(String decorationId) =>
      _metadata[decorationId];

  InlayHintCssProperties? _cssPropertiesForAttachedData(Object? attachedData) {
    if (attachedData == null) return null;
    for (final InlayHintDecorationSpec spec in _metadata.values) {
      if (identical(spec.attachedData, attachedData)) {
        return spec.cssProperties;
      }
    }
    return null;
  }

  /// The resolved `CssProperties` of the label part an injected run carries
  /// (`InlayHintDecorationSpec.cssProperties`); null for a padding-whitespace
  /// run or a run the layer does not own.
  ///
  /// A host style hook (`EditorViewport` / `MonacoEditorView`) can map a
  /// [LineInjectedText] through this and attach `fontSize` / `fontFamily` /
  /// padding / underline to the row span.
  InlayHintCssProperties? cssPropertiesForRun(LineInjectedText run) =>
      _cssPropertiesForAttachedData(run.options.attachedData);

  /// Builds the planned decorations for [items] without touching the model.
  ///
  /// Mirrors `_updateHintsDecorators`' loop:
  /// `paddingLeft` → whitespace, then every label part (trimmed to
  /// [maximumLength]), then `paddingRight` → whitespace, skipping whole hints
  /// once the line already exceeded [maximumLength] and stopping at
  /// [maxDecorations]. Each label-part spec also carries the part's resolved
  /// [InlayHintCssProperties]; [renderMode] is upstream's `_activeRenderMode`
  /// (in `invisible` mode the decoration is emitted without an injection).
  List<InlayHintDecorationSpec> buildDecorationSpecs({
    required List<InlayHintItem> items,
    required InlayHintLayoutInfo layout,
    int maximumLength = 43,
    InlayHintRenderMode renderMode = InlayHintRenderMode.normal,
    RenderedInlayHintLabelPart? activePart,
    bool hasTriggerModifier = false,
  }) {
    final List<InlayHintDecorationSpec> specs = <InlayHintDecorationSpec>[];
    final double whitespaceWidthInEm = layout.whitespaceWidthInEm;

    void addInjectedText(
      InlayHintItem item,
      String content,
      int cursorStops,
      Object? attachedData, {
      double? widthInEm,
      InlayHintCssProperties? cssProperties,
    }) {
      final bool isAfter =
          item.anchor.direction == InlayHintAnchorDirection.after;
      // 1:1: `[item.anchor.direction]: this._activeRenderMode === RenderMode.Normal ? opts : undefined`
      // — an invisible decoration is still applied (and carries metadata) but
      // injects no text.
      final ModelDecorationInjectedTextOptions? injected =
          renderMode == InlayHintRenderMode.normal
              ? ModelDecorationInjectedTextOptions(
                  content: content,
                  inlineClassNameAffectsLetterSpacing: true,
                  cursorStops: cursorStops,
                  attachedData: attachedData,
                  widthInEm: widthInEm,
                )
              : null;
      final bool isCollapsed = item.anchor.range.isEmptyRange();
      specs.add(InlayHintDecorationSpec(
        item: item,
        direction: item.anchor.direction,
        content: content,
        cursorStops: cursorStops,
        attachedData: attachedData,
        widthInEm: widthInEm,
        cssProperties: cssProperties,
        decoration: DecorationSpec(
          range: item.anchor.range,
          options: DecorationOptionsLike(
            description: 'InlayHint',
            showIfCollapsed: isCollapsed,
            collapseOnReplaceEdit: !isCollapsed,
            stickiness: TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges,
            after: isAfter ? injected : null,
            before: isAfter ? null : injected,
          ),
        ),
      ));
    }

    void addInjectedWhitespace(InlayHintItem item, bool isLast) {
      addInjectedText(
        item,
        '',
        isLast ? InjectedTextCursorStops.right : InjectedTextCursorStops.none,
        inlayHintWhitespaceData,
        widthInEm: whitespaceWidthInEm,
      );
    }

    int currentLine = 0;
    int totalLen = 0;
    for (final InlayHintItem item in items) {
      final int line = item.anchor.range.startLineNumber;
      if (currentLine != line) {
        currentLine = line;
        totalLen = 0;
      }
      if (maximumLength != 0 && totalLen > maximumLength) continue;

      if (item.hint.paddingLeft) addInjectedWhitespace(item, false);

      final List<InlayHintLabelPart> parts = item.hint.parts;
      for (int i = 0; i < parts.length; i++) {
        final bool isLast = i == parts.length - 1;
        String textLabel = parts[i].label;
        totalLen += textLabel.length;
        bool tooLong = false;
        final int over = maximumLength != 0 ? totalLen - maximumLength : 0;
        if (over > 0) {
          final int keep = textLabel.length - over;
          textLabel =
              '${keep <= 0 ? '' : textLabel.substring(0, keep)}\u2026';
          tooLong = true;
        }
        final InlayHintCssProperties cssProperties =
            layout.labelPartCssProperties(
          item: item,
          partIndex: i,
          isFirst: i == 0,
          isLastOrTooLong: isLast || tooLong,
          activePart: activePart,
          hasTriggerModifier: hasTriggerModifier,
        );
        addInjectedText(
          item,
          fixInlayHintSpace(textLabel),
          isLast && !item.hint.paddingRight
              ? InjectedTextCursorStops.right
              : InjectedTextCursorStops.none,
          RenderedInlayHintLabelPart(item, i),
          cssProperties: cssProperties,
        );
        if (tooLong) break;
      }

      if (item.hint.paddingRight) addInjectedWhitespace(item, true);

      if (specs.length > maxDecorations) break;
    }
    return specs;
  }

  /// 1:1: `_updateHintsDecorators`' decoration swap.
  ///
  /// Upstream only replaces decorations whose range falls inside the updated
  /// ranges; the port replaces every decoration it owns (documented difference:
  /// it keeps the layer reusable without editor range/scroll state).
  List<String> update(
    List<InlayHintItem> items, {
    required InlayHintLayoutInfo layout,
    int maximumLength = 43,
    InlayHintRenderMode renderMode = InlayHintRenderMode.normal,
    RenderedInlayHintLabelPart? activePart,
    bool hasTriggerModifier = false,
  }) {
    final List<InlayHintDecorationSpec> specs = buildDecorationSpecs(
      items: items,
      layout: layout,
      maximumLength: maximumLength,
      renderMode: renderMode,
      activePart: activePart,
      hasTriggerModifier: hasTriggerModifier,
    );
    final List<String> newIds = document.deltaDecorations(
      decorationIds,
      <DecorationSpec>[for (final InlayHintDecorationSpec s in specs) s.decoration],
      ownerId,
    );
    decorationIds
      ..clear()
      ..addAll(newIds);
    _metadata.clear();
    for (int i = 0; i < newIds.length && i < specs.length; i++) {
      _metadata[newIds[i]] = specs[i];
    }
    return newIds;
  }

  /// 1:1: `_removeAllDecorations`.
  void removeAllDecorations() {
    if (decorationIds.isEmpty) return;
    document.deltaDecorations(decorationIds, const <DecorationSpec>[], ownerId);
    decorationIds.clear();
    _metadata.clear();
  }

  /// The injected runs of [lineNumber], sorted by column — the model's own
  /// `getLineInjectedText(lineNumber, ownerId)`.
  List<LineInjectedText> injectedTextForLine(int lineNumber) {
    final int startOffset = document.getOffsetAt(lineNumber, 1);
    final int endOffset = startOffset + document.getLineLength(lineNumber);
    final List<ModelDecoration> decorations =
        document.getInjectedTextInInterval(startOffset, endOffset, ownerId);
    return LineInjectedText.fromDecorations(decorations)
        .where((LineInjectedText text) => text.lineNumber == lineNumber)
        .toList(growable: false);
  }

  /// The rendered line: model content with the injected hints applied
  /// (`LineInjectedText.applyInjectedText`).
  String displayTextForLine(int lineNumber) {
    final String content = document.getLineContent(lineNumber);
    final List<LineInjectedText> injected = injectedTextForLine(lineNumber);
    return LineInjectedText.applyInjectedText(content, injected);
  }

  /// The injected-text projection of [lineNumber] — column mapping and
  /// cursor-stop aware offsets.
  InjectedTextProjection projectionForLine(int lineNumber) =>
      InjectedTextProjection(injectedTextForLine(lineNumber));

  /// 1:1: the injected-text hit test the hover / link gesture uses
  /// (`e.target.detail.injectedText?.options.attachedData`): the run at
  /// [outputOffset] of the rendered line, with its attached part.
  InlayHintInjectedTextHit? hitTest({
    required int lineNumber,
    required int outputOffset,
  }) {
    final InjectedTextProjection projection = projectionForLine(lineNumber);
    final InjectedTextAtOffset? at =
        projection.getInjectedTextAtOffset(outputOffset);
    if (at == null) return null;
    final LineInjectedText injected =
        projection.injectedTexts[at.injectedTextIndex];
    final Object? attachedData = injected.options.attachedData;
    if (attachedData is RenderedInlayHintLabelPart) {
      return InlayHintInjectedTextHit(
        injectedText: injected,
        item: attachedData.item,
        part: attachedData,
        cssProperties: _cssPropertiesForAttachedData(attachedData),
      );
    }
    // Padding whitespace carries the shared sentinel, so the owning item is
    // recovered from the decoration the run came from: a `before` injection
    // sits on the anchor's start column, an `after` injection on its end
    // column (`DeltaDecorations`' `item.anchor.direction` rule).
    for (final InlayHintDecorationSpec spec in _metadata.values) {
      if (spec.attachedData != inlayHintWhitespaceData) continue;
      final int column = spec.direction == InlayHintAnchorDirection.after
          ? spec.decoration.range.endColumn
          : spec.decoration.range.startColumn;
      final int specLine = spec.direction == InlayHintAnchorDirection.after
          ? spec.decoration.range.endLineNumber
          : spec.decoration.range.startLineNumber;
      if (specLine == lineNumber && column == injected.column) {
        return InlayHintInjectedTextHit(
          injectedText: injected,
          item: spec.item,
          isWhitespace: true,
        );
      }
    }
    return null;
  }

  @override
  String toString() => 'InlayHintsInjectionLayer(owner $ownerId, '
      '${decorationIds.length} decorations)';
}
