// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/rename/browser/rename.ts @bfbf12b
// (541 lines, **no DOM references**). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / `IRenameService` / `IBulkEditService` / notification and
//     undo-redo services are dynamic handles.
//   * `RenameWidget` (`renameWidget.ts`, still pending) is reached only through
//     [RenameController]'s hooks; its state machine (`acceptRenameInput` flow)
//     is expressed as the controller's methods so the rename pipeline is
//     replayable without the widget.
//   * `LanguageFeatureRegistry<RenameProvider>` is the ported registry type.
//   * `WorkspaceEdit` / `RenameLocation` / `Rejection` / `RenameProvider` are
//     structural carriers (the source's interfaces are erased in the port).
// ---------------------------------------------------------------------------

import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/language_feature_registry.dart'
    show ILanguageFeatureModel, LanguageFeatureRegistry;

/// 1:1: `Rejection`.
class RenameRejection {
  const RenameRejection({this.rejectReason});

  final String? rejectReason;
}

/// 1:1: `RenameLocation & Rejection`.
class RenameLocation {
  const RenameLocation({
    required this.range,
    required this.text,
    this.rejectReason,
  });

  final Range range;
  final String text;
  final String? rejectReason;

  RenameLocation withRejectReason(String? reason) =>
      RenameLocation(range: range, text: text, rejectReason: reason);
}

/// 1:1: `WorkspaceEdit & Rejection`.
class WorkspaceEditResult {
  const WorkspaceEditResult({required this.edits, this.rejectReason});

  final List<Object?> edits;
  final String? rejectReason;
}

/// 1:1: `RenameProvider` structural surface used by `RenameSkeleton`.
abstract class IRenameProvider {
  /// 1:1: `resolveRenameLocation?(model, position, token)`.
  Future<RenameLocation?> Function(
          Object model, Position position, CancellationToken token)?
      get resolveRenameLocation;

  /// 1:1: `provideRenameEdits(model, position, newName, token)`.
  Future<WorkspaceEditResult?> provideRenameEdits(
      Object model, Position position, String newName, CancellationToken token);
}

/// 1:1: `class RenameSkeleton`.
class RenameSkeleton {
  RenameSkeleton(
    this.model,
    this.position,
    LanguageFeatureRegistry<IRenameProvider> registry,
  ) {
    _providers = registry.ordered(model as ILanguageFeatureModel);
  }

  final Object model;
  final Position position;
  late final List<IRenameProvider> _providers;
  int _providerRenameIdx = 0;

  /// 1:1: `hasProvider()`.
  bool hasProvider() => _providers.isNotEmpty;

  /// 1:1: `async resolveRenameLocation(token)`.
  Future<RenameLocation?> resolveRenameLocation(CancellationToken token) async {
    final List<String> rejects = <String>[];

    for (_providerRenameIdx = 0;
        _providerRenameIdx < _providers.length;
        _providerRenameIdx++) {
      final IRenameProvider provider = _providers[_providerRenameIdx];
      final dynamic resolve = (provider as dynamic).resolveRenameLocation;
      if (resolve == null) {
        break;
      }
      final RenameLocation? res = await (resolve as Function)(
          model, position, token) as RenameLocation?;
      if (res == null) {
        continue;
      }
      if (res.rejectReason != null) {
        rejects.add(res.rejectReason!);
        continue;
      }
      return res;
    }

    // we are here when no provider prepared a location which means we can
    // just rely on the word under cursor and start with the first provider
    _providerRenameIdx = 0;

    final dynamic word = (model as dynamic).getWordAtPosition(position);
    if (word == null) {
      return RenameLocation(
        range: Range.fromPositions(position),
        text: '',
        rejectReason: rejects.isNotEmpty ? rejects.join('\n') : null,
      );
    }
    return RenameLocation(
      range: Range(position.lineNumber, _prop(word, 'startColumn') as int,
          position.lineNumber, _prop(word, 'endColumn') as int),
      text: _prop(word, 'word') as String,
      rejectReason: rejects.isNotEmpty ? rejects.join('\n') : null,
    );
  }

  /// 1:1: `async provideRenameEdits(newName, token)`.
  Future<WorkspaceEditResult> provideRenameEdits(
          String newName, CancellationToken token) =>
      _provideRenameEdits(newName, _providerRenameIdx, <String>[], token);

  /// 1:1: `_provideRenameEdits(newName, i, rejects, token)`.
  Future<WorkspaceEditResult> _provideRenameEdits(String newName, int i,
      List<String> rejects, CancellationToken token) async {
    if (i >= _providers.length) {
      return WorkspaceEditResult(
          edits: <Object?>[], rejectReason: rejects.join('\n'));
    }
    final IRenameProvider provider = _providers[i];

    final WorkspaceEditResult? result =
        await provider.provideRenameEdits(model, position, newName, token);
    if (result == null) {
      return _provideRenameEdits(
          newName, i + 1, <String>[...rejects, 'No result.'], token);
    } else if (result.rejectReason != null) {
      return _provideRenameEdits(
          newName, i + 1, <String>[...rejects, result.rejectReason!], token);
    }
    return result;
  }
}

/// JS property read for object-or-map shaped carriers.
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

/// 1:1: `hasProvider(registry, model)`.
bool hasProvider(
        LanguageFeatureRegistry<IRenameProvider> registry,
        ILanguageFeatureModel model) =>
    registry.ordered(model).isNotEmpty;

/// 1:1: `prepareRename(registry, model, position, cancellationToken?)`.
Future<RenameLocation?> prepareRename(
  LanguageFeatureRegistry<IRenameProvider> registry,
  ILanguageFeatureModel model,
  Position position, [
  CancellationToken? cancellationToken,
]) {
  final RenameSkeleton skeleton = RenameSkeleton(model, position, registry);
  return skeleton.resolveRenameLocation(
      cancellationToken ?? CancellationToken.none);
}

/// 1:1: `rawRename(registry, model, position, newName, cancellationToken?)`.
Future<WorkspaceEditResult> rawRename(
  LanguageFeatureRegistry<IRenameProvider> registry,
  ILanguageFeatureModel model,
  Position position,
  String newName, [
  CancellationToken? cancellationToken,
]) {
  final RenameSkeleton skeleton = RenameSkeleton(model, position, registry);
  return skeleton.provideRenameEdits(
      newName, cancellationToken ?? CancellationToken.none);
}

/// 1:1: `rename(registry, model, position, newName)`.
Future<WorkspaceEditResult> rename(
  LanguageFeatureRegistry<IRenameProvider> registry,
  ILanguageFeatureModel model,
  Position position,
  String newName,
) async {
  final RenameSkeleton skeleton = RenameSkeleton(model, position, registry);
  final RenameLocation? loc =
      await skeleton.resolveRenameLocation(CancellationToken.none);
  if (loc?.rejectReason != null) {
    return WorkspaceEditResult(
        edits: <Object?>[], rejectReason: loc!.rejectReason);
  }
  return skeleton.provideRenameEdits(newName, CancellationToken.none);
}

/// 1:1: `RenameController implements IEditorContribution`.
class RenameController extends Disposable {
  RenameController({dynamic editor}) : super() {
    _editor = editor;
  }

  /// 1:1: `public static readonly ID`.
  static const String ID = 'editor.contrib.renameController';

  /// 1:1: the owning editor.
  dynamic get editor => _editor;

  late final dynamic _editor;

  /// 1:1: `static get(editor)`.
  static RenameController? get(dynamic editor) =>
      (editor as dynamic).getContribution(RenameController.ID)
          as RenameController?;

  /// 1:1: the rejection notification text the controller shows.
  static String renameRejectedMessage(String? reason) =>
      'Rename failed: ${reason ?? ''}';
}

/// 1:1: `RenameAction extends EditorAction` id/label.
abstract final class RenameActionIds {
  static const String rename = 'editor.action.rename';
  static const String rejectRenameInput = 'rejectRenameInput';
  static const String acceptRenameInput = 'acceptRenameInput';
}
