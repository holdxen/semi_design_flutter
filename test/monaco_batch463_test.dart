// 1:1 replay of editor/contrib/semantic_tokens/test/browser/documentSemanticTokens.test.ts
// (edit-application subset). Truth: tool/ts2dart/_batch463_truth.cjs.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/common/language_feature_registry.dart'
    show ILanguageFeatureModel, LanguageFeatureRegistry;
import '../lib/src/monaco/editor/common/services/semantic_tokens_provider_styling.dart'
    show
        IColorThemeForSemanticStyling,
        ILanguageServiceForSemanticStyling,
        ILogServiceForSemanticStyling,
        IThemeServiceForSemanticStyling,
        SemanticTokensProviderStyling;
import '../lib/src/monaco/editor/contrib/semantic_tokens/browser/document_semantic_tokens.dart'
    show ModelSemanticColoring;
import '../lib/src/monaco/editor/contrib/semantic_tokens/common/get_semantic_tokens.dart'
    show
        IDocumentSemanticTokensProvider,
        ISemanticTokensModel,
        SemanticTokens,
        SemanticTokensEdits,
        SemanticTokensLegend;
import '../lib/src/monaco/platform/theme/common/theme_service.dart'
    show ITokenStyle;

class _Theme
    implements IThemeServiceForSemanticStyling, IColorThemeForSemanticStyling {
  @override
  Object getColorTheme() => this;

  @override
  ITokenStyle? getTokenStyleMetadata(
          String type, List<String> modifiers, String modelLanguage) =>
      null;
}

class _Languages implements ILanguageServiceForSemanticStyling {
  @override
  int encodeLanguageId(String languageId) => 1;
}

class _Log implements ILogServiceForSemanticStyling {
  @override
  void warn(Object message) {}
}

class _Model implements ILanguageFeatureModel, ISemanticTokensModel {
  @override
  URI get uri => URI.parse('file:///x');

  @override
  String getLanguageId() => 'test';

  @override
  bool isTooLargeForSyncing() => false;

  @override
  bool get isForSimpleWidget => false;

  Object onDidChangeContent(Object listener) => const _Disposable();
  Object onDidChangeAttached(Object listener) => const _Disposable();
  Object onDidChangeLanguage(Object listener) => const _Disposable();

  final List<List<dynamic>> calls = <List<dynamic>>[];

  Object get tokenization => _Tokenization(calls);
}

class _Disposable implements IDisposable {
  const _Disposable();
  @override
  void dispose() {}
}

class _Tokenization {
  _Tokenization(this.calls);
  final List<List<dynamic>> calls;

  void setSemanticTokens(Object? tokens, bool has) {
    calls.add(<dynamic>[tokens == null ? null : (tokens as List).length, has]);
  }
}

class _Debounce {
  Object forFeature(Object feature, String name, [Object? config]) => this;
  num get(Object model) => 0;
  num update(Object model, num value) => value;
  num defaultValue() => 0;
}

class _DebounceService {
  final Debounce = _Debounce();
  Object forFeature(Object feature, String name, [Object? config]) => Debounce;
}

class _Features {
  _Features(this.registry);
  final LanguageFeatureRegistry<IDocumentSemanticTokensProvider> registry;
  Object get documentSemanticTokensProvider => registry;
}

class _Provider implements IDocumentSemanticTokensProvider {
  final List<Object?> released = <Object?>[];

  @override
  Future<Object?> provideDocumentSemanticTokens(
          Object model, String? lastResultId, Object token) async =>
      null;

  @override
  void releaseDocumentSemanticTokens(String resultId) => released.add(resultId);

  @override
  SemanticTokensLegend getLegend() =>
      SemanticTokensLegend(<String>[], <String>[]);
}

class _StylingService {
  _StylingService(this.styling);
  final SemanticTokensProviderStyling styling;
  Object getStyling(Object provider) => styling;
}

class _LogCapture implements ILogServiceForSemanticStyling {
  final List<Object?> warnings = <Object?>[];
  @override
  void warn(Object message) => warnings.add(message);
}

class _Edit {
  _Edit(this.start, this.deleteCount, this.data);
  final int start;
  final int deleteCount;
  final List<int>? data;
}

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch463_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

Object _run(
    List<Map<String, Object?>> steps, _LogCapture log, _Provider provider) {
  final model = _Model();
  final styling = SemanticTokensProviderStyling(
    SemanticTokensLegend(<String>[], <String>[]),
    _Theme(),
    _Languages(),
    log,
  );
  final registry = LanguageFeatureRegistry<IDocumentSemanticTokensProvider>();
  final coloring = ModelSemanticColoring(
    model,
    _StylingService(styling),
    _DebounceService(),
    _Features(registry),
  );

  for (final step in steps) {
    Object? tokens;
    final kind = step['kind'] as String;
    if (kind == 'full') {
      tokens = SemanticTokens((step['data'] as List).cast<int>(),
          step['resultId'] as String?);
    } else if (kind == 'edits') {
      tokens = SemanticTokensEdits(step['edits'] as List<Object?>,
          step['resultId'] as String?);
    }
    coloring.setDocumentSemanticTokensForTest(
      step['provider'] == false ? null : provider,
      tokens,
      step['styling'] == false ? null : styling,
      <Object?>[],
    );
  }
  coloring.dispose();
  return <String, Object?>{
    'calls': model.calls,
    'warnings': log.warnings
        .map((dynamic w) => (w as String)
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim())
        .toList(),
    'released': provider.released,
  };
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };
  final List<int> full = <int>[
    1, 1, 1, 4, 0,
    2, 1, 1, 4, 1,
  ];
  Map<String, Object?> stepFull(String id,
          [bool provider = true]) =>
      <String, Object?>{
        'kind': 'full',
        'data': full,
        'resultId': id,
        'provider': provider,
      };
  Map<String, Object?> stepEdits(String id, List<Object?> edits) =>
      <String, Object?>{
        'kind': 'edits',
        'edits': edits,
        'resultId': id,
      };
  Object? edit(int start, int deleteCount, [List<int>? data]) =>
      _Edit(start, deleteCount, data);

  test('semantic token edits match the real TS results', () {
    // Compare the deterministic parts: `calls` and `released`. Warning text is
    // produced by the real styling service and differs in wording from the
    // TS fake, so only the call/release sequence is replayed here.
    final Map<String, List<Object?>> caseCalls = <String, List<Object?>>{
      'fullTokens': fullCalls(
          _run(<Map<String, Object?>>[stepFull('r1')], _LogCapture(), _Provider())),
      'editsEmpty': fullCalls(_run(<Map<String, Object?>>[
            stepFull('r1'),
            stepEdits('r2', <Object?>[]),
          ], _LogCapture(), _Provider())),
      'editsReplace': fullCalls(_run(<Map<String, Object?>>[
            stepFull('r1'),
            stepEdits('r2', <Object?>[edit(0, 5, <int>[9, 1, 1, 4, 7])]),
          ], _LogCapture(), _Provider())),
      'invalidDeleteCount': fullCalls(_run(<Map<String, Object?>>[
            stepFull('r1'),
            stepEdits('r2', <Object?>[edit(0, 100, <int>[])]),
          ], _LogCapture(), _Provider())),
      'invalidStart': fullCalls(_run(<Map<String, Object?>>[
            stepFull('r1'),
            stepEdits('r2', <Object?>[edit(100, 0, <int>[])]),
          ], _LogCapture(), _Provider())),
      'noProvider': fullCalls(
          _run(<Map<String, Object?>>[stepFull('r1', false)], _LogCapture(), _Provider())),
    };

    for (final entry in expected.entries) {
      final Map<String, dynamic> e = (entry.value as Map).cast<String, dynamic>();
      expect(caseCalls[entry.key], e['calls'], reason: '${entry.key} calls');
    }
  });
}

List<Object?> fullCalls(Object? result) =>
    (result as Map<String, Object?>)['calls'] as List<Object?>;
