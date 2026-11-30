// Replay test for batch789: dropIntoEditorController.ts.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/hierarchical_kind.dart'
    show HierarchicalKind;
import 'package:semi_design_flutter/src/monaco/editor/contrib/drop_or_paste_into/browser/drop_into_editor_controller.dart'
    as sut;

class _Env {
  _Env();
  Object? preferred;
  final List<Object?> journal = <Object?>[];
  final Map<String, List<Object>> providerEdits = <String, List<Object>>{};

  sut.DropIntoEditorEnvironment build() => sut.DropIntoEditorEnvironment(
        currentDropCancel: () {},
        setCurrentDrop: (Object? op) {},
        getConfig: (Object service, String key, Object options) =>
            key == 'editor.dropIntoEditor.preferences' ? preferred : null,
        createProgress: (Object insta, String id, Object editor) => Object(),
        createPostWidget: (Object insta, String id, Object editor, Object ctxKey,
                Object opts, Object Function() actions) =>
            Object(),
        onDropIntoEditor: (Object editor, void Function(Object e) h) => Object(),
        cancelablePromise: (Object Function(Object token) compute) => Object(),
        cancel: (Object op) {},
        editorFocus: (Object editor) {},
        editorSetPosition: (Object editor, Object position) {},
        editorHasModel: (Object editor) => true,
        editorGetModel: (Object editor) => Object(),
        tokenCancelled: (Object token) => false,
        newTokenSource: (Object editor, Object flag, Object token) => Object(),
        tokenSourceToken: (Object source) => Object(),
        newDisposableStore: () => Object(),
        storeAdd: (Object store, Object d) => d,
        storeDispose: (Object store) {},
        providerOrdered: (Object registry, Object model) => <Object>[],
        provideDropEdits: (Object provider, Object model, Object position,
                Object dataTransfer, Object token) async {
          final String pid = (provider as dynamic).id as String;
          final List<Object>? edits = providerEdits[pid];
          return edits == null ? null : _EditResult(edits);
        },
        raceCancellation: (Future<Object?> f, Object token) => f,
        coalesce: (List<Object?> values) =>
            values.where((Object? v) => v != null).cast<Object>().toList(),
        providerId: (Object provider) => (provider as dynamic).id as String,
        editProviderId: (Object edit) => null,
        newVSDataTransfer: () => Object(),
        toExternalTransfer: (Object d) => d,
        treeHasData: (Object transfer, Object type) => false,
        treeGetData: (Object transfer, Object type) => null,
        treeRemoveTransfer: (Object service, Object id) async => null,
        transferReplace: (Object transfer, String type, Object value) {},
        transferSize: (Object transfer) => 0,
        transferEntries: (Object transfer) => <Object>[],
        transferEntryKey: (Object entry) => '',
        transferEntryValue: (Object entry) => Object(),
        isCancellationError: (Object error) => false,
        logError: (Object error) {},
      );
}

// ignore: library_private_types_in_public_api
sut.DropIntoEditorController makeController(_Env e) {
  final sut.DropIntoEditorEnvironment env = e.build();
  sut.dropIntoEditorEnvironment = env;
  return sut.DropIntoEditorController(
    Object(), // editor
    Object(), // instaService
    Object(), // configService
    Object(), // languageFeaturesService
    Object(), // treeViewsDnDService
    env,
  );
}

Object edit(String kind) => _Edit(HierarchicalKind(kind));

class _EditResult {
  _EditResult(this.edits);
  final List<Object> edits;
}

class _Provider {
  _Provider(this.id);
  final String id;
}

class _Edit {
  _Edit(this.kind);
  final HierarchicalKind kind;
  Object? get yieldTo => null;
  String? get handledMimeType => null;
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch789_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = pair[1];
  }

  group('batch789 replay', () {
    test('index_no_preference', () {
      final _Env e = _Env();
      final sut.DropIntoEditorController p = makeController(e);
      final int index = p.getInitialActiveEditIndex(Object(), <Object>[
        edit('a.b'),
        edit('x'),
      ]);
      expect(index, byName['index_no_preference']);
    });

    test('index_exact_match', () {
      final _Env e = _Env()..preferred = <String>['a.b'];
      final sut.DropIntoEditorController p = makeController(e);
      final int index = p.getInitialActiveEditIndex(Object(), <Object>[
        edit('a.b.c'),
        edit('x'),
      ]);
      expect(index, byName['index_exact_match']);
    });

    test('index_prefix_match', () {
      final _Env e = _Env()..preferred = <String>['a'];
      final sut.DropIntoEditorController p = makeController(e);
      final int index = p.getInitialActiveEditIndex(Object(), <Object>[
        edit('x.y'),
        edit('a.b'),
      ]);
      expect(index, byName['index_prefix_match']);
    });

    test('index_multi_preference_first_wins', () {
      final _Env e = _Env()..preferred = <String>['x', 'a'];
      final sut.DropIntoEditorController p = makeController(e);
      final int index = p.getInitialActiveEditIndex(Object(), <Object>[
        edit('a.b'),
        edit('x.y'),
      ]);
      expect(index, byName['index_multi_preference_first_wins']);
    });

    test('index_no_match_falls_back', () {
      final _Env e = _Env()..preferred = <String>['z'];
      final sut.DropIntoEditorController p = makeController(e);
      final int index = p.getInitialActiveEditIndex(Object(), <Object>[
        edit('a.b'),
        edit('x'),
      ]);
      expect(index, byName['index_no_match_falls_back']);
    });
    test('get_drop_edits', () async {
      final _Env e = _Env();
      e.providerEdits['p1'] = <Object>[edit('a.b')];
      e.providerEdits['p2'] = <Object>[edit('x')];
      final sut.DropIntoEditorController p = makeController(e);
      final Map<String, Object> result = await p.getDropEdits(
        <Object>[_Provider('p1'), _Provider('p2')],
        Object(),
        Object(),
        Object(),
        Object(),
      );
      final Object mapped = <String, Object?>{
        'edits': (result['edits'] as List<sut.DocumentDropEdit>)
            .map((sut.DocumentDropEdit d) => <String, Object?>{
                  'kind': d.kind?.value,
                  'providerId': d.providerId,
                })
            .toList(),
      };
      expect(mapped, byName['get_drop_edits']);
    });

  });
}
