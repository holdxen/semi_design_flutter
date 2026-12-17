// CSS document colors and color presentations.
//
// Port of `vscode-css-languageservice`'s `findDocumentColors` /
// `getColorPresentations` (`services/cssNavigation.js`) and the color helpers
// in `languageFacts/colors.js` (the exact implementation Monaco 0.57's CSS
// worker calls).
//
// Supported color values (upstream `getColorValue`):
//   * hex: `#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA` (valid hex digits only);
//   * functions: `rgb()`/`rgba()`, `hsl()`/`hsla()`, `hwb()` with 3 or 4
//     components, legacy comma syntax or modern space/slash syntax,
//     percentages and angle units (`deg`, `rad`, `grad`, `turn`);
//   * named CSS colors from `cssNamedColors` (case-insensitive); `none`,
//     `transparent` and `currentColor` are not reported (matching upstream:
//     `getColorValue` does not consult the color-keyword table).
//
// Documented deviations / limits:
//   * Relative color syntax (`rgb(from ...)`) and non-sRGB color functions
//     (`lab`, `lch`, `oklab`, `oklch`, `color()`) are not recognized — the
//     upstream 6.2.14 data declares them as color functions but
//     `getColorValue` only handles rgb/hsl/hwb.
//   * Out-of-range components are rejected (no color) rather than clamped,
//     matching upstream `getNumericValue` throwing on values outside `[0,1]`.
//   * Function names are matched case-sensitively (`RgB(...)` is not a color),
//     matching upstream's `name === 'rgb'` checks.
//
// Color presentations return the same four entries as upstream, in order:
// `rgb()`/`rgba()`, hex, `hsl()`/`hsla()`, `hwb()`; each replaces the color
// range with its label. Note: the existing `language/color.dart` only defines
// `DocumentColorProvider` (no provider interface for presentations), so the
// presentations are exposed on the language service and provider binding
// helpers, not through a registry provider.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import '../../textbuffer/range.dart';
import 'css_data.dart';
import 'css_formatter.dart' show CssTextEdit;
import 'css_parser.dart';
import 'css_text_document.dart';

/// RGBA color with channels in `[0, 1]`, mirroring upstream `Color`.
class CssColor {
  const CssColor({
    required this.red,
    required this.green,
    required this.blue,
    required this.alpha,
  });

  final double red;
  final double green;
  final double blue;
  final double alpha;

  /// 8-bit channels rounded the way upstream `getColorPresentations` does.
  int get red256 => (red * 255).round();
  int get green256 => (green * 255).round();
  int get blue256 => (blue * 255).round();
  int get alpha256 => (alpha * 255).round();

  bool get isOpaque => alpha == 1;

  @override
  bool operator ==(Object other) =>
      other is CssColor &&
      other.red == red &&
      other.green == green &&
      other.blue == blue &&
      other.alpha == alpha;

  @override
  int get hashCode => Object.hash(red, green, blue, alpha);

  @override
  String toString() => 'CssColor($red, $green, $blue, $alpha)';
}

/// A color value found in a CSS declaration, with its 1-based source range.
class CssColorInformation {
  const CssColorInformation({required this.range, required this.color});

  final Range range;
  final CssColor color;

  @override
  String toString() => 'CssColorInformation($range, $color)';
}

/// One presentation for a color (`getColorPresentations` upstream).
class CssColorPresentation {
  const CssColorPresentation({required this.label, required this.textEdit});

  final String label;
  final CssTextEdit textEdit;

  @override
  String toString() => 'CssColorPresentation($label)';
}

class CssDocumentColors {
  const CssDocumentColors._();

  /// Finds colors in [parseResult]'s AST in source (pre-order) order.
  static List<CssColorInformation> find(CssParseResult parseResult) {
    final CssTextDocument document = parseResult.document;
    final List<CssColorInformation> result = <CssColorInformation>[];

    Range rangeOf(int start, int end) {
      final startPosition = document.positionAt(start);
      final endPosition = document.positionAt(end);
      return Range(
        startPosition.lineNumber,
        startPosition.column,
        endPosition.lineNumber,
        endPosition.column,
      );
    }

    parseResult.stylesheet.walk((CssNode node) {
      if (node is CssFunction) {
        final CssColor? color = _colorFromFunction(node, parseResult.text);
        if (color != null) {
          result.add(
            CssColorInformation(
              range: rangeOf(node.start, node.end),
              color: color,
            ),
          );
        }
        return;
      }
      if (node is CssTerm) {
        // Upstream only resolves colors for terms that are part of a
        // declaration value (`getColorValue` requires a Term parent); named
        // colors in selectors (`:not(red)`), media preludes and keyframe
        // selectors are not colors.
        if (!_hasValueAncestor(node)) return;
        // Function-name identifiers are not values (upstream's parent check).
        if (node.parent is CssFunction) {
          final CssFunction fn = node.parent! as CssFunction;
          if (node.start == fn.start && node.end == fn.nameEnd) return;
        }
        if (node.isHash) {
          final CssColor? color = _colorFromHexTerm(node.value);
          if (color != null) {
            result.add(
              CssColorInformation(
                range: rangeOf(node.start, node.end),
                color: color,
              ),
            );
          }
          return;
        }
        if (node.isIdentifier) {
          final String candidate = node.value.toLowerCase();
          if (candidate == 'none') return;
          final String? hex = cssNamedColors[candidate];
          if (hex != null) {
            final CssColor? color = colorFromHex(hex);
            if (color != null) {
              result.add(
                CssColorInformation(
                  range: rangeOf(node.start, node.end),
                  color: color,
                ),
              );
            }
          }
        }
      }
    });
    return result;
  }

  static bool _hasValueAncestor(CssNode node) {
    CssNode? current = node.parent;
    while (current != null) {
      if (current.type == CssNodeType.value) return true;
      current = current.parent;
    }
    return false;
  }

  /// Color presentations for [color] replacing [range], in upstream order.
  static List<CssColorPresentation> presentations(
    CssColor color,
    Range range,
  ) {
    final int red = color.red256;
    final int green = color.green256;
    final int blue = color.blue256;
    final List<CssColorPresentation> result = <CssColorPresentation>[];

    String rgbLabel;
    if (color.alpha == 1) {
      rgbLabel = 'rgb($red, $green, $blue)';
    } else {
      rgbLabel = 'rgba($red, $green, $blue, ${_jsNumber(color.alpha)})';
    }
    result.add(
      CssColorPresentation(
        label: rgbLabel,
        textEdit: CssTextEdit(range: range, newText: rgbLabel),
      ),
    );

    String hexLabel;
    if (color.alpha == 1) {
      hexLabel =
          '#${_twoDigitHex(red)}${_twoDigitHex(green)}${_twoDigitHex(blue)}';
    } else {
      hexLabel =
          '#${_twoDigitHex(red)}${_twoDigitHex(green)}${_twoDigitHex(blue)}'
          '${_twoDigitHex((color.alpha * 255).round())}';
    }
    result.add(
      CssColorPresentation(
        label: hexLabel,
        textEdit: CssTextEdit(range: range, newText: hexLabel),
      ),
    );

    final _Hsl hsl = _hslFromColor(color);
    String hslLabel;
    if (hsl.alpha == 1) {
      hslLabel =
          'hsl(${hsl.h}, ${(hsl.s * 100).round()}%, ${(hsl.l * 100).round()}%)';
    } else {
      hslLabel =
          'hsla(${hsl.h}, ${(hsl.s * 100).round()}%, '
          '${(hsl.l * 100).round()}%, ${_jsNumber(hsl.alpha)})';
    }
    result.add(
      CssColorPresentation(
        label: hslLabel,
        textEdit: CssTextEdit(range: range, newText: hslLabel),
      ),
    );

    final _Hwb hwb = _hwbFromColor(color);
    String hwbLabel;
    if (hwb.alpha == 1) {
      hwbLabel =
          'hwb(${hwb.h} ${(hwb.w * 100).round()}% ${(hwb.b * 100).round()}%)';
    } else {
      hwbLabel =
          'hwb(${hwb.h} ${(hwb.w * 100).round()}% ${(hwb.b * 100).round()}% '
          '/ ${_jsNumber(hwb.alpha)})';
    }
    result.add(
      CssColorPresentation(
        label: hwbLabel,
        textEdit: CssTextEdit(range: range, newText: hwbLabel),
      ),
    );
    return result;
  }

  // -------------------------------------------------------------------------
  // Parsing.
  // -------------------------------------------------------------------------

  /// Parses an upstream-style hex color string: any string starting with `#`
  /// of length 4, 5, 7 or 9; invalid digits are treated as 0 (upstream
  /// `hexDigit` leniency). Callers that need CSS validity should use
  /// [isValidHexColor].
  static CssColor? colorFromHex(String text) {
    if (text.isEmpty || text.codeUnitAt(0) != 0x23 /* # */) return null;
    int hex(int index) => _hexDigit(text.codeUnitAt(index));
    switch (text.length) {
      case 4:
        return CssColor(
          red: (hex(1) * 0x11) / 255.0,
          green: (hex(2) * 0x11) / 255.0,
          blue: (hex(3) * 0x11) / 255.0,
          alpha: 1,
        );
      case 5:
        return CssColor(
          red: (hex(1) * 0x11) / 255.0,
          green: (hex(2) * 0x11) / 255.0,
          blue: (hex(3) * 0x11) / 255.0,
          alpha: (hex(4) * 0x11) / 255.0,
        );
      case 7:
        return CssColor(
          red: (hex(1) * 0x10 + hex(2)) / 255.0,
          green: (hex(3) * 0x10 + hex(4)) / 255.0,
          blue: (hex(5) * 0x10 + hex(6)) / 255.0,
          alpha: 1,
        );
      case 9:
        return CssColor(
          red: (hex(1) * 0x10 + hex(2)) / 255.0,
          green: (hex(3) * 0x10 + hex(4)) / 255.0,
          blue: (hex(5) * 0x10 + hex(6)) / 255.0,
          alpha: (hex(7) * 0x10 + hex(8)) / 255.0,
        );
      default:
        return null;
    }
  }

  /// Whether [text] is a CSS-valid hex color (`#RGB`, `#RGBA`, `#RRGGBB`,
  /// `#RRGGBBAA` with hex digits only).
  static bool isValidHexColor(String text) {
    final CssColor? parsed = _colorFromHexTerm(text);
    return parsed != null;
  }

  static CssColor? _colorFromHexTerm(String text) {
    if (text.isEmpty || text.codeUnitAt(0) != 0x23) return null;
    final int digits = text.length - 1;
    if (digits != 3 && digits != 4 && digits != 6 && digits != 8) return null;
    for (int i = 1; i < text.length; i++) {
      final int c = text.codeUnitAt(i);
      final bool hex =
          (c >= 0x30 && c <= 0x39) ||
          (c >= 0x61 && c <= 0x66) ||
          (c >= 0x41 && c <= 0x46);
      if (!hex) return null;
    }
    return colorFromHex(text);
  }

  static final RegExp _numericPattern = RegExp(
    r'^([-+]?[0-9]*\.?[0-9]+)(%?)$',
  );
  static final RegExp _anglePattern = RegExp(
    r'^([-+]?[0-9]*\.?[0-9]+)(deg|rad|grad|turn)?$',
  );
  static final RegExp _commentPattern = RegExp(r'/\*[\s\S]*?\*/');

  static CssColor? _colorFromFunction(CssFunction node, String text) {
    final String name = node.name;
    if (name != 'rgb' &&
        name != 'rgba' &&
        name != 'hsl' &&
        name != 'hsla' &&
        name != 'hwb') {
      return null;
    }
    final CssArguments? args = node.arguments;
    if (args == null) return null;
    final String raw = text
        .substring(args.start, args.end)
        .replaceAll(_commentPattern, ' ');
    final List<String> values = raw
        .split(RegExp(r'[\s,/]+'))
        .where((String part) => part.isNotEmpty)
        .toList();
    if (values.length < 3 || values.length > 4) return null;
    try {
      final double alpha = values.length == 4
          ? _getNumericValue(values[3], 1.0)
          : 1.0;
      switch (name) {
        case 'rgb':
        case 'rgba':
          return CssColor(
            red: _getNumericValue(values[0], 255.0),
            green: _getNumericValue(values[1], 255.0),
            blue: _getNumericValue(values[2], 255.0),
            alpha: alpha,
          );
        case 'hsl':
        case 'hsla':
          final double hue = _getAngle(values[0]);
          final double saturation = _getNumericValue(values[1], 100.0);
          final double lightness = _getNumericValue(values[2], 100.0);
          return _colorFromHsl(hue, saturation, lightness, alpha);
        case 'hwb':
          final double hue = _getAngle(values[0]);
          final double white = _getNumericValue(values[1], 100.0);
          final double black = _getNumericValue(values[2], 100.0);
          return _colorFromHwb(hue, white, black, alpha);
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  /// Upstream `getNumericValue`: value divided by [factor] (or 100 when `%`),
  /// which must fall in `[0, 1]`; otherwise the value is not a valid color.
  static double _getNumericValue(String raw, double factor) {
    final RegExpMatch? match = _numericPattern.firstMatch(raw);
    if (match == null) throw const FormatException('not numeric');
    final double value = double.parse(match.group(1)!);
    final double effectiveFactor = match.group(2) == '%' ? 100.0 : factor;
    final double result = value / effectiveFactor;
    if (result < 0 || result > 1) {
      throw const FormatException('out of range');
    }
    return result;
  }

  /// Upstream `getAngle`.
  static double _getAngle(String raw) {
    final RegExpMatch? match = _anglePattern.firstMatch(raw);
    if (match == null) throw const FormatException('not an angle');
    final double value = double.parse(match.group(1)!);
    final String? unit = match.group(2);
    switch (unit) {
      case 'deg':
        return value % 360;
      case 'rad':
        return (value * 180 / 3.141592653589793) % 360;
      case 'grad':
        return (value * 0.9) % 360;
      case 'turn':
        return (value * 360) % 360;
      default:
        return value % 360;
    }
  }

  /// Upstream `colorFromHSL`.
  static CssColor _colorFromHsl(
    double hue,
    double sat,
    double light, [
    double alpha = 1.0,
  ]) {
    final double h = hue / 60.0;
    if (sat == 0) {
      return CssColor(red: light, green: light, blue: light, alpha: alpha);
    }
    double hueToRgb(double t1, double t2, double hue) {
      double value = hue;
      while (value < 0) {
        value += 6;
      }
      while (value >= 6) {
        value -= 6;
      }
      if (value < 1) return (t2 - t1) * value + t1;
      if (value < 3) return t2;
      if (value < 4) return (t2 - t1) * (4 - value) + t1;
      return t1;
    }

    final double t2 = light <= 0.5
        ? light * (sat + 1)
        : light + sat - (light * sat);
    final double t1 = light * 2 - t2;
    return CssColor(
      red: hueToRgb(t1, t2, h + 2),
      green: hueToRgb(t1, t2, h),
      blue: hueToRgb(t1, t2, h - 2),
      alpha: alpha,
    );
  }

  /// Upstream `colorFromHWB`.
  static CssColor _colorFromHwb(
    double hue,
    double white,
    double black, [
    double alpha = 1.0,
  ]) {
    if (white + black >= 1) {
      final double gray = white / (white + black);
      return CssColor(red: gray, green: gray, blue: gray, alpha: alpha);
    }
    final CssColor rgb = _colorFromHsl(hue, 1, 0.5, alpha);
    final double factor = 1 - white - black;
    return CssColor(
      red: rgb.red * factor + white,
      green: rgb.green * factor + white,
      blue: rgb.blue * factor + white,
      alpha: alpha,
    );
  }

  static _Hsl _hslFromColor(CssColor rgba) {
    final double r = rgba.red;
    final double g = rgba.green;
    final double b = rgba.blue;
    final double a = rgba.alpha;
    final double max = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final double min = r < g ? (r < b ? r : b) : (g < b ? g : b);
    int h = 0;
    double s = 0;
    final double l = (min + max) / 2;
    final double chroma = max - min;
    if (chroma > 0) {
      final double rawS = l <= 0.5
          ? chroma / (2 * l)
          : chroma / (2 - (2 * l));
      s = rawS > 1 ? 1 : rawS;
      double rawH;
      if (max == r) {
        rawH = (g - b) / chroma + (g < b ? 6 : 0);
      } else if (max == g) {
        rawH = (b - r) / chroma + 2;
      } else {
        rawH = (r - g) / chroma + 4;
      }
      rawH *= 60;
      h = rawH.round();
    }
    return _Hsl(h: h, s: s, l: l, alpha: a);
  }

  static _Hwb _hwbFromColor(CssColor rgba) {
    final _Hsl hsl = _hslFromColor(rgba);
    final double min = rgba.red < rgba.green
        ? (rgba.red < rgba.blue ? rgba.red : rgba.blue)
        : (rgba.green < rgba.blue ? rgba.green : rgba.blue);
    final double max = rgba.red > rgba.green
        ? (rgba.red > rgba.blue ? rgba.red : rgba.blue)
        : (rgba.green > rgba.blue ? rgba.green : rgba.blue);
    return _Hwb(h: hsl.h, w: min, b: 1 - max, alpha: hsl.alpha);
  }

  static String _twoDigitHex(int n) {
    final String hex = n.toRadixString(16);
    return hex.length != 2 ? '0$hex' : hex;
  }

  /// JavaScript-style number formatting (`0` not `0.0`, shortest round trip),
  /// matching upstream's template-string interpolation of alpha values.
  static String _jsNumber(double value) {
    if (value == value.truncateToDouble() && value.isFinite) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  static int _hexDigit(int charCode) {
    const int digit0 = 48;
    const int digit9 = 57;
    const int upperA = 65;
    const int lowerA = 97;
    const int lowerF = 102;
    if (charCode < digit0) return 0;
    if (charCode <= digit9) return charCode - digit0;
    if (charCode < lowerA) charCode += lowerA - upperA;
    if (charCode >= lowerA && charCode <= lowerF) {
      return charCode - lowerA + 10;
    }
    return 0;
  }
}

class _Hsl {
  const _Hsl({
    required this.h,
    required this.s,
    required this.l,
    required this.alpha,
  });

  final int h;
  final double s;
  final double l;
  final double alpha;
}

class _Hwb {
  const _Hwb({
    required this.h,
    required this.w,
    required this.b,
    required this.alpha,
  });

  final int h;
  final double w;
  final double b;
  final double alpha;
}
