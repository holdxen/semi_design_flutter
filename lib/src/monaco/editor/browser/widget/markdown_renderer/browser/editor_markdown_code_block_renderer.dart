// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/widget/markdown_renderer/browser/
// editorMarkdownCodeBlockRenderer.ts @bfbf12b (80 lines). Translated 1:1.
//
// Adaptations: erased services / DOM objects are read via `as dynamic`;
// CSS side-effect import (`renderedMarkdown.css`) has no Dart equivalent.
// ---------------------------------------------------------------------------

import '../../../../../base/browser/dom.dart' as dom;
import '../../../../../base/browser/trusted_types.dart'
    show createTrustedTypesPolicy;
import '../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../common/config/font_info.dart' show BareFontInfo;
import '../../../../common/config/font_info_from_settings.dart'
    show RawFontSettingsOptions, createBareFontInfoFromRawSettings;
import '../../../../common/languages/modes_registry.dart'
    show PLAINTEXT_LANGUAGE_ID;
import '../../../../common/languages/text_to_html_tokenizer.dart'
    show tokenizeToString;
import '../../../config/dom_font_info.dart' show applyFontInfo;
import '../../../editor_browser.dart' show isCodeEditor;

/// Minimal options carrier (source: `IMarkdownRendererExtraOptions`).
class IMarkdownRendererExtraOptions {
  IMarkdownRendererExtraOptions({this.context});

  final Object? context;
}

/// 1:1: `export class EditorMarkdownCodeBlockRenderer`
class EditorMarkdownCodeBlockRenderer {
  EditorMarkdownCodeBlockRenderer(
    this._configurationService,
    this._languageService,
  );

  static final Object? _ttpTokenizer = createTrustedTypesPolicy(
      'tokenizeToString', <String, Object?>{'createHTML': (String html) => html});

  final Object _configurationService;
  final Object _languageService;

  /// 1:1: `renderCodeBlock`
  Future<Object> renderCodeBlock(String? languageAlias, String value,
      IMarkdownRendererExtraOptions options) async {
    final Object? editor = isCodeEditor(options.context) ? options.context : null;

    // In markdown, it is possible that we stumble upon language aliases
    // (e.g.js instead of javascript). It is possible no alias is given, in
    // which case we fall back to the current editor lang.
    String? languageId;
    if (languageAlias != null) {
      languageId = (_languageService as dynamic)
          .getLanguageIdByLanguageName(languageAlias) as String?;
    } else if (editor != null) {
      languageId = (editor as dynamic).getModel()?.getLanguageId() as String?;
    }
    if (languageId == null || languageId.isEmpty) {
      languageId = PLAINTEXT_LANGUAGE_ID;
    }
    final String html = await tokenizeToString(
        _languageService as dynamic, value, languageId);

    final Object content = _ttpTokenizer != null
        ? ((_ttpTokenizer as dynamic).createHTML(html) as Object?) ?? html
        : html;

    final Object root = dom.document.createElement('span');
    (root as dynamic).innerHTML = content;
    // eslint-disable-next-line eslint-js/no-restricted-syntax
    final Object? codeElement = (root as dynamic).querySelector('.monaco-tokenized-source');
    if (!dom.isHTMLElement(codeElement)) {
      return dom.document.createElement('span');
    }

    applyFontInfo(codeElement as dom.DomElement, getFontInfo(editor));

    return root;
  }

  BareFontInfo getFontInfo(Object? editor) {
    // Use editor's font if we have one
    if (editor != null) {
      return (editor as dynamic).getOption(EditorOption.fontInfo) as BareFontInfo;
    } else {
      // Otherwise use the global font settings. Pass in fake pixel ratio of 1
      // since we only need the font info to apply font family.
      final Object raw = (_configurationService as dynamic).getValue('editor');
      final String? fontFamily = (raw as dynamic).fontFamily as String?;
      return createBareFontInfoFromRawSettings(
          RawFontSettingsOptions(fontFamily: fontFamily), 1);
    }
  }
}
