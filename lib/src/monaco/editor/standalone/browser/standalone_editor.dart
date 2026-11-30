// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/standalone/browser/standaloneEditor.ts @bfbf12b
// (625 lines). Translated 1:1 for the pure-logic parts:
//   * `getSafeTokenizationSupport` (registry lookup with a null-tokenize
//     fallback)
//   * `tokenize(text, languageId)` (line-by-line state threading)
//   * the `ICommandDescriptor` / `IActionDescriptor` → registry payload shape
//     used by `addCommand` / `addEditorAction`
//   * `addKeybindingRule(s)` payload normalization
//   * `createModel`'s `(value, language?, uri?)` argument resolution
//
// Adaptations (no algorithm/control-flow change):
//   * `languages.TokenizationRegistry` is the port's `TokenizationRegistry`.
//   * `nullTokenize` / `NullState` come from `common/languages/nullTokenize`.
//   * `splitLines` comes from `base/common/strings`.
//   * The DOM-facing `create*` / `colorizeElement` APIs stay out of scope (they
//     need the unported standalone services container).
// ---------------------------------------------------------------------------

import '../../../base/common/strings.dart' as strings;
import '../../../base/common/uri.dart' show URI;
import '../../common/languages/null_tokenize.dart'
    show NullState, nullTokenize;
import '../../common/languages.dart' show TokenizationRegistry;

/// 1:1: the `ITokenizationSupport` surface `tokenize` uses.
abstract class ISafeTokenizationSupport {
  Object? getInitialState();
  Object? tokenize(String line, bool hasEOL, Object? state);
}

/// 1:1: `languages.TokenizationResult` (tokens + endState).
class SafeTokenizationResult {
  const SafeTokenizationResult(this.tokens, this.endState);

  final List<Object?> tokens;
  final Object? endState;
}

/// 1:1: `getSafeTokenizationSupport(language)`.
ISafeTokenizationSupport getSafeTokenizationSupport(String language) {
  final Object? registered = TokenizationRegistry.get(language);
  if (registered != null) {
    return _RegistryTokenizationSupport(registered);
  }
  return _NullTokenizationSupport(language);
}

/// Wraps the registry's support so the result is normalized.
class _RegistryTokenizationSupport implements ISafeTokenizationSupport {
  _RegistryTokenizationSupport(this._inner);

  final Object _inner;

  @override
  Object? getInitialState() => (_inner as dynamic).getInitialState();

  @override
  Object? tokenize(String line, bool hasEOL, Object? state) =>
      (_inner as dynamic).tokenize(line, hasEOL, state);
}

/// 1:1: the fallback `{ getInitialState: () => NullState, tokenize:
/// (line, hasEOL, state) => nullTokenize(language, state) }`.
class _NullTokenizationSupport implements ISafeTokenizationSupport {
  _NullTokenizationSupport(this._language);

  final String _language;

  @override
  Object? getInitialState() => NullState.instance;

  @override
  Object? tokenize(String line, bool hasEOL, Object? state) =>
      nullTokenize(_language, state);
}

/// 1:1: `tokenize(text, languageId)` → `Token[][]`.
///
/// Needed in order to get the mode registered for subsequent look-ups:
/// `TokenizationRegistry.getOrCreate(languageId)`.
List<List<Object?>> tokenize(String text, String languageId) {
  TokenizationRegistry.getOrCreate(languageId);

  final ISafeTokenizationSupport tokenizationSupport =
      getSafeTokenizationSupport(languageId);
  final List<String> lines = strings.splitLines(text);
  final List<List<Object?>> result = <List<Object?>>[];
  Object? state = tokenizationSupport.getInitialState();
  for (int i = 0, len = lines.length; i < len; i++) {
    final String line = lines[i];
    final Object? tokenizationResult =
        tokenizationSupport.tokenize(line, true, state);
    if (tokenizationResult == null) {
      // The null tokenizer always returns a result; a registry support that
      // returns null is treated as "no tokens for this line".
      result.add(<Object?>[]);
      continue;
    }
    final dynamic typed = tokenizationResult;
    final Object? tokens = typed.tokens;
    result.add(tokens is List ? tokens.cast<Object?>() : <Object?>[]);
    state = typed.endState;
  }
  return result;
}

/// 1:1: `ICommandDescriptor`.
class ICommandDescriptor {
  ICommandDescriptor({required this.id, required this.handler});

  final String id;
  final Object? Function(Object? accessor, List<Object?> args) handler;
}

/// 1:1: `addCommand(descriptor)`'s registry payload.
({String id, Object? Function(Object? accessor, List<Object?> args) handler})
    commandRegistryPayload(ICommandDescriptor descriptor) =>
        (id: descriptor.id, handler: descriptor.handler);

/// 1:1: `IActionDescriptor` → the action registration payload.
class IActionDescriptor {
  IActionDescriptor({
    required this.id,
    required this.label,
    this.keybindings,
    this.contextMenuGroupId,
    this.contextMenuOrder,
    this.contextMenuGroup,
    this.keybindingContext,
    this.f1,
    this.precondition,
    required this.run,
  });

  final String id;
  final String label;
  final List<Object>? keybindings;
  final String? contextMenuGroupId;
  final num? contextMenuOrder;
  final String? contextMenuGroup;
  final String? keybindingContext;
  final bool? f1;
  final Object? precondition;
  final Object? Function(Object? accessor, Object? editor, List<Object?> args)
      run;
}

/// 1:1: `addEditorAction(descriptor)`'s normalized registration payload.
Map<String, Object?> editorActionRegistryPayload(IActionDescriptor descriptor) {
  final Map<String, Object?> payload = <String, Object?>{
    'id': descriptor.id,
    'label': descriptor.label,
    'keybindings': List<Object>.of(descriptor.keybindings ?? <Object>[]),
    'contextMenuGroupId': descriptor.contextMenuGroupId,
    'contextMenuOrder': descriptor.contextMenuOrder,
    'contextMenuGroup': descriptor.contextMenuGroup,
    'keybindingContext': descriptor.keybindingContext,
    'f1': descriptor.f1 ?? true,
    'precondition': descriptor.precondition,
    'run': descriptor.run,
  };
  if (descriptor.contextMenuGroupId == null && descriptor.contextMenuGroup == null) {
    payload.remove('contextMenuGroupId');
    payload.remove('contextMenuOrder');
    payload.remove('contextMenuGroup');
  }
  return payload;
}

/// 1:1: `IKeybindingRule`.
class IKeybindingRule {
  IKeybindingRule({
    required this.keybinding,
    this.command,
    this.commandArgs,
    this.when,
  });

  final Object keybinding;
  final String? command;
  final Object? commandArgs;
  final String? when;
}

/// 1:1: `addKeybindingRule(rule)`'s normalized payload (the source adds
/// `when: null` and `weight: KeybindingWeight.EditorContrib`).
Map<String, Object?> keybindingRulePayload(IKeybindingRule rule,
        {required int editorContribWeight}) =>
    <String, Object?>{
      'keybinding': rule.keybinding,
      'command': rule.command,
      'commandArgs': rule.commandArgs,
      'when': rule.when,
      'weight': editorContribWeight,
    };

/// 1:1: `addKeybindingRules(rules)` maps each rule.
List<Map<String, Object?>> keybindingRulesPayload(
        List<IKeybindingRule> rules,
        {required int editorContribWeight}) =>
    rules
        .map((IKeybindingRule r) => keybindingRulePayload(r,
            editorContribWeight: editorContribWeight))
        .toList();

/// 1:1: `createModel(value, language?, uri?)` → the creation argument triple.
({String value, String language, URI? uri}) resolveCreateModelArguments(
  String value, [
  String? language,
  URI? uri,
]) =>
    (value: value, language: language ?? 'plaintext', uri: uri);
