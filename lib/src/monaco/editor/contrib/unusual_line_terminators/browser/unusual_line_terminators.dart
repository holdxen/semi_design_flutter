// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/unusual_line_terminators/browser/unusualLineTerminators.ts
// (122 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased TS interfaces are read via `as dynamic`; the module-level
// registration is exposed as a function.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../base/common/resources.dart' show basename;
import '../../../../nls.dart' show localize;
import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation, registerEditorContribution;
import '../../../common/config/editor_options.dart' show EditorOption;

const String ignoreUnusualLineTerminators = 'ignoreUnusualLineTerminators';

/// 1:1: `function writeIgnoreState`.
void _writeIgnoreState(Object codeEditorService, Object model, bool state) {
  (codeEditorService as dynamic).setModelProperty(
      (model as dynamic).uri, ignoreUnusualLineTerminators, state);
}

/// 1:1: `function readIgnoreState`.
bool? _readIgnoreState(Object codeEditorService, Object model) =>
    (codeEditorService as dynamic).getModelProperty(
            (model as dynamic).uri, ignoreUnusualLineTerminators)
        as bool?;

/// 1:1: `export class UnusualLineTerminatorsDetector`.
class UnusualLineTerminatorsDetector extends Disposable {
  UnusualLineTerminatorsDetector(
    this._editor,
    this._dialogService,
    this._codeEditorService,
  ) : super() {
    _config = (_editor as dynamic)
        .getOption(EditorOption.unusualLineTerminators) as String;
    register((_editor as dynamic).onDidChangeConfiguration((Object e) {
      if ((e as dynamic).hasChanged(EditorOption.unusualLineTerminators)) {
        _config = (_editor as dynamic)
            .getOption(EditorOption.unusualLineTerminators) as String;
        _checkForUnusualLineTerminators();
      }
    }) as dynamic);
    register((_editor as dynamic).onDidChangeModel(() {
      _checkForUnusualLineTerminators();
    }) as dynamic);
    register((_editor as dynamic).onDidChangeModelContent((Object e) {
      if ((e as dynamic).isUndoing) {
        return;
      }
      _checkForUnusualLineTerminators();
    }) as dynamic);

    _checkForUnusualLineTerminators();
  }

  static const String ID = 'editor.contrib.unusualLineTerminatorsDetector';

  final Object _editor;
  final Object _dialogService;
  final Object _codeEditorService;

  late String _config;
  bool _isPresentingDialog = false;

  Future<void> _checkForUnusualLineTerminators() async {
    if (_config == 'off') {
      return;
    }
    if (!(_editor as dynamic).hasModel()) {
      return;
    }
    final Object model = (_editor as dynamic).getModel() as Object;
    if (!(model as dynamic).mightContainUnusualLineTerminators()) {
      return;
    }
    if (_readIgnoreState(_codeEditorService, model) == true) {
      return;
    }
    if ((_editor as dynamic).getOption(EditorOption.readOnly) == true) {
      return;
    }

    if (_config == 'auto') {
      (model as dynamic).removeUnusualLineTerminators(
          (_editor as dynamic).getSelections());
      return;
    }

    if (_isPresentingDialog) {
      return;
    }

    late final Object result;
    try {
      _isPresentingDialog = true;
      result = await (_dialogService as dynamic).confirm(<String, Object?>{
        'title': localize('unusualLineTerminators.title',
            'Unusual Line Terminators', const <Object?>[]),
        'message': localize('unusualLineTerminators.message',
            'Detected unusual line terminators', const <Object?>[]),
        'detail': localize(
          'unusualLineTerminators.detail',
          "The file '{0}' contains one or more unusual line terminator characters, like Line Separator (LS) or Paragraph Separator (PS).\n\nIt is recommended to remove them from the file. This can be configured via `editor.unusualLineTerminators`.",
          <Object?>[basename((model as dynamic).uri as dynamic)],
        ),
        'primaryButton': localize(
          <String, Object>{
            'key': 'unusualLineTerminators.fix',
            'comment': <String>['&& denotes a mnemonic'],
          },
          '&&Remove Unusual Line Terminators',
          const <Object?>[],
        ),
        'cancelButton': localize('unusualLineTerminators.ignore', 'Ignore',
            const <Object?>[]),
      }) as Object;
    } finally {
      _isPresentingDialog = false;
    }

    if ((result as dynamic).confirmed != true) {
      _writeIgnoreState(_codeEditorService, model, true);
      return;
    }

    (model as dynamic)
        .removeUnusualLineTerminators((_editor as dynamic).getSelections());
  }
}

/// 1:1: module-level registration.
void registerUnusualLineTerminators() {
  registerEditorContribution(UnusualLineTerminatorsDetector.ID,
      UnusualLineTerminatorsDetector, EditorContributionInstantiation.AfterFirstRender);
}
