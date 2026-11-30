// 1:1 replay of viewportSemanticTokens.ts _tokenizeViewportNow.
// Truth: tool/ts2dart/_batch483_truth.cjs -> batch483_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Event;
import '../lib/src/monaco/platform/theme/common/theme_service.dart'
    show IThemeServiceType;
import '../lib/src/monaco/platform/configuration/common/configuration.dart'
    show IConfigurationServiceType;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/common/language_feature_registry.dart'
    show ILanguageFeatureModel, LanguageFeatureRegistry;
import '../lib/src/monaco/editor/contrib/semantic_tokens/browser/viewport_semantic_tokens.dart'
    show ViewportSemanticTokensContribution;
import '../lib/src/monaco/editor/contrib/semantic_tokens/common/get_semantic_tokens.dart'
    show IDocumentRangeSemanticTokensProvider, ISemanticTokensModel;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch483_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

class _Tokenization {
  _Tokenization(this.complete, this.some, this.calls);
  final bool complete;
  final bool some;
  final List<String> calls;

  bool hasCompleteSemanticTokens() => complete;
  bool hasSomeSemanticTokens() => some;
  void setSemanticTokens(Object? tokens, bool has) => calls.add('set:$tokens:$has');
  void setPartialSemanticTokens(Object range, Object tokens) {}
}

class _Model implements ISemanticTokensModel {
  _Model(this.complete, this.some, this.calls) {
    tokenization = _Tokenization(complete, some, calls);
  }
  final bool complete;
  final bool some;
  late final _Tokenization tokenization;
  final List<String> calls;
  @override
  URI get uri => URI.parse('file:///x');
  @override
  String getLanguageId() => 'plaintext';
  @override
  bool isTooLargeForSyncing() => false;
  @override
  bool get isForSimpleWidget => false;

  int getVersionId() => 1;
  bool isDisposed() => false;

  @override
  String toString() => 'model';
}

class _ProviderRegistry
    extends LanguageFeatureRegistry<IDocumentRangeSemanticTokensProvider> {
  @override
  List<IDocumentRangeSemanticTokensProvider> all(ILanguageFeatureModel? model,
          [bool recursive = false]) =>
      <IDocumentRangeSemanticTokensProvider>[];

  @override
  bool has(ILanguageFeatureModel? model) => false;

  @override
  Event<Object> get onDidChange => (dynamic listener, [dynamic thisArgs, dynamic ds]) =>
      const _NoopDisposable();
}

class _Debounce {
  Object forFeature(Object feature, String name, [Object? config]) => this;
  int get(Object model) => 100;
  void update(Object model, num value) {}
}

class _ColorTheme {
  bool get semanticHighlighting => true;
}

class _Theme implements IThemeServiceType {
  @override
  dynamic noSuchMethod(Invocation inv) {
    switch (inv.memberName.toString()) {
      case 'Symbol("getColorTheme")':
        return _ColorTheme();
      case 'Symbol("onDidColorThemeChange")':
        return (dynamic listener, [dynamic a, dynamic b]) =>
            const _NoopDisposable();
      default:
        return super.noSuchMethod(inv);
    }
  }
}

class _Config implements IConfigurationServiceType {
  _Config(this.enabled);
  final bool enabled;

  @override
  dynamic noSuchMethod(Invocation inv) {
    switch (inv.memberName.toString()) {
      case 'Symbol("getValue")':
      case 'Symbol("getValue\$3")':
        return <String, Object?>{'enabled': enabled};
      case 'Symbol("onDidChangeConfiguration")':
        return (dynamic listener, [dynamic a, dynamic b]) =>
            const _NoopDisposable();
      default:
        return super.noSuchMethod(inv);
    }
  }
}

class _LangFeatures {
  Object get documentRangeSemanticTokensProvider => _ProviderRegistry();
}

class _Editor {
  _Editor(this.model);
  final _Model model;

  bool hasModel() => true;
  Object getModel() => model;
  Event<Object> get onDidScrollChange => (dynamic l, [dynamic a, dynamic b]) =>
      const _NoopDisposable();
  Event<Object> get onDidChangeModel => (dynamic l, [dynamic a, dynamic b]) =>
      const _NoopDisposable();
  Event<Object> get onDidChangeModelLanguage =>
      (dynamic l, [dynamic a, dynamic b]) => const _NoopDisposable();
  Event<Object> get onDidChangeModelContent =>
      (dynamic l, [dynamic a, dynamic b]) => const _NoopDisposable();
  List<Object> getVisibleRangesPlusViewportAboveBelow() => <Object>[];
}

List<String> scenario(bool complete, bool some, bool enabled) {
  final List<String> calls = <String>[];
  final model = _Model(complete, some, calls);
  final editor = _Editor(model);
  final inst = ViewportSemanticTokensContribution(
    editor,
    Object(),
    _Theme(),
    _Config(enabled),
    _Debounce(),
    _LangFeatures(),
  );
  inst.tokenizeViewportNowForTest();
  return calls;
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  test('ViewportSemanticTokensContribution matches the real TS results', () {
    final Map<String, Object?> actual = <String, Object?>{
      'complete': scenario(true, false, true),
      'disabledSome': scenario(false, true, false),
      'noProvider': scenario(false, false, true),
    };
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
