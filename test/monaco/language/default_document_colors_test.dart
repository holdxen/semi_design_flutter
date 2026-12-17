// Port of upstream `src/vs/editor/test/common/languages/defaultDocumentColorsComputer.test.ts`
// plus the document-surface checks for `computeDefaultDocumentColors`.
//
// Expectations come from the upstream test file verbatim (same literals and
// the same assertions, translated to `MonacoColor`'s 8-bit channels); none of
// them are derived from this port's implementation.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/default_document_colors.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// Upstream test `TestDocumentModel` (getValue/positionAt/findMatches).
class _TestDocumentModel implements DocumentColorComputerTarget {
  _TestDocumentModel(this.content);

  final String content;

  @override
  String getValue() => content;

  @override
  Position positionAt(int offset) {
    final List<String> lines = content.substring(0, offset).split('\n');
    return Position(lines.length, lines.last.length + 1);
  }

  @override
  List<RegExpMatch> findMatches(RegExp regex) =>
      regex.allMatches(content).cast<RegExpMatch>().toList();
}

List<MonacoColorInformation> _colors(String content) =>
    computeDefaultDocumentColors(_TestDocumentModel(content));

void main() {
  group('Default Document Colors Computer', () {
    test('Hex colors in strings should be detected', () {
      final List<MonacoColorInformation> colors = _colors(
        "const color = '#ff0000';",
      );
      expect(colors.length, 1, reason: 'Should detect one hex color');
      expect(colors[0].color, const MonacoColor(0xFFFF0000));
      expect(colors[0].color.red, 0xFF, reason: '255/255 red channel');
      expect(colors[0].color.green, 0);
      expect(colors[0].color.blue, 0);
      expect(colors[0].color.alphaFraction, 1);
      expect(colors[0].range, Range(1, 16, 1, 23));
    });

    test('Hex colors in double quotes should be detected', () {
      final List<MonacoColorInformation> colors = _colors(
        'const color = "#00ff00";',
      );
      expect(colors.length, 1);
      expect(colors[0].color, const MonacoColor(0xFF00FF00));
    });

    test('Multiple hex colors in array should be detected', () {
      final List<MonacoColorInformation> colors = _colors(
        "const colors = ['#ff0000', '#00ff00', '#0000ff'];",
      );
      expect(colors.length, 3);
      expect(colors[0].color, const MonacoColor(0xFFFF0000));
      expect(colors[1].color, const MonacoColor(0xFF00FF00));
      expect(colors[2].color, const MonacoColor(0xFF0000FF));
    });

    test('Existing functionality should still work', () {
      for (final (String content, String name) in <(String, String)>[
        ("const color = ' #ff0000';", 'hex with space before'),
        ('#ff0000', 'hex at start of line'),
        ('  #ff0000', 'hex with whitespace before'),
      ]) {
        final List<MonacoColorInformation> colors = _colors(content);
        expect(colors.length, 1, reason: 'Should still detect $name');
      }
    });

    test('issue #261765: hex-like identifiers are not detected as colors', () {
      final List<String> contents = <String>[
        'class MyClass {\n\t#add() {}\n}',
        '#add-mailbox',
        "const color = ' #add(';",
        '  #ffffff-suffix',
        '#add.call()',
        '#add:',
      ];
      expect(
        <int>[for (final String c in contents) _colors(c).length],
        <int>[0, 0, 0, 0, 0, 0],
      );
      final List<String> detected = <String>[
        '#add',
        '#add;',
        '#add)',
        '#add,',
        '#add }',
        "'#add'",
        '"#add"',
        '#add\nnext',
      ];
      expect(
        <int>[for (final String c in detected) _colors(c).length],
        <int>[1, 1, 1, 1, 1, 1, 1, 1],
      );
    });

    test('8-digit hex colors should also work', () {
      final List<MonacoColorInformation> colors = _colors(
        "const color = '#ff0000ff';",
      );
      expect(colors.length, 1);
      expect(colors[0].color, const MonacoColor(0xFFFF0000));
      expect(colors[0].color.alphaFraction, 1, reason: 'ff/255 alpha');
    });

    test('hsl 100 percent saturation works with decimals', () {
      expect(_colors('const color = hsl(253, 100.00%, 47.10%);').length, 1);
    });

    test('hsl 100 percent saturation works without decimals', () {
      expect(_colors('const color = hsl(253, 100%, 47.10%);').length, 1);
    });

    test('hsl not 100 percent saturation should also work', () {
      expect(_colors('const color = hsl(0, 83.60%, 47.80%);').length, 1);
    });

    test('hsl with decimal hue values should work', () {
      for (final (String content, String name) in <(String, String)>[
        ('hsl(253.5, 100%, 50%)', 'decimal hue'),
        ('hsl(360.0, 50%, 50%)', '360.0 hue'),
        ('hsl(100.5, 50.5%, 50.5%)', 'all decimals'),
        ('hsl(0.5, 50%, 50%)', 'small decimal hue'),
        ('hsl(359.9, 100%, 50%)', 'near-max decimal hue'),
      ]) {
        final List<MonacoColorInformation> colors = _colors(
          'const color = $content;',
        );
        expect(
          colors.length,
          1,
          reason: 'Should detect hsl color with $name: $content',
        );
      }
    });

    test('hsla with decimal values should work', () {
      for (final (String content, String name) in <(String, String)>[
        ('hsla(253.5, 100%, 50%, 0.5)', 'decimal hue with alpha'),
        ('hsla(360.0, 50.5%, 50.5%, 1)', 'all decimals with alpha 1'),
        ('hsla(0.5, 50%, 50%, 0.25)', 'small decimal hue with alpha'),
      ]) {
        final List<MonacoColorInformation> colors = _colors(
          'const color = $content;',
        );
        expect(
          colors.length,
          1,
          reason: 'Should detect hsla color with $name: $content',
        );
      }
    });

    test('hsl with space separator (CSS Level 4 syntax) should work', () {
      for (final (String content, String name) in <(String, String)>[
        ('hsl(253 100% 50%)', 'space-separated'),
        ('hsl(253.5 100% 50%)', 'space-separated with decimal hue'),
        ('hsla(253 100% 50% / 0.5)', 'hsla with slash separator for alpha'),
        (
          'hsla(253.5 100% 50% / 0.5)',
          'hsla with decimal hue and slash separator',
        ),
        ('hsla(253 100% 50% / 1)', 'hsla with slash and alpha 1'),
      ]) {
        final List<MonacoColorInformation> colors = _colors(
          'const color = $content;',
        );
        expect(
          colors.length,
          1,
          reason: 'Should detect hsl color with $name: $content',
        );
      }
    });

    test(
      'rgb and rgba with CSS Level 4 space-separated syntax should work',
      () {
        for (final (String content, String name) in <(String, String)>[
          ('rgb(255 0 0)', 'rgb space-separated'),
          ('rgb(128 128 128)', 'rgb space-separated gray'),
          ('rgba(255 0 0 / 0.5)', 'rgba with slash separator for alpha'),
          ('rgba(128 128 128 / 0.8)', 'rgba gray with slash separator'),
          ('rgba(255 0 0 / 1)', 'rgba with slash and alpha 1'),
          ('rgb(255, 0, 0)', 'rgb comma-separated (traditional)'),
          ('rgba(255, 0, 0, 0.5)', 'rgba comma-separated (traditional)'),
        ]) {
          final List<MonacoColorInformation> colors = _colors(
            'const color = $content;',
          );
          expect(
            colors.length,
            1,
            reason: 'Should detect rgb/rgba color with $name: $content',
          );
        }
      },
    );
  });

  group('DocumentModelColorTarget', () {
    test('reports ranges and channels from a real Document', () {
      final Document document = Document.create(
        '#ff0000\nrgb(0, 255, 0)\nhsla(240, 100%, 50%, 0.5)',
      );
      final List<MonacoColorInformation> colors =
          computeDocumentColorsForDocument(document);
      expect(colors.length, 3);
      expect(colors[0].color, const MonacoColor(0xFFFF0000));
      expect(colors[0].range, Range(1, 1, 1, 8));
      expect(colors[1].color, const MonacoColor(0xFF00FF00));
      expect(colors[1].range, Range(2, 1, 2, 15));
      expect(colors[2].color, const MonacoColor(0x800000FF));
      expect(colors[2].range, Range(3, 1, 3, 26));
    });

    test('ignores malformed calls and bare words', () {
      final Document document = Document.create(
        'rgb(1, 2)\ncolor: #12;\nnot-a-color\norange',
      );
      expect(computeDocumentColorsForDocument(document), isEmpty);
    });
  });
}
