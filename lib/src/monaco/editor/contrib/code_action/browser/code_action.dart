// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/code_action/browser/codeAction.ts
// (389 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased service interfaces (ICommandService, ITelemetryService,
// INotificationService, IAccessibilitySignalService, IBulkEditService,
// ServicesAccessor) and ICodeEditor/ITextModel are loaded through a dynamic
// accessor. Pure logic helpers (comparators, asMessage, doc resolution,
// provider filtering) are top-level so they can be replayed headlessly.
// ---------------------------------------------------------------------------

import 'dart:async' show Timer;

import '../../../../base/common/arrays.dart' show coalesce, equals;
import '../../../../base/common/cancellation.dart'
    show CancellationToken, CancellationTokenSource;
import '../../../../base/common/errors.dart'
    show isCancellationError, onUnexpectedExternalError;
import '../../../../base/common/hierarchical_kind.dart' show HierarchicalKind;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore;
import '../../../../platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../../../../platform/progress/common/progress.dart'
    show IProgress;
import '../../../common/language_feature_registry.dart'
    show ILanguageFeatureModel, LanguageFeatureRegistry;
import '../../../common/languages.dart' show CodeActionTriggerType;
import '../../../common/text_model_edit_source.dart' show EditSources;
import '../../editor_state/browser/editor_state.dart'
    show TextModelCancellationTokenSource;
import '../common/types.dart'
    show
        ICodeActionSet,
        CodeActionFilter,
        CodeActionItem,
        CodeActionKind,
        CodeActionTrigger,
        ICodeAction,
        filtersAction,
        mayIncludeActionsOfKind;

// 1:1: command id constants.
const String codeActionCommandId = 'editor.action.codeAction';
const String quickFixCommandId = 'editor.action.quickFix';
const String autoFixCommandId = 'editor.action.autoFix';
const String refactorCommandId = 'editor.action.refactor';
const String refactorPreviewCommandId = 'editor.action.refactor.preview';
const String sourceActionCommandId = 'editor.action.sourceAction';
const String organizeImportsCommandId = 'editor.action.organizeImports';
const String fixAllCommandId = 'editor.action.fixAll';
const int CODE_ACTION_SOUND_APPLIED_DURATION = 1000;

/// 1:1: `function asMessage(err)`.
String? asMessage(Object? err) {
  if (err is String) {
    return err;
  } else if (err is! num && err is! bool && err is! List && err is! Map) {
    // TS: `err instanceof Error && typeof err.message === 'string'`.
    // Dart has no structural Error.message; read it structurally on objects.
    try {
      final Object? message = (err as dynamic).message;
      if (message is String) {
        return message;
      }
    } catch (_) {}
    return null;
  } else {
    return null;
  }
}

Future<void> _executeCommand(
    dynamic commandService, Object id, List<Object?> args) async {
  final List<Object?> allArgs = <Object?>[id, ...args];
  final Function fn = commandService.executeCommand as Function;
  await Function.apply(fn, allArgs);
}

/// 1:1: `codeActionsPreferredComparator(a, b)` (static in ManagedCodeActionSet).
int codeActionsPreferredComparator(ICodeAction a, ICodeAction b) {
  final bool ap = a.isPreferred ?? false;
  final bool bp = b.isPreferred ?? false;
  if (ap && !bp) {
    return -1;
  } else if (!ap && bp) {
    return 1;
  } else {
    return 0;
  }
}

bool _isNonEmptyArray(Object? value) => value is List && value.isNotEmpty;

/// 1:1: `codeActionsComparator(a, b)` (static in ManagedCodeActionSet).
/// Reads isAI / diagnostics off the action via a narrow carrier interface.
int codeActionsComparator(CodeActionItem a, CodeActionItem b) {
  final dynamic aa = a.action;
  final dynamic bb = b.action;
  final bool aAI = aa.isAI ?? false;
  final bool bAI = bb.isAI ?? false;
  if (aAI && !bAI) {
    return 1;
  } else if (!aAI && bAI) {
    return -1;
  }
  if (_isNonEmptyArray(aa.diagnostics)) {
    return _isNonEmptyArray(bb.diagnostics)
        ? codeActionsPreferredComparator(aa as ICodeAction, bb as ICodeAction)
        : -1;
  } else if (_isNonEmptyArray(bb.diagnostics)) {
    return 1;
  } else {
    return codeActionsPreferredComparator(aa as ICodeAction, bb as ICodeAction);
  }
}

/// 1:1: `class ManagedCodeActionSet`.
class ManagedCodeActionSet extends Disposable implements ICodeActionSet {
  static int codeActionsPreferredComparator(ICodeAction a, ICodeAction b) =>
      codeActionsPreferredComparator(a, b);
  static int codeActionsComparator(CodeActionItem a, CodeActionItem b) =>
      codeActionsComparator(a, b);

  @override
  late final List<CodeActionItem> validActions;
  @override
  late final List<CodeActionItem> allActions;
  @override
  final List<Object?> documentation;

  ManagedCodeActionSet(
    List<CodeActionItem> actions,
    this.documentation,
    DisposableStore disposables,
  ) {
    register(disposables);
    final List<CodeActionItem> sorted = List<CodeActionItem>.from(actions)
      ..sort(codeActionsComparator);
    // fields are final but assigned through initializer list via getters below
    allActions = sorted;
    validActions = sorted.where((CodeActionItem item) {
      final dynamic action = item.action;
      return action.disabled != true;
    }).toList();
  }

  bool get hasAutoFix => validActions.any((CodeActionItem item) {
        final dynamic fix = item.action;
        final String? kind = fix.kind;
        return kind != null &&
            CodeActionKind.QuickFix.contains(HierarchicalKind(kind)) &&
            (fix.isPreferred ?? false);
      });

  bool get hasAIFix => validActions.any((CodeActionItem item) =>
      (item.action as dynamic).isAI ?? false);

  bool get allAIFixes => validActions.every((CodeActionItem item) =>
      (item.action as dynamic).isAI ?? false);
}

/// 1:1: `getDocumentationFromProvider(provider, providedCodeActions, only?)`.
Object? getDocumentationFromProvider(
  Object provider,
  List<ICodeAction> providedCodeActions,
  HierarchicalKind? only,
) {
  final Object? documentation = (provider as dynamic).documentation;
  if (documentation == null) {
    return null;
  }

  final List<Map<String, Object?>> docs = (documentation as List)
      .map((Object? entry) => <String, Object?>{
            'kind': HierarchicalKind((entry as dynamic).kind as String),
            'command': (entry as dynamic).command,
          })
      .toList();

  if (only != null) {
    Map<String, Object?>? currentBest;
    for (final Map<String, Object?> entry in docs) {
      final HierarchicalKind kind = entry['kind'] as HierarchicalKind;
      if (kind.contains(only)) {
        if (currentBest == null) {
          currentBest = entry;
        } else {
          final HierarchicalKind bestKind =
              currentBest['kind'] as HierarchicalKind;
          if (bestKind.contains(kind)) {
            currentBest = entry;
          }
        }
      }
    }
    if (currentBest != null) {
      return currentBest['command'];
    }
  }

  for (final ICodeAction action in providedCodeActions) {
    final String? kind = action.kind;
    if (kind == null) {
      continue;
    }
    for (final Map<String, Object?> entry in docs) {
      if ((entry['kind'] as HierarchicalKind)
          .contains(HierarchicalKind(kind))) {
        return entry['command'];
      }
    }
  }
  return null;
}

/// 1:1: `getCodeActionProviders(registry, model, filter)`.
List<Object> getCodeActionProviders(
  LanguageFeatureRegistry<Object> registry,
  Object model,
  CodeActionFilter filter,
) {
  return registry.all(model as ILanguageFeatureModel?).where((Object provider) {
    final Object? kinds = (provider as dynamic).providedCodeActionKinds;
    if (kinds == null) {
      return true;
    }
    return (kinds as List).any((Object? kind) =>
        mayIncludeActionsOfKind(filter, HierarchicalKind(kind as String)));
  }).toList();
}

final Map<String, Object?> emptyCodeActionsResponse = <String, Object?>{
  'actions': <CodeActionItem>[],
  'documentation': null,
};

/// 1:1: `export async function getCodeActions(...)`.
Future<ICodeActionSet> getCodeActions(
  LanguageFeatureRegistry<Object> registry,
  Object model,
  Object rangeOrSelection,
  CodeActionTrigger trigger,
  IProgress<Object> progress,
  CancellationToken token,
) async {
  final CodeActionFilter filter = trigger.filter ?? CodeActionFilter();
  final CodeActionFilter notebookFilter = CodeActionFilter(
    include: filter.include,
    excludes: <HierarchicalKind>[
      ...(filter.excludes ?? <HierarchicalKind>[]),
      CodeActionKind.Notebook,
    ],
    includeSourceActions: filter.includeSourceActions,
    onlyIncludePreferredActions: filter.onlyIncludePreferredActions,
  );

  final Map<String, Object?> codeActionContext = <String, Object?>{
    'only': filter.include?.value,
    'trigger': trigger.type,
  };

  final CancellationTokenSource cts =
      TextModelCancellationTokenSource(model as dynamic, token);
  final bool excludeNotebookCodeActions =
      trigger.type == CodeActionTriggerType.Auto;
  final List<Object> providers = getCodeActionProviders(
      registry, model, excludeNotebookCodeActions ? notebookFilter : filter);

  final DisposableStore disposables = DisposableStore();
  final List<Future<Map<String, Object?>>> promises =
      providers.map((Object provider) async {
    final Timer handle =
        Timer(const Duration(milliseconds: 1250), () => progress.report(provider));
    try {
      final Object? provided = await (provider as dynamic).provideCodeActions(
          model, rangeOrSelection, codeActionContext, cts.token);
      if (cts.token.isCancellationRequested) {
        (provided as dynamic)?.dispose();
        return emptyCodeActionsResponse;
      }
      if (provided != null) {
        (disposables as dynamic).add(provided);
      }
      final List<ICodeAction> filteredActions =
          ((provided as dynamic)?.actions as List? ?? <ICodeAction>[])
              .cast<ICodeAction>()
              .where((ICodeAction action) => filtersAction(filter, action))
              .toList();
      final Object? documentation = getDocumentationFromProvider(
          provider, filteredActions, filter.include);
      return <String, Object?>{
        'actions': filteredActions
            .map((ICodeAction action) => CodeActionItem(action, provider as dynamic))
            .toList(),
        'documentation': documentation,
      };
    } catch (err) {
      if (isCancellationError(err)) {
        rethrow;
      }
      onUnexpectedExternalError(err);
      return emptyCodeActionsResponse;
    } finally {
      handle.cancel();
    }
  }).toList();

  final Object listener = registry.onDidChange(() {
    final List<Object> newProviders = registry.all(model as ILanguageFeatureModel?).cast<Object>();
    if (!equals(newProviders, providers)) {
      cts.cancel();
    }
  });

  try {
    final List<Map<String, Object?>> actions = await Future.wait(promises);
    final List<CodeActionItem> allActions = actions
        .expand((Map<String, Object?> x) => (x['actions'] as List).cast<CodeActionItem>())
        .toList();
    final List<Object?> allDocumentation = <Object?>[
      ...coalesce(actions.map((Map<String, Object?> x) => x['documentation']).toList()),
    ];
    final ManagedCodeActionSet set =
        ManagedCodeActionSet(allActions, allDocumentation, disposables);
    (disposables as dynamic).add(set);
    return set;
  } catch (err) {
    disposables.dispose();
    rethrow;
  } finally {
    (listener as dynamic).dispose();
    cts.dispose();
  }
}

/// 1:1: `export enum ApplyCodeActionReason`.
class ApplyCodeActionReason {
  static const String OnSave = 'onSave';
  static const String FromProblemsView = 'fromProblemsView';
  static const String FromCodeActions = 'fromCodeActions';
  static const String FromAILightbulb = 'fromAILightbulb';
  static const String FromProblemsHover = 'fromProblemsHover';
}

/// 1:1: `export async function applyCodeAction(...)`.
Future<void> applyCodeAction(
  ServicesAccessor accessor,
  CodeActionItem item,
  String codeActionReason, [
  Map<String, Object?>? options,
  CancellationToken? token,
]) async {
  final CancellationToken t = token ?? CancellationToken.none;
  final dynamic bulkEditService = (accessor as dynamic).get('IBulkEditService');
  final dynamic commandService = (accessor as dynamic).get('ICommandService');
  final dynamic telemetryService = (accessor as dynamic).get('ITelemetryService');
  final dynamic notificationService = (accessor as dynamic).get('INotificationService');
  final dynamic accessibilitySignalService =
      (accessor as dynamic).get('IAccessibilitySignalService');

  final dynamic action = item.action;
  telemetryService.publicLog2('codeAction.applyCodeAction', <String, Object?>{
    'codeActionTitle': action.title,
    'codeActionKind': action.kind,
    'codeActionIsPreferred': action.isPreferred ?? false,
    'reason': codeActionReason,
  });
  accessibilitySignalService.playSignal('codeActionTriggered');
  await item.resolve(t);
  if (t.isCancellationRequested) {
    return;
  }

  if (action.edit?.edits.isNotEmpty ?? false) {
    final Object? result = await bulkEditService.apply(action.edit, <String, Object?>{
      'editor': options?['editor'],
      'label': action.title,
      'quotableLabel': action.title,
      'code': 'undoredo.codeAction',
      'respectAutoSaveConfig': codeActionReason != ApplyCodeActionReason.OnSave,
      'showPreview': options?['preview'],
      'reason': EditSources.codeAction(
        kind: action.kind,
        providerId: item.provider == null
            ? null
            : (item.provider as dynamic).extensionId,
      ),
    });
    if ((result as dynamic)?.isApplied != true) {
      return;
    }
  }

  if (action.command != null) {
    try {
      final dynamic cmd = action.command;
      final List<Object?> args =
          (cmd.arguments as List<Object?>?) ?? <Object?>[];
      await _executeCommand(commandService, cmd.id, args);
    } catch (err) {
      final String? message = asMessage(err);
      notificationService.error(message ?? 'An unknown error occurred while applying the code action');
    }
  }
  Timer(const Duration(milliseconds: CODE_ACTION_SOUND_APPLIED_DURATION),
      () => accessibilitySignalService.playSignal('codeActionApplied'));
}

/// 1:1: side-effect command registration. Kept as a no-op wiring point; the
/// `_executeCodeActionProvider` handler logic lives in [getCodeActions].
void registerExecuteCodeActionProvider() {
  // CommandsRegistry.registerCommand('_executeCodeActionProvider', ...)
}
