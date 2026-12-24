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
// Language-specific contexts (wave141) follow the upstream AST for
// CSS/SCSS/LESS:
//   * SCSS map keys: named identifiers are `ListEntry.key` terms upstream and
//     are *not* colors; hex keys still are (`(red: 1, #fff: 2)` -> only
//     `#fff`); identifiers inside parenthesized keys/functions still are;
//   * LESS lookup identifiers (`@map[red]`) are `Identifier` under a plain
//     `Node`, not a `Term`, so they are not colors;
//   * SCSS/LESS parameter defaults (`$a: red`), named mixin/function argument
//     values (`@include foo($a: green)`) and `@content(red)` arguments are
//     walked from color-only subtrees (`CssNode.colorOnlyChildren`) that
//     mirror upstream's value nodes; LESS guard conditions
//     (`when (@a = red)`) and SCSS module `with ($x: red)` config values are
//     ordinary AST children since wave153 (`LessGuard` under selectors,
//     `ModuleConfiguration` under `@use`/`@forward`);
//   * `@media` / `@container` feature values: direct feature value
//     identifiers are `MediaFeature` children upstream (not colors), while
//     hex values, color functions, parenthesized values (`(color: (red))`)
//     and function arguments (`rgb(red, 0, 0)`) are colors;
//   * `@supports (color: red)` parses a real `Declaration` -> `Expression`
//     upstream, so named colors are reported; nested conditions like
//     `((color: red))` are discarded upstream and report nothing;
//   * unquoted attribute-selector values (`[href=red]`, `[href=#fff]`,
//     `[href=rgb(1, 2, 3)]`) are `Term` values upstream and are colors;
//     quoted strings are not, and the attribute name is not.
//
// The shared parser flattens upstream's `Function` / nested-parenthesis /
// `ListEntry` shapes in media features and attribute selectors, so those
// value regions are scanned from source text (`_scanTextColors`) with the
// upstream identifier boundaries, comment/string/`url()` skipping and
// media-feature identifier rule.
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
//   * wave148 closes the CSS media-feature range forms (`(color = #fff)`),
//     nested media conditions (`((color: #fff))`, `(not (color: #fff))`) and
//     `@container` preludes by scanning the feature / container text with
//     the upstream MediaFeature identifier rule; the media query children
//     skip the `and`/`or`/`not`/`only` keywords upstream does not create.
//   * wave150 closes the last color recovery deviations: `css_map_like`
//     (colon-in-parentheses recovery, `color: (red: 1); background: (blue)`)
//     and invalid attribute-selector hash recovery (`[href=#GGG]` /
//     `[href=#12]`) now follow upstream's failed-operation / missing-brace
//     recovery and lose the following declaration. All 217 color fixtures in
//     `upstream_scss_less_selection_colors_reference.json` are covered parity.
//
// Color presentations return the same four entries as upstream, in order:
// `rgb()`/`rgba()`, hex, `hsl()`/`hsla()`, `hwb()`; each replaces the color
// range with its label. Note: the existing `language/color.dart` only defines
// `DocumentColorProvider` (no provider interface for presentations), so the
// presentations are exposed on the language service and provider binding
// helpers, not through a registry provider.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'css_data.dart';
import 'css_formatter.dart' show CssTextEdit;
import 'css_language_mode.dart' show CssLanguage;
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
  ///
  /// Walks the shared AST (`stylesheet.children`) plus the SCSS/LESS
  /// color-only subtrees (`CssNode.colorOnlyChildren`: parameter defaults,
  /// named arguments, `@content(...)` arguments and
  /// `@media`/`@container`/`@supports` prelude values; selector guards and
  /// module config values are regular children since wave153).
  /// Candidates are collected with their absolute offsets and ordered by
  /// start offset, which reproduces upstream `stylesheet.accept` pre-order
  /// for every modeled node (upstream wrappers such as `Expression`,
  /// `BinaryExpression` or `Term` never produce a color candidate at a later
  /// offset than their first leaf).
  ///
  /// Upstream `getColorValue` rules reproduced here:
  ///   * `HexColorValue` always resolves (valid `#RGB`/`#RGBA`/`#RRGGBB`/
  ///     `#RRGGBBAA` only);
  ///   * `Function` resolves `rgb`/`rgba`/`hsl`/`hsla`/`hwb` (case-sensitive
  ///     names) from its argument text;
  ///   * `Identifier` resolves a named color only when its parent is a
  ///     `Term` — so selectors, property names and media-feature value
  ///     identifiers are not colors, while unquoted attribute-selector
  ///     values, guard conditions and `@supports` declaration values are —
  ///     and not when the `Term` is the key of a map entry
  ///     (`(red: 1)`, SCSS maps) or a LESS lookup identifier
  ///     (`@map[red]`);
  ///   * media/container feature values: direct identifiers are
  ///     `MediaFeature` children upstream (not colors), while hex values,
  ///     color functions, parenthesized values (`(color: (red))`) and
  ///     function arguments (`rgb(red, 0, 0)`) are colors. Those values are
  ///     scanned from source text because the shared parser flattens the
  ///     upstream `MediaFeature` / `Function` shapes there.
  static List<CssColorInformation> find(CssParseResult parseResult) {
    final CssTextDocument document = parseResult.document;
    final String text = parseResult.text;
    final List<({int start, int end, CssColor color})> found =
        <({int start, int end, CssColor color})>[];

    void add(int start, int end, CssColor color) {
      if (start < 0 || end > text.length || start >= end) return;
      found.add((start: start, end: end, color: color));
    }

    void visit(CssNode node) {
      if (node is CssValueExpression) {
        final int scanMode = _preludeValueScanMode(node);
        if (scanMode != 0) {
          // `@media` / `@container` feature value (scanMode 1: upstream
          // direct feature identifiers are not colors) or `@supports`
          // declaration value (scanMode 2: named colors are reported). The
          // shared CSS parser flattens the upstream `Function` / nested
          // parenthesis shape in these preludes, so scan the value text.
          _scanTextColors(
            text,
            node.start,
            node.end,
            mediaFeature: scanMode == 1,
            depth: 0,
            add: add,
          );
          return;
        }
      }
      if (node is CssFunction) {
        final CssColor? color = _colorFromFunction(node, text);
        if (color != null) {
          add(node.start, node.end, color);
        }
        // Function arguments may contain named / hex / nested colors too.
      }
      if (node is CssTerm) {
        // Upstream only resolves named colors for Identifiers whose parent is
        // a Term; the shared parser only creates value terms in value-like
        // contexts (declaration values, expression trees, media/attribute
        // values handled separately), so require a value ancestor.
        if (!_hasValueAncestor(node)) return;
        if (node.isHash) {
          final CssColor? color = _colorFromHexTerm(node.value);
          if (color != null) add(node.start, node.end, color);
          return;
        }
        if (node.isIdentifier) {
          // Upstream `ListEntry.key` map keys and LESS lookup identifiers are
          // not color candidates (see `CssTerm.isMapKey` /
          // `CssTerm.isLookupIdentifier`).
          if (node.isMapKey || node.isLookupIdentifier) return;
          // Function-name identifiers are not values (upstream's parent check).
          if (node.parent is CssFunction) {
            final CssFunction fn = node.parent! as CssFunction;
            if (node.start == fn.start && node.end == fn.nameEnd) return;
          }
          final String candidate = node.value.toLowerCase();
          if (candidate == 'none') return;
          final String? hex = cssNamedColors[candidate];
          if (hex != null) {
            final CssColor? color = colorFromHex(hex);
            if (color != null) add(node.start, node.end, color);
          }
        }
        return;
      }
      if (node.type == CssNodeType.attributeSelector) {
        _scanAttributeSelector(node, text, add);
      }
      if (parseResult.language == CssLanguage.css &&
          node.type == CssNodeType.mediaFeature &&
          node.parent?.type == CssNodeType.mediaQuery &&
          node.children.every((CssNode child) => child is! CssDeclaration)) {
        // Range-form (`(color = #fff)`) and nested-condition
        // (`((color: (red)))`, `(not (color: #fff))`) media features have no
        // `Declaration -> Expression` child in the CSS parser. Scan their
        // parenthesized text with the upstream MediaFeature value rules: an
        // identifier that is a direct feature value is not a color, while
        // hex values, color functions, parenthesized values and function
        // arguments are. `depth: -1` offsets the condition parenthesis layer
        // so `(color: red)` inside an enclosing condition stays a direct
        // feature value while an extra `(red)` is reported.
        final int innerStart = text.codeUnitAt(node.start) == 0x28
            ? node.start + 1
            : node.start;
        final int innerEnd = node.end > innerStart &&
                text.codeUnitAt(node.end - 1) == 0x29
            ? node.end - 1
            : node.end;
        _scanTextColors(
          text,
          innerStart,
          innerEnd,
          mediaFeature: true,
          depth: -1,
          minDepth: -1,
          add: add,
        );
      }
      if (parseResult.language == CssLanguage.css &&
          node is CssAtRule &&
          node.kind == CssAtRuleKind.container &&
          node.prelude != null) {
        // The CSS parser keeps the `@container` prelude as flat terms; scan
        // each top-level parenthesized condition's inner text like a
        // `MediaFeature` value (direct identifiers skipped, hex/functions,
        // parenthesized values and function arguments reported).
        final CssNode prelude = node.prelude!;
        int depth = 0;
        int groupStart = -1;
        for (int i = prelude.start; i < prelude.end; i++) {
          final int c = text.codeUnitAt(i);
          if (c == 0x22 || c == 0x27) {
            i = _skipString(text, i, prelude.end) - 1;
            continue;
          }
          if (c == 0x28) {
            if (depth == 0) groupStart = i + 1;
            depth++;
          } else if (c == 0x29 && depth > 0) {
            depth--;
            if (depth == 0 && groupStart >= 0) {
              _scanTextColors(
                text,
                groupStart,
                i,
                mediaFeature: true,
                depth: 0,
                add: add,
              );
              groupStart = -1;
            }
          }
        }
      }
      for (final CssNode child in node.children) {
        visit(child);
      }
      for (final CssNode extra in node.colorOnlyChildren) {
        visit(extra);
      }
    }

    visit(parseResult.stylesheet);
    found.sort((a, b) => a.start.compareTo(b.start));
    return <CssColorInformation>[
      for (final ({int start, int end, CssColor color}) c in found)
        CssColorInformation(
          range: _rangeOf(document, c.start, c.end),
          color: c.color,
        ),
    ];
  }

  static Range _rangeOf(CssTextDocument document, int start, int end) {
    final Position startPosition = document.positionAt(start);
    final Position endPosition = document.positionAt(end);
    return Range(
      startPosition.lineNumber,
      startPosition.column,
      endPosition.lineNumber,
      endPosition.column,
    );
  }

  static bool _hasValueAncestor(CssNode node) {
    CssNode? current = node.parent;
    while (current != null) {
      if (current.type == CssNodeType.value) return true;
      current = current.parent;
    }
    return false;
  }

  /// Classifies a value expression that belongs to an at-rule prelude:
  ///
  ///   * `0` — ordinary declaration/expression value;
  ///   * `1` — `@media` / `@container` feature value: the SCSS/LESS parser
  ///     stores captured prelude expressions under a synthetic `mediaFeature`
  ///     node (`expr.parent` = wrapper, wrapper has no parent); the CSS parser
  ///     nests `value` under `declaration` under `mediaFeature`. Upstream
  ///     direct feature value identifiers are `MediaFeature` children (not
  ///     colors);
  ///   * `2` — `@supports` declaration value (CSS parser uses the same
  ///     `mediaFeature` node shape, but upstream parses a real `Declaration`
  ///     -> `Expression`, so named colors are reported).
  static int _preludeValueScanMode(CssValueExpression expr) {
    final CssNode? parent = expr.parent;
    if (parent == null) return 0;
    if (parent.type == CssNodeType.mediaFeature) {
      return parent.parent == null ? 1 : 0;
    }
    if (parent.type != CssNodeType.declaration) return 0;
    final CssNode? feature = parent.parent;
    if (feature == null || feature.type != CssNodeType.mediaFeature) {
      return 0;
    }
    CssNode? ancestor = feature.parent;
    while (ancestor != null) {
      if (ancestor is CssAtRule) {
        return ancestor.kind == CssAtRuleKind.supports ? 2 : 1;
      }
      ancestor = ancestor.parent;
    }
    return 1;
  }

  /// Scans an attribute selector's value (`[href=red]`, `[href="red"]`,
  /// `[href=#fff]`, `[href=rgb(1, 2, 3)]`) for colors. Upstream parses the
  /// unquoted value as a `BinaryExpression` -> `Term` -> expression, so named
  /// colors, hex values and color functions are reported while quoted strings
  /// are not; the attribute *name* is an `Identifier` (not a `Term`).
  static void _scanAttributeSelector(
    CssNode node,
    String text,
    void Function(int start, int end, CssColor color) add,
  ) {
    final int start = node.start;
    final int end = node.end;
    if (end <= start + 2 || text.codeUnitAt(start) != 0x5B) return;
    int opEnd = -1;
    for (int i = start + 1; i < end - 1; i++) {
      if (text.codeUnitAt(i) == 0x3D /* = */) {
        opEnd = i + 1;
        break;
      }
    }
    if (opEnd < 0) return;
    _scanTextColors(
      text,
      opEnd,
      end - 1,
      mediaFeature: false,
      depth: 0,
      add: add,
    );
  }

  static bool _isIdentChar(int c) {
    return (c >= 0x30 && c <= 0x39) ||
        (c >= 0x41 && c <= 0x5A) ||
        (c >= 0x61 && c <= 0x7A) ||
        c == 0x5F ||
        c == 0x2D ||
        c == 0x5C ||
        c >= 0x80;
  }

  /// Index after the closing quote of the string starting at [i], or [limit]
  /// when unterminated.
  static int _skipString(String text, int i, int limit) {
    final int quote = text.codeUnitAt(i);
    i++;
    while (i < limit) {
      final int c = text.codeUnitAt(i);
      if (c == 0x5C /* \ */) {
        i += 2;
        continue;
      }
      if (c == quote) return i + 1;
      i++;
    }
    return limit;
  }

  /// Index of the `)` matching the `(` at [openIndex], or -1.
  static int _findMatchingParen(String text, int openIndex, int limit) {
    int depth = 0;
    int i = openIndex;
    while (i < limit) {
      final int c = text.codeUnitAt(i);
      if (c == 0x22 || c == 0x27) {
        i = _skipString(text, i, limit);
        continue;
      }
      if (c == 0x2F && i + 1 < limit && text.codeUnitAt(i + 1) == 0x2A) {
        final int close = text.indexOf('*/', i + 2);
        i = close < 0 || close + 2 > limit ? limit : close + 2;
        continue;
      }
      if (c == 0x2F && i + 1 < limit && text.codeUnitAt(i + 1) == 0x2F) {
        final int nl = text.indexOf('\n', i + 2);
        i = nl < 0 || nl > limit ? limit : nl + 1;
        continue;
      }
      if (c == 0x28) depth++;
      if (c == 0x29) {
        depth--;
        if (depth == 0) return i;
      }
      i++;
    }
    return -1;
  }

  /// Scans `text[start..end)` for color candidates, mirroring upstream
  /// `getColorValue` on the flat text shapes the port keeps for media /
  /// container feature values and attribute-selector values.
  ///
  ///   * strings and comments are skipped (`url(...)` arguments are skipped
  ///     too: upstream parses them as URI literals, not values);
  ///   * color functions are recognized only when the name is adjacent to
  ///     `(` (upstream `_parseFunction` rejects whitespace), and their
  ///     arguments are scanned recursively for nested colors;
  ///   * hex tokens must be exactly `#RGB`/`#RGBA`/`#RRGGBB`/`#RRGGBBAA`;
  ///   * named colors follow the upstream identifier boundary and the
  ///     `mediaFeature` rule: in a media/container feature value a named
  ///     identifier is a color only inside parentheses or function arguments
  ///     (`(color: (red))`, `rgb(red, 0, 0)`), never at the feature value's
  ///     top level (`(color: red)`).
  static void _scanTextColors(
    String text,
    int start,
    int end, {
    required bool mediaFeature,
    required int depth,
    required void Function(int start, int end, CssColor color) add,
    int minDepth = 0,
  }) {
    int i = start;
    final int limit = text.length < end ? text.length : end;
    while (i < limit) {
      final int c = text.codeUnitAt(i);
      if (c == 0x2F && i + 1 < limit && text.codeUnitAt(i + 1) == 0x2A) {
        final int close = text.indexOf('*/', i + 2);
        i = close < 0 || close + 2 > limit ? limit : close + 2;
        continue;
      }
      if (c == 0x2F && i + 1 < limit && text.codeUnitAt(i + 1) == 0x2F) {
        final int nl = text.indexOf('\n', i + 2);
        i = nl < 0 || nl > limit ? limit : nl + 1;
        continue;
      }
      if (c == 0x22 || c == 0x27) {
        i = _skipString(text, i, limit);
        continue;
      }
      if (c == 0x28) {
        depth++;
        i++;
        continue;
      }
      if (c == 0x29) {
        if (depth > minDepth) depth--;
        i++;
        continue;
      }
      if (c == 0x23) {
        int j = i + 1;
        while (j < limit && _isIdentChar(text.codeUnitAt(j))) {
          j++;
        }
        final String token = text.substring(i, j);
        final CssColor? color = _colorFromHexTerm(token);
        if (color != null) add(i, j, color);
        i = j > i + 1 ? j : i + 1;
        continue;
      }
      if (_isIdentChar(c)) {
        int j = i + 1;
        while (j < limit && _isIdentChar(text.codeUnitAt(j))) {
          j++;
        }
        final String token = text.substring(i, j);
        if (j < limit && text.codeUnitAt(j) == 0x28 /* ( */) {
          final int close = _findMatchingParen(text, j, limit);
          if (close < 0) {
            i = j;
            continue;
          }
          final String lower = token.toLowerCase();
          final bool isUrl = lower == 'url' || lower == 'url-prefix';
          if (!isUrl) {
            final CssColor? color = _colorFromFunctionName(
              token,
              text.substring(j + 1, close),
            );
            if (color != null) add(i, close + 1, color);
            _scanTextColors(
              text,
              j + 1,
              close,
              mediaFeature: mediaFeature,
              depth: depth + 1,
              minDepth: minDepth,
              add: add,
            );
          }
          i = close + 1;
          continue;
        }
        final String candidate = token.toLowerCase();
        if (candidate != 'none' &&
            (!mediaFeature || depth > 0)) {
          final String? hex = cssNamedColors[candidate];
          if (hex != null) {
            final CssColor? color = colorFromHex(hex);
            if (color != null) add(i, j, color);
          }
        }
        i = j;
        continue;
      }
      i++;
    }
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
    final CssArguments? args = node.arguments;
    if (args == null) return null;
    return _colorFromFunctionName(
      node.name,
      text.substring(args.start, args.end),
    );
  }

  /// Upstream `getColorValue` for a `Function` node: only the exact
  /// (case-sensitive) rgb/rgba/hsl/hsla/hwb names resolve; [rawArgs] is the
  /// text between the parentheses (comments are stripped, matching the
  /// upstream AST where comments are not children).
  static CssColor? _colorFromFunctionName(String name, String rawArgs) {
    if (name != 'rgb' &&
        name != 'rgba' &&
        name != 'hsl' &&
        name != 'hsla' &&
        name != 'hwb') {
      return null;
    }
    final String raw = rawArgs.replaceAll(_commentPattern, ' ');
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
