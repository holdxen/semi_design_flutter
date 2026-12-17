// CSS document color and color presentation tests.
//
// Upstream parity cases come from `reference/upstream_css_reference.json`
// (`findDocumentColors` / `getColorPresentations`). Additional direct tests
// cover color parsing helpers and documented limits.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';

import 'css_test_support.dart';

void main() {
  final CssLanguageService service = CssLanguageService();

  group('upstream color parity', () {
    for (final Map<String, dynamic> entry in referenceSection('colors')) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      final List<Map<String, dynamic>> expected =
          (entry['colors'] as List<dynamic>).cast<Map<String, dynamic>>();
      test(name, () {
        final List<CssColorInformation> actual = service.documentColors(text);
        expect(actual, hasLength(expected.length), reason: 'colors/$name');
        for (int i = 0; i < expected.length; i++) {
          final Map<String, dynamic> expectedColor = expected[i];
          final CssColorInformation info = actual[i];
          expectJsonEquals(
            rangeList(info.range),
            expectedColor['range'],
            reason: 'colors/$name[$i].range',
          );
          final Map<String, dynamic> channels =
              (expectedColor['color'] as Map<String, dynamic>);
          expect(
            info.color.red,
            closeTo((channels['red'] as num).toDouble(), 1e-12),
          );
          expect(
            info.color.green,
            closeTo((channels['green'] as num).toDouble(), 1e-12),
          );
          expect(
            info.color.blue,
            closeTo((channels['blue'] as num).toDouble(), 1e-12),
          );
          expect(
            info.color.alpha,
            closeTo((channels['alpha'] as num).toDouble(), 1e-12),
          );

          final List<CssColorPresentation> presentations = service
              .colorPresentations(info.color, info.range);
          final List<Map<String, dynamic>> expectedPresentations =
              (expectedColor['presentations'] as List<dynamic>)
                  .cast<Map<String, dynamic>>();
          expectJsonEquals(
            <Map<String, dynamic>>[
              for (final CssColorPresentation p in presentations)
                <String, dynamic>{
                  'label': p.label,
                  'textEdit': <String, dynamic>{
                    'range': rangeList(p.textEdit.range),
                    'newText': p.textEdit.newText,
                  },
                },
            ],
            expectedPresentations,
            reason: 'colors/$name[$i].presentations',
          );
        }
      });
    }
  });

  group('color parsing helpers', () {
    test('colorFromHex matches upstream leniency', () {
      final ({int red, int green, int blue, int alpha}) rgb =
          CssColorDemo.toRgb(CssDocumentColors.colorFromHex('#abc')!);
      expect(rgb.red, 0xAA);
      expect(rgb.green, 0xBB);
      expect(rgb.blue, 0xCC);
      expect(rgb.alpha, 0xFF);
      // Upstream treats invalid hex digits as 0 (`#GGGGGG` -> opaque black).
      final CssColor invalid = CssDocumentColors.colorFromHex('#GGGGGG')!;
      expect(invalid.red, 0);
      expect(invalid.green, 0);
      expect(invalid.blue, 0);
      expect(invalid.alpha, 1);
      expect(CssDocumentColors.colorFromHex('12'), isNull);
      expect(CssDocumentColors.colorFromHex('#12'), isNull);
      expect(CssDocumentColors.colorFromHex('#1234'), isNotNull);
      expect(CssDocumentColors.colorFromHex('#12345'), isNull);
      expect(CssDocumentColors.colorFromHex('#12345678'), isNotNull);
    });

    test('isValidHexColor accepts only 3/4/6/8 hex digits', () {
      expect(CssDocumentColors.isValidHexColor('#abc'), isTrue);
      expect(CssDocumentColors.isValidHexColor('#abcd'), isTrue);
      expect(CssDocumentColors.isValidHexColor('#aabbcc'), isTrue);
      expect(CssDocumentColors.isValidHexColor('#aabbccdd'), isTrue);
      expect(CssDocumentColors.isValidHexColor('#AbCdEf'), isTrue);
      expect(CssDocumentColors.isValidHexColor('#12'), isFalse);
      expect(CssDocumentColors.isValidHexColor('#12345'), isFalse);
      expect(CssDocumentColors.isValidHexColor('#GGGGGG'), isFalse);
      expect(CssDocumentColors.isValidHexColor('abc'), isFalse);
    });

    test('presentations always emit rgb/hex/hsl/hwb in upstream order', () {
      final CssColor color = CssDocumentColors.colorFromHex('#0a141e')!;
      final List<CssColorPresentation> presentations = CssDocumentColors
          .presentations(color, rangeFromJson(<int>[1, 1, 1, 8]));
      expect(presentations.map((CssColorPresentation p) => p.label), <String>[
        'rgb(10, 20, 30)',
        '#0a141e',
        'hsl(210, 50%, 8%)',
        'hwb(210 4% 88%)',
      ]);
      for (final CssColorPresentation p in presentations) {
        expect(p.textEdit.range, rangeFromJson(<int>[1, 1, 1, 8]));
        expect(p.textEdit.newText, p.label);
      }
    });

    test('alpha values use JavaScript-style number formatting', () {
      final CssColor color = CssDocumentColors.colorFromHex('#00000000')!;
      final List<CssColorPresentation> presentations = CssDocumentColors
          .presentations(color, rangeFromJson(<int>[1, 1, 1, 2]));
      expect(presentations[0].label, 'rgba(0, 0, 0, 0)');
      expect(presentations[1].label, '#00000000');
      expect(presentations[2].label, 'hsla(0, 0%, 0%, 0)');
      expect(presentations[3].label, 'hwb(0 0% 100% / 0)');
    });
  });

  group('document color edge cases', () {
    test('colors inside strings, comments and url() are ignored', () {
      const String text = 'a {\n'
          '  content: "#fff";\n'
          '  /* color: #000; */\n'
          '  background: url(#def);\n'
          '}\n';
      expect(service.documentColors(text), isEmpty);
    });

    test('custom property values and gradient arguments are scanned', () {
      const String text = 'a {\n'
          '  --brand: #112233;\n'
          '  background: linear-gradient(red, blue);\n'
          '}\n';
      final List<CssColorInformation> colors = service.documentColors(text);
      expect(colors, hasLength(3));
      expect(rangeList(colors[0].range), <int>[2, 12, 2, 19]);
      expect(rangeList(colors[1].range), <int>[3, 31, 3, 34]);
      expect(rangeList(colors[2].range), <int>[3, 36, 3, 40]);
    });

    test('named colors outside declaration values are ignored', () {
      // Upstream only resolves colors in declaration values; the `red`/`blue`
      // in selectors and media preludes are not colors.
      expect(
        service.documentColors('a:not(red) { color: red; }').map(
          (CssColorInformation c) => rangeList(c.range),
        ),
        <List<int>>[
          <int>[1, 21, 1, 24],
        ],
      );
      expect(
        service.documentColors(
          '@media screen and (min-width: 1px) { a { color: blue; } }',
        ).map((CssColorInformation c) => rangeList(c.range)),
        <List<int>>[
          <int>[1, 49, 1, 53],
        ],
      );
      expect(
        service.documentColors(':is(red, blue) { color: #fff; }').map(
          (CssColorInformation c) => rangeList(c.range),
        ),
        <List<int>>[
          <int>[1, 25, 1, 29],
        ],
      );
    });

    test('empty document has no colors', () {
      expect(service.documentColors(''), isEmpty);
    });
  });
}

/// Small helper to inspect 0..1 channels as 8-bit values.
class CssColorDemo {
  static ({int red, int green, int blue, int alpha}) toRgb(CssColor color) => (
    red: color.red256,
    green: color.green256,
    blue: color.blue256,
    alpha: color.alpha256,
  );
}
