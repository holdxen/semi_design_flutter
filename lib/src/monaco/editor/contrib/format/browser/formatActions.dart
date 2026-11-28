// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/format/browser/formatActions.ts
// (305 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased editor/service interfaces are called through `dynamic`;
// TS module-load registration becomes [registerFormatActions], whose registrar
// callbacks are injectable so the registrations can be replayed headlessly.
// ---------------------------------------------------------------------------

import '../../../../base/common/cancellation.dart'
    show CancellationToken, CancellationTokenSource;
import '../../../../base/common/errors.dart' show onUnexpectedError;
import '../../../../base/common/lifecycle.dart'
    show DisposableStore, toDisposable;
import '../../../common/config/editorOptions.dart' show EditorOption;
import '../../../common/core/characterClassifier.dart' show CharacterSet;
import '../../../common/core/range.dart' show Range;
import '../../../../platform/accessibilitySignal/browser/accessibilitySignalService.dart'
    show AccessibilitySignal;
import '../../../../platform/commands/common/commands.dart'
    show CommandsRegistry, ICommandService;
import '../../../../platform/instantiation/common/instantiation.dart'
    show IInstantiationService, ServicesAccessor;
import '../../../../platform/progress/common/progress.dart'
    show IEditorProgressService, Progress;
import '../../../browser/editorExtensions.dart'
    show
        EditorAction,
        EditorContributionInstantiation,
        registerInstantiatedEditorAction,
        registerEditorContribution;
import '../../../browser/services/codeEditorService.dart'
    show ICodeEditorService;
import './format.dart'
    show
        FormattingMode,
        formatDocumentRangesWithSelectedProvider,
        formatDocumentWithSelectedProvider,
        getOnTypeFormattingEdits;
import './formattingEdit.dart' show FormattingEdit;

/// 1:1: `class FormatOnType implements IEditorContribution`.
class FormatOnType {
  /// 1:1: `static readonly ID`.
  static const String ID = 'editor.contrib.autoFormat';

  FormatOnType(dynamic editor, dynamic languageFeaturesService,
      dynamic workerService, dynamic accessibilitySignalService) {
    _editor = editor;
    _languageFeaturesService = languageFeaturesService;
    _workerService = workerService;
    _accessibilitySignalService = accessibilitySignalService;
    _disposables.add(languageFeaturesService
        .onTypeFormattingEditProvider.onDidChange(_update));
    _disposables.add(editor.onDidChangeModel(() => _update()));
    _disposables.add(editor.onDidChangeModelLanguage(() => _update()));
    _disposables.add(editor.onDidChangeConfiguration((dynamic e) {
      if (e.hasChanged(EditorOption.formatOnType)) {
        _update();
      }
    }));
    _update();
  }

  late final dynamic _editor;
  late final dynamic _languageFeaturesService;
  late final dynamic _workerService;
  late final dynamic _accessibilitySignalService;
  final DisposableStore _disposables = DisposableStore();
  final DisposableStore _sessionDisposables = DisposableStore();

  void dispose() {
    _disposables.dispose();
    _sessionDisposables.dispose();
  }

  /// 1:1: `_update()`.
  void _update() {
    // Clean up.
    _sessionDisposables.clear();

    // We are disabled.
    if (!(_editor.getOption(EditorOption.formatOnType) as bool)) {
      return;
    }

    // No model.
    if (!(_editor.hasModel() as bool)) {
      return;
    }

    final dynamic model = _editor.getModel();

    // No support.
    final List<dynamic> ordered = (_languageFeaturesService
        .onTypeFormattingEditProvider.ordered(model) as List<dynamic>);
    if (ordered.isEmpty || ordered[0].autoFormatTriggerCharacters == null) {
      return;
    }

    // Register typing listeners that will trigger the format.
    final CharacterSet triggerChars = CharacterSet();
    for (final String ch in (ordered[0].autoFormatTriggerCharacters as List<dynamic>).cast<String>()) {
      triggerChars.add(ch.codeUnitAt(0));
    }
    _sessionDisposables.add(_editor.onDidType((String text) {
      final int lastCharCode = text.codeUnitAt(text.length - 1);
      if (triggerChars.has(lastCharCode)) {
        _trigger(String.fromCharCode(lastCharCode));
      }
    }));
  }

  /// 1:1: `_trigger(ch)`.
  void _trigger(String ch) {
    if (!(_editor.hasModel() as bool)) {
      return;
    }
    if ((_editor.getSelections() as List<dynamic>).length > 1 ||
        !(_editor.getSelection().isEmpty() as bool)) {
      return;
    }

    final dynamic model = _editor.getModel();
    final dynamic position = _editor.getPosition();
    final DisposableStore disposables =
        _sessionDisposables.add(DisposableStore());
    final CancellationTokenSource cts = CancellationTokenSource();
    disposables.add(toDisposable(() => cts.dispose(true)));

    // Install a listener that checks if edits happen before the position on
    // which we format right now. If so, we won't apply the format edits.
    late final Object unbind;
    unbind = disposables.add(_editor.onDidChangeModelContent((dynamic e) {
      if (e.isFlush as bool) {
        // A model.setValue() was called: cancel only once.
        cts.cancel();
        (unbind as dynamic).dispose();
        return;
      }
      for (final dynamic change in (e.changes as List<dynamic>)) {
        if ((change.range.endLineNumber as int) <=
            (position.lineNumber as int)) {
          cts.cancel();
          (unbind as dynamic).dispose();
          return;
        }
      }
    }));

    getOnTypeFormattingEdits(
      _workerService,
      _languageFeaturesService,
      model,
      position as dynamic,
      ch,
      model.getFormattingOptions(),
      cts.token,
    ).then((Object? edits) {
      if (cts.token.isCancellationRequested) {
        return;
      }
      if (edits is List && edits.isNotEmpty) {
        _accessibilitySignalService.playSignal(
            AccessibilitySignal.format, <String, Object?>{'userGesture': false});
        FormattingEdit.execute(_editor, edits, true);
      }
    }).whenComplete(() {
      _sessionDisposables.delete(disposables);
    });
  }
}

/// 1:1: `class FormatOnPaste implements IEditorContribution`.
class FormatOnPaste {
  /// 1:1: `static readonly ID`.
  static const String ID = 'editor.contrib.formatOnPaste';

  FormatOnPaste(dynamic editor, dynamic languageFeaturesService,
      dynamic instantiationService) {
    _editor = editor;
    _languageFeaturesService = languageFeaturesService;
    _instantiationService = instantiationService;
    _callOnDispose.add(editor.onDidChangeConfiguration(() => _update()));
    _callOnDispose.add(editor.onDidChangeModel(() => _update()));
    _callOnDispose.add(editor.onDidChangeModelLanguage(() => _update()));
    _callOnDispose.add(languageFeaturesService
        .documentRangeFormattingEditProvider.onDidChange(_update));
  }

  late final dynamic _editor;
  late final dynamic _languageFeaturesService;
  late final dynamic _instantiationService;
  final DisposableStore _callOnDispose = DisposableStore();
  final DisposableStore _callOnModel = DisposableStore();

  void dispose() {
    _callOnDispose.dispose();
    _callOnModel.dispose();
  }

  /// 1:1: `_update()`.
  void _update() {
    // Clean up.
    _callOnModel.clear();

    // We are disabled.
    if (!(_editor.getOption(EditorOption.formatOnPaste) as bool)) {
      return;
    }

    // No model.
    if (!(_editor.hasModel() as bool)) {
      return;
    }

    // No formatter.
    if (!(_languageFeaturesService.documentRangeFormattingEditProvider
        .has(_editor.getModel()) as bool)) {
      return;
    }

    _callOnModel.add(_editor.onDidPaste((dynamic e) => _trigger(e.range as Range)));
  }

  /// 1:1: `_trigger(range)`.
  void _trigger(Range range) {
    if (!(_editor.hasModel() as bool)) {
      return;
    }
    if ((_editor.getSelections() as List<dynamic>).length > 1) {
      return;
    }
    _instantiationService
        .invokeFunction(
          formatDocumentRangesWithSelectedProvider,
          _editor,
          range,
          FormattingMode.Silent,
          Progress.None,
          CancellationToken.none,
          false,
        )
        .catchError(onUnexpectedError);
  }
}

/// 1:1: `class FormatDocumentAction extends EditorAction`.
class FormatDocumentAction {
  /// 1:1: `async run(accessor, editor)`.
  Future<void> run(ServicesAccessor accessor, dynamic editor) async {
    if (editor.hasModel() as bool) {
      final dynamic instaService = accessor.get(IInstantiationService);
      final dynamic progressService = accessor.get(IEditorProgressService);
      await progressService.showWhile(
        instaService.invokeFunction(
          formatDocumentWithSelectedProvider,
          editor,
          FormattingMode.Explicit,
          Progress.None,
          CancellationToken.none,
          true,
        ),
        250,
      );
    }
  }
}

/// 1:1: `class FormatSelectionAction extends EditorAction`.
class FormatSelectionAction {
  /// 1:1: `async run(accessor, editor)`.
  Future<void> run(ServicesAccessor accessor, dynamic editor) async {
    if (!(editor.hasModel() as bool)) {
      return;
    }
    final dynamic instaService = accessor.get(IInstantiationService);
    final dynamic model = editor.getModel();
    final List<dynamic> ranges =
        (editor.getSelections() as List<dynamic>).map((dynamic range) {
      return range.isEmpty()
          ? Range(range.startLineNumber as int, 1, range.startLineNumber as int,
              model.getLineMaxColumn(range.startLineNumber) as int)
          : range;
    }).toList();
    final dynamic progressService = accessor.get(IEditorProgressService);
    await progressService.showWhile(
      instaService.invokeFunction(
        formatDocumentRangesWithSelectedProvider,
        editor,
        ranges,
        FormattingMode.Explicit,
        Progress.None,
        CancellationToken.none,
        true,
      ),
      250,
    );
  }
}

/// 1:1: the module-load registrations. Injectable registrars keep the side
/// effects replayable without a running editor workbench.
void registerFormatActions({
  void Function(String id, Object ctor)? registerContribution,
  void Function(Object action)? registerAction,
  void Function(String id, Function handler)? registerCommand,
}) {
  final void Function(String, Object) addContribution =
      registerContribution ??
          (String id, Object ctor) => registerEditorContribution(
              id, ctor as dynamic, EditorContributionInstantiation.BeforeFirstInteraction);
  final void Function(Object) addAction = registerAction ??
      (Object action) => registerInstantiatedEditorAction(action as EditorAction);
  final void Function(String, Function) addCommand = registerCommand ??
      (String id, Function handler) => CommandsRegistry.registerCommand(id, handler);

  addContribution(FormatOnType.ID, FormatOnType);
  addContribution(FormatOnPaste.ID, FormatOnPaste);
  addAction(FormatDocumentAction());
  addAction(FormatSelectionAction());

  // The old format action that does both (format document OR format
  // selection), kept for existing keybinding configurations.
  addCommand('editor.action.format', (dynamic accessor) async {
    final dynamic editor =
        accessor.get(ICodeEditorService).getFocusedCodeEditor();
    if (editor == null || !(editor.hasModel() as bool)) {
      return;
    }
    final dynamic commandService = accessor.get(ICommandService);
    if (editor.getSelection().isEmpty() as bool) {
      await commandService.executeCommand('editor.action.formatDocument');
    } else {
      await commandService.executeCommand('editor.action.formatSelection');
    }
  });
}
