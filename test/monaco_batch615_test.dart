// 1:1 replay of editor/contrib/in_place_replace/browser/inPlaceReplace.ts.
// Truth: tool/ts2dart/_batch615_truth.cjs -> batch615_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/contrib/in_place_replace/browser/in_place_replace.dart'
    show
      Cancellable,
      IInplaceReplaceResult,
      InPlaceReplaceController,
      InPlaceReplaceEnvironment,
      registerInPlaceReplace;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch615_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Decorations {
  _Decorations(this.events);
  final List<Object?> events;
  void set(List<Object?> value) {
    final Map<String, Object?> d = value[0] as Map<String, Object?>;
    final Map<String, Object?> r = d['range'] as Map<String, Object?>;
    events.add(<Object?>['decorations', r['startColumn'], r['endColumn']]);
  }

  void clear() => events.add('clearDecorations');
}

class _Selection {
  const _Selection(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn);
  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;
}

class _Model {
  final String uri = 'u';
}

class _Editor {
  _Editor(this.events);
  final List<Object?> events;
  late final _Decorations decorations = _Decorations(events);
  Object? getSelection() => const _Selection(1, 1, 1, 3);
  Object getModel() => _Model();
  Object createDecorationsCollection() => decorations;
  void pushUndoStop() => events.add('undoStop');
  void executeCommand(String source, Object command) => events.add('execute:$source');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('in place replace matches real TS truth', () async {
    final List<Object?> events = <Object?>[];
    InPlaceReplaceEnvironment? env;
    env = InPlaceReplaceEnvironment(
      createCancelablePromise: (Future<Object?> Function() factory) =>
          Cancellable<Object?>(factory(), () => events.add('cancel')),
      timeout: (int ms) => Cancellable<void>(Future<void>.value(),
          () => events.add('cancelTimer')),
      canNavigateValueSet: (Object uri) => true,
      navigateValueSet: (Object uri, Object selection, bool up) async =>
          IInplaceReplaceResult(Range(1, 1, 1, 3), 'longer'),
      createCommand: (Object range, Object selection, String value) {
        final dynamic s = selection;
        events.add(<Object?>[
          'command',
          (range as Range).startLineNumber,
          range.startColumn,
          value,
          s is Map ? s['endColumn'] : (s as _Selection).endColumn,
        ]);
        return Object();
      },
      registerContribution: (String id, int type) =>
          events.add(<Object?>['contrib', id, type]),
      registerAction: (String id) => events.add(<Object?>['action', id]),
    );

    events.clear();
    registerInPlaceReplace(env);
    expect(events, expected['registrations']);

    final _Editor editor = _Editor(events);
    final InPlaceReplaceController controller =
        InPlaceReplaceController(editor, env);
    events.clear();
    await controller.run('src', true);
    expect(events, expected['run']);

    events.clear();
    await controller.run('src', false);
    expect(events, expected['runAgain']);
  });
}
