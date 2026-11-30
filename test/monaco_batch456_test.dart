// 1:1 replay of `editor/contrib/indentation/common/indentation.ts` (115 lines).
// Truth: tool/ts2dart/_batch456_truth.cjs -> batch456_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Event;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/common/core/edit_operation.dart'
    show ISingleEditOperation;
import '../lib/src/monaco/editor/common/languages/language_configuration.dart'
    show IndentationRule, LanguageConfiguration;
import '../lib/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import '../lib/src/monaco/editor/common/languages/supports/indentation_line_processor.dart'
    show IVirtualModel;
import '../lib/src/monaco/editor/common/model.dart'
    show TextModelResolvedOptions, TextModelResolvedOptionsSource;
import '../lib/src/monaco/editor/common/services/languages_registry.dart'
    show LanguageIdCodec;
import '../lib/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec, LineTokens;
import '../lib/src/monaco/editor/contrib/indentation/common/indentation.dart'
    show ITextModelForIndentation, getReindentEditOperations;

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

class _Service implements ILanguageConfigurationServiceForRegistry {
  _Service(this.withRules);

  final bool withRules;
  static final RegExp _decrease = RegExp(r'^\s*\}');
  static final RegExp _increase = RegExp(r'^\s*\{[^}]*$');
  static final RegExp _indentNext = RegExp(r'^\s*(if|else)\b.*$');
  static final RegExp _unindented = RegExp(r'^\s*#');

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      ResolvedLanguageConfiguration(
        languageId,
        LanguageConfiguration(
          indentationRules: withRules
              ? IndentationRule(
                  decreaseIndentPattern: _decrease,
                  increaseIndentPattern: _increase,
                  indentNextLinePattern: _indentNext,
                  unIndentedLinePattern: _unindented,
                )
              : null,
        ),
      );

  @override
  Event<Object> get onDidChange => (listener, [thisArgs, disposables]) =>
      const _NoopDisposable();

  @override
  IDisposable registerConfiguration(String languageId, Object configuration,
          [int? priority]) =>
      const _NoopDisposable();
}

/// Bridge across the two libraries' same-named codec interfaces.
class _Codec implements ILanguageIdCodec {
  _Codec(this._inner);

  final LanguageIdCodec _inner;

  @override
  int encodeLanguageId(String languageId) => _inner.encodeLanguageId(languageId);

  @override
  String decodeLanguageId(int languageId) => _inner.decodeLanguageId(languageId);
}

final _Codec _codec = _Codec(LanguageIdCodec());

class _Model implements ITextModelForIndentation, IVirtualModel {
  _Model(this.lines);

  final List<String> lines;

  @override
  int getLineCount() => lines.length;

  @override
  int getLineMaxColumn(int lineNumber) => lines[lineNumber - 1].length + 1;

  @override
  String getLanguageId() => 'test';

  @override
  String getLanguageIdAtPosition(int lineNumber, int column) => 'test';

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];

  @override
  TextModelResolvedOptions getOptions() => TextModelResolvedOptions(
        TextModelResolvedOptionsSource(
          tabSize: 4,
          indentSize: 4,
          insertSpaces: true,
          defaultEOL: 1,
          trimAutoWhitespace: false,
          bracketPairColorizationOptions: null,
        ),
      );

  @override
  Object get tokenization => _Tokenization(this);
}

class _Tokenization {
  _Tokenization(this.model);

  final _Model model;

  void forceTokenization(int lineNumber) {}

  bool isCheapToTokenize(int lineNumber) => true;

  LineTokens getLineTokens(int lineNumber) => LineTokens.createFromTextAndMetadata(
      <({String text, int metadata})>[
        (text: model.lines[lineNumber - 1], metadata: 0)
      ],
      _codec);
}

List<dynamic> _run(List<String> lines, int start, int end, _Service service) {
  final List<ISingleEditOperation> edits = getReindentEditOperations(
      _Model(lines), service, start, end);
  return edits.map((e) {
    final r = e.range;
    return <dynamic>[
      r.startLineNumber,
      r.startColumn,
      r.endLineNumber,
      r.endColumn,
      e.text,
    ];
  }).toList();
}

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch456_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };
  final Map<String, dynamic> actual = <String, dynamic>{};
  void add(String name, Object? value) => actual[name] = value;

  final withRules = _Service(true);
  final noRules = _Service(false);

  add('empty_model', _run(<String>[''], 1, 1, withRules));
  add('no_rules', _run(<String>['foo {', 'bar', '}'], 1, 3, noRules));
  add('simple_increase',
      _run(<String>['if (x) {', 'foo()', '}', 'bar();'], 1, 4, withRules));
  add('indent_next_line',
      _run(<String>['if (x)', 'foo();', 'bar();'], 1, 3, withRules));
  add('unindented_skip',
      _run(<String>['# one', 'if (x) {', 'foo()', '}'], 1, 4, withRules));
  add('partial_range',
      _run(<String>['if (x) {', 'foo()', '}', 'bar();'], 2, 4, withRules));

  test('getReindentEditOperations matches the real TS results', () {
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
