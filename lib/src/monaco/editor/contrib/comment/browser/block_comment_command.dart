// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/comment/browser/blockCommentCommand.ts
// @bfbf12b (207 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - Erased `ITextModel` / `IEditOperationBuilder` / `ICursorStateComputerData`
//     / `ILanguageConfigurationService` are local structural contracts read
//     via `as dynamic` where the ported concrete types are unavailable.
// ---------------------------------------------------------------------------

import '../../../../base/common/char_code.dart' show CharCode;
import '../../../common/core/edit_operation.dart'
    show EditOperation, ISingleEditOperation;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/core/selection.dart' show Selection;
/// Minimal `IEditOperationBuilder` surface used here.
abstract class IEditOperationBuilderForBlockComment {
  void addTrackedEditOperation(IRange range, String? text);
}

/// Minimal `ICursorStateComputerData` surface used here.
abstract class ICursorStateComputerDataForBlockComment {
  List<Object?> getInverseEditOperations();
}

/// Minimal `ITextModel` surface used here (erased in model.dart).
abstract class ITextModelForBlockComment {
  String getLineContent(int lineNumber);
  String getLanguageIdAtPosition(int lineNumber, int column);
  Object get tokenization;
}

/// Minimal `ILanguageConfigurationService` surface used here.
abstract class ILanguageConfigurationServiceForBlockComment {
  Object getLanguageConfiguration(String languageId);
}

/// 1:1: `export class BlockCommentCommand`
class BlockCommentCommand {
  BlockCommentCommand(
    this._selection,
    this._insertSpace,
    this.languageConfigurationService,
  ) : _usedEndToken = null;

  final Selection _selection;
  final bool _insertSpace;
  final ILanguageConfigurationServiceForBlockComment languageConfigurationService;
  String? _usedEndToken;

  static bool _haystackHasNeedleAtOffset(
      String haystack, String needle, int offset) {
    if (offset < 0) {
      return false;
    }
    final int needleLength = needle.length;
    final int haystackLength = haystack.length;
    if (offset + needleLength > haystackLength) {
      return false;
    }

    for (int i = 0; i < needleLength; i++) {
      final int codeA = haystack.codeUnitAt(offset + i);
      final int codeB = needle.codeUnitAt(i);

      if (codeA == codeB) {
        continue;
      }
      if (codeA >= CharCode.A && codeA <= CharCode.Z && codeA + 32 == codeB) {
        // codeA is upper-case variant of codeB
        continue;
      }
      if (codeB >= CharCode.A && codeB <= CharCode.Z && codeB + 32 == codeA) {
        // codeB is upper-case variant of codeA
        continue;
      }

      return false;
    }
    return true;
  }

  void _createOperationsForBlockComment(
    Range selection,
    String startToken,
    String endToken,
    bool insertSpace,
    ITextModelForBlockComment model,
    IEditOperationBuilderForBlockComment builder,
  ) {
    final int startLineNumber = selection.startLineNumber;
    final int startColumn = selection.startColumn;
    final int endLineNumber = selection.endLineNumber;
    final int endColumn = selection.endColumn;

    final String startLineText = model.getLineContent(startLineNumber);
    final String endLineText = model.getLineContent(endLineNumber);

    // 1:1: JS `String.indexOf`/`lastIndexOf` clamp the start position;
    // Dart throws on negative or out-of-range positions.
    int startSearch = startColumn - 1 + startToken.length;
    if (startSearch < 0) startSearch = 0;
    if (startSearch > startLineText.length) {
      startSearch = startLineText.length;
    }
    int endSearch = endColumn - 1 - endToken.length;
    if (endSearch < 0) endSearch = 0;
    if (endSearch > endLineText.length) endSearch = endLineText.length;
    int startTokenIndex = startLineText.lastIndexOf(startToken, startSearch);
    int endTokenIndex = endLineText.indexOf(endToken, endSearch);

    if (startTokenIndex != -1 && endTokenIndex != -1) {
      if (startLineNumber == endLineNumber) {
        final String lineBetweenTokens = startLineText.substring(
            startTokenIndex + startToken.length, endTokenIndex);

        if (lineBetweenTokens.indexOf(endToken) >= 0) {
          // force to add a block comment
          startTokenIndex = -1;
          endTokenIndex = -1;
        }
      } else {
        final String startLineAfterStartToken =
            startLineText.substring(startTokenIndex + startToken.length);
        final String endLineBeforeEndToken =
            endLineText.substring(0, endTokenIndex);

        if (startLineAfterStartToken.indexOf(endToken) >= 0 ||
            endLineBeforeEndToken.indexOf(endToken) >= 0) {
          // force to add a block comment
          startTokenIndex = -1;
          endTokenIndex = -1;
        }
      }
    }

    late final List<ISingleEditOperation> ops;

    if (startTokenIndex != -1 && endTokenIndex != -1) {
      // Consider spaces as part of the comment tokens
      if (insertSpace &&
          startTokenIndex + startToken.length < startLineText.length &&
          startLineText.codeUnitAt(startTokenIndex + startToken.length) ==
              CharCode.Space) {
        // Pretend the start token contains a trailing space
        startToken = startToken + ' ';
      }

      if (insertSpace &&
          endTokenIndex > 0 &&
          endLineText.codeUnitAt(endTokenIndex - 1) == CharCode.Space) {
        // Pretend the end token contains a leading space
        endToken = ' ' + endToken;
        endTokenIndex -= 1;
      }
      ops = BlockCommentCommand._createRemoveBlockCommentOperations(
          Range(
              startLineNumber,
              startTokenIndex + startToken.length + 1,
              endLineNumber,
              endTokenIndex + 1),
          startToken,
          endToken);
    } else {
      ops = BlockCommentCommand._createAddBlockCommentOperations(
          selection, startToken, endToken, _insertSpace);
      _usedEndToken = ops.length == 1 ? endToken : null;
    }

    for (final ISingleEditOperation op in ops) {
      builder.addTrackedEditOperation(op.range, op.text);
    }
  }

  /// Bridges for lineCommentCommand.ts, which reaches these source statics
  /// across the file boundary (TS `private` is compile-time only; Dart's
  /// leading underscore is library-private).
  static bool haystackHasNeedleAtOffset(
          String haystack, String needle, int offset) =>
      _haystackHasNeedleAtOffset(haystack, needle, offset);

  static List<ISingleEditOperation> createRemoveBlockCommentOperations(
          Range r, String startToken, String endToken) =>
      _createRemoveBlockCommentOperations(r, startToken, endToken);

  static List<ISingleEditOperation> createAddBlockCommentOperations(
          Range r, String startToken, String endToken, bool insertSpace) =>
      _createAddBlockCommentOperations(r, startToken, endToken, insertSpace);

  static List<ISingleEditOperation> _createRemoveBlockCommentOperations(
      Range r, String startToken, String endToken) {
    final List<ISingleEditOperation> res = <ISingleEditOperation>[];

    if (!r.isEmpty()) {
      // Remove block comment start
      res.add(EditOperation.delete(Range(
        r.startLineNumber,
        r.startColumn - startToken.length,
        r.startLineNumber,
        r.startColumn,
      )));

      // Remove block comment end
      res.add(EditOperation.delete(Range(
        r.endLineNumber,
        r.endColumn,
        r.endLineNumber,
        r.endColumn + endToken.length,
      )));
    } else {
      // Remove both continuously
      res.add(EditOperation.delete(Range(
        r.startLineNumber,
        r.startColumn - startToken.length,
        r.endLineNumber,
        r.endColumn + endToken.length,
      )));
    }

    return res;
  }

  static List<ISingleEditOperation> _createAddBlockCommentOperations(
      Range r, String startToken, String endToken, bool insertSpace) {
    final List<ISingleEditOperation> res = <ISingleEditOperation>[];

    if (!r.isEmpty()) {
      // Insert block comment start
      res.add(EditOperation.insert(
          Position(r.startLineNumber, r.startColumn),
          startToken + (insertSpace ? ' ' : '')));

      // Insert block comment end
      res.add(EditOperation.insert(
          Position(r.endLineNumber, r.endColumn),
          (insertSpace ? ' ' : '') + endToken));
    } else {
      // Insert both continuously
      res.add(EditOperation.replace(
          Range(r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn),
          startToken + '  ' + endToken));
    }

    return res;
  }

  void getEditOperations(Object model, Object builder) {
    final int startLineNumber = _selection.startLineNumber;
    final int startColumn = _selection.startColumn;

    (model as dynamic).tokenization.tokenizeIfCheap(startLineNumber);
    final String languageId = (model as dynamic)
        .getLanguageIdAtPosition(startLineNumber, startColumn) as String;
    final Object? config = (languageConfigurationService
        .getLanguageConfiguration(languageId) as dynamic).comments as Object?;
    if (config == null ||
        (config as dynamic).blockCommentStartToken == null ||
        (config as dynamic).blockCommentEndToken == null) {
      // Mode does not support block comments
      return;
    }

    _createOperationsForBlockComment(
      _selection,
      (config as dynamic).blockCommentStartToken as String,
      (config as dynamic).blockCommentEndToken as String,
      _insertSpace,
      model as ITextModelForBlockComment,
      builder as IEditOperationBuilderForBlockComment,
    );
  }

  Selection computeCursorState(Object model, Object helper) {
    final List<Object?> inverseEditOperations =
        (helper as dynamic).getInverseEditOperations() as List<Object?>;
    if (inverseEditOperations.length == 2) {
      final Object? startTokenEditOperation = inverseEditOperations[0];
      final Object? endTokenEditOperation = inverseEditOperations[1];

      return Selection(
        ((startTokenEditOperation as dynamic).range as Range).endLineNumber,
        ((startTokenEditOperation as dynamic).range as Range).endColumn,
        ((endTokenEditOperation as dynamic).range as Range).startLineNumber,
        ((endTokenEditOperation as dynamic).range as Range).startColumn,
      );
    } else {
      final Range srcRange = (inverseEditOperations[0] as dynamic).range as Range;
      final int deltaColumn =
          _usedEndToken != null ? -_usedEndToken!.length - 1 : 0;
      return Selection(
        srcRange.endLineNumber,
        srcRange.endColumn + deltaColumn,
        srcRange.endLineNumber,
        srcRange.endColumn + deltaColumn,
      );
    }
  }
}
