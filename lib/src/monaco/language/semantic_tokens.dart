// Semantic-token providers and their feature service.
//
// The data shape is a list of decoded tokens (line/column 0-based), which is
// easier for Flutter painters than Monaco's delta-encoded integer array. A
// view layer can convert this to ranges and colours in a later step.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import 'language_features.dart';

class SemanticTokensLegend {
  const SemanticTokensLegend({
    this.tokenTypes = const <String>[],
    this.tokenModifiers = const <String>[],
  });

  final List<String> tokenTypes;
  final List<String> tokenModifiers;
}

class SemanticToken {
  const SemanticToken({
    required this.line,
    required this.character,
    required this.length,
    required this.tokenType,
    this.tokenModifiers = const <String>[],
  });

  /// 0-based line number.
  final int line;

  /// 0-based character offset within the line.
  final int character;

  final int length;
  final String tokenType;
  final List<String> tokenModifiers;
}

class SemanticTokens {
  const SemanticTokens({required this.data});

  final List<SemanticToken> data;
}

abstract interface class SemanticTokensProvider {
  SemanticTokensLegend get legend;

  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  );
}

class SemanticTokensService {
  SemanticTokensService([
    LanguageFeatureRegistry<SemanticTokensProvider>? registry,
  ]) : registry = registry ??
            LanguageFeatureRegistry<SemanticTokensProvider>();

  final LanguageFeatureRegistry<SemanticTokensProvider> registry;

  Future<SemanticTokens?> provideTokens({
    required MonacoEditorController controller,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    for (final SemanticTokensProvider provider
        in registry.providersFor(controller.languageId)) {
      if (effectiveToken.isCancelled) return null;
      try {
        final SemanticTokens? tokens =
            await provider.provideDocumentSemanticTokens(
          controller.model,
          effectiveToken,
        );
        if (tokens != null && !effectiveToken.isCancelled) return tokens;
      } catch (_) {
        continue;
      }
    }
    return null;
  }
}
