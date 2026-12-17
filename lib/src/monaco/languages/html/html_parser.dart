// HTML document parser.
//
// Port of `vscode-html-languageservice@5.2.0`'s `parser/htmlParser.js`
// (`Node` + `HTMLParser.parseDocument` / `.parse`), the tolerant node tree the
// language service's symbols, folding helper and other features consume.
//
// Semantics preserved 1:1:
//   * the tree is built from the scanner with `emitPseudoCloseTags: true`, so an
//     unterminated start tag (`<div <span>`) closes the outer node at the
//     pseudo-close token (offset without a `>`), leaving `startTagEnd == null`;
//   * `tag`, attribute names and attribute values keep the raw token text (case
//     included; `nextElementName` lower-cases only the scanner's internal
//     `lastTag`, not the token text). Attribute values therefore include the
//     surrounding quotes (`"a"`), and valueless attributes map to `null`;
//   * void elements (`<br>`) and self-closing tags (`<br/>`) are `closed` with
//     `end == startTagEnd`; an extra `</br>` does not attach to them;
//   * a mismatched end tag force-closes inner nodes (`closed = false`,
//     `end = endTagStart` of the tag that closed the ancestor) and closes the
//     nearest matching ancestor;
//   * remaining open nodes at EOF get `end = text.length`, `closed = false`;
//   * duplicate attributes are last-write-wins (the map keeps the first
//     insertion position with the last value, like a JS object).
//
// Additions beyond upstream `Node` (documented): [HtmlNode.tagNameRange]
// (offset range of the raw tag name, used by symbols/validation/tests) and
// [HtmlDocument.nodes] (a depth-first snapshot for consumers that need to walk
// the whole tree).
//
// Coordinates are 0-based UTF-16 offsets here (upstream `Node.start/end` are
// offsets); callers convert through `HtmlTextDocument.positionAt`.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'html_data.dart';
import 'html_scanner.dart';
import 'html_text_document.dart';

/// Upstream `Node` (htmlParser.js) plus the documented additions.
class HtmlNode {
  HtmlNode(
    this.start,
    this.end,
    this.children,
    this.parent, {
    this.tag,
    this.attributes,
  });

  /// Raw tag name (scanner token text, case preserved), or `null` for text
  /// that produced a node without a tag name (only the document root).
  String? tag;

  /// Offset of `<` that opened this node.
  int start;

  /// Node end offset (end tag end, self-close end, or EOF).
  int end;

  /// Offset right after the start tag's `>` (or after `/>`); `null` when the
  /// start tag never closed (`<div <span>`, `<div` at EOF).
  int? startTagEnd;

  /// Offset of the `EndTagOpen` token that closed this node; `null` when the
  /// node was closed by self-closing, void-element handling or force-closed.
  int? endTagStart;

  /// Upstream `closed`: true when a matching end tag / self-close / void
  /// element closed the node, false for force-closed and EOF-open nodes.
  bool closed = false;

  /// Child nodes in document order.
  final List<HtmlNode> children;

  /// Parent node; the document root has no parent.
  final HtmlNode? parent;

  /// Attribute name -> raw value (`null` for valueless attributes). Raw means
  /// the token text including quotes.
  Map<String, String?>? attributes;

  /// Upstream `Node.attributeNames`.
  List<String> get attributeNames =>
      attributes == null ? <String>[] : attributes!.keys.toList();

  /// Upstream `Node.isSameTag(tagInLowerCase)`.
  ///
  /// `tagInLowerCase` is the lower-cased end-tag name (or `null` when the end
  /// tag had no name, e.g. `</>`).
  bool isSameTag(String? tagInLowerCase) {
    final String? ownTag = tag;
    if (ownTag == null) return tagInLowerCase == null;
    return tagInLowerCase != null &&
        ownTag.length == tagInLowerCase.length &&
        ownTag.toLowerCase() == tagInLowerCase;
  }

  /// Upstream `Node.firstChild` (`null` when there is none).
  HtmlNode? get firstChild => children.isEmpty ? null : children.first;

  /// Upstream `Node.lastChild` (`null` when there is none).
  HtmlNode? get lastChild => children.isEmpty ? null : children.last;

  /// Name range: `<` + the raw tag name as written. Upstream has no such
  /// member; offset arithmetic only (clamped to the node's start tag).
  Range tagNameRange(HtmlTextDocument document) {
    final String? name = tag;
    final int nameStart = start + 1;
    final int nameEnd = name == null ? start : nameStart + name.length;
    return Range(
      document.positionAt(start).lineNumber,
      document.positionAt(start).column,
      document.positionAt(nameEnd).lineNumber,
      document.positionAt(nameEnd).column,
    );
  }

  /// Upstream `Node.findNodeBefore(offset)`.
  HtmlNode findNodeBefore(int offset) {
    final int idx = _findFirst(children, (HtmlNode c) => offset <= c.start) - 1;
    if (idx >= 0) {
      final HtmlNode child = children[idx];
      if (offset > child.start) {
        if (offset < child.end) {
          return child.findNodeBefore(offset);
        }
        final HtmlNode? lastChild = child.lastChild;
        if (lastChild != null && lastChild.end == child.end) {
          return child.findNodeBefore(offset);
        }
        return child;
      }
    }
    return this;
  }

  /// Upstream `Node.findNodeAt(offset)`.
  HtmlNode findNodeAt(int offset) {
    final int idx = _findFirst(children, (HtmlNode c) => offset <= c.start) - 1;
    if (idx >= 0) {
      final HtmlNode child = children[idx];
      if (offset > child.start && offset <= child.end) {
        return child.findNodeAt(offset);
      }
    }
    return this;
  }

  /// Upstream `findFirst` (`utils/arrays.js`): binary search for the least
  /// index whose predicate is true, `length` when none is.
  static int _findFirst(
    List<HtmlNode> array,
    bool Function(HtmlNode node) predicate,
  ) {
    int low = 0;
    int high = array.length;
    if (high == 0) return 0;
    while (low < high) {
      final int mid = (low + high) >> 1;
      if (predicate(array[mid])) {
        high = mid;
      } else {
        low = mid + 1;
      }
    }
    return low;
  }

  @override
  String toString() =>
      'HtmlNode(${tag ?? '?'}, $start..$end, closed=$closed, '
      '${children.length} children)';
}

/// Upstream `HTMLDocument`.
class HtmlDocument {
  HtmlDocument({required this.text, required this.roots});

  /// The document text (kept for offset-based helpers and tests).
  final String text;

  /// Top-level nodes (`htmlDocument.roots`).
  final List<HtmlNode> roots;

  /// Upstream `HTMLDocument.findNodeBefore`.
  HtmlNode findNodeBefore(int offset) => _root.findNodeBefore(offset);

  /// Upstream `HTMLDocument.findNodeAt`.
  HtmlNode findNodeAt(int offset) => _root.findNodeAt(offset);

  /// Depth-first snapshot of all nodes (documented addition; upstream only
  /// exposes the tree).
  List<HtmlNode> get nodes {
    final List<HtmlNode> result = <HtmlNode>[];
    void visit(HtmlNode node) {
      for (final HtmlNode child in node.children) {
        result.add(child);
        visit(child);
      }
    }

    visit(_root);
    return result;
  }

  late final HtmlNode _root = HtmlNode(0, text.length, roots, null);
}

/// Upstream `HTMLParser`.
class HtmlParser {
  HtmlParser({this.data = HtmlData.defaults});

  /// Void-element data used to close `<br>`-style elements.
  final HtmlData data;

  /// Upstream `parseDocument(document)`.
  HtmlDocument parseDocument(HtmlTextDocument document) =>
      parse(document.text, data.voidElements);

  /// Upstream `parse(text, voidElements)`.
  HtmlDocument parse(String text, List<String> voidElements) {
    final HtmlScanner scanner = HtmlScanner.create(
      text,
      emitPseudoCloseTags: true,
    );
    final HtmlNode htmlDocument = HtmlNode(0, text.length, <HtmlNode>[], null);
    HtmlNode current = htmlDocument;
    int endTagStart = -1;
    String? endTagName;
    String? pendingAttribute;
    HtmlTokenType token = scanner.scan();
    while (token != HtmlTokenType.eos) {
      switch (token) {
        case HtmlTokenType.startTagOpen: {
          final HtmlNode child = HtmlNode(
            scanner.getTokenOffset(),
            text.length,
            <HtmlNode>[],
            current,
          );
          current.children.add(child);
          current = child;
        }
        case HtmlTokenType.startTag:
          current.tag = scanner.getTokenText();
        case HtmlTokenType.startTagClose: {
          final HtmlNode? parent = current.parent;
          if (parent != null) {
            current.end = scanner.getTokenEnd();
            if (scanner.getTokenLength() > 0) {
              current.startTagEnd = scanner.getTokenEnd();
              final String? tag = current.tag;
              if (tag != null && data.isVoidElement(tag)) {
                current.closed = true;
                current = parent;
              }
            } else {
              // Pseudo close token from an incomplete start tag.
              current = parent;
            }
          }
        }
        case HtmlTokenType.startTagSelfClose: {
          final HtmlNode? parent = current.parent;
          if (parent != null) {
            current.closed = true;
            current.end = scanner.getTokenEnd();
            current.startTagEnd = scanner.getTokenEnd();
            current = parent;
          }
        }
        case HtmlTokenType.endTagOpen:
          endTagStart = scanner.getTokenOffset();
          endTagName = null;
        case HtmlTokenType.endTag:
          endTagName = scanner.getTokenText().toLowerCase();
        case HtmlTokenType.endTagClose:
          HtmlNode node = current;
          while (!node.isSameTag(endTagName) && node.parent != null) {
            node = node.parent!;
          }
          if (node.parent != null) {
            while (!identical(current, node)) {
              current.end = endTagStart;
              current.closed = false;
              current = current.parent!;
            }
            current.closed = true;
            current.endTagStart = endTagStart;
            current.end = scanner.getTokenEnd();
            current = current.parent!;
          }
        case HtmlTokenType.attributeName: {
          pendingAttribute = scanner.getTokenText();
          Map<String, String?>? nodeAttributes = current.attributes;
          if (nodeAttributes == null) {
            nodeAttributes = <String, String?>{};
            current.attributes = nodeAttributes;
          }
          // Valueless attributes such as `checked`.
          nodeAttributes[pendingAttribute!] = null;
        }
        case HtmlTokenType.attributeValue: {
          final String value = scanner.getTokenText();
          final Map<String, String?>? nodeAttributes = current.attributes;
          final String? attribute = pendingAttribute;
          if (nodeAttributes != null && attribute != null) {
            nodeAttributes[attribute] = value;
            pendingAttribute = null;
          }
        }
        case HtmlTokenType.startCommentTag:
        case HtmlTokenType.comment:
        case HtmlTokenType.endCommentTag:
        case HtmlTokenType.startDoctypeTag:
        case HtmlTokenType.doctype:
        case HtmlTokenType.endDoctypeTag:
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
    while (current.parent != null) {
      current.end = text.length;
      current.closed = false;
      current = current.parent!;
    }
    return HtmlDocument(text: text, roots: htmlDocument.children);
  }
}

/// Converts an upstream-style 1-based [position] pair into an offset in
/// [document] (convenience used by tests/consumers).
int offsetOfPosition(HtmlTextDocument document, Position position) =>
    document.offsetAt(position);
