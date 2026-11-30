// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/ghostText/
//   ghostTextView.ts @bfbf12b (702 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / `ObservableCodeEditor` / `ILanguageService` are dynamic
//     handles, matching the rest of the inlineCompletions view ports.
//   * DOM (`$`, `n.div`, `renderIcon`, `document.createElement`,
//     `addDisposableListener`, `applyFontInfo`, `RenderLineInput`/`renderViewLine`
//     inside `renderLines`), view zones, hover targeting and the trusted-types
//     policy are host hooks ([GhostTextViewHost], default no-op). The derived
//     state pipeline, class-name derivation, decoration list and the
//     `computeGhostTextViewData` algorithm are 1:1.
//   * `USE_SQUIGGLES_FOR_WARNING` is `true` in the source, so the
//     `autorunWithStore` warning-widget branch returns immediately; the port
//     keeps the constant and the branch verbatim.
//   * `GhostTextWidgetWarning.icon` is a `ThemeIcon`-shaped carrier (the source
//     defaults to `Codicon.warning`).
// ---------------------------------------------------------------------------

import 'dart:math' as math;

import '../../../../../../base/common/arrays.dart' show sum;
import '../../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, MutableDisposable, toDisposable;
import '../../../../../../base/common/observable_internal/observables/derived.dart'
    show DerivedOpts;
import '../../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        ISettableObservable,
        autorun,
        autorunWithStore,
        constObservable,
        derived,
        derivedOpts,
        observableValue,
        observableSignalFromEvent;
import '../../../../../../base/common/themables.dart' show ThemeIcon;
import '../../../../../browser/editor_browser.dart' show MouseTargetType;
import '../../../../../common/model.dart' show PositionAffinity;
import '../../../../../browser/observable_code_editor.dart'
    show ObservableCodeEditor, observableCodeEditor;
import '../../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../../common/core/edits/string_edit.dart'
    show StringEdit, StringReplacement;
import '../../../../../common/core/position.dart' show Position;
import '../../../../../common/core/range.dart' show Range;
import '../../../../../common/core/ranges/column_range.dart' show ColumnRange;
import '../../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../../common/core/ranges/range_single_line.dart'
    show RangeSingleLine;
import '../../../../../common/languages.dart'
    show InlineCompletionWarning;
import '../../../../../common/tokens/line_tokens.dart' show LineTokens;
import '../../../../../common/tokens/token_with_text_array.dart'
    show TokenWithTextArray;
import '../../../../../common/viewLayout/line_decorations.dart'
    show LineDecoration;
import '../../../../../common/viewModel/inline_decorations.dart'
    show InlineDecorationType;
import '../../../../inlineCompletions/browser/model/ghost_text.dart'
    show GhostTextPart, GhostTextReplacement, IGhostTextLine;
import '../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show InlineCompletionViewData;

/// 1:1: `const USE_SQUIGGLES_FOR_WARNING = true`.
const bool useSquigglesForWarning = true;

/// 1:1: `const GHOST_TEXT_CLASS_NAME = 'ghost-text'`.
const String ghostTextClassName = 'ghost-text';

/// 1:1: `IGhostTextWidgetData`.
abstract class IGhostTextWidgetData {
  Object get ghostText; // `GhostText | GhostTextReplacement`
  GhostTextWidgetWarning? get warning;
  void handleInlineCompletionShown(InlineCompletionViewData viewData);
}

/// 1:1: `GhostTextWidgetWarning`.
class GhostTextWidgetWarning {
  GhostTextWidgetWarning([ThemeIcon? icon]) : icon = icon ?? codiconWarning;

  /// 1:1: `static from(warning)`.
  static GhostTextWidgetWarning? from(InlineCompletionWarning? warning) {
    if (warning == null) {
      return null;
    }
    return GhostTextWidgetWarning(warning.icon);
  }

  final ThemeIcon icon;
}

/// 1:1: `Codicon.warning` (theme-icon shaped carrier).
final ThemeIcon codiconWarning = ThemeIcon('warning');

/// 1:1: `LineData` (content must not contain a linebreak).
class LineData {
  const LineData(this.content, this.decorations);

  final LineTokens content;
  final List<LineDecoration> decorations;

  bool equals(LineData other) =>
      content.equals(other.content) &&
      LineDecoration.equalsArr(decorations, other.decorations);
}

/// 1:1: `AdditionalLinesData`.
class AdditionalLinesData {
  const AdditionalLinesData(
      this.lineNumber, this.additionalLines, this.minReservedLineCount);

  final int lineNumber;
  final List<LineData> additionalLines;
  final int minReservedLineCount;

  bool equals(AdditionalLinesData other) {
    if (lineNumber != other.lineNumber) {
      return false;
    }
    if (minReservedLineCount != other.minReservedLineCount) {
      return false;
    }
    if (additionalLines.length != other.additionalLines.length) {
      return false;
    }
    for (int i = 0; i < additionalLines.length; i++) {
      if (!additionalLines[i].equals(other.additionalLines[i])) {
        return false;
      }
    }
    return true;
  }
}

/// 1:1: `GhostTextAttachedData`.
class GhostTextAttachedData {
  GhostTextAttachedData(this.owner);

  final GhostTextView owner;
}

/// 1:1: the result of `computeGhostTextViewData`.
class GhostTextViewData {
  const GhostTextViewData({
    required this.inlineTexts,
    required this.additionalLines,
    required this.hiddenRange,
    required this.additionalLinesOriginalSuffix,
  });

  final List<GhostTextInlineText> inlineTexts;
  final List<GhostTextAdditionalLine> additionalLines;
  final ColumnRange? hiddenRange;
  final RangeSingleLine? additionalLinesOriginalSuffix;
}

/// 1:1: one entry of `inlineTexts`.
class GhostTextInlineText {
  const GhostTextInlineText(
    this.column,
    this.text,
    this.preview,
    this.lineDecorations,
  );

  final int column;
  final String text;
  final bool preview;
  final List<LineDecoration> lineDecorations;
}

/// 1:1: one entry of `additionalLines`.
class GhostTextAdditionalLine {
  const GhostTextAdditionalLine(this.content, this.decorations);

  final String content;
  final List<LineDecoration> decorations;
}

/// 1:1: `computeGhostTextViewData(ghostText, textModel, ghostTextClassName)`.
GhostTextViewData computeGhostTextViewData(
  Object ghostText, // `GhostText | GhostTextReplacement`
  dynamic textModel,
  String ghostTextClassName,
) {
  final List<GhostTextInlineText> inlineTexts = <GhostTextInlineText>[];
  final List<GhostTextAdditionalLine> additionalLines =
      <GhostTextAdditionalLine>[];

  void addToAdditionalLines(
      List<IGhostTextLine> ghLines, String? className) {
    if (additionalLines.isNotEmpty) {
      final GhostTextAdditionalLine lastLine =
          additionalLines[additionalLines.length - 1];
      if (className != null) {
        lastLine.decorations.add(LineDecoration(
          lastLine.content.length + 1,
          lastLine.content.length + 1 + ghLines[0].line.length,
          className,
          InlineDecorationType.Regular,
        ));
      }
      additionalLines[additionalLines.length - 1] = GhostTextAdditionalLine(
        lastLine.content + ghLines[0].line,
        lastLine.decorations,
      );

      ghLines = ghLines.sublist(1);
    }
    for (final IGhostTextLine ghLine in ghLines) {
      additionalLines.add(GhostTextAdditionalLine(
        ghLine.line,
        className != null
            ? <LineDecoration>[
                LineDecoration(
                  1,
                  ghLine.line.length + 1,
                  className,
                  InlineDecorationType.Regular,
                ),
                ...ghLine.lineDecorations,
              ]
            : <LineDecoration>[...ghLine.lineDecorations],
      ));
    }
  }

  final int lineNumber = (ghostText as dynamic).lineNumber as int;
  final List<GhostTextPart> parts =
      (ghostText as dynamic).parts as List<GhostTextPart>;
  final String textBufferLine = (textModel as dynamic).getLineContent(lineNumber);

  int? hiddenTextStartColumn;
  int lastIdx = 0;
  for (final GhostTextPart part in parts) {
    List<IGhostTextLine> ghLines = part.lines;
    if (hiddenTextStartColumn == null) {
      inlineTexts.add(GhostTextInlineText(
          part.column, ghLines[0].line, part.preview, ghLines[0].lineDecorations));
      ghLines = ghLines.sublist(1);
    } else {
      addToAdditionalLines(
        <IGhostTextLine>[
          IGhostTextLine(textBufferLine.substring(lastIdx, part.column - 1),
              const <LineDecoration>[]),
        ],
        null,
      );
    }

    if (ghLines.isNotEmpty) {
      addToAdditionalLines(ghLines, ghostTextClassName);
      if (hiddenTextStartColumn == null && part.column <= textBufferLine.length) {
        hiddenTextStartColumn = part.column;
      }
    }

    lastIdx = part.column - 1;
  }
  RangeSingleLine? additionalLinesOriginalSuffix;
  if (hiddenTextStartColumn != null) {
    additionalLinesOriginalSuffix = RangeSingleLine(
      lineNumber,
      ColumnRange(lastIdx + 1, textBufferLine.length + 1),
    );
  }

  final ColumnRange? hiddenRange = hiddenTextStartColumn != null
      ? ColumnRange(hiddenTextStartColumn, textBufferLine.length + 1)
      : null;

  return GhostTextViewData(
    inlineTexts: inlineTexts,
    additionalLines: additionalLines,
    hiddenRange: hiddenRange,
    additionalLinesOriginalSuffix: additionalLinesOriginalSuffix,
  );
}

/// Host hooks for the browser surface of [GhostTextView] and
/// [AdditionalLinesWidget]. Every hook is optional; the defaults keep the
/// view headless.
class GhostTextViewHost {
  const GhostTextViewHost({
    this.isTargetHovered,
    this.setDecorations,
    this.onMouseUp,
    this.createContentWidget,
    this.changeViewZones,
    this.renderLines,
    this.createViewZoneDomNode,
    this.addDomListener,
    this.applyFontInfo,
    this.getWindow,
    this.isCodeEditorWidget,
    this.onBeforeExecuteEdit,
    this.getSelection,
    this.getScrollTop,
    this.setScrollTop,
    this.getOption,
    this.tokenizeLinesAt,
    this.getLineTokens,
  });

  /// 1:1: `editorObs.isTargetHovered(predicate, store)`.
  final IObservable<bool> Function(bool Function(dynamic target)? predicate)? isTargetHovered;

  /// 1:1: `editorObs.setDecorations(observable)`.
  final Object? Function(IObservable<List<Object?>> decorations)? setDecorations;

  /// 1:1: `editor.onMouseUp(handler)`.
  final Object? Function(void Function(dynamic e) handler)? onMouseUp;

  /// 1:1: `editorObs.createContentWidget({...})`.
  final Object? Function(Map<String, Object?> options)? createContentWidget;

  /// 1:1: `editor.changeViewZones(accessor => ...)`.
  final void Function(void Function(Object accessor) fn)? changeViewZones;

  /// 1:1: `renderLines(domNode, tabSize, additionalLines, options, isClickable)`.
  final void Function(Object domNode, int tabSize, List<LineData> lines,
      dynamic options, bool isClickable)? renderLines;

  /// 1:1: `document.createElement('div')`.
  final Object? Function()? createViewZoneDomNode;

  /// 1:1: `addDisposableListener(node, type, handler)`.
  final Object? Function(
      Object node, String type, void Function(dynamic e) handler)? addDomListener;

  /// 1:1: `applyFontInfo(domNode, fontInfo)`.
  final void Function(Object domNode, dynamic fontInfo)? applyFontInfo;

  /// 1:1: `getWindow(e)`.
  final Object? Function(dynamic e)? getWindow;

  /// 1:1: `editor instanceof CodeEditorWidget`.
  final bool Function(dynamic editor)? isCodeEditorWidget;

  /// 1:1: `editor.onBeforeExecuteEdit(handler)`.
  final Object? Function(void Function(dynamic e) handler)? onBeforeExecuteEdit;

  /// 1:1: `editor.getSelection()?.getStartPosition()`.
  final dynamic Function()? getSelection;

  /// 1:1: `editor.getScrollTop()` / `editor.setScrollTop(v)`.
  final num Function()? getScrollTop;
  final void Function(num value)? setScrollTop;

  /// 1:1: `editor.getOption(option)`.
  final Object? Function(Object option)? getOption;

  /// 1:1: `textModel.tokenization.tokenizeLinesAt(lineNumber, lines)`.
  final List<LineTokens>? Function(dynamic textModel, int lineNumber, List<String> lines)?
      tokenizeLinesAt;

  /// 1:1: `textModel.tokenization.getLineTokens(lineNumber)`.
  final LineTokens? Function(dynamic textModel, int lineNumber)? getLineTokens;
}

/// 1:1: `export class GhostTextView extends Disposable`.
class GhostTextView extends Disposable {
  GhostTextView(
    this._editor,
    this._data,
    Map<String, Object?> options, {
    dynamic languageService,
    GhostTextViewHost host = const GhostTextViewHost(),
  }) : super() {
    final List<Object?> extraClasses =
        (options['extraClasses'] as List<Object?>?) ?? <Object?>[];
    _extraClasses = extraClasses.cast<String>();
    _isClickable = (options['isClickable'] as bool?) ?? false;
    _shouldKeepCursorStable = (options['shouldKeepCursorStable'] as bool?) ?? false;
    _minReservedLineCount = (options['minReservedLineCount'] as IObservable<num>?) ??
        constObservable<num>(0);
    _useSyntaxHighlighting = (options['useSyntaxHighlighting'] as IObservable<bool>?) ??
        constObservable<bool>(true);
    _highlightShortText =
        (options['highlightShortSuggestions'] as bool?) ?? false;
    _languageService = languageService;
    _host = host;

    _editorObs = observableCodeEditor(_editor);
    _additionalLinesWidget = AdditionalLinesWidget(
      _editor,
      derivedOpts<AdditionalLinesData?>(
        DerivedOpts<AdditionalLinesData?>(
          owner: this,
          equalsFn: (AdditionalLinesData? a, AdditionalLinesData? b) =>
              a == null || b == null ? a == b : a.equals(b),
        ),
        (IReader reader) {
          final GhostTextViewUiState? uiState = _state.read(reader);
          return uiState == null
              ? null
              : AdditionalLinesData(
                  uiState.lineNumber,
                  uiState.additionalLines,
                  (uiState.additionalReservedLineCount).toInt(),
                );
        },
      ),
      _shouldKeepCursorStable,
      _isClickable,
      host: _host,
    );
    register(_additionalLinesWidget);

    _isInlineTextHovered = _host.isTargetHovered != null
        ? _host.isTargetHovered!((dynamic p) {
            final dynamic target = (p as dynamic).target;
            final dynamic injectedText = (target as dynamic).detail?.injectedText;
            final Object? attached = (injectedText as dynamic)?.options?.attachedData;
            return (target as dynamic).type == MouseTargetType.CONTENT_TEXT &&
                attached is GhostTextAttachedData &&
                attached.owner == this;
          })
        : constObservable<bool>(false);

    register(toDisposable(() {
      _isDisposed.set(true, null, null);
    }));
    final Object? decorationsWs = _host.setDecorations?.call(_decorations);
    if (decorationsWs != null) {
      register(decorationsWs as IDisposable);
    }

    if (_isClickable) {
      register(_additionalLinesWidget.onDidClick((dynamic e) {
        _onDidClick.fire(e);
      }));
      final Object? mouseUp = _host.onMouseUp?.call((dynamic e) {
        if ((e as dynamic).target.type != MouseTargetType.CONTENT_TEXT) {
          return;
        }
        final Object? a = (e as dynamic).target.detail.injectedText?.options.attachedData;
        if (a is GhostTextAttachedData && a.owner == this) {
          _onDidClick.fire((e as dynamic).event);
        }
      });
      if (mouseUp != null) {
        register(mouseUp as IDisposable);
      }
    }

    register(autorun((IReader reader) {
      final GhostTextViewUiState? state = _state.read(reader);
      state?.handleInlineCompletionShown(state.telemetryViewData);
    }));

    register(autorunWithStore((IReader reader, DisposableStore store) {
      if (useSquigglesForWarning) {
        return;
      }

      final Object? state = _warningState.read(reader);
      if (state == null) {
        return;
      }

      final Object? widget = _host.createContentWidget?.call(<String, Object?>{
        'position': constObservable<Object?>(
            <String, Object?>{'preference': const <int>[2]}),
        'allowEditorOverflow': false,
        'domNode': _host.createViewZoneDomNode?.call(),
      });
      if (widget != null) {
        store.add(widget as IDisposable);
      }
    }));
  }

  final dynamic _editor;
  final IObservable<IGhostTextWidgetData?> _data;
  late final dynamic _languageService;
  late final GhostTextViewHost _host;

  late final ObservableCodeEditor _editorObs;
  late final List<String> _extraClasses;
  late final bool _isClickable;
  late final bool _shouldKeepCursorStable;
  late final IObservable<num> _minReservedLineCount;
  late final IObservable<bool> _useSyntaxHighlighting;
  late final bool _highlightShortText;

  final ISettableObservable<bool, void> _isDisposed =
      observableValue<bool, void>('isDisposed', false);

  late final IObservable<Object?> _warningState = derived<Object?, void>(
      (IReader reader) {
    final IGhostTextWidgetData? model = _data.read(reader);
    final GhostTextWidgetWarning? warning = model?.warning;
    if (model == null || warning == null) {
      return null;
    }
    final dynamic gt = model.ghostText;
    return <String, Object?>{
      'lineNumber': (gt as dynamic).lineNumber,
      'position': Position(
          (gt as dynamic).lineNumber as int,
          (((gt as dynamic).parts as List<GhostTextPart>)[0]).column),
      'icon': warning.icon,
    };
  });

  final Emitter<dynamic> _onDidClick = Emitter<dynamic>();

  /// 1:1: `public readonly onDidClick`.
  Event<dynamic> get onDidClick => _onDidClick.event;

  late final AdditionalLinesWidget _additionalLinesWidget;
  late final IObservable<bool> _isInlineTextHovered;

  /// 1:1: `_nonWhitespaceCount`.
  late final IObservable<int?> _nonWhitespaceCount =
      derived<int?, void>((IReader reader) {
    final IGhostTextWidgetData? data = _data.read(reader);
    if (data == null) {
      return null;
    }
    final dynamic ghostText = data.ghostText;
    final String allText = ((ghostText as dynamic).parts as List<GhostTextPart>)
        .map((GhostTextPart p) =>
            p.lines.map((IGhostTextLine l) => l.line).join(''))
        .join('');
    return allText.replaceAll(RegExp(r'\s'), '').length;
  });

  /// 1:1: `_extraClassNames`.
  late final IObservable<String> _extraClassNames =
      derived<String, void>((IReader reader) {
    final List<String> extraClasses = <String>[..._extraClasses];
    if (useSquigglesForWarning && _warningState.read(reader) != null) {
      extraClasses.add('warning');
    }
    final int? nonWhitespaceCount = _nonWhitespaceCount.read(reader);
    if (_highlightShortText &&
        nonWhitespaceCount != null &&
        nonWhitespaceCount < 3) {
      extraClasses.add('short-text');
    } else if (_useSyntaxHighlighting.read(reader)) {
      extraClasses.add('syntax-highlighted');
    }
    return extraClasses.map((String c) => ' $c').join('');
  });

  /// 1:1: `_state`.
  late final IObservable<GhostTextViewUiState?> _state =
      derived<GhostTextViewUiState?, void>((IReader reader) {
    if (_isDisposed.read(reader)) {
      return null;
    }

    final IGhostTextWidgetData? props = _data.read(reader);
    if (props == null) {
      return null;
    }

    final dynamic textModel =
        ((_editorObs as dynamic).model as IObservable<Object?>).read(reader);
    if (textModel == null) {
      return null;
    }

    final Object ghostText = props.ghostText;
    final ColumnRange? replacedRange = ghostText is GhostTextReplacement
        ? (ghostText as dynamic).columnRange as ColumnRange
        : null;

    final bool syntaxHighlightingEnabled = _useSyntaxHighlighting.read(reader);
    final String extraClassNames = _extraClassNames.read(reader);
    final GhostTextViewData data = computeGhostTextViewData(
        ghostText, textModel, ghostTextClassName + extraClassNames);

    final int lineNumber = (ghostText as dynamic).lineNumber as int;
    final String currentLine =
        (textModel as dynamic).getLineContent(lineNumber) as String;
    final StringEdit edit = StringEdit(
      data.inlineTexts
          .map((GhostTextInlineText t) =>
              StringReplacement.insert(t.column - 1, t.text))
          .toList(),
    );
    final List<LineTokens>? tokens = syntaxHighlightingEnabled
        ? _host.tokenizeLinesAt?.call(
            textModel,
            lineNumber,
            <String>[
              edit.apply(currentLine),
              ...data.additionalLines.map((GhostTextAdditionalLine l) => l.content),
            ],
          )
        : null;
    final List<OffsetRange> newRanges = edit.getNewRanges();
    final List<GhostTextInlineTextWithTokens> inlineTextsWithTokens = <GhostTextInlineTextWithTokens>[
      for (int idx = 0; idx < data.inlineTexts.length; idx++)
        GhostTextInlineTextWithTokens(
          data.inlineTexts[idx],
          tokens == null || tokens.isEmpty
              ? null
              : tokens[0].getTokensInRange(newRanges[idx]) as List<Object?>?,
        ),
    ];

    final List<LineData> tokenizedAdditionalLines = <LineData>[];
    for (int idx = 0; idx < data.additionalLines.length; idx++) {
      final GhostTextAdditionalLine l = data.additionalLines[idx];
      LineTokens content = tokens?[idx + 1] ??
          LineTokens.createEmpty(l.content,
              ((_languageService as dynamic).languageIdCodec) as dynamic);
      if (idx == data.additionalLines.length - 1 &&
          data.additionalLinesOriginalSuffix != null) {
        final LineTokens? original = _host.getLineTokens
            ?.call(textModel, data.additionalLinesOriginalSuffix!.lineNumber);
        if (original != null) {
          final TokenWithTextArray t = TokenWithTextArray.fromLineTokens(original);
          final Object? existingContent = t.slice(
              data.additionalLinesOriginalSuffix!.columnRange
                  .toZeroBasedOffsetRange());
          content = TokenWithTextArray.fromLineTokens(content)
              .append(existingContent as dynamic)
              .toLineTokens(content.languageIdCodec);
        }
      }
      tokenizedAdditionalLines.add(LineData(content, l.decorations));
    }

    final dynamic selection = _host.getSelection != null
        ? _host.getSelection!()
        : (_editor as dynamic).getSelection();
    final int cursorColumn =
        (selection as dynamic).getStartPosition().column as int;
    final List<GhostTextInlineTextWithTokens> disjointInlineTexts =
        inlineTextsWithTokens
            .where((GhostTextInlineTextWithTokens inline) => inline.text != '')
            .toList();
    final bool hasInsertionOnCurrentLine = disjointInlineTexts.isNotEmpty;
    final InlineCompletionViewData telemetryViewData = InlineCompletionViewData(
      (hasInsertionOnCurrentLine ? disjointInlineTexts[0].column : 1) -
          cursorColumn,
      hasInsertionOnCurrentLine
          ? 0
          : (data.additionalLines
                  .indexWhere((GhostTextAdditionalLine line) =>
                      line.content != '') +
              1),
      hasInsertionOnCurrentLine ? 1 : 0,
      data.additionalLines.length + (hasInsertionOnCurrentLine ? 1 : 0),
      0,
      sum(<num>[
            ...disjointInlineTexts
                .map((GhostTextInlineTextWithTokens inline) => inline.text.length),
          ]) +
          sum(<num>[
            ...tokenizedAdditionalLines
                .map((LineData line) => line.content.getTextLength()),
          ]),
      disjointInlineTexts.length +
          (data.additionalLines.isNotEmpty ? 1 : 0),
      disjointInlineTexts.length > 1 && tokenizedAdditionalLines.isEmpty
          ? disjointInlineTexts.every((GhostTextInlineTextWithTokens inline) =>
              inline.text == disjointInlineTexts[0].text)
          : null,
    );

    return GhostTextViewUiState(
      replacedRange: replacedRange,
      inlineTexts: inlineTextsWithTokens,
      additionalLines: tokenizedAdditionalLines,
      hiddenRange: data.hiddenRange,
      lineNumber: lineNumber,
      additionalReservedLineCount: _minReservedLineCount.read(reader),
      targetTextModel: textModel,
      syntaxHighlightingEnabled: syntaxHighlightingEnabled,
      telemetryViewData: telemetryViewData,
      handleInlineCompletionShown: props.handleInlineCompletionShown,
    );
  });

  /// 1:1: `_decorations`.
  late final IObservable<List<Object?>> _decorations =
      derived<List<Object?>, void>((IReader reader) {
    final GhostTextViewUiState? uiState = _state.read(reader);
    if (uiState == null) {
      return <Object?>[];
    }

    final List<Object?> decorations = <Object?>[];

    final String extraClassNames = _extraClassNames.read(reader);

    if (uiState.replacedRange != null) {
      decorations.add(<String, Object?>{
        'range': uiState.replacedRange!.toRange(uiState.lineNumber),
        'options': <String, Object?>{
          'inlineClassName':
              'inline-completion-text-to-replace$extraClassNames',
          'description': 'GhostTextReplacement',
        },
      });
    }

    if (uiState.hiddenRange != null) {
      decorations.add(<String, Object?>{
        'range': uiState.hiddenRange!.toRange(uiState.lineNumber),
        'options': <String, Object?>{
          'inlineClassName': 'ghost-text-hidden',
          'description': 'ghost-text-hidden',
        },
      });
    }

    for (final GhostTextInlineTextWithTokens p in uiState.inlineTexts) {
      String inlineExtraClassNames = '';
      if (_highlightShortText && p.text.length < 5) {
        inlineExtraClassNames += ' short-text';
      }
      decorations.add(<String, Object?>{
        'range': Range.fromPositions(Position(uiState.lineNumber, p.column)),
        'options': <String, Object?>{
          'description': 'ghost-text-decoration',
          'after': <String, Object?>{
            'content': p.text,
            'tokens': p.tokens,
            'inlineClassName': (p.preview
                    ? 'ghost-text-decoration-preview'
                    : 'ghost-text-decoration') +
                (_isClickable ? ' clickable' : '') +
                extraClassNames +
                inlineExtraClassNames +
                p.lineDecorations
                    .map((LineDecoration d) => ' ${d.className}')
                    .join(''),
            'cursorStops': 1, // `InjectedTextCursorStops.Left`
            'attachedData': GhostTextAttachedData(this),
          },
          'showIfCollapsed': true,
        },
      });
    }

    return decorations;
  });

  /// 1:1: `public readonly isHovered`.
  late final IObservable<bool> isHovered = derived<bool, void>((IReader reader) {
    if (_isDisposed.read(reader)) {
      return false;
    }
    return _isInlineTextHovered.read(reader) ||
        _additionalLinesWidget.isHovered.read(reader);
  });

  /// 1:1: `public readonly height`.
  late final IObservable<num> height = derived<num, void>((IReader reader) {
    final num lineHeight =
        (_editorObs.getOption(EditorOption.lineHeight) as IObservable<num>)
            .read(reader);
    return lineHeight +
        (_additionalLinesWidget.viewZoneHeight.read(reader) ?? 0);
  });

  /// 1:1: `public ownsViewZone(viewZoneId)`.
  bool ownsViewZone(String viewZoneId) =>
      _additionalLinesWidget.viewZoneId == viewZoneId;

  /// 1:1: `static getWarningWidgetContext(domNode)`.
  static Object? getWarningWidgetContext(Object? domNode) {
    final Object? data = (domNode as dynamic)?.ghostTextViewWarningWidgetData;
    if (data != null) {
      return data;
    }
    final Object? parent = (domNode as dynamic)?.parentElement;
    if (parent != null) {
      return GhostTextView.getWarningWidgetContext(parent);
    }
    return null;
  }

  /// Test/replay seams.
  GhostTextViewUiState? get stateNow => _state.get();
  List<Object?> get decorationsNow => _decorations.get();
  String get extraClassNamesNow => _extraClassNames.get();
  int? get nonWhitespaceCountNow => _nonWhitespaceCount.get();
}

/// 1:1: the `_state` object literal.
class GhostTextViewUiState {
  const GhostTextViewUiState({
    required this.replacedRange,
    required this.inlineTexts,
    required this.additionalLines,
    required this.hiddenRange,
    required this.lineNumber,
    required this.additionalReservedLineCount,
    required this.targetTextModel,
    required this.syntaxHighlightingEnabled,
    required this.telemetryViewData,
    required this.handleInlineCompletionShown,
  });

  final ColumnRange? replacedRange;
  final List<GhostTextInlineTextWithTokens> inlineTexts;
  final List<LineData> additionalLines;
  final ColumnRange? hiddenRange;
  final int lineNumber;
  final num additionalReservedLineCount;
  final Object targetTextModel;
  final bool syntaxHighlightingEnabled;
  final InlineCompletionViewData telemetryViewData;
  final void Function(InlineCompletionViewData viewData)
      handleInlineCompletionShown;
}

/// 1:1: `inlineTextsWithTokens` element (`{ ...t, tokens }`).
class GhostTextInlineTextWithTokens {
  const GhostTextInlineTextWithTokens(this._source, this.tokens);

  final GhostTextInlineText _source;
  final List<Object?>? tokens;

  int get column => _source.column;
  String get text => _source.text;
  bool get preview => _source.preview;
  List<LineDecoration> get lineDecorations => _source.lineDecorations;
}

/// 1:1: `export class AdditionalLinesWidget extends Disposable`.
class AdditionalLinesWidget extends Disposable {
  AdditionalLinesWidget(
    this._editor,
    this._lines,
    this._shouldKeepCursorStable,
    this._isClickable, {
    GhostTextViewHost host = const GhostTextViewHost(),
  }) : super() {
    _host = host;
    _viewZoneHeight = observableValue<num?, void>('viewZoneHeight', null);
    _editorOptionsChanged = observableSignalFromEvent(
      'editorOptionChanged',
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
        // 1:1: the source listens to configuration changes and re-renders; the
        // listener registration itself is a host concern.
        return _NoopDisposable();
      },
    );
    _entityEmitter = Emitter<dynamic>();
    _viewZoneListener = MutableDisposable();
    isHovered = host.isTargetHovered != null
        ? host.isTargetHovered!((dynamic p) => isTargetGhostText(
            (p as dynamic).target.element))
        : constObservable<bool>(false);
    _hasBeenAccepted = false;

    if (host.isCodeEditorWidget?.call(_editor) == true &&
        _shouldKeepCursorStable) {
      final Object? beforeExecute = host.onBeforeExecuteEdit?.call((dynamic e) {
        _hasBeenAccepted = (e as dynamic).source == 'inlineCompletionAccept';
      });
      if (beforeExecute != null) {
        register(beforeExecute as IDisposable);
      }
    }

    register(autorun((IReader reader) {
      // 1:1: update view zone
      final AdditionalLinesData? lines = _lines.read(reader);
      _editorOptionsChanged.read(reader);

      if (lines != null) {
        _hasBeenAccepted = false;
        updateLines(lines.lineNumber, lines.additionalLines,
            lines.minReservedLineCount);
      } else {
        clear();
      }
    }));
  }

  final dynamic _editor;
  final IObservable<AdditionalLinesData?> _lines;
  final bool _shouldKeepCursorStable;
  final bool _isClickable;
  late final GhostTextViewHost _host;

  late final ISettableObservable<num?, void> _viewZoneHeight;
  late final IObservable<dynamic> _editorOptionsChanged;
  late final MutableDisposable _viewZoneListener;
  late Emitter<dynamic> _entityEmitter;
  late final IObservable<bool> isHovered;
  bool _hasBeenAccepted = false;

  _ViewZoneInfo? _viewZoneInfo;

  /// 1:1: `public get viewZoneId()`.
  String? get viewZoneId => _viewZoneInfo?.viewZoneId;

  /// 1:1: `public get viewZoneHeight()`.
  IObservable<num?> get viewZoneHeight => _viewZoneHeight;

  /// 1:1: `public readonly onDidClick`.
  Event<dynamic> get onDidClick => _entityEmitter.event;

  @override
  void dispose() {
    super.dispose();
    clear();
  }

  /// 1:1: `private clear()`.
  void clear() {
    _viewZoneListener.clear();

    _host.changeViewZones?.call((Object changeAccessor) {
      removeActiveViewZone(changeAccessor);
    });
  }

  /// 1:1: `private updateLines(lineNumber, additionalLines, minReservedLineCount)`.
  void updateLines(
      int lineNumber, List<LineData> additionalLines, int minReservedLineCount) {
    final dynamic textModel = (_editor as dynamic).getModel();
    if (textModel == null) {
      return;
    }

    final int tabSize =
        (((textModel as dynamic).getOptions() as dynamic).tabSize) as int;

    _host.changeViewZones?.call((Object changeAccessor) {
      final DisposableStore store = DisposableStore();

      removeActiveViewZone(changeAccessor);

      final int heightInLines =
          math.max(additionalLines.length, minReservedLineCount);
      if (heightInLines > 0) {
        final Object? domNode = _host.createViewZoneDomNode?.call();
        if (domNode != null) {
          _host.renderLines?.call(
              domNode,
              tabSize,
              additionalLines,
              (_editor as dynamic).getOptions(),
              _isClickable);

          if (_isClickable) {
            final Object? down = _host.addDomListener
                ?.call(domNode, 'mousedown', (dynamic e) {
              (e as dynamic).preventDefault(); // prevents the editor losing focus
            });
            if (down != null) {
              store.add(down as IDisposable);
            }
            final Object? click =
                _host.addDomListener?.call(domNode, 'click', (dynamic e) {
              if (isTargetGhostText((e as dynamic).target)) {
                _entityEmitter.fire(e);
              }
            });
            if (click != null) {
              store.add(click as IDisposable);
            }
          }

          addViewZone(changeAccessor, lineNumber, heightInLines, domNode);
        }
      }

      _viewZoneListener.value = store;
    });
  }

  /// 1:1: `private addViewZone(accessor, afterLineNumber, heightInLines, domNode)`.
  void addViewZone(
      Object changeAccessor, int afterLineNumber, int heightInLines, Object domNode) {
    final String id = (changeAccessor as dynamic).addZone(<String, Object?>{
      'afterLineNumber': afterLineNumber,
      'heightInLines': heightInLines,
      'domNode': domNode,
      'afterColumnAffinity': PositionAffinity.Right,
      'onComputedHeight': (num height) {
        _viewZoneHeight.set(height, null, null);
      },
    }) as String;

    keepCursorStable(afterLineNumber, heightInLines);

    _viewZoneInfo = _ViewZoneInfo(
      viewZoneId: id,
      heightInLines: heightInLines,
      lineNumber: afterLineNumber,
    );
  }

  /// 1:1: `private removeActiveViewZone(changeAccessor)`.
  void removeActiveViewZone(Object changeAccessor) {
    final _ViewZoneInfo? info = _viewZoneInfo;
    if (info != null) {
      (changeAccessor as dynamic).removeZone(info.viewZoneId);

      if (!_hasBeenAccepted) {
        keepCursorStable(info.lineNumber, -info.heightInLines);
      }

      _viewZoneInfo = null;
      _viewZoneHeight.set(null, null, null);
    }
  }

  /// 1:1: `private keepCursorStable(lineNumber, heightInLines)`.
  void keepCursorStable(int lineNumber, int heightInLines) {
    if (!_shouldKeepCursorStable) {
      return;
    }

    final dynamic selection = _host.getSelection != null
        ? _host.getSelection!()
        : (_editor as dynamic).getSelection();
    final int? cursorLineNumber =
        (selection as dynamic)?.getStartPosition()?.lineNumber as int?;
    if (cursorLineNumber != null && lineNumber < cursorLineNumber) {
      final num scrollTop = _host.getScrollTop != null
          ? _host.getScrollTop!()
          : (_editor as dynamic).getScrollTop() as num;
      final num lineHeight = _host.getOption != null
          ? _host.getOption!(EditorOption.lineHeight)! as num
          : (_editor as dynamic).getOption(EditorOption.lineHeight) as num;
      if (_host.setScrollTop != null) {
        _host.setScrollTop!(scrollTop + heightInLines * lineHeight);
      } else {
        (_editor as dynamic).setScrollTop(scrollTop + heightInLines * lineHeight);
      }
    }
  }
}

class _ViewZoneInfo {
  const _ViewZoneInfo({
    required this.viewZoneId,
    required this.heightInLines,
    required this.lineNumber,
  });

  final String viewZoneId;
  final int heightInLines;
  final int lineNumber;
}

class _NoopDisposable implements IDisposable {
  // The source's listener registration is a host hook.
  @override
  void dispose() {}
}

/// 1:1: `function isTargetGhostText(target)`.
bool isTargetGhostText(Object? target) =>
    (target as dynamic)?.classList?.contains(ghostTextClassName) == true;

/// 1:1: `function renderLines(domNode, tabSize, lines, opts, isClickable)`.
///
/// The source builds the DOM via `StringBuilder` + `renderViewLine`. The port
/// keeps the control flow and hands each `RenderLineInput` to the host so the
/// actual HTML rendering stays a host concern.
void renderLines(
  Object domNode,
  int tabSize,
  List<LineData> lines,
  dynamic opts,
  bool isClickable, {
  GhostTextViewHost host = const GhostTextViewHost(),
}) {
  final dynamic options = opts;
  final bool disableMonospaceOptimizations =
      (options as dynamic).get(EditorOption.disableMonospaceOptimizations) as bool;
  final int stopRenderingLineAfter =
      (options as dynamic).get(EditorOption.stopRenderingLineAfter) as int;
  // To avoid visual confusion, we don't want to render visible whitespace
  const String renderWhitespace = 'none';
  final bool renderControlCharacters =
      (options as dynamic).get(EditorOption.renderControlCharacters) as bool;
  final dynamic fontLigatures =
      (options as dynamic).get(EditorOption.fontLigatures);
  final dynamic fontInfo = (options as dynamic).get(EditorOption.fontInfo);
  final num lineHeight = (options as dynamic).get(EditorOption.lineHeight) as num;
  final bool useTwoCellFullwidthCharacters =
      (options as dynamic).get(EditorOption.effectiveFullwidthCharacterWidth) ==
          'twoCells';

  String classNames = 'suggest-preview-text';
  if (isClickable) {
    classNames += ' clickable';
  }

  // 1:1: the source appends `<div class=...>` per line + `renderViewLine`.
  // Each rendered line is handed to the host in the same order.
  for (int i = 0; i < lines.length; i++) {
    final LineData lineData = lines[i];
    final LineTokens lineTokens = lineData.content;
    final String line = lineTokens.getLineContent();
    host.renderLines?.call(
      domNode,
      tabSize,
      <LineData>[LineData(lineTokens, lineData.decorations)],
      <String, Object?>{
        'classNames': classNames,
        'index': i,
        'top': i * lineHeight,
        'line': line,
        'isBasicASCII': _isBasicASCII(line),
        'containsRTL': _containsRTL(line),
        'disableMonospaceOptimizations': disableMonospaceOptimizations,
        'stopRenderingLineAfter': stopRenderingLineAfter,
        'renderWhitespace': renderWhitespace,
        'renderControlCharacters': renderControlCharacters,
        'fontLigaturesOff': fontLigatures == 'off',
        'fontInfo': fontInfo,
        'useTwoCellFullwidthCharacters': useTwoCellFullwidthCharacters,
      },
      isClickable,
    );
  }

  host.applyFontInfo?.call(domNode, fontInfo);
}

/// 1:1: `strings.isBasicASCII` (used by `renderLines`).
bool _isBasicASCII(String str) => str.codeUnits.every((int c) => c < 128);

/// 1:1: `strings.containsRTL` (used by `renderLines`).
bool _containsRTL(String str) => RegExp(r'[\u0591-\u07FF\uFB1D-\uFDFD\uFE70-\uFEFC]')
    .hasMatch(str);
