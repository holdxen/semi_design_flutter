// Upstream-derived acceptance tests for the remaining `ITextModel` surface.
//
// Expectations come from the frozen VS Code HEAD runtime capture in
// `reference/upstream_text_model_remaining_reference.json`, produced by
// `reference/capture_upstream_text_model_remaining.mts` from the real
// `TextModel` (through `src/vs/editor/test/common/testTextModel.ts`). The
// upstream test sources that motivated the cases are:
//
//  * `modelInjectedText.test.ts` (injected-text decoration behaviour) and
//    `textModelEvents.ts` (`LineInjectedText.fromDecorations` /
//    `applyInjectedText` / `getFixedWidthInjectedTextRanges`);
//  * `cursor.test.ts` `removeAutoWhitespace*` and the `isAutoWhitespaceEdit`
//    buffer bookkeeping, replayed at the model level so the trim execution path
//    of `TextModel.pushEditOperations` is pinned without a code editor;
//  * `textModel.ts` `getCustomLineHeightsDecorations*`,
//    `getFontDecorationsInRange`, `getLineInjectedText` and
//    `ModelDecorationOptions` normalisation (`affectsFont`, `fontSize`,
//    `lineHeight` ceiling).
//
// No expectation is generated from the Dart implementation.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/decorations.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/interval_tree.dart'
    show DecorationOptionsLike;
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Map<String, dynamic> _loadReference() => jsonDecode(File(
            'test/monaco/textbuffer/reference/upstream_text_model_remaining_reference.json')
        .readAsStringSync()) as Map<String, dynamic>;

List<int> _rangeArr(IRange r) => <int>[
      r.startLineNumber,
      r.startColumn,
      r.endLineNumber,
      r.endColumn,
    ];

Map<String, dynamic> _injectedJson(Object? raw) {
  if (raw == null) return <String, dynamic>{};
  final ModelDecorationInjectedTextOptions o =
      ModelDecorationInjectedTextOptions.from(raw);
  return <String, dynamic>{
    'content': o.content,
    'inlineClassName': o.inlineClassName,
    'inlineClassNameAffectsLetterSpacing': o.inlineClassNameAffectsLetterSpacing,
    'widthInEm': o.widthInEm,
  };
}

Map<String, dynamic> _optionsJson(DecorationOptionsLike o) => <String, dynamic>{
      'description': o.description,
      'className': o.className,
      'showIfCollapsed': o.showIfCollapsed,
      'lineHeight': o.lineHeight,
      'affectsFont': o.affectsFont,
      'fontSize': o.fontSize,
      'fontFamily': o.fontFamily,
      'fontWeight': o.fontWeight,
      'fontStyle': o.fontStyle,
      'before': o.before == null ? null : _injectedJson(o.before),
      'after': o.after == null ? null : _injectedJson(o.after),
    };

Map<String, dynamic> _decorationJson(ModelDecoration d) => <String, dynamic>{
      'ownerId': d.ownerId,
      'range': _rangeArr(d.range),
      'options': _optionsJson(d.options),
    };

int _compareRows(Map<String, dynamic> a, Map<String, dynamic> b) {
  final List<int> ar = a['range'] as List<int>;
  final List<int> br = b['range'] as List<int>;
  for (int i = 0; i < 4; i++) {
    if (ar[i] != br[i]) return ar[i] - br[i];
  }
  final String ad =
      '${(a['options'] as Map<String, dynamic>?)?['description'] ?? a['description'] ?? ''}';
  final String bd =
      '${(b['options'] as Map<String, dynamic>?)?['description'] ?? b['description'] ?? ''}';
  return ad.compareTo(bd);
}

/// Sorts decorations like the capture does (range, then description), so tree
/// traversal order is not part of the contract.
List<Map<String, dynamic>> _sorted(Iterable<ModelDecoration> decorations) {
  final List<Map<String, dynamic>> rows =
      decorations.map(_decorationJson).toList();
  rows.sort(_compareRows);
  return rows;
}

Map<String, dynamic> _injectedLineTextJson(LineInjectedText t) =>
    <String, dynamic>{
      'ownerId': t.ownerId,
      'lineNumber': t.lineNumber,
      'column': t.column,
      'order': t.order,
      'content': t.options.content,
      'inlineClassName': t.options.inlineClassName,
      'widthInEm': t.options.widthInEm,
    };

List<Map<String, dynamic>> _fixedWidthJson(
        List<FixedWidthInjectedTextRange> ranges) =>
    <Map<String, dynamic>>[
      for (final FixedWidthInjectedTextRange r in ranges)
        <String, dynamic>{
          'startOffset': r.startOffset,
          'endOffset': r.endOffset,
          'widthInEm': r.widthInEm,
        },
    ];

Map<String, dynamic> _eventJson(TextModelContentChangedEvent e) =>
    <String, dynamic>{
      'changes': <Map<String, dynamic>>[
        for (final DocumentContentChange c in e.changes)
          <String, dynamic>{
            'range': _rangeArr(c.range),
            'rangeOffset': c.rangeOffset,
            'rangeLength': c.rangeLength,
            'text': c.text,
          },
      ],
      'versionId': e.versionId,
      'isUndoing': e.isUndoing,
      'isRedoing': e.isRedoing,
      'isFlush': e.isFlush,
      'isEolChange': e.isEolChange,
    };

ValidAnnotatedEditOperation _edit(int sl, int sc, int el, int ec, String text,
        {bool autoWhitespace = false}) =>
    ValidAnnotatedEditOperation(
      null,
      Range(sl, sc, el, ec),
      text,
      false,
      autoWhitespace,
      false,
    );

void main() {
  final Map<String, dynamic> ref = _loadReference();

  group('custom line heights (captured Upstream runtime)', () {
    test('getCustomLineHeightsDecorations* across add/edit/options/remove/setValue',
        () {
      final Map<String, dynamic> c = ref['lineHeightDecorationCase'] as Map<String, dynamic>;
      final List<dynamic> expectedStages = c['stages'] as List<dynamic>;

      final TextModel m = TextModel.createFromString('line1\nline2\nline3\nline4');
      final List<String> ids = m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(
            range: Range(1, 1, 1, 1),
            options: const DecorationOptionsLike(
                description: 'lh-line1', lineHeight: 2)),
        DecorationSpec(
            range: Range(2, 1, 3, 5),
            options: const DecorationOptionsLike(
                description: 'lh-2to3', lineHeight: 1.5)),
        DecorationSpec(
            range: Range(1, 2, 1, 3),
            options: const DecorationOptionsLike(
                description: 'lh-zero', lineHeight: 0)),
        DecorationSpec(
            range: Range(2, 1, 2, 2),
            options: const DecorationOptionsLike(
                description: 'no-lineheight', className: 'x')),
        DecorationSpec(
            range: Range(1, 1, 1, 1),
            options: const DecorationOptionsLike(
                description: 'font-only', fontSize: '14px')),
        DecorationSpec(
            range: Range(4, 1, 4, 1),
            options: const DecorationOptionsLike(
                description: 'lh-ceiling', lineHeight: 400)),
      ]);
      final List<String> owner1 = m.deltaDecorations(
        const <String>[],
        <DecorationSpec>[
          DecorationSpec(
              range: Range(3, 2, 3, 3),
              options: const DecorationOptionsLike(
                  description: 'lh-owner1', lineHeight: 2.5)),
        ],
        1,
      );

      Map<String, dynamic> snapshot(String label) => <String, dynamic>{
            'label': label,
            'allOwner0': _sorted(m.getCustomLineHeightsDecorations(0)),
            'allOwner1': _sorted(m.getCustomLineHeightsDecorations(1)),
            'inRangeOwner0': <String, dynamic>{
              '1:1-1:1': _sorted(m
                  .getCustomLineHeightsDecorationsInRange(Range(1, 1, 1, 1), 0)),
              '1:1-2:1': _sorted(m
                  .getCustomLineHeightsDecorationsInRange(Range(1, 1, 2, 1), 0)),
              '2:2-3:3': _sorted(m
                  .getCustomLineHeightsDecorationsInRange(Range(2, 2, 3, 3), 0)),
              '4:1-4:1': _sorted(m
                  .getCustomLineHeightsDecorationsInRange(Range(4, 1, 4, 1), 0)),
              '3:1-4:1': _sorted(m
                  .getCustomLineHeightsDecorationsInRange(Range(3, 1, 4, 1), 1)),
            },
          };

      final List<Map<String, dynamic>> stages = <Map<String, dynamic>>[
        snapshot('after add'),
      ];

      m.applyEdits(<ValidAnnotatedEditOperation>[_edit(1, 1, 1, 1, '\n')]);
      stages.add(snapshot('after insert line at top'));

      m.changeDecorations((DecorationChangeAccessor accessor) {
        accessor.changeDecorationOptions(
            ids[0],
            const DecorationOptionsLike(
                description: 'lh-line1-updated', lineHeight: 3.5));
        accessor.changeDecorationOptions(
            ids[3],
            const DecorationOptionsLike(
                description: 'now-lineheight', lineHeight: 2));
      });
      stages.add(snapshot('after changeDecorationOptions'));

      m.deltaDecorations(<String>[owner1[0]], const <DecorationSpec>[]);
      stages.add(snapshot('after remove owner1 decoration'));

      m.setValue('fresh\nlines');
      stages.add(snapshot('after setValue'));

      for (int i = 0; i < expectedStages.length; i++) {
        expect(stages[i], expectedStages[i], reason: 'stage ${i + 1}');
      }
      m.dispose();
    });
  });

  group('font decorations (captured Upstream runtime)', () {
    test('getFontDecorationsInRange and ModelDecorationOptions normalisation',
        () {
      final Map<String, dynamic> c = ref['fontDecorationCase'] as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString('line1\nline2\nline3\nline4');
      final List<String> ids = m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(
            range: Range(1, 1, 1, 3),
            options: const DecorationOptionsLike(
                description: 'font-size', fontSize: '14px')),
        DecorationSpec(
            range: Range(1, 5, 2, 2),
            options: const DecorationOptionsLike(
                description: 'font-family', fontFamily: 'monospace')),
        DecorationSpec(
            range: Range(2, 1, 2, 2),
            options: const DecorationOptionsLike(
                description: 'font-weight', fontWeight: 'bold')),
        DecorationSpec(
            range: Range(3, 1, 3, 1),
            options: const DecorationOptionsLike(
                description: 'font-style', fontStyle: 'italic')),
        DecorationSpec(
            range: Range(4, 1, 4, 1),
            options: const DecorationOptionsLike(
                description: 'explicit-affectsFont', affectsFont: true)),
        DecorationSpec(
            range: Range(2, 3, 2, 4),
            options: const DecorationOptionsLike(
              description: 'font-in-overview-ruler',
              fontSize: '12px',
              overviewRuler:
                  ModelDecorationOverviewRulerOptions(color: 'red', position: 4),
            )),
      ]);
      m.deltaDecorations(
        const <String>[],
        <DecorationSpec>[
          DecorationSpec(
              range: Range(3, 2, 3, 3),
              options: const DecorationOptionsLike(
                  description: 'font-owner1', fontWeight: 'bold')),
        ],
        1,
      );

      final List<List<int>> ranges = <List<int>>[
        <int>[1, 1, 1, 1],
        <int>[1, 1, 1, 3],
        <int>[1, 1, 2, 2],
        <int>[1, 5, 1, 6],
        <int>[2, 1, 2, 2],
        <int>[2, 3, 2, 4],
        <int>[3, 1, 3, 1],
        <int>[4, 1, 4, 1],
        <int>[1, 1, 3, 200],
      ];

      final Map<String, dynamic> actual = <String, dynamic>{
        'name': 'font decorations in range',
        'allOwner0': _sorted(m.getAllDecorations(0)),
        'allOwner1': _sorted(m.getAllDecorations(1)),
        'rangeOwner0': <Map<String, dynamic>>[
          for (final List<int> r in ranges)
            <String, dynamic>{
              'range': r,
              'decorations': _sorted(m.getFontDecorationsInRange(
                  Range(r[0], r[1], r[2], r[3]), 0)),
            },
        ],
        'rangeOwner1': _sorted(m.getFontDecorationsInRange(Range(1, 1, 4, 1), 1)),
        'optionsById': <Map<String, dynamic>>[
          for (final String id in ids)
            <String, dynamic>{
              'description': m.getDecorationOptions(id)!.description,
              'options': _optionsJson(m.getDecorationOptions(id)!),
            },
        ],
      };

      expect(actual['name'], c['name']);
      expect(actual['allOwner0'], c['allOwner0']);
      expect(actual['allOwner1'], c['allOwner1']);
      expect(actual['rangeOwner0'], c['rangeOwner0']);
      expect(actual['rangeOwner1'], c['rangeOwner1']);
      expect(actual['optionsById'], c['optionsById']);
      m.dispose();
    });
  });

  group('LineInjectedText / getLineInjectedText (captured Upstream runtime)', () {
    TextModel buildModel() {
      final TextModel m = TextModel.createFromString('line1\nline2 longer\nline3');
      m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(
            range: Range(1, 1, 1, 1),
            options: const DecorationOptionsLike(
                description: 'after-at-1-1',
                after: ModelDecorationInjectedTextOptions(content: 'after1'),
                showIfCollapsed: true)),
        DecorationSpec(
            range: Range(1, 1, 1, 1),
            options: const DecorationOptionsLike(
                description: 'before-at-1-1',
                before: ModelDecorationInjectedTextOptions(content: 'before1'),
                showIfCollapsed: true)),
        DecorationSpec(
            range: Range(1, 3, 1, 5),
            options: const DecorationOptionsLike(
                description: 'before-1-3-to-1-5',
                before: ModelDecorationInjectedTextOptions(content: 'b3'))),
        DecorationSpec(
            range: Range(1, 6, 1, 6),
            options: const DecorationOptionsLike(
                description: 'hidden-empty',
                after: ModelDecorationInjectedTextOptions(content: 'hidden'))),
        DecorationSpec(
            range: Range(1, 6, 1, 6),
            options: const DecorationOptionsLike(
                description: 'width-only',
                after: ModelDecorationInjectedTextOptions(
                    content: '', widthInEm: 1),
                showIfCollapsed: true)),
        DecorationSpec(
            range: Range(1, 6, 1, 6),
            options: const DecorationOptionsLike(
                description: 'end-after',
                after: ModelDecorationInjectedTextOptions(content: 'end'),
                showIfCollapsed: true)),
        DecorationSpec(
            range: Range(1, 3, 1, 3),
            options: const DecorationOptionsLike(
                description: 'same-column-a1',
                after: ModelDecorationInjectedTextOptions(content: 'a1'),
                showIfCollapsed: true)),
        DecorationSpec(
            range: Range(1, 3, 1, 3),
            options: const DecorationOptionsLike(
                description: 'same-column-a2',
                after: ModelDecorationInjectedTextOptions(content: 'a2'),
                showIfCollapsed: true)),
        DecorationSpec(
            range: Range(2, 1, 2, 1),
            options: const DecorationOptionsLike(
                description: 'width-only-2-1',
                after: ModelDecorationInjectedTextOptions(
                    content: 'x', widthInEm: 0.5),
                showIfCollapsed: true)),
        DecorationSpec(
            range: Range(2, 4, 2, 6),
            options: const DecorationOptionsLike(
                description: 'after-2-4-to-2-6',
                after: ModelDecorationInjectedTextOptions(content: 'y'))),
        DecorationSpec(
            range: Range(2, 6, 2, 6),
            options: const DecorationOptionsLike(
                description: 'before-2-6',
                before: ModelDecorationInjectedTextOptions(content: 'z'),
                showIfCollapsed: true)),
        DecorationSpec(
            range: Range(3, 1, 3, 4),
            options: const DecorationOptionsLike(
                description: 'both-sides',
                before: ModelDecorationInjectedTextOptions(content: '<'),
                after: ModelDecorationInjectedTextOptions(content: '>'))),
        DecorationSpec(
            range: Range(2, 2, 2, 2),
            options: const DecorationOptionsLike(
                description: 'styled',
                before: ModelDecorationInjectedTextOptions(
                    content: 'styled',
                    inlineClassName: 'my-inline',
                    inlineClassNameAffectsLetterSpacing: true,
                    widthInEm: 2),
                showIfCollapsed: true)),
      ]);
      m.deltaDecorations(
        const <String>[],
        <DecorationSpec>[
          DecorationSpec(
              range: Range(1, 2, 1, 2),
              options: const DecorationOptionsLike(
                  description: 'owner1-injection',
                  after: ModelDecorationInjectedTextOptions(content: 'o1'),
                  showIfCollapsed: true)),
        ],
        1,
      );
      return m;
    }

    test('decorations, getLineInjectedText and fromDecorations', () {
      final Map<String, dynamic> c = ref['injectedTextCase'] as Map<String, dynamic>;
      final TextModel m = buildModel();

      final List<LineInjectedText> line1 = m.getLineInjectedText(1);
      final List<LineInjectedText> line2 = m.getLineInjectedText(2);
      final List<LineInjectedText> line3 = m.getLineInjectedText(3);
      final List<LineInjectedText> fromDecorations =
          LineInjectedText.fromDecorations(m.getInjectedTextDecorations());

      final List<Map<String, dynamic>> injectedDecorations = m
          .getInjectedTextDecorations()
          .map((ModelDecoration d) => <String, dynamic>{
                'ownerId': d.ownerId,
                'range': _rangeArr(d.range),
                'before': d.options.before == null
                    ? null
                    : _injectedJson(d.options.before),
                'after': d.options.after == null
                    ? null
                    : _injectedJson(d.options.after),
                'showIfCollapsed': d.options.showIfCollapsed,
                'description': d.options.description,
              })
          .toList()
        ..sort(_compareRows);

      expect(injectedDecorations, c['injectedTextDecorations']);

      final Map<String, dynamic> expectedLine = c['getLineInjectedText'] as Map<String, dynamic>;
      expect(line1.map(_injectedLineTextJson).toList(), expectedLine['line1']);
      expect(line2.map(_injectedLineTextJson).toList(), expectedLine['line2']);
      expect(line3.map(_injectedLineTextJson).toList(), expectedLine['line3']);
      expect(m.getLineInjectedText(1, 1).map(_injectedLineTextJson).toList(),
          expectedLine['line1Owner1']);
      expect(fromDecorations.map(_injectedLineTextJson).toList(),
          c['fromDecorations']);

      // after an edit, injected text follows the decoration
      m.applyEdits(<ValidAnnotatedEditOperation>[_edit(2, 1, 2, 1, 'XX')]);
      expect(
        m.getLineInjectedText(2).map(_injectedLineTextJson).toList(),
        (c['afterEdit'] as Map<String, dynamic>)['line2'],
      );
      m.dispose();
    });

    test('applyInjectedText, getFixedWidthInjectedTextRanges, withText', () {
      final Map<String, dynamic> c = ref['injectedTextCase'] as Map<String, dynamic>;
      final TextModel m = buildModel();
      final List<LineInjectedText> line1 = m.getLineInjectedText(1);
      final List<LineInjectedText> line2 = m.getLineInjectedText(2);

      List<LineInjectedText> custom(List<List<dynamic>> items) =>
          <LineInjectedText>[
            for (final List<dynamic> item in items)
              LineInjectedText(
                0,
                1,
                item[0] as int,
                ModelDecorationInjectedTextOptions(
                  content: item[2] as String,
                  widthInEm: (item[3] as num).toDouble(),
                ),
                item[1] as int,
              ),
          ];

      final Map<String, List<LineInjectedText>?> applyInputs =
          <String, List<LineInjectedText>?>{
        'null': null,
        'empty': const <LineInjectedText>[],
        'line1': line1,
        'before-and-after-same-column': custom(<List<dynamic>>[
          <dynamic>[1, 0, 'X', 0],
          <dynamic>[1, 1, 'Y', 0],
        ]),
        'middle-columns-sorted': custom(<List<dynamic>>[
          <dynamic>[1, 0, 'A', 0],
          <dynamic>[3, 0, 'B', 0],
          <dynamic>[7, 1, 'E', 0],
        ]),
        'width-only-empty-content': custom(<List<dynamic>>[
          <dynamic>[3, 0, '', 1],
          <dynamic>[3, 0, 'Q', 0],
        ]),
      };
      const Map<String, String> lineTexts = <String, String>{
        'null': 'abcdef',
        'empty': 'abcdef',
        'line1': 'line1',
        'before-and-after-same-column': 'abcdef',
        'middle-columns-sorted': 'abcdef',
        'width-only-empty-content': 'abcdef',
      };

      final List<Map<String, dynamic>> applyResults =
          <Map<String, dynamic>>[
        for (final MapEntry<String, List<LineInjectedText>?> e
            in applyInputs.entries)
          <String, dynamic>{
            'label': e.key,
            'result': LineInjectedText.applyInjectedText(
                lineTexts[e.key]!, e.value),
          },
      ];
      expect(applyResults, c['applyInjectedText']);

      final Map<String, dynamic> fixed = (c['fixedWidthRanges'] as Map<String, dynamic>);
      expect(_fixedWidthJson(LineInjectedText.getFixedWidthInjectedTextRanges(line1)),
          fixed['line1']);
      expect(_fixedWidthJson(LineInjectedText.getFixedWidthInjectedTextRanges(line2)),
          fixed['line2']);
      expect(
        _fixedWidthJson(LineInjectedText.getFixedWidthInjectedTextRanges(custom(<List<dynamic>>[
          <dynamic>[1, 0, 'X', 2],
          <dynamic>[1, 1, 'Y', 0],
          <dynamic>[3, 0, '', 1],
          <dynamic>[3, 1, 'ZZ', 0.5],
        ]))),
        fixed['custom'],
      );
      expect(
          _fixedWidthJson(
              LineInjectedText.getFixedWidthInjectedTextRanges(null)),
          fixed['null']);

      expect(_injectedLineTextJson(line1[0].withText('changed')),
          c['withText']);
      m.dispose();
    });
  });

  group('trimAutoWhitespace execution path (captured Upstream runtime)', () {
    Map<String, dynamic> trimCase() => ref['trimCases'] as Map<String, dynamic>;

    test('enter twice trims the previous blank line (with undo/redo)', () {
      final Map<String, dynamic> c =
          trimCase()['enterTwice'] as Map<String, dynamic>;
      final List<dynamic> expectedStages = c['stages'] as List<dynamic>;

      final TextModel m = TextModel.createFromString('    some  line abc  ');
      m.attach();
      final List<TextModelContentChangedEvent> events =
          <TextModelContentChangedEvent>[];
      m.onDidChangeContent(events.add);

      Map<String, dynamic> snap(String label) => <String, dynamic>{
            'label': label,
            'lines': m.getLinesContent(),
            'versionId': m.getVersionId(),
            'events': <Map<String, dynamic>>[
              for (final TextModelContentChangedEvent e in events)
                _eventJson(e),
            ],
          };
      void clearEvents() => events.clear();

      final List<Map<String, dynamic>> stages = <Map<String, dynamic>>[];

      m.pushEditOperations(
        null,
        <ValidAnnotatedEditOperation>[_edit(1, 21, 1, 21, '\n    ', autoWhitespace: true)],
        null,
      );
      stages.add(snap('after enter 1'));
      clearEvents();

      m.pushEditOperations(
        null,
        <ValidAnnotatedEditOperation>[_edit(2, 5, 2, 5, '\n    ', autoWhitespace: true)],
        null,
      );
      stages.add(snap('after enter 2'));
      clearEvents();

      m.pushEditOperations(
        null,
        <ValidAnnotatedEditOperation>[_edit(3, 5, 3, 5, '\n    ', autoWhitespace: true)],
        null,
      );
      stages.add(snap('after enter 3'));
      clearEvents();

      m.undo();
      stages.add(snap('after undo'));
      clearEvents();

      m.redo();
      stages.add(snap('after redo'));

      for (int i = 0; i < expectedStages.length; i++) {
        expect(stages[i], expectedStages[i], reason: 'stage ${i + 1}');
      }
      m.dispose();
    });

    test('all-whitespace line keeps its indent when a new line is added', () {
      final Map<String, dynamic> c =
          trimCase()['allWhitespace'] as Map<String, dynamic>;
      final List<dynamic> expectedStages = c['stages'] as List<dynamic>;

      final TextModel m = TextModel.createFromString('    ');
      m.attach();
      final List<TextModelContentChangedEvent> events =
          <TextModelContentChangedEvent>[];
      m.onDidChangeContent(events.add);

      Map<String, dynamic> snap(String label) => <String, dynamic>{
            'label': label,
            'lines': m.getLinesContent(),
            'events': <Map<String, dynamic>>[
              for (final TextModelContentChangedEvent e in events)
                _eventJson(e),
            ],
          };
      void clearEvents() => events.clear();

      final List<Map<String, dynamic>> stages = <Map<String, dynamic>>[];
      m.pushEditOperations(
        null,
        <ValidAnnotatedEditOperation>[_edit(1, 5, 1, 5, '\n    ', autoWhitespace: true)],
        null,
      );
      stages.add(snap('after enter 1'));
      clearEvents();
      m.pushEditOperations(
        null,
        <ValidAnnotatedEditOperation>[_edit(2, 5, 2, 5, '\n    ', autoWhitespace: true)],
        null,
      );
      stages.add(snap('after enter 2'));

      for (int i = 0; i < expectedStages.length; i++) {
        expect(stages[i], expectedStages[i], reason: 'stage ${i + 1}');
      }
      m.dispose();
    });

    test('trimAutoWhitespace: false keeps whitespace', () {
      final Map<String, dynamic> c =
          trimCase()['disabled'] as Map<String, dynamic>;
      final List<dynamic> expectedStages = c['stages'] as List<dynamic>;
      final TextModel m = TextModel.createFromString('    ',
          trimAutoWhitespace: false);
      final List<Map<String, dynamic>> stages = <Map<String, dynamic>>[];
      m.pushEditOperations(
        null,
        <ValidAnnotatedEditOperation>[_edit(1, 5, 1, 5, '\n    ', autoWhitespace: true)],
        null,
      );
      stages.add(<String, dynamic>{
        'label': 'after enter 1',
        'lines': m.getLinesContent(),
      });
      m.pushEditOperations(
        null,
        <ValidAnnotatedEditOperation>[_edit(2, 5, 2, 5, '\n    ', autoWhitespace: true)],
        null,
      );
      stages.add(<String, dynamic>{
        'label': 'after enter 2',
        'lines': m.getLinesContent(),
      });
      expect(stages, expectedStages);
      m.dispose();
    });

    test('cursor heuristic and newline conflicts', () {
      final Map<String, dynamic> c = trimCase()['cursorHeuristic'] as Map<String, dynamic>;

      Map<String, dynamic> run(List<Selection>? beforeCursorState) {
        final TextModel m = TextModel.createFromString(
            '    some  line abc  \nline2\nline3');
        m.attach();
        final List<TextModelContentChangedEvent> events =
            <TextModelContentChangedEvent>[];
        m.onDidChangeContent(events.add);
        m.pushEditOperations(
          null,
          <ValidAnnotatedEditOperation>[
            _edit(1, 21, 1, 21, '\n    ', autoWhitespace: true)
          ],
          null,
        );
        events.clear();
        m.pushEditOperations(
          beforeCursorState,
          <ValidAnnotatedEditOperation>[_edit(4, 5, 4, 5, 'X')],
          null,
        );
        final Map<String, dynamic> result = <String, dynamic>{
          'beforeCursorState': beforeCursorState == null
              ? null
              : <Map<String, dynamic>>[
                  for (final Selection s in beforeCursorState)
                    <String, dynamic>{'selection': _rangeArr(s)},
                ],
          'lines': m.getLinesContent(),
          'events': <Map<String, dynamic>>[
            for (final TextModelContentChangedEvent e in events) _eventJson(e),
          ],
        };
        m.dispose();
        return result;
      }

      expect(run(null), c['noCursorState']);
      expect(run(<Selection>[Selection(1, 1, 1, 1)]), c['cursorOnLine1']);
      expect(run(<Selection>[Selection(4, 1, 4, 1)]), c['cursorOnEditedLine']);

      final Map<String, dynamic> conflictAndNewline =
          trimCase()['conflictAndNewlineExceptions'] as Map<String, dynamic>;

      TextModel candidateModel() {
        final TextModel m = TextModel.createFromString(
            '    some  line abc  \nline2');
        m.pushEditOperations(
          null,
          <ValidAnnotatedEditOperation>[
            _edit(1, 21, 1, 21, '\n    ', autoWhitespace: true)
          ],
          null,
        );
        return m;
      }

      final TextModel conflict = candidateModel();
      conflict.pushEditOperations(
          null,
          <ValidAnnotatedEditOperation>[_edit(2, 1, 2, 5, 'text')],
          null);
      expect(conflict.getLinesContent(),
          conflictAndNewline['conflictLines']);
      conflict.dispose();

      final TextModel newlineAfter = candidateModel();
      newlineAfter.pushEditOperations(
          null,
          <ValidAnnotatedEditOperation>[_edit(2, 5, 2, 5, '\nX')],
          null);
      expect(newlineAfter.getLinesContent(),
          conflictAndNewline['newlineAfterLines']);
      newlineAfter.dispose();

      final TextModel newlineBefore = candidateModel();
      newlineBefore.pushEditOperations(
          null,
          <ValidAnnotatedEditOperation>[_edit(2, 1, 2, 1, '\n')],
          null);
      expect(newlineBefore.getLinesContent(),
          conflictAndNewline['newlineBeforeLines']);
      newlineBefore.dispose();
    });

    test('applyEdits records trim candidates', () {
      final Map<String, dynamic> c =
          trimCase()['applyEditsRecordsCandidates'] as Map<String, dynamic>;
      final List<dynamic> expectedStages = c['stages'] as List<dynamic>;
      final TextModel m =
          TextModel.createFromString('    some  line abc  \nline2');
      m.attach();
      final List<TextModelContentChangedEvent> events =
          <TextModelContentChangedEvent>[];
      m.onDidChangeContent(events.add);

      Map<String, dynamic> snap(String label) => <String, dynamic>{
            'label': label,
            'lines': m.getLinesContent(),
            'events': <Map<String, dynamic>>[
              for (final TextModelContentChangedEvent e in events)
                _eventJson(e),
            ],
          };
      void clearEvents() => events.clear();

      final List<Map<String, dynamic>> stages = <Map<String, dynamic>>[];
      m.applyEdits(<ValidAnnotatedEditOperation>[
        _edit(1, 21, 1, 21, '\n    ', autoWhitespace: true)
      ]);
      stages.add(snap('after applyEdits auto whitespace'));
      clearEvents();
      m.pushEditOperations(
        null,
        <ValidAnnotatedEditOperation>[
          _edit(2, 5, 2, 5, '\n    ', autoWhitespace: true)
        ],
        null,
      );
      stages.add(snap('after pushEditOperations'));

      for (int i = 0; i < expectedStages.length; i++) {
        expect(stages[i], expectedStages[i], reason: 'stage ${i + 1}');
      }
      m.dispose();
    });

    test('trimAutoWhitespace option toggled between edits', () {
      final Map<String, dynamic> c =
          trimCase()['optionsToggled'] as Map<String, dynamic>;
      final List<dynamic> expectedStages = c['stages'] as List<dynamic>;
      final TextModel m =
          TextModel.createFromString('    some  line abc  \nline2');
      final List<Map<String, dynamic>> stages = <Map<String, dynamic>>[];
      m.pushEditOperations(
        null,
        <ValidAnnotatedEditOperation>[
          _edit(1, 21, 1, 21, '\n    ', autoWhitespace: true)
        ],
        null,
      );
      stages.add(<String, dynamic>{
        'label': 'after enter 1',
        'lines': m.getLinesContent(),
      });
      m.updateOptions(const TextModelUpdateOptions(trimAutoWhitespace: false));
      m.pushEditOperations(
        null,
        <ValidAnnotatedEditOperation>[_edit(2, 5, 2, 5, '\n')],
        null,
      );
      stages.add(<String, dynamic>{
        'label': 'after edit with trim off',
        'lines': m.getLinesContent(),
      });
      m.updateOptions(const TextModelUpdateOptions(trimAutoWhitespace: true));
      m.pushEditOperations(
        null,
        <ValidAnnotatedEditOperation>[_edit(2, 5, 2, 5, '\n')],
        null,
      );
      stages.add(<String, dynamic>{
        'label': 'after edit with trim back on',
        'lines': m.getLinesContent(),
      });
      expect(stages, expectedStages);
      m.dispose();
    });
  });

  group('decoration providers (Upstream source semantics)', () {
    TextModel buildProviderModel({
      required List<BracketPairDecorationInfo> brackets,
      required bool enabled,
      bool independent = false,
      List<FontTokenAnnotation>? fontAnnotations,
    }) {
      final ColorizedBracketPairsDecorationProvider bracketProvider =
          ColorizedBracketPairsDecorationProvider(
        getBracketsInRange: (Range range, bool onlyColorizedBrackets) =>
            brackets
                .where((BracketPairDecorationInfo b) =>
                    Range.areIntersectingOrTouching(b.range, range))
                .toList(),
        getLineCount: () => 4,
        enabled: enabled,
        independentColorPoolPerBracketType: independent,
      );
      final TokenizationFontDecorationProvider fontProvider =
          TokenizationFontDecorationProvider(
        getAnnotationsInRange: (Range range) =>
            (fontAnnotations ?? const <FontTokenAnnotation>[])
                .where((FontTokenAnnotation a) =>
                    Range.areIntersectingOrTouching(a.range, range))
                .toList(),
        getLineCount: () => 4,
        getLineMaxColumn: (int lineNumber) => 10,
      );
      return TextModel.createFromString(
        'line1\nline2\nline3\nline4',
        decorationProvider: bracketProvider,
        fontTokenDecorationProvider: fontProvider,
      );
    }

    test('bracket pair colorization provider decorations merge into queries', () {
      final List<BracketPairDecorationInfo> brackets = <BracketPairDecorationInfo>[
        BracketPairDecorationInfo(
            range: Range(1, 1, 1, 2), nestingLevel: 0),
        BracketPairDecorationInfo(
            range: Range(2, 1, 2, 2), nestingLevel: 31),
        BracketPairDecorationInfo(
            range: Range(3, 1, 3, 2),
            nestingLevel: 1,
            nestingLevelOfEqualBracketType: 5),
        BracketPairDecorationInfo(
            range: Range(4, 1, 4, 2), nestingLevel: 2, isInvalid: true),
      ];

      final TextModel m = buildProviderModel(brackets: brackets, enabled: true);
      final List<ModelDecoration> all = m.getAllDecorations(0);
      // Provider decorations are appended after tree decorations.
      expect(all.map((ModelDecoration d) => d.id).toList(), <String>[
        'bracket[1,1 -> 1,2]-0',
        'bracket[2,1 -> 2,2]-31',
        'bracket[3,1 -> 3,2]-1',
        'bracket[4,1 -> 4,2]-2',
      ]);
      expect(all[0].ownerId, 0);
      expect(all[0].options.description, 'BracketPairColorization');
      expect(all[0].options.className, 'bracket-highlighting-0');
      expect(all[1].options.className, 'bracket-highlighting-1');
      expect(all[2].options.className, 'bracket-highlighting-1');
      expect(all[3].options.className, 'unexpected-closing-bracket');

      // class name uses nestingLevelOfEqualBracketType when independent pools
      final TextModel independent = buildProviderModel(
          brackets: brackets, enabled: true, independent: true);
      final List<ModelDecoration> independentAll =
          independent.getAllDecorations(0);
      expect(independentAll[2].options.className, 'bracket-highlighting-5');
      expect(independentAll[0].options.className, 'bracket-highlighting-0');

      // getDecorationsInRange / getLineDecorations use the provider for the range
      expect(
        m
            .getLineDecorations(2)
            .map((ModelDecoration d) => d.id)
            .toList(),
        <String>['bracket[2,1 -> 2,2]-31'],
      );
      expect(
        m
            .getDecorationsInRange(Range(1, 1, 2, 2))
            .map((ModelDecoration d) => d.id)
            .toList(),
        <String>['bracket[1,1 -> 1,2]-0', 'bracket[2,1 -> 2,2]-31'],
      );
      // minimap-only queries exclude bracket-pair decorations
      expect(
          m.getDecorationsInRange(Range(1, 1, 4, 2), 0, false, false, true)
              .where((ModelDecoration d) => d.id.startsWith('bracket'))
              .length,
          0);

      // disabled provider yields no decorations
      final TextModel disabled =
          buildProviderModel(brackets: brackets, enabled: false);
      expect(disabled.getAllDecorations(0), isEmpty);
      expect(disabled.getLineDecorations(2), isEmpty);

      // getFontDecorationsInRange never consults the bracket provider
      expect(m.getFontDecorationsInRange(Range(1, 1, 4, 2)), isEmpty);

      m.dispose();
      independent.dispose();
      disabled.dispose();
    });

    test('font token provider decorations feed custom line heights and queries',
        () {
      final List<FontTokenAnnotation> annotations = <FontTokenAnnotation>[
        FontTokenAnnotation(
          decorationId: 'font-1',
          range: Range(1, 1, 1, 3),
          fontFamily: 'My Font',
          fontSizeMultiplier: 1.25,
          lineHeightMultiplier: 1.5,
        ),
        FontTokenAnnotation(
          decorationId: 'font-2',
          range: Range(2, 1, 2, 2),
          fontFamily: 'monospace',
        ),
        FontTokenAnnotation(
          decorationId: 'font-3',
          range: Range(3, 1, 3, 2),
          fontSizeMultiplier: 0,
        ),
      ];
      final TextModel m = buildProviderModel(
          brackets: const <BracketPairDecorationInfo>[],
          enabled: true,
          fontAnnotations: annotations);

      expect(
        m
            .getCustomLineHeightsDecorations(0)
            .map((ModelDecoration d) => d.id)
            .toList(),
        <String>['font-1', 'font-2', 'font-3'],
      );

      final List<ModelDecoration> all = m.getAllDecorations(0);
      expect(all.map((ModelDecoration d) => d.id).toList(),
          <String>['font-1', 'font-2', 'font-3']);
      final ModelDecoration first = all[0];
      expect(first.ownerId, 0);
      expect(first.options.description, 'FontOptionDecoration');
      expect(first.options.className, 'font-decoration-my-font-1-25');
      expect(first.options.lineHeight, 1.5);
      expect(first.options.affectsFont, isTrue);
      expect(all[2].options.className, 'font-decoration-default-0');
      expect(all[2].options.affectsFont, isFalse);

      // filterFontDecorations skips font-affecting entries in range queries
      expect(
        m
            .getDecorationsInRange(Range(1, 1, 3, 2), 0, false, true)
            .map((ModelDecoration d) => d.id)
            .toList(),
        <String>['font-3'],
      );
      // getFontDecorationsInRange only searches the decoration tree
      expect(m.getFontDecorationsInRange(Range(1, 1, 3, 2)), isEmpty);
      // custom line heights in range include provider decorations
      expect(
        m
            .getCustomLineHeightsDecorationsInRange(Range(1, 1, 1, 3), 0)
            .map((ModelDecoration d) => d.id)
            .toList(),
        <String>['font-1'],
      );

      m.dispose();
    });
  });
}
