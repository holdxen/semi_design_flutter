// Clipboard seam for the editor controller.
//
// The controller is pure Dart, so it cannot call Flutter's Clipboard directly.
// Hosts inject an implementation; `SemiCodeEditor` uses the default Flutter
// adapter, while tests use a synchronous in-memory fake.
//
// The HTML half of this file ports the `text/html` flavour of
// `editor.action.clipboardCopyWithSyntaxHighlightingAction`:
//
//   * `ExecCommandCopyWithSyntaxHighlightingAction` /
//     `CopyOptions.forceCopyWithSyntaxHighlighting` —
//     `contrib/clipboard/browser/clipboard.ts` (VS Code `bfbf12b35b9`);
//   * `getDataToCopy` / `getRichTextToCopy` / `_getHTMLToCopy` —
//     `common/viewModel/viewModelImpl.ts` + `browser/controller/editContext/
//     clipboardUtils.ts`;
//   * `tokenizeLineToHTML` — `common/languages/textToHtmlTokenizer.ts`;
//   * `TokenMetadata.getInlineStyleFromMetadata` —
//     `common/encodedTokenAttributes.ts`.
//
// Upstream reads the colours from the global `TokenizationRegistry.getColorMap()`
// and the text runs from `ITextModel.tokenization`; the Dart controller owns
// neither a theme nor a TextMate highlighter, so the hosting view installs a
// [MonacoRichTextCopyStyle] that carries both (the colour table's
// `DefaultForeground`/`DefaultBackground` plus per-line styled token runs).
import 'dart:async';

import '../language/tokenization/tokenization_types.dart';

/// Upstream `PLAINTEXT_LANGUAGE_ID`: `getRichTextToCopy` returns null for it,
/// so a plain-text model is always copied as text only.
const String monacoPlainTextLanguageId = 'plaintext';

/// Upstream `ColorId.DefaultForeground` / `ColorId.DefaultBackground` colours
/// and `EDITOR_FONT_DEFAULTS`, used when a caller does not pass a theme value.
const int monacoClipboardDefaultForeground = 0xFF000000;
const int monacoClipboardDefaultBackground = 0xFFFFFFFF;

/// Upstream `EDITOR_FONT_DEFAULTS.fontFamily` (the platform default is chosen
/// by the host; this is the fallback the HTML wrapper appends).
const String monacoDefaultEditorFontFamily =
    'Menlo, Monaco, \'Courier New\', monospace';

abstract interface class MonacoClipboard {
  Future<String?> readText();
  Future<void> writeText(String text);
}

/// Optional capability for hosts whose platform clipboard can also carry the
/// `text/html` flavour written by
/// `editor.action.clipboardCopyWithSyntaxHighlightingAction`.
///
/// Flutter's `Clipboard.setData` only writes plain text, so the default
/// [FlutterMonacoClipboard] adapter does not implement this; adapters with an
/// HTML-capable clipboard (web `ClipboardItem`, a platform channel, an
/// `NSGeneralPboard`/`text/html` bridge) opt in. When the injected clipboard
/// cannot take HTML, the command still copies the plain text and the generated
/// HTML stays available on the controller (`lastCopiedHtml`).
abstract interface class MonacoHtmlClipboard implements MonacoClipboard {
  /// Writes both flavours in one clipboard write, like upstream
  /// `ClipboardEventUtils.setTextData` (plain text + `text/html` +
  /// `vscode-editor-data`).
  Future<void> writeHtml(String text, String html);
}

/// A simple in-memory clipboard, useful in tests and headless hosts.
///
/// It implements both flavours so controller tests can observe the HTML the
/// copy-with-syntax-highlighting path produced.
class MemoryMonacoClipboard implements MonacoHtmlClipboard {
  MemoryMonacoClipboard([this._text]);

  String? _text;
  String? _html;

  /// The plain-text flavour last written (`text/plain`).
  String? get text => _text;

  /// The `text/html` flavour last written, or null after a plain-text write.
  String? get html => _html;

  @override
  Future<String?> readText() async => _text;

  @override
  Future<void> writeText(String text) async {
    _text = text;
    _html = null;
  }

  @override
  Future<void> writeHtml(String text, String html) async {
    _text = text;
    _html = html;
  }
}

// ---------------------------------------------------------------------------
// HTML generation (`getRichTextToCopy` / `_getHTMLToCopy` / `tokenizeLineToHTML`)
// ---------------------------------------------------------------------------

/// One token run of a line, shaped like upstream's inflated `IViewLineTokens`
/// entries: the exclusive end offset plus the already-resolved inline style.
class MonacoClipboardToken {
  const MonacoClipboardToken({
    required this.endOffset,
    required this.foreground,
    this.fontStyle = 0,
  });

  /// Exclusive UTF-16 end offset of the token within the line.
  final int endOffset;

  /// Premultiplied ARGB foreground colour (upstream's `colorMap[foreground]`).
  final int foreground;

  /// `FontStyle` bitmask: 1 italic, 2 bold, 4 underline, 8 strikethrough.
  final int fontStyle;
}

/// Upstream `Color.Format.CSS.formatHex`: `#rrggbb` (lowercase, alpha dropped).
String monacoClipboardColorHex(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// Upstream `TokenMetadata.getInlineStyleFromMetadata`
/// (`encodedTokenAttributes.ts:146`).
///
/// Keeps upstream's exact spacing: `color: #rrggbb;` then `font-style: italic;`
/// and `font-weight: bold;`, and finally `text-decoration:<values>;` where every
/// value carries its own leading space.
String monacoClipboardTokenInlineStyle({
  required int foreground,
  int fontStyle = 0,
}) {
  final StringBuffer result = StringBuffer(
    'color: ${monacoClipboardColorHex(foreground)};',
  );
  if (fontStyle & 1 != 0) result.write('font-style: italic;');
  if (fontStyle & 2 != 0) result.write('font-weight: bold;');
  String textDecoration = '';
  if (fontStyle & 4 != 0) textDecoration += ' underline';
  if (fontStyle & 8 != 0) textDecoration += ' line-through';
  if (textDecoration.isNotEmpty) {
    result.write('text-decoration:$textDecoration;');
  }
  return result.toString();
}

/// 1:1 port of `strings.isFullWidthCharacter` (`base/common/strings.ts:717`).
bool monacoClipboardIsFullWidthCharacter(int charCode) =>
    (charCode >= 0x2E80 && charCode <= 0xD7AF) ||
    (charCode >= 0xF900 && charCode <= 0xFAFF) ||
    (charCode >= 0xFF01 && charCode <= 0xFF5E) ||
    (charCode >= 0xFFE0 && charCode <= 0xFFE6);

/// 1:1 port of `tokenizeLineToHTML`
/// (`common/languages/textToHtmlTokenizer.ts:33`).
///
/// Produces `<div>` + one `<span style="...">` per token + `</div>`. Escaping,
/// the tab → spaces expansion with `tabSize`, the `&#160;` non-breaking-space
/// handling (upstream passes `platform.isWindows` as [useNbsp]) and the
/// `[startOffset, endOffset)` clipping all follow upstream exactly.
String monacoClipboardTokenizeLineToHtml({
  required String text,
  required List<MonacoClipboardToken> tokens,
  int startOffset = 0,
  required int endOffset,
  required int tabSize,
  bool useNbsp = false,
}) {
  final StringBuffer result = StringBuffer('<div>');
  int charIndex = 0;
  int width = 0;
  bool prevIsSpace = true;

  for (int tokenIndex = 0; tokenIndex < tokens.length; tokenIndex++) {
    final int tokenEndIndex = tokens[tokenIndex].endOffset;
    final StringBuffer partContent = StringBuffer();

    while (charIndex < tokenEndIndex && charIndex < endOffset) {
      final int charCode = text.codeUnitAt(charIndex);
      final bool isTab = charCode == 0x09;

      width += monacoClipboardIsFullWidthCharacter(charCode)
          ? 2
          : (isTab ? 0 : 1);

      if (charIndex < startOffset) {
        if (isTab) {
          final int remainder = width % tabSize;
          width += remainder == 0 ? tabSize : tabSize - remainder;
        }
        charIndex++;
        continue;
      }

      switch (charCode) {
        case 0x09: // Tab
          final int remainder = width % tabSize;
          final int insertSpacesCount = remainder == 0
              ? tabSize
              : tabSize - remainder;
          width += insertSpacesCount;
          int spacesRemaining = insertSpacesCount;
          while (spacesRemaining > 0) {
            if (useNbsp && prevIsSpace) {
              partContent.write('&#160;');
              prevIsSpace = false;
            } else {
              partContent.write(' ');
              prevIsSpace = true;
            }
            spacesRemaining--;
          }
          break;
        case 0x3C: // LessThan
          partContent.write('&lt;');
          prevIsSpace = false;
          break;
        case 0x3E: // GreaterThan
          partContent.write('&gt;');
          prevIsSpace = false;
          break;
        case 0x26: // Ampersand
          partContent.write('&amp;');
          prevIsSpace = false;
          break;
        case 0x00: // Null
          partContent.write('&#00;');
          prevIsSpace = false;
          break;
        case 0xFEFF: // UTF8_BOM
        case 0x2028: // LINE_SEPARATOR
        case 0x2029: // PARAGRAPH_SEPARATOR
        case 0x0085: // NEXT_LINE
          partContent.write('\uFFFD');
          prevIsSpace = false;
          break;
        case 0x0D: // CarriageReturn
          // Upstream writes `&#8203` (no trailing semicolon); the zero-width
          // space keeps a CR from introducing a line break.
          partContent.write('&#8203');
          prevIsSpace = false;
          break;
        case 0x20: // Space
          if (useNbsp && prevIsSpace) {
            partContent.write('&#160;');
            prevIsSpace = false;
          } else {
            partContent.write(' ');
            prevIsSpace = true;
          }
          break;
        default:
          partContent.writeCharCode(charCode);
          prevIsSpace = false;
      }
      charIndex++;
    }

    if (tokenEndIndex <= startOffset) continue;

    result.write('<span style="');
    result.write(
      monacoClipboardTokenInlineStyle(
        foreground: tokens[tokenIndex].foreground,
        fontStyle: tokens[tokenIndex].fontStyle,
      ),
    );
    result.write('">');
    result.write(partContent);
    result.write('</span>');

    if (tokenEndIndex > endOffset ||
        charIndex >= endOffset ||
        startOffset >= endOffset) {
      break;
    }
  }

  result.write('</div>');
  return result.toString();
}

/// Upstream `getRichTextToCopy`'s `fontFamily` computation
/// (`viewModelImpl.ts:1058`): a configured family with CSS-hostile characters
/// falls back to [defaultFontFamily]; otherwise the family is normalised and
/// always followed by the default stack.
String monacoClipboardFontFamily({
  String? configured,
  String defaultFontFamily = monacoDefaultEditorFontFamily,
}) {
  if (configured == null || configured.isEmpty) return defaultFontFamily;
  final bool hasBadChars = RegExp(r'[:;\\/<>]').hasMatch(configured);
  final bool useDefaultFontFamily =
      hasBadChars || configured == defaultFontFamily;
  if (useDefaultFontFamily) return defaultFontFamily;

  String fontFamily = configured.replaceAll('"', "'");
  final bool hasQuotesOrIsList = RegExp(r"[,']").hasMatch(fontFamily);
  if (!hasQuotesOrIsList) {
    final bool needsQuotes = RegExp(r'[+ ]').hasMatch(fontFamily);
    if (needsQuotes) fontFamily = "'$fontFamily'";
  }
  return '$fontFamily, $defaultFontFamily';
}

/// Formats a CSS pixel value the way upstream's template literals do
/// (`${fontSize}px`): integral values print without a `.0`.
String _cssPixels(num value) {
  if (value is int) return value.toString();
  if (value == value.roundToDouble()) return value.round().toString();
  return value.toString();
}

/// Port of `_getHTMLToCopy` + the wrapper of `getRichTextToCopy`
/// (`viewModelImpl.ts:1058` / `:1100`).
///
/// Builds the single `<div style="color: ...">` upstream puts on the clipboard,
/// containing one `<div>` per line (`<br>` for an empty line). Columns are
/// 1-based like Monaco positions; the end column is exclusive.
String monacoClipboardRichTextToHtml({
  required int startLineNumber,
  required int startColumn,
  required int endLineNumber,
  required int endColumn,
  required String Function(int lineNumber) lineContent,
  required List<MonacoClipboardToken> Function(int lineNumber, String lineText)
  tokensForLine,
  int defaultForeground = monacoClipboardDefaultForeground,
  int defaultBackground = monacoClipboardDefaultBackground,
  String? fontFamily,
  String defaultFontFamily = monacoDefaultEditorFontFamily,
  String fontWeight = 'normal',
  num fontSize = 12,
  num lineHeight = 18,
  int tabSize = 4,
  bool useNbsp = false,
}) {
  final StringBuffer body = StringBuffer();
  for (
    int lineNumber = startLineNumber;
    lineNumber <= endLineNumber;
    lineNumber++
  ) {
    final String lineText = lineContent(lineNumber);
    final int startOffset = lineNumber == startLineNumber ? startColumn - 1 : 0;
    final int lineEndOffset = lineNumber == endLineNumber
        ? endColumn - 1
        : lineText.length;
    if (lineText.isEmpty) {
      body.write('<br>');
      continue;
    }
    body.write(
      monacoClipboardTokenizeLineToHtml(
        text: lineText,
        tokens: tokensForLine(lineNumber, lineText),
        startOffset: startOffset < 0 ? 0 : startOffset,
        endOffset: lineEndOffset,
        tabSize: tabSize,
        useNbsp: useNbsp,
      ),
    );
  }
  final String family = monacoClipboardFontFamily(
    configured: fontFamily,
    defaultFontFamily: defaultFontFamily,
  );
  return '<div style="'
      'color: ${monacoClipboardColorHex(defaultForeground)};'
      'background-color: ${monacoClipboardColorHex(defaultBackground)};'
      'font-family: $family;'
      'font-weight: $fontWeight;'
      'font-size: ${_cssPixels(fontSize)}px;'
      'line-height: ${_cssPixels(lineHeight)}px;'
      'white-space: pre;'
      '">$body</div>';
}

/// Theme/font/colour context for
/// `editor.action.clipboardCopyWithSyntaxHighlightingAction`.
///
/// Upstream `getRichTextToCopy` consumes three things the pure-Dart controller
/// does not own: `ITextModel.tokenization` line tokens, the theme's token colour
/// map (`TokenizationRegistry.getColorMap()`) and `EditorOption.fontInfo`.
/// A mounted view installs this object so the controller can build the HTML:
///
///   * [defaultForeground] / [defaultBackground] are the colours upstream reads
///     from `colorMap[ColorId.DefaultForeground]` / `DefaultBackground`;
///   * [tokensForLine] is the `IViewLineTokens.inflate()` equivalent (one styled
///     run per token, resolved by the view's TextMate highlighter);
///   * [fontFamily] / [fontWeight] / [fontSize] / [lineHeight] are the computed
///     `FontInfo` values rendered into the wrapping `<div style>`.
///
/// A headless controller has no theme: leaving [MonacoEditorController.
/// richTextCopyStyle] null degrades the command to a plain-text copy, exactly
/// like upstream's `getRichTextToCopy` returning null when it has no colour map.
class MonacoRichTextCopyStyle {
  const MonacoRichTextCopyStyle({
    required this.defaultForeground,
    required this.defaultBackground,
    required this.fontSize,
    required this.lineHeight,
    this.fontFamily,
    this.fontWeight = 'normal',
    this.tokensForLine,
    this.tabSize = 4,
    this.useNbsp = false,
    this.defaultFontFamily = monacoDefaultEditorFontFamily,
  });

  final int defaultForeground;
  final int defaultBackground;
  final String? fontFamily;
  final String fontWeight;
  final num fontSize;
  final num lineHeight;

  /// Upstream `EDITOR_FONT_DEFAULTS.fontFamily`; the wrapper always appends it
  /// to the copied family. Hosts pass their platform default stack.
  final String defaultFontFamily;

  /// Per-line styled token runs. Null means the controller falls back to its
  /// attached [MonacoEditorController.tokenizationRegistry]: every token run
  /// then uses [defaultForeground] with `FontStyle.None`, the most the
  /// theme-agnostic controller can resolve.
  final List<MonacoClipboardToken> Function(int lineNumber, String lineText)?
  tokensForLine;

  /// `editor.tabSize` used for tab expansion.
  final int tabSize;

  /// Upstream passes `platform.isWindows` to `tokenizeLineToHTML`.
  final bool useNbsp;
}

/// Builds the styled token runs for [lineText] from [tokens] when the style has
/// no [MonacoRichTextCopyStyle.tokensForLine] (see that field's docs).
List<MonacoClipboardToken> monacoClipboardTokenRunsFromTokenization({
  required List<TokenizedToken> tokens,
  required int foreground,
}) {
  return <MonacoClipboardToken>[
    for (final TokenizedToken token in tokens)
      MonacoClipboardToken(endOffset: token.endIndex, foreground: foreground),
  ];
}
