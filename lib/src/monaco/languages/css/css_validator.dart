// CSS validation: lexical errors + parse errors + upstream lint rules.
//
// Mirrors the pipeline of `vscode-css-languageservice`'s `CSSValidation`
// (`services/cssValidation.js`): `ParseErrorCollector` entries first, then
// `LintVisitor` entries. Coverage and deviations are documented in
// `css_diagnostics.dart`; the important details:
//
//   * lexical errors (unclosed `/*` comment, unterminated string) are this
//     slice's CSS-only extensions (`CssParser`) — upstream silently tolerates
//     them. Parse errors at or after an unclosed token are suppressed so the
//     lexical error does not cascade. The SCSS/LESS parser reports no scan
//     issues: upstream scanners treat an unclosed string as a `BadString`
//     token (so `a { content: "hi; }` reports only the declarations-loop
//     `css-semicolonexpected` at EOF) and skip an unclosed trailing comment;
//   * parse errors keep upstream codes/messages/token ranges; in the CSS
//     parser missing semicolons between declarations are reported at the next
//     property (`css-semicolonexpected`) as a documented extension over
//     upstream's error recovery. The SCSS/LESS parser mirrors upstream's
//     declarations-loop `_needsSemicolonAfter` + `resync([SemiColon, CurlyR])`
//     recovery (a declaration, variable declaration or `@include`/`@extend`
//     without `;` reports at the current token and consumes the next `;` or
//     `}`), plus top-level variable declarations, the missing-variable-value
//     resync to EOF and the LESS interpolation resync. A missing semicolon at
//     EOF reports only `css-semicolonexpected`; in LESS top-level recovery the
//     trailing `@c` of `@c: red\na { color: @c; }` stays a variable reference
//     inside the recovery ruleset (no `unknownAtRules` lint). Wave136 closed
//     the last recorded SCSS/LESS validation deviations (missing `@include`
//     names, unclosed function parentheses, declarations in `@function`
//     bodies, SCSS nested properties, `@use`/`@forward` preludes and the
//     SCSS/LESS lexical extensions); wave137 closed the non-term
//     value-continuation residual (next-line nested selectors / SCSS
//     at-keywords, the upstream value-term grammar, `!important` /
//     `!default` / `!global`, missing-value resync, LESS `@plugin` and
//     invalid-hash mixin references); wave138 closed malformed interpolation
//     error cascades (SCSS property names, LESS property/selector names),
//     statements starting at `!`, `!default` / `!global` in parameter
//     defaults and `@include` argument priority, and comma-selector
//     `css-selectorexpected` recovery; wave139 closed the last 10 broad-probe
//     residuals plus LESS detached rulesets/lookups/guards, the mixin
//     `!default` fallback, unknown-at-rule delimiter scans, SCSS
//     `@if`/`@for`/`@each`/`@while` prelude recovery (`@else` chains), unary
//     `not`, `@content(...)` argument markers and LESS backtick escapes. The
//     captured reference is 614/614 `covered: true`. Remaining non-oracle
//     gaps are documented in `css_diagnostics.dart`;
//   * invalid hex-color values in the CSS parser are reported as
//     `css-invalidvalue` at the token (upstream reports
//     `css-propertyvalueexpected` plus recovery errors); the SCSS/LESS parser
//     follows upstream's `_parseHexColor` regexp: SCSS reports
//     `css-propertyvalueexpected` at an invalid hash (`#12`) and the
//     declarations-loop recovery, while LESS tolerates `#12` as a
//     mixin-reference term;
//   * implemented lint rules: `emptyRules`, `duplicateProperties`,
//     `unknownProperties`, `unknownAtRules`,
//     `unknownVendorSpecificProperties` (default ignore);
//   * lint order follows the AST pre-order walk (`visitRuleSet` emits
//     emptyRules, duplicate warnings, then unknown-property warnings).
//   * SCSS/LESS: `source` is the document language id (`scss` / `less`) as
//     upstream; lint follows upstream's `LintVisitor` recognizers
//     (`unknownProperties` skips value-less declarations and interpolated
//     property names; `unknownAtRules` recognises the SCSS/LESS parser's
//     directives, contextual `@return` in `@function` and `@else` after
//     `@if`). Parse errors come from the contained SCSS/LESS parser subset
//     (`css_scss_less_parser.dart`).
//
// Pure Dart: `CssParseResult`, `CssDiagnosticsOptions`, `MarkerSeverity`,
// `Range`; no Flutter, no controller, no `Document`.

import '../../language/marker_service.dart';
import '../../textbuffer/range.dart';
import 'css_data.dart';
import 'css_diagnostics.dart';
import 'css_language_mode.dart';
import 'css_parser.dart';
import 'css_scanner.dart';
import 'css_scss_less_parser.dart';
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
    String? languageId,
  }) {
    if (!options.validate) return <CssDiagnostic>[];
    final CssTextDocument document = parseResult.document;
    final String source =
        languageId ??
        switch (parseResult.language) {
          CssLanguage.scss => 'scss',
          CssLanguage.less => 'less',
          CssLanguage.css => 'css',
        };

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
          source: source,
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
          source: source,
        ),
      );
    }

    // 3. Lint entries (AST pre-order).
    final CssLintOptions lint = options.lint;
    parseResult.stylesheet.walk((CssNode node) {
      if (node is CssAtRule) {
        if (_isUnknownAtRule(node, source) &&
            lint.unknownAtRules != CssLintSeverity.ignore) {
          final int atEnd = node.start + 1 + node.name.length;
          diagnostics.add(
            CssDiagnostic(
              range: rangeOf(node.start, atEnd),
              severity: _severityFor(lint.unknownAtRules),
              message: 'Unknown at rule @${node.name}',
              code: CssErrorCode.unknownAtRules,
              source: source,
            ),
          );
        }
        return;
      }
      if (node is CssRuleSet) {
        _lintRuleSet(node, parseResult, lint, rangeOf, diagnostics, source);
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
    String source,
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
            source: source,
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
              source: source,
            ),
          );
        }
      }
    }

    // unknownProperties / unknownVendorSpecificProperties.
    if (lint.unknownProperties != CssLintSeverity.ignore ||
        lint.unknownVendorSpecificProperties != CssLintSeverity.ignore) {
      for (final CssDeclaration declaration in propertyTable) {
        // Upstream `LintVisitor.isCSSDeclaration`: declarations without a
        // value, or whose property identifier contains interpolation
        // (`#{$prop}` / `@{prop}`), are not checked as CSS declarations.
        if (declaration.value == null ||
            _propertyContainsInterpolation(declaration.property)) {
          continue;
        }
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
                  source: source,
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
                source: source,
              ),
            );
          }
        }
      }
    }
  }

  static bool _startsWithDash(String text, int offset) =>
      offset >= 0 && offset < text.length && text[offset] == '-';

  /// Upstream `Identifier.containsInterpolation()` reachable from a port
  /// property node (SCSS `#{}` / LESS `@{}` interpolation).
  static bool _propertyContainsInterpolation(CssProperty property) {
    bool found = false;
    property.walk((CssNode node) {
      if (node.type == CssNodeType.interpolation) found = true;
      // LESS interpolation is modelled as an `Identifier` wrapper (upstream is
      // a plain Node holding an Identifier), so recognise its prefix text too.
      if (node is CssIdentifier &&
          (node.name.startsWith('#{') ||
              node.name.startsWith('@{') ||
              node.name.startsWith(r'${'))) {
        found = true;
      }
    });
    return found;
  }

  // ---------------------------------------------------------------------------
  // Language-aware `unknownAtRules` (upstream `LintVisitor.visitUnknownAtRule`
  // only sees `UnknownAtRule` nodes; SCSS/LESS parsers give their directives
  // dedicated node types, so they never reach the lint).
  // ---------------------------------------------------------------------------

  static bool _isUnknownAtRule(CssAtRule node, String languageId) {
    final String lower = node.lowerName;
    // Upstream only has a handler for `@-moz-document`; `@document` falls
    // through to the unknown-at-rule handler in every language.
    if (lower == 'document') return true;
    if (languageId == 'scss') {
      if (node.kind != CssAtRuleKind.unknown) return false;
      switch (lower) {
        case 'mixin':
        case 'include':
        case 'function':
        case 'if':
        case 'for':
        case 'each':
        case 'while':
        case 'content':
        case 'warn':
        case 'debug':
        case 'error':
        case 'at-root':
          return false;
        case 'return':
          // Upstream parses `@return` only inside a function body
          // (`_parseFunctionBodyDeclaration`); at stylesheet/rule level it is
          // an UnknownAtRule.
          for (CssNode? p = node.parent; p != null; p = p.parent) {
            if (p is CssFunctionDeclaration) return false;
          }
          return true;
        case 'else':
          // Upstream attaches `@else` to the preceding `@if` statement; a
          // standalone `@else` is an UnknownAtRule.
          final CssNode? parent = node.parent;
          if (parent == null) return true;
          final int index = parent.children.indexOf(node);
          if (index <= 0) return true;
          final CssNode previous = parent.children[index - 1];
          return !(previous is CssAtRule &&
              (previous.lowerName == 'if' || previous.lowerName == 'else'));
        default:
          return true;
      }
    }
    if (languageId == 'less') {
      if (node.kind != CssAtRuleKind.unknown) return false;
      // Upstream LESS parser handles `@plugin` / `@import-once` in stylesheet
      // (and at-rule body) context; nested in a rule/mixin body `@plugin` is
      // an UnknownAtRule (the parser emits `unknown` kind for that case).
      return true;
    }
    return node.kind == CssAtRuleKind.unknown;
  }
}
