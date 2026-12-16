// Basic command safety policy for commands that come from a language server.
//
// Language server responses are untrusted input. Mirrors upstream
// `monaco-lsp-client` `src/adapters/LspCommandPolicy.ts`:
//
//  * a command advertised in `executeCommandProvider.commands` is sent back to
//    the server via `workspace/executeCommand` and is never executed locally;
//  * a command in the local allowlist (`defaultAllowedLocalCommands` plus the
//    host's extra allowlist) may be dispatched to the host's local command
//    handler;
//  * every other command is rejected without a request.
//
// Upstream keeps a registration-count map so a capability can be registered
// multiple times; this bridge re-reads the current server capabilities on
// every decision (the client has no dynamic registration), so a simple set is
// equivalent.

/// What the policy decided for a command id.
enum LspCommandKind {
  /// Advertised by the server in `executeCommandProvider.commands`; goes to
  /// `workspace/executeCommand`.
  server,

  /// A safe local editor command; dispatched to the host, never sent to the
  /// server.
  local,

  /// Not allowed; dropped without a request.
  rejected,
}

/// A command after policy resolution, with the arguments the policy accepted.
class LspResolvedCommand {
  const LspResolvedCommand({
    required this.kind,
    required this.command,
    this.arguments = const <Object?>[],
  });

  final LspCommandKind kind;
  final String command;
  final List<Object?> arguments;

  bool get isAllowed => kind != LspCommandKind.rejected;
}

/// Decides whether a server-provided command may run, and where.
class LspCommandPolicy {
  LspCommandPolicy({
    Iterable<String> localCommands = const <String>[],
    Iterable<String> serverCommands = const <String>[],
  }) : localCommands = <String>{
         ...defaultAllowedLocalCommands,
         for (final String command in localCommands)
           if (command.isNotEmpty) command,
       },
       serverCommands = <String>{
         for (final String command in serverCommands)
           if (command.isNotEmpty) command,
       };

  /// Builds the policy from the current `InitializeResult.capabilities`.
  ///
  /// Reads `executeCommandProvider.commands`; invalid/non-string entries are
  /// ignored. [localCommands] are added to [defaultAllowedLocalCommands].
  factory LspCommandPolicy.fromCapabilities(
    Map<String, Object?>? capabilities, {
    Iterable<String> localCommands = const <String>[],
  }) {
    final Object? provider = capabilities?['executeCommandProvider'];
    final Object? rawCommands = provider is Map ? provider['commands'] : null;
    return LspCommandPolicy(
      localCommands: localCommands,
      serverCommands: <String>[
        if (rawCommands is List)
          for (final Object? command in rawCommands)
            if (command is String) command,
      ],
    );
  }

  /// Local editor commands a language server may trigger without further
  /// configuration. They only open editor UI and cannot modify the document or
  /// reach the host, matching upstream `defaultAllowedLocalCommands`.
  static const Set<String> defaultAllowedLocalCommands = <String>{
    'editor.action.triggerSuggest',
    'editor.action.triggerParameterHints',
  };

  /// Local commands allowed for this policy (defaults + host additions).
  final Set<String> localCommands;

  /// Commands the server advertised in `executeCommandProvider.commands`.
  final Set<String> serverCommands;

  /// Whether [command] is declared by the server and should be sent back.
  bool isServerCommand(String command) => serverCommands.contains(command);

  /// Whether [command] is an allowed local editor command.
  bool isLocalCommand(String command) => localCommands.contains(command);

  /// Server-advertised commands take precedence over local commands, matching
  /// upstream `LspCommandPolicy.resolve`.
  LspCommandKind classify(String command) {
    if (command.isEmpty) return LspCommandKind.rejected;
    if (serverCommands.contains(command)) return LspCommandKind.server;
    if (localCommands.contains(command)) return LspCommandKind.local;
    return LspCommandKind.rejected;
  }

  /// Resolves [command] and [arguments] (with a missing/empty list normalised
  /// to an empty list).
  LspResolvedCommand resolve(
    String command, {
    List<Object?> arguments = const <Object?>[],
  }) {
    final LspCommandKind kind = classify(command);
    return LspResolvedCommand(
      kind: kind,
      command: command,
      arguments: kind == LspCommandKind.rejected
          ? const <Object?>[]
          : List<Object?>.unmodifiable(arguments),
    );
  }
}

/// Whether [target] is a `command:` URI.
///
/// `command:` URIs execute local editor commands when opened, so links coming
/// from a language server must not use them (upstream `isCommandUri`).
bool isLspCommandUri(String target) =>
    RegExp(r'^\s*command:', caseSensitive: false).hasMatch(target);
