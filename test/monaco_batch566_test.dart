// 1:1 replay of editor/contrib/color_picker/browser/colorPickerContribution.ts.
// Truth: tool/ts2dart/_batch566_truth.cjs -> batch566_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart'
    show IDisposable, toDisposable;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_contribution.dart'
    show ColorPickerContributionEnvironment, registerColorPickerContribution;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch566_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Context {
  _Context(this.uri, this.range);
  final Object? uri;
  final Object? range;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registrations and commands match real TS truth', () {
    final List<Object?> events = <Object?>[];
    final Map<String, Object? Function(Object, List<Object?>)> commands =
        <String, Object? Function(Object, List<Object?>)>{};
    final ColorPickerContributionEnvironment env =
        ColorPickerContributionEnvironment(
      registerAction: (String name) => events.add('action:$name'),
      registerAction2: (String name) => events.add('action2:$name'),
      registerContribution: (String id, int instantiation) =>
          events.add('contrib:$id:$instantiation'),
      registerFeature: (String name) => events.add('feature:$name'),
      registerParticipant: (String name) => events.add('participant:$name'),
      registerCommand: (String id, Object handler) {
        events.add('command:$id');
        commands[id] = handler as Object? Function(Object, List<Object?>);
        return toDisposable(() {});
      },
      setupColorCommand: (Object accessor, Object uri) {
        events.add('setup:${(uri as URI).toString()}');
        return <String, Object?>{
          'model': 'model',
          'colorProviderRegistry': 'registry',
          'defaultColorDecoratorsEnablement': true,
        };
      },
      findColorData: (String collector, Object providerRegistry, Object model,
          Object token, bool enablement) {
        events.add('find:$collector:$providerRegistry,$model,$token,$enablement');
        return null;
      },
    );
    registerColorPickerContribution(env);
    expect(events, expected['registrations']);

    events.clear();
    commands['_executeDocumentColorProvider']!(
        const <String, Object>{}, <Object?>[URI.parse('file:///a')]);
    expect(events, expected['docColor']);

    events.clear();
    bool threw = false;
    try {
      commands['_executeDocumentColorProvider']!(
          const <String, Object>{}, <Object?>['notUri']);
    } catch (_) {
      threw = true;
    }
    expect(<Object?>[threw], expected['docColorInvalid']);

    events.clear();
    commands['_executeColorPresentationProvider']!(
        const <String, Object>{}, <Object?>[
      <num>[1, 2, 3, 4],
      _Context(URI.parse('file:///b'), Range(1, 1, 1, 2)),
    ]);
    expect(events, expected['presentation']);

    events.clear();
    bool threw2 = false;
    try {
      commands['_executeColorPresentationProvider']!(
          const <String, Object>{}, <Object?>[
        <num>[1, 2, 3],
        _Context(URI.parse('file:///b'), Range(1, 1, 1, 2)),
      ]);
    } catch (_) {
      threw2 = true;
    }
    expect(<Object?>[threw2, events], expected['presentationInvalid']);
  });
}
