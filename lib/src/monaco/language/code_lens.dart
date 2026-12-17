// Code-lens providers and their feature service.
//
// Upstream reference: `src/vs/editor/contrib/codelens/browser/codelens.ts`
// (`CodeLensModel`, `getCodeLensModel`, `_executeCodeLensProvider`).
//
// Behaviour mirrored from upstream:
//
//   * every matching provider is queried in parallel; a provider that throws is
//     isolated (`onUnexpectedExternalError`) and a `null` list contributes no
//     lenses;
//   * a cancelled request produces an empty result instead of a partial list
//     (`CodeLensModel.Empty`);
//   * lenses are ordered by `(startLineNumber, provider rank, startColumn)`,
//     with the provider's registration order breaking complete ties;
//   * resolution runs on the provider that supplied the lens (upstream stores
//     `{ symbol, provider }` per lens and calls `item.provider.resolveCodeLens`),
//     only for lenses that have no command yet; a `null`/throwing resolve keeps
//     the original unresolved lens in the model. The editor view only renders
//     lenses that end up with a command, which is what upstream's
//     `CodeLensWidget.withCommands` does.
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

  /// Upstream `CodeLensItem.provider`: the provider that produced a lens, used
  /// later to resolve it. Identity-keyed so two equal-looking lenses keep
  /// their own provider.
  final Map<MonacoCodeLens, CodeLensProvider> _providersByLens =
      Map<MonacoCodeLens, CodeLensProvider>.identity();

  Future<List<MonacoCodeLens>> provideCodeLenses({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<CodeLensProvider> providers = registry.providersFor(
      controller.languageId,
    );
    // `_providersByLens` only describes the latest provide pass; a lens whose
    // object identity is reused by a later provider still resolves against the
    // latest owning provider.
    _providersByLens.clear();

    // 1:1 `getCodeLensModel`: `provider.map(async ...)` + `Promise.all`, one
    // failure must not hide the other providers' lenses.
    final List<List<MonacoCodeLens>?> results =
        await Future.wait<List<MonacoCodeLens>?>(
          <Future<List<MonacoCodeLens>?>>[
            for (final CodeLensProvider provider in providers)
              _provideFrom(provider, controller.model, effectiveToken),
          ],
        );

    if (effectiveToken.isCancelled) {
      _providersByLens.clear();
      return const <MonacoCodeLens>[];
    }

    final List<({MonacoCodeLens lens, int providerRank, int column, int order})>
    entries = <({MonacoCodeLens lens, int providerRank, int column, int order})>[];
    int order = 0;
    for (int rank = 0; rank < providers.length; rank++) {
      final List<MonacoCodeLens>? lenses = results[rank];
      if (lenses == null) continue;
      final CodeLensProvider provider = providers[rank];
      for (final MonacoCodeLens lens in lenses) {
        _providersByLens[lens] = provider;
        entries.add((
          lens: lens,
          providerRank: rank,
          column: lens.range.startColumn,
          order: order++,
        ));
      }
    }

    // 1:1 `getCodeLensModel` sort: line, provider rank, column. `order` keeps
    // equal keys in declaration order (upstream's `Array.sort` is stable).
    entries.sort((
      ({MonacoCodeLens lens, int providerRank, int column, int order}) a,
      ({MonacoCodeLens lens, int providerRank, int column, int order}) b,
    ) {
      final int line = a.lens.range.startLineNumber.compareTo(
        b.lens.range.startLineNumber,
      );
      if (line != 0) return line;
      final int rank = a.providerRank.compareTo(b.providerRank);
      if (rank != 0) return rank;
      final int column = a.column.compareTo(b.column);
      if (column != 0) return column;
      return a.order.compareTo(b.order);
    });

    return <MonacoCodeLens>[for (final entry in entries) entry.lens];
  }

  Future<List<MonacoCodeLens>?> _provideFrom(
    CodeLensProvider provider,
    Document model,
    CancellationToken token,
  ) async {
    try {
      return await provider.provideCodeLenses(model, token);
    } catch (_) {
      // `onUnexpectedExternalError(err)`: isolate provider failures.
      return null;
    }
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
      if (lens.command != null) {
        resolved.add(lens);
        continue;
      }
      // `request.provider.resolveCodeLens`: only the provider that supplied
      // this lens resolves it, never an unrelated provider that happens to be
      // registered for the same language.
      final CodeLensProvider? provider = _providersByLens[lens];
      if (effectiveToken.isCancelled ||
          provider is! CodeLensResolveProvider) {
        // Upstream keeps the unresolved symbol in the model; the view filters
        // it out because it has no command.
        resolved.add(lens);
        continue;
      }
      MonacoCodeLens? next;
      try {
        next = await (provider as CodeLensResolveProvider).resolveCodeLens(
          controller.model,
          lens,
          effectiveToken,
        );
      } catch (_) {
        // `onUnexpectedExternalError`: keep the original unresolved symbol.
        next = null;
      }
      resolved.add(next ?? lens);
    }
    return resolved;
  }
}
