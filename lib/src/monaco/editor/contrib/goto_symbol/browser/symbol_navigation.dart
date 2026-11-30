// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/goto_symbol/browser/symbolNavigation.ts
// (216 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, combinedDisposable;
import '../../../../base/common/resources.dart' show isEqual;
import '../../../../nls.dart' show localize;
import '../../../../platform/contextkey/common/contextkey.dart' show RawContextKey;
import '../../../../platform/editor/common/editor.dart'
    show TextEditorSelectionRevealType;
import '../../../browser/editor_extensions.dart'
    show EditorCommand, IActionOptions, registerEditorCommand;
import '../../../common/core/position.dart' show IPosition;
import '../../../common/core/range.dart' show Range;
import '../../../../base/common/uri.dart' show URI;

/// 1:1: `export const ctxHasSymbols`.
final RawContextKey<bool> ctxHasSymbols = RawContextKey<bool>(
    'hasSymbols', false);

/// 1:1: `class SymbolNavigationService`.
class SymbolNavigationService {
  SymbolNavigationService(
    Object contextKeyService,
    this._editorService,
    this._notificationService,
    this._keybindingService,
  ) {
    _ctxHasSymbols = (contextKeyService as dynamic).createKey('hasSymbols') as dynamic;
  }

  late final dynamic _ctxHasSymbols;
  final Object _editorService;
  final Object _notificationService;
  final Object _keybindingService;

  Object? _currentModel;
  int _currentIdx = -1;
  IDisposable? _currentState;
  Object? _currentMessage;
  bool _ignoreEditorChange = false;

  void reset() {
    (_ctxHasSymbols as dynamic).reset();
    _currentState?.dispose();
    (_currentMessage as dynamic)?.close();
    _currentModel = null;
    _currentIdx = -1;
  }

  void put(Object anchor) {
    final Object refModel = (anchor as dynamic).parent.parent as Object;
    final List<dynamic> references =
        (refModel as dynamic).references as List<dynamic>;
    if (references.length <= 1) {
      reset();
      return;
    }
    _currentModel = refModel;
    _currentIdx = references.indexOf(anchor);
    (_ctxHasSymbols as dynamic).set(true);
    _showMessage();

    final EditorState editorState = EditorState(_editorService);
    final IDisposable listener = editorState.onDidChange((Object e) {
      if (_ignoreEditorChange) return;
      final Object? editor = (_editorService as dynamic).getActiveCodeEditor();
      if (editor == null) return;
      final Object? model = (editor as dynamic).getModel();
      final Object? position = (editor as dynamic).getPosition();
      if (model == null || position == null) return;

      bool seenUri = false;
      bool seenPosition = false;
      for (final dynamic reference in references) {
        if (isEqual(reference.uri as URI, (model as dynamic).uri as URI)) {
          seenUri = true;
          seenPosition = seenPosition ||
              (reference.range as Range).containsPosition(position as IPosition);
        } else if (seenUri) {
          break;
        }
      }
      if (!seenUri || !seenPosition) reset();
    });
    _currentState = combinedDisposable(<IDisposable>[editorState, listener]);
  }

  Future<Object?> revealNext(Object source) async {
    if (_currentModel == null) return null;
    _currentIdx += 1;
    _currentIdx %= ((_currentModel as dynamic).references as List).length;
    final dynamic reference =
        ((_currentModel as dynamic).references as List)[_currentIdx];

    _showMessage();

    _ignoreEditorChange = true;
    try {
      return await (_editorService as dynamic).openCodeEditor(
        <String, Object?>{
          'resource': reference.uri,
          'options': <String, Object?>{
            'selection': (reference.range as Range).getStartPosition(),
            'selectionRevealType':
                TextEditorSelectionRevealType.NearTopIfOutsideViewport,
          },
        },
        source,
      ) as Object?;
    } finally {
      _ignoreEditorChange = false;
    }
  }

  void _showMessage() {
    (_currentMessage as dynamic)?.close();
    final Object? kb = (_keybindingService as dynamic)
        .lookupKeybinding('editor.gotoNextSymbolFromResult');
    final String message = kb == null
        ? localize('location', 'Symbol {0} of {1}',
            <Object?>[_currentIdx + 1, ((_currentModel as dynamic).references as List).length])
        : localize('location.kb', 'Symbol {0} of {1}, {2} for next', <Object?>[
            _currentIdx + 1,
            ((_currentModel as dynamic).references as List).length,
            (kb as dynamic).getLabel(),
          ]);
    _currentMessage =
        (_notificationService as dynamic).status(message) as Object;
  }
}

/// 1:1: `class EditorState`.
class EditorState extends Disposable {
  EditorState(Object editorService) : super() {
    register((editorService as dynamic).onCodeEditorRemove((Object editor) =>
        _onDidRemoveEditor(editor)));
    register((editorService as dynamic).onCodeEditorAdd((Object editor) =>
        _onDidAddEditor(editor)));
    for (final Object editor in (editorService as dynamic).listCodeEditors()) {
      _onDidAddEditor(editor);
    }
  }

  final Map<Object, IDisposable> _listener = <Object, IDisposable>{};
  final DisposableStore _disposables = DisposableStore();
  final Emitter<Map<String, Object?>> _onDidChange =
      Emitter<Map<String, Object?>>();
  late final Event<Map<String, Object?>> onDidChange = _onDidChange.event;

  @override
  void dispose() {
    _disposables.dispose();
    _onDidChange.dispose();
    super.dispose();
  }

  void _onDidAddEditor(Object editor) {
    _listener[editor] = combinedDisposable(<IDisposable>[
      (editor as dynamic).onDidChangeCursorPosition((Object e) =>
          _onDidChange.fire(<String, Object?>{'editor': editor})),
      (editor as dynamic).onDidChangeModelContent((Object e) =>
          _onDidChange.fire(<String, Object?>{'editor': editor})),
    ]);
  }

  void _onDidRemoveEditor(Object editor) {
    _listener.remove(editor)?.dispose();
  }
}

class _NextSymbolCommand extends EditorCommand {
  _NextSymbolCommand(Object service)
      : super(IActionOptions(
          id: 'editor.gotoNextSymbolFromResult',
          precondition: ctxHasSymbols,
          label: '',
        )) {
    _service = service;
  }

  late final Object _service;

  @override
  Future<void> runEditorCommand(Object accessor, Object editor, Object? args) =>
      (_service as dynamic).revealNext(editor) as Future<void>;
}

/// 1:1: module-level registrations (command takes the service instance).
void registerSymbolNavigation(Object symbolNavigationService) {
  registerEditorCommand(_NextSymbolCommand(symbolNavigationService));
}
