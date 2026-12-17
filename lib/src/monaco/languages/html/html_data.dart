// HTML language facts used by the parser, folding, links and metadata.
//
// Sources (all from the local Monaco 0.57 / VS Code checkouts):
//   * [htmlVoidElements] — the default `@vscode/web-custom-data` provider's
//     `void` tags, i.e. `HTMLDataManager.getVoidElements('html')` for
//     `getLanguageService({ useDefaultDataProvider: true })` (what the Monaco
//     HTML worker creates). Captured verbatim (sorted) as
//     `data.voidElements` in
//     `test/monaco/languages/html/reference/upstream_html_reference.json`
//     from `lib/umd/languageFacts/data/webCustomData.js`. Note that it differs
//     from the `EMPTY_ELEMENTS` list embedded in VS Code's
//     `extensions/html/language-configuration.json` indentation/on-enter
//     regexes: the configuration lists `keygen` and `menuitem` as empty
//     elements, the data provider does not (upstream treats `<keygen>` as a
//     normal element for parsing/folding). [htmlEmptyElements] keeps the
//     language-configuration list for the regexes.
//   * [htmlPathTagAndAttributes] — `PATH_TAG_AND_ATTR` from
//     `lib/umd/languageFacts/dataManager.js` (`HTMLDataManager.isPathAttribute`
//     first accepts any `src`/`href` attribute, then consults this table).
//   * [htmlPathAttributes] — the literal set checked before the table.
//
// Pure Dart: const data, no imports.

/// Default-data-provider void elements, in upstream sorted order
/// (`HTMLDataManager.getVoidElements`), captured from Monaco 0.57
/// `vscode-html-languageservice@5.2.0`.
const List<String> htmlVoidElements = <String>[
  'area',
  'base',
  'br',
  'col',
  'embed',
  'hr',
  'img',
  'input',
  'link',
  'meta',
  'param',
  'source',
  'track',
  'wbr',
];

/// The `EMPTY_ELEMENTS` list from VS Code `extensions/html/language-configuration.json`
/// (embedded in the `onEnterRules`/`indentationRules` patterns), plus the
/// `frame` entry used by the indentation rule.
const List<String> htmlEmptyElements = <String>[
  'area',
  'base',
  'br',
  'col',
  'embed',
  'hr',
  'img',
  'input',
  'keygen',
  'link',
  'menuitem',
  'meta',
  'param',
  'source',
  'track',
  'wbr',
];

/// Tags/attributes for which `HTMLDataManager.isPathAttribute` returns true
/// beyond the universal `src`/`href` check (transcribed from
/// `PATH_TAG_AND_ATTR`, `lib/umd/languageFacts/dataManager.js`).
const Map<String, List<String>> htmlPathTagAndAttributes =
    <String, List<String>>{
      'a': <String>['href'],
      'area': <String>['href'],
      'body': <String>['background'],
      'blockquote': <String>['cite'],
      'del': <String>['cite'],
      'form': <String>['action'],
      'frame': <String>['src', 'longdesc'],
      'img': <String>['src', 'longdesc'],
      'ins': <String>['cite'],
      'link': <String>['href'],
      'object': <String>['data'],
      'q': <String>['cite'],
      'script': <String>['src'],
      'audio': <String>['src'],
      'button': <String>['formaction'],
      'command': <String>['icon'],
      'embed': <String>['src'],
      'html': <String>['manifest'],
      'input': <String>['src', 'formaction'],
      'source': <String>['src'],
      'track': <String>['src'],
      'video': <String>['src', 'poster'],
    };

/// Attributes that are path attributes for every tag
/// (`HTMLDataManager.isPathAttribute`).
const Set<String> htmlPathAttributes = <String>{'src', 'href'};

/// Immutable HTML data used by the language core: the effective void-element
/// list and the path-attribute table.
///
/// Upstream resolves void elements from the *data providers* of the language
/// service instance; custom data is out of scope for this slice, so this is
/// the default provider view and it can be overridden per instance.
class HtmlData {
  const HtmlData({
    this.voidElements = htmlVoidElements,
    this.pathTagAndAttributes = htmlPathTagAndAttributes,
  });

  /// The default-provider data (what Monaco's HTML worker uses).
  static const HtmlData defaults = HtmlData();

  final List<String> voidElements;
  final Map<String, List<String>> pathTagAndAttributes;

  /// Upstream `HTMLDataManager.isVoidElement(e, voidElements)`: case-insensitive
  /// membership in the (sorted) void-element list.
  bool isVoidElement(String? element) {
    if (element == null || element.isEmpty) return false;
    return voidElements.contains(element.toLowerCase());
  }

  /// Upstream `HTMLDataManager.isPathAttribute(tag, attr)`: `src`/`href` first,
  /// then the per-tag table (an unknown tag has no path attributes beyond
  /// `src`/`href`).
  bool isPathAttribute(String tag, String attribute) {
    if (htmlPathAttributes.contains(attribute)) return true;
    final List<String>? attributes = pathTagAndAttributes[tag];
    return attributes != null && attributes.contains(attribute);
  }
}
