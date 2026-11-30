// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineEdits/inlineEditsViews/longDistanceHint/longDistancePreviewEditor.ts
//   @bfbf12b (427 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ITextModel` / `ICodeEditor` / `ObservableCodeEditor` and the embedded
//     preview editor, gutter indicator + services are dynamic handles / host
//     hooks (`previewEditorFactory`, `gutterIndicatorFactory`, `dom`).
//   * The `n` DOM builder is abstracted behind [LongDistanceDom] (default noop).
//   * `JumpToView` and the gutter indicator are host-instantiated (their real
//     ports exist; wiring is deferred to the host).
//   * `expandLineRangeWithContext` / `growUntilVariableBoundaries` are exposed
//     and truth-replayed; `_state` is ported as [computePreviewState].
// ---------------------------------------------------------------------------

import '../../../../../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../../../../../base/common/numbers.dart' show clamp;
import '../../../../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        autorun,
        constObservable,
        derived;
import '../../../../../../../browser/observable_code_editor.dart'
    show ICodeEditorForObservableCodeEditor, ObservableCodeEditor,
        observableCodeEditor;
import '../../../../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../../../../common/core/position.dart' show Position;
import '../../../../../../../common/core/range.dart' show Range;
import '../../../../../../../common/core/ranges/line_range.dart' show LineRange;
import '../../../../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../../../../common/diff/range_mapping.dart'
    show DetailedLineRangeMapping, RangeMapping;
import '../../../../../../inlineCompletions/browser/model/text_model_value_reference.dart'
    show TextModelValueReference;
import '../../utils/utils.dart' show classNames, maxContentWidthInRange;

/// 1:1: `export interface ILongDistancePreviewProps`.
class ILongDistancePreviewProps {
  ILongDistancePreviewProps({
    required this.nextCursorPosition,
    required this.diff,
    required this.model,
    required this.inlineSuggestInfo,
    this.showInlineEditMenu,
    required this.target,
  });

  final Position? nextCursorPosition;
  final List<DetailedLineRangeMapping> diff;
  final dynamic model; // SimpleInlineSuggestModel
  final dynamic inlineSuggestInfo; // InlineSuggestionGutterMenuData
  final bool? showInlineEditMenu;
  final TextModelValueReference target;
}

/// The `_state` carrier.
class LongDistancePreviewState {
  LongDistancePreviewState({
    required this.mode,
    required this.targetLineNumber,
    required this.visibleLineRange,
    required this.textModel,
    required this.diff,
  });

  final String mode; // 'original' | 'modified'
  final int targetLineNumber;
  final LineRange visibleLineRange;
  final dynamic textModel; // TextModelValueReference | undefined
  final List<DetailedLineRangeMapping> diff;
}

/// 1:1: `function expandLineRangeWithContext(...)`.
LineRange expandLineRangeWithContext(
    int targetLineNumber, int contextLineCount, int lineCount) {
  final int clampedTarget =
      targetLineNumber < 1 ? 1 : (targetLineNumber > lineCount ? lineCount : targetLineNumber);
  final int startLineNumber =
      clampedTarget - contextLineCount < 1 ? 1 : clampedTarget - contextLineCount;
  final int endLineNumberExclusive = clampedTarget + contextLineCount + 1 > lineCount + 1
      ? lineCount + 1
      : clampedTarget + contextLineCount + 1;
  return LineRange(startLineNumber, endLineNumberExclusive);
}

/// 1:1: the `_state` derived body (`mode`/`targetLineNumber`/`visibleLineRange`).
LongDistancePreviewState? computePreviewState({
  required ILongDistancePreviewProps props,
  required int contextLineCount,
  required int displayLineCount,
  required dynamic previewTextModel,
}) {
  String mode;
  int targetLineNumber;

  if (props.nextCursorPosition != null) {
    mode = 'original';
    targetLineNumber = props.nextCursorPosition!.lineNumber;
  } else {
    final List<RangeMapping>? inner = props.diff[0].innerChanges;
    if (inner == null || inner.every((RangeMapping c) => c.modifiedRange.isEmpty())) {
      mode = 'original';
      targetLineNumber = props.diff[0].original.startLineNumber;
    } else {
      mode = 'modified';
      targetLineNumber = props.diff[0].modified.startLineNumber;
    }
  }

  final dynamic textModel = mode == 'modified'
      ? TextModelValueReference.snapshot(previewTextModel as dynamic)
      : props.target;

  final LineRange visibleLineRange =
      expandLineRangeWithContext(targetLineNumber, contextLineCount, displayLineCount);

  return LongDistancePreviewState(
    mode: mode,
    targetLineNumber: targetLineNumber,
    visibleLineRange: visibleLineRange,
    textModel: textModel,
    diff: props.diff,
  );
}

/// 1:1: `function growUntilVariableBoundaries(textModel, range, maxGrow)`.
Range growUntilVariableBoundaries(dynamic textModel, Range range, int maxGrow) {
  final Position startPosition = range.getStartPosition();
  final Position endPosition = range.getEndPosition();
  final String line =
      textModel.getLineContent(startPosition.lineNumber) as String;

  bool isVariableNameCharacter(int col) {
    final String char = col - 1 < line.length && col - 1 >= 0
        ? line[col - 1]
        : '';
    return RegExp(r'[a-zA-Z0-9_]').hasMatch(char);
  }

  bool isWhitespace(int col) {
    final String char = col - 1 < line.length && col - 1 >= 0
        ? line[col - 1]
        : '';
    return char == ' ' || char == '\t';
  }

  int startColumn = startPosition.column;
  while (startColumn > 1 &&
      isVariableNameCharacter(startColumn) &&
      !isWhitespace(startColumn - 1) &&
      startPosition.column - startColumn < maxGrow) {
    startColumn--;
  }

  int endColumn = endPosition.column - 1;
  while (endColumn <= line.length &&
      isVariableNameCharacter(endColumn) &&
      !isWhitespace(endColumn + 1) &&
      endColumn - endPosition.column < maxGrow) {
    endColumn++;
  }

  return Range(startPosition.lineNumber, startColumn, endPosition.lineNumber,
      endColumn + 1);
}

/// A buildable DOM node (or `null` element for the noop builder).
class LongDistanceNode {
  const LongDistanceNode(this.element);

  final Object? element;

  LongDistanceNode keepUpdated(Object store) => this;
}

/// 1:1: the `n` DOM builder surface used by this view.
abstract class LongDistanceDom {
  const LongDistanceDom();

  LongDistanceRef ref();
  LongDistanceNode div(Map<String, Object?> attrs, List<Object?> children,
      {LongDistanceRef? ref});

  static const LongDistanceDom noop = _NoopLongDistanceDom();
}

class LongDistanceRef {
  Object? element;
}

class _NoopLongDistanceDom extends LongDistanceDom {
  const _NoopLongDistanceDom();

  @override
  LongDistanceRef ref() => LongDistanceRef();

  @override
  LongDistanceNode div(Map<String, Object?> attrs, List<Object?> children,
          {LongDistanceRef? ref}) =>
      const LongDistanceNode(null);
}

/// 1:1: `export class LongDistancePreviewEditor extends Disposable`.
class LongDistancePreviewEditor extends Disposable {
  LongDistancePreviewEditor(
    this._previewTextModel,
    this._properties,
    this._parentEditor,
    IObservable<String> tabAction, {
    dynamic instantiationService,
    dynamic previewEditor,
    dynamic previewEditorFactory,
    void Function(dynamic previewEditorObs, IObservable<dynamic> data,
            IObservable<String> tabAction)? gutterIndicatorFactory,
    LongDistanceDom? dom,
    dynamic parentEditorObs,
    bool wireEmbedded = true,
  }) : super() {
    _tabAction = tabAction;
    _dom = dom ?? LongDistanceDom.noop;
    _gutterIndicatorFactory = gutterIndicatorFactory;
    _previewRef = _dom.ref();

    final dynamic pe = previewEditor ??
        (previewEditorFactory == null ? null : previewEditorFactory(_previewRef.element));
    this.previewEditor = pe;
    _parentEditorObs = parentEditorObs ??
        observableCodeEditor(_parentEditor as ICodeEditorForObservableCodeEditor);
    _previewEditorObs = pe == null
        ? constObservable<Object?>(null)
        : observableCodeEditor(pe as ICodeEditorForObservableCodeEditor);

    state = derived<LongDistancePreviewState?, void>((IReader reader) {
      final ILongDistancePreviewProps? props = _properties.read(reader);
      if (props == null) {
        return null;
      }

      final int contextLineCount = (((_parentEditorObs as dynamic)
                      .getOption(EditorOption.inlineSuggest) as dynamic)
                  .read(reader) as dynamic)
              .edits
              .longDistanceHintContextLineCount as int;
      final dynamic display = props.nextCursorPosition != null
          ? props.target.dangerouslyGetUnderlyingModel()
          : _previewTextModel;
      final int displayLineCount =
          display == null ? 0 : (display.getLineCount() as int);

      return computePreviewState(
        props: props,
        contextLineCount: contextLineCount,
        displayLineCount: displayLineCount,
        previewTextModel: _previewTextModel,
      );
    });

    element = _dom.div(<String, Object?>{
      'class': 'preview',
      'style': <String, Object?>{},
    }, const <Object?>[], ref: _previewRef);

    if (wireEmbedded && pe != null) {
      register(autorun((dynamic reader) {
        final LongDistancePreviewState? tm = state.read(reader);
        if (tm?.textModel != null) {
          pe.setModel((tm!.textModel as dynamic).dangerouslyGetUnderlyingModel());
        }
      }));

      register(((_previewEditorObs as dynamic).setDecorations(
              derived<List<Object?>, void>((IReader reader) {
        final LongDistancePreviewState? s = state.read(reader);
        final Map<String, List<Map<String, Object?>>>? d =
            editorDecorations.read(reader);
        if (d == null) {
          return <Object?>[];
        }
        final List<Map<String, Object?>>? list =
            s?.mode == 'original' ? d['originalDecorations'] : d['modifiedDecorations'];
        return list ?? <Object?>[];
      })) as dynamic));

      // Mirror the cursor position.
      register(autorun((dynamic reader) {
        if (_properties.read(reader) == null) {
          return;
        }
        final Position? cursorPosition =
            ((_parentEditorObs as dynamic).cursorPosition as dynamic)
                .read(reader) as Position?;
        if (cursorPosition != null) {
          pe.setPosition(
              (_previewTextModel as dynamic).validatePosition(cursorPosition),
              'longDistanceHintPreview');
        }
      }));

      register(autorun((dynamic reader) {
        final LongDistancePreviewState? s = state.read(reader);
        if (s == null) {
          return;
        }
        final int digits =
            (s.visibleLineRange.endLineNumberExclusive - 1).toString().length;
        pe.updateOptions(<String, Object?>{'lineNumbersMinChars': digits + 1});
      }));

      if (_gutterIndicatorFactory != null) {
        _gutterIndicatorFactory(
          _previewEditorObs,
          derived<Object?, void>((IReader reader) {
            final LongDistancePreviewState? s = state.read(reader);
            if (s == null) {
              return null;
            }
            final ILongDistancePreviewProps? props = _properties.read(reader);
            if (props == null || props.showInlineEditMenu == false) {
              return null;
            }
            return <String, Object?>{
              'inlineSuggestInfo': props.inlineSuggestInfo,
              'targetLineRange': LineRange.ofLength(s.targetLineNumber, 1),
              'model': props.model,
              'x': null,
            };
          }),
          _tabAction,
        );
      }

      updatePreviewEditorEffect.recomputeInitiallyAndOnChange(this);
    }

    contentHeight = derived<num?, void>((IReader reader) {
      final LongDistancePreviewState? viewState = state.read(reader);
      if (viewState == null) {
        return null;
      }
      final List<num> heights =
          ((_previewEditorObs as dynamic).observeLineHeightsForLineRange(
                      viewState.visibleLineRange) as dynamic)
              .read(reader) as List<num>;
      return heights.fold<num>(0, (num sum, num h) => sum + h);
    });
  }

  late final IObservable<Map<String, List<Map<String, Object?>>>?>
      editorDecorations =
      derived<Map<String, List<Map<String, Object?>>>?, void>((IReader reader) {
    final LongDistancePreviewState? s = state.read(reader);
    if (s == null) {
      return null;
    }

    final List<DetailedLineRangeMapping> diff = s.diff;
    final List<Map<String, Object?>> originalDecorations = <Map<String, Object?>>[];
    final List<Map<String, Object?>> modifiedDecorations = <Map<String, Object?>>[];

    Map<String, Object?> reg(String className, String description,
            {bool isWholeLine = false, int? zIndex}) =>
        <String, Object?>{
          'className': className,
          'description': description,
          'isWholeLine': isWholeLine,
          if (zIndex != null) 'zIndex': zIndex,
        };

    final Map<String, Object?> diffWholeLineDeleteDecoration =
        reg('inlineCompletions-char-delete', 'char-delete', zIndex: 1);
    final Map<String, Object?> diffWholeLineAddDecoration =
        reg('inlineCompletions-char-insert', 'char-insert', isWholeLine: true);
    final Map<String, Object?> diffAddDecoration =
        reg('inlineCompletions-char-insert', 'char-insert');

    const bool hideEmptyInnerDecorations = true;
    for (final DetailedLineRangeMapping m in diff) {
      if (m.modified.isEmpty || m.original.isEmpty) {
        if (!m.original.isEmpty) {
          originalDecorations.add(<String, Object?>{
            'range': m.original.toInclusiveRange(),
            'options': diffWholeLineDeleteDecoration,
          });
        }
        if (!m.modified.isEmpty) {
          modifiedDecorations.add(<String, Object?>{
            'range': m.modified.toInclusiveRange(),
            'options': diffWholeLineAddDecoration,
          });
        }
      } else {
        for (final RangeMapping i in m.innerChanges ?? <RangeMapping>[]) {
          if (m.original.contains(i.originalRange.startLineNumber) &&
              !(hideEmptyInnerDecorations && i.originalRange.isEmpty())) {
            originalDecorations.add(<String, Object?>{
              'range': i.originalRange,
              'options': <String, Object?>{
                'description': 'char-delete',
                'shouldFillLineOnLineBreak': false,
                'className': classNames(<Object?>[
                  'inlineCompletions-char-delete',
                  if (i.originalRange.isEmpty()) 'empty',
                ]),
                'zIndex': 1,
              },
            });
          }
          if (m.modified.contains(i.modifiedRange.startLineNumber)) {
            modifiedDecorations.add(<String, Object?>{
              'range': i.modifiedRange,
              'options': diffAddDecoration,
            });
          }
        }
      }
    }

    return <String, List<Map<String, Object?>>>{
      'originalDecorations': originalDecorations,
      'modifiedDecorations': modifiedDecorations,
    };
  });

  final dynamic _previewTextModel;
  final IObservable<ILongDistancePreviewProps?> _properties;
  final dynamic _parentEditor;
  late final IObservable<String> _tabAction;
  late final LongDistanceDom _dom;
  late final LongDistanceRef _previewRef;
  late final void Function(dynamic previewEditorObs, IObservable<dynamic> data,
      IObservable<String> tabAction)? _gutterIndicatorFactory;

  late final dynamic _parentEditorObs;
  dynamic _previewEditorObs;

  dynamic previewEditor;
  late final LongDistanceNode element;

  late final IObservable<LongDistancePreviewState?> state;
  late final IObservable<num?> contentHeight;

  late final IObservable<void> updatePreviewEditorEffect =
      derived<void, void>((IReader reader) {
    (_previewEditorObs as dynamic).model.read(reader);
    final LineRange? range = state.read(reader)?.visibleLineRange;
    if (range == null) {
      return;
    }
    final dynamic pe = previewEditor;
    if (pe == null) {
      return;
    }
    final List<Range> hiddenAreas = <Range>[];
    if (range.startLineNumber > 1) {
      hiddenAreas.add(Range(1, 1, range.startLineNumber - 1, 1));
    }
    final int lineCount = (_previewTextModel as dynamic).getLineCount() as int;
    if (range.endLineNumberExclusive < lineCount + 1) {
      hiddenAreas.add(Range(range.endLineNumberExclusive, 1, lineCount + 1, 1));
    }
    pe.setHiddenAreas(hiddenAreas, null, true);
  });

  late final IObservable<Map<String, Object?>?> horizontalContentRangeInPreviewEditorToShow =
      derived<Map<String, Object?>?, void>((IReader reader) =>
          _getHorizontalContentRangeInPreviewEditorToShow(previewEditor, reader));

  Map<String, Object?>? _getHorizontalContentRangeInPreviewEditorToShow(
      dynamic editor, IReader reader) {
    final LongDistancePreviewState? s = state.read(reader);
    if (s == null) {
      return null;
    }

    final List<DetailedLineRangeMapping> diff = s.diff;
    final Position? jumpToPos = _properties.read(reader)?.nextCursorPosition;

    final LineRange visibleRange = s.visibleLineRange;
    final dynamic l = (_previewEditorObs as dynamic).layoutInfo.read(reader);
    final num trueContentWidth = maxContentWidthInRange(
        _previewEditorObs as ObservableCodeEditor, visibleRange, reader);

    Range firstCharacterChange;
    final List<RangeMapping>? inner = diff[0].innerChanges;
    if (jumpToPos != null) {
      firstCharacterChange = Range.fromPositions(jumpToPos);
    } else if (inner != null && inner.isNotEmpty) {
      firstCharacterChange = s.mode == 'modified'
          ? inner[0].modifiedRange
          : inner[0].originalRange;
    } else {
      return null;
    }

    final dynamic model = (editor as dynamic).getModel();
    final Range preferredRange =
        growUntilVariableBoundaries(model, firstCharacterChange, 5);
    final num leftOffset = ((_previewEditorObs as dynamic)
            .getLeftOfPosition(preferredRange.getStartPosition(), reader) as num);
    final num rightOffset = ((_previewEditorObs as dynamic)
            .getLeftOfPosition(preferredRange.getEndPosition(), reader) as num);

    final num left = clamp(leftOffset, 0, trueContentWidth);
    final num right = clamp(rightOffset, left, trueContentWidth);

    final int indentCol =
        (model.getLineFirstNonWhitespaceColumn(preferredRange.startLineNumber) as int);
    final num indentationEnd = ((_previewEditorObs as dynamic).getLeftOfPosition(
            Position(preferredRange.startLineNumber, indentCol), reader) as num);

    final OffsetRange preferredRangeToReveal =
        OffsetRange(left.toInt(), right.toInt());

    return <String, Object?>{
      'indentationEnd': indentationEnd,
      'preferredRangeToReveal': preferredRangeToReveal,
      'maxEditorWidth': trueContentWidth + (l.contentLeft as num),
      'contentWidth': trueContentWidth,
      'nonContentWidth': l.contentLeft,
    };
  }

  void layout(dynamic dimension, num desiredPreviewEditorScrollLeft) {
    (previewEditor as dynamic).layout(dimension);
    ((_previewEditorObs as dynamic).editor as dynamic)
        .setScrollLeft(desiredPreviewEditorScrollLeft);
  }

  IObservable<num>? get minEditorScrollHeight => null;
}
