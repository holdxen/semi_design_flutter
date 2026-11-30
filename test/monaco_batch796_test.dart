// Replay test for batch796: editableTextModelTestUtils.ts (utility port).
// Mirrors tool/ts2dart/_batch796_truth.cjs: fake TextModel / MirrorTextModel
// with standard \r\n-aware line mapping drives the 1:1-translated helper
// functions; assertion sequences and applyEdits round-trip are compared
// against JSON produced from the real TS source.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/editable_text_model_test_utils.dart'
    as sut;

class _Env {
  final List<Object?> asserts = <Object?>[];
  final List<Object?> warns = <Object?>[];
  final List<Object?> info = <Object?>[];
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

sut.PositionCarrier _toPos(String text, int offset) {
  int line = 1, column = 1;
  bool prevCR = false;
  for (int i = 0; i <= offset && i <= text.length; i++) {
    if (i == offset) {
      return sut.PositionCarrier(line, column + (prevCR ? -1 : 0));
    }
    final String ch = text[i];
    if (ch == '\n') {
      line++;
      column = 1;
    } else {
      column++;
    }
    prevCR = ch == '\r';
  }
  return sut.PositionCarrier(line, column);
}

int _toOffset(String text, sut.PositionCarrier pos) {
  int line = 1, column = 1, offset = 0;
  bool prevCR = false;
  while (offset <= text.length) {
    final sut.PositionCarrier cur =
        sut.PositionCarrier(line, column + (prevCR ? -1 : 0));
    if (cur.lineNumber == pos.lineNumber && cur.column == pos.column) {
      return offset + (prevCR ? -1 : 0);
    }
    if (offset == text.length) break;
    final String ch = text[offset];
    if (ch == '\n') {
      line++;
      column = 1;
    } else {
      column++;
    }
    prevCR = ch == '\r';
    offset++;
  }
  return -1;
}

class _FakeModel {
  _FakeModel(this.env, this.text);
  final _Env env;
  final String text;
  int versionId = 1;
  int eol = 0;
  final List<void Function(Object)> listeners = <void Function(Object)>[];

  String getValue(int eolPref) {
    if (eolPref == 2) return text.replaceAll(RegExp(r'\r?\n'), '\r\n');
    if (eolPref == 1) return text.replaceAll('\r\n', '\n');
    return text;
  }

  List<sut.SingleEditOperation> applyEdits(
      List<sut.SingleEditOperation> edits, bool computeInverse) {
    env.info.add(<Object?>[
      'applyEdits',
      edits
          .map((sut.SingleEditOperation e) => <String, Object?>{
                'range': _norm(e.range),
                'text': e.text,
                'forceMoveMarkers': e.forceMoveMarkers || false,
              })
          .toList(),
      computeInverse,
    ]);
    versionId++;
    return edits
        .map((sut.SingleEditOperation e) => sut.SingleEditOperation(
            e.range, e.text, e.forceMoveMarkers || false))
        .toList();
  }
}

class _FakeMirror {
  _FakeMirror(this.text, this.version);
  String text;
  int version;
}

sut.EditableTextModelTestEnvironment _build(_Env env) =>
    sut.EditableTextModelTestEnvironment(
      createTextModel: (String text) => _FakeModel(env, text),
      getText: (Object model, int eol) => (model as _FakeModel).getValue(eol),
      getPositionAt: (Object model, int offset) =>
          _toPos((model as _FakeModel).text, offset),
      getOffsetAt: (Object model, sut.PositionCarrier position) =>
          _toOffset((model as _FakeModel).text, position),
      setEOL: (Object model, int eol) => (model as _FakeModel).eol = eol,
      applyEdits: (Object model, List<sut.SingleEditOperation> edits,
              bool computeInverse) =>
          (model as _FakeModel).applyEdits(edits, computeInverse),
      getLinesContent: (Object model) =>
          (model as _FakeModel).getValue(1).split('\n'),
      getEOL: (Object model) =>
          (model as _FakeModel).eol == 0 ? '\n' : '\r\n',
      getVersionId: (Object model) => (model as _FakeModel).versionId,
      onDidChangeContent: (Object model, void Function(Object e) listener) {
        (model as _FakeModel).listeners.add(listener);
        return Object();
      },
      newMirrorModel: (Object? parent, List<String> lines, Object eol, int versionId) {
        final String sep = eol as String;
        return _FakeMirror(lines.join(sep), versionId);
      },
      mirrorGetText: (Object mirror) => (mirror as _FakeMirror).text,
      mirrorVersion: (Object mirror) => (mirror as _FakeMirror).version,
      mirrorOnEvents: (Object mirror, Object e) {
        final _FakeMirror m = mirror as _FakeMirror;
        final Map<String, Object?> map = e as Map<String, Object?>;
        m.version = map['versionId'] as int;
      },
      dispose: (Object obj) {},
      strictEqual: (Object? actual, Object? expected, String msg) => env.asserts
          .add(<Object?>['strictEqual', _norm(actual), _norm(expected), msg]),
      deepStrictEqual: (Object? actual, Object? expected) => env.asserts
          .add(<Object?>['deepStrictEqual', _norm(actual), _norm(expected)]),
      warn: (String msg) => env.warns.add(msg),
    );

Object? _runCase(String name) {
  final _Env env = _Env();
  sut.configureEditableTextModelTest(_build(env));
  if (name == 'assertSyncedModels') {
    sut.assertSyncedModels('a\r\nb\nc', (Object model, void Function() assertMirrorModels) {
      assertMirrorModels();
    });
    return <String, Object?>{
      'assertCount': env.asserts.length,
      'asserts': env.asserts,
      'warns': env.warns,
    };
  }
  final Object rangeA = <String, Object?>{
    'startLineNumber': 1,
    'startColumn': 1,
    'endLineNumber': 1,
    'endColumn': 2,
  };
  sut.testApplyEditsWithSyncedModels(
    <String>['abc', 'def'],
    <sut.SingleEditOperation>[
      sut.SingleEditOperation(rangeA, 'X', true),
    ],
    <String>['Xbc', 'def'],
  );
  return <String, Object?>{
    'assertCount': env.asserts.length,
    'applyEdits': env.info,
    'asserts': env.asserts,
  };
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch796_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = pair[1];
  }

  group('batch796 replay', () {
    for (final String name in byName.keys) {
      test(name, () {
        expect(_runCase(name), equals(byName[name]), reason: name);
      });
    }
  });
}
