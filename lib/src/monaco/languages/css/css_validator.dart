// CSS validation: lexical errors + parse errors + upstream lint rules.
//
// Mirrors the pipeline of `vscode-css-languageservice`'s `CSSValidation`
// (`services/cssValidation.js`): `ParseErrorCollector` entries first, then
// `LintVisitor` entries. Coverage and deviations are documented in
// `css_diagnostics.dart`; the important details:
//
//   * lexical errors (unclosed `/*` comment, unterminated string) are this
//     slice's extensions — upstream silently tolerates them. Parse errors at
//     or after an unclosed token are suppressed so the lexical error does not
//     cascade;
//   * parse errors keep upstream codes/messages/token ranges; missing
//     semicolons between declarations are reported at the next property
//     (`css-semicolonexpected`) as a documented extension over upstream's
//     error recovery;
//   * invalid hex-color values are reported as `css-invalidvalue` at the token
//     (upstream reports `css-propertyvalueexpected` plus recovery errors);
//   * implemented lint rules: `emptyRules`, `duplicateProperties`,
//     `unknownProperties`, `unknownAtRules`,
//     `unknownVendorSpecificProperties` (default ignore);
//   * lint order follows the AST pre-order walk (`visitRuleSet` emits
//     emptyRules, duplicate warnings, then unknown-property warnings).
//
// Pure Dart: `CssParseResult`, `CssDiagnosticsOptions`, `MarkerSeverity`,
// `Range`; no Flutter, no controller, no `Document`.

import '../../language/marker_service.dart';
import '../../textbuffer/range.dart';
import 'css_data.dart';
import 'css_diagnostics.dart';
import 'css_parser.dart';
import 'css_scanner.dart';
import 'css_text_document.dart';

/// Severity helper shared with the language service.
MarkerSeverity _severityFor(CssLintSeverity severity) {
  switch (severity) {
    case CssLintSeverity.error:
      return MarkerSeverity.error;
    case CssLintSeverity.warning:
      return MarkerSeverity.warning;
    case CssLintSeverity.ignore:
      return MarkerSeverity.error;
  }
}

final Set<String> _knownProperties = cssKnownPropertyNames
    .map((String name) => name.toLowerCase())
    .toSet();

class CssValidator {
  const CssValidator._();

  /// Validates [parseResult] under [options] and returns diagnostics in
  /// upstream order (parse errors first, then lint entries).
  static List<CssDiagnostic> validate(
    CssParseResult parseResult, {
    CssDiagnosticsOptions options = const CssDiagnosticsOptions(),
  }) {
    if (!options.validate) return <CssDiagnostic>[];
    final CssTextDocument document = parseResult.document;

    Range rangeOf(int start, int end) {
      final int clampedStart = start < 0 ? 0 : start;
      final int clampedEnd = end < clampedStart ? clampedStart : end;
      final startPosition = document.positionAt(clampedStart);
      final endPosition = document.positionAt(clampedEnd);
      return Range(
        startPosition.lineNumber,
        startPosition.column,
        endPosition.lineNumber,
        endPosition.column,
      );
    }

    final List<CssDiagnostic> diagnostics = <CssDiagnostic>[];

    // 1. Lexical errors (extensions).
    int lexicalErrorStart = -1;
    for (final CssScanIssue issue in parseResult.scanIssues) {
      final String code = issue.code == CssScanIssueCode.unclosedComment
          ? CssErrorCode.unclosedComment
          : CssErrorCode.unclosedString;
      diagnostics.add(
        CssDiagnostic(
          range: rangeOf(issue.start, issue.end),
          severity: MarkerSeverity.error,
          message: issue.message,
          code: code,
          source: 'css',
        ),
      );
      if (lexicalErrorStart < 0 || issue.start < lexicalErrorStart) {
        lexicalErrorStart = issue.start;
      }
    }

    // 2. Parse errors (suppressing cascades after an unclosed token).
    for (final CssParseError error in parseResult.parseErrors) {
      if (lexicalErrorStart >= 0 && error.start >= lexicalErrorStart) {
        continue;
      }
      diagnostics.add(
        CssDiagnostic(
          range: rangeOf(error.start, error.end),
          severity: MarkerSeverity.error,
          message: error.message,
          code: error.code,
          source: 'css',
        ),
      );
    }

    // 3. Lint entries (AST pre-order).
    final CssLintOptions lint = options.lint;
    parseResult.stylesheet.walk((CssNode node) {
      if (node is CssAtRule) {
        if (node.kind == CssAtRuleKind.unknown &&
            lint.unknownAtRules != CssLintSeverity.ignore) {
          final int atEnd = node.start + 1 + node.name.length;
          diagnostics.add(
            CssDiagnostic(
              range: rangeOf(node.start, atEnd),
              severity: _severityFor(lint.unknownAtRules),
              message: 'Unknown at rule @${node.name}',
              code: CssErrorCode.unknownAtRules,
              source: 'css',
            ),
          );
        }
        return;
      }
      if (node is CssRuleSet) {
        _lintRuleSet(node, parseResult, lint, rangeOf, diagnostics);
      }
    });
    return diagnostics;
  }

  static void _lintRuleSet(
    CssRuleSet rule,
    CssParseResult parseResult,
    CssLintOptions lint,
    Range Function(int start, int end) rangeOf,
    List<CssDiagnostic> diagnostics,
  ) {
    final CssDeclarations? declarations = rule.declarations;
    if (declarations == null) return;

    // emptyRules: upstream marks the selectors node when the body has no
    // children (declarations, nested rules or nested at-rules all count).
    if (lint.emptyRules != CssLintSeverity.ignore &&
        declarations.children.isEmpty) {
      final CssSelectorList? selectors = rule.selectorList;
      if (selectors != null) {
        diagnostics.add(
          CssDiagnostic(
            range: rangeOf(selectors.start, selectors.end),
            severity: _severityFor(lint.emptyRules),
            message: 'Do not use empty rulesets',
            code: CssErrorCode.emptyRules,
            source: 'css',
          ),
        );
      }
    }

    final List<CssDeclaration> propertyTable = declarations.children
        .whereType<CssDeclaration>()
        .toList(growable: false);
    if (propertyTable.isEmpty) return;

    // duplicateProperties: upstream's pair-wise algorithm. Each declaration is
    // reported once for every other declaration with the same (lower-cased)
    // property name whose value does not start with `-`; `background` is
    // exempt.
    if (lint.duplicateProperties != CssLintSeverity.ignore) {
      for (final CssDeclaration element in propertyTable) {
        if (element.fullPropertyName == 'background') continue;
        final CssValueExpression? value = element.value;
        if (value == null || _startsWithDash(parseResult.text, value.start)) {
          continue;
        }
        final List<CssDeclaration> same = propertyTable
            .where(
              (CssDeclaration d) =>
                  d.fullPropertyName == element.fullPropertyName,
            )
            .toList(growable: false);
        if (same.length <= 1) continue;
        for (final CssDeclaration other in same) {
          if (identical(other, element)) continue;
          final CssValueExpression? otherValue = other.value;
          if (otherValue == null ||
              _startsWithDash(parseResult.text, otherValue.start)) {
            continue;
          }
          diagnostics.add(
            CssDiagnostic(
              range: rangeOf(element.start, element.end),
              severity: _severityFor(lint.duplicateProperties),
              message: 'Do not use duplicate style definitions',
              code: CssErrorCode.duplicateProperties,
              source: 'css',
            ),
          );
        }
      }
    }

    // unknownProperties / unknownVendorSpecificProperties.
    if (lint.unknownProperties != CssLintSeverity.ignore ||
        lint.unknownVendorSpecificProperties != CssLintSeverity.ignore) {
      for (final CssDeclaration declaration in propertyTable) {
        final String fullName = declaration.name;
        final String lower = fullName.toLowerCase();
        final CssProperty property = declaration.property;
        if (lower.startsWith('-')) {
          if (lower.length > 1 && lower[1] != '-') {
            // Vendor-prefixed property (`-foo`); custom properties (`--x`) are
            // always allowed.
            if (!_knownProperties.contains(lower) &&
                lint.unknownVendorSpecificProperties !=
                    CssLintSeverity.ignore) {
              diagnostics.add(
                CssDiagnostic(
                  range: rangeOf(property.start, property.end),
                  severity: _severityFor(lint.unknownVendorSpecificProperties),
                  message: 'Unknown vendor specific property.',
                  code: CssErrorCode.unknownVendorSpecificProperties,
                  source: 'css',
                ),
              );
            }
          }
          continue;
        }
        String checkName = lower;
        if (checkName.startsWith('*') || checkName.startsWith('_')) {
          checkName = checkName.substring(1);
        }
        if (!_knownProperties.contains(fullName.toLowerCase()) &&
            !_knownProperties.contains(checkName)) {
          if (lint.unknownProperties != CssLintSeverity.ignore) {
            diagnostics.add(
              CssDiagnostic(
                range: rangeOf(property.start, property.end),
                severity: _severityFor(lint.unknownProperties),
                message: "Unknown property: '$fullName'",
                code: CssErrorCode.unknownProperties,
                source: 'css',
              ),
            );
          }
        }
      }
    }
  }

  static bool _startsWithDash(String text, int offset) =>
      offset >= 0 && offset < text.length && text[offset] == '-';
}
