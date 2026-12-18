// Regression tests for MON-F-08: the bundled codicon font was upgraded from
// the Monaco 0.57 copy (`@vscode/codicons@0.0.46-21/22`, cmap up to `U+ECCC`)
// to `@vscode/codicons@0.0.46-51` (the build VS Code HEAD copies into its
// tree). The new font covers the 47 HEAD code points `U+ECCD..U+ECFB`, so every
// VS Code HEAD codicon name is now renderable.
//
// The 47 names are derived from the vendored upstream HEAD fixture
// (`fixtures/vscode-head/codiconsLibrary.ts` + `codicons.ts`) through
// `HeadCodiconReference`, and the glyph coverage is checked against the real
// font cmap, not against the generated Dart data.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';

import 'head_codicons_reference.dart';

const int _firstUpgradedCodePoint = 0xeccd;
const int _lastUpgradedCodePoint = 0xecfb;

void main() {
  final HeadCodiconReference head = HeadCodiconReference.load();
  final CodiconFontReference font = CodiconFontReference.load(
    'assets/fonts/codicon.ttf',
  );

  final Map<String, int> upgraded = <String, int>{
    for (final MapEntry<String, int> entry in head.headCodePoints.entries)
      if (entry.value >= _firstUpgradedCodePoint &&
          entry.value <= _lastUpgradedCodePoint)
        entry.key: entry.value,
  };

  group('font upgrade: 47 formerly unavailable HEAD names', () {
    test('the upgraded range is exactly U+ECCD..U+ECFB with 47 names', () {
      expect(upgraded.length, 47);
      expect(upgraded.values.toSet(), <int>{
        for (
          int codePoint = _firstUpgradedCodePoint;
          codePoint <= _lastUpgradedCodePoint;
          codePoint++
        )
          codePoint,
      });
      // The two HEAD derived icons at the end of the range.
      expect(upgraded['compare'], 0xecfa);
      expect(upgraded['git-branch-checkout'], 0xecfb);
      // The fish set that motivated the 0.0.46-51 font release.
      expect(
        upgraded.keys,
        containsAll(<String>['fish1-happy', 'fish4-very-sad']),
      );
      // The range starts right after the old font's last code point (U+ECCC).
      expect(upgraded.keys, containsAll(<String>['mic-download', 'trophy']));
    });

    test('every upgraded name has a font glyph and an IconData', () {
      for (final MapEntry<String, int> entry in upgraded.entries) {
        final String name = entry.key;
        final int codePoint = entry.value;

        expect(
          font.codePoints.contains(codePoint),
          isTrue,
          reason: '$name (U+${codePoint.toRadixString(16)}) has no font glyph',
        );

        final IconData? icon = Codicon.byName(name);
        expect(icon, isNotNull, reason: '$name has no IconData');
        expect(icon!.codePoint, codePoint, reason: name);
        expect(icon.fontFamily, codiconFontFamily, reason: name);
        expect(icon.fontPackage, codiconFontPackage, reason: name);

        expect(Codicon.codepointOf(name), codePoint, reason: name);
        expect(Codicon.headCodepointOf(name), codePoint, reason: name);
        expect(Codicon.hasIcon(name), isTrue, reason: name);
        expect(Codicon.hasCodepoint(codePoint), isTrue, reason: name);
        expect(Codicon.isUnavailable(name), isFalse, reason: name);
        expect(Codicon.unavailableCodepointOf(name), isNull, reason: name);
        expect(Codicon.byCodepoint(codePoint), isNotNull, reason: name);
        expect(Codicon.byCodepoint(codePoint)!.codePoint, codePoint);
        expect(Codicon.namesForCodepoint(codePoint), contains(name));
        expect(Codicon.unavailableNamesForCodepoint(codePoint), isEmpty);
        expect(
          Codicon.aliasesOf(name),
          isEmpty,
          reason: '$name is a unique new glyph',
        );
      }

      // The upgrade removed the font/HEAD gap: the diagnostic lists are empty
      // and the renderable mapping is the complete HEAD mapping.
      expect(codiconUnavailableNames, isEmpty);
      expect(codiconUnavailableCodepoints, isEmpty);
      expect(Codicon.unavailableNames, isEmpty);
      expect(Codicon.headCodepoints.length, 789);
      expect(Codicon.codepoints.length, 789);
      expect(Codicon.icons.length, 789);
    });

    test('the generated static fields for the upgraded icons are usable', () {
      expect(Codicon.compare.codePoint, 0xecfa);
      expect(Codicon.gitBranchCheckout.codePoint, 0xecfb);
      expect(Codicon.trophy.codePoint, 0xecf9);
      expect(Codicon.reportQuestion.codePoint, 0xecf8);
      expect(Codicon.meteredConnection.codePoint, 0xecf7);
      expect(Codicon.gripperCorner.codePoint, 0xecf6);
      expect(Codicon.closeSmall.codePoint, 0xecee);
      expect(Codicon.bookCompact.codePoint, 0xecef);
      expect(Codicon.micDownload.codePoint, 0xeccd);
      expect(Codicon.fish1Happy.codePoint, 0xecd4);
      expect(Codicon.googleGemini.codePoint, 0xecd1);
      expect(Codicon.icons['compare'], same(Codicon.compare));
      expect(
        Codicon.icons['git-branch-checkout'],
        same(Codicon.gitBranchCheckout),
      );
    });

    test(
      'public codicon library re-exports data, modifier and widget APIs',
      () {
        // This test imports only
        // `package:semi_design_flutter/src/monaco/codicon/codicon.dart`; the
        // module barrel must expose all three parts without deeper imports.
        expect(codiconCodepoints['compare'], 0xecfa);
        expect(codiconIcons['compare'], same(Codicon.compare));
        expect(CodiconModifier.none.shouldSpin(Codicon.add), isFalse);
        expect(const CodiconModifier.spin().shouldSpin(Codicon.add), isTrue);
        const CodiconIcon widget = CodiconIcon(Codicon.compare);
        expect(widget.icon, same(Codicon.compare));
      },
    );
  });

  group('upgraded icons render through CodiconIcon', () {
    testWidgets('every upgraded name renders its glyph with the codicon font', (
      WidgetTester tester,
    ) async {
      for (final MapEntry<String, int> entry in upgraded.entries) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: CodiconIcon.byName(entry.key),
          ),
        );

        final Icon icon = tester.widget<Icon>(find.byType(Icon));
        expect(icon.icon!.codePoint, entry.value, reason: entry.key);
        expect(icon.icon!.fontFamily, codiconFontFamily);
        expect(icon.size, 16.0);

        final RichText richText = tester.widget<RichText>(
          find.byType(RichText),
        );
        expect(
          richText.text.toPlainText(),
          String.fromCharCode(entry.value),
          reason: entry.key,
        );
        expect(richText.text.style?.fontFamily, codiconPackagedFontFamily);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
