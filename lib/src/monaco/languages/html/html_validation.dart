// HTML validation (a documented extension: upstream HTML has none).
//
// Upstream evidence (`vscode-html-languageservice@5.2.0` and VS Code HEAD
// bfbf12b35b9):
//   * the language service exposes **no** `doValidation`;
//   * VS Code `extensions/html-language-features/server/src/modes/htmlMode.ts`
//     implements no `doValidation` (only the embedded `cssMode`/`javascriptMode`
//     validate), and `extensions/html-language-features/server/src/utils/
//     validation.ts` only debounces whatever a mode returns;
//   * Monaco's HTML worker likewise has no validation method.
// The `diagnostics` entry in Monaco's HTML `ModeConfiguration` is therefore
// dead configuration. This file is a Dart-only extension kept small and
// deterministic so the task's "unclosed/mismatched tags" requirement can be
// satisfied without pretending upstream parity:
//
//   * scanner diagnostics reuse the upstream scanner's own token error
//     messages (`Tag name must directly follow the open bracket.`, `End tag
//     name expected.`, `Closing bracket expected.`, `Start tag name expected.`,
//     `Closing bracket missing.`, `Unexpected character in tag.`); those exact
//     strings are recorded in the reference capture
//     (`scanner[].tokens[].error`). They are warnings.
//   * structural diagnostics are derived from the upstream `HtmlDocument` tree:
//       - `html-unclosed-start-tag`  start tag without a closing `>` (parser
//         left `startTagEnd == null`);
//       - `html-missing-end-tag`     element still open at EOF (`closed ==
//         false`, `end == text.length`);
//       - `html-mismatched-end-tag`  element force-closed by a non-matching
//         ancestor end tag (`closed == false`, `end == ancestor.endTagStart`);
//       - `html-unexpected-end-tag`  end tag that no node matched (and whose
//         name is not a void element);
//     all are errors.
//
// Severities use [HtmlDiagnosticSeverity]; marker conversion lives in
// `html_provider_bindings.dart` so this file stays free of `MarkerService`.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import '../../textbuffer/range.dart';
import 'html_data.dart';
import 'html_parser.dart';
import 'html_scanner.dart';
import 'html_text_document.dart';

/// Diagnostic severities (same numeric values as `MarkerSeverity`).
enum HtmlDiagnosticSeverity {
  hint(1),
  info(2),
  warning(4),
  error(8);

  const HtmlDiagnosticSeverity(this.value);

  final int value;
}

/// One HTML diagnostic (1-based `Range`, upstream-style string code).
class HtmlDiagnostic {
  const HtmlDiagnostic({
    required this.range,
    required this.severity,
    required this.message,
    required this.code,
    this.source = 'html',
  });

  final Range range;
  final HtmlDiagnosticSeverity severity;
  final String message;

  /// Stable diagnostic code (`html-missing-end-tag`, ...). These are Dart
  /// extensions, not upstream codes (upstream HTML has no diagnostics).
  final String code;

  final String source;

  @override
  String toString() =>
      'HtmlDiagnostic($code, ${severity.name}, '
      '${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn}, $message)';
}

/// Validation options.
class HtmlValidationOptions {
  const HtmlValidationOptions({
    this.validate = true,
    this.scanErrors = true,
    this.structureErrors = true,
    this.maxNumberOfProblems = 1000,
  });

  /// Whether validation runs at all.
  final bool validate;

  /// Whether scanner token errors become diagnostics.
  final bool scanErrors;

  /// Whether the parser-tree structure rules run.
  final bool structureErrors;

  /// Upper bound on reported diagnostics (like upstream server
  /// `maxNumberOfProblems` defaults elsewhere; upstream HTML never reports).
  final int maxNumberOfProblems;
}

/// The scanner error messages (upstream untranslated l10n strings) with the
/// diagnostic codes assigned to them.
const Map<String, String> _scanErrorCodes = <String, String>{
  'Tag name must directly follow the open bracket.': 'html-tag-name-must-follow-bracket',
  'End tag name expected.': 'html-end-tag-name-expected',
  'Closing bracket expected.': 'html-closing-bracket-expected',
  'Start tag name expected.': 'html-start-tag-name-expected',
  'Closing bracket missing.': 'html-closing-bracket-missing',
  'Unexpected character in tag.': 'html-unexpected-character-in-tag',
};

/// HTML validation entry point.
class HtmlValidator {
  const HtmlValidator._();

  /// Validates [text] using the upstream parser tree plus the rules documented
  /// in the file header.
  static List<HtmlDiagnostic> validate(
    String text, {
    HtmlData data = HtmlData.defaults,
    HtmlValidationOptions options = const HtmlValidationOptions(),
    HtmlDocument? parsed,
    HtmlTextDocument? document,
  }) {
    if (!options.validate) return const <HtmlDiagnostic>[];
    final HtmlTextDocument textDocument = document ?? HtmlTextDocument(text);
    final HtmlDocument htmlDocument =
        parsed ?? HtmlParser(data: data).parseDocument(textDocument);
    final List<HtmlDiagnostic> diagnostics = <HtmlDiagnostic>[];

    Range rangeFor(int start, int end) {
      final int safeStart = start < 0 ? 0 : start;
      final int safeEnd = end < safeStart ? safeStart : end;
      return Range(
        textDocument.positionAt(safeStart).lineNumber,
        textDocument.positionAt(safeStart).column,
        textDocument.positionAt(safeEnd).lineNumber,
        textDocument.positionAt(safeEnd).column,
      );
    }

    if (options.scanErrors) {
      final HtmlScanner scanner = HtmlScanner.create(
        text,
        emitPseudoCloseTags: true,
      );
      HtmlTokenType token = scanner.scan();
      while (token != HtmlTokenType.eos) {
        final String? error = scanner.getTokenError();
        if (error != null) {
          final String code = _scanErrorCodes[error] ?? 'html-scanner-error';
          diagnostics.add(
            HtmlDiagnostic(
              range: rangeFor(scanner.getTokenOffset(), scanner.getTokenEnd()),
              severity: HtmlDiagnosticSeverity.warning,
              message: error,
              code: code,
            ),
          );
        }
        if (diagnostics.length >= options.maxNumberOfProblems) break;
        token = scanner.scan();
      }
    }

    if (options.structureErrors) {
      final Set<int> matchedEndTags = <int>{};
      final List<HtmlNode> nodes = htmlDocument.nodes;
      for (final HtmlNode node in nodes) {
        if (node.endTagStart != null) matchedEndTags.add(node.endTagStart!);
      }
      for (final HtmlNode node in nodes) {
        final String? tag = node.tag;
        if (tag == null) continue;
        if (node.startTagEnd == null) {
          diagnostics.add(
            HtmlDiagnostic(
              range: rangeFor(node.start, node.start + tag.length + 1),
              severity: HtmlDiagnosticSeverity.error,
              message: "Start tag '<$tag>' is not closed with '>'.",
              code: 'html-unclosed-start-tag',
            ),
          );
          continue;
        }
        if (!node.closed) {
          if (node.end >= text.length) {
            diagnostics.add(
              HtmlDiagnostic(
                range: rangeFor(node.start, node.start + tag.length + 1),
                severity: HtmlDiagnosticSeverity.error,
                message: "Missing end tag for '<$tag>'.",
                code: 'html-missing-end-tag',
              ),
            );
          } else {
            HtmlNode? closer;
            HtmlNode? cursor = node.parent;
            while (cursor != null) {
              if (cursor.endTagStart == node.end) {
                closer = cursor;
                break;
              }
              cursor = cursor.parent;
            }
            if (closer != null && closer.tag != null) {
              final String endTag = '</${closer.tag}>';
              diagnostics.add(
                HtmlDiagnostic(
                  range: rangeFor(
                    closer.endTagStart!,
                    closer.endTagStart! + 2 + closer.tag!.length,
                  ),
                  severity: HtmlDiagnosticSeverity.error,
                  message: "End tag '$endTag' does not match open '<$tag>'.",
                  code: 'html-mismatched-end-tag',
                ),
              );
            }
          }
        }
      }
      // Stray end tags: collect the end-tag token triples and compare their
      // `EndTagOpen` offsets with the node-recorded ones.
      final HtmlScanner scanner = HtmlScanner.create(text);
      HtmlTokenType token = scanner.scan();
      int? endTagOpenOffset;
      String? endTagName;
      while (token != HtmlTokenType.eos) {
        switch (token) {
          case HtmlTokenType.endTagOpen:
            endTagOpenOffset = scanner.getTokenOffset();
            endTagName = null;
          case HtmlTokenType.endTag:
            endTagName = scanner.getTokenText();
          case HtmlTokenType.endTagClose:
            final int? openOffset = endTagOpenOffset;
            final String? name = endTagName;
            if (openOffset != null &&
                !matchedEndTags.contains(openOffset) &&
                !(name != null && data.isVoidElement(name))) {
              final int nameStart = openOffset + 2;
              final int nameEnd =
                  name == null ? scanner.getTokenEnd() : nameStart + name.length;
              diagnostics.add(
                HtmlDiagnostic(
                  range: rangeFor(nameStart, nameEnd),
                  severity: HtmlDiagnosticSeverity.error,
                  message: name == null
                      ? 'Unexpected end tag.'
                      : "Unexpected end tag '</$name>'.",
                  code: 'html-unexpected-end-tag',
                ),
              );
            }
            endTagOpenOffset = null;
            endTagName = null;
          default:
            break;
        }
        if (diagnostics.length >= options.maxNumberOfProblems) break;
        token = scanner.scan();
      }
    }

    diagnostics.sort((HtmlDiagnostic a, HtmlDiagnostic b) {
      final int byLine = a.range.startLineNumber.compareTo(
        b.range.startLineNumber,
      );
      if (byLine != 0) return byLine;
      final int byColumn = a.range.startColumn.compareTo(b.range.startColumn);
      if (byColumn != 0) return byColumn;
      return a.code.compareTo(b.code);
    });
    if (diagnostics.length > options.maxNumberOfProblems) {
      return diagnostics.sublist(0, options.maxNumberOfProblems);
    }
    return diagnostics;
  }
}
