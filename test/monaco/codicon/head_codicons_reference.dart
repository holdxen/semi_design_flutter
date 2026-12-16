import 'dart:io';
import 'dart:typed_data';

import 'ttf_cmap.dart';

/// One `register('<name>', <value>)` entry from the vendored VS Code HEAD
/// snapshots.
class CodiconReferenceEntry {
  const CodiconReferenceEntry(this.identifier, this.name, this.codePoint);

  final String identifier;
  final String name;
  final int codePoint;

  @override
  String toString() =>
      '$identifier -> $name (U+${codePoint.toRadixString(16)})';
}

/// Independent parser for the vendored VS Code HEAD mapping snapshots
/// (`fixtures/vscode-head/codiconsLibrary.ts` and `codicons.ts`).
///
/// It deliberately does not import `codicon_data.dart` or the generator: the
/// tests compare the generated Dart data against this parsed reference.
class HeadCodiconReference {
  HeadCodiconReference._({
    required this.libraryEntries,
    required this.derivedEntries,
    required this.libraryCodePoints,
    required this.headCodePoints,
    required this.identifiersByName,
    required this.overriddenIdentifiers,
    required this.nameCollisions,
  });

  factory HeadCodiconReference.load() {
    final String librarySource = File(
      'test/monaco/codicon/fixtures/vscode-head/codiconsLibrary.ts',
    ).readAsStringSync();
    final String derivedSource = File(
      'test/monaco/codicon/fixtures/vscode-head/codicons.ts',
    ).readAsStringSync();
    return HeadCodiconReference.parse(librarySource, derivedSource);
  }

  factory HeadCodiconReference.parse(
    String librarySource,
    String derivedSource,
  ) {
    final RegExp register = RegExp(
      r"(\w+)\s*:\s*register\(\s*'([^']+)'\s*,\s*(0x[0-9a-fA-F]+|'[^']+'|\d+)\s*\)",
    );
    final String libraryBlock = _extractObject(
      librarySource,
      'codiconsLibrary',
    );
    final String derivedBlock = _extractObject(
      derivedSource,
      'codiconsDerived',
    );

    final List<CodiconReferenceEntry> libraryEntries =
        <CodiconReferenceEntry>[];
    final Map<String, CodiconReferenceEntry> libraryByIdentifier =
        <String, CodiconReferenceEntry>{};
    final Map<String, int> libraryCodePoints = <String, int>{};
    final Map<String, int> registeredByName = <String, int>{};
    for (final RegExpMatch match in register.allMatches(libraryBlock)) {
      final CodiconReferenceEntry entry = CodiconReferenceEntry(
        match.group(1)!,
        match.group(2)!,
        _parseLiteral(match.group(3)!),
      );
      if (libraryByIdentifier.containsKey(entry.identifier)) {
        throw StateError('Duplicate library identifier ${entry.identifier}');
      }
      if (libraryCodePoints.containsKey(entry.name)) {
        throw StateError('Duplicate library name ${entry.name}');
      }
      libraryByIdentifier[entry.identifier] = entry;
      libraryCodePoints[entry.name] = entry.codePoint;
      registeredByName[entry.name] = entry.codePoint;
      libraryEntries.add(entry);
    }

    final List<CodiconReferenceEntry> derivedEntries =
        <CodiconReferenceEntry>[];
    final Map<String, CodiconReferenceEntry> derivedByIdentifier =
        <String, CodiconReferenceEntry>{};
    for (final RegExpMatch match in register.allMatches(derivedBlock)) {
      final String identifier = match.group(1)!;
      final String name = match.group(2)!;
      final String raw = match.group(3)!;
      int codePoint;
      if (raw.startsWith('0x')) {
        codePoint = _parseLiteral(raw);
      } else if (raw.startsWith("'")) {
        final String referenced = raw.substring(1, raw.length - 1);
        final int? value = registeredByName[referenced];
        if (value == null) {
          throw StateError(
            'Derived $identifier references unknown codicon $referenced',
          );
        }
        codePoint = value;
      } else {
        codePoint = int.parse(raw);
      }
      final CodiconReferenceEntry entry = CodiconReferenceEntry(
        identifier,
        name,
        codePoint,
      );
      derivedEntries.add(entry);
      derivedByIdentifier[identifier] = entry;
      // Mirrors `register`: later entries can be referenced by name.
      registeredByName[name] = codePoint;
    }

    // `Codicon = { ...codiconsLibrary, ...codiconsDerived }`, keyed by
    // identifier, so a derived entry replaces a library entry with the same
    // identifier.
    final Map<String, CodiconReferenceEntry> effective =
        Map<String, CodiconReferenceEntry>.of(libraryByIdentifier);
    for (final CodiconReferenceEntry entry in derivedEntries) {
      effective[entry.identifier] = entry;
    }

    final Map<String, int> headCodePoints = <String, int>{};
    final Map<String, List<String>> identifiersByName =
        <String, List<String>>{};
    for (final CodiconReferenceEntry entry in effective.values) {
      identifiersByName
          .putIfAbsent(entry.name, () => <String>[])
          .add(entry.identifier);
      final int? previous = headCodePoints[entry.name];
      if (previous != null && previous != entry.codePoint) {
        throw StateError('Conflicting code points for ${entry.name}');
      }
      headCodePoints[entry.name] = entry.codePoint;
    }

    final Set<String> libraryNames = libraryCodePoints.keys.toSet();
    final Set<String> libraryIdentifiers = libraryByIdentifier.keys.toSet();
    return HeadCodiconReference._(
      libraryEntries: libraryEntries,
      derivedEntries: derivedEntries,
      libraryCodePoints: libraryCodePoints,
      headCodePoints: headCodePoints,
      identifiersByName: identifiersByName,
      overriddenIdentifiers: derivedByIdentifier.keys
          .where(libraryIdentifiers.contains)
          .toSet(),
      nameCollisions: derivedByIdentifier.values
          .map((CodiconReferenceEntry entry) => entry.name)
          .where(libraryNames.contains)
          .toSet(),
    );
  }

  final List<CodiconReferenceEntry> libraryEntries;
  final List<CodiconReferenceEntry> derivedEntries;

  /// Library name -> code point before `codiconsDerived` overrides.
  final Map<String, int> libraryCodePoints;

  /// Effective `Codicon` name -> code point (789 names in HEAD).
  final Map<String, int> headCodePoints;

  /// Effective name -> identifiers that register it (789 names, 793 ids).
  final Map<String, List<String>> identifiersByName;

  /// Identifiers re-registered by `codiconsDerived` (3 in HEAD).
  final Set<String> overriddenIdentifiers;

  /// Names registered by both the library and `codiconsDerived` (7 in HEAD).
  final Set<String> nameCollisions;

  /// All identifiers in the effective `Codicon` object (793 in HEAD).
  int get identifierCount => identifiersByName.values.fold(
    0,
    (int sum, List<String> ids) => sum + ids.length,
  );

  /// Names whose code point is present in [fontCodePoints].
  Set<String> namesInFont(Set<int> fontCodePoints) => headCodePoints.entries
      .where(
        (MapEntry<String, int> entry) => fontCodePoints.contains(entry.value),
      )
      .map((MapEntry<String, int> entry) => entry.key)
      .toSet();
}

/// Independent font reference used to validate glyph coverage.
class CodiconFontReference {
  CodiconFontReference._(this.glyphs, this.numGlyphs);

  factory CodiconFontReference.load(String path) {
    final Uint8List bytes = File(path).readAsBytesSync();
    return CodiconFontReference.fromBytes(bytes);
  }

  factory CodiconFontReference.fromBytes(Uint8List bytes) {
    return CodiconFontReference._(
      readTtfGlyphMap(bytes),
      readTtfNumGlyphs(bytes),
    );
  }

  /// Code point -> glyph id (0 = `.notdef` omitted).
  final Map<int, int> glyphs;

  /// `maxp.numGlyphs`, including `.notdef`.
  final int numGlyphs;

  Set<int> get codePoints => glyphs.keys.toSet();

  /// Distinct glyph ids reached from the cmap (multiple code points can share
  /// a glyph, e.g. `U+EA68` and `U+EC6F` both map to glyph 119).
  int get distinctGlyphCount => glyphs.values.toSet().length;
}

int _parseLiteral(String raw) {
  if (raw.startsWith('0x') || raw.startsWith('0X')) {
    return int.parse(raw.substring(2), radix: 16);
  }
  if (raw.startsWith("'") && raw.endsWith("'")) {
    return int.parse(raw.substring(1, raw.length - 1));
  }
  return int.parse(raw);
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
