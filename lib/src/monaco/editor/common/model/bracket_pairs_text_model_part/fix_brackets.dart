// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/bracketPairsTextModelPart/
// fixBrackets.ts (85 lines). Translated 1:1.
//
// Adaptations: the `AstNode` hierarchy (ast.ts, pending) is represented by a
// single local carrier exposing the members read here; `ITokenizerSource` and
// the language configuration service are local carriers for headless replay.
// ---------------------------------------------------------------------------

import '../../languages/language_configuration_registry.dart'
    show ResolvedLanguageConfiguration;
import './bracketPairsTree/brackets.dart' show LanguageAgnosticBracketTokens;
import './bracketPairsTree/length.dart'
    show Length, lengthAdd, lengthGetColumnCountIfZeroLineCount, lengthZero;
import '../bracketPairsTextModelPart/bracketPairsTree/small_immutable_set.dart' show DenseKeyProvider;

/// 1:1: `const enum AstNodeKind` (ast.ts).
class AstNodeKind {
  static const int Text = 0;
  static const int Bracket = 1;
  static const int Pair = 2;
  static const int UnexpectedClosingBracket = 3;
  static const int List = 4;
}

/// 1:1: `AstNode` subset read by `processNode`.
class FixAstNode {
  FixAstNode(
    this.kind,
    this.length, {
    this.openingBracket,
    this.child,
    this.closingBracket,
    this.children = const <FixAstNode>[],
    this.languageId,
    this.bracketIds,
  });

  final int kind;
  final Length length;
  final FixAstNode? openingBracket;
  final FixAstNode? child;
  final FixAstNode? closingBracket;
  final List<FixAstNode> children;
  final String? languageId;
  final Object? bracketIds;
}

/// 1:1: erased `ILanguageConfigurationService`.
abstract class ILanguageConfigurationServiceForFix {
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId);
}

/// 1:1: `IViewLineTokens` subset (tokenizer.ts pending).
abstract class IViewLineTokensForFix {
  String getLineContent();
}

/// 1:1: `parseDocument` seam (parser.ts pending). Injected by replay/tests.
FixAstNode Function(Object tokenizer, List<Object> openingBrackets, Object? context, bool isInvalid) parseDocumentForFix =
    (Object tokenizer, List<Object> openingBrackets, Object? context, bool isInvalid) =>
        throw UnsupportedError('parseDocument is not ported yet');

/// 1:1: `export function fixBracketsInLine`.
String fixBracketsInLine(
  IViewLineTokensForFix tokens,
  ILanguageConfigurationServiceForFix languageConfigurationService,
) {
  final DenseKeyProvider<String> denseKeyProvider = DenseKeyProvider<String>();
  final LanguageAgnosticBracketTokens bracketTokens =
      LanguageAgnosticBracketTokens(denseKeyProvider, (String languageId) =>
          languageConfigurationService.getLanguageConfiguration(languageId));
  final Object tokenizer = StaticTokenizerSource(<IViewLineTokensForFix>[tokens]);
  // `TextBufferTokenizer` (tokenizer.ts) is not ported yet; the AST is supplied
  // by the same parser entry point and the carrier above keeps the source
  // surface 1:1.
  final FixAstNode node =
      parseDocumentForFix(tokenizer, <Object>[], null, true);

  final StringBuffer str = StringBuffer();
  final String line = tokens.getLineContent();

  void processNode(FixAstNode node, Length offset) {
    if (node.kind == AstNodeKind.Pair) {
      processNode(node.openingBracket!, offset);
      offset = lengthAdd(offset, node.openingBracket!.length);

      if (node.child != null) {
        processNode(node.child!, offset);
        offset = lengthAdd(offset, node.child!.length);
      }
      if (node.closingBracket != null) {
        processNode(node.closingBracket!, offset);
        offset = lengthAdd(offset, node.closingBracket!.length);
      } else {
        final Object singleLangBracketTokens = bracketTokens
            .getSingleLanguageBracketTokens(node.openingBracket!.languageId!);
        final String? closingTokenText =
            (singleLangBracketTokens as dynamic).findClosingTokenText(
                node.openingBracket!.bracketIds) as String?;
        str.write(closingTokenText);
      }
    } else if (node.kind == AstNodeKind.UnexpectedClosingBracket) {
      // remove the bracket
    } else if (node.kind == AstNodeKind.Text ||
        node.kind == AstNodeKind.Bracket) {
      str.write(line.substring(
        lengthGetColumnCountIfZeroLineCount(offset),
        lengthGetColumnCountIfZeroLineCount(lengthAdd(offset, node.length)),
      ));
    } else if (node.kind == AstNodeKind.List) {
      for (final FixAstNode child in node.children) {
        processNode(child, offset);
        offset = lengthAdd(offset, child.length);
      }
    }
  }

  processNode(node, lengthZero);

  return str.toString();
}

/// 1:1: `class StaticTokenizerSource implements ITokenizerSource`.
class StaticTokenizerSource {
  StaticTokenizerSource(this._lines);

  final List<IViewLineTokensForFix> _lines;

  String getValue() => _lines.map((IViewLineTokensForFix l) => l.getLineContent()).join('\n');
  int getLineCount() => _lines.length;
  int getLineLength(int lineNumber) => _lines[lineNumber - 1].getLineContent().length;

  Object get tokenization => <String, Object>{
        'getLineTokens': (int lineNumber) => _lines[lineNumber - 1],
      };
}
