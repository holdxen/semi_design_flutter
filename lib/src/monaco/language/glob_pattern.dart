import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

/// Pure-Dart port of VS Code's `glob.match` for `LanguageFilter.pattern`
/// (`src/vs/base/common/glob.ts`, `src/vs/editor/common/languageSelector.ts`).
///
/// Reference: VS Code `bfbf12b35b9`:
/// * `glob.ts:15-30` — `IRelativePattern` (`base` + `pattern`);
/// * `glob.ts:44-64` — `GLOBSTAR`, `GLOB_SPLIT`, `PATH_REGEX`, `NO_PATH_REGEX`,
///   `starsToRegExp`;
/// * `glob.ts:66-110` — `splitGlobAware`;
/// * `glob.ts:112-257` — `parseRegExp` (segment-based regex compiler);
/// * `glob.ts:260-265, 337-536` — `parsePattern` trivia shortcuts (T1–T5),
///   `trivia1`/`trivia2`/`trivia3`/`trivia4and5`, `toRegExp`, `wrapRelativePattern`;
/// * `glob.ts:547-555, 569-594` — `match` / `parse` (`match` never passes a
///   `basename` to the parsed matcher, `glob.ts:554`);
/// * `extpath.ts:227-276` — `isEqualOrParent` (relative-pattern base check);
/// * `path.ts:98-170, 346-450, 1189-1213` — `posix.normalize` / `win32.normalize`
///   and `normalizeString` (used by `languageSelector.ts:118` to normalize
///   `IRelativePattern.base` before matching against `fsPath`);
/// * `uri.ts:636-661` — `uriToFsPath` (`URI.fsPath`) for a [Uri] relative base.
///
/// Not ported (not used by `languageSelector.ts`):
/// * `IExpression` (`{ [pattern]: boolean | SiblingClause }`) patterns and
///   `when` sibling clauses;
/// * `trimForExclusions` (`glob.ts:424-426` — exclusion-tree traversal only;
///   `score` calls `match` without options, `languageSelector.ts:121`);
/// * `getBasenameTerms` / `getPathTerms` metadata and `basename` overrides.
/// * Backslash escaping of glob metacharacters: upstream `glob.ts` has no
///   backslash-escape syntax (`\` is a path separator in `[/\\]`, and pattern
///   text is matched via `escapeRegExpCharacters`, `glob.ts:13, 90`).

/// Upstream `IRelativePattern` (`src/vs/base/common/glob.ts:15-30`).
///
/// [base] is the directory base path (`String`, or a Dart [Uri] whose fs path
/// is used — upstream `vscode.RelativePattern` converts a URI `base` to
/// `baseUri.fsPath` in its setter, `extHostTypes.ts:1904-1911, 1926-1927`).
/// [pattern] is the glob matched against the path relative to [base]
/// (e.g. `*.ts` or `src/**/*.js`).
class RelativePattern {
  const RelativePattern({required this.base, required this.pattern})
    : assert(
        base is String || base is Uri,
        'RelativePattern.base must be a String path or a Uri',
      );

  /// Base directory path: a `String` or a `Uri` (`file:` URI fs path).
  final Object base;

  /// Glob pattern matched relative to [base].
  final String pattern;

  /// The string form of [base]: the [Uri] fs path (via [uriToFsPath], matching
  /// `RelativePattern.baseUri` setter) or the [String] itself.
  String get basePath =>
      base is Uri ? uriToFsPath(base as Uri) : base as String;

  /// Returns a copy whose [basePath] is normalized like `normalize(pattern.base)`
  /// in `languageSelector.ts:118` (`path.normalize` of `path.js`, platform-aware:
  /// `posix.normalize` except on Windows `win32.normalize`).
  RelativePattern normalizedBase({String? separator}) {
    final String sep =
        separator ??
        (defaultTargetPlatform == TargetPlatform.windows ? r'\' : '/');
    return RelativePattern(
      base: normalizePath(basePath, separator: sep),
      pattern: pattern,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RelativePattern &&
      other.basePath == basePath &&
      other.pattern == pattern;

  @override
  int get hashCode => Object.hash(basePath, pattern);

  @override
  String toString() => 'RelativePattern(base: $basePath, pattern: $pattern)';
}

/// Upstream `URI.fsPath` / `uriToFsPath` (`base/common/uri.ts:636-661`) for
/// Dart's [Uri] (identical to `LanguageSelector`'s fs path derivation):
/// `file` URIs with an authority become UNC paths (`//host/...`), `/c:/...`
/// loses its leading slash and lowercases the drive letter, and forward
/// slashes are kept (the port's `fsPath` convention).
String? uriToFsPathOrNull(Uri? uri) => uri == null ? null : uriToFsPath(uri);

/// Non-null counterpart of [uriToFsPathOrNull].
String uriToFsPath(Uri uri) {
  final String path = uri.path;
  final String authority = uri.host;
  if (uri.scheme == 'file' && authority.isNotEmpty && path.length > 1) {
    return '//$authority$path';
  }
  if (path.length >= 3 &&
      path.codeUnitAt(0) == 0x2F &&
      ((path.codeUnitAt(1) >= 0x41 && path.codeUnitAt(1) <= 0x5A) ||
          (path.codeUnitAt(1) >= 0x61 && path.codeUnitAt(1) <= 0x7A)) &&
      path.codeUnitAt(2) == 0x3A) {
    return path.substring(1, 2).toLowerCase() + path.substring(2);
  }
  return path;
}

/// Upstream `match(pattern, path, options)` (`glob.ts:547-555`) for a glob
/// [String] or an [IRelativePattern]-like [RelativePattern].
///
/// `languageSelector.ts:121` calls `match(normalizedPattern, fsPath)` with no
/// `options`:
/// * pattern `ignoreCase` defaults to `false` (`glob.ts:353`), so glob
///   characters (`*`, `?`, `[...]`, literals) match case-sensitively;
/// * for a [RelativePattern], `wrapRelativePattern` checks
///   `isEqualOrParent(path, base, options.ignoreCase ?? !isLinux)`
///   (`glob.ts:358, 399`) — so the `base` comparison is case-insensitive on
///   macOS/Windows and case-sensitive on Linux unless [ignoreCase] is given;
/// * [isLinux] and [separator] default from `defaultTargetPlatform` (web-safe,
///   `glob.ts:12`, `path.ts:1588`) and can be overridden in tests.
bool matchGlobPattern(
  Object? pattern,
  String path, {
  bool? ignoreCase,
  bool? isLinux,
  String? separator,
}) {
  // glob.ts:550: `if (!arg1 || typeof path !== 'string') return false;`
  // (an empty string pattern is falsy; an IRelativePattern object is truthy
  // even when its inner `pattern` string is empty).
  if (pattern == null) return false;
  if (pattern is String && pattern.isEmpty) return false;
  if (pattern is! String && pattern is! RelativePattern) return false;

  final bool linux = isLinux ?? defaultTargetPlatform == TargetPlatform.linux;
  final String sep =
      separator ??
      (defaultTargetPlatform == TargetPlatform.windows ? r'\' : '/');
  final _PatternEnv env = _PatternEnv(ignoreCase, linux, sep);

  // `parse` (`glob.ts:569-594`) -> `parsePattern` (`:337-391`, which wraps
  // `IRelativePattern` via `wrapRelativePattern` after cache lookup).
  final _ParsedPattern? parsed = _parsePattern(pattern, env);
  return parsed != null && parsed(path);
}

/// Upstream `ltrim(haystack, needle)` (`strings.ts:148-164`).
String _ltrim(String haystack, String needle) {
  if (haystack.isEmpty || needle.isEmpty) return haystack;
  if (needle.length == 1) {
    final int ch = needle.codeUnitAt(0);
    int offset = 0;
    while (offset < haystack.length && haystack.codeUnitAt(offset) == ch) {
      offset++;
    }
    return haystack.substring(offset);
  }
  int offset = 0;
  while (haystack.startsWith(needle, offset)) {
    offset += needle.length;
  }
  return haystack.substring(offset);
}

/// Upstream `splitGlobAware` (`glob.ts:66-110`): splits on [splitChar] except
/// inside `{...}` or `[...]`. A trailing empty segment after the last split is
/// not pushed (`if (curVal)` tail, `:105`), while consecutive separators push
/// empty interior segments (`segments.push(curVal)`, `:81`).
List<String> _splitGlobAware(String pattern, String splitChar) {
  if (pattern.isEmpty) return <String>[];
  final List<String> segments = <String>[];
  bool inBraces = false;
  bool inBrackets = false;
  String curVal = '';

  for (final int rune in pattern.runes) {
    final String char = String.fromCharCode(rune);
    if (char == splitChar) {
      if (!inBraces && !inBrackets) {
        segments.add(curVal);
        curVal = '';
        continue;
      }
    } else if (char == '{') {
      inBraces = true;
    } else if (char == '}') {
      inBraces = false;
    } else if (char == '[') {
      inBrackets = true;
    } else if (char == ']') {
      inBrackets = false;
    }
    curVal += char;
  }
  if (curVal.isNotEmpty) {
    segments.add(curVal);
  }
  return segments;
}

const String _globstar = '**';
const String _globSplit = '/';
const String _pathRegex = r'[/\\]';
const String _noPathRegex = r'[^/\\]';

/// Upstream `starsToRegExp` (`glob.ts:51-64`).
String _starsToRegExp(int starCount, [bool isLastPattern = false]) {
  switch (starCount) {
    case 0:
      return '';
    case 1:
      return '$_noPathRegex*?';
    default:
      final String extra = isLastPattern ? '|$_pathRegex$_noPathRegex+' : '';
      return '(?:$_pathRegex|$_noPathRegex+$_pathRegex$extra)*?';
  }
}

/// Upstream `escapeRegExpCharacters` (`strings.ts:89-91`):
/// `[\\\{\}\*\+\?\|\^\$\.\[\]\(\)]` → `\$&`.
final RegExp _regExpChars = RegExp(r'[\\\{\}\*\+\?\|\^\$\.\[\]\(\)]');

String _escapeRegExpCharacters(String value) =>
    value.replaceAllMapped(_regExpChars, (Match match) => '\\${match[0]}');

/// Upstream `parseRegExp` (`glob.ts:112-257`).
String _parseRegExp(String pattern) {
  if (pattern.isEmpty) return '';

  String regEx = '';
  final List<String> segments = _splitGlobAware(pattern, _globSplit);

  // Special case where we only have globstars (`segments.every` on a
  // non-empty list; empty segments from a bare `'/'` are `['']` and not
  // `'**'`, matching JS).
  if (segments.every((String segment) => segment == _globstar)) {
    regEx = '.*';
  } else {
    bool previousSegmentWasGlobStar = false;
    for (int index = 0; index < segments.length; index++) {
      final String segment = segments[index];
      if (segment == _globstar) {
        if (!previousSegmentWasGlobStar) {
          regEx += _starsToRegExp(2, index == segments.length - 1);
        }
      } else {
        bool inBraces = false;
        String braceVal = '';
        bool inBrackets = false;
        String bracketVal = '';

        for (final int rune in segment.runes) {
          final String char = String.fromCharCode(rune);

          // Support brace expansion
          if (char != '}' && inBraces) {
            braceVal += char;
            continue;
          }

          // Support brackets (`]` is literal only as the first character in
          // brackets, `:162`)
          if (inBrackets && (char != ']' || bracketVal.isEmpty)) {
            String res;
            if (char == '-') {
              res = char;
            } else if ((char == '^' || char == '!') && bracketVal.isEmpty) {
              res = '^';
            } else if (char == _globSplit) {
              // glob split matching is not allowed within character ranges
              res = '';
            } else {
              res = _escapeRegExpCharacters(char);
            }
            bracketVal += res;
            continue;
          }

          switch (char) {
            case '{':
              inBraces = true;
              continue;
            case '[':
              inBrackets = true;
              continue;
            case '}':
              final List<String> choices = _splitGlobAware(braceVal, ',');
              // Converts {foo,bar} => (?:foo|bar) (`:202-203`)
              regEx += '(?:${choices.map(_parseRegExp).join('|')})';
              inBraces = false;
              braceVal = '';
              break;
            case ']':
              regEx += '[$bracketVal]';
              inBrackets = false;
              bracketVal = '';
              break;
            case '?':
              regEx += _noPathRegex;
              continue;
            case '*':
              regEx += _starsToRegExp(1);
              continue;
            default:
              regEx += _escapeRegExpCharacters(char);
          }
        }

        // Tail: add the slash we split on when more segments follow and the
        // remaining pattern is not a trailing globstar (`:240-248`).
        if (index < segments.length - 1 &&
            (segments[index + 1] != _globstar || index + 2 < segments.length)) {
          regEx += _pathRegex;
        }
      }
      previousSegmentWasGlobStar = segment == _globstar;
    }
  }
  return regEx;
}

typedef _ParsedPattern = bool Function(String path);

class _PatternEnv {
  const _PatternEnv(this.ignoreCaseOption, this.isLinux, this.separator);

  final bool? ignoreCaseOption;
  final bool isLinux;
  final String separator;

  bool get ignoreCase => ignoreCaseOption ?? false;

  bool equals(String a, String b) =>
      ignoreCase ? a.toLowerCase() == b.toLowerCase() : a == b;

  bool endsWith(String str, String candidate) => ignoreCase
      ? str.toLowerCase().endsWith(candidate.toLowerCase())
      : str.endsWith(candidate);

  bool isEqualOrParent(String base, String parentCandidate) => _isEqualOrParent(
    base,
    parentCandidate,
    ignoreCase: ignoreCaseOption ?? !isLinux,
    separator: separator,
  );

  bool get usingPosixSep => separator == '/';

  String toNativeSep(String targetPath) =>
      usingPosixSep ? targetPath : targetPath.replaceAll('/', separator);
}

// Trivia regexes (`glob.ts:260-265`).
final RegExp _t1 = RegExp(r'^\*\*/\*\.[\w\.-]+$');
final RegExp _t2 = RegExp(r'^\*\*/([\w\.-]+)/?$');
final RegExp _t3 = RegExp(r'^{\*\*/\*?[\w\.-]+/?(,\*\*/\*?[\w\.-]+/?)*}$');
final RegExp _t4 = RegExp(r'^\*\*((/[\w\.-]+)+)/?$');
final RegExp _t5 = RegExp(r'^([\w\.-]+(/[\w\.-]+)*)/?$');

// Bounded cache mirroring upstream `CACHE` (`glob.ts:309`, LRU 10000 entries).
// Only the inner string pattern is cached (`glob.ts:362-388`); the relative
// wrapper is applied per call like upstream `wrapRelativePattern`.
final Map<String, _ParsedPattern?> _patternCache = <String, _ParsedPattern?>{};
const int _maxCacheEntries = 10000;

_ParsedPattern? _parsePattern(Object? arg1, _PatternEnv env) {
  if (arg1 == null) return null; // `!arg1` (`glob.ts:338`)
  String pattern;
  if (arg1 is RelativePattern) {
    pattern = arg1.pattern;
  } else if (arg1 is String) {
    pattern = arg1;
  } else {
    return null;
  }

  // Whitespace trimming (`glob.ts:351`)
  pattern = pattern.trim();

  _ParsedPattern? parsedInner;
  final String cacheKey = '${env.ignoreCase}|${env.separator}|$pattern';
  if (_patternCache.containsKey(cacheKey)) {
    parsedInner = _patternCache[cacheKey];
  } else {
    parsedInner = _parseUncached(pattern, env);
    if (_patternCache.length >= _maxCacheEntries) {
      _patternCache.remove(_patternCache.keys.first);
    }
    _patternCache[cacheKey] = parsedInner;
  }

  return _wrapRelativePattern(parsedInner, arg1, env);
}

/// Upstream `wrapRelativePattern` (`glob.ts:393-422`). `arg1.base` is used as
/// given (upstream `languageSelector.ts:118` already normalized `base` with
/// `normalize` before calling `match`; use [RelativePattern.normalizedBase]
/// for that step).
_ParsedPattern? _wrapRelativePattern(
  _ParsedPattern? parsed,
  Object arg1,
  _PatternEnv env,
) {
  if (arg1 is! RelativePattern) return parsed;
  if (parsed == null) return null;
  final String base = arg1.basePath;
  return (String path) {
    // `options.isEqualOrParent(path, arg2.base)` (`glob.ts:399`).
    if (!env.isEqualOrParent(path, base)) {
      return false;
    }
    // JS `path.substring(start)` clamps `start` to `path.length`; mirror that
    // to avoid a RangeError if `..` normalization changed lengths.
    final int start = base.length < path.length ? base.length : path.length;
    return parsed(_ltrim(path.substring(start), env.separator));
  };
}

_ParsedPattern? _parseUncached(String pattern, _PatternEnv env) {
  // Trivials (`glob.ts:369-380`, trimForExclusions is always false here).
  Match? match;
  if (_t1.hasMatch(pattern)) {
    return _trivia1(pattern.substring(4), env);
  } else if ((match = _t2.firstMatch(pattern)) != null) {
    return _trivia2(match!.group(1)!, env);
  } else if (_t3.hasMatch(pattern)) {
    return _trivia3(pattern, env);
  } else if ((match = _t4.firstMatch(pattern)) != null) {
    return _trivia4and5(match!.group(1)!.substring(1), true, env);
  } else if ((match = _t5.firstMatch(pattern)) != null) {
    return _trivia4and5(match!.group(1)!, false, env);
  }

  // Otherwise convert to RegExp (`toRegExp`, `glob.ts:525-536`).
  try {
    final RegExp regExp = RegExp(
      '^${_parseRegExp(pattern)}\$',
      caseSensitive: !env.ignoreCase,
    );
    return regExp.hasMatch;
  } catch (_) {
    return null; // upstream NULL on invalid RegExp (`:533-535`)
  }
}

/// Upstream `trivia1` (`glob.ts:429-433`): `**/*.txt` → `endsWith(path, '.txt')`.
_ParsedPattern _trivia1(String base, _PatternEnv env) =>
    (String path) => env.endsWith(path, base);

/// Upstream `trivia2` (`glob.ts:436-458`, `match` passes no `basename`).
_ParsedPattern _trivia2(String base, _PatternEnv env) {
  final String slashBase = '/$base';
  final String backslashBase = '\\$base';
  return (String path) =>
      env.equals(path, base) ||
      env.endsWith(path, slashBase) ||
      env.endsWith(path, backslashBase);
}

/// Upstream `trivia3` (`glob.ts:461-497`): `{**/*.txt,**/*.png}`.
_ParsedPattern? _trivia3(String pattern, _PatternEnv env) {
  final List<_ParsedPattern> parsedPatterns = pattern
      .substring(1, pattern.length - 1)
      .split(',')
      .map((String p) => _parsePattern(p, env))
      .whereType<_ParsedPattern>()
      .toList(growable: false);
  if (parsedPatterns.isEmpty) return null;
  if (parsedPatterns.length == 1) return parsedPatterns.first;
  return (String path) {
    for (final _ParsedPattern p in parsedPatterns) {
      if (p(path)) return true;
    }
    return false;
  };
}

/// Upstream `trivia4and5` (`glob.ts:500-523`).
_ParsedPattern _trivia4and5(
  String targetPath,
  bool matchPathEnds,
  _PatternEnv env,
) {
  final String nativePath = env.toNativeSep(targetPath);
  final String nativePathEnd = '${env.separator}$nativePath';
  final String targetPathEnd = '/$targetPath';

  if (matchPathEnds) {
    return (String path) =>
        env.equals(path, nativePath) ||
        env.endsWith(path, nativePathEnd) ||
        (!env.usingPosixSep &&
            (env.equals(path, targetPath) ||
                env.endsWith(path, targetPathEnd)));
  }
  return (String path) =>
      env.equals(path, nativePath) ||
      (!env.usingPosixSep && env.equals(path, targetPath));
}

/// Upstream `isEqualOrParent(base, parentCandidate, ignoreCase, ...)` from
/// `src/vs/base/common/extpath.ts:227-276`.
bool _isEqualOrParent(
  String base,
  String parentCandidate, {
  required bool ignoreCase,
  required String separator,
}) {
  if (base == parentCandidate) return true;
  if (base.isEmpty || parentCandidate.isEmpty) return false;

  String b = base;
  String p = parentCandidate;
  if (b.contains('..') || p.contains('..')) {
    b = normalizePath(b, separator: separator);
    p = normalizePath(p, separator: separator);
  }

  if (p.length > b.length) return false;

  if (ignoreCase) {
    final String bLower = b.toLowerCase();
    final String pLower = p.toLowerCase();
    if (!bLower.startsWith(pLower)) return false;
    if (p.length == b.length) return true;
    int sepOffset = p.length;
    if (p.codeUnitAt(p.length - 1) == separator.codeUnitAt(0)) {
      sepOffset--;
    }
    return b.codeUnitAt(sepOffset) == separator.codeUnitAt(0);
  }

  String prefix = p;
  if (prefix.codeUnitAt(prefix.length - 1) != separator.codeUnitAt(0)) {
    prefix += separator;
  }
  return b.startsWith(prefix);
}

bool _isWindowsDeviceRoot(int code) =>
    (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);

bool _isWinPathSeparator(int? code) => code == 0x2F || code == 0x5C;

bool _isPosixPathSeparator(int? code) => code == 0x2F;

/// Upstream `normalizeString` (`path.ts:98-170`).
String _normalizeString(
  String path,
  bool allowAboveRoot,
  String separator,
  bool Function(int?) isPathSeparator,
) {
  String res = '';
  int lastSegmentLength = 0;
  int lastSlash = -1;
  int dots = 0;
  int code = 0;
  for (int i = 0; i <= path.length; i++) {
    if (i < path.length) {
      code = path.codeUnitAt(i);
    } else if (isPathSeparator(code)) {
      break;
    } else {
      code = 0x2F; // CHAR_FORWARD_SLASH sentinel
    }

    if (isPathSeparator(code)) {
      if (lastSlash == i - 1 || dots == 1) {
        // NOOP
      } else if (dots == 2) {
        if (res.length < 2 ||
            lastSegmentLength != 2 ||
            res.codeUnitAt(res.length - 1) != 0x2E ||
            res.codeUnitAt(res.length - 2) != 0x2E) {
          if (res.length > 2) {
            final int lastSlashIndex = res.lastIndexOf(separator);
            if (lastSlashIndex == -1) {
              res = '';
              lastSegmentLength = 0;
            } else {
              res = res.substring(0, lastSlashIndex);
              lastSegmentLength = res.length - 1 - res.lastIndexOf(separator);
            }
            lastSlash = i;
            dots = 0;
            continue;
          } else if (res.isNotEmpty) {
            res = '';
            lastSegmentLength = 0;
            lastSlash = i;
            dots = 0;
            continue;
          }
        }
        if (allowAboveRoot) {
          res += res.isNotEmpty ? '$separator..' : '..';
          lastSegmentLength = 2;
        }
      } else {
        if (res.isNotEmpty) {
          res += '$separator${path.substring(lastSlash + 1, i)}';
        } else {
          res = path.substring(lastSlash + 1, i);
        }
        lastSegmentLength = i - lastSlash - 1;
      }
      lastSlash = i;
      dots = 0;
    } else if (code == 0x2E && dots != -1) {
      dots++;
    } else {
      dots = -1;
    }
  }
  return res;
}

/// Upstream `normalize(path)` (`path.ts:1577` → `posix.normalize` or
/// `win32.normalize` depending on [separator]).
String normalizePath(String path, {String separator = '/'}) =>
    separator == r'\' ? _win32Normalize(path) : _posixNormalize(path);

/// `posix.normalize` (`path.ts:1189-1213`).
String _posixNormalize(String path) {
  if (path.isEmpty) return '.';
  final bool isAbsolute = path.codeUnitAt(0) == 0x2F;
  final bool trailingSeparator = path.codeUnitAt(path.length - 1) == 0x2F;
  String normalized = _normalizeString(
    path,
    !isAbsolute,
    '/',
    _isPosixPathSeparator,
  );
  if (normalized.isEmpty) {
    if (isAbsolute) return '/';
    return trailingSeparator ? './' : '.';
  }
  if (trailingSeparator) normalized += '/';
  return isAbsolute ? '/$normalized' : normalized;
}

/// `win32.normalize` (`path.ts:346-450`).
String _win32Normalize(String path) {
  final int len = path.length;
  if (len == 0) return '.';
  int rootEnd = 0;
  String? device;
  bool isAbsolute = false;
  final int code = path.codeUnitAt(0);

  if (len == 1) {
    return _isWinPathSeparator(code) ? r'\' : path;
  }
  if (_isWinPathSeparator(code)) {
    isAbsolute = true;
    if (_isWinPathSeparator(path.codeUnitAt(1))) {
      int j = 2;
      int last = j;
      while (j < len && !_isWinPathSeparator(path.codeUnitAt(j))) {
        j++;
      }
      if (j < len && j != last) {
        final String firstPart = path.substring(last, j);
        last = j;
        while (j < len && _isWinPathSeparator(path.codeUnitAt(j))) {
          j++;
        }
        if (j < len && j != last) {
          last = j;
          while (j < len && !_isWinPathSeparator(path.codeUnitAt(j))) {
            j++;
          }
          if (j == len) {
            return '\\\\$firstPart\\${path.substring(last)}\\';
          }
          if (j != last) {
            device = '\\\\$firstPart\\${path.substring(last, j)}';
            rootEnd = j;
          }
        }
      }
    } else {
      rootEnd = 1;
    }
  } else if (_isWindowsDeviceRoot(code) && path.codeUnitAt(1) == 0x3A) {
    device = path.substring(0, 2);
    rootEnd = 2;
    if (len > 2 && _isWinPathSeparator(path.codeUnitAt(2))) {
      isAbsolute = true;
      rootEnd = 3;
    }
  }

  String tail = rootEnd < len
      ? _normalizeString(
          path.substring(rootEnd),
          !isAbsolute,
          r'\',
          _isWinPathSeparator,
        )
      : '';
  if (tail.isEmpty && !isAbsolute) tail = '.';
  if (tail.isNotEmpty && _isWinPathSeparator(path.codeUnitAt(len - 1))) {
    tail += r'\';
  }
  if (!isAbsolute && device == null && path.contains(':')) {
    if (tail.length >= 2 &&
        _isWindowsDeviceRoot(tail.codeUnitAt(0)) &&
        tail.codeUnitAt(1) == 0x3A) {
      return '.\\$tail';
    }
    int index = path.indexOf(':');
    do {
      if (index == len - 1 || _isWinPathSeparator(path.codeUnitAt(index + 1))) {
        return '.\\$tail';
      }
    } while ((index = path.indexOf(':', index + 1)) != -1);
  }
  if (device == null) {
    return isAbsolute ? '\\$tail' : tail;
  }
  return isAbsolute ? '$device\\$tail' : '$device$tail';
}
