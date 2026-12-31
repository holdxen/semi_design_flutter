// A lightweight minimap for the editor.
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `browser/viewParts/minimap/minimap.ts:166-171` — `MinimapOptions
//     ._getMinimapForegroundOpacity`: the alpha of the theme's
//     `minimap.foregroundOpacity` colour becomes `foregroundAlpha` (`255`
//     when the theme does not set it);
//   * `minimap.ts:2176-2214,2331-2395` — `InnerMinimap._renderLines` /
//     `_renderLine`: every non-whitespace character of a view line is painted
//     with `colorTracker.getColor(tokenColorId)`. With
//     `editor.minimap.renderCharacters: true` (the default, `RenderMinimap
//     .Text`) the character's coverage bitmap from `minimapCharRenderer.ts`
//     is blended into the minimap bitmap; with `false` (`RenderMinimap
//     .Blocks`) `blockRenderChar` paints a 50% block per character;
//   * `minimapCharSheet.ts` / `minimapPreBaked.ts` — the 96-code atlas
//     (ASCII 32..126 + unknown) prebaked at scales 1 and 2;
//   * `minimapCharRenderer.ts:22-24,50` — `charDataNormal` is softened by
//     `12/15`, `charDataLight` by `50/60`; `useLighterFont =
//     tokensColorTracker.backgroundIsLight()` picks the lighter bitmap on
//     light backgrounds (`minimap.ts:2178,2385`).
//   * `common/config/editorOptions.ts:3512-3534,3576-3586,3703-3710` —
//     `editor.minimap.size` (`proportional|fill|fit`, default `proportional`),
//     `side` (`left|right`, default `right`), `showSlider`
//     (`always|mouseover`, default `mouseover`) and `autohide`
//     (`none|mouseover|scroll`, default `none`), validated by `stringSet`;
//   * `common/config/editorOptions.ts:2805-2824,2837-3005` —
//     `computeContainedMinimapLineCount` and `_computeMinimapLayout`: the
//     `fill`/`fit` height/line-height/scale math, `minimapHeightIsEditorHeight`
//     / `minimapIsSampling`, and `minimapLeft` (`0` on the left,
//     `outerWidth - minimapWidth - verticalScrollbarWidth` on the right) —
//     over the **editor's** `outerWidth`/`outerHeight` (`:3017-3018`), never
//     the strip's own Row slot;
//   * `browser/viewParts/minimap/minimap.ts:131,1536-1539` and
//     `view.ts:276,290` — the minimap node keeps `layoutInfo.height`
//     (`env.outerHeight`) and its `left`/`width`/`height` are the only
//     geometry `_applyLayout` writes: the Find widget's band is a view zone
//     inside the scrollable lines content, a *sibling* of the node in the
//     overflow guard, so it never shortens the minimap;
//   * `browser/viewParts/minimap/minimap.ts:358-497` — `MinimapLayout.create`:
//     the slider geometry (`sliderHeight`, `sliderTop`, `sliderNeeded`,
//     `computedSliderRatio`), the `fill`/`fit` (editor-height) branch, and
//     the proportional window anchoring: `startLineNumber` derived from the
//     slider top and the returned `sliderTopAligned` (`:449-495,488-495`) —
//     plus the two branches where that thumb is NOT the window y of
//     `scrollTop`, so window and thumb are anchored separately: the
//     all-lines-fit line-1 pin (`:443-446`) and the `scrollTop < paddingTop`
//     ramp (`:491-493`);
//   * `minimap.ts:1375-1397,1437-1450,1510-1528,1608-1621` and
//     `minimap.css:8-19,38-55` — `showSlider: always` vs `mouseover`
//     (`.minimap-slider` opacity on hover / `.slider-scrolling` for 500ms
//     after a scroll / `.active` while dragging) and `autohide`
//     (`mouseover` → visible only while hovered; `scroll` → visible for 500ms
//     after a scroll while not hovered; `pointer-events: none` while hidden);
//   * `minimap.ts:925-942,1065-1110,1126-1163,1239-1242` and
//     `MinimapSamplingState` (`:713-807`) — `fill`/`fit` sampling for very
//     long documents (`minimapLineHeight == 1`, every row draws one sampled
//     view line).
//
// Port adaptation: `renderCharacters: true` paints **character glyphs** from
// the ported upstream prebaked atlas (`MinimapCharRenderer`) at
// `fontScale = minimap.scale` logical pixels per column and
// `baseCharHeight * fontScale` per row (2 for text, 3 for blocks,
// `editorOptions.ts:2887-2890`); `renderCharacters: false` keeps the port's
// one-rect-per-token-run map (`_paintTokenRuns`) and its fallback
// `colors.foreground` bar, both taking upstream's block cell width, blend,
// `MINIMAP_GUTTER_WIDTH` x-inset and row box on every size mode since
// wave188/wave189 (`minimapCharRenderer.ts:83-133`, `minimap.ts:2184-2214,
// 2353`). `maxColumn` caps the drawn columns, and
// `minimap.foregroundOpacity` (the theme colour's alpha) scales the glyph
// coverage blend / the block blend factor. Without a token tracker or
// accurate tokens the glyph renderer paints the line in `colors.foreground`.
// It is intentionally a view over (document, scrollState) so it works with both
// the read-only viewer and the editable editor.
import 'dart:async' show Timer;
import 'dart:math' as math;
import 'dart:typed_data' show Uint8List;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, listEquals, TargetPlatform;
import 'package:flutter/gestures.dart'
    show kPrimaryButton, PointerDeviceKind, PointerEnterEvent, PointerExitEvent;
import 'package:flutter/widgets.dart';

import '../language/tokenization/tokenization_types.dart' show TokenizedToken;
import '../textbuffer/document.dart';
import '../textmate/textmate.dart' show IThemeProvider, RawTheme;
import '../theme/minimap_colors.dart';
import 'editor_line_metrics.dart';
import 'editor_scroll_state.dart';
import 'layers/background_layer.dart' show EditorLayerColors;
import 'line_heights.dart';
import 'minimap_token_colors.dart';
import 'minimap_tokens_color_tracker.dart'
    show ColorId, MinimapTokensColorTracker, Rgba8;
import 'monaco_builtin_themes.dart' show MonacoThemes;
import 'section_headers.dart';
import 'text_model.dart' show TextModel;
import 'view_layout.dart';
import 'view_model.dart';
import 'view_zones.dart';

/// Height of one TEXT row in the minimap, and of one block glyph: upstream
/// `Constants.BASE_CHAR_HEIGHT` (`minimapCharSheet.ts:15`).
///
/// A text row is `kMinimapLineHeight * scale`; a BLOCKS row is
/// `baseCharHeight * scale` = 3px at scale 1 (`editorOptions.ts:2887-2890`,
/// see [minimapBaseCharHeight]) with a 2px block drawn inside it
/// (`minimapCharRenderer.ts:83-95`).
const double kMinimapLineHeight = 2;

/// Upstream `baseCharHeight` (`editorOptions.ts:2887`): 2 for
/// `editor.minimap.renderCharacters` (text glyphs), 3 for the Blocks
/// renderer — the row pitch of `minimapLineHeight = baseCharHeight *
/// minimapScale` (`editorOptions.ts:2890`).
int minimapBaseCharHeight(bool renderCharacters) => renderCharacters ? 2 : 3;

/// `editor.minimap.maxColumn` default (`editorOptions.ts:3588`).
const int kMinimapMaxColumn = 120;

/// `editor.minimap.scale` default (`editorOptions.ts:3589`).
const int kMinimapDefaultScale = 1;

/// `editor.tabSize` default (`editorOptions.ts`), used to expand tabs when
/// laying out minimap glyphs (`minimap.ts:2362-2367`).
const int kMinimapDefaultTabSize = 4;

/// `editor.minimap.sectionHeaderFontSize` default.
const double kMinimapSectionHeaderFontSize = 9;

/// `editor.minimap.sectionHeaderLetterSpacing` default.
const double kMinimapSectionHeaderLetterSpacing = 1;

/// Upstream `MINIMAP_GUTTER_WIDTH` (8): the left inset for section header
/// labels, for the folded-background fill, and — since wave189 — the `dx`
/// every solid block run starts at (`_renderLine`, `minimap.ts:2353`),
/// exactly like the glyph path already did.
const double kMinimapSectionHeaderGutterWidth = 8;

/// Vertical fill behind a section header label, relative to the font size.
const double kMinimapSectionHeaderFillFactor = 1.5;

// ---------------------------------------------------------------------------
// `editor.minimap` option values (`editorOptions.ts:3512-3534,3576-3586`).
// ---------------------------------------------------------------------------

/// `editor.minimap.size` — upstream default `proportional`
/// (`editorOptions.ts:3579`):
///   * [proportional] — "the minimap has the same size as the editor contents
///     (and might scroll)"; the port's pre-existing scroll-window behaviour;
///   * [fill] — "the minimap will stretch or shrink as necessary to fill the
///     height of the editor (no scrolling)";
///   * [fit] — "the minimap will shrink as necessary to never be larger than
///     the editor (no scrolling)".
enum MinimapSize {
  proportional('proportional'),
  fill('fill'),
  fit('fit');

  const MinimapSize(this.optionValue);

  /// The upstream string form (`editor.minimap.size`).
  final String optionValue;
}

/// `editor.minimap.side` — upstream default `right` (`editorOptions.ts:3576`).
enum MinimapSide {
  left('left'),
  right('right');

  const MinimapSide(this.optionValue);

  final String optionValue;
}

/// `editor.minimap.showSlider` — upstream default `mouseover`
/// (`editorOptions.ts:3585`).
enum MinimapShowSlider {
  always('always'),
  mouseover('mouseover');

  const MinimapShowSlider(this.optionValue);

  final String optionValue;
}

/// `editor.minimap.autohide` — upstream default `none`
/// (`editorOptions.ts:3586`).
enum MinimapAutohide {
  none('none'),
  mouseover('mouseover'),
  scroll('scroll');

  const MinimapAutohide(this.optionValue);

  final String optionValue;
}

/// `stringSet` validation for `editor.minimap.size` (`editorOptions.ts:3705`):
/// an unknown/absent value falls back to the default `proportional`.
MinimapSize minimapSizeFromOption(Object? value) => switch (value) {
  'fill' => MinimapSize.fill,
  'fit' => MinimapSize.fit,
  _ => MinimapSize.proportional,
};

/// `stringSet` validation for `editor.minimap.side` (`editorOptions.ts:3706`,
/// default `right`).
MinimapSide minimapSideFromOption(Object? value) =>
    value == 'left' ? MinimapSide.left : MinimapSide.right;

/// `stringSet` validation for `editor.minimap.showSlider`
/// (`editorOptions.ts:3706`, default `mouseover`).
MinimapShowSlider minimapShowSliderFromOption(Object? value) =>
    value == 'always' ? MinimapShowSlider.always : MinimapShowSlider.mouseover;

/// `stringSet` validation for `editor.minimap.autohide`
/// (`editorOptions.ts:3703`, default `none`).
MinimapAutohide minimapAutohideFromOption(Object? value) => switch (value) {
  'mouseover' => MinimapAutohide.mouseover,
  'scroll' => MinimapAutohide.scroll,
  _ => MinimapAutohide.none,
};

/// Resolved minimap geometry, porting upstream
/// `EditorLayoutInfoComputer._computeMinimapLayout`
/// (`editorOptions.ts:2840-3005`) into the port's logical pixels
/// (`pixelRatio == 1`).
///
/// The port's host computes the strip width (`SemiCodeEditor._minimapWidth`)
/// and passes it as [minimapWidth]; the height/scale/sampling math here is
/// upstream's. [minimapLeft] mirrors upstream's placement: `0` when the
/// minimap is on the left, `outerWidth - minimapWidth - verticalScrollbarWidth`
/// when it is on the right — in both cases over the **editor's** `outerWidth`
/// (`editorOptions.ts:2999` with `:3017`), which the host supplies through
/// `EditorMinimap.editorOuterSize`. The widget's own box is only the Row's
/// one-strip slot, so without that it would evaluate `strip - strip - 14`.
///
/// The same applies to [minimapHeight]: upstream's node keeps
/// `layoutInfo.height` (`minimap.ts:131`) whatever view zones are reserved,
/// so the height fed in here is the editor height even while the Find band
/// shortens the widget's box.
class MinimapLayoutInfo {
  const MinimapLayoutInfo({
    required this.size,
    required this.side,
    required this.minimapLeft,
    required this.minimapWidth,
    required this.minimapHeight,
    required this.minimapCanvasInnerHeight,
    required this.minimapCanvasOuterHeight,
    required this.minimapHeightIsEditorHeight,
    required this.minimapIsSampling,
    required this.minimapScale,
    required this.minimapLineHeight,
    required this.minimapCharWidth,
    required this.minimapWidthMultiplier,
    required this.topPaddingLineCount,
    required this.minimapLineCount,
    required this.samplingLineCount,
    required this.samplingRatio,
    required this.editorLineHeight,
    required this.paddingTop,
    required this.paddingBottom,
    required this.scrollBeyondLastLine,
  });

  /// `editor.minimap.size` used for this layout.
  final MinimapSize size;

  /// `editor.minimap.side` used for this layout.
  final MinimapSide side;

  /// `minimapLeft` (`editorOptions.ts:2999`).
  final double minimapLeft;

  /// Layout width the host assigned to the minimap.
  final double minimapWidth;

  /// `layoutInfo.height` — the editor/viewport height. Upstream keeps the
  /// minimap DOM node at this height in every mode (`minimap.ts:131`).
  final double minimapHeight;

  /// `minimapCanvasInnerHeight`: logical content height. `outerHeight` for
  /// `proportional`, `ceil(max(typicalViewportLineCount, extraBefore +
  /// viewLineCount + extraAfter) * minimapLineHeight)` for `fill`/`fit`.
  final double minimapCanvasInnerHeight;

  /// `minimapCanvasOuterHeight` (always the editor height in the port).
  final double minimapCanvasOuterHeight;

  /// `minimapHeightIsEditorHeight`: `true` in `fill`/`fit` (whole document is
  /// drawn statically; the minimap does not scroll).
  final bool minimapHeightIsEditorHeight;

  /// `minimapIsSampling`: `true` when `ratio > 1`; every minimap row is 1px
  /// tall and represents a sampled view line (`MinimapSamplingState`).
  final bool minimapIsSampling;

  /// `minimapScale` (upstream `fontScale`): the render scale used for glyph
  /// cells and for `minimapLineHeight` / `minimapCharWidth`.
  final int minimapScale;

  /// `minimapLineHeight`: logical pixels per minimap row.
  final double minimapLineHeight;

  /// `minimapCharWidth` (logical px): `minimapScale /
  /// minimapWidthMultiplier`, the horizontal advance one column occupies in
  /// the minimap.
  final double minimapCharWidth;

  /// `minimapWidthMultiplier`: `1` normally; when `fill` raises the scale
  /// above the configured scale it is `min(2, scale / configured)` and the
  /// minimap canvas buffer is stretched horizontally by this factor.
  final double minimapWidthMultiplier;

  /// `floor(paddingTop / lineHeight)`: empty rows above line 1
  /// (`MinimapLayout.topPaddingLineCount`).
  final int topPaddingLineCount;

  /// `floor(minimapCanvasInnerHeight / minimapLineHeight)` — rows the content
  /// area can show (`MinimapLayout.create`'s `minimapLinesFitting`).
  final int minimapLineCount;

  /// `MinimapSamplingState.minimapLines.length` when sampling, otherwise `0`.
  final int samplingLineCount;

  /// `viewLineCount / samplingLineCount` when sampling, otherwise `0`.
  final double samplingRatio;

  /// Editor default line height used in the size math.
  final double editorLineHeight;

  /// `editor.padding.top` / `bottom` used in the size math.
  final double paddingTop;
  final double paddingBottom;

  /// `editor.scrollBeyondLastLine` used in the size math.
  final bool scrollBeyondLastLine;

  /// Shorthand for [minimapHeightIsEditorHeight].
  bool get isContained => minimapHeightIsEditorHeight;

  @override
  String toString() =>
      'MinimapLayoutInfo(size: ${size.optionValue}, side: ${side.optionValue}, '
      'left: $minimapLeft, width: $minimapWidth, '
      'canvasHeight: $minimapCanvasInnerHeight, '
      'lineHeight: $minimapLineHeight, scale: $minimapScale, '
      'editorHeight: $minimapHeightIsEditorHeight, sampling: $minimapIsSampling)';
}

/// Port of upstream `computeContainedMinimapLineCount`
/// (`editorOptions.ts:2805-2824`) + `_computeMinimapLayout`
/// (`editorOptions.ts:2840-3005`) for the port's logical-pixel minimap.
///
/// [viewLineCount] is the number of view lines (the minimap draws view lines,
/// `minimap.ts:1126-1135`). [outerWidth]/[outerHeight] are the editor size;
/// [minimapWidth] is the strip width the host reserved. [lineHeight] is the
/// editor's default row height, in logical pixels. [renderCharacters] picks
/// upstream's `baseCharHeight` (`2` for text glyphs, `3` for blocks).
///
/// The upstream `pixelRatio` is the port's logical `1`; [scrollBeyondLastLine]
/// keeps its upstream default `true` (`editorOptions.ts:6810`).
///
/// Sampling (`minimapIsSampling`, and with it `samplingRatio` /
/// `samplingLineCount`) is computed ONLY inside the `fill`/`fit` branch
/// below, exactly like upstream: `editorOptions.ts:2903` initialises
/// `minimapIsSampling = false`, `:2907` gates the branch on `minimapSize ===
/// 'fill' || minimapSize === 'fit'`, and `:2915-2924` is its only write.
/// `proportional` therefore never samples — `MinimapSamplingState.compute`
/// (`minimap.ts:721-723`) returns `[null, []]` without `options.isSampling`
/// (`minimap.ts:142`), and a proportional long document renders as a
/// sliding window of consecutive view lines (`MinimapLayout.create`,
/// `minimap.ts:449-495`), not through a sampled-lines list.
MinimapLayoutInfo computeMinimapLayout({
  MinimapSize size = MinimapSize.proportional,
  MinimapSide side = MinimapSide.right,
  required double outerWidth,
  required double outerHeight,
  required double lineHeight,
  required int viewLineCount,
  required double minimapWidth,
  int scale = kMinimapDefaultScale,
  bool renderCharacters = true,
  bool scrollBeyondLastLine = true,
  double paddingTop = 0,
  double paddingBottom = 0,
  double verticalScrollbarWidth = 14,
}) {
  final int configuredScale = scale.clamp(1, 3);
  final double editorLineHeight = lineHeight.isFinite && lineHeight > 0
      ? lineHeight
      : 1;
  final double height = outerHeight.isFinite && outerHeight > 0
      ? outerHeight
      : 0;
  final int baseCharHeight = minimapBaseCharHeight(renderCharacters);
  int minimapScale = configuredScale;
  // `editorOptions.ts:2887-2890`: `baseCharHeight = minimapRenderCharacters
  // ? 2 : 3` and `minimapLineHeight = baseCharHeight * minimapScale` in
  // EVERY size mode — a proportional blocks strip has 3px rows at scale 1
  // (a text strip 2px). The port's layout-info computer already mirrors
  // that (`editor_layout_info.dart:_computeMinimapLayout`); this used to
  // keep a legacy 2px row for the solid-block stand-in.
  double minimapLineHeight = (baseCharHeight * minimapScale).toDouble();
  double minimapCharWidth = minimapScale.toDouble();
  double widthMultiplier = 1;
  double canvasInnerHeight = height;
  bool heightIsEditorHeight = false;
  bool isSampling = false;
  int samplingLineCount = 0;
  double samplingRatio = 0;
  final int extraBefore = (paddingTop / editorLineHeight).floor();
  int extraAfter = (paddingBottom / editorLineHeight).floor();
  final double typicalViewportLineCount = height / editorLineHeight;

  if ((size == MinimapSize.fill || size == MinimapSize.fit) &&
      viewLineCount > 0 &&
      height > 0) {
    final double containedBaseLineHeight = (baseCharHeight * minimapScale)
        .toDouble();
    if (scrollBeyondLastLine) {
      extraAfter = math.max(extraAfter, (typicalViewportLineCount - 1).floor());
    }
    final double desiredRatio =
        (extraBefore + viewLineCount + extraAfter) / height;
    final int containedLineCount = (viewLineCount / desiredRatio).floor();
    final double ratio = containedLineCount > 0
        ? viewLineCount / containedLineCount
        : double.infinity;
    if (ratio > 1) {
      // Even one pixel per view line does not fit: sample the document at
      // 1px rows (`minimap.ts:925-942`, `MinimapSamplingState`).
      heightIsEditorHeight = true;
      isSampling = true;
      minimapScale = 1;
      minimapLineHeight = 1;
      minimapCharWidth = 1;
      samplingLineCount = containedLineCount;
      samplingRatio = ratio;
    } else {
      bool fitBecomesFill = false;
      final int maxMinimapScale = configuredScale + 1;
      if (size == MinimapSize.fit) {
        // `fit` keeps the base line height unless the whole document would be
        // taller than the editor; then it behaves like `fill`
        // (`editorOptions.ts:2932-2945`).
        final double effectiveMinimapHeight =
            ((extraBefore + viewLineCount + extraAfter) *
                    containedBaseLineHeight)
                .ceilToDouble();
        fitBecomesFill = effectiveMinimapHeight > canvasInnerHeight;
      }
      if (size == MinimapSize.fill || fitBecomesFill) {
        heightIsEditorHeight = true;
        final int configuredMinimapScale = minimapScale;
        minimapLineHeight = math.min(
          editorLineHeight,
          math.max(1.0, (1 / desiredRatio).floorToDouble()),
        );
        minimapScale = math.min(
          maxMinimapScale,
          math.max(1, (minimapLineHeight / baseCharHeight).floor()),
        );
        if (minimapScale > configuredMinimapScale) {
          widthMultiplier = math.min(
            2.0,
            minimapScale / configuredMinimapScale,
          );
        }
        minimapCharWidth = minimapScale / widthMultiplier;
        final double maxLines = math.max(
          typicalViewportLineCount,
          (extraBefore + viewLineCount + extraAfter).toDouble(),
        );
        canvasInnerHeight = (maxLines * minimapLineHeight).ceilToDouble();
      } else {
        // `fit` that stays fit: upstream's base row height (2px text / 3px
        // blocks, times the configured scale).
        minimapLineHeight = containedBaseLineHeight;
      }
    }
  }

  final int minimapLineCount = minimapLineHeight > 0
      ? (canvasInnerHeight / minimapLineHeight).floor()
      : 0;
  final double minimapLeft = side == MinimapSide.left
      ? 0
      : outerWidth - minimapWidth - verticalScrollbarWidth;
  return MinimapLayoutInfo(
    size: size,
    side: side,
    minimapLeft: minimapLeft,
    minimapWidth: minimapWidth,
    minimapHeight: height,
    minimapCanvasInnerHeight: canvasInnerHeight,
    minimapCanvasOuterHeight: height,
    minimapHeightIsEditorHeight: heightIsEditorHeight,
    minimapIsSampling: isSampling,
    minimapScale: minimapScale,
    minimapLineHeight: minimapLineHeight,
    minimapCharWidth: minimapCharWidth,
    minimapWidthMultiplier: widthMultiplier,
    topPaddingLineCount: extraBefore,
    minimapLineCount: minimapLineCount,
    samplingLineCount: samplingLineCount,
    samplingRatio: samplingRatio,
    editorLineHeight: editorLineHeight,
    paddingTop: paddingTop,
    paddingBottom: paddingBottom,
    scrollBeyondLastLine: scrollBeyondLastLine,
  );
}

// ---------------------------------------------------------------------------
// Character glyph atlas (`minimapCharSheet.ts`, `minimapPreBaked.ts`,
// `minimapCharRenderer.ts`, `minimapCharRendererFactory.ts`).
// ---------------------------------------------------------------------------

/// `Constants.START_CH_CODE` — space (`minimapCharSheet.ts:10`).
const int kMinimapCharStartCode = 32;

/// `Constants.END_CH_CODE` — tilde (`minimapCharSheet.ts:11`).
const int kMinimapCharEndCode = 126;

/// `Constants.UNKNOWN_CODE` — UTF placeholder (`minimapCharSheet.ts:12`).
const int kMinimapCharUnknownCode = 65533;

/// `Constants.CHAR_COUNT` — ASCII 32..126 plus the unknown placeholder
/// (`minimapCharSheet.ts:13`): 96 atlas entries.
const int kMinimapCharCount = kMinimapCharEndCode - kMinimapCharStartCode + 2;

/// `Constants.BASE_CHAR_WIDTH` (`minimapCharSheet.ts:18`): one logical pixel
/// per column at `fontScale == 1`.
const int kMinimapBaseCharWidth = 1;

/// `Constants.BASE_CHAR_HEIGHT` (`minimapCharSheet.ts:17`): two logical pixels
/// per row at `fontScale == 1`.
const int kMinimapBaseCharHeight = 2;

/// Upstream `minimapPreBaked.ts:41-45` (`prebakedMiniMaps[1]`): the 96 glyphs
/// at scale 1, 1×2 coverage bytes per glyph, hex nibbles in atlas order
/// (ASCII 32..126, then the unknown placeholder).
const String _minimapPrebakedScale1Hex =
    '0000511D6300CF609C709645A78432005642574171487021003C451900274D35D762755E8B62'
    '9C5BA856AF57BA649530C167D1512A272A3F6038604460398526BCA2A968DB6F8957C768BE5F'
    'BE2FB467CF5D8D5B795DC7625B5DFF50DE64C466DB2FC47CD860A65E9A2EB96CB54CE06DA763'
    'AB2EA26860524D3763536601005116008177A8705E53AB738E6A982F88BAA35B5F5B626D9C63'
    '6B449B737E5B7B678598869A662F6B5B8542706C704C80736A607578685B70594A49715A4522'
    'E792';

/// Upstream `minimapPreBaked.ts:47-63` (`prebakedMiniMaps[2]`): the 96 glyphs
/// at scale 2, 2×4 coverage bytes per glyph.
const String _minimapPrebakedScale2Hex =
    '000000000000000055394F383D2800008B8B1F210002000081B1CBCBCC820000847AAF6B9AAF'
    '2119BE08B8881AD60000A44FD07DCCF107015338130C00000000385972265F390B406E243763'
    '4B4B48031B12B8A0847000001E15B29A402F0000000000004B33460B00007A752C2A00000000'
    '00004D3900000084394B82013400ABA5CFC7AD9C0302A45A3E5A98AB000089A43382D9790000'
    '8BA54AA087A70A0248A6A7AE6DBE0000BF6F94987EA40A01A06DCFA7A7A9030496C32F77891D'
    '0000A99FB1A0AFA80603B29AB9CA75930D010C0948354D3900000C0948354F37460D0028BE67'
    '3D8400000000AF9D7B6E00002B007AA8933400007AA642675C2700007984CFB9C3985B768772'
    'A8A6B7B20000CAAECAAFC4B700009F94A6009F840009D09F9BA4CA9C0000CC8FC76DC87F0000'
    'C991C472A2000000A894A48CA7B501079BA2C9C69BA20000B19A5D3FA89000005CA6009DA296'
    '0901B0A7F0669FB200009D009E00B7890000DAD0F5D092820000D294D4C48BD10000B5A7A4A3'
    'B1A50402CAB6CBA6A2000000B5A7A4A3B1A8044FCDADD19D9CB00000B7778F7B8AAE0803C9AB'
    '5D3F5D3F00009EA09EA0BAB006039EA0989A8C7900009B9EF4D6B7C00000A9A7816CACA80000'
    'ABAC84705D3F000096DA635CDC8C00006F486F266F263D4784006124097B00374F6D2D6D2D6D'
    '4A3A95872322000000030000000000008D8939130000000000002E22A5C9CBC70600AB25C0B5'
    'C9B400061A2DB04CA67001082AA6BEBEBFC606002321DACBC19E03087AA08B6768380000282F'
    'BAC0B8CA7A88AD25BBA5A29900004C396C5894A6000040485A6E356E9442A32CD17EADA70000'
    'B4237923628600003E2DE9C1D7B500002F25BBA5A2990000231DB6AFB4A804023025C0B5CAB5'
    '88062B2CBDBEC0C706882435A75CA20000002326BD6A82A908048B4B9A5A668000002423A09C'
    'B4BB060025259C9D8A7900001C1FCAB2C7C700002A2A9387ABA200002626A4A47D6E9D143331'
    '63A0C87500004B6F9C2D643A257049364936493647358A34438355497F1A0000A24C1D590000'
    'D38DFFBDD4CD3126';

/// Decodes one of the upstream `decodeData` hex strings
/// (`minimapPreBaked.ts:25-33`): two hex nibbles per coverage byte.
Uint8List _decodeMinimapAtlas(String hex) {
  int nibble(int codeUnit) {
    if (codeUnit >= 0x30 && codeUnit <= 0x39) return codeUnit - 0x30;
    if (codeUnit >= 0x41 && codeUnit <= 0x46) return codeUnit - 0x41 + 10;
    if (codeUnit >= 0x61 && codeUnit <= 0x66) return codeUnit - 0x61 + 10;
    return 0;
  }

  final Uint8List result = Uint8List(hex.length ~/ 2);
  for (int i = 0; i < result.length; i++) {
    result[i] =
        (nibble(hex.codeUnitAt(i * 2)) << 4) |
        (nibble(hex.codeUnitAt(i * 2 + 1)) & 0xF);
  }
  return result;
}

/// `toUint8` (`base/common/uint.ts:35-43`): clamp to 0..255 and **truncate**
/// (`v | 0`), used by `MinimapCharRenderer.soften`.
int _minimapToUint8(double v) {
  if (v < 0) return 0;
  if (v > 255) return 255;
  return v.toInt();
}

/// `MinimapCharRenderer.soften` (`minimapCharRenderer.ts:26-33`).
Uint8List _softenMinimapAtlas(Uint8List input, double ratio) {
  final Uint8List result = Uint8List(input.length);
  for (int i = 0; i < input.length; i++) {
    result[i] = _minimapToUint8(input[i] * ratio);
  }
  return result;
}

/// Nearest-neighbour resample of a prebaked atlas to another scale.
///
/// Upstream only prebakes scales 1 and 2 (`minimapPreBaked.ts:38-63`); a
/// configured scale 3 is sampled from the editor font by
/// `MinimapCharRendererFactory.createSampleData` + `_downsample`. The port has
/// no canvas font sampler, so scale 3 derives its 3×6 character bitmaps by
/// nearest-neighbour resampling the prebaked 2×4 atlas (the 1×2 cell size and
/// glyph layout are exact; only the glyph pixel shape is the scale-2 shapes).
Uint8List _resampleMinimapAtlas(
  Uint8List source,
  int sourceScale,
  int targetScale,
) {
  final int sourceWidth = kMinimapBaseCharWidth * sourceScale;
  final int sourceHeight = kMinimapBaseCharHeight * sourceScale;
  final int targetWidth = kMinimapBaseCharWidth * targetScale;
  final int targetHeight = kMinimapBaseCharHeight * targetScale;
  final Uint8List result = Uint8List(
    kMinimapCharCount * targetWidth * targetHeight,
  );
  for (int ch = 0; ch < kMinimapCharCount; ch++) {
    final int sourceCharOffset = ch * sourceWidth * sourceHeight;
    final int targetCharOffset = ch * targetWidth * targetHeight;
    for (int y = 0; y < targetHeight; y++) {
      final int sy = y * sourceHeight ~/ targetHeight;
      for (int x = 0; x < targetWidth; x++) {
        final int sx = x * sourceWidth ~/ targetWidth;
        result[targetCharOffset + y * targetWidth + x] =
            source[sourceCharOffset + sy * sourceWidth + sx];
      }
    }
  }
  return result;
}

/// `getCharIndex(chCode, fontScale)` (`minimapCharSheet.ts:35-43`).
///
/// For scales ≤ 2 an out-of-atlas character wraps with
/// `(chCode + CHAR_COUNT) % CHAR_COUNT` (ASCII characters are used as
/// placeholders); at scale 3 it becomes the unknown placeholder (`index 95`).
///
/// Upstream's bound check is `chCode > CHAR_COUNT` (strict), which lets
/// `chCode == CHAR_COUNT` (U+0080) through as the out-of-range index 96. The
/// port uses `>=` so that code falls through to the same placeholder path
/// instead of reading past the atlas.
int minimapCharIndex(int charCode, int fontScale) {
  int chCode = charCode - kMinimapCharStartCode;
  if (chCode < 0 || chCode >= kMinimapCharCount) {
    if (fontScale <= 2) {
      return (chCode + kMinimapCharCount) % kMinimapCharCount;
    }
    return kMinimapCharCount - 1; // unknown symbol
  }
  return chCode;
}

/// `strings.isFullWidthCharacter` (`base/common/strings.ts:717-761`): CJK /
/// full-width forms occupy two minimap columns (`minimap.ts:2374-2376`).
bool minimapIsFullWidthCharacter(int charCode) =>
    (charCode >= 0x2E80 && charCode <= 0xD7AF) ||
    (charCode >= 0xF900 && charCode <= 0xFAFF) ||
    (charCode >= 0xFF01 && charCode <= 0xFF5E) ||
    (charCode >= 0xFFE0 && charCode <= 0xFFE6);

/// `Uint8ClampedArray` conversion (ECMA-262 `ToUint8Clamp`): clamp to 0..255
/// and round to nearest, **ties to even** — used for the blended glyph pixel
/// channels in `MinimapCharRenderer.renderChar`.
int _minimapClampToUint8(double v) {
  if (v.isNaN || v <= 0) return 0;
  if (v >= 255) return 255;
  final int floor = v.floor();
  final double diff = v - floor;
  if (diff < 0.5) return floor;
  if (diff > 0.5) return floor + 1;
  return floor.isEven ? floor : floor + 1;
}

/// One output pixel of `MinimapCharRenderer.renderChar`
/// (`minimapCharRenderer.ts:68-100`):
///
/// ```text
/// c   = (coverage / 255) * (foregroundAlpha / 255)
/// rgb = background + (tokenColor - background) * c    (Uint8ClampedArray)
/// a   = max(foregroundAlpha, backgroundAlpha)
/// ```
///
/// `tokenColor`'s own alpha is ignored, exactly like upstream `renderChar`
/// (it only reads `color.r/g/b`).
Rgba8 minimapGlyphPixel({
  required Rgba8 background,
  required Rgba8 tokenColor,
  required int coverage,
  required int foregroundAlpha,
  required int backgroundAlpha,
}) {
  final int fg = foregroundAlpha.clamp(0, 255);
  final int bgA = backgroundAlpha.clamp(0, 255);
  final double c = (coverage / 255) * (fg / 255);
  final int r = _minimapClampToUint8(
    background.r + (tokenColor.r - background.r) * c,
  );
  final int g = _minimapClampToUint8(
    background.g + (tokenColor.g - background.g) * c,
  );
  final int b = _minimapClampToUint8(
    background.b + (tokenColor.b - background.b) * c,
  );
  return Rgba8(r, g, b, math.max(fg, bgA));
}

/// Port of `MinimapCharRenderer.blockRenderChar` (`minimapCharRenderer.ts:
/// 83-127`): the output pixel of one BLOCKS cell.
///
/// `const c = 0.5 * (foregroundAlpha / 255)` (`:103`) blends the token
/// colour into the resolved `renderBackground` (`minimap.ts:2189-2194`),
/// the cell is written at `destAlpha = Math.max(foregroundAlpha,
/// backgroundAlpha)` (`:117`), and — unlike `renderChar` — `useLighterFont`
/// never applies: the blocks renderer has no coverage bitmap (`:103-117`
/// reads `color.r/g/b` only, so the token's own alpha is ignored too).
Rgba8 minimapBlockPixel({
  required Rgba8 background,
  required Rgba8 tokenColor,
  required int foregroundAlpha,
  required int backgroundAlpha,
}) {
  final int fg = foregroundAlpha.clamp(0, 255);
  final int bgA = backgroundAlpha.clamp(0, 255);
  final double c = 0.5 * (fg / 255);
  return Rgba8(
    _minimapClampToUint8(background.r + (tokenColor.r - background.r) * c),
    _minimapClampToUint8(background.g + (tokenColor.g - background.g) * c),
    _minimapClampToUint8(background.b + (tokenColor.b - background.b) * c),
    math.max(fg, bgA),
  );
}

/// Port of `MinimapCharRenderer` (`minimapCharRenderer.ts:12-134`).
///
/// Holds the upstream softened coverage bitmaps for one `fontScale`:
/// `charDataNormal` (softened by `12/15`) and `charDataLight` (by `50/60`),
/// the two `MinimapCharRenderer.soften` ratios of `minimapCharRenderer.ts:
/// 22-24` picked by `useLighterFont` (`:50`, a `renderChar`-only input —
/// `blockRenderChar` has no coverage bitmap). `coverageAt` returns the
/// 0..255 coverage of one glyph pixel; the painter blends it with
/// [minimapGlyphPixel].
class MinimapCharRenderer {
  MinimapCharRenderer._(this.scale, this.charDataNormal, this.charDataLight);

  /// Returns the shared renderer for [scale] (clamped to upstream's 1..3
  /// `editor.minimap.scale` range). Renderers are immutable, so they are
  /// cached by scale (`MinimapCharRendererFactory.lastCreated`).
  static MinimapCharRenderer forScale(int scale) {
    final int clamped = scale.clamp(1, 3);
    return _renderers[clamped] ??= _build(clamped);
  }

  static final Map<int, MinimapCharRenderer> _renderers =
      <int, MinimapCharRenderer>{};

  static MinimapCharRenderer _build(int scale) {
    final Uint8List base;
    if (scale == 1) {
      base = _decodeMinimapAtlas(_minimapPrebakedScale1Hex);
    } else if (scale == 2) {
      base = _decodeMinimapAtlas(_minimapPrebakedScale2Hex);
    } else {
      base = _resampleMinimapAtlas(
        _decodeMinimapAtlas(_minimapPrebakedScale2Hex),
        2,
        scale,
      );
    }
    return MinimapCharRenderer._(
      scale,
      _softenMinimapAtlas(base, 12 / 15),
      _softenMinimapAtlas(base, 50 / 60),
    );
  }

  /// Logical-pixel font scale (upstream `MinimapOptions.fontScale`; the
  /// port maps `editor.minimap.scale` 1..3 directly, since its minimap
  /// geometry is in logical pixels).
  final int scale;

  /// `charDataNormal`: the raw atlas softened by `12/15`.
  final Uint8List charDataNormal;

  /// `charDataLight`: the raw atlas softened by `50/60`, used when
  /// `useLighterFont` (light minimap background) is true.
  final Uint8List charDataLight;

  /// `BASE_CHAR_WIDTH * scale` — columns occupied by one glyph cell.
  int get charWidth => kMinimapBaseCharWidth * scale;

  /// `BASE_CHAR_HEIGHT * scale` — rows occupied by one glyph cell.
  int get charHeight => kMinimapBaseCharHeight * scale;

  /// Atlas index (`getCharIndex`) for [charCode] at this scale.
  int charIndexFor(int charCode) => minimapCharIndex(charCode, scale);

  /// Coverage (0..255) of glyph pixel ([x], [y]) for [charCode]; pixels
  /// outside the cell are 0. [useLighterFont] selects `charDataLight`.
  int coverageAt(int charCode, int x, int y, {bool useLighterFont = false}) {
    if (x < 0 || x >= charWidth || y < 0 || y >= charHeight) return 0;
    final Uint8List data = useLighterFont ? charDataLight : charDataNormal;
    final int offset =
        charIndexFor(charCode) * charWidth * charHeight + y * charWidth + x;
    return data[offset];
  }
}

/// Minimap-space scroll offset matching an editor [scrollTop].
///
/// [fontScale] is `editor.minimap.scale` (1..3). [rowHeight] overrides the
/// row pitch: upstream's row is `baseCharHeight * fontScale` — 2 logical
/// pixels per TEXT row, 3 per BLOCKS row (`editorOptions.ts:2887-2890`) —
/// so the offset scales with it. The default keeps the pre-existing 2px
/// pitch for standalone callers.
double minimapScrollOffset(
  double scrollTop,
  double lineHeight, {
  double fontScale = 1,
  double? rowHeight,
}) {
  if (lineHeight <= 0) return 0;
  final double pitch = rowHeight ?? kMinimapLineHeight * fontScale;
  return (scrollTop / lineHeight) * pitch;
}

/// Vertical mapping between editor content pixels and minimap pixels for one
/// frame.
///
/// Two modes:
///
///   * **Legacy fixed-height** (no dynamic inputs): one editor row is
///     `kMinimapLineHeight * fontScale` minimap pixels and the window offset
///     is `scrollTop / lineHeight * kMinimapLineHeight * fontScale`. With the
///     default `fontScale == 1` this is the pre-WP3 behaviour, kept
///     bit-for-bit for callers that pass only `lineHeight`.
///   * **Dynamic** (any of `lineHeights`, `viewZoneController` or `viewModel`
///     supplied): the minimap is a linear scale of the editor's *content space*,
///     `y = (contentY - scrollTop) * rowHeight / defaultLineHeight` where
///     `rowHeight` is `baseCharHeight * fontScale` (2px text / 3px blocks).
///     A custom-height row therefore takes proportionally more minimap space and
///     a view zone (CodeLens row, diff spacer, …) leaves a real gap, so the
///     minimap window keeps tracking the editor's scroll position exactly.
///
/// With `fontScale > 1` (`editor.minimap.scale: 2|3`) every row is
/// `baseCharHeight * fontScale` minimap pixels tall (upstream
/// `minimapLineHeight = baseCharHeight * minimapScale`,
/// `editorOptions.ts:2887-2890`: 2 for text, 3 for blocks) and the glyph
/// cells grow with it; the slider and hit-testing follow the same `scale`.
///
/// **Window anchoring (proportional).** Upstream does not pin the window to
/// raw `scrollTop`: `MinimapLayout.create` derives `startLineNumber` from the
/// scroll-driven slider top (`minimap.ts:441,449-463`) and returns
/// `sliderTopAligned` (`:488-495`), the window y of the content position
/// `scrollTop` — so the slider always covers the viewport's rows inside the
/// window (upstream oracle `minimapLayout.test.ts:27-31,57`: "the minimap
/// canvas may re-anchor beneath the slider"). A mapping resolved without a
/// slider keeps the viewport-anchored window ([sliderTop] `== 0`); the widget
/// and the painter call [withSliderTop] with
/// `resolveMinimapSlider(...).windowTop` so paint and hit testing share that
/// one window — that number IS the thumb (`rect.top`) except where upstream
/// decouples the two (`minimap.ts:443-446` line-1 pin, `:491-493` thumb
/// ramp). `fill`/`fit` never re-anchor: their window starts at line 1
/// whatever the slider does (`minimap.ts:377-395`).
class MinimapVerticalMapping {
  MinimapVerticalMapping._({
    required this.lineHeight,
    required this.scrollTop,
    required this.viewportHeight,
    required this.fontScale,
    required this.rowHeight,
    required this.scale,
    required this.layout,
    required this.viewModel,
    required this.lineCount,
    required this.layoutInfo,
    this.sliderTop = 0,
  });

  /// Resolves the mapping for the current frame.
  ///
  /// [metrics] supplies the editor's real `lineHeight` / padding when the caller
  /// has them; otherwise a minimal `EditorLineMetrics` is derived from
  /// [lineHeight]. [documentLineCount] is the identity row count used when there
  /// is no [viewModel].
  ///
  /// [size] selects the upstream `editor.minimap.size` math
  /// (`computeMinimapLayout`): `fill`/`fit` draw the whole document statically
  /// at the resolved [MinimapLayoutInfo.minimapLineHeight] instead of the
  /// proportional scroll window. [renderCharacters] selects the upstream
  /// `baseCharHeight` (2 for text, 3 for blocks); [scrollBeyondLastLine] and
  /// [paddingTop]/[paddingBottom] feed the `fill`/`fit` line-count math.
  /// [outerHeight] is the minimap box height (`viewportHeight` when absent);
  /// [verticalScrollbarSize] is `scrollbar.verticalScrollbarSize` (default
  /// 14, `editorOptions.ts:4317`) for the internal [computeMinimapLayout]
  /// fallback: upstream reads it as `verticalScrollbarWidth` (`:3042`) in
  /// `minimapLeft = outerWidth - minimapWidth - verticalScrollbarWidth`
  /// (`:2999`), so this standalone path must use the option rather than the
  /// parameter's literal default;
  /// [layoutInfo] lets the caller reuse a layout it already resolved (the
  /// widget does so to keep slider and painter geometry in lockstep; both
  /// production callers pass it, so the fallback runs only for standalone
  /// callers of [resolve]).
  factory MinimapVerticalMapping.resolve({
    required double lineHeight,
    required double scrollTop,
    required double viewportHeight,
    required int documentLineCount,
    EditorLineMetrics? metrics,
    LineHeightsManager? lineHeights,
    ViewZoneController? viewZoneController,
    ViewModel? viewModel,
    double fontScale = 1,
    MinimapSize size = MinimapSize.proportional,
    bool renderCharacters = true,
    bool scrollBeyondLastLine = true,
    double paddingTop = 0,
    double paddingBottom = 0,
    double? outerHeight,
    MinimapSide side = MinimapSide.right,
    double minimapWidth = 0,
    double outerWidth = 0,
    double verticalScrollbarSize = 14,
    MinimapLayoutInfo? layoutInfo,
  }) {
    final double resolvedFontScale = fontScale.clamp(1.0, 3.0).toDouble();
    final bool dynamic =
        lineHeights != null || viewZoneController != null || viewModel != null;
    final double fallbackLineHeight = metrics != null && metrics.lineHeight > 0
        ? metrics.lineHeight
        : (lineHeight > 0 ? lineHeight : 20);
    final EditorLineMetrics effectiveMetrics =
        metrics ??
        EditorLineMetrics(
          fontSize: fallbackLineHeight,
          lineHeight: fallbackLineHeight,
          charWidth: 1,
          letterSpacing: 0,
        );
    final double height = viewportHeight > 0 ? viewportHeight : 1;
    final ViewLayout? layout = !dynamic
        ? null
        : viewModel != null
        ? ViewLayout.compute(
            metrics: effectiveMetrics,
            viewModel: viewModel,
            scrollTop: scrollTop,
            viewportHeight: height,
            overscanRows: 0,
            lineHeights: lineHeights,
            viewZoneController: viewZoneController,
          )
        : ViewLayout.forRowCount(
            metrics: effectiveMetrics,
            viewLineCount: documentLineCount,
            scrollTop: scrollTop,
            viewportHeight: height,
            overscanRows: 0,
            lineHeights: lineHeights,
            viewZoneController: viewZoneController,
          );
    final double resolvedHeight = layout != null && layout.defaultLineHeight > 0
        ? layout.defaultLineHeight
        : fallbackLineHeight;
    final int viewLineCount = layout != null
        ? layout.viewLineCount
        : (viewModel?.viewLineCount ?? documentLineCount);
    final MinimapLayoutInfo info =
        layoutInfo ??
        computeMinimapLayout(
          size: size,
          side: side,
          outerWidth: outerWidth > 0 ? outerWidth : minimapWidth,
          outerHeight: outerHeight ?? viewportHeight,
          lineHeight: resolvedHeight,
          viewLineCount: viewLineCount,
          minimapWidth: minimapWidth,
          scale: resolvedFontScale.round(),
          renderCharacters: renderCharacters,
          scrollBeyondLastLine: scrollBeyondLastLine,
          paddingTop: paddingTop,
          paddingBottom: paddingBottom,
          verticalScrollbarWidth: verticalScrollbarSize,
        );
    // `fill`/`fit` always draw the whole document statically (also when a
    // `fit` stays fit and `minimapHeightIsEditorHeight` is false); only
    // `proportional` keeps the scrolling window.
    final bool staticRows = info.size != MinimapSize.proportional;
    final double effectiveFontScale = staticRows
        ? info.minimapScale.toDouble()
        : resolvedFontScale;
    // `editorOptions.ts:2887-2890`: one row is `baseCharHeight *
    // minimapScale` — 2px per text glyph, 3px per block row (the block glyph
    // itself stays 2px, see `MinimapPainter._blocksBarBox`).
    final int baseCharHeight = minimapBaseCharHeight(renderCharacters);
    final double rowHeight = staticRows
        ? info.minimapLineHeight
        : baseCharHeight * resolvedFontScale;
    final double effectiveLineHeight = staticRows && info.editorLineHeight > 0
        ? info.editorLineHeight
        : resolvedHeight;
    return MinimapVerticalMapping._(
      lineHeight: effectiveLineHeight,
      scrollTop: scrollTop,
      viewportHeight: viewportHeight,
      fontScale: effectiveFontScale,
      rowHeight: rowHeight,
      scale: effectiveLineHeight > 0 ? rowHeight / effectiveLineHeight : 0,
      layout: layout,
      viewModel: viewModel,
      lineCount: viewLineCount,
      layoutInfo: info,
    );
  }

  /// Editor default row height used by the mapping.
  final double lineHeight;

  /// Editor scroll offset the mapping was resolved at.
  final double scrollTop;

  /// Editor viewport height.
  final double viewportHeight;

  /// `editor.minimap.scale` (clamped to upstream's 1..3).
  final double fontScale;

  /// Minimap row height in logical pixels: `baseCharHeight * fontScale`
  /// (`minimapLineHeight = baseCharHeight * minimapScale` upstream,
  /// `editorOptions.ts:2887-2890` — 2 for text rows, 3 for blocks rows).
  final double rowHeight;

  /// Minimap pixels per editor pixel.
  final double scale;

  /// Resolved dynamic layout, or null on the legacy fixed-height path.
  final ViewLayout? layout;

  /// Projection used to map model lines to view lines, when supplied.
  final ViewModel? viewModel;

  /// Number of rows the mapping covers (view lines in dynamic mode).
  final int lineCount;

  /// The upstream minimap layout resolved for this frame (`size`, `side`,
  /// `minimapLeft`, effective line height / scale, sampling).
  final MinimapLayoutInfo layoutInfo;

  /// Minimap-space y of the editor's `scrollTop` inside this window: the
  /// slider's top (`MinimapLayout.sliderTop`).
  ///
  /// Upstream returns `sliderTopAligned` here (`minimap.ts:488-495`), the
  /// window y of the content position `scrollTop` — the rule that makes the
  /// slider cover the viewport. `0` until [withSliderTop] anchors the window
  /// (and always `0` for `fill`/`fit`, whose window starts at line 1).
  final double sliderTop;

  /// Re-anchors the proportional window under [sliderTop] (upstream
  /// `MinimapLayout.create`, `minimap.ts:449-495`): the window's top content
  /// position becomes `scrollTop - sliderTop / scale` instead of `scrollTop`,
  /// so the slider's top edge lands on `scrollTop` and its height spans the
  /// viewport's rows — the `sliderTopAligned` rule (`:484-493`) evaluated
  /// with the port's own slider geometry.
  ///
  /// `fill`/`fit` keep their static window (line 1 at y 0, `minimap.ts:377-395`)
  /// and return `this` unchanged, so the contained path stays byte-identical.
  MinimapVerticalMapping withSliderTop(double sliderTop) {
    if (isContained || sliderTop == this.sliderTop) return this;
    return MinimapVerticalMapping._(
      lineHeight: lineHeight,
      scrollTop: scrollTop,
      viewportHeight: viewportHeight,
      fontScale: fontScale,
      rowHeight: rowHeight,
      scale: scale,
      layout: layout,
      viewModel: viewModel,
      lineCount: lineCount,
      layoutInfo: layoutInfo,
      sliderTop: sliderTop,
    );
  }

  /// Whether custom line heights / view zones / a view model drive this mapping.
  bool get isDynamic => layout != null;

  /// Whether the minimap draws the whole document statically (`fill`/`fit`,
  /// including a `fit` that stays fit), rather than the `proportional`
  /// scrolling window.
  bool get isContained => layoutInfo.size != MinimapSize.proportional;

  /// Whether `fill`/`fit` samples view lines at 1px rows.
  ///
  /// Upstream gates this on `minimapIsSampling`, written only inside the
  /// `fill`/`fit` branch of `_computeMinimapLayout`
  /// (`editorOptions.ts:2903,2907,2915-2924`), so `proportional` is never
  /// sampling: `MinimapSamplingState.compute` returns null without
  /// `options.isSampling` (`minimap.ts:142,721-723`) and no sampled-lines
  /// list exists for a proportional editor.
  bool get isSampling => layoutInfo.minimapIsSampling;

  /// Empty rows reserved above line 1 in contained modes
  /// (`floor(paddingTop / lineHeight)`).
  int get topPaddingLineCount =>
      isContained ? layoutInfo.topPaddingLineCount : 0;

  /// `MinimapSamplingState.minimapLines[row - 1]` (`minimap.ts:739-752`) for
  /// a 1-based sampled minimap row: `result[i] = round(i * ratio + ratio / 2)`
  /// for 0-based `i` (the loop overwrites the initial `result[0] = 1`), and
  /// the last row is always the last view line.
  int sampledViewLineForRow(int row) {
    final int count = layoutInfo.samplingLineCount;
    final int maxLine = lineCount < 1 ? 1 : lineCount;
    if (count <= 0) return 1;
    // A single sampled row keeps `result[0] = 1` (the loop below is only
    // entered when `minimapLineCount > 1`).
    if (count == 1) return 1;
    if (row >= count) return maxLine;
    final double ratio = layoutInfo.samplingRatio;
    // `MinimapSamplingState.compute`: `result[i] = Math.round(i * ratio +
    // halfRatio)` for i = 0..minimapLineCount-2; note i = 0 overwrites the
    // initial `result[0] = 1` with `round(ratio / 2)`.
    return ((row - 1) * ratio + ratio / 2).round().clamp(1, maxLine);
  }

  /// `MinimapSamplingState.modelLineToMinimapLine`
  /// (`minimap.ts:838-840`): the sampled row that represents [viewLine].
  int minimapRowForViewLine(int viewLine) {
    final double ratio = layoutInfo.samplingRatio;
    if (!isSampling || ratio <= 0) return viewLine;
    return (viewLine / ratio).round().clamp(
      1,
      math.max(1, layoutInfo.samplingLineCount),
    );
  }

  /// Minimap-space offset of the editor's top edge, measured from the raw
  /// `scrollTop` anchor (the [sliderTop] shift is added on top by
  /// [yForViewLine]).
  double get scrollOffset => isContained ? 0 : scrollTop * scale;

  /// Minimap-space top edge of [viewLine] (1-based).
  ///
  /// In `proportional` the row is placed inside the slider-anchored window:
  /// `(lineTop - scrollTop) * scale + sliderTop`, i.e. upstream's
  /// `getYForLineNumber` over a `startLineNumber` derived from the slider
  /// (`minimap.ts:449-463,278-280`). [viewLineAtY] inverts exactly this.
  double yForViewLine(int viewLine) {
    if (isContained) {
      final int row = isSampling ? minimapRowForViewLine(viewLine) : viewLine;
      return yForContainedRow(row);
    }
    final ViewLayout? resolved = layout;
    if (resolved != null) {
      return (resolved.lineTop(viewLine) - scrollTop) * scale + sliderTop;
    }
    return (viewLine - 1) * rowHeight - scrollOffset + sliderTop;
  }

  /// Minimap-space top edge of 1-based contained [row]: `(row - 1 +
  /// topPaddingLineCount) * minimapLineHeight` (`MinimapLayout
  /// .getYForLineNumber`, `minimap.ts:278-280`).
  double yForContainedRow(int row) =>
      (row - 1 + topPaddingLineCount) * layoutInfo.minimapLineHeight;

  /// Minimap-space height of [viewLine]'s bar.
  double rowHeightForViewLine(int viewLine) {
    if (isContained) return layoutInfo.minimapLineHeight;
    final ViewLayout? resolved = layout;
    if (resolved != null) {
      return resolved.lineHeightFor(viewLine) * scale;
    }
    return rowHeight;
  }

  /// Minimap-space top edge of model line [modelLine].
  ///
  /// With a [viewModel], the model line is projected to its first view line
  /// (a folded line maps to the nearest visible line above, matching the glyph
  /// margin). Without one, model line == view line.
  double yForModelLine(int modelLine) {
    final int viewLine = viewModel == null
        ? modelLine
        : viewModel!.modelToViewLine(modelLine);
    return yForViewLine(viewLine);
  }

  /// View line whose minimap row contains [localY].
  ///
  /// The exact inverse of [yForViewLine] under the slider anchoring: the
  /// window's top content position is `scrollTop - sliderTop / scale`, so the
  /// content under [localY] is that plus `localY / scale`.
  int viewLineAtY(double localY) {
    if (isContained) {
      final double rowHeight = layoutInfo.minimapLineHeight > 0
          ? layoutInfo.minimapLineHeight
          : 1;
      final int row = (localY / rowHeight).floor() + 1 - topPaddingLineCount;
      final int maxLine = lineCount < 1 ? 1 : lineCount;
      if (isSampling) {
        return sampledViewLineForRow(row).clamp(1, maxLine);
      }
      return row.clamp(1, maxLine);
    }
    final ViewLayout? resolved = layout;
    if (resolved != null && scale > 0) {
      final double contentY = scrollTop + (localY - sliderTop) / scale;
      return resolved
          .lineNumberAtContentY(contentY)
          .clamp(1, lineCount < 1 ? 1 : lineCount);
    }
    return minimapLineAt(
      localY,
      scrollTop,
      lineHeight,
      lineCount,
      fontScale: fontScale,
      sliderTop: sliderTop,
      // Same pitch `yForViewLine` places the rows with (2px text / 3px
      // blocks), so paint and hit testing stay inverses on this path.
      rowHeight: rowHeight,
    );
  }

  /// Model line whose minimap row contains [localY].
  int modelLineAtY(double localY) {
    final int viewLine = viewLineAtY(localY);
    if (viewModel == null || viewLine < 1 || viewLine > lineCount) {
      return viewLine;
    }
    return viewModel!.getLine(viewLine).modelLineNumber;
  }

  /// Editor `scrollTop` that centres [viewLine] in the viewport.
  double scrollTopToCenterViewLine(
    int viewLine, {
    required double maxScrollTop,
  }) {
    final ViewLayout? resolved = layout;
    if (resolved != null) {
      final int clamped = viewLine.clamp(
        1,
        resolved.viewLineCount < 1 ? 1 : resolved.viewLineCount,
      );
      final double target =
          resolved.lineTop(clamped) -
          (viewportHeight - resolved.lineHeightFor(clamped)) / 2;
      return target.clamp(0.0, math.max(0.0, maxScrollTop)).toDouble();
    }
    return minimapScrollTopToCenter(
      viewLine,
      lineHeight,
      viewportHeight,
      maxScrollTop,
    );
  }

  /// Editor scroll delta produced by dragging the minimap by [minimapDelta].
  ///
  /// Because the mapping is linear in content space, one minimap pixel is
  /// `defaultLineHeight / rowHeight` editor pixels in both modes.
  double editorDeltaForMinimapDelta(double minimapDelta) {
    final double editorRowHeight = layout?.defaultLineHeight ?? lineHeight;
    if (editorRowHeight <= 0 || rowHeight <= 0) return 0;
    return minimapDelta * editorRowHeight / rowHeight;
  }
}

/// Model line whose minimap row contains [localY].
///
/// [sliderTop] is the proportional window's anchor (`0` = the raw-`scrollTop`
/// window): the row [localY] sits at is measured from
/// `scrollTop - sliderTop`, the same inversion [MinimapVerticalMapping
/// .yForViewLine] performs. [rowHeight] is the row pitch the caller paints
/// with (2px per text row, 3px per blocks row,
/// `editorOptions.ts:2887-2890`); the default keeps the legacy 2px pitch.
int minimapLineAt(
  double localY,
  double scrollTop,
  double lineHeight,
  int lineCount, {
  double fontScale = 1,
  double sliderTop = 0,
  double? rowHeight,
}) {
  final double row = rowHeight ?? kMinimapLineHeight * fontScale;
  final double contentY =
      localY -
      sliderTop +
      minimapScrollOffset(
        scrollTop,
        lineHeight,
        fontScale: fontScale,
        rowHeight: row,
      );
  final int line = (contentY / row).floor() + 1;
  return line.clamp(1, math.max(1, lineCount));
}

/// Editor scrollTop that puts [line] in the middle of the viewport.
double minimapScrollTopToCenter(
  int line,
  double lineHeight,
  double viewportHeight,
  double maxScrollTop,
) {
  final double target =
      (line - 1) * lineHeight - (viewportHeight - lineHeight) / 2;
  return target.clamp(0.0, math.max(0.0, maxScrollTop)).toDouble();
}

/// One section header label positioned in minimap space.
class MinimapSectionHeaderLayout {
  const MinimapSectionHeaderLayout({
    required this.header,
    required this.backgroundFillY,
    required this.hasSeparatorLine,
  });

  final SectionHeader header;

  /// Top of the label background fill, in minimap pixels from the top.
  final double backgroundFillY;

  /// Whether the label is underlined (`sectionHeaderStyle: Underlined`).
  final bool hasSeparatorLine;
}

/// Computes label positions for [headers] in the current minimap window.
///
/// Mirrors `InnerMinimap._renderSectionHeaders`:
///   * labels are ordered by start line;
///   * labels on nearby lines are stacked (`max(lineY, nextLabelY)`) so nested
///     regions stay readable;
///   * a header with neither text nor a separator is skipped;
///   * headers outside the visible window (plus one font-size of glyph room)
///     are omitted.
List<MinimapSectionHeaderLayout> layoutMinimapSectionHeaders(
  List<SectionHeader> headers, {
  required double scrollTop,
  required double lineHeight,
  required double height,
  double fontSize = kMinimapSectionHeaderFontSize,
  MinimapVerticalMapping? mapping,
}) {
  if (headers.isEmpty || height <= 0 || fontSize <= 0) {
    return const <MinimapSectionHeaderLayout>[];
  }
  final List<SectionHeader> sorted = <SectionHeader>[...headers]
    ..sort(
      (SectionHeader a, SectionHeader b) =>
          a.range.startLineNumber.compareTo(b.range.startLineNumber),
    );
  final double scrollOffset = minimapScrollOffset(scrollTop, lineHeight);
  final double backgroundFillHeight =
      fontSize * kMinimapSectionHeaderFillFactor;
  double nextLabelY = double.negativeInfinity;
  final List<MinimapSectionHeaderLayout> result =
      <MinimapSectionHeaderLayout>[];
  for (final SectionHeader header in sorted) {
    // With a dynamic mapping, header rows follow custom line heights / zones
    // (and projection) exactly like the lines around them.
    final double lineY = mapping != null
        ? mapping.yForModelLine(header.range.startLineNumber)
        : (header.range.startLineNumber - 1) * kMinimapLineHeight -
              scrollOffset;
    // Glyphs can reach out of the label background; give the label room before
    // deciding it is off-screen.
    if (lineY + backgroundFillHeight + fontSize < 0 ||
        lineY - fontSize > height) {
      continue;
    }
    final bool hasText = header.text.isNotEmpty;
    final double backgroundFillY = hasText
        ? math.max(lineY, nextLabelY)
        : lineY;
    if (hasText) nextLabelY = backgroundFillY + backgroundFillHeight;
    if (!hasText && !header.hasSeparatorLine) continue;
    result.add(
      MinimapSectionHeaderLayout(
        header: header,
        backgroundFillY: backgroundFillY,
        hasSeparatorLine: header.hasSeparatorLine,
      ),
    );
  }
  return result;
}

/// Shortens [text] to fit [maxWidth] using upstream's middle-ellipsis rule.
///
/// 1:1: `InnerMinimap._fitSectionHeader`: if the text fits (or is not wider than
/// the ellipsis itself) it is returned unchanged; otherwise the middle is
/// replaced by `…`, keeping a word boundary on the left.
String fitMinimapSectionHeaderText(
  String text, {
  required double maxWidth,
  required double Function(String text) measureWidth,
}) {
  if (text.isEmpty) return text;
  const String ellipsis = '…';
  final double width = measureWidth(text);
  final double ellipsisWidth = measureWidth(ellipsis);
  if (width <= maxWidth || width <= ellipsisWidth) return text;
  final int len = text.length;
  final double averageCharWidth = width / len;
  final int maxCharCount =
      ((maxWidth - ellipsisWidth) / averageCharWidth).floor() - 1;
  if (maxCharCount <= 0) return ellipsis;
  int halfCharCount = (maxCharCount / 2).ceil();
  while (halfCharCount > 0 && _isWhitespace(text[halfCharCount - 1])) {
    halfCharCount--;
  }
  final int tailCount = maxCharCount - halfCharCount;
  return text.substring(0, halfCharCount) +
      ellipsis +
      text.substring(len - tailCount);
}

bool _isWhitespace(String ch) => ch.trim().isEmpty;

/// Flutter [Color] → integer [Rgba8] channels (0..255).
///
/// The minimap's token/background colours are carried as `Color`, while the
/// upstream glyph blend (`MinimapCharRenderer.renderChar`, `minimap.ts:2187-
/// 2193`) works on integer `RGBA8` channels. `toARGB32()` is the exact
/// 0xAARRGGBB byte form (skipping the double channel rounding of the newer
/// `Color.r/g/b/a` accessors).
Rgba8 _minimapRgba8(Color color) {
  final int argb = color.toARGB32();
  return Rgba8(
    (argb >> 16) & 0xFF,
    (argb >> 8) & 0xFF,
    argb & 0xFF,
    (argb >> 24) & 0xFF,
  );
}

/// Resolved minimap background colour.
///
/// 1:1: `MinimapOptions._getMinimapBackground(theme, defaultBackgroundColor)`
/// (`browser/viewParts/minimap/minimap.ts:158-164`): the theme's
/// `minimap.background` when defined, else the token-colour tracker's
/// `ColorId.DefaultBackground` (`MinimapOptions` constructor :153). The port's
/// [EditorLayerColors.minimapBackground] carries the theme colour
/// (`SemiCodeTheme.fromThemeColors` resolves `minimap.background`, which is a
/// null-default colour upstream and therefore absent from the built-in
/// `upstream_theme_colors.dart` tables). A `RGBA8.Empty` id 2 (no colour map,
/// or a map without a default-background entry) falls back to
/// [EditorLayerColors.background] — the pre-tracker behaviour.
Color _minimapBackground(
  EditorLayerColors colors,
  MinimapTokensColorTracker? tokensColorTracker,
) {
  final Color? themeColor = colors.minimapBackground;
  if (themeColor != null) return themeColor;
  if (tokensColorTracker != null) {
    final Rgba8 background = tokensColorTracker.getColor(
      ColorId.defaultBackground,
    );
    if (!background.isEmpty) return Color(background.argb);
  }
  return colors.background;
}

class EditorMinimap extends StatefulWidget {
  const EditorMinimap({
    super.key,
    required this.document,
    required this.scroll,
    required this.colors,
    this.width = 84,
    this.editorOuterSize,
    this.verticalScrollbarSize = 14,
    this.lineHeight = 20,
    this.metrics,
    this.lineHeights,
    this.viewZoneController,
    this.viewModel,
    this.sectionHeaders = const <SectionHeader>[],
    this.sectionHeaderFontSize = kMinimapSectionHeaderFontSize,
    this.sectionHeaderLetterSpacing = kMinimapSectionHeaderLetterSpacing,
    this.tokensColorTracker,
    this.tokenTheme,
    this.tokenThemeProvider,
    this.tokenThemeColorMap,
    this.renderCharacters = true,
    this.maxColumn = kMinimapMaxColumn,
    this.scale = kMinimapDefaultScale,
    this.tabSize = kMinimapDefaultTabSize,
    this.themeColors,
    this.size = MinimapSize.proportional,
    this.side = MinimapSide.right,
    this.showSlider = MinimapShowSlider.mouseover,
    this.autohide = MinimapAutohide.none,
    this.scrollBeyondLastLine = true,
    this.foldedBackgroundMinimap,
    this.foldedLinesRevision = 0,
  });

  final Document document;
  final EditorScrollState scroll;
  final EditorLayerColors colors;
  final double width;

  /// The editor's outer size — `EditorLayoutInfoComputerEnv.outerWidth` /
  /// `outerHeight` (`editorOptions.ts:3017-3018`), the same numbers
  /// `getLayoutInfo()` reports as `width` / `height`.
  ///
  /// The widget's own box is **not** that size: in the host it is the
  /// one-strip slot the Row reserves (incoming width is unbounded, so the
  /// widget sizes itself from [width]). The strip itself is the absolute
  /// sibling of the band-shifted content (upstream `view.ts:290`,
  /// `minimap.ts:1322`): at the viewpart's top and full `layout.height`, so
  /// the box and this size agree in height even while the Find view zone
  /// reserves its band (`find.addExtraSpaceOnTop`) — the band shifts only
  /// the content. Upstream computes the layout over the editor's outer size
  /// and its minimap node keeps `layoutInfo.height` (`minimap.ts:131`) with
  /// only `left`/`width`/`height` written by `_applyLayout`
  /// (`minimap.ts:1536-1539`), so this — not the Row slot — owns
  /// `minimapLeft` (`editorOptions.ts:2999`) and `minimapHeight`.
  ///
  /// `null` (a standalone mount) falls back to the widget's own box.
  final Size? editorOuterSize;

  /// `editor.scrollbar.verticalScrollbarSize` — upstream's
  /// `verticalScrollbarWidth` inside `_computeMinimapLayout`
  /// (`const verticalScrollbarWidth = scrollbar.verticalScrollbarSize`,
  /// `editorOptions.ts:3042`, default 14 `:4317`), the term
  /// `minimapLeft = outerWidth - minimapWidth - verticalScrollbarWidth`
  /// (`:2999`) is measured with. The host passes its effective option so
  /// the widget's layout agrees with `getLayoutInfo().minimap` (which reads
  /// the same option, `editor_layout_info.dart:806,752`); a standalone
  /// mount keeps the upstream default.
  final double verticalScrollbarSize;

  /// Height of one model line in the editor, used to map minimap positions
  /// back to scroll offsets.
  final double lineHeight;

  /// The editor's resolved metrics, when available.
  ///
  /// Supplies the real default row height (and padding) to the dynamic mapping;
  /// [lineHeight] remains the fallback for callers that only have a number.
  final EditorLineMetrics? metrics;

  /// Optional custom row heights (WP3 P2).
  final LineHeightsManager? lineHeights;

  /// Optional view zones (WP3 P3), e.g. per-line CodeLens rows or diff spacers.
  final ViewZoneController? viewZoneController;

  /// Optional projection; when supplied the minimap draws **view lines** so
  /// folded/wrapped documents map to the same rows the editor paints.
  final ViewModel? viewModel;

  /// Section headers to draw over the minimap lines.
  ///
  /// Compute with `findMinimapSectionHeaders` (region/mark headers resolved
  /// against the language configuration and minimap options). Rendering mirrors
  /// upstream's `_renderSectionHeaders`: labels stack when their lines are
  /// close, get a background fill and — when marked with a separator — an
  /// underline.
  final List<SectionHeader> sectionHeaders;

  /// `editor.minimap.sectionHeaderFontSize`.
  final double sectionHeaderFontSize;

  /// `editor.minimap.sectionHeaderLetterSpacing`.
  final double sectionHeaderLetterSpacing;

  /// Optional `MinimapTokensColorTracker` bound to the editor's tokenization
  /// registry (`minimap_tokens_color_tracker.dart`; upstream `Minimap`'s
  /// `this.tokensColorTracker = MinimapTokensColorTracker.getInstance()`,
  /// `minimap.ts:916,933`).
  ///
  /// When supplied:
  ///   * the minimap background is the tracker's `ColorId.DefaultBackground`
  ///     (upstream `MinimapOptions._getMinimapBackground`, `minimap.ts:158-164`),
  ///     falling back to [colors].background when the table has no colour;
  ///   * the widget listens to the tracker, so a tokenization-registry
  ///     `changedColorMap` event (`LanguageTokenizationRegistry.setColorMap`)
  ///     rebuilds it and repaints the painter with the new background and
  ///     token-run colours — including the standalone colour-map override
  ///     (`MonacoThemeService.colorMapOverride` /
  ///     `monaco.languages.setColorMap`), which replaces the tracker's table
  ///     at the same colour ids (`standaloneThemeService.ts:404,415`);
  ///   * when a [viewModel] (and its model's tokenization support) is supplied,
  ///     lines are painted as per-token glyphs (or solid token runs when
  ///     [renderCharacters] is false) using `tracker.getColor(colorId)`
  ///     (`minimap.ts:2358-2385`) and `tracker.backgroundIsLight()` picks the
  ///     lighter-font coverage bitmap (`useLighterFont`, `minimap.ts:2178`).
  ///
  /// When null the minimap keeps its previous behaviour exactly (background
  /// from [colors].background, bars from [colors].foreground). The theme
  /// `minimap.background` override, when set on [colors], still wins.
  ///
  /// Without a [viewModel] — or when the model has no tokenization support /
  /// the tracker has no colour table — the glyph map (or, with
  /// [renderCharacters] false, the bar map) paints the line in
  /// `colors.foreground`.
  final MinimapTokensColorTracker? tokensColorTracker;

  /// The token theme (`RawTheme`, `rules[]`) used to resolve a model token's
  /// scope to a colour in [tokensColorTracker]'s table
  /// (`minimap_token_colors.dart`). Defaults to the current global theme's
  /// token rules (`MonacoThemes.currentTheme.tokenTheme`), which is the table
  /// the live editor mirrors into the tokenization registry.
  ///
  /// The port's `TokenizedToken` has no encoded foreground id, so this
  /// scope-match is how the minimap recovers the colour id that upstream's
  /// `ViewLineData.tokens.getForeground(tokenIndex)` carries.
  ///
  /// The resolver returns the token theme's foreground id itself (not a
  /// colour-hex lookup), so the tracker's current table — the theme table or
  /// the active colour-map override — is indexed by the same ids and the
  /// minimap paints the override colours while one is active (see
  /// `minimap_token_colors.dart` and `minimap.ts:2359-2360`).
  final RawTheme? tokenTheme;

  /// An already-compiled token theme provider to resolve token scopes against,
  /// instead of re-parsing [tokenTheme] (or the global theme). Useful when the
  /// editor paints with a custom `TextMateCodeTheme`: `SemiCodeEditor` passes
  /// its highlighter's grammar theme provider here, so the minimap's scope
  /// matching uses the same token rules as the painted code, not only
  /// `MonacoThemes.currentTheme.tokenTheme`.
  ///
  /// When non-null it takes precedence over [tokenTheme]; when null the
  /// existing `tokenTheme ?? MonacoThemes.currentTheme.tokenTheme` fallback is
  /// unchanged.
  final IThemeProvider? tokenThemeProvider;

  /// The token theme's own colour table for [tokenThemeProvider]'s foreign-
  /// table hex fallback (`minimap_token_colors.dart`); the highlighter's
  /// `themeColorMap` in `SemiCodeEditor`. Optional: without it a token id that
  /// does not index the tracker table falls back to `DefaultForeground`.
  final List<String?>? tokenThemeColorMap;

  /// `editor.minimap.renderCharacters` (default `true`,
  /// `editorOptions.ts:3587`): `true` paints actual character glyphs from the
  /// ported upstream atlas (`MinimapCharRenderer`), `false` keeps the port's
  /// solid token runs / foreground bars (`RenderMinimap.Blocks` stand-in).
  final bool renderCharacters;

  /// `editor.minimap.maxColumn` (default 120, `editorOptions.ts:3588`): the
  /// glyph renderer stops after this many columns (`minimap.ts:2345,2378-2380`
  /// `maxDx = target.width - charWidth`; the upstream widget width is
  /// `maxColumn * charWidth + MINIMAP_GUTTER_WIDTH`).
  final int maxColumn;

  /// `editor.minimap.scale` (default 1; upstream's validator clamps it to
  /// 1..3, `editorOptions.ts:2830-2833,3708`): glyph cell size and minimap row
  /// height scale with it (`minimapCharWidth = BASE_CHAR_WIDTH * fontScale`,
  /// `minimapLineHeight = BASE_CHAR_HEIGHT * fontScale`).
  final int scale;

  /// `editor.tabSize` (default 4): a tab advances `tabSize - (charIndex +
  /// tabsCharDelta) % tabSize` columns (`minimap.ts:2362-2367`).
  final int tabSize;

  /// The theme's resolved colour table (`MonacoTheme.semiTheme.themeColors`
  /// or `SemiCodeTheme.themeColors`) used to resolve
  /// `minimap.foregroundOpacity` → `foregroundAlpha`
  /// (`MinimapOptions._getMinimapForegroundOpacity`, `minimap.ts:166-171`).
  ///
  /// When null the current global theme's table
  /// (`MonacoThemes.currentTheme.semiTheme.themeColors`) is used; a theme
  /// without the key (or a legacy palette without a table) resolves to `255`.
  final Map<String, int>? themeColors;

  /// `editor.minimap.size` (default `proportional`, `editorOptions.ts:3579`):
  /// `proportional` keeps the scrolling content-height window; `fill`/`fit`
  /// stretch/shrink the whole document into the editor height using upstream's
  /// `_computeMinimapLayout` math (`computeMinimapLayout`), leaving the
  /// minimap static (no scroll window). See [MinimapSize].
  final MinimapSize size;

  /// `editor.minimap.side` (default `right`, `editorOptions.ts:3576`).
  ///
  /// Upstream places the minimap node at `minimapLeft = side == 'left' ? 0 :
  /// outerWidth - minimapWidth - verticalScrollbarWidth`
  /// (`editorOptions.ts:2999`) in the **editor's** space. The port widget
  /// does not own the editor's outer layout, so [side] aligns the minimap
  /// strip inside the box the parent gives it: leading edge for
  /// [MinimapSide.left], trailing edge for [MinimapSide.right]. When the box
  /// is exactly one minimap wide (the editor's Row slot) this is a no-op; the
  /// host's wiring must place the slot itself (left → before the gutter) and
  /// `MinimapLayoutInfo.minimapLeft` carries upstream's editor-space offset —
  /// computed from [editorOuterSize] when the host supplies it.
  final MinimapSide side;

  /// `editor.minimap.showSlider` (default `mouseover`, `editorOptions.ts:3585`):
  /// `always` paints the slider permanently; `mouseover` paints it while the
  /// pointer is over the minimap, while dragging (`active`) and for 500ms
  /// after a scroll (`.slider-scrolling`, `minimap.css:8-19`). The slider
  /// stays hit-testable while hidden (upstream only sets its opacity).
  final MinimapShowSlider showSlider;

  /// `editor.minimap.autohide` (default `none`, `editorOptions.ts:3586`):
  /// `none` always shows the map; `mouseover` shows it only while the pointer
  /// is over the minimap; `scroll` shows it for 500ms after a scroll
  /// (`scrollTop`/content-height change) and keeps it while hovered
  /// (`minimap.css:38-55`, `minimap.ts:1437-1450,1612-1619`). The settled
  /// states are rendered (the upstream 0.5s opacity transition is not
  /// animated); in `scroll` mode the hidden map ignores pointer input, like
  /// upstream's `pointer-events: none`.
  final MinimapAutohide autohide;

  /// `editor.scrollBeyondLastLine` (upstream default `true`,
  /// `editorOptions.ts:6810`): adds `max(0, viewportHeight - lineHeight -
  /// paddingBottom)` extra lines to the `fill`/`fit` line-count math
  /// (`computeContainedMinimapLineCount`, `editorOptions.ts:2815-2820`) and
  /// to the contained slider's `logicalScrollHeight` (`minimap.ts:379-384`).
  final bool scrollBeyondLastLine;

  /// `FoldingDecorationProvider`'s `foldedBackgroundMinimap`
  /// (`contrib/folding/browser/foldingDecorations.ts:26`): the inline minimap
  /// decoration attached to a collapsed, non-hidden fold range is
  /// `{ color: themeColorFromId(foldBackground), position: MinimapPosition.Inline }`
  /// where `foldBackground = editor.foldBackground`
  /// (`transparent(editorSelectionBackground, 0.3)` for light/dark, `null`
  /// for high-contrast themes).
  ///
  /// Only collapsed variants with `editor.foldingHighlight` on carry it; the
  /// host (`SemiCodeEditor`) supplies this already-resolved colour only when
  /// `editor.folding && editor.foldingHighlight` and the theme defines
  /// `editor.foldBackground`. `null` paints no folded-background segments.
  ///
  /// Upstream `_renderDecorationsLineHighlights` (`minimap.ts:1787-1834`)
  /// fills every highlighted minimap line from `MINIMAP_GUTTER_WIDTH` to the
  /// right edge with `decorationColor.transparent(0.5)` (alpha halved).
  final Color? foldedBackgroundMinimap;

  /// Captured fold-state revision (`SemiCodeEditor._foldingRegionsRevision`):
  /// the painter's `viewModel` is mutated in place on fold changes, so the
  /// revision makes `shouldRepaint` see a new collapsed head even when every
  /// other painter input is unchanged.
  final int foldedLinesRevision;

  @override
  State<EditorMinimap> createState() => _EditorMinimapState();
}

/// Upstream `MinimapLayout.create`'s window decision for one frame
/// (`minimap.ts:443-495`): the quantized integer `startLineNumber` and the
/// `topPaddingLineCount` paired with it. The `previousLayout` hysteresis of
/// `minimap.ts:465-478` compares the next frame's fresh decision against
/// exactly these two numbers.
typedef MinimapWindowDecision = ({
  double scrollTop,
  double scrollHeight,
  int startLineNumber,
  int topPaddingLineCount,
});

/// Frame-to-frame state of the proportional window: upstream's
/// `previousLayout` argument of `MinimapLayout.create`
/// (`minimap.ts:449-478`).
///
/// Upstream recreates the layout on every render, so `previousLayout` is the
/// layout the render BEFORE produced. The port resolves the same geometry
/// more than once per frame (the widget's build for hit testing, the painter
/// for paint) and can rebuild without scrolling (the 500ms slider/autohide
/// timers), so this holder pins ONE decision per distinct scroll frame:
/// [resolveMinimapSlider] returns the stored slider while the frame's
/// inputs are unchanged and only re-derives — chaining from the stored
/// decision, exactly upstream's `previousLayout` — when they move on. Paint
/// and hit testing therefore always share one window, and the thumb is
/// drawn from that same frame (`rect.top` / `windowTop`).
class MinimapWindowHistory {
  _MinimapWindowFrame? _frame;

  /// The decision of the frame currently stored, for assertions and for the
  /// next frame's hysteresis (`minimap.ts:465-478`).
  MinimapWindowDecision? get decision => _frame?.decision;
}

/// Inputs that pin one proportional-window decision. `scrollTop` and
/// `scrollHeight` are upstream's `previousLayout.scrollTop/scrollHeight`
/// (`minimap.ts:465-466`); the rest are the terms the decision is a pure
/// function of, so a rebuild that changes any of them re-derives instead of
/// returning a stale window.
typedef _MinimapWindowKey = ({
  double scrollTop,
  double scrollHeight,
  double viewportHeight,
  int lineCount,
  double minimapHeight,
  double paddingTop,
  double paddingBottom,
  bool scrollBeyondLastLine,
  int zoneCount,
});

class _MinimapWindowFrame {
  const _MinimapWindowFrame({
    required this.key,
    required this.layout,
    required this.decision,
  });

  final _MinimapWindowKey key;
  final MinimapSliderLayout layout;
  final MinimapWindowDecision decision;
}

/// Upstream `MinimapLayout.create`'s PROPORTIONAL slider geometry
/// (`minimap.ts:406-441`), the branch taken whenever
/// `!minimapHeightIsEditorHeight`.
///
/// * `sliderHeight` (`:406-414`): `floor(expectedViewportLineCount *
///   minimapLineHeight / pixelRatio)` with `expectedViewportLineCount =
///   viewportHeight / lineHeight`; when the viewport spans view zones and
///   does not end on the last line it is
///   `floor((viewportEndLineNumber - viewportStartLineNumber + 1) *
///   minimapLineHeight / pixelRatio)` instead (`:409-412`, driven by
///   `viewportContainsWhitespaceGaps` = `whitespaceViewportData.length > 0`,
///   `minimap.ts:1080`). The port's logical pixels are upstream's
///   `pixelRatio == 1`.
/// * `extraLinesAtTheTop/Bottom` (`:416-421`): whole lines of
///   `paddingTop`/`paddingBottom`, with `scrollBeyondLastLine` raising the
///   bottom count to `expectedViewportLineCount - 1`.
/// * `maxMinimapSliderTop` (`:423-436`): the two branches — with bottom
///   extra lines the thumb stops with the LAST LINE AT ITS TOP, without
///   them it stops with the last line at its bottom — then clamped by
///   `min(minimapHeight - sliderHeight, …)`.
/// * `computedSliderRatio` / `sliderTop` / `sliderNeeded` (`:438-441`).
///
/// [maxScrollTop] is upstream's `scrollHeight - viewportHeight`: the host's
/// scroll extent already carries `scrollBeyondLastLine`'s extra page and any
/// view-zone band (`viewLayout.ts:_getContentHeight`, `:263-274`), so it is
/// the same denominator upstream divides `maxMinimapSliderTop` by.
/// [layoutInfo.minimapHeight] is upstream's `options.minimapHeight =
/// layoutInfo.height` (`minimap.ts:135`), which in the port is the editor
/// height the widget's strip keeps as its box height.
({MinimapSliderLayout layout, MinimapWindowDecision decision})
_proportionalMinimapSlider({
  required MinimapLayoutInfo layoutInfo,
  required MinimapVerticalMapping mapping,
  required Size size,
  required double viewportHeight,
  required double scrollTop,
  required double maxScrollTop,
  MinimapWindowDecision? previousWindow,
}) {
  final double scrollHeight = maxScrollTop + viewportHeight;
  MinimapWindowDecision pinnedWindow(
    double scrollHeight,
    double scrollTop,
  ) => (
    scrollTop: scrollTop,
    scrollHeight: scrollHeight,
    startLineNumber: 1,
    topPaddingLineCount: 0,
  );
  ({
    MinimapSliderLayout layout,
    MinimapWindowDecision decision,
  }) hidden(MinimapWindowDecision decision) => (
    layout: const MinimapSliderLayout(
      rect: Rect.zero,
      sliderNeeded: false,
      editorPixelsPerPixel: 0,
      sliderTop: 0,
      sliderHeight: 0,
    ),
    decision: decision,
  );
  if (viewportHeight <= 0 || size.height <= 0 || maxScrollTop <= 0) {
    return hidden(pinnedWindow(scrollHeight, scrollTop));
  }
  final double lineHeight = layoutInfo.editorLineHeight > 0
      ? layoutInfo.editorLineHeight
      : mapping.lineHeight;
  final double minimapLineHeight = layoutInfo.minimapLineHeight;
  if (lineHeight <= 0 || minimapLineHeight <= 0) {
    return hidden(pinnedWindow(scrollHeight, scrollTop));
  }

  final int lineCount = mapping.lineCount;
  final ViewLayout? resolved = mapping.layout;

  // Content-space top of a window line, mirroring `lineTop` of the port's
  // `ViewLayout` (upstream `viewLayout.getVerticalOffsetForLineNumber`).
  double lineTopOf(int line) => resolved != null
      ? resolved.lineTop(line)
      : layoutInfo.paddingTop + (line - 1) * lineHeight;

  // The WINDOW anchor for a decision: upstream paints `startLineNumber` at
  // row `topPaddingLineCount` (`getYForLineNumber`, `minimap.ts:278-280`),
  // so anchoring here puts that line on that row whatever the thumb does.
  //
  // Only the two branches where upstream DECOUPLES the thumb from the window
  // need it — the all-lines-fit pin (`:443-446`) and the `scrollTop <
  // paddingTop` ramp (`:491-493`). Everywhere else the returned
  // `sliderTopAligned` already IS the window y of `scrollTop` (`:488-490`),
  // so the anchor stays the thumb byte-for-byte.
  double windowAnchorFor(int start, int topPadding) =>
      topPadding * minimapLineHeight -
      (lineTopOf(start) - scrollTop) * mapping.scale;

  // `minimap.ts:406-414` — the slider's height.
  final double expectedViewportLineCount = viewportHeight / lineHeight;
  final bool viewportContainsWhitespaceGaps =
      resolved?.zonesInViewport.isNotEmpty ?? false;
  // Upstream takes these from `LinesLayout.getLinesViewportData(scrollTop,
  // scrollTop + viewportHeight)` (`minimap.ts:1663-1667`, the port's
  // `ViewLayout.visibleRowRange` mirrors `getLineNumberAtOrAfterVerticalOffset`
  // + the end-of-viewport walk, `view_layout.dart:761-774`), so a viewport
  // sitting inside a view zone starts at the first line BELOW the zone.
  final ({int startLineNumber, int endLineNumber}) viewportRows =
      resolved != null
      ? resolved.visibleRowRange
      : ViewLayout.fixedVisibleRowRange(
          paddingTop: layoutInfo.paddingTop,
          lineHeight: lineHeight,
          scrollTop: scrollTop,
          viewportHeight: viewportHeight,
          totalLines: lineCount,
        );
  final double sliderHeight;
  if (viewportContainsWhitespaceGaps &&
      viewportRows.endLineNumber != lineCount) {
    final int viewportLineCount =
        viewportRows.endLineNumber - viewportRows.startLineNumber + 1;
    sliderHeight = (math.max(1, viewportLineCount) * minimapLineHeight)
        .floorToDouble();
  } else {
    sliderHeight = (expectedViewportLineCount * minimapLineHeight)
        .floorToDouble();
  }

  // `minimap.ts:416-421` — whole extra lines above/below the content.
  double extraLinesAtTheTop = (layoutInfo.paddingTop / lineHeight)
      .floorToDouble();
  double extraLinesAtTheBottom = (layoutInfo.paddingBottom / lineHeight)
      .floorToDouble();
  if (layoutInfo.scrollBeyondLastLine) {
    extraLinesAtTheBottom = math.max(
      extraLinesAtTheBottom,
      expectedViewportLineCount - 1,
    );
  }

  // `minimap.ts:423-436` — the two `maxMinimapSliderTop` branches.
  final double maxMinimapSliderTop = math.min(
    layoutInfo.minimapHeight - sliderHeight,
    extraLinesAtTheBottom > 0
        ? (extraLinesAtTheTop +
                  lineCount +
                  extraLinesAtTheBottom -
                  expectedViewportLineCount -
                  1) *
              minimapLineHeight
        : math.max(
            0,
            (extraLinesAtTheTop + lineCount) * minimapLineHeight -
                sliderHeight,
          ),
  );
  if (maxMinimapSliderTop <= 0 || sliderHeight <= 0) {
    return hidden(pinnedWindow(scrollHeight, scrollTop));
  }

  // `minimap.ts:440-441` — the scroll-driven thumb and its inverse.
  final double computedSliderRatio = maxMinimapSliderTop / maxScrollTop;
  final double rawSliderTop = scrollTop * computedSliderRatio;
  final double editorPixelsPerPixel = maxScrollTop / maxMinimapSliderTop;
  MinimapSliderLayout slider(double top, {double? windowTop}) =>
      MinimapSliderLayout(
        rect: Rect.fromLTWH(0, top, size.width, sliderHeight),
        sliderNeeded: true,
        editorPixelsPerPixel: editorPixelsPerPixel,
        sliderTop: top,
        // Kept as the raw computed value: `Rect.height` re-derives
        // `bottom - top`, which round-trips a fractionally different number
        // for some thumb tops (the contained branch stores the raw value
        // too).
        sliderHeight: sliderHeight,
        // `null` keeps the default coupling: the thumb IS the window y of
        // `scrollTop` (`minimap.ts:488-490`). Only the two branches where
        // upstream decouples them pass a value.
        windowTop: windowTop,
      );

  final int minimapLinesFitting = layoutInfo.minimapLineCount;
  if (minimapLinesFitting >=
      extraLinesAtTheTop + lineCount + extraLinesAtTheBottom) {
    // `minimap.ts:443-446` — "All lines fit in the minimap": upstream keeps
    // the RAW `sliderTop` (`:441`) as the thumb AND pins the window to
    // `startLineNumber = 1`, `topPaddingLineCount = extraLinesAtTheTop`
    // (`:445-446`), so line 1 sits at row `extraLinesAtTheTop`
    // (`getYForLineNumber`, `:278-280`) on every frame — here the window is
    // static and independent of the thumb. Anchoring it on the raw thumb
    // instead made it drift up to a full row (measured 20 content px with
    // `scrollBeyondLastLine`, 10 without — oracle test), so the anchor is
    // decoupled exactly where upstream decouples it while `rect.top` keeps
    // drawing the raw thumb byte-for-byte.
    return (
      layout: slider(
        rawSliderTop,
        windowTop: windowAnchorFor(1, extraLinesAtTheTop.toInt()),
      ),
      decision: (
        scrollTop: scrollTop,
        scrollHeight: scrollHeight,
        startLineNumber: 1,
        topPaddingLineCount: extraLinesAtTheTop.toInt(),
      ),
    );
  }

  // `minimap.ts:448-463` — the sliding window: `startLineNumber` is an
  // INTEGER, so the window's first row is always a whole document line.
  final int viewportStartLineNumber = viewportRows.startLineNumber;
  final double viewportStartVerticalOffset = resolved != null
      ? resolved.lineTop(viewportStartLineNumber)
      : layoutInfo.paddingTop + (viewportStartLineNumber - 1) * lineHeight;
  final double viewportStartLineHeight = resolved != null
      ? resolved.lineHeightFor(viewportStartLineNumber)
      : lineHeight;
  final double consideringStartLineNumber = viewportStartLineNumber > 1
      ? viewportStartLineNumber + extraLinesAtTheTop
      : math.max(1, scrollTop / lineHeight);
  int topPaddingLineCount;
  int startLineNumber = math.max(
    1,
    (consideringStartLineNumber - rawSliderTop / minimapLineHeight).floor(),
  );
  if (startLineNumber < extraLinesAtTheTop) {
    topPaddingLineCount = (extraLinesAtTheTop - startLineNumber + 1).toInt();
    startLineNumber = 1;
  } else {
    topPaddingLineCount = 0;
    startLineNumber = math.max(1, startLineNumber - extraLinesAtTheTop.toInt());
  }

  // `minimap.ts:465-478` — "Avoid flickering caused by a partial viewport
  // start line by being consistent w.r.t. the previous layout decision":
  // scrolling up never INCREASES `startLineNumber`, scrolling down never
  // DECREASES it, and the paired `topPaddingLineCount` moves the opposite
  // way. Without it the fresh `floor(...)` walks backward ~170 times over a
  // full-document sweep (the window jumps back one row while the editor
  // moves forward); with it the sweep is monotone — both pinned by the
  // oracle test.
  final MinimapWindowDecision? previous = previousWindow;
  if (previous != null && previous.scrollHeight == scrollHeight) {
    if (previous.scrollTop > scrollTop) {
      // Scrolling up => never increase `startLineNumber`.
      startLineNumber = math.min(startLineNumber, previous.startLineNumber);
      topPaddingLineCount = math.max(
        topPaddingLineCount,
        previous.topPaddingLineCount,
      );
    }
    if (previous.scrollTop < scrollTop) {
      // Scrolling down => never decrease `startLineNumber`.
      startLineNumber = math.max(startLineNumber, previous.startLineNumber);
      topPaddingLineCount = math.min(
        topPaddingLineCount,
        previous.topPaddingLineCount,
      );
    }
  }

  // `minimap.ts:481-486` — how far the viewport has scrolled into its first
  // line; a custom line height can round to 0px and then has no partial
  // progress.
  final double partialLine =
      viewportStartLineHeight > 0
      ? math.min(
            math.max(0, scrollTop - viewportStartVerticalOffset),
            viewportStartLineHeight,
          ) /
          viewportStartLineHeight
      : 0;

  // `minimap.ts:488-493` — the returned `sliderTopAligned`: the WINDOW Y of
  // the content position `scrollTop`, measured inside the quantized window,
  // so the thumb covers the viewport's rows. Anchoring the port's window
  // with this number puts its top content position at
  // `paddingTop + (startLineNumber - 1 - topPaddingLineCount) * lineHeight`
  // — upstream's `getYForLineNumber` window (`minimap.ts:278-280`) exactly.
  //
  // Below the padding (`:491-493`) that identity stops holding: upstream
  // ramps the THUMB from 0 with `(scrollTop / paddingTop) * (topPadding +
  // partialLine) * minimapLineHeight` while the window keeps the quantized
  // `startLineNumber` / `topPaddingLineCount` of `:448-478`, so there the
  // thumb is deliberately NOT the window y of `scrollTop`. Anchoring on it
  // left the port up to 16.6 content px = 0.83 rows off upstream's window
  // (pad 110; 10.4 px = 0.52 rows at pad 100 — oracle test), so that branch
  // anchors on the window while the thumb stays upstream's.
  final double sliderTopAligned;
  final double windowTop;
  if (scrollTop >= layoutInfo.paddingTop) {
    sliderTopAligned =
        (viewportStartLineNumber -
                startLineNumber +
                topPaddingLineCount +
                partialLine) *
        minimapLineHeight;
    // `minimap.ts:488-490`: above the padding the returned thumb IS the
    // window y of `scrollTop`, so the anchor stays the thumb byte-for-byte.
    windowTop = sliderTopAligned;
  } else {
    sliderTopAligned =
        (scrollTop / layoutInfo.paddingTop) *
            (topPaddingLineCount + partialLine) *
            minimapLineHeight;
    windowTop = windowAnchorFor(startLineNumber, topPaddingLineCount);
  }

  return (
    layout: slider(sliderTopAligned, windowTop: windowTop),
    decision: (
      scrollTop: scrollTop,
      scrollHeight: scrollHeight,
      startLineNumber: startLineNumber,
      topPaddingLineCount: topPaddingLineCount,
    ),
  );
}

/// Resolved slider geometry for one frame: upstream `MinimapLayout`'s
/// `sliderNeeded`, `sliderTop`, `sliderHeight` and `computedSliderRatio`
/// (`minimap.ts:358-497`).
class MinimapSliderLayout {
  const MinimapSliderLayout({
    required this.rect,
    required this.sliderNeeded,
    required this.editorPixelsPerPixel,
    required this.sliderTop,
    required this.sliderHeight,
    double? windowTop,
  }) : windowTop = windowTop ?? sliderTop;

  /// Slider rectangle in minimap coordinates (full minimap width).
  final Rect rect;

  /// `MinimapLayout.sliderNeeded`.
  final bool sliderNeeded;

  /// Editor pixels per minimap pixel: `1 / computedSliderRatio`
  /// (`MinimapLayout.getDesiredScrollTopFromDelta`).
  final double editorPixelsPerPixel;

  /// `MinimapLayout.sliderTop` — the THUMB (`minimap.ts:1675`
  /// `this._slider.setTop(layout.sliderTop)`).
  final double sliderTop;

  /// `MinimapLayout.sliderHeight`.
  final double sliderHeight;

  /// Minimap-space y the WINDOW is anchored at: the value the widget and the
  /// painter hand to `MinimapVerticalMapping.withSliderTop`, so the window's
  /// top content position is `scrollTop - windowTop / scale`.
  ///
  /// Defaults to [sliderTop], which is upstream's own coupling
  /// (`minimap.ts:488-490`: `sliderTopAligned` IS the window y of
  /// `scrollTop`). It is passed separately only where upstream DECOUPLES the
  /// thumb from the window:
  ///
  /// * the all-lines-fit branch returns the RAW thumb (`:441`) while pinning
  ///   the window to `startLineNumber = 1`, `topPaddingLineCount =
  ///   extraLinesAtTheTop` (`:443-446`);
  /// * the `scrollTop < paddingTop` ramp (`:491-493`) returns a thumb that is
  ///   deliberately not the window y of `scrollTop` either.
  ///
  /// [rect.top] keeps drawing the thumb; this keeps the painted rows, the hit
  /// inversion and `startLineNumber`'s window on upstream's numbers.
  final double windowTop;
}

/// Resolves the minimap slider for the current frame.
///
/// `proportional` — and every `fit` that stays fit, whose
/// `minimapHeightIsEditorHeight` is false — takes upstream's proportional
/// branch of `MinimapLayout.create` (`minimap.ts:406-441`): `sliderHeight`,
/// `extraLinesAtTheTop/Bottom`, the two `maxMinimapSliderTop` branches, the
/// `minimapHeight - sliderHeight` clamp and the `computedSliderRatio` /
/// `sliderTop` / `sliderNeeded` triple
/// ([_proportionalMinimapSlider] maps each term to its port line).
/// The caller then re-anchors the proportional window under the returned
/// `windowTop` (`MinimapVerticalMapping.withSliderTop`, upstream's
/// `sliderTopAligned` rule `minimap.ts:488-495`), which equals the thumb
/// except where upstream pins the window away from it (`:443-446` line-1
/// pin, `:491-493` thumb ramp), so paint and hit testing share one window.
/// `fill`/`fit`
/// (`layoutInfo.minimapHeightIsEditorHeight`) use upstream's
/// editor-height branch (`minimap.ts:377-395`):
///
/// ```text
/// logicalScrollHeight = lineCount * lineHeight + paddingTop + paddingBottom
///                       (+ max(0, viewportHeight - lineHeight - paddingBottom)
///                          when scrollBeyondLastLine)
/// sliderHeight        = max(1, floor(viewportHeight² / logicalScrollHeight))
/// maxSliderTop        = max(0, minimapHeight - sliderHeight)
/// computedSliderRatio = maxSliderTop / (scrollHeight - viewportHeight)
/// sliderTop           = scrollTop * computedSliderRatio
/// sliderNeeded        = maxSliderTop > 0
/// ```
///
/// The port uses its actual scroll range (`maxScrollTop`, i.e.
/// `contentHeight - viewportHeight`, the same extent [scrollTop] is clamped
/// against) for upstream's `scrollHeight - viewportHeight`; upstream remaps
/// to the zone-free scroll position in `fill`/`fit`
/// (`MinimapLayout.getZoneFreeScrollPosition`, `minimap.ts:286-331`).
///
/// [history] carries upstream's `previousLayout` (`minimap.ts:449-478`) for
/// the proportional branch: pass the SAME instance from the widget's build
/// and from the painter so both resolve one window per scroll frame, and
/// pass null for a first frame (upstream's `previousLayout = null`) or a
/// standalone painter. While the frame's inputs are unchanged the stored
/// slider is returned as-is, so a rebuild without scrolling (the 500ms
/// slider/autohide timers) cannot move the window.
MinimapSliderLayout resolveMinimapSlider({
  required MinimapLayoutInfo layoutInfo,
  required MinimapVerticalMapping mapping,
  required Size size,
  required double contentHeight,
  required double viewportHeight,
  required double scrollTop,
  required double maxScrollTop,
  MinimapWindowHistory? history,
}) {
  if (!layoutInfo.minimapHeightIsEditorHeight) {
    final _MinimapWindowKey key = (
      scrollTop: scrollTop,
      scrollHeight: maxScrollTop + viewportHeight,
      viewportHeight: viewportHeight,
      lineCount: mapping.lineCount,
      minimapHeight: size.height,
      paddingTop: layoutInfo.paddingTop,
      paddingBottom: layoutInfo.paddingBottom,
      scrollBeyondLastLine: layoutInfo.scrollBeyondLastLine,
      zoneCount: mapping.layout?.zonesInViewport.length ?? 0,
    );
    final _MinimapWindowFrame? cached = history?._frame;
    if (cached != null && cached.key == key) return cached.layout;
    final ({MinimapSliderLayout layout, MinimapWindowDecision decision})
    resolved = _proportionalMinimapSlider(
      layoutInfo: layoutInfo,
      mapping: mapping,
      size: size,
      viewportHeight: viewportHeight,
      scrollTop: scrollTop,
      maxScrollTop: maxScrollTop,
      previousWindow: history?.decision,
    );
    if (history != null) {
      history._frame = _MinimapWindowFrame(
        key: key,
        layout: resolved.layout,
        decision: resolved.decision,
      );
    }
    return resolved.layout;
  }
  if (size.height <= 0 || viewportHeight <= 0) {
    return const MinimapSliderLayout(
      rect: Rect.zero,
      sliderNeeded: false,
      editorPixelsPerPixel: 0,
      sliderTop: 0,
      sliderHeight: 0,
    );
  }
  final double logicalScrollHeight =
      mapping.lineCount * layoutInfo.editorLineHeight +
      layoutInfo.paddingTop +
      layoutInfo.paddingBottom +
      (layoutInfo.scrollBeyondLastLine
          ? math.max(
              0.0,
              viewportHeight -
                  layoutInfo.editorLineHeight -
                  layoutInfo.paddingBottom,
            )
          : 0);
  final double sliderHeight = logicalScrollHeight > 0
      ? math.max(
          1.0,
          (viewportHeight * viewportHeight / logicalScrollHeight)
              .floorToDouble(),
        )
      : math.max(1.0, viewportHeight);
  final double maxSliderTop = math.max(0.0, size.height - sliderHeight);
  final double scrollRange = contentHeight - viewportHeight;
  final bool sliderNeeded = maxSliderTop > 0 && scrollRange > 0;
  if (!sliderNeeded) {
    return MinimapSliderLayout(
      rect: Rect.zero,
      sliderNeeded: false,
      editorPixelsPerPixel: 0,
      sliderTop: 0,
      sliderHeight: sliderHeight,
    );
  }
  final double computedSliderRatio = maxSliderTop / scrollRange;
  final double sliderTop = (scrollTop * computedSliderRatio).clamp(
    0.0,
    maxSliderTop,
  );
  return MinimapSliderLayout(
    rect: Rect.fromLTWH(0, sliderTop, size.width, sliderHeight),
    sliderNeeded: true,
    editorPixelsPerPixel: 1 / computedSliderRatio,
    sliderTop: sliderTop,
    sliderHeight: sliderHeight,
  );
}

class _EditorMinimapState extends State<EditorMinimap> {
  ({int pointer, Offset origin, double scrollTop, double ratio, bool touch})?
  _drag;

  /// `previousLayout` of `MinimapLayout.create` (`minimap.ts:449-478`), shared
  /// with the painter below so hit testing and paint resolve ONE proportional
  /// window per scroll frame.
  final MinimapWindowHistory _windowHistory = MinimapWindowHistory();

  /// Pointer is over the minimap (upstream `_isMouseOverMinimap`).
  bool _pointerOver = false;

  /// The slider is being dragged (upstream `.minimap-slider.active`).
  bool _sliderActive = false;

  /// A scroll happened within the last 500ms
  /// (upstream `.slider-scrolling`, `minimap.ts:1616-1618`).
  bool _sliderScrolling = false;

  /// `minimap-autohide-scroll.active`: a scroll happened within the last
  /// 500ms (kept visible while the pointer is over the minimap,
  /// `minimap.ts:1612-1615,1437-1450`).
  bool _autohideScrollActive = false;

  Timer? _sliderScrollingTimer;
  Timer? _autohideScrollTimer;

  double _lastScrollTop = 0;
  double _lastContentHeight = 0;

  /// `_hideSliderAfterScrollScheduler` / `_hideDelayedScheduler` delay
  /// (`minimap.ts:1355-1356`).
  static const Duration _scrollVisibilityDuration = Duration(milliseconds: 500);

  @override
  void initState() {
    super.initState();
    _lastScrollTop = widget.scroll.scrollTop;
    _lastContentHeight = widget.scroll.contentHeight;
    widget.scroll.addListener(_onScrollChanged);
  }

  @override
  void didUpdateWidget(EditorMinimap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scroll != widget.scroll) {
      oldWidget.scroll.removeListener(_onScrollChanged);
      widget.scroll.addListener(_onScrollChanged);
      _lastScrollTop = widget.scroll.scrollTop;
      _lastContentHeight = widget.scroll.contentHeight;
      _cancelTimers();
    }
    if (oldWidget.scroll != widget.scroll ||
        oldWidget.document != widget.document) {
      _drag = null;
      _sliderActive = false;
      _sliderScrolling = false;
      _autohideScrollActive = false;
    }
    if (oldWidget.autohide != widget.autohide) {
      _autohideScrollTimer?.cancel();
      if (widget.autohide != MinimapAutohide.scroll) {
        _autohideScrollActive = false;
      }
    }
    if (oldWidget.showSlider != widget.showSlider &&
        widget.showSlider == MinimapShowSlider.always) {
      _sliderScrollingTimer?.cancel();
      _sliderScrolling = false;
    }
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_onScrollChanged);
    _cancelTimers();
    super.dispose();
  }

  void _cancelTimers() {
    _sliderScrollingTimer?.cancel();
    _sliderScrollingTimer = null;
    _autohideScrollTimer?.cancel();
    _autohideScrollTimer = null;
  }

  /// `Minimap.onScrollChanged` (`minimap.ts:1612-1619`): a scroll keeps the
  /// slider visible for 500ms in `showSlider: mouseover`
  /// (`.slider-scrolling`), and activates the minimap for 500ms in
  /// `autohide: scroll` (`.active` + `_hideSoon`).
  void _onScrollChanged() {
    final EditorScrollState scroll = widget.scroll;
    final bool scrollTopChanged = scroll.scrollTop != _lastScrollTop;
    final bool scrollHeightChanged = scroll.contentHeight != _lastContentHeight;
    _lastScrollTop = scroll.scrollTop;
    _lastContentHeight = scroll.contentHeight;
    if (!scrollTopChanged && !scrollHeightChanged) return;
    bool visibilityChanged = false;
    if (widget.showSlider == MinimapShowSlider.mouseover && scrollTopChanged) {
      visibilityChanged = !_sliderScrolling;
      _sliderScrolling = true;
      _scheduleSliderScrollingHide();
    }
    if (widget.autohide == MinimapAutohide.scroll) {
      visibilityChanged = visibilityChanged || !_autohideScrollActive;
      _autohideScrollActive = true;
      _scheduleAutohideScrollHide();
    }
    // `.slider-scrolling` / `.active` are widget state: the inner
    // ListenableBuilder repaints the canvas from the live fields, but the
    // whole-map `Opacity` (`_isMinimapVisible`) is computed in `State.build`.
    // Rebuild on the false→true transitions so a standalone `EditorMinimap`
    // (no host rebuild wrapper) becomes visible on the same frame as the
    // scroll; further scrolls inside the window only reschedule the 500ms
    // timers (the merged scroll listenable still repaints the painter).
    if (visibilityChanged && mounted) setState(() {});
  }

  void _scheduleSliderScrollingHide() {
    _sliderScrollingTimer?.cancel();
    _sliderScrollingTimer = Timer(_scrollVisibilityDuration, () {
      if (!mounted || !_sliderScrolling) return;
      setState(() => _sliderScrolling = false);
    });
  }

  /// `_hideSoon` + `_hideImmediatelyIfMouseIsOutside`
  /// (`minimap.ts:1437-1450`): 500ms after the last scroll, hide the minimap
  /// unless the pointer is still over it; if it is, re-check 500ms later.
  void _scheduleAutohideScrollHide() {
    _autohideScrollTimer?.cancel();
    _autohideScrollTimer = Timer(_scrollVisibilityDuration, () {
      if (!mounted) return;
      if (_pointerOver) {
        _scheduleAutohideScrollHide();
      } else if (_autohideScrollActive) {
        setState(() => _autohideScrollActive = false);
      }
    });
  }

  /// `minimap-autohide-*` visibility: whether the minimap (and therefore its
  /// slider) is painted for the current state.
  bool get _isMinimapVisible => switch (widget.autohide) {
    MinimapAutohide.none => true,
    MinimapAutohide.mouseover => _pointerOver,
    MinimapAutohide.scroll => _autohideScrollActive,
  };

  void _handleMouseEnter(PointerEnterEvent event) {
    if (widget.autohide == MinimapAutohide.scroll && !_autohideScrollActive) {
      // Hidden `autohide: scroll` has `pointer-events: none` upstream, so it
      // does not receive hover either.
      return;
    }
    if (_pointerOver) return;
    setState(() => _pointerOver = true);
    if (widget.autohide == MinimapAutohide.scroll && _autohideScrollActive) {
      _scheduleAutohideScrollHide();
    }
  }

  void _handleMouseExit(PointerExitEvent event) {
    if (!_pointerOver) return;
    setState(() => _pointerOver = false);
    if (widget.autohide == MinimapAutohide.scroll && _autohideScrollActive) {
      _scheduleAutohideScrollHide();
    }
  }

  void _endDrag(PointerEvent event) {
    if (_drag?.pointer != event.pointer) return;
    setState(() {
      _drag = null;
      _sliderActive = false;
    });
  }

  void _scrollToTouch(double y, Rect slider, double ratio) {
    widget.scroll.setScrollPosition(
      top: ((y - slider.height / 2) * ratio).roundToDouble(),
    );
  }

  void _handlePointerDown(
    PointerDownEvent event, {
    required double height,
    required MinimapLayoutInfo layoutInfo,
    required MinimapVerticalMapping mapping,
    required Rect slider,
    required double ratio,
  }) {
    if (height <= 0 || _drag != null || event.buttons != kPrimaryButton) {
      return;
    }
    if (widget.autohide == MinimapAutohide.scroll && !_autohideScrollActive) {
      // Hidden `autohide: scroll` has `pointer-events: none` upstream.
      return;
    }
    final bool touch = event.kind == PointerDeviceKind.touch;
    if (!touch && !_pointerOver) _pointerOver = true;
    final bool onSlider =
        ratio > 0 && (touch || slider.contains(event.localPosition));
    final EditorScrollState scroll = widget.scroll;
    if (layoutInfo.minimapHeightIsEditorHeight) {
      // `fill`/`fit`: upstream pretends a left click occurred in the centre of
      // the slider and starts slider dragging (`minimap.ts:1375-1385`). Touch
      // places the slider centre under the finger (`getDesiredScrollTopFrom
      // TouchLocation`); mouse clicks move the slider centre to the pointer.
      if (ratio <= 0) return;
      _drag = (
        pointer: event.pointer,
        origin: event.position,
        scrollTop: scroll.scrollTop,
        ratio: ratio,
        touch: touch,
      );
      _sliderActive = true;
      if (touch) {
        _scrollToTouch(event.localPosition.dy, slider, ratio);
      } else if (!onSlider) {
        final double center = slider.top + slider.height / 2;
        scroll.setScrollPosition(
          top: scroll.scrollTop + (event.localPosition.dy - center) * ratio,
        );
        // Subsequent drag deltas are measured from the adjusted position.
        _drag = (
          pointer: event.pointer,
          origin: event.position,
          scrollTop: scroll.scrollTop,
          ratio: ratio,
          touch: touch,
        );
      }
      setState(() {});
      return;
    }
    if (onSlider) {
      _drag = (
        pointer: event.pointer,
        origin: event.position,
        scrollTop: scroll.scrollTop,
        ratio: ratio,
        touch: touch,
      );
      _sliderActive = true;
      if (touch) {
        _scrollToTouch(event.localPosition.dy, slider, ratio);
      }
      setState(() {});
      return;
    }
    // In proportional mode the background reveals a line once on pointer
    // down; it does not start a thumb drag (`minimap.ts:1387-1397`).
    scroll.setScrollPosition(
      top: mapping.scrollTopToCenterViewLine(
        mapping.viewLineAtY(event.localPosition.dy),
        maxScrollTop: scroll.maxScrollTop,
      ),
    );
    if (!touch) setState(() {});
  }

  void _handlePointerMove(
    PointerMoveEvent event, {
    required double mapWidth,
    required Rect slider,
    required double ratio,
  }) {
    final drag = _drag;
    if (drag == null || drag.pointer != event.pointer) return;
    if ((event.buttons & kPrimaryButton) == 0) {
      _endDrag(event);
      return;
    }
    if (drag.touch) {
      if (ratio > 0) {
        _scrollToTouch(event.localPosition.dy, slider, ratio);
      }
      return;
    }
    final Offset delta = event.position - drag.origin;
    final double x = event.localPosition.dx;
    // Like upstream, Windows resets when the pointer strays more than 140px
    // from both the grab point and the map edges.
    final bool reset =
        defaultTargetPlatform == TargetPlatform.windows &&
        math.min(delta.dx.abs(), math.min(x.abs(), (x - mapWidth).abs())) > 140;
    widget.scroll.setScrollPosition(
      top: reset || delta.dy == 0
          ? drag.scrollTop
          : (drag.scrollTop + delta.dy * drag.ratio).roundToDouble(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final EditorMinimap(
      :width,
      :colors,
      :scroll,
      :document,
      :lineHeight,
      :metrics,
      :lineHeights,
      :viewZoneController,
      :viewModel,
      :sectionHeaders,
      :sectionHeaderFontSize,
      :sectionHeaderLetterSpacing,
      :tokensColorTracker,
      :tokenTheme,
      :tokenThemeProvider,
      :tokenThemeColorMap,
      :renderCharacters,
      :maxColumn,
      :scale,
      :tabSize,
      :themeColors,
      :size,
      :side,
      :showSlider,
      :autohide,
      :scrollBeyondLastLine,
      :foldedBackgroundMinimap,
      :foldedLinesRevision,
      :verticalScrollbarSize,
    ) = widget;
    final Widget body = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double height = constraints.maxHeight;
        // Upstream positions the minimap node at `minimapLeft`; the port's
        // widget aligns its strip to the left/right edge of the box the
        // parent gives it. A Row slot (the editor's use) is exactly one
        // minimap wide, so this is a no-op there.
        final double stripWidth =
            constraints.hasBoundedWidth && constraints.maxWidth < width
            ? constraints.maxWidth
            : width;
        final double boxWidth =
            constraints.hasBoundedWidth && constraints.maxWidth > stripWidth
            ? constraints.maxWidth
            : stripWidth;
        final double outerWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : width;
        // Upstream computes `_computeMinimapLayout` over the *editor's*
        // outer size (`editorOptions.ts:3017-3018`) and the node keeps
        // `layoutInfo.height` (`minimap.ts:131`), so those two fields come
        // from the host when it supplied them; a standalone mount falls back
        // to this widget's own box. The box itself (strip width/height,
        // painting, hit testing) is unchanged.
        final Size hostOuterSize = widget.editorOuterSize ?? Size.zero;
        final double editorOuterWidth = hostOuterSize.width > 0
            ? hostOuterSize.width
            : outerWidth;
        final double editorOuterHeight = hostOuterSize.height > 0
            ? hostOuterSize.height
            : height;
        final Widget strip = SizedBox(
          width: stripWidth,
          height: height.isFinite ? height : null,
          child: MouseRegion(
            onEnter: _handleMouseEnter,
            onExit: _handleMouseExit,
            child: ListenableBuilder(
              // Rebuild the painter on scroll / view-zone changes and on the
              // tracker's `onDidChange` (a colour-map change must repaint with
              // the rebuilt table). The model's tokenization part mirrors
              // upstream `Minimap.onTokensChanged` / `onTokensColorsChanged`
              // (`minimap.ts:1631-1641`): once a line's token store entry
              // becomes accurate (or a token change fires), the minimap
              // repaints so the line switches from the fallback bar to
              // token-coloured runs.
              listenable: Listenable.merge(<Listenable?>[
                scroll,
                viewZoneController,
                tokensColorTracker,
                viewModel?.model.tokenization,
              ]),
              builder: (BuildContext context, Widget? child) {
                final MinimapLayoutInfo layoutInfo = computeMinimapLayout(
                  size: size,
                  side: side,
                  outerWidth: editorOuterWidth,
                  outerHeight: editorOuterHeight,
                  lineHeight: metrics?.lineHeight ?? lineHeight,
                  viewLineCount:
                      viewModel?.viewLineCount ?? document.getLineCount(),
                  minimapWidth: width,
                  scale: scale,
                  renderCharacters: renderCharacters,
                  scrollBeyondLastLine: scrollBeyondLastLine,
                  paddingTop: metrics?.paddingTop ?? 0,
                  paddingBottom: metrics?.paddingBottom ?? 0,
                  // `editorOptions.ts:3042` (the option, not a literal 14).
                  verticalScrollbarWidth: verticalScrollbarSize,
                );
                final MinimapVerticalMapping mapping =
                    MinimapVerticalMapping.resolve(
                      lineHeight: lineHeight,
                      scrollTop: scroll.scrollTop,
                      viewportHeight: scroll.viewportHeight,
                      documentLineCount: document.getLineCount(),
                      metrics: metrics,
                      lineHeights: lineHeights,
                      viewZoneController: viewZoneController,
                      viewModel: viewModel,
                      fontScale: scale.toDouble(),
                      size: size,
                      renderCharacters: renderCharacters,
                      scrollBeyondLastLine: scrollBeyondLastLine,
                      paddingTop: metrics?.paddingTop ?? 0,
                      paddingBottom: metrics?.paddingBottom ?? 0,
                      outerHeight: editorOuterHeight,
                      side: side,
                      minimapWidth: width,
                      outerWidth: editorOuterWidth,
                      // Same option the `layoutInfo` above was computed
                      // with (`editorOptions.ts:3042`), so the fallback
                      // path can never disagree with it.
                      verticalScrollbarSize: verticalScrollbarSize,
                      layoutInfo: layoutInfo,
                    );
                final Size mapSize = Size(stripWidth, height);
                final MinimapSliderLayout sliderLayout = resolveMinimapSlider(
                  layoutInfo: layoutInfo,
                  mapping: mapping,
                  size: mapSize,
                  contentHeight: scroll.contentHeight,
                  viewportHeight: scroll.viewportHeight,
                  scrollTop: scroll.scrollTop,
                  maxScrollTop: scroll.maxScrollTop,
                  history: _windowHistory,
                );
                // Re-anchor the proportional window under this frame's
                // window anchor (`minimap.ts:449-495`): the hit-test
                // mapping the Listener below receives must be the very
                // window the painter draws (a no-op for `fill`/`fit`).
                // `windowTop` is the thumb except where upstream decouples
                // it from the window (`:443-446`, `:491-493`).
                final MinimapVerticalMapping windowMapping = mapping
                    .withSliderTop(sliderLayout.windowTop);
                return Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (PointerDownEvent event) => _handlePointerDown(
                    event,
                    height: height,
                    layoutInfo: layoutInfo,
                    mapping: windowMapping,
                    slider: sliderLayout.rect,
                    ratio: sliderLayout.editorPixelsPerPixel,
                  ),
                  onPointerMove: (PointerMoveEvent event) => _handlePointerMove(
                    event,
                    mapWidth: mapSize.width,
                    slider: sliderLayout.rect,
                    ratio: sliderLayout.editorPixelsPerPixel,
                  ),
                  onPointerUp: _endDrag,
                  onPointerCancel: _endDrag,
                  child: CustomPaint(
                    key: const ValueKey<String>('monaco-minimap'),
                    painter: MinimapPainter(
                      document: document,
                      colors: colors,
                      width: width,
                      height: height,
                      versionId: document.getVersionId(),
                      scrollTop: scroll.scrollTop,
                      maxScrollTop: scroll.maxScrollTop,
                      contentHeight: scroll.contentHeight,
                      viewportHeight: scroll.viewportHeight,
                      lineHeight: lineHeight,
                      metrics: metrics,
                      lineHeights: lineHeights,
                      viewZoneController: viewZoneController,
                      viewModel: viewModel,
                      sectionHeaders: sectionHeaders,
                      sectionHeaderFontSize: sectionHeaderFontSize,
                      sectionHeaderLetterSpacing: sectionHeaderLetterSpacing,
                      tokensColorTracker: tokensColorTracker,
                      tokenTheme: tokenTheme,
                      tokenThemeProvider: tokenThemeProvider,
                      tokenThemeColorMap: tokenThemeColorMap,
                      renderCharacters: renderCharacters,
                      maxColumn: maxColumn,
                      scale: scale,
                      tabSize: tabSize,
                      themeColors: themeColors,
                      size: size,
                      side: side,
                      showSlider: showSlider,
                      autohide: autohide,
                      scrollBeyondLastLine: scrollBeyondLastLine,
                      foldedBackgroundMinimap: foldedBackgroundMinimap,
                      foldedLinesRevision: foldedLinesRevision,
                      pointerOver: _pointerOver,
                      sliderActive: _sliderActive,
                      sliderScrolling: _sliderScrolling,
                      autohideScrollActive: _autohideScrollActive,
                      outerWidth: editorOuterWidth,
                      outerHeight: editorOuterHeight,
                      verticalScrollbarSize: verticalScrollbarSize,
                    ),
                  ),
                );
              },
            ),
          ),
        );
        Widget content = strip;
        final MinimapTokensColorTracker? tracker = tokensColorTracker;
        if (tracker == null) {
          if (colors.minimapBackground == null) {
            // Pre-tracker behaviour, unchanged.
            content = ColoredBox(color: colors.background, child: strip);
          } else {
            // A theme `minimap.background` override does not depend on a
            // tracker (upstream `_getMinimapBackground` always has one, the
            // port's tracker is optional): the theme colour wins.
            content = _minimapBackgroundBox(
              _minimapBackground(colors, null),
              strip,
            );
          }
        } else {
          // The tracker is a Listenable whose notification is upstream
          // `MinimapTokensColorTracker.onDidChange`: a colour-map change
          // rebuilds the background box and (through the inner
          // ListenableBuilder) the painter.
          content = ListenableBuilder(
            listenable: tracker,
            builder: (BuildContext context, Widget? child) =>
                _minimapBackgroundBox(
                  _minimapBackground(colors, tracker),
                  child!,
                ),
            child: strip,
          );
        }
        if (autohide != MinimapAutohide.none) {
          // `.minimap-autohide-mouseover` / `-scroll` set `opacity: 0` on the
          // minimap node (the upstream 0.5s transition is not animated here).
          content = Opacity(opacity: _isMinimapVisible ? 1 : 0, child: content);
        }
        return SizedBox(
          width: boxWidth,
          child: Align(
            alignment: side == MinimapSide.left
                ? Alignment.topLeft
                : Alignment.topRight,
            child: content,
          ),
        );
      },
    );
    return body;
  }

  /// Wraps [child] in the minimap's DOM-node background, matching upstream
  /// `_applyLayout` (`minimap.ts:1545-1550`): the node background is painted
  /// only when the resolved colour is **opaque**. A translucent
  /// `minimap.background` is a deliberate choice to see the editor code
  /// underneath, so only the painter's canvas fill (which supports alpha)
  /// paints it; the [ColoredBox] is omitted to avoid blending it twice.
  Widget _minimapBackgroundBox(Color background, Widget child) =>
      background.a == 1.0 ? ColoredBox(color: background, child: child) : child;
}

class MinimapPainter extends CustomPainter {
  MinimapPainter({
    required this.document,
    required this.colors,
    required this.width,
    required this.height,
    required this.versionId,
    required this.scrollTop,
    required this.maxScrollTop,
    required this.contentHeight,
    required this.viewportHeight,
    required this.lineHeight,
    this.metrics,
    this.lineHeights,
    this.viewZoneController,
    this.viewModel,
    this.sectionHeaders = const <SectionHeader>[],
    this.sectionHeaderFontSize = kMinimapSectionHeaderFontSize,
    this.sectionHeaderLetterSpacing = kMinimapSectionHeaderLetterSpacing,
    this.tokensColorTracker,
    RawTheme? tokenTheme,
    this.tokenThemeProvider,
    this.tokenThemeColorMap,
    this.renderCharacters = true,
    int maxColumn = kMinimapMaxColumn,
    int scale = kMinimapDefaultScale,
    int tabSize = kMinimapDefaultTabSize,
    Map<String, int>? themeColors,
    this.size = MinimapSize.proportional,
    this.side = MinimapSide.right,
    this.showSlider = MinimapShowSlider.mouseover,
    this.autohide = MinimapAutohide.none,
    this.scrollBeyondLastLine = true,
    this.foldedBackgroundMinimap,
    this.foldedLinesRevision = 0,
    this.pointerOver = false,
    this.sliderActive = false,
    this.sliderScrolling = false,
    this.autohideScrollActive = false,
    this.verticalScrollbarSize = 14,
    this.windowHistory,
    double? outerWidth,
    double? outerHeight,
  }) : tokenTheme = tokenTheme ?? MonacoThemes.currentTheme.tokenTheme,
       maxColumn = maxColumn.clamp(1, 10000),
       scale = scale.clamp(1, 3),
       tabSize = tabSize < 1 ? 1 : tabSize,
       outerWidth = outerWidth ?? width,
       outerHeight = outerHeight ?? 0,
       themeColors =
           themeColors ?? MonacoThemes.currentTheme.semiTheme.themeColors,
       foregroundAlpha = minimapForegroundAlphaFromThemeColors(
         themeColors ?? MonacoThemes.currentTheme.semiTheme.themeColors,
       ),
       lineHeightsRevision = lineHeights?.revision,
       zonesRevision = viewZoneController?.revision,
       tokensRevision = tokensColorTracker?.revision;

  final Document document;
  final EditorLayerColors colors;
  final double width;
  final double height;
  final int versionId;
  final double scrollTop;
  final double maxScrollTop;
  final double contentHeight;
  final double viewportHeight;
  final double lineHeight;
  final EditorLineMetrics? metrics;

  /// Optional custom row heights (WP3 P2). Supplying it (or
  /// [viewZoneController] / [viewModel]) switches the minimap to the dynamic
  /// content-space mapping described on [MinimapVerticalMapping].
  final LineHeightsManager? lineHeights;
  final ViewZoneController? viewZoneController;
  final ViewModel? viewModel;

  /// Revisions captured at construction so an in-place revision bump (same
  /// manager/controller identity) still repaints the minimap.
  final int? lineHeightsRevision;
  final int? zonesRevision;
  final List<SectionHeader> sectionHeaders;
  final double sectionHeaderFontSize;
  final double sectionHeaderLetterSpacing;

  /// Optional token-colour tracker (see [EditorMinimap.tokensColorTracker]).
  final MinimapTokensColorTracker? tokensColorTracker;

  /// The tracker's table revision captured at construction, so an in-place
  /// colour-map rebuild (`setColorMap` -> tracker `onDidChange`) repaints even
  /// when the painter's other inputs are unchanged.
  final int? tokensRevision;

  /// The resolved token theme (see [EditorMinimap.tokenTheme]); the current
  /// global theme's rules when the caller did not supply one.
  final RawTheme tokenTheme;

  /// An already-compiled token theme provider (see
  /// [EditorMinimap.tokenThemeProvider]); when non-null it takes precedence
  /// over [tokenTheme] for token scope matching.
  final IThemeProvider? tokenThemeProvider;

  /// The compiled theme's own colour table for the foreign-table fallback
  /// (see [EditorMinimap.tokenThemeColorMap]).
  final List<String?>? tokenThemeColorMap;

  /// `editor.minimap.renderCharacters` (see [EditorMinimap.renderCharacters]).
  final bool renderCharacters;

  /// `editor.minimap.maxColumn` clamped to upstream's 1..10000 validator.
  final int maxColumn;

  /// `editor.minimap.scale` clamped to upstream's 1..3 validator.
  final int scale;

  /// `editor.tabSize` (>= 1): tab expansion column width for glyph layout.
  final int tabSize;

  /// The theme colour table used to resolve `minimap.foregroundOpacity`.
  final Map<String, int> themeColors;

  /// `MinimapOptions.foregroundAlpha` (`minimap.ts:167-171`, `:155`): the
  /// theme's `minimap.foregroundOpacity` alpha (0..255), `255` when unset.
  /// Applies to glyph coverage blending (`renderChar`), the solid token runs
  /// and the `colors.foreground` fallback; decorations and selections do not
  /// use it upstream (`grep foregroundAlpha minimap.ts` matches only
  /// `_renderLines`/`_renderLine`).
  final int foregroundAlpha;

  /// `editor.minimap.size` (see [EditorMinimap.size]).
  final MinimapSize size;

  /// `editor.minimap.side` (see [EditorMinimap.side]).
  final MinimapSide side;

  /// `editor.minimap.showSlider` (see [EditorMinimap.showSlider]).
  final MinimapShowSlider showSlider;

  /// `editor.minimap.autohide` (see [EditorMinimap.autohide]).
  final MinimapAutohide autohide;

  /// `editor.scrollBeyondLastLine` (see [EditorMinimap.scrollBeyondLastLine]).
  final bool scrollBeyondLastLine;

  /// `foldedBackgroundMinimap` inline decoration colour (see
  /// [EditorMinimap.foldedBackgroundMinimap]); null paints nothing.
  final Color? foldedBackgroundMinimap;

  /// Fold-state revision (see [EditorMinimap.foldedLinesRevision]).
  final int foldedLinesRevision;

  /// Pointer is over the minimap (`.slider-mouseover:hover` and
  /// `.minimap-autohide-mouseover:hover`).
  final bool pointerOver;

  /// Slider is being dragged (`.minimap-slider.active`).
  final bool sliderActive;

  /// A scroll happened within the last 500ms (`.slider-scrolling`).
  final bool sliderScrolling;

  /// `autohide: scroll` is active (a scroll happened within the last 500ms and
  /// the pointer is not keeping it open).
  final bool autohideScrollActive;

  /// The editor's outer width (`EditorLayoutInfoComputerEnv.outerWidth`,
  /// `editorOptions.ts:3017`), used only to mirror upstream's `minimapLeft`
  /// (`outerWidth - minimapWidth - verticalScrollbarWidth`, `:2999`) in
  /// [layoutInfoFor]. The host passes it; a standalone painter defaults to
  /// [width] (its own box).
  final double outerWidth;

  /// The editor's outer height (`layoutInfo.height`, `minimap.ts:131` =
  /// `env.outerHeight`, `editorOptions.ts:3126`), used only for the
  /// height-dependent fields of [layoutInfoFor] (`minimapHeight`, the
  /// `fill`/`fit` line-height/scale/advance math). The host passes it so the
  /// Find view-zone band — which shifts the content below the bar while the
  /// strip stays at the editor's top (`view.ts:290`) — cannot make the
  /// painter's advance flip against the width the host allocated;
  /// `0` (a standalone painter) falls back to the box height.
  final double outerHeight;

  /// `editor.scrollbar.verticalScrollbarSize` — the `verticalScrollbarWidth`
  /// term of `minimapLeft = outerWidth - minimapWidth - verticalScrollbarWidth`
  /// (`editorOptions.ts:2999`, read from the option at `:3042`, default 14
  /// `:4317`). The host passes its effective option so [layoutInfoFor]
  /// agrees with `getLayoutInfo().minimap`; a standalone painter defaults to
  /// the upstream 14.
  final double verticalScrollbarSize;

  /// The shared `previousLayout` state of the proportional window
  /// (`minimap.ts:449-478`). The widget passes its own instance so the
  /// painter resolves the very slider the hit-test mapping was anchored
  /// with; `null` (a standalone painter) resolves the first frame with
  /// `previousLayout = null`, exactly upstream's first render.
  final MinimapWindowHistory? windowHistory;

  /// Whether the minimap is painted for the current autohide state: upstream
  /// applies `opacity: 0` to the whole minimap node for
  /// `.minimap-autohide-mouseover` (while not hovered) and
  /// `.minimap-autohide-scroll` (while not `.active`).
  bool get isMinimapVisible => switch (autohide) {
    MinimapAutohide.none => true,
    MinimapAutohide.mouseover => pointerOver,
    MinimapAutohide.scroll => autohideScrollActive,
  };

  /// Whether the slider is painted: `showSlider: always`, or — while the
  /// minimap itself is visible — the `mouseover` conditions: the pointer is
  /// over the minimap, the slider is `.active`, or a scroll happened within
  /// the last 500ms (`minimap.css:8-19,38-55`). Hiding only affects painting;
  /// the slider stays hit-testable (upstream only toggles opacity).
  bool get isSliderVisible =>
      isMinimapVisible &&
      (showSlider == MinimapShowSlider.always ||
          pointerOver ||
          sliderActive ||
          sliderScrolling);

  /// Resolves upstream's layout for a minimap box of [boxSize].
  ///
  /// [boxSize] is the box the widget actually got (the strip slot the Row
  /// reserved — with the Find view zone reserved the strip itself stays at
  /// the editor's top and full height, `view.ts:290`, so the two only
  /// differ on standalone mounts); the *editor's* outer size
  /// owns the upstream geometry fields: [outerWidth] →
  /// [MinimapLayoutInfo.minimapLeft] (`editorOptions.ts:2999`), [outerHeight]
  /// → [MinimapLayoutInfo.minimapHeight] and the `fill`/`fit` scale math
  /// (`minimap.ts:131` keeps the node at `layout.height` whatever view zones
  /// are reserved). Standalone painters fall back to [width] / [boxSize].
  MinimapLayoutInfo layoutInfoFor(Size boxSize) => computeMinimapLayout(
    size: size,
    side: side,
    outerWidth: outerWidth,
    outerHeight: outerHeight > 0 ? outerHeight : boxSize.height,
    lineHeight: metrics?.lineHeight ?? lineHeight,
    viewLineCount: viewModel?.viewLineCount ?? document.getLineCount(),
    minimapWidth: width,
    scale: scale,
    renderCharacters: renderCharacters,
    scrollBeyondLastLine: scrollBeyondLastLine,
    paddingTop: metrics?.paddingTop ?? 0,
    paddingBottom: metrics?.paddingBottom ?? 0,
    verticalScrollbarWidth: verticalScrollbarSize,
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (!isMinimapVisible) return;
    final MinimapLayoutInfo layoutInfo = layoutInfoFor(size);
    MinimapVerticalMapping mapping = MinimapVerticalMapping.resolve(
      lineHeight: lineHeight,
      scrollTop: scrollTop,
      viewportHeight: viewportHeight,
      documentLineCount: document.getLineCount(),
      metrics: metrics,
      lineHeights: lineHeights,
      viewZoneController: viewZoneController,
      viewModel: viewModel,
      fontScale: scale.toDouble(),
      size: this.size,
      renderCharacters: renderCharacters,
      scrollBeyondLastLine: scrollBeyondLastLine,
      paddingTop: metrics?.paddingTop ?? 0,
      paddingBottom: metrics?.paddingBottom ?? 0,
      outerHeight: outerHeight > 0 ? outerHeight : size.height,
      side: side,
      minimapWidth: width,
      // Same option `layoutInfoFor` computed `layoutInfo` with
      // (`editorOptions.ts:3042`), so the fallback path agrees.
      verticalScrollbarSize: verticalScrollbarSize,
      layoutInfo: layoutInfo,
    );
    final int lineCount = mapping.lineCount;
    if (lineCount <= 0 || size.height <= 0) return;

    final MinimapSliderLayout sliderLayout = resolveMinimapSlider(
      layoutInfo: layoutInfo,
      mapping: mapping,
      history: windowHistory,
      size: size,
      contentHeight: contentHeight,
      viewportHeight: viewportHeight,
      scrollTop: scrollTop,
      maxScrollTop: maxScrollTop,
    );
    // Re-anchor the proportional window under this frame's window anchor,
    // exactly like the widget's hit-test mapping (`MinimapLayout.create`,
    // `minimap.ts:449-495`): the painted rows and the hit inversion must
    // share one window, and that window is upstream's `startLineNumber` /
    // `topPaddingLineCount` even where the THUMB is not its y (`:443-446`,
    // `:491-493`). `fill`/`fit` are unaffected (`withSliderTop` is a no-op
    // there).
    mapping = mapping.withSliderTop(sliderLayout.windowTop);

    final MinimapTokensColorTracker? tracker = tokensColorTracker;
    final Color background = _minimapBackground(colors, tracker);
    if (tracker != null || colors.minimapBackground != null) {
      // Upstream fills the minimap canvas buffer with the resolved background
      // (`MinimapBuffers.getBuffer`/`_createBackgroundFillData`,
      // minimap.ts:605-646; `renderBackground`, :2189-2192), including a
      // translucent `minimap.background` when the theme sets one. The widget
      // paints an opaque background through ColoredBox as well; painting it
      // here keeps a standalone painter (and the section-header fill below) on
      // the same resolved colour. Without a tracker and without a theme
      // override the pre-existing painter does not fill the canvas (only the
      // glyphs / bars are painted over the widget's background).
      canvas.drawRect(Offset.zero & size, Paint()..color = background);
    }

    // `proportional`: one row is `baseCharHeight * scale` (2px text,
    // 3px blocks) and the window is an anchored slice of the document —
    // its top is `scrollTop - windowTop / scale`, i.e. upstream's
    // `startLineNumber` / `topPaddingLineCount` window
    // (`MinimapLayout.create`, `minimap.ts:449-495,278-280`). The thumb
    // covers the viewport's rows inside it except on the two branches
    // where upstream decouples them (`minimap.ts:443-446,491-493`).
    // `fill`/`fit`: the whole document is drawn statically at the layout's
    // resolved line height (`mapping.isContained`,
    // `MinimapVerticalMapping`).
    final ViewModel? vm = mapping.viewModel;
    final TextModel? model = vm?.model;
    // Per-token glyphs/runs need a colour tracker with a usable colour table
    // (`DefaultForeground` is id 1), a view model carrying the model's
    // tokenization, and a tokenizer support installed on that model. Without
    // all three the lines are painted in `colors.foreground` (glyphs when
    // `renderCharacters`, the foreground bar otherwise).
    final List<String?>? trackerColorMap = tracker?.colorMap;
    final bool canPaintTokenRuns =
        tracker != null &&
        model != null &&
        model.tokenization.tokenizationSupport != null &&
        trackerColorMap != null &&
        trackerColorMap.length > ColorId.defaultForeground;
    final MinimapTokenColorResolver? tokenColorResolver = canPaintTokenRuns
        ? MinimapTokenColorResolver.forTracker(
            tracker,
            tokenTheme: tokenTheme,
            tokenThemeProvider: tokenThemeProvider,
            themeColorMap: tokenThemeColorMap,
          )
        : null;
    // Upstream `minimap.ts:2178`: `useLighterFont = tokensColorTracker
    // .backgroundIsLight()` (`>= 0.5` default-background luminance); it picks
    // the heavier `charDataLight` glyph bitmap (`minimapCharRenderer.ts:22-24,
    // 50`). It is a `renderChar` input only: `blockRenderChar` has no
    // `useLighterFont` (`minimapCharRenderer.ts:83-92`), so the solid block
    // runs never read it.
    final bool useLighterFont = tracker != null && tracker.backgroundIsLight();
    if (renderCharacters) {
      // `editor.minimap.renderCharacters: true` — `RenderMinimap.Text`:
      // per-character glyph coverage from the ported upstream atlas.
      _paintCharacterLines(
        canvas,
        size: size,
        mapping: mapping,
        vm: vm,
        model: model,
        background: background,
        tracker: tracker,
        tokenColorResolver: tokenColorResolver,
        useLighterFont: useLighterFont,
      );
    } else {
      // `editor.minimap.renderCharacters: false` — the port's pre-existing
      // solid token runs / foreground bars (Blocks stand-in). Upstream paints
      // EVERY line of the window here: `renderLines` walks
      // `startLineNumber … endLineNumber` (`minimap.ts:2141-2143,2198-2220`)
      // and the `needed[]` array of `_renderUntouchedLines` (`:2238-2329`)
      // only skips re-rendering pixels the retained canvas buffer already
      // holds — a frame-reuse optimisation, never a content skip. The port's
      // immediate-mode painter has no retained buffer, so it walks the same
      // window directly (first line `viewLineAtY(0)` … the row that leaves
      // the canvas, upstream's `endLineNumber` at `:480`). The port-only
      // `step = ceil(lineCount / height)` sampling that used to run here
      // skipped lines upstream renders and left the rest of a large
      // document's window empty.
      final bool contained = mapping.isContained;
      // Upstream `_renderLine`'s blend base for every block cell, in EVERY
      // size mode — `renderLines` feeds `fill`/`fit` and `proportional`
      // through the same `_renderLine` (`minimap.ts:2200-2214`):
      // `renderBackground = background over DefaultBackground`
      // (`minimap.ts:2189-2194`) at `backgroundAlpha = background.a`
      // (`:2175,2203`), consumed by `blockRenderChar`
      // (`minimapCharRenderer.ts:93-117`).
      final Rgba8 renderBackground = _minimapRenderBackgroundRgb(
        background,
        tracker,
      );
      final int backgroundAlpha = _minimapRgba8(background).a;
      // `minimapCharRenderer.ts:93` — `charWidth = Constants.BASE_CHAR_WIDTH
      // * this.scale`, one logical pixel per column at scale 1
      // (`minimapCharSheet.ts:16`). `fill`/`fit` uses the same formula with
      // the contained branch's `minimapScale` (`editorOptions.ts:2915-2963`).
      final double cellWidth = kMinimapBaseCharWidth * mapping.fontScale;
      final Paint linePaint = Paint()
        ..color = Color(
          minimapBlockPixel(
            background: renderBackground,
            tokenColor: _minimapRgba8(colors.foreground),
            foregroundAlpha: foregroundAlpha,
            backgroundAlpha: backgroundAlpha,
          ).argb,
        );
      void paintBlocksLine(int line, {double? lineY, double? lineRowHeight}) {
        final ViewLine? viewLine = vm?.getLine(line);
        final String content = viewLine != null
            ? viewLine.content
            : document.getLineContent(line);
        if (content.trim().isEmpty) return;
        // In dynamic mode the bar rises and falls with the row's real height
        // (custom line height) and the row's offset includes any zones above
        // it. `fill`/`fit` map each view line to its static row.
        final double y = lineY ?? mapping.yForViewLine(line);
        final double rowHeight =
            lineRowHeight ?? mapping.rowHeightForViewLine(line);
        if (y + rowHeight < 0) return;
        if (y > size.height) return;
        // Upstream's block glyph box inside this row
        // (`minimap.ts:2184-2186` + `minimapCharRenderer.ts:83-95`).
        final ({double top, double height}) bar = _blocksBarBox(
          force1pxHeight: layoutInfo.minimapLineHeight == 1,
          y: y,
          rowHeight: rowHeight,
          fontScale: mapping.fontScale,
        );
        final MinimapTokenColorResolver? resolver = tokenColorResolver;
        if (resolver != null && viewLine != null && model != null) {
          // `model.tokenization.getLineTokens` is the port counterpart of
          // `ViewLineData.tokens` (`viewModelLines.ts:1243-1255`). Paint must
          // be a pure store read like upstream's (its tokenizer runs in the
          // background): the port's eager `getLineTokens` would synchronously
          // tokenize the invalid suffix up to the last sampled line and mutate
          // the token store during build, so the minimap uses the pure read
          // half (`getLineTokensWithoutTokenizing`) and only paints tokens for
          // lines whose token store entry is accurate
          // (`hasAccurateTokensForLine`). Lines that are not tokenized yet keep
          // the fallback foreground bar.
          final int modelLine = viewLine.modelLineNumber;
          if (model.tokenization.hasAccurateTokensForLine(modelLine)) {
            final List<TokenizedToken> tokens = model.tokenization
                .getLineTokensWithoutTokenizing(modelLine)
                .tokens;
            if (tokens.isNotEmpty) {
              _paintTokenRuns(
                canvas,
                size: size,
                content: content,
                viewLine: viewLine,
                tokens: tokens,
                y: bar.top,
                runHeight: bar.height,
                resolver: resolver,
                tracker: tracker!,
                foregroundAlpha: foregroundAlpha,
                renderBackground: renderBackground,
                backgroundAlpha: backgroundAlpha,
                cellWidth: cellWidth,
              );
              return;
            }
          }
        }
        // Fallback: the pre-existing foreground bar (port-only: upstream
        // always has at least one token, so it always walks `blockRenderChar`).
        final double lineWidth = math.min(
          size.width,
          content.length * cellWidth,
        );
        canvas.drawRect(
          Rect.fromLTWH(
            kMinimapSectionHeaderGutterWidth,
            bar.top,
            lineWidth,
            bar.height,
          ),
          linePaint,
        );
      }

      if (contained && mapping.isSampling) {
        final int rows = layoutInfo.samplingLineCount;
        for (int row = 1; row <= rows; row++) {
          paintBlocksLine(
            mapping.sampledViewLineForRow(row),
            lineY: mapping.yForContainedRow(row),
            lineRowHeight: layoutInfo.minimapLineHeight,
          );
        }
      } else {
        final int firstLine = contained ? 1 : mapping.viewLineAtY(0);
        for (int line = firstLine; line <= lineCount; line++) {
          // Window end: the row that starts below the canvas is upstream's
          // `endLineNumber + 1` (`minimap.ts:480`). `fill`/`fit` keep the
          // literal `1 … lineCount` walk — byte-identical to before.
          if (!contained && mapping.yForViewLine(line) > size.height) break;
          paintBlocksLine(line);
        }
      }
    }

    // Upstream `renderDecorations` runs after `renderLines` and before section
    // headers: the `foldedBackgroundMinimap` inline decoration overlay.
    _paintFoldedBackgroundMinimap(canvas, size: size, mapping: mapping);

    _paintSectionHeaders(canvas, size, mapping, background);

    // Resolved once above (before the lines were painted) so the window and
    // the thumb cannot drift apart within one frame.
    final Rect slider = sliderLayout.rect;
    if (!slider.isEmpty && isSliderVisible) {
      final Paint sliderPaint = Paint()
        ..color =
            colors.minimapSlider ?? colors.foreground.withValues(alpha: 0.10);
      canvas.drawRect(slider, sliderPaint);
    }
  }

  /// Upstream's block-glyph box for one row of the solid BLOCKS stand-in.
  ///
  /// `minimap.ts:2184-2186` sizes the renderer with
  /// `baseCharHeight = (Text ? 2 : 3)` → `renderMinimapLineHeight =
  /// baseCharHeight * fontScale` and centres with `innerLinePadding =
  /// floor((minimapLineHeight - renderMinimapLineHeight) / 2)`;
  /// `blockRenderChar` then paints `Constants.BASE_CHAR_HEIGHT * scale`
  /// (`minimapCharSheet.ts:15`) = [kMinimapLineHeight] `* fontScale` px
  /// tall (`minimapCharRenderer.ts:86-91`). So a proportional BLOCKS row is
  /// 3px at scale 1 with a 2px block at its top and a 1px gap below.
  ///
  /// wave189: `fill`/`fit` takes the SAME box — `renderLines` feeds both
  /// size modes through one `_renderLine` (`minimap.ts:2200-2214`), so the
  /// contained `rowHeight * 0.55` stand-in is gone too. Rows taller than
  /// `renderMinimapLineHeight` (contained `fill` rows, and the port's custom
  /// line heights, which upstream's fixed-pitch minimap has no counterpart
  /// for) centre the block exactly like upstream centres a glyph in a
  /// taller row; [force1pxHeight] is upstream's
  /// `force1pxHeight = (minimapLineHeight === 1)` (`minimap.ts:2185`),
  /// which `blockRenderChar` turns into `renderHeight = 1`
  /// (`minimapCharRenderer.ts:95`) — the contained sampling rows and the
  /// `fit`-becomes-`fill` 1px rows.
  ({double top, double height}) _blocksBarBox({
    required bool force1pxHeight,
    required double y,
    required double rowHeight,
    required double fontScale,
  }) {
    final double renderLineHeight = minimapBaseCharHeight(false) * fontScale;
    final double innerLinePadding = rowHeight > renderLineHeight
        ? ((rowHeight - renderLineHeight) / 2).floorToDouble()
        : 0;
    return (
      top: y + innerLinePadding,
      height: force1pxHeight ? 1 : kMinimapLineHeight * fontScale,
    );
  }

  /// `InnerMinimap._renderLine` in `RenderMinimap.Blocks` mode
  /// (`browser/viewParts/minimap/minimap.ts:2332-2395`), used when
  /// [renderCharacters] is false.
  ///
  /// For every token of the view line, colour = `tracker.getColor(
  /// resolver.colorIdForToken(token))` and the token's non-whitespace cells are
  /// painted as one run. Upstream renders each cell with
  /// `blockRenderChar`:
  ///   * spaces and tabs are skipped (`minimap.ts:2362-2369`);
  ///   * the line stops at the minimap edge (`dx > maxDx` -> `return`);
  ///   * the cell is `Constants.BASE_CHAR_WIDTH * scale` wide
  ///     (`minimapCharSheet.ts:16`, `minimapCharRenderer.ts:83`) —
  ///     [cellWidth];
  ///   * its colour is `background + (tokenColor - background) * 0.5 *
  ///     (foregroundAlpha / 255)` at `max(foregroundAlpha,
  ///     backgroundAlpha)` (`minimapCharRenderer.ts:103,115`) —
  ///     [minimapBlockPixel] with [renderBackground] / [backgroundAlpha];
  ///     `useLighterFont` and the token's own alpha do NOT apply (the
  ///     blocks renderer reads `color.r/g/b` only, `:103-117`).
  ///
  /// The port still draws one run per token instead of one cell per
  /// character (no glyph atlas on this path), but since wave188/wave189 the
  /// colour, the cell width, the x-inset and the box are upstream's on BOTH
  /// strips: `dx` starts at `MINIMAP_GUTTER_WIDTH` (`minimap.ts:2353`), the
  /// colour is [minimapBlockPixel] and the box comes from [_blocksBarBox].
  /// Before wave189 `fill`/`fit` still drew the wave146 run stand-in
  /// (`kMinimapRunOpacity` alpha over `kMinimapCharWidth` cells at a 2px
  /// inset) — both constants are gone with it.
  void _paintTokenRuns(
    Canvas canvas, {
    required Size size,
    required String content,
    required ViewLine viewLine,
    required List<TokenizedToken> tokens,
    required double y,
    required double runHeight,
    required MinimapTokenColorResolver resolver,
    required MinimapTokensColorTracker tracker,
    required int foregroundAlpha,
    required Rgba8 renderBackground,
    required int backgroundAlpha,
    required double cellWidth,
  }) {
    // Tokens are offsets in the model line; the view line shows the slice of
    // model columns `startColumn..endColumn` (the whole line unless wrapped).
    final int sliceStart = math.max(0, viewLine.startColumn - 1);
    final int sliceEnd = sliceStart + content.length;
    for (final TokenizedToken token in tokens) {
      final int start = math.max(token.startIndex, sliceStart);
      final int end = math.min(token.endIndex, sliceEnd);
      if (end <= start) continue;
      int localStart = start - sliceStart;
      int localEnd = end - sliceStart;
      // Invisible cells (spaces/tabs): upstream only advances `dx`.
      while (localStart < localEnd &&
          _isMinimapBlank(content.codeUnitAt(localStart))) {
        localStart++;
      }
      while (localEnd > localStart &&
          _isMinimapBlank(content.codeUnitAt(localEnd - 1))) {
        localEnd--;
      }
      if (localEnd <= localStart) continue;
      final Rgba8 color = tracker.getColor(resolver.colorIdForToken(token));
      // `let dx = MINIMAP_GUTTER_WIDTH` (`minimap.ts:2353`) — upstream never
      // skips a cell for a transparent token colour either: `blockRenderChar`
      // reads `color.r/g/b` only (`minimapCharRenderer.ts:105-111`).
      final double x =
          kMinimapSectionHeaderGutterWidth + localStart * cellWidth;
      if (x >= size.width) return;
      final double runWidth = math.min(
        size.width - x,
        (localEnd - localStart) * cellWidth,
      );
      if (runWidth <= 0) continue;
      final Color paintColor = Color(
        minimapBlockPixel(
          background: renderBackground,
          tokenColor: color,
          foregroundAlpha: foregroundAlpha,
          backgroundAlpha: backgroundAlpha,
        ).argb,
      );
      canvas.drawRect(
        Rect.fromLTWH(x, y, runWidth, runHeight),
        Paint()..color = paintColor,
      );
    }
  }

  static bool _isMinimapBlank(int charCode) =>
      charCode == 0x20 /* space */ || charCode == 0x09 /* tab */;

  /// `InnerMinimap._renderLines` for `editor.minimap.renderCharacters: true`
  /// (`minimap.ts:2176-2214`): walks every view line in the visible window and
  /// paints its characters with the ported [MinimapCharRenderer] atlas.
  ///
  /// Unlike the solid-run map this does not sample/skip lines: upstream renders
  /// every line whose row intersects the minimap canvas, with
  /// `renderBackground = background over DefaultBackground` and
  /// `backgroundAlpha = background.a` (`minimap.ts:2187-2193`).
  void _paintCharacterLines(
    Canvas canvas, {
    required Size size,
    required MinimapVerticalMapping mapping,
    required ViewModel? vm,
    required TextModel? model,
    required Color background,
    required MinimapTokensColorTracker? tracker,
    required MinimapTokenColorResolver? tokenColorResolver,
    required bool useLighterFont,
  }) {
    final int backgroundAlpha = _minimapRgba8(background).a;
    final Rgba8 renderBackground = _minimapRenderBackgroundRgb(
      background,
      tracker,
    );
    final Rgba8 fallbackColor = _minimapRgba8(colors.foreground);
    final int lineCount = mapping.lineCount;
    final bool contained = mapping.isContained;
    final MinimapLayoutInfo layoutInfo = mapping.layoutInfo;
    // Upstream `_renderLines`: `fontScale` (the layout's `minimapScale`) sizes
    // the glyph cell; `minimapCharWidth = fontScale / widthMultiplier` is the
    // logical advance, matching the horizontally stretched canvas buffer
    // (`minimap.ts:145-146`, `editorOptions.ts:2962-2966`).
    final double glyphScale = mapping.fontScale;
    final double horizontalScale = layoutInfo.minimapWidthMultiplier > 0
        ? 1 / layoutInfo.minimapWidthMultiplier
        : 1;

    void paintCharacterLine(int line, {double? lineY, double? lineRowHeight}) {
      final ViewLine? viewLine = vm?.getLine(line);
      final String content = viewLine != null
          ? viewLine.content
          : document.getLineContent(line);
      if (content.trim().isEmpty) return;
      final double y = lineY ?? mapping.yForViewLine(line);
      final double rowHeight =
          lineRowHeight ?? mapping.rowHeightForViewLine(line);
      if (y + rowHeight < 0) return;
      if (y > size.height) return;
      List<TokenizedToken>? tokens;
      if (tokenColorResolver != null && viewLine != null && model != null) {
        final int modelLine = viewLine.modelLineNumber;
        if (model.tokenization.hasAccurateTokensForLine(modelLine)) {
          final List<TokenizedToken> lineTokens = model.tokenization
              .getLineTokensWithoutTokenizing(modelLine)
              .tokens;
          if (lineTokens.isNotEmpty) tokens = lineTokens;
        }
      }
      _paintGlyphLine(
        canvas,
        size: size,
        content: content,
        viewLine: viewLine,
        tokens: tokens,
        y: y,
        rowHeight: rowHeight,
        resolver: tokenColorResolver,
        tracker: tracker,
        useLighterFont: useLighterFont,
        renderBackground: renderBackground,
        fallbackColor: fallbackColor,
        backgroundAlpha: backgroundAlpha,
        glyphScale: glyphScale,
        horizontalScale: horizontalScale,
      );
    }

    if (contained && mapping.isSampling) {
      // `fill`/`fit` sampling: row r draws `MinimapSamplingState.minimapLines
      // [r - 1]` at 1px rows (`minimap.ts:747-760,1151-1158`).
      final int rows = layoutInfo.samplingLineCount;
      for (int row = 1; row <= rows; row++) {
        paintCharacterLine(
          mapping.sampledViewLineForRow(row),
          lineY: mapping.yForContainedRow(row),
          lineRowHeight: layoutInfo.minimapLineHeight,
        );
      }
      return;
    }
    final int firstLine = contained ? 1 : mapping.viewLineAtY(0);
    for (int line = firstLine; line <= lineCount; line++) {
      paintCharacterLine(line);
    }
  }

  /// Upstream `InnerMinimap._renderLines`'s `renderBackground`
  /// (`minimap.ts:2187-2193`): the resolved minimap background composited
  /// over the tracker's `DefaultBackground` by its own alpha, rounded per
  /// channel. When the tracker has no `DefaultBackground` (port-only: no
  /// tracker or an empty table) the fallback is `colors.background`.
  Rgba8 _minimapRenderBackgroundRgb(
    Color background,
    MinimapTokensColorTracker? tracker,
  ) {
    Rgba8 defaultBackground = tracker != null
        ? tracker.getColor(ColorId.defaultBackground)
        : Rgba8.empty;
    if (defaultBackground.isEmpty) {
      defaultBackground = _minimapRgba8(colors.background);
    }
    final Rgba8 bg = _minimapRgba8(background);
    final double backgroundA = bg.a / 255;
    int channel(int c, int d) =>
        ((c - d) * backgroundA + d).round().clamp(0, 255);
    return Rgba8(
      channel(bg.r, defaultBackground.r),
      channel(bg.g, defaultBackground.g),
      channel(bg.b, defaultBackground.b),
      255,
    );
  }

  /// Upstream `InnerMinimap._renderLine` for `RenderMinimap.Text`
  /// (`minimap.ts:2331-2395`).
  ///
  /// Mirrors the upstream loop literally:
  ///   * `dx` starts at `MINIMAP_GUTTER_WIDTH` (8) and stops at
  ///     `maxDx = target.width - charWidth` (`dx > maxDx` -> return);
  ///   * `target.width` is capped by `maxColumn * charWidth + gutter`, matching
  ///     upstream's `minimapMaxWidth = maxColumn * minimapCharWidth` layout;
  ///   * tabs advance `tabSize - (charIndex + tabsCharDelta) % tabSize`
  ///     columns, spaces advance one column, neither draws (`:2362-2369`);
  ///   * every other character draws one glyph in the token's colour, or two
  ///     for a full-width character (`:2371-2390`);
  ///   * each glyph is vertically centred when the row is taller than the
  ///     character cell (`innerLinePadding`, `:2185-2186`); a 1px row forces a
  ///     1px glyph height (`force1pxHeight = minimapLineHeight === 1`);
  ///   * token colours come from `tracker.getColor(resolver.colorIdForToken
  ///     (token))` (see `minimap_token_colors.dart`) and characters outside
  ///     accurate tokens use `colors.foreground`;
  ///   * `useLighterFont` picks `charDataLight`; `foregroundAlpha` scales the
  ///     coverage blend (`minimapCharRenderer.ts:50,68-100`).
  void _paintGlyphLine(
    Canvas canvas, {
    required Size size,
    required String content,
    required ViewLine? viewLine,
    required List<TokenizedToken>? tokens,
    required double y,
    required double rowHeight,
    required MinimapTokenColorResolver? resolver,
    required MinimapTokensColorTracker? tracker,
    required bool useLighterFont,
    required Rgba8 renderBackground,
    required Rgba8 fallbackColor,
    required int backgroundAlpha,
    required double glyphScale,
    double horizontalScale = 1,
  }) {
    final MinimapCharRenderer renderer = MinimapCharRenderer.forScale(
      glyphScale.round(),
    );
    // The glyph cell advances by `fontScale / widthMultiplier` logical pixels;
    // `widthMultiplier` is 1 except when `fill` raised the render scale
    // (`editorOptions.ts:2962-2966`).
    final double charWidth = renderer.charWidth.toDouble() * horizontalScale;
    final double cellHeight = renderer.charHeight.toDouble();
    final double maxDx =
        math.min(
          size.width,
          maxColumn * charWidth + kMinimapSectionHeaderGutterWidth,
        ) -
        charWidth;
    // Upstream `minimap.ts:2185-2186`: `force1pxHeight = minimapLineHeight
    // === 1`; a taller row centres its glyph cell (`innerLinePadding`).
    final bool force1pxHeight = rowHeight == 1;
    final double innerLinePadding = rowHeight > cellHeight
        ? ((rowHeight - cellHeight) / 2).floorToDouble()
        : 0;
    final double dy = y + innerLinePadding;
    // Tokens are offsets in the model line; the view line shows the slice of
    // model columns `startColumn..endColumn` (the whole line unless wrapped).
    final int sliceStart = viewLine == null
        ? 0
        : math.max(0, viewLine.startColumn - 1);
    final int sliceEnd = sliceStart + content.length;
    final List<({int start, int end, Rgba8 color})> spans =
        <({int start, int end, Rgba8 color})>[];
    if (tokens != null && resolver != null && tracker != null) {
      for (final TokenizedToken token in tokens) {
        final int start = math.max(token.startIndex, sliceStart) - sliceStart;
        final int end = math.min(token.endIndex, sliceEnd) - sliceStart;
        if (end <= start) continue;
        spans.add((
          start: start,
          end: end,
          color: tracker.getColor(resolver.colorIdForToken(token)),
        ));
      }
    }
    double dx = kMinimapSectionHeaderGutterWidth.toDouble();
    int tabsCharDelta = 0;
    int spanIndex = 0;
    for (int charIndex = 0; charIndex < content.length; charIndex++) {
      if (dx > maxDx) return; // hit edge of minimap
      final int charCode = content.codeUnitAt(charIndex);
      if (charCode == 0x09 /* Tab */ ) {
        final int insertSpacesCount =
            tabSize - (charIndex + tabsCharDelta) % tabSize;
        tabsCharDelta += insertSpacesCount - 1;
        // No need to render anything since tab is invisible.
        dx += insertSpacesCount * charWidth;
      } else if (charCode == 0x20 /* Space */ ) {
        // No need to render anything since space is invisible.
        dx += charWidth;
      } else {
        while (spanIndex + 1 < spans.length &&
            charIndex >= spans[spanIndex].end) {
          spanIndex++;
        }
        final Rgba8 tokenColor =
            spanIndex < spans.length &&
                charIndex >= spans[spanIndex].start &&
                charIndex < spans[spanIndex].end
            ? spans[spanIndex].color
            : fallbackColor;
        // Render twice for a full width character (`minimap.ts:2374-2376`).
        final int count = minimapIsFullWidthCharacter(charCode) ? 2 : 1;
        for (int i = 0; i < count; i++) {
          _paintGlyph(
            canvas,
            renderer: renderer,
            dx: dx,
            dy: dy,
            charCode: charCode,
            tokenColor: tokenColor,
            background: renderBackground,
            backgroundAlpha: backgroundAlpha,
            size: size,
            useLighterFont: useLighterFont,
            force1pxHeight: force1pxHeight,
            horizontalScale: horizontalScale,
          );
          dx += charWidth;
          if (dx > maxDx) return; // hit edge of minimap
        }
      }
    }
  }

  /// Port of `MinimapCharRenderer.renderChar` (`minimapCharRenderer.ts:35-101`):
  /// paints the glyph's coverage bitmap as 1×1 logical-pixel rects whose
  /// colours are the upstream blended output pixels ([minimapGlyphPixel]).
  ///
  /// Upstream writes the blended RGBA into the minimap `ImageData`; Flutter
  /// draws each output pixel as an opaque `Rect` of the same colour. The outer
  /// `dx + charWidth > target.width || dy + renderHeight > target.height` guard
  /// mirrors upstream's "bad render request outside image data" early return
  /// (`minimapCharRenderer.ts:55-58`).
  void _paintGlyph(
    Canvas canvas, {
    required MinimapCharRenderer renderer,
    required double dx,
    required double dy,
    required int charCode,
    required Rgba8 tokenColor,
    required Rgba8 background,
    required int backgroundAlpha,
    required Size size,
    required bool useLighterFont,
    required bool force1pxHeight,
    double horizontalScale = 1,
  }) {
    final double pixelWidth = horizontalScale > 0 ? horizontalScale : 1;
    final double charWidth = renderer.charWidth.toDouble() * pixelWidth;
    final double renderHeight = force1pxHeight
        ? 1.0
        : renderer.charHeight.toDouble();
    if (dx + charWidth > size.width || dy + renderHeight > size.height) {
      return;
    }
    final int rows = renderHeight.toInt();
    for (int y = 0; y < rows; y++) {
      final double pixelY = dy + y;
      if (pixelY < 0 || pixelY >= size.height) continue;
      for (int x = 0; x < renderer.charWidth; x++) {
        final int coverage = renderer.coverageAt(
          charCode,
          x,
          y,
          useLighterFont: useLighterFont,
        );
        if (coverage == 0) continue;
        final double pixelX = dx + x * pixelWidth;
        if (pixelX < 0 || pixelX >= size.width) continue;
        final Rgba8 pixel = minimapGlyphPixel(
          background: background,
          tokenColor: tokenColor,
          coverage: coverage,
          foregroundAlpha: foregroundAlpha,
          backgroundAlpha: backgroundAlpha,
        );
        canvas.drawRect(
          Rect.fromLTWH(pixelX, pixelY, pixelWidth, 1),
          Paint()..color = Color(pixel.argb),
        );
      }
    }
  }

  /// Upstream `minimap.ts:1787-1834` `_renderDecorationsLineHighlights` for
  /// `FoldingDecorationProvider`'s `foldedBackgroundMinimap`
  /// (`foldingDecorations.ts:26,44-47,64-67,82-85`): each inline minimap
  /// decoration fills its whole minimap line range from `MINIMAP_GUTTER_WIDTH`
  /// to the right edge with `decorationColor.transparent(0.5)` (alpha
  /// halved). Only collapsed, non-hidden fold ranges whose highlighted
  /// variant is selected (`editor.foldingHighlight`) carry that decoration;
  /// the host encodes those conditions by supplying (or not) a non-null
  /// [foldedBackgroundMinimap].
  ///
  /// Collapsed heads are the `ViewLine.isCollapsedFoldStart` rows of the
  /// [ViewModel]; hidden nested ranges have no view line (and upstream's
  /// hidden-range decoration has no `minimap` option). A wrapped head
  /// highlights all its rows, matching the whole-line decoration's view range.
  void _paintFoldedBackgroundMinimap(
    Canvas canvas, {
    required Size size,
    required MinimapVerticalMapping mapping,
  }) {
    final Color? color = foldedBackgroundMinimap;
    if (color == null || color.a <= 0) return;
    final ViewModel? vm = mapping.viewModel;
    if (vm == null) return;
    final double left = math.min(
      kMinimapSectionHeaderGutterWidth,
      size.width,
    );
    final double width = size.width - left;
    if (width <= 0) return;
    final Paint paint = Paint()
      ..color = color.withValues(alpha: color.a * 0.5);
    final int lineCount = mapping.lineCount;
    for (final FoldingRegion region in vm.collapsedRegions) {
      final int head = vm.modelToViewLine(region.startLine);
      if (head < 1 || head > lineCount) continue;
      // A collapsed range hidden inside another collapsed range maps to the
      // outer head row with `modelToViewLine`; it has no decoration of its own
      // upstream (the hidden-range options carry no `minimap` option).
      if (vm.getLine(head).modelLineNumber != region.startLine) continue;
      int lastRow = head;
      while (lastRow < lineCount && vm.getLine(lastRow).continuesWrappedLine) {
        lastRow++;
      }
      for (int row = head; row <= lastRow; row++) {
        final double top = mapping.yForViewLine(row);
        final double height = mapping.rowHeightForViewLine(row);
        if (top + height <= 0 || top >= size.height) continue;
        canvas.drawRect(Rect.fromLTWH(left, top, width, height), paint);
      }
    }
  }

  /// 1:1-ish: `_renderSectionHeaders` + `_renderSectionLabel`.
  ///
  /// Labels are drawn over the minimap lines with a translucent background fill
  /// (`sectionHeaderFontSize * 1.5` tall), a 0.4px underline when the header has
  /// a separator, and middle-ellipsised text fitted to the label area.
  void _paintSectionHeaders(
    Canvas canvas,
    Size size,
    MinimapVerticalMapping mapping,
    Color background,
  ) {
    if (sectionHeaders.isEmpty || sectionHeaderFontSize <= 0) return;
    final List<MinimapSectionHeaderLayout> layouts =
        layoutMinimapSectionHeaders(
          sectionHeaders,
          scrollTop: scrollTop,
          lineHeight: lineHeight,
          height: size.height,
          fontSize: sectionHeaderFontSize,
          mapping: mapping,
        );
    if (layouts.isEmpty) return;
    final double fillHeight =
        sectionHeaderFontSize * kMinimapSectionHeaderFillFactor;
    final double labelX = math.min(
      kMinimapSectionHeaderGutterWidth,
      size.width,
    );
    final double labelMaxWidth = math.max(0, size.width - labelX);
    final TextStyle textStyle = TextStyle(
      fontSize: sectionHeaderFontSize,
      fontWeight: FontWeight.w500,
      letterSpacing: sectionHeaderLetterSpacing,
      color: colors.foreground,
    );
    final Paint backgroundPaint = Paint()
      // Upstream `rgb(backgroundColor.r g b / .7)` (minimap.ts:2011-2012).
      ..color = background.withValues(alpha: 0.7);
    final Paint separatorPaint = Paint()
      ..color = colors.foreground
      ..strokeWidth = 0.4;

    double measure(String text) {
      if (text.isEmpty) return 0;
      final TextPainter painter = TextPainter(
        text: TextSpan(text: text, style: textStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final double width = painter.width;
      painter.dispose();
      return width;
    }

    for (final MinimapSectionHeaderLayout layout in layouts) {
      final String fitted = fitMinimapSectionHeaderText(
        layout.header.text,
        maxWidth: labelMaxWidth,
        measureWidth: measure,
      );
      if (fitted.isNotEmpty) {
        canvas.drawRect(
          Rect.fromLTWH(0, layout.backgroundFillY, size.width, fillHeight),
          backgroundPaint,
        );
        final TextPainter painter = TextPainter(
          text: TextSpan(text: fitted, style: textStyle),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final double textY =
            layout.backgroundFillY + (fillHeight - painter.height) / 2;
        painter.paint(canvas, Offset(labelX, textY));
        painter.dispose();
      }
      if (layout.hasSeparatorLine) {
        final double separatorY = layout.backgroundFillY + 2;
        canvas.drawLine(
          Offset(0, separatorY),
          Offset(size.width, separatorY),
          separatorPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(MinimapPainter oldDelegate) =>
      oldDelegate.document != document ||
      oldDelegate.versionId != versionId ||
      oldDelegate.scrollTop != scrollTop ||
      oldDelegate.maxScrollTop != maxScrollTop ||
      oldDelegate.contentHeight != contentHeight ||
      oldDelegate.viewportHeight != viewportHeight ||
      oldDelegate.colors.foreground != colors.foreground ||
      oldDelegate.colors.minimapSlider != colors.minimapSlider ||
      oldDelegate.height != height ||
      oldDelegate.lineHeight != lineHeight ||
      oldDelegate.metrics?.lineHeight != metrics?.lineHeight ||
      oldDelegate.metrics?.paddingTop != metrics?.paddingTop ||
      oldDelegate.metrics?.paddingBottom != metrics?.paddingBottom ||
      oldDelegate.lineHeights != lineHeights ||
      oldDelegate.lineHeightsRevision != lineHeightsRevision ||
      oldDelegate.viewZoneController != viewZoneController ||
      oldDelegate.zonesRevision != zonesRevision ||
      oldDelegate.tokensColorTracker != tokensColorTracker ||
      oldDelegate.tokensRevision != tokensRevision ||
      !identical(oldDelegate.tokenTheme, tokenTheme) ||
      oldDelegate.tokenThemeProvider != tokenThemeProvider ||
      !identical(oldDelegate.tokenThemeColorMap, tokenThemeColorMap) ||
      oldDelegate.colors.minimapBackground != colors.minimapBackground ||
      !identical(oldDelegate.viewModel, viewModel) ||
      !listEquals(oldDelegate.sectionHeaders, sectionHeaders) ||
      oldDelegate.sectionHeaderFontSize != sectionHeaderFontSize ||
      oldDelegate.sectionHeaderLetterSpacing != sectionHeaderLetterSpacing ||
      oldDelegate.renderCharacters != renderCharacters ||
      oldDelegate.maxColumn != maxColumn ||
      oldDelegate.scale != scale ||
      oldDelegate.tabSize != tabSize ||
      oldDelegate.foregroundAlpha != foregroundAlpha ||
      oldDelegate.size != size ||
      oldDelegate.side != side ||
      oldDelegate.showSlider != showSlider ||
      oldDelegate.autohide != autohide ||
      oldDelegate.scrollBeyondLastLine != scrollBeyondLastLine ||
      oldDelegate.foldedBackgroundMinimap != foldedBackgroundMinimap ||
      oldDelegate.foldedLinesRevision != foldedLinesRevision ||
      oldDelegate.pointerOver != pointerOver ||
      oldDelegate.sliderActive != sliderActive ||
      oldDelegate.sliderScrolling != sliderScrolling ||
      oldDelegate.autohideScrollActive != autohideScrollActive ||
      oldDelegate.outerWidth != outerWidth ||
      oldDelegate.outerHeight != outerHeight;
}
