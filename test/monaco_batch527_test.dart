// 1:1 replay of editor/test/browser/config/testConfiguration.ts.
// Truth: tool/ts2dart/_batch527_truth.cjs -> batch527_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/config/editor_configuration_schema.dart'
    show editorConfiguration;
import '../lib/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import '../lib/src/monaco/editor/common/config/font_info.dart' show FontInfo;
import '../lib/src/monaco/editor/test/browser/config/test_configuration.dart'
    show TestCodeEditorCreationOptions, TestConfiguration, TestEnvConfiguration;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch527_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  editorConfiguration; // force editor option registry initialization
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  for (final MapEntry<String, Object?> entry in expected.entries) {
    test('TestConfiguration ${entry.key} matches real TS truth', () {
      final TestEnvConfiguration? env = entry.key == 'custom'
          ? TestEnvConfiguration(
              extraEditorClassName: 'custom',
              outerWidth: 640,
              outerHeight: 480,
              pixelRatio: 2,
            )
          : null;
      final TestConfiguration config =
          TestConfiguration(TestCodeEditorCreationOptions(env));
      final FontInfo font = config.options.get(EditorOption.fontInfo) as FontInfo;
      final Map<String, Object?> actual = <String, Object?>{
        'fontFamily': font.fontFamily,
        'fontSize': font.fontSize,
        'fontWeight': font.fontWeight,
        'lineHeight': font.lineHeight,
        'pixelRatio': font.pixelRatio,
        'isMonospace': font.isMonospace,
        'typicalHalfwidthCharacterWidth': font.typicalHalfwidthCharacterWidth,
        'extraEditorClassName': config.options.get(EditorOption.extraEditorClassName),
      };
      expect(actual, entry.value, reason: entry.key);
    });
  }
}
