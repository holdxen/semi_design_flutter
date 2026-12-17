// HTML validation tests (Dart extension; upstream HTML has no validation).
//
// Evidence that upstream HTML does not validate is recorded in the reference
// `meta.notes` and in `html_validation.dart`:
//   * `vscode-html-languageservice@5.2.0` exports no `doValidation`;
//   * VS Code `extensions/html-language-features/server/src/modes/htmlMode.ts`
//     implements no `doValidation` (only the embedded CSS/JS modes do).
// The scanner-origin messages asserted here (`Closing bracket missing.`, ...)
// are the upstream scanner's own strings (captured in
// `scanner[].tokens[].error`); the structural diagnostics are this core's
// documented rules.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';

import 'html_test_support.dart';

/// Convenience: diagnostics as compact `code startLine:startColumn-endLine:endColumn`
/// strings (1-based, like the reference coordinates).
List<String> shape(List<HtmlDiagnostic> diagnostics) {
  return <String>[
    for (final HtmlDiagnostic diagnostic in diagnostics)
      '${diagnostic.code} '
      '${diagnostic.range.startLineNumber}:${diagnostic.range.startColumn}'
      '-${diagnostic.range.endLineNumber}:${diagnostic.range.endColumn}',
  ];
}

void main() {
  final HtmlLanguageService service = HtmlLanguageService();

  group('HTML validation reports nothing for well-formed documents', () {
    test('valid nested document', () {
      expect(
        service.validate(
          '<!DOCTYPE html>\n'
          '<html>\n'
          '  <head><title>t</title></head>\n'
          '  <body><p>hello</p><br></body>\n'
          '</html>\n',
        ),
        isEmpty,
      );
    });

    test('void elements need no end tag', () {
      expect(service.validate('<div><br><img src="a"><hr></div>'), isEmpty);
    });

    test('self-closing tags need no end tag', () {
      expect(service.validate('<div><span/></div>'), isEmpty);
    });

    test('stray end tag for a void element is tolerated (upstream tree too)',
        () {
      expect(service.validate('<div><br>x</br></div>'), isEmpty);
    });

    test('unquoted attribute values are fine', () {
      expect(service.validate('<div class=x id=y>z</div>'), isEmpty);
    });

    test('script and style bodies are not scanned as HTML', () {
      expect(
        service.validate(
          '<script>if (a < b) {}</script><style>a { color: red; }</style>',
        ),
        isEmpty,
      );
    });
  });

  group('HTML validation reports structure errors', () {
    test('missing end tag at EOF', () {
      final List<HtmlDiagnostic> diagnostics = service.validate('<div>');
      expect(shape(diagnostics), <String>[
        'html-missing-end-tag 1:1-1:5',
      ]);
      expect(diagnostics.single.message, "Missing end tag for '<div>'.");
      expect(diagnostics.single.severity, HtmlDiagnosticSeverity.error);
    });

    test('nested missing end tags report each open element', () {
      expect(
        shape(service.validate('<div><span>x')),
        <String>[
          'html-missing-end-tag 1:1-1:5',
          'html-missing-end-tag 1:6-1:11',
        ],
      );
    });

    test('unclosed start tag without >', () {
      final List<HtmlDiagnostic> diagnostics = service.validate(
        '<div <span>x</span>',
      );
      expect(
        shape(diagnostics),
        <String>[
          'html-unclosed-start-tag 1:1-1:5',
          'html-closing-bracket-missing 1:6-1:6',
        ],
      );
      expect(
        diagnostics.first.message,
        "Start tag '<div>' is not closed with '>'.",
      );
      expect(
        diagnostics.last.message,
        'Closing bracket missing.',
        reason: 'upstream scanner message (see the reference capture)',
      );
      expect(diagnostics.last.severity, HtmlDiagnosticSeverity.warning);
    });

    test('mismatched end tag and the leftover stray end tag', () {
      final List<HtmlDiagnostic> diagnostics = service.validate(
        '<div><span>x</div></span>',
      );
      expect(
        shape(diagnostics),
        <String>[
          'html-mismatched-end-tag 1:13-1:18',
          'html-unexpected-end-tag 1:21-1:25',
        ],
      );
      expect(
        diagnostics.first.message,
        "End tag '</div>' does not match open '<span>'.",
      );
      expect(
        diagnostics.last.message,
        "Unexpected end tag '</span>'.",
      );
    });

    test('stray end tag with nothing open', () {
      expect(
        shape(service.validate('<div>x</div></div>')),
        <String>[
          'html-unexpected-end-tag 1:15-1:18',
        ],
      );
    });

    test('unclosed start tag at EOF', () {
      expect(
        shape(service.validate('<div')),
        <String>[
          'html-unclosed-start-tag 1:1-1:5',
        ],
      );
    });

    test('keygen is not a void element in the default data provider', () {
      // VS Code's language-configuration `EMPTY_ELEMENTS` lists `keygen`, but
      // the default `@vscode/web-custom-data` void list (what the parser,
      // folding and links use) does not; the reference `data.voidElements`
      // records this. Validation follows the data provider, like the parser.
      expect(
        shape(service.validate('<keygen>')),
        <String>[
          'html-missing-end-tag 1:1-1:8',
        ],
      );
      expect(service.validate('<keygen>').single.message,
          contains('keygen'));
    });

    test('scanner errors are reported with their upstream codes', () {
      expect(
        shape(service.validate('</ div>')),
        <String>[
          'html-tag-name-must-follow-bracket 1:3-1:4',
          // No `EndTag` token exists for `</ div>` (the scanner reports the
          // whitespace error and reads no name), so the structural rule sees a
          // nameless unmatched end tag.
          'html-unexpected-end-tag 1:3-1:6',
        ],
      );
      expect(
        shape(service.validate('</div x>')),
        <String>[
          'html-closing-bracket-expected 1:7-1:8',
        ],
      );
    });
  });

  group('HTML validation options', () {
    test('validate: false disables all diagnostics', () {
      expect(
        service.validate(
          '<div>',
          options: const HtmlValidationOptions(validate: false),
        ),
        isEmpty,
      );
    });

    test('scanErrors: false keeps structure diagnostics only', () {
      final List<HtmlDiagnostic> diagnostics = service.validate(
        '<div <span>x</span>',
        options: const HtmlValidationOptions(scanErrors: false),
      );
      expect(
        diagnostics.map((HtmlDiagnostic d) => d.code),
        <String>['html-unclosed-start-tag'],
      );
    });

    test('structureErrors: false keeps scanner diagnostics only', () {
      final List<HtmlDiagnostic> diagnostics = service.validate(
        '<div <span>x</span>',
        options: const HtmlValidationOptions(structureErrors: false),
      );
      expect(
        diagnostics.map((HtmlDiagnostic d) => d.code),
        <String>['html-closing-bracket-missing'],
      );
    });

    test('maxNumberOfProblems truncates', () {
      final List<HtmlDiagnostic> diagnostics = service.validate(
        '<div><p><span>x',
        options: const HtmlValidationOptions(maxNumberOfProblems: 2),
      );
      expect(diagnostics, hasLength(2));
      expect(diagnostics.first.code, 'html-missing-end-tag');
    });
  });

  group('validation provenance', () {
    test('reference records that upstream HTML has no validation API', () {
      final Map<String, dynamic> meta = referenceMeta();
      final List<dynamic> notes = meta['notes'] as List<dynamic>;
      expect(
        notes.any(
          (Object? note) =>
              (note as String).contains('no validation API'),
        ),
        isTrue,
      );
      expect(referenceData()['voidElements'], hasLength(14));
    });
  });
}
