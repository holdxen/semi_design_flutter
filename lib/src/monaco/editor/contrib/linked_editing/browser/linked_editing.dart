// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/linked_editing/browser/linkedEditing.ts
// @bfbf12b (480 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `ICodeEditor` / `ITextModel` / services / `IEditorDecorationsCollection`
//     are erased interfaces; they stay `dynamic` carriers supplied by the host
//     editor (same convention as bracketMatching.dart / dnd.dart).
//   - TS `Event.runAndSubscribe` is the top-level `eventRunAndSubscribe`.
//   - `languageFeatureDebounceService.for(...)` is `forFeature(...)` (Dart
//     reserves `for`), invoked through `dynamic` like the other contrib ports.
//   - TS `ranges.map(range => ({range, options}))` object literals become maps.
//   - `String.match(re)` (first match for non-global regexps) -> `firstMatch`.
//   - TS `EditorCommand.bindToContribution(...)` has no Dart counterpart yet,
//     so [LinkedEditingCommand] carries the controller getter + handler
//     directly (identical `runEditorCommand` semantics).
//   - TS module-load registrations become the explicit lazy
//     [registerLinkedEditing]; observed values are exposed for truth replay.
//   - `LinkedEditingRangeProvider` / `LinkedEditingRanges` were missing from
//     the Dart `languages.dart` barrel; they are declared there now (erased
//     provider interface + runtime ranges carrier).
//   - `_editor._getViewModel().getPrevEditOperationType()` /
//     `setPrevEditOperationType()` are accessed through `dynamic` because the
//     Dart view model is an erased carrier; a private `_getViewModel` cannot be
//     resolved dynamically across libraries, so `_getViewModelOf` tries it and
//     falls back to the public `getViewModel()` bridge used by
//     wordOperations.dart (the replay host provides that method).
//   - `languageConfigurationService.getWordDefinition()` returns the Dart
//     `WordDefinition` carrier; its `.regexp` is the TS `RegExp`.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' as arrays;
import '../../../../base/common/async.dart' show Delayer, ITask, first;
import '../../../../base/common/cancellation.dart'
    show CancellationToken, CancellationTokenSource;
import '../../../../base/common/color.dart' show Color;
import '../../../../base/common/errors.dart'
    show isCancellationError, onUnexpectedError, onUnexpectedExternalError;
import '../../../../base/common/event.dart' show eventRunAndSubscribe;
import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, toDisposable;
import '../../../../base/common/strings.dart' as strings;
import '../../../../base/common/stopwatch.dart' show StopWatch;
import '../../../../base/common/uri.dart' show URI;
import '../../../../nls.dart' show localize, localize2;
import '../../../../platform/contextkey/common/contextkey.dart'
    show
        ContextKeyExpr,
        ContextKeyExpression,
        IContextKey,
        IContextKeyServiceType,
        RawContextKey;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;
import '../../../../platform/theme/common/color_registry.dart'
    show registerColor;
import '../../../browser/editor_extensions.dart'
    show
        EditorAction,
        EditorCommand,
        EditorContributionInstantiation,
        IActionOptions,
        ICommandKeybindingsOptions,
        ICommandOptions,
        ServicesAccessor,
        registerEditorAction,
        registerEditorCommand,
        registerEditorContribution,
        registerModelAndPositionCommand;
import '../../../browser/services/code_editor_service.dart'
    show ICodeEditorService;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/core/word_helper.dart' show WordDefinition;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/language_feature_registry.dart'
    show LanguageFeatureRegistry;
import '../../../common/languages.dart' show LinkedEditingRanges;
import '../../../common/languages/language_configuration_registry.dart'
    show ILanguageConfigurationServiceForRegistry;
import '../../../common/model.dart' show TrackedRangeStickiness;
import '../../../common/model/text_model.dart'
    show IModelDecorationOptions, ModelDecorationOptions;
import '../../../common/services/language_features.dart'
    show ILanguageFeaturesService;

/// 1:1: `export const CONTEXT_ONTYPE_RENAME_INPUT_VISIBLE`.
final RawContextKey<bool> CONTEXT_ONTYPE_RENAME_INPUT_VISIBLE =
    RawContextKey<bool>('LinkedEditingInputVisible', false);

const String DECORATION_CLASS_NAME = 'linked-editing-decoration';

/// Reads `event.changes` from the model content event (the Dart model port
/// delivers the change event as a map, TS uses an object).
List<Object?> _changesOfEvent(Object? e) {
  if (e is Map) {
    return ((e['changes'] as List?) ?? const <Object?>[]).cast<Object?>();
  }
  return ((e as dynamic).changes as List).cast<Object?>();
}

/// Reads `change.range` from a content change (map in the Dart model port).
IRange? _rangeOfChange(Object? raw) {
  if (raw is Map) {
    return raw['range'] as IRange?;
  }
  return (raw as dynamic).range as IRange?;
}

/// TS reads `editor._getViewModel()`; a Dart private member cannot be invoked
/// dynamically across libraries, so this mirrors the bridge used by
/// wordOperations.dart (public `getViewModel` fallback).
Object _getViewModelOf(Object editor) {
  try {
    return (editor as dynamic)._getViewModel() as Object;
  } catch (_) {
    return (editor as dynamic).getViewModel() as Object;
  }
}

/// 1:1: `class LinkedEditingContribution extends Disposable
/// implements IEditorContribution`.
class LinkedEditingContribution extends Disposable {
  static const String ID = 'editor.contrib.linkedEditing';

  static final ModelDecorationOptions DECORATION =
      ModelDecorationOptions.register(IModelDecorationOptions(
    description: 'linked-editing',
    stickiness: TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges,
    className: DECORATION_CLASS_NAME,
  ));

  static LinkedEditingContribution? get(Object editor) =>
      (editor as dynamic).getContribution(ID) as LinkedEditingContribution?;

  int? _debounceDuration;

  final Object _editor;
  late final LanguageFeatureRegistry<Object?> _providers;
  bool _enabled = false;

  late final IContextKey<bool> _visibleContextKey;
  late final dynamic _debounceInformation;

  Future<Object?>? _rangeUpdateTriggerPromise;
  Future<Object?>? _rangeSyncTriggerPromise;

  CancellationTokenSource? _currentRequestCts;
  Position? _currentRequestPosition;
  int? _currentRequestModelVersion;

  /// The one at index 0 is the reference one.
  late final Object _currentDecorations;
  int _syncRangesToken = 0;

  RegExp? _languageWordPattern;
  RegExp? _currentWordPattern;
  bool _ignoreChangeEvent = false;

  late DisposableStore _localToDispose;

  LinkedEditingContribution(
    this._editor,
    Object contextKeyService,
    Object languageFeaturesService,
    this.languageConfigurationService,
    Object languageFeatureDebounceService,
  ) : super() {
    _providers = (languageFeaturesService as dynamic).linkedEditingRangeProvider
        as LanguageFeatureRegistry<Object?>;
    _enabled = false;
    _visibleContextKey = CONTEXT_ONTYPE_RENAME_INPUT_VISIBLE
        .bindTo(contextKeyService as IContextKeyServiceType);
    _debounceInformation = (languageFeatureDebounceService as dynamic)
        .forFeature(_providers, 'Linked Editing', <String, Object?>{'max': 200});

    _currentDecorations =
        (_editor as dynamic).createDecorationsCollection() as Object;
    _languageWordPattern = null;
    _currentWordPattern = null;
    _ignoreChangeEvent = false;
    _localToDispose = register(DisposableStore());

    _rangeUpdateTriggerPromise = null;
    _rangeSyncTriggerPromise = null;

    _currentRequestCts = null;
    _currentRequestPosition = null;
    _currentRequestModelVersion = null;

    register((_editor as dynamic).onDidChangeModel((Object e) {
      reinitialize(true);
    }));

    register((_editor as dynamic).onDidChangeConfiguration((Object e) {
      final dynamic event = e;
      if ((event.hasChanged(EditorOption.linkedEditing) as bool) ||
          (event.hasChanged(EditorOption.renameOnType) as bool)) {
        reinitialize(false);
      }
    }));
    register(_providers.onDidChange((Object e) {
      reinitialize(false);
    }));
    register((_editor as dynamic).onDidChangeModelLanguage((Object e) {
      reinitialize(true);
    }));

    reinitialize(true);
  }

  /// 1:1: injected `@ILanguageConfigurationService`.
  final ILanguageConfigurationServiceForRegistry languageConfigurationService;

  void reinitialize(bool forceRefresh) {
    final Object? model = (_editor as dynamic).getModel() as Object?;
    final bool linkedEditingOption =
        ((_editor as dynamic).getOption(EditorOption.linkedEditing) as bool?) ??
            false;
    final bool renameOnTypeOption =
        ((_editor as dynamic).getOption(EditorOption.renameOnType) as bool?) ??
            false;
    final bool isEnabled = model != null &&
        (linkedEditingOption || renameOnTypeOption) &&
        _providers.has(model as dynamic);
    if (isEnabled == _enabled && !forceRefresh) {
      return;
    }

    _enabled = isEnabled;

    clearRanges();
    _localToDispose.clear();

    if (!_enabled || model == null) {
      return;
    }

    _localToDispose.add(eventRunAndSubscribe<Map<String, dynamic>>(
      (model as dynamic).onDidChangeLanguageConfiguration,
      (Map<String, dynamic>? e) {
        final WordDefinition wordDefinition = languageConfigurationService
            .getLanguageConfiguration(
                (model as dynamic).getLanguageId() as String)
            .getWordDefinition();
        _languageWordPattern = wordDefinition.regexp;
      },
    ));

    final Delayer<Object?> rangeUpdateScheduler = Delayer<Object?>(
        (_debounceInformation.get(model) as num).toInt());
    void triggerRangeUpdate() {
      _rangeUpdateTriggerPromise = rangeUpdateScheduler.trigger(
        () => updateRanges(),
        _debounceDuration ?? (_debounceInformation.get(model) as num),
      );
    }

    final Delayer<Object?> rangeSyncScheduler = Delayer<Object?>(0);
    void triggerRangeSync(int token) {
      _rangeSyncTriggerPromise = rangeSyncScheduler.trigger(() async {
        _syncRanges(token);
      });
    }

    _localToDispose.add(((_editor as dynamic).onDidChangeCursorPosition(
        (Object e) {
      triggerRangeUpdate();
    }) as IDisposable));
    _localToDispose.add(((_editor as dynamic).onDidChangeModelContent(
        (Object e) {
      if (!_ignoreChangeEvent) {
        if ((_currentDecorations as dynamic).length > 0) {
          final Range? referenceRange =
              (_currentDecorations as dynamic).getRange(0) as Range?;
          final List<Object?> changes = _changesOfEvent(e);
          if (referenceRange != null &&
              changes.every((Object? raw) {
                final IRange? changeRange = _rangeOfChange(raw);
                return changeRange != null &&
                    referenceRange.intersectRanges(changeRange) != null;
              })) {
            _currentRequestModelVersion =
                (model as dynamic).getVersionId() as int;
            triggerRangeSync(_syncRangesToken);
            return;
          }
        }
      }
      triggerRangeUpdate();
    }) as IDisposable));
    _localToDispose.add(toDisposable(() {
      rangeUpdateScheduler.dispose();
      rangeSyncScheduler.dispose();
    }));
    updateRanges();
  }

  void _syncRanges(int token) {
    // delayed invocation, make sure we're still on
    if (!((_editor as dynamic).hasModel() as bool) ||
        token != _syncRangesToken ||
        (_currentDecorations as dynamic).length == 0) {
      // nothing to do
      return;
    }

    final Object model = (_editor as dynamic).getModel() as Object;
    final Range? referenceRange =
        (_currentDecorations as dynamic).getRange(0) as Range?;

    if (referenceRange == null ||
        referenceRange.startLineNumber != referenceRange.endLineNumber) {
      return clearRanges();
    }

    final String referenceValue =
        (model as dynamic).getValueInRange(referenceRange) as String;
    if (_currentWordPattern != null) {
      final RegExpMatch? match =
          _currentWordPattern!.firstMatch(referenceValue);
      final int matchLength = match != null ? match[0]!.length : 0;
      if (matchLength != referenceValue.length) {
        return clearRanges();
      }
    }

    final List<Object?> edits = <Object?>[];
    for (int i = 1,
            len = (_currentDecorations as dynamic).length as int;
        i < len;
        i++) {
      final Range? mirrorRange =
          (_currentDecorations as dynamic).getRange(i) as Range?;
      if (mirrorRange == null) {
        continue;
      }
      if (mirrorRange.startLineNumber != mirrorRange.endLineNumber) {
        edits.add(<String, Object?>{
          'range': mirrorRange,
          'text': referenceValue,
        });
      } else {
        String oldValue =
            (model as dynamic).getValueInRange(mirrorRange) as String;
        String newValue = referenceValue;
        int rangeStartColumn = mirrorRange.startColumn;
        int rangeEndColumn = mirrorRange.endColumn;

        final int commonPrefixLength =
            strings.commonPrefixLength(oldValue, newValue);
        rangeStartColumn += commonPrefixLength;
        oldValue = oldValue.substring(commonPrefixLength);
        newValue = newValue.substring(commonPrefixLength);

        final int commonSuffixLength =
            strings.commonSuffixLength(oldValue, newValue);
        rangeEndColumn -= commonSuffixLength;
        oldValue = oldValue.substring(0, oldValue.length - commonSuffixLength);
        newValue = newValue.substring(0, newValue.length - commonSuffixLength);

        if (rangeStartColumn != rangeEndColumn || newValue.length != 0) {
          edits.add(<String, Object?>{
            'range': Range(mirrorRange.startLineNumber, rangeStartColumn,
                mirrorRange.endLineNumber, rangeEndColumn),
            'text': newValue,
          });
        }
      }
    }

    if (edits.isEmpty) {
      return;
    }

    try {
      (_editor as dynamic).popUndoStop();
      _ignoreChangeEvent = true;
      final dynamic viewModel = _getViewModelOf(_editor);
      final Object? prevEditOperationType =
          viewModel.getPrevEditOperationType();
      (_editor as dynamic).executeEdits('linkedEditing', edits);
      viewModel.setPrevEditOperationType(prevEditOperationType);
    } finally {
      _ignoreChangeEvent = false;
    }
  }

  @override
  void dispose() {
    clearRanges();
    super.dispose();
  }

  void clearRanges() {
    _visibleContextKey.set(false);
    (_currentDecorations as dynamic).clear();
    if (_currentRequestCts != null) {
      _currentRequestCts!.cancel();
      _currentRequestCts = null;
      _currentRequestPosition = null;
    }
  }

  /// 1:1: `get currentUpdateTriggerPromise()`.
  Future<Object?> get currentUpdateTriggerPromise =>
      _rangeUpdateTriggerPromise ?? Future<Object?>.value();

  /// 1:1: `get currentSyncTriggerPromise()`.
  Future<Object?> get currentSyncTriggerPromise =>
      _rangeSyncTriggerPromise ?? Future<Object?>.value();

  Future<void> updateRanges([bool force = false]) async {
    if (!((_editor as dynamic).hasModel() as bool)) {
      clearRanges();
      return;
    }

    final Position position = (_editor as dynamic).getPosition() as Position;
    if ((!_enabled && !force) ||
        ((_editor as dynamic).getSelections() as List).length > 1) {
      // disabled or multicursor
      clearRanges();
      return;
    }

    final Object model = (_editor as dynamic).getModel() as Object;
    final int modelVersionId = (model as dynamic).getVersionId() as int;
    if (_currentRequestPosition != null &&
        _currentRequestModelVersion == modelVersionId) {
      if (position.equals(_currentRequestPosition!)) {
        return; // same position
      }
      if ((_currentDecorations as dynamic).length > 0) {
        final Range? range =
            (_currentDecorations as dynamic).getRange(0) as Range?;
        if (range != null && range.containsPosition(position)) {
          return; // just moving inside the existing primary range
        }
      }
    }

    if (!(_currentRequestPosition != null &&
        _currentRequestPosition!.equals(position))) {
      // Get the current range of the first decoration (reference range)
      final Range? currentRange =
          (_currentDecorations as dynamic).getRange(0) as Range?;
      // If there is no current range or the current range does not contain
      // the new position, clear the ranges
      if (currentRange == null || !currentRange.containsPosition(position)) {
        // Clear existing decorations while we compute new ones
        clearRanges();
      }
    }

    _currentRequestPosition = position;
    _currentRequestModelVersion = modelVersionId;

    final CancellationTokenSource currentRequestCts =
        _currentRequestCts = CancellationTokenSource();
    try {
      final StopWatch sw = StopWatch(false);
      final LinkedEditingRanges? response = await getLinkedEditingRanges(
          _providers, model, position, currentRequestCts.token);
      _debounceInformation.update(model, sw.elapsed());
      if (!identical(currentRequestCts, _currentRequestCts)) {
        return;
      }
      _currentRequestCts = null;
      if (modelVersionId != ((model as dynamic).getVersionId() as int)) {
        return;
      }

      List<IRange> ranges = <IRange>[];
      if (response != null) {
        ranges = response.ranges;
      }

      _currentWordPattern = response?.wordPattern ?? _languageWordPattern;

      bool foundReferenceRange = false;
      for (int i = 0, len = ranges.length; i < len; i++) {
        if (Range.containsPositionStatic(ranges[i], position)) {
          foundReferenceRange = true;
          if (i != 0) {
            final IRange referenceRange = ranges[i];
            ranges.removeAt(i);
            ranges.insert(0, referenceRange);
          }
          break;
        }
      }

      if (!foundReferenceRange) {
        // Cannot do linked editing if the ranges are not where the cursor is...
        clearRanges();
        return;
      }

      final List<Object?> decorations = ranges
          .map((IRange range) => <String, Object?>{
                'range': range,
                'options': DECORATION,
              })
          .toList();
      _visibleContextKey.set(true);
      (_currentDecorations as dynamic).set(decorations);
      _syncRangesToken++; // cancel any pending syncRanges call
    } catch (err) {
      if (!isCancellationError(err)) {
        onUnexpectedError(err);
      }
      if (identical(_currentRequestCts, currentRequestCts) ||
          _currentRequestCts == null) {
        // stop if we are still the latest request
        clearRanges();
      }
    }
  }

  // for testing
  void setDebounceDuration(int timeInMS) {
    _debounceDuration = timeInMS;
  }
}

/// 1:1: `class LinkedEditingAction extends EditorAction`.
class LinkedEditingAction extends EditorAction {
  LinkedEditingAction()
      : super(IActionOptions(
          id: 'editor.action.linkedEditing',
          label: localize2('linkedEditing.label', 'Start Linked Editing'),
          precondition: ContextKeyExpr.and(< ContextKeyExpression?>[
            EditorContextKeys.writable,
            EditorContextKeys.hasRenameProvider,
          ]),
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            primary: KeyMod.CtrlCmd | KeyMod.Shift | KeyCode.F2,
            weight: KeybindingWeight.EditorContrib,
          ),
        ));

  /// 1:1: `runCommand(accessor, args: [URI, IPosition])`.
  @override
  Object? runCommand(ServicesAccessor accessor, Object? args) {
    final Object editorService =
        accessor.get(ICodeEditorService) as Object;
    final List<Object?> list =
        (args is List) ? args.cast<Object?>() : <Object?>[null, null];
    final Object? uri = list.isNotEmpty ? list[0] : null;
    final Object? pos = list.length > 1 ? list[1] : null;

    if (URI.isUri(uri) && Position.isIPosition(pos)) {
      final Future<dynamic> opened = (editorService as dynamic).openCodeEditor(
          <String, Object?>{'resource': uri},
          (editorService as dynamic).getActiveCodeEditor()) as Future<dynamic>;
      return opened.then<void>((dynamic editor) {
        if (editor == null) {
          return;
        }
        (editor as dynamic).setPosition(pos);
        (editor as dynamic).invokeWithinContext(
            (ServicesAccessor editorAccessor) {
          reportTelemetry(editorAccessor, editor);
          return run(editorAccessor, editor, null);
        });
      }, onError: (Object error) {
        onUnexpectedError(error);
      });
    }

    return super.runCommand(accessor, args);
  }

  @override
  Object? run(ServicesAccessor accessor, Object editor, Object? args) {
    final LinkedEditingContribution? controller =
        LinkedEditingContribution.get(editor);
    if (controller != null) {
      return Future<void>.value(controller.updateRanges(true));
    }
    return Future<void>.value();
  }
}

/// 1:1: `const LinkedEditingCommand =
/// EditorCommand.bindToContribution<LinkedEditingContribution>(...)`.
class LinkedEditingCommand extends EditorCommand {
  LinkedEditingCommand(
    ICommandOptions opts,
    this._controllerGetter,
    this._handler,
  ) : super(opts);

  final LinkedEditingContribution? Function(Object editor) _controllerGetter;
  final void Function(LinkedEditingContribution controller, Object? args)
      _handler;

  @override
  Object? runEditorCommand(
      ServicesAccessor accessor, Object editor, Object? args) {
    final LinkedEditingContribution? controller = _controllerGetter(editor);
    if (controller != null) {
      _handler(controller, args);
    }
    return null;
  }
}

/// 1:1: `function getLinkedEditingRanges(...)`.
Future<LinkedEditingRanges?> getLinkedEditingRanges(
  LanguageFeatureRegistry<Object?> providers,
  Object model,
  Position position,
  CancellationToken token,
) async {
  final List<Object?> orderedByScore = providers.ordered(model as dynamic);

  // in order of score ask the linked editing range provider
  // until someone response with a good result
  // (good = not null)
  final Object? result = await first<Object?>(
    orderedByScore.map<ITask<Future<Object?>>>((Object? raw) {
      final dynamic provider = raw;
      return () async {
        try {
          return await provider.provideLinkedEditingRanges(
              model, position, token) as Object?;
        } catch (e) {
          onUnexpectedExternalError(e);
          return null;
        }
      };
    }).toList(),
    (Object? result) =>
        result != null &&
        arrays.isNonEmptyArray((result as dynamic).ranges),
  );
  return result as LinkedEditingRanges?;
}

/// 1:1: `export const editorLinkedEditingBackground = registerColor(...)`.
final String editorLinkedEditingBackground = registerColor(
  'editor.linkedEditingBackground',
  <String, Object?>{
    'dark': Color.fromHex('#f00').transparent(0.3),
    'light': Color.fromHex('#f00').transparent(0.3),
    'hcDark': Color.fromHex('#f00').transparent(0.3),
    'hcLight': Color.white,
  },
  localize('editorLinkedEditingBackground',
      'Background color when the editor auto renames on type.'),
);

// ---------------------------------------------------------------------------
// Registration (TS module-level side effects, now explicit and lazy).
// ---------------------------------------------------------------------------

final List<List<Object?>> linkedEditingRegisteredContributions =
    <List<Object?>>[];
final List<EditorAction> linkedEditingRegisteredActions = <EditorAction>[];
final List<EditorCommand> linkedEditingRegisteredCommands = <EditorCommand>[];
final List<List<Object?>> linkedEditingRegisteredColors =
    <List<Object?>>[];

bool _linkedEditingRegistered = false;

/// 1:1: module-load `registerEditorCommand` / `registerColor` /
/// `registerModelAndPositionCommand` / `registerEditorContribution` /
/// `registerEditorAction`.
void registerLinkedEditing() {
  if (_linkedEditingRegistered) return;
  _linkedEditingRegistered = true;

  final LinkedEditingCommand linkedEditingCommand = LinkedEditingCommand(
    ICommandOptions(
      id: 'cancelLinkedEditingInput',
      precondition: CONTEXT_ONTYPE_RENAME_INPUT_VISIBLE,
      kbOpts: ICommandKeybindingsOptions(
        kbExpr: EditorContextKeys.editorTextFocus,
        weight: KeybindingWeight.EditorContrib + 99,
        primary: KeyCode.Escape,
        secondary: <Object>[KeyMod.Shift | KeyCode.Escape],
      ),
    ),
    LinkedEditingContribution.get,
    (LinkedEditingContribution x, Object? args) => x.clearRanges(),
  );
  registerEditorCommand(linkedEditingCommand);
  linkedEditingRegisteredCommands.add(linkedEditingCommand);

  linkedEditingRegisteredColors.add(<Object?>[
    editorLinkedEditingBackground,
    <String, Object?>{
      'dark': '#ff4c4c',
      'light': '#ff4c4c',
      'hcDark': '#ff4c4c',
      'hcLight': '#ffffff',
    },
    localize('editorLinkedEditingBackground',
        'Background color when the editor auto renames on type.'),
  ]);

  registerModelAndPositionCommand('_executeLinkedEditingProvider',
      (ServicesAccessor _accessor, Object model, Position position,
          [List<Object?> args = const <Object?>[]]) {
    final Object? languageFeaturesService =
        _accessor.get(ILanguageFeaturesService);
    final dynamic linkedEditingRangeProvider =
        (languageFeaturesService as dynamic).linkedEditingRangeProvider;
    return getLinkedEditingRanges(linkedEditingRangeProvider, model, position,
        CancellationToken.none);
  });

  registerEditorContribution(LinkedEditingContribution.ID,
      LinkedEditingContribution, EditorContributionInstantiation.AfterFirstRender);
  linkedEditingRegisteredContributions.add(<Object?>[
    LinkedEditingContribution.ID,
    'LinkedEditingContribution',
    EditorContributionInstantiation.AfterFirstRender,
  ]);

  final LinkedEditingAction linkedEditingAction = registerEditorAction(
      () => LinkedEditingAction());
  linkedEditingRegisteredActions.add(linkedEditingAction);
}
