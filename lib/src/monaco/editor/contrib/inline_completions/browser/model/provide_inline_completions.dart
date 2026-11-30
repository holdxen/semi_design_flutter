// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/model/
//   provideInlineCompletions.ts @bfbf12b (694 lines). Translated 1:1.
// Do not refactor.
//
// Adaptations:
//   - The erased `ITextModel` / tokenization surface is consumed through
//     `dynamic` (`getWordAtPosition`, `getLineMaxColumn`, `getLineContent`,
//     `tokenization.tokenizeLinesAt`), matching the repo's erased-interface
//     convention. `closeBrackets` is exercised only when a language
//     configuration service is supplied.
//   - `isDefined(x)` -> `_isDefined` over the nullable list elements.
//   - `InlineCompletion.insertText` carries `string` / `InlineCompletionSnippet`.
//   - `provider.handleX?.()` -> nullable callback `?.call(...)`.
// ---------------------------------------------------------------------------

import '../../../../../base/common/async.dart' show AsyncIterableProducer;
import '../../../../../base/common/cache.dart' show CachedFunction;
import '../../../../../base/common/cancellation.dart'
    show CancellationToken, CancellationTokenSource;
import '../../../../../base/common/collections.dart' show groupByMap;
import '../../../../../base/common/errors.dart'
    show BugIndicatingError, onUnexpectedExternalError;
import '../../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../../../base/common/uri.dart' show URI;
import '../../../../../base/common/uuid.dart' show prefixedUuid;
import '../../../../../platform/commands/common/commands.dart'
    show ICommandServiceType;
import '../../../../common/core/edits/string_edit.dart' show StringReplacement;
import '../../../../common/core/edits/text_edit.dart' show TextReplacement;
import '../../../../common/core/position.dart' show IPosition, Position;
import '../../../../common/core/range.dart' show Range;
import '../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../common/languages.dart'
    show
        IInlineCompletionHint,
        InlineCompletion,
        InlineCompletions,
        InlineCompletionsDisposeReason,
        InlineCompletionsProvider,
        InlineCompletionContext,
        InlineCompletionContextWithoutUuid,
        InlineCompletionEndOfLifeReason,
        InlineCompletionProviderGroupId,
        InlineCompletionSnippet,
        LifetimeSummary,
        PartialAcceptInfo,
        ProviderId;
import '../../../../common/model/bracketPairsTextModelPart/fix_brackets.dart'
    show fixBracketsInLine;
import '../../../../common/text_model_edit_source.dart' show EditDeltaInfo;
import '../../../snippet/browser/snippet_parser.dart' show SnippetParser, Text;
import '../utils.dart' show ErrorResult, getReadonlyEmptyArray;
import '../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show InlineCompletionViewData, InlineCompletionViewKind;
import '../../../inlineCompletions/browser/model/edit_kind.dart' show InlineSuggestionEditKind;
import './graph.dart' show DirectedGraph;
import '../../../inlineCompletions/browser/model/inline_completion_is_visible.dart'
    show ITextModelForInlineCompletionIsVisible, inlineCompletionIsVisible;
import '../../../inlineCompletions/browser/model/inline_suggest_alternative_action.dart'
    show InlineSuggestAlternativeAction;

/// 1:1: `export type InlineSuggestSku = { type; plan }`.
class InlineSuggestSku {
  InlineSuggestSku({required this.type, required this.plan});

  final String type;
  final String plan;
}

/// 1:1: `export type InlineSuggestRequestInfo`.
class InlineSuggestRequestInfo {
  InlineSuggestRequestInfo({
    required this.startTime,
    required this.editorType,
    required this.languageId,
    required this.reason,
    required this.typingInterval,
    required this.typingIntervalCharacterCount,
    required this.availableProviders,
    this.sku,
  });

  final int startTime;
  final String editorType;
  final String languageId;
  final String reason;
  final int typingInterval;
  final int typingIntervalCharacterCount;
  final List<ProviderId> availableProviders;
  final InlineSuggestSku? sku;
}

/// 1:1: `export type InlineSuggestProviderRequestInfo`.
class InlineSuggestProviderRequestInfo {
  InlineSuggestProviderRequestInfo({required this.startTime, required this.endTime});

  final int startTime;
  final int endTime;
}

/// 1:1: `export type PartialAcceptance`.
class PartialAcceptance {
  PartialAcceptance({
    required this.characters,
    required this.count,
    required this.ratio,
  });

  int characters;
  int count;
  double ratio;
}

/// 1:1: `export type RenameInfo`.
class RenameInfo {
  RenameInfo({
    required this.createdRename,
    required this.duration,
    this.timedOut,
    this.droppedOtherEdits,
    this.droppedRenameEdits,
  });

  final bool createdRename;
  final int duration;
  final bool? timedOut;
  final int? droppedOtherEdits;
  final int? droppedRenameEdits;
}

/// 1:1: `export type InlineSuggestViewData`.
class InlineSuggestViewData {
  InlineSuggestViewData({required this.editorType, this.renderData, this.viewKind});

  final String editorType;
  InlineCompletionViewData? renderData;
  String? viewKind;
}

/// 1:1: `export type IInlineSuggestDataAction`.
abstract class IInlineSuggestDataAction {
  String get kind;
}

/// 1:1: `export interface IInlineSuggestDataActionEdit`.
class IInlineSuggestDataActionEdit extends IInlineSuggestDataAction {
  IInlineSuggestDataActionEdit({
    required this.range,
    required this.insertText,
    required this.snippetInfo,
    required this.uri,
    required this.alternativeAction,
  });

  final Range range;
  final String insertText;
  final SnippetInfo? snippetInfo;
  final URI? uri;
  final InlineSuggestAlternativeAction? alternativeAction;

  @override
  String get kind => 'edit';
}

/// 1:1: `export interface IInlineSuggestDataActionJumpTo`.
class IInlineSuggestDataActionJumpTo extends IInlineSuggestDataAction {
  IInlineSuggestDataActionJumpTo({required this.position, required this.uri});

  final Position position;
  final URI? uri;

  @override
  String get kind => 'jumpTo';
}

/// 1:1: `export interface IInlineCompletionProviderResult`.
class IInlineCompletionProviderResult {
  IInlineCompletionProviderResult({
    required this.contextWithUuid,
    required this.lists,
    required this.cancelAndDispose,
    required bool Function() didAllProvidersReturn,
  }) : _didAllProvidersReturn = didAllProvidersReturn;

  bool get didAllProvidersReturn => _didAllProvidersReturn();

  final bool Function() _didAllProvidersReturn;
  final InlineCompletionContext contextWithUuid;
  final void Function(InlineCompletionsDisposeReason reason) cancelAndDispose;
  final AsyncIterableProducer<InlineSuggestionList?> lists;
}

bool _isDefined(Object? value) => value != null;

/// 1:1: `export function provideInlineCompletions`.
IInlineCompletionProviderResult provideInlineCompletions(
  List<InlineCompletionsProvider> providers,
  Position position,
  dynamic model,
  InlineCompletionContextWithoutUuid context,
  InlineSuggestRequestInfo requestInfo, [
  Object? languageConfigurationService,
]) {
  final String requestUuid = prefixedUuid('icr');

  final CancellationTokenSource cancellationTokenSource =
      CancellationTokenSource();
  InlineCompletionsDisposeReason? cancelReason;

  final InlineCompletionContext contextWithUuid =
      context.withRequestUuid(requestUuid);

  final Range defaultReplaceRange = getDefaultRange(position, model);

  final Map<String?, List<InlineCompletionsProvider>> providersByGroupId =
      groupByMap<InlineCompletionProviderGroupId?, InlineCompletionsProvider>(
          providers, (InlineCompletionsProvider p) => p.groupId);
  final DirectedGraph<InlineCompletionsProvider> yieldsToGraph =
      DirectedGraph.from<InlineCompletionsProvider>(providers,
          (InlineCompletionsProvider p) {
    final List<InlineCompletionsProvider> out = <InlineCompletionsProvider>[];
    final List<String>? yields = p.yieldsToGroupIds;
    if (yields != null) {
      for (final String groupId in yields) {
        out.addAll(providersByGroupId[groupId] ??
            const <InlineCompletionsProvider>[]);
      }
    }
    return out;
  });
  final Map<String, dynamic> cycleResult = yieldsToGraph.removeCycles();
  final List<InlineCompletionsProvider> foundCycles =
      (cycleResult['foundCycles'] as List<InlineCompletionsProvider>);
  if (foundCycles.isNotEmpty) {
    onUnexpectedExternalError(Exception(
        'Inline completions: cyclic yield-to dependency detected.'
        ' Path: ${foundCycles.map((InlineCompletionsProvider s) => s.toString()).join(' -> ')}'));
  }

  int runningCount = 0;

  late final CachedFunction<InlineCompletionsProvider,
      Future<InlineSuggestionList?>> queryProvider;
  queryProvider = CachedFunction(
      (InlineCompletionsProvider provider) async {
    try {
      runningCount++;
      if (cancellationTokenSource.token.isCancellationRequested) {
        return null;
      }

      final List<InlineCompletionsProvider> yieldsTo =
          yieldsToGraph.getOutgoing(provider);
      for (final InlineCompletionsProvider p in yieldsTo) {
        // We know there is no cycle, so no recursion here.
        final InlineSuggestionList? result = await queryProvider.get(p);
        if (result != null) {
          for (final InlineCompletion item in result.inlineSuggestions.items) {
            if ((item.isInlineEdit ?? false) ||
                (!(item.insertText is String) && item.insertText != null)) {
              return null;
            }
            if (item.insertText != null) {
              final TextReplacement t = TextReplacement(
                  Range.lift(item.range) ?? defaultReplaceRange,
                  item.insertText as String);
              if (inlineCompletionIsVisible(t, null,
                  model as ITextModelForInlineCompletionIsVisible, position)) {
                return null;
              }
            }
            // else: inline completion is not visible, so lets not block
          }
        }
      }

      InlineCompletions? result;
      final int providerStartTime = DateTime.now().millisecondsSinceEpoch;
      try {
        result = await provider.provideInlineCompletions!(
            model, position, contextWithUuid, cancellationTokenSource.token);
      } catch (e) {
        onUnexpectedExternalError(e);
        return null;
      }
      final int providerEndTime = DateTime.now().millisecondsSinceEpoch;

      if (result == null) {
        return null;
      }

      final List<InlineSuggestData> data = <InlineSuggestData>[];
      final InlineSuggestionList list = InlineSuggestionList(result, data, provider);
      list.addRef();
      runWhenCancelled(cancellationTokenSource.token, () {
        list.removeRef(cancelReason);
      });
      if (cancellationTokenSource.token.isCancellationRequested) {
        return null; // The list is disposed now, so we cannot return the items!
      }

      for (final InlineCompletion item in result.items) {
        final Object? r = toInlineSuggestData(
          item,
          list,
          defaultReplaceRange,
          model,
          languageConfigurationService,
          contextWithUuid,
          requestInfo,
          InlineSuggestProviderRequestInfo(
              startTime: providerStartTime, endTime: providerEndTime),
        );
        if (r is ErrorResult) {
          r.logError();
          continue;
        }
        data.add(r as InlineSuggestData);
      }

      return list;
    } finally {
      runningCount--;
    }
  });

  final AsyncIterableProducer<InlineSuggestionList?> inlineCompletionLists =
      AsyncIterableProducer.fromPromisesResolveOrder<InlineSuggestionList?>(
              providers
                  .map((InlineCompletionsProvider p) =>
                      queryProvider.get(p))
                  .toList())
          .filter(_isDefined);

  return IInlineCompletionProviderResult(
    contextWithUuid: contextWithUuid,
    lists: inlineCompletionLists,
    didAllProvidersReturn: () => runningCount == 0,
    cancelAndDispose: (InlineCompletionsDisposeReason reason) {
      if (cancelReason != null) {
        return;
      }
      cancelReason = reason;
      cancellationTokenSource.dispose(true);
    },
  );
}

/// If the token is eventually cancelled, this will not leak either.
IDisposable runWhenCancelled(CancellationToken token, void Function() callback) {
  if (token.isCancellationRequested) {
    callback();
    return Disposable.none;
  } else {
    late final IDisposable listener;
    listener = token.onCancellationRequested((Object? _) {
      listener.dispose();
      callback();
    });
    return _ToDisposable(() => listener.dispose());
  }
}

class _ToDisposable implements IDisposable {
  _ToDisposable(this._fn);
  final void Function() _fn;
  @override
  void dispose() => _fn();
}

/// 1:1: `function toInlineSuggestData`.
Object? toInlineSuggestData(
  InlineCompletion inlineCompletion,
  InlineSuggestionList source,
  Range defaultReplaceRange,
  dynamic textModel,
  Object? languageConfigurationService,
  InlineCompletionContext context,
  InlineSuggestRequestInfo requestInfo,
  InlineSuggestProviderRequestInfo providerRequestInfo,
) {
  IInlineSuggestDataAction? action;
  final URI? uri = inlineCompletion.uri != null
      ? URI.revive(inlineCompletion.uri)
      : null;

  if (inlineCompletion.jumpToPosition != null) {
    action = IInlineSuggestDataActionJumpTo(
      position: Position.lift(inlineCompletion.jumpToPosition as IPosition),
      uri: uri,
    );
  } else if (inlineCompletion.insertText != null) {
    late String insertText;
    SnippetInfo? snippetInfo;
    Range range = inlineCompletion.range != null
        ? Range.lift(inlineCompletion.range)!
        : defaultReplaceRange;

    final Object? insert = inlineCompletion.insertText;
    if (insert is String) {
      insertText = insert;

      if (languageConfigurationService != null &&
          (inlineCompletion.completeBracketPairs ?? false)) {
        insertText = closeBrackets(
          insertText,
          range.getStartPosition(),
          textModel,
          languageConfigurationService,
        );

        // Modify range depending on if brackets are added or removed.
        final int diff = insertText.length - insert.length;
        if (diff != 0) {
          range = Range(range.startLineNumber, range.startColumn,
              range.endLineNumber, range.endColumn + diff);
        }
      }

      snippetInfo = null;
    } else if (insert is InlineCompletionSnippet) {
      final int preBracketCompletionLength = insert.snippet.length;

      if (languageConfigurationService != null &&
          (inlineCompletion.completeBracketPairs ?? false)) {
        insert.snippet = closeBrackets(
          insert.snippet,
          range.getStartPosition(),
          textModel,
          languageConfigurationService,
        );

        final int diff = insert.snippet.length - preBracketCompletionLength;
        if (diff != 0) {
          range = Range(range.startLineNumber, range.startColumn,
              range.endLineNumber, range.endColumn + diff);
        }
      }

      final snippet = SnippetParser().parse(insert.snippet);

      if (snippet.children.length == 1 && snippet.children[0] is Text) {
        insertText = (snippet.children[0] as Text).value;
        snippetInfo = null;
      } else {
        insertText = snippet.toString();
        snippetInfo = SnippetInfo(snippet: insert.snippet, range: range);
      }
    } else {
      throw Exception('Unexpected insertText: $insert');
    }
    action = IInlineSuggestDataActionEdit(
      range: range,
      insertText: insertText,
      snippetInfo: snippetInfo,
      uri: uri,
      alternativeAction: null,
    );
  } else {
    action = null;
    if (inlineCompletion.hint == null) {
      return ErrorResult.message(
          'Inline completion has no insertText, jumpToPosition nor hint.');
    }
  }

  return InlineSuggestData(
    action,
    inlineCompletion.hint,
    inlineCompletion.additionalTextEdits ?? getReadonlyEmptyArray<Object>(),
    inlineCompletion,
    source,
    context,
    inlineCompletion.isInlineEdit ?? false,
    inlineCompletion.supportsRename ?? false,
    requestInfo,
    providerRequestInfo,
    inlineCompletion.correlationId,
  );
}

/// 1:1: `export interface SnippetInfo`.
class SnippetInfo {
  SnippetInfo({required this.snippet, required this.range});

  final String snippet;
  final Range range;
}

/// 1:1: `export enum InlineCompletionEditorType`.
class InlineCompletionEditorType {
  static const String TextEditor = 'textEditor';
  static const String DiffEditor = 'diffEditor';
  static const String Notebook = 'notebook';

  const InlineCompletionEditorType._();
}

/// 1:1: `export class InlineSuggestData`.
class InlineSuggestData {
  InlineSuggestData(
    this._action,
    this.hint,
    this.additionalTextEdits,
    this.sourceInlineCompletion,
    this.source,
    this.context,
    this.isInlineEdit,
    this.supportsRename,
    this._requestInfo,
    this._providerRequestInfo,
    this._correlationId,
  ) {
    _viewData = InlineSuggestViewData(editorType: _requestInfo.editorType);
  }

  /// 1:1: `createForTest(action, targetUri)`.
  static InlineSuggestData createForTest(
      IInlineSuggestDataAction? action, URI targetUri) {
    final InlineCompletion mockInlineCompletion = InlineCompletion(
      insertText: action is IInlineSuggestDataActionEdit ? action.insertText : '',
      range: action is IInlineSuggestDataActionEdit ? action.range : null,
      isInlineEdit: true,
    );
    final InlineCompletionsProvider mockProvider = InlineCompletionsProvider(
      provideInlineCompletions: (Object model, Object position,
              InlineCompletionContext context, Object token) async =>
          InlineCompletions(items: <InlineCompletion>[]),
      disposeInlineCompletions: (InlineCompletions completions,
          InlineCompletionsDisposeReason reason) {},
    );
    final InlineSuggestionList mockSource = InlineSuggestionList(
      InlineCompletions(items: <InlineCompletion>[mockInlineCompletion]),
      <InlineSuggestData>[],
      mockProvider,
    );
    final InlineCompletionContext mockContext = InlineCompletionContext(
      triggerKind: 1, // InlineCompletionTriggerKind.Explicit
      selectedSuggestionInfo: null,
      requestUuid: 'test-${DateTime.now().millisecondsSinceEpoch}',
      earliestShownDateTime: 0,
      includeInlineCompletions: true,
      includeInlineEdits: false,
      requestIssuedDateTime: DateTime.now().millisecondsSinceEpoch,
    );
    final InlineSuggestRequestInfo mockRequestInfo = InlineSuggestRequestInfo(
      startTime: DateTime.now().millisecondsSinceEpoch,
      sku: null,
      editorType: InlineCompletionEditorType.TextEditor,
      languageId: 'plaintext',
      availableProviders: <ProviderId>[],
      reason: '',
      typingInterval: 0,
      typingIntervalCharacterCount: 0,
    );
    final InlineSuggestProviderRequestInfo mockProviderRequestInfo =
        InlineSuggestProviderRequestInfo(
      startTime: DateTime.now().millisecondsSinceEpoch,
      endTime: DateTime.now().millisecondsSinceEpoch,
    );

    return InlineSuggestData(
      action,
      null,
      <Object>[],
      mockInlineCompletion,
      mockSource,
      mockContext,
      true,
      false,
      mockRequestInfo,
      mockProviderRequestInfo,
      null,
    );
  }

  IInlineSuggestDataAction? _action;
  bool _didShow = false;
  int? _timeUntilShown;
  int? _timeUntilActuallyShown;
  int? _showStartTime;
  int _shownDuration = 0;
  int? _showUncollapsedStartTime;
  int _showUncollapsedDuration = 0;
  String? _notShownReason;
  late InlineSuggestViewData _viewData;
  bool _didReportEndOfLife = false;
  InlineCompletionEndOfLifeReason? _lastSetEndOfLifeReason;
  bool _isPreceeded = false;
  int _partiallyAcceptedCount = 0;
  PartialAcceptance _partiallyAcceptedSinceOriginal =
      PartialAcceptance(characters: 0, ratio: 0, count: 0);
  RenameInfo? _renameInfo;
  InlineSuggestionEditKind? _editKind;

  final IInlineCompletionHint? hint;
  final List<Object> additionalTextEdits;
  final InlineCompletion sourceInlineCompletion;
  final InlineSuggestionList source;
  final InlineCompletionContext context;
  final bool isInlineEdit;
  final bool supportsRename;
  final InlineSuggestRequestInfo _requestInfo;
  final InlineSuggestProviderRequestInfo _providerRequestInfo;
  final String? _correlationId;

  IInlineSuggestDataAction? get action => _action;

  bool get showInlineEditMenu =>
      sourceInlineCompletion.showInlineEditMenu ?? false;

  PartialAcceptance get partialAccepts => _partiallyAcceptedSinceOriginal;

  /// 1:1: `reportInlineEditShown`.
  Future<void> reportInlineEditShown(
    ICommandServiceType commandService,
    String updatedInsertText,
    String viewKind,
    InlineCompletionViewData viewData,
    InlineSuggestionEditKind? editKind,
    int timeWhenShown,
  ) async {
    updateShownDuration(viewKind);

    if (_didShow || _didReportEndOfLife) {
      return;
    }
    addPerformanceMarker('shown');
    _didShow = true;
    _editKind = editKind;
    _viewData.viewKind = viewKind;
    _viewData.renderData = viewData;
    _timeUntilShown = timeWhenShown - _requestInfo.startTime;
    _timeUntilActuallyShown =
        DateTime.now().millisecondsSinceEpoch - _requestInfo.startTime;

    final EditDeltaInfo editDeltaInfo = EditDeltaInfo(
      viewData.lineCountModified.toInt(),
      viewData.lineCountOriginal.toInt(),
      viewData.characterCountModified.toInt(),
      viewData.characterCountOriginal.toInt(),
    );
    source.provider.handleItemDidShow?.call(source.inlineSuggestions,
        sourceInlineCompletion, updatedInsertText, editDeltaInfo);

    final shownCommand = sourceInlineCompletion.shownCommand;
    if (shownCommand != null) {
      await commandService.executeCommand(
          _commandId(shownCommand),
          _commandArguments(shownCommand) ?? <Object?>[]);
    }
  }

  /// 1:1: `reportPartialAccept`.
  void reportPartialAccept(
    int acceptedCharacters,
    PartialAcceptInfo info,
    PartialAcceptance partialAcceptance,
  ) {
    _partiallyAcceptedCount++;
    _partiallyAcceptedSinceOriginal.characters += partialAcceptance.characters;
    _partiallyAcceptedSinceOriginal.ratio = _min(
        _partiallyAcceptedSinceOriginal.ratio +
            (1 - _partiallyAcceptedSinceOriginal.ratio) *
                partialAcceptance.ratio,
        1);
    _partiallyAcceptedSinceOriginal.count += partialAcceptance.count;

    source.provider.handlePartialAccept?.call(
        source.inlineSuggestions,
        sourceInlineCompletion,
        acceptedCharacters,
        info);
  }

  /// 1:1: `reportEndOfLife`.
  void reportEndOfLife([InlineCompletionEndOfLifeReason? reason]) {
    if (_didReportEndOfLife) {
      return;
    }
    _didReportEndOfLife = true;
    reportInlineEditHidden();

    late InlineCompletionEndOfLifeReason r;
    if (reason != null) {
      r = reason;
    } else if (_lastSetEndOfLifeReason != null) {
      r = _lastSetEndOfLifeReason!;
    } else {
      r = InlineCompletionEndOfLifeReason.ignored();
    }

    // A suggestion can only be "rejected" if it was actually shown.
    if (r.kind == 1 /* Rejected */ && !_didShow) {
      r = InlineCompletionEndOfLifeReason.ignored();
    }

    if (r.kind == 1 /* Rejected */ &&
        source.provider.handleRejection != null) {
      source.provider.handleRejection!(
          source.inlineSuggestions, sourceInlineCompletion);
    }

    if (source.provider.handleEndOfLifetime != null) {
      final LifetimeSummary summary = LifetimeSummary(
        requestUuid: context.requestUuid,
        correlationId: _correlationId,
        selectedSuggestionInfo: context.selectedSuggestionInfo != null,
        partiallyAccepted: _partiallyAcceptedCount,
        partiallyAcceptedCountSinceOriginal:
            _partiallyAcceptedSinceOriginal.count,
        partiallyAcceptedRatioSinceOriginal:
            _partiallyAcceptedSinceOriginal.ratio,
        partiallyAcceptedCharactersSinceOriginal:
            _partiallyAcceptedSinceOriginal.characters,
        shown: _didShow,
        shownDuration: _shownDuration,
        shownDurationUncollapsed: _showUncollapsedDuration,
        editKind: _editKind?.toString(),
        preceeded: _isPreceeded,
        timeUntilShown: _timeUntilShown,
        timeUntilActuallyShown: _timeUntilActuallyShown,
        timeUntilProviderRequest:
            _providerRequestInfo.startTime - _requestInfo.startTime,
        timeUntilProviderResponse:
            _providerRequestInfo.endTime - _requestInfo.startTime,
        editorType: _viewData.editorType,
        languageId: _requestInfo.languageId,
        requestReason: _requestInfo.reason,
        viewKind: _viewData.viewKind,
        notShownReason: _notShownReason,
        performanceMarkers: performance.toString(),
        renameCreated: _renameInfo?.createdRename,
        renameDuration: _renameInfo?.duration,
        renameTimedOut: _renameInfo?.timedOut,
        renameDroppedOtherEdits: _renameInfo?.droppedOtherEdits,
        renameDroppedRenameEdits: _renameInfo?.droppedRenameEdits,
        typingInterval: _requestInfo.typingInterval,
        typingIntervalCharacterCount:
            _requestInfo.typingIntervalCharacterCount,
        skuPlan: _requestInfo.sku?.plan,
        skuType: _requestInfo.sku?.type,
        availableProviders: _requestInfo.availableProviders
            .map((ProviderId p) => p.toString())
            .join(','),
      );
      source.provider.handleEndOfLifetime!(source.inlineSuggestions,
          sourceInlineCompletion, r, summary);
    }
  }

  /// 1:1: `setIsPreceeded`.
  void setIsPreceeded(PartialAcceptance partialAccepts) {
    _isPreceeded = true;
    if (_partiallyAcceptedSinceOriginal.characters != 0 ||
        _partiallyAcceptedSinceOriginal.ratio != 0 ||
        _partiallyAcceptedSinceOriginal.count != 0) {
      // Expected {characters:0, rate:0, partialAcceptances:0} before.
    }
    _partiallyAcceptedSinceOriginal = partialAccepts;
  }

  /// 1:1: `setNotShownReason`.
  void setNotShownReason(String reason) {
    _notShownReason ??= reason;
  }

  /// 1:1: `setEndOfLifeReason`.
  void setEndOfLifeReason(InlineCompletionEndOfLifeReason reason) {
    reportInlineEditHidden();
    _lastSetEndOfLifeReason = reason;
  }

  void updateShownDuration(String viewKind) {
    final int timeNow = DateTime.now().millisecondsSinceEpoch;
    if (_showStartTime == null) {
      _showStartTime = timeNow;
    }

    final bool isCollapsed = viewKind == InlineCompletionViewKind.Collapsed;
    if (!isCollapsed && _showUncollapsedStartTime == null) {
      _showUncollapsedStartTime = timeNow;
    }

    if (isCollapsed && _showUncollapsedStartTime != null) {
      _showUncollapsedDuration += timeNow - _showUncollapsedStartTime!;
    }
  }

  void reportInlineEditHidden() {
    if (_showStartTime == null) {
      return;
    }
    final int timeNow = DateTime.now().millisecondsSinceEpoch;
    _shownDuration += timeNow - _showStartTime!;
    _showStartTime = null;

    if (_showUncollapsedStartTime == null) {
      return;
    }
    _showUncollapsedDuration += timeNow - _showUncollapsedStartTime!;
    _showUncollapsedStartTime = null;
  }

  /// 1:1: `setRenameProcessingInfo`.
  void setRenameProcessingInfo(RenameInfo info) {
    if (_renameInfo != null) {
      throw BugIndicatingError('Rename info has already been set.');
    }
    _renameInfo = info;
  }

  /// 1:1: `withAction`.
  InlineSuggestData withAction(IInlineSuggestDataAction action) {
    _action = action;
    return this;
  }

  final InlineSuggestionsPerformance performance = InlineSuggestionsPerformance();

  void addPerformanceMarker(String marker) {
    performance.mark(marker);
  }
}

double _min(num a, num b) => a < b ? a.toDouble() : b.toDouble();

/// Reads `command.id` / `command.arguments` from the erased `Command` carrier.
String _commandId(Object command) {
  final Object? id = (command as dynamic).id;
  if (id is String) {
    return id;
  }
  return '$id';
}

List<Object?>? _commandArguments(Object command) {
  final Object? args = (command as dynamic).arguments;
  if (args is List) {
    return args.cast<Object?>();
  }
  return null;
}

/// 1:1: `class InlineSuggestionsPerformance`.
class InlineSuggestionsPerformance {
  InlineSuggestionsPerformance() {
    markers.add(<String, Object?>{
      'name': 'start',
      'timeStamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  final List<Map<String, Object?>> markers = <Map<String, Object?>>[];

  void mark(String marker) {
    markers.add(<String, Object?>{
      'name': marker,
      'timeStamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  String toString() {
    final List<Map<String, Object?>> deltas = <Map<String, Object?>>[];
    for (int i = 1; i < markers.length; i++) {
      final int delta =
          (markers[i]['timeStamp'] as int) - (markers[i - 1]['timeStamp'] as int);
      deltas.add(<String, Object?>{markers[i]['name'] as String: delta});
    }
    return _jsonEncode(deltas);
  }
}

String _jsonEncode(Object? value) {
  // Local minimal JSON encoder (dart:convert would pull extra import cost here).
  if (value == null) return 'null';
  if (value is num || value is bool) return value.toString();
  if (value is String) return '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
  if (value is List) {
    return '[${value.map(_jsonEncode).join(',')}]';
  }
  if (value is Map) {
    return '{${value.entries.map((MapEntry<Object?, Object?> e) => '${_jsonEncode(e.key.toString())}:${_jsonEncode(e.value)}').join(',')}}';
  }
  return '"$value"';
}

/// A ref counted pointer to the computed `InlineCompletions` and its provider.
class InlineSuggestionList {
  InlineSuggestionList(
    this.inlineSuggestions,
    this.inlineSuggestionsData,
    this.provider,
  );

  final InlineCompletions inlineSuggestions;
  final List<InlineSuggestData> inlineSuggestionsData;
  final InlineCompletionsProvider provider;

  int _refCount = 0;

  void addRef() {
    _refCount++;
  }

  void removeRef([InlineCompletionsDisposeReason? reason]) {
    _refCount--;
    if (_refCount == 0) {
      for (final InlineSuggestData item in inlineSuggestionsData) {
        // Fallback if it has not been called before.
        item.reportEndOfLife();
      }
      provider.disposeInlineCompletions?.call(inlineSuggestions,
          reason ?? InlineCompletionsDisposeReason(InlineCompletionsDisposeReason.other));
    } else if (_refCount < 0) {
      // Invariant: every addRef must be paired with exactly one removeRef.
      onUnexpectedExternalError(BugIndicatingError(
          'InlineSuggestionList (provider=${provider.providerId?.toString()}) refCount went negative ($_refCount) — more removeRef than addRef calls.'));
    }
  }
}

Range getDefaultRange(Position position, dynamic model) {
  final dynamic word = model.getWordAtPosition(position);
  final int maxColumn = model.getLineMaxColumn(position.lineNumber) as int;
  // By default, always replace up until the end of the current line.
  return word != null
      ? Range(position.lineNumber, word.startColumn as int, position.lineNumber,
          maxColumn)
      : Range.fromPositions(position, end: position.withPos(newColumn: maxColumn));
}

String closeBrackets(String text, Position position, dynamic model,
    Object? languageConfigurationService) {
  final String currentLine = model.getLineContent(position.lineNumber) as String;
  final StringReplacement edit = StringReplacement(
      OffsetRange(position.column - 1, currentLine.length), text);

  final dynamic proposedLineTokens = (model.tokenization as dynamic)
      .tokenizeLinesAt(position.lineNumber, <String>[edit.replace(currentLine)]);
  final OffsetRange afterReplace = OffsetRange(
      edit.replaceRange.start, edit.replaceRange.start + edit.newText.length);
  final dynamic textTokens =
      proposedLineTokens == null ? null : proposedLineTokens[0].sliceZeroCopy(afterReplace);
  if (textTokens == null) {
    return text;
  }

  final String fixedText = fixBracketsInLine(
      textTokens as dynamic, languageConfigurationService as dynamic);
  return fixedText;
}