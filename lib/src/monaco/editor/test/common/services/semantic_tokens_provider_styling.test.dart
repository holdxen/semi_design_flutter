// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/services/semanticTokensProviderStyling.test.ts
// @bfbf12b — all three issue cases preserved.
// `createModelServices`/`TestInstantiationService` (pending) are replaced by
// direct construction of SemanticTokensProviderStyling with minimal fakes.
// ---------------------------------------------------------------------------

import 'dart:typed_data' show Uint32List;

import '../../../contrib/semantic_tokens/common/get_semantic_tokens.dart'
    show SemanticTokens, SemanticTokensLegend;
import '../../../common/encoded_token_attributes.dart' show MetadataConsts;
import '../../../common/services/semantic_tokens_provider_styling.dart'
    show
        IColorThemeForSemanticStyling,
        ILanguageServiceForSemanticStyling,
        ILogServiceForSemanticStyling,
        IThemeServiceForSemanticStyling,
        SemanticTokensProviderStyling,
        toMultilineTokens2;
import '../../../common/tokens/sparse_multiline_tokens.dart'
    show SparseMultilineTokens;
import '../../../../platform/theme/common/theme_service.dart' show ITokenStyle;

class _Theme implements IThemeServiceForSemanticStyling {
  @override
  Object getColorTheme() => _ColorTheme();
}

class _ColorTheme implements IColorThemeForSemanticStyling {
  @override
  ITokenStyle getTokenStyleMetadata(
      String type, List<String> modifiers, String modelLanguage) {
    final int foreground = int.parse(type.substring(2));
    return ITokenStyle(foreground: foreground);
  }
}

class _LanguageService implements ILanguageServiceForSemanticStyling {
  @override
  int encodeLanguageId(String languageId) => 1;
}

class _LogService implements ILogServiceForSemanticStyling {
  @override
  void warn(Object message) {}
}

SemanticTokensProviderStyling _styling(List<String> types, List<String> mods) =>
    SemanticTokensProviderStyling(
      SemanticTokensLegend(types, mods),
      _Theme(),
      _LanguageService(),
      _LogService(),
    );

void _assertTokens(Uint32List data, List<String> types, List<String> mods,
    String languageId, Uint32List expected, String msg) {
  final SemanticTokensProviderStyling styling = _styling(types, mods);
  final List<SparseMultilineTokens> result =
      toMultilineTokens2(SemanticTokens(data), styling, languageId);
  final String actual = result.map((SparseMultilineTokens t) => t.toString()).join(',');
  final String expectedStr =
      SparseMultilineTokens.create(1, expected).toString();
  assert(actual == expectedStr, '$msg: expected $expectedStr, got $actual');
}

int get _fg => MetadataConsts.semanticUseForeground;
int _fgShift(int v) => v << MetadataConsts.foregroundOffset;

/// 1:1: `test('issue #134973: invalid semantic tokens should be handled better')`
void testIssue134973() {
  final List<String> types = List<String>.generate(
      11, (int i) => 'st$i');
  _assertTokens(
    Uint32List.fromList(<int>[
      0, 13, 16, 1, 0,
      1, 2, 6, 2, 0,
      0, 7, 6, 3, 0,
      0, 15, 8, 4, 0,
      0, 17, 1, 5, 0,
      0, 7, 5, 6, 0,
      1, 12, 8, 7, 0,
      0, 19, 5, 8, 0,
      0, 7, 1, 9, 0,
      0, 4294967294, 5, 10, 0,
    ]),
    types,
    <String>[],
    'java',
    Uint32List.fromList(<int>[
      0, 13, 29, _fg | _fgShift(1),
      1, 2, 8, _fg | _fgShift(2),
      1, 9, 15, _fg | _fgShift(3),
      1, 24, 32, _fg | _fgShift(4),
      1, 41, 42, _fg | _fgShift(5),
      1, 48, 53, _fg | _fgShift(6),
      2, 12, 20, _fg | _fgShift(7),
      2, 31, 36, _fg | _fgShift(8),
      2, 38, 39, _fg | _fgShift(9),
    ]),
    'issue134973',
  );
}

/// 1:1: `test('issue #148651: ... negative values ...')`
void testIssue148651() {
  final List<String> types = List<String>.generate(
      10, (int i) => 'st$i');
  _assertTokens(
    Uint32List.fromList(<int>[
      0, 0, 3, 0, 0,
      0, 4, 2, 2, 0,
      0, 2, 3, 8, 0,
      0, 3, 1, 9, 0,
      0, 1, 1, 10, 0,
      0, 1, 4, 8, 0,
      0, 4, 4294967292, 2, 0,
      0, 4294967292, 4294967294, 8, 0,
      0, 4294967294, 1, 9, 0,
      0, 1, 1, 10, 0,
      0, 1, 3, 8, 0,
      0, 3, 4294967291, 8, 0,
      0, 4294967291, 1, 9, 0,
      0, 1, 1, 10, 0,
      0, 1, 4, 8, 0,
    ]),
    types,
    <String>['stm0', 'stm1', 'stm2'],
    'dockerfile',
    Uint32List.fromList(<int>[
      0, 4, 6, _fg | _fgShift(1),
      0, 6, 9, _fg | _fgShift(2),
      0, 9, 10, _fg | _fgShift(3),
      0, 11, 15, _fg | _fgShift(4),
    ]),
    'issue148651',
  );
}

/// 1:1: `test('issue #149130: vscode freezes because of Bracket Pair Colorization')`
void testIssue149130() {
  final List<String> types = List<String>.generate(
      6, (int i) => 'st$i');
  _assertTokens(
    Uint32List.fromList(<int>[
      0, 11, 1, 1, 0,
      0, 4, 1, 1, 0,
      0, 4294967289, 1, 1, 0,
    ]),
    types,
    <String>['stm0', 'stm1', 'stm2'],
    'q',
    Uint32List.fromList(<int>[
      0, 11, 12, _fg | _fgShift(1),
      0, 15, 16, _fg | _fgShift(1),
    ]),
    'issue149130',
  );
}

void runAll() {
  testIssue134973();
  testIssue148651();
  testIssue149130();
}
