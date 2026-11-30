// 1:1 replay of keybindingCancellation.ts.
// Truth: tool/ts2dart/_batch497_truth.cjs -> batch497_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/cancellation.dart'
    show CancellationTokenSource;
import '../lib/src/monaco/platform/contextkey/common/contextkey.dart'
    show IContextKey, IContextKeyServiceType;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../lib/src/monaco/editor/contrib/editor_state/browser/keybinding_cancellation.dart'
    show
        CancelOperationCommand,
        EditorCancellationTokens,
        EditorKeybindingCancellationTokenSource,
        IEditorCancellationTokensService;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch497_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Key implements IContextKey<bool> {
  _Key(this.events);

  final List<String> events;

  @override
  void set(bool value) => events.add('key:$value');

  @override
  void reset() => events.add('key:false');

  @override
  bool? get_() => null;
}

class _KeyService implements IContextKeyServiceType {
  _KeyService(this.events);

  final List<String> events;

  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.memberName == #createKey) {
      return _Key(events);
    }
    return super.noSuchMethod(inv);
  }
}

class _Accessor implements ServicesAccessor {
  _Accessor(this.service, this.events);

  final Object? service;
  final List<String> events;

  @override
  Object? get(Object id) => identical(id, IEditorCancellationTokensService)
      ? service
      : _KeyService(events);
}

class _Editor {
  _Editor(this.accessor, this.events);

  final ServicesAccessor accessor;
  final List<String> events;

  Object invokeWithinContext(Object Function(ServicesAccessor) callback) =>
      callback(accessor);
}

List<String> _scenario(void Function(EditorCancellationTokens, _Editor) fn) {
  final List<String> events = <String>[];
  final EditorCancellationTokens service = EditorCancellationTokens();
  final _Editor editor = _Editor(_Accessor(service, events), events);
  fn(service, editor);
  return events;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      (raw as List<dynamic>)[0] as String: raw[1],
  };

  void check(String name,
      void Function(EditorCancellationTokens service, _Editor editor) fn) {
    expect(_scenario(fn), expected[name], reason: name);
  }

  test('EditorCancellationTokens matches real TS truth', () {
    check('addAndRemove', (service, editor) {
      final CancellationTokenSource cts = CancellationTokenSource();
      final void Function() remove = service.add(editor, cts);
      remove();
    });
    check('addTwoRemoveOne', (service, editor) {
      final CancellationTokenSource a = CancellationTokenSource();
      final CancellationTokenSource b = CancellationTokenSource();
      final void Function() removeA = service.add(editor, a);
      service.add(editor, b);
      removeA();
      service.cancel(editor);
    });
    check('cancelOnly', (service, editor) {
      final CancellationTokenSource a = CancellationTokenSource();
      service.add(editor, a);
      service.cancel(editor);
      editor.events.add('cancelled:${a.token.isCancellationRequested}');
      service.cancel(editor);
    });
    check('commandCancel', (service, editor) {
      final CancellationTokenSource a = CancellationTokenSource();
      service.add(editor, a);
      CancelOperationCommand().runEditorCommand(editor.accessor, editor, null);
      editor.events.add('cancelled:${a.token.isCancellationRequested}');
    });
    check('sourceDispose', (service, editor) {
      final EditorKeybindingCancellationTokenSource src =
          EditorKeybindingCancellationTokenSource(editor);
      editor.events.add('sourceToken:${src.token.isCancellationRequested}');
      src.dispose();
    });
  });
}
