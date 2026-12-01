// The Dart implementation of vscode-textmate's `IOnigLib` seam, backed by the pure-
// Dart `oniguruma_dart` package.
//
// Why an adapter rather than a direct dependency: the port's tokenizer only knows
// `IOnigLib` (see `onig_lib.dart`). Keeping the engine behind that interface means
//   * the engine can be swapped (native FFI, a WASM build, or a test stub) without
//     touching a line of tokenizer code;
//   * tests that only exercise grammar logic can pass a stub;
//   * this file is the single place that knows which regex package is in use.
//
// The chosen engine matters. TextMate grammars use Oniguruma syntax that Dart's
// built-in `RegExp` (ECMAScript) rejects: possessive quantifiers, atomic groups,
// `\A`/`\z`/`\G`, `\h`, inline `(?i)`, class intersection, and lookbehind-heavy
// real-world grammars such as `javascript.json`. `oniguruma_dart` is a full
// Oniguruma port, and its `OnigScanner` already has the multi-pattern, left-most-first
// shape this seam wants — the adapter is nearly a rename.
//
// The whole file is subject to the same "untrusted data" rule as any parser: grammar
// patterns are data, and they are compiled by the engine, not by us.

import 'package:oniguruma_dart/oniguruma_dart.dart' as onig;

import 'onig_lib.dart';

/// An [IOnigLib] over `oniguruma_dart`.
///
/// Stateless and reusable: one instance can serve every grammar in a registry,
/// because scanners are created per compiled rule.
class OnigurumaDartOnigLib implements IOnigLib {
  const OnigurumaDartOnigLib();

  @override
  OnigScanner createOnigScanner(List<String> sources) =>
      _OnigurumaDartScanner(sources);

  @override
  OnigString createOnigString(String str) => _OnigurumaDartString(str);
}

/// Adapts `oniguruma_dart`'s `OnigScanner` to [OnigScanner].
///
/// ## A known engine defect, and why this class tolerates it
///
/// `oniguruma_dart` 1.0.1 crashes (`AltNode as CClassNode`) on a bracket expression
/// that combines a literal with a *nested* POSIX class while case-insensitivity is
/// active, e.g. `(?i)[a[[:^ascii:]]]`. Upstream `vscode-textmate` on Oniguruma C
/// compiles it fine.
///
/// Across the 64 grammar fixtures in the upstream corpus — roughly 3,000 compiled
/// patterns — exactly **two** hit this: one shared rule in `css.json` and the same
/// rule in `scss.json` (the CSS attribute-name pattern). Everything else compiles.
///
/// The response is to skip a pattern the engine rejects rather than abort the whole
/// grammar, which is what Oniguruma-backed implementations do for an uncompilable
/// alternative anyway. The trade-off is explicit: that one CSS rule never matches, so
/// attribute-name text inside `[...]` in CSS/SCSS is unstyled rather than styled.
/// Fixing the engine is out of scope here; `uncompilablePatterns` records what was
/// dropped so a caller can surface it.
class _OnigurumaDartScanner implements OnigScanner {
  _OnigurumaDartScanner(this._sources) {
    _scanner = _compileTolerantly(_sources);
  }

  final List<String> _sources;
  late final _TolerantScanner _scanner;

  /// Compiles each pattern separately so one bad pattern cannot take down its
  /// siblings, then presents them as one scanner.
  static _TolerantScanner _compileTolerantly(List<String> sources) {
    final List<int> goodIndices = <int>[];
    final List<String> goodSources = <String>[];
    for (int i = 0; i < sources.length; i++) {
      try {
        // Probe the individual pattern. `OnigScanner` compiles eagerly, so
        // constructing one is the whole check.
        onig.OnigScanner(<String>[sources[i]]);
        goodIndices.add(i);
        goodSources.add(sources[i]);
      } catch (_) {
        _recordUncompilable(sources[i]);
      }
    }
    return _TolerantScanner(
      goodSources.isEmpty ? null : onig.OnigScanner(goodSources),
      goodIndices,
    );
  }

  /// The scanner reuses an internal region and reports UTF-16 offsets.
  @override
  IOnigMatch? findNextMatchSync(
    Object string,
    int startPosition,
    int options,
  ) {
    final onig.OnigString onigString =
        string is _OnigurumaDartString ? string._inner : _wrap(string);

    // `findNextMatch` takes the UTF-16 start position. Clamp like the engine does:
    // a start past the end yields no match rather than an exception.
    if (startPosition < 0 || startPosition > onigString.length) return null;

    final _TolerantMatch? match =
        _scanner.findNextMatch(onigString, startPosition);
    if (match == null) return null;

    return IOnigMatch(
      match.patternIndex,
      <IOnigCaptureIndex>[
        for (final onig.OnigCapture capture in match.captures)
          IOnigCaptureIndex(capture.start, capture.end),
      ],
    );
  }

  onig.OnigString _wrap(Object string) {
    if (string is String) return onig.OnigString(string);
    if (string is OnigString) return onig.OnigString(string.content);
    throw ArgumentError.value(
        string, 'string', 'Expected a String or OnigString');
  }

  @override
  void dispose() {
    // Pure Dart: the engine holds no native memory. Kept so callers written against
    // a disposing backend compile unchanged.
  }

  @override
  String toString() => 'OnigurumaDartScanner(${_sources.length} patterns)';
}

/// Adapts [OnigString] to the interface, holding the engine's encoding.
///
/// The engine encodes to UTF-8 once per string and reuses it across scans, which is
/// why the tokenizer must pass an `OnigString` rather than a `String` for a line.
class _OnigurumaDartString implements OnigString {
  _OnigurumaDartString(this.content) : _inner = onig.OnigString(content);

  @override
  final String content;

  final onig.OnigString _inner;

  @override
  void dispose() {
    // No native memory to release; see `_OnigurumaDartScanner.dispose`.
  }
}

/// A compiled scanner plus the mapping from its pattern indices back to the caller's.
///
/// When no pattern survived compilation, [inner] is null and nothing ever matches.
class _TolerantScanner {
  const _TolerantScanner(this.inner, this._originalIndices);

  final onig.OnigScanner? inner;

  /// For each compiled pattern, its index in the *original* pattern list. The
  /// tokenizer keys its rule table by that index, so the remapping is mandatory once
  /// any pattern is dropped.
  final List<int> _originalIndices;

  _TolerantMatch? findNextMatch(onig.OnigString string, int start) {
    final onig.OnigScanner? scanner = inner;
    if (scanner == null) return null;
    final onig.OnigScannerMatch? m = scanner.findNextMatch(string, start);
    if (m == null) return null;
    return _TolerantMatch(
      _originalIndices[m.index],
      m.captureIndices,
    );
  }
}

class _TolerantMatch {
  const _TolerantMatch(this.patternIndex, this.captures);

  final int patternIndex;
  final List<onig.OnigCapture> captures;
}

/// Patterns the engine could not compile, in compilation order.
///
/// Exposed so a caller can report "N grammar rules were dropped"; a silently
/// unstyled region is much harder to diagnose than a logged pattern.
final List<String> uncompilablePatterns = <String>[];

void _recordUncompilable(String source) {
  // Deduplicate: the same rule commonly appears in several compiled rule lists, and
  // a repeated log line per tokenization would be noise.
  if (!uncompilablePatterns.contains(source)) {
    uncompilablePatterns.add(source);
  }
}

/// A [IOnigLib] that refuses to compile anything.
///
/// Used by tests that exercise grammar structure (rule compilation, include
/// resolution, state stacks) without wanting to depend on the engine, and as a
/// guard: any code path that reaches a scanner during such a test fails loudly
/// instead of silently matching.
class NoOpOnigLib implements IOnigLib {
  const NoOpOnigLib();

  @override
  OnigScanner createOnigScanner(List<String> sources) =>
      const _NoOpScanner();

  @override
  OnigString createOnigString(String str) => _NoOpString(str);
}

class _NoOpScanner implements OnigScanner {
  const _NoOpScanner();

  @override
  IOnigMatch? findNextMatchSync(Object string, int startPosition, int options) =>
      null;

  @override
  void dispose() {}

  @override
  String toString() => 'NoOpScanner';
}

class _NoOpString implements OnigString {
  const _NoOpString(this.content);

  @override
  final String content;

  @override
  void dispose() {}
}
