// Port of upstream `src/vs/editor/common/languages/defaultDocumentColorsComputer.ts`
// (`computeDefaultDocumentColors`): the heuristic scanner behind
// `DefaultDocumentColorProvider`, which reports every hex/rgb/rgba/hsl/hsla
// color literal in a document so the color picker can decorate it.
//
// The TS regular expressions and the capture-group parsing are ported
// verbatim:
//  * The initial validation pass finds candidate literals:
//    `rgb()`/`rgba()`/`hsl()`/`hsla()` calls and `#RGB`/`#RGBA`/`#RRGGBB`/
//    `#RRGGBBAA` hexes that either start a line or follow a quote/whitespace,
//    and that are followed by whitespace, a quote, `;`, `,`, `)` or the end of
//    the line. The trailing guard is what keeps `#add()` / `#add.call()` /
//    `#ffffff-suffix` (issue #261765) from being detected as colors.
//  * The parameter pass re-validates the inside of each call (comma-separated
//    or CSS Level 4 space-separated values, optional `/` alpha separator).
//
// Dart differences (documented):
//  * The upstream source accepts `IDocumentColorComputerTarget` (any object
//    with `getValue`/`positionAt`/`findMatches`); here the interface is
//    [DocumentColorComputerTarget] and [DocumentModelColorTarget] adapts the
//    repository's [Document].
//  * JS `match.values()` + `filter(group => group !== undefined)` become an
//    explicit `group(0..groupCount)` loop that skips `null` captures; a capture
//    group that did not participate in the match is `undefined` in JS and
//    `null` in Dart, so the filtered order (and therefore the `[1]`/`[2]`
//    indexing the TS code relies on) is identical.
//  * `Number(captureGroup)` is `double.tryParse`; `NaN` (falsy in JS) maps to a
//    parse failure. The `parsedNumber === 0 && captureGroup.replace(/\s/g,'')
//    !== ''` guard is kept so a literal `0` (or `-0`) channel is retained.
//  * JS `gm` flags become `multiLine: true`; `\b`, `^`, `$`, lookahead and
//    lookbehind assertions behave the same in Dart's ECMAScript-compatible
//    `RegExp` (verified by the ported tests).
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'color.dart';

/// 1:1: `export interface IDocumentColorComputerTarget`.
abstract interface class DocumentColorComputerTarget {
  /// Full document text.
  String getValue();

  /// Upstream `ITextModel.positionAt`.
  Position positionAt(int offset);

  /// Upstream `ITextModel.findMatches` restricted to a regex.
  List<RegExpMatch> findMatches(RegExp regex);
}

/// Adapts the repository's [Document] to [DocumentColorComputerTarget].
///
/// The document text is snapshotted on construction because one computation
/// must observe a single model version (the providers create a fresh target
/// per request, like upstream's `DefaultDocumentColorProvider` does per
/// `provideDocumentColors` call).
class DocumentModelColorTarget implements DocumentColorComputerTarget {
  DocumentModelColorTarget(this.model) : _value = model.getValue();

  final Document model;
  final String _value;

  @override
  String getValue() => _value;

  @override
  Position positionAt(int offset) => model.getPositionAt(offset);

  @override
  List<RegExpMatch> findMatches(RegExp regex) =>
      regex.allMatches(_value).cast<RegExpMatch>().toList();
}

/// Trailing guard of the upstream hex alternatives
/// (`(?=[\s'";,)]|$)`).
///
/// Built as a string because Dart raw strings cannot contain both quote
/// characters; the value is the literal regex source.
final String _hexLookahead = "[\\s'\";,)]|\$";

/// Upstream `initialValidationRegex` (`gm`).
final RegExp _initialValidationRegex = RegExp(
  <String>[
    // `\b(rgb|rgba|hsl|hsla)(\([0-9\s,.\%\/]*\))`
    '\\b(rgb|rgba|hsl|hsla)(\\([0-9\\s,.\\%\\/]*\\))',
    // `^(#)(hexN)(?=...)` and `(?<=['\s"])(#)(hexN)(?=...)` for N = 3, 4, 6, 8.
    for (final int digits in const <int>[3, 4, 6, 8]) ...<String>[
      '^(#)([A-Fa-f0-9]{$digits})(?=$_hexLookahead)',
      "(?<=['\"\\s])(#)([A-Fa-f0-9]{$digits})(?=$_hexLookahead)",
    ],
  ].join('|'),
  multiLine: true,
);

/// Upstream `regexParameters` for `rgb()`.
final RegExp _rgbParametersRegex = RegExp(
  r'^\(\s*(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9][0-9]|[0-9])\s*[\s,]\s*'
  r'(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9][0-9]|[0-9])\s*[\s,]\s*'
  r'(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9][0-9]|[0-9])\s*\)$',
  multiLine: true,
);

/// Upstream `regexParameters` for `rgba()` (comma or CSS Level 4 ` / ` alpha).
final RegExp _rgbaParametersRegex = RegExp(
  r'^\(\s*(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9][0-9]|[0-9])\s*[\s,]\s*'
  r'(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9][0-9]|[0-9])\s*[\s,]\s*'
  r'(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9][0-9]|[0-9])\s*'
  r'(?:[\s,]|[\s]*\/)\s*'
  r'(0[.][0-9]+|[.][0-9]+|[01][.]|[01])\s*\)$',
  multiLine: true,
);

const String _hslHueAndPercent =
    r'((?:360(?:\.0+)?|(?:36[0]|3[0-5][0-9]|[12][0-9][0-9]|[1-9]?[0-9])'
    r'(?:\.\d+)?))\s*[\s,]\s*(100(?:\.0+)?|\d{1,2}[.]\d*|\d{1,2})%\s*'
    r'[\s,]\s*(100(?:\.0+)?|\d{1,2}[.]\d*|\d{1,2})%';

/// Upstream `regexParameters` for `hsl()`.
final RegExp _hslParametersRegex = RegExp(
  '^\\($_hslHueAndPercent'
  r'\s*\)$',
  multiLine: true,
);

/// Upstream `regexParameters` for `hsla()`.
final RegExp _hslaParametersRegex = RegExp(
  '^\\($_hslHueAndPercent'
  r'\s*(?:[\s,]|[\s]*\/)\s*'
  r'(0[.][0-9]+|[.][0-9]+|[01][.]0*|[01])\s*\)$',
  multiLine: true,
);

/// Upstream `_parseCaptureGroups`: `match.values()` filtered to defined,
/// numeric captures.
List<double> _parseCaptureGroups(RegExpMatch match) {
  final List<double> values = <double>[];
  for (int i = 0; i <= match.groupCount; i++) {
    final String? captureGroup = match.group(i);
    // JS `filter(captureGroup => captureGroup !== undefined)`.
    if (captureGroup == null) continue;
    final double? parsedNumber = double.tryParse(captureGroup);
    // JS `Number(captureGroup)` is NaN (falsy) for non-numeric text.
    if (parsedNumber == null) continue;
    // JS `parsedNumber || parsedNumber === 0 && captureGroup.replace(/\s/g, '') !== ''`.
    if (parsedNumber != 0 || captureGroup.replaceAll(RegExp(r'\s'), '') != '') {
      values.add(parsedNumber);
    }
  }
  return values;
}

/// Upstream `_findRange`.
Range? _findRange(DocumentColorComputerTarget model, RegExpMatch match) {
  final String matched = match.group(0)!;
  final Position startPosition = model.positionAt(match.start);
  return Range(
    startPosition.lineNumber,
    startPosition.column,
    startPosition.lineNumber,
    startPosition.column + matched.length,
  );
}

/// Upstream `_findHexColorInformation`.
MonacoColorInformation? _findHexColorInformation(
  Range? range,
  String hexValue,
) {
  if (range == null) return null;
  final MonacoColor? parsedHexColor = MonacoColorFormat.parse(hexValue);
  if (parsedHexColor == null) return null;
  return MonacoColorInformation(range: range, color: parsedHexColor);
}

/// Upstream `_findRGBColorInformation`.
MonacoColorInformation? _findRGBColorInformation(
  Range? range,
  List<RegExpMatch> matches,
  bool isAlpha,
) {
  if (range == null || matches.length != 1) return null;
  final List<double> parsedRegex = _parseCaptureGroups(matches[0]);
  return MonacoColorInformation(
    range: range,
    color: MonacoColor.fromRgba(
      red: parsedRegex[0].toInt(),
      green: parsedRegex[1].toInt(),
      blue: parsedRegex[2].toInt(),
      alpha: isAlpha ? parsedRegex[3] : 1,
    ),
  );
}

/// Upstream `_findHSLColorInformation`.
MonacoColorInformation? _findHSLColorInformation(
  Range? range,
  List<RegExpMatch> matches,
  bool isAlpha,
) {
  if (range == null || matches.length != 1) return null;
  final List<double> parsedRegex = _parseCaptureGroups(matches[0]);
  final MonacoColor colorEquivalent = MonacoColor.fromHsla(
    parsedRegex[0],
    parsedRegex[1] / 100,
    parsedRegex[2] / 100,
    isAlpha ? parsedRegex[3] : 1,
  );
  return MonacoColorInformation(range: range, color: colorEquivalent);
}

/// Upstream `_findMatches` for the string form.
List<RegExpMatch> _findMatches(String text, RegExp regex) =>
    regex.allMatches(text).cast<RegExpMatch>().toList();

/// Upstream `computeColors`.
List<MonacoColorInformation> _computeColors(DocumentColorComputerTarget model) {
  final List<MonacoColorInformation> result = <MonacoColorInformation>[];
  final List<RegExpMatch> initialValidationMatches = model.findMatches(
    _initialValidationRegex,
  );
  if (initialValidationMatches.isEmpty) return result;

  for (final RegExpMatch initialMatch in initialValidationMatches) {
    // Upstream `initialMatch.filter(captureGroup => captureGroup !== undefined)`.
    final List<String?> initialCaptureGroups = <String?>[
      for (int i = 0; i <= initialMatch.groupCount; i++) initialMatch.group(i),
    ]..removeWhere((String? captureGroup) => captureGroup == null);

    final String? colorScheme = initialCaptureGroups.length > 1
        ? initialCaptureGroups[1]
        : null;
    final String? colorParameters = initialCaptureGroups.length > 2
        ? initialCaptureGroups[2]
        : null;
    // Upstream `if (!colorParameters) continue;` — null and empty are falsy.
    if (colorParameters == null || colorParameters.isEmpty) continue;

    final Range? range = _findRange(model, initialMatch);
    MonacoColorInformation? colorInformation;
    if (colorScheme == 'rgb') {
      colorInformation = _findRGBColorInformation(
        range,
        _findMatches(colorParameters, _rgbParametersRegex),
        false,
      );
    } else if (colorScheme == 'rgba') {
      // Comma-separated (`rgba(255, 0, 0, 0.5)`) and CSS Level 4
      // (`rgba(255 0 0 / 0.5)`).
      colorInformation = _findRGBColorInformation(
        range,
        _findMatches(colorParameters, _rgbaParametersRegex),
        true,
      );
    } else if (colorScheme == 'hsl') {
      colorInformation = _findHSLColorInformation(
        range,
        _findMatches(colorParameters, _hslParametersRegex),
        false,
      );
    } else if (colorScheme == 'hsla') {
      // Comma-separated (`hsla(253, 100%, 50%, 0.5)`) and CSS Level 4
      // (`hsla(253 100% 50% / 0.5)`).
      colorInformation = _findHSLColorInformation(
        range,
        _findMatches(colorParameters, _hslaParametersRegex),
        true,
      );
    } else if (colorScheme == '#') {
      colorInformation = _findHexColorInformation(
        range,
        '$colorScheme$colorParameters',
      );
    }
    if (colorInformation != null) {
      result.add(colorInformation);
    }
  }
  return result;
}

/// Returns every default document color in [model].
///
/// 1:1 port of upstream `computeDefaultDocumentColors`: hex literals validated
/// by their surrounding characters, plus well-formed `rgb()`/`rgba()`/
/// `hsl()`/`hsla()` calls (including CSS Level 4 space-separated syntax).
List<MonacoColorInformation> computeDefaultDocumentColors(
  DocumentColorComputerTarget model,
) => _computeColors(model);

/// Convenience form of [computeDefaultDocumentColors] for a [Document].
List<MonacoColorInformation> computeDocumentColorsForDocument(
  Document document,
) => _computeColors(DocumentModelColorTarget(document));
