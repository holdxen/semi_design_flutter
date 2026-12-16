import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _Provider implements DocumentColorProvider {
  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => <MonacoColorInformation>[
    MonacoColorInformation(
      range: Range(1, 1, 1, 8),
      color: const MonacoColor(0xFFFF0000),
    ),
  ];
}

class _Failing implements DocumentColorProvider {
  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => throw StateError('fail');
}

void main() {
  test('color service merges providers and skips failures', () async {
    final DocumentColorService service = DocumentColorService();
    service.registry.register(
      selector: const LanguageSelector.language('css'),
      provider: _Failing(),
      priority: 5,
    );
    service.registry.register(
      selector: const LanguageSelector.language('css'),
      provider: _Provider(),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: '#ff0000',
      languageId: 'css',
    );
    final List<MonacoColorInformation> colors = await service.provideColors(
      controller: controller,
    );
    expect(colors.single.color.argb, 0xFFFF0000);
    controller.dispose();
  });

  group('MonacoColor', () {
    test('exposes argb channels and compares by value', () {
      const MonacoColor color = MonacoColor(0x80FF8000);
      expect(color.alpha, 0x80);
      expect(color.red, 0xFF);
      expect(color.green, 0x80);
      expect(color.blue, 0x00);
      expect(color.alphaFraction, closeTo(0x80 / 255, 1e-9));
      expect(color.isOpaque, isFalse);
      expect(
        const MonacoColor(0x80FF8000),
        equals(const MonacoColor(0x80FF8000)),
      );
      expect(
        const MonacoColor(0xFFFF0000),
        isNot(const MonacoColor(0xFF00FF00)),
      );
    });

    test('fromRgba clamps channels and rounds alpha to 8 bits', () {
      expect(
        MonacoColor.fromRgba(red: 300, green: -5, blue: 128),
        const MonacoColor(0xFFFF0080),
      );
      expect(
        MonacoColor.fromRgba(red: 255, green: 0, blue: 0, alpha: 0.5),
        const MonacoColor(0x80FF0000),
      );
      expect(
        MonacoColor.fromRgba(red: 255, green: 0, blue: 0, alpha: 2),
        const MonacoColor(0xFFFF0000),
      );
      expect(
        MonacoColor.fromRgba(red: 255, green: 0, blue: 0, alpha: -1),
        const MonacoColor(0x00FF0000),
      );
    });
  });

  group('MonacoColorFormat', () {
    test('formats opaque colors as compact hex, rgb and hsl', () {
      const MonacoColor red = MonacoColor(0xFFFF0000);
      expect(MonacoColorFormat.hex(red, compact: true), '#ff0000');
      expect(MonacoColorFormat.hex(red), '#ff0000ff');
      expect(MonacoColorFormat.rgb(red), 'rgb(255, 0, 0)');
      expect(MonacoColorFormat.hsl(red), 'hsl(0, 100%, 50%)');
      expect(MonacoColorFormat.css(red), '#ff0000');

      const MonacoColor green = MonacoColor(0xFF00FF00);
      expect(MonacoColorFormat.hex(green, compact: true), '#00ff00');
      expect(MonacoColorFormat.rgb(green), 'rgb(0, 255, 0)');
      expect(MonacoColorFormat.hsl(green), 'hsl(120, 100%, 50%)');

      const MonacoColor white = MonacoColor(0xFFFFFFFF);
      expect(MonacoColorFormat.hex(white, compact: true), '#ffffff');
      expect(MonacoColorFormat.rgb(white), 'rgb(255, 255, 255)');
      expect(MonacoColorFormat.hsl(white), 'hsl(0, 0%, 100%)');

      const MonacoColor black = MonacoColor(0xFF000000);
      expect(MonacoColorFormat.hex(black, compact: true), '#000000');
      expect(MonacoColorFormat.rgb(black), 'rgb(0, 0, 0)');
      expect(MonacoColorFormat.hsl(black), 'hsl(0, 0%, 0%)');
    });

    test('formats alpha colors as 8-digit hex, rgba and hsla', () {
      const MonacoColor translucentBlue = MonacoColor(0x800000FF);
      expect(
        MonacoColorFormat.hex(translucentBlue, compact: true),
        '#0000ff80',
      );
      expect(MonacoColorFormat.hex(translucentBlue), '#0000ff80');
      expect(MonacoColorFormat.rgb(translucentBlue), 'rgba(0, 0, 255, 0.5)');
      expect(
        MonacoColorFormat.hsl(translucentBlue),
        'hsla(240, 100%, 50%, 0.50)',
      );
      expect(MonacoColorFormat.css(translucentBlue), 'rgba(0, 0, 255, 0.5)');

      const MonacoColor transparent = MonacoColor(0x00000000);
      expect(MonacoColorFormat.hex(transparent, compact: true), '#00000000');
      expect(MonacoColorFormat.rgb(transparent), 'rgba(0, 0, 0, 0)');
      expect(MonacoColorFormat.hsl(transparent), 'hsla(0, 0%, 0%, 0.00)');
    });

    test('parses hex forms including short and alpha variants', () {
      expect(MonacoColorFormat.parse('#abc'), const MonacoColor(0xFFAABBCC));
      expect(MonacoColorFormat.parse('#abcd'), const MonacoColor(0xDDAABBCC));
      expect(MonacoColorFormat.parse('#aabbcc'), const MonacoColor(0xFFAABBCC));
      expect(
        MonacoColorFormat.parse('#aabbcc80'),
        const MonacoColor(0x80AABBCC),
      );
      expect(
        MonacoColorFormat.parse('  #FF0000  '),
        const MonacoColor(0xFFFF0000),
      );
      expect(
        MonacoColorFormat.parse('transparent'),
        const MonacoColor(0x00000000),
      );
    });

    test('parses rgb and rgba with clamped channels and alpha', () {
      expect(
        MonacoColorFormat.parse('rgb(255, 0, 0)'),
        const MonacoColor(0xFFFF0000),
      );
      expect(
        MonacoColorFormat.parse('rgba(0, 0, 255, 0.5)'),
        const MonacoColor(0x800000FF),
      );
      expect(
        MonacoColorFormat.parse('RGB(0, 255, 0)'),
        const MonacoColor(0xFF00FF00),
      );
      expect(
        MonacoColorFormat.parse('rgb(300, -5, 0)'),
        const MonacoColor(0xFFFF0000),
      );
      expect(
        MonacoColorFormat.parse('rgba(0, 0, 0, 2)'),
        const MonacoColor(0xFF000000),
      );
      expect(
        MonacoColorFormat.parse('rgba(0, 0, 0, -1)'),
        const MonacoColor(0x00000000),
      );
    });

    test('parses hsl and hsla including hue boundaries', () {
      expect(
        MonacoColorFormat.parse('hsl(120, 100%, 50%)'),
        const MonacoColor(0xFF00FF00),
      );
      expect(
        MonacoColorFormat.parse('hsl(0, 100%, 50%)'),
        const MonacoColor(0xFFFF0000),
      );
      expect(
        MonacoColorFormat.parse('hsl(360, 100%, 50%)'),
        const MonacoColor(0xFFFF0000),
      );
      expect(
        MonacoColorFormat.parse('hsla(240, 100%, 50%, 0.5)'),
        const MonacoColor(0x800000FF),
      );
      expect(
        MonacoColorFormat.parse('hsl(120, 100%, 50%, 1)'),
        isNull,
        reason: 'hsl() does not take an alpha argument; use hsla()',
      );
      expect(
        MonacoColorFormat.parse('hsl(480, 100%, 50%)'),
        const MonacoColor(0xFF00FF00),
        reason: 'hue wraps modulo 360',
      );
      expect(
        MonacoColorFormat.parse('hsl(-120, 100%, 50%)'),
        const MonacoColor(0xFF0000FF),
        reason: 'negative hue wraps modulo 360',
      );
    });

    test('rejects malformed color text instead of throwing', () {
      for (final String input in <String>[
        '',
        '   ',
        '#',
        '#12',
        '#12345',
        '#gggggg',
        '#ff0000ff00',
        'rgb(1, 2)',
        'rgb(1, 2, 3, 0.5)',
        'rgba(1, 2, 3)',
        'rgba(1, 2, 3, 0.5, 1)',
        'rgb(a, b, c)',
        'rgba(0, 0, 0, x)',
        'hsl(120, 100)',
        'hsl(120, 100, 50)',
        'hsl(120, 100%, 50%, 0.5)',
        'hsla(120, 100%, 50%)',
        'hsla(120, 100%, 50%, x)',
        'not-a-color',
      ]) {
        expect(
          MonacoColorFormat.parse(input),
          isNull,
          reason: 'expected "$input" to be rejected',
        );
      }
    });
  });
}
