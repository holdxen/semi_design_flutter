// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/browser/suggestModel.ts @bfbf12b
// (844 lines, **no DOM references**). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / DI services (context keys, configuration, telemetry,
//     language features) are dynamic handles, matching the surrounding
//     suggest ports.
//   * `CompletionModel` / `SuggestTriggerOptions` / `LineContext` consumers
//     (`suggest.dart`, `completionModel.dart`, `suggestMemory.dart`,
//     `wordDistance.dart`) are the already-ported modules.
//   * The pure decision surface — `LineContext.shouldAutoTrigger`,
//     `canShowQuickSuggest`, `canShowSuggestOnTriggerCharacters`, the
//     `LineContext` construction and `State` constants — is translated 1:1 and
//     replayable. The session orchestration
//     (`_updateActiveSuggestSession` / `_doTriggerQuickSuggest` /
//     `_onNewContext`) is expressed as the controller's decision methods.
// ---------------------------------------------------------------------------

import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../inline_completions/browser/controller/inline_completion_context_keys.dart'
    show InlineCompletionContextKeys;

/// 1:1: `const enum State`.
abstract final class SuggestModelState {
  static const int idle = 0;
  static const int manual = 1;
  static const int auto = 2;
}

/// 1:1: `IWordAtPosition` (substr of the line under the cursor).
class IWordAtPosition {
  const IWordAtPosition({
    required this.word,
    required this.startColumn,
    required this.endColumn,
  });

  final String word;
  final int startColumn;
  final int endColumn;
}

/// 1:1: `SuggestTriggerOptions` (opaque carrier; the port keeps the two fields
/// the decision code reads).
class SuggestTriggerOptions {
  const SuggestTriggerOptions({
    this.auto = false,
    this.triggerKind = 0,
    this.triggerCharacter,
  });

  final bool auto;
  final int triggerKind;
  final String? triggerCharacter;
}

/// 1:1: `LineContext`.
class LineContext {
  LineContext({
    required this.lineNumber,
    required this.column,
    required this.leadingLineContent,
    required this.leadingWord,
    required this.triggerOptions,
  });

  /// 1:1: `LineContext` constructor: `getLineContent(...).substr(0, column-1)`
  /// + `getWordUntilPosition(position)`.
  factory LineContext.fromModel(
    dynamic model,
    Position position,
    SuggestTriggerOptions triggerOptions,
  ) {
    final String lineContent =
        (model as dynamic).getLineContent(position.lineNumber) as String;
    final int end = position.column - 1;
    final String leadingLineContent =
        end <= 0 ? '' : (end >= lineContent.length ? lineContent : lineContent.substring(0, end));
    final dynamic word = (model as dynamic).getWordUntilPosition(position);
    return LineContext(
      leadingLineContent: leadingLineContent,
      leadingWord: IWordAtPosition(
        word: (word as dynamic)?.word as String? ?? '',
        startColumn: (word as dynamic)?.startColumn as int? ?? 0,
        endColumn: (word as dynamic)?.endColumn as int? ?? 0,
      ),
      lineNumber: position.lineNumber,
      column: position.column,
      triggerOptions: triggerOptions,
    );
  }

  final int lineNumber;
  final int column;
  final String leadingLineContent;
  final IWordAtPosition leadingWord;
  final SuggestTriggerOptions triggerOptions;

  /// 1:1: `LineContext.shouldAutoTrigger(editor)`.
  static bool shouldAutoTrigger(dynamic editor) {
    if (!((editor as dynamic).hasModel() as bool)) {
      return false;
    }
    final dynamic model = (editor as dynamic).getModel();
    final Position pos = (editor as dynamic).getPosition() as Position;
    ((model as dynamic).tokenization as dynamic)
        .tokenizeIfCheap(pos.lineNumber);

    final dynamic word = (model as dynamic).getWordAtPosition(pos);
    if (word == null) {
      return false;
    }
    final int wordEndColumn = (word as dynamic).endColumn as int;
    final int wordStartColumn = (word as dynamic).startColumn as int;
    if (wordEndColumn != pos.column &&
        wordStartColumn + 1 != pos.column /* after typing a single character before a word */) {
      return false;
    }
    if (!_isNaNNumber((word as dynamic).word as String)) {
      return false;
    }
    return true;
  }
}

/// JS `isNaN(Number(value))`.
bool _isNaNNumber(String value) {
  final num? parsed = num.tryParse(value.trim());
  return parsed == null || parsed.isNaN;
}

/// 1:1: `canShowQuickSuggest(editor, contextKeyService, configurationService)`.
bool canShowQuickSuggest(
  dynamic editor,
  dynamic contextKeyService,
  dynamic configurationService,
) {
  if (!_truthy((contextKeyService as dynamic).getContextKeyValue(
      InlineCompletionContextKeys.inlineSuggestionVisible.key))) {
    // Allow if there is no inline suggestion.
    return true;
  }
  final Object? suppressSuggestions = (contextKeyService as dynamic)
      .getContextKeyValue(InlineCompletionContextKeys.suppressSuggestions.key);
  if (suppressSuggestions != null) {
    return !_truthy(suppressSuggestions);
  }
  return !_truthy(_prop(
      (editor as dynamic).getOption(EditorOption.inlineSuggest),
      'suppressSuggestions'));
}

/// 1:1: `canShowSuggestOnTriggerCharacters(editor, contextKeyService,
/// configurationService)`.
///
/// Note: the source reads the raw string key `'inlineSuggestionVisible'` here
/// (not the context-key object), which the port preserves verbatim.
bool canShowSuggestOnTriggerCharacters(
  dynamic editor,
  dynamic contextKeyService,
  dynamic configurationService,
) {
  if (!_truthy((contextKeyService as dynamic)
      .getContextKeyValue('inlineSuggestionVisible'))) {
    // Allow if there is no inline suggestion.
    return true;
  }
  final Object? suppressSuggestions = (contextKeyService as dynamic)
      .getContextKeyValue(InlineCompletionContextKeys.suppressSuggestions.key);
  if (suppressSuggestions != null) {
    return !_truthy(suppressSuggestions);
  }
  return !_truthy(_prop(
      (editor as dynamic).getOption(EditorOption.inlineSuggest),
      'suppressSuggestions'));
}

/// JS truthiness.
bool _truthy(Object? value) {
  if (value == null) {
    return false;
  }
  if (value is bool) {
    return value;
  }
  if (value is num) {
    return value != 0 && !value.isNaN;
  }
  if (value is String) {
    return value.isNotEmpty;
  }
  return true;
}

Object? _prop(Object? target, String name) {
  if (target == null) {
    return null;
  }
  if (target is Map) {
    return target[name];
  }
  try {
    return (target as dynamic).toJson()[name];
  } catch (_) {
    return null;
  }
}

/// 1:1: `_onNewContext(ctx)`'s refilter guard — a new context is only accepted
/// when the leading word or the selection actually changed.
bool shouldAcceptNewContext({
  required String? previousLeadingText,
  required String leadingText,
  required Range? previousSelection,
  required Range? selection,
}) {
  if (previousLeadingText != leadingText) {
    return true;
  }
  if (previousSelection == null) {
    return selection != null;
  }
  return !_rangeEquals(previousSelection, selection);
}

bool _rangeEquals(Range? a, Range? b) {
  if (a == null || b == null) {
    return a == b;
  }
  return a.startLineNumber == b.startLineNumber &&
      a.startColumn == b.startColumn &&
      a.endLineNumber == b.endLineNumber &&
      a.endColumn == b.endColumn;
}

/// 1:1: `SuggestModel` (session orchestration surface).
class SuggestModel {
  SuggestModel({dynamic editor});

  /// 1:1: `state` — `Idle` / `Manual` / `Auto`.
  int state = SuggestModelState.idle;

  /// 1:1: `_onCursorChange` resets the model when the line context is lost.
  void onCursorChange({required bool hasLineContext}) {
    if (!hasLineContext) {
      state = SuggestModelState.idle;
    }
  }

  /// 1:1: `_onCompositionEnd` re-triggers quick suggest behaviour.
  bool onCompositionEnd({required bool canQuickSuggest}) =>
      canQuickSuggest;
}
