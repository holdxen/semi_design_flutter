import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';

import 'head_codicons_reference.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('font asset', () {
    test('assets/fonts/codicon.ttf is the Monaco 0.57 codicon 1.15 font', () {
      final File file = File('assets/fonts/codicon.ttf');
      expect(file.existsSync(), isTrue);
      // Byte-identical to @vscode/codicons@0.0.46-21/22 dist/codicon.ttf
      // (SHA-256 cc2472e239e17062e7760af87f8f5997720cc0d94aa014a615c418baaf6333a8).
      expect(file.lengthSync(), 140956);
      final List<int> bytes = file.readAsBytesSync();
      expect(bytes.length, 140956);
      // `name` table exposes the upstream family/version.
      final String ascii = String.fromCharCodes(bytes);
      expect(ascii, contains('codicon'));
      expect(ascii, contains('Version 1.15'));
      expect(ascii, contains('The icon font for Visual Studio Code'));
      expect(ascii, isNot(contains('Version 1.3')));
    });

    test('font cmap and glyph tables match upstream statistics', () {
      final Uint8List bytes = File('assets/fonts/codicon.ttf')
          .readAsBytesSync();
      final CodiconFontReference font = CodiconFontReference.fromBytes(bytes);

      // 604 glyphs including .notdef; 603 glyphs are reachable from the cmap.
      expect(font.numGlyphs, 604);
      expect(font.distinctGlyphCount, 603);
      expect(font.codePoints.length, 612);
      expect(font.codePoints.reduce((int a, int b) => a < b ? a : b), 0xea60);
      expect(font.codePoints.reduce((int a, int b) => a > b ? a : b), 0xeccc);
    });

    test(
      'every mapped code point has a glyph and no HEAD name renders tofu',
      () {
        final Uint8List bytes = File('assets/fonts/codicon.ttf')
            .readAsBytesSync();
        final CodiconFontReference font = CodiconFontReference.fromBytes(bytes);
        final Set<int> fontCodePoints = font.codePoints;
        final Set<int> mappedCodePoints = codiconCodepoints.values.toSet();
        final Set<int> unavailableCodePoints = codiconUnavailableCodepoints
            .values
            .toSet();
        final HeadCodiconReference head = HeadCodiconReference.load();
        final Set<int> headCodePoints = head.headCodePoints.values.toSet();

        expect(codiconCodepoints.length, 742);
        expect(mappedCodePoints.length, 611);
        expect(unavailableCodePoints.length, 47);
        expect(codiconUnavailableCodepoints.length, 47);
        expect(
          unavailableCodePoints,
          headCodePoints.difference(fontCodePoints),
        );
        expect(
          headCodePoints.difference(mappedCodePoints),
          unavailableCodePoints,
        );
        expect(head.headCodePoints.length, 789);

        expect(
          mappedCodePoints.difference(fontCodePoints),
          isEmpty,
          reason: 'mapped code points without a glyph (would render as tofu)',
        );
        expect(
          unavailableCodePoints.intersection(fontCodePoints),
          isEmpty,
          reason: 'code points tracked as unavailable must not have a glyph',
        );
        expect(fontCodePoints.difference(mappedCodePoints), <int>{
          0xecb2,
        }, reason: 'U+ECB2 is the one font-only glyph (old git-fetch)');
        expect(codiconFontOnlyCodepoints, <int>[0xecb2]);
        expect(
          mappedCodePoints.reduce((int a, int b) => a < b ? a : b),
          0xea60,
        );
        expect(
          mappedCodePoints.reduce((int a, int b) => a > b ? a : b),
          0xeccc,
        );
      },
    );
  });

  group('Flutter font registration', () {
    testWidgets('FontManifest registers the codicon family and asset', (
      WidgetTester tester,
    ) async {
      final String manifestJson = await rootBundle.loadString(
        'FontManifest.json',
      );
      final List<dynamic> entries = jsonDecode(manifestJson) as List<dynamic>;
      final Iterable<Map<String, dynamic>> matches = entries
          .cast<Map<String, dynamic>>()
          .where((Map<String, dynamic> entry) => entry['family'] == 'codicon');
      expect(matches, hasLength(1));
      final List<dynamic> fonts = matches.single['fonts'] as List<dynamic>;
      final List<String> assets = fonts
          .map(
            (dynamic font) => (font as Map<String, dynamic>)['asset'] as String,
          )
          .toList();
      expect(assets, contains('assets/fonts/codicon.ttf'));

      final ByteData data = await rootBundle.load('assets/fonts/codicon.ttf');
      expect(data.lengthInBytes, 140956);
    });

    testWidgets('packaged family resolves and renders the mapped glyph', (
      WidgetTester tester,
    ) async {
      // In a consuming app Flutter prefixes package fonts with
      // `packages/<package>/`; `IconData.fontPackage` triggers that prefix.
      // When testing inside the root package the manifest lists the family
      // unprefixed, so load the asset under the packaged family to exercise
      // the real glyph.
      expect(codiconPackagedFontFamily, 'packages/semi_design_flutter/codicon');
      final ByteData fontData = await rootBundle.load(
        'assets/fonts/codicon.ttf',
      );
      final FontLoader loader = FontLoader(codiconPackagedFontFamily)
        ..addFont(Future<ByteData>.value(fontData));
      await loader.load();

      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: CodiconIcon(Codicon.add),
        ),
      );

      final RichText richText = tester.widget<RichText>(find.byType(RichText));
      expect(richText.text.toPlainText(), String.fromCharCode(0xea60));
      expect(richText.text.style?.fontFamily, codiconPackagedFontFamily);
      expect(richText.text.style?.fontSize, 16.0);
      expect(tester.takeException(), isNull);
    });
  });
}
