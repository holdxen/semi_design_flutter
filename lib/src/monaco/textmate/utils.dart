// Port of vscode-textmate `src/utils.ts` @faa1ee7b (v9.4.0).
//
// Small helpers shared by the parser and the tokenizer. Several of them look
// trivial but have exact-behaviour requirements the golden test locks down:
// `basename` uses a bitwise `~` trick that treats a missing slash as index -1, and
// `escapeRegExpCharacters` must escape exactly the same character set as the TS
// version or grammar patterns would compile differently.

import 'onig_lib.dart';

/// 1:1: `clone` — deep copy of lists and maps.
///
/// The TS version walks `for (let key in obj)`, which also copies inherited
/// enumerable properties. Dart maps have no prototype chain, so that difference is
/// unobservable here.
T clone<T>(T something) => _doClone(something) as T;

Object? _doClone(Object? something) {
  if (something is List) return _cloneArray(something);
  if (something is Map) return _cloneObj(something);
  return something;
}

List<Object?> _cloneArray(List<Object?> arr) {
  final List<Object?> r = <Object?>[];
  for (int i = 0; i < arr.length; i++) {
    r.add(_doClone(arr[i]));
  }
  return r;
}

Map<Object?, Object?> _cloneObj(Map<Object?, Object?> obj) {
  final Map<Object?, Object?> r = <Object?, Object?>{};
  for (final MapEntry<Object?, Object?> e in obj.entries) {
    r[e.key] = _doClone(e.value);
  }
  return r;
}

/// 1:1: `mergeObjects` — shallow merge, later sources win.
///
/// Mutates and returns [target], like the TS version.
Map<String, Object?> mergeObjects(
  Map<String, Object?> target,
  List<Map<String, Object?>> sources,
) {
  for (final Map<String, Object?> source in sources) {
    for (final MapEntry<String, Object?> e in source.entries) {
      target[e.key] = e.value;
    }
  }
  return target;
}

/// 1:1: `basename` — the last path segment.
///
/// The TS implementation uses `~` so that "no slash" (-1) becomes 0, letting a
/// single comparison cover both the prefix and the missing case. Reproduced
/// literally because the trailing-slash recursion is load-bearing:
/// `basename('a/b/')` is `basename('a/b')` is `'b'`.
String basename(String path) {
  // Dart's `~` is two's complement like JavaScript's: `~(-1) == 0`, `~0 == -1`.
  // The bit trick therefore reads the same as the TS source.
  int idx = ~path.lastIndexOf('/');
  if (idx == 0) idx = ~path.lastIndexOf('\\');
  if (idx == 0) {
    return path;
  } else if (~idx == path.length - 1) {
    return basename(path.substring(0, path.length - 1));
  } else {
    return path.substring(~idx + 1);
  }
}

/// 1:1: the module-level `CAPTURING_REGEX_SOURCE` pattern.
///
/// `\$(\d+)` or `${(\d+):/(downcase|upcase)}`.
final RegExp _capturingRegexSource =
    RegExp(r'\$(\d+)|\$\{(\d+):\/(downcase|upcase)\}');

/// 1:1: `RegexSource`.
class RegexSource {
  const RegexSource._();

  /// Whether [regexSource] contains a `$1` / `${1:/downcase}` capture reference.
  static bool hasCaptures(String? regexSource) {
    if (regexSource == null) return false;
    return _capturingRegexSource.hasMatch(regexSource);
  }

  /// Replaces capture references with the text they captured.
  ///
  /// Leading dots are stripped from the substituted value, because the result is
  /// spliced into a scope name where a leading dot would be invalid.
  static String replaceCaptures(
    String regexSource,
    String captureSource,
    List<IOnigCaptureIndex> captureIndices,
  ) {
    return regexSource.replaceAllMapped(_capturingRegexSource, (Match match) {
      final String? index = match.group(1);
      final String? commandIndex = match.group(2);
      final String? command = match.group(3);
      final int captureIndex = int.parse(index ?? commandIndex!);
      if (captureIndex >= captureIndices.length) return match.group(0)!;
      final IOnigCaptureIndex capture = captureIndices[captureIndex];
      // An unmatched group reports -1; TS would substring(-1, -1) → ''.
      if (capture.start < 0) return match.group(0)!;
      String result = captureSource.substring(capture.start, capture.end);
      while (result.isNotEmpty && result.codeUnitAt(0) == 0x2E /* . */) {
        result = result.substring(1);
      }
      switch (command) {
        case 'downcase':
          return result.toLowerCase();
        case 'upcase':
          return result.toUpperCase();
        default:
          return result;
      }
    });
  }
}

/// 1:1: `strcmp` — three-way string compare.
int strcmp(String a, String b) {
  if (a.compareTo(b) < 0) return -1;
  if (a.compareTo(b) > 0) return 1;
  return 0;
}

/// 1:1: `strArrCmp` — lexicographic compare, null sorts first.
int strArrCmp(List<String>? a, List<String>? b) {
  if (a == null && b == null) return 0;
  if (a == null) return -1;
  if (b == null) return 1;
  final int len1 = a.length;
  final int len2 = b.length;
  if (len1 == len2) {
    for (int i = 0; i < len1; i++) {
      final int res = strcmp(a[i], b[i]);
      if (res != 0) return res;
    }
    return 0;
  }
  return len1 - len2;
}

/// 1:1: the four `isValidHexColor` patterns.
final RegExp _hex6 = RegExp(r'^#[0-9a-f]{6}$', caseSensitive: false);
final RegExp _hex8 = RegExp(r'^#[0-9a-f]{8}$', caseSensitive: false);
final RegExp _hex3 = RegExp(r'^#[0-9a-f]{3}$', caseSensitive: false);
final RegExp _hex4 = RegExp(r'^#[0-9a-f]{4}$', caseSensitive: false);

/// 1:1: `isValidHexColor` — `#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa`.
bool isValidHexColor(String hex) =>
    _hex6.hasMatch(hex) ||
    _hex8.hasMatch(hex) ||
    _hex3.hasMatch(hex) ||
    _hex4.hasMatch(hex);

/// 1:1: the `escapeRegExpCharacters` pattern.
///
/// The escaped set is ``\ | ( [ { } ] ) . ? * + ^ $`` — note it does *not*
/// include `-`, `/`, `{`'s partner rules or anything else. Keeping the set
/// identical matters because these strings become Oniguruma patterns.
final RegExp _regExpCharacters = RegExp(r'[\\|(\[{}\]).?*+^$]');

/// 1:1: `escapeRegExpCharacters`.
String escapeRegExpCharacters(String value) =>
    value.replaceAllMapped(_regExpCharacters, (Match m) => '\\${m.group(0)}');

/// 1:1: `CachedFn` — memoise a pure function of one key.
class CachedFn<TKey, TValue> {
  CachedFn(this._fn);

  final TValue Function(TKey key) _fn;
  final Map<TKey, TValue> cache = <TKey, TValue>{};

  TValue get(TKey key) {
    final TValue? existing = cache[key];
    if (existing != null) return existing;
    final TValue value = _fn(key);
    cache[key] = value;
    return value;
  }
}

/// 1:1: `performanceNow`.
///
/// `Stopwatch` is the Dart equivalent of `performance.now()`: monotonic, unlike
/// `DateTime.now()`.
final Stopwatch _performanceStopwatch = Stopwatch()..start();

/// Milliseconds since the clock started, monotonic.
double performanceNow() => _performanceStopwatch.elapsedMicroseconds / 1000.0;

/// 1:1: the `makeContainsRtl` pattern.
///
/// A long alternation over RTL code-point ranges. Dart's `RegExp` handles the
/// surrogate-pair alternatives the same way JavaScript does because both operate
/// on UTF-16 code units.
final RegExp _containsRtlPattern = RegExp(
  r'(?:[\u05BE\u05C0\u05C3\u05C6\u05D0-\u05F4\u0608\u060B\u060D\u061B-\u064A'
  r'\u066D-\u066F\u0671-\u06D5\u06E5\u06E6\u06EE\u06EF\u06FA-\u0710'
  r'\u0712-\u072F\u074D-\u07A5\u07B1-\u07EA\u07F4\u07F5\u07FA\u07FE-\u0815'
  r'\u081A\u0824\u0828\u0830-\u0858\u085E-\u088E\u08A0-\u08C9\u200F\uFB1D'
  r'\uFB1F-\uFB28\uFB2A-\uFD3D\uFD50-\uFDC7\uFDF0-\uFDFC\uFE70-\uFEFC]'
  r'|\uD802[\uDC00-\uDD1B\uDD20-\uDE00\uDE10-\uDE35\uDE40-\uDEE4\uDEEB-\uDF35'
  r'\uDF40-\uDFFF]'
  r'|\uD803[\uDC00-\uDD23\uDE80-\uDEA9\uDEAD-\uDF45\uDF51-\uDF81\uDF86-\uDFF6]'
  r'|\uD83A[\uDC00-\uDCCF\uDD00-\uDD43\uDD4B-\uDFFF]'
  r'|\uD83B[\uDC00-\uDEBB])',
);

/// 1:1: `containsRTL` — true when [str] has a right-to-left character.
bool containsRTL(String str) => _containsRtlPattern.hasMatch(str);
