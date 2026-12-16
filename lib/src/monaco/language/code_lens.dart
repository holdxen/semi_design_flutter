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

/// Optional capability to resolve a lens whose command was not supplied by
/// [CodeLensProvider.provideCodeLenses].
abstract interface class CodeLensResolveProvider {
  Future<MonacoCodeLens?> resolveCodeLens(
    Document model,
    MonacoCodeLens lens,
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
    for (final CodeLensProvider provider in registry.providersFor(
      controller.languageId,
    )) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<MonacoCodeLens>? lenses = await provider.provideCodeLenses(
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

  Future<List<MonacoCodeLens>> resolveCodeLenses({
    required MonacoEditorController controller,
    required List<MonacoCodeLens> lenses,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<MonacoCodeLens> resolved = <MonacoCodeLens>[];
    for (final MonacoCodeLens lens in lenses) {
      if (effectiveToken.isCancelled) break;
      if (lens.command != null) {
        resolved.add(lens);
        continue;
      }
      MonacoCodeLens? next;
      for (final CodeLensProvider provider in registry.providersFor(
        controller.languageId,
      )) {
        if (provider is! CodeLensResolveProvider) continue;
        try {
          next = await (provider as CodeLensResolveProvider).resolveCodeLens(
            controller.model,
            lens,
            effectiveToken,
          );
          if (next != null) break;
        } catch (_) {
          continue;
        }
      }
      if (next != null && next.command != null) resolved.add(next);
    }
    return resolved;
  }
}
