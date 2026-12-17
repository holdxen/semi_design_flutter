// HTML hover.
//
// Port of `vscode-html-languageservice@5.2.0`'s
// `services/htmlHover.js#HTMLHover.doHover`, the entry Monaco 0.57's HTML worker
// calls (`htmlWorker.ts` `doHover` -> `languageService.doHover`).
//
// Behavior preserved 1:1 (asserted against `hover` in
// `test/monaco/languages/html/reference/upstream_html_reference.json`):
//   * hovering a start/end tag name shows `generateDocumentation` for the tag
//     (description + `[MDN Reference](url)` links) and the tag-name range;
//   * an attribute name shows the attribute documentation; attribute values show
//     the documentation of the matching value (`provideValues(tag, attribute)`);
//   * a character entity (`&amp;`, `&lt;`, ...) shows the untranslated
//     `@vscode/l10n` message `Character entity representing '<char>', unicode
//     equivalent '<U+xxxx>'` with the entity range;
//   * the lookup order is exactly upstream's: end tag name (when the cursor is
//     inside `</tag>`), start tag name, attribute name, entity, attribute value;
//     a node without a tag (plain content) never hovers.
//
// Contents shapes: upstream `Hover.contents` is a `MarkupContent`
// (`{kind: 'markdown'|'plaintext', value}`) for data documentation and a bare
// string for entity hovers; [HtmlHover] keeps the three shapes
// ([HtmlHoverContentsKind]) so the tests can compare the captured JSON field by
// field, and [HtmlHover.toMarkdownString] renders one string for this package's
// `MonacoHover.contents`.
//
// Documented deviations (none functional):
//   * upstream's `getTagHover(currTag, range, open)` has an unused `open`
//     parameter; this port drops it;
//   * upstream checks `attr.description` truthiness before generating
//     documentation; [HtmlAttributeData.description] is already nullable, so the
//     null check is equivalent.
//
// Pure Dart: `HtmlTextDocument`, `HtmlDocument`, `HtmlScanner`, `Range`/`Position`;
// no Flutter, no controller, no `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'html_data.dart';
import 'html_documentation.dart';
import 'html_parser.dart';
import 'html_scanner.dart';
import 'html_text_document.dart';

/// Shape of the upstream `Hover.contents` value.
enum HtmlHoverContentsKind {
  /// `MarkupContent` with `kind: 'markdown'`.
  markdown,

  /// `MarkupContent` with `kind: 'plaintext'` (client without markdown).
  plaintext,

  /// A bare string (upstream entity hover).
  string,
}

/// Hover result (upstream `Hover`).
class HtmlHover {
  const HtmlHover({required this.kind, required this.value, this.range});

  final HtmlHoverContentsKind kind;

  /// `MarkupContent.value` for markup hovers; the string for [string].
  final String value;

  final Range? range;

  bool get isMarkup => kind != HtmlHoverContentsKind.string;

  /// Renders the hover for `MonacoHover.contents` (the existing hover provider
  /// interface carries a single string): both markup kinds render their markdown
  /// value, and the bare entity string is used as-is.
  String toMarkdownString() => value;

  @override
  String toString() => 'HtmlHover(${kind.name}, ${value.length} chars, $range)';
}

/// Unresolved `@vscode/l10n` message for entity hover documentation (same
/// English text as the reference capture).
const String _entityHoverMessage =
    "Character entity representing '{0}', unicode equivalent '{1}'";

/// HTML hover service (upstream `HTMLHover.doHover`).
class HtmlHoverComputer {
  const HtmlHoverComputer({
    this.data = HtmlData.defaults,
    this.options = const HtmlDocumentationOptions(),
    this.supportsMarkdown = true,
  });

  final HtmlData data;

  /// Upstream `options` (`{documentation, references}` from `html.hover`).
  final HtmlDocumentationOptions options;

  /// Upstream `doesSupportMarkdown()` (client capabilities).
  final bool supportsMarkdown;

  /// Computes the hover at 1-based [position] in [document].
  HtmlHover? compute(
    HtmlTextDocument document,
    Position position, {
    HtmlDocument? htmlDocument,
  }) {
    final String text = document.text;
    final int offset = document.offsetAt(position);
    final HtmlDocument parsed =
        htmlDocument ?? HtmlParser(data: data).parseDocument(document);
    final HtmlNode node = parsed.findNodeAt(offset);
    final String? tag = node.tag;
    if (tag == null) return null;

    HtmlHover? tagHover(String currTag, Range range) {
      for (final HtmlTagData tagData in data.provideTags()) {
        if (tagData.name.toLowerCase() == currTag.toLowerCase()) {
          final HtmlMarkupContent markup =
              htmlTagDocumentation(
                tagData,
                options: options,
                supportsMarkdown: supportsMarkdown,
              ) ??
              HtmlMarkupContent(
                supportsMarkdown ? 'markdown' : 'plaintext',
                '',
              );
          return HtmlHover(
            kind: markup.isMarkdown
                ? HtmlHoverContentsKind.markdown
                : HtmlHoverContentsKind.plaintext,
            value: markup.value,
            range: range,
          );
        }
      }
      return null;
    }

    HtmlHover? attrHover(String currTag, String currAttr, Range range) {
      for (final HtmlAttributeData attribute in data.provideAttributes(currTag)) {
        if (currAttr == attribute.name && attribute.description != null) {
          final HtmlMarkupContent? markup = htmlAttributeDocumentation(
            attribute,
            options: options,
            supportsMarkdown: supportsMarkdown,
          );
          if (markup != null) {
            return HtmlHover(
              kind: markup.isMarkdown
                  ? HtmlHoverContentsKind.markdown
                  : HtmlHoverContentsKind.plaintext,
              value: markup.value,
              range: range,
            );
          }
        }
      }
      return null;
    }

    HtmlHover? attrValueHover(
      String currTag,
      String currAttr,
      String currAttrValue,
      Range range,
    ) {
      for (final HtmlAttributeValueData value
          in data.provideValues(currTag, currAttr)) {
        if (currAttrValue == value.name && value.description != null) {
          final HtmlMarkupContent? markup = htmlAttributeValueDocumentation(
            value,
            options: options,
            supportsMarkdown: supportsMarkdown,
          );
          if (markup != null) {
            return HtmlHover(
              kind: markup.isMarkdown
                  ? HtmlHoverContentsKind.markdown
                  : HtmlHoverContentsKind.plaintext,
              value: markup.value,
              range: range,
            );
          }
        }
      }
      return null;
    }

    HtmlHover? entityHover(Range range) {
      final String currEntity = _filterEntity(text, offset);
      for (final HtmlEntityData entity in data.entities) {
        if ('&${entity.name}' == currEntity) {
          final String code =
              entity.char.codeUnitAt(0).toRadixString(16).toUpperCase();
          String hex = 'U+';
          if (code.length < 4) {
            hex += '0' * (4 - code.length);
          }
          hex += code;
          final String documentation = _entityHoverMessage
              .replaceAll('{0}', entity.char)
              .replaceAll('{1}', hex);
          return HtmlHover(
            kind: HtmlHoverContentsKind.string,
            value: documentation,
            range: range,
          );
        }
      }
      return null;
    }

    Range? tagNameRange(HtmlTokenType tokenType, int startOffset) {
      final HtmlScanner scanner =
          HtmlScanner.create(text, initialOffset: startOffset);
      HtmlTokenType token = scanner.scan();
      while (token != HtmlTokenType.eos &&
          (scanner.getTokenEnd() < offset ||
              (scanner.getTokenEnd() == offset && token != tokenType))) {
        token = scanner.scan();
      }
      if (token == tokenType && offset <= scanner.getTokenEnd()) {
        final Position start = document.positionAt(scanner.getTokenOffset());
        final Position end = document.positionAt(scanner.getTokenEnd());
        return Range(
          start.lineNumber,
          start.column,
          end.lineNumber,
          end.column,
        );
      }
      return null;
    }

    Range? entityRange() {
      int k = offset - 1;
      int characterStart = position.column;
      while (k >= 0 && _isLetterOrDigit(text, k)) {
        k--;
        characterStart--;
      }
      int n = k + 1;
      int characterEnd = characterStart;
      while (_isLetterOrDigit(text, n)) {
        n++;
        characterEnd++;
      }
      if (k >= 0 && text[k] == '&') {
        if (_charAt(text, n) == ';') {
          return Range(
            position.lineNumber,
            characterStart,
            position.lineNumber,
            characterEnd + 1,
          );
        }
        return Range(
          position.lineNumber,
          characterStart,
          position.lineNumber,
          characterEnd,
        );
      }
      return null;
    }

    String? scanAttrAndAttrValue(int nodeStart, int attrValueStart) {
      final HtmlScanner scanner =
          HtmlScanner.create(text, initialOffset: nodeStart);
      HtmlTokenType token = scanner.scan();
      String? prevAttr;
      while (token != HtmlTokenType.eos &&
          scanner.getTokenEnd() <= attrValueStart) {
        token = scanner.scan();
        if (token == HtmlTokenType.attributeName) {
          prevAttr = scanner.getTokenText();
        }
      }
      return prevAttr;
    }

    final int? endTagStart = node.endTagStart;
    if (endTagStart != null && offset >= endTagStart) {
      final Range? tagRange = tagNameRange(HtmlTokenType.endTag, endTagStart);
      if (tagRange != null) return tagHover(tag, tagRange);
      return null;
    }
    final Range? startTagRange = tagNameRange(HtmlTokenType.startTag, node.start);
    if (startTagRange != null) return tagHover(tag, startTagRange);
    final Range? attrRange = tagNameRange(HtmlTokenType.attributeName, node.start);
    if (attrRange != null) {
      final String attr = _rangeText(document, text, attrRange);
      return attrHover(tag, attr, attrRange);
    }
    final Range? entity = entityRange();
    if (entity != null) return entityHover(entity);
    final Range? attrValueRange =
        tagNameRange(HtmlTokenType.attributeValue, node.start);
    if (attrValueRange != null) {
      final String attrValue =
          _trimQuotes(_rangeText(document, text, attrValueRange));
      final String? matchAttr =
          scanAttrAndAttrValue(
        node.start,
        document.offsetAt(
          Position(attrValueRange.startLineNumber, attrValueRange.startColumn),
        ),
      );
      if (matchAttr != null) {
        return attrValueHover(tag, matchAttr, attrValue, attrValueRange);
      }
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
// Upstream helpers.
// ---------------------------------------------------------------------------

String _rangeText(HtmlTextDocument document, String text, Range range) {
  final int start = document.offsetAt(
    Position(range.startLineNumber, range.startColumn),
  );
  final int end = document.offsetAt(
    Position(range.endLineNumber, range.endColumn),
  );
  if (start >= end) return '';
  return text.substring(start, end);
}

/// Upstream `trimQuotes` (htmlHover.js): strips at most one quote per side;
/// strings of length <= 1 lose their first quote.
String _trimQuotes(String s) {
  if (s.length <= 1) return s.replaceFirst(RegExp('["\']'), '');
  String value = s;
  if (value[0] == "'" || value[0] == '"') value = value.substring(1);
  if (value.isNotEmpty &&
      (value[value.length - 1] == "'" || value[value.length - 1] == '"')) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

/// Upstream `filterEntity`: the `&name;` token around [offset] (always
/// terminated with `;`, so legacy entity names without it never match).
String _filterEntity(String text, int offset) {
  int k = offset - 1;
  final StringBuffer buffer = StringBuffer('&');
  while (k >= 0 && _isLetterOrDigit(text, k)) {
    k--;
  }
  k = k + 1;
  while (_isLetterOrDigit(text, k)) {
    buffer.write(text[k]);
    k += 1;
  }
  buffer.write(';');
  return buffer.toString();
}

String _charAt(String text, int index) {
  if (index < 0 || index >= text.length) return '';
  return text[index];
}

bool _isLetterOrDigit(String text, int index) {
  if (index < 0 || index >= text.length) return false;
  final int c = text.codeUnitAt(index);
  return (0x61 <= c && c <= 0x7a) ||
      (0x41 <= c && c <= 0x5a) ||
      (0x30 <= c && c <= 0x39);
}
