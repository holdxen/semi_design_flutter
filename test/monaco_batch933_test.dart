// batch933 — replay of tool/ts2dart/_batch933_truth.json, recorded from the
// real `multicursor.ts` helpers (`isFindWidgetSearch`,
// `getSelectionSearchOptions`, `modelRangesContainSameText`) and the real
// `MultiCursorSession.create` class.
//
// The Dart side drives the **real port** and compares every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/contrib/multicursor/browser/multicursor.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch933_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakeFindController {
  _FakeFindController({
    this.isRevealed = false,
    this.searchString = '',
    this.wholeWord = false,
    this.matchCase = false,
  });

  final bool isRevealed;
  final String searchString;
  final bool wholeWord;
  final bool matchCase;

  Object getState() => <String, Object?>{
        'isRevealed': isRevealed,
        'searchString': searchString,
        'wholeWord': wholeWord,
        'matchCase': matchCase,
      };

  int highlightCalls = 0;

  void highlightFindOptions([bool ignoreWhenVisible = false]) =>
      highlightCalls++;
}

class _FakeModel {
  _FakeModel({this.texts = const <int, String>{}, this.value = ''});

  final Map<int, String> texts;
  final String value;

  String getValueInRange(Object range) {
    final Range r = range as Range;
    return texts[r.startLineNumber] ?? value;
  }
}

class _FakeEditor {
  _FakeEditor({
    this.hasModelValue = true,
    this.hasTextFocusValue = true,
    List<Selection>? selections,
    Selection? selection,
    this.word,
    String value = '',
  })  : _selections = selections,
        _selection = selection,
        _model = _FakeModel(value: value);

  final bool hasModelValue;
  final bool hasTextFocusValue;
  final List<Selection>? _selections;
  final Selection? _selection;
  final Map<String, Object?>? word;
  final _FakeModel _model;

  bool hasModel() => hasModelValue;
  bool hasTextFocus() => hasTextFocusValue;
  List<Selection> getSelections() => _selections ?? <Selection>[];
  Selection getSelection() => _selection!;
  Object? getConfiguredWordAtPosition(Object position) => word;
  Object getModel() => _model;
  Object? getOption(Object option) => null;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch933 multicursor (truth replay)', () {
    test('isFindWidgetSearch matches truth', () {
      final Map<String, (_FakeEditor, _FakeFindController)> cases =
          <String, (_FakeEditor, _FakeFindController)>{
        'not-focused-revealed-nonempty': (
          _FakeEditor(hasTextFocusValue: false),
          _FakeFindController(isRevealed: true, searchString: 'x'),
        ),
        'focused': (
          _FakeEditor(hasTextFocusValue: true),
          _FakeFindController(isRevealed: true, searchString: 'x'),
        ),
        'not-revealed': (
          _FakeEditor(hasTextFocusValue: false),
          _FakeFindController(isRevealed: false, searchString: 'x'),
        ),
        'empty-search': (
          _FakeEditor(hasTextFocusValue: false),
          _FakeFindController(isRevealed: true, searchString: ''),
        ),
      };
      for (final Object? raw in truth['findWidget']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        expect(isFindWidgetSearch(cases[name]!.$1, cases[name]!.$2),
            c['value'],
            reason: name);
      }
    });

    test('getSelectionSearchOptions matches truth', () {
      final Map<String, String> modes = <String, String>{
        'find-options': 'findOptions',
        'case-sensitive': 'caseSensitive',
        'none': 'none',
      };
      final Map<String, _FakeFindController> controllers =
          <String, _FakeFindController>{
        'find-options':
            _FakeFindController(wholeWord: true, matchCase: true),
        'case-sensitive':
            _FakeFindController(wholeWord: false, matchCase: false),
        'none': _FakeFindController(wholeWord: true, matchCase: true),
      };
      for (final Object? raw in truth['searchOptions']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final _ModeEditor editor = _ModeEditor(modes[name]!);
        final ({bool wholeWord, bool matchCase, bool usesFindOptions}) actual =
            getSelectionSearchOptions(editor, controllers[name]!);
        expect(actual.wholeWord, c['wholeWord'], reason: '$name.wholeWord');
        expect(actual.matchCase, c['matchCase'], reason: '$name.matchCase');
        expect(actual.usesFindOptions, c['usesFindOptions'],
            reason: '$name.usesFindOptions');
      }
    });

    test('modelRangesContainSameText matches truth', () {
      final List<Object?> cases = truth['sameText']! as List<Object?>;
      final List<_FakeModel> models = <_FakeModel>[
        _FakeModel(texts: <int, String>{1: 'foo', 2: 'foo'}),
        _FakeModel(texts: <int, String>{1: 'Foo', 2: 'foo'}),
        _FakeModel(texts: <int, String>{1: 'Foo', 2: 'foo'}),
        _FakeModel(texts: <int, String>{1: 'foo', 2: 'foo'}),
        _FakeModel(texts: <int, String>{1: 'foo'}),
      ];
      final List<List<Range>> ranges = <List<Range>>[
        <Range>[Range(1, 1, 1, 4), Range(2, 1, 2, 4)],
        <Range>[Range(1, 1, 1, 4), Range(2, 1, 2, 4)],
        <Range>[Range(1, 1, 1, 4), Range(2, 1, 2, 4)],
        <Range>[Range(1, 1, 1, 4), Range(2, 2, 2, 2)],
        <Range>[Range(1, 1, 1, 4)],
      ];
      final List<bool> matchCases = <bool>[true, false, true, true, true];

      for (int i = 0; i < cases.length; i++) {
        final Map<String, Object?> c = cases[i]! as Map<String, Object?>;
        expect(
          modelRangesContainSameText(models[i], ranges[i], matchCases[i]),
          c['value'],
          reason: c['name'] as String,
        );
      }
    });

    test('MultiCursorSession.create matches truth', () {
      final Selection emptySel = Selection(2, 3, 2, 3);
      final Selection nonEmptySel = Selection(2, 1, 2, 5);

      final Map<String, (dynamic, _FakeFindController)> cases =
          <String, (dynamic, _FakeFindController)>{
        'no-model': (
          _FakeEditor(
              hasModelValue: false,
              selections: <Selection>[emptySel],
              selection: emptySel),
          _FakeFindController(),
        ),
        'find-widget-owns': (
          _FakeEditor(
              hasTextFocusValue: false,
              selections: <Selection>[emptySel],
              selection: emptySel),
          _FakeFindController(
              isRevealed: true,
              searchString: 'findme',
              wholeWord: true,
              matchCase: true),
        ),
        'single-empty-selection-word': (
          _FakeEditor(
            selections: <Selection>[emptySel],
            selection: emptySel,
            word: <String, Object?>{'word': 'ident', 'startColumn': 3, 'endColumn': 8},
          ),
          _FakeFindController(),
        ),
        'single-empty-selection-no-word': (
          _FakeEditor(selections: <Selection>[emptySel], selection: emptySel),
          _FakeFindController(),
        ),
        'non-empty-selection': (
          _FakeEditor(
              selections: <Selection>[nonEmptySel],
              selection: nonEmptySel,
              value: 'line1\r\nline2'),
          _FakeFindController(),
        ),
      };

      for (final Object? raw in truth['sessions']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final (dynamic, _FakeFindController) entry = cases[name]!;
        final MultiCursorSession? session =
            MultiCursorSession.create(entry.$1, entry.$2);
        final Object? expected = c['session'];

        if (expected == null) {
          expect(session, isNull, reason: name);
          continue;
        }
        expect(session, isNotNull, reason: name);
        final Map<String, Object?> exp = expected as Map<String, Object?>;
        expect(session!.isDisconnectedFromFindController,
            exp['isDisconnectedFromFindController'],
            reason: '$name.disconnected');
        expect(session.usesFindOptions, exp['usesFindOptions'],
            reason: '$name.usesFindOptions');
        expect(session.searchText, exp['searchText'],
            reason: '$name.searchText');
        expect(session.wholeWord, exp['wholeWord'], reason: '$name.wholeWord');
        expect(session.matchCase, exp['matchCase'], reason: '$name.matchCase');

        final Object? expectedMatch = exp['currentMatch'];
        if (expectedMatch == null) {
          expect(session.currentMatch, isNull, reason: '$name.currentMatch');
        } else {
          final List<Object?> m = expectedMatch as List<Object?>;
          expect(session.currentMatch, isNotNull, reason: '$name.currentMatch');
          expect(
            <int>[
              session.currentMatch!.startLineNumber,
              session.currentMatch!.startColumn,
              session.currentMatch!.endLineNumber,
              session.currentMatch!.endColumn,
            ],
            m.cast<int>(),
            reason: '$name.currentMatch',
          );
        }
      }
    });

    test('contribution id and action ids match the source', () {
      expect(MultiCursorSelectionController.ID,
          'editor.contrib.multiCursorController');
      expect(MultiCursorActionIds.addSelectionToNextFindMatch,
          'editor.action.addSelectionToNextFindMatch');
    });
  });
}

class _ModeEditor {
  _ModeEditor(this.mode);

  final String mode;

  Object? getOption(Object option) => mode;
}
