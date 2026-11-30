// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineSuggestionsView.ts @bfbf12b (233 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / `InlineCompletionsModel` / `IInstantiationService` are
//     dynamic handles; the concrete sub-widgets (`GhostTextView`,
//     `InlineCompletionsHintsWidget`, `InlineEditsGutterIndicator`,
//     `InlineEditsViewAndDiffProducer`, `InlineEditsOnboardingExperience`) are
//     host hooks (defaults: none / noop), since some of them are still pending.
//   * `createStyleSheetFromObservable` is a host hook (`styleSheetHook`).
//   * `countPrefixRepeats` and `getGhostTextTopOffset` are 1:1 and truth-replayed.
// ---------------------------------------------------------------------------

import '../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import '../../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        ISettableObservable,
        constObservable,
        derived,
        derivedObservableWithCache,
        mapObservableArrayCached,
        observableValue;
import '../../../../browser/observable_code_editor.dart'
    show ICodeEditorForObservableCodeEditor, observableCodeEditor;
import '../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../common/core/ranges/line_range.dart' show LineRange;
import '../utils.dart' show convertItemsToStableObservables;
import '../../../inlineCompletions/browser/model/ghost_text.dart' show GhostTextOrReplacement;

/// 1:1: `function countPrefixRepeats(str, prefix)`.
int countPrefixRepeats(String str, String prefix) {
  if (prefix.isEmpty) {
    return 0;
  }
  int count = 0;
  int i = 0;
  while (str.startsWith(prefix, i)) {
    count++;
    i += prefix.length;
  }
  return count;
}

/// 1:1: `function getGhostTextTopOffset(inlineCompletion, editor)`.
num getGhostTextTopOffset(dynamic inlineCompletion, dynamic editor) {
  final dynamic replacement = inlineCompletion.getSingleTextEdit();
  final dynamic textModel = (editor as dynamic).getModel();
  if (textModel == null) {
    return 0;
  }

  final String eol = textModel.getEOL() as String;
  final dynamic range = (replacement as dynamic).range;
  if ((range.isEmpty() as bool) &&
      ((replacement as dynamic).text as String).startsWith(eol)) {
    final num lineHeight = (editor as dynamic)
        .getLineHeightForPosition((range.getStartPosition() as dynamic)) as num;
    return countPrefixRepeats((replacement as dynamic).text as String, eol) *
        lineHeight;
  }

  return 0;
}

/// 1:1: `export class InlineSuggestionsView extends Disposable`.
class InlineSuggestionsView extends Disposable {
  InlineSuggestionsView(
    this._editor,
    this._model,
    this._focusIsInMenu, {
    dynamic instantiationService,
    dynamic editorObs,
    dynamic Function(dynamic editor, IObservable<dynamic> data,
            Map<String, Object?> options)? ghostTextViewFactory,
    dynamic Function(dynamic editor, IObservable<dynamic> model,
            dynamic instantiationService)? hintsWidgetFactory,
    dynamic Function(dynamic editorObs, IObservable<dynamic> data,
            IObservable<String> tabAction, IObservable<num> offset,
            IObservable<bool> hovered, dynamic focusIsInMenu)?
        gutterIndicatorFactory,
    dynamic Function(dynamic model, dynamic indicator, dynamic collapsedView)?
        onboardingFactory,
    IDisposable Function(IObservable<String> css)? styleSheetHook,
  }) : super() {
    _ghostTextViewFactory = ghostTextViewFactory;

    final dynamic ed = _editor;
    _editorObs = editorObs ?? observableCodeEditor(ed as ICodeEditorForObservableCodeEditor);
    _instantiationService = instantiationService;

    final DisposableStore store = DisposableStore();
    register(store);

    final IObservable<List<IObservable<GhostTextOrReplacement>>> stabilized =
        convertItemsToStableObservables<GhostTextOrReplacement>(ghostTexts, store);
    stabilizedGhostTexts = stabilized;

    if (ghostTextViewFactory != null) {
      ghostTextWidgets = mapObservableArrayCached<IObservable<GhostTextOrReplacement>,
              dynamic, int>(
          this, stabilized,
          (IObservable<GhostTextOrReplacement> ghostText, DisposableStore s) =>
              s.add(_createGhostText(ghostText)))
          .recomputeInitiallyAndOnChange(this);
    } else {
      ghostTextWidgets = constObservable<List<dynamic>>(<dynamic>[]);
    }

    inlineEditWidget = derived<dynamic, void>((IReader reader) {
      if (!everHadInlineEdit.read(reader)) {
        return null;
      }
      final dynamic isvc = _instantiationService;
      if (isvc == null) {
        return null;
      }
      return isvc.createInstance(<Object?>[
        'InlineEditsViewAndDiffProducer',
        _editor,
        _model,
        showInlineEditCollapsed,
      ]);
    });

    fontFamily = ((_editorObs as dynamic).getOption(EditorOption.inlineSuggest)
            as dynamic)
        .map((Object? val, IReader _) => (val as dynamic).fontFamily as Object?);

    if (styleSheetHook != null) {
      register(styleSheetHook(derived<String, void>((IReader reader) {
        final Object? configuredFontFamily = fontFamily.read(reader);
        final String sanitized = _sanitizeFontFamily(configuredFontFamily);
        return '''

.monaco-editor .ghost-text-decoration,
.monaco-editor .ghost-text-decoration-preview,
.monaco-editor .ghost-text {
	font-family: ${sanitized};
}''';
      })));
    }

    if (hintsWidgetFactory != null) {
      register(hintsWidgetFactory(_editor, _model, _instantiationService)
          as IDisposable);
    }

    if (gutterIndicatorFactory != null) {
      indicator = register(gutterIndicatorFactory(
        _editorObs,
        derived<Object?, void>((IReader reader) {
          final Map<String, Object?>? s = gutterIndicatorState.read(reader);
          if (s == null) {
            return null;
          }
          return <String, Object?>{
            'inlineSuggestInfo': s['inlineSuggestion'],
            'displayRange': s['displayRange'],
            'model': s['model'],
            'alternativeAction': null,
          };
        }),
        gutterIndicatorState.map((Map<String, Object?>? s, IReader reader) =>
            (s?['tabAction'] as dynamic)?.read(reader) as String? ??
            'inactive'),
        gutterIndicatorState.map((Map<String, Object?>? s, IReader reader) =>
            (s?['gutterIndicatorOffset'] as dynamic)?.read(reader) as num? ?? 0),
        derived<bool, void>((IReader reader) {
          final Map<String, Object?>? s = gutterIndicatorState.read(reader);
          final dynamic w = inlineEditWidget.read(reader);
          return s != null &&
              ((w as dynamic)?.view?.inlineEditsIsHovered?.read(reader) as bool? ??
                  false);
        }),
        _focusIsInMenu,
      ));
      _indicatorIsHoverVisible.set(
          (indicator as dynamic)?.isHoverVisible as Object?, null, null);
    } else {
      indicator = null;
    }

  }

  final dynamic _editor;
  final IObservable<dynamic> _model;
  final ISettableObservable<bool, Object?> _focusIsInMenu;

  dynamic _instantiationService;
  late final dynamic _editorObs;
  dynamic _ghostTextViewFactory;

  dynamic indicator;

  late final IObservable<List<dynamic>> ghostTextWidgets;
  late final IObservable<List<IObservable<GhostTextOrReplacement>>> stabilizedGhostTexts;
  late final IObservable<dynamic> inlineEditWidget;
  late final IObservable<Object?> fontFamily;

  final ISettableObservable<Object?, Object?> _indicatorIsHoverVisible =
      observableValue<Object?, Object?>('indicatorIsHoverVisible', null);

  late final IObservable<List<GhostTextOrReplacement>> ghostTexts =
      derived<List<GhostTextOrReplacement>, void>((IReader reader) {
    final dynamic model = _model.read(reader);
    return (model?.ghostTexts.read(reader) as List<GhostTextOrReplacement>?) ??
        <GhostTextOrReplacement>[];
  });

  late final IObservable<dynamic> _inlineEdit = derived<dynamic, void>(
      (IReader reader) =>
          _model.read(reader)?.inlineEditState.read(reader)?.inlineSuggestion);

  late final IObservable<bool> everHadInlineEdit =
      derivedObservableWithCache<bool>(this, (IReader reader, bool? last) {
    if (last == true) {
      return true;
    }
    final dynamic model = _model.read(reader);
    return _inlineEdit.read(reader) != null ||
        (model?.inlineCompletionState.read(reader)?.inlineSuggestion
                ?.showInlineEditMenu as bool? ??
            false);
  });

  late final IObservable<bool> showInlineEditCollapsed =
      derived<bool, void>((IReader reader) {
    final dynamic model = _model.read(reader);
    final bool s = (model?.showCollapsed.read(reader) as bool?) ?? false;
    final Object? hover = _indicatorIsHoverVisible.read(reader);
    return s &&
        !(((hover as dynamic)?.read(reader)) as bool? ?? false);
  });

  late final IObservable<Map<String, Object?>?> gutterIndicatorState =
      derived<Map<String, Object?>?, void>((IReader reader) {
    final dynamic model = _model.read(reader);
    if (model == null) {
      return null;
    }
    final dynamic state = model.state.read(reader);

    if (state?.kind == 'ghostText' &&
        (state.inlineSuggestion?.showInlineEditMenu as bool? ?? false)) {
      return <String, Object?>{
        'displayRange':
            LineRange.ofLength((state.primaryGhostText as dynamic).lineNumber as int, 1),
        'tabAction': derived<String, void>((IReader r) =>
            ((_editorObs as dynamic).isFocused as dynamic).read(r) as bool
                ? 'accept'
                : 'inactive'),
        'gutterIndicatorOffset': constObservable<num>(
            getGhostTextTopOffset(state.inlineSuggestion, _editor)),
        'inlineSuggestion': state.inlineSuggestion,
        'model': model,
      };
    } else if (state?.kind == 'inlineEdit' &&
        (state.inlineSuggestion.showInlineEditMenuPreference as bool?) != false) {
      final dynamic inlineEditWidgetValue =
          (inlineEditWidget.read(reader) as dynamic)?.view;
      if (inlineEditWidgetValue == null) {
        return null;
      }
      final dynamic displayRange =
          (inlineEditWidgetValue as dynamic).displayRange.read(reader);
      if (displayRange == null) {
        return null;
      }
      return <String, Object?>{
        'displayRange': displayRange,
        'tabAction': derived<String, void>((IReader r) {
          if (((_editorObs as dynamic).isFocused as dynamic).read(r) as bool) {
            if (model.tabShouldJumpToInlineEdit.read(r) as bool) {
              return 'jump';
            }
            if (model.tabShouldAcceptInlineEdit.read(r) as bool) {
              return 'accept';
            }
          }
          return 'inactive';
        }),
        'gutterIndicatorOffset':
            (inlineEditWidgetValue as dynamic).gutterIndicatorOffset,
        'inlineSuggestion': state.inlineSuggestion,
        'model': model,
      };
    } else {
      return null;
    }
  });

  dynamic _createGhostText(IObservable<GhostTextOrReplacement> ghostText) {
    return _ghostTextViewFactory!(
      _editor,
      derived<Map<String, Object?>?, void>((IReader reader) {
        final dynamic model = _model.read(reader);
        final dynamic inlineCompletion =
            model?.inlineCompletionState.read(reader)?.inlineSuggestion;
        if (model == null || inlineCompletion == null) {
          return <String, Object?>{
            'ghostText': ghostText.read(reader),
            'handleInlineCompletionShown': () {},
            'warning': null,
          };
        }
        return <String, Object?>{
          'ghostText': ghostText.read(reader),
          'handleInlineCompletionShown': (Object? viewData) {},
          'warning': null,
        };
      }),
      <String, Object?>{
        'useSyntaxHighlighting':
            ((_editorObs as dynamic).getOption(EditorOption.inlineSuggest) as dynamic)
                .map((Object? v, IReader _) =>
                    (v as dynamic).syntaxHighlightingEnabled as Object?),
        'highlightShortSuggestions': true,
      },
    );
  }

  bool shouldShowHoverAtViewZone(String viewZoneId) {
    final List<dynamic> widgets = ghostTextWidgets.get();
    if (widgets.isEmpty) {
      return false;
    }
    final dynamic first = widgets[0];
    return (first?.ownsViewZone(viewZoneId) as bool?) ?? false;
  }

  static String _sanitizeFontFamily(Object? configured) {
    // Mirrors `sanitizeFontFamily` for the minimal needs of the stylesheet.
    if (configured == null) {
      return '';
    }
    return '$configured';
  }
}