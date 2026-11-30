// 1:1 replay of editor/contrib/color_picker/browser/hover_color_picker/hoverColorPickerParticipant.ts
// (171 lines) against truth produced by tool/ts2dart/_batch769_truth.cjs (real
// TS + fake editor / hover provider / color picker / color utils / services).
// Each case starts from a fresh _State; numbers are normalized with `toDouble()`
// recursively so JS numbers compare equal to Dart ints/doubles.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/async.dart'
    show IAsyncIterable, IAsyncIterator, IteratorResult;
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
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/default_document_colors_computer.dart'
    show IColor, IColorInformation;
import 'package:semi_design_flutter/src/monaco/editor/contrib/color_picker/browser/color.dart'
    show DocumentColorProvider;
import 'package:semi_design_flutter/src/monaco/editor/contrib/color_picker/browser/color_picker_model.dart'
    show ColorPickerModel, IColorPresentation;
import 'package:semi_design_flutter/src/monaco/editor/contrib/color_picker/browser/color_picker_participant_utils.dart'
    show BaseColor;
import 'package:semi_design_flutter/src/monaco/editor/contrib/color_picker/browser/hover_color_picker/hover_color_picker_participant.dart'
    as target;
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/hover_operation.dart'
    show HoverStartSource;
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/hover_types.dart'
    show
        HoverAnchor,
        HoverForeignElementAnchor,
        HoverRangeAnchor,
        IEditorHoverRenderContext,
        IEditorHoverStatusBar;

final Map<String, Object?> _truth =
    (jsonDecode(File('tool/ts2dart/batch769_truth.json').readAsStringSync())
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
    'colorDecoratorsActivatedOn': 'hover',
    'lineHeight': 20,
    'pixelRatio': 2,
  };
  bool hasModel = true;
  Object? detector;
  void Function(Object)? contentListener;
  final Map<ColorPickerModel, String> modelIds =
      <ColorPickerModel, String>{};

  String nextId(String prefix) {
    _counter++;
    return '$prefix:$_counter';
  }
}

class _FakeListener implements IDisposable {
  @override
  void dispose() {}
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
  _FakeColor(Object rgba, this.id) : super(rgba);

  final String id;
}

class _FakeColorData {
  _FakeColorData(this.id, this.colorInfo, this.provider);

  final String id;
  final IColorInformation colorInfo;
  final _FakeProvider provider;
}

class _FakeDetector {
  _FakeDetector(this.state, this.id);

  final _State state;
  final String id;
  final Set<String> decorations = <String>{};
  final Map<String, _FakeColorData> data = <String, _FakeColorData>{};

  bool isColorDecoration(Object decoration) {
    final String decId = (decoration as dynamic).id as String;
    final bool result = decorations.contains(decId);
    state.journal.add(<Object?>['isColorDecoration', decId, result]);
    return result;
  }

  Object? getColorData(Position position) {
    final String key = '${position.lineNumber}:${position.column}';
    final _FakeColorData? found = data[key];
    state.journal.add(<Object?>['getColorData', key, found?.id]);
    return found;
  }
}

class _FakeDecoration {
  _FakeDecoration(this.id, List<Object?> range)
      : range = Range(
          range[0] as int,
          range[1] as int,
          range[2] as int,
          range[3] as int,
        );

  final String id;
  final Range range;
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
    final String name = option == EditorOption.colorDecoratorsActivatedOn
        ? 'colorDecoratorsActivatedOn'
        : option == EditorOption.lineHeight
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
    return _FakeListener();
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

class _FakeStore implements target.HoverColorPickerDisposableStore {
  _FakeStore(this.state) {
    state.journal.add(<Object?>['storeCreate']);
  }

  final _State state;

  @override
  T add<T extends IDisposable>(T disposable) {
    final String kind = disposable is _FakeWidget ? 'widget' : 'listener';
    state.journal.add(<Object?>['storeAdd', kind]);
    return disposable;
  }

  @override
  void dispose() {
    state.journal.add(<Object?>['storeDispose']);
  }
}

/// A real ColorPickerModel whose two colour events are captured so the replay
/// can fire them with deterministic fake colours (and await the async one).
class _FakePickerModel extends ColorPickerModel {
  _FakePickerModel(this.state, this.id)
      : super(Color(RGBA(255, 0, 0, 255)), <IColorPresentation>[], 0);

  final _State state;
  final String id;
  Future<void> Function(Color)? _flushed;
  void Function(Color)? _changed;

  @override
  Event<Color> get onColorFlushed =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
        state.journal.add(<Object?>['listen', 'onColorFlushed']);
        _flushed = listener as Future<void> Function(Color);
        return _FakeListener();
      };

  @override
  Event<Color> get onDidChangeColor =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
        state.journal.add(<Object?>['listen', 'onDidChangeColor']);
        _changed = listener as void Function(Color);
        return _FakeListener();
      };

  Future<void> fireFlushed(Color color) async => await _flushed!(color);

  void fireChanged(Color color) => _changed!(color);
}

// ---------------------------------------------------------------------------
// Environment injection / helpers.
// ---------------------------------------------------------------------------
target.HoverColorPickerParticipantEnvironment _install(_State state) =>
    target.HoverColorPickerParticipantEnvironment(
      getColorDetector: (Object editor) {
        state.journal
            .add(<Object?>['colorDetectorGet', (editor as dynamic).id]);
        return state.detector;
      },
      createColorHover: (Object editorModel, IColorInformation colorInfo,
          DocumentColorProvider provider) async {
        final List<Object?> r = _descRange(colorInfo.range);
        state.journal.add(<Object?>[
          'createColorHover',
          r,
          (provider as _FakeProvider).id,
        ]);
        final _FakePickerModel model = _FakePickerModel(state, state.nextId('model'));
        state.modelIds[model] = model.id;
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
      updateEditorModel:
          (Object editor, Range range, ColorPickerModel model) {
        state.journal.add(<Object?>[
          'updateEditorModel',
          _descRange(range),
          state.modelIds[model],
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
      createDisposableStore: () => _FakeStore(state),
      createDimension: (num width, num height) =>
          _FakeDimension(width, height),
      localize: (String key, String message) {
        state.journal.add(<Object?>['localize', key, message]);
        return message;
      },
    );

target.HoverColorPickerParticipant _makeParticipant(_State state) =>
    target.HoverColorPickerParticipant(
      _FakeEditor(state),
      <String, Object?>{'id': 'theme'},
    );

_FakeDetector _makeDetector(_State state, List<Object?> range,
    [String providerId = 'provider:1']) {
  final _FakeDetector detector = _FakeDetector(state, 'colorDetector:1');
  final _FakeProvider provider = _FakeProvider(providerId);
  final _FakeColorData data = _FakeColorData(
    'colorData:1',
    IColorInformation(
      Range(
        range[0] as int,
        range[1] as int,
        range[2] as int,
        range[3] as int,
      ),
      IColor(1, 0, 0, 1),
    ),
    provider,
  );
  detector.data['${range[0]}:${range[1]}'] = data;
  return detector;
}

HoverAnchor _rangeAnchor(List<Object?> range) => HoverRangeAnchor(
      1,
      Range(
        range[0] as int,
        range[1] as int,
        range[2] as int,
        range[3] as int,
      ),
      null,
      null,
    );

Future<List<Object?>> _drain(
    IAsyncIterable<target.ColorHover> iterable) async {
  final IAsyncIterator<target.ColorHover> iterator = iterable.asyncIterator();
  final List<Object?> items = <Object?>[];
  for (;;) {
    final IteratorResult<target.ColorHover> result = await iterator.next();
    if (result.done) break;
    items.add(result.value);
  }
  return items;
}

Map<String, Object?> _descHover(
    target.ColorHover hover, _State state) {
  return <String, Object?>{
    'forceShowAtRange': hover.forceShowAtRange,
    'range': _descRange(hover.range),
    'modelId': state.modelIds[hover.model],
    'providerId': (hover.provider as _FakeProvider).id,
  };
}

List<Object?> _descParts(List<dynamic> parts, _State state) =>
    parts.map((dynamic part) {
      return <String, Object?>{
        'hoverPart': _descHover(part.hoverPart as target.ColorHover, state),
        'hoverElement': (part.hoverElement as _FakeDomNode).id,
        'hasDispose': true,
      };
    }).toList();

class _RenderSetup {
  _RenderSetup(
    this.participant,
    this.context,
    this.colorHover,
    this.model,
  );

  final target.HoverColorPickerParticipant participant;
  final _FakeContext context;
  final target.ColorHover colorHover;
  final _FakePickerModel model;
}

_RenderSetup _makeRenderHover(_State state) {
  state.options['colorDecoratorsActivatedOn'] = 'hover';
  state.options['lineHeight'] = 20;
  state.options['pixelRatio'] = 2;
  state.detector = _makeDetector(state, <Object?>[2, 3, 2, 9]);
  final target.HoverColorPickerParticipant participant =
      _makeParticipant(state);
  final _FakeContext context = _FakeContext(state);
  final _FakePickerModel model = _FakePickerModel(state, 'model:hover');
  state.modelIds[model] = model.id;
  final target.ColorHover colorHover = target.ColorHover(
    participant,
    Range(2, 3, 2, 9),
    model,
    _FakeProvider('provider:hover'),
  );
  return _RenderSetup(participant, context, colorHover, model);
}

// ---------------------------------------------------------------------------
// Case runner.
// ---------------------------------------------------------------------------
Future<Map<String, Object?>> _runCase(String name, _State state) async {
  Map<String, Object?> result;
  switch (name) {
    case 'ColorHover_ctor':
      final Map<String, Object?> owner = <String, Object?>{'id': 'owner:1'};
      final _FakePickerModel model = _FakePickerModel(state, 'model:1');
      state.modelIds[model] = model.id;
      final _FakeProvider provider = _FakeProvider('provider:1');
      final target.ColorHover hover = target.ColorHover(
          owner, Range(3, 5, 3, 12), model, provider);
      result = <String, Object?>{
        'owner': 'owner:1',
        'desc': _descHover(hover, state),
        'ownerIdentity': identical(hover.owner, owner),
        'modelIdentity': identical(hover.model, model),
        'providerIdentity': identical(hover.provider, provider),
      };
      break;

    case 'ColorHover_fromBaseColor':
      final Map<String, Object?> owner = <String, Object?>{'id': 'owner:1'};
      final _FakePickerModel model = _FakePickerModel(state, 'model:9');
      state.modelIds[model] = model.id;
      final _FakeProvider provider = _FakeProvider('provider:9');
      final _FakeColorData data = _makeDetector(state, <Object?>[7, 2, 7, 8]).data['7:2']!;
      final BaseColor base = BaseColor(
          data.colorInfo.range as Range, model, provider);
      final target.ColorHover hover =
          target.ColorHover.fromBaseColor(owner, base);
      result = <String, Object?>{
        'ownerIdentity': identical(hover.owner, owner),
        'desc': _descHover(hover, state),
        'modelIdentity': identical(hover.model, model),
        'providerIdentity': identical(hover.provider, provider),
      };
      break;

    case 'ColorHover_valid_range_inside':
      final target.ColorHover hover = target.ColorHover(
        <String, Object?>{'id': 'owner'},
        Range(4, 5, 4, 12),
        _FakePickerModel(state, 'model'),
        _FakeProvider('provider'),
      );
      result = <String, Object?>{
        'results': <Object?>[
          hover.isValidForHoverAnchor(_rangeAnchor(<Object?>[4, 6, 4, 10])),
          hover.isValidForHoverAnchor(_rangeAnchor(<Object?>[4, 5, 4, 12])),
          hover.isValidForHoverAnchor(_rangeAnchor(<Object?>[4, 4, 4, 12])),
          hover.isValidForHoverAnchor(_rangeAnchor(<Object?>[4, 5, 4, 13])),
          hover.isValidForHoverAnchor(_rangeAnchor(<Object?>[5, 6, 5, 10])),
        ],
        'forceShowAtRange': hover.forceShowAtRange,
      };
      break;

    case 'ColorHover_invalid_foreign_anchor':
      final target.ColorHover hover = target.ColorHover(
        <String, Object?>{'id': 'owner'},
        Range(4, 5, 4, 12),
        _FakePickerModel(state, 'model'),
        _FakeProvider('provider'),
      );
      result = <String, Object?>{
        'result': hover.isValidForHoverAnchor(HoverForeignElementAnchor(
          1,
          <String, Object?>{'id': 'owner'},
          Range(4, 6, 4, 10),
          null,
          null,
          null,
        )),
      };
      break;

    case 'participant_constructor_and_computeSync':
      final target.HoverColorPickerParticipant participant =
          _makeParticipant(state);
      result = <String, Object?>{
        'hoverOrdinal': participant.hoverOrdinal,
        'visible': participant.isColorPickerVisible(),
        'sync': participant
            .computeSync(_rangeAnchor(<Object?>[1, 1, 1, 2]), <Object>[], 0),
      };
      break;

    case 'compute_no_model':
      final target.HoverColorPickerParticipant participant =
          _makeParticipant(state);
      state.hasModel = false;
      final List<Object?> items = await _drain(participant.computeAsync(
          _rangeAnchor(<Object?>[1, 1, 1, 2]), <Object>[], 0, CancellationToken.none));
      result = <String, Object?>{'items': items};
      break;

    case 'compute_mouse_off':
    case 'compute_mouse_click_only':
    case 'compute_click_hover_only':
    case 'compute_click_clickAndHover':
    case 'compute_keyboard_always':
    case 'compute_mouse_hover':
    case 'compute_mouse_clickAndHover':
    case 'compute_no_detector':
    case 'compute_skip_non_color_and_missing_data':
    case 'compute_second_color_decoration_wins':
      final Map<String, String> activatedOn = <String, String>{
        'compute_mouse_off': 'off',
        'compute_mouse_click_only': 'click',
        'compute_click_hover_only': 'hover',
        'compute_click_clickAndHover': 'clickAndHover',
        'compute_keyboard_always': 'off',
        'compute_mouse_hover': 'hover',
        'compute_mouse_clickAndHover': 'clickAndHover',
        'compute_no_detector': 'hover',
        'compute_skip_non_color_and_missing_data': 'hover',
        'compute_second_color_decoration_wins': 'hover',
      };
      state.options['colorDecoratorsActivatedOn'] = activatedOn[name];
      if (name != 'compute_no_detector') {
        state.detector = _makeDetector(state, <Object?>[2, 3, 2, 9],
            name == 'compute_mouse_hover' ? 'provider:hover' : 'provider:1');
      }
      final List<_FakeDecoration> decorations = <_FakeDecoration>[];
      if (name == 'compute_skip_non_color_and_missing_data') {
        (state.detector as _FakeDetector).decorations.add('d2');
        decorations.add(_FakeDecoration('d1', <Object?>[1, 1, 1, 4]));
        decorations.add(_FakeDecoration('d2', <Object?>[5, 1, 5, 4]));
      } else if (name == 'compute_second_color_decoration_wins') {
        final _FakeDetector detector = state.detector as _FakeDetector;
        detector.data['6:2'] = _FakeColorData(
          'colorData:1',
          IColorInformation(Range(6, 2, 6, 10), IColor(1, 0, 0, 1)),
          detector.data['2:3']!.provider,
        );
        detector.decorations.add('d1');
        detector.decorations.add('d2');
        decorations.add(_FakeDecoration('d1', <Object?>[1, 1, 1, 4]));
        decorations.add(_FakeDecoration('d2', <Object?>[6, 2, 6, 10]));
      } else {
        if (state.detector case final _FakeDetector detector) {
          detector.decorations.add('d1');
        }
        decorations.add(_FakeDecoration('d1', <Object?>[2, 3, 2, 9]));
      }
      final int source = name == 'compute_mouse_off' ||
              name == 'compute_mouse_click_only' ||
              name == 'compute_mouse_hover' ||
              name == 'compute_mouse_clickAndHover' ||
              name == 'compute_no_detector' ||
              name == 'compute_skip_non_color_and_missing_data' ||
              name == 'compute_second_color_decoration_wins'
          ? HoverStartSource.Mouse
          : name == 'compute_click_hover_only' ||
                  name == 'compute_click_clickAndHover'
              ? HoverStartSource.Click
              : HoverStartSource.Keyboard;
      final target.HoverColorPickerParticipant participant =
          _makeParticipant(state);
      final List<Object?> items = await _drain(participant.computeAsync(
        _rangeAnchor(<Object?>[1, 1, 1, 2]),
        decorations,
        source,
        CancellationToken.none,
      ));
      final List<Object?> described = items
          .map((Object? item) {
            final Map<String, Object?> desc =
                _descHover(item as target.ColorHover, state);
            if (name == 'compute_mouse_hover') {
              desc['ownerIdentity'] = identical(item.owner, participant);
            }
            return desc;
          })
          .toList();
      result = <String, Object?>{
        'items': described,
        if (name == 'compute_mouse_hover') 'providerId': 'provider:hover',
      };
      break;

    case 'render_empty_parts':
      final _RenderSetup setup = _makeRenderHover(state);
      final dynamic parts = setup.participant.renderHoverParts(
          setup.context, <target.ColorHover>[]);
      result = <String, Object?>{
        'count': (parts.renderedHoverParts as List<dynamic>).length,
        'visible': setup.participant.isColorPickerVisible(),
      };
      break;

    case 'render_no_model':
      final _RenderSetup setup = _makeRenderHover(state);
      state.hasModel = false;
      final dynamic parts = setup.participant.renderHoverParts(
          setup.context, <target.ColorHover>[setup.colorHover]);
      result = <String, Object?>{
        'count': (parts.renderedHoverParts as List<dynamic>).length,
        'visible': setup.participant.isColorPickerVisible(),
      };
      break;

    case 'render_full_and_callbacks':
      final _RenderSetup setup = _makeRenderHover(state);
      final dynamic parts = setup.participant.renderHoverParts(
          setup.context, <target.ColorHover>[setup.colorHover]);
      final Map<String, Object?> before = <String, Object?>{
        'count': (parts.renderedHoverParts as List<dynamic>).length,
        'visible': setup.participant.isColorPickerVisible(),
        'parts': _descParts(parts.renderedHoverParts as List<dynamic>, state),
      };
      await setup.model.fireFlushed(
          _FakeColor(RGBA(255, 0, 0, 255), state.nextId('color')));
      state.contentListener!(<Object?>{});
      state.contentListener!(<Object?>{});
      setup.model.fireChanged(
          _FakeColor(RGBA(0, 255, 0, 255), state.nextId('color')));
      final Map<String, Object?> after = <String, Object?>{
        'visible': setup.participant.isColorPickerVisible(),
      };
      (parts.renderedHoverParts as List<dynamic>)[0].dispose();
      result = <String, Object?>{'before': before, 'after': after};
      break;

    case 'render_resize_and_layout':
      final _RenderSetup setup = _makeRenderHover(state);
      setup.participant.renderHoverParts(
          setup.context, <target.ColorHover>[setup.colorHover]);
      final int layoutsBefore = state.journal
          .where((Object? e) => (e as List<Object?>)[0] == 'layout')
          .length;
      setup.participant.handleResize();
      setup.participant.handleContentsChanged();
      result = <String, Object?>{
        'layoutsBefore': layoutsBefore,
        'layoutsAfter': state.journal
            .where((Object? e) => (e as List<Object?>)[0] == 'layout')
            .length,
        'visible': setup.participant.isColorPickerVisible(),
      };
      break;

    case 'hide_disposes_picker':
      final _RenderSetup setup = _makeRenderHover(state);
      setup.participant.renderHoverParts(
          setup.context, <target.ColorHover>[setup.colorHover]);
      final bool visibleBefore = setup.participant.isColorPickerVisible();
      setup.participant.handleHide();
      final bool visibleAfter = setup.participant.isColorPickerVisible();
      setup.participant.handleResize();
      setup.participant.handleHide();
      result = <String, Object?>{
        'visibleBefore': visibleBefore,
        'visibleAfter': visibleAfter,
        'layouts': state.journal
            .where((Object? e) => (e as List<Object?>)[0] == 'layout')
            .length,
        'widgetDisposals': state.journal
            .where((Object? e) => (e as List<Object?>)[0] == 'widgetDispose')
            .length,
      };
      break;

    case 'getAccessibleContent':
      final _RenderSetup setup = _makeRenderHover(state);
      result = <String, Object?>{
        'text':
            setup.participant.getAccessibleContent(setup.colorHover),
      };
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
      target.hoverColorPickerParticipantEnvironment = _install(state);
      final Object? actual = _norm(await _runCase(name, state));
      expect(actual, equals(expected[name]), reason: name);
    });
  }
}
