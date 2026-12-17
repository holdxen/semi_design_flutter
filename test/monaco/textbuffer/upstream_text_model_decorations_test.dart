// Upstream-derived acceptance tests for the TextModel decoration API.
//
// Expectations come from the frozen VS Code HEAD runtime capture in
// `reference/upstream_text_model_reference.json`, produced by
// `reference/capture_upstream_text_model.mts` from
// `src/vs/editor/test/common/model/modelDecorations.test.ts` and the real
// `TextModel`. No expectation is generated from the Dart implementation.
//
// Ported Upstream cases (see reference README for the mapping):
//  * `modelDecorations.test.ts`: single/line/full-line/multiple-line
//    decorations, removing/changing decorations, decoration events (add /
//    change / remove / edit / no-op), the 14-case editing matrix, `collapseOn
//    ReplaceEdit` (#41492), `deltaDecorations` 1-3 and result-respects-input,
//    `removeAllDecorationsWithOwnerId`, `getDecorationOptions` hover update
//    (#4317), hover copy content, injected text, and `getDecorationsInRange`
//    (#16922).
//  * `textModel.ts`: `changeDecorations` accessor semantics (batched event,
//    invalid accessor after callback), `getLine(s)Decorations`,
//    `getOverviewRulerDecorations`, `getAllMarginDecorations`,
//    `getInjectedTextDecorations`, and decoration-range clamping via
//    `_validateRangeRelaxedNoAllocations`.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/decorations.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/interval_tree.dart'
    show DecorationOptionsLike, TrackedRangeStickiness;
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart'
    show ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Map<String, dynamic> _loadReference() => jsonDecode(
        File('test/monaco/textbuffer/reference/upstream_text_model_reference.json')
            .readAsStringSync()) as Map<String, dynamic>;

List<int> _rangeArr(IRange r) => <int>[
      r.startLineNumber,
      r.startColumn,
      r.endLineNumber,
      r.endColumn,
    ];

Map<String, dynamic> _injectedJson(Object? raw) {
  final ModelDecorationInjectedTextOptions o =
      ModelDecorationInjectedTextOptions.from(raw);
  return <String, dynamic>{
    'content': o.content,
    'inlineClassName': o.inlineClassName,
    'widthInEm': o.widthInEm,
  };
}

Map<String, dynamic>? _optionsJson(DecorationOptionsLike? o) {
  if (o == null) return null;
  final Object? overviewRuler = o.overviewRuler;
  final Object? minimap = o.minimap;
  return <String, dynamic>{
    'description': o.description,
    'className': o.className,
    'glyphMarginClassName': o.glyphMarginClassName,
    'lineNumberClassName': o.lineNumberClassName,
    'stickiness': o.stickiness,
    'collapseOnReplaceEdit': o.collapseOnReplaceEdit,
    'isWholeLine': o.isWholeLine,
    'showIfCollapsed': o.showIfCollapsed,
    'zIndex': o.zIndex,
    'hoverMessage': o.hoverMessage,
    'hoverMessageCopyContent': o.hoverMessageCopyContent,
    'overviewRuler': overviewRuler is ModelDecorationOverviewRulerOptions
        ? <String, dynamic>{
            'color': overviewRuler.color,
            'darkColor': overviewRuler.darkColor,
            'position': overviewRuler.position,
          }
        : overviewRuler,
    'minimap': minimap is ModelDecorationMinimapOptions
        ? <String, dynamic>{'position': minimap.position}
        : minimap,
    'after': o.after == null ? null : _injectedJson(o.after),
    'before': o.before == null ? null : _injectedJson(o.before),
    'lineHeight': o.lineHeight,
  };
}

Map<String, dynamic> _decorationJson(ModelDecoration d) => <String, dynamic>{
      'ownerId': d.ownerId,
      'range': _rangeArr(d.range),
      'options': _optionsJson(d.options),
    };

int _compareRange(List<int> a, List<int> b) {
  for (int i = 0; i < 4; i++) {
    if (a[i] != b[i]) return a[i] - b[i];
  }
  return 0;
}

/// Sorts decorations the same way the capture does so tree traversal order is
/// not part of the contract.
List<Map<String, dynamic>> _sorted(Iterable<ModelDecoration> decorations) {
  final List<Map<String, dynamic>> rows =
      decorations.map(_decorationJson).toList();
  rows.sort((Map<String, dynamic> a, Map<String, dynamic> b) {
    final int rangeCmp = _compareRange(
        a['range'] as List<int>, b['range'] as List<int>);
    if (rangeCmp != 0) return rangeCmp;
    final String ac = '${(a['options'] as Map<String, dynamic>)['className'] ?? ''}';
    final String bc = '${(b['options'] as Map<String, dynamic>)['className'] ?? ''}';
    if (ac != bc) return ac.compareTo(bc);
    final int ownerCmp = (a['ownerId'] as int) - (b['ownerId'] as int);
    if (ownerCmp != 0) return ownerCmp;
    final String ad =
        '${(a['options'] as Map<String, dynamic>)['description'] ?? ''}';
    final String bd =
        '${(b['options'] as Map<String, dynamic>)['description'] ?? ''}';
    return ad.compareTo(bd);
  });
  return rows;
}

Map<String, dynamic> _flags(ModelDecorationsChangedEvent e) =>
    <String, dynamic>{
      'affectsMinimap': e.affectsMinimap,
      'affectsOverviewRuler': e.affectsOverviewRuler,
      'affectsGlyphMargin': e.affectsGlyphMargin,
      'affectsLineNumber': e.affectsLineNumber,
    };

ValidAnnotatedEditOperation _edit(int sl, int sc, int el, int ec, String text) =>
    ValidAnnotatedEditOperation(
      null,
      Range(sl, sc, el, ec),
      text,
      false,
      false,
      false,
    );

DecorationSpec _spec(IRange range, DecorationOptionsLike options) =>
    DecorationSpec(range: range is Range ? range : Range(range.startLineNumber,
        range.startColumn, range.endLineNumber, range.endColumn), options: options);

void main() {
  final Map<String, dynamic> reference = _loadReference();

  group('decoration creation and queries', () {
    test('matches Upstream creation, line queries and option routing', () {
      final Map<String, dynamic> c =
          reference['decorationBasicCases'] as Map<String, dynamic>;
      final Map<String, dynamic> expectedBasic =
          c['basic'] as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString(
          expectedBasic['text'] as String);

      final List<DecorationSpec> specs = <DecorationSpec>[
        _spec(
          Range(1, 1, 1, 2),
          const DecorationOptionsLike(
              description: 'test', className: 'myType'),
        ),
        _spec(
          Range(1, 2, 3, 2),
          const DecorationOptionsLike(description: 'test', className: 'multi'),
        ),
        _spec(
          Range(2, 1, 2, 3),
          const DecorationOptionsLike(
            description: 'test',
            className: 'ruler',
            overviewRuler: ModelDecorationOverviewRulerOptions(
                color: '#ff0000', position: OverviewRulerLane.center),
          ),
        ),
        _spec(
          Range(2, 1, 2, 2),
          const DecorationOptionsLike(
              description: 'test', glyphMarginClassName: 'gm'),
        ),
        _spec(
          Range(1, 1, 1, 2),
          const DecorationOptionsLike(
            description: 'test',
            minimap: ModelDecorationMinimapOptions(
                position: MinimapPosition.inline),
          ),
        ),
        _spec(
          Range(3, 1, 3, 2),
          const DecorationOptionsLike(
              description: 'test', lineNumberClassName: 'ln'),
        ),
        _spec(
          Range(1, 1, 1, 2),
          const DecorationOptionsLike(
            description: 'test',
            className: 'whole-line',
            isWholeLine: true,
            zIndex: 5,
            showIfCollapsed: true,
            stickiness: TrackedRangeStickiness.neverGrowsWhenTypingAtEdges,
            collapseOnReplaceEdit: true,
          ),
        ),
      ];
      final List<String> ids = m.deltaDecorations(const <String>[], specs);
      expect(ids.length, expectedBasic['createdCount']);
      expect(ids.toSet().length, ids.length,
          reason: 'generated decoration ids are unique');
      expect(expectedBasic['idsUnique'], isTrue);

      expect(_sorted(m.getAllDecorations()), expectedBasic['all']);
      expect(_sorted(m.getLineDecorations(1)), expectedBasic['line1']);
      expect(_sorted(m.getLineDecorations(2)), expectedBasic['line2']);
      expect(_sorted(m.getLineDecorations(3)), expectedBasic['line3']);
      expect(_sorted(m.getLineDecorations(4)), expectedBasic['line4']);
      expect(_sorted(m.getLineDecorations(5)), expectedBasic['line5']);
      expect(_sorted(m.getLineDecorations(99)), expectedBasic['line99']);
      expect(_sorted(m.getLinesDecorations(1, 2)), expectedBasic['lines1to2']);
      expect(
          _sorted(m.getLinesDecorations(2, 99)), expectedBasic['lines2to99']);
      expect(_sorted(m.getLinesDecorations(0, 0)), expectedBasic['lines0to0']);
      expect(_sorted(m.getOverviewRulerDecorations()),
          expectedBasic['overviewRuler']);
      expect(_sorted(m.getAllMarginDecorations()), expectedBasic['margin']);
      expect(_sorted(m.getInjectedTextDecorations()),
          expectedBasic['injectedText']);
      expect(_rangeArr(m.getDecorationRange(ids[0])!),
          expectedBasic['firstRange']);
      expect(_optionsJson(m.getDecorationOptions(ids[0])),
          expectedBasic['firstOptions']);
      expect(m.getDecorationRange('does-not-exist'),
          expectedBasic['missingRange']);
      expect(m.getDecorationOptions('does-not-exist'),
          expectedBasic['missingOptions']);

      m.dispose();
    });

    test('reusing, shrinking and deleting decorations matches Upstream', () {
      final Map<String, dynamic> c =
          reference['decorationBasicCases'] as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString(
          <String>[
            'This is a text',
            'That has multiple lines',
            'And is very friendly',
            'Towards testing',
          ].join('\n'));

      final List<String> initialIds = m.deltaDecorations(
        const <String>[],
        <DecorationSpec>[
          _spec(Range(1, 1, 1, 2),
              const DecorationOptionsLike(description: 'test', className: 'a')),
          _spec(Range(1, 2, 1, 3),
              const DecorationOptionsLike(description: 'test', className: 'b')),
          _spec(Range(1, 3, 1, 4),
              const DecorationOptionsLike(description: 'test', className: 'c')),
        ],
      );
      final List<String> updatedIds = m.deltaDecorations(
        initialIds,
        <DecorationSpec>[
          _spec(Range(1, 2, 1, 3),
              const DecorationOptionsLike(description: 'test', className: 'a')),
          _spec(Range(1, 3, 1, 4),
              const DecorationOptionsLike(description: 'test', className: 'b')),
          _spec(Range(1, 4, 1, 5),
              const DecorationOptionsLike(description: 'test', className: 'c')),
        ],
      );
      final Map<String, dynamic> afterReuse =
          c['afterReuse'] as Map<String, dynamic>;
      expect(
        <bool>[
          for (int i = 0; i < updatedIds.length; i++)
            updatedIds[i] == initialIds[i],
        ],
        afterReuse['reused'],
      );
      expect(_sorted(m.getAllDecorations()), afterReuse['all']);

      final List<String> shrunkIds =
          m.deltaDecorations(updatedIds, <DecorationSpec>[
        _spec(Range(1, 2, 1, 3),
            const DecorationOptionsLike(description: 'test', className: 'a')),
        _spec(Range(1, 3, 1, 4),
            const DecorationOptionsLike(description: 'test', className: 'b')),
      ]);
      final Map<String, dynamic> afterShrink =
          c['afterShrink'] as Map<String, dynamic>;
      expect(shrunkIds.length, afterShrink['count']);
      expect(_sorted(m.getAllDecorations()), afterShrink['all']);
      expect(m.getDecorationRange(updatedIds[2]), afterShrink['deletedRange']);

      final List<String> deleted = m.deltaDecorations(shrunkIds, <DecorationSpec>[]);
      final Map<String, dynamic> afterDelete =
          c['afterDelete'] as Map<String, dynamic>;
      expect(deleted, afterDelete['ids']);
      expect(m.getAllDecorations().length, afterDelete['count']);
      expect(_sorted(m.getAllDecorations()), afterDelete['all']);
      m.dispose();
    });

    test('deltaDecorations matrices match Upstream', () {
      final List<dynamic> matrix =
          reference['decorationDeltaMatrixCases'] as List<dynamic>;
      final List<String> text = <String>[
        'This is a text',
        'That has multiple lines',
        'And is very friendly',
        'Towards testing',
      ];
      for (final dynamic raw in matrix) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        final TextModel m =
            TextModel.createFromString(text.join('\n'));
        List<DecorationSpec> toSpecs(List<dynamic> rows) => <DecorationSpec>[
              for (final dynamic row in rows)
                _spec(
                  Range(
                    (row as List<dynamic>)[1] as int,
                    row[2] as int,
                    row[3] as int,
                    row[4] as int,
                  ),
                  DecorationOptionsLike(
                    description: 'test',
                    className: row[0] as String,
                  ),
                ),
            ];
        List<Map<String, dynamic>> read(List<String> ids) {
          final List<Map<String, dynamic>> rows = <Map<String, dynamic>>[
            for (final String id in ids)
              <String, dynamic>{
                'className': m.getDecorationOptions(id)?.className,
                'range': _rangeArr(m.getDecorationRange(id)!),
              },
          ];
          rows.sort((Map<String, dynamic> a, Map<String, dynamic> b) {
            final String ac = '${a['className']}';
            final String bc = '${b['className']}';
            if (ac != bc) return ac.compareTo(bc);
            return _compareRange(
                a['range'] as List<int>, b['range'] as List<int>);
          });
          return rows;
        }

        final List<String> initialIds =
            m.deltaDecorations(const <String>[], toSpecs(c['decorations'] as List<dynamic>));
        expect(initialIds.length, c['initialIdsCount'],
            reason: '${c['name']}: initial id count');
        expect(m.getAllDecorations().length, c['initialCountAfter'],
            reason: '${c['name']}: count after initial');
        expect(read(initialIds), c['initial'],
            reason: '${c['name']}: initial decorations');

        final List<String> newIds = m.deltaDecorations(
            initialIds, toSpecs(c['newDecorations'] as List<dynamic>));
        expect(newIds.length, c['newIdsCount'],
            reason: '${c['name']}: new id count');
        expect(m.getAllDecorations().length, c['newCountAfter'],
            reason: '${c['name']}: count after update');
        expect(read(newIds), c['new'],
            reason: '${c['name']}: updated decorations');
        m.dispose();
      }
    });

    test('decoration ranges are clamped like Upstream', () {
      final Map<String, dynamic> c =
          reference['decorationRangeClampCases'] as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString('Hello world!');
      final List<String> ids = m.deltaDecorations(
        const <String>[],
        <DecorationSpec>[
          _spec(
            Range(1, 1, 100, 1),
            const DecorationOptionsLike(
                description: 'test', className: 'clamped-end'),
          ),
          _spec(
            Range(0, 0, 0, 0),
            const DecorationOptionsLike(
                description: 'test', className: 'clamped-start'),
          ),
          _spec(
            Range(1, 50, 1, 60),
            const DecorationOptionsLike(
                description: 'test', className: 'clamped-column'),
          ),
        ],
      );
      expect(<List<int>>[
        for (final String id in ids) _rangeArr(m.getDecorationRange(id)!),
      ], c['ranges']);
      expect(_sorted(m.getAllDecorations()), c['all']);
      m.dispose();
    });
  });

  group('changeDecorations accessor', () {
    test('matches Upstream step by step', () {
      final Map<String, dynamic> c =
          reference['decorationAccessorCase'] as Map<String, dynamic>;
      final List<dynamic> expectedSteps = c['steps'] as List<dynamic>;
      final TextModel m = TextModel.createFromString('Hello world,\nHow are you?');
      final List<ModelDecorationsChangedEvent> events =
          <ModelDecorationsChangedEvent>[];
      m.attach();
      m.onDidChangeDecorations(events.add);
      List<Map<String, dynamic>> takeEvents() => <Map<String, dynamic>>[
            for (final ModelDecorationsChangedEvent e in events) _flags(e),
          ];
      void resetEvents() => events.clear();
      int stepIndex = 0;
      void expectStep(Map<String, dynamic> actual) {
        final Map<String, dynamic> expected =
            Map<String, dynamic>.of(expectedSteps[stepIndex] as Map<String, dynamic>)
              ..remove('label');
        expect(actual, expected,
            reason: '${(expectedSteps[stepIndex] as Map<String, dynamic>)['label']}');
        stepIndex++;
      }

      String addedId = '';
      final int returnValue = m.changeDecorations((DecorationChangeAccessor a) {
        addedId = a.addDecoration(
            Range(1, 1, 1, 3),
            const DecorationOptionsLike(
                description: 'test', className: 'added'));
        return 42;
      })!;
      final Object? addedIdValue = addedId;
      expectStep(<String, dynamic>{
        'returnValue': returnValue,
        'addedIdIsString': addedIdValue is String,
        'all': _sorted(m.getAllDecorations()),
        'events': takeEvents(),
      });
      resetEvents();

      final List<String> batchIds = m.changeDecorations(
          (DecorationChangeAccessor a) => <String>[
                a.addDecoration(
                    Range(1, 2, 1, 5),
                    const DecorationOptionsLike(
                      description: 'test',
                      className: 'batch-ruler',
                      overviewRuler: ModelDecorationOverviewRulerOptions(
                          color: '#ff0000'),
                    )),
                a.addDecoration(
                    Range(2, 1, 2, 4),
                    const DecorationOptionsLike(
                      description: 'test',
                      className: 'batch-minimap',
                      minimap: ModelDecorationMinimapOptions(
                          position: MinimapPosition.inline),
                    )),
              ])!;
      expectStep(<String, dynamic>{
        'count': batchIds.length,
        'all': _sorted(m.getAllDecorations()),
        'events': takeEvents(),
      });
      resetEvents();

      m.deltaDecorations(const <String>[], const <DecorationSpec>[]);
      m.changeDecorations(
          (DecorationChangeAccessor a) => a.deltaDecorations(
              const <String>[], const <DecorationSpec>[]));
      expectStep(<String, dynamic>{'events': takeEvents()});
      resetEvents();

      expectStep(<String, dynamic>{
        'options': _optionsJson(m.getDecorationOptions(addedId)),
      });

      m.changeDecorations((DecorationChangeAccessor a) {
        a.changeDecoration(addedId, Range(0, 0, 99, 99));
      });
      expectStep(<String, dynamic>{
        'range': _rangeArr(m.getDecorationRange(addedId)!),
        'events': takeEvents(),
      });
      resetEvents();

      m.changeDecorations((DecorationChangeAccessor a) {
        a.changeDecorationOptions(
            addedId,
            const DecorationOptionsLike(
              description: 'test',
              className: 'changed',
              overviewRuler: ModelDecorationOverviewRulerOptions(
                  color: '#00ff00'),
            ));
      });
      expectStep(<String, dynamic>{
        'options': _optionsJson(m.getDecorationOptions(addedId)),
        'overviewRuler': _sorted(m.getOverviewRulerDecorations()),
        'events': takeEvents(),
      });
      resetEvents();

      m.changeDecorations((DecorationChangeAccessor a) {
        a.changeDecorationOptions(
            addedId,
            const DecorationOptionsLike(
                description: 'test', className: 'changed'));
      });
      expectStep(<String, dynamic>{
        'options': _optionsJson(m.getDecorationOptions(addedId)),
        'overviewRulerCount': m.getOverviewRulerDecorations().length,
        'events': takeEvents(),
      });
      resetEvents();

      m.changeDecorations(
          (DecorationChangeAccessor a) => a.removeDecoration(addedId));
      expectStep(<String, dynamic>{
        'count': m.getAllDecorations().length,
        'all': _sorted(m.getAllDecorations()),
        'events': takeEvents(),
      });
      resetEvents();

      DecorationChangeAccessor? accessorRef;
      m.changeDecorations((DecorationChangeAccessor a) {
        accessorRef = a;
        return 1;
      });
      bool invalidAccessorThrew = false;
      try {
        accessorRef!.addDecoration(
            Range(1, 1, 1, 1),
            const DecorationOptionsLike(description: 'late'));
      } on StateError {
        invalidAccessorThrew = true;
      }
      expectStep(<String, dynamic>{
        'invalidAccessorThrew': invalidAccessorThrew,
        'events': takeEvents(),
      });
      resetEvents();

      m.changeDecorations(
          (DecorationChangeAccessor a) => a.addDecoration(
              Range(1, 1, 1, 2),
              const DecorationOptionsLike(
                  description: 'test', className: 'owned')),
          7);
      expectStep(<String, dynamic>{
        'owner7': _sorted(m.getAllDecorations(7)),
        'all': _sorted(m.getAllDecorations()),
        'events': takeEvents(),
      });
      expect(stepIndex, expectedSteps.length);
      m.dispose();
    });

    test('a throwing callback is contained and yields null (Dart-only)', () {
      final TextModel m = TextModel.createFromString('abc');
      DecorationChangeAccessor? accessorRef;
      final int? result = m.changeDecorations((DecorationChangeAccessor a) {
        accessorRef = a;
        a.addDecoration(Range(1, 1, 1, 2),
            const DecorationOptionsLike(description: 'before-throw'));
        throw StateError('boom');
      });
      expect(result, isNull);
      // The add before the throw still landed; the accessor is invalid and no
      // exception escaped the callback (Upstream routes it to onUnexpectedError).
      expect(m.getAllDecorations(), hasLength(1));
      expect(
        () => accessorRef!.addDecoration(
            Range(1, 1, 1, 1), const DecorationOptionsLike()),
        throwsStateError,
      );
      m.dispose();
    });
  });

  group('decoration events', () {
    test('edits, EOL and setValue match Upstream flags', () {
      final Map<String, dynamic> c =
          (reference['decorationEventCases'] as List<dynamic>)[0]
              as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString('abc\ndef');
      final List<ModelDecorationsChangedEvent> events =
          <ModelDecorationsChangedEvent>[];
      m.attach();
      m.onDidChangeDecorations(events.add);
      List<Map<String, dynamic>> take() => <Map<String, dynamic>>[
            for (final ModelDecorationsChangedEvent e in events) _flags(e),
          ];
      void reset() => events.clear();
      final List<dynamic> expectedSteps = c['steps'] as List<dynamic>;
      int i = 0;
      void expectStep(List<Map<String, dynamic>> actual) {
        final Map<String, dynamic> e =
            expectedSteps[i] as Map<String, dynamic>;
        expect(actual, e['events'], reason: '${e['label']}');
        i++;
      }

      m.applyEdits(<ValidAnnotatedEditOperation>[_edit(1, 1, 1, 1, 'X')]);
      expectStep(take());
      reset();
      m.deltaDecorations(const <String>[], <DecorationSpec>[
        _spec(Range(1, 1, 1, 2),
            const DecorationOptionsLike(description: 'test', className: 'plain')),
      ]);
      expectStep(take());
      reset();
      m.applyEdits(<ValidAnnotatedEditOperation>[_edit(1, 1, 1, 1, 'Y')]);
      expectStep(take());
      reset();
      m.setEOL(EndOfLineSequence.crlf);
      expectStep(take());
      reset();
      m.setValue('zzz');
      expectStep(take());
      expect(i, expectedSteps.length);
      m.dispose();
    });

    test('affected flags per option match Upstream', () {
      final Map<String, dynamic> c =
          (reference['decorationEventCases'] as List<dynamic>)[1]
              as Map<String, dynamic>;
      final Map<String, DecorationOptionsLike> optionsByCase =
          <String, DecorationOptionsLike>{
        'plain': const DecorationOptionsLike(
            description: 'test', className: 'plain'),
        'overviewRuler': const DecorationOptionsLike(
          description: 'test',
          overviewRuler: ModelDecorationOverviewRulerOptions(color: '#ff0000'),
        ),
        'minimap': const DecorationOptionsLike(
          description: 'test',
          minimap: ModelDecorationMinimapOptions(
              position: MinimapPosition.inline),
        ),
        'glyphMargin': const DecorationOptionsLike(
            description: 'test', glyphMarginClassName: 'gm'),
        'lineNumber': const DecorationOptionsLike(
            description: 'test', lineNumberClassName: 'ln'),
        'all four': const DecorationOptionsLike(
          description: 'test',
          overviewRuler: ModelDecorationOverviewRulerOptions(color: '#ff0000'),
          minimap: ModelDecorationMinimapOptions(
              position: MinimapPosition.inline),
          glyphMarginClassName: 'gm',
          lineNumberClassName: 'ln',
        ),
      };
      for (final dynamic raw in c['steps'] as List<dynamic>) {
        final Map<String, dynamic> step = raw as Map<String, dynamic>;
        final String name = step['name'] as String;
        final TextModel m = TextModel.createFromString('abc\ndef');
        final List<ModelDecorationsChangedEvent> events =
            <ModelDecorationsChangedEvent>[];
        m.attach();
      m.onDidChangeDecorations(events.add);
        final List<String> ids = m.deltaDecorations(const <String>[], <DecorationSpec>[
          _spec(Range(1, 1, 1, 2), optionsByCase[name]!),
        ]);
        expect(events.map(_flags).toList(), step['added'],
            reason: '$name: added flags');
        events.clear();
        m.deltaDecorations(ids, const <DecorationSpec>[]);
        expect(events.map(_flags).toList(), step['removed'],
            reason: '$name: removed flags');
        m.dispose();
      }
    });

    test('batch and edit events match Upstream', () {
      final Map<String, dynamic> c =
          (reference['decorationEventCases'] as List<dynamic>)[2]
              as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString('abc\ndef');
      final List<ModelDecorationsChangedEvent> events =
          <ModelDecorationsChangedEvent>[];
      m.attach();
      m.onDidChangeDecorations(events.add);
      m.changeDecorations((DecorationChangeAccessor a) {
        a.addDecoration(
            Range(1, 1, 1, 2),
            const DecorationOptionsLike(
                description: 'test', className: 'plain'));
        a.addDecoration(
            Range(1, 2, 1, 3),
            const DecorationOptionsLike(
              description: 'test',
              overviewRuler: ModelDecorationOverviewRulerOptions(color: '#ff0000'),
            ));
        a.addDecoration(
            Range(2, 1, 2, 2),
            const DecorationOptionsLike(
              description: 'test',
              minimap: ModelDecorationMinimapOptions(
                  position: MinimapPosition.inline),
            ));
      });
      final Map<String, dynamic> expectedBatch =
          c['batch'] as Map<String, dynamic>;
      expect(_sorted(m.getAllDecorations()).length,
          expectedBatch['countAfterBatch']);
      expect(events.map(_flags).toList(), expectedBatch['events'],
          reason: 'batch add emits one deferred event');
      events.clear();

      m.changeDecorations((DecorationChangeAccessor a) {
        a.addDecoration(
            Range(1, 1, 1, 2),
            const DecorationOptionsLike(
              description: 'test',
              overviewRuler: ModelDecorationOverviewRulerOptions(color: '#ff0000'),
              minimap: ModelDecorationMinimapOptions(
                  position: MinimapPosition.inline),
              glyphMarginClassName: 'gm',
              lineNumberClassName: 'ln',
            ));
      });
      events.clear();
      m.applyEdits(<ValidAnnotatedEditOperation>[_edit(1, 1, 1, 1, 'Z')]);
      expect(events.map(_flags).toList(), c['editWithRichDecoration'],
          reason: 'edit event with a rich decoration');
      events.clear();

      m.removeAllDecorationsWithOwnerId(0);
      final Map<String, dynamic> expectedRemoveAll =
          c['removeAllDecorationsWithOwnerId'] as Map<String, dynamic>;
      expect(m.getAllDecorations().length, expectedRemoveAll['count']);
      expect(events.map(_flags).toList(), expectedRemoveAll['events'],
          reason: 'removeAllDecorationsWithOwnerId emits no event');
      m.dispose();
    });

    test('changeDecorationOptions flag transitions match Upstream', () {
      final Map<String, dynamic> c =
          (reference['decorationEventCases'] as List<dynamic>)[3]
              as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString('abc\ndef');
      final List<ModelDecorationsChangedEvent> events =
          <ModelDecorationsChangedEvent>[];
      m.attach();
      m.onDidChangeDecorations(events.add);
      final List<String> ids = m.deltaDecorations(const <String>[], <DecorationSpec>[
        _spec(Range(1, 1, 1, 2),
            const DecorationOptionsLike(description: 'test', className: 'plain')),
      ]);
      events.clear();

      m.changeDecorations((DecorationChangeAccessor a) {
        a.changeDecorationOptions(
            ids[0],
            const DecorationOptionsLike(
              description: 'test',
              className: 'plain',
              overviewRuler: ModelDecorationOverviewRulerOptions(color: '#ff0000'),
            ));
      });
      expect(events.map(_flags).toList(), c['addOverviewRuler']);
      events.clear();

      m.changeDecorations((DecorationChangeAccessor a) {
        a.changeDecorationOptions(
            ids[0],
            const DecorationOptionsLike(
                description: 'test', className: 'plain'));
      });
      expect(events.map(_flags).toList(), c['removeOverviewRuler']);
      m.dispose();
    });
  });

  group('decorations follow edits', () {
    test('14-case editing matrix matches Upstream and source expectations', () {
      const String text =
          'My First Line\r\n\t\tMy Second Line\n    Third Line\n\r\n1';
      for (final dynamic raw in
          reference['decorationEditingCases'] as List<dynamic>) {
        final Map<String, dynamic> c = raw as Map<String, dynamic>;
        final TextModel m = TextModel.createFromString(text);
        final List<dynamic> dec = c['decoration'] as List<dynamic>;
        final List<String> ids = m.deltaDecorations(const <String>[], <DecorationSpec>[
          _spec(
            Range(dec[0] as int, dec[1] as int, dec[2] as int, dec[3] as int),
            const DecorationOptionsLike(
                description: 'test', className: 'myType'),
          ),
        ]);
        final List<ValidAnnotatedEditOperation> edits =
            <ValidAnnotatedEditOperation>[
          for (final dynamic rawEdit in c['edits'] as List<dynamic>)
            _edit(
              (rawEdit as List<dynamic>)[0] as int,
              rawEdit[1] as int,
              rawEdit[2] as int,
              rawEdit[3] as int,
              rawEdit[4] as String,
            ),
        ];
        m.applyEdits(edits);
        expect(_rangeArr(m.getDecorationRange(ids[0])!), c['expected'],
            reason: '${c['name']}: range');
        expect(_sorted(m.getAllDecorations()), c['all'],
            reason: '${c['name']}: all decorations');
        m.dispose();
      }
    });

    test('collapseOnReplaceEdit collapses when the edit covers the range', () {
      final Map<String, dynamic> c =
          reference['decorationCollapseOnReplaceCase'] as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString('My First Line');
      final List<String> ids = m.deltaDecorations(const <String>[], <DecorationSpec>[
        _spec(
          Range(1, 2, 1, 14),
          const DecorationOptionsLike(
            description: 'test',
            stickiness: TrackedRangeStickiness.neverGrowsWhenTypingAtEdges,
            collapseOnReplaceEdit: true,
          ),
        ),
      ]);
      m.applyEdits(<ValidAnnotatedEditOperation>[
        _edit(1, 1, 1, 14,
            'Some new text that is longer than the previous one'),
      ]);
      expect(_rangeArr(m.getDecorationRange(ids[0])!), c['range']);
      m.dispose();
    });
  });

  group('decoration queries and option details', () {
    test('getDecorationsInRange matches Upstream (issue #16922)', () {
      final Map<String, dynamic> c =
          reference['decorationRangeQueryCases'] as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString(
          <String>['Hello world,', 'How are you?', 'Fine.', 'Good.'].join('\n'));
      final List<(int, int, int, int, String)> specs =
          <(int, int, int, int, String)>[
        (1, 1, 1, 1, '1'),
        (1, 13, 1, 13, '2'),
        (2, 1, 2, 1, '3'),
        (2, 1, 2, 4, '4'),
        (2, 8, 2, 13, '5'),
        (3, 1, 4, 6, '6'),
        (1, 1, 3, 6, 'x1'),
        (2, 5, 2, 8, 'x2'),
        (1, 1, 2, 8, 'x3'),
        (2, 5, 3, 1, 'x4'),
      ];
      m.deltaDecorations(
        const <String>[],
        <DecorationSpec>[
          for (final (int sl, int sc, int el, int ec, String cls) in specs)
            _spec(
              Range(sl, sc, el, ec),
              DecorationOptionsLike(description: 'test', className: cls),
            ),
        ],
      );
      List<String> classesAt(int sl, int sc, int el, int ec) {
        final List<String?> names = m
            .getDecorationsInRange(Range(sl, sc, el, ec))
            .map((ModelDecoration d) => d.options.className)
            .toList()
          ..sort((String? a, String? b) =>
              (a ?? '').compareTo(b ?? ''));
        return names.cast<String>();
      }

      expect(classesAt(2, 6, 2, 6), c['pointAt2_6']);
      expect(classesAt(1, 1, 1, 1), c['pointAt1_1']);
      expect(classesAt(0, 0, 99, 99), c['outOfRange']);
      expect(classesAt(99, 99, 99, 99), c['invalidRange']);
      m.dispose();
    });

    test('hover message and copy content updates match Upstream (#4317)', () {
      final Map<String, dynamic> c =
          reference['decorationHoverCases'] as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString('Hello world!');
      List<String> ids = m.deltaDecorations(const <String>[], <DecorationSpec>[
        _spec(
          Range(1, 1, 1, 5),
          const DecorationOptionsLike(
            description: 'test',
            hoverMessage: <String, String>{'value': 'hello1'},
            hoverMessageCopyContent: 'https://example.com',
          ),
        ),
      ]);
      expect(_optionsJson(m.getDecorationOptions(ids[0])), c['first']);

      ids = m.deltaDecorations(ids, <DecorationSpec>[
        _spec(
          Range(1, 1, 1, 5),
          const DecorationOptionsLike(
            description: 'test',
            hoverMessage: <String, String>{'value': 'hello2'},
          ),
        ),
      ]);
      expect(_optionsJson(m.getDecorationOptions(ids[0])), c['second']);

      m.changeDecorations((DecorationChangeAccessor a) {
        a.changeDecorationOptions(
            ids[0],
            const DecorationOptionsLike(
              description: 'test',
              hoverMessage: <String, String>{'value': 'hello2'},
              hoverMessageCopyContent: '',
            ));
      });
      expect(_optionsJson(m.getDecorationOptions(ids[0])), c['third']);

      m.changeDecorations((DecorationChangeAccessor a) {
        a.changeDecorationOptions(
            ids[0],
            const DecorationOptionsLike(
              description: 'test',
              hoverMessage: <String, String>{'value': 'hello2'},
            ));
      });
      expect(_optionsJson(m.getDecorationOptions(ids[0])), c['fourth']);
      m.dispose();
    });

    test('injected text decorations match Upstream routing', () {
      final Map<String, dynamic> c =
          reference['decorationInjectedCases'] as Map<String, dynamic>;
      final TextModel m = TextModel.createFromString('abc\ndef');
      final List<String> ids = m.deltaDecorations(const <String>[], <DecorationSpec>[
        _spec(
          Range(1, 1, 1, 1),
          const DecorationOptionsLike(
            description: 'collapsed after',
            after: <String, String>{'content': 'x'},
          ),
        ),
        _spec(
          Range(1, 1, 1, 2),
          const DecorationOptionsLike(
            description: 'after range',
            after: <String, String>{'content': 'y'},
          ),
        ),
        _spec(
          Range(1, 2, 1, 2),
          const DecorationOptionsLike(
            description: 'collapsed before, shown',
            showIfCollapsed: true,
            before: <String, String>{'content': 'z'},
          ),
        ),
        _spec(
          Range(2, 1, 2, 2),
          const DecorationOptionsLike(
            description: 'after line 2',
            after: <String, String>{'content': 'q'},
          ),
        ),
      ]);
      expect(_sorted(m.getAllDecorations()), c['all']);
      expect(_sorted(m.getInjectedTextDecorations()), c['injectedText']);
      expect(m.getOverviewRulerDecorations().length, c['overviewRulerCount']);
      expect(
        <Map<String, dynamic>?>[
          for (final String id in ids) _optionsJson(m.getDecorationOptions(id)),
        ],
        c['optionsById'],
      );
      m.dispose();
    });
  });
}
