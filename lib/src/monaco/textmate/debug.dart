// Port of vscode-textmate `src/debug.ts` @faa1ee7b (v9.4.0).
//
// The TS file reads a Node process environment variable. Dart has
// `bool.fromEnvironment`, which is a compile-time constant — that is the closest
// equivalent, and it means the flag is tree-shaken in release builds.

/// Diagnostic switches, mirroring the TS `DebugFlags` object.
class DebugFlags {
  const DebugFlags._();

  /// Whether to verify invariants while tokenizing.
  ///
  /// Enable with `--dart-define=VSCODE_TEXTMATE_DEBUG=true`.
  static const bool inDebugMode =
      bool.fromEnvironment('VSCODE_TEXTMATE_DEBUG');

  /// 1:1: `UseOnigurumaFindOptions`.
  ///
  /// When false the scanner is called without the `FindOption` bitmask, matching
  /// what the TS code does by default. Kept as a switch because the options
  /// change match semantics: `NotBeginString` makes `\A` fail at non-zero
  /// offsets.
  static const bool useOnigurumaFindOptions = false;
}
