// Document color providers, color values and the service that merges them.
//
// Port of upstream `src/vs/base/common/color.ts` (value types),
// `src/vs/editor/common/languages.ts` (`IColorInformation` /
// `IColorPresentation`) and `src/vs/editor/contrib/colorPicker/browser/color.ts`
// (`getColors` / `getColorPresentations` / `_findColorData`).
//
// A provider that only reports colors (the common case in this port) remains a
// [DocumentColorProvider]; providers that also describe how to write the color
// back implement [ColorPresentationProvider]. Upstream declares
// `provideDocumentColors` and `provideColorPresentations` on one interface;
// Dart's `implements` does not inherit concrete members, so splitting the
// optional presentation half keeps every existing provider source-compatible.
import 'dart:math' as math;

import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'default_document_colors.dart';
import 'formatting.dart';
import 'language_features.dart';

/// A color reported or edited by the editor.
///
/// [argb] follows Flutter's `Color.toARGB32()` convention: alpha in bits
/// 24-31, then red, green and blue. Upstream `IColor` uses floating point
/// channels; the picker converts at the boundary.
class MonacoColor {
  const MonacoColor(this.argb);

  /// Builds a color from 8-bit channels and an alpha in `[0, 1]`.
  ///
  /// Channels are clamped like upstream `RGBA`'s constructor; alpha is rounded
  /// to the nearest 8-bit value.
  factory MonacoColor.fromRgba({
    required int red,
    required int green,
    required int blue,
    double alpha = 1,
  }) {
    final int r = red < 0 ? 0 : (red > 255 ? 255 : red);
    final int g = green < 0 ? 0 : (green > 255 ? 255 : green);
    final int b = blue < 0 ? 0 : (blue > 255 ? 255 : blue);
    final double a = alpha.isNaN
        ? 0
        : (alpha < 0 ? 0 : (alpha > 1 ? 1 : alpha));
    final int a8 = (a * 255).round();
    return MonacoColor((a8 << 24) | (r << 16) | (g << 8) | b);
  }

  /// Premultiplied ARGB, matching Flutter's `Color.toARGB32` convention.
  final int argb;

  int get alpha => (argb >> 24) & 0xFF;
  int get red => (argb >> 16) & 0xFF;
  int get green => (argb >> 8) & 0xFF;
  int get blue => argb & 0xFF;

  /// Alpha as a fraction in `[0, 1]`, matching upstream `RGBA.a`.
  double get alphaFraction => alpha / 255.0;

  /// HSVA representation, matching upstream `Color.hsva`.
  MonacoHsva get hsva => MonacoHsva.fromColor(this);

  /// Builds a color from upstream `HSVA` components.
  factory MonacoColor.fromHsva(num h, double s, double v, double a) =>
      MonacoHsva(h, s, v, a).toColor();

  /// Builds a color from upstream `HSLA` components (`new Color(new HSLA(...))`).
  ///
  /// Mirrors the `HSLA` constructor: hue is clamped to `[0, 360]` and
  /// truncated, saturation/lightness/alpha are clamped to `[0, 1]` and rounded
  /// to 3 decimals; channels then follow `HSLA.toRGBA` (`Math.round`).
  factory MonacoColor.fromHsla(num h, double s, double l, double a) {
    final int hue = h.clamp(0, 360).toInt();
    final double saturation = _round3ForAlpha(s.clamp(0, 1));
    final double lightness = _round3ForAlpha(l.clamp(0, 1));
    final double alpha = _round3ForAlpha(a.clamp(0, 1));
    final double normalizedHue = hue / 360.0;
    double r;
    double g;
    double b;
    if (saturation == 0) {
      r = lightness;
      g = lightness;
      b = lightness;
    } else {
      final double q = lightness < 0.5
          ? lightness * (1 + saturation)
          : lightness + saturation - lightness * saturation;
      final double p = 2 * lightness - q;
      r = _hueToRgb(p, q, normalizedHue + 1 / 3);
      g = _hueToRgb(p, q, normalizedHue);
      b = _hueToRgb(p, q, normalizedHue - 1 / 3);
    }
    return MonacoColor.fromRgba(
      red: (r * 255).round(),
      green: (g * 255).round(),
      blue: (b * 255).round(),
      alpha: alpha,
    );
  }

  /// Upstream `HSLA._hue2rgb`.
  static double _hueToRgb(double p, double q, double t) {
    double hue = t;
    if (hue < 0) hue += 1;
    if (hue > 1) hue -= 1;
    if (hue < 1 / 6) return p + (q - p) * 6 * hue;
    if (hue < 1 / 2) return q;
    if (hue < 2 / 3) return p + (q - p) * (2 / 3 - hue) * 6;
    return p;
  }

  static double _round3ForAlpha(double value) => (value * 1000).round() / 1000;

  bool get isOpaque => alpha == 0xFF;

  @override
  bool operator ==(Object other) => other is MonacoColor && other.argb == argb;

  @override
  int get hashCode => argb.hashCode;

  @override
  String toString() =>
      'MonacoColor(0x${argb.toRadixString(16).padLeft(8, '0')})';
}

/// HSVA color used by the color picker's saturation box, hue strip and
/// opacity strip.
///
/// Port of upstream `HSVA` (`src/vs/base/common/color.ts`): hue is an integer
/// in `[0, 360]`, saturation/value/alpha are floats in `[0, 1]` rounded to 3
/// decimals, and [toColor] follows upstream's `HSVA.toRGBA` conversion.
class MonacoHsva {
  MonacoHsva(num h, double s, double v, double a)
    : h = h.clamp(0, 360).toInt(),
      s = _round3(s.clamp(0, 1)),
      v = _round3(v.clamp(0, 1)),
      a = _round3(a.clamp(0, 1));

  /// Upstream `HSVA.fromRGBA`.
  factory MonacoHsva.fromColor(MonacoColor color) {
    final double r = color.red / 255.0;
    final double g = color.green / 255.0;
    final double b = color.blue / 255.0;
    final double cmax = math.max(r, math.max(g, b));
    final double cmin = math.min(r, math.min(g, b));
    final double delta = cmax - cmin;
    final double s = cmax == 0 ? 0 : delta / cmax;
    double m;
    if (delta == 0) {
      m = 0;
    } else if (cmax == r) {
      m = (((g - b) / delta) % 6 + 6) % 6;
    } else if (cmax == g) {
      m = (b - r) / delta + 2;
    } else {
      m = (r - g) / delta + 4;
    }
    return MonacoHsva(m * 60, s, cmax, color.alphaFraction);
  }

  final int h;
  final double s;
  final double v;
  final double a;

  /// Upstream `HSVA.toRGBA`.
  MonacoColor toColor() {
    final double c = v * s;
    final double x = c * (1 - ((h / 60) % 2 - 1).abs());
    final double m = v - c;
    double r = 0;
    double g = 0;
    double b = 0;
    if (h < 60) {
      r = c;
      g = x;
    } else if (h < 120) {
      r = x;
      g = c;
    } else if (h < 180) {
      g = c;
      b = x;
    } else if (h < 240) {
      g = x;
      b = c;
    } else if (h < 300) {
      r = x;
      b = c;
    } else {
      r = c;
      g = x;
    }
    return MonacoColor.fromRgba(
      red: ((r + m) * 255).round(),
      green: ((g + m) * 255).round(),
      blue: ((b + m) * 255).round(),
      alpha: a,
    );
  }

  MonacoHsva copyWith({int? h, double? s, double? v, double? a}) => MonacoHsva(
    h ?? this.h,
    s ?? this.s,
    v ?? this.v,
    a ?? this.a,
  );

  static double _round3(double value) => (value * 1000).round() / 1000;

  @override
  bool operator ==(Object other) =>
      other is MonacoHsva &&
      other.h == h &&
      other.s == s &&
      other.v == v &&
      other.a == a;

  @override
  int get hashCode => Object.hash(h, s, v, a);

  @override
  String toString() => 'MonacoHsva($h, $s, $v, $a)';
}

/// One color reported for a document range (upstream `IColorInformation`).
///
/// [provider] is filled in by [DocumentColorService] and mirrors the provider
/// half of upstream `IColorData`: the picker calls
/// [ColorPresentationProvider.provideColorPresentations] on the provider that
/// reported this color (`createColorHover(..., colorInfo, provider)`).
class MonacoColorInformation {
  const MonacoColorInformation({
    required this.range,
    required this.color,
    this.provider,
  });

  final Range range;
  final MonacoColor color;
  final DocumentColorProvider? provider;
}

/// One way to write a reported color back into the document.
///
/// 1:1: upstream `IColorPresentation` (`{label, textEdit?,
/// additionalTextEdits?}`), where [textEdit] replaces the color's range and
/// [additionalTextEdits] are applied alongside it
/// (`updateEditorModel` pushes `additionalTextEdits` before the main edit).
class MonacoColorPresentation {
  const MonacoColorPresentation({
    required this.label,
    this.textEdit,
    this.additionalTextEdits,
  });

  final String label;
  final MonacoTextEdit? textEdit;
  final List<MonacoTextEdit>? additionalTextEdits;

  @override
  String toString() => 'MonacoColorPresentation($label)';
}

/// The optional presentation half of upstream `DocumentColorProvider`.
///
/// Upstream requires both `provideDocumentColors` and
/// `provideColorPresentations` on `DocumentColorProvider`. This port keeps the
/// reporting half on [DocumentColorProvider] so every existing provider stays
/// source-compatible, and providers that can also spell a color implement this
/// interface instead. A provider that does not implement it is treated like
/// upstream's fallback to `DefaultDocumentColorProvider`
/// (`StandaloneColorPickerParticipant.createColorHover`: `colorProvider ??
/// defaultColorProvider`).
abstract interface class ColorPresentationProvider {
  Future<List<MonacoColorPresentation>?> provideColorPresentations(
    Document model,
    MonacoColorInformation colorInfo,
    CancellationToken token,
  );
}

abstract interface class DocumentColorProvider {
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  );
}

/// The default provider: upstream `DefaultDocumentColorProvider`
/// (`contrib/colorPicker/browser/defaultDocumentColorProvider.ts`).
///
/// `provideDocumentColors` delegates to
/// [computeDefaultDocumentColors] (upstream
/// `_editorWorkerService.computeDefaultDocumentColors`); the presentations are
/// the rgb/hsl/hex labels the picker shows for them.
class DefaultDocumentColorProvider
    implements DocumentColorProvider, ColorPresentationProvider {
  const DefaultDocumentColorProvider();

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => computeDocumentColorsForDocument(model);

  @override
  Future<List<MonacoColorPresentation>?> provideColorPresentations(
    Document model,
    MonacoColorInformation colorInfo,
    CancellationToken token,
  ) async => provideColorPresentationsSync(colorInfo);

  /// Synchronous form of upstream `provideColorPresentations`.
  ///
  /// Upstream builds the color from the (floating point) `IColor` channels and
  /// formats rgb, hsl and compact hex; `MonacoColor` already stores 8-bit
  /// channels, so the same labels fall out of [MonacoColorFormat].
  List<MonacoColorPresentation> provideColorPresentationsSync(
    MonacoColorInformation colorInfo,
  ) {
    final Range range = colorInfo.range;
    final MonacoColor color = colorInfo.color;
    final String rgb = MonacoColorFormat.rgb(color);
    final String hsl = MonacoColorFormat.hsl(color);
    final String hex = MonacoColorFormat.hex(color, compact: true);
    return <MonacoColorPresentation>[
      MonacoColorPresentation(
        label: rgb,
        textEdit: MonacoTextEdit(range: range, newText: rgb),
      ),
      MonacoColorPresentation(
        label: hsl,
        textEdit: MonacoTextEdit(range: range, newText: hsl),
      ),
      MonacoColorPresentation(
        label: hex,
        textEdit: MonacoTextEdit(range: range, newText: hex),
      ),
    ];
  }
}

/// CSS color formatting and parsing for the color picker.
///
/// Mirrors the parts of upstream `Color.Format.CSS` that the picker exposes:
/// hex (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`), `rgb()`/`rgba()` and
/// `hsl()`/`hsla()`. Parsing clamps out-of-range numeric components like
/// upstream `RGBA`/`HSLA` constructors, but rejects malformed syntax (wrong
/// arity, non-numeric components, non-hex digits) instead of silently
/// defaulting invalid hex digits to `0`.
class MonacoColorFormat {
  const MonacoColorFormat._();

  static const String _hexDigits = '0123456789abcdef';

  static final RegExp _hexPattern = RegExp(
    r'^#([0-9a-f]{3}|[0-9a-f]{4}|[0-9a-f]{6}|[0-9a-f]{8})$',
    caseSensitive: false,
  );
  static final RegExp _rgbPattern = RegExp(
    r'^rgba?\(\s*([+-]?\d+)\s*,\s*([+-]?\d+)\s*,\s*([+-]?\d+)\s*'
    r'(?:,\s*([+-]?(?:\d+(?:\.\d*)?|\.\d+))\s*)?\)$',
    caseSensitive: false,
  );
  static final RegExp _hslPattern = RegExp(
    r'^hsla?\(\s*([+-]?(?:\d+(?:\.\d*)?|\.\d+))(?:deg)?\s*,\s*'
    r'([+-]?(?:\d+(?:\.\d*)?|\.\d+))%\s*,\s*'
    r'([+-]?(?:\d+(?:\.\d*)?|\.\d+))%\s*'
    r'(?:,\s*([+-]?(?:\d+(?:\.\d*)?|\.\d+))\s*)?\)$',
    caseSensitive: false,
  );

  /// `#RRGGBB`, or `#RRGGBBAA` unless [compact] drops a fully opaque alpha.
  static String hex(MonacoColor color, {bool compact = false}) {
    final String rgb =
        '#${_twoDigitHex(color.red)}${_twoDigitHex(color.green)}'
        '${_twoDigitHex(color.blue)}';
    if (compact && color.isOpaque) return rgb;
    return '$rgb${_twoDigitHex(color.alpha)}';
  }

  /// `rgb(r, g, b)` for opaque colors, `rgba(r, g, b, a)` otherwise.
  static String rgb(MonacoColor color) {
    if (color.isOpaque) {
      return 'rgb(${color.red}, ${color.green}, ${color.blue})';
    }
    return 'rgba(${color.red}, ${color.green}, ${color.blue}, '
        '${_shortAlpha(color.alphaFraction)})';
  }

  /// `hsl(h, s%, l%)` for opaque colors, `hsla(h, s%, l%, a)` otherwise.
  static String hsl(MonacoColor color) {
    final ({int hue, double saturation, double lightness}) hsl = _toHsl(color);
    final int s = (hsl.saturation * 100).round();
    final int l = (hsl.lightness * 100).round();
    if (color.isOpaque) {
      return 'hsl(${hsl.hue}, $s%, $l%)';
    }
    return 'hsla(${hsl.hue}, $s%, $l%, '
        '${_roundedAlpha(color.alphaFraction).toStringAsFixed(2)})';
  }

  /// The default CSS form: hex when opaque, `rgba()` otherwise.
  static String css(MonacoColor color) =>
      color.isOpaque ? hex(color, compact: true) : rgb(color);

  /// Parses [input] as a CSS color value, or returns `null` when invalid.
  ///
  /// Supported: `transparent`, hex (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`),
  /// `rgb()`/`rgba()` with comma-separated integer channels and
  /// `hsl()`/`hsla()` with comma-separated hue (optionally `deg`), saturation
  /// and lightness percentages. Out-of-range components are clamped.
  static MonacoColor? parse(String input) {
    final String text = input.trim();
    if (text.isEmpty) return null;
    final String lower = text.toLowerCase();
    if (lower == 'transparent') return const MonacoColor(0x00000000);
    if (lower.startsWith('#')) {
      final RegExpMatch? match = _hexPattern.firstMatch(lower);
      if (match == null) return null;
      final String digits = match.group(1)!;
      switch (digits.length) {
        case 3:
        case 4:
          final int r = _hexPair('${digits[0]}${digits[0]}');
          final int g = _hexPair('${digits[1]}${digits[1]}');
          final int b = _hexPair('${digits[2]}${digits[2]}');
          final int a = digits.length == 4
              ? _hexPair('${digits[3]}${digits[3]}')
              : 0xFF;
          return MonacoColor((a << 24) | (r << 16) | (g << 8) | b);
        case 6:
          return MonacoColor(
            0xFF000000 |
                (_hexPair(digits.substring(0, 2)) << 16) |
                (_hexPair(digits.substring(2, 4)) << 8) |
                _hexPair(digits.substring(4, 6)),
          );
        case 8:
          return MonacoColor(
            (_hexPair(digits.substring(6, 8)) << 24) |
                (_hexPair(digits.substring(0, 2)) << 16) |
                (_hexPair(digits.substring(2, 4)) << 8) |
                _hexPair(digits.substring(4, 6)),
          );
      }
      return null;
    }
    if (lower.startsWith('rgb(') || lower.startsWith('rgba(')) {
      final RegExpMatch? match = _rgbPattern.firstMatch(lower);
      if (match == null) return null;
      final bool expectsAlpha = lower.startsWith('rgba(');
      final String? alphaText = match.group(4);
      if (expectsAlpha != (alphaText != null)) return null;
      final int? r = int.tryParse(match.group(1)!);
      final int? g = int.tryParse(match.group(2)!);
      final int? b = int.tryParse(match.group(3)!);
      if (r == null || g == null || b == null) return null;
      final double alpha = alphaText == null ? 1 : double.parse(alphaText);
      return MonacoColor.fromRgba(red: r, green: g, blue: b, alpha: alpha);
    }
    if (lower.startsWith('hsl(') || lower.startsWith('hsla(')) {
      final RegExpMatch? match = _hslPattern.firstMatch(lower);
      if (match == null) return null;
      final bool expectsAlpha = lower.startsWith('hsla(');
      final String? alphaText = match.group(4);
      if (expectsAlpha != (alphaText != null)) return null;
      final double hue = double.parse(match.group(1)!) % 360;
      final double saturation = double.parse(match.group(2)!) / 100;
      final double lightness = double.parse(match.group(3)!) / 100;
      final double alpha = alphaText == null ? 1 : double.parse(alphaText);
      return _fromHsl(
        hue: hue < 0 ? hue + 360 : hue,
        saturation: saturation,
        lightness: lightness,
        alpha: alpha,
      );
    }
    return null;
  }

  static String _twoDigitHex(int value) {
    final int clamped = value < 0 ? 0 : (value > 255 ? 255 : value);
    final String digits = _hexDigits;
    return '${digits[(clamped >> 4) & 0xF]}${digits[clamped & 0xF]}';
  }

  static int _hexPair(String pair) => int.parse(pair, radix: 16);

  static double _round3(double value) => (value * 1000).round() / 1000;

  /// Upstream rounds alpha to 3 decimals in `RGBA`/`HSLA` constructors.
  static double _roundedAlpha(double alpha) {
    final double clamped = alpha < 0 ? 0 : (alpha > 1 ? 1 : alpha);
    return _round3(clamped);
  }

  /// `rgba()` uses `+(a).toFixed(2)` upstream: two decimals, no trailing zeros.
  static String _shortAlpha(double alpha) {
    final String fixed = _roundedAlpha(alpha).toStringAsFixed(2);
    String out = fixed;
    while (out.contains('.') && out.endsWith('0')) {
      out = out.substring(0, out.length - 1);
    }
    if (out.endsWith('.')) out = out.substring(0, out.length - 1);
    return out;
  }

  static ({int hue, double saturation, double lightness}) _toHsl(
    MonacoColor color,
  ) {
    final double r = color.red / 255.0;
    final double g = color.green / 255.0;
    final double b = color.blue / 255.0;
    final double max = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final double min = r < g ? (r < b ? r : b) : (g < b ? g : b);
    final double l = (min + max) / 2;
    final double chroma = max - min;
    if (chroma == 0) {
      return (hue: 0, saturation: 0, lightness: _round3(l));
    }
    double s = l <= 0.5 ? chroma / (2 * l) : chroma / (2 - 2 * l);
    if (s > 1) s = 1;
    double h;
    if (max == r) {
      h = (g - b) / chroma + (g < b ? 6 : 0);
    } else if (max == g) {
      h = (b - r) / chroma + 2;
    } else {
      h = (r - g) / chroma + 4;
    }
    h = (h * 60).round().toDouble();
    return (
      hue: h > 360 ? 360 : h.toInt(),
      saturation: _round3(s),
      lightness: _round3(l),
    );
  }

  static MonacoColor _fromHsl({
    required double hue,
    required double saturation,
    required double lightness,
    required double alpha,
  }) {
    final double safeHue = hue.isFinite ? hue : 0;
    final double h = ((safeHue % 360) + 360) % 360 / 360.0;
    final double s = saturation < 0 ? 0 : (saturation > 1 ? 1 : saturation);
    final double l = lightness < 0 ? 0 : (lightness > 1 ? 1 : lightness);
    double r;
    double g;
    double b;
    if (s == 0) {
      r = l;
      g = l;
      b = l;
    } else {
      final double q = l < 0.5 ? l * (1 + s) : l + s - l * s;
      final double p = 2 * l - q;
      r = _hue2Rgb(p, q, h + 1 / 3);
      g = _hue2Rgb(p, q, h);
      b = _hue2Rgb(p, q, h - 1 / 3);
    }
    return MonacoColor.fromRgba(
      red: (r * 255).round(),
      green: (g * 255).round(),
      blue: (b * 255).round(),
      alpha: alpha,
    );
  }

  static double _hue2Rgb(double p, double q, double t) {
    double hue = t;
    if (hue < 0) hue += 1;
    if (hue > 1) hue -= 1;
    if (hue < 1 / 6) return p + (q - p) * 6 * hue;
    if (hue < 1 / 2) return q;
    if (hue < 2 / 3) return p + (q - p) * (2 / 3 - hue) * 6;
    return p;
  }
}

/// Values of upstream `editor.defaultColorDecorators`
/// (`src/vs/editor/common/config/editorOptions.ts`).
enum MonacoDefaultColorDecorators {
  /// `auto`: show default color decorators only when no language provider
  /// reports any colors.
  auto,

  /// `always`: always merge the default provider with language providers.
  always,

  /// `never`: never show decorations from the default provider.
  never,
}

/// The document color registry plus the merge rules upstream implements in
/// `contrib/colorPicker/browser/color.ts` (`_findColorData`).
class DocumentColorService {
  DocumentColorService([
    LanguageFeatureRegistry<DocumentColorProvider>? registry,
  ]) : registry = registry ?? LanguageFeatureRegistry<DocumentColorProvider>();

  final LanguageFeatureRegistry<DocumentColorProvider> registry;

  /// Registers the wildcard default provider like upstream
  /// `DefaultDocumentColorProviderFeature`
  /// (`colorProvider.register('*', new DefaultDocumentColorProvider(...))`).
  ///
  /// The selector is the same `'*'` string registration upstream uses (and
  /// that `textualHighlightProvider.ts:86` uses for the textual highlight
  /// provider): `LanguageSelector.language('*')` scores 5 for every candidate
  /// language (`languageSelector.ts:54-56`), so the default provider is
  /// selected on the candidate path even when the port has no `documentUri`
  /// for the document. The previous `LanguageSelector.pattern(RegExp('.*'))`
  /// hack matched the legacy language-id-only `matches`, but its `pattern`
  /// filter scores against the candidate's fs path (`languageSelector.ts:
  /// 108-126`) and returned 0 for a null URI — dropping the default provider
  /// from `ordered(model)` entirely.
  ///
  /// The registry only ranks providers by priority, so the wildcard provider
  /// takes the lowest priority and sorts after every language-specific
  /// provider. That preserves the ordering `_findColorData` relies on: the
  /// reversed `ordered(model)` loop reaches the default provider last and only
  /// uses it as a fallback.
  MonacoDisposable registerDefaultDocumentColorProvider() => registry.register(
    selector: const LanguageSelector.language('*'),
    provider: const DefaultDocumentColorProvider(),
    priority: -1,
  );

  /// All colors reported for [controller]'s model.
  ///
  /// Port of upstream `_findColorData` with [MonacoDefaultColorDecorators]
  /// (`editor.defaultColorDecorators`):
  ///
  ///  * providers are asked from lowest to highest priority (the reversed
  ///    `colorProviderRegistry.ordered(model)` loop);
  ///  * a [DefaultDocumentColorProvider] is only captured, not asked, unless
  ///    the enablement is [MonacoDefaultColorDecorators.always];
  ///  * when at least one language provider returned an array (`Array.isArray`,
  ///    including an empty one) its colors win and the default provider is
  ///    skipped — the `auto` behavior;
  ///  * otherwise the captured default provider is asked unless the
  ///    enablement is [MonacoDefaultColorDecorators.never]; with no default
  ///    provider the result stays empty.
  Future<List<MonacoColorInformation>> provideColors({
    required MonacoEditorController controller,
    CancellationToken? token,
    MonacoDefaultColorDecorators defaultColorDecorators =
        MonacoDefaultColorDecorators.auto,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<MonacoColorInformation> result = <MonacoColorInformation>[];
    bool validDocumentColorProviderFound = false;
    DefaultDocumentColorProvider? defaultProvider;
    final List<DocumentColorProvider> providers = registry
        .providersForCandidate(controller.languageFeatureCandidate);
    for (int i = providers.length - 1; i >= 0; i--) {
      if (effectiveToken.isCancelled) break;
      final DocumentColorProvider provider = providers[i];
      if (defaultColorDecorators != MonacoDefaultColorDecorators.always &&
          provider is DefaultDocumentColorProvider) {
        defaultProvider = provider;
        continue;
      }
      try {
        final List<MonacoColorInformation>? colors = await provider
            .provideDocumentColors(controller.model, effectiveToken);
        if (colors != null && !effectiveToken.isCancelled) {
          // Upstream pushes `{colorInfo, provider}` for every reported color.
          result.addAll(<MonacoColorInformation>[
            for (final MonacoColorInformation colorInfo in colors)
              MonacoColorInformation(
                range: colorInfo.range,
                color: colorInfo.color,
                provider: provider,
              ),
          ]);
          validDocumentColorProviderFound = true;
        }
      } catch (_) {
        // Upstream `onUnexpectedExternalError(e)` and keeps going.
        continue;
      }
    }
    if (validDocumentColorProviderFound) return result;
    if (defaultProvider != null &&
        defaultColorDecorators != MonacoDefaultColorDecorators.never) {
      final List<MonacoColorInformation>? colors = await defaultProvider
          .provideDocumentColors(controller.model, effectiveToken);
      if (colors != null) {
        result.addAll(<MonacoColorInformation>[
          for (final MonacoColorInformation colorInfo in colors)
            MonacoColorInformation(
              range: colorInfo.range,
              color: colorInfo.color,
              provider: defaultProvider,
            ),
        ]);
      }
      return result;
    }
    return result;
  }

  /// Ask [provider] how to write [colorInfo] back into the document.
  ///
  /// Port of upstream `getColorPresentations(model, colorInfo, provider,
  /// CancellationToken.None)`:
  ///
  ///  * the provider that reported the color (`colorInfo.provider`) or an
  ///    explicitly supplied [provider] is asked first;
  ///  * a provider that cannot spell the color (not a
  ///    [ColorPresentationProvider]) falls back to the default presenter,
  ///    matching upstream's `colorProvider ?? defaultColorProvider` fallback in
  ///    `StandaloneColorPickerParticipant.createColorHover`;
  ///  * `null` results become an empty list (upstream `colorPresentations || []`
  ///    in `createColorHover`).
  Future<List<MonacoColorPresentation>> provideColorPresentations({
    required MonacoEditorController controller,
    required MonacoColorInformation colorInfo,
    DocumentColorProvider? provider,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final DocumentColorProvider? resolvedProvider =
        provider ?? colorInfo.provider;
    if (resolvedProvider is ColorPresentationProvider) {
      final ColorPresentationProvider presentationProvider =
          resolvedProvider as ColorPresentationProvider;
      try {
        final List<MonacoColorPresentation>? presentations =
            await presentationProvider.provideColorPresentations(
              controller.model,
              colorInfo,
              effectiveToken,
            );
        return presentations ?? const <MonacoColorPresentation>[];
      } catch (_) {
        return const <MonacoColorPresentation>[];
      }
    }
    return const DefaultDocumentColorProvider().provideColorPresentationsSync(
      colorInfo,
    );
  }
}
