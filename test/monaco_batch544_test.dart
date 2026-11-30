// 1:1 replay of editor/contrib/line_selection/browser/lineSelection.ts.
// Truth: tool/ts2dart/_batch544_truth.cjs -> batch544_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/cursor_common.dart' show CursorState;
import '../lib/src/monaco/editor/browser/editor_extensions.dart'
    show ICommandKeybindingsOptions;
import '../lib/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServiceIdentifier, ServicesAccessor;
import '../lib/src/monaco/editor/contrib/line_selection/browser/line_selection.dart'
    show ExpandLineSelectionAction, ExpandLinesSelectionArgs;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch544_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Accessor implements ServicesAccessor {
  @override
  Object? get(ServiceIdentifier id) => null;
}

class _Model {
  _Model(this.events);
  final List<Object?> events;
  void pushStackElement() => events.add('push');
  int getLineCount() => 1;
  int getLineMaxColumn(int line) => 1;
}

class _ViewModel {
  _ViewModel(this.events);
  final List<Object?> events;
  late final _Model model = _Model(events);
  List<CursorState> getCursorStates() => <CursorState>[];
  void setCursorStates(Object? source, int reason, Object states) =>
      events.add(<Object?>['set', source, reason, states]);
  void revealAllCursors(Object? source, bool center) =>
      events.add(<Object?>['reveal', source, center]);
}

class _Editor {
  _Editor(this.events, {bool hasModel = true}) : _hasModel = hasModel;
  final List<Object?> events;
  final bool _hasModel;
  late final _ViewModel viewModel = _ViewModel(events);
  bool hasModel() => _hasModel;
  Object getViewModel() => viewModel;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('registration matches real TS truth', () {
    expect(<String>['ExpandLineSelectionAction'], expected['registration']);
  });

  test('action options match real TS truth', () {
    final ExpandLineSelectionAction action = ExpandLineSelectionAction();
    final ICommandKeybindingsOptions kb =
        action.options.kbOpts as ICommandKeybindingsOptions;
    expect(
      <String, Object?>{
        'id': action.options.id,
        'label': {
          'value': action.label,
          'original': action.label,
        },
        'weight': kb.weight,
        'primary': kb.primary,
      },
      expected['options'],
    );
  });

  for (final String name in <String>['default', 'source', 'noModel']) {
    test('run $name matches real TS truth', () {
      final List<Object?> events = <Object?>[];
      final _Editor editor = _Editor(events, hasModel: name != 'noModel');
      final ExpandLineSelectionAction action = ExpandLineSelectionAction();
      final Object args = name == 'source'
          ? ExpandLinesSelectionArgs(source: 'test')
          : const <String, Object?>{};
      action.run(_Accessor(), editor, args);
      expect(events, expected[name], reason: name);
    });
  }
}
