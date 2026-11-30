// 1:1 replay of colorPickerParticipantUtils.ts.
// Truth: tool/ts2dart/_batch487_truth.cjs -> batch487_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/cancellation.dart' show CancellationToken;
import '../lib/src/monaco/base/common/color.dart' show Color, RGBA;
import '../lib/src/monaco/editor/common/core/edit_operation.dart'
    show ISingleEditOperation;
import '../lib/src/monaco/editor/common/core/range.dart' show IRange, Range;
import '../lib/src/monaco/editor/common/languages/default_document_colors_computer.dart'
    show IColor, IColorInformation;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color.dart'
    show DocumentColorProvider;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_model.dart'
    show ColorPickerModel, IColorPresentation;
import '../lib/src/monaco/editor/contrib/color_picker/browser/color_picker_participant_utils.dart'
    show BaseColor, IColorPickerTrackedRangeModel, createColorHover,
    updateColorPresentations, updateEditorModel;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch487_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

List<int> _r(IRange range) => <int>[
      range.startLineNumber,
      range.startColumn,
      range.endLineNumber,
      range.endColumn,
    ];

Range _rr(List<dynamic> r) =>
    Range(r[0] as int, r[1] as int, r[2] as int, r[3] as int);

IRange _ir(List<dynamic> r) => _rr(r);

class _Provider implements DocumentColorProvider {
  _Provider(this.presentations);

  final List<IColorPresentation>? presentations;
  final List<Map<String, Object?>> calls = <Map<String, Object?>>[];

  @override
  Future<List<IColorInformation>?> provideDocumentColors(
          Object model, CancellationToken token) =>
      Future.value(<IColorInformation>[]);

  @override
  Future<List<IColorPresentation>?> provideColorPresentations(
    Object model,
    IColorInformation colorInfo,
    CancellationToken token,
  ) {
    calls.add(<String, Object?>{
      'range': _r(colorInfo.range),
      'color': <num>[
        colorInfo.color.red,
        colorInfo.color.green,
        colorInfo.color.blue,
        colorInfo.color.alpha,
      ],
      'token': token == CancellationToken.none,
    });
    return Future.value(presentations);
  }
}

class _TextModel implements IColorPickerTrackedRangeModel {
  _TextModel(this.value);

  final String value;
  final Map<String, Object?> calls = <String, Object?>{};

  String getValueInRange(Object range) => value;

  @override
  Object setTrackedRange(Object? id, IRange range, int stickiness) {
    calls['stickiness'] = stickiness;
    calls['range'] = _r(range);
    return 'id1';
  }

  @override
  Range getTrackedRange(Object id) => _tracked!;
  Range? _tracked;
}

class _Editor {
  _Editor(this.tracked) {
    model = _TextModel('x').._tracked = tracked;
  }

  final Range tracked;
  late final _TextModel model;
  final List<Map<String, Object?>> edits = <Map<String, Object?>>[];
  int undoStops = 0;

  _TextModel getModel() => model;

  void executeEdits(String source, List<ISingleEditOperation> operations) {
    edits.add(<String, Object?>{
      'src': source,
      'edits': operations
          .map((ISingleEditOperation e) => <String, Object?>{
                'range': _r(e.range),
                'text': e.text,
                'forceMoveMarkers': e.forceMoveMarkers,
              })
          .toList(),
    });
  }

  void pushUndoStop() => undoStops++;
}

Map<String, Object?> _hover(BaseColor hover) => <String, Object?>{
      'range': _r(hover.range),
      'original': <num>[
        hover.model.originalColor.rgba.r,
        hover.model.originalColor.rgba.g,
        hover.model.originalColor.rgba.b,
        (hover.model.originalColor.rgba.a * 1000).round() / 1000,
      ],
      'labels': hover.model.colorPresentations
          .map((IColorPresentation p) => p.label)
          .toList(),
      'idx': hover.model.presentationIndex,
      'providerPresent': true,
    };

List<Map<String, Object?>> _serializedCalls(List<Map<String, Object?>> calls) =>
    calls;

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      (raw as List<dynamic>)[0] as String: raw[1],
  };

  test('createColorHover matches the real TS results', () async {
    {
      final _Provider provider = _Provider(<IColorPresentation>[
        IColorPresentation('#ff0000'),
        IColorPresentation('red'),
      ]);
      final BaseColor hover = await createColorHover(
        _TextModel('#ff0000'),
        IColorInformation(
          _rr(<dynamic>[1, 3, 1, 8]),
          IColor(1, 0, 0, 1),
        ),
        provider,
      );
      expect(_hover(hover), expected['createColorHover']);
    }
    {
      final BaseColor hover = await createColorHover(
        _TextModel('anything'),
        IColorInformation(
          _rr(<dynamic>[2, 7, 2, 12]),
          IColor(0.5, 0.25, 0, 0.75),
        ),
        _Provider(null),
      );
      expect(_hover(hover), expected['createColorHoverNullPresentations']);
    }
  });

  test('updateColorPresentations matches the real TS results', () async {
    final _Provider provider = _Provider(<IColorPresentation>[
      IColorPresentation('red'),
    ]);
    final BaseColor hover = await createColorHover(
      _TextModel('x'),
      IColorInformation(_rr(<dynamic>[1, 3, 1, 8]), IColor(1, 0, 0, 1)),
      provider,
    );
    await updateColorPresentations(
      _TextModel('x'),
      hover.model,
      Color(RGBA(0, 255, 0, 1)),
      _rr(<dynamic>[4, 9, 4, 14]),
      hover,
    );
    expect(
      <Object?>[
        hover.model.colorPresentations
            .map((IColorPresentation p) => p.label)
            .toList(),
        _serializedCalls(provider.calls),
      ],
      <Object?>[
        (expected['updateColorPresentations'] as Map<String, dynamic>)['labels'],
        (expected['updateColorPresentations'] as Map<String, dynamic>)['calls'],
      ],
    );
  });

  test('updateEditorModel matches the real TS results', () {
    {
      final _Editor editor = _Editor(_rr(<dynamic>[5, 11, 5, 16]));
      final ColorPickerModel model = ColorPickerModel(
        Color(RGBA(255, 0, 0, 1)),
        <IColorPresentation>[IColorPresentation('#ff0000')],
        0,
      );
      final Range out =
          updateEditorModel(editor, _rr(<dynamic>[1, 3, 1, 8]), model);
      expect(
        <Object?>[
          _r(out),
          <Object?>[
            editor.edits,
            editor.undoStops,
            editor.model.calls['stickiness'],
            editor.model.calls['range'],
          ],
        ],
        <Object?>[
          (expected['updateEditorModelDefault'] as Map<String, dynamic>)['out'],
          <Object?>[
            (expected['updateEditorModelDefault'] as Map<String, dynamic>)['calls']['edits'],
            (expected['updateEditorModelDefault'] as Map<String, dynamic>)['calls']['undoStops'],
            (expected['updateEditorModelDefault'] as Map<String, dynamic>)['calls']['stickiness'],
            (expected['updateEditorModelDefault'] as Map<String, dynamic>)['calls']['range'],
          ],
        ],
      );
    }
    {
      final _Editor editor = _Editor(_rr(<dynamic>[5, 11, 5, 16]));
      final ColorPickerModel model = ColorPickerModel(
        Color(RGBA(255, 0, 0, 1)),
        <IColorPresentation>[
          IColorPresentation('red',
              textEdit: ISingleEditOperation(
                _rr(<dynamic>[9, 2, 9, 7]),
                'EDIT',
                forceMoveMarkers: true,
              ),
              additionalTextEdits: <ISingleEditOperation>[
                ISingleEditOperation(
                  _rr(<dynamic>[10, 1, 10, 6]),
                  'EXTRA',
                  forceMoveMarkers: false,
                ),
              ]),
        ],
        0,
      );
      final Range out = updateEditorModel(
        editor,
        _rr(<dynamic>[1, 3, 1, 8]),
        model,
        <IRange>[
          _ir(<dynamic>[20, 1, 20, 6]),
          _ir(<dynamic>[21, 1, 21, 6]),
        ],
      );
      final Map<String, dynamic> exp =
          expected['updateEditorModelWithEdits'] as Map<String, dynamic>;
      final Map<String, dynamic> expCalls = exp['calls'] as Map<String, dynamic>;
      expect(
        <Object?>[
          _r(out),
          <Object?>[
            editor.edits,
            editor.undoStops,
            editor.model.calls['stickiness'],
            editor.model.calls['range'],
          ],
        ],
        <Object?>[
          exp['out'],
          <Object?>[
            expCalls['edits'],
            expCalls['undoStops'],
            expCalls['stickiness'],
            expCalls['range'],
          ],
        ],
      );
    }
  });
}
