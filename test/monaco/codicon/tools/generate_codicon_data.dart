// Generates lib/src/monaco/codicon/codicon_data.dart from:
//
//   * the vendored VS Code HEAD codicon mapping snapshots
//     (`test/monaco/codicon/fixtures/vscode-head/codiconsLibrary.ts` and
//     `codicons.ts`), including `codiconsDerived`;
//   * the upstream `codicon-modifiers.css` fixture;
//   * the cmap of the bundled `assets/fonts/codicon.ttf`.
//
// Run from the package root:
//   dart run test/monaco/codicon/tools/generate_codicon_data.dart
//
// The generated Dart file is checked in. `codicon_mapping_test.dart` parses the
// same fixtures with its own independent parser, checks the font cmap, and
// compares every name/code point pair, so the generator is not trusted on its
// own.
//
// Mapping policy (see `assets/fonts/README.md`):
//
//   * HEAD `Codicon` is the source of truth for names and code points. Derived
//     entries override library entries by identifier, exactly like the upstream
//     object spread.
//   * Only names whose code point has a glyph in the bundled font are exposed
//     through `codiconCodepoints` / `codiconIcons`, so every mapped code point
//     can actually render. HEAD names without a glyph are recorded in
//     `codiconUnavailableCodepoints` and are never mapped to a rendering glyph.
//   * Glyphs in the font that are not reachable from the HEAD mapping are
//     recorded in `codiconFontOnlyCodepoints`.
import 'dart:io';

import '../ttf_cmap.dart';

const String _libraryTsPath =
    'test/monaco/codicon/fixtures/vscode-head/codiconsLibrary.ts';
const String _derivedTsPath =
    'test/monaco/codicon/fixtures/vscode-head/codicons.ts';
const String _modifiersCssPath =
    'test/monaco/codicon/fixtures/codicon-modifiers.css';
const String _outputPath = 'lib/src/monaco/codicon/codicon_data.dart';

const String _fontAsset = 'assets/fonts/codicon.ttf';

/// Snapshots are from this VS Code commit (`codiconsLibrary.ts` +
/// `codicons.ts`); see `fixtures/vscode-head/SOURCE.md`.
const String _vscodeHeadCommit = 'bfbf12b35b9';

/// The bundled font is `@vscode/codicons` 0.0.46-51, the build that VS Code
/// HEAD (`bfbf12b35b9`, `"@vscode/codicons": "^0.0.46-51"`) copies into its
/// tree. It covers `U+EA60..U+ECFB` (659 cmap code points), so the font no
/// longer has a gap against the HEAD mapping.
const String _fontSourcePackage = '@vscode/codicons@0.0.46-51';

final RegExp _registerCall = RegExp(
  r"(\w+)\s*:\s*register\(\s*'([^']+)'\s*,\s*(0x[0-9a-fA-F]+|'[^']+'|\d+)\s*\)",
);
final RegExp _spinName = RegExp(
  r'\.codicon-([a-zA-Z0-9-]+)\.codicon-modifier-spin',
);
final RegExp _plainName = RegExp(r'\.codicon-([a-zA-Z0-9-]+)(?:::before)?$');

void main() {
  final _HeadReference head = _parseHeadMapping();
  final Set<int> fontCodePoints = readTtfGlyphMap(
    File(_fontAsset).readAsBytesSync(),
  ).keys.toSet();

  final List<String> headNames = head.codePoints.keys.toList()..sort();
  final List<String> availableNames = headNames
      .where((String name) => fontCodePoints.contains(head.codePoints[name]))
      .toList(growable: false);
  final List<String> unavailableNames = headNames
      .where((String name) => !fontCodePoints.contains(head.codePoints[name]))
      .toList(growable: false);

  final Set<int> headCodePoints = head.codePoints.values.toSet();
  final Set<int> availableCodePoints = <int>{
    for (final String name in availableNames) head.codePoints[name]!,
  };
  final Set<int> unavailableCodePoints = <int>{
    for (final String name in unavailableNames) head.codePoints[name]!,
  };
  final Set<int> fontOnlyCodePoints = fontCodePoints.difference(headCodePoints);
  final bool fontOnlyIsLegacyGitFetch =
      fontOnlyCodePoints.length == 1 && fontOnlyCodePoints.contains(0xecb2);

  // Every mapped code point must have a real glyph in the bundled font.
  if (availableCodePoints.any((int cp) => !fontCodePoints.contains(cp))) {
    throw StateError('Internal error: mapped code point without a glyph');
  }
  if (unavailableCodePoints.any(fontCodePoints.contains)) {
    throw StateError(
      'Internal error: code point marked unavailable has a font glyph',
    );
  }
  if (availableCodePoints.length + unavailableCodePoints.length !=
      headCodePoints.length) {
    throw StateError('Internal error: HEAD code point partition is incomplete');
  }

  final String modifiersCss = File(_modifiersCssPath).readAsStringSync();
  final Set<String> defaultSpinUpstream = <String>{};
  final Set<String> modifierSpinUpstream = <String>{};
  for (final RegExpMatch block in RegExp(
    r'([^{}]+)\{([^{}]*)\}',
  ).allMatches(modifiersCss)) {
    final String selectors = block.group(1)!;
    final String body = block.group(2)!;
    if (!body.contains('codicon-spin')) {
      continue;
    }
    for (final String rawSelector in selectors.split(',')) {
      final String selector = rawSelector.trim();
      final RegExpMatch? spinMatch = _spinName.firstMatch(selector);
      if (spinMatch != null) {
        modifierSpinUpstream.add(spinMatch.group(1)!);
        continue;
      }
      final RegExpMatch? plainMatch = _plainName.firstMatch(selector);
      if (plainMatch != null && selector.startsWith('.codicon-')) {
        defaultSpinUpstream.add(plainMatch.group(1)!);
      }
    }
  }
  if (defaultSpinUpstream.isEmpty || modifierSpinUpstream.isEmpty) {
    throw StateError('Could not parse spin selectors from $_modifiersCssPath');
  }
  final Set<String> availableNameSet = availableNames.toSet();
  final List<String> defaultSpinNames =
      defaultSpinUpstream.where(availableNameSet.contains).toList()..sort();
  final List<String> modifierSpinNames =
      modifierSpinUpstream.where(availableNameSet.contains).toList()..sort();
  final Set<int> defaultSpinCodePoints = <int>{
    for (final String name in defaultSpinNames) head.codePoints[name]!,
  };
  final Set<int> modifierSpinCodePoints = <int>{
    for (final String name in modifierSpinNames) head.codePoints[name]!,
  };
  final List<String> unmappedSpinNames = <String>{
    ...defaultSpinUpstream,
    ...modifierSpinUpstream,
  }.where((String name) => !availableNameSet.contains(name)).toList()..sort();

  final Map<int, List<String>> namesByCodePoint = <int, List<String>>{};
  for (final String name in availableNames) {
    namesByCodePoint
        .putIfAbsent(head.codePoints[name]!, () => <String>[])
        .add(name);
  }
  final Map<int, List<String>> unavailableNamesByCodePoint =
      <int, List<String>>{};
  for (final String name in unavailableNames) {
    unavailableNamesByCodePoint
        .putIfAbsent(head.codePoints[name]!, () => <String>[])
        .add(name);
  }

  final int aliasGroups = namesByCodePoint.values
      .where((List<String> names) => names.length > 1)
      .length;
  final int aliasNames = availableNames.length - namesByCodePoint.keys.length;
  final StringBuffer out = StringBuffer();
  out.writeln('// GENERATED FILE - DO NOT EDIT BY HAND.');
  out.writeln('//');
  out.writeln('// Generated from:');
  out.writeln('//   $_libraryTsPath');
  out.writeln('//   $_derivedTsPath');
  out.writeln('//   $_modifiersCssPath');
  out.writeln('//   $_fontAsset (cmap)');
  out.writeln('// by test/monaco/codicon/tools/generate_codicon_data.dart.');
  out.writeln('//');
  out.writeln('// Name/code point source: VS Code HEAD $_vscodeHeadCommit');
  out.writeln(
    '// (`codiconsLibrary` + `codiconsDerived`, derived overrides applied).',
  );
  out.writeln(
    '// Font source: $_fontSourcePackage, the build VS Code HEAD copies',
  );
  out.writeln('// into src/vs/base/browser/ui/codicons/codicon/codicon.ttf.');
  out.writeln('// Provenance and licensing: assets/fonts/README.md.');
  out.writeln('//');
  out.writeln(
    '// HEAD: ${head.identifiers} identifiers, ${headNames.length} names, '
    '${headCodePoints.length} code points',
  );
  out.writeln(
    '// (library: ${head.libraryEntries} identifiers, derived: '
    '${head.derivedEntries}).',
  );
  out.writeln(
    '// Font: ${fontCodePoints.length} cmap code points; '
    '${fontOnlyCodePoints.length} font-only glyph '
    '(${_codePointRange(fontOnlyCodePoints)}).',
  );
  out.writeln(
    '// Renderable mapping: ${availableNames.length} names / '
    '${availableCodePoints.length} code points',
  );
  out.writeln(
    '// ($aliasGroups alias groups sharing a glyph, $aliasNames alias names).',
  );
  if (unavailableNames.isEmpty) {
    out.writeln(
      '// Unavailable in font: none (every HEAD code point has a glyph).',
    );
  } else {
    out.writeln(
      '// Unavailable in font: ${unavailableNames.length} names / '
      '${unavailableCodePoints.length} code points',
    );
    out.writeln('// (${_codePointRange(unavailableCodePoints)}).');
  }
  out.writeln(
    '// Derived overrides: ${head.overriddenIdentifiers.join(', ')}; '
    'name collisions: ${head.nameCollisions.join(', ')}.',
  );
  out.writeln();
  out.writeln("import 'package:flutter/widgets.dart' show IconData;");
  out.writeln();
  out.writeln('/// Font family registered for codicons in `pubspec.yaml`.');
  out.writeln("const String codiconFontFamily = 'codicon';");
  out.writeln();
  out.writeln('/// Package that ships the codicon font.');
  out.writeln('///');
  out.writeln('/// Flutter registers fonts declared by a dependency under');
  out.writeln(
    '/// `packages/<package>/<family>`, so `IconData.fontPackage` must be set for',
  );
  out.writeln(
    '/// consuming applications (and for the package\'s own example app) to',
  );
  out.writeln('/// resolve [codiconFontFamily].');
  out.writeln("const String codiconFontPackage = 'semi_design_flutter';");
  out.writeln();
  out.writeln(
    '/// Runtime family name Flutter resolves for this package\'s font:',
  );
  out.writeln('/// `packages/semi_design_flutter/codicon`.');
  out.writeln(
    "const String codiconPackagedFontFamily = 'packages/semi_design_flutter/codicon';",
  );
  out.writeln();
  out.writeln(
    '/// Default codicon font size in logical pixels (upstream CSS uses 16px/1).',
  );
  out.writeln('const double codiconDefaultSize = 16.0;');
  out.writeln();
  out.writeln('/// Complete VS Code HEAD name -> code point mapping.');
  out.writeln('///');
  out.writeln(
    '/// Derived entries from `codiconsDerived` override library entries by',
  );
  out.writeln(
    '/// identifier, exactly like the upstream `Codicon` object spread. This map',
  );
  out.writeln(
    '/// contains all ${headNames.length} HEAD names / ${headCodePoints.length} code points.',
  );
  if (unavailableNames.isEmpty) {
    out.writeln(
      '/// Every entry has a glyph in the bundled font; [codiconCodepoints]',
    );
    out.writeln('/// mirrors this map for the renderable subset.');
  } else {
    out.writeln(
      '/// It includes the ${unavailableNames.length} names whose code points have no',
    );
    out.writeln(
      '/// glyph in the bundled font; use [codiconCodepoints] for the renderable',
    );
    out.writeln('/// subset.');
  }
  out.writeln('const Map<String, int> codiconHeadCodepoints = <String, int>{');
  for (final String name in headNames) {
    out.writeln("  '$name': 0x${head.codePoints[name]!.toRadixString(16)},");
  }
  out.writeln('};');
  out.writeln();
  out.writeln(
    '/// Renderable icon name -> code point for the bundled font, in alphabetical',
  );
  out.writeln('/// order.');
  out.writeln('///');
  out.writeln(
    '/// Only VS Code HEAD names whose code point has a real glyph in',
  );
  out.writeln(
    '/// `$_fontAsset` are included (${availableNames.length} names / ${availableCodePoints.length} unique',
  );
  out.writeln('/// code points), so no value in this map can render as tofu.');
  out.writeln('///');
  out.writeln(
    '/// Alias names that share a glyph appear as separate entries with the same',
  );
  out.writeln(
    '/// code point (for example `add`, `plus`, `gist-new` and `repo-create`).',
  );
  if (unavailableNames.isEmpty) {
    out.writeln(
      '/// Every VS Code HEAD name is present here (nothing is omitted).',
    );
  } else {
    out.writeln(
      '/// HEAD names omitted here are listed in [codiconUnavailableCodepoints].',
    );
  }
  out.writeln('const Map<String, int> codiconCodepoints = <String, int>{');
  for (final String name in availableNames) {
    out.writeln("  '$name': 0x${head.codePoints[name]!.toRadixString(16)},");
  }
  out.writeln('};');
  out.writeln();
  out.writeln('/// VS Code HEAD names that have no glyph in the bundled font.');
  out.writeln('///');
  if (unavailableNames.isEmpty) {
    out.writeln(
      '/// Empty for the bundled `@vscode/codicons@0.0.46-51` font: every HEAD',
    );
    out.writeln(
      '/// name has a glyph, so nothing is excluded from [codiconCodepoints] /',
    );
    out.writeln('/// [codiconIcons]. The API is kept for diagnostics and for');
    out.writeln('/// font downgrades.');
  } else {
    out.writeln(
      '/// ${unavailableNames.length} names (${unavailableCodePoints.length} code points, '
      '${_codePointRange(unavailableCodePoints)}) are known to HEAD but are not',
    );
    out.writeln(
      '/// covered by the bundled font. Rendering them would produce',
    );
    out.writeln(
      '/// tofu, so they are excluded from [codiconCodepoints] / [codiconIcons]:',
    );
    out.writeln(
      '/// `Codicon.byName` returns `null` and `CodiconIcon` uses its fallback.',
    );
  }
  out.writeln(
    'const Map<String, int> codiconUnavailableCodepoints = <String, int>{',
  );
  for (final String name in unavailableNames) {
    out.writeln("  '$name': 0x${head.codePoints[name]!.toRadixString(16)},");
  }
  out.writeln('};');
  out.writeln();
  if (unavailableNames.isEmpty) {
    out.writeln(
      '/// VS Code HEAD names missing from the bundled font (empty).',
    );
  } else {
    out.writeln(
      '/// The ${unavailableNames.length} VS Code HEAD names missing from the bundled font,',
    );
    out.writeln('/// in alphabetical order.');
  }
  out.writeln(
    'const List<String> codiconUnavailableNames = <String>[${_quotedList(unavailableNames)}];',
  );
  out.writeln();
  out.writeln(
    '/// Code points present in the bundled font but not reachable from the HEAD',
  );
  out.writeln('/// name mapping.');
  if (fontOnlyIsLegacyGitFetch) {
    out.writeln('///');
    out.writeln(
      '/// The single entry `U+ECB2` is the old `git-fetch` glyph from',
    );
    out.writeln(
      '/// `@vscode/codicons@0.0.46-22`; VS Code HEAD re-registers `git-fetch`',
    );
    out.writeln('/// at `U+EC1D` (`repo-fetch`) in `codiconsDerived`.');
  } else if (fontOnlyCodePoints.isNotEmpty) {
    out.writeln('///');
    out.writeln(
      '/// ${fontOnlyCodePoints.length} font glyph(s) are not reachable from the HEAD',
    );
    out.writeln('/// name mapping.');
  }
  out.writeln(
    'const List<int> codiconFontOnlyCodepoints = <int>[${_codePointList(fontOnlyCodePoints)}];',
  );
  out.writeln();
  out.writeln(
    '/// Upstream icon name -> [IconData] using the `codicon` font family.',
  );
  out.writeln('///');
  out.writeln(
    '/// Only renderable names are present (see [codiconCodepoints]). Values are',
  );
  out.writeln(
    '/// the same const instances exposed as `Codicon.<identifier>`.',
  );
  out.writeln('const Map<String, IconData> codiconIcons = <String, IconData>{');
  for (final String name in availableNames) {
    out.writeln("  '$name': Codicon.${head.canonicalIdentifier[name]!},");
  }
  out.writeln('};');
  out.writeln();
  out.writeln(
    '/// Code point -> all renderable icon names that map to it, in alphabetical',
  );
  out.writeln('/// order.');
  out.writeln(
    'const Map<int, List<String>> codiconNamesByCodepoint = <int, List<String>>{',
  );
  for (final int codePoint in namesByCodePoint.keys.toList()..sort()) {
    final List<String> group = namesByCodePoint[codePoint]!;
    out.writeln(
      "  0x${codePoint.toRadixString(16)}: <String>[${_quotedList(group)}],",
    );
  }
  out.writeln('};');
  out.writeln();
  out.writeln(
    '/// Code point -> canonical [IconData] (the alphabetically first name).',
  );
  out.writeln(
    'const Map<int, IconData> codiconIconsByCodepoint = <int, IconData>{',
  );
  for (final int codePoint in namesByCodePoint.keys.toList()..sort()) {
    final String canonical = namesByCodePoint[codePoint]!.first;
    out.writeln(
      "  0x${codePoint.toRadixString(16)}: Codicon.${head.canonicalIdentifier[canonical]!},",
    );
  }
  out.writeln('};');
  out.writeln();
  out.writeln(
    '/// Code point -> unavailable HEAD names, in alphabetical order.',
  );
  out.writeln(
    'const Map<int, List<String>> codiconUnavailableNamesByCodepoint = <int, List<String>>{',
  );
  for (final int codePoint
      in unavailableNamesByCodePoint.keys.toList()..sort()) {
    final List<String> group = unavailableNamesByCodePoint[codePoint]!;
    out.writeln(
      "  0x${codePoint.toRadixString(16)}: <String>[${_quotedList(group)}],",
    );
  }
  out.writeln('};');
  out.writeln();
  out.writeln(
    '/// Names whose glyph spins by default, like `.codicon-loading` in upstream',
  );
  out.writeln('/// `codicon-modifiers.css` (only renderable names).');
  out.writeln(
    'const Set<String> codiconDefaultSpinNames = <String>{${_quotedList(defaultSpinNames)}};',
  );
  out.writeln();
  out.writeln(
    '/// Names that spin when the upstream `codicon-modifier-spin` class is applied',
  );
  out.writeln('/// (only renderable names).');
  out.writeln(
    'const Set<String> codiconModifierSpinNames = <String>{${_quotedList(modifierSpinNames)}};',
  );
  out.writeln();
  out.writeln('/// Code points of [codiconDefaultSpinNames].');
  out.writeln(
    'const Set<int> codiconDefaultSpinCodepoints = <int>{${_codePointList(defaultSpinCodePoints)}};',
  );
  out.writeln();
  out.writeln('/// Code points of [codiconModifierSpinNames].');
  out.writeln(
    'const Set<int> codiconModifierSpinCodepoints = <int>{${_codePointList(modifierSpinCodePoints)}};',
  );
  out.writeln();
  if (unmappedSpinNames.isNotEmpty) {
    out.writeln(
      '// Upstream codicon-modifiers.css also names '
      '${unmappedSpinNames.map((String n) => '`$n`').join(', ')},',
    );
    out.writeln(
      '// which does not exist in VS Code HEAD and is therefore not mapped.',
    );
    out.writeln();
  }
  out.writeln('/// The codicon icon set exposed by this package.');
  out.writeln('///');
  out.writeln(
    '/// This is a data/constant class in the same spirit as Flutter\'s `Icons`:',
  );
  out.writeln(
    '/// use `Codicon.<name>` (for example `Codicon.add`) or `Codicon.byName`.',
  );
  out.writeln(
    '/// To render an icon with size, color, semantics and modifiers, use',
  );
  out.writeln('/// `CodiconIcon` from `codicon_widget.dart`.');
  out.writeln('///');
  if (unavailableNames.isEmpty) {
    out.writeln(
      '/// Renderable names follow VS Code HEAD `Codicon` identifiers, and the',
    );
    out.writeln('/// bundled font covers every one of them. The diagnostic');
    out.writeln(
      '/// [codiconUnavailableCodepoints] / [codiconUnavailableNames] lists are',
    );
    out.writeln('/// empty.');
  } else {
    out.writeln(
      '/// Renderable names follow VS Code HEAD `Codicon` identifiers but only',
    );
    out.writeln(
      '/// include glyphs present in the bundled font. Names that HEAD knows but',
    );
    out.writeln(
      '/// the font lacks are tracked in [codiconUnavailableCodepoints] and',
    );
    out.writeln('/// [codiconUnavailableNames].');
  }
  out.writeln('abstract final class Codicon {');
  out.writeln('  const Codicon._();');
  out.writeln();
  out.writeln('  /// Font family name: [codiconFontFamily].');
  out.writeln('  static const String fontFamily = codiconFontFamily;');
  out.writeln();
  out.writeln('  /// Font package: [codiconFontPackage].');
  out.writeln('  static const String fontPackage = codiconFontPackage;');
  out.writeln();
  out.writeln(
    '  /// All ${availableNames.length} renderable name -> [IconData] entries',
  );
  out.writeln('  /// (`codiconIcons`).');
  out.writeln('  static const Map<String, IconData> icons = codiconIcons;');
  out.writeln();
  out.writeln(
    '  /// All ${availableNames.length} renderable name -> code point entries',
  );
  out.writeln('  /// (`codiconCodepoints`).');
  out.writeln(
    '  static const Map<String, int> codepoints = codiconCodepoints;',
  );
  out.writeln();
  out.writeln(
    '  /// All ${headNames.length} VS Code HEAD name -> code point entries.',
  );
  out.writeln('  ///');
  out.writeln(
    '  /// Unlike [codepoints] this includes names with no glyph in the bundled',
  );
  out.writeln('  /// font; use it for diagnostics, not for rendering.');
  out.writeln(
    '  static const Map<String, int> headCodepoints = codiconHeadCodepoints;',
  );
  out.writeln();
  out.writeln(
    '  /// All ${availableCodePoints.length} renderable code point -> canonical',
  );
  out.writeln('  /// [IconData] entries.');
  out.writeln(
    '  static const Map<int, IconData> iconsByCodepoint = codiconIconsByCodepoint;',
  );
  out.writeln();
  out.writeln(
    '  /// VS Code HEAD names that have no glyph in the bundled font',
  );
  if (unavailableNames.isEmpty) {
    out.writeln('  /// (empty: every HEAD name has a glyph).');
  } else {
    out.writeln('  /// (${unavailableNames.length} names).');
  }
  out.writeln(
    '  static const Map<String, int> unavailableCodepoints = codiconUnavailableCodepoints;',
  );
  out.writeln();
  if (unavailableNames.isEmpty) {
    out.writeln(
      '  /// VS Code HEAD names missing from the bundled font (empty).',
    );
  } else {
    out.writeln(
      '  /// The ${unavailableNames.length} VS Code HEAD names missing from the bundled font.',
    );
  }
  out.writeln(
    '  static const List<String> unavailableNames = codiconUnavailableNames;',
  );
  out.writeln();
  out.writeln(
    '  /// Font code points not reachable through the HEAD name mapping',
  );
  if (fontOnlyIsLegacyGitFetch) {
    out.writeln('  /// (`U+ECB2`).');
  } else if (fontOnlyCodePoints.isEmpty) {
    out.writeln('  /// (none).');
  } else {
    out.writeln('  /// (${_codePointRange(fontOnlyCodePoints)}).');
  }
  out.writeln(
    '  static const List<int> fontOnlyCodepoints = codiconFontOnlyCodepoints;',
  );
  out.writeln();
  out.writeln(
    '  /// All ${availableNames.length} renderable icon names in alphabetical order.',
  );
  out.writeln(
    '  static List<String> get names => codiconIcons.keys.toList(growable: false);',
  );
  out.writeln();
  out.writeln(
    '  /// All ${headNames.length} VS Code HEAD icon names in alphabetical order.',
  );
  out.writeln(
    '  static List<String> get headNames => codiconHeadCodepoints.keys.toList(growable: false);',
  );
  out.writeln();
  for (final String name in availableNames) {
    final String canonical = head.canonicalIdentifier[name]!;
    final int cp = head.codePoints[name]!;
    final List<String> group = namesByCodePoint[cp]!;
    final bool isAlias = group.length > 1 && group.first != name;
    final String aliasNote = isAlias ? ' Alias of `${group.first}`.' : '';
    out.writeln(
      '  /// `$name` (`U+${cp.toRadixString(16).toUpperCase()}`).$aliasNote',
    );
    out.writeln('  static const IconData $canonical = IconData(');
    out.writeln('    0x${cp.toRadixString(16)},');
    out.writeln('    fontFamily: codiconFontFamily,');
    out.writeln('    fontPackage: codiconFontPackage,');
    out.writeln('  );');
    out.writeln();
    for (final String aliasIdentifier
        in head.extraIdentifiers[name] ?? const <String>[]) {
      out.writeln('  /// Upstream identifier `$aliasIdentifier` for `$name`');
      out.writeln('  /// (`U+${cp.toRadixString(16).toUpperCase()}`).');
      out.writeln('  static const IconData $aliasIdentifier = $canonical;');
      out.writeln();
    }
  }
  out.writeln(
    '  /// Returns the renderable [IconData] for [name], or `null` when [name] is',
  );
  out.writeln('  /// unknown or has no glyph in the bundled font.');
  out.writeln('  ///');
  out.writeln(
    '  /// Lookup is exact (aliases are separate keys); see [aliasesOf] to find',
  );
  out.writeln(
    '  /// other names for the same glyph and [headCodepointOf] to inspect',
  );
  out.writeln('  /// HEAD names that are missing from the font.');
  out.writeln('  static IconData? byName(String name) => codiconIcons[name];');
  out.writeln();
  out.writeln(
    '  /// Returns the renderable code point for [name], or `null` when [name] is',
  );
  out.writeln('  /// unknown or has no glyph in the bundled font.');
  out.writeln(
    '  static int? codepointOf(String name) => codiconCodepoints[name];',
  );
  out.writeln();
  out.writeln(
    '  /// Returns the VS Code HEAD code point for [name], or `null` when [name]',
  );
  out.writeln(
    '  /// is not a HEAD codicon (including names missing from the font).',
  );
  out.writeln(
    '  static int? headCodepointOf(String name) => codiconHeadCodepoints[name];',
  );
  out.writeln();
  out.writeln(
    '  /// Whether [name] is a VS Code HEAD codicon with no glyph in the bundled',
  );
  out.writeln('  /// font.');
  out.writeln(
    '  static bool isUnavailable(String name) => codiconUnavailableCodepoints.containsKey(name);',
  );
  out.writeln();
  out.writeln(
    '  /// Returns the HEAD code point for an unavailable [name], or `null` when',
  );
  out.writeln('  /// [name] is unknown or renderable.');
  out.writeln(
    '  static int? unavailableCodepointOf(String name) => codiconUnavailableCodepoints[name];',
  );
  out.writeln();
  out.writeln(
    '  /// Returns a canonical [IconData] for [codePoint], or `null` when no',
  );
  out.writeln('  /// renderable glyph uses it.');
  out.writeln(
    '  static IconData? byCodepoint(int codePoint) => codiconIconsByCodepoint[codePoint];',
  );
  out.writeln();
  out.writeln('  /// Whether [name] is a renderable key of [codiconIcons].');
  out.writeln(
    '  static bool hasIcon(String name) => codiconIcons.containsKey(name);',
  );
  out.writeln();
  out.writeln(
    '  /// Whether [codePoint] belongs to a renderable mapped glyph.',
  );
  out.writeln(
    '  static bool hasCodepoint(int codePoint) => codiconIconsByCodepoint.containsKey(codePoint);',
  );
  out.writeln();
  out.writeln(
    '  /// Whether [codePoint] belongs to a HEAD name missing from the bundled',
  );
  out.writeln('  /// font.');
  out.writeln(
    '  static bool isUnavailableCodepoint(int codePoint) => codiconUnavailableNamesByCodepoint.containsKey(codePoint);',
  );
  out.writeln();
  out.writeln(
    '  /// All renderable names mapped to [codePoint], in alphabetical order.',
  );
  out.writeln('  static List<String> namesForCodepoint(int codePoint) =>');
  out.writeln('      codiconNamesByCodepoint[codePoint] ?? const <String>[];');
  out.writeln();
  out.writeln(
    '  /// All unavailable HEAD names for [codePoint], in alphabetical order.',
  );
  out.writeln(
    '  static List<String> unavailableNamesForCodepoint(int codePoint) =>',
  );
  out.writeln(
    '      codiconUnavailableNamesByCodepoint[codePoint] ?? const <String>[];',
  );
  out.writeln();
  out.writeln(
    '  /// Other renderable names that resolve to the same glyph as [name].',
  );
  out.writeln('  ///');
  out.writeln(
    '  /// Returns an empty list for unknown names, names missing from the font,',
  );
  out.writeln('  /// and names without aliases.');
  out.writeln('  static List<String> aliasesOf(String name) {');
  out.writeln('    final int? codePoint = codiconCodepoints[name];');
  out.writeln('    if (codePoint == null) {');
  out.writeln('      return const <String>[];');
  out.writeln('    }');
  out.writeln('    return codiconNamesByCodepoint[codePoint]!');
  out.writeln('        .where((String alias) => alias != name)');
  out.writeln('        .toList(growable: false);');
  out.writeln('  }');
  out.writeln();
  out.writeln(
    '  /// Whether [icon] is a codicon glyph that spins by default (`loading`',
  );
  out.writeln('  /// and its derived alias `tree-item-loading`).');
  out.writeln('  static bool isDefaultSpin(IconData icon) =>');
  out.writeln('      icon.fontFamily == codiconFontFamily &&');
  out.writeln('      codiconDefaultSpinCodepoints.contains(icon.codePoint);');
  out.writeln();
  out.writeln(
    '  /// Whether [icon] is a glyph upstream spins when `codicon-modifier-spin`',
  );
  out.writeln('  /// is applied (`gear`, `loading`, `sync`).');
  out.writeln('  static bool isModifierSpin(IconData icon) =>');
  out.writeln('      icon.fontFamily == codiconFontFamily &&');
  out.writeln('      codiconModifierSpinCodepoints.contains(icon.codePoint);');
  out.writeln('}');

  File(_outputPath).writeAsStringSync(out.toString());
  // Keep the generated file `dart format` clean so analyze/format checks pass
  // right after regeneration.
  final ProcessResult format = Process.runSync(
    Platform.resolvedExecutable,
    <String>['format', _outputPath],
    workingDirectory: Directory.current.path,
  );
  if (format.exitCode != 0) {
    stderr.write(format.stderr);
    exitCode = format.exitCode;
    return;
  }
  stdout.writeln(
    'Wrote $_outputPath: ${availableNames.length} renderable names / '
    '${availableCodePoints.length} code points, '
    '${unavailableNames.length} HEAD names missing from font, '
    '${fontOnlyCodePoints.length} font-only glyph, '
    '${headNames.length} HEAD names / ${headCodePoints.length} HEAD code points.',
  );
}

class _Entry {
  const _Entry(this.identifier, this.name, this.codePoint);

  final String identifier;
  final String name;
  final int codePoint;
}

class _HeadReference {
  _HeadReference({
    required this.entries,
    required this.overriddenIdentifiers,
    required this.nameCollisions,
    required this.libraryEntries,
    required this.derivedEntries,
  });

  final Map<String, _Entry> entries;
  final List<String> overriddenIdentifiers;
  final List<String> nameCollisions;
  final int libraryEntries;
  final int derivedEntries;

  int get identifiers => entries.length;

  late final Map<String, int> codePoints = () {
    final Map<String, int> result = <String, int>{};
    final Map<String, Set<int>> seen = <String, Set<int>>{};
    for (final _Entry entry in entries.values) {
      result[entry.name] = entry.codePoint;
      seen.putIfAbsent(entry.name, () => <int>{}).add(entry.codePoint);
    }
    for (final MapEntry<String, Set<int>> conflict in seen.entries) {
      if (conflict.value.length > 1) {
        throw StateError(
          'Conflicting code points for ${conflict.key}: ${conflict.value}',
        );
      }
    }
    return result;
  }();

  late final Map<String, List<String>> _identifiersByName = () {
    final Map<String, List<String>> result = <String, List<String>>{};
    for (final _Entry entry in entries.values) {
      result.putIfAbsent(entry.name, () => <String>[]).add(entry.identifier);
    }
    return result;
  }();

  late final Map<String, String> canonicalIdentifier = () {
    final Map<String, String> result = <String, String>{};
    for (final String name in codePoints.keys) {
      final List<String> identifiers = _identifiersByName[name]!;
      final String camel = _camelCase(name);
      if (identifiers.contains(camel)) {
        result[name] = camel;
      } else if (identifiers.length == 1) {
        result[name] = identifiers.single;
      } else {
        final List<String> sorted = identifiers.toList()..sort();
        result[name] = sorted.first;
      }
    }
    return result;
  }();

  late final Map<String, List<String>> extraIdentifiers = () {
    final Map<String, List<String>> result = <String, List<String>>{};
    for (final String name in codePoints.keys) {
      final String canonical = canonicalIdentifier[name]!;
      final List<String> extras =
          _identifiersByName[name]!
              .where((String identifier) => identifier != canonical)
              .toList()
            ..sort();
      if (extras.isNotEmpty) {
        result[name] = extras;
      }
    }
    return result;
  }();
}

_HeadReference _parseHeadMapping() {
  final String librarySource = File(_libraryTsPath).readAsStringSync();
  final String derivedSource = File(_derivedTsPath).readAsStringSync();
  final String libraryBlock = _extractObject(librarySource, 'codiconsLibrary');
  final String derivedBlock = _extractObject(derivedSource, 'codiconsDerived');

  final Map<String, _Entry> library = <String, _Entry>{};
  final Map<String, int> registeredByName = <String, int>{};
  final List<String> libraryOrder = <String>[];
  for (final RegExpMatch match in _registerCall.allMatches(libraryBlock)) {
    final String identifier = match.group(1)!;
    final String name = match.group(2)!;
    final int codePoint = _parseNumericLiteral(match.group(3)!);
    if (library.containsKey(identifier)) {
      throw StateError('Duplicate library identifier: $identifier');
    }
    if (registeredByName.containsKey(name)) {
      throw StateError('Duplicate library name: $name');
    }
    library[identifier] = _Entry(identifier, name, codePoint);
    registeredByName[name] = codePoint;
    libraryOrder.add(identifier);
  }
  if (library.isEmpty) {
    throw StateError('No register() entries found in $_libraryTsPath');
  }
  if (libraryOrder.length != 764) {
    throw StateError(
      'Expected 764 library entries in $_libraryTsPath, got ${libraryOrder.length}',
    );
  }

  final List<_Entry> derived = <_Entry>[];
  final Map<String, _Entry> derivedByIdentifier = <String, _Entry>{};
  for (final RegExpMatch match in _registerCall.allMatches(derivedBlock)) {
    final String identifier = match.group(1)!;
    final String name = match.group(2)!;
    final String rawValue = match.group(3)!;
    int codePoint;
    if (rawValue.startsWith('0x')) {
      codePoint = _parseNumericLiteral(rawValue);
    } else if (rawValue.startsWith("'")) {
      final String referencedName = rawValue.substring(1, rawValue.length - 1);
      final int? referenced = registeredByName[referencedName];
      if (referenced == null) {
        throw StateError(
          'Derived $identifier references unknown codicon $referencedName',
        );
      }
      codePoint = referenced;
    } else {
      codePoint = int.parse(rawValue);
    }
    final _Entry entry = _Entry(identifier, name, codePoint);
    derived.add(entry);
    derivedByIdentifier[identifier] = entry;
    registeredByName[name] = codePoint;
  }
  if (derived.isEmpty) {
    throw StateError('No derived register() entries found in $_derivedTsPath');
  }
  if (derived.length != 32) {
    throw StateError(
      'Expected 32 derived entries in $_derivedTsPath, got ${derived.length}',
    );
  }

  // Upstream `Codicon = { ...codiconsLibrary, ...codiconsDerived }`.
  final Map<String, _Entry> entries = Map<String, _Entry>.of(library);
  final Set<String> libraryNames = <String>{
    for (final _Entry entry in library.values) entry.name,
  };
  final List<String> overriddenIdentifiers = <String>[];
  for (final _Entry entry in derived) {
    if (entries.containsKey(entry.identifier)) {
      overriddenIdentifiers.add(entry.identifier);
    }
    entries[entry.identifier] = entry;
  }
  final List<String> nameCollisions =
      derived
          .map((_Entry entry) => entry.name)
          .where(libraryNames.contains)
          .toList()
        ..sort();

  // Reject a derived entry that would silently change a name's code point via
  // a *different* identifier; same-identifier overrides are handled above.
  final Map<String, Set<int>> nameValues = <String, Set<int>>{};
  for (final _Entry entry in entries.values) {
    nameValues.putIfAbsent(entry.name, () => <int>{}).add(entry.codePoint);
  }
  final List<String> conflicts =
      nameValues.entries
          .where((MapEntry<String, Set<int>> entry) => entry.value.length > 1)
          .map((MapEntry<String, Set<int>> entry) => entry.key)
          .toList()
        ..sort();
  if (conflicts.isNotEmpty) {
    throw StateError('Conflicting code points for names: $conflicts');
  }

  return _HeadReference(
    entries: entries,
    overriddenIdentifiers: overriddenIdentifiers,
    nameCollisions: nameCollisions,
    libraryEntries: library.length,
    derivedEntries: derived.length,
  );
}

int _parseNumericLiteral(String literal) {
  if (literal.startsWith('0x') || literal.startsWith('0X')) {
    return int.parse(literal.substring(2), radix: 16);
  }
  return int.parse(literal);
}

String _extractObject(String source, String constantName) {
  final RegExpMatch? match = RegExp(
    '$constantName\\s*=\\s*\\{(.*?)\\}\\s*as const',
    dotAll: true,
  ).firstMatch(source);
  if (match == null) {
    throw StateError('Could not find `$constantName = { ... } as const`');
  }
  return match.group(1)!;
}

String _camelCase(String name) {
  final List<String> parts = name.split('-');
  final StringBuffer buffer = StringBuffer(parts.first);
  for (final String part in parts.skip(1)) {
    if (part.isNotEmpty) {
      buffer
        ..write(part[0].toUpperCase())
        ..write(part.substring(1));
    }
  }
  return buffer.toString();
}

String _quotedList(List<String> values) =>
    values.map((String v) => "'$v'").join(', ');

String _codePointList(Iterable<int> values) {
  final List<int> sorted = values.toList()..sort();
  return sorted.map((int v) => '0x${v.toRadixString(16)}').join(', ');
}

String _codePointRange(Iterable<int> values) {
  final List<int> sorted = values.toList()..sort();
  if (sorted.isEmpty) {
    return 'none';
  }
  String format(int cp) => 'U+${cp.toRadixString(16).toUpperCase()}';
  if (sorted.length == 1) {
    return format(sorted.single);
  }
  return '${format(sorted.first)}..${format(sorted.last)}';
}
