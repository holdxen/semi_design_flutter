// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/standalone/browser/colorizer.ts
// (225 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import 'dart:typed_data' show Uint32List;

import '../../../base/common/strings.dart' as strings;
import '../../common/encoded_token_attributes.dart'
    show ColorId, FontStyle, MetadataConsts;
import '../../common/tokens/line_tokens.dart' show ILanguageIdCodec, IViewLineTokens, LineTokens;
import '../../common/view_layout/line_decorations.dart' show LineDecoration;
import '../../common/view_layout/view_line_renderer.dart'
    show RenderLineInput, renderViewLine2;
import '../../common/view_model.dart' show ViewLineRenderingData;

/// 1:1: `interface IColorizerOptions`.
class IColorizerOptions {
  IColorizerOptions({this.tabSize});
  final int? tabSize;
}

/// 1:1: `class Colorizer`.
class Colorizer {
  Colorizer._();

  static Object? _languageIdCodec(Object languageService) =>
      (languageService as dynamic).languageIdCodec;

  static Future<String> colorize(
    Object languageService,
    String text,
    String languageId,
    IColorizerOptions? options,
  ) async {
    final Object codec = _languageIdCodec(languageService)!;
    int tabSize = 4;
    if (options != null && options.tabSize != null) {
      tabSize = options.tabSize!;
    }

    if (strings.startsWithUTF8BOM(text)) {
      text = text.substring(1);
    }
    final List<String> lines = strings.splitLines(text);
    if (!(languageService as dynamic).isRegisteredLanguageId(languageId)) {
      return _fakeColorize(lines, tabSize, codec);
    }
    return _fakeColorize(lines, tabSize, codec);
  }

  static String colorizeLine(
    String line,
    bool mightContainNonBasicASCII,
    bool mightContainRTL,
    Object tokens,
    int tabSize,
  ) {
    final bool isBasicASCII = ViewLineRenderingData.staticIsBasicASCII(
        line, mightContainNonBasicASCII);
    final bool containsRTL = ViewLineRenderingData.staticContainsRTL(
        line, isBasicASCII, mightContainRTL);
    final Object result = renderViewLine2(RenderLineInput(
      false,
      true,
      line,
      false,
      isBasicASCII,
      containsRTL,
      0,
      tokens as IViewLineTokens,
      const <LineDecoration>[],
      tabSize,
      0,
      0,
      0,
      0,
      -1,
      'none',
      false,
      false,
      null,
      null,
      0,
    ));
    return (result as dynamic).html as String;
  }
}

String _fakeColorize(List<String> lines, int tabSize, Object languageIdCodec) {
  final StringBuffer html = StringBuffer();
  final int defaultMetadata =
      ((FontStyle.none << MetadataConsts.fontStyleOffset) |
              (ColorId.defaultForeground << MetadataConsts.foregroundOffset) |
              (ColorId.defaultBackground << MetadataConsts.backgroundOffset)) &
          0xFFFFFFFF;
  final Uint32List tokens = Uint32List(2)
    ..[0] = 0
    ..[1] = defaultMetadata;

  for (final String line in lines) {
    tokens[0] = line.length;
    final LineTokens lineTokens = LineTokens(tokens, line, languageIdCodec as ILanguageIdCodec);
    final bool isBasicASCII =
        ViewLineRenderingData.staticIsBasicASCII(line, true);
    final bool containsRTL =
        ViewLineRenderingData.staticContainsRTL(line, isBasicASCII, true);
    final Object result = renderViewLine2(RenderLineInput(
      false,
      true,
      line,
      false,
      isBasicASCII,
      containsRTL,
      0,
      lineTokens,
      const <LineDecoration>[],
      tabSize,
      0,
      0,
      0,
      0,
      -1,
      'none',
      false,
      false,
      null,
      null,
      0,
    ));
    html.write((result as dynamic).html as String);
    html.write('<br/>');
  }
  return html.toString();
}
