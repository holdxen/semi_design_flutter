// `contrib/unusualLineTerminators` — detection, prompt and removal.
//
// 1:1 port of the model/contribution behavior of
// `src/vs/editor/contrib/unusualLineTerminators/browser/unusualLineTerminators.ts`
// and `TextModel.removeUnusualLineTerminators` at VS Code `bfbf12b35b9`:
//
//  * detection covers U+2028 LINE SEPARATOR (LS) and U+2029 PARAGRAPH
//    SEPARATOR (PS), i.e. `strings.UNUSUAL_LINE_TERMINATORS`
//    (`/[\u2028\u2029]/`);
//  * `off` never acts; `auto` removes immediately; `prompt` asks the host and
//    remembers an "Ignore" decision for the model;
//  * a read-only editor is skipped;
//  * the detector runs on model creation, on `unusualLineTerminators` option
//    changes, and on model content changes except undo;
//  * removal computes every match and deletes it (`text: null`). Since commit
//    `74bc00fd6c4` (#99166, "Remove unusual line terminators, do not replace
//    them with the configured EOL") upstream no longer substitutes the
//    document EOL; this port follows HEAD. The original 2020 commit
//    `344f5c0e674` used the EOL — see the WP1/2-D report.
//
// Dart differences:
//  * There is no built-in workbench dialog service in a pure-Dart controller.
//    The host supplies an [UnusualLineTerminatorsConfirmationService] (the
//    equivalent of `IDialogService.confirm`); without one the prompt is kept
//    on the controller and exposed through
//    `unusualLineTerminatorsPrompt`/`onUnusualLineTerminatorsPrompt`. Prompt
//    mode therefore never removes text without a host decision.
//  * The model-ignore flag lives in a per-[Document] `Expando`, mirroring
//    upstream's `codeEditorService.setModelProperty(model.uri,
//    'ignoreUnusualLineTerminators', true)`, so sharing the same document
//    between controllers shares the decision.
//  * Upstream models a `mightContainUnusualLineTerminators()` cache that is
//    only reset by `removeUnusualLineTerminators`. The Dart port detects the
//    actual characters so a stale cache cannot re-prompt after the user
//    removed them manually; the observable normal cases are identical.
import 'dart:async';

import '../textbuffer/document.dart';
import '../textbuffer/model_types.dart' show containsUnusualLineTerminators;
import '../textbuffer/range.dart';

/// LINE SEPARATOR (U+2028) or PARAGRAPH SEPARATOR (U+2029).
///
/// 1:1: `strings.UNUSUAL_LINE_TERMINATORS`.
final RegExp unusualLineTerminatorPattern = RegExp('[\u2028\u2029]');

/// One U+2028/U+2029 occurrence found by [findUnusualLineTerminators].
class UnusualLineTerminatorMatch {
  const UnusualLineTerminatorMatch({
    required this.range,
    required this.offset,
    required this.codeUnit,
  });

  /// The single-character range of the terminator; 1-based columns and
  /// end-exclusive, matching [Range] and upstream `FindMatch.range`.
  final Range range;

  /// UTF-16 offset of the terminator in the document.
  final int offset;

  /// `0x2028` (LS) or `0x2029` (PS).
  final int codeUnit;

  bool get isLineSeparator => codeUnit == 0x2028;

  bool get isParagraphSeparator => codeUnit == 0x2029;
}

/// Finds every U+2028/U+2029 in [document], in document order.
///
/// Mirrors `model.findMatches(strings.UNUSUAL_LINE_TERMINATORS.source, false,
/// true, false, null, false, Constants.MAX_SAFE_SMALL_INTEGER)` used by
/// `TextModel.removeUnusualLineTerminators`. U+2028/U+2029 are not model line
/// breaks, so they appear inside a line's content and their ranges stay on a
/// single line.
List<UnusualLineTerminatorMatch> findUnusualLineTerminators(Document document) {
  final List<UnusualLineTerminatorMatch> matches =
      <UnusualLineTerminatorMatch>[];
  final int lineCount = document.getLineCount();
  for (int lineNumber = 1; lineNumber <= lineCount; lineNumber++) {
    final String content = document.getLineContent(lineNumber);
    if (!containsUnusualLineTerminators(content)) continue;
    for (final Match match in unusualLineTerminatorPattern.allMatches(
      content,
    )) {
      final int column = match.start + 1;
      matches.add(
        UnusualLineTerminatorMatch(
          range: Range(lineNumber, column, lineNumber, column + 1),
          offset: document.getOffsetAt(lineNumber, column),
          codeUnit: content.codeUnitAt(match.start),
        ),
      );
    }
  }
  return matches;
}

/// Whether [document] currently contains U+2028 or U+2029.
bool documentContainsUnusualLineTerminators(Document document) =>
    containsUnusualLineTerminators(document.getValue());

/// A confirmation request equivalent to upstream's `IDialogService.confirm`
/// call in `UnusualLineTerminatorsDetector`.
///
/// Strings mirror the upstream `nls.localize` values verbatim:
///   * title: "Unusual Line Terminators"
///   * message: "Detected unusual line terminators"
///   * detail: "The file '{0}' contains one or more unusual line terminator
///     characters, like Line Separator (LS) or Paragraph Separator (PS).
///
///     It is recommended to remove them from the file. This can be configured
///     via `editor.unusualLineTerminators`."
///   * primaryButton: "Remove Unusual Line Terminators" (upstream marks the
///     first character as a mnemonic with `&&`, stripped here)
///   * cancelButton: "Ignore"
class UnusualLineTerminatorsPrompt {
  const UnusualLineTerminatorsPrompt({
    required this.documentName,
    required this.matchCount,
    this.title = 'Unusual Line Terminators',
    this.message = 'Detected unusual line terminators',
    this.primaryButton = 'Remove Unusual Line Terminators',
    this.cancelButton = 'Ignore',
  });

  /// Basename of the model, matching upstream `basename(model.uri)`.
  final String documentName;

  /// Number of U+2028/U+2029 matches observed when the prompt was raised.
  final int matchCount;

  final String title;

  final String message;

  /// Confirmed ("Remove") button label.
  final String primaryButton;

  /// Cancelled ("Ignore") button label.
  final String cancelButton;

  /// The upstream `detail` message.
  String get detail =>
      "The file '$documentName' contains one or more unusual line terminator "
      'characters, like Line Separator (LS) or Paragraph Separator (PS).\n\n'
      'It is recommended to remove them from the file. This can be configured '
      'via `editor.unusualLineTerminators`.';
}

/// Host confirmation service equivalent to upstream's `IDialogService`.
///
/// `confirm` returns `true` for the primary ("Remove Unusual Line
/// Terminators") button and `false` for cancel ("Ignore").
abstract interface class UnusualLineTerminatorsConfirmationService {
  Future<bool> confirm(UnusualLineTerminatorsPrompt prompt);
}

/// Callback used with [CallbackUnusualLineTerminatorsConfirmationService].
typedef UnusualLineTerminatorsConfirmCallback = FutureOr<bool> Function(
  UnusualLineTerminatorsPrompt prompt,
);

/// Adapter that turns a function into an
/// [UnusualLineTerminatorsConfirmationService].
class CallbackUnusualLineTerminatorsConfirmationService
    implements UnusualLineTerminatorsConfirmationService {
  CallbackUnusualLineTerminatorsConfirmationService(this._confirm);

  final UnusualLineTerminatorsConfirmCallback _confirm;

  @override
  Future<bool> confirm(UnusualLineTerminatorsPrompt prompt) async =>
      await _confirm(prompt);
}

/// Per-model `ignoreUnusualLineTerminators` property.
///
/// Upstream stores it through `ICodeEditorService.setModelProperty(model.uri,
/// 'ignoreUnusualLineTerminators', state)`. A [Document] is the Dart model
/// identity, so an [Expando] gives the same per-model, per-process lifetime
/// without leaking disposed documents.
Expando<bool> _ignoredModels = Expando<bool>('ignoreUnusualLineTerminators');

/// Whether the user chose "Ignore" for [document].
bool isUnusualLineTerminatorsIgnored(Document document) =>
    _ignoredModels[document] == true;

/// Records the user's "Ignore" decision for [document].
void setUnusualLineTerminatorsIgnored(Document document, bool ignored) {
  _ignoredModels[document] = ignored;
}

/// Test hook: drops every recorded "Ignore" decision.
void resetUnusualLineTerminatorsIgnoreStateForTesting() {
  _ignoredModels = Expando<bool>('ignoreUnusualLineTerminators');
}
