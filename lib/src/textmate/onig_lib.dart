// Port of vscode-textmate `src/onigLib.ts` @faa1ee7b (v9.4.0).
//
// This is the seam the whole port hangs on. The TS library never touches a regex
// engine directly: it compiles pattern *sources* and hands them to an `IOnigLib`
// supplied by the host. That is why this file is a pure interface with no
// implementation and no imports beyond its own types.
//
// Keeping it dependency-free matters: the Dart port ships the same interface, and
// the actual engine arrives as an adapter (see `oniguruma_dart_onig_lib.dart`).
// A caller can swap the engine without touching a line of tokenizer code.

/// 1:1: `IOnigLib` — the host's regex engine.
abstract class IOnigLib {
  /// Compiles a set of pattern sources into one scanner that reports which
  /// pattern matched at a position.
  OnigScanner createOnigScanner(List<String> sources);

  /// Wraps an input line. Oniguruma keeps UTF-8 bytes, so implementations may
  /// pre-encode here and reuse the encoding across scans.
  OnigString createOnigString(String str);
}

/// 1:1: `IOnigCaptureIndex`. Index 0 of a match is the whole match.
class IOnigCaptureIndex {
  const IOnigCaptureIndex(this.start, this.end);

  final int start;
  final int end;

  /// 1:1: `length` — `end - start`. An unmatched group reports `start == end == -1`,
  /// so the length is 0.
  int get length => end - start;

  @override
  String toString() => '[$start,$end)';
}

/// 1:1: `IOnigMatch`.
class IOnigMatch {
  const IOnigMatch(this.index, this.captureIndices);

  /// Index into the scanner's pattern list.
  final int index;

  final List<IOnigCaptureIndex> captureIndices;

  @override
  String toString() => 'IOnigMatch($index, $captureIndices)';
}

/// 1:1: `FindOption` — a const enum in TS, so it lives in a namespace-like class.
///
/// These are `OrMask<FindOption>` values: combine with `|`.
class FindOption {
  const FindOption._();

  static const int none = 0;

  /// `ONIG_OPTION_NOT_BEGIN_STRING`: the position is not the beginning of the
  /// string, so `\A` must fail.
  static const int notBeginString = 1;

  /// `ONIG_OPTION_NOT_END_STRING`: the end is not the end of the string, so
  /// `\z` / `\Z` must fail.
  static const int notEndString = 2;

  /// `ONIG_OPTION_NOT_BEGIN_POSITION`: the position is not the start of the
  /// search, so `\G` must fail.
  static const int notBeginPosition = 4;

  /// For debugging.
  static const int debugCall = 8;
}

/// 1:1: `OnigScanner`.
abstract class OnigScanner {
  /// The left-most match at or after `startPosition`, or null.
  ///
  /// `options` is an `OrMask<FindOption>`. [DebugFlags.useOnigurumaFindOptions]
  /// decides whether the library passes it through.
  IOnigMatch? findNextMatchSync(
    Object string,
    int startPosition,
    int options,
  );

  void dispose() {}
}

/// 1:1: `OnigString`.
abstract class OnigString {
  /// The wrapped text.
  String get content;

  void dispose() {}
}

/// 1:1: `disposeOnigString` — calls `dispose` when the string provides one.
///
/// In Dart every [OnigString] declares `dispose`, so the guard the TS code needs
/// for optional methods is not required; the function is kept because callers are
/// written against it.
void disposeOnigString(OnigString str) {
  str.dispose();
}
