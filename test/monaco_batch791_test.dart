// Replay test for batch791: testTextModel.ts.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/test_text_model.dart'
    as sut;

class _Env {
  _Env();
  final List<Object?> journal = <Object?>[];

  sut.ITextModelCreationOptions defaultOptions() => sut.ITextModelCreationOptions(
        tabSize: 4,
        indentSize: 4,
        insertSpaces: true,
        detectIndentation: true,
        trimAutoWhitespace: true,
        defaultEOL: sut.DefaultEndOfLine.LF,
        isForSimpleWidget: false,
        largeFileOptimizations: true,
        bracketPairColorizationOptions: sut.BracketPairColorizationOptions(
          enabled: true,
          independentColorPoolPerBracketType: false,
        ),
      );

  sut.TestTextModelEnvironment build() => sut.TestTextModelEnvironment(
        newDisposableStore: () => Object(),
        registerDisposable: (Object model, Object disposable) {},
        dispose: (Object obj) {
          journal.add(<Object?>['modelDispose']);
        },
        createServices: (Object disposables, List<Object> services) {
          journal.add(<Object?>['createServices', services.length]);
          return Object();
        },
        createInstance: (Object insta, Object type, Object text, String languageId,
            Object options, Object? uri) {
          journal.add(<Object?>[
            'createInstance',
            text,
            languageId,
            _norm(options),
            _norm(uri),
          ]);
          return <String, Object?>{'name': 'TestTextModel'};
        },
        defaultOptions: defaultOptions,
        plaintextLanguageId: 'plaintext',
        servicePairs: List<Object>.generate(15, (int i) => i),
      );
}

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is String || v is num || v is bool) return v;
  if (v is List) return v.map((Object? e) => _norm(e)).toList();
  if (v is Map<String, Object?>) {
    return v.map((String k, Object? value) => MapEntry<String, Object?>(k, _norm(value)));
  }
  if (v is sut.ITextModelCreationOptions) return _norm(v.toJson());
  return v.toString();
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch791_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = pair[1];
  }

  Map<String, Object?> replay(Object? value, _Env e) => <String, Object?>{
        'journal': e.journal,
        'result': _norm(value),
      };

  sut.ITextModelCreationOptions makeEnv() {
    final _Env e = _Env();
    sut.testTextModelEnvironment = e.build();
    return e.defaultOptions();
  }

  group('batch791 replay', () {
    test('resolve_default', () {
      makeEnv();
      // Compare result payload only (journal is empty for pure resolve).
      final _Env e = _Env();
      sut.testTextModelEnvironment = e.build();
      final sut.ITextModelCreationOptions opts =
          sut.resolveOptions(sut.IRelaxedTextModelCreationOptions());
      expect(<String, Object?>{'result': _norm(opts)},
          <String, Object?>{'result': (byName['resolve_default'] as Map<String, Object?>)['result']});
    });

    test('resolve_override', () {
      final _Env e = _Env();
      sut.testTextModelEnvironment = e.build();
      final sut.ITextModelCreationOptions opts = sut.resolveOptions(
        sut.IRelaxedTextModelCreationOptions(
          tabSize: 2,
          indentSize: 'tabSize',
          insertSpaces: false,
          detectIndentation: false,
          trimAutoWhitespace: false,
          defaultEOL: sut.DefaultEndOfLine.CRLF,
          isForSimpleWidget: true,
          largeFileOptimizations: false,
          bracketColorizationOptions: sut.BracketPairColorizationOptions(
            enabled: false,
            independentColorPoolPerBracketType: true,
          ),
        ),
      );
      expect(<String, Object?>{'result': _norm(opts)},
          <String, Object?>{'result': (byName['resolve_override'] as Map<String, Object?>)['result']});
    });

    test('resolve_partial', () {
      final _Env e = _Env();
      sut.testTextModelEnvironment = e.build();
      final sut.ITextModelCreationOptions opts = sut.resolveOptions(
        sut.IRelaxedTextModelCreationOptions(
          tabSize: 8,
          defaultEOL: sut.DefaultEndOfLine.CRLF,
        ),
      );
      expect(<String, Object?>{'result': _norm(opts)},
          <String, Object?>{'result': (byName['resolve_partial'] as Map<String, Object?>)['result']});
    });

    test('create_text_model', () {
      final _Env e = _Env();
      sut.testTextModelEnvironment = e.build();
      final Object model = sut.createTextModel('hello\nworld');
      expect(replay(<String, Object?>{'modelType': (model as Map<String, Object?>)['name']}, e),
          byName['create_text_model']);
    });

    test('create_model_services', () {
      final _Env e = _Env();
      sut.testTextModelEnvironment = e.build();
      sut.createModelServices(Object());
      final Object result = <String, Object?>{
        'pairs': e.journal
            .where((Object? entry) =>
                (entry as List<Object?>)[0] == 'createServices')
            .map((Object? entry) => (entry as List<Object?>)[1])
            .toList(),
      };
      expect(replay(result, e), byName['create_model_services']);
    });

    test('with_editor_model', () {
      final _Env e = _Env();
      sut.testTextModelEnvironment = e.build();
      Object? seen;
      sut.withEditorModel(<String>['a', 'b'], (Object model) {
        seen = (model as Map<String, Object?>)['name'];
      });
      expect(replay(<String, Object?>{'seen': seen}, e), byName['with_editor_model']);
    });
  });
}
