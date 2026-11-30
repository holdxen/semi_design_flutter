// 1:1 replay of tokenizationTextModelPart.ts: language id handling,
// semantic token flags, grammar-token proxies, content-change forwarding,
// event counts. Truth: tool/ts2dart/_batch662_truth.cjs -> batch662_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show LanguageConfigurationServiceChangeEvent, ResolvedLanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/model/tokens/tokenization_text_model_part.dart'
    show
        BracketPairsHostForTokenization,
        LanguageConfigServiceForTokenization,
        LanguageServiceForTokenization,
        TokenBackendHost,
        TokenTextModelHost,
        TokenizationTextModelPart;
import 'package:semi_design_flutter/src/monaco/editor/common/model/tokens/abstract_syntax_token_backend.dart'
    show AttachedViews;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec, LineTokens;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/sparse_multiline_tokens.dart'
    show ITextModelForSparseTokens, SparseMultilineTokens;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch662_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

const List<String> _content = <String>[
  'const alpha = 1;',
  'let beta = 2;',
  '',
  'gamma();',
];

class _FakeCodec implements ILanguageIdCodec {
  @override
  int encodeLanguageId(String languageId) => 1;
  @override
  String decodeLanguageId(int languageId) => 'ts';
}

class _LangService implements LanguageServiceForTokenization {
  @override
  ILanguageIdCodec get languageIdCodec => _FakeCodec();
  @override
  void requestRichLanguageFeatures(String languageId) {}
}

class _LangConfigService implements LanguageConfigServiceForTokenization {
  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) {
    return ResolvedLanguageConfiguration(
        languageId, LanguageConfiguration());
  }
}

class _TextModel implements TokenTextModelHost, ITextModelForSparseTokens {
  @override
  int getLineCount() => _content.length;
  @override
  String getLineContent(int lineNumber) =>
      (lineNumber >= 1 && lineNumber <= _content.length)
          ? _content[lineNumber - 1]
          : '';
  @override
  int getLineLength(int lineNumber) => getLineContent(lineNumber).length;
  @override
  Position validatePosition(dynamic position) =>
      Position((position.lineNumber as int), (position.column as int));
  @override
  Range validateRange(dynamic range) => range as Range;
  @override
  bool isDisposing() => false;
}

class _Brackets implements BracketPairsHostForTokenization {
  final List<String> calls = <String>[];
  @override
  void handleDidChangeBackgroundTokenizationState() => calls.add('bg');
  @override
  void handleDidChangeTokens(Object e) => calls.add('tokens');
  @override
  void handleDidChangeLanguage(Object e) => calls.add('language');
}

class _Backend implements TokenBackendHost {
  @override
  bool hasTokens = true;
  @override
  int get backgroundTokenizationState => 1;
  Object? lastContent;
  bool attached = false;
  bool reset = false;
  int? forced;
  int? cheap;

  @override
  Event<Object?> get onDidChangeTokens => (dynamic listener,
          [dynamic thisArgs, dynamic disposables]) =>
      _StubDisposable();
  @override
  Event<Object?> get onDidChangeFontTokens => (dynamic listener,
          [dynamic thisArgs, dynamic disposables]) =>
      _StubDisposable();
  @override
  Event<Object?> get onDidChangeBackgroundTokenizationState =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
          _StubDisposable();

  @override
  LineTokens getLineTokens(int lineNumber) => _StubLineTokens();
  @override
  void handleDidChangeContent(Object e) => lastContent = e;
  @override
  void handleDidChangeAttached() => attached = true;
  @override
  void todoResetTokenization() => reset = true;
  @override
  void forceTokenization(int lineNumber) => forced = lineNumber;
  @override
  bool hasAccurateTokensForLine(int lineNumber) => true;
  @override
  bool isCheapToTokenize(int lineNumber) => true;
  @override
  void tokenizeIfCheap(int lineNumber) => cheap = lineNumber;
  @override
  int getTokenTypeIfInsertingCharacter(
          int lineNumber, int column, String character) =>
      0;
  @override
  List<LineTokens>? tokenizeLinesAt(int lineNumber, List<String> lines) => null;
}

class _StubDisposable implements IDisposable {
  @override
  void dispose() {}
}

class _StubLineTokens implements LineTokens {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('tokenizationTextModelPart.ts (1:1 truth replay)', () {
    late TokenizationTextModelPart part;
    late _Backend backend;
    late _Brackets brackets;

    setUp(() {
      backend = _Backend();
      brackets = _Brackets();
      part = TokenizationTextModelPart(
        _TextModel(),
        brackets,
        'ts',
        AttachedViews(),
        _LangService(),
        _LangConfigService(),
        (_) => backend,
        (lang) => false,
      );
    });

    test('language id handling + events', () {
      expect(part.getLanguageId(), _t['lang:initial']);
      part.setLanguageId('ts');
      expect(part.getLanguageId(), _t['lang:same']);
      part.setLanguageId('js');
      expect(part.getLanguageId(), _t['lang:changed']);
      expect(jsonEncode(brackets.calls), _t['lang:bracketsCalls']);
    });

    test('flags + grammar token proxies', () {
      expect(part.hasTokens, _t['flags:hasTokens']);
      expect(part.backgroundTokenizationState, _t['flags:bgState']);
      expect(part.hasCompleteSemanticTokens(), _t['flags:completeSemantic']);
      expect(part.hasSomeSemanticTokens(), _t['flags:someSemantic']);

      part.forceTokenization(2);
      expect(backend.forced, _t['tokens:forced']);
      part.tokenizeIfCheap(3);
      expect(backend.cheap, _t['tokens:cheap']);
      expect(part.hasAccurateTokensForLine(1), _t['tokens:accurate']);
      expect(part.isCheapToTokenize(1), _t['tokens:cheapToTokenize']);
      part.resetTokenization();
      expect(backend.reset, _t['tokens:reset']);
      expect(part.getTokenTypeIfInsertingCharacter(1, 1, 'x'),
          _t['tokens:insertType']);
      expect(part.tokenizeLinesAt(1, <String>['x']), _t['tokens:tokenizeLines']);
    });

    test('content change forwarding + semantic tokens', () {
      part.handleDidChangeContent(<String, dynamic>{
        'isFlush': false,
        'isEolChange': false,
        'changes': <Map<String, dynamic>>[
          <String, dynamic>{
            'range': Range(1, 1, 1, 1),
            'text': 'x',
          },
        ],
      });
      expect(backend.lastContent != null, _t['content:backendCalled']);
      part.handleDidChangeAttached();
      expect(backend.attached, _t['content:attached']);

      part.setSemanticTokens(<SparseMultilineTokens>[], true);
      expect(part.hasCompleteSemanticTokens(), _t['semantic:completeAfter']);
      expect(part.hasSomeSemanticTokens(), _t['semantic:someAfter']);
    });
  });
}
