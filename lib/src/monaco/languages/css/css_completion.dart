// CSS completion.
//
// Port of `vscode-css-languageservice@6.2.14`'s CSS completion
// (`lib/umd/services/cssCompletion.js`, the service Monaco 0.57's CSS worker
// calls): property names in declarations, value enums + restriction-driven
// proposals (color, position, repeat, line style, line width, geometry box,
// box, image, timing function, basic shape), CSS-wide keywords/functions, units,
// pseudo-class/pseudo-element selector completions, existing class selectors,
// HTML5/SVG element names, and top-level at-directives.
//
// Upstream data comes from `css_completion_data.dart` (generated from the
// default `webCustomData` provider + `languageFacts`), so completion item
// order, documentation, `sortText` and replace ranges match the upstream
// service (see `test/monaco/languages/css/reference/upstream_css_reference.json`
// and `tools/capture_upstream.mjs`).
//
// Upstream item semantics kept here:
//   * property items: `textEdit` snippet `name: ` (+ `$0;` when completing a
//     fresh declaration), `kind` property, `sortText` `d_<relevance-hex>` /
//     `x_<relevance-hex>` for `-`-prefixed vendor properties, optional
//     `editor.action.triggerSuggest` command;
//   * value enum items: `sortText` `" "` (`" x"` for `-`-prefixed values),
//     snippet insert for functional values, markdown documentation;
//   * restrictions emit `sortText`-less items in upstream order, followed by
//     value enums, CSS-wide keywords/functions and units;
//   * selector completions: pseudo classes/elements as `kind: function`
//     (snippet for functional pseudos, `x` sortText for vendor-prefixed),
//     HTML5/SVG tags and existing class selectors as `kind: keyword`;
//   * top-level completions: at-directives (`kind: keyword`) + selector
//     completions without HTML5/SVG tags (upstream `isNested` false only
//     inside rules).
//
// Documented deviations (upstream not ported):
//   * `getVariableProposals` / `getVariableProposalsForCSSVarFunction`
//     (custom-property symbol scope) and `getTermProposals` (SCSS/LESS
//     function declarations) are not implemented; inside `var()`/function
//     arguments completion therefore returns no items where upstream may
//     return variables. `getCompletionsForFunctionArgument` is represented by
//     an empty handler so the traversal short-circuit matches upstream;
//   * completion participants (`onCssProperty`, `onCssPropertyValue`,
//     `onCssURILiteralValue`, ...) and `doComplete2` path completion (file
//     system provider) are out of scope;
//   * the Monaco/VS Code client capability knob
//     `completionItem.documentationFormat` is fixed to markdown (upstream
//     defaults to markdown when the client does not advertise formats).
//
// Pure Dart: `CssParseResult`, `Range`, `Position`; no Flutter, no controller,
// no `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'css_completion_data.dart';
import 'css_entry_description.dart';
import 'css_formatter.dart' show CssTextEdit;
import 'css_parser.dart';

/// LSP `CompletionItemKind` values emitted by the CSS service.
enum CssCompletionItemKind {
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

  const CssCompletionItemKind(this.lspValue);

  final int lspValue;
}

/// LSP `InsertTextFormat` (upstream only emits snippet format explicitly).
enum CssInsertTextFormat {
  plainText(1),
  snippet(2);

  const CssInsertTextFormat(this.lspValue);

  final int lspValue;
}

/// LSP `CompletionItemTag`.
enum CssCompletionItemTag {
  deprecated(1);

  const CssCompletionItemTag(this.lspValue);

  final int lspValue;
}

/// Completion documentation: upstream returns a `MarkupContent` (markdown)
/// object for data-entry documentation and a plain string for language-fact
/// tables (colors, CSS-wide keywords/functions copy).
class CssCompletionDocumentation {
  const CssCompletionDocumentation.markdown(this.value) : isMarkdown = true;
  const CssCompletionDocumentation.plainText(this.value) : isMarkdown = false;

  final String value;
  final bool isMarkdown;
}

/// Upstream retrigger command (`editor.action.triggerSuggest`).
class CssCompletionCommand {
  const CssCompletionCommand({required this.title, required this.command});

  final String title;
  final String command;
}

/// One CSS completion item. Nullable fields match upstream's optional
/// properties (`insertTextFormat`, `sortText`, `documentation`, `detail`,
/// `command`, `tags`).
class CssCompletionItem {
  const CssCompletionItem({
    required this.label,
    required this.kind,
    required this.textEdit,
    this.insertTextFormat,
    this.sortText,
    this.documentation,
    this.detail,
    this.command,
    this.tags,
  });

  final String label;
  final CssCompletionItemKind kind;
  final CssTextEdit textEdit;
  final CssInsertTextFormat? insertTextFormat;
  final String? sortText;
  final CssCompletionDocumentation? documentation;
  final String? detail;
  final CssCompletionCommand? command;

  /// `null` = upstream omitted `tags`; empty list = upstream emitted `tags: []`.
  final List<CssCompletionItemTag>? tags;

  @override
  String toString() => 'CssCompletionItem($label, ${kind.lspValue})';
}

/// Upstream `CompletionList.itemDefaults` (always an `editRange`).
class CssCompletionItemDefaults {
  const CssCompletionItemDefaults({required this.editRange});

  final Range editRange;
}

class CssCompletionList {
  const CssCompletionList({
    required this.items,
    required this.isIncomplete,
    required this.itemDefaults,
  });

  final List<CssCompletionItem> items;
  final bool isIncomplete;
  final CssCompletionItemDefaults itemDefaults;
}

/// Document settings upstream reads per completion request.
class CssCompletionOptions {
  const CssCompletionOptions({
    this.triggerPropertyValueCompletion = true,
    this.completePropertyWithSemicolon = true,
  });

  final bool triggerPropertyValueCompletion;
  final bool completePropertyWithSemicolon;
}

/// CSS completion service (upstream `CSSCompletion.doComplete`).
class CssCompletion {
  CssCompletion({this.options = const CssCompletionOptions()});

  final CssCompletionOptions options;

  /// Completes at [position] in [parsed].
  CssCompletionList complete(CssParseResult parsed, Position position) {
    return _CssCompletionRun(parsed, position, options).run();
  }
}

const CssCompletionCommand _retriggerCommand = CssCompletionCommand(
  title: 'Suggest',
  command: 'editor.action.triggerSuggest',
);

/// SortTexts (upstream `SortTexts`).
const String _sortEnum = ' ';
const String _sortNormal = 'd';
const String _sortVendorPrefixed = 'x';
const String _sortTerm = 'y';
const String _sortVariable = 'z';

const String _wordStopCharacters = ' \t\n\r":{[()]},*>+';

/// Upstream `moveCursorInsideParenthesis`: `steps()` -> `steps($1)`.
String _moveCursorInsideParenthesis(String text) {
  if (text.endsWith('()')) {
    return '${text.substring(0, text.length - 1)}\$1)';
  }
  return text;
}

/// Upstream `isDeprecated`: nonstandard/obsolete data entries.
bool _isDeprecatedEntry(CssDataEntry? entry) {
  final String? status = entry?.status;
  return status == 'nonstandard' || status == 'obsolete';
}

/// Upstream `HexColorValue` acceptance for color collection.
bool _isHexColorText(String text) {
  final RegExp pattern = RegExp(r'^#([0-9A-Fa-f]{3}){1,2}$|^#([0-9A-Fa-f]{4}){1,2}$');
  return pattern.hasMatch(text);
}

final RegExp _colorFunctionPattern = RegExp(
  r'^(rgb|rgba|hsl|hsla|hwb)$',
  caseSensitive: false,
);

class _CssCompletionRun {
  _CssCompletionRun(this.parsed, this.position, this.options);

  final CssParseResult parsed;
  final Position position;
  final CssCompletionOptions options;

  late final CssTextDocument document = parsed.document;
  late final int offset = document.offsetAt(position);
  late final String currentWord = _currentWordAtOffset(parsed.text, offset);
  late final Range defaultReplaceRange = Range(
    position.lineNumber,
    position.column - currentWord.length,
    position.lineNumber,
    position.column,
  );
  late final List<CssCompletionItem> items = <CssCompletionItem>[];
  bool _isIncomplete = false;

  CssCompletionList run() {
    final List<CssNode> nodePath = _nodePath(parsed.stylesheet, offset);
    for (int i = nodePath.length - 1; i >= 0; i--) {
      final CssNode node = nodePath[i];
      bool handled = true;
      switch (node.type) {
        case CssNodeType.property:
          _getPropertyProposals(node.parent as CssDeclaration?);
        case CssNodeType.value:
          _getCompletionsForExpression(node as CssValueExpression);
        case CssNodeType.selector:
          _getCompletionsForSelector(_enclosingRuleSet(node), _isNestedRuleSet(node));
        case CssNodeType.function:
          _getCompletionsForFunction(node as CssFunction);
        case CssNodeType.declarations:
          _getCompletionsForDeclarations(node as CssDeclarations);
        case CssNodeType.ruleSet:
          _getCompletionsForRuleSet(node as CssRuleSet);
        default:
          if (node.parent == null) {
            _getCompletionForTopLevel();
          } else {
            handled = false;
          }
      }
      if (!handled) continue;
      if (items.isNotEmpty || offset > node.start) return _finalize();
    }
    _getCompletionsForStylesheet();
    return _finalize();
  }

  CssCompletionList _finalize() {
    return CssCompletionList(
      items: items,
      isIncomplete: _isIncomplete,
      itemDefaults: CssCompletionItemDefaults(editRange: defaultReplaceRange),
    );
  }

  // -------------------------------------------------------------------------
  // Context helpers.
  // -------------------------------------------------------------------------

  bool _getCompletionForTopLevel() {
    for (final CssDataEntry entry in cssAtDirectiveEntries) {
      items.add(
        CssCompletionItem(
          label: entry.name,
          textEdit: CssTextEdit(
            range: _completionRange(null),
            newText: entry.name,
          ),
          documentation: _entryDocumentation(entry),
          kind: CssCompletionItemKind.keyword,
          tags: _isDeprecatedEntry(entry)
              ? const <CssCompletionItemTag>[CssCompletionItemTag.deprecated]
              : const <CssCompletionItemTag>[],
        ),
      );
    }
    _getCompletionsForSelector(null, false);
    return true;
  }

  void _getCompletionsForStylesheet() {
    if (parsed.stylesheet.children.isEmpty) {
      _getCompletionForTopLevel();
      return;
    }
    CssNode? node;
    for (int i = parsed.stylesheet.children.length - 1; i >= 0; i--) {
      final CssNode child = parsed.stylesheet.children[i];
      if (child.start <= offset) {
        node = child;
        break;
      }
    }
    if (node == null) {
      _getCompletionForTopLevel();
      return;
    }
    if (node is CssRuleSet) {
      _getCompletionsForRuleSet(node);
      return;
    }
    if (node is CssAtRule && node.kind == CssAtRuleKind.supports) {
      // Upstream `getCompletionsForSupports`; only the top-level path after
      // the condition/declarations reaches here, which upstream also maps to
      // top-level completions.
      _getCompletionForTopLevel();
      return;
    }
    // Other at-rules (media/keyframes/font-face/...) contribute nothing here
    // (upstream returns an empty list after an at-rule statement/block).
  }

  void _getCompletionsForRuleSet(CssRuleSet ruleSet) {
    final CssDeclarations? declarations = ruleSet.declarations;
    final bool isAfter =
        declarations != null && declarations.closed && offset >= declarations.end;
    if (isAfter) {
      _getCompletionForTopLevel();
      return;
    }
    final bool isInSelectors =
        declarations == null || offset <= declarations.start;
    if (isInSelectors) {
      _getCompletionsForSelector(ruleSet, ruleSet.parent is CssDeclarations);
      return;
    }
    _getCompletionsForDeclarations(declarations);
  }

  void _getCompletionsForDeclarations(CssDeclarations? declarations) {
    if (declarations == null || offset == declarations.start) return;
    final CssNode? node = _findFirstChildBeforeOffset(declarations);
    if (node == null) {
      _getPropertyProposals(null);
      return;
    }
    if (node is CssDeclaration) {
      final CssDeclaration declaration = node;
      if (declaration.colonOffset == null ||
          offset <= declaration.colonOffset!) {
        _getPropertyProposals(declaration);
        return;
      }
      final int? semicolon = declaration.semicolonOffset;
      if (semicolon != null && semicolon < offset) {
        // Upstream Bug 15421: don't show new properties right after a
        // semicolon.
        if (offset == semicolon + 1) return;
        _getPropertyProposals(null);
        return;
      }
      _getCompletionsForDeclarationValue(declaration);
      return;
    }
    if (node is CssRuleSet) {
      _getPropertyProposals(null);
      return;
    }
    if (currentWord.isNotEmpty && currentWord.codeUnitAt(0) == 0x40 /* @ */) {
      _getPropertyProposals(null);
      return;
    }
    // Upstream then checks `ExtendsReference` (SCSS only) and otherwise
    // returns the empty result.
  }

  void _getCompletionsForExpression(CssValueExpression expression) {
    final CssDeclaration? declaration =
        expression.parent is CssDeclaration
            ? expression.parent as CssDeclaration
            : null;
    if (declaration == null) {
      // Upstream falls back to `getTermProposals` for values outside a
      // declaration (SCSS/LESS); plain CSS adds nothing.
      return;
    }
    final CssNode? node = expression.findChildAtOffset(offset);
    if (node == null) {
      _getCompletionsForDeclarationValue(declaration);
      return;
    }
    if (node.type == CssNodeType.term || node.type == CssNodeType.function) {
      _getCompletionsForDeclarationValue(declaration);
      return;
    }
    // Upstream only continues for `NumericValue`/`Identifier` children; other
    // children fall through with an empty result.
  }

  /// Upstream `getCompletionsForFunctionArgument(null, function, result)` for
  /// pure CSS: only `var()` contributes variable proposals upstream, which are
  /// not ported (see the file header).
  void _getCompletionsForFunction(CssFunction function) {
    // Intentional no-op; the traversal's `offset > node.start` short-circuit
    // mirrors upstream (an empty completion inside function arguments).
  }

  // -------------------------------------------------------------------------
  // Property proposals.
  // -------------------------------------------------------------------------

  void _getPropertyProposals(CssDeclaration? declaration) {
    for (final CssDataEntry entry in cssPropertyEntries) {
      Range range;
      String insertText;
      bool retrigger = false;
      if (declaration != null) {
        range = _completionRange(declaration.property);
        insertText = entry.name;
        if (declaration.colonOffset == null) {
          insertText += ': ';
          retrigger = true;
        }
      } else {
        range = _completionRange(null);
        insertText = '${entry.name}: ';
        retrigger = true;
      }
      // Empty `.selector { | }` case.
      if (declaration == null && options.completePropertyWithSemicolon) {
        insertText += r'$0;';
      }
      // Cases such as `.selector { p; }` or `.selector { p:; }`.
      if (declaration != null && declaration.semicolonOffset == null) {
        if (options.completePropertyWithSemicolon &&
            offset >= _offsetAt(range.end)) {
          insertText += r'$0;';
        }
      }
      final CssCompletionItem item = CssCompletionItem(
        label: entry.name,
        documentation: _entryDocumentation(entry),
        tags: _isDeprecatedEntry(entry)
            ? const <CssCompletionItemTag>[CssCompletionItemTag.deprecated]
            : const <CssCompletionItemTag>[],
        textEdit: CssTextEdit(range: range, newText: insertText),
        insertTextFormat: CssInsertTextFormat.snippet,
        kind: CssCompletionItemKind.property,
      );
      final int relevance = entry.relevance == null
          ? 50
          : entry.relevance!.clamp(0, 99);
      final String sortTextSuffix = (255 - relevance).toRadixString(16);
      final String sortTextPrefix = entry.name.startsWith('-')
          ? _sortVendorPrefixed
          : _sortNormal;
      final String withSortText = '$sortTextPrefix' '_$sortTextSuffix';
      CssCompletionItem finalItem = item;
      finalItem = CssCompletionItem(
        label: withSortText.isEmpty ? item.label : item.label,
        kind: item.kind,
        textEdit: item.textEdit,
        insertTextFormat: item.insertTextFormat,
        sortText: withSortText,
        documentation: item.documentation,
        tags: item.tags,
        command: null,
      );
      if (entry.restrictions.isEmpty) retrigger = false;
      if (options.triggerPropertyValueCompletion && retrigger) {
        finalItem = CssCompletionItem(
          label: finalItem.label,
          kind: finalItem.kind,
          textEdit: finalItem.textEdit,
          insertTextFormat: finalItem.insertTextFormat,
          sortText: finalItem.sortText,
          documentation: finalItem.documentation,
          tags: finalItem.tags,
          command: _retriggerCommand,
        );
      }
      items.add(finalItem);
    }
  }

  // -------------------------------------------------------------------------
  // Declaration value proposals.
  // -------------------------------------------------------------------------

  void _getCompletionsForDeclarationValue(CssDeclaration declaration) {
    final String propertyName = declaration.property.name;
    final CssDataEntry? entry = _propertyByName(propertyName);
    CssNode? existingNode = declaration.value;
    while (existingNode != null && existingNode.children.isNotEmpty) {
      existingNode = _findChildAtOffsetNotDeep(existingNode, offset);
    }
    if (entry != null) {
      for (final String restriction in entry.restrictions) {
        switch (restriction) {
          case 'color':
            _getColorProposals(existingNode);
          case 'position':
            _getKeywordProposals(existingNode, cssPositionKeywords, 'position');
          case 'repeat':
            _getKeywordProposals(existingNode, cssRepeatStyleKeywords, 'repeat');
          case 'line-style':
            _getKeywordProposals(
              existingNode,
              cssLineStyleKeywords,
              'line-style',
            );
          case 'line-width':
            _getLineWidthProposals(existingNode);
          case 'geometry-box':
            _getKeywordProposals(
              existingNode,
              cssGeometryBoxKeywords,
              'geometry-box',
            );
          case 'box':
            _getKeywordProposals(existingNode, cssBoxKeywords, 'box');
          case 'image':
            _getFunctionProposals(existingNode, cssImageFunctions, 'image');
          case 'timing-function':
            _getFunctionProposals(
              existingNode,
              cssTransitionTimingFunctions,
              'timing-function',
            );
          case 'shape':
            _getFunctionProposals(existingNode, cssBasicShapeFunctions, 'shape');
          default:
            break;
        }
      }
      _getValueEnumProposals(entry, existingNode);
      _getCssWideKeywordProposals(existingNode);
      _getUnitProposals(entry, existingNode);
    } else {
      final Set<StringNodeEntry> existingValues = _collectValues(
        declaration,
        propertyName,
      );
      for (final StringNodeEntry existingValue in existingValues.entries) {
        final String value = existingValue.value;
        items.add(
          CssCompletionItem(
            label: value,
            textEdit: CssTextEdit(
              range: _completionRange(existingNode),
              newText: value,
            ),
            kind: CssCompletionItemKind.value,
          ),
        );
      }
    }
    // `getVariableProposals` / `getTermProposals` are not ported.
  }

  void _getValueEnumProposals(CssDataEntry entry, CssNode? existingNode) {
    if (entry.values.isEmpty) return;
    for (final CssValueData value in entry.values) {
      String insertString = value.name;
      CssInsertTextFormat? insertTextFormat;
      if (insertString.endsWith(')')) {
        final int from = insertString.lastIndexOf('(');
        if (from != -1) {
          insertString =
              '${insertString.substring(0, from + 1)}\$1'
              '${insertString.substring(from + 1)}';
          insertTextFormat = CssInsertTextFormat.snippet;
        }
      }
      String sortText = _sortEnum;
      if (value.name.startsWith('-')) {
        sortText += _sortVendorPrefixed;
      }
      final String documentation = cssValueMarkdownDescription(value);
      items.add(
        CssCompletionItem(
          label: value.name,
          documentation: documentation.isEmpty
              ? null
              : CssCompletionDocumentation.markdown(documentation),
          tags: _isDeprecatedEntry(entry)
              ? const <CssCompletionItemTag>[CssCompletionItemTag.deprecated]
              : const <CssCompletionItemTag>[],
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: insertString,
          ),
          sortText: sortText,
          kind: CssCompletionItemKind.value,
          insertTextFormat: insertTextFormat,
        ),
      );
    }
  }

  void _getCssWideKeywordProposals(CssNode? existingNode) {
    for (final MapEntry<String, String> keyword in cssWideKeywords.entries) {
      items.add(
        CssCompletionItem(
          label: keyword.key,
          documentation: keyword.value.isEmpty
              ? null
              : CssCompletionDocumentation.plainText(keyword.value),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: keyword.key,
          ),
          kind: CssCompletionItemKind.value,
        ),
      );
    }
    for (final MapEntry<String, String> function in cssWideFunctions.entries) {
      final String insertText = _moveCursorInsideParenthesis(function.key);
      items.add(
        CssCompletionItem(
          label: function.key,
          documentation: function.value.isEmpty
              ? null
              : CssCompletionDocumentation.plainText(function.value),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: insertText,
          ),
          kind: CssCompletionItemKind.function,
          insertTextFormat: CssInsertTextFormat.snippet,
          command: function.key.startsWith('var') ? _retriggerCommand : null,
        ),
      );
    }
  }

  void _getUnitProposals(CssDataEntry entry, CssNode? existingNode) {
    String baseWord = '0';
    if (currentWord.isNotEmpty) {
      final RegExpMatch? match = RegExp(
        r'^-?\d[\.\d+]*',
      ).firstMatch(currentWord);
      if (match != null) {
        baseWord = match.group(0)!;
        _isIncomplete = baseWord.length == currentWord.length;
      }
    } else {
      _isIncomplete = true;
    }
    if (existingNode != null && existingNode.parent != null) {
      // Include the unary operator when the matched node sits inside a Term.
      if (existingNode.parent!.type == CssNodeType.term) {
        existingNode = existingNode.parent;
      }
    }
    for (final String restriction in entry.restrictions) {
      final List<String>? units = cssUnits[restriction];
      if (units == null) continue;
      for (final String unit in units) {
        final String insertText = '$baseWord$unit';
        items.add(
          CssCompletionItem(
            label: insertText,
            textEdit: CssTextEdit(
              range: _completionRange(existingNode),
              newText: insertText,
            ),
            kind: CssCompletionItemKind.unit,
          ),
        );
      }
    }
  }

  void _getColorProposals(CssNode? existingNode) {
    for (final CssValueData color in cssNamedColorEntries) {
      items.add(
        CssCompletionItem(
          label: color.name,
          documentation: color.description == null
              ? null
              : CssCompletionDocumentation.plainText(color.description!),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: color.name,
          ),
          kind: CssCompletionItemKind.color,
        ),
      );
    }
    for (final MapEntry<String, String> keyword in cssColorKeywords.entries) {
      items.add(
        CssCompletionItem(
          label: keyword.key,
          documentation: keyword.value.isEmpty
              ? null
              : CssCompletionDocumentation.plainText(keyword.value),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: keyword.key,
          ),
          kind: CssCompletionItemKind.value,
        ),
      );
    }
    final Set<StringNodeEntry> colorValues = _collectColorValues();
    for (final StringNodeEntry color in colorValues.entries) {
      items.add(
        CssCompletionItem(
          label: color.value,
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: color.value,
          ),
          kind: CssCompletionItemKind.color,
        ),
      );
    }
    for (final CssColorFunction function in cssColorFunctions) {
      items.add(
        CssCompletionItem(
          label: function.label,
          detail: function.func,
          documentation: function.description.isEmpty
              ? null
              : CssCompletionDocumentation.plainText(function.description),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: function.insertText,
          ),
          insertTextFormat: CssInsertTextFormat.snippet,
          kind: CssCompletionItemKind.function,
        ),
      );
    }
  }

  void _getKeywordProposals(
    CssNode? existingNode,
    Map<String, String> keywords,
    String restriction,
  ) {
    for (final MapEntry<String, String> keyword in keywords.entries) {
      items.add(
        CssCompletionItem(
          label: keyword.key,
          documentation: keyword.value.isEmpty
              ? null
              : CssCompletionDocumentation.plainText(keyword.value),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: keyword.key,
          ),
          kind: CssCompletionItemKind.value,
        ),
      );
    }
  }

  void _getLineWidthProposals(CssNode? existingNode) {
    for (final String width in cssLineWidthKeywords) {
      items.add(
        CssCompletionItem(
          label: width,
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: width,
          ),
          kind: CssCompletionItemKind.value,
        ),
      );
    }
  }

  void _getFunctionProposals(
    CssNode? existingNode,
    Map<String, String> functions,
    String restriction,
  ) {
    for (final MapEntry<String, String> function in functions.entries) {
      final String insertText = _moveCursorInsideParenthesis(function.key);
      items.add(
        CssCompletionItem(
          label: function.key,
          documentation: function.value.isEmpty
              ? null
              : CssCompletionDocumentation.plainText(function.value),
          textEdit: CssTextEdit(
            range: _completionRange(existingNode),
            newText: insertText,
          ),
          kind: CssCompletionItemKind.function,
          insertTextFormat: function.key == insertText
              ? null
              : CssInsertTextFormat.snippet,
        ),
      );
    }
  }

  // -------------------------------------------------------------------------
  // Selector proposals.
  // -------------------------------------------------------------------------

  void _getCompletionsForSelector(CssRuleSet? ruleSet, bool isNested) {
    final CssNode? existingNode = _findSelectorNodeInPath();
    if (existingNode == null &&
        _hasCharacterAtPosition(offset - currentWord.length - 1, ':')) {
      // After the ':' of a pseudo selector, no node is generated for just ':'.
      final String withColon = ':$currentWord';
      final Range replacement = Range(
        position.lineNumber,
        position.column - withColon.length,
        position.lineNumber,
        position.column,
      );
      final String doubled =
          _hasCharacterAtPosition(offset - withColon.length - 1, ':')
          ? ':$withColon'
          : withColon;
      _selectorWord = doubled;
      _selectorRange = Range(
        position.lineNumber,
        position.column - doubled.length,
        position.lineNumber,
        position.column,
      );
    } else {
      _selectorWord = currentWord;
      _selectorRange = null;
    }
    final Range selectorDefaultRange = _selectorRange ?? defaultReplaceRange;

    for (final CssDataEntry entry in cssPseudoClassEntries) {
      final String insertText = _moveCursorInsideParenthesis(entry.name);
      final CssCompletionItem item = CssCompletionItem(
        label: entry.name,
        textEdit: CssTextEdit(
          range: _completionRange(existingNode),
          newText: insertText,
        ),
        documentation: _entryDocumentation(entry),
        tags: _isDeprecatedEntry(entry)
            ? const <CssCompletionItemTag>[CssCompletionItemTag.deprecated]
            : const <CssCompletionItemTag>[],
        kind: CssCompletionItemKind.function,
        insertTextFormat: entry.name == insertText
            ? null
            : CssInsertTextFormat.snippet,
        command: null,
        sortText: entry.name.startsWith(':-') ? _sortVendorPrefixed : null,
      );
      items.add(item);
    }
    for (final CssDataEntry entry in cssPseudoElementEntries) {
      final String insertText = _moveCursorInsideParenthesis(entry.name);
      final CssCompletionItem item = CssCompletionItem(
        label: entry.name,
        textEdit: CssTextEdit(
          range: _completionRange(existingNode),
          newText: insertText,
        ),
        documentation: _entryDocumentation(entry),
        tags: _isDeprecatedEntry(entry)
            ? const <CssCompletionItemTag>[CssCompletionItemTag.deprecated]
            : const <CssCompletionItemTag>[],
        kind: CssCompletionItemKind.function,
        insertTextFormat: entry.name == insertText
            ? null
            : CssInsertTextFormat.snippet,
        command: null,
        sortText: entry.name.startsWith('::-')
            ? _sortVendorPrefixed
            : null,
      );
      items.add(item);
    }
    if (!isNested) {
      for (final String tag in cssHtml5Tags) {
        items.add(
          CssCompletionItem(
            label: tag,
            textEdit: CssTextEdit(
              range: _completionRange(existingNode),
              newText: tag,
            ),
            kind: CssCompletionItemKind.keyword,
          ),
        );
      }
      for (final String element in cssSvgElements) {
        items.add(
          CssCompletionItem(
            label: element,
            textEdit: CssTextEdit(
              range: _completionRange(existingNode),
              newText: element,
            ),
            kind: CssCompletionItemKind.keyword,
          ),
        );
      }
    }
    final Set<String> visited = <String>{_selectorWord: true};
    _collectClassSelectors(parsed.stylesheet, (String selector) {
      if (visited.add(selector)) {
        items.add(
          CssCompletionItem(
            label: selector,
            textEdit: CssTextEdit(
              range: _completionRange(existingNode),
              newText: selector,
            ),
            kind: CssCompletionItemKind.keyword,
          ),
        );
      }
    });
    if (ruleSet != null && ruleSet.parent is CssDeclarations) {
      // Nested rule: first selector child also offers property proposals
      // (upstream `getCompletionsForSelector(..., isNested)` tail).
      _getPropertyProposals(null);
    }
    // The selector replacement range override only applies to the pseudo
    // ':'-prefix computation; upstream reuses `defaultReplaceRange` for the
    // returned list, so keep the original item defaults.
    _selectorRange = null;
  }

  // -------------------------------------------------------------------------
  // Helpers.
  // -------------------------------------------------------------------------

  String? _selectorWord;
  Range? _selectorRange;

  Range _completionRange(CssNode? existingNode) {
    if (existingNode != null &&
        existingNode.start <= offset &&
        offset <= existingNode.end) {
      final Position start = document.positionAt(existingNode.start);
      final Position end = document.positionAt(
        existingNode.end != -1 ? existingNode.end : offset,
      );
      if (start.lineNumber == end.lineNumber) {
        return Range(
          start.lineNumber,
          start.column,
          end.lineNumber,
          end.column,
        );
      }
    }
    return defaultReplaceRange;
  }

  int _offsetAt(Position position) => document.offsetAt(position);

  bool _hasCharacterAtPosition(int checkOffset, String character) {
    return checkOffset >= 0 &&
        checkOffset < parsed.text.length &&
        parsed.text.substring(checkOffset, checkOffset + 1) == character;
  }

  CssDataEntry? _propertyByName(String name) {
    for (final CssDataEntry entry in cssPropertyEntries) {
      if (entry.name == name) return entry;
    }
    return null;
  }

  CssNode? _findFirstChildBeforeOffset(CssNode parent) {
    for (int i = parent.children.length - 1; i >= 0; i--) {
      final CssNode child = parent.children[i];
      if (child.start <= offset) return child;
    }
    return null;
  }

  CssNode? _findChildAtOffsetNotDeep(CssNode parent, int target) {
    final CssNode? child = _findFirstChildBeforeOffset(parent);
    if (child != null && child.end >= offset) return child;
    return null;
  }

  CssNode? _findSelectorNodeInPath() {
    final List<CssNode> path = _nodePath(parsed.stylesheet, offset);
    for (int i = path.length - 1; i >= 0; i--) {
      final CssNode node = path[i];
      switch (node.type) {
        case CssNodeType.pseudoSelector:
        case CssNodeType.idSelector:
        case CssNodeType.classSelector:
          return node;
        case CssNodeType.tagSelector:
          if (!_isInternalNameNode(node)) return node;
        default:
          break;
      }
    }
    return null;
  }

  bool _isInternalNameNode(CssNode node) {
    final CssNodeType? parentType = node.parent?.type;
    return parentType == CssNodeType.classSelector ||
        parentType == CssNodeType.idSelector ||
        parentType == CssNodeType.pseudoSelector ||
        parentType == CssNodeType.attributeSelector;
  }

  CssRuleSet? _enclosingRuleSet(CssNode node) {
    CssNode? current = node.parent;
    while (current != null) {
      if (current is CssRuleSet) return current;
      current = current.parent;
    }
    return null;
  }

  bool _isNestedRuleSet(CssNode node) {
    final CssRuleSet? ruleSet = _enclosingRuleSet(node);
    return ruleSet != null && ruleSet.parent is CssDeclarations;
  }

  /// Upstream `collectValues`: other declarations with the same (case
  /// sensitive) property name contribute their identifier/number/hex values.
  Set<StringNodeEntry> _collectValues(
    CssDeclaration declaration,
    String propertyName,
  ) {
    final Set<StringNodeEntry> entries = <StringNodeEntry>{};
    void visit(CssNode node) {
      if (node is CssDeclaration && !identical(node, declaration)) {
        if (node.property.name == propertyName) {
          final CssValueExpression? value = node.value;
          if (value != null) {
            value.walk((CssNode valueNode) {
              if (valueNode.type == CssNodeType.term) {
                final CssTerm term = valueNode as CssTerm;
                if (term.kind == CssTermKind.identifier ||
                    term.kind == CssTermKind.number ||
                    term.kind == CssTermKind.hash) {
                  entries.add(StringNodeEntry(term.value));
                }
              }
            });
          }
        }
      }
      for (final CssNode child in node.children) {
        visit(child);
      }
    }

    visit(parsed.stylesheet);
    return entries;
  }

  /// Upstream `ColorValueCollector`: hex colors and rgb/rgba/hsl/hsla/hwb
  /// function calls before/after the request offset.
  Set<StringNodeEntry> _collectColorValues() {
    final Set<StringNodeEntry> entries = <StringNodeEntry>{};
    parsed.stylesheet.walk((CssNode node) {
      String? text;
      if (node is CssTerm && node.kind == CssTermKind.hash) {
        if (_isHexColorText(node.value)) text = node.value;
      } else if (node is CssFunction &&
          _colorFunctionPattern.hasMatch(node.name)) {
        text = parsed.text.substring(node.start, node.end);
      }
      if (text == null) return;
      if (offset < node.start || node.end < offset) {
        entries.add(StringNodeEntry(text));
      }
    });
    return entries;
  }

  /// Upstream `styleSheet.accept` collecting `SimpleSelector`s starting with
  /// `.` (the walk does not descend into selector compounds twice).
  void _collectClassSelectors(
    CssNode node,
    void Function(String selector) add,
  ) {
    if (node is CssSelector) {
      for (final CssNode child in node.children) {
        if (child.type == CssNodeType.combinator) continue;
        final int start = child.start;
        final int end = child.end;
        if (end <= parsed.text.length && start < end) {
          final String text = parsed.text.substring(start, end);
          if (text.startsWith('.')) add(text);
        }
      }
      return;
    }
    for (final CssNode child in node.children) {
      _collectClassSelectors(child, add);
    }
  }

  String _currentWordAtOffset(String text, int wordOffset) {
    int i = wordOffset - 1;
    while (i >= 0 && _wordStopCharacters.indexOf(text.substring(i, i + 1)) == -1) {
      i--;
    }
    return text.substring(i + 1, wordOffset);
  }

  List<CssNode> _nodePath(CssNode root, int targetOffset) {
    CssNode? candidate;
    void visit(CssNode node) {
      if (node.start <= targetOffset && targetOffset <= node.end) {
        final int length = node.end - node.start;
        if (candidate == null ||
            length <= candidate!.end - candidate!.start) {
          candidate = node;
        }
        for (final CssNode child in node.children) {
          visit(child);
        }
      }
    }

    visit(root);
    final List<CssNode> path = <CssNode>[];
    CssNode? current = candidate;
    while (current != null) {
      path.insert(0, current);
      current = current.parent;
    }
    return path;
  }

  CssCompletionDocumentation? _entryDocumentation(CssDataEntry entry) {
    final String markdown = cssEntryMarkdownDescription(entry);
    if (markdown.isEmpty) return null;
    return CssCompletionDocumentation.markdown(markdown);
  }
}

/// Insertion-ordered pseudo set mirrored from upstream's `Set` class (entries
/// are string keys, iteration order preserves insertion).
class StringNodeEntry {
  StringNodeEntry(this.value);

  final String value;

  @override
  bool operator ==(Object other) =>
      other is StringNodeEntry && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

class StringNodeEntrySet {
  final Map<String, StringNodeEntry> _entries = <String, StringNodeEntry>{};

  void add(String value) {
    _entries.putIfAbsent(value, () => StringNodeEntry(value));
  }

  List<StringNodeEntry> get entries => _entries.values.toList(growable: false);
}
