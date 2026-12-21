// HTML completion.
//
// Port of `vscode-html-languageservice@5.2.0`'s
// `services/htmlCompletion.js#HTMLCompletion.doComplete/_doComplete`, the entry
// Monaco 0.57's HTML worker calls (`src/languages/features/html/htmlWorker.ts`
// `doComplete` -> `languageService.doComplete`; the worker creates the service
// with `getLanguageService({ useDefaultDataProvider: true })`, so there is no
// `fileSystemProvider` and path completion (`doComplete2` / pathCompletion.js)
// is out of scope, exactly like the worker path).
//
// Behavior preserved 1:1 (all asserted against
// `completion` in `test/monaco/languages/html/reference/upstream_html_reference.json`):
//   * tag-name proposals after `<` (plus `!DOCTYPE` on line 1 when the `<` is
//     the cursor position), close-tag proposals after `</` (`/tag>` with `>` only
//     when not already followed by `>`), auto-close `</tag>` snippet on `>`,
//     attribute-name proposals (snippet `attr="$1"` / `attr='$1'` / `attr=$1`
//     according to `attributeDefaultValue`, no value suffix when `=` already
//     follows the name), `data-*` proposals collected from the whole document,
//     attribute-value proposals (quoted values replace the current word, unquoted
//     values get quotes added), character-entity proposals (`&` before
//     alphanumerics) in content and in attribute values, and the documented
//     replace ranges of every `TextEdit.replace`;
//   * the existing-attribute filter ("seen attributes") only suppresses an
//     attribute when the document node already declares it *and* it is not the
//     attribute being typed;
//   * `attributes[].valueSet === 'v'` (booleanish attributes) never gets a value
//     suffix; `style` and attributes with a value set trigger
//     `editor.action.triggerSuggest` after the snippet;
//   * `kind` values are the LSP numbers (Property 10, Function 3,
//     Value 12, Unit 11, Keyword 14) and `insertTextFormat` 1 (PlainText) /
//     2 (Snippet);
//   * `hideAutoCompleteProposals` (Monaco `htmlDefaults.autoClosingTags === true`)
//     suppresses the auto-close snippet;
//   * the disabled data provider (`settings[providerId] === false`, Monaco
//     `suggest` configuration) removes tag/attribute/value proposals and the
//     provider's void-element list, but keeps the `data-` proposal.
//
// Documented shape notes:
//   * upstream HTML completion never sets `sortText`, so [HtmlCompletionItem.sortText]
//     stays `null` for every item (captured as `sortText: null`);
//   * entity documentation is a plain string (untranslated `@vscode/l10n` message
//     `Character entity representing '{0}'`), not a `MarkupContent`;
//   * `documentation` presence follows `generateDocumentation` (see
//     `html_documentation.dart`); `supportsMarkdown: false` reproduces the plaintext
//     client variant.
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

/// LSP `CompletionItemKind` values emitted by the HTML service
/// (`Property`, `Function`, `Unit`, `Value`, `Keyword` are the ones upstream
/// uses; the enum keeps the full LSP list for shape fidelity).
enum HtmlCompletionItemKind {
  text(1),
  method(2),
  function(3),
  constructor(4),
  field(5),
  variable(6),
  classDefinition(7),
  interface(8),
  module(9),
  property(10),
  unit(11),
  value(12),
  enumValue(13),
  keyword(14),
  snippet(15),
  color(16),
  file(17),
  reference(18),
  folder(19),
  enumMember(20),
  constant(21),
  struct(22),
  event(23),
  operator(24),
  typeParameter(25);

  const HtmlCompletionItemKind(this.lspValue);

  /// Numeric value used by LSP / upstream `CompletionItemKind`.
  final int lspValue;
}

/// LSP `InsertTextFormat` (upstream only emits `PlainText` explicitly and
/// `Snippet` for snippets).
enum HtmlInsertTextFormat {
  plainText(1),
  snippet(2);

  const HtmlInsertTextFormat(this.lspValue);

  final int lspValue;
}

/// LSP `CompletionItemTag` emitted on completion items (`deprecated`).
enum HtmlCompletionItemTag {
  deprecated(1);

  const HtmlCompletionItemTag(this.lspValue);

  final int lspValue;
}

/// LSP `InsertTextMode` (`CompletionItem.insertTextMode`, LSP 3.16):
/// `asIs = 1`, `adjustIndentation = 2`. The HTML service never emits it today;
/// the type mirrors the LSP `CompletionItem` shape like the other fields.
enum HtmlInsertTextMode {
  asIs(1),
  adjustIndentation(2);

  const HtmlInsertTextMode(this.lspValue);

  final int lspValue;
}

/// Completion documentation shape.
///
/// Upstream data-driven documentation is a `MarkupContent`
/// (`{kind: 'markdown'|'plaintext', value}`); the `!DOCTYPE` and character
/// entity items carry a plain string instead. [kind] is `null` for that raw
/// string shape so the tests can assert it exactly.
class HtmlCompletionDocumentation {
  const HtmlCompletionDocumentation.markup({
    required this.kind,
    required this.value,
  });

  const HtmlCompletionDocumentation.string(this.value) : kind = null;

  const HtmlCompletionDocumentation.plainText(this.value) : kind = 'plaintext';

  /// `markdown`, `plaintext`, or `null` for upstream's raw string.
  final String? kind;

  final String value;

  /// True when upstream emitted a bare string (no `kind`).
  bool get isPlainString => kind == null;

  bool get isMarkdown => kind == 'markdown';

  @override
  String toString() =>
      'HtmlCompletionDocumentation(${kind ?? 'string'}, ${value.length} chars)';
}

/// Upstream `Command` attached to attribute proposals that should re-trigger
/// suggestions (`{title: 'Suggest', command: 'editor.action.triggerSuggest'}`).
class HtmlCompletionCommand {
  const HtmlCompletionCommand({
    required this.title,
    required this.command,
    this.arguments = const <Object?>[],
  });

  final String title;
  final String command;
  final List<Object?> arguments;
}

/// Upstream `TextEdit.replace(range, newText)` for completion items.
class HtmlCompletionTextEdit {
  const HtmlCompletionTextEdit({required this.range, required this.newText});

  final Range range;
  final String newText;

  @override
  String toString() => 'HtmlCompletionTextEdit($range -> "$newText")';
}

/// One HTML completion item. The upstream service sets label, kind, textEdit,
/// optional filterText/sortText/documentation/insertTextFormat/command; the
/// remaining optional LSP `CompletionItem` fields (`detail`, `tags`,
/// `insertRange`, `preselect`, `commitCharacters`, `additionalTextEdits`,
/// `data`, `insertTextMode`) mirror `vscode-languageserver-types` so the
/// provider binding can forward them (Monaco
/// `CompletionAdapter.provideCompletionItems` maps the same set:
/// `src/languages/features/common/lspLanguageFeatures.ts:194-226`).
class HtmlCompletionItem {
  const HtmlCompletionItem({
    required this.label,
    required this.kind,
    required this.textEdit,
    this.filterText,
    this.sortText,
    this.documentation,
    this.insertTextFormat,
    this.command,
    this.detail,
    this.tags,
    this.insertRange,
    this.preselect = false,
    this.commitCharacters = const <String>[],
    this.additionalTextEdits = const <HtmlCompletionTextEdit>[],
    this.data,
    this.insertTextMode,
  });

  final String label;
  final HtmlCompletionItemKind kind;
  final HtmlCompletionTextEdit textEdit;
  final String? filterText;

  /// Always `null`: upstream HTML completion never sets `sortText`.
  final String? sortText;

  final HtmlCompletionDocumentation? documentation;
  final HtmlInsertTextFormat? insertTextFormat;
  final HtmlCompletionCommand? command;

  /// LSP `CompletionItem.detail` (upstream HTML completion does not emit it
  /// today; the binding still forwards it when present).
  final String? detail;

  /// LSP `CompletionItem.tags`; `null` means the upstream item had no tags.
  final List<HtmlCompletionItemTag>? tags;

  /// LSP `CompletionItem.textEdit` as `InsertReplaceEdit`
  /// (`{insert, replace, newText}`): [textEdit] then carries the *replace*
  /// range and this is the *insert* range. `null` for the plain
  /// `{range, newText}` `TextEdit` shape (insert and replace coincide).
  final Range? insertRange;

  /// LSP `CompletionItem.preselect`.
  final bool preselect;

  /// LSP `CompletionItem.commitCharacters`.
  final List<String> commitCharacters;

  /// LSP `CompletionItem.additionalTextEdits` in document coordinates (the
  /// binding converts them to `MonacoTextEdit` on accept).
  final List<HtmlCompletionTextEdit> additionalTextEdits;

  /// LSP `CompletionItem.data` (opaque provider payload).
  final Object? data;

  /// LSP `CompletionItem.insertTextMode`.
  final HtmlInsertTextMode? insertTextMode;

  @override
  String toString() =>
      'HtmlCompletionItem($label, ${kind.lspValue}, "$textEdit")';
}

/// Upstream `CompletionList` (`isIncomplete` is always `false` for the HTML
/// service).
class HtmlCompletionList {
  const HtmlCompletionList({required this.items, this.isIncomplete = false});

  final List<HtmlCompletionItem> items;
  final bool isIncomplete;
}

/// How an attribute-name snippet wraps the selection in quotes (Monaco
/// `htmlDefaults.options.completion.attributeDefaultValue`; default is
/// `doublequotes`).
enum HtmlAttributeDefaultValue { doubleQuotes, singleQuotes, empty }

/// Completion request options: the fields the Monaco HTML worker / VS Code
/// server pass into `doComplete` (as `settings`).
class HtmlCompletionOptions {
  const HtmlCompletionOptions({
    this.attributeDefaultValue = HtmlAttributeDefaultValue.doubleQuotes,
    this.hideAutoCompleteProposals = false,
    this.disabledProviderIds = const <String>{},
  });

  /// `""` (`=$1`), `''` (`='$1'`) or `""` (`="$1"`) after attribute names.
  final HtmlAttributeDefaultValue attributeDefaultValue;

  /// Suppress the `</tag>` auto-close snippet (Monaco sets this when
  /// `autoClosingTags` is enabled).
  final bool hideAutoCompleteProposals;

  /// Data provider ids disabled through the settings (`html5` is the only
  /// built-in provider in this port).
  final Set<String> disabledProviderIds;

  @override
  String toString() =>
      'HtmlCompletionOptions($attributeDefaultValue, '
      'hideAutoCompleteProposals: $hideAutoCompleteProposals, '
      'disabled: $disabledProviderIds)';
}

/// HTML completion service (upstream `HTMLCompletion.doComplete`).
class HtmlCompletion {
  HtmlCompletion({
    this.data = HtmlData.defaults,
    this.options = const HtmlCompletionOptions(),
    this.supportsMarkdown = true,
  });

  final HtmlData data;
  final HtmlCompletionOptions options;

  /// Upstream `doesSupportMarkdown()` (client capabilities).
  final bool supportsMarkdown;

  /// Completes at 1-based [position] in [document].
  ///
  /// [htmlDocument] defaults to parsing [document] (upstream callers cache the
  /// parsed document with the language model cache).
  HtmlCompletionList complete(
    HtmlTextDocument document,
    Position position, {
    HtmlDocument? htmlDocument,
  }) {
    return _HtmlCompletionRun(
      document: document,
      position: position,
      htmlDocument: htmlDocument ?? HtmlParser(data: data).parseDocument(document),
      data: data,
      options: options,
      supportsMarkdown: supportsMarkdown,
    ).run();
  }
}

const String _triggerSuggestCommand = 'editor.action.triggerSuggest';

/// Unresolved `@vscode/l10n` message for character entity documentation (the
/// reference capture records the same English text).
const String _characterEntityMessage =
    "Character entity representing '{0}'";

/// One `_doComplete` run; mutable state mirrors the upstream closure locals.
class _HtmlCompletionRun {
  _HtmlCompletionRun({
    required this.document,
    required this.position,
    required this.htmlDocument,
    required this.data,
    required this.options,
    required this.supportsMarkdown,
  }) : text = document.text,
       offset = document.offsetAt(position),
       node = htmlDocument.findNodeBefore(document.offsetAt(position)),
       _activeProvider = !options.disabledProviderIds.contains('html5');

  final HtmlTextDocument document;
  final Position position;
  final HtmlDocument htmlDocument;
  final HtmlData data;
  final HtmlCompletionOptions options;
  final bool supportsMarkdown;
  final String text;
  final int offset;
  final HtmlNode node;
  final bool _activeProvider;

  late final List<HtmlTagData> _tags = _activeProvider
      ? data.provideTags()
      : const <HtmlTagData>[];
  late final List<String> _voidElements =
      _activeProvider ? data.voidElements : const <String>[];

  final List<HtmlCompletionItem> _items = <HtmlCompletionItem>[];
  late final HtmlScanner scanner = HtmlScanner.create(text, initialOffset: node.start);
  String currentTag = '';
  String? currentAttributeName;

  List<HtmlCompletionItem> get items => _items;

  HtmlCompletionList run() {
    HtmlTokenType token = scanner.scan();
    while (token != HtmlTokenType.eos && scanner.getTokenOffset() <= offset) {
      switch (token) {
        case HtmlTokenType.startTagOpen:
          if (scanner.getTokenEnd() == offset) {
            final int endPos = _scanNextForEndPos(HtmlTokenType.startTag);
            if (position.lineNumber == 1) _suggestDoctype(offset, endPos);
            return _collectTagSuggestions(offset, endPos);
          }
        case HtmlTokenType.startTag:
          if (scanner.getTokenOffset() <= offset &&
              offset <= scanner.getTokenEnd()) {
            return _collectOpenTagSuggestions(
              scanner.getTokenOffset(),
              scanner.getTokenEnd(),
            );
          }
          currentTag = scanner.getTokenText();
        case HtmlTokenType.attributeName:
          if (scanner.getTokenOffset() <= offset &&
              offset <= scanner.getTokenEnd()) {
            return _collectAttributeNameSuggestions(
              scanner.getTokenOffset(),
              scanner.getTokenEnd(),
            );
          }
          currentAttributeName = scanner.getTokenText();
        case HtmlTokenType.delimiterAssign:
          if (scanner.getTokenEnd() == offset) {
            final int endPos = _scanNextForEndPos(HtmlTokenType.attributeValue);
            return _collectAttributeValueSuggestions(offset, endPos);
          }
        case HtmlTokenType.attributeValue:
          if (scanner.getTokenOffset() <= offset &&
              offset <= scanner.getTokenEnd()) {
            return _collectAttributeValueSuggestions(
              scanner.getTokenOffset(),
              scanner.getTokenEnd(),
            );
          }
        case HtmlTokenType.whitespace:
          if (offset <= scanner.getTokenEnd()) {
            switch (scanner.getScannerState()) {
              case HtmlScannerState.afterOpeningStartTag:
                final int startPos = scanner.getTokenOffset();
                final int endTagPos =
                    _scanNextForEndPos(HtmlTokenType.startTag);
                return _collectTagSuggestions(startPos, endTagPos);
              case HtmlScannerState.withinTag:
              case HtmlScannerState.afterAttributeName:
                return _collectAttributeNameSuggestions(scanner.getTokenEnd());
              case HtmlScannerState.beforeAttributeValue:
                return _collectAttributeValueSuggestions(scanner.getTokenEnd());
              case HtmlScannerState.afterOpeningEndTag:
                return _collectCloseTagSuggestions(
                  scanner.getTokenOffset() - 1,
                  inOpenTag: false,
                );
              case HtmlScannerState.withinContent:
                return _collectInsideContent();
              case HtmlScannerState.withinDoctype:
              case HtmlScannerState.withinEndTag:
              case HtmlScannerState.withinComment:
              case HtmlScannerState.withinScriptContent:
              case HtmlScannerState.withinStyleContent:
                break;
            }
          }
        case HtmlTokenType.endTagOpen:
          if (offset <= scanner.getTokenEnd()) {
            final int afterOpenBracket = scanner.getTokenOffset() + 1;
            final int endOffset = _scanNextForEndPos(HtmlTokenType.endTag);
            return _collectCloseTagSuggestions(
              afterOpenBracket,
              inOpenTag: false,
              tagNameEnd: endOffset,
            );
          }
        case HtmlTokenType.endTag:
          if (offset <= scanner.getTokenEnd()) {
            int start = scanner.getTokenOffset() - 1;
            while (start >= 0) {
              final String ch = text[start];
              if (ch == '/') {
                return _collectCloseTagSuggestions(
                  start,
                  inOpenTag: false,
                  tagNameEnd: scanner.getTokenEnd(),
                );
              } else if (!_isWhiteSpace(ch)) {
                break;
              }
              start--;
            }
          }
        case HtmlTokenType.startTagClose:
          if (offset <= scanner.getTokenEnd()) {
            if (currentTag.isNotEmpty) {
              return _collectAutoCloseTagSuggestion(
                scanner.getTokenEnd(),
                currentTag,
              );
            }
          }
        case HtmlTokenType.content:
          if (offset <= scanner.getTokenEnd()) return _collectInsideContent();
        default:
          if (offset <= scanner.getTokenEnd()) {
            return HtmlCompletionList(items: _items);
          }
      }
      token = scanner.scan();
    }
    return HtmlCompletionList(items: _items);
  }

  // -------------------------------------------------------------------------
  // Helpers (upstream closure locals).
  // -------------------------------------------------------------------------

  Range _getReplaceRange(int replaceStart, [int? replaceEnd]) {
    int start = replaceStart;
    if (start > offset) start = offset;
    final int end = replaceEnd ?? offset;
    return Range(
      document.positionAt(start).lineNumber,
      document.positionAt(start).column,
      document.positionAt(end).lineNumber,
      document.positionAt(end).column,
    );
  }

  HtmlCompletionTextEdit _replace(Range range, String newText) =>
      HtmlCompletionTextEdit(range: range, newText: newText);

  HtmlCompletionTextEdit _insert(Position position, String newText) =>
      HtmlCompletionTextEdit(
        range: Range(
          position.lineNumber,
          position.column,
          position.lineNumber,
          position.column,
        ),
        newText: newText,
      );

  HtmlCompletionDocumentation? _documentation(HtmlMarkupContent? markup) {
    if (markup == null) return null;
    return HtmlCompletionDocumentation.markup(
      kind: markup.kind,
      value: markup.value,
    );
  }

  String? _lineIndent(int startOffset) {
    int start = startOffset;
    while (start > 0) {
      final String ch = text[start - 1];
      if (ch == '\n' || ch == '\r') return text.substring(start, startOffset);
      if (!_isWhiteSpace(ch)) return null;
      start--;
    }
    return text.substring(0, startOffset);
  }

  bool _isFollowedBy(
    String s,
    int startOffset,
    HtmlScannerState initialState,
    HtmlTokenType expectedToken,
  ) {
    final HtmlScanner follower = HtmlScanner.create(
      s,
      initialOffset: startOffset,
      initialState: initialState,
    );
    HtmlTokenType token = follower.scan();
    while (token == HtmlTokenType.whitespace) {
      token = follower.scan();
    }
    return token == expectedToken;
  }

  int _scanNextForEndPos(HtmlTokenType nextToken) {
    if (offset == scanner.getTokenEnd()) {
      final HtmlTokenType scanned = scanner.scan();
      if (scanned == nextToken && scanner.getTokenOffset() == offset) {
        return scanner.getTokenEnd();
      }
    }
    return offset;
  }

  // -------------------------------------------------------------------------
  // Tag / close-tag proposals.
  // -------------------------------------------------------------------------

  HtmlCompletionList _collectOpenTagSuggestions(
    int afterOpenBracket,
    int tagNameEnd,
  ) {
    final Range range = _getReplaceRange(afterOpenBracket, tagNameEnd);
    for (final HtmlTagData tag in _tags) {
      _items.add(
        HtmlCompletionItem(
          label: tag.name,
          kind: HtmlCompletionItemKind.property,
          documentation: _documentation(
            htmlTagDocumentation(tag, supportsMarkdown: supportsMarkdown),
          ),
          textEdit: _replace(range, tag.name),
          insertTextFormat: HtmlInsertTextFormat.plainText,
        ),
      );
    }
    return HtmlCompletionList(items: _items);
  }

  HtmlCompletionList _collectCloseTagSuggestions(
    int afterOpenBracket, {
    required bool inOpenTag,
    int? tagNameEnd,
  }) {
    final int end = tagNameEnd ?? offset;
    final Range range = _getReplaceRange(afterOpenBracket, end);
    final String closeTag = _isFollowedBy(
      text,
      end,
      HtmlScannerState.withinEndTag,
      HtmlTokenType.endTagClose,
    )
        ? ''
        : '>';
    HtmlNode? current = node;
    if (inOpenTag) current = current.parent;
    while (current != null) {
      final String? tag = current.tag;
      final int? endTagStart = current.endTagStart;
      if (tag != null &&
          (!current.closed || (endTagStart != null && endTagStart > offset))) {
        final String label = '/$tag';
        String? filterText = label;
        final HtmlCompletionTextEdit defaultEdit =
            _replace(range, '/$tag$closeTag');
        final String? startIndent = _lineIndent(current.start);
        final String? endIndent = _lineIndent(afterOpenBracket - 1);
        HtmlCompletionTextEdit textEdit = defaultEdit;
        if (startIndent != null &&
            endIndent != null &&
            startIndent != endIndent) {
          final String insertText = '$startIndent</$tag$closeTag';
          textEdit = _replace(
            _getReplaceRange(afterOpenBracket - 1 - endIndent.length),
            insertText,
          );
          filterText = '$endIndent</$tag';
        }
        _items.add(
          HtmlCompletionItem(
            label: label,
            kind: HtmlCompletionItemKind.property,
            filterText: filterText,
            textEdit: textEdit,
            insertTextFormat: HtmlInsertTextFormat.plainText,
          ),
        );
        return HtmlCompletionList(items: _items);
      }
      current = current.parent;
    }
    if (inOpenTag) {
      return HtmlCompletionList(items: _items);
    }
    for (final HtmlTagData tag in _tags) {
      _items.add(
        HtmlCompletionItem(
          label: '/${tag.name}',
          kind: HtmlCompletionItemKind.property,
          documentation: _documentation(
            htmlTagDocumentation(tag, supportsMarkdown: supportsMarkdown),
          ),
          filterText: '/${tag.name}$closeTag',
          textEdit: _replace(range, '/${tag.name}$closeTag'),
          insertTextFormat: HtmlInsertTextFormat.plainText,
        ),
      );
    }
    return HtmlCompletionList(items: _items);
  }

  HtmlCompletionList _collectAutoCloseTagSuggestion(int tagCloseEnd, String tag) {
    if (options.hideAutoCompleteProposals) {
      return HtmlCompletionList(items: _items);
    }
    if (!_isVoidElement(tag)) {
      final Position positionAtEnd = document.positionAt(tagCloseEnd);
      _items.add(
        HtmlCompletionItem(
          label: '</$tag>',
          kind: HtmlCompletionItemKind.property,
          filterText: '</$tag>',
          textEdit: _insert(positionAtEnd, '\$0</$tag>'),
          insertTextFormat: HtmlInsertTextFormat.snippet,
        ),
      );
    }
    return HtmlCompletionList(items: _items);
  }

  HtmlCompletionList _collectTagSuggestions(int tagStart, int tagEnd) {
    _collectOpenTagSuggestions(tagStart, tagEnd);
    _collectCloseTagSuggestions(tagStart, inOpenTag: true, tagNameEnd: tagEnd);
    return HtmlCompletionList(items: _items);
  }

  bool _isVoidElement(String tag) {
    return _voidElements.contains(tag.toLowerCase());
  }

  // -------------------------------------------------------------------------
  // Attribute-name proposals.
  // -------------------------------------------------------------------------

  Map<String, bool?> _existingAttributes() {
    final Map<String, bool?> existing = <String, bool?>{};
    for (final String attribute in node.attributeNames) {
      existing[attribute] = true;
    }
    return existing;
  }

  HtmlCompletionList _collectAttributeNameSuggestions(int nameStart, [int? nameEnd]) {
    final int end = nameEnd ?? offset;
    int replaceEnd = offset;
    // `<` is a valid attribute-name character, but we rather assume the
    // attribute name ends (upstream issue #23236).
    while (replaceEnd < end && text[replaceEnd] != '<') {
      replaceEnd++;
    }
    final String currentAttribute = text.substring(nameStart, end);
    final Range range = _getReplaceRange(nameStart, replaceEnd);
    String value = '';
    if (!_isFollowedBy(
      text,
      end,
      HtmlScannerState.afterAttributeName,
      HtmlTokenType.delimiterAssign,
    )) {
      switch (options.attributeDefaultValue) {
        case HtmlAttributeDefaultValue.empty:
          value = '=\$1';
        case HtmlAttributeDefaultValue.singleQuotes:
          value = "='\$1'";
        case HtmlAttributeDefaultValue.doubleQuotes:
          value = '="\$1"';
      }
    }
    final Map<String, bool?> seenAttributes = _existingAttributes();
    // Include the attribute currently being typed (upstream sets it to false so
    // the dedupe check below keeps it).
    seenAttributes[currentAttribute] = false;
    final List<HtmlAttributeData> attributes = _activeProvider
        ? data.provideAttributes(currentTag)
        : const <HtmlAttributeData>[];
    for (final HtmlAttributeData attribute in attributes) {
      if (seenAttributes[attribute.name] == true) continue;
      seenAttributes[attribute.name] = true;
      String codeSnippet = attribute.name;
      HtmlCompletionCommand? command;
      if (attribute.valueSet != 'v' && value.isNotEmpty) {
        codeSnippet += value;
        if (attribute.valueSet != null || attribute.name == 'style') {
          command = const HtmlCompletionCommand(
            title: 'Suggest',
            command: _triggerSuggestCommand,
          );
        }
      }
      _items.add(
        HtmlCompletionItem(
          label: attribute.name,
          kind: attribute.valueSet == 'handler'
              ? HtmlCompletionItemKind.function
              : HtmlCompletionItemKind.value,
          documentation: _documentation(
            htmlAttributeDocumentation(
              attribute,
              supportsMarkdown: supportsMarkdown,
            ),
          ),
          textEdit: _replace(range, codeSnippet),
          insertTextFormat: HtmlInsertTextFormat.snippet,
          command: command,
        ),
      );
    }
    _collectDataAttributesSuggestions(range, seenAttributes);
    return HtmlCompletionList(items: _items);
  }

  void _collectDataAttributesSuggestions(
    Range range,
    Map<String, bool?> seenAttributes,
  ) {
    const String dataAttr = 'data-';
    final Map<String, String> dataAttributes = <String, String>{
      dataAttr: '$dataAttr\$1="\$2"',
    };
    void addNodeDataAttributes(HtmlNode current) {
      for (final String attribute in current.attributeNames) {
        if (_startsWith(attribute, dataAttr) &&
            !dataAttributes.containsKey(attribute) &&
            seenAttributes[attribute] != true) {
          dataAttributes[attribute] = '$attribute="\$1"';
        }
      }
      for (final HtmlNode child in current.children) {
        addNodeDataAttributes(child);
      }
    }

    for (final HtmlNode root in htmlDocument.roots) {
      addNodeDataAttributes(root);
    }
    for (final String attribute in dataAttributes.keys) {
      _items.add(
        HtmlCompletionItem(
          label: attribute,
          kind: HtmlCompletionItemKind.value,
          textEdit: _replace(range, dataAttributes[attribute]!),
          insertTextFormat: HtmlInsertTextFormat.snippet,
        ),
      );
    }
  }

  // -------------------------------------------------------------------------
  // Attribute-value proposals.
  // -------------------------------------------------------------------------

  HtmlCompletionList _collectAttributeValueSuggestions(int valueStart, [int? valueEnd]) {
    final int end = valueEnd ?? offset;
    final Range range;
    final bool addQuotes;
    if (offset > valueStart &&
        offset <= end &&
        _isQuote(text[valueStart])) {
      // Inside a quoted attribute value.
      final int valueContentStart = valueStart + 1;
      int valueContentEnd = end;
      // `end` points to the character after the closing quote, which encloses
      // the replace range.
      if (end > valueStart && text[end - 1] == text[valueStart]) {
        valueContentEnd--;
      }
      final int wsBefore = _getWordStart(text, offset, valueContentStart);
      final int wsAfter = _getWordEnd(text, offset, valueContentEnd);
      range = _getReplaceRange(wsBefore, wsAfter);
      addQuotes = false;
    } else {
      range = _getReplaceRange(valueStart, end);
      addQuotes = true;
    }
    // No completion participants without a path-completion file system.
    final String tag = currentTag;
    final String attribute = currentAttributeName ?? '';
    for (final HtmlAttributeValueData value in _activeProvider
        ? data.provideValues(tag, attribute)
        : const <HtmlAttributeValueData>[]) {
      final String insertText = addQuotes ? '"${value.name}"' : value.name;
      _items.add(
        HtmlCompletionItem(
          label: value.name,
          filterText: insertText,
          kind: HtmlCompletionItemKind.unit,
          documentation: _documentation(
            htmlAttributeValueDocumentation(
              value,
              supportsMarkdown: supportsMarkdown,
            ),
          ),
          textEdit: _replace(range, insertText),
          insertTextFormat: HtmlInsertTextFormat.plainText,
        ),
      );
    }
    _collectCharacterEntityProposals();
    return HtmlCompletionList(items: _items);
  }

  HtmlCompletionList _collectInsideContent() {
    // No completion participants in the Monaco worker path (content
    // completion comes from embedded CSS/JS modes, out of scope).
    _collectCharacterEntityProposals();
    return HtmlCompletionList(items: _items);
  }

  void _collectCharacterEntityProposals() {
    int k = offset - 1;
    int characterStart = position.column;
    while (k >= 0 && _isLetterOrDigit(text, k)) {
      k--;
      characterStart--;
    }
    if (k >= 0 && text[k] == '&') {
      final Range range = Range(
        position.lineNumber,
        characterStart - 1,
        position.lineNumber,
        position.column,
      );
      for (final HtmlEntityData entity in data.entities) {
        final String label = entity.label;
        _items.add(
          HtmlCompletionItem(
            label: label,
            kind: HtmlCompletionItemKind.keyword,
            documentation: HtmlCompletionDocumentation.string(
              _characterEntityDocumentation(entity.char),
            ),
            textEdit: _replace(range, label),
            insertTextFormat: HtmlInsertTextFormat.plainText,
          ),
        );
      }
    }
  }

  void _suggestDoctype(int replaceStart, int replaceEnd) {
    final Range range = _getReplaceRange(replaceStart, replaceEnd);
    _items.add(
      HtmlCompletionItem(
        label: '!DOCTYPE',
        kind: HtmlCompletionItemKind.property,
        documentation: const HtmlCompletionDocumentation.string(
          'A preamble for an HTML document.',
        ),
        textEdit: _replace(range, '!DOCTYPE html>'),
        insertTextFormat: HtmlInsertTextFormat.plainText,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Upstream string helpers (`utils/strings.js` + htmlCompletion locals).
// ---------------------------------------------------------------------------

String _characterEntityDocumentation(String char) =>
    _characterEntityMessage.replaceAll('{0}', char);

bool _startsWith(String haystack, String needle) {
  if (haystack.length < needle.length) return false;
  return haystack.startsWith(needle);
}

bool _isWhiteSpace(String s) => s.isEmpty || s.trim().isEmpty;

bool _isQuote(String s) => s.isEmpty || s == '"' || s == "'";

bool _isLetterOrDigit(String text, int index) {
  if (index < 0 || index >= text.length) return false;
  final int c = text.codeUnitAt(index);
  return (0x61 <= c && c <= 0x7a) ||
      (0x41 <= c && c <= 0x5a) ||
      (0x30 <= c && c <= 0x39);
}

int _getWordStart(String s, int startOffset, int limit) {
  int offset = startOffset;
  while (offset > limit && !_isWhiteSpace(s[offset - 1])) {
    offset--;
  }
  return offset;
}

int _getWordEnd(String s, int startOffset, int limit) {
  int offset = startOffset;
  while (offset < limit && !_isWhiteSpace(s[offset])) {
    offset++;
  }
  return offset;
}
