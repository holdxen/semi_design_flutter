// Shared async helpers for LSP tests.

import 'dart:async';

import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';

/// Lets queued stream events, microtasks and zero-delay timers run.
Future<void> pumpLsp([int turns = 10]) async {
  for (int i = 0; i < turns; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Polls [condition] until it is true or [timeout] expires.
Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 3),
  String? description,
}) async {
  final Stopwatch stopwatch = Stopwatch()..start();
  while (!condition()) {
    if (stopwatch.elapsed > timeout) {
      throw StateError(
        'Timed out after ${timeout.inMilliseconds}ms waiting for '
        '${description ?? 'condition'}',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

/// Waits for the first state in [states] (helper for stream assertions).
Future<LspClientState> nextState(
  Stream<LspClientState> states,
  LspClientState target, {
  Duration timeout = const Duration(seconds: 3),
}) {
  return states.firstWhere((LspClientState s) => s == target).timeout(timeout);
}

/// Records every state transition of a client.
class StateRecorder {
  StateRecorder(Stream<LspClientState> states) {
    _subscription = states.listen(recorded.add);
  }

  final List<LspClientState> recorded = <LspClientState>[];
  StreamSubscription<LspClientState>? _subscription;

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}

/// Applies LSP `contentChanges` (full or incremental) to a text snapshot.
///
/// Mirrors a spec-compliant server: changes are applied sequentially; each
/// range refers to the state left by the previous change. Lines are separated
/// by `\n` or `\r\n`; positions count UTF-16 code units.
String applyLspContentChanges(
  String text,
  List<Map<String, Object?>> contentChanges,
) {
  String current = text;
  for (final Map<String, Object?> change in contentChanges) {
    final String newText = change['text'] as String? ?? '';
    final Object? rawRange = change['range'];
    if (rawRange == null) {
      current = newText;
      continue;
    }
    final Map<String, Object?> range = Map<String, Object?>.from(
      rawRange as Map,
    );
    final Map<String, Object?> start = Map<String, Object?>.from(
      range['start'] as Map,
    );
    final Map<String, Object?> end = Map<String, Object?>.from(
      range['end'] as Map,
    );
    final int startOffset = _offsetAt(
      current,
      (start['line'] as num).toInt(),
      (start['character'] as num).toInt(),
    );
    final int endOffset = _offsetAt(
      current,
      (end['line'] as num).toInt(),
      (end['character'] as num).toInt(),
    );
    current =
        current.substring(0, startOffset) +
        newText +
        current.substring(endOffset);
  }
  return current;
}

int _offsetAt(String text, int line, int character) {
  int offset = 0;
  int currentLine = 0;
  while (currentLine < line) {
    final int newline = text.indexOf('\n', offset);
    if (newline < 0) {
      offset = text.length;
      break;
    }
    offset = newline + 1;
    currentLine++;
  }
  return (offset + character).clamp(0, text.length);
}
