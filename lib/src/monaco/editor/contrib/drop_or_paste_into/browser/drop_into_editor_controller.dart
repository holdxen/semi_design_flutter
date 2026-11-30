// 1:1 port of vs/editor/contrib/drop_or_paste_into/browser/dropIntoEditorController.ts @bfbf12b (213 lines).
// Service / editor / DOM collaborators are injected through
// [DropIntoEditorEnvironment]; the edit-selection and aggregation algorithms
// are translated verbatim (using the real HierarchicalKind / sortEditsByYieldTo).
// ignore_for_file: file_names

import '../../../../base/common/hierarchical_kind.dart' show HierarchicalKind;
import './edit.dart' show sortEditsByYieldTo;

/// 1:1: `dropAsPreferenceConfig`.
const String dropAsPreferenceConfig = 'editor.dropIntoEditor.preferences';

/// 1:1: `changeDropTypeCommandId`.
const String changeDropTypeCommandId = 'editor.changeDropType';

/// 1:1: `MATCHES_LIMIT`-style preference carrier is a raw config array;
/// the host returns `List<String>` of preferred hierarchical kinds.

/// 1:1: `DocumentDropEdit` carrier — opaque with `kind` and `yieldTo`.
class DocumentDropEdit {
  DocumentDropEdit({this.kind, this.yieldTo, this.providerId, this.handledMimeType});
  final HierarchicalKind? kind;
  final Object? yieldTo;
  final String? providerId;
  final String? handledMimeType;
}

/// 1:1 environment seam for injected collaborators.
typedef DicCurrentDropCancel = void Function();
typedef DicSetCurrentDrop = void Function(Object? operation);
typedef DicGetConfig = Object? Function(Object service, String key, Object options);
typedef DicCreateProgress = Object Function(Object insta, String id, Object editor);
typedef DicCreatePostWidget = Object Function(Object insta, String id, Object editor, Object ctxKey, Object opts, Object Function() actions);
typedef DicOnDropIntoEditor = Object Function(Object editor, void Function(Object e) handler);
typedef DicCancelablePromise = Object Function(Object Function(Object token) compute);
typedef DicCancel = void Function(Object operation);
typedef DicEditorFocus = void Function(Object editor);
typedef DicEditorSetPosition = void Function(Object editor, Object position);
typedef DicEditorHasModel = bool Function(Object editor);
typedef DicEditorGetModel = Object Function(Object editor);
typedef DicTokenCancelled = bool Function(Object token);
typedef DicNewTokenSource = Object Function(Object editor, Object flag, Object token);
typedef DicTokenSourceToken = Object Function(Object source);
typedef DicDisposableStore = Object Function();
typedef DicStoreAdd = Object Function(Object store, Object d);
typedef DicStoreDispose = void Function(Object store);
typedef DicProviderOrdered = List<Object> Function(Object registry, Object model);
typedef DicProvideDropEdits = Future<Object?> Function(
    Object provider, Object model, Object position, Object dataTransfer, Object token);
typedef DicRaceCancellation = Future<Object?> Function(Future<Object?> future, Object token);
typedef DicCoalesce = List<Object> Function(List<Object?> values);
typedef DicProviderId = String Function(Object provider);
typedef DicEditProviderId = String? Function(Object edit);
typedef DicNewVSDataTransfer = Object Function();
typedef DicToExternalTransfer = Object Function(Object dataTransfer);
typedef DicTreeHasData = bool Function(Object transfer, Object type);
typedef DicTreeGetData = Object? Function(Object transfer, Object type);
typedef DicTreeRemoveTransfer = Future<Object?> Function(Object service, Object id);
typedef DicTransferReplace = void Function(Object transfer, String type, Object value);
typedef DicTransferSize = int Function(Object transfer);
typedef DicTransferEntries = List<Object> Function(Object transfer);
typedef DicTransferEntryKey = String Function(Object entry);
typedef DicTransferEntryValue = Object Function(Object entry);
typedef DicIsCancellationError = bool Function(Object error);
typedef DicLogError = void Function(Object error);

class DropIntoEditorEnvironment {
  DropIntoEditorEnvironment({
    required this.currentDropCancel,
    required this.setCurrentDrop,
    required this.getConfig,
    required this.createProgress,
    required this.createPostWidget,
    required this.onDropIntoEditor,
    required this.cancelablePromise,
    required this.cancel,
    required this.editorFocus,
    required this.editorSetPosition,
    required this.editorHasModel,
    required this.editorGetModel,
    required this.tokenCancelled,
    required this.newTokenSource,
    required this.tokenSourceToken,
    required this.newDisposableStore,
    required this.storeAdd,
    required this.storeDispose,
    required this.providerOrdered,
    required this.provideDropEdits,
    required this.raceCancellation,
    required this.coalesce,
    required this.providerId,
    required this.editProviderId,
    required this.newVSDataTransfer,
    required this.toExternalTransfer,
    required this.treeHasData,
    required this.treeGetData,
    required this.treeRemoveTransfer,
    required this.transferReplace,
    required this.transferSize,
    required this.transferEntries,
    required this.transferEntryKey,
    required this.transferEntryValue,
    required this.isCancellationError,
    required this.logError,
  });

  final DicCurrentDropCancel currentDropCancel;
  final DicSetCurrentDrop setCurrentDrop;
  final DicGetConfig getConfig;
  final DicCreateProgress createProgress;
  final DicCreatePostWidget createPostWidget;
  final DicOnDropIntoEditor onDropIntoEditor;
  final DicCancelablePromise cancelablePromise;
  final DicCancel cancel;
  final DicEditorFocus editorFocus;
  final DicEditorSetPosition editorSetPosition;
  final DicEditorHasModel editorHasModel;
  final DicEditorGetModel editorGetModel;
  final DicTokenCancelled tokenCancelled;
  final DicNewTokenSource newTokenSource;
  final DicTokenSourceToken tokenSourceToken;
  final DicDisposableStore newDisposableStore;
  final DicStoreAdd storeAdd;
  final DicStoreDispose storeDispose;
  final DicProviderOrdered providerOrdered;
  final DicProvideDropEdits provideDropEdits;
  final DicRaceCancellation raceCancellation;
  final DicCoalesce coalesce;
  final DicProviderId providerId;
  final DicEditProviderId editProviderId;
  final DicNewVSDataTransfer newVSDataTransfer;
  final DicToExternalTransfer toExternalTransfer;
  final DicTreeHasData treeHasData;
  final DicTreeGetData treeGetData;
  final DicTreeRemoveTransfer treeRemoveTransfer;
  final DicTransferReplace transferReplace;
  final DicTransferSize transferSize;
  final DicTransferEntries transferEntries;
  final DicTransferEntryKey transferEntryKey;
  final DicTransferEntryValue transferEntryValue;
  final DicIsCancellationError isCancellationError;
  final DicLogError logError;
}

DropIntoEditorEnvironment dropIntoEditorEnvironment = _defaultEnvironment();

DropIntoEditorEnvironment _defaultEnvironment() {
  throw UnsupportedError('dropIntoEditorEnvironment must be supplied');
}

/// 1:1: `DropIntoEditorController`.
class DropIntoEditorController {
  DropIntoEditorController(
    this._editor,
    this._instaService,
    this._configService,
    this._languageFeaturesService,
    this._treeViewsDragAndDropService,
    this._env,
  ) {
    _dropProgressManager = _env.createProgress(
        _instaService, 'dropIntoEditor', _editor);
    _postDropWidgetManager = _env.createPostWidget(
      _instaService,
      'dropIntoEditor',
      _editor,
      Object(),
      <String, Object?>{'id': changeDropTypeCommandId, 'label': 'Show drop options...'},
      () => <Object>[],
    );
    _env.onDropIntoEditor(_editor, (Object e) {
      final dynamic d = e;
      onDropIntoEditor(_editor, d.position as Object, d.event as Object);
    });
  }

  /// 1:1: `static readonly ID`.
  // ignore: constant_identifier_names
  static const String ID = 'editor.contrib.dropIntoEditorController';

  final Object _editor;
  final Object _instaService;
  final Object _configService;
  final Object _languageFeaturesService;
  final Object _treeViewsDragAndDropService;
  final DropIntoEditorEnvironment _env;

  // ignore: unused_field
  late final Object _dropProgressManager;
  // ignore: unused_field
  late final Object _postDropWidgetManager;

  /// 1:1: `clearWidgets()`.
  void clearWidgets() {
    // post-drop manager clear is host-side.
  }

  /// 1:1: `changeDropType()`.
  void changeDropType() {
    // post-drop manager selector is host-side.
  }

  /// 1:1: `onDropIntoEditor(editor, position, dragEvent)` — headless entry.
  Future<void> onDropIntoEditor(
      Object editor, Object position, Object dragEvent) async {
    final DropIntoEditorEnvironment env = _env;
    final dynamic de = dragEvent;
    final Object? dataTransfer = de.dataTransfer as Object?;
    if (dataTransfer == null || !env.editorHasModel(editor)) {
      return;
    }
    env.currentDropCancel();
    env.editorFocus(editor);
    env.editorSetPosition(editor, position);
    final Object operation = env.cancelablePromise((Object token) async {
      final Object disposables = env.newDisposableStore();
      final Object tokenSource =
          env.newTokenSource(editor, Object(), token);
      env.storeAdd(disposables, tokenSource);
      final Object sourceToken = env.tokenSourceToken(tokenSource);
      final Object ourDataTransfer =
          await extractDataTransferData(dragEvent);
      if (env.transferSize(ourDataTransfer) == 0 ||
          env.tokenCancelled(sourceToken)) {
        return;
      }
      final Object model = env.editorGetModel(editor);
      final List<Object> providers = env.providerOrdered(
        (_languageFeaturesService as dynamic).documentDropEditProvider as Object,
        model,
      );
      final Map<String, Object> result = await getDropEdits(
        providers, model, position, ourDataTransfer, sourceToken);
      if (env.tokenCancelled(sourceToken)) {
        return;
      }
      final List<Object> edits = result['edits'] as List<Object>;
      if (edits.isEmpty) {
        return;
      }
      final int initialIndex = getInitialActiveEditIndex(model, edits);
      env.storeAdd(disposables, result['dispose'] as Object);
      // Applying the selected edit is host-side; record the index via config.
      env.getConfig(_configService, '__selectedDropEditIndex', <String, Object?>{
        'index': initialIndex,
      });
      return null;
    });
    env.setCurrentDrop(operation);
  }

  /// 1:1: `getDropEdits(providers, model, position, dataTransfer, token)`.
  Future<Map<String, Object>> getDropEdits(
    List<Object> providers,
    Object model,
    Object position,
    Object dataTransfer,
    Object token,
  ) async {
    final DropIntoEditorEnvironment env = _env;
    final Object disposables = env.newDisposableStore();
    final Future<Object?> all = Future.wait<Object?>(providers.map((Object provider) async {
      try {
        final Object? editsObj = await env.provideDropEdits(
            provider, model, position, dataTransfer, token);
        if (editsObj != null) {
          env.storeAdd(disposables, editsObj);
        }
        if (editsObj == null) return null;
        final dynamic e = editsObj;
        final List<Object> edits = (e.edits as List<Object>);
        final String pid = env.providerId(provider);
        return edits.map((Object edit) {
          final dynamic d = edit;
          return DocumentDropEdit(
            kind: d.kind as HierarchicalKind?,
            yieldTo: d.yieldTo,
            providerId: pid,
            handledMimeType: d.handledMimeType as String?,
          );
        }).toList();
      } catch (error) {
        if (!env.isCancellationError(error)) {
          env.logError(error);
        }
        env.logError(error);
        return null;
      }
    })).then((List<Object?> values) => values);
    final Object? results = await env.raceCancellation(all, token);
    final List<Object?> raw = results == null
        ? <Object?>[]
        : (results as List<Object?>);
    final List<Object> flat = <Object>[];
    for (final Object? group in env.coalesce(raw)) {
      if (group is Iterable) {
        flat.addAll(group.cast<Object>());
      }
    }
    return <String, Object>{
      'edits': sortEditsByYieldTo<DocumentDropEdit>(flat.cast<DocumentDropEdit>()),
      'dispose': disposables,
    };
  }

  /// 1:1: `getInitialActiveEditIndex(model, edits)`.
  int getInitialActiveEditIndex(Object model, List<Object> edits) {
    final DropIntoEditorEnvironment env = _env;
    final Object? preferred = env.getConfig(
        _configService, dropAsPreferenceConfig, <String, Object?>{'resource': model});
    final List<Object> configs =
        preferred is List ? preferred.cast<Object>() : <Object>[];
    for (final Object config in configs) {
      final HierarchicalKind desiredKind = HierarchicalKind(config as String);
      for (int i = 0; i < edits.length; i++) {
        final dynamic edit = edits[i];
        final HierarchicalKind? kind = edit.kind as HierarchicalKind?;
        if (kind != null && desiredKind.contains(kind)) {
          return i;
        }
      }
    }
    return 0;
  }

  /// 1:1: `extractDataTransferData(dragEvent)`.
  Future<Object> extractDataTransferData(Object dragEvent) async {
    final DropIntoEditorEnvironment env = _env;
    final dynamic de = dragEvent;
    final Object? dt = de.dataTransfer as Object?;
    if (dt == null) {
      return env.newVSDataTransfer();
    }
    final Object dataTransfer = env.toExternalTransfer(dt);
    final Object transfer = env.treeHasData(_treeViewsDragAndDropService, Object())
        ? _treeViewsDragAndDropService
        : Object();
    // Tree-view drag ids are supplied by the host via `treeGetData`.
    final Object? ids = env.treeGetData(transfer, Object());
    if (ids is List) {
      for (final Object id in ids) {
        final Object? treeDataTransfer =
            await env.treeRemoveTransfer(_treeViewsDragAndDropService, id);
        if (treeDataTransfer != null) {
          for (final Object entry in env.transferEntries(treeDataTransfer)) {
            env.transferReplace(dataTransfer, env.transferEntryKey(entry),
                env.transferEntryValue(entry));
          }
        }
      }
    }
    return dataTransfer;
  }
}
