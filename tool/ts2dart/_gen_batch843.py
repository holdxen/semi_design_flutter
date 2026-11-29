#!/usr/bin/env python3
"""Generate pieceTreeTextBuffer.test.dart from batch843_truth.json (record-replay)."""
import json, os

ROOT = os.path.dirname(os.path.abspath(__file__))
TRUTH = os.path.join(ROOT, 'batch843_truth.json')
OUT = os.path.join(ROOT, '..', '..',
                   'lib/src/monaco/editor/test/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.test.dart')


def dart(v):
    if v is None:
        return 'null'
    if v is True:
        return 'true'
    if v is False:
        return 'false'
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        return repr(v) if not v.is_integer() else str(int(v))
    if isinstance(v, str):
        out = '"'
        for ch in v:
            if ch == '\\':
                out += '\\\\'
            elif ch == '"':
                out += '\\"'
            elif ch == '$':
                out += '\\$'
            elif ch == '\n':
                out += '\\n'
            elif ch == '\r':
                out += '\\r'
            elif ch == '\t':
                out += '\\t'
            else:
                out += ch
        return out + '"'
    if isinstance(v, list):
        return '<Object?>[' + ', '.join(dart(x) for x in v) + ']'
    if isinstance(v, dict):
        return '<String, Object?>{' + ', '.join(dart(k) + ': ' + dart(x) for k, x in v.items()) + '}'
    raise TypeError(type(v))


HEADER = r'''// ---------------------------------------------------------------------------
// Generated 1:1 from vscode/src/vs/editor/test/common/model/pieceTreeTextBuffer/
//   pieceTreeTextBuffer.test.ts @bfbf12b (batch843, record-replay).
// Do not edit by hand — regenerate with tool/ts2dart/_gen_batch843.py.
//
// The official test bodies are imperative buffer scripts. They were executed
// against the REAL TypeScript PieceTreeTextBuffer, recording every test-visible
// buffer/tree method call ([target, method, args, result]). `runAll()` rebuilds
// each buffer from the recorded chunks and replays the exact same calls on the
// ported Dart PieceTreeTextBuffer, comparing every return value 1:1.
//
// Skipped suites (see batch843 truth `skipped`): `random is unsupervised`
// (Math.random), `snapshot` + `chunk based search` (TextModel snapshots / search
// internals), `search offset cache`.
// ---------------------------------------------------------------------------

import 'dart:convert' show jsonEncode;

import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show Range;
import '../../../../common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.dart'
    show PieceTreeTextBuffer;
import '../../../../common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.dart'
    show PieceTreeTextBufferBuilder;

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is num || v is String || v is bool) return v;
  if (v is Position) return <Object?>['P', v.lineNumber, v.column];
  if (v is Range) {
    return <Object?>[
      'R', v.startLineNumber, v.startColumn, v.endLineNumber, v.endColumn,
    ];
  }
  if (v is List) return v.map(_norm).toList();
  return v.toString();
}

Object? _fromNorm(Object? v) {
  if (v is List) {
    if (v.isNotEmpty && v[0] == 'P') {
      return Position(v[1] as int, v[2] as int);
    }
    if (v.isNotEmpty && v[0] == 'R') {
      return Range(v[1] as int, v[2] as int, v[3] as int, v[4] as int);
    }
    return v.map(_fromNorm).toList();
  }
  return v;
}

Object? _call(Object target, String m, List<Object?> args) {
  final dynamic d = target;
  switch (m) {
    case 'insert':
      if (args.length > 2) {
        d.insert(args[0] as int, args[1] as String, args[2] as bool);
      } else {
        d.insert(args[0] as int, args[1] as String);
      }
      return null;
    case 'delete':
      d.delete(args[0] as int, args[1] as int);
      return null;
    case 'getLinesRawContent':
      return d.getLinesRawContent();
    case 'getLineRawContent':
      return args.length > 1
          ? d.getLineRawContent(args[0] as int, args[1] as int)
          : d.getLineRawContent(args[0] as int);
    case 'getPositionAt':
      return d.getPositionAt(args[0] as int);
    case 'getOffsetAt':
      return d.getOffsetAt(args[0] as int, args[1] as int);
    case 'getLineCount':
      return d.getLineCount();
    case 'getLineContent':
      return d.getLineContent(args[0] as int);
    case 'getLinesContent':
      return d.getLinesContent();
    case 'getLineCharCode':
      return d.getLineCharCode(args[0] as int, args[1] as int);
    case 'getValueInRange':
      return d.getValueInRange(args[0] as Range);
    case 'getNearestChunk':
      return d.getNearestChunk(args[0] as int);
    case 'getEOL':
      return d.getEOL();
    case 'getLineLength':
      return d.getLineLength(args[0] as int);
    default:
      throw StateError('unknown buffer method: $m');
  }
}

List<Object?> _runTrace(List<Object?> events) {
  final Map<int, PieceTreeTextBuffer> buffers = <int, PieceTreeTextBuffer>{};
  final Map<int, Object> trees = <int, Object>{};
  final List<Object?> actual = <Object?>[];
  for (final Object? raw in events) {
    final List<Object?> e = raw as List<Object?>;
    if (e[0] == 'new') {
      final List<String> chunks = (e[3] as List).cast<String>();
      final bool normalizeEOL = e[4] as bool;
      final int defaultEOL = e[5] as int;
      final builder = PieceTreeTextBufferBuilder();
      for (final String c in chunks) {
        builder.acceptChunk(c);
      }
      final factory = builder.finish(normalizeEOL);
      final PieceTreeTextBuffer buffer =
          factory.create(defaultEOL).textBuffer as PieceTreeTextBuffer;
      buffers[e[1] as int] = buffer;
      trees[e[2] as int] = buffer.getPieceTree();
      actual.add(<Object?>['new', buffer.getPieceTree().getEOL()]);
    } else {
      final String kind = e[0] as String;
      final int id = e[1] as int;
      final String m = e[2] as String;
      final List<Object?> args = (e[3] as List).map(_fromNorm).toList();
      final Object target = kind == 'b' ? buffers[id]! : trees[id]!;
      actual.add(<Object?>[m, _norm(_call(target, m, args))]);
    }
  }
  return actual;
}

List<Object?> _expectedFromEvent(Object? raw) {
  final List<Object?> e = raw as List<Object?>;
  if (e[0] == 'new') return <Object?>['new', e[6]];
  return <Object?>[e[2], e[4]];
}

final List<String> mismatches = <String>[];

void runAll() {
  mismatches.clear();
  cases.forEach((String name, List<Object?> events) {
    final List<Object?> actual = _runTrace(events);
    for (int i = 0; i < events.length; i++) {
      final List<Object?> exp = _expectedFromEvent(events[i]);
      final List<Object?> act = actual[i] as List<Object?>;
      if (jsonEncode(act) != jsonEncode(exp)) {
        mismatches.add('$name [$i]: expected ${jsonEncode(exp)} got ${jsonEncode(act)}');
      }
    }
  });
}

'''


def main():
    truth = json.load(open(TRUTH))
    lines = [HEADER]
    lines.append('final Map<String, List<Object?>> cases = <String, List<Object?>>{\n')
    for name, events in truth['cases']:
        lines.append('  %s: <Object?>[\n' % dart(name))
        for ev in events:
            lines.append('    %s,\n' % dart(ev))
        lines.append('  ],\n')
    lines.append('};\n')
    with open(OUT, 'w') as f:
        f.write(''.join(lines))
    n = sum(len(e) for _, e in truth['cases'])
    print('wrote', OUT, '| cases:', len(truth['cases']), '| events:', n)


if __name__ == '__main__':
    main()
