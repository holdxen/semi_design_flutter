// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/browser/suggestAlternatives.ts
// (104 lines). Translated 1:1. Do not refactor.
//
// Adaptations: CompletionModel / ISelectedSuggestion are opaque carriers read
// structurally; the context key service is passed as a dynamic carrier.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../platform/contextkey/common/contextkey.dart'
    show IContextKey, RawContextKey;

/// 1:1: `ISelectedSuggestion` subset used here.
class ISelectedSuggestion {
  ISelectedSuggestion({
    required this.model,
    required this.index,
    required this.item,
  });
  final Object model;
  final int index;
  final Object item;
}

/// 1:1: `export class SuggestAlternatives`.
class SuggestAlternatives {
  SuggestAlternatives(
    this._editor,
    Object contextKeyService, [
    IContextKey<bool>? otherSuggestionsKey,
  ]) {
    _ckOtherSuggestions = otherSuggestionsKey ??
        SuggestAlternatives.OtherSuggestions.bindTo(
            contextKeyService as dynamic);
  }

  /// 1:1: `static readonly OtherSuggestions`.
  static final RawContextKey<bool> OtherSuggestions =
      RawContextKey<bool>('hasOtherSuggestions', false);

  final Object _editor;
  late final IContextKey<bool> _ckOtherSuggestions;

  int _index = 0;
  Object? _model;
  void Function(ISelectedSuggestion selected)? _acceptNext;
  IDisposable? _listener;
  bool? _ignore;

  void dispose() {
    reset();
  }

  void reset() {
    _ckOtherSuggestions.reset();
    _listener?.dispose();
    _model = null;
    _acceptNext = null;
    _ignore = false;
  }

  void set(
    ISelectedSuggestion selected,
    void Function(ISelectedSuggestion selected) acceptNext,
  ) {
    final Object model = selected.model;
    final List<Object> items = (model as dynamic).items as List<Object>;

    // no suggestions -> nothing to do
    if (items.isEmpty) {
      reset();
      return;
    }

    // no alternative suggestions -> nothing to do
    final int nextIndex = SuggestAlternatives._moveIndex(true, model, selected.index);
    if (nextIndex == selected.index) {
      reset();
      return;
    }

    _acceptNext = acceptNext;
    _model = model;
    _index = selected.index;
    _listener = (_editor as dynamic)
        .onDidChangeCursorPosition((Object _) {
      if (_ignore != true) {
        reset();
      }
    });
    _ckOtherSuggestions.set(true);
  }

  /// 1:1: `private static _moveIndex(fwd, model, index)`.
  static int _moveIndex(bool fwd, Object model, int index) {
    final List<Object> items = (model as dynamic).items as List<Object>;
    int newIndex = index;
    for (int rounds = items.length; rounds > 0; rounds--) {
      newIndex =
          (newIndex + items.length + (fwd ? 1 : -1)) % items.length;
      if (newIndex == index) {
        break;
      }
      if ((items[newIndex] as dynamic).completion.additionalTextEdits == null) {
        break;
      }
    }
    return newIndex;
  }

  void next() => _move(true);

  void prev() => _move(false);

  void _move(bool fwd) {
    final Object? model = _model;
    if (model == null) {
      // nothing to reason about
      return;
    }
    try {
      _ignore = true;
      _index = SuggestAlternatives._moveIndex(fwd, model, _index);
      _acceptNext!(ISelectedSuggestion(
        model: model,
        index: _index,
        item: ((model as dynamic).items as List<Object>)[_index],
      ));
    } finally {
      _ignore = false;
    }
  }
}
