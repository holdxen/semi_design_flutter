// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/model/
//   renameSymbolProcessor.ts @bfbf12b (587 lines). Translated 1:1.
// Do not refactor.
//
// Adaptations:
//   - The unported `editor/contrib/rename/browser/rename.ts` (`hasProvider` /
//     `rawRename`) is reached through local bridges; `rawRename` is injectable
//     via [renameRawRenameImpl] and throws if not provided.
//   - `ITextModel` / editor services / tokenization / `WordDefinition` are
//     consumed through `dynamic`, per the erased-interface convention.
//   - `WorkspaceEdit & Rejection` -> `Map<String, Object?>`.
//   - `Codicon.replaceAll` (not ported) -> `ThemeIcon('replace-all')`.
//   - `ICommandService.executeCommand<T>` -> untyped `executeCommand`.
// ---------------------------------------------------------------------------

import '../../../../../base/common/async.dart' show raceTimeout;
import '../../../../../base/common/cancellation.dart'
    show CancellationTokenSource;
import '../../../../../base/common/diff/diff.dart' show LcsDiff, StringDiffSequence;
import '../../../../../base/common/diff/diff_change.dart' show DiffChange;
import '../../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../../base/common/themables.dart' show ThemeIcon;
import '../../../../../base/common/uri.dart' show URI;
import '../../../../../nls.dart' show localize;
import '../../../../../platform/commands/common/commands.dart'
    show CommandsRegistry, ICommandServiceType;
import '../../../../browser/services/bulk_edit_service.dart' show ResourceTextEdit;
import '../../../../common/core/edits/text_edit.dart' show TextReplacement;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show IRange, Range;
import '../../../../common/encoded_token_attributes.dart' show StandardTokenType;
import '../../../../common/languages.dart'
    show InlineCompletionContextWithoutUuid;
import '../../../../common/text_model_edit_source.dart'
    show EditSources, TextModelEditSource;
import '../../../inlineCompletions/browser/controller/command_ids.dart' show renameSymbolCommandId;
import '../../../inlineCompletions/browser/model/inline_suggestion_item.dart' show InlineSuggestionItem;
import '../../../inlineCompletions/browser/model/provide_inline_completions.dart'
    show IInlineSuggestDataActionEdit, RenameInfo;
import '../../../inlineCompletions/browser/model/inline_suggest_alternative_action.dart'
    show InlineSuggestAlternativeAction;
import '../../../inlineCompletions/browser/model/text_model_value_reference.dart' show TextModelValueReference;

/// 1:1: `enum RenameKind`.
class RenameKind {
  static const String no = 'no';
  static const String yes = 'yes';
  static const String maybe = 'maybe';

  const RenameKind._();

  static String fromString(String value) {
    switch (value) {
      case 'no':
        return no;
      case 'yes':
        return yes;
      case 'maybe':
        return maybe;
      default:
        return no;
    }
  }
}

/// 1:1: `PrepareNesRenameResult` union (flattened).
class PrepareNesRenameResult {
  PrepareNesRenameResult({
    required this.canRename,
    this.oldName,
    this.onOldState,
    this.timedOut = false,
    this.reason,
  });

  final String canRename;
  final String? oldName;
  final bool? onOldState;
  final bool timedOut;
  final String? reason;
}

/// 1:1: `export type TextChange`.
class TextChange {
  TextChange({required this.startLine, required this.startCharacter,
      required this.endLine, required this.endCharacter, this.newText});

  final int startLine;
  final int startCharacter;
  final int endLine;
  final int endCharacter;
  final String? newText;
}

/// 1:1: `export type RenameGroup`.
class RenameGroup {
  RenameGroup({required this.file, required this.changes});

  final URI file;
  final List<TextChange> changes;
}

/// 1:1: `export type RenameEdits`.
class RenameEdits {
  RenameEdits({required this.renames, required this.others});

  final RenameEditsRenames renames;
  final RenameEditsOthers others;
}

class RenameEditsRenames {
  RenameEditsRenames({
    required this.edits,
    required this.position,
    required this.oldName,
    required this.newName,
  });

  final List<TextReplacement> edits;
  final Position position;
  final String oldName;
  final String newName;
}

class RenameEditsOthers {
  RenameEditsOthers({required this.edits});

  final List<TextReplacement> edits;
}

/// Bridge to the not-yet-ported `rawRename` from `rename/browser/rename.ts`.
typedef RawRenameImpl = Future<Map<String, Object?>> Function(
    dynamic renameProvider,
    dynamic textModel,
    Position position,
    String newName,
    Object token);

RawRenameImpl? renameRawRenameImpl;

Future<Map<String, Object?>> _rawRename(
    dynamic renameProvider,
    dynamic textModel,
    Position position,
    String newName,
    Object token) {
  final RawRenameImpl? impl = renameRawRenameImpl;
  if (impl == null) {
    throw StateError(
        'rawRename from editor/contrib/rename/browser/rename.ts is not ported yet');
  }
  return impl(renameProvider, textModel, position, newName, token);
}

/// 1:1: `hasProvider(registry, model)` (rename.ts, not ported) — reproduced
/// via the language-feature registry surface.
bool hasProvider(dynamic registry, dynamic textModel) {
  final dynamic ordered = (registry as dynamic).ordered(textModel);
  return ordered is List && ordered.isNotEmpty;
}

class _TokenInfo {
  _TokenInfo(this.type, this.range);
  final int type;
  final Range range;
}

/// 1:1: `export class RenameInferenceEngine`.
class RenameInferenceEngine {
  RenameInferenceEngine();

  RenameEdits? inferRename(dynamic textModel, Range editRange,
      String insertText, dynamic wordDefinition) {
    // Extend the edit range to full lines to capture prefix/suffix renames.
    final Range extendedRange = Range(editRange.startLineNumber, 1,
        editRange.endLineNumber,
        textModel.getLineMaxColumn(editRange.endLineNumber) as int);
    final int startDiff = editRange.startColumn - extendedRange.startColumn;
    final int endDiff = extendedRange.endColumn - editRange.endColumn;

    final String originalText =
        textModel.getValueInRange(extendedRange) as String;
    final String modifiedText = (textModel.getValueInRange(Range(
                extendedRange.startLineNumber,
                extendedRange.startColumn,
                extendedRange.startLineNumber,
                extendedRange.startColumn + startDiff)) as String) +
        insertText +
        (textModel.getValueInRange(Range(extendedRange.endLineNumber,
            extendedRange.endColumn - endDiff, extendedRange.endLineNumber,
            extendedRange.endColumn)) as String);

    final List<TextReplacement> others = <TextReplacement>[];
    final List<TextReplacement> renames = <TextReplacement>[];
    String? oldName;
    String? newName;
    Position? position;

    final int nesOffset =
        textModel.getOffsetAt(extendedRange.getStartPosition()) as int;

    final List<DiffChange> originalChanges = LcsDiff(
            StringDiffSequence(originalText), StringDiffSequence(modifiedText))
        .ComputeDiff(true)
        .changes;
    if (originalChanges.isEmpty) {
      return null;
    }

    // Fold the changes to larger changes if the gap between two changes is a
    // full word. This covers cases like renaming `foo` to `abcfoobar`.
    final List<DiffChange> changes = <DiffChange>[];
    for (final DiffChange change in originalChanges) {
      if (changes.isEmpty) {
        changes.add(change);
        continue;
      }

      final DiffChange lastChange = changes[changes.length - 1];
      final int gapOriginalLength =
          change.originalStart - (lastChange.originalStart + lastChange.originalLength);

      if (gapOriginalLength > 0) {
        final int gapStartOffset =
            nesOffset + lastChange.originalStart + lastChange.originalLength;
        final Position gapStartPos =
            textModel.getPositionAt(gapStartOffset) as Position;
        final dynamic wordRange = textModel.getWordAtPosition(gapStartPos);

        if (wordRange != null) {
          final int wordStartOffset = textModel.getOffsetAt(Position(
              gapStartPos.lineNumber, wordRange.startColumn as int)) as int;
          final int wordEndOffset = textModel.getOffsetAt(Position(
              gapStartPos.lineNumber, wordRange.endColumn as int)) as int;
          final int gapEndOffset = gapStartOffset + gapOriginalLength;

          if (wordStartOffset <= gapStartOffset &&
              gapEndOffset <= wordEndOffset &&
              wordStartOffset <= gapEndOffset &&
              gapEndOffset <= wordEndOffset) {
            lastChange.originalLength =
                (change.originalStart + change.originalLength) -
                    lastChange.originalStart;
            lastChange.modifiedLength =
                (change.modifiedStart + change.modifiedLength) -
                    lastChange.modifiedStart;
            continue;
          }
        }
      }

      changes.add(change);
    }

    int tokenDiff = 0;
    for (final DiffChange change in changes) {
      final String originalTextSegment = originalText.substring(
          change.originalStart, change.originalStart + change.originalLength);
      final String insertedTextSegment = modifiedText.substring(
          change.modifiedStart, change.modifiedStart + change.modifiedLength);

      final int startOffset = nesOffset + change.originalStart;
      final Position startPos = textModel.getPositionAt(startOffset) as Position;

      final int endOffset = startOffset + change.originalLength;
      final Position endPos = textModel.getPositionAt(endOffset) as Position;

      final Range range = Range.fromPositions(startPos, end: endPos);

      final int diff = insertedTextSegment.length - change.originalLength;

      if (RegExp(r'\s').hasMatch(originalTextSegment)) {
        others.add(TextReplacement(range, insertedTextSegment));
        tokenDiff += diff;
        continue;
      }
      if (originalTextSegment.isNotEmpty) {
        if (!_isFullWordMatch(wordDefinition, originalTextSegment)) {
          others.add(TextReplacement(range, insertedTextSegment));
          tokenDiff += diff;
          continue;
        }
      }
      if (RegExp(r'\s').hasMatch(insertedTextSegment)) {
        others.add(TextReplacement(range, insertedTextSegment));
        tokenDiff += diff;
        continue;
      }
      if (insertedTextSegment.isNotEmpty) {
        if (!_isFullWordMatch(wordDefinition, insertedTextSegment)) {
          others.add(TextReplacement(range, insertedTextSegment));
          tokenDiff += diff;
          continue;
        }
      }

      final dynamic wordRange = textModel.getWordAtPosition(startPos);
      if (wordRange == null) {
        others.add(TextReplacement(range, insertedTextSegment));
        tokenDiff += diff;
        continue;
      }
      final int originalStartColumn = change.originalStart + 1;
      final bool isInsertion =
          change.originalLength == 0 && change.modifiedLength > 0;
      late _TokenInfo tokenInfo;
      // Word info is left aligned whereas token info is right aligned for
      // insertions; prefer a suffix insertion for renames.
      if (isInsertion &&
          originalStartColumn == (wordRange.endColumn as int) &&
          (wordRange.endColumn as int) > (wordRange.startColumn as int)) {
        tokenInfo = getTokenAtPosition(textModel,
            Position(startPos.lineNumber, wordRange.startColumn as int));
      } else {
        tokenInfo = getTokenAtPosition(textModel, startPos);
      }
      if ((wordRange.startColumn as int) != tokenInfo.range.startColumn ||
          (wordRange.endColumn as int) != tokenInfo.range.endColumn) {
        others.add(TextReplacement(range, insertedTextSegment));
        tokenDiff += diff;
        continue;
      }
      if (tokenInfo.type == StandardTokenType.other) {
        String identifier =
            textModel.getValueInRange(tokenInfo.range) as String;
        if (identifier.isEmpty) {
          others.add(TextReplacement(range, insertedTextSegment));
          tokenDiff += diff;
          continue;
        }
        if (oldName == null) {
          oldName = identifier;
        } else if (oldName != identifier) {
          others.add(TextReplacement(range, insertedTextSegment));
          tokenDiff += diff;
          continue;
        }

        // We assume the new name starts at the same position as the old name
        // from a token range perspective.
        final int tokenStartPos = (textModel.getOffsetAt(
                    tokenInfo.range.getStartPosition()) as int) -
            nesOffset +
            tokenDiff;
        final int tokenEndPos = (textModel.getOffsetAt(
                    tokenInfo.range.getEndPosition()) as int) -
            nesOffset +
            tokenDiff;
        identifier = modifiedText.substring(tokenStartPos, tokenEndPos + diff);
        if (identifier.isEmpty) {
          others.add(TextReplacement(range, insertedTextSegment));
          tokenDiff += diff;
          continue;
        }
        if (newName == null) {
          newName = identifier;
        } else if (newName != identifier) {
          others.add(TextReplacement(range, insertedTextSegment));
          tokenDiff += diff;
          continue;
        }

        position ??= tokenInfo.range.getStartPosition();

        if (oldName.isNotEmpty && newName.isNotEmpty && oldName != newName) {
          renames.add(TextReplacement(tokenInfo.range, newName));
        } else {
          renames.add(TextReplacement(range, insertedTextSegment));
        }
        tokenDiff += diff;
      } else {
        others.add(TextReplacement(range, insertedTextSegment));
        tokenDiff += insertedTextSegment.length - change.originalLength;
      }
    }

    if (oldName == null ||
        newName == null ||
        position == null ||
        oldName.isEmpty ||
        newName.isEmpty ||
        oldName == newName) {
      return null;
    }

    if (!_isFullWordMatch(wordDefinition, oldName)) {
      return null;
    }
    if (!_isFullWordMatch(wordDefinition, newName)) {
      return null;
    }

    return RenameEdits(
      renames: RenameEditsRenames(
          edits: renames, position: position, oldName: oldName, newName: newName),
      others: RenameEditsOthers(edits: others),
    );
  }

  _TokenInfo getTokenAtPosition(dynamic textModel, Position position) {
    final dynamic tokenization = textModel.tokenization as dynamic;
    tokenization.tokenizeIfCheap(position.lineNumber);
    final dynamic tokens = tokenization.getLineTokens(position.lineNumber);
    final int idx = tokens.findTokenIndexAtOffset(position.column - 1) as int;
    return _TokenInfo(
      tokens.getStandardTokenType(idx) as int,
      Range(position.lineNumber, 1 + (tokens.getStartOffset(idx) as int),
          position.lineNumber, 1 + (tokens.getEndOffset(idx) as int)),
    );
  }
}

bool _isFullWordMatch(dynamic wordDefinition, String text) {
  try {
    (wordDefinition as dynamic).lastIndex = 0;
    final dynamic match = (wordDefinition as dynamic).exec(text);
    if (match == null) {
      return false;
    }
    final int index = match.index as int;
    final int end = match.end as int;
    return index == 0 && (end - index) == text.length;
  } catch (_) {
    if (wordDefinition is RegExp) {
      final RegExpMatch? m = wordDefinition.firstMatch(text);
      return m != null && m.start == 0 && m.end == text.length;
    }
    rethrow;
  }
}

/// 1:1: `class EditorState`.
class EditorState {
  EditorState._(this._editor, this._versionId);

  static EditorState? create(dynamic codeEditorService, dynamic textModel) {
    final dynamic editor = (codeEditorService as dynamic).getFocusedCodeEditor();
    if (editor == null) {
      return null;
    }
    if (!identical(editor.getModel(), textModel)) {
      return null;
    }
    return EditorState._(editor, textModel.getVersionId() as int);
  }

  final dynamic _editor;
  final int _versionId;

  bool equals(EditorState? other) {
    if (other == null) {
      return false;
    }
    return identical(_editor, other._editor) && _versionId == other._versionId;
  }
}

/// 1:1: `class RenameSymbolRunnable`.
class RenameSymbolRunnable {
  RenameSymbolRunnable(
    dynamic languageFeaturesService,
    ICommandServiceType commandService,
    String requestUuid,
    dynamic textModel,
    EditorState state,
    Position position,
    String newName,
    IRange? lastSymbolRename,
    String? oldName,
  )   : _commandService = commandService,
        _requestUuid = requestUuid,
        _textModel = textModel,
        _state = state,
        _cancellationTokenSource = CancellationTokenSource() {
    if (lastSymbolRename == null || oldName == null) {
      _promise = _rawRename(
          (languageFeaturesService as dynamic).renameProvider,
          textModel,
          position,
          newName,
          _cancellationTokenSource.token);
    } else {
      _promise = _sendNesRenameRequest(
          textModel, position, oldName, newName, lastSymbolRename);
    }
  }

  final ICommandServiceType _commandService;
  final String _requestUuid;
  final dynamic _textModel;
  final EditorState _state;
  final CancellationTokenSource _cancellationTokenSource;
  late final Future<Map<String, Object?>> _promise;
  Map<String, Object?>? _result;

  String get requestUuid => _requestUuid;

  bool isValid(dynamic codeEditorService) {
    return _state.equals(EditorState.create(codeEditorService, _textModel));
  }

  void cancel() {
    _cancellationTokenSource.cancel();
  }

  Future<int> getCount() async {
    if (_cancellationTokenSource.token.isCancellationRequested) {
      return 0;
    }
    final Map<String, Object?>? result = await getResult();
    if (result == null || _cancellationTokenSource.token.isCancellationRequested) {
      return 0;
    }
    return (result['edits'] as List<Object?>).length;
  }

  Future<Map<String, Object?>?> getWorkspaceEdit() {
    return getResult();
  }

  Future<Map<String, Object?>?> getResult() async {
    if (_cancellationTokenSource.token.isCancellationRequested) {
      return null;
    }
    if (_result == null) {
      _result = await _promise;
    }
    final Map<String, Object?>? result = _result;
    if (result != null &&
        (result['rejectReason'] != null ||
            _cancellationTokenSource.token.isCancellationRequested)) {
      return null;
    }
    return result;
  }

  Future<Map<String, Object?>> _sendNesRenameRequest(
    dynamic textModel,
    Position position,
    String oldName,
    String newName,
    IRange? lastSymbolRename,
  ) async {
    try {
      final dynamic result = await _commandService.executeCommand(
        'github.copilot.nes.postRename',
        <Object?>[
          textModel.uri,
          position,
          oldName,
          newName,
          lastSymbolRename,
        ],
      );
      if (result == null) {
        return <String, Object?>{'rejectReason': 'Rename failed', 'edits': <Object?>[]};
      }
      final List<Object?> edits = <Object?>[];
      for (final dynamic item in (result as List<Object?>)) {
        for (final dynamic change in (item.changes as List<Object?>)) {
          final dynamic range = change.range;
          final Range r = Range(
              (range.start.line as int) + 1,
              (range.start.character as int) + 1,
              (range.end.line as int) + 1,
              (range.end.character as int) + 1);
          edits.add(ResourceTextEdit(item.file as URI,
              TextReplacement(r, (change.newText as String?) ?? newName)));
        }
      }
      return <String, Object?>{'edits': edits};
    } catch (_) {
      return <String, Object?>{'rejectReason': 'Rename failed', 'edits': <Object?>[]};
    }
  }
}

/// 1:1: `export class RenameSymbolProcessor`.
class RenameSymbolProcessor extends Disposable {
  RenameSymbolProcessor(
    ICommandServiceType commandService,
    dynamic languageFeaturesService,
    dynamic languageConfigurationService,
    dynamic bulkEditService,
    dynamic renameSymbolTrackerService,
    dynamic codeEditorService,
  )   : _commandService = commandService,
        _languageFeaturesService = languageFeaturesService,
        _languageConfigurationService = languageConfigurationService,
        _renameSymbolTrackerService = renameSymbolTrackerService,
        _codeEditorService = codeEditorService {
    register(CommandsRegistry.registerCommand(renameSymbolCommandId,
        (dynamic accessor, List<Object?> args) async {
      final dynamic source = args[0];
      final dynamic renameRunnable = args.length > 1 ? args[1] : null;
      if (renameRunnable == null || !(renameRunnable as dynamic).isValid(_codeEditorService)) {
        return null;
      }
      try {
        final Map<String, Object?>? workspaceEdit =
            await (renameRunnable as dynamic).getWorkspaceEdit()
                as Map<String, Object?>?;
        if (workspaceEdit == null) {
          return null;
        }
        (bulkEditService as dynamic).apply(workspaceEdit, <String, Object?>{'reason': source});
      } finally {
        if (identical(_renameRunnable, renameRunnable)) {
          _renameRunnable = null;
        }
      }
      return null;
    }));
  }

  final ICommandServiceType _commandService;
  final dynamic _languageFeaturesService;
  final dynamic _languageConfigurationService;
  final dynamic _renameSymbolTrackerService;
  final dynamic _codeEditorService;
  final RenameInferenceEngine _renameInferenceEngine = RenameInferenceEngine();
  RenameSymbolRunnable? _renameRunnable;

  Future<InlineSuggestionItem> proposeRenameRefactoring(dynamic textModel,
      InlineSuggestionItem suggestItem, InlineCompletionContextWithoutUuid context) async {
    final dynamic suggestAction = suggestItem.action;
    if (!suggestItem.supportsRename ||
        suggestAction == null ||
        (suggestAction as dynamic).kind != 'edit' ||
        context.selectedSuggestionInfo != null) {
      return suggestItem;
    }

    if (!hasProvider((_languageFeaturesService as dynamic).renameProvider,
        textModel)) {
      return suggestItem;
    }

    final EditorState? state =
        EditorState.create(_codeEditorService, textModel);
    if (state == null) {
      return suggestItem;
    }

    final int start = DateTime.now().millisecondsSinceEpoch;
    final TextReplacement edit = (suggestAction as dynamic).textReplacement as TextReplacement;
    final dynamic languageConfiguration = (_languageConfigurationService as dynamic)
        .getLanguageConfiguration(textModel.getLanguageId());
    final dynamic wordDefinition = languageConfiguration.wordDefinition;

    // Check synchronously if a rename is possible.
    final RenameEdits? edits = _renameInferenceEngine.inferRename(
        textModel, edit.range, edit.text, wordDefinition);
    if (edits == null || edits.renames.edits.isEmpty) {
      return suggestItem;
    }

    final String oldName = edits.renames.oldName;
    final String newName = edits.renames.newName;
    final Position position = edits.renames.position;
    final List<TextReplacement> renameEdits = edits.renames.edits;

    final dynamic trackedWord =
        (_renameSymbolTrackerService as dynamic).trackedWord.get();
    IRange? lastSymbolRename;
    if (trackedWord != null &&
        identical(trackedWord.model, textModel) &&
        trackedWord.originalWord == oldName &&
        trackedWord.currentWord == newName) {
      lastSymbolRename = trackedWord.currentRange as IRange;
    }

    // Check asynchronously if a rename is possible.
    bool timedOut = false;
    final PrepareNesRenameResult? check =
        await raceTimeout<PrepareNesRenameResult>(
      checkRenamePrecondition(
          suggestItem, textModel, position, oldName, newName, lastSymbolRename),
      100,
      () {
        timedOut = true;
      },
    );
    final bool renamePossible =
        isRenamePossible(suggestItem, check, state, textModel);

    suggestItem.setRenameProcessingInfo(RenameInfo(
      createdRename: renamePossible,
      duration: DateTime.now().millisecondsSinceEpoch - start,
      timedOut: timedOut,
      droppedOtherEdits: renamePossible ? edits.others.edits.length : null,
      droppedRenameEdits: renamePossible ? renameEdits.length - 1 : null,
    ));

    if (!renamePossible) {
      return suggestItem;
    }

    // Prepare the rename edits.
    if (_renameRunnable == null) {
      _renameRunnable = RenameSymbolRunnable(
        _languageFeaturesService,
        _commandService,
        suggestItem.requestUuid,
        textModel,
        state,
        position,
        newName,
        lastSymbolRename,
        lastSymbolRename != null ? oldName : null,
      );
    }

    final TextModelEditSource source = EditSources.inlineCompletionAccept(
      nes: suggestItem.isInlineEdit,
      requestUuid: suggestItem.requestUuid,
      providerId: suggestItem.source.provider.providerId,
      languageId: textModel.getLanguageId() as String,
      correlationId: suggestItem.getSourceCompletion().correlationId,
    );
    final Map<String, Object?> command = <String, Object?>{
      'id': renameSymbolCommandId,
      'title': localize('rename', 'Rename'),
      'arguments': <Object?>[source, _renameRunnable],
    };
    final InlineSuggestAlternativeAction alternativeAction =
        InlineSuggestAlternativeAction(
      label: localize('rename', 'Rename'),
      icon: ThemeIcon('replace-all'),
      command: command,
      count: _renameRunnable!.getCount(),
    );
    final IInlineSuggestDataActionEdit renameAction = IInlineSuggestDataActionEdit(
      range: renameEdits[0].range,
      insertText: renameEdits[0].text,
      snippetInfo: (suggestItem as dynamic).snippetInfo as dynamic,
      alternativeAction: alternativeAction,
      uri: textModel.uri,
    );

    final TextModelValueReference ref =
        TextModelValueReference.snapshot(textModel);
    return InlineSuggestionItem.create(
        suggestItem.withAction(renameAction), ref, false);
  }

  Future<PrepareNesRenameResult> checkRenamePrecondition(
    InlineSuggestionItem suggestItem,
    dynamic textModel,
    Position position,
    String oldName,
    String newName,
    IRange? lastSymbolRename,
  ) async {
    final PrepareNesRenameResult no =
        PrepareNesRenameResult(canRename: RenameKind.no, timedOut: false);
    try {
      final dynamic result = await _commandService.executeCommand(
        'github.copilot.nes.prepareRename',
        <Object?>[
          textModel.uri,
          position,
          oldName,
          newName,
          suggestItem.requestUuid,
          lastSymbolRename,
        ],
      );
      if (result == null) {
        return no;
      } else if (result is String) {
        final String canRename = RenameKind.fromString(result);
        if (canRename == RenameKind.yes || canRename == RenameKind.maybe) {
          return PrepareNesRenameResult(
              canRename: canRename, oldName: oldName, onOldState: false);
        } else {
          return PrepareNesRenameResult(canRename: canRename, timedOut: false);
        }
      } else if (result is PrepareNesRenameResult) {
        return result;
      } else {
        return no;
      }
    } catch (_) {
      return no;
    }
  }

  bool isRenamePossible(InlineSuggestionItem suggestItem,
      PrepareNesRenameResult? check, EditorState state, dynamic textModel) {
    if (check == null || check.canRename == RenameKind.no) {
      return false;
    }
    if (!state.equals(EditorState.create(_codeEditorService, textModel))) {
      return false;
    }
    if (_renameRunnable == null) {
      return true;
    }
    if (_renameRunnable!.requestUuid == suggestItem.requestUuid) {
      return false;
    } else {
      _renameRunnable!.cancel();
      _renameRunnable = null;
      return true;
    }
  }
}