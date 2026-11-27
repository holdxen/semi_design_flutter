// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/services/bulkEditService.ts @bfbf12b
// (127 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased interfaces (`IWorkspaceTextEdit`, `IWorkspaceFileEdit`,
// `WorkspaceEditMetadata`, `WorkspaceFileEditOptions`, `WorkspaceEdit`) are
// local structural carriers; `IBulkEditService` decorator is a String id.
// ---------------------------------------------------------------------------

import '../../../base/common/lifecycle.dart' show IDisposable;
import '../../../base/common/uri.dart' show URI;
import '../../../platform/instantiation/common/instantiation.dart'
    show createDecorator;
import '../../common/languages.dart' show TextEdit;

/// 1:1: `WorkspaceEditMetadata` (erased interface).
class WorkspaceEditMetadata {
  WorkspaceEditMetadata({this.needsConfirmation, this.isPreferred, this.label});

  final bool? needsConfirmation;
  final bool? isPreferred;
  final String? label;
}

/// 1:1: `WorkspaceFileEditOptions` (erased interface).
class WorkspaceFileEditOptions {
  WorkspaceFileEditOptions({
    this.overwrite,
    this.ignoreIfExists,
    this.maxSize,
    this.copy,
    this.folder,
    this.skipTrashBin,
  });

  final bool? overwrite;
  final bool? ignoreIfExists;
  final int? maxSize;
  final bool? copy;
  final bool? folder;
  final bool? skipTrashBin;
}

/// 1:1: `IWorkspaceTextEdit` (erased interface).
abstract class IWorkspaceTextEdit {
  URI get resource;
  Object get textEdit;
  int? get versionId;
  WorkspaceEditMetadata? get metadata;
}

/// 1:1: `IWorkspaceFileEdit` (erased interface).
abstract class IWorkspaceFileEdit {
  URI? get oldResource;
  URI? get newResource;
  WorkspaceFileEditOptions? get options;
  WorkspaceEditMetadata? get metadata;
}

/// 1:1: `WorkspaceEdit` (erased interface).
abstract class IWorkspaceEdit {
  List<Object?> get edits;
}

/// 1:1: `IBulkEditPreviewHandler` typedef.
typedef IBulkEditPreviewHandler = Future<List<ResourceEdit>> Function(
    List<ResourceEdit> edits, [Object? options]);

/// 1:1: `IBulkEditOptions` (erased interface).
class IBulkEditOptions {
  IBulkEditOptions({
    this.showPreview,
    this.label,
    this.code,
  });

  final bool? showPreview;
  final String? label;
  final String? code;
}

/// 1:1: `IBulkEditResult` (erased interface).
class IBulkEditResult {
  IBulkEditResult({required this.ariaSummary, required this.isApplied});

  final String ariaSummary;
  final bool isApplied;
}

/// 1:1: `export const IBulkEditService`
final Object IBulkEditService = createDecorator<Object>('IWorkspaceEditService');

/// 1:1: `export class ResourceEdit`
class ResourceEdit {
  ResourceEdit([this.metadata]);

  final WorkspaceEditMetadata? metadata;

  static List<ResourceEdit> convert(Object edit) {
    final List<dynamic> edits = (edit as dynamic).edits as List<dynamic>;
    return edits.map((dynamic e) {
      if (ResourceTextEdit.isCandidate(e)) {
        return ResourceTextEdit.lift(e);
      }

      if (ResourceFileEdit.isCandidate(e)) {
        return ResourceFileEdit.lift(e);
      }
      throw StateError('Unsupported edit');
    }).toList();
  }
}

/// 1:1: `export class ResourceTextEdit`
class ResourceTextEdit extends ResourceEdit {
  ResourceTextEdit(
    this.resource,
    this.textEdit, [
    this.versionId,
    WorkspaceEditMetadata? metadata,
  ]) : super(metadata);

  final URI resource;
  final Object textEdit;
  final int? versionId;

  static bool isCandidate(Object? candidate) {
    if (candidate is ResourceTextEdit) {
      return true;
    }
    return _read(candidate, 'resource') is URI &&
        _read(candidate, 'textEdit') != null;
  }

  static ResourceTextEdit lift(Object edit) {
    if (edit is ResourceTextEdit) {
      return edit;
    }
    return ResourceTextEdit(
        _read(edit, 'resource') as URI,
        _read(edit, 'textEdit') as Object,
        _optional<int>(edit, 'versionId'),
        _optional<WorkspaceEditMetadata>(edit, 'metadata'));
  }
}

/// 1:1: `export class ResourceFileEdit`
class ResourceFileEdit extends ResourceEdit {
  ResourceFileEdit(
    this.oldResource,
    this.newResource, [
    WorkspaceFileEditOptions? options,
    WorkspaceEditMetadata? metadata,
  ])  : options = options ?? WorkspaceFileEditOptions(),
        super(metadata);

  final URI? oldResource;
  final URI? newResource;
  final WorkspaceFileEditOptions options;

  static bool isCandidate(Object? candidate) {
    if (candidate is ResourceFileEdit) {
      return true;
    } else {
      return _read(candidate, 'newResource') != null ||
          _read(candidate, 'oldResource') != null;
    }
  }

  static ResourceFileEdit lift(Object edit) {
    if (edit is ResourceFileEdit) {
      return edit;
    }
    return ResourceFileEdit(
      _optional<URI>(edit, 'oldResource'),
      _optional<URI>(edit, 'newResource'),
      _optional<WorkspaceFileEditOptions>(edit, 'options'),
      _optional<WorkspaceEditMetadata>(edit, 'metadata'),
    );
  }
}

/// JS missing property access yields `undefined`; Dart throws. Bridge that for
/// the optional fields read by `lift`.
Object? _read(Object? edit, String key) {
  if (edit == null) return null;
  if (edit is Map) return edit[key];
  try {
    return (edit as dynamic).noSuchMethod(Invocation.getter(Symbol(key)));
  } catch (_) {
    // Try ordinary dynamic access (works for typed carriers).
    try {
      switch (key) {
        case 'resource':
          return (edit as dynamic).resource;
        case 'textEdit':
          return (edit as dynamic).textEdit;
        case 'oldResource':
          return (edit as dynamic).oldResource;
        case 'newResource':
          return (edit as dynamic).newResource;
        case 'versionId':
          return (edit as dynamic).versionId;
        case 'options':
          return (edit as dynamic).options;
        case 'metadata':
          return (edit as dynamic).metadata;
        default:
          return null;
      }
    } catch (_) {
      return null;
    }
  }
}

T? _optional<T>(Object edit, String name) {
  final Object? value = _read(edit, name);
  return value is T ? value : null;
}

/// 1:1: `interface IBulkEditService` (erased carrier).
abstract class IBulkEditServiceType {
  bool hasPreviewHandler();
  IDisposable setPreviewHandler(IBulkEditPreviewHandler handler);
  Future<IBulkEditResult> apply(Object edit, [Object? options]);
}
