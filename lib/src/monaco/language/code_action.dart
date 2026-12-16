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
    this.command,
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

  /// Command id to execute when chosen (in addition to any [edit]).
  final String? command;
}

abstract interface class CodeActionProvider {
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  );
}

class CodeActionService {
  CodeActionService([LanguageFeatureRegistry<CodeActionProvider>? registry])
    : registry = registry ?? LanguageFeatureRegistry<CodeActionProvider>();

  final LanguageFeatureRegistry<CodeActionProvider> registry;

  Future<List<CodeAction>> provideCodeActions({
    required MonacoEditorController controller,
    required Range range,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<CodeAction> result = <CodeAction>[];
    for (final CodeActionProvider provider in registry.providersFor(
      controller.languageId,
    )) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<CodeAction>? actions = await provider.provideCodeActions(
          controller.model,
          range,
          effectiveToken,
        );
        if (actions != null && !effectiveToken.isCancelled) {
          result.addAll(actions);
        }
      } catch (_) {
        continue;
      }
    }
    return result;
  }
}
