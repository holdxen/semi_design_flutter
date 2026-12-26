// Inline-completion providers and their feature service.
import 'dart:math' as math;

import '../controller/monaco_editor_controller.dart';
import '../diff/abstract_text.dart'
    show AbstractText, PositionOffsetTransformer;
import '../diff/offset_range.dart' show OffsetRange;
import '../diff/string_edit.dart'
    show StringReplacement, TextEdit, TextReplacement, commonPrefixLength;
import '../diff/text_model_text.dart';
import '../diff/text_text_length.dart' show TextLength;
import '../textbuffer/document.dart';
import '../textbuffer/piece_tree_types.dart' show EndOfLinePreference;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'document_highlight.dart' show defaultWordPattern;
import 'language_configuration.dart'
    show compileLanguageRegex, wordPatternRegexFlags;
import 'language_features.dart';

/// The exclusive end index into an inline suggestion's ghost text that one
/// "accept next word" step takes (`InlineCompletionsModel.acceptNextWord`,
/// `src/vs/editor/contrib/inlineCompletions/browser/model/inlineCompletionsModel.ts:1021-1046`).
///
/// * The first word of [text] sets the boundary: when [text] starts with that
///   word the word is accepted, otherwise everything before it (the leading
///   non-word characters) is.
/// * Text without any word is accepted entirely.
/// * A whitespace run that ends before that boundary shortens the step to
///   the whitespace run itself, so `" foo bar"` is accepted as `" "`, `"foo"`,
///   `" "`, `"bar"`.
///
/// [wordPattern] is the language configuration's `wordPattern` (upstream reads
/// `getLanguageConfiguration(langId).wordDefinition`); upstream's default word
/// definition is used when the language declares none. [wordPatternFlags] is
/// the configured regex's JavaScript flag string; upstream
/// `InlineCompletionsModel.acceptNextWord` rebuilds the regex from
/// `wordDefinition` (an `ensureValidWordDefinition` result) with the `g` flag
/// removed.
int inlineCompletionNextWordEnd(
  String text, {
  String? wordPattern,
  String wordPatternFlags = '',
}) {
  final ({RegExp pattern, bool sticky}) wordDefinition = _wordDefinitionFor(
    wordPattern,
    wordPatternFlags,
  );

  final RegExpMatch? m1 = _firstMatch(wordDefinition, text);
  int acceptUntilIndexExclusive;
  if (m1 != null) {
    if (m1.start == 0) {
      acceptUntilIndexExclusive = m1.end;
    } else {
      acceptUntilIndexExclusive = m1.start;
    }
  } else {
    acceptUntilIndexExclusive = text.length;
  }

  final RegExpMatch? m2 = RegExp(r'\s+').firstMatch(text);
  if (m2 != null && m2.end < acceptUntilIndexExclusive) {
    acceptUntilIndexExclusive = m2.end;
  }
  return acceptUntilIndexExclusive;
}

/// The word definition [inlineCompletionNextWordEnd] matches with: upstream
/// `config.wordDefinition` (`getWordDefinition()` ->
/// `ensureValidWordDefinition`) with `g` removed
/// (`inlineCompletionsModel.ts:1024`), falling back to the port's default word
/// definition for an absent or invalid configured pattern.
({RegExp pattern, bool sticky}) _wordDefinitionFor(
  String? wordPattern,
  String flags,
) {
  if (wordPattern != null && wordPattern.isNotEmpty) {
    // `ensureValidWordDefinition`: non-global patterns keep only i/m/u; then
    // `acceptNextWord` removes the `g` flag.
    final String? normalized = wordPatternRegexFlags(flags);
    if (normalized != null) {
      final String effective = normalized.replaceAll('g', '');
      final RegExp? custom = compileLanguageRegex(wordPattern, effective);
      if (custom != null) {
        return (pattern: custom, sticky: effective.contains('y'));
      }
    }
  }
  return (pattern: RegExp(defaultWordPattern), sticky: false);
}

RegExpMatch? _firstMatch(
  ({RegExp pattern, bool sticky}) wordDefinition,
  String text,
) {
  final RegExpMatch? match = wordDefinition.pattern.firstMatch(text);
  if (match == null) return null;
  if (wordDefinition.sticky && match.start != 0) return null;
  return match;
}

/// 1:1: `singleTextRemoveCommonPrefix` (`model/singleTextEditHelpers.ts`):
/// removes the common prefix shared with the model text inside [validModelRange]
/// (or the edit range when omitted) from [edit].
TextReplacement singleTextRemoveCommonPrefix(
  TextReplacement edit,
  Document model, [
  Range? validModelRange,
]) {
  final Range? modelRange = validModelRange == null
      ? edit.range
      : Range.intersectRanges(edit.range, validModelRange);
  if (modelRange == null) return edit;
  final String normalizedText = edit.text.replaceAll('\r\n', '\n');
  final String valueToReplace = model.getValueInRange(
    modelRange,
    EndOfLinePreference.lf,
  );
  final int commonPrefixLen = commonPrefixLength(
    valueToReplace,
    normalizedText,
  );
  final Position start = TextLength.ofText(
    valueToReplace.substring(0, commonPrefixLen),
  ).addToPosition(edit.range.getStartPosition());
  final String text = normalizedText.substring(commonPrefixLen);
  final Range range = Range.fromPositions(start, edit.range.getEndPosition());
  return TextReplacement(range, text);
}

/// 1:1: `getSecondaryEdits` (`model/inlineCompletionsModel.ts:1232-1264`):
/// the mirror edits for the secondary cursor [positions] (all selection ends,
/// primary first) that replace the matching context around each cursor with the
/// minimal form of [primaryTextRepl]. Positions whose surrounding context
/// differs from the primary cursor's are skipped.
List<TextReplacement> inlineCompletionSecondaryEdits(
  Document model,
  List<Position> positions,
  TextReplacement primaryTextRepl,
) {
  if (positions.length == 1) {
    // No secondary cursor positions.
    return const <TextReplacement>[];
  }
  final AbstractText text = TextModelText(model);
  final PositionOffsetTransformer textTransformer = text.getTransformer();
  final int primaryOffset = textTransformer.getOffset(positions[0]);
  final List<int> secondaryOffsets = <int>[
    for (final Position position in positions.skip(1))
      textTransformer.getOffset(position),
  ];
  final TextReplacement minimized = primaryTextRepl.removeCommonPrefixAndSuffix(
    text,
  );
  final StringReplacement primaryStringRepl = StringReplacement(
    textTransformer.getOffsetRange(minimized.range),
    minimized.text,
  );
  final int deltaFromOffsetToRangeStart =
      primaryStringRepl.replaceRange.start - primaryOffset;
  final OffsetRange primaryContextRange = primaryStringRepl.replaceRange.join(
    OffsetRange.emptyAt(primaryOffset),
  );
  final String primaryContextValue = text.getValueOfOffsetRange(
    primaryContextRange,
  );
  final List<TextReplacement> replacements = <TextReplacement>[];
  for (final int secondaryOffset in secondaryOffsets) {
    final int newRangeStart = secondaryOffset + deltaFromOffsetToRangeStart;
    final int newRangeEnd =
        newRangeStart + primaryStringRepl.replaceRange.length;
    final OffsetRange range = OffsetRange(newRangeStart, newRangeEnd);
    final OffsetRange contextRange = range.join(
      OffsetRange.emptyAt(secondaryOffset),
    );
    final String contextValue = text.getValueOfOffsetRange(contextRange);
    if (contextValue != primaryContextValue) continue;
    final StringReplacement stringRepl = StringReplacement(
      range,
      primaryStringRepl.newText,
    );
    replacements.add(
      TextReplacement(
        textTransformer.getRange(stringRepl.replaceRange),
        stringRepl.newText,
      ),
    );
  }
  return replacements;
}

/// 1:1: `removeTextReplacementCommonSuffixPrefix`
/// (`contrib/inlineCompletions/browser/utils.ts:46-54`): drops the common
/// prefix and suffix each replacement shares with the model text, producing the
/// minimal [TextReplacement]s whose new range ends place the cursors after an
/// accept.
List<TextReplacement> inlineCompletionRemoveCommonSuffixPrefix(
  List<TextReplacement> edits,
  Document model,
) {
  final String text = model.getValue();
  final List<TextReplacement> result = <TextReplacement>[];
  for (final TextReplacement edit in edits) {
    final int start = _clampedOffset(
      model,
      edit.range.startLineNumber,
      edit.range.startColumn,
    );
    final int end = _clampedOffset(
      model,
      edit.range.endLineNumber,
      edit.range.endColumn,
    );
    final StringReplacement replacement = StringReplacement(
      OffsetRange(start, end),
      edit.text,
    ).removeCommonSuffixPrefix(text);
    result.add(
      TextReplacement(
        Range.fromPositions(
          model.getPositionAt(replacement.replaceRange.start),
          model.getPositionAt(replacement.replaceRange.endExclusive),
        ),
        replacement.newText,
      ),
    );
  }
  return result;
}

/// `TextModel.getOffsetAt` clamped like the model's position validation
/// (`_validatePosition`, relaxed): `getOffsetAt` itself does not clamp.
int _clampedOffset(Document model, int lineNumber, int column) {
  final Range validated = model.validateRangeRelaxed(
    Range(lineNumber, column, lineNumber, column),
  );
  return model.getOffsetAt(validated.startLineNumber, validated.startColumn);
}

/// 1:1: `getEndPositionsAfterApplying` (`contrib/inlineCompletions/browser/
/// utils.ts:38-47`): the end position of every replacement's new range, in the
/// original (pre-sort) order.
List<Position> inlineCompletionEndPositionsAfterApplying(
  List<TextReplacement> edits,
) {
  if (edits.isEmpty) return const <Position>[];
  final List<int> sortOrder = List<int>.generate(edits.length, (int i) => i)
    ..sort(
      (int a, int b) =>
          Range.compareRangesUsingStarts(edits[a].range, edits[b].range),
    );
  final TextEdit edit = TextEdit(<TextReplacement>[
    for (final int i in sortOrder) edits[i],
  ]);
  final List<Range> sortedNewRanges = edit.getNewRanges();
  final List<int> inverse = List<int>.filled(edits.length, 0);
  for (int i = 0; i < sortOrder.length; i++) {
    inverse[sortOrder[i]] = i;
  }
  return <Position>[
    for (int i = 0; i < edits.length; i++)
      sortedNewRanges[inverse[i]].getEndPosition(),
  ];
}

/// The exclusive end index into an inline suggestion's ghost text that one
/// "accept next line" step takes (`InlineCompletionsModel.acceptNextLine`,
/// `inlineCompletionsModel.ts:1048-1054`): up to and including the first
/// newline, or the whole text when it has none.
int inlineCompletionNextLineEnd(String text) {
  final int newline = text.indexOf('\n');
  return newline < 0 ? text.length : newline + 1;
}

/// 1:1: `matchesSubString` (`base/common/filters.ts:110-134`): [word] is
/// matched as a case-insensitive subsequence of [wordToMatchAgainst] (the
/// upstream matcher skips characters of the target, it does not require a
/// contiguous substring).
bool inlineCompletionMatchesSubString(String word, String wordToMatchAgainst) {
  if (word.length > wordToMatchAgainst.length) return false;
  final String lowerWord = word.toLowerCase();
  final String lowerTarget = wordToMatchAgainst.toLowerCase();
  int i = 0;
  for (int j = 0; j < lowerTarget.length && i < lowerWord.length; j++) {
    if (lowerWord.codeUnitAt(i) == lowerTarget.codeUnitAt(j)) i++;
  }
  return i == lowerWord.length;
}

/// 1:1: `TextModel.getLineIndentColumn` (`common/model/textModel.ts:2125`) =
/// `indentOfLine(line) + 1` (`:2166-2176`, spaces and tabs only).
int _indentColumnOfLine(Document model, int lineNumber) {
  final String line = model.getLineContent(lineNumber);
  int indent = 0;
  while (indent < line.length) {
    final String c = line[indent];
    if (c != ' ' && c != '\t') break;
    indent++;
  }
  return indent + 1;
}

/// 1:1: `inlineCompletionIsVisible` (`model/inlineCompletionIsVisible.ts:13-56`):
/// whether [singleTextEdit] yields visible ghost text in [model] at
/// [cursorPosition].
///
/// * the edit is minimized by removing the common prefix with the model text
///   ([singleTextRemoveCommonPrefix]); an empty remainder is never visible;
/// * [originalRange] (upstream `InlineCompletionItem._originalRange`) must
///   start where the current edit starts — after a typing edit has shifted an
///   item, its new edit no longer does and the item is hidden;
/// * the minimized edit must start on the cursor's line;
/// * the text before the cursor must extend the document's text before the
///   cursor (`startsWith`), and the text after the cursor must be matched as a
///   subsequence by the completion's remaining text
///   ([inlineCompletionMatchesSubString]);
/// * both comparisons strip leading indentation when the edit starts inside the
///   line's indentation (`getLineIndentColumn`).
bool inlineCompletionIsVisible(
  TextReplacement singleTextEdit,
  Range? originalRange,
  Document model,
  Position cursorPosition,
) {
  final TextReplacement minimizedReplacement = singleTextRemoveCommonPrefix(
    singleTextEdit,
    model,
  );
  final Range editRange = singleTextEdit.range;
  if (originalRange != null &&
      !Position.equals(
        originalRange.getStartPosition(),
        editRange.getStartPosition(),
      )) {
    return false;
  }
  if (cursorPosition.lineNumber != minimizedReplacement.range.startLineNumber) {
    return false;
  }
  // "if the completion is empty after removing the common prefix of the
  // completion and the model, the completion item would not be visible".
  if (minimizedReplacement.isEmpty) return false;

  // We might consider comparing by .toLowerText, but this requires
  // GhostTextReplacement.
  final String originalValue = model.getValueInRange(
    minimizedReplacement.range,
    EndOfLinePreference.lf,
  );
  final String filterText = minimizedReplacement.text;

  final int cursorPosIndex = math.max(
    0,
    cursorPosition.column - minimizedReplacement.range.startColumn,
  );

  final int filterBeforeEnd = math.min(cursorPosIndex, filterText.length);
  String filterTextBefore = filterText.substring(0, filterBeforeEnd);
  String filterTextAfter = filterText.substring(filterBeforeEnd);

  final int originalBeforeEnd = math.min(cursorPosIndex, originalValue.length);
  String originalValueBefore = originalValue.substring(0, originalBeforeEnd);
  String originalValueAfter = originalValue.substring(originalBeforeEnd);

  final int originalValueIndent = _indentColumnOfLine(
    model,
    minimizedReplacement.range.startLineNumber,
  );
  if (minimizedReplacement.range.startColumn <= originalValueIndent) {
    // Remove indentation.
    originalValueBefore = originalValueBefore.trimLeft();
    if (originalValueBefore.isEmpty) {
      originalValueAfter = originalValueAfter.trimLeft();
    }
    filterTextBefore = filterTextBefore.trimLeft();
    if (filterTextBefore.isEmpty) {
      filterTextAfter = filterTextAfter.trimLeft();
    }
  }

  return filterTextBefore.startsWith(originalValueBefore) &&
      inlineCompletionMatchesSubString(originalValueAfter, filterTextAfter);
}

/// The `TextReplacement` the port builds for [item] at [cursorPosition]: the
/// provider's range clamped like `TextModel.validateRange` (relaxed here via
/// [Document.validateRangeRelaxed]), or the collapsed caret when the item is
/// range-less (the port's `_validatedInlineRange` semantics; upstream's
/// `getDefaultRange` word/line-end default is not modelled by the port).
TextReplacement inlineCompletionTextReplacement(
  MonacoInlineCompletion item,
  Document model,
  Position cursorPosition,
) {
  final Range range = item.range == null
      ? Range.fromPositions(cursorPosition, cursorPosition)
      : model.validateRangeRelaxed(item.range!);
  return TextReplacement(range, item.insertText);
}

/// Whether [item] is a visible candidate: `InlineCompletionItem.isVisible`
/// (`model/inlineSuggestionItem.ts:380-383`) → `inlineCompletionIsVisible`.
///
/// [originalRange] mirrors `InlineCompletionItem._originalRange`; when omitted
/// the item's own (clamped) edit range is used, which is what a freshly
/// constructed item stores.
bool inlineCompletionItemIsVisible(
  MonacoInlineCompletion item,
  Document model,
  Position cursorPosition, {
  Range? originalRange,
}) {
  final TextReplacement replacement = inlineCompletionTextReplacement(
    item,
    model,
    cursorPosition,
  );
  return inlineCompletionIsVisible(
    replacement,
    originalRange ?? replacement.range,
    model,
    cursorPosition,
  );
}

/// `InlineCompletionsModel._inlineSuggestionItems`
/// (`model/inlineCompletionsModel.ts:528-546`): the visible candidates of
/// [items] at [cursorPosition] — every non-inline-edit completion for which
/// `completion.isVisible(this.textModel, cursorPosition)` holds. The host
/// should select/cycle/count over this list, not the raw provider items.
///
/// Host wiring still owed in `semi_code_editor.dart`: `_requestInlineCompletion`
/// should filter with this helper before storing `_inlineCompletionItems`
/// (cycling, `_inlineCompletionIndex` and the hints count then operate on
/// visible candidates only) and `_syncInlineHintsModel` then passes
/// `_inlineCompletionItems.length` as `itemCount`.
List<MonacoInlineCompletion> inlineCompletionVisibleItems(
  List<MonacoInlineCompletion> items,
  Document model,
  Position cursorPosition,
) => <MonacoInlineCompletion>[
  for (final MonacoInlineCompletion item in items)
    if (inlineCompletionItemIsVisible(item, model, cursorPosition)) item,
];

/// `IMarkdownString` subset for [InlineCompletionWarning.message]
/// (`editor/common/languages.ts:908-911`; only `value` is needed by the hints
/// warning node).
class InlineCompletionMarkdownString {
  const InlineCompletionMarkdownString(this.value);

  final String value;

  @override
  bool operator ==(Object other) =>
      other is InlineCompletionMarkdownString && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'InlineCompletionMarkdownString($value)';
}

/// 1:1: `InlineCompletionWarning` (`editor/common/languages.ts:908-911`).
///
/// [message] is either a `String` or an [InlineCompletionMarkdownString].
/// [icon] (`IconPath` = `ThemeIcon`) is carried for API parity; the hints
/// widget itself renders only the message (upstream does the same:
/// `_warningMessageContentNode` reads `warning.message` only).
class InlineCompletionWarning {
  const InlineCompletionWarning({required this.message, this.icon});

  final Object message;
  final String? icon;

  @override
  bool operator ==(Object other) =>
      other is InlineCompletionWarning &&
      other.message == message &&
      other.icon == icon;

  @override
  int get hashCode => Object.hash(message, icon);

  @override
  String toString() => 'InlineCompletionWarning($message)';
}

/// `InlineCompletionCommand = { command: Command; icon?: ThemeIcon }`
/// (`editor/common/languages.ts:943`), flattened into the fields the hints
/// widget reads (`c.command.id`, `.title`, `.tooltip`, `.arguments`).
///
/// Commands in this shape are list-level in upstream
/// (`InlineCompletions.commands`, `:953-958`) and feed
/// `InlineCompletionsModel.activeCommands` for the selected completion's
/// source list.
class InlineCompletionCommand {
  const InlineCompletionCommand({
    required this.id,
    required this.title,
    this.tooltip = '',
    this.arguments = const <Object?>[],
    this.icon,
  });

  final String id;
  final String title;
  final String tooltip;
  final List<Object?> arguments;

  /// Codicon name for the upstream `ThemeIcon` when the provider supplies one
  /// (the hints widget does not paint it in the secondary dropdown).
  final String? icon;

  @override
  bool operator ==(Object other) =>
      other is InlineCompletionCommand &&
      other.id == id &&
      other.title == title &&
      other.tooltip == tooltip &&
      other.icon == icon &&
      _listEquals(other.arguments, arguments);

  @override
  int get hashCode =>
      Object.hash(id, title, tooltip, icon, Object.hashAll(arguments));
}

bool _listEquals(List<Object?> a, List<Object?> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

class MonacoInlineCompletion {
  const MonacoInlineCompletion({
    required this.insertText,
    this.range,
    this.filterText,
    this.suppressSuggestions = false,
    this.warning,
  });

  final String insertText;

  /// Optional replacement range; defaults to the caret in the UI.
  final Range? range;

  final String? filterText;

  /// `InlineCompletion.suppressSuggestions`: while this suggestion is visible
  /// the suggest widget is not shown automatically
  /// (`canShowQuickSuggest` in `contrib/suggest/browser/suggestModel.ts`).
  final bool suppressSuggestions;

  /// `InlineCompletion.warning` (`editor/common/languages.ts:896`): the
  /// warning shown by the hints content widget while this candidate is
  /// selected (`InlineCompletionsModel.warning` → `state.inlineSuggestion.
  /// warning`, `inlineCompletionsModel.ts:754-756`; `inlineSuggestionItem.ts:
  /// 117` reads `_sourceInlineCompletion.warning` from the selected item).
  final InlineCompletionWarning? warning;
}

/// `InlineCompletions` (`editor/common/languages.ts:953-964`): the provider's
/// answer. In upstream the plural `commands` lives on the *list* (not on an
/// item) and becomes `InlineCompletionsModel.activeCommands` for the selected
/// completion's source list (`inlineCompletionsModel.ts:575-577`); per-item
/// state is [MonacoInlineCompletion.warning].
class InlineCompletionList {
  const InlineCompletionList({
    required this.items,
    this.commands = const <InlineCompletionCommand>[],
  });

  final List<MonacoInlineCompletion> items;

  /// `InlineCompletions.commands`: provider commands associated with every
  /// completion in this list. They are shown as extra actions in the hints
  /// toolbar's more-actions dropdown (`updateExtraCommands`).
  final List<InlineCompletionCommand> commands;
}

abstract interface class InlineCompletionProvider {
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  );
}

/// `InlineCompletionTriggerKind` (`common/languages.ts`): `Automatic` requests
/// follow typing, `Explicit` requests come from the trigger command.
enum InlineCompletionTriggerKind { automatic, explicit }

/// `InlineCompletionContext` (`common/languages.ts`), reduced to the trigger
/// kind the port uses.
class InlineCompletionContext {
  const InlineCompletionContext({
    this.triggerKind = InlineCompletionTriggerKind.automatic,
  });

  final InlineCompletionTriggerKind triggerKind;
}

/// 1:1: `UpdateRequest` (`model/inlineCompletionsSource.ts:563-584`), the
/// request identity `InlineCompletionsSource.fetch` compares to decide whether
/// an in-flight or completed provider response already answers a new request:
///
/// ```ts
/// const request = new UpdateRequest(position, context, this._textModel.getVersionId(), new Set(providers));
/// if (this._updateOperation.value?.request.satisfies(request)) { return ...; }
/// else if (target?.request?.satisfies(request)) { return Promise.resolve(true); }
/// ```
///
/// The port's [InlineCompletionContext] has no `selectedSuggestionInfo` (there
/// are no suggest-widget inline completion requests), so that comparison of
/// upstream `satisfies` is omitted; position, trigger kind, version and
/// provider-subset conditions are 1:1.
///
/// Host wiring still owed in `semi_code_editor.dart`: build the incoming
/// request in `_requestInlineCompletion` from
/// `_controller.primarySelection.getPosition()`, the request trigger kind,
/// `_controller.model.getVersionId()` and
/// `service.registry.providersFor(_controller.languageId).toSet()`. Before
/// incrementing `_inlineRequest` / cancelling the token, return early when
/// [inlineCompletionRequestSatisfies] accepts `_inlineCompletionLastRequest`
/// (the selected index and ghost text stay untouched), and record the request
/// when the answer is stored; clear it in `_hideInlineCompletion`. That makes
/// `_onInlineHintsTriggerExplicitly` → `_scheduleInlineCompletion(explicit:
/// true)` reuse a cached satisfying explicit response on hover instead of
/// refetching and resetting the selection (upstream `fetch`:
/// `inlineCompletionsSource.ts:170-174`).
class InlineCompletionUpdateRequest {
  const InlineCompletionUpdateRequest({
    required this.position,
    required this.context,
    required this.versionId,
    this.providers = const <InlineCompletionProvider>{},
  });

  final Position position;
  final InlineCompletionContext context;
  final int versionId;
  final Set<InlineCompletionProvider> providers;

  /// `UpdateRequest.satisfies(other)`:
  ///
  /// ```ts
  /// return this.position.equals(other.position)
  ///     && equalsIfDefined(this.context.selectedSuggestionInfo, other.context.selectedSuggestionInfo, thisEqualsC())
  ///     && (other.context.triggerKind === InlineCompletionTriggerKind.Automatic
  ///         || this.context.triggerKind === InlineCompletionTriggerKind.Explicit)
  ///     && this.versionId === other.versionId
  ///     && isSubset(other.providers, this.providers);
  /// ```
  ///
  /// So a cached automatic request only answers automatic requests; a cached
  /// explicit request answers both automatic and explicit requests when the
  /// position/version match and the new request's providers are a subset of
  /// the cached request's providers (`isSubset(other.providers,
  /// this.providers)` — a cached response that queried {A, B} can answer a
  /// request over {A}, but a cached response over {A} cannot answer a request
  /// that also needs {B}).
  bool satisfies(InlineCompletionUpdateRequest other) =>
      Position.equals(position, other.position) &&
      (other.context.triggerKind == InlineCompletionTriggerKind.automatic ||
          context.triggerKind == InlineCompletionTriggerKind.explicit) &&
      versionId == other.versionId &&
      other.providers.every(providers.contains);

  bool get isExplicitRequest =>
      context.triggerKind == InlineCompletionTriggerKind.explicit;

  @override
  String toString() =>
      'InlineCompletionUpdateRequest($position, '
      '${context.triggerKind.name}, v$versionId, ${providers.length} providers)';
}

/// `cached?.satisfies(request)`: whether a cached (completed or in-flight)
/// provider response for [cached] already answers [request], so the host can
/// skip refetching and keep the current selection
/// (`inlineCompletionsSource.ts:170-174`). A null cache never satisfies.
bool inlineCompletionRequestSatisfies(
  InlineCompletionUpdateRequest? cached,
  InlineCompletionUpdateRequest request,
) => cached != null && cached.satisfies(request);

/// Optional capability for [InlineCompletionProvider] implementations that
/// want the trigger context. The base interface stays source-compatible with
/// existing providers; the service prefers this method when present
/// (upstream providers always receive the context).
abstract interface class InlineCompletionContextProvider {
  Future<InlineCompletionList?> provideInlineCompletionsWithContext(
    Document model,
    Position position,
    InlineCompletionContext context,
    CancellationToken token,
  );
}

class InlineCompletionService {
  InlineCompletionService([
    LanguageFeatureRegistry<InlineCompletionProvider>? registry,
  ]) : registry =
           registry ?? LanguageFeatureRegistry<InlineCompletionProvider>();

  final LanguageFeatureRegistry<InlineCompletionProvider> registry;

  /// The winning provider's [InlineCompletionList] — keeping list-level data
  /// such as `commands` (`InlineCompletions.commands`) — or null when no
  /// provider returned a non-empty list. [provideCompletions] is the
  /// items-only convenience.
  Future<InlineCompletionList?> provideCompletionsList({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
    InlineCompletionContext context = const InlineCompletionContext(),
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    for (final InlineCompletionProvider provider in registry.providersFor(
      controller.languageId,
    )) {
      if (effectiveToken.isCancelled) return null;
      try {
        final InlineCompletionContextProvider? contextual =
            provider is InlineCompletionContextProvider
            ? provider as InlineCompletionContextProvider
            : null;
        final InlineCompletionList? list = contextual != null
            ? await contextual.provideInlineCompletionsWithContext(
                controller.model,
                position,
                context,
                effectiveToken,
              )
            : await provider.provideInlineCompletions(
                controller.model,
                position,
                effectiveToken,
              );
        if (list != null &&
            list.items.isNotEmpty &&
            !effectiveToken.isCancelled) {
          return list;
        }
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  /// The winning provider's items (`provideCompletionsList()?.items`).
  Future<List<MonacoInlineCompletion>> provideCompletions({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
    InlineCompletionContext context = const InlineCompletionContext(),
  }) async {
    final InlineCompletionList? list = await provideCompletionsList(
      controller: controller,
      position: position,
      token: token,
      context: context,
    );
    return list?.items ?? const <MonacoInlineCompletion>[];
  }
}
