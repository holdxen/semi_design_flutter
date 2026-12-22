// Minimap token-colour table (`MinimapTokensColorTracker`, MON-F-59).
//
// 1:1 upstream: VS Code bfbf12b35b9 (= 1.148.0)
// `src/vs/editor/common/viewModel/minimapTokensColorTracker.ts:13-75`:
//
//   * `getInstance()` (:15-20) returns a `markAsSingleton` tracker;
//   * the constructor (:28-36) builds the table once and then subscribes to
//     `TokenizationRegistry.onDidChange`, rebuilding only when
//     `event.changedColorMap` is set;
//   * `_updateColorMap` (:38-57) converts every `Color.rgba` entry to
//     `RGBA8(r, g, b, Math.round(a * 255))`, derives `backgroundIsLight`
//     from `colorMap[ColorId.DefaultBackground].getRelativeLuminance() >= 0.5`,
//     and fires `onDidChange`. The `getColorMap() == null` branch (:40-47)
//     resets the table to `RGBA8.Empty` for ids 0..2 and sets
//     `backgroundIsLight = true`, **without** firing `onDidChange` (the early
//     `return` is before `this._onDidChange.fire(undefined)` on :56);
//   * `getColor` (:59-70) maps ids outside `1..length-1` to
//     `ColorId.DefaultBackground`; a still-missing slot reports an unexpected
//     error upstream and returns `RGBA8.Empty`;
//   * `backgroundIsLight()` (:72-74).
//
// Consumers upstream:
//   * `browser/viewParts/minimap/minimap.ts:150-153,933,2178` — section header
//     font colour fallback (`getColor(DefaultForeground)`), default minimap
//     background (`getColor(DefaultBackground)`), `backgroundIsLight()` for
//     `useLighterFont`; `:2338-2385` `_renderLine` paints every token with
//     `colorTracker.getColor(tokens.getForeground(tokenIndex))`;
//   * `browser/viewParts/overviewRuler/decorationsOverviewRuler.ts:261-264`
//     subscribes to the same `changedColorMap` event independently (it does
//     not go through this tracker) — see `decorations_overview_ruler.dart`.
//
// Port adaptation. The port has no process-global `TokenizationRegistry`:
// every `Monaco` facade owns a `LanguageTokenizationRegistry`
// (`standalone/monaco.dart:3366-3367`) and a mounted `SemiCodeEditor` binds the
// model tokenization part and the minimap section-header detector to its
// facade's registry. A process-wide singleton would therefore be bound to the
// wrong colour table; [MinimapTokensColorTracker.forRegistry] keeps upstream's
// "one shared tracker per registry" role (`getInstance`) keyed by the registry
// instance, and the public constructor is for callers that want to own a
// tracker's lifetime.
//
// The port's registry table is `List<String?>` (uppercase hex strings, index 0
// the unset sentinel) instead of upstream's `Color[]`, so the colour
// conversion parses each entry with the `Color.fromHex` semantics: `#RGB`,
// `#RGBA`, `#RRGGBB` and `#RRGGBBAA` are accepted; an invalid shape falls back
// to `Color.red` (`#FF0000`); invalid hex digits read as 0
// (`base/common/color.ts:258-260,862-940`). A `null` entry is a port-only
// "no colour" sentinel that upstream's table cannot contain (it would throw
// reading `.rgba`); here it becomes `RGBA8.Empty`. For the same reason a map
// without a usable `ColorId.DefaultBackground` entry (missing index 2 or a
// null entry there) cannot produce an upstream luminance; the tracker falls
// back to the value upstream uses for "no colour map": `backgroundIsLight`
// `true`. Alpha is the `#RRGGBBAA` byte: upstream's
// `round(round(a / 255, 3) * 255)` round-trips every 0..255 byte unchanged,
// so `RGBA8.a` equals the source byte.

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ChangeNotifier, Listenable;

import '../language/tokenization/tokenization_registry.dart';

/// `ColorId` (`editor/common/encodedTokenAttributes.ts:29-33`): token colour
/// ids used by the minimap and the token-colour table.
abstract final class ColorId {
  static const int none = 0;
  static const int defaultForeground = 1;
  static const int defaultBackground = 2;
}

/// A VM-friendly RGBA colour with integer channels in `[0, 255]`
/// (`editor/common/core/misc/rgba.ts:12-40`).
///
/// Like upstream's constructor, the public factory clamps every channel.
/// [argb] (0xAARRGGBB) is the port's interchange form for Flutter `Color`.
class Rgba8 {
  const Rgba8._(this.r, this.g, this.b, this.a);

  /// 1:1: `new RGBA8(r, g, b, a)` — each channel is clamped to `0..255`.
  factory Rgba8(int r, int g, int b, int a) =>
      Rgba8._(_clamp(r), _clamp(g), _clamp(b), _clamp(a));

  /// 1:1: `RGBA8.Empty`.
  static const Rgba8 empty = Rgba8._(0, 0, 0, 0);

  /// `RGBA8._clamp` (`rgba.ts:34-43`): negative -> 0, above 255 -> 255;
  /// integer channels (`c | 0` upstream, already ints here).
  static int _clamp(int c) {
    if (c < 0) {
      return 0;
    }
    if (c > 255) {
      return 255;
    }
    return c;
  }

  final int r;
  final int g;
  final int b;
  final int a;

  /// The port's 0xAARRGGBB form, e.g. for `Color(rgba.argb)`.
  int get argb =>
      ((a & 0xFF) << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF);

  /// Whether this is `RGBA8.Empty` (transparent black).
  bool get isEmpty => r == 0 && g == 0 && b == 0 && a == 0;

  /// 1:1: `RGBA8.equals` (`rgba.ts:27-34`).
  bool equals(Rgba8 other) =>
      r == other.r && g == other.g && b == other.b && a == other.a;

  @override
  bool operator ==(Object other) => other is Rgba8 && equals(other);

  @override
  int get hashCode => Object.hash(r, g, b, a);

  @override
  String toString() => 'Rgba8($r, $g, $b, $a)';

  /// Converts one registry colour-table entry (`List<String?>`) to upstream's
  /// `RGBA8`.
  ///
  /// Mirrors `Color.fromHex(hex)` (`base/common/color.ts:258-260,862-940`)
  /// followed by the `_updateColorMap` conversion
  /// (`minimapTokensColorTracker.ts:50-52`):
  ///
  /// * `#RGB` / `#RGBA`: nibbles are duplicated (`f` -> `ff`);
  /// * `#RRGGBB` / `#RRGGBBAA`: bytes; the AA byte is the alpha;
  /// * unknown hex digits read as 0 (`_parseHexDigit`'s default);
  /// * any other shape, a missing leading `#`, or the empty string is
  ///   `Color.fromHex`'s fallback `Color.red` = `#FF0000`;
  /// * a `null` entry (impossible upstream, port-only "no colour" sentinel)
  ///   becomes [empty].
  static Rgba8 fromHexColor(String? hex) {
    if (hex == null) return empty;
    final int length = hex.length;
    if (length == 0 || hex.codeUnitAt(0) != 0x23 /* # */ ) {
      return const Rgba8._(255, 0, 0, 255);
    }
    int digit(int index) => _parseHexDigit(hex.codeUnitAt(index));
    switch (length) {
      case 7: // #RRGGBB
        return Rgba8._(
          16 * digit(1) + digit(2),
          16 * digit(3) + digit(4),
          16 * digit(5) + digit(6),
          255,
        );
      case 9: // #RRGGBBAA
        return Rgba8._(
          16 * digit(1) + digit(2),
          16 * digit(3) + digit(4),
          16 * digit(5) + digit(6),
          16 * digit(7) + digit(8),
        );
      case 4: // #RGB
        final int r = digit(1);
        final int g = digit(2);
        final int b = digit(3);
        return Rgba8._(16 * r + r, 16 * g + g, 16 * b + b, 255);
      case 5: // #RGBA
        final int r = digit(1);
        final int g = digit(2);
        final int b = digit(3);
        final int a = digit(4);
        return Rgba8._(16 * r + r, 16 * g + g, 16 * b + b, 16 * a + a);
      default:
        return const Rgba8._(255, 0, 0, 255);
    }
  }

  /// `_parseHexDigit` (`base/common/color.ts:913-940`): anything that is not a
  /// hex digit contributes 0.
  static int _parseHexDigit(int charCode) {
    if (charCode >= 0x30 && charCode <= 0x39) {
      return charCode - 0x30; // 0-9
    }
    if (charCode >= 0x41 && charCode <= 0x46) {
      return charCode - 0x41 + 10; // A-F
    }
    if (charCode >= 0x61 && charCode <= 0x66) {
      return charCode - 0x61 + 10; // a-f
    }
    return 0;
  }
}

/// `RGBA8` from a port hex table entry, or `null` for a null/missing entry
/// (used by the overview ruler for `TokenizationRegistry.getDefaultBackground()`,
/// which returns `Color | null` upstream and `String?` in the port).
Rgba8? rgba8FromOptionalHex(String? hex) =>
    hex == null ? null : Rgba8.fromHexColor(hex);

/// 1:1: `Color.getRelativeLuminance` (`base/common/color.ts:314-321,367-370`)
/// over integer RGBA8 channels.
///
/// `roundFloat(luminance, 4)` is kept: the tracker compares the rounded value
/// against `0.5`, exactly like upstream.
double relativeLuminanceOf(Rgba8 color) {
  double component(int channel) {
    final double c = channel / 255;
    return (c <= 0.03928)
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  final double r = component(color.r);
  final double g = component(color.g);
  final double b = component(color.b);
  final double luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b;
  // roundFloat(luminance, 4) = Math.round(number * 10000) / 10000.
  return (luminance * 10000).round() / 10000;
}

/// 1:1: `MinimapTokensColorTracker`
/// (`editor/common/viewModel/minimapTokensColorTracker.ts:13-75`).
///
/// Upstream keeps one process-global singleton because its
/// `TokenizationRegistry` is process-global. The port has one registry per
/// `Monaco` facade, so the shared instance is per registry:
/// [MinimapTokensColorTracker.forRegistry] is the port counterpart of
/// `getInstance()`, while the public constructor creates an independently owned
/// instance whose listener can be detached with [dispose].
///
/// The class is a [ChangeNotifier]: upstream's `onDidChange` event is a
/// [Listenable], so a minimap widget can merge the tracker into its
/// `ListenableBuilder`. Every [notifyListeners] call corresponds to one
/// upstream `_onDidChange.fire(undefined)`.
class MinimapTokensColorTracker extends ChangeNotifier {
  /// Creates a tracker bound to [registry] and subscribes to its
  /// `changedColorMap` notifications.
  ///
  /// Construction order matches upstream's constructor: build the table from
  /// the current map first, then attach the registry listener.
  MinimapTokensColorTracker(this._registry) {
    _listener = _handleRegistryChanged;
    _updateColorMap();
    _registry.addChangeListener(_listener);
  }

  /// Port replacement for the static `_INSTANCE`: one shared tracker per
  /// `LanguageTokenizationRegistry` (upstream `getInstance`,
  /// `minimapTokensColorTracker.ts:15-20`).
  ///
  /// Upstream marks the singleton with `markAsSingleton`, so it is never
  /// disposed; the port keeps the same contract for instances obtained here —
  /// don't dispose one while other users may hold it. [dispose] still detaches
  /// the listener and clears the cache slot when no longer used.
  static MinimapTokensColorTracker forRegistry(
    LanguageTokenizationRegistry registry,
  ) {
    final MinimapTokensColorTracker? existing = _instances[registry];
    if (existing != null && !existing.isDisposed) return existing;
    final MinimapTokensColorTracker tracker = MinimapTokensColorTracker(
      registry,
    );
    _instances[registry] = tracker;
    return tracker;
  }

  /// Weak identity cache for [forRegistry].
  static final Expando<MinimapTokensColorTracker> _instances =
      Expando<MinimapTokensColorTracker>('minimapTokensColorTracker');

  final LanguageTokenizationRegistry _registry;
  late final void Function(TokenizationSupportChangedEvent) _listener;

  List<Rgba8> _colors = const <Rgba8>[];
  bool _backgroundIsLight = true;
  int _revision = 0;
  bool _disposed = false;

  /// Whether [dispose] has detached this tracker from its registry.
  bool get isDisposed => _disposed;

  /// Counter bumped every time the colour table is rebuilt (including the
  /// `colorMap == null` reset, which fires no notification upstream). Painters
  /// capture it so `shouldRepaint` notices an in-place table change.
  int get revision => _revision;

  /// The current colour table (`_colors` upstream). A snapshot; ids outside
  /// `1..length-1` resolve like [getColor].
  List<Rgba8> get colors => List<Rgba8>.unmodifiable(_colors);

  /// The registry's token colour table (`TokenizationRegistry.getColorMap()`
  /// upstream), or null while no theme/override installed one.
  ///
  /// Exposed for the minimap's per-token glyph colour resolver
  /// (`minimap_token_colors.dart`), which maps a theme colour to the id
  /// [getColor] expects. The ids refer to this table; after `setColorMap(null)`
  /// the table is null and the tracker's `_colors` have been reset to
  /// `RGBA8.Empty` (without a notification, see `_updateColorMap`).
  List<String?>? get colorMap => _registry.getColorMap();

  /// Upstream's `TokenizationRegistry.onDidChange` listener: rebuild the table
  /// only when the colour map changed. A `changedLanguages`-only event
  /// (language support registered/replaced/removed, line-limit change) does
  /// not touch the colour table.
  void _handleRegistryChanged(TokenizationSupportChangedEvent event) {
    if (_disposed) return;
    if (event.changedColorMap) {
      _updateColorMap();
    }
  }

  /// 1:1: `_updateColorMap` (`minimapTokensColorTracker.ts:38-57`).
  void _updateColorMap() {
    _revision++;
    final List<String?>? colorMap = _registry.getColorMap();
    if (colorMap == null) {
      // `_colors = []; for i in 0..DefaultBackground: RGBA8.Empty;
      // backgroundIsLight = true; return;` — note the upstream early return
      // precedes `_onDidChange.fire(undefined)`: this reset does not notify.
      _colors = List<Rgba8>.filled(
        ColorId.defaultBackground + 1,
        Rgba8.empty,
        growable: true,
      );
      _backgroundIsLight = true;
      return;
    }
    final List<Rgba8> colors = <Rgba8>[Rgba8.empty];
    for (int colorId = 1; colorId < colorMap.length; colorId++) {
      colors.add(Rgba8.fromHexColor(colorMap[colorId]));
    }
    _colors = colors;
    // `colorMap[ColorId.DefaultBackground].getRelativeLuminance() >= 0.5`.
    final String? backgroundHex = colorMap.length > ColorId.defaultBackground
        ? colorMap[ColorId.defaultBackground]
        : null;
    _backgroundIsLight = backgroundHex == null
        ? true
        : relativeLuminanceOf(Rgba8.fromHexColor(backgroundHex)) >= 0.5;
    notifyListeners();
  }

  /// 1:1: `getColor(colorId)` (`minimapTokensColorTracker.ts:59-70`).
  ///
  /// An id below 1 or at/above the table length resolves to
  /// `ColorId.DefaultBackground`. When that slot is missing too (e.g. a map
  /// shorter than three entries), upstream reports a bug and returns
  /// `RGBA8.Empty`; the port returns [Rgba8.empty] without reporting.
  Rgba8 getColor(int colorId) {
    if (colorId < 1 || colorId >= _colors.length) {
      // background color (basically invisible)
      colorId = ColorId.defaultBackground;
    }
    if (colorId < 0 || colorId >= _colors.length) return Rgba8.empty;
    return _colors[colorId];
  }

  /// 1:1: `backgroundIsLight()` (`minimapTokensColorTracker.ts:72-74`).
  bool backgroundIsLight() => _backgroundIsLight;

  /// Detaches the registry listener (upstream's
  /// `this._register(TokenizationRegistry.onDidChange(...))` disposable) and
  /// releases the `ChangeNotifier` listeners. Idempotent.
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _registry.removeChangeListener(_listener);
    if (identical(_instances[_registry], this)) {
      _instances[_registry] = null;
    }
    super.dispose();
  }
}
