// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/quick_access/browser/
// editorNavigationQuickAccess.ts @bfbf12b (246 lines). Translated 1:1.
//
// Adaptations: erased interfaces are local structural carriers / `Object`
// read via `as dynamic`; DOM event and picker surfaces are opaque carriers.
// ---------------------------------------------------------------------------

import '../../../../base/browser/ui/aria/aria.dart' show status;
import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/event.dart' show Event;
import '../../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable, MutableDisposable, toDisposable;
import '../../../../nls.dart' show localize;
import '../../../../platform/editor/common/editor.dart'
    show TextEditorSelectionSource;
import '../../../../platform/quickinput/common/quick_input.dart'
    show IKeyMods;
import '../../../../platform/theme/common/theme_service.dart'
    show themeColorFromId;
import '../../../browser/editor_browser.dart'
    show getCodeEditor, isDiffEditor;
import '../../../common/core/editor_color_registry.dart'
    show overviewRulerRangeHighlight;
import '../../../common/core/range.dart' show IRange;
import '../../../common/editor_common.dart' show ScrollType;
import '../../../common/model.dart' show OverviewRulerLane;

/// 1:1: `interface IEditorLineDecoration`
class IEditorLineDecoration {
  IEditorLineDecoration({
    required this.rangeHighlightId,
    required this.overviewRulerDecorationId,
  });

  final String rangeHighlightId;
  final String overviewRulerDecorationId;
}

/// 1:1: `interface IEditorNavigationQuickAccessOptions`
class IEditorNavigationQuickAccessOptions {
  IEditorNavigationQuickAccessOptions({this.canAcceptInBackground});

  final bool? canAcceptInBackground;
}

/// 1:1: `interface IQuickAccessTextEditorContext`
class IQuickAccessTextEditorContext {
  IQuickAccessTextEditorContext({required this.editor});

  final Object editor;
  void Function()? restoreViewState;
}

/// 1:1: `interface IQuickAccessProviderRunOptions` (erased carrier).
class IQuickAccessProviderRunOptions {
  IQuickAccessProviderRunOptions([this.options]);
  final Object? options;
}

/// Options for [gotoLocation].
class GotoLocationOptions {
  GotoLocationOptions({
    required this.range,
    required this.keyMods,
    this.forceSideBySide,
    this.preserveFocus,
  });

  final IRange range;
  final IKeyMods keyMods;
  final bool? forceSideBySide;
  final bool? preserveFocus;
}

/// 1:1: `export abstract class AbstractEditorNavigationQuickAccessProvider`
abstract class AbstractEditorNavigationQuickAccessProvider {
  AbstractEditorNavigationQuickAccessProvider([this.options]);

  final IEditorNavigationQuickAccessOptions? options;

  Event<void> get onDidActiveTextEditorControlChange;
  Object? get activeTextEditorControl;

  bool canProvideWithTextEditor(Object editor) => true;

  IDisposable provideWithTextEditor(IQuickAccessTextEditorContext context,
      Object picker, CancellationToken token, [Object? runOptions]);

  IDisposable provideWithoutTextEditor(Object picker, CancellationToken token);

  /// 1:1: `provide`
  IDisposable provide(Object picker, CancellationToken token,
      [Object? runOptions]) {
    final DisposableStore disposables = DisposableStore();

    // Apply options if any
    (picker as dynamic).canAcceptInBackground =
        options?.canAcceptInBackground ?? false;

    // Disable filtering & sorting, we control the results
    (picker as dynamic).matchOnLabel = false;
    (picker as dynamic).matchOnDescription = false;
    (picker as dynamic).matchOnDetail = false;
    (picker as dynamic).sortByLabel = false;

    // Provide based on current active editor
    final MutableDisposable<IDisposable> pickerDisposable =
        disposables.add(MutableDisposable<IDisposable>());
    pickerDisposable.value = doProvide(picker, token, runOptions);

    // Re-create whenever the active editor changes
    disposables.add(onDidActiveTextEditorControlChange((void e) {
      // Clear old
      pickerDisposable.value = null;

      // Add new
      pickerDisposable.value = doProvide(picker, token, null);
    }));

    return disposables;
  }

  IDisposable doProvide(
      Object picker, CancellationToken token, [Object? runOptions]) {
    final DisposableStore disposables = DisposableStore();

    // With text control
    final Object? editor = activeTextEditorControl;
    if (editor != null && canProvideWithTextEditor(editor)) {
      final IQuickAccessTextEditorContext context =
          IQuickAccessTextEditorContext(editor: editor);

      // Restore any view state if this picker was closed without actually
      // going to a line.
      final Object? codeEditor = getCodeEditor(editor);
      if (codeEditor != null) {
        // Remember view state and update it when the cursor position changes
        Object? lastKnownEditorViewState = (editor as dynamic).saveViewState();
        disposables.add((codeEditor as dynamic)
            .onDidChangeCursorPosition((Object e) {
          lastKnownEditorViewState = (editor as dynamic).saveViewState();
        }));

        context.restoreViewState = () {
          if (lastKnownEditorViewState != null &&
              identical(editor, activeTextEditorControl)) {
            (editor as dynamic).restoreViewState(lastKnownEditorViewState);
          }
        };

        disposables.add(token.onCancellationRequested((void e) {
          context.restoreViewState?.call();
        }));
      }

      // Clean up decorations on dispose
      disposables.add(toDisposable(() => clearDecorations(editor)));

      // Ask subclass for entries
      disposables.add(
          provideWithTextEditor(context, picker, token, runOptions));
    }
    // Without text control
    else {
      disposables.add(provideWithoutTextEditor(picker, token));
    }

    return disposables;
  }

  /// 1:1: `gotoLocation`
  void gotoLocation(IQuickAccessTextEditorContext context,
      GotoLocationOptions options) {
    final Object editor = context.editor;
    (editor as dynamic).setSelection(options.range, TextEditorSelectionSource.JUMP);
    (editor as dynamic).revealRangeInCenter(options.range, ScrollType.Smooth);
    if (options.preserveFocus != true) {
      (editor as dynamic).focus();
    }

    final Object? model = getModel(editor);
    if (model != null) {
      final String lineContent =
          (model as dynamic).getLineContent(options.range.startLineNumber) as String;
      status(localize('gotoLocation.status', 'Line {0}, column {1}: {2}',
          <Object?>[
            options.range.startLineNumber,
            options.range.startColumn,
            lineContent,
          ]));
    }
  }

  /// 1:1: `getModel`
  Object? getModel(Object editor) {
    return isDiffEditor(editor)
        ? (editor as dynamic).getModel()?.modified as Object?
        : (editor as dynamic).getModel() as Object?;
  }

  IEditorLineDecoration? rangeHighlightDecorationId;

  /// 1:1: `addDecorations`
  void addDecorations(Object editor, IRange range) {
    (editor as dynamic).changeDecorations((Object changeAccessor) {
      // Reset old decorations if any
      final List<String> deleteDecorations = <String>[];
      if (rangeHighlightDecorationId != null) {
        deleteDecorations.add(rangeHighlightDecorationId!.overviewRulerDecorationId);
        deleteDecorations.add(rangeHighlightDecorationId!.rangeHighlightId);

        rangeHighlightDecorationId = null;
      }

      // Add new decorations for the range
      final List<Object?> newDecorations = <Object?>[
        // highlight the entire line on the range
        <String, Object?>{
          'range': range,
          'options': <String, Object?>{
            'description': 'quick-access-range-highlight',
            'className': 'rangeHighlight',
            'isWholeLine': true,
          },
        },
        // also add overview ruler highlight
        <String, Object?>{
          'range': range,
          'options': <String, Object?>{
            'description': 'quick-access-range-highlight-overview',
            'overviewRuler': <String, Object?>{
              'color': themeColorFromId(overviewRulerRangeHighlight),
              'position': OverviewRulerLane.Full,
            },
          },
        },
      ];

      final List<String> ids =
          ((changeAccessor as dynamic).deltaDecorations(deleteDecorations,
                  newDecorations) as List)
              .cast<String>();
      rangeHighlightDecorationId = IEditorLineDecoration(
        rangeHighlightId: ids[0],
        overviewRulerDecorationId: ids[1],
      );
    });
  }

  /// 1:1: `clearDecorations`
  void clearDecorations(Object editor) {
    final IEditorLineDecoration? decorationId = rangeHighlightDecorationId;
    if (decorationId != null) {
      (editor as dynamic).changeDecorations((Object changeAccessor) {
        (changeAccessor as dynamic).deltaDecorations(<String>[
          decorationId.overviewRulerDecorationId,
          decorationId.rangeHighlightId,
        ], <Object?>[]);
      });

      rangeHighlightDecorationId = null;
    }
  }
}
