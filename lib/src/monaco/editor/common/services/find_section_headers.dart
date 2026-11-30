// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/services/findSectionHeaders.ts @bfbf12b
// Translated 1:1. Do not refactor.
// Platform adaptation: JS `match.indices.groups` (RegExp `d` flag) has no Dart
// equivalent. For capture-group positions we locate the captured text within
// the match via `indexOf` (documented at each use site); named groups
// themselves use Dart's `namedGroup` API.
// ---------------------------------------------------------------------------

import '../../../base/common/strings.dart' as strings;
import '../core/range.dart' show IRange, Range;
import '../languages/language_configuration.dart' show FoldingRules;
import '../model/text_model_search.dart' show isMultilineRegexSource;

/// 1:1: `interface ISectionHeaderFinderTarget`
abstract class ISectionHeaderFinderTarget {
  int getLineCount();
  String getLineContent(int lineNumber);
}

/// 1:1: `interface FindSectionHeaderOptions`
class FindSectionHeaderOptions {
  FindSectionHeaderOptions({
    this.foldingRules,
    required this.findRegionSectionHeaders,
    required this.findMarkSectionHeaders,
    required this.markSectionHeaderRegex,
    this.blockCommentStartToken,
    this.blockCommentEndToken,
  });

  final FoldingRules? foldingRules;
  final bool findRegionSectionHeaders;
  final bool findMarkSectionHeaders;
  final String markSectionHeaderRegex;
  final String? blockCommentStartToken;
  final String? blockCommentEndToken;
}

/// 1:1: `interface SectionHeader`
class SectionHeader {
  SectionHeader({
    required this.range,
    required this.text,
    required this.hasSeparatorLine,
    required this.shouldBeInComments,
  });

  final IRange range;
  final String text;
  final bool hasSeparatorLine;
  final bool shouldBeInComments;

  @override
  String toString() =>
      '(${(range as Range).startLineNumber},${(range as Range).startColumn}-'
      '${(range as Range).endLineNumber},${(range as Range).endColumn}) $text';
}

final RegExp _trimDashesRegex = RegExp(r'^-+|-+$');

const int CHUNK_SIZE = 100;
const int MAX_SECTION_LINES = 5;

/// 1:1: `findSectionHeaders(model, options)`
List<SectionHeader> findSectionHeaders(
    ISectionHeaderFinderTarget model, FindSectionHeaderOptions options) {
  List<SectionHeader> headers = <SectionHeader>[];
  if (options.findRegionSectionHeaders && options.foldingRules?.markers != null) {
    headers = headers + collectRegionHeaders(model, options);
  }
  if (options.findMarkSectionHeaders) {
    headers = headers + collectMarkHeaders(model, options);
  }
  return headers;
}

/// 1:1: `collectRegionHeaders`
List<SectionHeader> collectRegionHeaders(
    ISectionHeaderFinderTarget model, FindSectionHeaderOptions options) {
  final List<SectionHeader> regionHeaders = <SectionHeader>[];
  final int endLineNumber = model.getLineCount();
  final RegExp startMarker = options.foldingRules!.markers!.start;
  // 'd' for the indices of a `label` group, without 'g' or 'y' so that every
  // line is matched from its start. Darts RegExp has no `d` flag; we locate
  // the named group text with indexOf instead.
  final RegExp regex = RegExp(startMarker.pattern);
  for (int lineNumber = 1; lineNumber <= endLineNumber; lineNumber++) {
    final String lineContent = model.getLineContent(lineNumber);
    final RegExpMatch? match = regex.firstMatch(lineContent);
    if (match != null) {
      final String? labelText = _namedGroup(match, 'label');
      int labelStart, labelEnd;
      if (labelText != null) {
        // 1:1: `match.indices.groups['label']` → locate captured text in line.
        labelStart = lineContent.indexOf(labelText, match.start);
        if (labelStart < 0) labelStart = match.end;
        labelEnd = labelStart + labelText.length;
      } else {
        labelStart = match.end;
        labelEnd = lineContent.length;
      }
      final Range range = Range(
          lineNumber, labelStart + 1, lineNumber, labelEnd + 1);
      if (range.endColumn > range.startColumn) {
        final Map<String, dynamic> headerText =
            getHeaderText(lineContent.substring(labelStart, labelEnd));
        final SectionHeader sectionHeader = SectionHeader(
          range: range,
          text: headerText['text'] as String,
          hasSeparatorLine: headerText['hasSeparatorLine'] as bool,
          shouldBeInComments: false,
        );
        if (sectionHeader.text.isNotEmpty || sectionHeader.hasSeparatorLine) {
          regionHeaders.add(sectionHeader);
        }
      }
    }
  }
  return regionHeaders;
}

/// 1:1: `collectMarkHeaders`
List<SectionHeader> collectMarkHeaders(
    ISectionHeaderFinderTarget model, FindSectionHeaderOptions options) {
  final List<SectionHeader> markHeaders = <SectionHeader>[];
  final int endLineNumber = model.getLineCount();

  // Validate regex to prevent infinite loops
  if (options.markSectionHeaderRegex.isEmpty ||
      options.markSectionHeaderRegex.trim().isEmpty) {
    return markHeaders;
  }

  final bool multiline =
      isMultilineRegexSource(options.markSectionHeaderRegex);
  // 1:1: flags `gdm${multiline ? 's' : ''}`. Dart RegExp: global is implicit,
  // multiLine via flag, dotAll via flag; 'd' (indices) unsupported → handled
  // via indexOf below.
  final RegExp regex = RegExp(options.markSectionHeaderRegex,
      multiLine: true, dotAll: multiline);

  // Process text in overlapping chunks for better performance
  for (int startLine = 1;
      startLine <= endLineNumber;
      startLine += CHUNK_SIZE - MAX_SECTION_LINES) {
    final int endLine =
        _minI(startLine + CHUNK_SIZE - 1, endLineNumber);
    final List<String> lines = <String>[];
    for (int i = startLine; i <= endLine; i++) {
      lines.add(model.getLineContent(i));
    }
    final String text = lines.join('\n');

    for (final RegExpMatch match in regex.allMatches(text)) {
      // Calculate which line this match starts on by counting newlines before it
      final String precedingText = text.substring(0, match.start);
      final int lineOffset = '\n'.allMatches(precedingText).length;
      final int lineNumber = startLine + lineOffset;

      final List<String> matchLines = match.group(0)!.split('\n');
      final int matchHeight = matchLines.length;
      final int matchEndLine = lineNumber + matchHeight - 1;
      final int lineStartIndex = precedingText.lastIndexOf('\n') + 1;
      final int startColumn = match.start - lineStartIndex + 1;
      final String lastMatchLine = matchLines.last;
      final int endColumn = matchHeight == 1
          ? startColumn + match.group(0)!.length
          : lastMatchLine.length + 1;
      final Range range = Range(
          lineNumber, startColumn, matchEndLine, endColumn);

      String label = _namedGroup(match, 'label') ?? '';
      String separator = _namedGroup(match, 'separator') ?? '';
      final String? blockStart = options.blockCommentStartToken;
      final String? blockEnd = options.blockCommentEndToken;
      if (blockStart != null && blockEnd != null) {
        // The comment context is determined right before the captured text.
        // 1:1: `match.indices.groups['separator'/'label']` → locate name texts.
        final String? sepText = _namedGroup(match, 'separator');
        final String? labelText = _namedGroup(match, 'label');
        final int separatorStart = sepText != null
            ? text.indexOf(sepText, match.start)
            : 0x7FFFFFFFFFFFFFFF;
        final int labelStart = labelText != null
            ? text.indexOf(labelText, match.start)
            : 0x7FFFFFFFFFFFFFFF;
        final int capturesStart = _minI3(separatorStart, labelStart,
            match.start + match.group(0)!.length);
        final int capturesLineStart = capturesStart == 0
            ? 0
            : text.lastIndexOf('\n', capturesStart - 1) + 1;
        if (isInsideBlockComment(
            text.substring(capturesLineStart, capturesStart),
            blockStart,
            blockEnd)) {
          final bool capturesAreContiguous = sepText != null &&
              labelText != null &&
              separatorStart + sepText.length == labelStart;
          final Map<String, String> stripped = stripBlockCommentEnd(
              label, separator, blockEnd, capturesAreContiguous);
          label = stripped['label']!;
          separator = stripped['separator']!;
        }
      }
      final bool hasSeparatorLine = separator.isNotEmpty;
      final SectionHeader sectionHeader = SectionHeader(
        range: range,
        text: label,
        hasSeparatorLine: hasSeparatorLine,
        shouldBeInComments: true,
      );
      if (sectionHeader.text.isNotEmpty || sectionHeader.hasSeparatorLine) {
        if (markHeaders.isEmpty ||
            (markHeaders.last.range as Range).endLineNumber <
                sectionHeader.range.startLineNumber) {
          markHeaders.add(sectionHeader);
        }
      }
    }
  }
  return markHeaders;
}

int _minI(int a, int b) => a < b ? a : b;
int _minI3(int a, int b, int c) =>
    a < b ? (a < c ? a : c) : (b < c ? b : c);

/// 1:1: `isInsideBlockComment`
bool isInsideBlockComment(String linePrefix, String startToken, String endToken) {
  bool isOpen = false;
  int offset = 0;
  while (offset < linePrefix.length) {
    final String token = isOpen ? endToken : startToken;
    final int index = linePrefix.indexOf(token, offset);
    if (index == -1) break;
    isOpen = !isOpen;
    offset = index + token.length;
  }
  return isOpen;
}

/// 1:1: `stripBlockCommentEnd`
Map<String, String> stripBlockCommentEnd(String label, String separator,
    String blockCommentEndToken, bool capturesAreContiguous) {
  final String trimmedLabel = label.trimRight();
  if (trimmedLabel.endsWith(blockCommentEndToken)) {
    return <String, String>{
      'label': trimmedLabel
          .substring(0, trimmedLabel.length - blockCommentEndToken.length)
          .trimRight(),
      'separator': separator,
    };
  }
  final String combined = separator + trimmedLabel;
  if (capturesAreContiguous &&
      trimmedLabel.length < blockCommentEndToken.length &&
      combined.endsWith(blockCommentEndToken)) {
    final String remainingSeparator =
        combined.substring(0, combined.length - blockCommentEndToken.length);
    return <String, String>{
      'label': '',
      'separator': remainingSeparator.trim().isNotEmpty
          ? remainingSeparator.trim()
          : '',
    };
  }
  return <String, String>{'label': label, 'separator': separator};
}

/// 1:1: `getHeaderText`
Map<String, dynamic> getHeaderText(String text) {
  text = text.trim();
  final bool hasSeparatorLine = text.startsWith('-');
  text = text.replaceAll(_trimDashesRegex, '');
  return <String, dynamic>{'text': text, 'hasSeparatorLine': hasSeparatorLine};
}

/// Dart `RegExpMatch.namedGroup` throws when the group does not exist;
/// JS `match.groups?.['name']` returns undefined. Bridge that difference.
String? _namedGroup(RegExpMatch match, String name) {
  try {
    return match.namedGroup(name);
  } catch (_) {
    return null;
  }
}
