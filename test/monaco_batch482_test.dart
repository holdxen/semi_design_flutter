// 1:1 replay of goToSymbol.ts getDefinitionsAtPosition behavior.
// Truth: tool/ts2dart/_batch482_truth.cjs -> batch482_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/cancellation.dart' show CancellationToken;
import '../lib/src/monaco/base/common/errors.dart' show setUnexpectedErrorHandler;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show IRange, Range;
import '../lib/src/monaco/editor/common/language_feature_registry.dart'
    show ILanguageFeatureModel, LanguageFeatureRegistry;
import '../lib/src/monaco/editor/contrib/goto_symbol/browser/go_to_symbol.dart'
    show LocationLink, getDefinitionsAtPosition;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch482_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _Link implements LocationLink {
  _Link(this.uri, this.range);

  @override
  final URI uri;
  @override
  final IRange range;
  @override
  IRange? get targetSelectionRange => null;
}

class _Model implements ILanguageFeatureModel {
  @override
  URI get uri => URI.parse('file:///a');
  @override
  String getLanguageId() => 'plaintext';
  @override
  bool isTooLargeForSyncing() => false;
  @override
  bool get isForSimpleWidget => false;
}

class _Provider {
  _Provider(this.result);
  final Object result;

  Object provideDefinition(Object model, Position pos, CancellationToken token) =>
      result;
}

class _ThrowingProvider {
  Object provideDefinition(Object model, Position pos, CancellationToken token) =>
      throw StateError('x');
}

class _Registry extends LanguageFeatureRegistry<Object> {
  _Registry(this.providers);
  final List<Object> providers;

  @override
  List<Object> ordered(ILanguageFeatureModel model, [bool recursive = false]) =>
      providers;
}

_Link loc(String scheme, int n) =>
    _Link(URI.parse('$scheme:///x'), Range(1, n, 1, n + 1));

Future<List<List<Object>>> run(List<Object> providers) async {
  final List<LocationLink> links = await getDefinitionsAtPosition(
    _Registry(providers),
    _Model(),
    Position(1, 1),
    false,
    CancellationToken.none,
  );
  return links
      .map((LocationLink l) => <Object>[l.uri.scheme, l.range.startColumn])
      .toList();
}

void main() {
  setUnexpectedErrorHandler((Object? error) {});
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  test('getDefinitionsAtPosition matches the real TS results', () async {
    final Map<String, Object?> actual = <String, Object?>{
      'normal': await run(<Object>[
        _Provider(<LocationLink>[loc('file', 1), loc('file', 3)]),
      ]),
      'filterInternal': await run(<Object>[
        _Provider(<LocationLink>[
          loc('file', 1),
          loc('walkThroughSnippet', 2),
        ]),
      ]),
      'flatArray': await run(<Object>[
        _Provider(<LocationLink>[loc('file', 1)]),
        _Provider(<LocationLink>[loc('file', 2)]),
      ]),
      'throw': await run(<Object>[_ThrowingProvider()]),
    };
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
