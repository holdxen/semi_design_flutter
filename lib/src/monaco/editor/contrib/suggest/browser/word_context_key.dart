// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/browser/wordContextKey.ts
// @bfbf12b (71 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased `ICodeEditor` / context-key service are read via
// `as dynamic`; `RawContextKey` / `IContextKey` are ported types.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../nls.dart' show localize;
import '../../../../platform/contextkey/common/contextkey.dart'
    show IContextKey, IContextKeyServiceType, RawContextKey;
import '../../../common/config/editor_options.dart' show EditorOption;

/// 1:1: `export class WordContextKey`
class WordContextKey {
  WordContextKey(Object editor, IContextKeyServiceType contextKeyService)
      : _editor = editor {
    _ckAtEnd = AtEnd.bindTo(contextKeyService);
    _configListener = (_editor as dynamic).onDidChangeConfiguration((Object e) {
      if ((e as dynamic).hasChanged(EditorOption.tabCompletion)) {
        _update();
      }
    });
    _update();
  }

  static final RawContextKey<bool> AtEnd = RawContextKey<bool>('atEndOfWord',
      false, <String, Object?>{
    'type': 'boolean',
    'description': localize(
        'desc',
        'A context key that is true when at the end of a word. Note that this is only defined when tab-completions are enabled'),
  });

  final Object _editor;
  late final IContextKey<bool> _ckAtEnd;
  late final IDisposable _configListener;
  bool _enabled = false;
  IDisposable? _selectionListener;

  void dispose() {
    _configListener.dispose();
    _selectionListener?.dispose();
    _ckAtEnd.reset();
  }

  void _update() {
    // only update this when tab completions are enabled
    final bool enabled =
        (_editor as dynamic).getOption(EditorOption.tabCompletion) == 'on';
    if (_enabled == enabled) {
      return;
    }
    _enabled = enabled;

    if (_enabled) {
      void checkForWordEnd() {
        if (!((_editor as dynamic).hasModel() as bool)) {
          _ckAtEnd.set(false);
          return;
        }
        final Object model = (_editor as dynamic).getModel() as Object;
        final Object selection = (_editor as dynamic).getSelection() as Object;
        final Object? word = (model as dynamic)
            .getWordAtPosition((selection as dynamic).getStartPosition());
        if (word == null) {
          _ckAtEnd.set(false);
          return;
        }
        _ckAtEnd.set(
          (word as dynamic).endColumn ==
                  (selection as dynamic).getStartPosition().column &&
              (selection as dynamic).getStartPosition().lineNumber ==
                  (selection as dynamic).getEndPosition().lineNumber,
        );
      }

      _selectionListener = (_editor as dynamic)
          .onDidChangeCursorSelection((Object e) => checkForWordEnd());
      checkForWordEnd();
    } else if (_selectionListener != null) {
      _ckAtEnd.reset();
      _selectionListener!.dispose();
      _selectionListener = null;
    }
  }
}
