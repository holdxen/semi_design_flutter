// Snippet parsing for `editor.action.insertSnippet` and snippet completions.
//
// Dart port of VS Code `src/vs/editor/contrib/snippet/browser/snippetParser.ts`
// (checkout `bfbf12b35b9`, version 1.148.0). Everything upstream parses is
// parsed here: tab stops, placeholders (nested, with defaults and with the
// upstream bad-input fallbacks), choices, mirrors, `$VAR` / `${VAR:default}`
// variables, variable and placeholder transforms (`/regex/format/options`)
// including format strings (`${1:/upcase}`, `${1:+if}`, `${1:-else}`,
// `${1:?if:else}`, `${1:else}`) and the upstream escape rules (`\$, \}, \\`).
//
// Parity notes:
//  * Transforms keep the upstream evaluation model: a transform contributes no
//    text while parsing (`Transform.toString()` is empty); its value is computed
//    from the current placeholder text by `SnippetSession` when leaving the tab
//    stop (upstream `OneSnippet.move`) or from the resolved variable value
//    (upstream `Variable.resolve`).
//  * Variables are resolved against the supplied `variables` map, like upstream
//    `TextmateSnippet.resolveVariables`. An unresolvable variable keeps its
//    default children and renders empty when it has none.
//  * Environment variables live in `snippetVariables.ts` upstream. The pure
//    time functions are ported here (`snippetTimeVariables`, upstream
//    `TimeBasedVariableResolver`); the rest need editor state (clipboard,
//    workspace, comments, randomness) and come from the caller-supplied
//    `variables` map. `CURRENT_TIMEZONE_NAME` has no pure-Dart equivalent
//    (upstream uses `Intl.DateTimeFormat().resolvedOptions().timeZone`).
//  * The choice picker is a suggestion-widget concern upstream
//    (`snippetController2`); this file parses choices and `SnippetSession`
//    exposes the options plus a programmatic way to apply one.
//  * Regexp flags `y`, `d` and `v` are not supported (Dart's ECMAScript
//    `RegExp` has no equivalent here). Every invalid flag or pattern makes the
//    transform fall back to literal text, exactly like upstream `_parseTransform`.
//  * `SnippetSession.adjustWhitespace` (multi-line indentation normalization,
//    upstream `snippetSession.ts:427-478`) is ported as
//    [adjustSnippetWhitespace], which `SnippetSession.start` calls before
//    insertion. Upstream runs it between parsing and variable resolution, so
//    [SnippetParser.parse] keeps the unresolved marker tree; the walk uses the
//    port's model `normalizeIndentation` (`tabSize` / `insertSpaces`) and the
//    insertion line's leading whitespace. `OneSnippet.move`'s re-indentation
//    of multiline transform output (`snippetSession.ts:105-121`) is ported in
//    `SnippetSession`: it splits the resolved text, normalizes every line
//    after the first with the stored leading whitespace and joins with the
//    model EOL, without calling `adjustWhitespace` again.

import '../textbuffer/indentation.dart' show normalizeIndentation;

/// A tab stop / placeholder occurrence in the expanded snippet text.
class SnippetTabStop {
  const SnippetTabStop({
    required this.index,
    required this.start,
    required this.end,
    this.choices = const <String>[],
    this.transform,
  });

  final int index;
  final int start;
  final int end;

  /// The available options for a choice placeholder, in source order.
  final List<String> choices;

  /// The transform attached to this occurrence (`${1/regex/format/options}`),
  /// or null. Upstream evaluates it when the tab stop is left.
  final SnippetTransform? transform;
}

class Snippet {
  const Snippet({
    required this.text,
    required this.tabStops,
    this.textmateString,
  }) : _unresolvedTree = null,
       _variables = const <String, String>{};

  const Snippet._(
    this._unresolvedTree,
    this._variables, {
    required this.text,
    required this.tabStops,
    this.textmateString,
  });

  /// The insertable text, i.e. `TextmateSnippet.toString()`.
  final String text;

  /// Placeholder occurrences in upstream walk (pre-order) order.
  final List<SnippetTabStop> tabStops;

  /// The parsed tree serialized back to snippet syntax
  /// (`TextmateSnippet.toTextmateString()`), or null when [Snippet] was built
  /// by hand.
  final String? textmateString;

  /// The marker tree as parsed, before variable resolution and before
  /// `adjustWhitespace`. Upstream runs `adjustWhitespace` at that point
  /// (`SnippetSession.createEditsAndSnippetsFromSelections`), so keeping it
  /// lets [adjustSnippetWhitespace] re-run the normalization and then resolve
  /// variables in upstream order. Null when this [Snippet] was built by hand.
  final _SnippetTree? _unresolvedTree;

  /// The variables the tree was resolved with (`SnippetParser.parse`), kept
  /// alongside [_unresolvedTree] so [adjustSnippetWhitespace] can resolve the
  /// adjusted tree again.
  final Map<String, String> _variables;

  SnippetTabStop? stopAt(int index) {
    for (final SnippetTabStop stop in tabStops) {
      if (stop.index == index) return stop;
    }
    return null;
  }

  String toTextmateString() => textmateString ?? text;
}

/// Port of upstream `FormatString`: one replacement part of a transform.
///
/// `value` is a matched regexp group (`null` when the group did not participate).
class SnippetFormatString {
  const SnippetFormatString(
    this.index, {
    this.shorthandName,
    this.ifValue,
    this.elseValue,
  });

  final int index;
  final String? shorthandName;
  final String? ifValue;
  final String? elseValue;

  String resolve(String? value) {
    final String? shorthand = shorthandName;
    if (shorthand == 'upcase') {
      return _isEmpty(value) ? '' : value!.toUpperCase();
    } else if (shorthand == 'downcase') {
      return _isEmpty(value) ? '' : value!.toLowerCase();
    } else if (shorthand == 'capitalize') {
      return _isEmpty(value)
          ? ''
          : value![0].toUpperCase() + value.substring(1);
    } else if (shorthand == 'pascalcase') {
      return _isEmpty(value) ? '' : _toPascalCase(value!);
    } else if (shorthand == 'camelcase') {
      return _isEmpty(value) ? '' : _toCamelCase(value!);
    } else if (shorthand == 'kebabcase') {
      return _isEmpty(value) ? '' : _toKebabCase(value!);
    } else if (shorthand == 'snakecase') {
      return _isEmpty(value) ? '' : _toSnakeCase(value!);
    } else if (!_isEmpty(value) && ifValue != null) {
      return ifValue!;
    } else if (_isEmpty(value) && elseValue != null) {
      return elseValue!;
    } else {
      return value ?? '';
    }
  }

  String toTextmateString() {
    final StringBuffer value = StringBuffer(r'${');
    value.write(index);
    final String? shorthand = shorthandName;
    if (shorthand != null) {
      value.write(':/$shorthand');
    } else if (ifValue != null && elseValue != null) {
      value.write(':?$ifValue:$elseValue');
    } else if (ifValue != null) {
      value.write(':+$ifValue');
    } else if (elseValue != null) {
      value.write(':-$elseValue');
    }
    value.write('}');
    return value.toString();
  }

  static bool _isEmpty(String? value) => value == null || value.isEmpty;

  static String _toPascalCase(String value) {
    final List<String> words = _words(value);
    if (words.isEmpty) return value;
    return words
        .map((String word) => word[0].toUpperCase() + word.substring(1))
        .join();
  }

  static String _toCamelCase(String value) {
    final List<String> words = _words(value);
    if (words.isEmpty) return value;
    final StringBuffer result = StringBuffer();
    for (int i = 0; i < words.length; i++) {
      final String word = words[i];
      result.write(
        i == 0
            ? word[0].toLowerCase() + word.substring(1)
            : word[0].toUpperCase() + word.substring(1),
      );
    }
    return result.toString();
  }

  /// Upstream `value.match(/[\p{L}0-9]+/gu)`.
  static List<String> _words(String value) => _wordRegExp
      .allMatches(value)
      .map((Match match) => match[0]!)
      .toList(growable: false);

  // Upstream `FormatString._toKebabCase` (including its quirks: words are
  // matched with case-aware runs, a value without case information falls back
  // to trimming and separator replacement).
  static String _toKebabCase(String value) {
    final Iterable<Match> match = _wordRegExp.allMatches(value);
    if (match.isEmpty) return value;

    if (!_hasLetterOrDigitRegExp.hasMatch(value)) {
      return value
          .trim()
          .toLowerCase()
          .replaceAll(_leadingTrailingUnderscoreRegExp, '')
          .replaceAll(_spaceOrUnderscoreRegExp, '-');
    }

    final String cleaned =
        value.trim().replaceAll(_leadingTrailingUnderscoreRegExp, '');

    final Iterable<Match> match2 = _wordCaseRegExp.allMatches(cleaned);
    if (match2.isEmpty) {
      return cleaned
          .split(_spaceOrUnderscoreOrDashRegExp)
          .where((String word) => word.isNotEmpty)
          .map((String word) => word.toLowerCase())
          .join('-');
    }

    return match2.map((Match m) => m[0]!.toLowerCase()).join('-');
  }

  // Upstream `FormatString._toSnakeCase`.
  static String _toSnakeCase(String value) {
    return value
        .replaceAllMapped(
          RegExp(r'(\p{Ll})(\p{Lu})', unicode: true),
          (Match match) => '${match[1]}_${match[2]}',
        )
        .replaceAll(_spaceOrDashRegExp, '_')
        .toLowerCase();
  }
}

final RegExp _wordRegExp = RegExp(r'[\p{L}0-9]+', unicode: true);
final RegExp _hasLetterOrDigitRegExp = RegExp(r'[\p{L}0-9]', unicode: true);
final RegExp _leadingTrailingUnderscoreRegExp = RegExp(r'^_+|_+$');
final RegExp _spaceOrUnderscoreRegExp = RegExp(r'[\s_]+');
final RegExp _spaceOrUnderscoreOrDashRegExp = RegExp(r'[\s_-]+');
final RegExp _spaceOrDashRegExp = RegExp(r'[\s\-]+');
final RegExp _wordCaseRegExp = RegExp(
  r'\p{Lu}{2,}(?=\p{Lu}\p{Ll}+[0-9]*|[\s_-]|$)|\p{Lu}?\p{Ll}+[0-9]*|\p{Lu}(?=\p{Lu}\p{Ll})|\p{Lu}(?=[\s_-]|$)|[0-9]+',
  unicode: true,
);
final RegExp _lineBreakRegExp = RegExp(r'\r\n|\r|\n');

/// Port of upstream `Transform`: a `regex/format/options` replacement.
class SnippetTransform {
  SnippetTransform._(
    this._regexp,
    this._parts, {
    required this.pattern,
    required this.options,
    required this.ignoreCase,
    required this.global,
  });

  /// The regexp source as written in the snippet.
  final String pattern;

  /// The raw option string as written in the snippet.
  final String options;

  final bool ignoreCase;
  final bool global;
  final RegExp _regexp;

  /// Replacement parts: literal [String] values and [SnippetFormatString]s.
  final List<Object> _parts;

  /// Port of upstream `Transform.resolve`.
  String resolve(String value) {
    bool didMatch = false;
    String replaceMatch(Match match) {
      didMatch = true;
      final List<String?> groups = <String?>[];
      for (int i = 0; i <= match.groupCount; i++) {
        groups.add(match[i]);
      }
      return _replace(groups);
    }

    String result = global
        ? value.replaceAllMapped(_regexp, replaceMatch)
        : value.replaceFirstMapped(_regexp, replaceMatch);

    // When the regexp did not match and there are else branches, run those.
    if (!didMatch &&
        _parts.any(
          (Object part) =>
              part is SnippetFormatString && part.elseValue != null,
        )) {
      result = _replace(const <String?>[]);
    }
    return result;
  }

  String _replace(List<String?> groups) {
    final StringBuffer result = StringBuffer();
    for (final Object part in _parts) {
      if (part is SnippetFormatString) {
        final String value = part.index < groups.length
            ? (groups[part.index] ?? '')
            : '';
        result.write(part.resolve(value));
      } else {
        result.write(part as String);
      }
    }
    return result.toString();
  }

  String toTextmateString() {
    final StringBuffer value = StringBuffer('/');
    value.write(pattern);
    value.write('/');
    for (final Object part in _parts) {
      value.write(
        part is SnippetFormatString
            ? part.toTextmateString()
            : SnippetParser.escape(part as String),
      );
    }
    value.write('/');
    // Like upstream `Transform.toTextmateString`, only the `i` and `g` flags
    // are serialized back.
    value.write(ignoreCase ? 'i' : '');
    value.write(global ? 'g' : '');
    return value.toString();
  }
}

/// Port of upstream `SnippetParser`.
class SnippetParser {
  const SnippetParser();

  /// Parses [source] and expands it to insertable text.
  ///
  /// Variables are resolved from [variables]; unresolved variables without a
  /// default render empty (upstream `Variable.resolve` returns false and the
  /// variable keeps its children, which are empty).
  ///
  /// [insertFinalTabstop] matches upstream `SnippetParser.parse(..., true, ...)`
  /// and appends a final tab stop when the snippet uses placeholders but has
  /// none. [enforceFinalTabstop] appends one even without placeholders.
  static Snippet parse(
    String source, {
    Map<String, String> variables = const <String, String>{},
    bool insertFinalTabstop = false,
    bool enforceFinalTabstop = false,
  }) {
    final _SnippetTree tree = _SnippetParser().parseFragment(source);
    tree.ensureFinalTabstop(enforceFinalTabstop, insertFinalTabstop);
    // Upstream calls `SnippetSession.adjustWhitespace` after parsing (with
    // final tab stops already ensured) and before variable resolution. Keep
    // that tree so `adjustSnippetWhitespace` can replay the same order.
    final _SnippetTree unresolvedTree = tree.clone();
    tree.resolveVariables(variables);
    return _toSnippet(
      tree,
      unresolvedTree: unresolvedTree,
      variables: Map<String, String>.of(variables),
    );
  }

  /// Takes a snippet and returns the insertable string, without any tab stop,
  /// variable or transform (`SnippetParser.asInsertText`).
  static String asInsertText(String value) => parse(value).text;

  /// Escapes `$`, `}` and `\` for snippet text (upstream `SnippetParser.escape`).
  static String escape(String value) =>
      value.replaceAllMapped(RegExp(r'[$}\\]'), (Match match) => '\\${match[0]}');
}

/// The variables upstream `KnownSnippetVariableNames` knows about.
const List<String> knownSnippetVariableNames = <String>[
  'CURRENT_YEAR',
  'CURRENT_YEAR_SHORT',
  'CURRENT_MONTH',
  'CURRENT_DATE',
  'CURRENT_HOUR',
  'CURRENT_MINUTE',
  'CURRENT_SECOND',
  'CURRENT_MILLISECOND',
  'CURRENT_DAY_NAME',
  'CURRENT_DAY_NAME_SHORT',
  'CURRENT_MONTH_NAME',
  'CURRENT_MONTH_NAME_SHORT',
  'CURRENT_SECONDS_UNIX',
  'CURRENT_MILLISECONDS_UNIX',
  'CURRENT_TIMEZONE_OFFSET',
  'CURRENT_TIMEZONE_NAME',
  'SELECTION',
  'CLIPBOARD',
  'TM_SELECTED_TEXT',
  'TM_CURRENT_LINE',
  'TM_CURRENT_WORD',
  'TM_LINE_INDEX',
  'TM_LINE_NUMBER',
  'TM_FILENAME',
  'TM_FILENAME_BASE',
  'TM_DIRECTORY',
  'TM_DIRECTORY_BASE',
  'TM_FILEPATH',
  'CURSOR_INDEX',
  'CURSOR_NUMBER',
  'RELATIVE_FILEPATH',
  'BLOCK_COMMENT_START',
  'BLOCK_COMMENT_END',
  'LINE_COMMENT',
  'WORKSPACE_NAME',
  'WORKSPACE_FOLDER',
  'RANDOM',
  'RANDOM_HEX',
  'UUID',
];

const List<String> _dayNames = <String>[
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
];
const List<String> _dayNamesShort = <String>[
  'Sun',
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
];
const List<String> _monthNames = <String>[
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const List<String> _monthNamesShort = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Values for the `CURRENT_*` variables of upstream `TimeBasedVariableResolver`.
///
/// The clock is injected so callers (and tests) control it. `CURRENT_TIMEZONE_NAME`
/// is omitted: Dart has no IANA timezone name without an extra dependency.
Map<String, String> snippetTimeVariables(DateTime now) {
  final String year = '${now.year}';
  final String yearShort = year.length > 2
      ? year.substring(year.length - 2)
      : year;
  final int weekday = now.weekday % 7; // 1..7 (Mon..Sun) -> 0 == Sunday.
  final String offset = _timezoneOffset(now);
  return <String, String>{
    'CURRENT_YEAR': year,
    'CURRENT_YEAR_SHORT': yearShort,
    'CURRENT_MONTH': _pad(now.month, 2),
    'CURRENT_DATE': _pad(now.day, 2),
    'CURRENT_HOUR': _pad(now.hour, 2),
    'CURRENT_MINUTE': _pad(now.minute, 2),
    'CURRENT_SECOND': _pad(now.second, 2),
    'CURRENT_MILLISECOND': _pad(now.millisecond, 3),
    'CURRENT_DAY_NAME': _dayNames[weekday],
    'CURRENT_DAY_NAME_SHORT': _dayNamesShort[weekday],
    'CURRENT_MONTH_NAME': _monthNames[now.month - 1],
    'CURRENT_MONTH_NAME_SHORT': _monthNamesShort[now.month - 1],
    'CURRENT_SECONDS_UNIX': '${now.millisecondsSinceEpoch ~/ 1000}',
    'CURRENT_MILLISECONDS_UNIX': '${now.millisecondsSinceEpoch}',
    'CURRENT_TIMEZONE_OFFSET': offset,
  };
}

String _pad(int value, int width) => '$value'.padLeft(width, '0');

// Upstream builds the offset from `getTimezoneOffset()` (minutes west of UTC)
// as sign + "HH:MM".
String _timezoneOffset(DateTime now) {
  final int raw = -now.timeZoneOffset.inMinutes;
  final String sign = raw > 0 ? '-' : '+';
  final int hours = raw.abs() ~/ 60;
  final int minutes = raw.abs() - hours * 60;
  return '$sign${_pad(hours, 2)}:${_pad(minutes, 2)}';
}

Snippet _toSnippet(
  _SnippetTree tree, {
  required _SnippetTree unresolvedTree,
  required Map<String, String> variables,
}) {
  final List<SnippetTabStop> stops = <SnippetTabStop>[];
  _collectStops(tree, tree, 0, stops);
  return Snippet._(
    unresolvedTree,
    variables,
    text: tree.toString(),
    tabStops: List<SnippetTabStop>.unmodifiable(stops),
    textmateString: tree.toTextmateString(),
  );
}

/// Port of the text-normalizing part of upstream
/// `SnippetSession.adjustWhitespace` (`snippetSession.ts:427-478`).
///
/// [lineLeadingWhitespace] is the leading whitespace of the insertion line up
/// to the insertion column (`getLeadingWhitespace(line, 0, column - 1)`);
/// [tabSize] and [insertSpaces] are the model's indentation options used by
/// `normalizeIndentation`; [eol] is the model's EOL and replaces every line
/// break in normalized text.
///
/// Like upstream, text markers are visited in walk order except text inside
/// choice options (`#46266`): the first line of a marker at snippet offset 0
/// is normalized without extra indentation, the first line of a marker that
/// directly follows a line break is normalized with [lineLeadingWhitespace],
/// and every later line is normalized with [lineLeadingWhitespace] as well.
/// When [adjustIndentation] is false only line endings are changed to [eol].
/// The walk runs before variables are resolved, matching the upstream order,
/// so multiline variable values are not re-indented.
///
/// Returns a new [Snippet]; [snippet] is not modified. A [Snippet] built by
/// hand (not through [SnippetParser.parse]) has no marker tree and is returned
/// unchanged.
Snippet adjustSnippetWhitespace(
  Snippet snippet, {
  required String lineLeadingWhitespace,
  required int tabSize,
  required bool insertSpaces,
  String eol = '\n',
  bool adjustIndentation = true,
}) {
  final _SnippetTree? unresolvedTree = snippet._unresolvedTree;
  if (unresolvedTree == null) return snippet;
  final _SnippetTree tree = unresolvedTree.clone();
  tree.adjustWhitespace(
    lineLeadingWhitespace: lineLeadingWhitespace,
    tabSize: tabSize,
    insertSpaces: insertSpaces,
    eol: eol,
    adjustIndentation: adjustIndentation,
  );
  tree.resolveVariables(snippet._variables);
  return _toSnippet(
    tree,
    unresolvedTree: unresolvedTree,
    variables: snippet._variables,
  );
}

void _collectStops(
  _SnippetTree tree,
  _Marker marker,
  int start,
  List<SnippetTabStop> stops,
) {
  if (marker is _Placeholder) {
    final _Choice? choice = marker.choice;
    stops.add(
      SnippetTabStop(
        index: marker.index,
        start: start,
        end: start + tree.fullLen(marker),
        choices: choice == null
            ? const <String>[]
            : List<String>.unmodifiable(
                choice.options.map((_Text option) => option.value),
              ),
        transform: marker.transform,
      ),
    );
  }
  int childStart = start;
  for (final _Marker child in marker.children) {
    _collectStops(tree, child, childStart, stops);
    childStart += tree.fullLen(child);
  }
}

// ---------------------------------------------------------------------------
// Marker tree (upstream `Marker` and friends).
// ---------------------------------------------------------------------------

abstract class _Marker {
  _Marker? parent;
  // Upstream replaces the child array (`parent._children = newChildren`) instead
  // of mutating it, so a snapshot such as the placeholder default-value map
  // keeps referring to the children it was built from.
  List<_Marker> _children = <_Marker>[];

  List<_Marker> get children => _children;

  void appendChild(_Marker child) {
    if (child is _Text && _children.isNotEmpty && _children.last is _Text) {
      // this and previous child are text -> merge them
      (_children.last as _Text).value += child.value;
    } else {
      child.parent = this;
      _children.add(child);
    }
  }

  void replace(_Marker child, List<_Marker> others) {
    final _Marker? markerParent = child.parent;
    if (markerParent == null) return;
    final int idx = markerParent._children.indexOf(child);
    if (idx < 0) return;
    final List<_Marker> newChildren = markerParent._children.toList()
      ..replaceRange(idx, idx + 1, others);
    markerParent._children = newChildren;
    _fixParents(others, markerParent);
  }

  static void _fixParents(List<_Marker> markers, _Marker parent) {
    for (final _Marker marker in markers) {
      marker.parent = parent;
      _fixParents(marker.children, marker);
    }
  }

  @override
  String toString() =>
      _children.map((_Marker child) => child.toString()).join();

  /// Upstream `Marker.len`: only text and choices contribute.
  int get len => 0;

  String toTextmateString();

  _Marker clone();
}

void _walkMarkers(List<_Marker> markers, bool Function(_Marker marker) visitor) {
  final List<_Marker> stack = <_Marker>[...markers];
  while (stack.isNotEmpty) {
    final _Marker marker = stack.removeAt(0);
    final bool recurse = visitor(marker);
    if (!recurse) break;
    stack.insertAll(0, marker.children);
  }
}

class _Text extends _Marker {
  _Text(this.value);

  String value;

  @override
  String toString() => value;

  @override
  int get len => value.length;

  @override
  String toTextmateString() => SnippetParser.escape(value);

  @override
  _Marker clone() => _Text(value);
}

class _Choice extends _Marker {
  final List<_Text> options = <_Text>[];

  @override
  void appendChild(_Marker marker) {
    if (marker is _Text) {
      marker.parent = this;
      options.add(marker);
    }
  }

  @override
  String toString() => options.first.value;

  @override
  int get len => options.first.len;

  @override
  String toTextmateString() => options
      .map(
        (_Text option) => option.value.replaceAllMapped(
          RegExp(r'[|,\\]'),
          (Match match) => '\\${match[0]}',
        ),
      )
      .join(',');

  @override
  _Marker clone() {
    final _Choice copy = _Choice();
    for (final _Text option in options) {
      copy.appendChild(option.clone());
    }
    return copy;
  }
}

abstract class _TransformableMarker extends _Marker {
  SnippetTransform? transform;
}

class _Placeholder extends _TransformableMarker {
  _Placeholder(this.index);

  final int index;

  bool get isFinalTabstop => index == 0;

  _Choice? get choice {
    return _children.length == 1 && _children[0] is _Choice
        ? _children[0] as _Choice
        : null;
  }

  @override
  String toTextmateString() {
    final String transformString = transform == null
        ? ''
        : (transform!.toTextmateString());
    if (_children.isEmpty && transform == null) {
      return '\$$index';
    } else if (_children.isEmpty) {
      return '\${$index$transformString}';
    } else if (choice != null) {
      return '\${$index|${choice!.toTextmateString()}|$transformString}';
    } else {
      return '\${$index:${_children.map((_Marker child) => child.toTextmateString()).join()}$transformString}';
    }
  }

  @override
  _Marker clone() {
    final _Placeholder copy = _Placeholder(index);
    copy.transform = transform;
    for (final _Marker child in _children) {
      copy.appendChild(child.clone());
    }
    return copy;
  }
}

class _Variable extends _TransformableMarker {
  _Variable(this.name);

  final String name;

  /// Port of upstream `Variable.resolve`.
  void resolve(Map<String, String> variables) {
    String? value = variables[name];
    final SnippetTransform? markerTransform = transform;
    if (markerTransform != null) {
      value = markerTransform.resolve(value ?? '');
    }
    if (value != null) {
      _children.clear();
      appendChild(_Text(value));
    }
  }

  @override
  String toTextmateString() {
    final String transformString = transform == null
        ? ''
        : (transform!.toTextmateString());
    if (_children.isEmpty) {
      return '\${$name$transformString}';
    } else {
      return '\${$name:${_children.map((_Marker child) => child.toTextmateString()).join()}$transformString}';
    }
  }

  @override
  _Marker clone() {
    final _Variable copy = _Variable(name);
    copy.transform = transform;
    for (final _Marker child in _children) {
      copy.appendChild(child.clone());
    }
    return copy;
  }
}

class _SnippetTree extends _Marker {
  List<_Placeholder> get placeholders {
    final List<_Placeholder> all = <_Placeholder>[];
    walk((_Marker marker) {
      if (marker is _Placeholder) all.add(marker);
      return true;
    });
    return all;
  }

  void walk(bool Function(_Marker marker) visitor) =>
      _walkMarkers(_children, visitor);

  /// Port of upstream `TextmateSnippet.offset`: the text offset of [marker], or
  /// -1 when it is not part of this tree.
  int offset(_Marker marker) {
    int pos = 0;
    bool found = false;
    walk((_Marker candidate) {
      if (candidate == marker) {
        found = true;
        return false;
      }
      pos += candidate.len;
      return true;
    });
    return found ? pos : -1;
  }

  /// Port of upstream `TextmateSnippet.fullLen`.
  int fullLen(_Marker marker) {
    int ret = 0;
    _walkMarkers(<_Marker>[marker], (_Marker candidate) {
      ret += candidate.len;
      return true;
    });
    return ret;
  }

  void resolveVariables(Map<String, String> variables) {
    walk((_Marker marker) {
      if (marker is _Variable) marker.resolve(variables);
      return true;
    });
  }

  /// Port of upstream `SnippetParser.ensureFinalTabstop`.
  void ensureFinalTabstop(bool enforceFinalTabstop, bool insertFinalTabstop) {
    if (enforceFinalTabstop ||
        (insertFinalTabstop && placeholders.isNotEmpty)) {
      final bool hasFinalTabstop = placeholders.any(
        (_Placeholder placeholder) => placeholder.index == 0,
      );
      if (!hasFinalTabstop) appendChild(_Placeholder(0));
    }
  }

  /// Port of the marker walk in upstream `SnippetSession.adjustWhitespace`
  /// (`snippetSession.ts:431-476`); see [adjustSnippetWhitespace].
  void adjustWhitespace({
    required String lineLeadingWhitespace,
    required int tabSize,
    required bool insertSpaces,
    required String eol,
    required bool adjustIndentation,
  }) {
    // `snippetTextString` caches `toString()` for the "text starts after a
    // line break" check and is reset whenever a text marker is replaced.
    String? snippetTextString;
    walk((_Marker marker) {
      // All text elements that are not inside a choice.
      if (marker is! _Text || marker.parent is _Choice) return true;

      final List<String> lines = marker.value.split(_lineBreakRegExp);
      if (adjustIndentation) {
        // - the snippet start doesn't get extra-indented
        //   (lineLeadingWhitespace), only normalized
        // - all N+1 lines get extra-indented and normalized
        // - the text start gets extra-indented and normalized when following
        //   a line break
        final int offset = this.offset(marker);
        if (offset == 0) {
          lines[0] = normalizeIndentation(lines[0], tabSize, insertSpaces);
        } else if (offset > 0) {
          final String textString = snippetTextString ??= toString();
          final int prevChar = textString.codeUnitAt(offset - 1);
          if (prevChar == 0x0A || prevChar == 0x0D) {
            lines[0] = normalizeIndentation(
              lineLeadingWhitespace + lines[0],
              tabSize,
              insertSpaces,
            );
          }
        }
        for (int i = 1; i < lines.length; i++) {
          lines[i] = normalizeIndentation(
            lineLeadingWhitespace + lines[i],
            tabSize,
            insertSpaces,
          );
        }
      }
      final String newValue = lines.join(eol);
      if (newValue != marker.value) {
        final _Marker? parent = marker.parent;
        parent?.replace(marker, <_Marker>[_Text(newValue)]);
        snippetTextString = null;
      }
      return true;
    });
  }

  @override
  String toTextmateString() =>
      _children.map((_Marker child) => child.toTextmateString()).join();

  @override
  _SnippetTree clone() {
    final _SnippetTree copy = _SnippetTree();
    for (final _Marker child in _children) {
      copy.appendChild(child.clone());
    }
    return copy;
  }
}

// ---------------------------------------------------------------------------
// Scanner (upstream `Scanner`).
// ---------------------------------------------------------------------------

enum _TokenType {
  dollar,
  colon,
  comma,
  curlyOpen,
  curlyClose,
  backslash,
  forwardslash,
  pipe,
  int,
  variableName,
  format,
  plus,
  dash,
  questionMark,
  eof,
}

class _Token {
  const _Token(this.type, this.pos, this.len);

  final _TokenType type;
  final int pos;
  final int len;
}

class _Scanner {
  static const Map<int, _TokenType> _table = <int, _TokenType>{
    0x24: _TokenType.dollar, // $
    0x3A: _TokenType.colon, // :
    0x2C: _TokenType.comma, // ,
    0x7B: _TokenType.curlyOpen, // {
    0x7D: _TokenType.curlyClose, // }
    0x5C: _TokenType.backslash, // \
    0x2F: _TokenType.forwardslash, // /
    0x7C: _TokenType.pipe, // |
    0x2B: _TokenType.plus, // +
    0x2D: _TokenType.dash, // -
    0x3F: _TokenType.questionMark, // ?
  };

  static bool isDigitCharacter(int ch) => ch >= 0x30 && ch <= 0x39;

  static bool isVariableCharacter(int ch) =>
      ch == 0x5F ||
      (ch >= 0x61 && ch <= 0x7A) ||
      (ch >= 0x41 && ch <= 0x5A);

  String value = '';
  int pos = 0;

  void text(String source) {
    value = source;
    pos = 0;
  }

  String tokenText(_Token token) =>
      value.substring(token.pos, token.pos + token.len);

  int? _codeAt(int index) =>
      index >= 0 && index < value.length ? value.codeUnitAt(index) : null;

  _Token next() {
    if (pos >= value.length) {
      return _Token(_TokenType.eof, pos, 0);
    }

    final int start = pos;
    final int ch = value.codeUnitAt(start);
    final _TokenType? staticType = _table[ch];
    if (staticType != null) {
      pos += 1;
      return _Token(staticType, start, 1);
    }

    if (isDigitCharacter(ch)) {
      int len = 1;
      int? next = _codeAt(start + len);
      while (next != null && isDigitCharacter(next)) {
        len += 1;
        next = _codeAt(start + len);
      }
      pos += len;
      return _Token(_TokenType.int, start, len);
    }

    if (isVariableCharacter(ch)) {
      int len = 0;
      int? next;
      do {
        len += 1;
        next = _codeAt(start + len);
      } while (next != null &&
          (isVariableCharacter(next) || isDigitCharacter(next)));
      pos += len;
      return _Token(_TokenType.variableName, start, len);
    }

    // A run of characters that are neither special, digits nor variable chars.
    int len = 0;
    int? next = ch;
    while (next != null &&
        !_table.containsKey(next) &&
        !isDigitCharacter(next) &&
        !isVariableCharacter(next)) {
      len += 1;
      next = _codeAt(start + len);
    }
    pos += len;
    return _Token(_TokenType.format, start, len);
  }
}

// ---------------------------------------------------------------------------
// Parser (upstream `SnippetParser` internals).
// ---------------------------------------------------------------------------

class _SnippetParser {
  _SnippetParser();

  final _Scanner _scanner = _Scanner();
  _Token _token = const _Token(_TokenType.eof, 0, 0);

  _SnippetTree parseFragment(String value) {
    final _SnippetTree snippet = _SnippetTree();
    _scanner.text(value);
    _token = _scanner.next();
    while (_parse(snippet)) {
      // nothing
    }

    // Fill in values for placeholders. The first placeholder of an index that
    // has a value defines the value for all placeholders with that index.
    final Map<int, List<_Marker>?> placeholderDefaultValues =
        <int, List<_Marker>?>{
          // A final tab stop never provides a default value.
          0: null,
        };
    final List<_Placeholder> incompletePlaceholders = <_Placeholder>[];
    snippet.walk((_Marker marker) {
      if (marker is _Placeholder) {
        if (marker.index == 0) {
          placeholderDefaultValues[0] = null;
        } else if (!placeholderDefaultValues.containsKey(marker.index) &&
            marker.children.isNotEmpty) {
          placeholderDefaultValues[marker.index] = marker.children;
        } else {
          incompletePlaceholders.add(marker);
        }
      }
      return true;
    });

    void fillInIncompletePlaceholder(
      _Placeholder placeholder,
      Set<int> stack,
    ) {
      final List<_Marker>? defaultValues =
          placeholderDefaultValues[placeholder.index];
      if (defaultValues == null) return;
      final _Placeholder clone = _Placeholder(placeholder.index)
        ..transform = placeholder.transform;
      for (final _Marker child in defaultValues) {
        final _Marker newChild = child.clone();
        clone.appendChild(newChild);
        // "recurse" on children that are again placeholders
        if (newChild is _Placeholder &&
            placeholderDefaultValues.containsKey(newChild.index) &&
            !stack.contains(newChild.index)) {
          stack.add(newChild.index);
          fillInIncompletePlaceholder(newChild, stack);
          stack.remove(newChild.index);
        }
      }
      snippet.replace(placeholder, <_Marker>[clone]);
    }

    final Set<int> stack = <int>{};
    for (final _Placeholder placeholder in incompletePlaceholders) {
      fillInIncompletePlaceholder(placeholder, stack);
    }
    return snippet;
  }

  // -------------------------------------------------------------------------
  // Token helpers (upstream `_accept`, `_backTo`, `_until`).
  // -------------------------------------------------------------------------

  bool _accept([_TokenType? type]) {
    if (type == null || _token.type == type) {
      _token = _scanner.next();
      return true;
    }
    return false;
  }

  /// Consumes [type] and returns its text, or null when the token does not
  /// match. Passing null accepts any token (`_accept(undefined, true)`).
  String? _acceptText([_TokenType? type]) {
    if (type == null || _token.type == type) {
      final String text = _scanner.tokenText(_token);
      _token = _scanner.next();
      return text;
    }
    return null;
  }

  bool _backTo(_Token token) {
    _scanner.pos = token.pos + token.len;
    _token = token;
    return false;
  }

  /// Port of upstream `_until`; returns null where upstream returns false.
  String? _until(_TokenType type) {
    final _Token start = _token;
    while (_token.type != type) {
      if (_token.type == _TokenType.eof) {
        return null;
      } else if (_token.type == _TokenType.backslash) {
        final _Token nextToken = _scanner.next();
        if (nextToken.type != _TokenType.dollar &&
            nextToken.type != _TokenType.curlyClose &&
            nextToken.type != _TokenType.backslash) {
          return null;
        }
      }
      _token = _scanner.next();
    }
    final String value = _scanner.value
        .substring(start.pos, _token.pos)
        .replaceAllMapped(
          RegExp(r'\\(\$|\}|\\)'),
          (Match match) => match[1]!,
        );
    _token = _scanner.next();
    return value;
  }

  // -------------------------------------------------------------------------
  // Grammar rules (upstream `_parse*`).
  // -------------------------------------------------------------------------

  bool _parse(_Marker marker) {
    return _parseEscaped(marker) ||
        _parseTabstopOrVariableName(marker) ||
        _parseComplexPlaceholder(marker) ||
        _parseComplexVariable(marker) ||
        _parseAnything(marker);
  }

  /// `$, \\, \}` -> just text.
  bool _parseEscaped(_Marker marker) {
    String? value = _acceptText(_TokenType.backslash);
    if (value == null) return false;
    value =
        _acceptText(_TokenType.dollar) ??
        _acceptText(_TokenType.curlyClose) ??
        _acceptText(_TokenType.backslash) ??
        value;
    marker.appendChild(_Text(value));
    return true;
  }

  /// `$foo` -> variable, `$1` -> tab stop.
  bool _parseTabstopOrVariableName(_Marker parent) {
    final _Token token = _token;
    if (!_accept(_TokenType.dollar)) return _backTo(token);
    final String? value =
        _acceptText(_TokenType.variableName) ?? _acceptText(_TokenType.int);
    if (value == null) return _backTo(token);
    parent.appendChild(
      RegExp(r'^\d+$').hasMatch(value)
          ? _Placeholder(int.parse(value))
          : _Variable(value),
    );
    return true;
  }

  /// `${1:<children>}`, `${1}`, `${1|a,b|}` and `${1/regex/format/options}`.
  bool _parseComplexPlaceholder(_Marker parent) {
    final _Token token = _token;
    if (!_accept(_TokenType.dollar) || !_accept(_TokenType.curlyOpen)) {
      return _backTo(token);
    }
    final String? index = _acceptText(_TokenType.int);
    if (index == null) return _backTo(token);

    final _Placeholder placeholder = _Placeholder(int.parse(index));

    if (_accept(_TokenType.colon)) {
      // ${1:<children>}
      while (true) {
        if (_accept(_TokenType.curlyClose)) {
          parent.appendChild(placeholder);
          return true;
        }
        if (_parse(placeholder)) continue;
        // fallback
        parent.appendChild(_Text('\${$index:'));
        for (final _Marker child in placeholder.children) {
          parent.appendChild(child);
        }
        return true;
      }
    } else if (placeholder.index > 0 && _accept(_TokenType.pipe)) {
      // ${1|one,two,three|}
      final _Choice choice = _Choice();
      while (true) {
        if (_parseChoiceElement(choice)) {
          if (_accept(_TokenType.comma)) continue;
          if (_accept(_TokenType.pipe)) {
            placeholder.appendChild(choice);
            if (_accept(_TokenType.curlyClose)) {
              parent.appendChild(placeholder);
              return true;
            }
          }
        }
        _backTo(token);
        return false;
      }
    } else if (_accept(_TokenType.forwardslash)) {
      // ${1/<regex>/<format>/<options>}
      if (_parseTransform(placeholder)) {
        parent.appendChild(placeholder);
        return true;
      }
      return _backTo(token);
    } else if (_accept(_TokenType.curlyClose)) {
      // ${1}
      parent.appendChild(placeholder);
      return true;
    } else {
      // ${1 <- missing curly or colon
      return _backTo(token);
    }
  }

  bool _parseChoiceElement(_Choice parent) {
    final _Token token = _token;
    final List<String> values = <String>[];
    while (true) {
      if (_token.type == _TokenType.comma || _token.type == _TokenType.pipe) {
        break;
      }
      String? value = _acceptText(_TokenType.backslash);
      if (value != null) {
        // \, \|, or \\
        value =
            _acceptText(_TokenType.comma) ??
            _acceptText(_TokenType.pipe) ??
            _acceptText(_TokenType.backslash) ??
            value;
      } else {
        value = _acceptText();
      }
      if (value == null || value.isEmpty) {
        // EOF
        return _backTo(token);
      }
      values.add(value);
    }
    if (values.isEmpty) return _backTo(token);
    parent.appendChild(_Text(values.join()));
    return true;
  }

  /// `${foo:<children>}`, `${foo}` and `${foo/regex/format/options}`.
  bool _parseComplexVariable(_Marker parent) {
    final _Token token = _token;
    if (!_accept(_TokenType.dollar) || !_accept(_TokenType.curlyOpen)) {
      return _backTo(token);
    }
    final String? name = _acceptText(_TokenType.variableName);
    if (name == null) return _backTo(token);

    final _Variable variable = _Variable(name);

    if (_accept(_TokenType.colon)) {
      // ${foo:<children>}
      while (true) {
        if (_accept(_TokenType.curlyClose)) {
          parent.appendChild(variable);
          return true;
        }
        if (_parse(variable)) continue;
        // fallback
        parent.appendChild(_Text('\${$name:'));
        for (final _Marker child in variable.children) {
          parent.appendChild(child);
        }
        return true;
      }
    } else if (_accept(_TokenType.forwardslash)) {
      // ${foo/<regex>/<format>/<options>}
      if (_parseTransform(variable)) {
        parent.appendChild(variable);
        return true;
      }
      return _backTo(token);
    } else if (_accept(_TokenType.curlyClose)) {
      // ${foo}
      parent.appendChild(variable);
      return true;
    } else {
      // ${foo <- missing curly or colon
      return _backTo(token);
    }
  }

  /// `...<regex>/<format>/<options>}` (upstream `_parseTransform`).
  bool _parseTransform(_TransformableMarker parent) {
    String regexValue = '';
    String regexOptions = '';
    final List<Object> parts = <Object>[];

    // (1) /regex
    while (true) {
      if (_accept(_TokenType.forwardslash)) break;
      final String? escaped = _acceptText(_TokenType.backslash);
      if (escaped != null) {
        regexValue += _acceptText(_TokenType.forwardslash) ?? escaped;
        continue;
      }
      if (_token.type != _TokenType.eof) {
        regexValue += _acceptText()!;
        continue;
      }
      return false;
    }

    // (2) /format
    while (true) {
      if (_accept(_TokenType.forwardslash)) break;
      final String? escaped = _acceptText(_TokenType.backslash);
      if (escaped != null) {
        _appendPart(
          parts,
          _acceptText(_TokenType.backslash) ??
              _acceptText(_TokenType.forwardslash) ??
              escaped,
        );
        continue;
      }
      if (_parseFormatString(parts)) continue;
      if (_parseAnythingPart(parts)) continue;
      return false;
    }

    // (3) /option
    while (true) {
      if (_accept(_TokenType.curlyClose)) break;
      if (_token.type != _TokenType.eof) {
        regexOptions += _acceptText()!;
        continue;
      }
      return false;
    }

    final SnippetTransform? transform = _buildTransform(
      regexValue,
      regexOptions,
      parts,
    );
    if (transform == null) {
      // invalid regexp
      return false;
    }
    parent.transform = transform;
    return true;
  }

  void _appendPart(List<Object> parts, String text) {
    if (parts.isNotEmpty && parts.last is String) {
      parts[parts.length - 1] = (parts.last as String) + text;
    } else {
      parts.add(text);
    }
  }

  /// `${1:/upcase}`, `${1:+if}`, `${1:-else}`, `${1:?if:else}`, `${1:else}`
  /// (upstream `_parseFormatString`).
  bool _parseFormatString(List<Object> parts) {
    final _Token token = _token;
    if (!_accept(_TokenType.dollar)) return false;

    bool complex = false;
    if (_accept(_TokenType.curlyOpen)) complex = true;

    final String? index = _acceptText(_TokenType.int);
    if (index == null || index.isEmpty) return _backTo(token);
    final int formatIndex = int.parse(index);

    if (!complex) {
      // $1
      parts.add(SnippetFormatString(formatIndex));
      return true;
    } else if (_accept(_TokenType.curlyClose)) {
      // ${1}
      parts.add(SnippetFormatString(formatIndex));
      return true;
    } else if (!_accept(_TokenType.colon)) {
      return _backTo(token);
    }

    if (_accept(_TokenType.forwardslash)) {
      // ${1:/upcase}
      final String? shorthand = _acceptText(_TokenType.variableName);
      if (shorthand == null || !_accept(_TokenType.curlyClose)) {
        return _backTo(token);
      }
      parts.add(SnippetFormatString(formatIndex, shorthandName: shorthand));
      return true;
    } else if (_accept(_TokenType.plus)) {
      // ${1:+<if>}
      final String? ifValue = _until(_TokenType.curlyClose);
      if (ifValue != null && ifValue.isNotEmpty) {
        parts.add(SnippetFormatString(formatIndex, ifValue: ifValue));
        return true;
      }
    } else if (_accept(_TokenType.dash)) {
      // ${2:-<else>}
      final String? elseValue = _until(_TokenType.curlyClose);
      if (elseValue != null && elseValue.isNotEmpty) {
        parts.add(SnippetFormatString(formatIndex, elseValue: elseValue));
        return true;
      }
    } else if (_accept(_TokenType.questionMark)) {
      // ${2:?<if>:<else>}
      final String? ifValue = _until(_TokenType.colon);
      if (ifValue != null && ifValue.isNotEmpty) {
        final String? elseValue = _until(_TokenType.curlyClose);
        if (elseValue != null && elseValue.isNotEmpty) {
          parts.add(
            SnippetFormatString(
              formatIndex,
              ifValue: ifValue,
              elseValue: elseValue,
            ),
          );
          return true;
        }
      }
    } else {
      // ${1:<else>}
      final String? elseValue = _until(_TokenType.curlyClose);
      if (elseValue != null && elseValue.isNotEmpty) {
        parts.add(SnippetFormatString(formatIndex, elseValue: elseValue));
        return true;
      }
    }
    return _backTo(token);
  }

  bool _parseAnything(_Marker marker) {
    if (_token.type != _TokenType.eof) {
      marker.appendChild(_Text(_scanner.tokenText(_token)));
      _accept();
      return true;
    }
    return false;
  }

  bool _parseAnythingPart(List<Object> parts) {
    if (_token.type != _TokenType.eof) {
      _appendPart(parts, _scanner.tokenText(_token));
      _accept();
      return true;
    }
    return false;
  }
}

/// Builds a transform, or returns null when the regexp or flags are invalid
/// (upstream relies on `new RegExp` throwing, which makes the parse fall back
/// to literal text).
SnippetTransform? _buildTransform(
  String pattern,
  String options,
  List<Object> parts,
) {
  bool ignoreCase = false;
  bool global = false;
  bool multiLine = false;
  bool dotAll = false;
    bool unicode = false;
    for (int i = 0; i < options.length; i++) {
      final String flag = options[i];
      if (flag == 'g') {
        global = true;
      } else if (flag == 'i') {
        ignoreCase = true;
      } else if (flag == 'm') {
        multiLine = true;
      } else if (flag == 's') {
        dotAll = true;
      } else if (flag == 'u') {
        unicode = true;
      } else {
        return null;
      }
    }
  try {
    final RegExp regexp = RegExp(
      pattern,
      caseSensitive: !ignoreCase,
      multiLine: multiLine,
      dotAll: dotAll,
      unicode: unicode,
    );
    return SnippetTransform._(
      regexp,
      parts,
      pattern: pattern,
      options: options,
      ignoreCase: ignoreCase,
      global: global,
    );
  } on FormatException {
    return null;
  }
}
