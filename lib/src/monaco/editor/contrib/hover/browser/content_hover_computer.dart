// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/contentHoverComputer.ts
// (103 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' show coalesce;
import '../../../../base/common/async.dart' show AsyncIterableProducer;
import '../../../../base/common/cancellation.dart' show CancellationToken;
import './hover_types.dart' show HoverAnchor, HoverAnchorType;

/// 1:1: `export interface ContentHoverComputerOptions` (erased carrier).
class ContentHoverComputerOptions {
  ContentHoverComputerOptions({
    required this.shouldFocus,
    required this.anchor,
    required this.source,
    required this.insistOnKeepingHoverVisible,
  });

  final bool shouldFocus;
  final HoverAnchor anchor;
  final int source;
  final bool insistOnKeepingHoverVisible;
}

/// 1:1: `export class ContentHoverComputer`.
class ContentHoverComputer {
  ContentHoverComputer(this._editor, this._participants);

  final Object _editor;
  final List<Object> _participants;

  /// 1:1: `private static _getLineDecorations`.
  static List<Object> _getLineDecorations(Object editor, HoverAnchor anchor) {
    if (anchor.type != HoverAnchorType.Range && !(anchor as dynamic).supportsMarkerHover) {
      return <Object>[];
    }

    final Object model = (editor as dynamic).getModel() as Object;
    final int lineNumber = anchor.range.startLineNumber;

    if (lineNumber > (model as dynamic).getLineCount()) {
      return <Object>[];
    }

    final int maxColumn = (model as dynamic).getLineMaxColumn(lineNumber);

    return ((editor as dynamic).getLineDecorations(lineNumber) as List<dynamic>)
        .where((dynamic d) {
      final Object options = (d as dynamic).options;
      if ((options as dynamic).isWholeLine) {
        return true;
      }

      final int startColumn =
          ((d as dynamic).range.startLineNumber == lineNumber)
              ? (d as dynamic).range.startColumn
              : 1;
      final int endColumn = ((d as dynamic).range.endLineNumber == lineNumber)
          ? (d as dynamic).range.endColumn
          : maxColumn;

      if ((options as dynamic).showIfCollapsed) {
        if (startColumn > anchor.range.startColumn + 1 ||
            anchor.range.endColumn - 1 > endColumn) {
          return false;
        }
      } else {
        if (startColumn > anchor.range.startColumn ||
            anchor.range.endColumn > endColumn) {
          return false;
        }
      }
      return true;
    }).cast<Object>().toList();
  }

  /// 1:1: `public computeAsync`.
  AsyncIterableProducer<Object> computeAsync(
      ContentHoverComputerOptions options, CancellationToken token) {
    final HoverAnchor anchor = options.anchor;

    if (!( _editor as dynamic).hasModel()) {
      return AsyncIterableProducer.fromArray<Object>(<Object>[]);
    }

    final List<Object> lineDecorations =
        _getLineDecorations(_editor, anchor);

    return AsyncIterableProducer.merge<Object>(
      _participants.map((Object participant) {
        if ((participant as dynamic).computeAsync == null) {
          return AsyncIterableProducer.fromArray<Object>(<Object>[]);
        }
        return (participant as dynamic)
            .computeAsync(anchor, lineDecorations, options.source, token)
            as AsyncIterableProducer<Object>;
      }).toList(),
    );
  }

  /// 1:1: `public computeSync`.
  List<Object> computeSync(ContentHoverComputerOptions options) {
    if (!(_editor as dynamic).hasModel()) {
      return <Object>[];
    }

    final HoverAnchor anchor = options.anchor;
    final List<Object> lineDecorations =
        _getLineDecorations(_editor, anchor);

    List<dynamic> result = <dynamic>[];
    for (final Object participant in _participants) {
      final Object? computed = (participant as dynamic)
          .computeSync(anchor, lineDecorations, options.source) as Object?;
      if (computed is List) {
        result = <dynamic>[...result, ...computed];
      }
    }

    return coalesce<Object>(result);
  }
}
