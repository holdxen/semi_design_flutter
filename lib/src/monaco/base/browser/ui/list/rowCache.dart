// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/list/rowCache.ts
// (130 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show IDisposable;

/// 1:1: DOM node subset used here.
abstract class IRowDomNode {
  Object get classList;
  void remove();
}

/// 1:1: `IRow`.
class IRow {
  IRow(this.domNode, this.templateId, this.templateData);
  final IRowDomNode domNode;
  final String templateId;
  Object? templateData;
}

/// 1:1: `IListRenderer` subset used here.
abstract class IRowRenderer {
  Object renderTemplate(Object domNode);
  void disposeTemplate(Object templateData);
}

/// 1:1: environment for DOM creation/removal.
class RowCacheEnvironment {
  RowCacheEnvironment({required this.createElement, required this.removeNode});
  final IRowDomNode Function(String selector) createElement;
  final void Function(IRowDomNode node) removeNode;
}

/// 1:1: `RowCache<T>`.
class RowCache<T> implements IDisposable {
  RowCache(this._renderers, this._env);

  final Map<String, IRowRenderer> _renderers;
  final RowCacheEnvironment _env;
  final Map<String, List<IRow>> _cache = <String, List<IRow>>{};
  final Set<IRowDomNode> _transactionNodesPendingRemoval = <IRowDomNode>{};
  bool _inTransaction = false;

  /// Returns a row either by creating a new one or reusing a released row.
  ({IRow row, bool isReusingConnectedDomNode}) alloc(String templateId) {
    IRow? result = _getTemplateCache(templateId).isEmpty
        ? null
        : _getTemplateCache(templateId).removeLast();

    bool isStale = false;
    if (result != null) {
      isStale = _transactionNodesPendingRemoval.remove(result.domNode);
    } else {
      final IRowDomNode domNode = _env.createElement('.monaco-list-row');
      final IRowRenderer renderer = _getRenderer(templateId);
      final Object templateData = renderer.renderTemplate(domNode);
      result = IRow(domNode, templateId, templateData);
    }
    return (row: result, isReusingConnectedDomNode: isStale);
  }

  /// Releases the row for eventual reuse.
  void release(IRow? row) {
    if (row == null) return;
    _releaseRow(row);
  }

  /// Begin a set of changes that use the cache.
  void transact(void Function() makeChanges) {
    if (_inTransaction) {
      throw StateError('Already in transaction');
    }
    _inTransaction = true;
    try {
      makeChanges();
    } finally {
      for (final IRowDomNode domNode in _transactionNodesPendingRemoval) {
        _doRemoveNode(domNode);
      }
      _transactionNodesPendingRemoval.clear();
      _inTransaction = false;
    }
  }

  void _releaseRow(IRow row) {
    final IRowDomNode domNode = row.domNode;
    if (_inTransaction) {
      _transactionNodesPendingRemoval.add(domNode);
    } else {
      _doRemoveNode(domNode);
    }
    _getTemplateCache(row.templateId).add(row);
  }

  void _doRemoveNode(IRowDomNode domNode) {
    _env.removeNode(domNode);
  }

  List<IRow> _getTemplateCache(String templateId) =>
      _cache.putIfAbsent(templateId, () => <IRow>[]);

  @override
  void dispose() {
    _cache.forEach((String templateId, List<IRow> cachedRows) {
      for (final IRow cachedRow in cachedRows) {
        final IRowRenderer renderer = _getRenderer(templateId);
        renderer.disposeTemplate(cachedRow.templateData!);
        cachedRow.templateData = null;
      }
    });
    _cache.clear();
    _transactionNodesPendingRemoval.clear();
  }

  IRowRenderer _getRenderer(String templateId) {
    final IRowRenderer? renderer = _renderers[templateId];
    if (renderer == null) {
      throw StateError('No renderer found for $templateId');
    }
    return renderer;
  }
}
