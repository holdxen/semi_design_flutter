// Code-lens providers and their feature service.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

class MonacoCommand {
  const MonacoCommand({
    required this.id,
    required this.title,
    this.arguments = const <Object?>[],
  });

  final String id;
  final String title;
  final List<Object?> arguments;
}

class MonacoCodeLens {
  const MonacoCodeLens({required this.range, this.command});

  final Range range;

  /// May be null when the provider resolves the command later.
  final MonacoCommand? command;
}

abstract interface class CodeLensProvider {
  Future<List<MonacoCodeLens>?> provideCodeLenses(
    Document model,
    CancellationToken token,
  );
}

class CodeLensService {
  CodeLensService([LanguageFeatureRegistry<CodeLensProvider>? registry])
      : registry = registry ?? LanguageFeatureRegistry<CodeLensProvider>();

  final LanguageFeatureRegistry<CodeLensProvider> registry;

  Future<List<MonacoCodeLens>> provideCodeLenses({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<MonacoCodeLens> result = <MonacoCodeLens>[];
    for (final CodeLensProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<MonacoCodeLens>? lenses =
            await provider.provideCodeLenses(
          controller.model,
          effectiveToken,
        );
        if (lenses != null && !effectiveToken.isCancelled) {
          result.addAll(lenses);
        }
      } catch (_) {
        continue;
      }
    }
    return result;
  }
}
