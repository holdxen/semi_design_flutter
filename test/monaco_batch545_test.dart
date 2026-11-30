// 1:1 replay of editor/common/services/modelUndoRedoParticipant.ts.
// Truth: tool/ts2dart/_batch545_truth.cjs -> batch545_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/base/common/lifecycle.dart' show Disposable, IDisposable;
import '../lib/src/monaco/editor/common/services/model_undo_redo_participant.dart'
    show
        IUndoRedoDelegate,
        ModelUndoRedoParticipant,
        MultiModelEditStackElement;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch545_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Model {
  const _Model(this.uri);
  final String uri;
}

class _ModelService {
  final Emitter<Object> removed = Emitter<Object>();
  Object get onModelRemoved => removed.event;
}

class _Elements {
  _Elements(this.past, this.future);
  final List<Object> past;
  final List<Object> future;
}

class _UndoRedoService {
  _UndoRedoService(this.elements);
  final _Elements elements;
  Object getElements(Object uri) => elements;
}

class _TextModelService {
  _TextModelService(this.events, [this.reject = const <Object>[]]);
  final List<Object?> events;
  final List<Object> reject;
  Future<IDisposable> createModelReference(Object uri) async {
    if (reject.contains(uri)) throw StateError('fail');
    return _Ref(uri, events);
  }
}

class _Ref implements IDisposable {
  _Ref(this.uri, this.events);
  final Object uri;
  final List<Object?> events;
  @override
  void dispose() => events.add('refDispose:$uri');
}

class _MME implements MultiModelEditStackElement {
  _MME(this.id, this.events, [this.missing = const <Object>[]]);
  final String id;
  final List<Object?> events;
  final List<Object> missing;
  @override
  void setDelegate(IUndoRedoDelegate delegate) => events.add('delegate:$id');
  @override
  List<Object> getMissingModels() => missing;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('emptyStack matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final _ModelService modelService = _ModelService();
    final ModelUndoRedoParticipant participant = ModelUndoRedoParticipant(
      modelService,
      _TextModelService(events),
      _UndoRedoService(_Elements(<Object>[], <Object>[])),
    );
    (modelService.removed as dynamic).fire(const _Model('u1'));
    expect(events, expected['emptyStack']);
    participant.dispose();
  });

  test('delegates matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    final _ModelService modelService = _ModelService();
    final ModelUndoRedoParticipant participant = ModelUndoRedoParticipant(
      modelService,
      _TextModelService(events),
      _UndoRedoService(_Elements(<Object>[
        _MME('past', events),
        const <String, Object>{},
      ], <Object>[
        _MME('future', events),
      ])),
    );
    (modelService.removed as dynamic).fire(const _Model('u1'));
    expect(events, expected['delegates']);
    participant.dispose();
  });

  test('noMissing matches real TS truth', () async {
    final ModelUndoRedoParticipant participant = ModelUndoRedoParticipant(
      _ModelService(),
      _TextModelService(<Object?>[]),
      _UndoRedoService(_Elements(<Object>[], <Object>[])),
    );
    final IDisposable result = await participant.prepareUndoRedo(
        _MME('none', <Object?>[]));
    expect(identical(result, Disposable.none), expected['noMissing']);
    participant.dispose();
  });

  for (final String name in <String>['missing', 'reject']) {
    test('$name matches real TS truth', () async {
      final List<Object?> events = <Object?>[];
      final ModelUndoRedoParticipant participant = ModelUndoRedoParticipant(
        _ModelService(),
        _TextModelService(events, name == 'reject' ? const <Object>['b'] : const <Object>[]),
        _UndoRedoService(_Elements(<Object>[], <Object>[])),
      );
      final _MME element = _MME('e', events, <Object>['a', 'b']);
      final IDisposable result = await participant.prepareUndoRedo(element);
      result.dispose();
      expect(events, expected[name], reason: name);
      participant.dispose();
    });
  }
}
