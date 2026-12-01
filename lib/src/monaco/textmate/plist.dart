// Port of vscode-textmate `src/plist.ts` @faa1ee7b (v9.4.0).
//
// A hand-written XML plist reader. Grammars ship as `.plist` (XML) or `.json`;
// Dart's `jsonDecode` covers the latter, but the former needs this.
//
// The parser is a single forward scan with a small state machine (`root` /
// `dict` / `array`), a key cursor, and two stacks. That shape is preserved
// exactly: it is what makes the parser "very fast" (one pass, no DOM) and it is
// also what makes its acceptance rules idiosyncratic — e.g. `<true/>` takes no
// value, and a `<key>` may only appear at dict level.
//
// `locationKeyName` is the debug-mode feature that records `{filename, line, char}`
// into each parsed dict under a magic key. It is implemented here because it is
// cheap (a branch in `advancePosBy`) and it is the only way `parseWithLocation`
// differs from `parsePLIST`.

/// 1:1: `ChCode`.
class _ChCode {
  const _ChCode._();

  static const int bom = 65279;
  static const int space = 32;
  static const int tab = 9;
  static const int carriageReturn = 13;
  static const int lineFeed = 10;
  static const int slash = 47;
  static const int lessThan = 60;
  static const int questionMark = 63;
  static const int exclamationMark = 33;
}

/// 1:1: `State`.
class _State {
  const _State._();

  static const int root = 0;
  static const int dict = 1;
  static const int arr = 2;
}

/// 1:1: `parseWithLocation`.
///
/// Parses [content] and records each dict's source position under
/// [locationKeyName] when that is non-null.
Object? parseWithLocation(
  String content,
  String? filename,
  String? locationKeyName,
) =>
    _parse(content, filename, locationKeyName);

/// 1:1: `parsePLIST`.
Object? parsePLIST(String content) => _parse(content, null, null);

/// 1:1: `_parse`.
///
/// The TS version nests every helper inside one function so they close over
/// `pos`/`line`/`char`/`cur`/`state`. Dart cannot forward-reference local
/// functions, so the equivalent lives in a private class with the same fields —
/// the control flow is line-for-line the same.
Object? _parse(String content, String? filename, String? locationKeyName) =>
    _PlistParser(content, filename, locationKeyName).parse();

/// 1:1: `IParsedTag`.
class _ParsedTag {
  const _ParsedTag(this.name, this.isClosed);

  final String name;
  final bool isClosed;
}

class _PlistParser {
  _PlistParser(this.content, this.filename, this.locationKeyName)
      : _len = content.length;

  final String content;
  final String? filename;
  final String? locationKeyName;
  final int _len;

  int pos = 0;
  int line = 1;
  int char = 0;
  int state = _State.root;
  Object? cur;
  final List<int> _stateStack = <int>[];
  final List<Object?> _objStack = <Object?>[];
  String? curKey;

  Object? parse() {
    // Skip UTF8 BOM.
    if (_len > 0 && content.codeUnitAt(0) == _ChCode.bom) {
      pos = 1;
    }

    while (pos < _len) {
      _skipWhitespace();
      if (pos >= _len) break;

      final int chCode = content.codeUnitAt(pos);
      _advancePosBy(1);
      if (chCode != _ChCode.lessThan) {
        return _fail('expected <');
      }

      if (pos >= _len) {
        return _fail('unexpected end of input');
      }

      final int peekChCode = content.codeUnitAt(pos);

      if (peekChCode == _ChCode.questionMark) {
        _advancePosBy(1);
        _advanceUntil('?>');
        continue;
      }

      if (peekChCode == _ChCode.exclamationMark) {
        _advancePosBy(1);

        if (_advanceIfStartsWith('--')) {
          _advanceUntil('-->');
          continue;
        }

        _advanceUntil('>');
        continue;
      }

      if (peekChCode == _ChCode.slash) {
        _advancePosBy(1);
        _skipWhitespace();

        if (_advanceIfStartsWith('plist')) {
          _advanceUntil('>');
          continue;
        }

        if (_advanceIfStartsWith('dict')) {
          _advanceUntil('>');
          _leaveDict();
          continue;
        }

        if (_advanceIfStartsWith('array')) {
          _advanceUntil('>');
          _leaveArray();
          continue;
        }

        return _fail('unexpected closed tag');
      }

      final _ParsedTag tag = _parseOpenTag();

      switch (tag.name) {
        case 'dict':
          _enterDict();
          if (tag.isClosed) _leaveDict();
          continue;

        case 'array':
          _enterArray();
          if (tag.isClosed) _leaveArray();
          continue;

        case 'key':
          _acceptKey(_parseTagValue(tag));
          continue;

        case 'string':
          _acceptString(_parseTagValue(tag));
          continue;

        case 'real':
          _acceptReal(_parseFloat(_parseTagValue(tag)));
          continue;

        case 'integer':
          _acceptInteger(_parseInt(_parseTagValue(tag)));
          continue;

        case 'date':
          _acceptDate(_parseTagValue(tag));
          continue;

        case 'data':
          _acceptData(_parseTagValue(tag));
          continue;

        case 'true':
          _parseTagValue(tag);
          _acceptBool(true);
          continue;

        case 'false':
          _parseTagValue(tag);
          _acceptBool(false);
          continue;
      }

      if (tag.name.startsWith('plist')) {
        continue;
      }

      return _fail('unexpected opened tag ${tag.name}');
    }

    return cur;
  }

  // ---------------------------------------------------------------------------
  // Position
  // ---------------------------------------------------------------------------

  /// 1:1: `advancePosBy`.
  ///
  /// The fast path (no location key) jumps straight ahead; the slow path walks
  /// characters to maintain `line`/`char`.
  void _advancePosBy(int by) {
    if (locationKeyName == null) {
      pos = pos + by;
    } else {
      while (by > 0) {
        final int chCode = pos < _len ? content.codeUnitAt(pos) : -1;
        if (chCode == _ChCode.lineFeed) {
          pos++;
          line++;
          char = 0;
        } else {
          pos++;
          char++;
        }
        by--;
      }
    }
  }

  /// 1:1: `advancePosTo`.
  void _advancePosTo(int to) {
    if (locationKeyName == null) {
      pos = to;
    } else {
      _advancePosBy(to - pos);
    }
  }

  /// 1:1: `skipWhitespace`.
  void _skipWhitespace() {
    while (pos < _len) {
      final int chCode = content.codeUnitAt(pos);
      if (chCode != _ChCode.space &&
          chCode != _ChCode.tab &&
          chCode != _ChCode.carriageReturn &&
          chCode != _ChCode.lineFeed) {
        break;
      }
      _advancePosBy(1);
    }
  }

  /// 1:1: `advanceIfStartsWith`.
  bool _advanceIfStartsWith(String str) {
    if (content.startsWith(str, pos)) {
      _advancePosBy(str.length);
      return true;
    }
    return false;
  }

  /// 1:1: `advanceUntil`.
  void _advanceUntil(String str) {
    final int nextOccurrence = content.indexOf(str, pos);
    if (nextOccurrence != -1) {
      _advancePosTo(nextOccurrence + str.length);
    } else {
      // EOF.
      _advancePosTo(_len);
    }
  }

  /// 1:1: `captureUntil`.
  String _captureUntil(String str) {
    final int nextOccurrence = content.indexOf(str, pos);
    if (nextOccurrence != -1) {
      final String r = content.substring(pos, nextOccurrence);
      _advancePosTo(nextOccurrence + str.length);
      return r;
    } else {
      // EOF.
      final String r = content.substring(pos);
      _advancePosTo(_len);
      return r;
    }
  }

  // ---------------------------------------------------------------------------
  // State stack
  // ---------------------------------------------------------------------------

  /// 1:1: `pushState`.
  void _pushState(int newState, Object? newCur) {
    _stateStack.add(state);
    _objStack.add(cur);
    state = newState;
    cur = newCur;
  }

  /// 1:1: `popState`.
  void _popState() {
    if (_stateStack.isEmpty) {
      _fail('illegal state stack');
      return;
    }
    state = _stateStack.removeLast();
    cur = _objStack.removeLast();
  }

  /// 1:1: `fail`.
  Object? _fail(String msg) {
    final String tail = content.substring(
      pos,
      pos + 50 > _len ? _len : pos + 50,
    );
    throw StateError('Near offset $pos: $msg ~~~$tail~~~');
  }

  /// 1:1: the `{filename, line, char}` literal, inserted under
  /// [locationKeyName] when debug locations are enabled.
  Map<String, Object?>? _location() {
    if (locationKeyName == null) return null;
    return <String, Object?>{
      'filename': filename,
      'line': line,
      'char': char,
    };
  }

  // ---------------------------------------------------------------------------
  // Container transitions
  // ---------------------------------------------------------------------------

  /// 1:1: `dictState.enterDict` + `arrState.enterDict` + the root branch.
  void _enterDict() {
    if (state == _State.dict) {
      if (curKey == null) {
        _fail('missing <key>');
        return;
      }
      final Map<String, Object?> newDict = <String, Object?>{};
      final Map<String, Object?>? loc = _location();
      if (loc != null) newDict[locationKeyName!] = loc;
      (cur! as Map<String, Object?>)[curKey!] = newDict;
      curKey = null;
      _pushState(_State.dict, newDict);
    } else if (state == _State.arr) {
      final Map<String, Object?> newDict = <String, Object?>{};
      final Map<String, Object?>? loc = _location();
      if (loc != null) newDict[locationKeyName!] = loc;
      (cur! as List<Object?>).add(newDict);
      _pushState(_State.dict, newDict);
    } else {
      // ROOT_STATE: the top-level object is the dict itself.
      final Map<String, Object?> root = <String, Object?>{};
      final Map<String, Object?>? loc = _location();
      if (loc != null) root[locationKeyName!] = loc;
      cur = root;
      _pushState(_State.dict, cur);
    }
  }

  /// 1:1: `leaveDict`.
  void _leaveDict() {
    if (state == _State.dict) {
      _popState();
    } else if (state == _State.arr) {
      _fail('unexpected </dict>');
    } else {
      _fail('unexpected </dict>');
    }
  }

  /// 1:1: `enterArray`.
  void _enterArray() {
    if (state == _State.dict) {
      if (curKey == null) {
        _fail('missing <key>');
        return;
      }
      final List<Object?> newArr = <Object?>[];
      (cur! as Map<String, Object?>)[curKey!] = newArr;
      curKey = null;
      _pushState(_State.arr, newArr);
    } else if (state == _State.arr) {
      final List<Object?> newArr = <Object?>[];
      (cur! as List<Object?>).add(newArr);
      _pushState(_State.arr, newArr);
    } else {
      // ROOT_STATE.
      cur = <Object?>[];
      _pushState(_State.arr, cur);
    }
  }

  /// 1:1: `leaveArray`.
  void _leaveArray() {
    if (state == _State.dict) {
      _fail('unexpected </array>');
    } else if (state == _State.arr) {
      _popState();
    } else {
      _fail('unexpected </array>');
    }
  }

  // ---------------------------------------------------------------------------
  // Value acceptance
  //
  // All six acceptors share one body differing only in the value's static type;
  // TS repeats it six times. One `_accept` keeps the state rules in a single
  // place — the contract is "dict needs a pending key, array appends, root
  // replaces" for every value kind.
  // ---------------------------------------------------------------------------

  void _accept(Object? val) {
    if (state == _State.dict) {
      if (curKey == null) {
        _fail('missing <key>');
        return;
      }
      (cur! as Map<String, Object?>)[curKey!] = val;
      curKey = null;
    } else if (state == _State.arr) {
      (cur! as List<Object?>).add(val);
    } else {
      // ROOT_STATE.
      cur = val;
    }
  }

  /// 1:1: `acceptKey`.
  void _acceptKey(String val) {
    if (state == _State.dict) {
      if (curKey != null) {
        _fail('too many <key>');
        return;
      }
      curKey = val;
    } else if (state == _State.arr) {
      _fail('unexpected <key>');
    } else {
      _fail('unexpected <key>');
    }
  }

  /// 1:1: `acceptString`.
  void _acceptString(String val) => _accept(val);

  /// 1:1: `acceptReal` — rejects NaN before storing.
  void _acceptReal(double val) {
    if (val.isNaN) {
      _fail('cannot parse float');
      return;
    }
    _accept(val);
  }

  /// 1:1: `acceptInteger` — rejects NaN before storing.
  void _acceptInteger(int? val) {
    // Dart's `int.parse` throws instead of yielding NaN, so the null check here
    // stands in for the TS `isNaN` test.
    if (val == null) {
      _fail('cannot parse integer');
      return;
    }
    _accept(val);
  }

  /// 1:1: `acceptDate`.
  ///
  /// TS stores a `Date`. Grammars never read dates, so the ISO string is stored
  /// as-is — the observable difference is a `String` where TS has a `Date`, and no
  /// consumer in this port looks at it.
  void _acceptDate(String val) => _accept(val);

  /// 1:1: `acceptData` — TS keeps the raw base64 text unchanged.
  void _acceptData(String val) => _accept(val);

  /// 1:1: `acceptBool`.
  void _acceptBool(bool val) => _accept(val);

  // ---------------------------------------------------------------------------
  // Tags and escaping
  // ---------------------------------------------------------------------------

  /// 1:1: the four `escapeVal` replacements.
  static final RegExp _decimalEntity = RegExp(r'&#([0-9]+);');
  static final RegExp _hexEntity = RegExp(r'&#x([0-9a-f]+);');
  static final RegExp _namedEntity = RegExp(r'&amp;|&lt;|&gt;|&quot;|&apos;');

  /// 1:1: `escapeVal`.
  static String _escapeVal(String str) {
    String out = str.replaceAllMapped(_decimalEntity, (Match m) {
      return String.fromCharCode(int.parse(m.group(1)!, radix: 10));
    });
    out = out.replaceAllMapped(_hexEntity, (Match m) {
      return String.fromCharCode(int.parse(m.group(1)!, radix: 16));
    });
    return out.replaceAllMapped(_namedEntity, (Match m) {
      switch (m.group(0)!) {
        case '&amp;':
          return '&';
        case '&lt;':
          return '<';
        case '&gt;':
          return '>';
        case '&quot;':
          return '"';
        case '&apos;':
          return "'";
      }
      return m.group(0)!;
    });
  }

  /// 1:1: `parseOpenTag`.
  _ParsedTag _parseOpenTag() {
    String r = _captureUntil('>');
    bool isClosed = false;
    if (r.isNotEmpty && r.codeUnitAt(r.length - 1) == _ChCode.slash) {
      isClosed = true;
      r = r.substring(0, r.length - 1);
    }
    return _ParsedTag(r.trim(), isClosed);
  }

  /// 1:1: `parseTagValue`.
  String _parseTagValue(_ParsedTag tag) {
    if (tag.isClosed) return '';
    final String val = _captureUntil('</');
    _advanceUntil('>');
    return _escapeVal(val);
  }

  /// JS `parseFloat` semantics: leading numeric prefix, NaN when there is none.
  static double _parseFloat(String value) {
    final RegExpMatch? m =
        RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?').firstMatch(value);
    if (m == null) return double.nan;
    return double.tryParse(m.group(0)!) ?? double.nan;
  }

  /// JS `parseInt(_, 10)` semantics: leading integer prefix, null when there is
  /// none (Dart's `int.tryParse` rejects trailing junk, JS does not).
  static int? _parseInt(String value) {
    final RegExpMatch? m = RegExp(r'^[+-]?\d+').firstMatch(value);
    if (m == null) return null;
    return int.tryParse(m.group(0)!);
  }
}
