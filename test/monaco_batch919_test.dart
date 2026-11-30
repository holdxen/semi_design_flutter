// batch919 — replay of tool/ts2dart/_batch919_truth.json, recorded from the
// real gutterIndicatorView.ts derived bodies (`_lineNumberToRender`,
// `_availableWidthForIcon`) and `getRotationFromDirection`.
//
// The Dart side drives the **real port** (`InlineEditsGutterIndicator`) with a
// fake `ObservableCodeEditor`, then compares `lineNumberToRenderNow` /
// `availableWidthForIconNow` against the recorded truth.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/platform/user_interaction/browser/user_interaction_service.dart'
    show IModifierKeyStatus;
import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show IObservable, IReader, constObservable, derived, observableValue;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show
        EditorLayoutInfo,
        EditorMinimapLayoutInfo,
        EditorOption,
        InternalEditorRenderLineNumbersOptions,
        OverviewRulerPosition,
        RenderLineNumbersType;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/line_range.dart'
    show LineRange;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/offset_range.dart'
    show OffsetRange;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/components/gutter_indicator_view.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_view_interface.dart'
    show InlineEditTabAction;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch919_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

/// Fake `ObservableCodeEditor` surface used by the view's derived bodies.
class _FakeEditorObs {
  _FakeEditorObs({
    required this.editor,
    required this.layoutInfo,
    required this.lineNumbersOption,
    Object? cursorPosition,
    List<int>? cursorLineNumber,
  })  : _cursorPosition = cursorPosition,
        _cursorLineNumber = cursorLineNumber;

  final _FakeEditor editor;
  final IObservable<Object?> layoutInfo;
  final Object lineNumbersOption;
  final Object? _cursorPosition;
  final List<int>? _cursorLineNumber;

  IObservable<Object?> get cursorPosition =>
      constObservable<Object?>(null).map((Object? _, IReader __) {
        final Object? raw = _cursorPosition;
        if (raw == null) {
          return null;
        }
        final int line =
            ((raw as Map<String, Object?>)['lineNumber'] as num).toInt();
        return _FakePosition(line);
      });

  IObservable<int?> get cursorLineNumber =>
      constObservable<int?>(null).map((int? _, IReader __) =>
          _cursorLineNumber == null ? null : _cursorLineNumber!.first);

  IObservable<Object?> getOption(Object option) =>
      constObservable<Object?>(lineNumbersOption);

  IDisposable? createOverlayWidget(Map<String, Object?> options) =>
      _FakeDisposable();

  IObservable<num> observeLineHeightForLine(Object lines) =>
      constObservable<num>(20);

  IObservable<OffsetRange> observeLineOffsetRange(
          LineRange range, Object store) =>
      constObservable<OffsetRange>(OffsetRange.fromTo(0, 400));
}

class _FakeEditor {
  _FakeEditor({
    required this.hasModel,
    required this.totalLines,
    required this.charWidth,
    required this.topForLineNumber,
  });

  final bool hasModel;
  final int totalLines;
  final num charWidth;
  final num Function(int) topForLineNumber;

  Object? _onScroll;

  Object? getModel() =>
      hasModel ? _FakeTextModel(getLineCount: () => totalLines) : null;

  Object getOption(Object option) {
    if (option == EditorOption.fontInfo) {
      return _FakeFontInfo(charWidth);
    }
    return _FakeLineNumbersOption(_lastLineNumbers);
  }

  Object _lastLineNumbers = const <String, Object?>{'renderType': 1};

  void setLineNumbersOption(Object value) => _lastLineNumbers = value;

  num getTopForLineNumber(int lineNumber) => topForLineNumber(lineNumber);

  num getScrollTop() => 0;

  IDisposable onDidScrollChange(void Function() cb) {
    _onScroll = cb;
    return _FakeDisposable();
  }

  Object getDomNode() => Object();

  void focus() {}

  void applyFontInfo(Object? element) {}
}

class _FakePosition {
  _FakePosition(this.lineNumber);

  final int lineNumber;
}

class _FakeTextModel {
  _FakeTextModel({required this.getLineCount});

  final int Function() getLineCount;
}

class _FakeFontInfo {
  _FakeFontInfo(this.typicalHalfwidthCharacterWidth);

  final num typicalHalfwidthCharacterWidth;
}

class _FakeLineNumbersOption {
  _FakeLineNumbersOption(this.raw);

  final Object raw;
}

class _FakeDisposable implements IDisposable {
  @override
  void dispose() {}
}

/// Builds the real port for one recorded case.
InlineEditsGutterIndicator _buildIndicator(Map<String, Object?> c,
    {num verticalOffset = 0}) {
  final Map<String, Object?> layout = (c['layout'] as Map<String, Object?>?) ??
      <String, Object?>{
        'decorationsLeft': 60,
        'decorationsWidth': 20,
        'glyphMarginLeft': 40,
        'lineNumbersLeft': 10,
        'lineNumbersWidth': 40,
        'height': 600,
      };
  final Map<String, Object?> lineNumberOptions =
      (c['lineNumberOptions'] as Map<String, Object?>?) ??
          <String, Object?>{'renderType': 1};

  final _FakeEditor editor = _FakeEditor(
    hasModel: c['hasModel'] as bool? ?? true,
    totalLines: (c['totalLines'] as num?)?.toInt() ?? 100,
    charWidth: (c['charWidth'] as num?) ?? 8,
    topForLineNumber: (int n) => (n - 1) * 20,
  )..setLineNumbersOption(lineNumberOptions);

  final Object? cursor = c['cursorPosition'];
  final _FakeEditorObs editorObs = _FakeEditorObs(
    editor: editor,
    layoutInfo: constObservable<Object?>(EditorLayoutInfo(
      width: 800,
      height: (layout['height'] as num?) ?? 600,
      glyphMarginLeft: (layout['glyphMarginLeft'] as num?) ?? 40,
      glyphMarginWidth: 0,
      glyphMarginDecorationLaneCount: 0,
      lineNumbersLeft: (layout['lineNumbersLeft'] as num?) ?? 10,
      lineNumbersWidth: (layout['lineNumbersWidth'] as num?) ?? 40,
      decorationsLeft: (layout['decorationsLeft'] as num?) ?? 60,
      decorationsWidth: (layout['decorationsWidth'] as num?) ?? 20,
      contentLeft: 100,
      contentWidth: 700,
      viewportColumn: 80,
      isWordWrapMinified: false,
      isViewportWrapping: false,
      wrappingColumn: 0,
      verticalScrollbarWidth: 14,
      horizontalScrollbarHeight: 10,
      minimap: const EditorMinimapLayoutInfo(
        renderMinimap: 0,
        minimapLeft: 0,
        minimapWidth: 0,
        minimapHeightIsEditorHeight: false,
        minimapIsSampling: false,
        minimapScale: 1,
        minimapLineHeight: 1,
        minimapCanvasInnerWidth: 0,
        minimapCanvasInnerHeight: 0,
        minimapCanvasOuterWidth: 0,
        minimapCanvasOuterHeight: 0,
      ),
      overviewRuler: const OverviewRulerPosition(
          width: 14, height: 600, top: 0, right: 0),
    )),
    lineNumbersOption: InternalEditorRenderLineNumbersOptions(
      (lineNumberOptions['renderType'] as num?)?.toInt() ?? 1,
      (c['hasRenderFn'] as bool? ?? false)
          ? (int n) => 'L$n'
          : null,
    ),
    cursorPosition: cursor,
    cursorLineNumber: cursor == null
        ? null
        : <int>[((cursor as Map<String, Object?>)['lineNumber'] as num).toInt()],
  );

  final Object? data = c['data'];
  return InlineEditsGutterIndicator(
    editorObs,
    constObservable<InlineEditsGutterIndicatorData?>(null)
        .map((InlineEditsGutterIndicatorData? _, IReader __) => data == null
            ? null
            : InlineEditsGutterIndicatorData(
                const InlineSuggestionGutterMenuData(
                    null, 'p', <List<Object?>>[], null, null, null),
                LineRange((data as num).toInt(), (data as num).toInt() + 1),
                const SimpleInlineSuggestModel(_noop, _noop),
                null,
              )),
    constObservable<String>(InlineEditTabAction.Jump),
    constObservable<num>(verticalOffset),
    constObservable<bool>(false),
    observableValue<bool, void>('focusIsInMenu', false),
    accessibilityService: _FakeAccessibility(),
    userInteractionService: _FakeUserInteraction(),
    dom: GutterIndicatorDom.noop,
  );
}

void _noop() {}

class _FakeAccessibility {
  bool isMotionReduced() => true;
}

class _FakeUserInteraction {
  IModifierKeyStatus readModifierKeyStatus(Object domNode, Object? reader) =>
      const IModifierKeyStatus();
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    // The observable module registers `derived` lazily in the Dart port (TS
    // does it as an import side effect); `.map(...)` on a base observable
    // depends on that registration. Trigger it once, as in batch906–916.
    derived<Object?, void>((IReader _) => null);
    truth = _loadTruth();
  });

  group('batch919 gutterIndicatorView (truth replay)', () {
    test('getRotationFromDirection matches truth', () {
      for (final Object? raw in truth['rotations'] as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        expect(
          getRotationFromDirection(c['direction'] as String),
          c['value'],
          reason: c['direction'] as String,
        );
      }
    });

    test('RenderLineNumbersType constants match the enum the truth used', () {
      expect(RenderLineNumbersType.off, 0);
      expect(RenderLineNumbersType.on, 1);
      expect(RenderLineNumbersType.relative, 2);
      expect(RenderLineNumbersType.interval, 3);
      expect(RenderLineNumbersType.custom, 4);
    });

    test('lineNumberToRender matches truth (real port)', () {
      for (final Object? raw in truth['lineNumbers'] as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final num verticalOffset = (c['verticalOffset'] as num?) ?? 0;
        final InlineEditsGutterIndicator indicator =
            _buildIndicator(c, verticalOffset: verticalOffset);
        expect(
          indicator.lineNumberToRenderNow,
          c['value'] as String,
          reason: c['name'] as String,
        );
        indicator.dispose();
      }
    });

    test('availableWidthForIcon matches truth (real port)', () {
      for (final Object? raw in truth['availableWidth'] as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final InlineEditsGutterIndicator indicator = _buildIndicator(c);
        final List<Object?> buckets = c['buckets'] as List<Object?>;
        for (final Object? b in buckets) {
          final Map<String, Object?> bucket = b! as Map<String, Object?>;
          expect(
            indicator.availableWidthForIconNow(bucket['offset'] as num),
            bucket['width'] as num,
            reason: '${c['name']} @ ${bucket['offset']}',
          );
        }
        indicator.dispose();
      }
    });

    test('gutterIndicatorStyles maps tab action to theme identifiers', () {
      final InlineEditsGutterIndicator indicator = _buildIndicator(
        <String, Object?>{'data': 1},
      );
      final Map<String, String> styles = indicator.gutterIndicatorStylesNow;
      // `InlineEditTabAction.Jump` → primary* identifiers (theme.dart constants).
      expect(styles['background'], 'inlineEdit.gutterIndicator.primaryBackground');
      expect(styles['foreground'], 'inlineEdit.gutterIndicator.primaryForeground');
      expect(styles['border'], 'inlineEdit.gutterIndicator.primaryBorder');
      indicator.dispose();
    });
  });
}
