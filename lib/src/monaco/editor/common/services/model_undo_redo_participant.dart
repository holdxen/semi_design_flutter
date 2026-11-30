// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/services/modelUndoRedoParticipant.ts
// (62 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased editStack / undoRedo interfaces are file-local carriers.
// ---------------------------------------------------------------------------

import '../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../base/common/lifecycle.dart' as lifecycle show dispose;

/// 1:1: `IUndoRedoDelegate` (erased in Dart).
abstract class IUndoRedoDelegate {}

/// 1:1: `MultiModelEditStackElement` subset used here.
abstract class MultiModelEditStackElement {
  void setDelegate(IUndoRedoDelegate delegate);
  List<Object> getMissingModels();
}

/// 1:1: `export class ModelUndoRedoParticipant`.
class ModelUndoRedoParticipant extends Disposable
    implements IUndoRedoDelegate {
  ModelUndoRedoParticipant(
    this._modelService,
    this._textModelService,
    this._undoRedoService,
  ) {
    register((_modelService as dynamic).onModelRemoved((Object model) {
      // a model will get disposed, so let's check if the undo redo stack is
      // maintained
      final dynamic elements =
          (_undoRedoService as dynamic).getElements((model as dynamic).uri);
      if ((elements.past as List).isEmpty &&
          (elements.future as List).isEmpty) {
        return;
      }
      for (final Object element in elements.past as List<Object>) {
        if (element is MultiModelEditStackElement) {
          element.setDelegate(this);
        }
      }
      for (final Object element in elements.future as List<Object>) {
        if (element is MultiModelEditStackElement) {
          element.setDelegate(this);
        }
      }
    }));
  }

  final Object _modelService;
  final Object _textModelService;
  final Object _undoRedoService;

  Future<IDisposable> prepareUndoRedo(Object element) async {
    // Load all the needed text models
    final List<Object> missingModels =
        (element as MultiModelEditStackElement).getMissingModels();
    if (missingModels.isEmpty) {
      // All models are available!
      return Disposable.none;
    }

    final List<Future<IDisposable>> disposablesPromises = missingModels
        .map((Object uri) async {
      try {
        return await (_textModelService as dynamic).createModelReference(uri)
            as IDisposable;
      } catch (_) {
        // This model could not be loaded, maybe it was deleted in the
        // meantime?
        return Disposable.none;
      }
    }).toList();

    final List<IDisposable> disposables = await Future.wait(disposablesPromises);
    return _DisposableList(disposables);
  }
}

class _DisposableList implements IDisposable {
  _DisposableList(this.items);
  final List<IDisposable> items;
  @override
  void dispose() => lifecycle.dispose(items);
}
