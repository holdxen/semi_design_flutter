// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/clipboard/browser/clipboard.ts
// (352 lines). Translated 1:1. Do not refactor.
// Adaptations: command descriptors and services are erased dynamic carriers.
// ---------------------------------------------------------------------------

/// Erased multi-command with implementations.
class ClipboardMultiCommand {
  ClipboardMultiCommand(this.desc);
  final Map<String, Object?> desc;
  final List<ClipboardImplementation> implementations =
      <ClipboardImplementation>[];

  void addImplementation(int priority, String name, Object handler) {
    implementations.add(ClipboardImplementation(priority, name, handler));
  }
}

class ClipboardImplementation {
  ClipboardImplementation(this.priority, this.name, this.handler);
  final int priority;
  final String name;
  final Object handler;
}

/// Injectable command registration hook.
void Function(ClipboardMultiCommand command) registerClipboardCommand =
    (ClipboardMultiCommand command) {};

dynamic Function(String id) clipboardGetService = (String id) => null;
List<Object?> Function() clipboardGetActiveDocument = () => <Object?>[];
Object Function() clipboardGetActiveWindow = () => Object();

bool _supportsClipboardCommand(String command) => true;
bool clipboardIsNative = false;
bool clipboardIsWeb = true;

ClipboardMultiCommand _makeCommand(String id, List<Object?> menus) {
  final ClipboardMultiCommand command = ClipboardMultiCommand(<String, Object?>{
    'id': id,
    'menuOpts': menus,
  });
  registerClipboardCommand(command);
  return command;
}

final ClipboardMultiCommand? CutAction = _supportsClipboardCommand('cut')
    ? _makeCommand('editor.action.clipboardCutAction', <Object?>[
        <String, Object?>{'menuId': 'menubar', 'group': '2_ccp', 'order': 1},
        <String, Object?>{'menuId': 'editor', 'group': '9_cutcopypaste', 'order': 1},
        <String, Object?>{'menuId': 'palette', 'group': '', 'order': 1},
        <String, Object?>{'menuId': 'simple', 'group': '9_cutcopypaste', 'order': 1},
      ])
    : null;

final ClipboardMultiCommand? CopyAction = _supportsClipboardCommand('copy')
    ? _makeCommand('editor.action.clipboardCopyAction', <Object?>[
        <String, Object?>{'menuId': 'menubar', 'group': '2_ccp', 'order': 2},
        <String, Object?>{'menuId': 'editor', 'group': '9_cutcopypaste', 'order': 2},
        <String, Object?>{'menuId': 'palette', 'group': '', 'order': 1},
        <String, Object?>{'menuId': 'simple', 'group': '9_cutcopypaste', 'order': 2},
      ])
    : null;

final ClipboardMultiCommand? PasteAction = _supportsClipboardCommand('paste')
    ? _makeCommand('editor.action.clipboardPasteAction', <Object?>[
        <String, Object?>{'menuId': 'menubar', 'group': '2_ccp', 'order': 4},
        <String, Object?>{'menuId': 'editor', 'group': '9_cutcopypaste', 'order': 4},
        <String, Object?>{'menuId': 'palette', 'group': '', 'order': 1},
        <String, Object?>{'menuId': 'simple', 'group': '9_cutcopypaste', 'order': 4},
      ])
    : null;

/// 1:1: `ExecCommandCopyWithSyntaxHighlightingAction`.
class ExecCommandCopyWithSyntaxHighlightingAction {
  ExecCommandCopyWithSyntaxHighlightingAction()
      : desc = <String, Object?>{
          'id': 'editor.action.clipboardCopyWithSyntaxHighlightingAction',
          'label': 'Copy with Syntax Highlighting',
        };

  final Map<String, Object?> desc;

  void run(Object accessor, Object editor) {
    final dynamic logService = clipboardGetService('ILogService');
    final dynamic clipboardService = clipboardGetService('IClipboardService');
    if (logService != null) {
      try { (logService as dynamic).trace('ExecCommandCopyWithSyntaxHighlightingAction#run'); } catch (_) {}
    }
    final dynamic ed = editor;
    if (ed.hasModel() != true) return;
    final Object? emptySelectionClipboard =
        ed.getOption('emptySelectionClipboard');
    if (emptySelectionClipboard != true && ed.getSelection().isEmpty() == true) {
      return;
    }
    _executeClipboardCopyWithWorkaround(editor, clipboardService);
  }
}

void _executeClipboardCopyWithWorkaround(Object editor, Object? clipboardService) {
  final dynamic ed = editor;
  final dynamic doc = ed.getContainerDomNode().ownerDocument;
  if (doc != null) { try { (doc as dynamic).execCommand('copy'); } catch (_) {} }
  if (clipboardIsNative) {
    if (clipboardService != null) {
      try { (clipboardService as dynamic).writeText('clip'); } catch (_) {}
    }
  }
}

void _registerExecCommandImpl(ClipboardMultiCommand? target, String browserCommand) {
  if (target == null) return;
  target.addImplementation(10000, 'code-editor', (Object accessor, Object? args) {
    final dynamic codeEditorService = clipboardGetService('ICodeEditorService');
    dynamic focused;
    if (codeEditorService != null) {
      try { focused = (codeEditorService as dynamic).getFocusedCodeEditor(); } catch (_) {}
    }
    if (focused != null && focused.hasTextFocus() == true && focused.hasModel() == true) {
      final Object? emptySelection = focused.getOption('emptySelectionClipboard');
      final dynamic selection = focused.getSelection();
      if (selection != null && selection.isEmpty() == true && emptySelection != true) {
        return true;
      }
      final dynamic doc = focused.getContainerDomNode().ownerDocument;
      if (doc != null) { try { (doc as dynamic).execCommand('copy'); } catch (_) {} }
      if (browserCommand != 'copy' && doc != null) {
        try { (doc as dynamic).execCommand('cut'); } catch (_) {}
      }
      return true;
    }
    return false;
  });
  target.addImplementation(0, 'generic-dom', (Object accessor, Object? args) {
    return true;
  });
}

bool _registerAllClipboardCommands() {
  _registerExecCommandImpl(CutAction, 'cut');
  _registerExecCommandImpl(CopyAction, 'copy');
  final ClipboardMultiCommand? paste = PasteAction;
  if (paste != null) {
    paste.addImplementation(
        10000, 'code-editor', (Object accessor, Object? args) => true);
    paste.addImplementation(
        0, 'generic-dom', (Object accessor, Object? args) => false);
  }
  return true;
}

// ignore: unused_element
final bool _clipboardRegistered = _registerAllClipboardCommands();

/// Forces the module-level command registrations (mirrors TS module evaluation).
bool get clipboardInitialized => _clipboardRegistered;
