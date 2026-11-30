// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/section_headers/browser/sectionHeaders.ts
// (220 lines) @bfbf12b. Translated 1:1. Do not refactor.
//
// Adaptations:
//   - `ICodeEditor` / `ITextModel` / worker / decoration accessor are erased
//     dynamic carriers, matching the port's contribution convention.
//   - TS `model.isDisposed()` -> `isModelDisposed()` in this port (with an
//     `isDisposed` fallback for other model implementations).
//   - `Object.values(this.currentOccurrences)` -> `currentOccurrences.values`.
//   - `registerEditorContribution` at module level is kept; tests construct
//     [SectionHeaderDetector] directly.
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart' show RunOnceScheduler;
import '../../../../base/common/lifecycle.dart'
    show Disposable, IDisposable;
import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation, registerEditorContribution;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/encoded_token_attributes.dart' show StandardTokenType;
import '../../../common/languages/language_configuration.dart'
    show FoldingRules;
import '../../../common/languages/language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry;
import '../../../common/model.dart'
    show
        MinimapPosition,
        MinimapSectionHeaderStyle,
        TrackedRangeStickiness;
import '../../../common/model/text_model.dart'
    show
        IModelDecorationMinimapOptions,
        IModelDecorationOptions,
        IModelDeltaDecoration,
        ModelDecorationOptions;
import '../../../common/services/find_section_headers.dart'
    show FindSectionHeaderOptions, SectionHeader;

/// 1:1: `interface SectionHeaderOccurrence`.
class SectionHeaderOccurrence {
  SectionHeaderOccurrence(this.sectionHeader, this.decorationId);

  final SectionHeader sectionHeader;
  final String decorationId;
}

/// 1:1: `function decoration(sectionHeader)`.
IModelDeltaDecoration _decoration(SectionHeader sectionHeader) {
  return IModelDeltaDecoration(
    sectionHeader.range,
    ModelDecorationOptions.createDynamic(IModelDecorationOptions(
      description: 'section-header',
      stickiness: TrackedRangeStickiness.GrowsOnlyWhenTypingAfter,
      collapseOnReplaceEdit: true,
      minimap: IModelDecorationMinimapOptions(
        position: MinimapPosition.Inline,
        sectionHeaderStyle: sectionHeader.hasSeparatorLine
            ? MinimapSectionHeaderStyle.Underlined
            : MinimapSectionHeaderStyle.Normal,
        sectionHeaderText: sectionHeader.text,
      ),
    )),
  );
}

/// `model.isDisposed()` helper: the port's TextModel exposes
/// `isModelDisposed()`; other implementations may expose `isDisposed()`.
bool _isModelDisposed(Object model) {
  final dynamic m = model;
  try {
    return m.isModelDisposed() as bool;
  } on NoSuchMethodError {
    try {
      return m.isDisposed() as bool;
    } on NoSuchMethodError {
      return false;
    }
  }
}

/// 1:1: `class SectionHeaderDetector extends Disposable implements
/// IEditorContribution`.
class SectionHeaderDetector extends Disposable {
  static const String ID = 'editor.sectionHeaderDetector';

  final Object _editor;
  final ILanguageConfigurationServiceForRegistry _languageConfigurationService;
  final Object _editorWorkerService;

  FindSectionHeaderOptions? options;
  Object? decorations;
  late RunOnceScheduler computeSectionHeaders;
  Object? computePromise;
  Map<String, SectionHeaderOccurrence> currentOccurrences =
      <String, SectionHeaderOccurrence>{};

  SectionHeaderDetector(
    this._editor,
    this._languageConfigurationService,
    this._editorWorkerService,
  ) : super() {
    decorations = (_editor as dynamic).createDecorationsCollection();

    options = createOptions((_editor as dynamic).getOption(EditorOption.minimap));
    computePromise = null;
    currentOccurrences = <String, SectionHeaderOccurrence>{};

    register(((_editor as dynamic).onDidChangeModel((dynamic e) {
      currentOccurrences = <String, SectionHeaderOccurrence>{};
      options = createOptions(
          (_editor as dynamic).getOption(EditorOption.minimap));
      stop();
      computeSectionHeaders.schedule(0);
    }) as IDisposable));

    register(((_editor as dynamic).onDidChangeModelLanguage((dynamic e) {
      currentOccurrences = <String, SectionHeaderOccurrence>{};
      options = createOptions(
          (_editor as dynamic).getOption(EditorOption.minimap));
      stop();
      computeSectionHeaders.schedule(0);
    }) as IDisposable));

    register(_languageConfigurationService.onDidChange((dynamic e) {
      final dynamic event = e;
      final Object? editorModel = (_editor as dynamic).getModel();
      final String? editorLanguageId = editorModel == null
          ? null
          : (editorModel as dynamic).getLanguageId() as String?;
      if (editorLanguageId != null &&
          editorLanguageId.isNotEmpty &&
          (event.affects(editorLanguageId) as bool)) {
        currentOccurrences = <String, SectionHeaderOccurrence>{};
        options = createOptions(
            (_editor as dynamic).getOption(EditorOption.minimap));
        stop();
        computeSectionHeaders.schedule(0);
      }
    }));

    register(((_editor as dynamic).onDidChangeConfiguration((dynamic e) {
      final dynamic event = e;
      if (options != null &&
          !(event.hasChanged(EditorOption.minimap) as bool)) {
        return;
      }

      options = createOptions(
          (_editor as dynamic).getOption(EditorOption.minimap));

      // Remove any links (for the getting disabled case)
      updateDecorations(<SectionHeader>[]);

      // Stop any computation (for the getting disabled case)
      stop();

      // Start computing (for the getting enabled case)
      computeSectionHeaders.schedule(0);
    }) as IDisposable));

    register(((_editor as dynamic).onDidChangeModelContent((dynamic e) {
      computeSectionHeaders.schedule();
    }) as IDisposable));

    register(((_editor as dynamic).onDidChangeModelTokens((dynamic e) {
      if (!computeSectionHeaders.isScheduled()) {
        computeSectionHeaders.schedule(1000);
      }
    }) as IDisposable));

    computeSectionHeaders = register(RunOnceScheduler(() {
      findSectionHeaders();
    }, 250));

    computeSectionHeaders.schedule(0);
  }

  /// 1:1: `private createOptions(minimap)`
  FindSectionHeaderOptions? createOptions(Object? minimap) {
    if (minimap == null || !((_editor as dynamic).hasModel() as bool)) {
      return null;
    }

    final dynamic model = (_editor as dynamic).getModel();
    final String languageId = model.getLanguageId() as String;
    if (languageId.isEmpty) {
      return null;
    }

    final dynamic configuration =
        _languageConfigurationService.getLanguageConfiguration(languageId);
    final dynamic commentsConfiguration = configuration.comments;
    final dynamic foldingRules = configuration.foldingRules;

    if (commentsConfiguration == null &&
        (foldingRules == null || foldingRules.markers == null)) {
      return null;
    }

    final dynamic minimapOptions = minimap;
    return FindSectionHeaderOptions(
      foldingRules: foldingRules as FoldingRules?,
      markSectionHeaderRegex: minimapOptions.markSectionHeaderRegex as String,
      blockCommentStartToken:
          commentsConfiguration?.blockCommentStartToken as String?,
      blockCommentEndToken:
          commentsConfiguration?.blockCommentEndToken as String?,
      findMarkSectionHeaders: minimapOptions.showMarkSectionHeaders as bool,
      findRegionSectionHeaders:
          minimapOptions.showRegionSectionHeaders as bool,
    );
  }

  /// 1:1: `private findSectionHeaders()`
  void findSectionHeaders() {
    final FindSectionHeaderOptions? currentOptions = options;
    final bool searchDisabled = currentOptions == null ||
        (!currentOptions.findMarkSectionHeaders &&
            !currentOptions.findRegionSectionHeaders);
    if (!((_editor as dynamic).hasModel() as bool) || searchDisabled) {
      return;
    }

    final dynamic model = (_editor as dynamic).getModel();
    if (_isModelDisposed(model) ||
        (model.isTooLargeForSyncing() as bool)) {
      return;
    }

    final int modelVersionId = model.getVersionId() as int;
    (_editorWorkerService as dynamic)
        .findSectionHeaders(model.uri, currentOptions)
        .then((dynamic sectionHeaders) {
      if (_isModelDisposed(model) ||
          (model.getVersionId() as int) != modelVersionId) {
        // model changed in the meantime
        return;
      }
      updateDecorations(
          List<SectionHeader>.from(sectionHeaders as List<Object?>));
    });
  }

  /// 1:1: `private updateDecorations(sectionHeaders)`
  void updateDecorations(List<SectionHeader> sectionHeaders) {
    final dynamic model = (_editor as dynamic).getModel();
    if (model != null) {
      // Remove all section headers that should be in comments and are not in comments
      sectionHeaders = sectionHeaders.where((SectionHeader sectionHeader) {
        if (!sectionHeader.shouldBeInComments) {
          return true;
        }
        final dynamic validRange = model.validateRange(sectionHeader.range);
        final dynamic tokens =
            (model as dynamic).tokenization.getLineTokens(
                validRange.startLineNumber as int);
        final int idx =
            tokens.findTokenIndexAtOffset(validRange.startColumn - 1) as int;
        final int tokenType = tokens.getStandardTokenType(idx) as int;

        final String languageIdAtPosition = model.getLanguageIdAtPosition(
            validRange.startLineNumber as int, validRange.startColumn as int);
        final String tokenLanguageId = tokens.getLanguageId(idx) as String;
        return (tokenLanguageId == languageIdAtPosition &&
            tokenType == StandardTokenType.comment);
      }).toList();
    }

    final List<String> oldDecorations = currentOccurrences.values
        .map((SectionHeaderOccurrence occurrence) => occurrence.decorationId)
        .toList();
    final List<IModelDeltaDecoration> newDecorations = sectionHeaders
        .map((SectionHeader sectionHeader) => _decoration(sectionHeader))
        .toList();

    (_editor as dynamic).changeDecorations((Object changeAccessor) {
      final dynamic accessor = changeAccessor;
      final List<Object?> decorations =
          (accessor.deltaDecorations(oldDecorations, newDecorations) as List)
              .cast<Object?>();

      currentOccurrences = <String, SectionHeaderOccurrence>{};
      for (int i = 0, len = decorations.length; i < len; i++) {
        final SectionHeaderOccurrence occurrence = SectionHeaderOccurrence(
            sectionHeaders[i], decorations[i] as String);
        currentOccurrences[occurrence.decorationId] = occurrence;
      }
    });
  }

  /// 1:1: `private stop()`
  void stop() {
    computeSectionHeaders.cancel();
    if (computePromise != null) {
      (computePromise as dynamic).cancel();
      computePromise = null;
    }
  }

  @override
  void dispose() {
    super.dispose();
    stop();
    (decorations as dynamic).clear();
  }
}

// 1:1: module-level registration (exposed as a function in Dart).
void registerSectionHeaders() {
  registerEditorContribution(SectionHeaderDetector.ID, SectionHeaderDetector,
      EditorContributionInstantiation.AfterFirstRender);
}
