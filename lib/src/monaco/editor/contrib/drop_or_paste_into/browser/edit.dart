// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/drop_or_paste_into/browser/edit.ts
// (106 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/hierarchical_kind.dart' show HierarchicalKind;
import '../../../../base/common/uri.dart' show URI;
import '../../../browser/services/bulk_edit_service.dart'
    show ResourceTextEdit;
import '../../../common/core/range.dart' show Range;
import '../../snippet/browser/snippet_parser.dart' show SnippetParser;

/// 1:1: `DropYieldTo` subset.
class DropYieldToForEdit {
  DropYieldToForEdit({this.mimeType, this.kind});
  final String? mimeType;
  final HierarchicalKind? kind;
}

/// Alias retained for the newer port naming.
typedef DropYieldTo = DropYieldToForEdit;

/// 1:1: erased edit surface used by `sortEditsByYieldTo`.
abstract class IYieldToEdit {
  HierarchicalKind? get kind;
  String? get handledMimeType;
  List<DropYieldToForEdit>? get yieldTo;
}

/// 1:1: snippet insert-text carrier.
class SnippetInsertText {
  SnippetInsertText(this.snippet);
  final String snippet;
}

/// Test hook for cycle warnings.
void Function(Object node)? yieldToCycleWarn;

class CombinedWorkspaceEdit {
  CombinedWorkspaceEdit(this.edits);
  final List<Object> edits;
}

/// 1:1: `createCombinedWorkspaceEdit(uri, ranges, edit)`.
/// The four-argument form is retained for the earlier port's test carrier.
CombinedWorkspaceEdit createCombinedWorkspaceEdit(
  Object uri,
  List<Range> ranges,
  Object insertTextOrEdit, [
  List<Object?>? additionalEdits,
]) {
  dynamic insertText;
  dynamic additional;
  if (additionalEdits != null) {
    insertText = insertTextOrEdit;
    additional = <String, Object?>{'edits': additionalEdits};
  } else {
    final dynamic e = insertTextOrEdit;
    insertText = e.insertText;
    additional = e.additionalEdit;
  }
  final String text = insertText is String
      ? insertText
      : insertText.snippet as String;

  // If the edit insert text is empty, skip applying at each range
  if (text.isEmpty) {
    return CombinedWorkspaceEdit(additional == null
        ? <Object>[]
        : List<Object>.from(
            (additional is Map ? additional['edits'] : additional.edits) as List));
  }

  final URI resource = uri is URI ? uri : URI.parse(uri.toString());
  final List<Object> edits = <Object>[];
  for (final Range range in ranges) {
    final String textEditText = insertText is String
        ? '${SnippetParser.escape(insertText)}\$0'
        : insertText.snippet as String;
    if (additionalEdits != null) {
      edits.add(<String, Object?>{
        'resource': uri.toString(),
        'range': <Object>[
          range.startLineNumber,
          range.startColumn,
          range.endLineNumber,
          range.endColumn,
        ],
        'text': textEditText,
        'insertAsSnippet': true,
      });
    } else {
      edits.add(ResourceTextEdit(resource, <String, Object?>{
        'range': range,
        'text': textEditText,
        'insertAsSnippet': true,
      }));
    }
  }
  if (additional != null) {
    edits.addAll(List<Object>.from(
        (additional is Map ? additional['edits'] : additional.edits) as List));
  }
  return CombinedWorkspaceEdit(edits);
}

/// 1:1: `sortEditsByYieldTo(edits)`.
List<T> sortEditsByYieldTo<T extends Object>(List<T> edits) {
  bool yieldsTo(DropYieldToForEdit yTo, T other) {
    final dynamic o = other;
    if (yTo.mimeType != null) {
      return yTo.mimeType == o.handledMimeType;
    }
    final HierarchicalKind? kind = o.kind as HierarchicalKind?;
    return kind != null && yTo.kind!.contains(kind);
  }

  // Build list of nodes each node yields to
  final Map<T, List<T>> yieldsToMap = <T, List<T>>{};
  for (final T edit in edits) {
    final dynamic e = edit;
    final List<DropYieldToForEdit>? yieldTo =
        e.yieldTo as List<DropYieldToForEdit>?;
    if (yieldTo == null) continue;
    for (final DropYieldToForEdit yTo in yieldTo) {
      for (final T other in edits) {
        if (identical(other, edit)) continue;
        if (yieldsTo(yTo, other)) {
          final List<T> arr = yieldsToMap.putIfAbsent(edit, () => <T>[]);
          arr.add(other);
        }
      }
    }
  }

  if (yieldsToMap.isEmpty) {
    return List<T>.from(edits);
  }

  // Topological sort
  final Set<T> visited = <T>{};
  final List<T> tempStack = <T>[];

  List<T> visit(List<T> nodes) {
    if (nodes.isEmpty) return <T>[];
    final T node = nodes[0];
    if (tempStack.contains(node)) {
      final void Function(Object)? warn = yieldToCycleWarn;
      if (warn != null) {
        warn(node);
      } else {
        // ignore: avoid_print
        print('Yield to cycle detected $node');
      }
      return nodes;
    }
    if (visited.contains(node)) return visit(nodes.sublist(1));

    List<T> pre = <T>[];
    final List<T>? yTo = yieldsToMap[node];
    if (yTo != null) {
      tempStack.add(node);
      pre = visit(yTo);
      tempStack.removeLast();
    }
    visited.add(node);
    return <T>[...pre, node, ...visit(nodes.sublist(1))];
  }

  return visit(List<T>.from(edits));
}
