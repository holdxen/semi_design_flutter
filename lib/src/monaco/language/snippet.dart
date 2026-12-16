// A small snippet parser (the syntax Monaco's snippet contrib consumes).
//
// Supported subset:
//   $1 / $2 / $0           tab stops (0 is the final stop)
//   ${1:placeholder}       placeholder with recursive snippet syntax inside
//   \$ \} \\               escaped literals
// Transforms (${1/regex/format/}) and variables ($TM_FILENAME) are intentionally
// out of scope for this first slice; they can be added without changing the
// parser result shape.
class SnippetTabStop {
  const SnippetTabStop({
    required this.index,
    required this.start,
    required this.end,
  });

  final int index;
  final int start;
  final int end;
}

class Snippet {
  const Snippet({required this.text, required this.tabStops});

  final String text;
  final List<SnippetTabStop> tabStops;

  SnippetTabStop? stopAt(int index) {
    for (final SnippetTabStop stop in tabStops) {
      if (stop.index == index) return stop;
    }
    return null;
  }
}

class SnippetParser {
  const SnippetParser();

  static Snippet parse(String source, {Map<String, String> variables = const <String, String>{}}) {
    final _ParseResult result = _parse(source, variables: variables);
    return Snippet(text: result.text, tabStops: result.stops);
  }
}

class _ParseResult {
  _ParseResult(this.text, this.stops);
  final String text;
  final List<SnippetTabStop> stops;
}

_ParseResult _parse(String source, {int baseOffset = 0, Map<String, String> variables = const <String, String>{}}) {
  final StringBuffer out = StringBuffer();
  final List<SnippetTabStop> stops = <SnippetTabStop>[];
  int i = 0;
  while (i < source.length) {
    final String ch = source[i];
    if (ch == '\\' && i + 1 < source.length) {
      final String next = source[i + 1];
      if (next == r'$' || next == '}' || next == '\\') {
        out.write(next);
        i += 2;
        continue;
      }
    }
    if (ch == r'$' && i + 1 < source.length) {
      final String next = source[i + 1];
      if (next == '{') {
        final int close = _findClosingBrace(source, i + 2);
        if (close != -1) {
          final String content = source.substring(i + 2, close);
          final int colon = content.indexOf(':');
          final String indexText = colon == -1 ? content : content.substring(0, colon);
          final int? index = int.tryParse(indexText.trim());
          if (index == null) {
            final String name = indexText.trim();
            final String? value = variables[name];
            if (value != null) {
              out.write(value);
            } else if (colon != -1) {
              final _ParseResult inner =
                  _parse(content.substring(colon + 1), baseOffset: baseOffset + out.length, variables: variables);
              out.write(inner.text);
              stops.addAll(inner.stops);
            } else {
              out.write('\${$content}');
            }
            i = close + 1;
            continue;
          }
          final int start = baseOffset + out.length;
          if (colon == -1) {
            stops.add(SnippetTabStop(index: index, start: start, end: start));
          } else {
            final String placeholder = content.substring(colon + 1);
            final _ParseResult inner = _parse(placeholder, baseOffset: start);
            final int end = start + inner.text.length;
            stops.add(SnippetTabStop(index: index, start: start, end: end));
            stops.addAll(inner.stops);
            out.write(inner.text);
          }
          i = close + 1;
          continue;
        }
      } else if (next.codeUnitAt(0) >= 0x30 && next.codeUnitAt(0) <= 0x39) {
        int j = i + 1;
        while (j < source.length &&
            source.codeUnitAt(j) >= 0x30 &&
            source.codeUnitAt(j) <= 0x39) {
          j++;
        }
        final int index = int.parse(source.substring(i + 1, j));
        final int at = baseOffset + out.length;
        stops.add(SnippetTabStop(index: index, start: at, end: at));
        i = j;
        continue;
      } else if (_isVariableStart(next)) {
        int j = i + 1;
        while (j < source.length && _isVariablePart(source[j])) {
          j++;
        }
        final String name = source.substring(i + 1, j);
        final String? value = variables[name];
        out.write(value ?? source.substring(i, j));
        i = j;
        continue;
      }
    }
    out.write(ch);
    i++;
  }
  return _ParseResult(out.toString(), stops);
}

int _findClosingBrace(String source, int start) {
  int depth = 0;
  for (int i = start; i < source.length; i++) {
    if (source[i] == '\\') {
      i++;
      continue;
    }
    if (source[i] == '{') {
      depth++;
    } else if (source[i] == '}') {
      if (depth == 0) return i;
      depth--;
    }
  }
  return -1;
}

bool _isVariableStart(String ch) {
  final int c = ch.codeUnitAt(0);
  return (c >= 0x41 && c <= 0x5A) || c == 0x5F || (c >= 0x61 && c <= 0x7A);
}

bool _isVariablePart(String ch) {
  final int c = ch.codeUnitAt(0);
  return _isVariableStart(ch) || (c >= 0x30 && c <= 0x39);
}
