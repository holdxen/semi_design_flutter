// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/format/browser/format.ts (530 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: erased services (IEditorWorkerService, ILanguageFeaturesService,
// ITextModelService, IInstantiationService, ILogService, IAccessibilitySignal-
// Service) and ITextModel/ICodeEditor are called through `dynamic`; TS-side
// command registration at module load becomes [registerFormatCommands].
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart'
    show asArray, isNonEmptyArray;
import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/errors.dart'
    show onUnexpectedExternalError;
import '../../../../base/common/linked_list.dart' show LinkedList;
import '../../../../base/common/types.dart' show assertType;
import '../../../../base/common/uri.dart' show URI;
import '../../../../platform/accessibility_signal/browser/accessibility_signal_service.dart'
    show AccessibilitySignal;
import '../../../../platform/commands/common/commands.dart'
    show CommandsRegistry;
import '../../../../platform/extensions/common/extensions.dart'
    show ExtensionIdentifierSet;
import '../../../../platform/instantiation/common/instantiation.dart'
    show IInstantiationService, ServicesAccessor;
import '../../../browser/editor_browser.dart' show isCodeEditor;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/editor_common.dart' show ScrollType;
import '../../../common/services/language_features.dart'
    show ILanguageFeaturesService;
import '../../editor_state/browser/editor_state.dart'
    show
        CodeEditorStateFlag,
        EditorStateCancellationTokenSource,
        TextModelCancellationTokenSource;
import './formatting_edit.dart' show FormattingEdit;

/// 1:1: `getRealAndSyntheticDocumentFormattersOrdered`.
List<dynamic> getRealAndSyntheticDocumentFormattersOrdered(
  dynamic documentFormattingEditProvider,
  dynamic documentRangeFormattingEditProvider,
  dynamic model,
) {
  final List<dynamic> result = <dynamic>[];
  final ExtensionIdentifierSet seen = ExtensionIdentifierSet();

  // (1) add all document formatters.
  for (final dynamic formatter
      in documentFormattingEditProvider.ordered(model)) {
    result.add(formatter);
    if (formatter.extensionId != null) {
      seen.add(formatter.extensionId);
    }
  }

  // (2) add all range formatter as document formatter (unless the same
  // extension already did that).
  for (final dynamic formatter
      in documentRangeFormattingEditProvider.ordered(model)) {
    if (formatter.extensionId != null) {
      if (seen.has(formatter.extensionId)) {
        continue;
      }
      seen.add(formatter.extensionId);
    }
    result.add(SyntheticDocumentFormatter(
        formatter.displayName, formatter.extensionId, formatter));
  }
  return result;
}

/// 1:1: the object literal that adapts a range formatter to a document
/// formatter in [getRealAndSyntheticDocumentFormattersOrdered].
class SyntheticDocumentFormatter {
  SyntheticDocumentFormatter(this.displayName, this.extensionId, this._provider);

  final String displayName;
  final Object? extensionId;
  final dynamic _provider;

  Future<dynamic> provideDocumentFormattingEdits(
          dynamic model, Object? options, dynamic token) =>
      _provider.provideDocumentRangeFormattingEdits(
          model, model.getFullModelRange(), options, token);
}

/// 1:1: `const enum FormattingKind`.
class FormattingKind {
  static const int File = 1;
  static const int Selection = 2;
  const FormattingKind._();
}

/// 1:1: `const enum FormattingMode`.
class FormattingMode {
  static const int Explicit = 1;
  static const int Silent = 2;
  const FormattingMode._();
}

/// 1:1: `IFormattingEditProviderSelector`.
typedef IFormattingEditProviderSelector = Future<dynamic> Function(
  List<dynamic> formatter,
  dynamic document,
  int mode,
  int kind,
);

/// 1:1: `abstract class FormattingConflicts`.
class FormattingConflicts {
  const FormattingConflicts._();

  /// Dart adaptation of the TS `LinkedList<IFormattingEditProviderSelector>`:
  /// `unshift` + first-element lookup are mirrored by a list with insert(0, …).
  static final List<IFormattingEditProviderSelector> _selectors =
      <IFormattingEditProviderSelector>[];

  /// 1:1: `setFormatterSelector(selector)`.
  static Object setFormatterSelector(IFormattingEditProviderSelector selector) {
    _selectors.insert(0, selector);
    final LinkedList<IFormattingEditProviderSelector> list = LinkedList<IFormattingEditProviderSelector>()
      ..unshift(selector);
    return <String, Object?>{
      'dispose': () {
        _selectors.remove(selector);
        // Keep the linked list in sync for parity with the source structure.
        while (!list.isEmpty()) {
          list.shift();
        }
        for (final IFormattingEditProviderSelector s in _selectors.reversed) {
          list.unshift(s);
        }
      },
    };
  }

  /// 1:1: `select(formatter, document, mode, kind)`.
  static Future<dynamic> select(List<dynamic> formatter, dynamic document,
      int mode, int kind) async {
    if (formatter.isEmpty) {
      return null;
    }
    if (_selectors.isNotEmpty) {
      return await _selectors.first(formatter, document, mode, kind);
    }
    return null;
  }
}

/// 1:1: `formatDocumentRangesWithSelectedProvider`.
Future<void> formatDocumentRangesWithSelectedProvider(
  ServicesAccessor accessor,
  dynamic editorOrModel,
  Object? rangeOrRanges,
  int mode,
  dynamic progress,
  CancellationToken token,
  bool userGesture,
) async {
  final dynamic instaService = accessor.get(IInstantiationService);
  final dynamic languageFeatures = (accessor as dynamic).get(ILanguageFeaturesService);
  final dynamic registry =
      languageFeatures.documentRangeFormattingEditProvider;
  final dynamic model =
      isCodeEditor(editorOrModel) ? editorOrModel.getModel() : editorOrModel;
  final List<dynamic> provider = registry.ordered(model);
  final dynamic selected = await FormattingConflicts.select(
      provider, model, mode, FormattingKind.Selection);
  if (selected != null) {
    progress.report(selected);
    await instaService.invokeFunction(formatDocumentRangesWithProvider, selected,
        editorOrModel, rangeOrRanges, token, userGesture);
  }
}

/// 1:1: `formatDocumentRangesWithProvider`.
Future<bool> formatDocumentRangesWithProvider(
  ServicesAccessor accessor,
  dynamic provider,
  dynamic editorOrModel,
  Object? rangeOrRanges,
  CancellationToken token,
  bool userGesture,
) async {
  final dynamic workerService =
      (accessor as dynamic).get('IEditorWorkerService');
  final dynamic logService = (accessor as dynamic).get('ILogService');
  final dynamic accessibilitySignalService =
      (accessor as dynamic).get('IAccessibilitySignalService');

  late final dynamic model;
  late final dynamic cts;
  if (isCodeEditor(editorOrModel)) {
    model = editorOrModel.getModel();
    cts = EditorStateCancellationTokenSource(editorOrModel,
        CodeEditorStateFlag.Value | CodeEditorStateFlag.Position, null, token);
  } else {
    model = editorOrModel;
    cts = TextModelCancellationTokenSource(editorOrModel, token);
  }

  // Make sure that ranges don't overlap nor touch each other.
  final List<Range> ranges = <Range>[];
  int len = 0;
  final List<dynamic> input = asArray<dynamic>(rangeOrRanges);
  input.sort((dynamic a, dynamic b) =>
      Range.compareRangesUsingStarts(a as IRange?, b as IRange?));
  for (final Range range in input) {
    if (len > 0 && Range.areIntersectingOrTouching(ranges[len - 1], range)) {
      ranges[len - 1] = Range.fromPositions(
          ranges[len - 1].getStartPosition(), end: range.getEndPosition());
    } else {
      ranges.add(range);
      len = ranges.length;
    }
  }

  Future<List<dynamic>> computeEdits(Range range) async {
    logService.trace(
        '[format][provideDocumentRangeFormattingEdits] (request)',
        provider.extensionId?.value,
        range);
    final List<dynamic> result = (await provider.provideDocumentRangeFormattingEdits(
            model, range, model.getFormattingOptions(), cts.token)) ??
        <dynamic>[];
    logService.trace(
        '[format][provideDocumentRangeFormattingEdits] (response)',
        provider.extensionId?.value,
        result);
    return result;
  }

  bool hasIntersectingEdit(List<dynamic> a, List<dynamic> b) {
    if (a.isEmpty || b.isEmpty) {
      return false;
    }
    IRange mergedA = (a[0] as dynamic).range as IRange;
    for (final dynamic val in a) {
      mergedA = Range.plusRangeStatic(mergedA, val.range as IRange);
    }
    if (!b.any((dynamic x) =>
        Range.intersectRangesStatic(mergedA, x.range as IRange) != null)) {
      return false;
    }
    for (final dynamic edit in a) {
      for (final dynamic otherEdit in b) {
        if (Range.intersectRangesStatic(
                edit.range as IRange, otherEdit.range as IRange) !=
            null) {
          return true;
        }
      }
    }
    return false;
  }

  final List<dynamic> allEdits = <dynamic>[];
  final List<List<dynamic>> rawEditsList = <List<dynamic>>[];
  try {
    final Object? rangesProvider = provider.provideDocumentRangesFormattingEdits;
    if (rangesProvider != null) {
      logService.trace(
          '[format][provideDocumentRangeFormattingEdits] (request)',
          provider.extensionId?.value,
          ranges);
      final List<dynamic> result = (await (rangesProvider as Function)(
              model, ranges, model.getFormattingOptions(), cts.token)) ??
          <dynamic>[];
      logService.trace(
          '[format][provideDocumentRangeFormattingEdits] (response)',
          provider.extensionId?.value,
          result);
      rawEditsList.add(result);
    } else {
      for (final Range range in ranges) {
        if (cts.token.isCancellationRequested) {
          return true;
        }
        rawEditsList.add(await computeEdits(range));
      }

      for (int i = 0; i < ranges.length; ++i) {
        for (int j = i + 1; j < ranges.length; ++j) {
          if (cts.token.isCancellationRequested) {
            return true;
          }
          if (hasIntersectingEdit(rawEditsList[i], rawEditsList[j])) {
            // Merge ranges i and j into a single range, recompute edits.
            final Range mergedRange = Range.plusRangeStatic(ranges[i], ranges[j]);
            final List<dynamic> computed = await computeEdits(mergedRange);
            ranges.removeAt(j);
            ranges.removeAt(i);
            ranges.add(mergedRange);
            rawEditsList.removeAt(j);
            rawEditsList.removeAt(i);
            rawEditsList.add(computed);
            // Restart scanning.
            i = 0;
            j = 0;
          }
        }
      }
    }

    for (final List<dynamic> rawEdits in rawEditsList) {
      if (cts.token.isCancellationRequested) {
        return true;
      }
      final List<dynamic>? minimalEdits =
          await workerService.computeMoreMinimalEdits(model.uri, rawEdits)
              as List<dynamic>?;
      if (minimalEdits != null) {
        allEdits.addAll(minimalEdits);
      }
    }

    if (cts.token.isCancellationRequested) {
      return true;
    }
  } finally {
    cts.dispose();
  }

  if (allEdits.isEmpty) {
    return false;
  }

  if (isCodeEditor(editorOrModel)) {
    FormattingEdit.execute(editorOrModel, allEdits, true);
    editorOrModel.revealPositionInCenterIfOutsideViewport(
        editorOrModel.getPosition(), ScrollType.Immediate);
  } else {
    final Map<String, Object?> firstEdit = allEdits[0] as Map<String, Object?>;
    final IRange range = firstEdit['range'] as IRange;
    final Selection initialSelection =
        Selection(range.startLineNumber, range.startColumn, range.endLineNumber,
            range.endColumn);
    model.pushEditOperations(
      <Selection>[initialSelection],
      allEdits.map((dynamic edit) => <String, Object?>{
            'text': edit['text'],
            'range': Range.lift(edit['range'] as IRange),
            'forceMoveMarkers': true,
          }).toList(),
      (List<dynamic> undoEdits) {
        for (final dynamic undoEdit in undoEdits) {
          final IRange undoRange = undoEdit['range'] as IRange;
          if (Range.areIntersectingOrTouching(undoRange, initialSelection)) {
            return <Selection>[
              Selection(
                  undoRange.startLineNumber,
                  undoRange.startColumn,
                  undoRange.endLineNumber,
                  undoRange.endColumn),
            ];
          }
        }
        return null;
      },
    );
  }
  accessibilitySignalService.playSignal(AccessibilitySignal.format,
      <String, Object?>{'userGesture': userGesture});
  return true;
}

/// 1:1: `formatDocumentWithSelectedProvider`.
Future<void> formatDocumentWithSelectedProvider(
  ServicesAccessor accessor,
  dynamic editorOrModel,
  int mode,
  dynamic progress,
  CancellationToken token,
  bool userGesture,
) async {
  final dynamic instaService = accessor.get(IInstantiationService);
  final dynamic languageFeatures = (accessor as dynamic).get(ILanguageFeaturesService);
  final dynamic model =
      isCodeEditor(editorOrModel) ? editorOrModel.getModel() : editorOrModel;
  final List<dynamic> provider = getRealAndSyntheticDocumentFormattersOrdered(
    languageFeatures.documentFormattingEditProvider,
    languageFeatures.documentRangeFormattingEditProvider,
    model,
  );
  final dynamic selected = await FormattingConflicts.select(
      provider, model, mode, FormattingKind.File);
  if (selected != null) {
    progress.report(selected);
    await instaService.invokeFunction(formatDocumentWithProvider, selected,
        editorOrModel, token, userGesture);
  }
}

/// 1:1: `formatDocumentWithProvider`.
Future<bool> formatDocumentWithProvider(
  ServicesAccessor accessor,
  dynamic provider,
  dynamic editorOrModel,
  CancellationToken token,
  bool userGesture,
) async {
  final dynamic workerService = (accessor as dynamic).get('IEditorWorkerService');
  final dynamic accessibilitySignalService =
      (accessor as dynamic).get('IAccessibilitySignalService');

  late final dynamic model;
  late final dynamic cts;
  if (isCodeEditor(editorOrModel)) {
    model = editorOrModel.getModel();
    cts = EditorStateCancellationTokenSource(editorOrModel,
        CodeEditorStateFlag.Value | CodeEditorStateFlag.Position, null, token);
  } else {
    model = editorOrModel;
    cts = TextModelCancellationTokenSource(editorOrModel, token);
  }

  final List<dynamic>? rawEdits = await provider.provideDocumentFormattingEdits(
      model, model.getFormattingOptions(), cts.token) as List<dynamic>?;
  final List<dynamic>? minimalEdits = rawEdits == null
      ? null
      : await workerService.computeMoreMinimalEdits(model.uri, rawEdits)
          as List<dynamic>?;
  cts.dispose();
  if (minimalEdits == null || minimalEdits.isEmpty) {
    return false;
  }

  if (isCodeEditor(editorOrModel)) {
    FormattingEdit.execute(editorOrModel, minimalEdits, true);
    editorOrModel.revealPositionInCenterIfOutsideViewport(
        editorOrModel.getPosition(), ScrollType.Immediate);
  } else {
    final IRange range = (minimalEdits[0] as dynamic).range as IRange;
    final Selection initialSelection =
        Selection(range.startLineNumber, range.startColumn,
            range.endLineNumber, range.endColumn);
    model.pushEditOperations(
      <Selection>[initialSelection],
      minimalEdits.map((dynamic edit) => <String, Object?>{
            'text': edit.text,
            'range': Range.lift(edit.range as IRange),
            'forceMoveMarkers': true,
          }).toList(),
      (List<dynamic> undoEdits) {
        for (final dynamic undoEdit in undoEdits) {
          final IRange undoRange = undoEdit.range as IRange;
          if (Range.areIntersectingOrTouching(undoRange, initialSelection)) {
            return <Selection>[
              Selection(
                  undoRange.startLineNumber,
                  undoRange.startColumn,
                  undoRange.endLineNumber,
                  undoRange.endColumn),
            ];
          }
        }
        return null;
      },
    );
  }
  accessibilitySignalService.playSignal(AccessibilitySignal.format,
      <String, Object?>{'userGesture': userGesture});
  return true;
}

/// 1:1: `getDocumentRangeFormattingEditsUntilResult`.
Future<List<dynamic>?> getDocumentRangeFormattingEditsUntilResult(
  dynamic workerService,
  dynamic languageFeaturesService,
  dynamic model,
  Range range,
  dynamic options,
  CancellationToken token,
) async {
  final dynamic registry = languageFeaturesService
      .documentRangeFormattingEditProvider;
  for (final dynamic provider in registry.ordered(model)) {
    List<dynamic>? rawEdits;
    try {
      rawEdits = await provider.provideDocumentRangeFormattingEdits(
              model, range, options, token)
          as List<dynamic>?;
    } catch (error) {
      onUnexpectedExternalError(error);
    }
    if (isNonEmptyArray(rawEdits)) {
      return await workerService.computeMoreMinimalEdits(model.uri, rawEdits)
          as List<dynamic>?;
    }
  }
  return null;
}

/// 1:1: `getDocumentFormattingEditsUntilResult`.
Future<List<dynamic>?> getDocumentFormattingEditsUntilResult(
  dynamic workerService,
  dynamic languageFeaturesService,
  dynamic model,
  dynamic options,
  CancellationToken token,
) async {
  final List<dynamic> providers = getRealAndSyntheticDocumentFormattersOrdered(
    languageFeaturesService.documentFormattingEditProvider
       ,
    languageFeaturesService.documentRangeFormattingEditProvider
       ,
    model,
  );
  for (final dynamic provider in providers) {
    List<dynamic>? rawEdits;
    try {
      final dynamic result = provider.provideDocumentFormattingEdits(
          model, options, token);
      rawEdits = (await result) as List<dynamic>?;
    } catch (error) {
      onUnexpectedExternalError(error);
    }
    if (isNonEmptyArray(rawEdits)) {
      return await workerService.computeMoreMinimalEdits(model.uri, rawEdits)
          as List<dynamic>?;
    }
  }
  return null;
}

/// 1:1: `getDocumentFormattingEditsWithSelectedProvider`.
Future<List<dynamic>?> getDocumentFormattingEditsWithSelectedProvider(
  dynamic workerService,
  dynamic languageFeaturesService,
  dynamic editorOrModel,
  int mode,
  CancellationToken token,
) async {
  final dynamic model =
      isCodeEditor(editorOrModel) ? editorOrModel.getModel() : editorOrModel;
  final List<dynamic> provider = getRealAndSyntheticDocumentFormattersOrdered(
    languageFeaturesService.documentFormattingEditProvider
       ,
    languageFeaturesService.documentRangeFormattingEditProvider
       ,
    model,
  );
  final dynamic selected = await FormattingConflicts.select(
      provider, model, mode, FormattingKind.File);
  if (selected != null) {
    final List<dynamic>? rawEdits =
        await selected.provideDocumentFormattingEdits(
                model, model.getOptions(), token)
            as List<dynamic>?;
    return await workerService.computeMoreMinimalEdits(model.uri, rawEdits)
        as List<dynamic>?;
  }
  return null;
}

/// 1:1: `getOnTypeFormattingEdits`.
Future<List<dynamic>?> getOnTypeFormattingEdits(
  dynamic workerService,
  dynamic languageFeaturesService,
  dynamic model,
  dynamic position,
  String ch,
  dynamic options,
  CancellationToken token,
) async {
  final dynamic registry = languageFeaturesService
      .onTypeFormattingEditProvider;
  final List<dynamic> providers = registry.ordered(model);
  if (providers.isEmpty) {
    return null;
  }
  final List<dynamic> triggers =
      (providers[0].autoFormatTriggerCharacters as List<dynamic>?) ??
          <dynamic>[];
  if (!triggers.contains(ch)) {
    return null;
  }
  List<dynamic>? edits;
  try {
    edits = await providers[0].provideOnTypeFormattingEdits(
        model, position, ch, options, token) as List<dynamic>?;
  } catch (error) {
    onUnexpectedExternalError(error);
  }
  return await workerService.computeMoreMinimalEdits(model.uri, edits)
      as List<dynamic>?;
}

/// 1:1: `isFormattingOptions`.
bool isFormattingOptions(Object? obj) {
  if (obj == null || obj is! Map) {
    return false;
  }
  final dynamic candidate = obj;
  return candidate['tabSize'] is num && candidate['insertSpaces'] is bool;
}

/// 1:1: `ensureFormattingOptions`.
dynamic ensureFormattingOptions(Object? options, dynamic reference) {
  if (isFormattingOptions(options)) {
    return options;
  }
  final dynamic modelOptions = reference.object.textEditorModel.getOptions();
  return <String, Object?>{
    'tabSize': modelOptions.tabSize,
    'insertSpaces': modelOptions.insertSpaces,
  };
}

/// 1:1: the three top-level `CommandsRegistry.registerCommand` side effects.
void registerFormatCommands() {
  CommandsRegistry.registerCommand('_executeFormatRangeProvider',
      (dynamic accessor, List<Object?> args) async {
    final Object? resource = args.isNotEmpty ? args[0] : null;
    final Object? range = args.length > 1 ? args[1] : null;
    final Object? options = args.length > 2 ? args[2] : null;
    assertType(URI.isUri(resource));
    assertType(Range.isIRange(range));
    final dynamic resolverService = (accessor as dynamic).get('ITextModelService');
    final dynamic workerService = (accessor as dynamic).get('IEditorWorkerService');
    final dynamic languageFeatures =
        (accessor as dynamic).get(ILanguageFeaturesService);
    final dynamic reference =
        await resolverService.createModelReference(resource);
    try {
      return await getDocumentRangeFormattingEditsUntilResult(
        workerService,
        languageFeatures,
        reference.object.textEditorModel,
        Range.lift(range as IRange) ?? Range(0, 0, 0, 0),
        ensureFormattingOptions(options, reference),
        CancellationToken.none,
      );
    } finally {
      reference.dispose();
    }
  });

  CommandsRegistry.registerCommand('_executeFormatDocumentProvider',
      (dynamic accessor, List<Object?> args) async {
    final Object? resource = args.isNotEmpty ? args[0] : null;
    final Object? options = args.length > 1 ? args[1] : null;
    assertType(URI.isUri(resource));
    final dynamic resolverService = (accessor as dynamic).get('ITextModelService');
    final dynamic workerService = (accessor as dynamic).get('IEditorWorkerService');
    final dynamic languageFeatures =
        (accessor as dynamic).get(ILanguageFeaturesService);
    final dynamic reference =
        await resolverService.createModelReference(resource);
    try {
      return await getDocumentFormattingEditsUntilResult(
        workerService,
        languageFeatures,
        reference.object.textEditorModel,
        ensureFormattingOptions(options, reference),
        CancellationToken.none,
      );
    } finally {
      reference.dispose();
    }
  });

  CommandsRegistry.registerCommand('_executeFormatOnTypeProvider',
      (dynamic accessor, List<Object?> args) async {
    final Object? resource = args.isNotEmpty ? args[0] : null;
    final Object? position = args.length > 1 ? args[1] : null;
    final Object? ch = args.length > 2 ? args[2] : null;
    final Object? options = args.length > 3 ? args[3] : null;
    assertType(URI.isUri(resource));
    assertType(Position.isIPosition(position));
    assertType(ch is String);
    final dynamic resolverService = (accessor as dynamic).get('ITextModelService');
    final dynamic workerService = (accessor as dynamic).get('IEditorWorkerService');
    final dynamic languageFeatures =
        (accessor as dynamic).get(ILanguageFeaturesService);
    final dynamic reference =
        await resolverService.createModelReference(resource);
    try {
      return await getOnTypeFormattingEdits(
        workerService,
        languageFeatures,
        reference.object.textEditorModel,
        position as Position,
        ch as String,
        ensureFormattingOptions(options, reference),
        CancellationToken.none,
      );
    } finally {
      reference.dispose();
    }
  });
}
