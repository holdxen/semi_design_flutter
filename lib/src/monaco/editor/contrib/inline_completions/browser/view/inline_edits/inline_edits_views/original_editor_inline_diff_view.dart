// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineEdits/inlineEditsViews/originalEditorInlineDiffView.ts @bfbf12b
//   (266 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / `ITextModel` / `ObservableCodeEditor` are dynamic handles.
//   * Decoration options are carried as `Map<String,Object?>` (the port's
//     setDecorations contract takes `List<Object?>`), instead of
//     `ModelDecorationOptions.register(...)`.
//   * `modelTokenizationFinished` uses an injectable `tokenizationTick`
//     observable (default `constObservable(0)`); the hover/mouse wiring is
//     host-guarded.
//   * `allowsTrueInlineDiffRendering` is 1:1 and truth-replayed.
// ---------------------------------------------------------------------------

import '../../../../../../../base/common/event.dart' show Emitter, Event;
import '../../../../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../../../../base/common/observable.dart'
    show IObservable, IReader, autorunWithStore, constObservable, derived;
import '../../../../../../browser/observable_code_editor.dart'
    show ICodeEditorForObservableCodeEditor, observableCodeEditor;
import '../../../../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../../../../common/core/range.dart' show Range;
import '../../../../../../common/diff/range_mapping.dart'
    show DetailedLineRangeMapping, RangeMapping;
import '../utils/utils.dart' show classNames;
import '../../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show IInlineEditsView, InlineEditClickEvent;

/// 1:1: `export interface IOriginalEditorInlineDiffViewState`.
class IOriginalEditorInlineDiffViewState {
  IOriginalEditorInlineDiffViewState({
    required this.diff,
    required this.modifiedText,
    required this.mode,
    required this.editorType,
    required this.modifiedCodeEditor,
  });

  final List<DetailedLineRangeMapping> diff;
  final dynamic modifiedText; // AbstractText
  final String mode; // 'insertionInline' | 'sideBySide' | 'deletion' | 'lineReplacement'
  final String editorType;
  final dynamic modifiedCodeEditor;
}

Map<String, Object?> _decoration(String className, String description,
        {bool isWholeLine = false, String? marginClassName, int? zIndex}) =>
    <String, Object?>{
      'className': className,
      'description': description,
      'isWholeLine': isWholeLine,
      if (marginClassName != null) 'marginClassName': marginClassName,
      if (zIndex != null) 'zIndex': zIndex,
    };

/// 1:1: `function allowsTrueInlineDiffRendering(mapping)`.
bool allowsTrueInlineDiffRendering(DetailedLineRangeMapping mapping) {
  final List<RangeMapping>? innerChanges = mapping.innerChanges;
  if (innerChanges == null) {
    return false;
  }
  return innerChanges.every((RangeMapping c) =>
      c.modifiedRange.isSingleLine() && c.originalRange.isSingleLine());
}

/// 1:1: `export class OriginalEditorInlineDiffView extends Disposable`.
class OriginalEditorInlineDiffView extends Disposable
    implements IInlineEditsView {
  static bool supportsInlineDiffRendering(DetailedLineRangeMapping mapping) =>
      allowsTrueInlineDiffRendering(mapping);

  OriginalEditorInlineDiffView(
    this._originalEditor,
    this._state,
    this._modifiedTextModel, {
    dynamic editorObs,
    dynamic tokenizationTick,
    // Host hooks (browser wiring).
    Object? Function(dynamic target)? mouseTargetPredicate,
    void Function(dynamic e)? onMouseUpHook,
  }) : super() {
    _tokenizationTick = tokenizationTick ?? constObservable<num>(0);
    _onDidClick = register(Emitter<InlineEditClickEvent>());
    onDidClick = _onDidClick.event;

    final dynamic editorObsValue = editorObs ??
        observableCodeEditor(_originalEditor as ICodeEditorForObservableCodeEditor);

    if (mouseTargetPredicate != null) {
      isHovered = (editorObsValue.isTargetHovered(
              mouseTargetPredicate, _dummyStore()) as IObservable<bool>);
    } else {
      isHovered = constObservable(false);
    }

    decorations = derived<Map<String, List<Map<String, Object?>>>?, void>(
        (IReader reader) {
      final IOriginalEditorInlineDiffViewState? state = _state.read(reader);
      if (state == null) {
        return null;
      }

      final dynamic modified = state.modifiedText;
      final bool showInline = state.mode == 'insertionInline';
      final bool hasOneInnerChange =
          state.diff.length == 1 && (state.diff[0].innerChanges?.length ?? 0) == 1;
      const bool showEmptyDecorations = true;

      final List<Map<String, Object?>> originalDecorations = <Map<String, Object?>>[];
      final List<Map<String, Object?>> modifiedDecorations = <Map<String, Object?>>[];

      final Map<String, Object?> diffLineAddDecorationBackground = _decoration(
          'inlineCompletions-line-insert', 'line-insert',
          isWholeLine: true, marginClassName: 'gutter-insert');
      final Map<String, Object?> diffLineDeleteDecorationBackground = _decoration(
          'inlineCompletions-line-delete', 'line-delete',
          isWholeLine: true, marginClassName: 'gutter-delete');
      final Map<String, Object?> diffWholeLineDeleteDecoration = _decoration(
          'inlineCompletions-char-delete', 'char-delete', zIndex: 1);
      final Map<String, Object?> diffWholeLineAddDecoration =
          _decoration('inlineCompletions-char-insert', 'char-insert', isWholeLine: true);
      final Map<String, Object?> diffAddDecoration =
          _decoration('inlineCompletions-char-insert', 'char-insert');
      final Map<String, Object?> diffAddDecorationEmpty = _decoration(
          'inlineCompletions-char-insert diff-range-empty', 'char-insert diff-range-empty');
      final Map<String, Object?> nesOriginalBackground = _decoration(
          'inlineCompletions-original-lines', 'inlineCompletions-original-lines');

      final bool showFullLineDecorations = state.mode != 'sideBySide' &&
          state.mode != 'deletion' &&
          state.mode != 'insertionInline' &&
          state.mode != 'lineReplacement';
      final bool hideEmptyInnerDecorations = state.mode == 'lineReplacement';

      for (final DetailedLineRangeMapping m in state.diff) {
        if (showFullLineDecorations) {
          if (!m.original.isEmpty) {
            originalDecorations.add(<String, Object?>{
              'range': m.original.toInclusiveRange(),
              'options': diffLineDeleteDecorationBackground,
            });
          }
          if (!m.modified.isEmpty) {
            modifiedDecorations.add(<String, Object?>{
              'range': m.modified.toInclusiveRange(),
              'options': diffLineAddDecorationBackground,
            });
          }
        }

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
          final bool useInlineDiff = showInline && allowsTrueInlineDiffRendering(m);
          for (final RangeMapping i in m.innerChanges ?? <RangeMapping>[]) {
            if (m.original.contains(i.originalRange.startLineNumber) &&
                !(hideEmptyInnerDecorations && i.originalRange.isEmpty())) {
              final String? replacedText = (() {
                final dynamic model = (_originalEditor as dynamic)?.getModel();
                if (model == null) return null;
                return model.getValueInRange(i.originalRange, 1 /* LF */) as String?;
              })();
              originalDecorations.add(<String, Object?>{
                'range': i.originalRange,
                'options': <String, Object?>{
                  'description': 'char-delete',
                  'shouldFillLineOnLineBreak': false,
                  'className': classNames(<Object?>[
                    'inlineCompletions-char-delete',
                    if (i.originalRange.isSingleLine() &&
                        state.mode == 'insertionInline')
                      'single-line-inline',
                    if (i.originalRange.isEmpty()) 'empty',
                    if (((i.originalRange.isEmpty() && hasOneInnerChange) ||
                            (state.mode == 'deletion' && replacedText == '\n')) &&
                        showEmptyDecorations &&
                        !useInlineDiff)
                      'diff-range-empty',
                  ]),
                  'inlineClassName': useInlineDiff
                      ? classNames(<Object?>['strike-through', 'inlineCompletions'])
                      : null,
                  'zIndex': 1,
                },
              });
            }
            if (m.modified.contains(i.modifiedRange.startLineNumber)) {
              modifiedDecorations.add(<String, Object?>{
                'range': i.modifiedRange,
                'options': (i.modifiedRange.isEmpty() &&
                        showEmptyDecorations &&
                        !useInlineDiff &&
                        hasOneInnerChange)
                    ? diffAddDecorationEmpty
                    : diffAddDecoration,
              });
            }
            if (useInlineDiff) {
              final String insertedText =
                  modified.getValueOfRange(i.modifiedRange) as String;
              // when the injected text becomes long, split into segments.
              final List<Map<String, Object?>> textSegments =
                  insertedText.length > 3
                      ? <Map<String, Object?>>[
                          <String, Object?>{
                            'text': insertedText.substring(0, 1),
                            'extraClasses': <String>['start'],
                            'offsetRange': OffsetRange(
                                i.modifiedRange.startColumn - 1,
                                i.modifiedRange.startColumn),
                          },
                          <String, Object?>{
                            'text': insertedText.substring(1, insertedText.length - 1),
                            'extraClasses': <String>[],
                            'offsetRange': OffsetRange(i.modifiedRange.startColumn,
                                i.modifiedRange.endColumn - 2),
                          },
                          <String, Object?>{
                            'text': insertedText.substring(insertedText.length - 1),
                            'extraClasses': <String>['end'],
                            'offsetRange': OffsetRange(i.modifiedRange.endColumn - 2,
                                i.modifiedRange.endColumn - 1),
                          },
                        ]
                      : <Map<String, Object?>>[
                          <String, Object?>{
                            'text': insertedText,
                            'extraClasses': <String>['start', 'end'],
                            'offsetRange': OffsetRange(
                                i.modifiedRange.startColumn - 1,
                                i.modifiedRange.endColumn),
                          },
                        ];

              _tokenizationTick.read(reader); // reconsider when tokenization is finished
              final dynamic lineTokens = (_modifiedTextModel as dynamic)
                  .tokenization
                  .getLineTokens(i.modifiedRange.startLineNumber);

              for (final Map<String, Object?> seg in textSegments) {
                originalDecorations.add(<String, Object?>{
                  'range': Range.fromPositions(i.originalRange.getEndPosition()),
                  'options': <String, Object?>{
                    'description': 'inserted-text',
                    'before': <String, Object?>{
                      'tokens': lineTokens
                          .getTokensInRange(seg['offsetRange'] as OffsetRange),
                      'content': seg['text'],
                      'inlineClassName': classNames(<Object?>[
                        'inlineCompletions-char-insert',
                        if (i.modifiedRange.isSingleLine() &&
                            state.mode == 'insertionInline')
                          'single-line-inline',
                        ...(seg['extraClasses'] as List<String>),
                      ]),
                      'cursorStops': 0,
                      'attachedData': InlineEditAttachedData(this),
                    },
                    'zIndex': 2,
                    'showIfCollapsed': true,
                  },
                });
              }
            }
          }
        }
      }

      if (state.editorType == 'diffEditor') {
        for (final DetailedLineRangeMapping m in state.diff) {
          if (!m.original.isEmpty) {
            originalDecorations.add(<String, Object?>{
              'range': m.original.toExclusiveRange(),
              'options': nesOriginalBackground,
            });
          }
        }
      }

      return <String, List<Map<String, Object?>>>{
        'originalDecorations': originalDecorations,
        'modifiedDecorations': modifiedDecorations,
      };
    });

    register((editorObsValue.setDecorations(decorations.map(
            (Map<String, List<Map<String, Object?>>>? d, IReader _) =>
                d?['originalDecorations'] ?? <Object?>[])) as dynamic));

    final IObservable<dynamic> modifiedCodeEditor =
        _state.map((IOriginalEditorInlineDiffViewState? s, IReader _) => s?.modifiedCodeEditor);
    register(autorunWithStore((dynamic reader, dynamic store) {
      final dynamic e = modifiedCodeEditor.read(reader);
      if (e != null) {
        store.add((observableCodeEditor(e as ICodeEditorForObservableCodeEditor).setDecorations(decorations.map(
            (Map<String, List<Map<String, Object?>>>? d, IReader _) =>
                d?['modifiedDecorations'] ?? <Object?>[])) as dynamic));
      }
    }));

    if (onMouseUpHook != null) {
      register(((_originalEditor as dynamic).onMouseUp((dynamic e) {
        onMouseUpHook(e);
      })) as dynamic);
    }
  }

  final dynamic _originalEditor;
  final IObservable<IOriginalEditorInlineDiffViewState?> _state;
  final dynamic _modifiedTextModel;

  late final IObservable<num> _tokenizationTick;
  late final Emitter<InlineEditClickEvent> _onDidClick;
  late final Event<InlineEditClickEvent> onDidClick;
  late final IObservable<bool> isHovered;
  late final IObservable<Map<String, List<Map<String, Object?>>>?> decorations;

  dynamic _dummyStoreValue;
  dynamic _dummyStore() => _dummyStoreValue ??= _DummyStore();

  @override
  IObservable<num>? get minEditorScrollHeight => null;
}

/// 1:1: `class InlineEditAttachedData`.
class InlineEditAttachedData {
  InlineEditAttachedData(this.owner);
  final OriginalEditorInlineDiffView owner;
}

class _DummyStore {
  void add(Object? o) {}
}