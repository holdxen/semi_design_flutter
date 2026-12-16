// Completion providers and the feature service that merges them.
//
// The item/list shapes are a subset of Monaco's `CompletionItem` /
// `CompletionList`; the UI suggest widget is intentionally not part of this
// file. Providers are selected through a LanguageFeatureRegistry and all
// matching providers are consulted (Monaco merges completion lists), with a
// failing provider skipped rather than taking down the whole request.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

enum CompletionItemKind {
  text,
  method,
  function,
  constructor,
  field,
  variable,
  class_,
  interface,
  module,
  property,
  value,
  enum_,
  keyword,
  snippet,
  file,
  reference,
  folder,
  enumMember,
  constant,
  struct,
  event,
  operator,
  typeParameter,
}

class CompletionItem {
  const CompletionItem({
    required this.label,
    this.insertText,
    this.detail,
    this.documentation,
    this.kind = CompletionItemKind.text,
    this.sortText,
    this.filterText,
    this.commitCharacters = const <String>[],
    this.range,
  });

  final String label;
  final String? insertText;
  final String? detail;
  final String? documentation;
  final CompletionItemKind kind;
  final String? sortText;
  final String? filterText;
  final List<String> commitCharacters;
  final Range? range;
}

class CompletionList {
  const CompletionList({required this.items, this.isIncomplete = false});

  final List<CompletionItem> items;
  final bool isIncomplete;
}

abstract interface class CompletionProvider {
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  );
}

/// Optional capability for a [CompletionProvider] that wants suggestions on
/// specific characters (for example `.` for member access).
abstract interface class CompletionTriggerCharacterProvider {
  Set<String> get triggerCharacters;
}

class CompletionService {
  CompletionService([LanguageFeatureRegistry<CompletionProvider>? registry])
    : registry = registry ?? LanguageFeatureRegistry<CompletionProvider>();

  final LanguageFeatureRegistry<CompletionProvider> registry;

  Future<CompletionList?> provideCompletions({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<CompletionItem> items = <CompletionItem>[];
    bool incomplete = false;
    for (final CompletionProvider provider in registry.providersFor(
      controller.languageId,
    )) {
      if (effectiveToken.isCancelled) break;
      try {
        final CompletionList? result = await provider.provideCompletionItems(
          controller.model,
          position,
          effectiveToken,
        );
        if (result == null || effectiveToken.isCancelled) continue;
        items.addAll(result.items);
        incomplete = incomplete || result.isIncomplete;
      } catch (_) {
        continue;
      }
    }
    if (items.isEmpty) return null;
    return CompletionList(items: items, isIncomplete: incomplete);
  }
}
