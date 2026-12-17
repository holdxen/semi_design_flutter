// Upstream: `src/vs/editor/test/common/languages/defaultDocumentColorsComputer.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `lib/src/monaco/language/default_document_colors.dart`
// (`computeDefaultDocumentColors`, a 1:1 port of
// `src/vs/editor/common/languages/defaultDocumentColorsComputer.ts`), whose
// `DocumentColorComputerTarget` interface is exactly upstream's duck-typed
// `TestDocumentModel` (`getValue` / `positionAt` / `findMatches`).
//
// Dart value mapping: upstream `RGBA.red/green/blue/alpha` are fractions in
// `[0, 1]`; the Dart `MonacoColor` exposes 8-bit channels plus
// `alphaFraction`. Every upstream `assert.strictEqual(color.red, 1)` is
// therefore asserted as `color.red == 255` (and `0` stays `0`), which is the
// same assertion expressed in the Dart channel units — the expected numbers are
// still the upstream literals (`1` = 255/255, `0` = 0/255), never derived from
// the implementation.
//
// All 13 upstream `test(...)` cases are ported (none skipped).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/default_document_colors.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

/// Upstream `class TestDocumentModel` — a document exposing only the three
/// members the computer reads.
class TestDocumentModel implements DocumentColorComputerTarget {
  TestDocumentModel(this.content);

  final String content;

  @override
  String getValue() => content;

  @override
  Position positionAt(int offset) {
    final List<String> lines = content.substring(0, offset).split('\n');
    return Position(lines.length, lines[lines.length - 1].length + 1);
  }

  @override
  List<RegExpMatch> findMatches(RegExp regex) =>
      regex.allMatches(content).cast<RegExpMatch>().toList();
}

List<MonacoColorInformation> colorsOf(String content) =>
    computeDefaultDocumentColors(TestDocumentModel(content));

/// Upstream `colors[i].color.red/green/blue` are `[0, 1]` fractions; the Dart
/// port keeps 8-bit channels, so scale the upstream literal.
int channel(double fraction) => (fraction * 255).round();

void main() {
  group('Default Document Colors Computer '
      '(upstream common/languages/defaultDocumentColorsComputer.test.ts)', () {
    test('Hex colors in strings should be detected', () {
      final List<MonacoColorInformation> colors = colorsOf("const color = '#ff0000';");

      expect(colors.length, 1, reason: 'Should detect one hex color');
      expect(colors[0].color.red, channel(1),
          reason: 'Red component should be 1 (255/255)');
      expect(colors[0].color.green, channel(0), reason: 'Green component should be 0');
      expect(colors[0].color.blue, channel(0), reason: 'Blue component should be 0');
      expect(colors[0].color.alphaFraction, 1, reason: 'Alpha should be 1');
    });

    test('Hex colors in double quotes should be detected', () {
      final List<MonacoColorInformation> colors = colorsOf('const color = "#00ff00";');

      expect(colors.length, 1, reason: 'Should detect one hex color');
      expect(colors[0].color.red, channel(0), reason: 'Red component should be 0');
      expect(colors[0].color.green, channel(1),
          reason: 'Green component should be 1 (255/255)');
      expect(colors[0].color.blue, channel(0), reason: 'Blue component should be 0');
    });

    test('Multiple hex colors in array should be detected', () {
      final List<MonacoColorInformation> colors =
          colorsOf("const colors = ['#ff0000', '#00ff00', '#0000ff'];");

      expect(colors.length, 3, reason: 'Should detect three hex colors');

      // First color: red
      expect(colors[0].color.red, channel(1),
          reason: 'First color red component should be 1');
      expect(colors[0].color.green, channel(0),
          reason: 'First color green component should be 0');
      expect(colors[0].color.blue, channel(0),
          reason: 'First color blue component should be 0');

      // Second color: green
      expect(colors[1].color.red, channel(0),
          reason: 'Second color red component should be 0');
      expect(colors[1].color.green, channel(1),
          reason: 'Second color green component should be 1');
      expect(colors[1].color.blue, channel(0),
          reason: 'Second color blue component should be 0');

      // Third color: blue
      expect(colors[2].color.red, channel(0),
          reason: 'Third color red component should be 0');
      expect(colors[2].color.green, channel(0),
          reason: 'Third color green component should be 0');
      expect(colors[2].color.blue, channel(1),
          reason: 'Third color blue component should be 1');
    });

    test('Existing functionality should still work', () {
      const List<(String, String)> testCases = <(String, String)>[
        ("const color = ' #ff0000';", 'hex with space before'),
        ('#ff0000', 'hex at start of line'),
        ('  #ff0000', 'hex with whitespace before'),
      ];

      for (final (String content, String name) in testCases) {
        final List<MonacoColorInformation> colors = colorsOf(content);
        expect(colors.length, 1, reason: 'Should still detect $name');
      }
    });

    test('issue #261765: hex-like identifiers are not detected as colors', () {
      const List<String> contents = <String>[
        'class MyClass {\n\t#add() {}\n}',
        '#add-mailbox',
        "const color = ' #add(';",
        '  #ffffff-suffix',
        '#add.call()',
        '#add:',
      ];
      expect(
        contents.map((String content) => colorsOf(content).length).toList(),
        <int>[0, 0, 0, 0, 0, 0],
      );
      expect(
        <String>['#add', '#add;', '#add)', '#add,', '#add }', "'#add'", '"#add"',
                '#add\nnext']
            .map((String content) => colorsOf(content).length)
            .toList(),
        <int>[1, 1, 1, 1, 1, 1, 1, 1],
      );
    });

    test('8-digit hex colors should also work', () {
      final List<MonacoColorInformation> colors =
          colorsOf("const color = '#ff0000ff';");

      expect(colors.length, 1, reason: 'Should detect one 8-digit hex color');
      expect(colors[0].color.red, channel(1), reason: 'Red component should be 1');
      expect(colors[0].color.green, channel(0), reason: 'Green component should be 0');
      expect(colors[0].color.blue, channel(0), reason: 'Blue component should be 0');
      expect(colors[0].color.alphaFraction, 1, reason: 'Alpha should be 1 (ff/255)');
    });

    test('hsl 100 percent saturation works with decimals', () {
      final List<MonacoColorInformation> colors =
          colorsOf('const color = hsl(253, 100.00%, 47.10%);');

      expect(colors.length, 1, reason: 'Should detect one hsl color');
    });

    test('hsl 100 percent saturation works without decimals', () {
      final List<MonacoColorInformation> colors =
          colorsOf('const color = hsl(253, 100%, 47.10%);');

      expect(colors.length, 1, reason: 'Should detect one hsl color');
    });

    test('hsl not 100 percent saturation should also work', () {
      final List<MonacoColorInformation> colors =
          colorsOf('const color = hsl(0, 83.60%, 47.80%);');

      expect(colors.length, 1, reason: 'Should detect one hsl color');
    });

    test('hsl with decimal hue values should work', () {
      const List<(String, String)> testCases = <(String, String)>[
        ('hsl(253.5, 100%, 50%)', 'decimal hue'),
        ('hsl(360.0, 50%, 50%)', '360.0 hue'),
        ('hsl(100.5, 50.5%, 50.5%)', 'all decimals'),
        ('hsl(0.5, 50%, 50%)', 'small decimal hue'),
        ('hsl(359.9, 100%, 50%)', 'near-max decimal hue'),
      ];

      for (final (String content, String name) in testCases) {
        final List<MonacoColorInformation> colors =
            colorsOf('const color = $content;');
        expect(colors.length, 1,
            reason: 'Should detect hsl color with $name: $content');
      }
    });

    test('hsla with decimal values should work', () {
      const List<(String, String)> testCases = <(String, String)>[
        ('hsla(253.5, 100%, 50%, 0.5)', 'decimal hue with alpha'),
        ('hsla(360.0, 50.5%, 50.5%, 1)', 'all decimals with alpha 1'),
        ('hsla(0.5, 50%, 50%, 0.25)', 'small decimal hue with alpha'),
      ];

      for (final (String content, String name) in testCases) {
        final List<MonacoColorInformation> colors =
            colorsOf('const color = $content;');
        expect(colors.length, 1,
            reason: 'Should detect hsla color with $name: $content');
      }
    });

    test('hsl with space separator (CSS Level 4 syntax) should work', () {
      const List<(String, String)> testCases = <(String, String)>[
        ('hsl(253 100% 50%)', 'space-separated'),
        ('hsl(253.5 100% 50%)', 'space-separated with decimal hue'),
        ('hsla(253 100% 50% / 0.5)', 'hsla with slash separator for alpha'),
        ('hsla(253.5 100% 50% / 0.5)',
            'hsla with decimal hue and slash separator'),
        ('hsla(253 100% 50% / 1)', 'hsla with slash and alpha 1'),
      ];

      for (final (String content, String name) in testCases) {
        final List<MonacoColorInformation> colors =
            colorsOf('const color = $content;');
        expect(colors.length, 1,
            reason: 'Should detect hsl color with $name: $content');
      }
    });

    test('rgb and rgba with CSS Level 4 space-separated syntax should work', () {
      const List<(String, String)> testCases = <(String, String)>[
        ('rgb(255 0 0)', 'rgb space-separated'),
        ('rgb(128 128 128)', 'rgb space-separated gray'),
        ('rgba(255 0 0 / 0.5)', 'rgba with slash separator for alpha'),
        ('rgba(128 128 128 / 0.8)', 'rgba gray with slash separator'),
        ('rgba(255 0 0 / 1)', 'rgba with slash and alpha 1'),
        // Traditional comma syntax should still work
        ('rgb(255, 0, 0)', 'rgb comma-separated (traditional)'),
        ('rgba(255, 0, 0, 0.5)', 'rgba comma-separated (traditional)'),
      ];

      for (final (String content, String name) in testCases) {
        final List<MonacoColorInformation> colors =
            colorsOf('const color = $content;');
        expect(colors.length, 1,
            reason: 'Should detect rgb/rgba color with $name: $content');
      }
    });
  });
}
