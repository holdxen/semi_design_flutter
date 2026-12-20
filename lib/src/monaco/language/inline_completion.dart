// Inline-completion providers and their feature service.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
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
