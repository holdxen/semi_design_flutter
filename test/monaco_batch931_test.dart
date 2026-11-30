// batch931 — replay of tool/ts2dart/_batch931_truth.json, recorded from the
// real `findController.ts` `getSelectionSearchString`, the four toggle
// transitions over the real `FindReplaceState`, and `setSearchString`'s
// regex-escape branch.
//
// The Dart side drives the **real port** and compares every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/contrib/find/browser/find_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/find/browser/find_state.dart'
    show FindReplaceState, NewFindReplaceState;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch931_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _FakeModel {
  _FakeModel(this.value, this.length);

  final String value;
  final int length;

  int getValueLengthInRange(Object range) => length;

  String getValueInRange(Object range) => value;
}

/// `_storageService` no-op so `_onStateChanged` can persist flags.
class _NoopStorage {
  bool getBoolean(String key, String scope, bool defaultValue) => defaultValue;
  void store(String key, Object? value, String scope, String target) {}
}

/// `_clipboardService` no-op (the controller writes the find term when the
/// `globalFindClipboard` option is on; the fake editor reports it off).
class _NoopClipboard {
  Future<String> readFindText() async => '';
  void writeFindText(String text) {}
}

/// `_contextKeyService` no-op.
class _NoopContextKeys {
  Object? getValue(String key) => null;
  void setValue(String key, Object? value) {}
  void reset(String key) {}
}

class _FakeEditor {
  _FakeEditor({
    this.hasModelValue = true,
    Selection? selection,
    String? word,
    String value = '',
    int valueLength = 0,
  })  : _selection = selection,
        _word = word,
        _model = _FakeModel(value, valueLength);

  final bool hasModelValue;
  final Selection? _selection;
  final String? _word;
  final _FakeModel _model;

  bool hasModel() => hasModelValue;

  Selection getSelection() => _selection!;

  Object? getConfiguredWordAtPosition(Object position) =>
      _word == null ? null : <String, Object?>{'word': _word};

  Object getModel() => _model;
}

/// A minimal `CommonFindController` surface for the toggle replay: the port's
/// private `_state` is driven through `getState()`.
CommonFindController _controller() => CommonFindController(
      _NoopEditor(),
      contextKeyService: _NoopContextKeys(),
      storageService: _NoopStorage(),
      clipboardService: _NoopClipboard(),
      notificationService: <String, Object?>{},
      hoverService: <String, Object?>{},
    );

class _NoopEditor {
  bool hasModel() => false;
  Object? getModel() => null;
  void focus() {}
  Object? onDidChangeModel(void Function() cb) => _NoopDisposable();
  Object? getOption(Object option) =>
      <String, Object?>{'loop': false, 'globalFindClipboard': false};
}

class _NoopDisposable implements IDisposable {
  @override
  void dispose() {}
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch931 findController (truth replay)', () {
    test('getSelectionSearchString matches truth', () {
      final Map<String, _FakeEditor> editors = <String, _FakeEditor>{
        'no-model': _FakeEditor(
            hasModelValue: false, selection: Selection(1, 1, 1, 5)),
        'single-line-selection': _FakeEditor(
            selection: Selection(1, 1, 1, 5), value: 'abcd', valueLength: 4),
        'multi-line-selection-single-seed': _FakeEditor(
            selection: Selection(1, 1, 2, 3), value: 'x', valueLength: 1),
        'multi-line-selection-multiple-seed': _FakeEditor(
            selection: Selection(1, 1, 2, 3), value: 'xy', valueLength: 2),
        'empty-selection-word': _FakeEditor(
            selection: Selection(3, 4, 3, 4), word: 'hello'),
        'empty-selection-word-disallowed': _FakeEditor(
            selection: Selection(3, 4, 3, 4), word: 'hello'),
        'at-limit-selection': _FakeEditor(
            selection: Selection(1, 1, 1, 5), value: 'long', valueLength: 524287),
        'too-long-selection': _FakeEditor(
            selection: Selection(1, 1, 1, 5), value: 'long', valueLength: 524288),
        'seed-none': _FakeEditor(
            selection: Selection(1, 1, 1, 5), value: 'abcd', valueLength: 4),
      };
      final Map<String, (String, bool)> seeds = <String, (String, bool)>{
        'no-model': ('single', false),
        'single-line-selection': ('single', false),
        'multi-line-selection-single-seed': ('single', false),
        'multi-line-selection-multiple-seed': ('multiple', false),
        'empty-selection-word': ('single', false),
        'empty-selection-word-disallowed': ('single', true),
        'at-limit-selection': ('single', false),
        'too-long-selection': ('single', false),
        'seed-none': ('none', false),
      };

      for (final Object? raw in truth['selection']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final (String, bool) seed = seeds[name]!;
        expect(
          getSelectionSearchString(editors[name]!,
              seedSearchStringFromSelection: seed.$1,
              seedSearchStringFromNonEmptySelection: seed.$2),
          c['value'],
          reason: name,
        );
      }
    });

    test('toggle transitions match truth', () {
      final CommonFindController controller = _controller();
      final FindReplaceState<Object> state = controller.getState();

      final List<Object?> steps = truth['toggles']! as List<Object?>;

      final Map<String, Object?> initial = steps[0]! as Map<String, Object?>;
      expect(state.matchCase, initial['matchCase'], reason: 'initial.matchCase');
      expect(state.wholeWord, initial['wholeWord'], reason: 'initial.wholeWord');
      expect(state.isRegex, initial['isRegex'], reason: 'initial.isRegex');
      expect(state.preserveCase, initial['preserveCase'],
          reason: 'initial.preserveCase');

      controller.toggleCaseSensitive();
      controller.toggleWholeWords();
      controller.toggleRegex();
      controller.togglePreserveCase();

      final Map<String, Object?> toggled = steps[1]! as Map<String, Object?>;
      expect(state.matchCase, toggled['matchCase'], reason: 'toggled.matchCase');
      expect(state.wholeWord, toggled['wholeWord'], reason: 'toggled.wholeWord');
      expect(state.isRegex, toggled['isRegex'], reason: 'toggled.isRegex');
      expect(state.preserveCase, toggled['preserveCase'],
          reason: 'toggled.preserveCase');

      controller.toggleCaseSensitive();
      final Map<String, Object?> back = steps[2]! as Map<String, Object?>;
      expect(state.matchCase, back['matchCase'], reason: 'back.matchCase');
      controller.dispose();
    });

    test('setSearchString escapes when regex is enabled', () {
      final CommonFindController controller = _controller();
      final FindReplaceState<Object> state = controller.getState();

      final List<Object?> cases = truth['escapeRegExp']! as List<Object?>;
      final Map<String, Object?> first = cases[0]! as Map<String, Object?>;
      controller.setSearchString('a.b*c');
      expect(state.isRegex, first['isRegex']);
      expect(state.searchString, first['searchString'], reason: 'non-regex');

      // `isRegex` is toggled through the controller's own API so the state
      // transition runs the same persistence path as the source.
      controller.toggleRegex();
      controller.setSearchString('a.b*c');
      final Map<String, Object?> second = cases[1]! as Map<String, Object?>;
      expect(state.isRegex, second['isRegex']);
      expect(state.searchString, second['searchString'], reason: 'regex');
      controller.dispose();
    });

    test('contribution id matches the source', () {
      expect(CommonFindController.ID, 'editor.contrib.findController');
      expect(getSelectionSearchString(_FakeEditor(hasModelValue: false)),
          isNull);
    });
  });
}
