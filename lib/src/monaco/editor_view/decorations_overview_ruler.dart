// `DecorationsOverviewRuler` — settings + changedColorMap invalidation (MON-F-59).
//
// 1:1 upstream: VS Code bfbf12b35b9 (= 1.148.0)
// `src/vs/editor/browser/viewParts/overviewRuler/decorationsOverviewRuler.ts`.
//
// The port has no `DecorationsOverviewRuler` view part yet: the editor's
// scrollbar draws lightweight marker ticks (`editor_scrollbar.dart`), not the
// upstream canvas overview ruler. This file is therefore the **pure model**
// half of the upstream consumer that closes MON-F-59's residual
// `changedColorMap consumers ... decorationsOverviewRuler`:
//
//   * [DecorationsOverviewRulerSettings] mirrors upstream `Settings` (:22-212):
//     the option/theme fields, lane geometry from `_initLanes` (:103-183) and
//     the `equals` comparison (:190-212, which deliberately does not compare
//     `x`/`w`);
//   * [DecorationsOverviewRulerModel] mirrors the settings/invalidation state
//     machine of `DecorationsOverviewRuler` (:235-357):
//
//       constructor :259        `this._updateSettings(false);`
//       :261-264                `TokenizationRegistry.onDidChange(e => {
//                                  if (e.changedColorMap) this._updateSettings(true);
//                                })`
//       dispose :270-273        `super.dispose(); this._tokensColorTrackerListener.dispose();`
//       `_updateSettings(renderNow)` :275-295  rebuild `new Settings(...)`;
//                                if `equals` -> false; else adopt and, when
//                                `renderNow`, `_render()` immediately;
//       :300-308                `_markRenderingIsNeeded` / `_markRenderingIsMaybeNeeded`
//       :310-342                `onConfigurationChanged` / `onCursorStateChanged` /
//                                `onDecorationsChanged` / `onFlushed` /
//                                `onScrollChanged` / `onZonesChanged` /
//                                `onThemeChanged`.
//
// Why `changedColorMap` matters here: `Settings.backgroundColor` (:68-81) is
// `theme.getColor(editorOverviewRulerBackground)` when the theme defines it,
// else `TokenizationRegistry.getDefaultBackground()` **only when the minimap
// is enabled on the right**, else null. A theme switch / colour-map override
// can change that default background without changing any editor option, so
// the ruler must re-read `getDefaultBackground()` and re-render when the
// resulting `Settings` differ. (It does not read the token-colour table; the
// minimap's [MinimapTokensColorTracker] is a separate consumer of the same
// event.)
//
// Port adaptations, all documented on the members below:
//   * colours are `int` ARGB (0xAARRGGBB), the port's theme-table form
//     (`upstream_theme_colors.dart`), with `EditorTheme.getColor` returning
//     null for an undefined key; upstream stores the `Color.toString()` CSS
//     string in `Settings.borderColor` / `cursorColor*`, the port stores the
//     ARGB value;
//   * `Settings.themeType` is an enum instead of a string union;
//   * the model is a [ChangeNotifier] so a future Flutter ruler widget can
//     listen for pending renders; upstream's boolean `ViewPart` return values
//     are preserved on the event handlers;
//   * `renderNow` (`_render()`) is reported through [renderRevision] because
//     no ruler canvas exists in the port to draw into; the render state then
//     returns to `notNeeded` exactly like `_render()`'s final
//     `_actualShouldRender = ShouldRenderValue.NotNeeded` (:357).
//   * a `null`/missing `getDefaultBackground()` yields a null background; a
//     port hex table cannot hit upstream's `colorMap[DefaultBackground]`
//     undefined access.

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../language/tokenization/tokenization_registry.dart';
import 'minimap_tokens_color_tracker.dart' show Rgba8;

/// 1:1: `OverviewRulerLane` (`decorationsOverviewRuler.ts:214-221`): bit flags
/// for the lane a decoration is drawn in.
abstract final class OverviewRulerLane {
  static const int left = 1;
  static const int center = 2;
  static const int right = 4;
  static const int full = 7;
}

/// 1:1: `EditorTheme.type` (`editor/common/editorTheme.ts`): the four theme
/// kinds upstream `Settings.themeType` stores.
enum OverviewRulerThemeType {
  light('light'),
  dark('dark'),
  hcLight('hcLight'),
  hcDark('hcDark');

  const OverviewRulerThemeType(this.upstreamName);

  /// The string upstream `theme.type` carries.
  final String upstreamName;

  /// The port's `MonacoTheme.isDark` / `isHighContrast` pair expressed as the
  /// upstream theme type (`hc-black` -> hcDark, `hc-light` -> hcLight).
  static OverviewRulerThemeType fromTheme({
    required bool isDark,
    required bool isHighContrast,
  }) {
    if (isHighContrast) {
      return isDark ? hcDark : hcLight;
    }
    return isDark ? dark : light;
  }
}

/// The inputs upstream `new Settings(configuration, theme)` reads
/// (`decorationsOverviewRuler.ts:44-101`), as plain values.
///
/// Each colour is the already-resolved theme colour (ARGB), or `null` when
/// the theme does not define the key — the port equivalent of
/// `theme.getColor(...)` returning `Color | undefined`.
class DecorationsOverviewRulerConfiguration {
  const DecorationsOverviewRulerConfiguration({
    this.lineHeight = 20,
    this.pixelRatio = 1,
    this.overviewRulerLanes = 3,
    this.renderBorder = true,
    this.editorOverviewRulerBorder,
    this.hideCursor = false,
    this.editorCursorForeground,
    this.editorMultiCursorPrimaryForeground,
    this.editorMultiCursorSecondaryForeground,
    this.themeType = OverviewRulerThemeType.light,
    this.editorOverviewRulerBackground,
    this.minimapEnabled = false,
    this.minimapOnRight = true,
    this.top = 0,
    this.right = 0,
    this.domWidth = 14,
    this.domHeight = 200,
  });

  /// `EditorOption.lineHeight`.
  final double lineHeight;

  /// `EditorOption.pixelRatio`.
  final double pixelRatio;

  /// `EditorOption.overviewRulerLanes` (default 3).
  final int overviewRulerLanes;

  /// `EditorOption.overviewRulerBorder` (default true).
  final bool renderBorder;

  /// `theme.getColor(editorOverviewRulerBorder)` — theme key
  /// `editorOverviewRuler.border`.
  final int? editorOverviewRulerBorder;

  /// `EditorOption.hideCursorInOverviewRuler`.
  final bool hideCursor;

  /// `theme.getColor(editorCursorForeground)` — `editorCursor.foreground`.
  final int? editorCursorForeground;

  /// `theme.getColor(editorMultiCursorPrimaryForeground)` —
  /// `editorMultiCursor.primaryForeground`.
  final int? editorMultiCursorPrimaryForeground;

  /// `theme.getColor(editorMultiCursorSecondaryForeground)` —
  /// `editorMultiCursor.secondaryForeground`.
  final int? editorMultiCursorSecondaryForeground;

  /// `theme.type`.
  final OverviewRulerThemeType themeType;

  /// `theme.getColor(editorOverviewRulerBackground)` —
  /// `editorOverviewRuler.background`; wins over the minimap default.
  final int? editorOverviewRulerBackground;

  /// `EditorOption.minimap` -> `enabled`.
  final bool minimapEnabled;

  /// `EditorOption.minimap` -> `side == 'right'`.
  final bool minimapOnRight;

  /// `layoutInfo.overviewRuler.top`.
  final double top;

  /// `layoutInfo.overviewRuler.right`.
  final double right;

  /// `layoutInfo.overviewRuler.width`.
  final double domWidth;

  /// `layoutInfo.overviewRuler.height`.
  final double domHeight;
}

/// 1:1: upstream `Settings` (`decorationsOverviewRuler.ts:22-212`).
class DecorationsOverviewRulerSettings {
  const DecorationsOverviewRulerSettings._({
    required this.lineHeight,
    required this.pixelRatio,
    required this.overviewRulerLanes,
    required this.renderBorder,
    required this.borderColor,
    required this.hideCursor,
    required this.cursorColorSingle,
    required this.cursorColorPrimary,
    required this.cursorColorSecondary,
    required this.themeType,
    required this.backgroundColor,
    required this.top,
    required this.right,
    required this.domWidth,
    required this.domHeight,
    required this.canvasWidth,
    required this.canvasHeight,
    required this.x,
    required this.w,
  });

  /// Builds `new Settings(configuration, theme)`:
  ///
  /// * `borderColor` is the theme's `editorOverviewRuler.border` ARGB;
  /// * the three cursor colours are the theme cursor colours made 70%
  ///   transparent (`theme.getColor(...).transparent(0.7)` :56-61);
  /// * `backgroundColor` is the theme's `editorOverviewRuler.background` if
  ///   defined, else the tokenization registry's default background **only**
  ///   when the minimap is enabled on the right, else null (:68-81);
  /// * `canvasWidth`/`canvasHeight` are `(dom * pixelRatio) | 0` and zero when
  ///   `overviewRulerLanes == 0` (:92-101);
  /// * `x`/`w` are `_initLanes(1, canvasWidth, overviewRulerLanes)`
  ///   (:103-183), an 8-entry table indexed by [OverviewRulerLane].
  ///
  /// [defaultBackgroundHex] is `TokenizationRegistry.getDefaultBackground()`
  /// (upstream returns `Color | null`; the port returns a hex `String?`).
  factory DecorationsOverviewRulerSettings.compute({
    required DecorationsOverviewRulerConfiguration configuration,
    required String? defaultBackgroundHex,
  }) {
    final int? configuredBackground =
        configuration.editorOverviewRulerBackground;
    final int? backgroundColor;
    if (configuredBackground != null) {
      backgroundColor = configuredBackground;
    } else if (configuration.minimapEnabled && configuration.minimapOnRight) {
      backgroundColor = defaultBackgroundHex == null
          ? null
          : Rgba8.fromHexColor(defaultBackgroundHex).argb;
    } else {
      backgroundColor = null;
    }

    final int overviewRulerLanes = configuration.overviewRulerLanes;
    final int canvasWidth = overviewRulerLanes == 0
        ? 0
        : (configuration.domWidth * configuration.pixelRatio).toInt();
    final int canvasHeight = overviewRulerLanes == 0
        ? 0
        : (configuration.domHeight * configuration.pixelRatio).toInt();
    final ({List<int> x, List<int> w}) lanes = _initLanes(
      1,
      canvasWidth,
      overviewRulerLanes,
    );

    return DecorationsOverviewRulerSettings._(
      lineHeight: configuration.lineHeight,
      pixelRatio: configuration.pixelRatio,
      overviewRulerLanes: overviewRulerLanes,
      renderBorder: configuration.renderBorder,
      borderColor: configuration.editorOverviewRulerBorder,
      hideCursor: configuration.hideCursor,
      cursorColorSingle: _transparent(
        configuration.editorCursorForeground,
        0.7,
      ),
      cursorColorPrimary: _transparent(
        configuration.editorMultiCursorPrimaryForeground,
        0.7,
      ),
      cursorColorSecondary: _transparent(
        configuration.editorMultiCursorSecondaryForeground,
        0.7,
      ),
      themeType: configuration.themeType,
      backgroundColor: backgroundColor,
      top: configuration.top,
      right: configuration.right,
      domWidth: configuration.domWidth,
      domHeight: configuration.domHeight,
      canvasWidth: canvasWidth,
      canvasHeight: canvasHeight,
      x: lanes.x,
      w: lanes.w,
    );
  }

  final double lineHeight;
  final double pixelRatio;
  final int overviewRulerLanes;

  final bool renderBorder;

  /// `editorOverviewRuler.border` as ARGB, or null.
  final int? borderColor;

  final bool hideCursor;

  /// `editorCursor.foreground.transparent(0.7)` as ARGB, or null.
  final int? cursorColorSingle;

  /// `editorMultiCursor.primaryForeground.transparent(0.7)` as ARGB, or null.
  final int? cursorColorPrimary;

  /// `editorMultiCursor.secondaryForeground.transparent(0.7)` as ARGB, or null.
  final int? cursorColorSecondary;

  final OverviewRulerThemeType themeType;

  /// `editorOverviewRuler.background`, else the registry default background
  /// when the minimap is enabled on the right, else null — as ARGB.
  final int? backgroundColor;

  final double top;
  final double right;
  final double domWidth;
  final double domHeight;
  final int canvasWidth;
  final int canvasHeight;

  /// `_initLanes`' x offsets, indexed by [OverviewRulerLane].
  final List<int> x;

  /// `_initLanes`' widths, indexed by [OverviewRulerLane].
  final List<int> w;

  /// 1:1: `Settings.equals` (`decorationsOverviewRuler.ts:190-212`).
  ///
  /// Compares the option/theme/layout fields that decide a re-render. `x`/`w`
  /// are derived from `overviewRulerLanes`/`canvasWidth`, so upstream does not
  /// compare them and neither does this method.
  bool equals(DecorationsOverviewRulerSettings other) =>
      lineHeight == other.lineHeight &&
      pixelRatio == other.pixelRatio &&
      overviewRulerLanes == other.overviewRulerLanes &&
      renderBorder == other.renderBorder &&
      borderColor == other.borderColor &&
      hideCursor == other.hideCursor &&
      cursorColorSingle == other.cursorColorSingle &&
      cursorColorPrimary == other.cursorColorPrimary &&
      cursorColorSecondary == other.cursorColorSecondary &&
      themeType == other.themeType &&
      backgroundColor == other.backgroundColor &&
      top == other.top &&
      right == other.right &&
      domWidth == other.domWidth &&
      domHeight == other.domHeight &&
      canvasWidth == other.canvasWidth &&
      canvasHeight == other.canvasHeight;

  /// 1:1: `_initLanes(canvasLeftOffset, canvasWidth, laneCount)`
  /// (`decorationsOverviewRuler.ts:103-183`).
  ///
  /// Returns the 8-slot lane table (slot 0 unused, 1..7 bit combinations).
  static ({List<int> x, List<int> w}) _initLanes(
    int canvasLeftOffset,
    int canvasWidth,
    int laneCount,
  ) {
    final int remainingWidth = canvasWidth - canvasLeftOffset;
    if (laneCount >= 3) {
      final int leftWidth = (remainingWidth / 3).floor();
      final int rightWidth = (remainingWidth / 3).floor();
      final int centerWidth = remainingWidth - leftWidth - rightWidth;
      final int leftOffset = canvasLeftOffset;
      final int centerOffset = leftOffset + leftWidth;
      final int rightOffset = leftOffset + leftWidth + centerWidth;
      return (
        x: <int>[
          0,
          leftOffset, // Left
          centerOffset, // Center
          leftOffset, // Left | Center
          rightOffset, // Right
          leftOffset, // Left | Right
          centerOffset, // Center | Right
          leftOffset, // Left | Center | Right
        ],
        w: <int>[
          0,
          leftWidth, // Left
          centerWidth, // Center
          leftWidth + centerWidth, // Left | Center
          rightWidth, // Right
          leftWidth + centerWidth + rightWidth, // Left | Right
          centerWidth + rightWidth, // Center | Right
          leftWidth + centerWidth + rightWidth, // Left | Center | Right
        ],
      );
    } else if (laneCount == 2) {
      final int leftWidth = (remainingWidth / 2).floor();
      final int rightWidth = remainingWidth - leftWidth;
      final int leftOffset = canvasLeftOffset;
      final int rightOffset = leftOffset + leftWidth;
      return (
        x: <int>[
          0,
          leftOffset, // Left
          leftOffset, // Center
          leftOffset, // Left | Center
          rightOffset, // Right
          leftOffset, // Left | Right
          leftOffset, // Center | Right
          leftOffset, // Left | Center | Right
        ],
        w: <int>[
          0,
          leftWidth, // Left
          leftWidth, // Center
          leftWidth, // Left | Center
          rightWidth, // Right
          leftWidth + rightWidth, // Left | Right
          leftWidth + rightWidth, // Center | Right
          leftWidth + rightWidth, // Left | Center | Right
        ],
      );
    } else {
      final int offset = canvasLeftOffset;
      final int width = remainingWidth;
      return (
        x: <int>[0, offset, offset, offset, offset, offset, offset, offset],
        w: <int>[0, width, width, width, width, width, width, width],
      );
    }
  }

  /// `Color.transparent(factor)` (`base/common/color.ts`): multiplies the
  /// alpha channel while keeping RGB, with upstream's `RGBA` alpha rounding to
  /// three decimals before `Math.round(a * 255)`.
  static int? _transparent(int? argb, double factor) {
    if (argb == null) return null;
    final int alpha = (argb >>> 24) & 0xFF;
    final double rounded = ((alpha / 255 * factor) * 1000).round() / 1000;
    final int alpha8 = (rounded * 255).round();
    return (alpha8 << 24) | (argb & 0xFFFFFF);
  }
}

/// 1:1: `ShouldRenderValue` (`decorationsOverviewRuler.ts:223-227`).
enum OverviewRulerRenderState {
  /// `NotNeeded = 0`.
  notNeeded,

  /// `Maybe = 1` — render only if decorations/cursor positions changed.
  maybe,

  /// `Needed = 2`.
  needed,
}

/// The settings/invalidation half of upstream `DecorationsOverviewRuler`
/// (`decorationsOverviewRuler.ts:235-357`), without a canvas.
///
/// It owns everything the ruler does when a colour map, theme or option
/// changes:
///
/// ```ts
/// this._tokensColorTrackerListener = TokenizationRegistry.onDidChange((e) => {
///   if (e.changedColorMap) {
///     this._updateSettings(true);
///   }
/// });
/// ```
///
/// [renderRevision] is bumped when a render has been performed now
/// (`_updateSettings(true)` -> `_render()`), which is the port's observable
/// stand-in for drawing the ruler canvas; a widget would read [settings] and
/// use [renderState] / [takeRenderRequest] for its normal render loop.
class DecorationsOverviewRulerModel extends ChangeNotifier {
  /// Creates the model: read the initial settings, then subscribe to
  /// [registry]'s change event (upstream constructor order, `:259-264`).
  ///
  /// [readConfiguration] is called for every `new Settings(configuration,
  /// theme)` (:277): on the changedColorMap event and on every configuration
  /// or theme change. It must return the current option/theme values; the
  /// model adds `registry.getDefaultBackground()` itself.
  DecorationsOverviewRulerModel({
    required this.registry,
    required this.readConfiguration,
  }) {
    _settings = _computeSettings();
    _tokensColorTrackerListener = _handleRegistryChanged;
    registry.addChangeListener(_tokensColorTrackerListener);
  }

  /// The tokenization registry whose `changedColorMap` event invalidates the
  /// ruler settings.
  final LanguageTokenizationRegistry registry;

  /// Reads the current option/theme values for each `new Settings(...)`.
  final DecorationsOverviewRulerConfiguration Function() readConfiguration;
  late final void Function(TokenizationSupportChangedEvent)
  _tokensColorTrackerListener;

  DecorationsOverviewRulerSettings? _settings;
  OverviewRulerRenderState _actualShouldRender =
      OverviewRulerRenderState.notNeeded;
  int _renderRevision = 0;
  bool _disposed = false;

  /// The current `Settings` (`_settings` upstream).
  DecorationsOverviewRulerSettings? get settings => _settings;

  /// 1:1: `_actualShouldRender` (`ShouldRenderValue`).
  OverviewRulerRenderState get renderState => _actualShouldRender;

  /// How many renders have been performed immediately by settings
  /// invalidation (`_updateSettings(true)` -> `_render()`) or consumed with
  /// [takeRenderRequest]. The port has no ruler canvas, so this is how the
  /// pure model exposes "render now".
  int get renderRevision => _renderRevision;

  /// Whether [dispose] has detached the registry listener.
  bool get isDisposed => _disposed;

  /// Upstream's `TokenizationRegistry.onDidChange` listener (:261-264):
  /// **only** `changedColorMap` triggers `_updateSettings(true)`. A
  /// `changedLanguages`-only event does not even recompute the settings.
  void _handleRegistryChanged(TokenizationSupportChangedEvent event) {
    if (_disposed) return;
    if (event.changedColorMap) {
      updateSettings(renderNow: true);
    }
  }

  DecorationsOverviewRulerSettings _computeSettings() {
    return DecorationsOverviewRulerSettings.compute(
      configuration: readConfiguration(),
      defaultBackgroundHex: registry.getDefaultBackground(),
    );
  }

  /// Adopts freshly computed settings; returns whether they differ from the
  /// current ones (`_settings && _settings.equals(newSettings)` -> false).
  /// Does not notify or mark: callers mirror `_updateSettings`'s caller.
  bool _adoptSettings() {
    final DecorationsOverviewRulerSettings newSettings = _computeSettings();
    final DecorationsOverviewRulerSettings? current = _settings;
    if (current != null && current.equals(newSettings)) {
      // nothing to do
      return false;
    }
    _settings = newSettings;
    return true;
  }

  /// 1:1: `_updateSettings(renderNow)` (`decorationsOverviewRuler.ts:275-295`).
  ///
  /// Recomputes the settings. If they equal the current ones, returns false
  /// and does nothing (no render, no notification). Otherwise adopts them and:
  ///
  /// * `renderNow: true` — the upstream changedColorMap path — performs the
  ///   render immediately: [renderRevision] is bumped, [renderState] returns to
  ///   [OverviewRulerRenderState.notNeeded] and listeners are notified.
  /// * `renderNow: false` — updates the settings and notifies listeners; the
  ///   caller decides whether to mark a render (as [onConfigurationChanged]
  ///   and [onThemeChanged] do).
  bool updateSettings({required bool renderNow}) {
    if (_disposed) return false;
    if (!_adoptSettings()) return false;
    if (renderNow) {
      _render();
    } else {
      notifyListeners();
    }
    return true;
  }

  /// Upstream `_render()`'s visible effect on the state machine: the pending
  /// render flag is cleared (`_actualShouldRender = ShouldRenderValue.NotNeeded`,
  /// :357) and the canvas has been redrawn. The port model has no canvas, so a
  /// render-now is reported through [renderRevision] and a listener
  /// notification.
  void _render() {
    _actualShouldRender = OverviewRulerRenderState.notNeeded;
    _renderRevision++;
    notifyListeners();
  }

  /// 1:1: `_markRenderingIsNeeded` (:300-303).
  bool _markRenderingIsNeeded() {
    _actualShouldRender = OverviewRulerRenderState.needed;
    notifyListeners();
    return true;
  }

  /// 1:1: `_markRenderingIsMaybeNeeded` (:305-308).
  bool _markRenderingIsMaybeNeeded() {
    _actualShouldRender = OverviewRulerRenderState.maybe;
    notifyListeners();
    return true;
  }

  /// 1:1: `onConfigurationChanged` (:310-311):
  /// `return this._updateSettings(false) ? this._markRenderingIsNeeded() : false;`
  bool onConfigurationChanged() {
    if (_disposed) return false;
    if (!_adoptSettings()) return false;
    return _markRenderingIsNeeded();
  }

  /// 1:1: `onCursorStateChanged` (:313-323). The port model does not own
  /// cursor positions; like upstream it always marks a (`Maybe`) render and
  /// returns true. Cursor colours are read from
  /// `settings.cursorColorSingle`/`cursorColorPrimary`/`cursorColorSecondary`.
  bool onCursorStateChanged() {
    if (_disposed) return false;
    return _markRenderingIsMaybeNeeded();
  }

  /// 1:1: `onDecorationsChanged` (:325-329): only `affectsOverviewRuler`
  /// marks a (`Maybe`) render.
  bool onDecorationsChanged({required bool affectsOverviewRuler}) {
    if (_disposed) return false;
    if (affectsOverviewRuler) {
      return _markRenderingIsMaybeNeeded();
    }
    return false;
  }

  /// 1:1: `onFlushed` (:331-332).
  bool onFlushed() {
    if (_disposed) return false;
    return _markRenderingIsNeeded();
  }

  /// 1:1: `onScrollChanged` (:334-335): marks a render only when
  /// `scrollHeightChanged`.
  bool onScrollChanged({required bool scrollHeightChanged}) {
    if (_disposed) return false;
    return scrollHeightChanged ? _markRenderingIsNeeded() : false;
  }

  /// 1:1: `onZonesChanged` (:337-338).
  bool onZonesChanged() {
    if (_disposed) return false;
    return _markRenderingIsNeeded();
  }

  /// 1:1: `onThemeChanged` (:340-341):
  /// `return this._updateSettings(false) ? this._markRenderingIsNeeded() : false;`
  bool onThemeChanged() {
    if (_disposed) return false;
    if (!_adoptSettings()) return false;
    return _markRenderingIsNeeded();
  }

  /// Port-side render loop seam: consumes a pending [renderState]
  /// (`maybe`/`needed`) at the start of a frame, bumps [renderRevision] and
  /// clears the state like upstream `render()`'s final
  /// `_actualShouldRender = ShouldRenderValue.NotNeeded`.
  ///
  /// The upstream `Maybe` re-check against the rendered decorations/cursor
  /// positions lives in the canvas widget (`_render`, :367-377), which the
  /// port does not have yet, so this treats `maybe` as a requested render
  /// (documented simplification).
  bool takeRenderRequest() {
    if (_disposed ||
        _actualShouldRender == OverviewRulerRenderState.notNeeded) {
      return false;
    }
    _render();
    return true;
  }

  /// Detaches the registry listener (upstream `dispose`, :270-273) and
  /// disposes the [ChangeNotifier]. Idempotent.
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    registry.removeChangeListener(_tokensColorTrackerListener);
    super.dispose();
  }
}
