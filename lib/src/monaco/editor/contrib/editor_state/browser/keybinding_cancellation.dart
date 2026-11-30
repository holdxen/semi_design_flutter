// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/editor_state/browser/keybindingCancellation.ts
// (107 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased TS interfaces -> local carriers; the WeakMap keyed by
// editor is an `Expando`; module-level registrations are exposed as a function.
// ---------------------------------------------------------------------------

import '../../../../base/common/cancellation.dart'
    show CancellationToken, CancellationTokenSource;
import '../../../../base/common/key_codes.dart' show KeyCode;
import '../../../../base/common/linked_list.dart' show LinkedList;
import '../../../../nls.dart' show localize;
import '../../../../platform/contextkey/common/contextkey.dart'
    show IContextKey, IContextKeyService, IContextKeyServiceType, RawContextKey;
import '../../../../platform/instantiation/common/extensions.dart'
    show InstantiationType, registerSingleton;
import '../../../../platform/instantiation/common/instantiation.dart'
    show ServicesAccessor, ServiceIdentifier, createDecorator;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;
import '../../../browser/editor_extensions.dart'
    show EditorCommand, ICommandOptions, registerEditorCommand;

final ServiceIdentifier<IEditorCancellationTokens> IEditorCancellationTokensService =
    createDecorator<IEditorCancellationTokens>('IEditorCancelService');

/// 1:1: `interface IEditorCancellationTokens` (erased carrier).
abstract class IEditorCancellationTokens {
  void Function() add(Object editor, CancellationTokenSource cts);
  void cancel(Object editor);
}

final RawContextKey<bool> ctxCancellableOperation = RawContextKey<bool>(
  'cancellableOperation',
  false,
  localize(
    'cancellableOperation',
    "Whether the editor runs a cancellable operation, e.g. like 'Peek References'",
  ),
);

class _TokenData {
  _TokenData(this.key, this.tokens);

  final IContextKey<bool> key;
  final LinkedList<CancellationTokenSource> tokens;
}

/// 1:1: singleton class registered for `IEditorCancellationTokens`.
class EditorCancellationTokens implements IEditorCancellationTokens {
  final Expando<_TokenData> _tokens = Expando<_TokenData>();

  @override
  void Function() add(Object editor, CancellationTokenSource cts) {
    _TokenData? data = _tokens[editor];
    if (data == null) {
      data = (editor as dynamic).invokeWithinContext((Object accessor) {
        final IContextKey<bool> key = ctxCancellableOperation
            .bindTo((accessor as dynamic).get(IContextKeyService) as IContextKeyServiceType);
        return _TokenData(key, LinkedList<CancellationTokenSource>());
      }) as _TokenData;
      _tokens[editor] = data;
    }

    late void Function() removeFn;
    data.key.set(true);
    removeFn = data.tokens.push(cts);

    return () {
      removeFn();
      data!.key.set(!data.tokens.isEmpty());
    };
  }

  @override
  void cancel(Object editor) {
    final _TokenData? data = _tokens[editor];
    if (data == null) {
      return;
    }
    final CancellationTokenSource? cts = data.tokens.pop();
    if (cts != null) {
      cts.cancel();
      data.key.set(!data.tokens.isEmpty());
    }
  }
}

/// 1:1: `export class EditorKeybindingCancellationTokenSource`.
class EditorKeybindingCancellationTokenSource extends CancellationTokenSource {
  EditorKeybindingCancellationTokenSource(this.editor, [CancellationToken? parent])
      : super(parent) {
    _unregister = (editor as dynamic).invokeWithinContext((Object accessor) =>
        ((accessor as dynamic).get(IEditorCancellationTokensService)
                as IEditorCancellationTokens)
            .add(editor, this)) as void Function();
  }

  final Object editor;
  late final void Function() _unregister;

  @override
  void dispose([bool cancel = false]) {
    _unregister();
    super.dispose(cancel);
  }
}

class CancelOperationCommand extends EditorCommand {
  CancelOperationCommand()
      : super(ICommandOptions(
          id: 'editor.cancelOperation',
          precondition: ctxCancellableOperation,
          kbOpts: <String, Object?>{
            'weight': KeybindingWeight.EditorContrib,
            'primary': KeyCode.Escape,
          },
        ));

  @override
  void runEditorCommand(ServicesAccessor accessor, Object editor, Object? args) {
    (accessor.get(IEditorCancellationTokensService) as IEditorCancellationTokens)
        .cancel(editor);
  }
}

/// 1:1: module-level registrations.
void registerKeybindingCancellation() {
  registerSingleton<IEditorCancellationTokens>(
    IEditorCancellationTokensService,
    EditorCancellationTokens.new,
    InstantiationType.Delayed,
  );
  registerEditorCommand(CancelOperationCommand());
}
