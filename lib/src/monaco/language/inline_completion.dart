// Inline-completion providers and their feature service.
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
/// definition is used when the language declares none.
int inlineCompletionNextWordEnd(String text, {String? wordPattern}) {
  final RegExp wordRegExp = _wordRegExpFor(wordPattern);

  final RegExpMatch? m1 = wordRegExp.firstMatch(text);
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

/// The word definition [inlineCompletionNextWordEnd] matches with.
RegExp _wordRegExpFor(String? wordPattern) {
  try {
    return RegExp(
      wordPattern == null || wordPattern.isEmpty
          ? defaultWordPattern
          : wordPattern,
    );
  } on FormatException {
    return RegExp(defaultWordPattern);
  }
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

class MonacoInlineCompletion {
  const MonacoInlineCompletion({
    required this.insertText,
    this.range,
    this.filterText,
    this.suppressSuggestions = false,
  });

  final String insertText;

  /// Optional replacement range; defaults to the caret in the UI.
  final Range? range;

  final String? filterText;

  /// `InlineCompletion.suppressSuggestions`: while this suggestion is visible
  /// the suggest widget is not shown automatically
  /// (`canShowQuickSuggest` in `contrib/suggest/browser/suggestModel.ts`).
  final bool suppressSuggestions;
}

class InlineCompletionList {
  const InlineCompletionList({required this.items});

  final List<MonacoInlineCompletion> items;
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

  Future<List<MonacoInlineCompletion>> provideCompletions({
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
      if (effectiveToken.isCancelled) return const <MonacoInlineCompletion>[];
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
          return list.items;
        }
      } catch (_) {
        continue;
      }
    }
    return const <MonacoInlineCompletion>[];
  }
}
