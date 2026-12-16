class SnippetTabStop {
  const SnippetTabStop({
    required this.index,
    required this.start,
    required this.end,
    this.choices = const <String>[],
  });

  final int index;
  final int start;
  final int end;

  /// The available options for a choice placeholder, in source order.
  final List<String> choices;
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

  /// Parses Monaco-style tab stops, placeholders, choices, and variables.
  ///
  /// Variables use the supplied value verbatim, including an empty string.
  /// If a variable is absent, its default is parsed as a snippet; without a
  /// default, its original spelling is kept as text. Transforms are not
  /// evaluated.
  static Snippet parse(
    String source, {
    Map<String, String> variables = const <String, String>{},
  }) {
    final List<_Part> parts = _Parser(source).parse();
    return _Renderer(variables).render(parts);
  }
}

sealed class _Part {
  const _Part();
}

class _Text extends _Part {
  const _Text(this.value);

  final String value;
}

class _Stop extends _Part {
  const _Stop(
    this.index, {
    this.children = const <_Part>[],
    this.choices = const <String>[],
  });

  final int index;
  final List<_Part> children;
  final List<String> choices;
}

class _Variable extends _Part {
  const _Variable(this.name, this.spelling, [this.children]);

  final String name;
  final String spelling;
  final List<_Part>? children;
}

class _Parser {
  _Parser(this.source);

  final String source;
  int _offset = 0;

  List<_Part> parse({bool inDefault = false}) {
    final List<_Part> parts = <_Part>[];
    final StringBuffer text = StringBuffer();

    while (_offset < source.length) {
      final String char = source[_offset];
      if (inDefault && char == '}') break;
      if (char == '\\' && _offset + 1 < source.length) {
        final String escaped = source[_offset + 1];
        if (escaped == r'$' || escaped == '}' || escaped == '\\') {
          text.write(escaped);
          _offset += 2;
          continue;
        }
      }
      if (char == r'$') {
        final List<_Part>? expression = _expression();
        if (expression != null) {
          if (text.isNotEmpty) {
            parts.add(_Text(text.toString()));
            text.clear();
          }
          parts.addAll(expression);
          continue;
        }
      }
      text.write(char);
      _offset++;
    }
    if (text.isNotEmpty) parts.add(_Text(text.toString()));
    return parts;
  }

  List<_Part>? _expression() {
    final int start = _offset;
    int end = start + 1;
    final bool braced = end < source.length && source[end] == '{';
    if (braced) end++;
    if (end >= source.length) return null;

    final int identifierStart = end;
    final bool isStop = _isDigit(source.codeUnitAt(end));
    if (!isStop && !_isNameStart(source.codeUnitAt(end))) return null;
    do {
      end++;
    } while (end < source.length &&
        (_isDigit(source.codeUnitAt(end)) ||
            (!isStop && _isNameStart(source.codeUnitAt(end)))));
    final String identifier = source.substring(identifierStart, end);
    final int? index = isStop ? int.tryParse(identifier) : null;
    if (isStop && index == null) return null;

    if (!braced || (end < source.length && source[end] == '}')) {
      _offset = braced ? end + 1 : end;
      return <_Part>[
        if (index != null)
          _Stop(index)
        else
          _Variable(identifier, source.substring(start, _offset)),
      ];
    }
    if (end >= source.length) return null;

    switch (source[end]) {
      case ':':
        _offset = end + 1;
        final List<_Part> children = parse(inDefault: true);
        if (_offset == source.length) {
          // Like VS Code, keep an unterminated default's prefix and any
          // expressions parsed inside it.
          return <_Part>[_Text(source.substring(start, end + 1)), ...children];
        }
        _offset++;
        return <_Part>[
          if (index != null)
            _Stop(index, children: children)
          else
            _Variable(identifier, source.substring(start, _offset), children),
        ];
      case '|':
        if (index == null || index == 0) return null;
        final List<String>? choices = _choices(end + 1);
        if (choices == null) return null;
        return <_Part>[
          _Stop(
            index,
            children: <_Part>[_Text(choices.first)],
            choices: choices,
          ),
        ];
      case '/':
        final int? transformEnd = _transformEnd(end + 1);
        if (transformEnd == null) return null;
        // Leave unsupported transforms literal, including references in their
        // format strings.
        _offset = transformEnd;
        return <_Part>[_Text(source.substring(start, _offset))];
      default:
        return null;
    }
  }

  List<String>? _choices(int cursor) {
    final List<String> choices = <String>[];
    final StringBuffer choice = StringBuffer();
    for (; cursor < source.length; cursor++) {
      final String char = source[cursor];
      if (char == '\\' && cursor + 1 < source.length) {
        final String next = source[cursor + 1];
        if (next == ',' || next == '|' || next == '\\') {
          choice.write(next);
          cursor++;
          continue;
        }
      }
      if (char == ',' || char == '|') {
        if (choice.isEmpty) return null;
        choices.add(choice.toString());
        choice.clear();
        if (char == '|') {
          if (cursor + 1 >= source.length || source[cursor + 1] != '}') {
            return null;
          }
          _offset = cursor + 2;
          return List<String>.unmodifiable(choices);
        }
      } else {
        choice.write(char);
      }
    }
    return null;
  }

  int? _transformEnd(int cursor) {
    // Scan the regex and format delimiters without interpreting either.
    int section = 0;
    int formatDepth = 0;
    for (; cursor < source.length; cursor++) {
      final String char = source[cursor];
      if (char == '\\' && section < 2) {
        cursor++;
      } else if (section == 2) {
        if (char == '}') return cursor + 1;
      } else if (section == 1 &&
          char == r'$' &&
          cursor + 1 < source.length &&
          source[cursor + 1] == '{') {
        formatDepth++;
        cursor++;
      } else if (section == 1 && char == '}' && formatDepth > 0) {
        formatDepth--;
      } else if (char == '/' && formatDepth == 0) {
        section++;
      }
    }
    return null;
  }
}

class _Renderer {
  _Renderer(this.variables);

  final Map<String, String> variables;
  final Map<int, _Stop> _defaults = <int, _Stop>{};
  final Set<int> _active = <int>{};
  final StringBuffer _out = StringBuffer();
  final List<SnippetTabStop> _stops = <SnippetTabStop>[];

  Snippet render(List<_Part> parts) {
    _collectDefaults(parts);
    _renderParts(parts);
    return Snippet(text: _out.toString(), tabStops: _stops);
  }

  void _collectDefaults(List<_Part> parts) {
    for (final _Part part in parts) {
      switch (part) {
        case _Stop():
          if (part.index != 0 && part.children.isNotEmpty) {
            _defaults.putIfAbsent(part.index, () => part);
          }
          _collectDefaults(part.children);
        case _Variable(:final children?):
          _collectDefaults(children);
        default:
          break;
      }
    }
  }

  void _renderParts(List<_Part> parts) {
    for (final _Part part in parts) {
      switch (part) {
        case _Text():
          _out.write(part.value);
        case _Variable():
          final String? value = variables[part.name];
          final List<_Part>? children = part.children;
          if (value != null) {
            _out.write(value);
          } else if (children != null) {
            _renderParts(children);
          } else {
            _out.write(part.spelling);
          }
        case _Stop():
          _renderStop(part);
      }
    }
  }

  void _renderStop(_Stop stop) {
    final int index = stop.index;
    final _Stop definition = _defaults[index] ?? stop;
    final int start = _out.length;
    final int slot = _stops.length;
    // Reserve the enclosing range before emitting any nested ranges.
    _stops.add(SnippetTabStop(index: index, start: start, end: start));
    if (_active.add(index)) {
      _renderParts(definition.children);
      _active.remove(index);
    }
    _stops[slot] = SnippetTabStop(
      index: index,
      start: start,
      end: _out.length,
      choices: definition.choices,
    );
  }
}

bool _isDigit(int char) => char >= 0x30 && char <= 0x39;

bool _isNameStart(int char) =>
    (char >= 0x41 && char <= 0x5A) ||
    char == 0x5F ||
    (char >= 0x61 && char <= 0x7A);
