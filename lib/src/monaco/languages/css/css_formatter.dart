// CSS formatter: document and range formatting.
//
// Port of the upstream path Monaco's CSS worker uses:
//   `vscode-css-languageservice` `services/cssFormatter.js` (range expansion,
//   in-rule handling and indentation) on top of its bundled
//   `beautify/beautify-css.js` (js-beautify 1.15.1 CSS beautifier).
//
// Behavior notes (all asserted against captured upstream output in
// `test/monaco/languages/css/reference/upstream_css_reference.json`):
//   * the formatter is shared by CSS / SCSS / LESS. Upstream's
//     `getCSSLanguageService` / `getSCSSLanguageService` /
//     `getLESSLanguageService` all expose the same `format` function and never
//     parse the stylesheet; VS Code's css-language-features client registers it
//     for the `['css','scss','less']` document selector. `CssLanguageService`
//     therefore calls `CssFormatter` for every language id, and wave153 pins
//     the SCSS/LESS document + range formatting fixtures in
//     `reference/upstream_scss_less_formatting_reference.json`;
//   * the result is a single edit replacing the formatted range; string and
//     comment contents are preserved verbatim and only whitespace changes;
//   * EOL is always `\n` (upstream passes `eol: '\n'` to the beautifier, so
//     CRLF input becomes LF) and the trailing newline is dropped unless
//     `insertFinalNewline` is enabled;
//   * declarations keep their trailing semicolon only when the input had one
//     (the beautifier never adds or removes semicolons);
//   * `preserveNewLines`/`maxPreserveNewLines` control preserved blank lines;
//     `newlineBetweenRules` still inserts one empty line between rules;
//   * range formatting expands the range to whitespace boundaries, treats a
//     range inside a rule as a declaration fragment and prefixes it with
//     `{` before beautifying (then removes the prefix), exactly like upstream.
//
// Pure Dart: only `Range`/`Position` and `CssTextDocument`; no Flutter, no
// controller, no `Document`.
//
// MIT notice for the ported beautifier:
//   Copyright (c) 2007-2018 Einar Lielmanis, Liam Newman, and contributors.
//   Permission is hereby granted, free of charge, to any person obtaining a
//   copy of this software and associated documentation files (the "Software"),
//   to deal in the Software without restriction, including without limitation
//   the rights to use, copy, modify, merge, publish, distribute, sublicense,
//   and/or sell copies of the Software, and to permit persons to whom the
//   Software is furnished to do so, subject to the following conditions: The
//   above copyright notice and this permission notice shall be included in all
//   copies or substantial portions of the Software.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'css_text_document.dart';

/// Upstream `CSSFormatConfiguration.braceStyle`.
enum CssBraceStyle { collapse, expand }

/// CSS formatter options from Monaco's `cssDefaults.options.format`
/// (`src/languages/features/css/register.ts`), extended with the generic
/// formatting options and the beautifier flags the upstream formatter forwards.
class CssFormatConfiguration {
  const CssFormatConfiguration({
    this.newlineBetweenSelectors = true,
    this.newlineBetweenRules = true,
    this.spaceAroundSelectorSeparator = false,
    this.braceStyle = CssBraceStyle.collapse,
    this.preserveNewLines = true,
    this.maxPreserveNewLines,
    this.insertFinalNewline = false,
    this.indentEmptyLines = false,
    this.wrapLineLength,
  });

  /// Separate selectors with newline (`a,\nb` vs `a, b`).
  final bool newlineBetweenSelectors;

  /// Add a blank line after every rule.
  final bool newlineBetweenRules;

  /// Ensure spaces around selector combinators (`>`, `+`, `~`).
  final bool spaceAroundSelectorSeparator;

  /// Braces on the same line (`collapse`) or on their own line (`expand`).
  final CssBraceStyle braceStyle;

  /// Preserve existing line breaks.
  final bool preserveNewLines;

  /// Maximum line breaks preserved in one chunk (`null` = unlimited).
  final int? maxPreserveNewLines;

  /// Append a final newline (upstream `insertFinalNewline`).
  final bool insertFinalNewline;

  /// Indent empty lines (beautifier `indent_empty_lines`).
  final bool indentEmptyLines;

  /// Maximum line length before wrapping (`null` = no wrapping; the CSS
  /// beautifier only wraps at selector/property boundaries it marks).
  final int? wrapLineLength;

  CssFormatConfiguration copyWith({
    bool? newlineBetweenSelectors,
    bool? newlineBetweenRules,
    bool? spaceAroundSelectorSeparator,
    CssBraceStyle? braceStyle,
    bool? preserveNewLines,
    Object? maxPreserveNewLines = _unset,
    bool? insertFinalNewline,
    bool? indentEmptyLines,
    Object? wrapLineLength = _unset,
  }) {
    return CssFormatConfiguration(
      newlineBetweenSelectors:
          newlineBetweenSelectors ?? this.newlineBetweenSelectors,
      newlineBetweenRules: newlineBetweenRules ?? this.newlineBetweenRules,
      spaceAroundSelectorSeparator:
          spaceAroundSelectorSeparator ?? this.spaceAroundSelectorSeparator,
      braceStyle: braceStyle ?? this.braceStyle,
      preserveNewLines: preserveNewLines ?? this.preserveNewLines,
      maxPreserveNewLines: identical(maxPreserveNewLines, _unset)
          ? this.maxPreserveNewLines
          : maxPreserveNewLines as int?,
      insertFinalNewline: insertFinalNewline ?? this.insertFinalNewline,
      indentEmptyLines: indentEmptyLines ?? this.indentEmptyLines,
      wrapLineLength: identical(wrapLineLength, _unset)
          ? this.wrapLineLength
          : wrapLineLength as int?,
    );
  }

  static const Object _unset = Object();
}

/// Formatting options passed to [CssFormatter]: generic editor options plus
/// the CSS-specific configuration.
class CssFormattingOptions {
  const CssFormattingOptions({
    this.tabSize = 4,
    this.insertSpaces = true,
    this.format = const CssFormatConfiguration(),
  });

  /// Monaco editor default `tabSize: 4`.
  final int tabSize;

  /// Monaco editor default `insertSpaces: true`.
  final bool insertSpaces;

  final CssFormatConfiguration format;

  CssFormattingOptions copyWith({
    int? tabSize,
    bool? insertSpaces,
    CssFormatConfiguration? format,
  }) {
    return CssFormattingOptions(
      tabSize: tabSize ?? this.tabSize,
      insertSpaces: insertSpaces ?? this.insertSpaces,
      format: format ?? this.format,
    );
  }
}

/// One formatting edit in 1-based document coordinates.
class CssTextEdit {
  const CssTextEdit({required this.range, required this.newText});

  final Range range;
  final String newText;

  @override
  bool operator ==(Object other) =>
      other is CssTextEdit &&
      other.range.startLineNumber == range.startLineNumber &&
      other.range.startColumn == range.startColumn &&
      other.range.endLineNumber == range.endLineNumber &&
      other.range.endColumn == range.endColumn &&
      other.newText == newText;

  @override
  int get hashCode => Object.hash(
    range.startLineNumber,
    range.startColumn,
    range.endLineNumber,
    range.endColumn,
    newText,
  );

  @override
  String toString() =>
      'CssTextEdit(${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn} -> ${_escaped(newText)})';

  static String _escaped(String text) =>
      text.replaceAll('\r', r'\r').replaceAll('\n', r'\n');
}

class CssFormatter {
  const CssFormatter._();

  /// Formats the whole document (upstream `format(uri, null, options)`).
  static List<CssTextEdit> format(
    String text, {
    CssFormattingOptions options = const CssFormattingOptions(),
  }) {
    return _format(text, null, options);
  }

  /// Formats the range touched by [range] (upstream `format(uri, range,
  /// options)`; Monaco converts 1-based ranges to LSP 0-based ranges first).
  static List<CssTextEdit> formatRange(
    String text,
    Range range, {
    CssFormattingOptions options = const CssFormattingOptions(),
  }) {
    return _format(text, range, options);
  }

  /// Applies [edits] to [text] (highest offset first). Formatting produces a
  /// single edit, but the helper is shared with tests and future providers.
  static String applyEdits(String text, List<CssTextEdit> edits) {
    if (edits.isEmpty) return text;
    final CssTextDocument document = CssTextDocument(text);
    final List<({int start, int end, String text, int index})> spans =
        <({int start, int end, String text, int index})>[];
    for (int i = 0; i < edits.length; i++) {
      final CssTextEdit edit = edits[i];
      spans.add((
        start: document.offsetAt(
          Position(edit.range.startLineNumber, edit.range.startColumn),
        ),
        end: document.offsetAt(
          Position(edit.range.endLineNumber, edit.range.endColumn),
        ),
        text: edit.newText,
        index: i,
      ));
    }
    spans.sort((a, b) {
      final int byStart = b.start.compareTo(a.start);
      if (byStart != 0) return byStart;
      return a.index.compareTo(b.index);
    });
    String result = text;
    for (final ({int start, int end, String text, int index}) span in spans) {
      result =
          result.substring(0, span.start) +
          span.text +
          result.substring(span.end);
    }
    return result;
  }

  // -------------------------------------------------------------------------
  // Port of upstream `services/cssFormatter.js`.
  // -------------------------------------------------------------------------

  static List<CssTextEdit> _format(
    String documentText,
    Range? requestedRange,
    CssFormattingOptions options,
  ) {
    final CssTextDocument document = CssTextDocument(documentText);
    String value = documentText;
    bool includesEnd = true;
    int initialIndentLevel = 0;
    bool inRule = false;
    final int tabSize = options.tabSize == 0 ? 4 : options.tabSize;
    Range range;

    if (requestedRange != null) {
      int startOffset = document.offsetAt(
        Position(
          requestedRange.startLineNumber,
          requestedRange.startColumn,
        ),
      );
      // Include all leading whitespace iff at the beginning of the line.
      int extendedStart = startOffset;
      while (extendedStart > 0 &&
          _isWhitespace(documentText, extendedStart - 1)) {
        extendedStart--;
      }
      if (extendedStart == 0 || _isEol(documentText, extendedStart - 1)) {
        startOffset = extendedStart;
      } else if (extendedStart < startOffset) {
        // Else keep at least one whitespace.
        startOffset = extendedStart + 1;
      }
      // Include all following whitespace until the end of the line.
      int endOffset = document.offsetAt(
        Position(requestedRange.endLineNumber, requestedRange.endColumn),
      );
      int extendedEnd = endOffset;
      while (extendedEnd < value.length &&
          _isWhitespace(documentText, extendedEnd)) {
        extendedEnd++;
      }
      if (extendedEnd == value.length ||
          _isEol(documentText, extendedEnd)) {
        endOffset = extendedEnd;
      }
      range = Range(
        document.positionAt(startOffset).lineNumber,
        document.positionAt(startOffset).column,
        document.positionAt(endOffset).lineNumber,
        document.positionAt(endOffset).column,
      );
      // Test if the range starts inside a rule.
      inRule = _isInRule(documentText, startOffset);
      includesEnd = endOffset == value.length;
      value = value.substring(startOffset, endOffset);
      if (startOffset != 0) {
        final int startOfLineOffset = document.offsetAt(
          Position(range.startLineNumber, 1),
        );
        initialIndentLevel = _computeIndentLevel(
          documentText,
          startOfLineOffset,
          options,
        );
      }
      if (inRule) {
        value = '{\n${_trimLeft(value)}';
      }
    } else {
      range = Range(
        1,
        1,
        document.positionAt(value.length).lineNumber,
        document.positionAt(value.length).column,
      );
    }

    final CssFormatConfiguration format = options.format;
    final _BeautifyOptions cssOptions = _BeautifyOptions(
      indentSize: tabSize,
      indentChar: options.insertSpaces ? ' ' : '\t',
      endWithNewline: includesEnd && format.insertFinalNewline,
      selectorSeparatorNewline: format.newlineBetweenSelectors,
      newlineBetweenRules: format.newlineBetweenRules,
      spaceAroundSelectorSeparator: format.spaceAroundSelectorSeparator,
      braceStyle: format.braceStyle,
      indentEmptyLines: format.indentEmptyLines,
      maxPreserveNewlines: format.maxPreserveNewLines,
      preserveNewlines: format.preserveNewLines,
      wrapLineLength: format.wrapLineLength,
    );

    String result = _cssBeautify(value, cssOptions);
    if (inRule) {
      result = _trimLeft(result.substring(2));
    }
    if (initialIndentLevel > 0) {
      final String indent = options.insertSpaces
          ? ' ' * (tabSize * initialIndentLevel)
          : '\t' * initialIndentLevel;
      result = result.split('\n').join('\n$indent');
      if (range.startColumn == 1) {
        result = '$indent$result'; // keep the indent
      }
    }
    return <CssTextEdit>[CssTextEdit(range: range, newText: result)];
  }

  static String _trimLeft(String str) => str.replaceFirst(RegExp(r'^\s+'), '');

  static bool _isInRule(String str, int offset) {
    int i = offset;
    while (i >= 0 && i < str.length) {
      final String ch = str[i];
      if (ch == '{') return true;
      if (ch == '}') return false;
      i--;
    }
    return false;
  }

  static bool _isEol(String text, int offset) {
    if (offset < 0 || offset >= text.length) return false;
    final String ch = text[offset];
    return ch == '\r' || ch == '\n';
  }

  static bool _isWhitespace(String text, int offset) {
    if (offset < 0 || offset >= text.length) return false;
    final String ch = text[offset];
    return ch == ' ' || ch == '\t';
  }

  static int _computeIndentLevel(
    String content,
    int offset,
    CssFormattingOptions options,
  ) {
    int i = offset;
    int nChars = 0;
    final int tabSize = options.tabSize == 0 ? 4 : options.tabSize;
    while (i < content.length) {
      final String ch = content[i];
      if (ch == ' ') {
        nChars++;
      } else if (ch == '\t') {
        nChars += tabSize;
      } else {
        break;
      }
      i++;
    }
    return nChars ~/ tabSize;
  }
}

// ---------------------------------------------------------------------------
// Port of `beautify/beautify-css.js` (js-beautify 1.15.1 CSS beautifier).
// ---------------------------------------------------------------------------

class _BeautifyOptions {
  _BeautifyOptions({
    required this.indentSize,
    required this.indentChar,
    required this.endWithNewline,
    required this.selectorSeparatorNewline,
    required this.newlineBetweenRules,
    required this.spaceAroundSelectorSeparator,
    required this.braceStyle,
    required this.indentEmptyLines,
    this.maxPreserveNewlines,
    required this.preserveNewlines,
    this.wrapLineLength,
  }) {
    // Upstream js-beautify default: `max_preserve_newlines` 32786; when
    // `preserve_newlines` is false it becomes 0.
    maxPreserveNewlines ??= 32786;
    if (!preserveNewlines) {
      maxPreserveNewlines = 0;
    }
  }

  final int indentSize;
  final String indentChar;
  final bool endWithNewline;
  final bool selectorSeparatorNewline;
  final bool newlineBetweenRules;
  final bool spaceAroundSelectorSeparator;
  final CssBraceStyle braceStyle;
  final bool indentEmptyLines;
  int? maxPreserveNewlines;
  final bool preserveNewlines;
  final int? wrapLineLength;
}

class _InputScanner {
  _InputScanner(this.input)
    : _length = input.length,
      _position = 0;

  final String input;
  final int _length;
  int _position;

  bool hasNext() => _position < _length;

  String? next() {
    if (!hasNext()) return null;
    final String val = input[_position];
    _position += 1;
    return val;
  }

  String? peek([int index = 0]) {
    final int i = index + _position;
    if (i >= 0 && i < _length) return input[i];
    return null;
  }

  void back() {
    if (_position > 0) _position -= 1;
  }

  /// Reads a run of characters matching [pattern] (JS `input.read(starting)`).
  String read(RegExp pattern) {
    final RegExpMatch? match = _leadingMatch(pattern);
    if (match != null) {
      _position += match.group(0)!.length;
      return match.group(0)!;
    }
    return '';
  }

  String readUntil(RegExp pattern, {bool untilAfter = false}) {
    final RegExpMatch? match = pattern.firstMatch(input.substring(_position));
    int matchIndex;
    if (match != null) {
      matchIndex = _position + match.start;
      if (untilAfter) matchIndex += match.group(0)!.length;
    } else {
      matchIndex = _length;
    }
    final String val = input.substring(_position, matchIndex);
    _position = matchIndex;
    return val;
  }

  String readUntilAfter(RegExp pattern) => readUntil(pattern, untilAfter: true);

  String peekUntilAfter(RegExp pattern) {
    final int start = _position;
    final String val = readUntilAfter(pattern);
    _position = start;
    return val;
  }

  bool lookBack(String testVal) {
    final int start = _position - 1;
    final String lower = testVal.toLowerCase();
    return start >= lower.length &&
        input.substring(start - lower.length, start).toLowerCase() == lower;
  }

  RegExpMatch? _leadingMatch(RegExp pattern) {
    final RegExpMatch? match = pattern.firstMatch(input.substring(_position));
    if (match != null && match.start == 0) return match;
    return null;
  }
}

class _OutputLine {
  _OutputLine(this._parent);

  final _Output _parent;
  int _characterCount = 0;
  int _indentCount = -1;
  int _alignmentCount = 0;
  int _wrapPointIndex = 0;
  int _wrapPointCharacterCount = 0;
  int _wrapPointIndentCount = -1;
  int _wrapPointAlignmentCount = 0;

  final List<String> _items = <String>[];

  _OutputLine cloneEmpty() {
    final _OutputLine line = _OutputLine(_parent);
    line.setIndent(_indentCount, _alignmentCount);
    return line;
  }

  String? item(int index) {
    if (index < 0) {
      return _items.isEmpty ? null : _items[_items.length + index];
    }
    return index < _items.length ? _items[index] : null;
  }

  void setIndent(int indent, int alignment) {
    if (isEmpty()) {
      _indentCount = indent;
      _alignmentCount = alignment;
      _characterCount = _parent.getIndentSize(_indentCount, _alignmentCount);
    }
  }

  void _setWrapPoint() {
    if ((_parent.wrapLineLength ?? 0) != 0) {
      _wrapPointIndex = _items.length;
      _wrapPointCharacterCount = _characterCount;
      _wrapPointIndentCount = _parent.nextLine._indentCount;
      _wrapPointAlignmentCount = _parent.nextLine._alignmentCount;
    }
  }

  bool _shouldWrap() {
    return _wrapPointIndex != 0 &&
        _characterCount > (_parent.wrapLineLength ?? 0) &&
        _wrapPointCharacterCount > _parent.nextLine._characterCount;
  }

  bool _allowWrap() {
    if (_shouldWrap()) {
      _parent.addNewLine();
      final _OutputLine next = _parent.currentLine;
      next.setIndent(_wrapPointIndentCount, _wrapPointAlignmentCount);
      final List<String> moved = _items.sublist(_wrapPointIndex);
      _items.removeRange(_wrapPointIndex, _items.length);
      next._items
        ..clear()
        ..addAll(moved);
      next._characterCount += _characterCount - _wrapPointCharacterCount;
      _characterCount = _wrapPointCharacterCount;
      if (next._items.isNotEmpty && next._items.first == ' ') {
        next._items.removeAt(0);
        next._characterCount -= 1;
      }
      return true;
    }
    return false;
  }

  bool isEmpty() => _items.isEmpty;

  String? last() => isEmpty() ? null : _items.last;

  void push(String item) {
    _items.add(item);
    final int lastNewlineIndex = item.lastIndexOf('\n');
    if (lastNewlineIndex != -1) {
      _characterCount = item.length - lastNewlineIndex;
    } else {
      _characterCount += item.length;
    }
  }

  String? pop() {
    if (isEmpty()) return null;
    final String item = _items.removeLast();
    _characterCount -= item.length;
    return item;
  }

  void removeIndent() {
    if (_indentCount > 0) {
      _indentCount -= 1;
      _characterCount -= _parent.indentSize;
    }
  }

  void removeWrapIndent() {
    if (_wrapPointIndentCount > 0) {
      _wrapPointIndentCount -= 1;
    }
  }

  void trim() {
    while (last() == ' ') {
      _items.removeLast();
      _characterCount -= 1;
    }
  }

  @override
  String toString() {
    if (isEmpty()) {
      if (_parent.indentEmptyLines) {
        return _parent.getIndentString(_indentCount);
      }
      return '';
    }
    return _parent.getIndentString(_indentCount, _alignmentCount) +
        _items.join();
  }
}

class _IndentStringCache {
  _IndentStringCache(_BeautifyOptions options, String baseIndentString)
    : _indentSize = options.indentSize,
      _indentString = options.indentChar,
      _baseString = baseIndentString,
      _baseStringLength = baseIndentString.length {
    if (options.indentChar != '\t') {
      _indentString = options.indentChar * options.indentSize;
    }
  }

  final int _indentSize;
  String _indentString;
  final String _baseString;
  final int _baseStringLength;
  final List<String> _cache = <String>[''];

  int getIndentSize(int indent, [int column = 0]) {
    int result = _baseStringLength;
    if (indent < 0) result = 0;
    result += indent * _indentSize;
    result += column;
    return result;
  }

  String getIndentString(int indentLevel, [int column = 0]) {
    String result = _baseString;
    int level = indentLevel;
    if (level < 0) {
      level = 0;
      result = '';
    }
    final int col = column + level * _indentSize;
    _ensureCache(col);
    result += _cache[col];
    return result;
  }

  void _ensureCache(int column) {
    while (column >= _cache.length) {
      _addColumn();
    }
  }

  void _addColumn() {
    final int column = _cache.length;
    int indent = 0;
    String result = '';
    if (_indentSize != 0 && column >= _indentSize) {
      indent = column ~/ _indentSize;
      final int rem = column - indent * _indentSize;
      result = _indentString * indent;
      if (rem != 0) result += ' ' * rem;
    } else if (column != 0) {
      result = ' ' * column;
    }
    _cache.add(result);
  }
}

class _Output {
  _Output(this.options, String baseIndentString)
    : indentSize = options.indentSize,
      wrapLineLength = options.wrapLineLength,
      indentEmptyLines = options.indentEmptyLines,
      _indentCache = _IndentStringCache(options, baseIndentString) {
    nextLine = _OutputLine(this);
    _addOutputLine();
  }

  final _BeautifyOptions options;
  final _IndentStringCache _indentCache;
  final int indentSize;
  final int? wrapLineLength;
  final bool indentEmptyLines;
  final List<_OutputLine> _lines = <_OutputLine>[];
  _OutputLine? previousLine;
  late _OutputLine currentLine;
  late _OutputLine nextLine;
  bool spaceBeforeToken = false;
  bool nonBreakingSpace = false;
  bool previousTokenWrapped = false;

  String getIndentString(int indent, [int column = 0]) =>
      _indentCache.getIndentString(indent, column);

  int getIndentSize(int indent, [int column = 0]) =>
      _indentCache.getIndentSize(indent, column);

  void _addOutputLine() {
    previousLine = currentLineOrNull;
    currentLine = nextLine.cloneEmpty();
    _lines.add(currentLine);
  }

  _OutputLine? get currentLineOrNull => _lines.isEmpty ? null : _lines.last;

  bool isEmpty() {
    final _OutputLine? current = currentLineOrNull;
    return previousLine == null && current != null && current.isEmpty();
  }

  void addNewLine([bool forceNewline = false]) {
    if (isEmpty() || (!forceNewline && justAddedNewline())) return;
    _addOutputLine();
  }

  String getCode(String eol) {
    trim(true);
    final String? lastItem = currentLine.pop();
    if (lastItem != null) {
      currentLine.push(lastItem.replaceFirst(RegExp(r'\n+$'), ''));
    }
    if (options.endWithNewline) {
      _addOutputLine();
    }
    String sweetCode = _lines.map((_OutputLine l) => l.toString()).join('\n');
    if (eol != '\n') {
      sweetCode = sweetCode.replaceAll('\n', eol);
    }
    return sweetCode;
  }

  void setWrapPoint() {
    currentLine._setWrapPoint();
  }

  void setIndent([int indent = 0, int alignment = 0]) {
    nextLine.setIndent(indent, alignment);
    if (_lines.length > 1) {
      currentLine.setIndent(indent, alignment);
    } else {
      currentLine.setIndent(0, 0);
    }
  }

  void addToken(String printableToken) {
    _addSpaceBeforeToken();
    currentLine.push(printableToken);
    spaceBeforeToken = false;
    nonBreakingSpace = false;
    previousTokenWrapped = currentLine._allowWrap();
  }

  void _addSpaceBeforeToken() {
    if (spaceBeforeToken && !justAddedNewline()) {
      if (!nonBreakingSpace) {
        setWrapPoint();
      }
      currentLine.push(' ');
    }
  }

  void trim([bool eatNewlines = false]) {
    currentLine.trim();
    while (eatNewlines &&
        _lines.length > 1 &&
        currentLine.isEmpty()) {
      _lines.removeLast();
      currentLine = _lines.last;
      currentLine.trim();
    }
    previousLine = _lines.length > 1 ? _lines[_lines.length - 2] : null;
  }

  bool justAddedNewline() => currentLine.isEmpty();

  bool justAddedBlankline() =>
      isEmpty() ||
      (currentLine.isEmpty() &&
          previousLine != null &&
          previousLine!.isEmpty());

  void ensureEmptyLineAbove(String startsWith, String endsWith) {
    int index = _lines.length - 2;
    while (index >= 0) {
      final _OutputLine potentialEmptyLine = _lines[index];
      if (potentialEmptyLine.isEmpty()) {
        break;
      } else if (potentialEmptyLine.item(0)?.startsWith(startsWith) != true &&
          potentialEmptyLine.item(-1) != endsWith) {
        _lines.insert(index + 1, _OutputLine(this));
        previousLine = _lines[_lines.length - 2];
        break;
      }
      index--;
    }
  }
}

class _CssBeautifier {
  _CssBeautifier(this.sourceText, this.options);

  final String sourceText;
  final _BeautifyOptions options;

  late _Output _output;
  late _InputScanner _input;
  int _indentLevel = 0;
  int _nestedLevel = 0;
  String? _ch;

  static const Set<String> _nestedAtRule = <String>{
    'page',
    'font-face',
    'keyframes',
    'media',
    'supports',
    'document',
  };

  static const Set<String> _conditionalGroupRule = <String>{
    'media',
    'supports',
    'document',
  };

  static const List<String> _nonSemicolonNewlineProperty = <String>[
    'grid-template-areas',
    'grid-template',
  ];

  static final RegExp _whitespaceChar = RegExp(r'\s');
  static final RegExp _whitespacePattern = RegExp(r'(?:\s|\n)+');
  static final RegExp _blockCommentPattern = RegExp(
    r'/\*(?:[\s\S]*?)((?:\*/)|$)',
  );
  static final RegExp _commentPattern = RegExp(r'//(?:[^\n\r\u2028\u2029]*)');
  static final RegExp _variableEndPattern =
      RegExp(r"""[: ,;{}()[\]\/='"]""");

  String _eatString(String endChars) {
    String result = '';
    _ch = _input.next();
    while (_ch != null) {
      result += _ch!;
      if (_ch == r'\') {
        result += _input.next() ?? '';
      } else if (endChars.contains(_ch!) || _ch == '\n') {
        break;
      }
      _ch = _input.next();
    }
    return result;
  }

  void _eatWhitespace([bool allowAtLeastOneNewLine = false]) {
    int newlineCount = 0;
    final int? maxPreserve = options.maxPreserveNewlines;
    while (_input.peek() != null &&
        _whitespaceChar.hasMatch(_input.peek()!)) {
      _ch = _input.next();
      if (allowAtLeastOneNewLine && _ch == '\n') {
        if (newlineCount == 0 ||
            (maxPreserve != null && newlineCount < maxPreserve)) {
          newlineCount++;
          _output.addNewLine(true);
        }
      }
    }
  }

  bool _foundNestedPseudoClass() {
    int openParen = 0;
    int i = 1;
    String? ch = _input.peek(i);
    while (ch != null) {
      if (ch == '{') {
        return true;
      } else if (ch == '(') {
        openParen += 1;
      } else if (ch == ')') {
        if (openParen == 0) return false;
        openParen -= 1;
      } else if (ch == ';' || ch == '}') {
        return false;
      }
      i++;
      ch = _input.peek(i);
    }
    return false;
  }

  void _printString(String outputString) {
    _output.setIndent(_indentLevel);
    _output.nonBreakingSpace = true;
    _output.addToken(outputString);
  }

  void _preserveSingleSpace(bool isAfterSpace) {
    if (isAfterSpace) {
      _output.spaceBeforeToken = true;
    }
  }

  void _indent() => _indentLevel++;

  void _outdent() {
    if (_indentLevel > 0) _indentLevel--;
  }

  String beautify() {
    String sourceText = this.sourceText;
    // Normalize line breaks to `\n`.
    sourceText = sourceText.replaceAll(RegExp(r'\r\n|\r'), '\n');
    final RegExpMatch? baseIndentMatch = RegExp(r'^[\t ]*').firstMatch(sourceText);
    final String baseIndentString = baseIndentMatch?.group(0) ?? '';

    _output = _Output(options, baseIndentString);
    _input = _InputScanner(sourceText);
    _indentLevel = 0;
    _nestedLevel = 0;

    String? ch;
    int parenLevel = 0;
    bool insideRule = false;
    bool insidePropertyValue = false;
    bool enteringConditionalGroup = false;
    bool insideNonNestedAtRule = false;
    bool insideScssMap = false;
    String? topCharacter = ch;
    bool insideNonSemiColonValues = false;
    String? previousCh;

    while (true) {
      final String whitespace = _input.read(_whitespacePattern);
      final bool isAfterSpace = whitespace.isNotEmpty;
      previousCh = topCharacter;
      _ch = _input.next();
      if (_ch == r'\' && _input.hasNext()) {
        _ch = '$_ch${_input.next()}';
      }
      topCharacter = _ch;

      if (_ch == null) {
        break;
      } else if (_ch == '/' && _input.peek() == '*') {
        // /* css comment */
        _output.addNewLine();
        _input.back();
        final String comment = _input.read(_blockCommentPattern);
        _printString(comment);
        _eatWhitespace(true);
        _output.addNewLine();
      } else if (_ch == '/' && _input.peek() == '/') {
        // // single line comment
        _output.spaceBeforeToken = true;
        _input.back();
        _printString(_input.read(_commentPattern));
        _eatWhitespace(true);
      } else if (_ch == r'$') {
        _preserveSingleSpace(isAfterSpace);
        _printString(_ch!);
        String variable = _input.peekUntilAfter(_variableEndPattern);
        if (RegExp(r'[ :]$').hasMatch(variable)) {
          variable = _eatString(': ').replaceFirst(RegExp(r'\s+$'), '');
          _printString(variable);
          _output.spaceBeforeToken = true;
        }
        if (parenLevel == 0 && variable.contains(':')) {
          insidePropertyValue = true;
          _indent();
        }
      } else if (_ch == '@') {
        _preserveSingleSpace(isAfterSpace);
        if (_input.peek() == '{') {
          _printString(_ch! + _eatString('}'));
        } else {
          _printString(_ch!);
          String variableOrRule = _input.peekUntilAfter(_variableEndPattern);
          if (RegExp(r'[ :]$').hasMatch(variableOrRule)) {
            variableOrRule =
                _eatString(': ').replaceFirst(RegExp(r'\s+$'), '');
            _printString(variableOrRule);
            _output.spaceBeforeToken = true;
          }
          if (parenLevel == 0 && variableOrRule.contains(':')) {
            insidePropertyValue = true;
            _indent();
          } else if (_nestedAtRule.contains(variableOrRule)) {
            _nestedLevel += 1;
            if (_conditionalGroupRule.contains(variableOrRule)) {
              enteringConditionalGroup = true;
            }
          } else if (parenLevel == 0 && !insidePropertyValue) {
            insideNonNestedAtRule = true;
          }
        }
      } else if (_ch == '#' && _input.peek() == '{') {
        _preserveSingleSpace(isAfterSpace);
        _printString(_ch! + _eatString('}'));
      } else if (_ch == '{') {
        if (insidePropertyValue) {
          insidePropertyValue = false;
          _outdent();
        }
        insideNonNestedAtRule = false;
        if (enteringConditionalGroup) {
          enteringConditionalGroup = false;
          insideRule = _indentLevel >= _nestedLevel;
        } else {
          insideRule = _indentLevel >= _nestedLevel - 1;
        }
        if (options.newlineBetweenRules && insideRule) {
          if (_output.previousLine != null &&
              _output.previousLine!.item(-1) != '{') {
            _output.ensureEmptyLineAbove('/', ',');
          }
        }
        _output.spaceBeforeToken = true;
        if (options.braceStyle == CssBraceStyle.expand) {
          _output.addNewLine();
          _printString(_ch!);
          _indent();
          _output.setIndent(_indentLevel);
        } else {
          if (previousCh == '(') {
            _output.spaceBeforeToken = false;
          } else if (previousCh != ',') {
            _indent();
          }
          _printString(_ch!);
        }
        _eatWhitespace(true);
        _output.addNewLine();
      } else if (_ch == '}') {
        _outdent();
        _output.addNewLine();
        if (previousCh == '{') {
          _output.trim(true);
        }
        if (insidePropertyValue) {
          _outdent();
          insidePropertyValue = false;
        }
        _printString(_ch!);
        insideRule = false;
        if (_nestedLevel > 0) _nestedLevel--;
        _eatWhitespace(true);
        _output.addNewLine();
        if (options.newlineBetweenRules &&
            !_output.justAddedBlankline()) {
          if (_input.peek() != '}') {
            _output.addNewLine(true);
          }
        }
        if (_input.peek() == ')') {
          _output.trim(true);
          if (options.braceStyle == CssBraceStyle.expand) {
            _output.addNewLine(true);
          }
        }
      } else if (_ch == ':') {
        for (final String prop in _nonSemicolonNewlineProperty) {
          if (_input.lookBack(prop)) {
            insideNonSemiColonValues = true;
            break;
          }
        }
        if ((insideRule || enteringConditionalGroup) &&
            !(_input.lookBack('&') || _foundNestedPseudoClass()) &&
            !_input.lookBack('(') &&
            !insideNonNestedAtRule &&
            parenLevel == 0) {
          _printString(':');
          if (!insidePropertyValue) {
            insidePropertyValue = true;
            _output.spaceBeforeToken = true;
            _eatWhitespace(true);
            _indent();
          }
        } else {
          if (_input.lookBack(' ')) {
            _output.spaceBeforeToken = true;
          }
          if (_input.peek() == ':') {
            _ch = _input.next();
            _printString('::');
          } else {
            _printString(':');
          }
        }
      } else if (_ch == '"' || _ch == "'") {
        final bool preserveQuoteSpace = previousCh == '"' || previousCh == "'";
        _preserveSingleSpace(preserveQuoteSpace || isAfterSpace);
        _printString(_ch! + _eatString(_ch!));
        _eatWhitespace(true);
      } else if (_ch == ';') {
        insideNonSemiColonValues = false;
        if (parenLevel == 0) {
          if (insidePropertyValue) {
            _outdent();
            insidePropertyValue = false;
          }
          insideNonNestedAtRule = false;
          _printString(_ch!);
          _eatWhitespace(true);
          if (_input.peek() != '/') {
            _output.addNewLine();
          }
        } else {
          _printString(_ch!);
          _eatWhitespace(true);
          _output.spaceBeforeToken = true;
        }
      } else if (_ch == '(') {
        if (_input.lookBack('url')) {
          _printString(_ch!);
          _eatWhitespace();
          parenLevel++;
          _indent();
          _ch = _input.next();
          if (_ch == ')' || _ch == '"' || _ch == "'") {
            _input.back();
          } else if (_ch != null) {
            _printString(_ch! + _eatString(')'));
            if (parenLevel > 0) {
              parenLevel--;
              _outdent();
            }
          }
        } else {
          bool spaceNeeded = false;
          if (_input.lookBack('with')) {
            spaceNeeded = true;
          }
          _preserveSingleSpace(isAfterSpace || spaceNeeded);
          _printString(_ch!);
          if (insidePropertyValue &&
              previousCh == r'$' &&
              options.selectorSeparatorNewline) {
            _output.addNewLine();
            insideScssMap = true;
          } else {
            _eatWhitespace();
            parenLevel++;
            _indent();
          }
        }
      } else if (_ch == ')') {
        if (parenLevel > 0) {
          parenLevel--;
          _outdent();
        }
        if (insideScssMap &&
            _input.peek() == ';' &&
            options.selectorSeparatorNewline) {
          insideScssMap = false;
          _outdent();
          _output.addNewLine();
        }
        _printString(_ch!);
      } else if (_ch == ',') {
        _printString(_ch!);
        _eatWhitespace(true);
        if (options.selectorSeparatorNewline &&
            (!insidePropertyValue || insideScssMap) &&
            parenLevel == 0 &&
            !insideNonNestedAtRule) {
          _output.addNewLine();
        } else {
          _output.spaceBeforeToken = true;
        }
      } else if ((_ch == '>' || _ch == '+' || _ch == '~') &&
          !insidePropertyValue &&
          parenLevel == 0) {
        if (options.spaceAroundSelectorSeparator) {
          _output.spaceBeforeToken = true;
          _printString(_ch!);
          _output.spaceBeforeToken = true;
        } else {
          _printString(_ch!);
          _eatWhitespace();
          if (_ch != null && _whitespaceChar.hasMatch(_ch!)) {
            _ch = '';
          }
        }
      } else if (_ch == ']') {
        _printString(_ch!);
      } else if (_ch == '[') {
        _preserveSingleSpace(isAfterSpace);
        _printString(_ch!);
      } else if (_ch == '=') {
        _eatWhitespace();
        _printString('=');
        if (_ch != null && _whitespaceChar.hasMatch(_ch!)) {
          _ch = '';
        }
      } else if (_ch == '!' && !_input.lookBack(r'\')) {
        _output.spaceBeforeToken = true;
        _printString(_ch!);
      } else {
        final bool preserveAfterSpace = previousCh == '"' || previousCh == "'";
        _preserveSingleSpace(preserveAfterSpace || isAfterSpace);
        _printString(_ch!);
        if (!_output.justAddedNewline() &&
            _input.peek() == '\n' &&
            insideNonSemiColonValues) {
          _output.addNewLine();
        }
      }
    }

    return _output.getCode('\n');
  }
}

String _cssBeautify(String sourceText, _BeautifyOptions options) {
  return _CssBeautifier(sourceText, options).beautify();
}
