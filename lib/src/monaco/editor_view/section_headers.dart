// Minimap section headers (`contrib/sectionHeaders` + `services/findSectionHeaders`).
//
// Upstream computes two kinds of section headers:
//
//   * **region headers** — lines matching the language's folding marker start
//     regex (e.g. `// #region Section`); the label comes from the marker's
//     `label` named group or from the text after the marker;
//   * **mark headers** — matches of the configurable
//     `editor.minimap.markSectionHeaderRegex` (default `MARK:`), which may span
//     multiple lines and can be underlined via a `separator` named group.
//
// Mark headers have `shouldBeInComments: true`; the section header detector
// keeps them only when the match starts inside a comment token. When a mark is
// inside a block comment (e.g. `<!-- MARK: Section -->`) the closing token is
// stripped from the label.
//
// Dart differences from upstream:
//   * JavaScript's `d` (indices) flag does not exist in Dart's `RegExp`, so
//     named-capture positions are recovered from the match text. This is exact
//     for `.*$`-style labels and for labels that occur once in the match, which
//     covers the built-in language configurations; see `_locateGroupValue`.
//   * `foldingRules.markers` is not modelled by the Dart `LanguageConfiguration`
//     yet, so region marker patterns for the built-in languages live in
//     `sectionHeaderFoldingMarkersForLanguage`; callers can also pass explicit
//     markers through `FindSectionHeaderOptions`.

import 'dart:math' as math;

import '../language/language_configuration.dart';
import '../language/tokenization/tokenization_registry.dart';
import '../language/tokenization/tokenization_types.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';

/// Upstream default for `editor.minimap.markSectionHeaderRegex`.
const String kDefaultMarkSectionHeaderRegex =
    r'\bMARK:\s*(?<separator>-?)\s*(?<label>.*)$';

/// Any line with one of these patterns starts a section.
const int kSectionHeaderChunkSize = 100;
const int kSectionHeaderMaxSectionLines = 5;

/// 1:1: `TextModel._MODEL_SYNC_LIMIT` (`textModel.ts:188`): a model whose text
/// is longer than 50 MB is `isTooLargeForSyncing()`
/// (`textModel.ts:368,633-634`).
const int kSectionHeaderModelSyncLimit = 50 * 1024 * 1024;

/// 1:1: `model.isTooLargeForSyncing()` as read by
/// `SectionHeaderDetector.findSectionHeaders` (`sectionHeaders.ts:133`).
///
/// [modelValueLength] is `TextModel`'s `bufferTextLength`. The [limit] parameter
/// exists so the widget's `RunOnceScheduler` run can be exercised without a
/// 50 MB document; production callers use the constant.
bool isSectionHeaderModelTooLargeForSyncing(
  int modelValueLength, {
  int limit = kSectionHeaderModelSyncLimit,
}) => modelValueLength > limit;

final RegExp _trimDashesRegex = RegExp(r'^-+|-+$');

/// 1:1: `IRange`-shaped location + label of one section header.
class SectionHeader {
  const SectionHeader({
    required this.range,
    required this.text,
    required this.hasSeparatorLine,
    required this.shouldBeInComments,
  });

  /// Location of the header text in the model.
  final Range range;

  /// The section header text (dashes/block-comment closers stripped).
  final String text;

  /// Whether the header includes a separator line (`-` marker).
  final bool hasSeparatorLine;

  /// Whether the header must be inside a comment to be rendered.
  final bool shouldBeInComments;

  @override
  String toString() =>
      'SectionHeader(${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn}, "$text", '
      'separator: $hasSeparatorLine, inComment: $shouldBeInComments)';

  @override
  bool operator ==(Object other) =>
      other is SectionHeader &&
      other.range == range &&
      other.text == text &&
      other.hasSeparatorLine == hasSeparatorLine &&
      other.shouldBeInComments == shouldBeInComments;

  @override
  int get hashCode =>
      Object.hash(range, text, hasSeparatorLine, shouldBeInComments);
}

/// `foldingRules.markers`: the start pattern (and optionally end) that opens a
/// region.
class SectionHeaderFoldingMarkers {
  const SectionHeaderFoldingMarkers({required this.start, this.end});

  final RegExp start;
  final RegExp? end;
}

/// 1:1: `FindSectionHeaderOptions`.
class FindSectionHeaderOptions {
  const FindSectionHeaderOptions({
    this.foldingMarkers,
    this.findRegionSectionHeaders = false,
    this.findMarkSectionHeaders = false,
    this.markSectionHeaderRegex = kDefaultMarkSectionHeaderRegex,
    this.blockCommentStartToken,
    this.blockCommentEndToken,
  });

  final SectionHeaderFoldingMarkers? foldingMarkers;
  final bool findRegionSectionHeaders;
  final bool findMarkSectionHeaders;
  final String markSectionHeaderRegex;

  /// Tokens that open/close a block comment in the model's language. When a
  /// mark header is inside a block comment that closes at the end of the
  /// header, the closing token is comment syntax and not part of the label.
  final String? blockCommentStartToken;
  final String? blockCommentEndToken;
}

/// 1:1: `ISectionHeaderFinderTarget`.
abstract class SectionHeaderFinderTarget {
  int getLineCount();
  String getLineContent(int lineNumber);
}

/// Adapts a [Document] to [SectionHeaderFinderTarget].
SectionHeaderFinderTarget sectionHeaderTargetFor(Document document) =>
    _DocumentSectionHeaderTarget(document);

class _DocumentSectionHeaderTarget implements SectionHeaderFinderTarget {
  _DocumentSectionHeaderTarget(this.document);

  final Document document;

  @override
  int getLineCount() => document.getLineCount();

  @override
  String getLineContent(int lineNumber) => document.getLineContent(lineNumber);
}

/// The comment configuration + region markers of a language.
class SectionHeaderLanguageConfig {
  const SectionHeaderLanguageConfig({
    this.lineCommentToken,
    this.blockCommentStartToken,
    this.blockCommentEndToken,
    this.foldingMarkers,
  });

  final String? lineCommentToken;
  final String? blockCommentStartToken;
  final String? blockCommentEndToken;
  final SectionHeaderFoldingMarkers? foldingMarkers;

  /// Whether the language has a comment configuration at all.
  ///
  /// Upstream only computes headers when a language has comments or folding
  /// markers (`SectionHeaderDetector.createOptions`).
  bool get hasComments =>
      lineCommentToken != null ||
      (blockCommentStartToken != null && blockCommentEndToken != null);
}

/// Fallback region marker patterns for languages whose Dart
/// `LanguageConfiguration` does not declare `foldingRules.markers`.
///
/// `sectionHeaderLanguageConfigFor` prefers the language configuration's
/// `foldingRules.markers.start` (`sectionHeaders.ts:109-117`) and only uses
/// this map when the configuration has no markers.
///
/// Sources: `extensions/html/language-configuration.json`,
/// `extensions/css/language-configuration.json`,
/// `extensions/javascript/javascript-language-configuration.json`.
const Map<String, String> _regionMarkerPatterns = <String, String>{
  'dart': r'^\s*//\s*#?region\b',
  'javascript': r'^\s*//\s*#?region\b',
  'javascriptreact': r'^\s*//\s*#?region\b',
  'typescript': r'^\s*//\s*#?region\b',
  'typescriptreact': r'^\s*//\s*#?region\b',
  'css': r'^\s*\/\*\s*#region\b\s*(?<label>.*?)\s*\*\/',
  'scss': r'^\s*\/\*\s*#region\b\s*(?<label>.*?)\s*\*\/',
  'less': r'^\s*\/\*\s*#region\b\s*(?<label>.*?)\s*\*\/',
  'html': r'^\s*<!--\s*#region\b\s*(?<label>.*?)\s*-->',
};

/// Folding start markers for [languageId], or null when the language has none.
SectionHeaderFoldingMarkers? sectionHeaderFoldingMarkersForLanguage(
  String languageId,
) {
  final String? pattern = _regionMarkerPatterns[languageId];
  if (pattern == null) return null;
  return SectionHeaderFoldingMarkers(start: RegExp(pattern));
}

/// Resolves the section header language configuration for [languageId].
///
/// [languageConfiguration] is the controller's effective configuration (which
/// may come from a custom registry); when omitted the default registry is used.
///
/// `foldingMarkers` resolution order: an explicit [foldingMarkers] argument
/// wins; then the language configuration's `foldingRules.markers.start`
/// (`sectionHeaders.ts:109-117` reads
/// `languageConfigurationService.getLanguageConfiguration(languageId)
/// .foldingRules` and `collectRegionHeaders` uses `foldingRules.markers.start`,
/// `findSectionHeaders.ts:63-80`); finally the port's built-in per-language
/// pattern map (`_regionMarkerPatterns`) for languages whose configuration
/// does not declare markers.
SectionHeaderLanguageConfig sectionHeaderLanguageConfigFor(
  String languageId, {
  LanguageConfiguration? languageConfiguration,
  SectionHeaderFoldingMarkers? foldingMarkers,
}) {
  final LanguageConfiguration? config =
      languageConfiguration ?? defaultLanguageConfigurations.get(languageId);
  final CommentRule? comments = config?.comments;
  final String? configMarkerStart = config?.foldingRules?.markers?.start;
  SectionHeaderFoldingMarkers? resolvedMarkers = foldingMarkers;
  if (resolvedMarkers == null && configMarkerStart != null) {
    try {
      resolvedMarkers = SectionHeaderFoldingMarkers(
        start: RegExp(configMarkerStart),
      );
    } on FormatException {
      // An invalid configuration regex is skipped (upstream `new RegExp(start)`
      // would throw; the section header detector's `onUnexpectedError` path).
      resolvedMarkers = null;
    }
  }
  return SectionHeaderLanguageConfig(
    lineCommentToken: comments?.lineComment,
    blockCommentStartToken: comments?.blockComment?.start,
    blockCommentEndToken: comments?.blockComment?.end,
    foldingMarkers:
        resolvedMarkers ?? sectionHeaderFoldingMarkersForLanguage(languageId),
  );
}

/// Builds the `FindSectionHeaderOptions` the section header detector would
/// create for [language] + `editor.minimap` options.
///
/// Returns null when the language has neither comments nor folding markers,
/// matching `SectionHeaderDetector.createOptions`.
FindSectionHeaderOptions? sectionHeaderOptionsFor({
  required SectionHeaderLanguageConfig language,
  Map<String, Object?> minimapOptions = const <String, Object?>{},
}) {
  if (!language.hasComments && language.foldingMarkers == null) return null;
  final Object? regex = minimapOptions['markSectionHeaderRegex'];
  return FindSectionHeaderOptions(
    foldingMarkers: language.foldingMarkers,
    findRegionSectionHeaders:
        minimapOptions['showRegionSectionHeaders'] != false,
    findMarkSectionHeaders: minimapOptions['showMarkSectionHeaders'] != false,
    markSectionHeaderRegex: regex is String
        ? regex
        : kDefaultMarkSectionHeaderRegex,
    blockCommentStartToken: language.blockCommentStartToken,
    blockCommentEndToken: language.blockCommentEndToken,
  );
}

/// 1:1: `findSectionHeaders`.
List<SectionHeader> findSectionHeaders(
  SectionHeaderFinderTarget model,
  FindSectionHeaderOptions options,
) {
  List<SectionHeader> headers = <SectionHeader>[];
  if (options.findRegionSectionHeaders && options.foldingMarkers != null) {
    headers = headers..addAll(collectRegionHeaders(model, options));
  }
  if (options.findMarkSectionHeaders) {
    headers = headers..addAll(collectMarkHeaders(model, options));
  }
  return headers;
}

/// 1:1: `collectRegionHeaders`.
List<SectionHeader> collectRegionHeaders(
  SectionHeaderFinderTarget model,
  FindSectionHeaderOptions options,
) {
  final List<SectionHeader> regionHeaders = <SectionHeader>[];
  final int endLineNumber = model.getLineCount();
  final RegExp startMarker = options.foldingMarkers!.start;
  // Upstream strips g/y/d flags and matches every line from its start. Dart
  // has no stateful lastIndex or indices flag, so a fresh line regex is built
  // with the same flags minus those.
  final RegExp regex = RegExp(
    startMarker.pattern,
    caseSensitive: startMarker.isCaseSensitive,
    multiLine: startMarker.isMultiLine,
    dotAll: startMarker.isDotAll,
    unicode: startMarker.isUnicode,
  );
  for (int lineNumber = 1; lineNumber <= endLineNumber; lineNumber++) {
    final String lineContent = model.getLineContent(lineNumber);
    final RegExpMatch? match = regex.firstMatch(lineContent);
    if (match == null) continue;
    // Dart's `namedGroup` throws when the name does not exist in the pattern
    // (JavaScript returns undefined), so only query names the regex declares.
    final String? labelValue = _regexHasNamedGroup(regex.pattern, 'label')
        ? match.namedGroup('label')
        : null;
    final int labelStart;
    final int labelEnd;
    if (labelValue != null) {
      labelStart = _locateInMatch(
        lineContent,
        labelValue,
        match.start,
        match.end,
      );
      labelEnd = labelStart + labelValue.length;
    } else {
      // No `label` group: the text after the marker is the header.
      labelStart = match.end;
      labelEnd = lineContent.length;
    }
    if (labelEnd > labelStart) {
      final ({String text, bool hasSeparatorLine}) header = _getHeaderText(
        lineContent.substring(labelStart, labelEnd),
      );
      final SectionHeader sectionHeader = SectionHeader(
        range: Range(lineNumber, labelStart + 1, lineNumber, labelEnd + 1),
        text: header.text,
        hasSeparatorLine: header.hasSeparatorLine,
        shouldBeInComments: false,
      );
      if (sectionHeader.text.isNotEmpty || sectionHeader.hasSeparatorLine) {
        regionHeaders.add(sectionHeader);
      }
    }
  }
  return regionHeaders;
}

/// 1:1: `collectMarkHeaders`.
///
/// Processes overlapping chunks of 100 lines (97-line stride) so a multi-line
/// header at a chunk boundary is still found, and drops overlapping matches
/// that share a line with the previous header.
List<SectionHeader> collectMarkHeaders(
  SectionHeaderFinderTarget model,
  FindSectionHeaderOptions options,
) {
  final List<SectionHeader> markHeaders = <SectionHeader>[];
  final int endLineNumber = model.getLineCount();

  // Validate the regex before use: an empty pattern would match everywhere.
  if (options.markSectionHeaderRegex.trim().isEmpty) return markHeaders;

  final bool multiline = _isMultilineRegexSource(
    options.markSectionHeaderRegex,
  );
  final RegExp regex;
  try {
    regex = RegExp(
      options.markSectionHeaderRegex,
      multiLine: true,
      dotAll: multiline,
    );
  } on FormatException {
    // Upstream's worker reports an invalid regex to the caller; for the
    // synchronous helper a bad pattern produces no headers rather than throw.
    return markHeaders;
  }

  // A regex that matches the empty string without advancing would loop
  // forever in the upstream `while ((match = regex.exec(text))` loop.
  if (_regExpLeadsToEndlessLoop(regex)) return markHeaders;

  for (
    int startLine = 1;
    startLine <= endLineNumber;
    startLine += kSectionHeaderChunkSize - kSectionHeaderMaxSectionLines
  ) {
    final int endLine = math.min(
      startLine + kSectionHeaderChunkSize - 1,
      endLineNumber,
    );
    final List<String> lines = <String>[
      for (int i = startLine; i <= endLine; i++) model.getLineContent(i),
    ];
    final String text = lines.join('\n');

    for (final RegExpMatch match in regex.allMatches(text)) {
      // Which line does the match start on?
      final String precedingText = text.substring(0, match.start);
      final int lineOffset = _countNewlines(precedingText);
      final int lineNumber = startLine + lineOffset;

      final String matchedText = match.group(0) ?? '';
      final List<String> matchLines = matchedText.split('\n');
      final int matchHeight = matchLines.length;
      final int matchEndLine = lineNumber + matchHeight - 1;
      final int lineStartIndex = precedingText.lastIndexOf('\n') + 1;
      final int startColumn = match.start - lineStartIndex + 1;
      final String lastMatchLine = matchLines[matchLines.length - 1];
      final int endColumn = matchHeight == 1
          ? startColumn + matchedText.length
          : lastMatchLine.length + 1;

      final bool hasLabelGroup = _regexHasNamedGroup(regex.pattern, 'label');
      final bool hasSeparatorGroup = _regexHasNamedGroup(
        regex.pattern,
        'separator',
      );
      String label = hasLabelGroup ? (match.namedGroup('label') ?? '') : '';
      String separator = hasSeparatorGroup
          ? (match.namedGroup('separator') ?? '')
          : '';
      final String? blockCommentStartToken = options.blockCommentStartToken;
      final String? blockCommentEndToken = options.blockCommentEndToken;
      if (blockCommentStartToken != null &&
          blockCommentStartToken.isNotEmpty &&
          blockCommentEndToken != null &&
          blockCommentEndToken.isNotEmpty) {
        // Determine the comment context from the text right before the captured
        // parts: a custom regex may consume the comment start itself.
        final bool separatorBeforeLabel =
            _namedGroupPatternIndex(regex.pattern, 'separator') <
            _namedGroupPatternIndex(regex.pattern, 'label');
        final ({int separatorStart, int labelStart}) captures =
            _resolveMarkCaptures(
              text: text,
              match: match,
              separator: separator,
              label: label,
              hasSeparatorGroup: hasSeparatorGroup,
              hasLabelGroup: hasLabelGroup,
              separatorBeforeLabel: separatorBeforeLabel,
            );
        final int labelStart = captures.labelStart;
        final int separatorEnd = captures.separatorStart + separator.length;
        final int capturesStart = math.min(
          math.min(captures.separatorStart, labelStart),
          match.end,
        );
        final int capturesLineStart = capturesStart == 0
            ? 0
            : text.lastIndexOf('\n', capturesStart - 1) + 1;
        if (_isInsideBlockComment(
          text.substring(capturesLineStart, capturesStart),
          blockCommentStartToken,
          blockCommentEndToken,
        )) {
          final bool capturesAreContiguous =
              hasSeparatorGroup && hasLabelGroup && separatorEnd == labelStart;
          final ({String label, String separator}) stripped =
              _stripBlockCommentEnd(
                label,
                separator,
                blockCommentEndToken,
                capturesAreContiguous,
              );
          label = stripped.label;
          separator = stripped.separator;
        }
      }

      final SectionHeader sectionHeader = SectionHeader(
        range: Range(lineNumber, startColumn, matchEndLine, endColumn),
        text: label,
        hasSeparatorLine: separator.isNotEmpty,
        shouldBeInComments: true,
      );
      if (sectionHeader.text.isNotEmpty || sectionHeader.hasSeparatorLine) {
        // Only push when the previous header does not share this line.
        if (markHeaders.isEmpty ||
            markHeaders.last.range.endLineNumber <
                sectionHeader.range.startLineNumber) {
          markHeaders.add(sectionHeader);
        }
      }
    }
  }
  return markHeaders;
}

/// Drops mark headers that are not actually inside a comment token.
///
/// 1:1 with `SectionHeaderDetector.updateDecorations`: only headers with
/// `shouldBeInComments` are checked; region headers pass through.
List<SectionHeader> filterSectionHeadersInComments(
  List<SectionHeader> headers,
  SectionHeaderCommentChecker isInComment,
) {
  return <SectionHeader>[
    for (final SectionHeader header in headers)
      if (!header.shouldBeInComments ||
          isInComment(header.range.startLineNumber, header.range.startColumn))
        header,
  ];
}

/// Whether the token starting at ([lineNumber], [column]) is a comment.
typedef SectionHeaderCommentChecker = bool Function(int lineNumber, int column);

/// Builds the comment checker from the model's token stream.
///
/// 1:1: `SectionHeaderDetector.updateDecorations`
/// (`contrib/sectionHeaders/browser/sectionHeaders.ts`): for a header that
/// `shouldBeInComments`, upstream asks the model's tokenization for the token
/// under the header start and keeps it only when
/// `tokenLanguageId === languageIdAtPosition && tokenType ===
/// StandardTokenType.Comment`.
///
/// The token stream always exists: `model.tokenization` runs upstream's
/// `safeTokenize`, which falls back to `nullTokenizeEncoded` for a language
/// without a registered tokenizer. That fallback token is `Other`, so an
/// unregistered language keeps **no** mark header — there is no "no token
/// information, keep the headers" branch. (The previous result that was null
/// for an unregistered language let callers keep unchecked headers and was a
/// port deviation; the region headers, whose `shouldBeInComments` is false,
/// still pass through the filter.)
///
/// The return type stays nullable only for the out-of-scope host call site
/// (`semi_code_editor.dart`, which still guards `isInComment != null`); this
/// function itself never returns null.
SectionHeaderCommentChecker? createTokenizationCommentChecker({
  required LanguageTokenizationRegistry registry,
  required String languageId,
  required String text,
}) {
  final TokenizationSupport? support = registry.supportFor(languageId);
  // Upstream `safeTokenize`/`getSafeTokenizationSupport`: one `text`/`Other`
  // token covering every line when no tokenizer is registered.
  final TokenizedDocument tokenized = registry.safeTokenize(
    text,
    languageId: languageId,
  );
  final String postfix = support?.tokenPostfix ?? '';
  return (int lineNumber, int column) {
    if (lineNumber < 1 || lineNumber > tokenized.lines.length) return false;
    final TokenizedLine line = tokenized.lines[lineNumber - 1];
    final int index = (column - 1).clamp(0, line.text.length);
    for (final TokenizedToken token in line.tokens) {
      if (index < token.startIndex || index >= token.endIndex) continue;
      final bool isComment =
          token.type == 'comment' || token.type.startsWith('comment.');
      if (!isComment) return false;
      // Embedded-language tokens must belong to the model's language, like
      // upstream's `tokenLanguageId === languageIdAtPosition` check.
      return token.language.isEmpty ||
          token.language == postfix ||
          token.language == languageId;
    }
    return false;
  };
}

/// 1:1: `SectionHeaderDetector.findSectionHeaders` for a minimap.
///
/// Resolves the language options, computes the headers and — when
/// [isInComment] is supplied — drops mark headers that are not inside a
/// comment. The `RunOnceScheduler` debounce, the 0 ms model / language /
/// configuration / minimap runs and the 1000 ms token-change fallback live in
/// the host that owns the document lifecycle: `SemiCodeEditor`'s
/// `_minimapSectionHeaderTimer` mirrors `SectionHeaderDetector`'s
/// `computeSectionHeaders` (`sectionHeaders.ts:25, 41-96`).
List<SectionHeader> findMinimapSectionHeaders(
  Document document, {
  required String languageId,
  Map<String, Object?>? minimapOptions,
  LanguageConfiguration? languageConfiguration,
  SectionHeaderFoldingMarkers? foldingMarkers,
  SectionHeaderCommentChecker? isInComment,
}) {
  final SectionHeaderLanguageConfig language = sectionHeaderLanguageConfigFor(
    languageId,
    languageConfiguration: languageConfiguration,
    foldingMarkers: foldingMarkers,
  );
  final FindSectionHeaderOptions? options = sectionHeaderOptionsFor(
    language: language,
    minimapOptions: minimapOptions ?? const <String, Object?>{},
  );
  if (options == null) return const <SectionHeader>[];
  if (!options.findRegionSectionHeaders && !options.findMarkSectionHeaders) {
    return const <SectionHeader>[];
  }
  final List<SectionHeader> headers = findSectionHeaders(
    sectionHeaderTargetFor(document),
    options,
  );
  if (isInComment == null) return headers;
  return filterSectionHeadersInComments(headers, isInComment);
}

// ---------------------------------------------------------------------------
// Regex/string helpers ported from upstream
// ---------------------------------------------------------------------------

/// 1:1: `isMultilineRegexSource` from `model/textModelSearch.ts`.
bool _isMultilineRegexSource(String searchString) {
  if (searchString.isEmpty) return false;
  for (int i = 0; i < searchString.length; i++) {
    final int ch = searchString.codeUnitAt(i);
    if (ch == 0x0A) return true;
    if (ch == 0x5C /* \ */ ) {
      i++;
      if (i >= searchString.length) break;
      final int next = searchString.codeUnitAt(i);
      if (next == 0x6E /* n */ ||
          next == 0x72 /* r */ ||
          next == 0x57 /* W */ ) {
        return true;
      }
    }
  }
  return false;
}

/// 1:1: `regExpLeadsToEndlessLoop` from `base/common/strings.ts`.
bool _regExpLeadsToEndlessLoop(RegExp regexp) {
  final String source = regexp.pattern;
  if (source == '^' ||
      source == r'^$' ||
      source == r'$' ||
      source == r'^\s*$') {
    return false;
  }
  // A pattern that matches the empty string without consuming input would not
  // advance `lastIndex` in the upstream `while` loop. Dart's `allMatches`
  // advances zero-length matches for us; rejecting them anyway keeps behaviour
  // (no matches) identical to upstream instead of yielding empty headers.
  final RegExpMatch? match = regexp.firstMatch('');
  return match != null && match.end == 0;
}

int _countNewlines(String text) {
  int count = 0;
  for (int i = 0; i < text.length; i++) {
    if (text.codeUnitAt(i) == 0x0A) count++;
  }
  return count;
}

/// Whether [pattern] declares the named capture group [name].
///
/// Dart's [RegExpMatch.namedGroup] throws for unknown names, while upstream
/// JavaScript returns `undefined`; callers use this guard to keep the
/// upstream "group not declared" semantics.
bool _regexHasNamedGroup(String pattern, String name) =>
    _namedGroupPatternIndex(pattern, name) >= 0;

/// Index in [pattern] where `(?<name>` starts, or -1 when not declared.
///
/// Skips escaped characters and character classes so `[(?<label>]` does not
/// count. Group declaration order is also used to decide whether the
/// `separator` capture precedes the `label` capture.
int _namedGroupPatternIndex(String pattern, String name) {
  final String needle = '(?<$name>';
  int i = 0;
  while (i < pattern.length) {
    final int ch = pattern.codeUnitAt(i);
    if (ch == 0x5C /* \ */ ) {
      i += 2;
      continue;
    }
    if (ch == 0x5B /* [ */ ) {
      i++;
      while (i < pattern.length && pattern.codeUnitAt(i) != 0x5D /* ] */ ) {
        if (pattern.codeUnitAt(i) == 0x5C) i++;
        i++;
      }
      i++;
      continue;
    }
    if (pattern.startsWith(needle, i)) return i;
    i++;
  }
  return -1;
}

/// First occurrence of [value] fully inside `text[from, to)`, or null.
int? _findValueStart(String text, String value, int from, int to) {
  if (value.isEmpty) return from.clamp(0, to);
  if (from < 0 || to > text.length || from >= to) return null;
  final int index = text.indexOf(value, from);
  if (index == -1 || index + value.length > to) return null;
  return index;
}

/// Recovers separator/label capture starts for a mark-header match.
///
/// Upstream has the regex engine's `d` indices; Dart does not. The captures
/// are normally adjacent (`separator` then `label`), so the earliest
/// non-overlapping occurrences in declaration order reproduce the engine's
/// positions — including the split-closer case (`<!-- MARK: -->`) where a naive
/// `lastIndexOf` would place the separator on top of the label.
({int separatorStart, int labelStart}) _resolveMarkCaptures({
  required String text,
  required RegExpMatch match,
  required String separator,
  required String label,
  required bool hasSeparatorGroup,
  required bool hasLabelGroup,
  required bool separatorBeforeLabel,
}) {
  if (!hasSeparatorGroup && !hasLabelGroup) {
    return (separatorStart: match.end, labelStart: match.end);
  }
  if (hasSeparatorGroup && !hasLabelGroup) {
    final int separatorStart = separator.isEmpty
        ? match.end
        : (_findValueStart(text, separator, match.start, match.end) ??
              match.end);
    return (separatorStart: separatorStart, labelStart: match.end);
  }
  if (!hasSeparatorGroup && hasLabelGroup) {
    final int labelStart = label.isEmpty
        ? match.end
        : (_findValueStart(text, label, match.start, match.end) ?? match.end);
    return (separatorStart: match.end, labelStart: labelStart);
  }

  if (separatorBeforeLabel) {
    if (separator.isEmpty) {
      // The empty separator capture sits where the label starts.
      final int labelStart = label.isEmpty
          ? match.end
          : (_findValueStart(text, label, match.start, match.end) ?? match.end);
      return (separatorStart: labelStart, labelStart: labelStart);
    }
    int searchFrom = match.start;
    while (true) {
      final int? sepStart = _findValueStart(
        text,
        separator,
        searchFrom,
        match.end,
      );
      if (sepStart == null) {
        return (separatorStart: match.end, labelStart: match.end);
      }
      if (label.isEmpty) {
        return (separatorStart: sepStart, labelStart: match.end);
      }
      final int? labelStart = _findValueStart(
        text,
        label,
        sepStart + separator.length,
        match.end,
      );
      if (labelStart != null) {
        return (separatorStart: sepStart, labelStart: labelStart);
      }
      searchFrom = sepStart + 1;
    }
  }

  // Custom patterns may declare `label` before `separator`.
  final int labelStart = label.isEmpty
      ? match.start
      : (_findValueStart(text, label, match.start, match.end) ?? match.end);
  final int separatorStart;
  if (separator.isEmpty) {
    separatorStart = label.isEmpty ? labelStart : labelStart + label.length;
  } else {
    separatorStart =
        _findValueStart(
          text,
          separator,
          label.isEmpty ? match.start : labelStart + label.length,
          match.end,
        ) ??
        match.end;
  }
  return (separatorStart: separatorStart, labelStart: labelStart);
}

/// Locates [value] inside `text[matchStart, matchEnd)`.
///
/// Dart's `RegExp` does not expose capture-group offsets (no `d` flag), so this
/// recovers the group start from the matched value:
///   * a value at the end of the match (the common `.*$` label) is exact;
///   * otherwise the last occurrence inside the match is used (labels usually
///     follow the marker and precede only a comment closer);
///   * otherwise the first occurrence is used;
///   * empty values report [matchEnd], which makes an empty range and is
///     skipped for region headers, like upstream's empty label.
int _locateInMatch(String text, String value, int matchStart, int matchEnd) {
  if (value.isEmpty) return matchEnd;
  final int atEnd = matchEnd - value.length;
  if (atEnd >= matchStart && text.startsWith(value, atEnd)) return atEnd;
  if (matchEnd - value.length >= matchStart) {
    final int last = text.lastIndexOf(value, matchEnd - value.length);
    if (last >= matchStart) return last;
  }
  final int first = text.indexOf(value, matchStart);
  if (first >= matchStart && first + value.length <= matchEnd) return first;
  return matchEnd;
}

/// 1:1: `isInsideBlockComment`.
bool _isInsideBlockComment(
  String linePrefix,
  String blockCommentStartToken,
  String blockCommentEndToken,
) {
  bool isOpen = false;
  for (int offset = 0; offset < linePrefix.length;) {
    final String token = isOpen ? blockCommentEndToken : blockCommentStartToken;
    final int index = linePrefix.indexOf(token, offset);
    if (index == -1) break;
    isOpen = !isOpen;
    offset = index + token.length;
  }
  return isOpen;
}

/// 1:1: `stripBlockCommentEnd`.
({String label, String separator}) _stripBlockCommentEnd(
  String label,
  String separator,
  String blockCommentEndToken,
  bool capturesAreContiguous,
) {
  final String trimmedLabel = label.trimRight();
  if (trimmedLabel.endsWith(blockCommentEndToken)) {
    return (
      label: trimmedLabel
          .substring(0, trimmedLabel.length - blockCommentEndToken.length)
          .trimRight(),
      separator: separator,
    );
  }
  final String combined = separator + trimmedLabel;
  if (capturesAreContiguous &&
      trimmedLabel.length < blockCommentEndToken.length &&
      combined.endsWith(blockCommentEndToken)) {
    // The token was split across the separator and the label, e.g. `MARK: -->`.
    final String remainingSeparator = combined.substring(
      0,
      combined.length - blockCommentEndToken.length,
    );
    return (
      label: '',
      separator: remainingSeparator.trim().isNotEmpty ? remainingSeparator : '',
    );
  }
  return (label: label, separator: separator);
}

/// 1:1: `getHeaderText`.
({String text, bool hasSeparatorLine}) _getHeaderText(String text) {
  final String trimmed = text.trim();
  final bool hasSeparatorLine = trimmed.startsWith('-');
  return (
    text: trimmed.replaceAll(_trimDashesRegex, ''),
    hasSeparatorLine: hasSeparatorLine,
  );
}
