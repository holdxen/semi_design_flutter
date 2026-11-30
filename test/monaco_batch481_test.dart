// 1:1 replay of color.ts _findColorData behavior.
// Truth: tool/ts2dart/_batch481_truth.cjs -> batch481_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/cancellation.dart' show CancellationToken;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/base/common/errors.dart' show setUnexpectedErrorHandler;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/common/language_feature_registry.dart'
    show ILanguageFeatureModel, LanguageFeatureRegistry;
import '../lib/src/monaco/editor/common/languages/default_document_colors_computer.dart'
    show IColor, IColorInformation;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color.dart'
    show DocumentColorProvider, ExtColorDataCollector, IExtColorData, findColorData;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_model.dart'
    show IColorPresentation;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch481_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _Model implements ILanguageFeatureModel {
  @override
  URI get uri => URI.parse('file:///x');
  @override
  String getLanguageId() => 'plaintext';
  @override
  bool isTooLargeForSyncing() => false;
  @override
  bool get isForSimpleWidget => false;
}

IColorInformation info(int n) => IColorInformation(
      Range(1, n, 1, n + 1),
      IColor(1, 0, 0, 1),
    );

class _Provider implements DocumentColorProvider {
  _Provider(this.result);
  final List<IColorInformation>? result;

  @override
  Future<List<IColorInformation>?> provideDocumentColors(
          Object model, CancellationToken token) async =>
      result;

  @override
  Future<List<IColorPresentation>?> provideColorPresentations(Object model,
          IColorInformation colorInfo, CancellationToken token) async =>
      <IColorPresentation>[];
}

class _ThrowingProvider implements DocumentColorProvider {
  @override
  Future<List<IColorInformation>?> provideDocumentColors(
          Object model, CancellationToken token) =>
      Future.error(StateError('x'));

  @override
  Future<List<IColorPresentation>?> provideColorPresentations(Object model,
          IColorInformation colorInfo, CancellationToken token) async =>
      <IColorPresentation>[];
}

class _Registry extends LanguageFeatureRegistry<DocumentColorProvider> {
  _Registry(this.providers);

  final List<DocumentColorProvider> providers;

  @override
  List<DocumentColorProvider> ordered(ILanguageFeatureModel model,
          [bool recursive = false]) =>
      providers;
}

Future<List<List<num>>> run(List<DocumentColorProvider> providers) async {
  final List<IExtColorData> data = await findColorData<IExtColorData>(
      ExtColorDataCollector(),
      _Registry(providers),
      _Model(),
      CancellationToken.none,
      'auto');
  return data.map((IExtColorData d) => d.color).toList();
}

void main() {
  setUnexpectedErrorHandler((Object? error) {});
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  test('findColorData matches the real TS results', () async {
    final Map<String, Object?> actual = <String, Object?>{
      'normal': await run(<DocumentColorProvider>[
        _Provider(<IColorInformation>[info(1), info(3)]),
      ]),
      'nullProvider': await run(<DocumentColorProvider>[
        _Provider(null),
      ]),
      'throwProvider': await run(<DocumentColorProvider>[
        _ThrowingProvider(),
      ]),
      'twoProviders': await run(<DocumentColorProvider>[
        _Provider(<IColorInformation>[info(1)]),
        _Provider(<IColorInformation>[info(2)]),
      ]),
    };
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
