// Port of VSCode `src/vs/editor/common/diff/linesDiffWithFallback.ts`
// (`bfbf12b35b9`) plus the synchronous computation behind it.
//
// Upstream:
//
// ```ts
// export async function resolveLinesDiffComputerWithFallback(
//   algorithm: DiffAlgorithmName,
//   resolve: (algorithm: DiffAlgorithmName) => ILinesDiffComputer | Promise<ILinesDiffComputer>,
// ): Promise<LinesDiffWithFallbackComputer> {
//   const isPackage = algorithm === 'advanced-external' || algorithm === 'advanced-wasm';
//   let computer: ILinesDiffComputer | undefined;
//   try { computer = await resolve(algorithm); } catch (e) {
//     if (!isPackage) { throw e; }
//     onUnexpectedError(e);
//   }
//   return (originalLines, modifiedLines, options, verify) => { ... };
// }
// ```
//
// The port resolves the requested computer synchronously
// (`LinesDiffComputers.resolve`, which maps `legacy` → `LegacyLinesDiffComputer`
// and the three modern names → `DefaultLinesDiffComputer`) and still returns a
// `Future` so the caller shape matches upstream's `await`. Documented deviation:
// the port has no package (`@vscode/diff`) backend, so `advanced-external` /
// `advanced-wasm` resolve to the default computer; the `error`/`invalid`
// fallback logic below is ported verbatim and stays reachable through the
// `resolve` seam (a host or test can inject a package-backed computer that
// throws or returns an invalid diff).
import 'document_diff_provider.dart' show DiffFallbackReason;
import 'editor/diff_editor_options.dart' show DiffAlgorithm;
import 'lines_diff_computer.dart';
import 'lines_diff_computers.dart';
import 'verify_lines_diff.dart' show LinesDiffValidity, verifyLinesDiff;

/// The result of a lines-diff computation plus the verification / fallback
/// bookkeeping of `ILinesDiffWithFallback`.
class ILinesDiffWithFallback {
  const ILinesDiffWithFallback({
    required this.result,
    this.validity,
    this.fallback,
  });

  final LinesDiff result;
  final LinesDiffValidity? validity;
  final DiffFallbackReason? fallback;

  @override
  String toString() =>
      'ILinesDiffWithFallback(validity: $validity, fallback: $fallback, '
      'changes: ${result.changes.length})';
}

/// Computes a lines diff synchronously (`computeDiff` in `editorWebWorker.ts`
/// gets the same shape): `verify` is the sampled verification flag from
/// `WorkerBasedDocumentDiffProvider._shouldVerify`.
typedef LinesDiffWithFallbackComputer =
    ILinesDiffWithFallback Function(
      List<String> originalLines,
      List<String> modifiedLines,
      ILinesDiffComputerOptions options,
      bool verify,
    );

/// Resolves the requested diff algorithm with the package fallback logic.
///
/// 1:1: `resolveLinesDiffComputerWithFallback`. [resolve] defaults to
/// `LinesDiffComputers.resolve`; a throwing resolve for a package algorithm
/// falls back to the built-in computer (`fallback: 'error'`), and a sampled
/// invalid package diff is replaced by the built-in one (`fallback: 'invalid'`).
/// The built-in algorithms themselves are used as is.
Future<LinesDiffWithFallbackComputer> resolveLinesDiffComputerWithFallback(
  DiffAlgorithm algorithm, {
  ILinesDiffComputer Function(DiffAlgorithm algorithm)? resolve,
}) async {
  final bool isPackage = _isPackageAlgorithm(algorithm);
  final ILinesDiffComputer Function(DiffAlgorithm) resolver =
      resolve ?? LinesDiffComputers.resolve;
  ILinesDiffComputer? computer;
  try {
    computer = resolver(algorithm);
  } catch (_) {
    // Upstream calls `onUnexpectedError(e)` (its telemetry / log channel);
    // the port has no error-reporting service in the diff layer, so the error
    // is only visible through the `fallback: 'error'` result.
    if (!isPackage) rethrow;
  }

  return (
    List<String> originalLines,
    List<String> modifiedLines,
    ILinesDiffComputerOptions options,
    bool verify,
  ) {
    LinesDiffValidity? verifyDiff(LinesDiff diff) => verify
        ? verifyLinesDiff(
            diff,
            originalLines,
            modifiedLines,
            options.ignoreTrimWhitespace,
          )
        : null;

    ILinesDiffWithFallback computeBuiltin(DiffFallbackReason fallback) {
      final LinesDiff result = LinesDiffComputers.getDefault().computeDiff(
        originalLines,
        modifiedLines,
        options,
      );
      return ILinesDiffWithFallback(
        result: result,
        validity: verifyDiff(result),
        fallback: fallback,
      );
    }

    // `computer` is captured by the closure below, which disables flow
    // promotion on it; the `final` local keeps the null check effective.
    final ILinesDiffComputer? resolved = computer;
    if (resolved == null) {
      return computeBuiltin(DiffFallbackReason.error);
    }
    LinesDiff result;
    try {
      result = resolved.computeDiff(originalLines, modifiedLines, options);
    } catch (_) {
      if (!isPackage) rethrow;
      return computeBuiltin(DiffFallbackReason.error);
    }

    final LinesDiffValidity? validity = verifyDiff(result);
    if (isPackage && validity == LinesDiffValidity.invalid) {
      return computeBuiltin(DiffFallbackReason.invalid);
    }
    return ILinesDiffWithFallback(
      result: result,
      validity: validity,
      fallback: null,
    );
  };
}

/// Upstream `isPackage` in `linesDiffWithFallback.ts`: the two names that select
/// the `@vscode/diff` package computer.
bool _isPackageAlgorithm(DiffAlgorithm algorithm) =>
    algorithm == DiffAlgorithm.advancedExternal ||
    algorithm == DiffAlgorithm.advancedWasm;
