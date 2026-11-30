// 1:1 replay of editor/contrib/inline_completions/browser/view/inline_edits/inlineEditsModel.ts.
// Truth: tool/ts2dart/_batch554_truth.cjs -> batch554_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Event;
import '../lib/src/monaco/base/common/lifecycle.dart' show Disposable;
import '../lib/src/monaco/base/common/observable.dart' show observableValue;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/contrib/inline_completions/browser/model/text_model_value_reference.dart'
    show ITextModelForValueReference, TextModelValueReference;
import '../lib/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edit_with_changes.dart'
    show InlineEditWithChanges;
import '../lib/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_model.dart'
    show ModelPerInlineEdit;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch554_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Model implements ITextModelForValueReference {
  @override
  URI get uri => URI.parse('test:///x');
  @override
  int getVersionId() => 1;
  @override
  String getValueInRange(Range range) => '';
  @override
  int getLineLength(int lineNumber) => 1;
  @override
  int getLineCount() => 1;
  @override
  String getEOL() => '\n';
  @override
  Position getPositionAt(int offset) => Position(1, 1);
}

class _Item {
  _Item(this.events);
  final List<Object?> events;
  final Object? hint = 'below';
  void addRef() => events.add('addRef');
  void removeRef() => events.add('removeRef');
}

class _EditorModel {
  _EditorModel(this.events, this.item);
  final List<Object?> events;
  final _Item item;
  final Object editorType = 'code';
  final Object editor = const <String, Object>{};
  final Event<void> onDidAccept = (dynamic listener,
      [dynamic thisArgs, dynamic disposables]) => Disposable.none;
  void accept(Object? a, bool? b) => events.add('accept:${a ?? 'undefined'}:$b');
  void handleInlineSuggestionShown(Object item, Object kind, Object data,
          int time) =>
      events.add('shown:$kind:$data:${time > 0}');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('ModelPerInlineEdit matches real TS truth', () async {
    final List<Object?> events = <Object?>[];
    final _Item item = _Item(events);
    final _EditorModel model = _EditorModel(events, item);
    final InlineEditWithChanges edit = InlineEditWithChanges(
      TextModelValueReference.snapshot(_Model()),
      null,
      null,
      Position(1, 1),
      const <Position>[],
      const <Object>[],
      item,
    );
    final ModelPerInlineEdit p = ModelPerInlineEdit(
      model,
      edit,
      observableValue<int, Object?>('tab', 1),
    );
    expect(<Object?>[
      p.editorType,
      p.displayLocation,
      p.inViewPort.get(),
      identical(p.onDidAccept, model.onDidAccept),
    ], expected['ctor']);

    events.clear();
    p.accept(false);
    expect(events, expected['accept']);

    events.clear();
    p.handleInlineEditShownNextFrame('ghost', 'data');
    await Future<void>.delayed(Duration.zero);
    expect(events.map((Object? e) =>
            e.toString().startsWith('shown:') ? 'shown:ghost' : e).toList(),
        expected['shown']);
  });
}
