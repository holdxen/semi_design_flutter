// Replay test for batch798: modelEditOperation.test.ts (test-file port).
// Mirrors tool/ts2dart/_batch798_truth.cjs: a fake TextModel with line-based
// single-edit application and inverse-edit computation drives the 1:1-translated
// 8 cases; assertion sequences and applyEdits payloads are compared against
// JSON produced from the real TS test body.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/model_edit_operation.test.dart'
    as sut;

class _Env {
  final List<Object?> asserts = <Object?>[];
  final List<Object?> applyEdits = <Object?>[];
}

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is String || v is num || v is bool) return v;
  if (v is List) return v.map(_norm).toList();
  if (v is Map<String, Object?>) {
    final Map<String, Object?> out = <String, Object?>{};
    final List<String> keys = v.keys.toList()..sort();
    for (final String k in keys) {
      final Object? val = v[k];
      if (val is Function) continue;
      out[k] = _norm(val);
    }
    return out;
  }
  return v.toString();
}

class _FakeModel {
  _FakeModel(String text)
      : lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

  List<String> lines;

  int get lineCount => lines.length;
  String lineContent(int n) => n >= 1 && n <= lines.length ? lines[n - 1] : '';

  int _abs(int line, int col) {
    int off = 0;
    for (int i = 0; i < line - 1; i++) {
      off += lines[i].length + 1;
    }
    return off + (col - 1);
  }

  List<sut.SingleEditOp> applyEdits(
      _Env env, List<sut.SingleEditOp> edits, bool computeInverse) {
    env.applyEdits.add(_norm(edits.map((sut.SingleEditOp e) => <String, Object?>{
          'range': <String, Object?>{
            'startLineNumber': e.range.sl,
            'startColumn': e.range.sc,
            'endLineNumber': e.range.el,
            'endColumn': e.range.ec,
          },
          'text': e.text,
          'forceMoveMarkers': e.forceMoveMarkers || false,
        }).toList()));
    final List<sut.SingleEditOp> inverses = <sut.SingleEditOp>[];
    for (final sut.SingleEditOp edit in edits) {
      final String text = lines.join('\n');
      final int s0 = _abs(edit.range.sl, edit.range.sc);
      final int e0 = _abs(edit.range.el, edit.range.ec);
      final int start = s0 < e0 ? s0 : e0;
      final int end = s0 < e0 ? e0 : s0;
      final String oldText = text.substring(start, end);
      lines = (text.substring(0, start) + (edit.text) + text.substring(end)).split('\n');

      final int newLen = edit.text.length;
      final String joined = lines.join('\n');
      int line = 1, col = 1;
      for (int i = 0; i < start; i++) {
        if (joined[i] == '\n') {
          line++;
          col = 1;
        } else {
          col++;
        }
      }
      int el = line, ec = col;
      final int invEnd = start + newLen;
      for (int i = start; i < invEnd && i < joined.length; i++) {
        if (joined[i] == '\n') {
          el++;
          ec = 1;
        } else {
          ec++;
        }
      }
      inverses.add(sut.SingleEditOp(
          sut.RangeCarrier(line, col, el, ec), oldText, edit.forceMoveMarkers || false));
    }
    return inverses;
  }
}

sut.ModelEditOperationEnvironment _build(_Env env) {
  return sut.ModelEditOperationEnvironment(
    createTextModel: (String text) => _FakeModel(text),
    disposeModel: (Object model) {},
    applyEdits: (Object model, List<sut.SingleEditOp> edits, bool ci) =>
        (model as _FakeModel).applyEdits(env, edits, ci),
    getLineCount: (Object model) => (model as _FakeModel).lineCount,
    getLineContent: (Object model, int n) => (model as _FakeModel).lineContent(n),
    range: (int sl, int sc, int el, int ec) => sut.RangeCarrier(sl, sc, el, ec),
    strictEqual: (Object? actual, Object? expected) =>
        env.asserts.add(<Object?>['strictEqual', _norm(actual), _norm(expected)]),
    deepStrictEqual: (Object? actual, Object? expected) =>
        env.asserts.add(<Object?>['deepStrictEqual', _norm(actual), _norm(expected)]),
  );
}

Object? _runCase(String name) {
  final _Env env = _Env();
  sut.configureModelEditOperation(_build(env));
  sut.runCase(name);
  return <String, Object?>{
    'asserts': env.asserts,
    'applyEdits': env.applyEdits,
  };
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch798_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = pair[1];
  }

  group('batch798 replay', () {
    for (final String name in byName.keys) {
      test(name, () {
        expect(_runCase(name), equals(byName[name]), reason: name);
      });
    }
  });
}
