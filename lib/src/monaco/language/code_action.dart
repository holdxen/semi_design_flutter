// Code-action providers and the service that merges them.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'formatting.dart' show MonacoTextEdit;
import 'language_features.dart';

class CodeAction {
  const CodeAction({
    required this.title,
    this.kind,
    this.edit = const <MonacoTextEdit>[],
    this.disabled,
    this.isPreferred = false,
    this.isAI = false,
    this.command,
    this.commandArguments = const <Object?>[],
    this.diagnostics = const <Object>[],
  });

  final String title;
  final String? kind;

  /// Text edits applied when the action is chosen. Command-only actions can be
  /// modelled with [command].
  final List<MonacoTextEdit> edit;

  /// When non-null the action is shown disabled with this reason.
  final String? disabled;

  /// Mirrors `CodeAction.isPreferred`; preferred actions sort first.
  final bool isPreferred;

  /// Mirrors `CodeAction.isAI` (`common/languages.ts:1151`): the action is an
  /// AI fix. `allAIFixes`/`hasAIFix` (`contrib/codeAction/browser/codeAction.ts:
  /// 89-95`) and the lightbulb icon/title selection consume it.
  final bool isAI;

  /// Command id to execute when chosen (in addition to any [edit]).
  final String? command;

  /// Arguments passed to [command] (upstream `Command.arguments`).
  final List<Object?> commandArguments;

  /// Diagnostics this action addresses (upstream `CodeAction.diagnostics`).
  /// Only emptiness participates in ordering: actions with diagnostics sort
  /// before actions without them, matching `ManagedCodeActionSet`.
  final List<Object> diagnostics;
}

abstract interface class CodeActionProvider {
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  );
}

/// Optional provider metadata (`CodeActionProvider.providedCodeActionKinds`).
/// When present, the service skips providers whose declared kinds cannot
/// contain any action accepted by the active filter, like upstream
/// `getCodeActionProviders`.
abstract interface class CodeActionKindProvider {
  List<String> get providedCodeActionKinds;
}

/// Upstream `CodeActionKind` containment: `a` contains `a` and `a.b`, but not
/// `ab`; `a.b` does not contain `a`.
bool codeActionKindContains(String parent, String child) =>
    child == parent || child.startsWith('$parent.');

bool _isSourceKind(String? kind) =>
    kind != null && codeActionKindContains('source', kind);

bool _excludesAction(String? actionKind, String exclude, String? include) {
  if (actionKind == null) return false;
  if (!codeActionKindContains(exclude, actionKind)) return false;
  // The include is more specific: do not filter it out.
  if (include != null && codeActionKindContains(exclude, include)) {
    return false;
  }
  return true;
}

/// 1:1: `filtersAction` (`contrib/codeAction/common/types.ts`).
bool filtersCodeAction(
  CodeAction action, {
  String? onlyKind,
  List<String> excludeKinds = const <String>[],
  bool includeSourceActions = false,
  bool onlyPreferred = false,
}) {
  final String? kind = action.kind;
  if (onlyKind != null && onlyKind.isNotEmpty) {
    if (kind == null || !codeActionKindContains(onlyKind, kind)) return false;
  }
  if (excludeKinds.isNotEmpty) {
    for (final String exclude in excludeKinds) {
      if (_excludesAction(kind, exclude, onlyKind)) return false;
    }
  }
  if (!includeSourceActions && _isSourceKind(kind)) return false;
  if (onlyPreferred && !action.isPreferred) return false;
  return true;
}

bool _providerMayMatch(
  List<String> providedKinds, {
  String? onlyKind,
  List<String> excludeKinds = const <String>[],
  bool includeSourceActions = false,
}) {
  // Mirrors `mayIncludeActionsOfKind`: a provided kind may be a subset or
  // superset of the requested kind.
  for (final String provided in providedKinds) {
    if (onlyKind != null &&
        onlyKind.isNotEmpty &&
        !codeActionKindContains(onlyKind, provided) &&
        !codeActionKindContains(provided, onlyKind)) {
      continue;
    }
    bool excluded = false;
    for (final String exclude in excludeKinds) {
      if (_excludesAction(provided, exclude, onlyKind)) {
        excluded = true;
        break;
      }
    }
    if (excluded) continue;
    if (!includeSourceActions && _isSourceKind(provided)) continue;
    return true;
  }
  return false;
}

/// Upstream `ManagedCodeActionSet.codeActionsComparator` (`codeAction.ts:53-65`):
/// non-AI actions first, then actions with diagnostics, then preferred
/// actions; ties keep provider order.
int compareCodeActions(CodeAction a, CodeAction b) {
  // `ManagedCodeActionSet.codeActionsComparator` (`codeAction.ts:53-65`):
  // non-AI actions sort before AI ones.
  if (a.isAI && !b.isAI) return 1;
  if (!a.isAI && b.isAI) return -1;
  final bool aHasDiagnostics = a.diagnostics.isNotEmpty;
  final bool bHasDiagnostics = b.diagnostics.isNotEmpty;
  if (aHasDiagnostics && bHasDiagnostics) {
    return _comparePreferred(a, b);
  }
  if (aHasDiagnostics) return -1;
  if (bHasDiagnostics) return 1;
  return _comparePreferred(a, b);
}

int _comparePreferred(CodeAction a, CodeAction b) {
  if (a.isPreferred && !b.isPreferred) return -1;
  if (!a.isPreferred && b.isPreferred) return 1;
  return 0;
}

/// Menu group order from `contrib/codeAction/browser/codeActionMenu.ts`
/// (`codeActionGroups`); unknown kinds fall into the trailing "More Actions"
/// group.
int codeActionGroupRank(String? kind) {
  if (kind == null) return 7;
  if (codeActionKindContains('quickfix', kind)) return 0;
  if (codeActionKindContains('refactor.extract', kind)) return 1;
  if (codeActionKindContains('refactor.inline', kind)) return 2;
  if (codeActionKindContains('refactor.rewrite', kind)) return 3;
  if (codeActionKindContains('refactor.move', kind)) return 4;
  if (codeActionKindContains('surround', kind)) return 5;
  if (codeActionKindContains('source', kind)) return 6;
  return 7;
}

/// Stable sort for the code-action menu: group order first (upstream
/// `toMenuItems`), then `compareCodeActions` within a group.
List<CodeAction> sortCodeActionsForMenu(List<CodeAction> actions) {
  final List<int> order = List<int>.generate(actions.length, (int i) => i)
    ..sort((int a, int b) {
      final int groupCompare = codeActionGroupRank(actions[a].kind)
          .compareTo(codeActionGroupRank(actions[b].kind));
      if (groupCompare != 0) return groupCompare;
      final int actionCompare = compareCodeActions(actions[a], actions[b]);
      return actionCompare != 0 ? actionCompare : a.compareTo(b);
    });
  return <CodeAction>[for (final int index in order) actions[index]];
}

class CodeActionService {
  CodeActionService([LanguageFeatureRegistry<CodeActionProvider>? registry])
    : registry = registry ?? LanguageFeatureRegistry<CodeActionProvider>();

  final LanguageFeatureRegistry<CodeActionProvider> registry;

  Future<List<CodeAction>> provideCodeActions({
    required MonacoEditorController controller,
    required Range range,
    CancellationToken? token,
    String? onlyKind,
    List<String> excludeKinds = const <String>[],
    bool includeSourceActions = false,
    bool onlyPreferred = false,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    // Upstream `getCodeActions` queries all matching providers in parallel and
    // preserves provider order in the merged result (`allActions` is then
    // sorted by `ManagedCodeActionSet`). The provider set comes from
    // `getCodeActionProviders`, which walks `registry.all(model)` and then
    // drops providers whose `providedCodeActionKinds` cannot contribute
    // (`codeAction.ts:181-191`); `all(model)` is candidate-scored and sorted
    // by `_compareByScoreAndTime` (`languageFeatureRegistry.ts:104-120,
    // 171-203, 210-232`). The port's `.where` below is the same
    // `providedCodeActionKinds` pre-filter, so only the selection itself moves
    // from the language-id-only `providersFor` to the candidate path — a
    // language-id-only walk would keep scheme/glob/unsynchronized
    // registrations the ordered list dropped.
    final List<CodeActionProvider> providers = registry
        .providersForCandidate(controller.languageFeatureCandidate)
        .where((CodeActionProvider provider) {
          if (provider is! CodeActionKindProvider) return true;
          return _providerMayMatch(
            (provider as CodeActionKindProvider).providedCodeActionKinds,
            onlyKind: onlyKind,
            excludeKinds: excludeKinds,
            includeSourceActions: includeSourceActions,
          );
        })
        .toList();
    if (providers.isEmpty || effectiveToken.isCancelled) {
      return const <CodeAction>[];
    }
    final List<List<CodeAction>?> lists = List<List<CodeAction>?>.filled(
      providers.length,
      null,
    );
    await Future.wait(<Future<void>>[
      for (int i = 0; i < providers.length; i++)
        () async {
          try {
            final List<CodeAction>? actions = await providers[i]
                .provideCodeActions(controller.model, range, effectiveToken);
            if (actions != null) lists[i] = actions;
          } catch (_) {
            // Provider errors are isolated.
          }
        }(),
    ]);
    if (effectiveToken.isCancelled) return const <CodeAction>[];
    final List<CodeAction> result = <CodeAction>[];
    for (final List<CodeAction>? actions in lists) {
      if (actions == null) continue;
      for (final CodeAction action in actions) {
        if (filtersCodeAction(
          action,
          onlyKind: onlyKind,
          excludeKinds: excludeKinds,
          includeSourceActions: includeSourceActions,
          onlyPreferred: onlyPreferred,
        )) {
          result.add(action);
        }
      }
    }
    return result;
  }
}
