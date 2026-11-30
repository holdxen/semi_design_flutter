// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/editorTestServices.ts @bfbf12b
// (89 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `AbstractCodeEditorService`/`GlobalStyleSheet` (untranslated)
// are local carrier bases; other interfaces are erased carriers.
// ---------------------------------------------------------------------------

import '../../../base/common/event.dart' show Emitter, Event;
import '../../../platform/commands/common/commands.dart'
    show CommandsRegistry, ICommandEvent, ICommandServiceType;
import '../../../platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;

/// Local carrier for the untranslated `GlobalStyleSheet`.
class GlobalStyleSheet {
  GlobalStyleSheet([Object? domNode]);

  void insertRule(String selector, String rule) {}
  void removeRulesContainingSelector(String ruleName) {}
}

/// Local carrier for the untranslated `AbstractCodeEditorService`.
abstract class AbstractCodeEditorService {
  AbstractCodeEditorService();

  List<Object> listCodeEditors() => <Object>[];

  GlobalStyleSheet _createGlobalStyleSheet() => GlobalStyleSheet();
}

/// 1:1: `export class TestGlobalStyleSheet`
class TestGlobalStyleSheet extends GlobalStyleSheet {
  TestGlobalStyleSheet() : super(null) {
  }

  final List<String> rules = <String>[];

  @override
  void insertRule(String selector, String rule) {
    rules.insert(0, '$selector {$rule}');
  }

  @override
  void removeRulesContainingSelector(String ruleName) {
    for (int i = 0; i < rules.length; i++) {
      if (rules[i].contains(ruleName)) {
        rules.removeAt(i);
        i--;
      }
    }
  }

  String read() => rules.join('\n');
}

/// 1:1: `export class TestCodeEditorService`
class TestCodeEditorService extends AbstractCodeEditorService {
  TestCodeEditorService() {
    globalStyleSheet = TestGlobalStyleSheet();
  }

  late final TestGlobalStyleSheet globalStyleSheet;

  @override
  GlobalStyleSheet _createGlobalStyleSheet() => globalStyleSheet;

  Object? getActiveCodeEditor() {
    final List<Object> editors = listCodeEditors();
    return editors.isNotEmpty ? editors[editors.length - 1] : null;
  }

  Object? lastInput;

  Object? openCodeEditor(Object input, Object? source, [bool? sideBySide]) {
    lastInput = input;
    return null;
  }
}

/// 1:1: `export class TestCommandService`
class TestCommandService implements ICommandServiceType {
  TestCommandService(this._instantiationService) {
    _onWillExecuteCommand = Emitter<ICommandEvent>();
    onWillExecuteCommand = _onWillExecuteCommand.event;
    _onDidExecuteCommand = Emitter<ICommandEvent>();
    onDidExecuteCommand = _onDidExecuteCommand.event;
  }

  final IInstantiationServiceType _instantiationService;
  late final Emitter<ICommandEvent> _onWillExecuteCommand;
  late final Event<ICommandEvent> onWillExecuteCommand;
  late final Emitter<ICommandEvent> _onDidExecuteCommand;
  late final Event<ICommandEvent> onDidExecuteCommand;

  @override
  Object? get _serviceBrand => null;

  @override
  Future<Object?> executeCommand(String id, [List<Object?> args = const <Object?>[]]) async {
    final Object? command = CommandsRegistry.getCommand(id);
    if (command == null) {
      return Future.error(StateError("command '$id' not found"));
    }

    try {
      _onWillExecuteCommand.fire(ICommandEvent(commandId: id, args: args));
      final Object? result = (_instantiationService as dynamic)
          .invokeFunction((command as dynamic).handler, args);
      _onDidExecuteCommand.fire(ICommandEvent(commandId: id, args: args));
      return result;
    } catch (err) {
      return Future.error(err);
    }
  }
}
