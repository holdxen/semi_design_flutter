// 1:1 replay of editor/contrib/color_picker/browser/standalone_color_picker/standaloneColorPickerParticipant.ts
// (139 lines) against truth produced by tool/ts2dart/_batch774_truth.cjs (real
// TS + fake editor / hover context / color picker / color utils / services).
// Each case starts from a fresh _State; numbers are normalized with `toDouble()`
// recursively so JS numbers compare equal to Dart ints/doubles.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/cancellation.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/base/common/color.dart'
    show Color, RGBA;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange, Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/default_document_colors_computer.dart'
    show IColor, IColorInformation;
import 'package:semi_design_flutter/src/monaco/editor/contrib/color_picker/browser/color.dart'
    show DocumentColorProvider, IColorData;
import 'package:semi_design_flutter/src/monaco/editor/contrib/color_picker/browser/color_picker_model.dart'
    show ColorPickerModel, IColorPresentation;
import 'package:semi_design_flutter/src/monaco/editor/contrib/color_picker/browser/color_picker_participant_utils.dart'
    show BaseColor;
import 'package:semi_design_flutter/src/monaco/editor/contrib/color_picker/browser/standalone_color_picker/standalone_color_picker_participant.dart'
    as target;
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/hover_types.dart'
    show IEditorHoverRenderContext, IEditorHoverStatusBar;

final Map<String, Object?> _truth =
    (jsonDecode(File('tool/ts2dart/batch774_truth.json').readAsStringSync())
            as Map)
        .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  return value;
}

List<Object?> _descRange(Object? range) {
  if (range == null) return <Object?>[];
  final dynamic r = range;
  return <Object?>[
    r.startLineNumber,
    r.startColumn,
    r.endLineNumber,
    r.endColumn,
  ];
}

// ---------------------------------------------------------------------------
// Recorded fakes.
// ---------------------------------------------------------------------------
class _State {
  final List<Object?> journal = <Object?>[];
  int _counter = 0;
  final Map<String, Object?> options = <String, Object?>{
    'lineHeight': 20,
    'pixelRatio': 2,
  };
  bool hasModel = true;
  Object? detector;
  final List<IColorData> colors = <IColorData>[];
  final Map<ColorPickerModel, String> modelIds =
      <ColorPickerModel, String>{};
  void Function(Object)? contentListener;
  final Map<String, void Function(Color)> modelListeners =
      <String, void Function(Color)>{};

  String nextId(String prefix) {
    _counter++;
    return '$prefix:$_counter';
  }
}

class _FakeListener implements IDisposable {
  _FakeListener(this.state, this.name);

  final _State state;
  final String name;

  @override
  void dispose() {
    state.journal.add(<Object?>['listenerDispose', name]);
  }
}

class _FakeProvider implements DocumentColorProvider {
  _FakeProvider(this.id);

  final String id;

  @override
  Future<List<IColorInformation>?> provideDocumentColors(
          Object model, CancellationToken token) async =>
      <IColorInformation>[];

  @override
  Future<List<IColorPresentation>?> provideColorPresentations(
          Object model, IColorInformation colorInfo, CancellationToken token) async =>
      <IColorPresentation>[];
}

class _FakeColor extends Color {
  _FakeColor(super.rgba, this.id);

  final String id;
}

/// A real ColorPickerModel whose two colour events are captured so the replay
/// can fire them with deterministic fake colours.
class _FakePickerModel extends ColorPickerModel {
  _FakePickerModel(this.state, this.id, Color color)
      : super(color, <IColorPresentation>[], 0);

  final _State state;
  final String id;

  @override
  Event<Color> get onColorFlushed =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
        state.journal.add(<Object?>['listen', 'onColorFlushed']);
        state.modelListeners['onColorFlushed'] = listener as void Function(Color);
        return _FakeListener(state, 'onColorFlushed');
      };

  @override
  Event<Color> get onDidChangeColor =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
        state.journal.add(<Object?>['listen', 'onDidChangeColor']);
        state.modelListeners['onDidChangeColor'] = listener as void Function(Color);
        return _FakeListener(state, 'onDidChangeColor');
      };

  Future<void> fireFlushed(Color color) async {
    state.modelListeners['onColorFlushed']!(color);
  }

  void fireChanged(Color color) => state.modelListeners['onDidChangeColor']!(color);
}

_FakePickerModel _makeFakeModel(_State state, String id) {
  final _FakePickerModel model = _FakePickerModel(
      state, id, _FakeColor(RGBA(255, 0, 0, 255), state.nextId('color')));
  state.modelIds[model] = model.id;
  return model;
}

class _FakeEditor {
  _FakeEditor(this.state);

  final String id = 'editor';
  final _State state;
  Object? _model;

  bool hasModel() {
    state.journal.add(<Object?>['hasModel', state.hasModel]);
    return state.hasModel;
  }

  Object getModel() {
    _model ??= <String, Object?>{'id': 'editorModel'};
    return _model!;
  }

  Object getOption(Object option) {
    final String name = option == EditorOption.lineHeight
        ? 'lineHeight'
        : option == EditorOption.pixelRatio
            ? 'pixelRatio'
            : 'option:$option';
    final Object? value = state.options[name];
    state.journal.add(<Object?>['getOption', name, value]);
    return value as Object;
  }

  Object onDidChangeModelContent(void Function(Object e) cb) {
    state.contentListener = cb;
    state.journal.add(<Object?>['listen', 'onDidChangeModelContent']);
    return _FakeListener(state, 'onDidChangeModelContent');
  }

  void focus() {
    state.journal.add(<Object?>['focus']);
  }
}

class _FakeFragment {
  _FakeFragment(this.id);

  final String id;
}

class _FakeDomNode {
  _FakeDomNode(this.id);

  final String id;
}

class _FakeStatusBar implements IEditorHoverStatusBar {}

class _FakeContext implements IEditorHoverRenderContext {
  _FakeContext(this.state);

  final _State state;
  @override
  final Object fragment = _FakeFragment('fragment');
  @override
  IEditorHoverStatusBar get statusBar => _FakeStatusBar();

  @override
  void setMinimumDimensions(Object dimensions) {
    final dynamic d = dimensions;
    state.journal.add(<Object?>['setMinimumDimensions', d.width, d.height]);
  }

  @override
  void hide() {
    state.journal.add(<Object?>['hide']);
  }

  @override
  void focus() {
    state.journal.add(<Object?>['focusContext']);
  }

  @override
  void onContentsChanged() {}
}

class _FakeDimension {
  _FakeDimension(this.width, this.height);

  final num width;
  final num height;
}

class _FakeWidget implements IDisposable {
  _FakeWidget(this.state, this.id)
      : domNode = _FakeDomNode(state.nextId('domNode'));

  final _State state;
  final String id;
  final _FakeDomNode domNode;

  void layout() {
    state.journal.add(<Object?>['layout', id]);
  }

  @override
  void dispose() {
    state.journal.add(<Object?>['widgetDispose', id]);
  }
}

// ---------------------------------------------------------------------------
// Environment injection / helpers.
// ---------------------------------------------------------------------------
target.StandaloneColorPickerParticipantEnvironment _install(_State state) =>
    target.StandaloneColorPickerParticipantEnvironment(
      getColorDetector: (Object editor) {
        state.journal
            .add(<Object?>['colorDetectorGet', (editor as dynamic).id]);
        return state.detector;
      },
      getColors: (Object registry, Object model, CancellationToken token) async {
        state.journal.add(<Object?>[
          'getColors',
          (registry as Map<String, Object?>)['id'],
          (model as Map<String, Object?>)['id'],
          identical(token, CancellationToken.none) ? 'token:none' : 'token',
        ]);
        return state.colors;
      },
      createColorHover: (Object editorModel, IColorInformation colorInfo,
          DocumentColorProvider provider) async {
        final List<Object?> r = _descRange(colorInfo.range);
        state.journal.add(<Object?>[
          'createColorHover',
          r,
          (provider as _FakeProvider).id,
        ]);
        final _FakePickerModel model = _makeFakeModel(state, state.nextId('model'));
        return BaseColor(
          Range(r[0] as int, r[1] as int, r[2] as int, r[3] as int),
          model,
          provider,
        );
      },
      updateColorPresentations: (Object editorModel, ColorPickerModel model,
          Color color, Range range, BaseColor colorHover) async {
        state.journal.add(<Object?>[
          'updateColorPresentations',
          (editorModel as Map<String, Object?>)['id'],
          state.modelIds[model],
          (color as _FakeColor).id,
          _descRange(range),
          (colorHover.provider as _FakeProvider).id,
        ]);
      },
      updateEditorModel: (Object editor, Range range, ColorPickerModel model,
          List<IRange>? insertionRanges) {
        state.journal.add(<Object?>[
          'updateEditorModel',
          _descRange(range),
          state.modelIds[model],
          insertionRanges?.map(_descRange).toList(),
        ]);
        return Range(range.startLineNumber, range.startColumn + 1,
            range.endLineNumber, range.endColumn + 1);
      },
      createColorPickerWidget: (Object container, ColorPickerModel model,
          double pixelRatio, Object themeService, String type) {
        final _FakeWidget widget =
            _FakeWidget(state, state.nextId('widget'));
        state.journal.add(<Object?>[
          'widgetCreate',
          (container as _FakeFragment).id,
          state.modelIds[model],
          pixelRatio,
          (themeService as Map<String, Object?>)['id'],
          type,
        ]);
        return widget;
      },
      createDimension: (num width, num height) =>
          _FakeDimension(width, height),
    );

target.StandaloneColorPickerParticipant _makeParticipant(_State state) =>
    target.StandaloneColorPickerParticipant(
      _FakeEditor(state),
      <String, Object?>{'id': 'theme'},
    );

IColorInformation _makeColorInfo(List<Object?> range) => IColorInformation(
      Range(
        range[0] as int,
        range[1] as int,
        range[2] as int,
        range[3] as int,
      ),
      IColor(1, 0, 0, 1),
    );

IColorData _makeColorData(
        List<Object?> range, String providerId) =>
    IColorData(
      colorInfo: _makeColorInfo(range),
      provider: _FakeProvider(providerId),
    );

Map<String, Object?> _descHover(
  target.StandaloneColorPickerHover hover,
  _State state,
  Object participant,
) =>
    <String, Object?>{
      'ownerIdentity': identical(hover.owner, participant),
      'range': _descRange(hover.range),
      'modelId': state.modelIds[hover.model],
      'providerId': (hover.provider as _FakeProvider).id,
    };

class _RenderSetup {
  _RenderSetup(this.participant, this.context, this.hover, this.model);

  final target.StandaloneColorPickerParticipant participant;
  final _FakeContext context;
  final target.StandaloneColorPickerHover hover;
  final _FakePickerModel model;
}

_RenderSetup _makeRenderHover(_State state) {
  final target.StandaloneColorPickerParticipant participant =
      _makeParticipant(state);
  final _FakeContext context = _FakeContext(state);
  final _FakePickerModel model = _FakePickerModel(
    state,
    'model:hover',
    _FakeColor(RGBA(12, 34, 56, 255), state.nextId('color')),
  );
  state.modelIds[model] = model.id;
  final target.StandaloneColorPickerHover hover =
      target.StandaloneColorPickerHover(
    participant,
    Range(2, 3, 2, 9),
    model,
    _FakeProvider('provider:hover'),
  );
  return _RenderSetup(participant, context, hover, model);
}

// ---------------------------------------------------------------------------
// Case runner.
// ---------------------------------------------------------------------------
Future<Map<String, Object?>> _runCase(String name, _State state) async {
  Map<String, Object?> result;
  switch (name) {
    case 'Hover_ctor':
      final Map<String, Object?> owner = <String, Object?>{'id': 'owner:1'};
      final _FakePickerModel model = _makeFakeModel(state, 'model:1');
      final _FakeProvider provider = _FakeProvider('provider:1');
      final target.StandaloneColorPickerHover hover =
          target.StandaloneColorPickerHover(
              owner, Range(3, 5, 3, 12), model, provider);
      result = <String, Object?>{
        'ownerIdentity': identical(hover.owner, owner),
        'range': _descRange(hover.range),
        'modelIdentity': identical(hover.model, model),
        'providerIdentity': identical(hover.provider, provider),
        'modelId': model.id,
        'providerId': provider.id,
      };
      break;

    case 'Hover_fromBaseColor':
      final Map<String, Object?> owner = <String, Object?>{'id': 'owner:1'};
      final _FakePickerModel model = _makeFakeModel(state, 'model:9');
      final _FakeProvider provider = _FakeProvider('provider:9');
      final BaseColor base =
          BaseColor(Range(7, 2, 7, 8), model, provider);
      final target.StandaloneColorPickerHover hover =
          target.StandaloneColorPickerHover.fromBaseColor(owner, base);
      result = <String, Object?>{
        'ownerIdentity': identical(hover.owner, owner),
        'range': _descRange(hover.range),
        'modelIdentity': identical(hover.model, model),
        'providerIdentity': identical(hover.provider, provider),
      };
      break;

    case 'createColorHover_no_model':
    case 'createColorHover_no_detector':
    case 'createColorHover_default_when_no_colors':
    case 'createColorHover_found_in_editor':
    case 'createColorHover_last_containing_wins':
    case 'createColorHover_no_containment':
    case 'createColorHover_equal_range_contained':
      final target.StandaloneColorPickerParticipant participant =
          _makeParticipant(state);
      List<Object?> defaultRange = <Object?>[2, 3, 2, 9];
      if (name == 'createColorHover_last_containing_wins') {
        defaultRange = <Object?>[2, 5, 2, 7];
      }
      final IColorInformation defaultInfo = _makeColorInfo(defaultRange);
      final _FakeProvider defaultProvider = _FakeProvider('provider:default');
      switch (name) {
        case 'createColorHover_no_model':
          state.hasModel = false;
          break;
        case 'createColorHover_no_detector':
          break;
        default:
          state.detector = <String, Object?>{'id': 'colorDetector:1'};
      }
      if (name == 'createColorHover_found_in_editor') {
        state.colors.add(_makeColorData(<Object?>[2, 2, 2, 10], 'provider:found'));
      } else if (name == 'createColorHover_last_containing_wins') {
        state.colors.add(_makeColorData(<Object?>[2, 2, 2, 10], 'provider:first'));
        state.colors.add(_makeColorData(<Object?>[2, 4, 2, 8], 'provider:last'));
      } else if (name == 'createColorHover_no_containment') {
        state.colors.add(_makeColorData(<Object?>[3, 1, 3, 5], 'provider:other'));
      } else if (name == 'createColorHover_equal_range_contained') {
        state.colors.add(_makeColorData(<Object?>[2, 3, 2, 9], 'provider:equal'));
      }
      final Map<String, Object?>? created = await participant.createColorHover(
        defaultInfo,
        defaultProvider,
        <String, Object?>{'id': 'registry'},
      );
      if (created == null) {
        result = <String, Object?>{'result': null};
      } else {
        result = <String, Object?>{
          'foundInEditor': created['foundInEditor'],
          'colorHover': _descHover(
            created['colorHover'] as target.StandaloneColorPickerHover,
            state,
            participant,
          ),
        };
      }
      break;

    case 'updateEditorModel_no_model':
    case 'updateEditorModel_no_color':
    case 'updateEditorModel_with_color':
    case 'updateEditorModel_after_flushed_color':
      final _RenderSetup setup = _makeRenderHover(state);
      String? flushedId;
      if (name == 'updateEditorModel_no_model') {
        state.hasModel = false;
      }
      if (name == 'updateEditorModel_with_color' ||
          name == 'updateEditorModel_after_flushed_color') {
        setup.participant.renderHoverParts(setup.context, <target.StandaloneColorPickerHover>[setup.hover]);
      }
      if (name == 'updateEditorModel_after_flushed_color') {
        final _FakeColor flushed =
            _FakeColor(RGBA(255, 255, 0, 255), state.nextId('color'));
        flushedId = flushed.id;
        await setup.model.fireFlushed(flushed);
      }
      if (name == 'updateEditorModel_with_color') {
        await setup.participant.updateEditorModel(
            setup.hover, <Range>[Range(5, 1, 5, 4)]);
      } else {
        await setup.participant.updateEditorModel(setup.hover);
      }
      if (name == 'updateEditorModel_no_model') {
        result = <String, Object?>{'editorId': 'editor'};
      } else if (name == 'updateEditorModel_no_color') {
        result = <String, Object?>{'ordinal': setup.participant.hoverOrdinal};
      } else if (name == 'updateEditorModel_with_color') {
        result = <String, Object?>{
          'ordinal': setup.participant.hoverOrdinal,
          'editorId': 'editor',
        };
      } else {
        result = <String, Object?>{'colorId': flushedId};
      }
      break;

    case 'renderHoverParts_empty':
    case 'renderHoverParts_no_model':
      final target.StandaloneColorPickerParticipant participant =
          _makeParticipant(state);
      if (name == 'renderHoverParts_no_model') state.hasModel = false;
      final target.StandaloneColorPickerRenderedParts? parts =
          participant.renderHoverParts(
        _FakeContext(state),
        name == 'renderHoverParts_empty'
            ? <target.StandaloneColorPickerHover>[]
            : <target.StandaloneColorPickerHover>[
                target.StandaloneColorPickerHover(
                  participant,
                  Range(2, 3, 2, 9),
                  _makeFakeModel(state, 'model:hover'),
                  _FakeProvider('provider:hover'),
                ),
              ],
      );
      result = <String, Object?>{'result': parts == null ? null : 'parts'};
      break;

    case 'renderHoverParts_dimensions_and_widget':
    case 'renderHoverParts_callbacks':
    case 'renderedParts_dispose':
      final _RenderSetup setup = _makeRenderHover(state);
      final target.StandaloneColorPickerRenderedParts parts = setup.participant
          .renderHoverParts(
              setup.context, <target.StandaloneColorPickerHover>[setup.hover])!;
      if (name == 'renderHoverParts_dimensions_and_widget') {
        result = <String, Object?>{
          'colorId': (parts.color as _FakeColor).id,
          'widgetId': (parts.colorPicker as _FakeWidget).id,
          'hasDispose': true,
          'modelId': setup.model.id,
        };
      } else if (name == 'renderHoverParts_callbacks') {
        final String beforeColorId = (parts.color as _FakeColor).id;
        final _FakeColor flushed =
            _FakeColor(RGBA(0, 0, 255, 255), state.nextId('color'));
        await setup.model.fireFlushed(flushed);
        final String afterFlushColorId = (parts.color as _FakeColor).id;
        setup.model.fireChanged(
            _FakeColor(RGBA(0, 255, 0, 255), state.nextId('color')));
        // `editorUpdatedByColorPicker` is never set in the standalone source:
        // every content change hides the context and focuses the editor.
        state.contentListener!(<Object?>{});
        state.contentListener!(<Object?>{});
        result = <String, Object?>{
          'beforeColorId': beforeColorId,
          'afterFlushColorId': afterFlushColorId,
          'finalColorId': (parts.color as _FakeColor).id,
        };
      } else {
        parts.dispose();
        result = <String, Object?>{
          'widgetId': (parts.colorPicker as _FakeWidget).id,
        };
      }
      break;

    default:
      throw StateError('unknown truth case: $name');
  }

  return <String, Object?>{
    'journal': state.journal,
    'result': result,
  };
}

void main() {
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    expected[entry[0] as String] = _norm(entry[1]);
  }

  for (final String name in expected.keys) {
    test('case: $name', () async {
      final _State state = _State();
      target.standaloneColorPickerParticipantEnvironment = _install(state);
      final Object? actual = _norm(await _runCase(name, state));
      expect(actual, equals(expected[name]), reason: name);
    });
  }
}
