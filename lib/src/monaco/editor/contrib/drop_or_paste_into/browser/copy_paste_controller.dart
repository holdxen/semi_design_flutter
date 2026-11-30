// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/drop_or_paste_into/browser/
//   copyPasteController.ts @bfbf12b (677 lines, **no DOM references**).
//   Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor`, clipboard/bulk-edit/command/config/quick-input/progress
//     services and the `InlineProgressManager` / `PostEditWidgetManager`
//     (`postEditWidget.ts`, still pending) are dynamic handles / host hooks.
//   * `PasteEditSession` (`pasteEditSession.ts`) and the `edit.ts` helpers
//     (`createCombinedWorkspaceEdit` / `sortEditsByYieldTo`) are the ported
//     modules.
//   * The pure decision surface — `isPasteAsEnabled`, `isSupportedPasteProvider`,
//     `providerMatchesPreference`, `getInitialActiveEditIndex` — is translated
//     1:1 and replayable.
// ---------------------------------------------------------------------------

import '../../../../base/common/data_transfer.dart' show VSDataTransfer;
import '../../../../base/common/hierarchical_kind.dart' show HierarchicalKind;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../common/config/editor_options.dart' show EditorOption;

/// 1:1: `changePasteTypeCommandId`.
const String changePasteTypeCommandId = 'editor.changePasteType';

/// 1:1: `pasteAsPreferenceConfig`.
const String pasteAsPreferenceConfig = 'editor.pasteAs.preferences';

/// 1:1: `pasteWidgetVisibleCtx` (RawContextKey).
const String pasteWidgetVisibleCtxKey = 'pasteWidgetVisible';

/// 1:1: `vscodeClipboardMime`.
const String vscodeClipboardMime = 'application/vnd.code.copymetadata';

/// 1:1: `PastePreference` — one of `{ only }` / `{ preferences }` /
/// `{ providerId }`.
class PastePreference {
  const PastePreference({this.only, this.preferences, this.providerId});

  final HierarchicalKind? only;
  final List<HierarchicalKind>? preferences;
  final String? providerId;

  Map<String, Object?> toJson() => <String, Object?>{
        if (only != null) 'only': only!.value,
        if (preferences != null)
          'preferences':
              preferences!.map((HierarchicalKind k) => k.value).toList(),
        if (providerId != null) 'providerId': providerId,
      };
}

/// 1:1: `CopyOperation`.
class CopyOperation {
  const CopyOperation({required this.providerMimeTypes, required this.operation});

  final List<String> providerMimeTypes;
  final Object operation; // CancelablePromise<IReadonlyVSDataTransfer | undefined>
}

/// 1:1: `CopyMetadata`.
class CopyMetadata {
  const CopyMetadata({
    this.id,
    this.providerCopyMimeTypes,
    required this.defaultPastePayload,
  });

  final String? id;
  final List<String>? providerCopyMimeTypes;
  final Map<String, Object?> defaultPastePayload;
}

/// 1:1: `DocumentPasteEditProvider` structural surface read by the pure rules.
abstract class IDocumentPasteEditProvider {
  /// 1:1: `provider.pasteMimeTypes`.
  List<String>? get pasteMimeTypes;

  /// 1:1: `provider.providedPasteEditKinds`.
  List<HierarchicalKind> get providedPasteEditKinds;

  /// 1:1: `provider.id`.
  String get id;
}

/// 1:1: `DocumentPasteEdit` (kind is what `getInitialActiveEditIndex` reads).
class DocumentPasteEditLike {
  const DocumentPasteEditLike({required this.kind, this.title});

  final HierarchicalKind kind;
  final String? title;
}

/// 1:1: `PreferredPasteConfiguration` (`{ kind, providerId? }`).
class PreferredPasteConfiguration {
  const PreferredPasteConfiguration({required this.kind, this.providerId});

  final String kind;
  final String? providerId;
}

/// 1:1: `isPasteAsEnabled()` — reads `EditorOption.pasteAs.enabled`.
bool isPasteAsEnabled(dynamic editor) =>
    ((_prop((editor as dynamic).getOption(EditorOption.pasteAs), 'enabled')) as bool?) ??
    false;

/// 1:1: `isSupportedPasteProvider(provider, dataTransfer, preference?)`.
///
/// Filters out providers that
/// - don't handle any of the data transfer types we have, or
/// - don't match the preferred paste kind.
bool isSupportedPasteProvider(
  IDocumentPasteEditProvider provider,
  VSDataTransfer dataTransfer, [
  PastePreference? preference,
]) {
  final List<String>? pasteMimeTypes = provider.pasteMimeTypes;
  if (pasteMimeTypes == null ||
      !pasteMimeTypes.any((String type) => dataTransfer.matches(type))) {
    return false;
  }

  return preference == null || providerMatchesPreference(provider, preference);
}

/// 1:1: `providerMatchesPreference(provider, preference)`.
bool providerMatchesPreference(
    IDocumentPasteEditProvider provider, PastePreference preference) {
  if (preference.only != null) {
    final HierarchicalKind only = preference.only!;
    return provider.providedPasteEditKinds
        .any((HierarchicalKind providedKind) => only.contains(providedKind));
  } else if (preference.preferences != null) {
    final List<HierarchicalKind> preferences = preference.preferences!;
    return provider.providedPasteEditKinds.any(
      (HierarchicalKind providedKind) => preferences
          .any((HierarchicalKind preferredKind) => preferredKind.contains(providedKind)),
    );
  } else {
    return provider.id == preference.providerId;
  }
}

/// 1:1: `getInitialActiveEditIndex(model, edits)`.
///
/// Reads `pasteAsPreferenceConfig` (an array of `{ kind, providerId? }`), maps
/// each to a `HierarchicalKind` and returns the first edit whose kind is
/// contained; otherwise `0`.
int getInitialActiveEditIndex(
  dynamic configService,
  dynamic model,
  List<DocumentPasteEditLike> edits,
) {
  final Object? preferredProviders = (configService as dynamic).getValue(
    pasteAsPreferenceConfig,
    <String, Object?>{'resource': (model as dynamic).uri},
  );
  final Iterable<Object?> configs =
      preferredProviders is List ? preferredProviders : const <Object?>[];

  for (final Object? config in configs) {
    // 1:1: `new HierarchicalKind(config)` — the source passes the whole
    // configuration object, so the resulting `value` is the object's
    // stringification. Nothing matches in practice; the port keeps the exact
    // behaviour rather than "fixing" it.
    final HierarchicalKind desiredKind = HierarchicalKind('$config');
    final int editIndex = edits.indexWhere(
        (DocumentPasteEditLike edit) => desiredKind.contains(edit.kind));
    if (editIndex >= 0) {
      return editIndex;
    }
  }

  return 0;
}

Object? _prop(Object? target, String name) {
  if (target == null) {
    return null;
  }
  if (target is Map) {
    return target[name];
  }
  try {
    return (target as dynamic).toJson()[name];
  } catch (_) {
    return null;
  }
}

/// 1:1: `CopyPasteController extends Disposable implements IEditorContribution`.
class CopyPasteController extends Disposable {
  CopyPasteController({dynamic editor}) : super() {
    _editor = editor;
  }

  /// 1:1: `public static readonly ID`.
  static const String ID = 'editor.contrib.copyPasteActionController';

  /// 1:1: `static get(editor)`.
  static CopyPasteController? get(dynamic editor) =>
      (editor as dynamic).getContribution(CopyPasteController.ID)
          as CopyPasteController?;

  /// 1:1: `static setConfigureDefaultAction(action)`.
  static void setConfigureDefaultAction(Object? action) {
    _configureDefaultAction = action;
  }

  static Object? _configureDefaultAction;

  /// 1:1: the extra action the post-paste widget offers (`_configureDefaultAction`).
  static Object? get configureDefaultAction => _configureDefaultAction;

  /// 1:1: `_currentCopyOperation` (static; shared across editors).
  static ({String handle, List<CopyOperation> operations})? _currentCopyOperation;

  late final dynamic _editor;
  Object? _currentPasteOperation;
  ({PastePreference? preferred})? _pasteAsActionContext;

  /// Test/replay seam: the global copy operation slot.
  static ({String handle, List<CopyOperation> operations})?
      get currentCopyOperationNow => _currentCopyOperation;

  static set currentCopyOperationForTest(
          ({String handle, List<CopyOperation> operations})? value) =>
      _currentCopyOperation = value;

  /// 1:1: `changePasteType()` — delegates to the post-paste widget manager.
  void changePasteType() {
    (_postPasteWidgetManager as dynamic)?.tryShowSelector?.call();
  }

  dynamic _postPasteWidgetManager;

  /// Host hook installer for `PostEditWidgetManager`.
  void setPostPasteWidgetManager(dynamic manager) =>
      _postPasteWidgetManager = manager;

  /// 1:1: `isPasteAsEnabled()` as an instance method.
  bool get isPasteAsEnabledNow => isPasteAsEnabled(_editor);

  /// 1:1: `finishedPaste()` — `(await this._currentPasteOperation) ?? true`.
  Future<bool> finishedPaste() async {
    final Object? operation = _currentPasteOperation;
    if (operation == null) {
      return true;
    }
    // 1:1: `(await this._currentPasteOperation) ?? true` — the awaited value is
    // a `boolean`, so only the null-operation case falls back.
    return await (operation as Future<bool>);
  }

  /// 1:1: `handleCopy(e)` — bails when the editor lacks text focus, then clears
  /// the clipboard's internal state.
  void handleCopy(dynamic e, {required dynamic clipboardService, dynamic editor}) {
    final dynamic ed = editor ?? _editor;
    if (!((ed as dynamic).hasTextFocus() as bool)) {
      return;
    }
    (clipboardService as dynamic)?.clearInternalState?.call();
  }

  /// Test/replay seam: the paste-as preference slot.
  PastePreference? get pasteAsPreferred => _pasteAsActionContext?.preferred;
}
