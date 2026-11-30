// 1:1 replay of editor/contrib/structural_diff/common/structuralDiff.contribution.ts.
// Truth: tool/ts2dart/_batch581_truth.cjs -> batch581_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/contrib/structural_diff/common/structural_diff.contribution.dart'
    show
        StructuralDiffContributionEnvironment,
        registerStructuralDiffContribution;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch581_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _LanguageFeatures {
  final String structuralDiffProvider = 'provider';
}

class _Accessor {
  const _Accessor(this.events);
  final List<Object?> events;
}

class _ModelService {
  _ModelService(this.events);
  final List<Object?> events;
  Future<Object> createModelReference(URI uri) async => _Reference(uri, events);
}

class _RefObject {
  _RefObject(this.textEditorModel);
  final String textEditorModel;
}

class _Reference implements IDisposable {
  _Reference(this.uri, this.events);
  final URI uri;
  final List<Object?> events;
  Object get object => _RefObject('model:$uri');
  @override
  void dispose() => events.add('disposeRef');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registration and command match real TS truth', () async {
    final List<Object?> events = <Object?>[];
    Object? handler;
    final _ModelService modelService = _ModelService(events);
    registerStructuralDiffContribution(StructuralDiffContributionEnvironment(
      registerCommand: (String id, Object h) {
        events.add('command:$id');
        handler = h;
        return Object();
      },
      getModelService: (Object accessor) => modelService,
      getWorkerService: (Object accessor) => 'worker',
      getConfigurationService: (Object accessor) => 'config',
      getLanguageFeaturesService: (Object accessor) => _LanguageFeatures(),
      compute: (Object worker, Object config, Object provider, Object original,
          Object modified, Object token) {
        events.add('compute:6');
        return 'diff';
      },
    ));
    expect(events, expected['registration']);

    events.clear();
    final Object result = await (handler! as Future<Object> Function(Object, List<Object?>))(
        const _Accessor(<Object?>[]), <Object?>[URI.parse('a'), URI.parse('b')]);
    expect(<Object?>[result, events], expected['command']);

    events.clear();
    bool threw = false;
    try {
      await (handler! as Future<Object> Function(Object, List<Object?>))(
          const _Accessor(<Object?>[]), <Object?>['bad', URI.parse('b')]);
    } catch (_) {
      threw = true;
    }
    expect(<Object?>[threw, events], expected['invalid']);
  });
}
