// HTML document links.
//
// Port of `vscode-html-languageservice@5.2.0`'s `services/htmlLinks.js`
// (`HTMLDocumentLinks.findDocumentLinks` + its `normalizeRef` /
// `validateRef` / `getWorkspaceUrl` / `createLink` / `validateAndCleanURI`
// helpers), the implementation Monaco's HTML worker calls with
// `findDocumentLinks(document, null)`, and VS Code's HTML server calls with a
// `DocumentContext`:
//
//   * only path attributes produce links: `src`/`href` on any tag first, then
//     the upstream `PATH_TAG_AND_ATTR` table (see `html_data.dart`);
//   * the link range covers the attribute value *without* its quotes;
//   * `javascript:` values, values containing line breaks, empty/space values
//     and `{{...}}` handlebars values are rejected by `validateRef`;
//   * the raw value is cleaned through vscode-uri semantics
//     (`validateAndCleanURI`): a `file` URI with a query loses its query,
//     a `file` URI with a fragment that is not the document's own `#` fragment
//     loses its fragment (see `html_uri.dart`);
//   * `<base href="...">` sets the base used for later relative links (the
//     base tag's own href is never a link, and only the first base wins);
//   * same-document `#id` links are rewritten to `<documentUri>#<line>,<column>`
//     of the first matching `id` attribute value (1-based line and column),
//     or to the plain document URI when the id is not found.
//
// Documented deviations:
//   * with a [HtmlDocumentContext] whose resolver mirrors VS Code's server
//     (`HtmlWorkspaceDocumentContext`), a `<base href="sub/">` resolution keeps
//     its trailing slash (Dart `Uri`), while upstream vscode-uri's
//     `resolvePath` drops it; `base_tag`/`base_then_subdir`/`two_bases` targets
//     therefore differ from the captured reference (asserted explicitly in
//     `test/monaco/languages/html/html_links_test.dart`);
//   * `resolveLink` (lazy target resolution) is not part of this slice: the
//     upstream HTML link provider returns resolved links only.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'html_data.dart';
import 'html_document_context.dart';
import 'html_parser.dart';
import 'html_scanner.dart';
import 'html_text_document.dart';
import 'html_uri.dart';

/// A document link (`vscode-languageserver-types` `DocumentLink`).
class HtmlDocumentLink {
  const HtmlDocumentLink({
    required this.range,
    this.target,
    this.tooltip,
  });

  final Range range;

  /// Upstream `target`: a URI string (possibly a `file:///#line,column`
  /// pseudo-URI for same-document links), or `null` when the link could not be
  /// resolved (`validateAndCleanURI` returned `undefined`).
  final String? target;

  final String? tooltip;

  @override
  String toString() =>
      'HtmlDocumentLink(${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn} -> $target)';
}

final RegExp _javascriptPrefix = RegExp(r'^\s*javascript:', caseSensitive: false);
final RegExp _lineBreak = RegExp(r'[\n\r]');
final RegExp _schemePrefix = RegExp(r'^(\w[\w\d+.-]*):');
final RegExp _hashPrefix = RegExp(r'^#', caseSensitive: false);
final RegExp _protocolRelative = RegExp(r'^//', caseSensitive: false);
final RegExp _leadingWhitespace = RegExp(r'^\s*');
final RegExp _handlebars = RegExp(r'\{\{|\}\}');
final RegExp _refPattern = RegExp(
  r'\b(w[\w\d+.-]*:\/\/)?[^\s()<>]+(?:\([\w\d]+\)|([^[:punct:]\s]|\/?))',
);

/// Upstream `normalizeRef(url)`.
String htmlNormalizeRef(String url) {
  if (url.isEmpty) return url;
  final String first = url[0];
  final String last = url[url.length - 1];
  if (first == last && (first == "'" || first == '"')) {
    return url.substring(1, url.length - 1);
  }
  return url;
}

/// Upstream `validateRef(url, languageId)`.
///
/// The POSIX class `[[:punct:]]` is a JavaScript-compatibility quirk: JS
/// regular expressions do not support POSIX classes, so the class is the literal
/// set `: [ p u n c t ]` minus whitespace. Dart's RegExp behaves the same, so
/// the pattern is carried verbatim.
bool htmlValidateRef(String url, String languageId) {
  if (url.isEmpty) return false;
  if (languageId == 'handlebars' && _handlebars.hasMatch(url)) return false;
  return _refPattern.hasMatch(url);
}

class HtmlDocumentLinks {
  const HtmlDocumentLinks._();

  /// Upstream `HTMLDocumentLinks.findDocumentLinks`.
  ///
  /// [documentUri] is the linked document's URI (upstream `document.uri`);
  /// [context] mirrors upstream `documentContext` (`null` is what Monaco's
  /// HTML worker passes).
  static List<HtmlDocumentLink> find(
    HtmlTextDocument document, {
    required String documentUri,
    HtmlDocumentContext? context,
    String languageId = 'html',
    HtmlData data = HtmlData.defaults,
  }) {
    final List<HtmlDocumentLink> newLinks = <HtmlDocumentLink>[];
    final HtmlScanner scanner = HtmlScanner.create(document.text, initialOffset: 0);
    HtmlTokenType token = scanner.scan();
    String? lastAttributeName;
    String? lastTagName;
    bool afterBase = false;
    String? base;
    final Map<String, int> idLocations = <String, int>{};

    while (token != HtmlTokenType.eos) {
      switch (token) {
        case HtmlTokenType.startTag:
          lastTagName = scanner.getTokenText().toLowerCase();
          if (base == null) afterBase = lastTagName == 'base';
        case HtmlTokenType.attributeName:
          lastAttributeName = scanner.getTokenText().toLowerCase();
        case HtmlTokenType.attributeValue:
          final String? tag = lastTagName;
          final String? attribute = lastAttributeName;
          if (tag != null &&
              attribute != null &&
              data.isPathAttribute(tag, attribute)) {
            final String attributeValue = scanner.getTokenText();
            if (!afterBase) {
              // Do not highlight the base link itself.
              final HtmlDocumentLink? link = _createLink(
                document,
                context,
                attributeValue,
                scanner.getTokenOffset(),
                scanner.getTokenEnd(),
                base,
                documentUri,
                languageId,
              );
              if (link != null) newLinks.add(link);
            }
            if (afterBase && base == null) {
              base = htmlNormalizeRef(attributeValue);
              if (base.isNotEmpty && context != null) {
                base = context.resolveReference(base, documentUri);
              }
            }
            afterBase = false;
            lastAttributeName = null;
          } else if (attribute == 'id') {
            final String id = htmlNormalizeRef(scanner.getTokenText());
            idLocations[id] = scanner.getTokenOffset();
          }
        case HtmlTokenType.startCommentTag:
        case HtmlTokenType.comment:
        case HtmlTokenType.endCommentTag:
        case HtmlTokenType.startDoctypeTag:
        case HtmlTokenType.doctype:
        case HtmlTokenType.endDoctypeTag:
        case HtmlTokenType.startTagOpen:
        case HtmlTokenType.endTagOpen:
        case HtmlTokenType.endTagClose:
        case HtmlTokenType.startTagClose:
        case HtmlTokenType.startTagSelfClose:
        case HtmlTokenType.endTag:
        case HtmlTokenType.delimiterAssign:
        case HtmlTokenType.content:
        case HtmlTokenType.whitespace:
        case HtmlTokenType.unknown:
        case HtmlTokenType.script:
        case HtmlTokenType.styles:
        case HtmlTokenType.eos:
          break;
      }
      token = scanner.scan();
    }

    // Change local links with ids to actual positions.
    final List<HtmlDocumentLink> result = <HtmlDocumentLink>[];
    final String localWithHash = '$documentUri#';
    for (final HtmlDocumentLink link in newLinks) {
      final String? target = link.target;
      if (target != null && target.startsWith(localWithHash)) {
        final String id = target.substring(localWithHash.length);
        final int? offset = idLocations[id];
        String newTarget;
        if (offset != null) {
          final Position position = document.positionAt(offset);
          newTarget =
              '$localWithHash${position.lineNumber},${position.column}';
        } else {
          newTarget = documentUri;
        }
        result.add(
          HtmlDocumentLink(range: link.range, target: newTarget, tooltip: link.tooltip),
        );
      } else {
        result.add(link);
      }
    }
    return result;
  }

  /// Upstream `getWorkspaceUrl(documentUri, tokenContent, documentContext,
  /// base)`; returns `null` for values that cannot be a link.
  static String? _getWorkspaceUrl(
    String documentUri,
    String tokenContent,
    HtmlDocumentContext? documentContext,
    String? base,
  ) {
    if (_javascriptPrefix.hasMatch(tokenContent) ||
        _lineBreak.hasMatch(tokenContent)) {
      return null;
    }
    tokenContent = tokenContent.replaceFirst(_leadingWhitespace, '');
    final Match? match = _schemePrefix.firstMatch(tokenContent);
    if (match != null) {
      // Absolute link that needs no treatment.
      final String scheme = match.group(1)!.toLowerCase();
      if (scheme == 'http' || scheme == 'https' || scheme == 'file') {
        return tokenContent;
      }
      return null;
    }
    if (_hashPrefix.hasMatch(tokenContent)) {
      return '$documentUri$tokenContent';
    }
    if (_protocolRelative.hasMatch(tokenContent)) {
      // Absolute link that does not name the protocol.
      final String pickedScheme = documentUri.startsWith('https://')
          ? 'https'
          : 'http';
      return '$pickedScheme:${tokenContent.replaceFirst(_leadingWhitespace, '')}';
    }
    if (documentContext != null) {
      final String effectiveBase = (base == null || base.isEmpty)
          ? documentUri
          : base;
      return documentContext.resolveReference(tokenContent, effectiveBase);
    }
    return tokenContent;
  }

  /// Upstream `createLink`.
  static HtmlDocumentLink? _createLink(
    HtmlTextDocument document,
    HtmlDocumentContext? documentContext,
    String attributeValue,
    int startOffset,
    int endOffset,
    String? base,
    String documentUri,
    String languageId,
  ) {
    final String tokenContent = htmlNormalizeRef(attributeValue);
    if (!htmlValidateRef(tokenContent, languageId)) return null;
    if (tokenContent.length < attributeValue.length) {
      startOffset++;
      endOffset--;
    }
    final String? workspaceUrl = _getWorkspaceUrl(
      documentUri,
      tokenContent,
      documentContext,
      base,
    );
    if (workspaceUrl == null) return null;
    final String? target = _validateAndCleanUri(workspaceUrl, documentUri);
    final Position start = document.positionAt(startOffset);
    final Position end = document.positionAt(endOffset);
    return HtmlDocumentLink(
      range: Range(
        start.lineNumber,
        start.column,
        end.lineNumber,
        end.column,
      ),
      target: target,
    );
  }

  /// Upstream `validateAndCleanURI(uriStr, document)`; `null` mirrors
  /// upstream `undefined`.
  static String? _validateAndCleanUri(String uriStr, String documentUri) {
    try {
      HtmlUri uri = HtmlUri.parse(uriStr);
      String cleaned = uriStr;
      if (uri.scheme == 'file' && uri.query.isNotEmpty) {
        uri = uri.withQueryNull();
        cleaned = uri.toStringSkipEncoding();
      }
      if (uri.scheme == 'file' &&
          uri.fragment.isNotEmpty &&
          !(cleaned.startsWith(documentUri) &&
              cleaned.length > documentUri.length &&
              cleaned.codeUnitAt(documentUri.length) == 0x23)) {
        return uri.withFragmentNull().toStringSkipEncoding();
      }
      return cleaned;
    } catch (_) {
      return null;
    }
  }
}

/// Finds the node containing [offset] in [document] (helper mirroring
/// upstream `htmlDocument.findNodeAt`, used by tests and by future hover/
/// highlight work).
HtmlNode htmlNodeAt(HtmlDocument document, int offset) =>
    document.findNodeAt(offset);
