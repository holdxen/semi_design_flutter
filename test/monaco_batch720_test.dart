// 1:1 replay of gpuActions.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/gpu/browser/gpu_actions.dart'
    as ga;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch720_truth.json').readAsStringSync())
        as Map<String, Object?>;

Map<String, List<Object?>> _cases() {
  final Map<String, List<Object?>> out = <String, List<Object?>>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> pair = raw as List<Object?>;
    out[pair[0] as String] =
        ((pair[1] as Map<String, Object?>)['asserts'] as List<Object?>)
            .cast<Object?>();
  }
  return out;
}

void main() {
  final Map<String, List<Object?>> expected = _cases();
  late List<Object?> calls;
  late Object? choice;
  late String? chars;
  setUp(() {
    calls = <Object?>[];
    choice = null;
    chars = null;
    ga.gpuActionRegister = (Object action) {
      calls.add('ctor,${(action as ga.DebugEditorGpuRendererAction).desc['id']}');
    };
    ga.gpuActionGetAtlas = () => <String, Object?>{
          'getStats': () => <Object?>['s1', 's2'],
          'pages': <Object?>[],
        };
    ga.gpuActionGetDecorationStyleCache = () => 'cache';
    ga.gpuActionDevicePixelRatio = () => 2;
    ga.gpuActionCreateRasterizer = (List<Object?> args) {
      calls.add('rasterizer,${args.map((Object? a) => a.toString()).join(',')}');
      return <String, Object?>{'args': args};
    };
    ga.gpuActionGetService = (String id) {
      switch (id) {
        case 'IInstantiationService':
          return <String, Object?>{
            'invokeFunction': (Object fn) {
              (fn as Function)(<String, Object?>{});
            },
          };
        case 'IQuickInputService':
          return <String, Object?>{
            'pick': (Object items, Object opts) {
              final List<Object?> list = items as List<Object?>;
              calls.add('pick,${list.map((Object? i) =>
                  (i as Map<String, Object?>)['id']).join(',')},'
                  '${(opts as Map<String, Object?>)['canPickMany']}');
              return choice;
            },
            'input': (Object opts) {
              calls.add('input,${(opts as Map<String, Object?>)['prompt']}');
              return chars;
            },
          };
        case 'ILogService':
          return <String, Object?>{
            'error': (Object m) => calls.add('error,$m'),
            'info': (Object m) => calls.add('info,$m'),
          };
        case 'IWorkspaceContextService':
          return <String, Object?>{
            'getWorkspace': () => <String, Object?>{
                  'folders': <Object?>[
                    <String, Object?>{'uri': 'file:///ws'},
                  ],
                },
          };
        case 'IFileService':
          return <String, Object?>{
            'writeFile': (Object resource, Object data) {
              if (!resource.toString().contains('glyph_')) {
                calls.add('write,$resource,$data');
              }
            },
          };
        case 'IConfigurationService':
          return <String, Object?>{
            'getValue': (Object key) =>
                key == 'editor.fontFamily' ? 'mono, sans' : 14,
          };
        default:
          return null;
      }
    };
  });

  List<Object?> strings() => calls.map((Object? c) => c.toString()).toList();

  test('descriptor', () {
    final ga.DebugEditorGpuRendererAction a = ga.DebugEditorGpuRendererAction();
    expect(
      <Object?>[
        <Object?>['val', a.desc['id'].toString()],
      ],
      equals(expected['descriptor']),
    );
  });

  Future<void> runChoice(Object? c, [String? input]) async {
    choice = c;
    chars = input;
    await ga.DebugEditorGpuRendererAction().run(Object(), Object());
  }

  test('no choice', () async {
    await runChoice(null);
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(strings())],
      ],
      equals(expected['no choice']),
    );
  });

  test('stats', () async {
    await runChoice(<String, Object?>{'id': 'logTextureAtlasStats'});
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(strings())],
      ],
      equals(expected['stats']),
    );
  });

  test('save atlas', () async {
    await runChoice(<String, Object?>{'id': 'saveTextureAtlas'});
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(strings())],
      ],
      equals(expected['save atlas']),
    );
  });

  test('draw glyph', () async {
    await runChoice(<String, Object?>{'id': 'drawGlyph'}, '0x41');
    expect(
      <Object?>[
        <Object?>['vals', jsonEncode(strings())],
      ],
      equals(expected['draw glyph']),
    );
  });
}
