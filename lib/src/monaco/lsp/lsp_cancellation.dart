// Cancellation primitive for in-flight LSP requests.
//
// Unlike `language/language_features.dart`'s poll-only [CancellationToken]
// (which has no listener hook), this token can notify waiters the moment it is
// cancelled, which is what lets a cancelled request emit `$/cancelRequest`
// immediately instead of waiting for a poll. Adapters in the language layer
// can bridge the two by polling `CancellationToken.isCancelled` and calling
// [LspCancellationToken.cancel].

import 'dart:async';

/// A one-shot cancellation signal that can be awaited.
class LspCancellationToken {
  LspCancellationToken();

  final Completer<void> _cancelled = Completer<void>();

  /// Whether [cancel] has been called.
  bool get isCancelled => _cancelled.isCompleted;

  /// Completes when the token is cancelled. Never completes otherwise.
  Future<void> get whenCancelled => _cancelled.future;

  /// Requests cancellation. Subsequent calls are no-ops.
  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }
}

/// Convenience owner for an [LspCancellationToken], mirroring the
/// `CancellationTokenSource` pattern used elsewhere in the repo.
class LspCancellationTokenSource {
  final LspCancellationToken token = LspCancellationToken();

  bool get isCancelled => token.isCancelled;

  void cancel() => token.cancel();

  void dispose() => cancel();
}
