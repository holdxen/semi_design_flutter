// 1:1 replay of standalone/browser/colorizer.ts.
// Truth: tool/ts2dart/_batch534_truth.cjs -> batch534_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/services/languages_registry.dart'
    show LanguageIdCodec;
import '../lib/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import '../lib/src/monaco/editor/standalone/browser/colorizer.dart'
    show Colorizer, IColorizerOptions;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch534_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Codec implements ILanguageIdCodec {
  final LanguageIdCodec _inner = LanguageIdCodec();
  @override
  int encodeLanguageId(String languageId) => _inner.encodeLanguageId(languageId);
  @override
  String decodeLanguageId(int languageId) => _inner.decodeLanguageId(languageId);
}

class _LanguageService {
  final ILanguageIdCodec languageIdCodec = _Codec();
  bool isRegisteredLanguageId(String id) => false;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  for (final MapEntry<String, Object?> entry in expected.entries) {
    test('Colorizer ${entry.key} matches real TS truth', () async {
      final String text = entry.key == 'bom'
          ? '\uFEFFhello'
          : entry.key == 'multi'
              ? 'a\nb'
              : 'hello';
      final IColorizerOptions? options = entry.key == 'multi'
          ? IColorizerOptions(tabSize: 2)
          : null;
      final String html = await Colorizer.colorize(
          _LanguageService(), text, 'plaintext', options);
      expect(html, entry.value, reason: entry.key);
    });
  }
}
