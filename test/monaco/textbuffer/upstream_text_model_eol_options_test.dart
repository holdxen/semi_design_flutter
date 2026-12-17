// Upstream-derived acceptance tests for TextModel EOL, alternative-version and
// option behavior.
//
// Every expectation comes from the frozen VS Code HEAD runtime capture in
// `reference/upstream_text_model_reference.json`, produced by
// `reference/capture_upstream_text_model.mts` (real `TextModel` loaded through
// `src/vs/editor/test/common/testTextModel.ts`). No expectation is generated
// from the Dart implementation.
//
// Ported Upstream cases (see reference README for the mapping):
//  * `textModel.test.ts`: `issue #168836` (indentation tracking), `guess
//    indentation 1`, `issue #44991/#55818/#70832/#62143/#84217/#65668/#249040`.
//  * `modelDecorations.test.ts`: `decorations are updated when changing EOL`.
//  * `textModel.ts` source behavior: `setEOL` / `pushEOL` / `getEndOfLineSequence`
//    / `getAlternativeVersionId` / `getOptions` / `updateOptions` /
//    `detectIndentation` / `getFormattingOptions` / `onDidChangeOptions` and
//    the merged undo/redo content events.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_types.dart'
    show DefaultEndOfLine, EndOfLineSequence;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Map<String, dynamic> _loadReference() => jsonDecode(
        File('test/monaco/textbuffer/reference/upstream_text_model_reference.json')
            .readAsStringSync()) as Map<String, dynamic>;

Map<String, dynamic> _stateJson(TextModel m) => <String, dynamic>{
      'eol': m.getEOL(),
      'endOfLineSequence': m.getEndOfLineSequence(),
      'versionId': m.getVersionId(),
      'alternativeVersionId': m.getAlternativeVersionId(),
      'value': m.getValue(),
      'lines': m.getLinesContent(),
      'canUndo': m.canUndo,
      'canRedo': m.canRedo,
    };

Map<String, dynamic> _eventJson(TextModelContentChangedEvent e) =>
    <String, dynamic>{
      'changes': <Map<String, dynamic>>[
        for (final DocumentContentChange c in e.changes)
          <String, dynamic>{
            'range': <int>[
              c.range.startLineNumber,
              c.range.startColumn,
              c.range.endLineNumber,
              c.range.endColumn,
            ],
            'rangeOffset': c.rangeOffset,
            'rangeLength': c.rangeLength,
            'text': c.text,
          },
      ],
      'eol': e.eol,
      'versionId': e.versionId,
      'isUndoing': e.isUndoing,
      'isRedoing': e.isRedoing,
      'isFlush': e.isFlush,
      'isEolChange': e.isEolChange,
    };

Map<String, dynamic> _optionsJson(TextModelResolvedOptions o) =>
    <String, dynamic>{
      'tabSize': o.tabSize,
      'indentSize': o.indentSize,
      'originalIndentSize': o.originalIndentSize,
      'insertSpaces': o.insertSpaces,
      'defaultEOL': o.defaultEOL,
      'trimAutoWhitespace': o.trimAutoWhitespace,
    };

Map<String, dynamic> _formattingJson(FormattingOptions f) => <String, dynamic>{
      'tabSize': f.tabSize,
      'insertSpaces': f.insertSpaces,
    };

Map<String, dynamic> _optionsEventJson(ModelOptionsChangedEvent e) =>
    <String, dynamic>{
      'tabSize': e.tabSize,
      'indentSize': e.indentSize,
      'insertSpaces': e.insertSpaces,
      'trimAutoWhitespace': e.trimAutoWhitespace,
    };

ValidAnnotatedEditOperation _insert(int line, int column, String text) =>
    ValidAnnotatedEditOperation(
      null,
      Range(line, column, line, column),
      text,
      false,
      false,
      false,
    );

ValidAnnotatedEditOperation _replace(
        int sl, int sc, int el, int ec, String text) =>
    ValidAnnotatedEditOperation(
      null,
      Range(sl, sc, el, ec),
      text,
      false,
      false,
      false,
    );

/// Records `{state, events}` for one model operation, mirroring the capture's
/// `record(label)` helper (without the label, which the test supplies).
class _StepRecorder {
  _StepRecorder(this.model) {
    model.attach();
    model.onDidChangeContent(_onEvent);
  }

  final TextModel model;
  final List<TextModelContentChangedEvent> events =
      <TextModelContentChangedEvent>[];

  void _onEvent(TextModelContentChangedEvent e) => events.add(e);

  Map<String, dynamic> record() {
    final Map<String, dynamic> step = <String, dynamic>{
      'state': _stateJson(model),
      'events': events.map(_eventJson).toList(),
    };
    events.clear();
    return step;
  }
}

void _expectSteps(
    List<Map<String, dynamic>> actual, List<dynamic> expected, String reason) {
  expect(actual.length, expected.length, reason: '$reason: step count');
  for (int i = 0; i < expected.length; i++) {
    final Map<String, dynamic> e = expected[i] as Map<String, dynamic>;
    expect(actual[i]['state'], e['state'],
        reason: '$reason[${e['label'] ?? i}]: state');
    expect(actual[i]['events'], e['events'],
        reason: '$reason[${e['label'] ?? i}]: events');
  }
}

TextModel _createWithOptions(String text, Map<String, dynamic> options) {
  return TextModel.createFromString(
    text,
    defaultEOL: options['defaultEOL'] as int? ?? DefaultEndOfLine.lf,
    tabSize: options['tabSize'] as int? ?? 4,
    indentSize: options['indentSize'] ?? 4,
    insertSpaces: options['insertSpaces'] as bool? ?? true,
    detectIndentation: options['detectIndentation'] as bool? ?? false,
    trimAutoWhitespace: options['trimAutoWhitespace'] as bool? ?? true,
  );
}

TextModelUpdateOptions _updateOptions(Map<String, dynamic> update) =>
    TextModelUpdateOptions(
      tabSize: update['tabSize'] as int?,
      indentSize: update['indentSize'],
      insertSpaces: update['insertSpaces'] as bool?,
      trimAutoWhitespace: update['trimAutoWhitespace'] as bool?,
    );

void main() {
  final Map<String, dynamic> reference = _loadReference();

  test('reference provenance includes the decoration and textModel sources', () {
    final Map<String, dynamic> meta =
        reference['meta'] as Map<String, dynamic>;
    expect(meta['upstreamRepo'], 'microsoft/vscode');
    expect(
      (meta['upstreamTestFiles'] as Map<String, dynamic>).keys,
      containsAll(<String>[
        'src/vs/editor/test/common/model/textModel.test.ts',
        'src/vs/editor/test/common/model/textModelSearch.test.ts',
        'src/vs/editor/test/common/model/modelDecorations.test.ts',
      ]),
    );
  });

  group('setEOL / getEndOfLineSequence', () {
    for (final dynamic entry in reference['eolSwitchCases'] as List<dynamic>) {
      final Map<String, dynamic> c = entry as Map<String, dynamic>;
      test('${c['name']} matches Upstream', () {
        final TextModel model = TextModel.createFromString(c['text'] as String);
        final _StepRecorder recorder = _StepRecorder(model);
        final List<Map<String, dynamic>> actual = <Map<String, dynamic>>[];

        // The capture stores `initial` and one `{label, eol, state, events}`
        // entry per setEOL call.
        final Map<String, dynamic> initial = c['initial'] as Map<String, dynamic>;
        final Map<String, dynamic> initialState =
            _stateJson(model);
        expect(initialState, initial, reason: 'initial state');
        // `_stateJson` carries the same keys as the capture's `stateOf`.
        expect(_stateJson(model), initial);

        final List<dynamic> steps = c['steps'] as List<dynamic>;
        final List<Map<String, dynamic>> expectedStates =
            <Map<String, dynamic>>[];
        for (final dynamic raw in steps) {
          final Map<String, dynamic> step = raw as Map<String, dynamic>;
          recorder.events.clear();
          model.setEOL(step['eol'] as int);
          final Map<String, dynamic> actualStep = recorder.record();
          actualStates.add(actualStep['state'] as Map<String, dynamic>);
          expect(actualStep['state'], step['state'],
              reason: '${step['label']}: state');
          expect(actualStep['events'], step['events'],
              reason: '${step['label']}: events');
          expectedStates.add(step['state'] as Map<String, dynamic>);
        }
        expect(actualStates, expectedStates);
        expect(actual, isEmpty);
        model.dispose();
      });
    }

    test('EOL change keeps decoration ranges and recomputes offsets', () {
      final Map<String, dynamic> c =
          reference['eolDecorationCases'] as Map<String, dynamic>;
      final TextModel model = TextModel.createFromString(c['text'] as String);
      final List<String> ids = model.deltaDecorations(
        const <String>[],
        <DecorationSpec>[
          for (int i = 0; i < 9; i++)
            DecorationSpec(
              range: Range(1, 2 + i, 4, 1),
              options: DecorationOptionsLike(
                description: 'test',
                className: 'myType${i + 1}',
              ),
            ),
        ],
      );

      List<Map<String, dynamic>> snapshot() => <Map<String, dynamic>>[
            for (final String id in ids)
              <String, dynamic>{
                'className': model.getDecorationOptions(id)?.className,
                'range': <int>[
                  model.getDecorationRange(id)!.startLineNumber,
                  model.getDecorationRange(id)!.startColumn,
                  model.getDecorationRange(id)!.endLineNumber,
                  model.getDecorationRange(id)!.endColumn,
                ],
              },
          ];

      model.applyEdits(<ValidAnnotatedEditOperation>[
        _insert(1, 1, 'x'),
      ]);
      expect(snapshot(), c['afterFirstEdit']);

      model.setEOL(EndOfLineSequence.crlf);
      model.applyEdits(<ValidAnnotatedEditOperation>[
        _insert(1, 1, 'x'),
      ]);
      expect(snapshot(), c['afterEolAndSecondEdit']);

      final List<Map<String, dynamic>> all =
          <Map<String, dynamic>>[
        for (final ModelDecoration d in model.getAllDecorations())
          <String, dynamic>{
            'range': <int>[
              d.range.startLineNumber,
              d.range.startColumn,
              d.range.endLineNumber,
              d.range.endColumn,
            ],
            'className': d.options.className,
          },
      ]..sort((Map<String, dynamic> a, Map<String, dynamic> b) {
            final List<int> ra = a['range'] as List<int>;
            final List<int> rb = b['range'] as List<int>;
            for (int i = 0; i < 4; i++) {
              if (ra[i] != rb[i]) return ra[i] - rb[i];
            }
            return ('${a['className']}').compareTo('${b['className']}');
          });
      expect(all, c['allSorted']);
      model.dispose();
    });
  });

  group('EOL + undo/redo events and alternative version', () {
    test('pushEOL groups with undo/redo match Upstream', () {
      final Map<String, dynamic> c =
          (reference['eolUndoRedoCases'] as List<dynamic>)[0]
              as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString('abc\ndef');
      final _StepRecorder rec = _StepRecorder(m);
      final List<Map<String, dynamic>> actual = <Map<String, dynamic>>[];

      actual.add(rec.record()); // initial
      m.pushEditOperations(
          null, <ValidAnnotatedEditOperation>[_replace(1, 1, 1, 2, 'X')], null);
      actual.add(rec.record());
      m.pushEOL(EndOfLineSequence.crlf);
      actual.add(rec.record());
      m.pushEditOperations(
          null, <ValidAnnotatedEditOperation>[_replace(2, 1, 2, 2, 'Y')], null);
      actual.add(rec.record());
      m.pushStackElement();
      actual.add(rec.record());
      m.pushEditOperations(
          null, <ValidAnnotatedEditOperation>[_insert(1, 1, 'Z')], null);
      actual.add(rec.record());
      m.pushStackElement();
      actual.add(rec.record());
      m.undo();
      actual.add(rec.record());
      m.undo();
      actual.add(rec.record());
      m.redo();
      actual.add(rec.record());
      m.redo();
      actual.add(rec.record());

      _expectSteps(actual, c['steps'] as List<dynamic>, c['name'] as String);
      m.dispose();
    });

    test('pushEOL alone is its own undo group', () {
      final Map<String, dynamic> c =
          (reference['eolUndoRedoCases'] as List<dynamic>)[1]
              as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString('a\nb');
      final _StepRecorder rec = _StepRecorder(m);
      final List<Map<String, dynamic>> actual = <Map<String, dynamic>>[];

      m.pushEditOperations(
          null, <ValidAnnotatedEditOperation>[_replace(1, 1, 1, 2, 'X')], null);
      actual.add(rec.record());
      m.pushStackElement();
      actual.add(rec.record());
      m.pushEOL(EndOfLineSequence.crlf);
      actual.add(rec.record());
      m.undo();
      actual.add(rec.record());
      m.redo();
      actual.add(rec.record());

      _expectSteps(actual, c['steps'] as List<dynamic>, c['name'] as String);
      m.dispose();
    });

    test('direct setEOL is not on the undo stack', () {
      final Map<String, dynamic> c =
          (reference['eolUndoRedoCases'] as List<dynamic>)[2]
              as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString('a\nb');
      final _StepRecorder rec = _StepRecorder(m);
      final List<Map<String, dynamic>> actual = <Map<String, dynamic>>[];

      m.pushEditOperations(
          null, <ValidAnnotatedEditOperation>[_replace(1, 1, 1, 2, 'X')], null);
      actual.add(rec.record());
      m.pushStackElement();
      actual.add(rec.record());
      m.setEOL(EndOfLineSequence.crlf);
      actual.add(rec.record());
      m.undo();
      actual.add(rec.record());
      m.redo();
      actual.add(rec.record());

      _expectSteps(actual, c['steps'] as List<dynamic>, c['name'] as String);
      m.dispose();
    });

    test('direct setEOL before an edit is captured as the element EOL', () {
      final Map<String, dynamic> c =
          (reference['eolUndoRedoCases'] as List<dynamic>)[3]
              as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString('a\nb');
      final _StepRecorder rec = _StepRecorder(m);
      final List<Map<String, dynamic>> actual = <Map<String, dynamic>>[];

      m.setEOL(EndOfLineSequence.crlf);
      actual.add(rec.record());
      m.pushEditOperations(
          null, <ValidAnnotatedEditOperation>[_replace(1, 1, 1, 2, 'X')], null);
      actual.add(rec.record());
      m.pushStackElement();
      actual.add(rec.record());
      m.undo();
      actual.add(rec.record());
      m.redo();
      actual.add(rec.record());

      _expectSteps(actual, c['steps'] as List<dynamic>, c['name'] as String);
      m.dispose();
    });

    test('getAlternativeVersionId tracks undo/redo/setEOL/setValue', () {
      final Map<String, dynamic> c =
          reference['alternativeVersionCases'] as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString('abc');
      final List<Map<String, dynamic>> actual = <Map<String, dynamic>>[];

      Map<String, dynamic> state() => <String, dynamic>{
            'versionId': m.getVersionId(),
            'alternativeVersionId': m.getAlternativeVersionId(),
            'value': m.getValue(),
            'eol': m.getEOL(),
            'canUndo': m.canUndo,
            'canRedo': m.canRedo,
          };
      void record() => actual.add(state());

      record();
      m.pushEditOperations(
          null, <ValidAnnotatedEditOperation>[_insert(1, 1, 'A')], null);
      record();
      m.pushStackElement();
      m.pushEditOperations(
          null, <ValidAnnotatedEditOperation>[_insert(1, 1, 'B')], null);
      record();
      m.pushStackElement();
      m.undo();
      record();
      m.undo();
      record();
      m.redo();
      record();
      m.redo();
      record();
      m.pushEditOperations(
          null, <ValidAnnotatedEditOperation>[_insert(1, 1, 'C')], null);
      record();
      m.pushStackElement();
      m.undo();
      record();
      m.pushEditOperations(
          null, <ValidAnnotatedEditOperation>[_insert(1, 1, 'D')], null);
      record();
      m.pushStackElement();
      m.setEOL(EndOfLineSequence.crlf);
      record();
      m.setValue('zzz\nyyy');
      record();

      final List<dynamic> expected = c['steps'] as List<dynamic>;
      expect(actual.length, expected.length);
      for (int i = 0; i < expected.length; i++) {
        final Map<String, dynamic> e = expected[i] as Map<String, dynamic>;
        expect(actual[i], e, reason: '${e['label']}');
      }
      m.dispose();
    });
  });

  group('options / getFormattingOptions / updateOptions', () {
    for (final dynamic entry
        in reference['optionCreationCases'] as List<dynamic>) {
      final Map<String, dynamic> c = entry as Map<String, dynamic>;
      test('options at creation: ${c['name']} matches Upstream', () {
        final TextModel model =
            _createWithOptions(c['text'] as String, c['options'] as Map<String, dynamic>);
        expect(_optionsJson(model.getOptions()), c['resolved']);
        expect(_formattingJson(model.getFormattingOptions()), c['formatting']);
        for (final dynamic row in c['normalize'] as List<dynamic>) {
          final Map<String, dynamic> r = row as Map<String, dynamic>;
          expect(model.normalizeIndentation(r['input'] as String), r['expected'],
              reason: 'normalizeIndentation(${jsonEncode(r['input'])})');
        }
        model.dispose();
      });
    }

    for (final dynamic entry
        in reference['optionUpdateCases'] as List<dynamic>) {
      final Map<String, dynamic> c = entry as Map<String, dynamic>;
      test('updateOptions: ${c['name']} matches Upstream', () {
        final TextModel model =
            _createWithOptions('', c['options'] as Map<String, dynamic>);
        final List<ModelOptionsChangedEvent> events =
            <ModelOptionsChangedEvent>[];
        model.onDidChangeOptions(events.add);

        final Map<String, dynamic> initial =
            c['initial'] as Map<String, dynamic>;
        expect(_optionsJson(model.getOptions()), initial['resolved']);
        expect(_formattingJson(model.getFormattingOptions()),
            initial['formatting']);

        for (final dynamic rawStep in c['steps'] as List<dynamic>) {
          final Map<String, dynamic> step = rawStep as Map<String, dynamic>;
          events.clear();
          model.updateOptions(
              _updateOptions(step['update'] as Map<String, dynamic>));
          expect(_optionsJson(model.getOptions()), step['resolved'],
              reason: '${step['update']}: resolved options');
          expect(_formattingJson(model.getFormattingOptions()),
              step['formatting'],
              reason: '${step['update']}: formatting options');
          expect(events.map(_optionsEventJson).toList(), step['events'],
              reason: '${step['update']}: change events');
          for (final dynamic row in step['normalize'] as List<dynamic>) {
            final Map<String, dynamic> r = row as Map<String, dynamic>;
            expect(model.normalizeIndentation(r['input'] as String),
                r['expected'],
                reason: '${step['update']}: normalize(${jsonEncode(r['input'])})');
          }
        }
        model.dispose();
      });
    }

    for (final dynamic entry
        in reference['detectIndentationMethodCases'] as List<dynamic>) {
      final Map<String, dynamic> c = entry as Map<String, dynamic>;
      test('detectIndentation(): ${c['name']} matches Upstream', () {
        final TextModel model =
            _createWithOptions(c['text'] as String, c['options'] as Map<String, dynamic>);
        final List<ModelOptionsChangedEvent> events =
            <ModelOptionsChangedEvent>[];
        model.onDidChangeOptions(events.add);

        final Map<String, dynamic> initial =
            c['initial'] as Map<String, dynamic>;
        expect(_optionsJson(model.getOptions()), initial['resolved']);
        expect(_formattingJson(model.getFormattingOptions()),
            initial['formatting']);

        for (final dynamic rawStep in c['steps'] as List<dynamic>) {
          final Map<String, dynamic> step = rawStep as Map<String, dynamic>;
          final Map<String, dynamic> call =
              step['call'] as Map<String, dynamic>;
          events.clear();
          model.detectIndentation(
              call['insertSpaces'] as bool, call['tabSize'] as int);
          expect(_optionsJson(model.getOptions()), step['resolved'],
              reason: '${call['insertSpaces']}/${call['tabSize']}: options');
          expect(_formattingJson(model.getFormattingOptions()),
              step['formatting'],
              reason: '${call['insertSpaces']}/${call['tabSize']}: formatting');
          expect(events.map(_optionsEventJson).toList(), step['events'],
              reason: '${call['insertSpaces']}/${call['tabSize']}: events');
        }
        model.dispose();
      });
    }

    for (final dynamic entry
        in reference['guessIndentationCases'] as List<dynamic>) {
      final Map<String, dynamic> c = entry as Map<String, dynamic>;
      test('guess indentation: ${c['name']} matches Upstream', () {
        for (final dynamic rawResult in c['results'] as List<dynamic>) {
          final Map<String, dynamic> result =
              rawResult as Map<String, dynamic>;
          final Map<String, dynamic> defaults =
              result['defaults'] as Map<String, dynamic>;
          final TextModel model = TextModel.createFromString(
            c['text'] as String,
            detectIndentation: true,
            tabSize: defaults['tabSize'] as int,
            insertSpaces: defaults['insertSpaces'] as bool,
          );
          final TextModelResolvedOptions options = model.getOptions();
          final String reason =
              'defaults insertSpaces=${defaults['insertSpaces']} '
              'tabSize=${defaults['tabSize']}';
          expect(options.insertSpaces, result['insertSpaces'],
              reason: '$reason: insertSpaces');
          expect(options.tabSize, result['tabSize'],
              reason: '$reason: tabSize');
          expect(options.indentSize, result['indentSize'],
              reason: '$reason: indentSize');
          expect(options.originalIndentSize, result['originalIndentSize'],
              reason: '$reason: originalIndentSize');
          model.dispose();
        }
      });
    }
  });
}
