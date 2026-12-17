// CSS navigation tests: definitions, references, document highlights and
// rename, verified against the captured upstream reference.
//
// The canonical expectations live in
// `test/monaco/languages/css/reference/upstream_css_reference.json`
// (`navigation` section, captured from `vscode-css-languageservice@6.2.14` by
// `tools/capture_upstream.mjs`). Every captured fixture is replayed at every
// captured 1-based position and the full upstream result is compared:
// `findDefinition`, `findDocumentHighlights` (with upstream kind numbers),
// `findReferences`, `prepareRename` and `doRename` for the literal
// replacement `RENAME_TO` (`renamedName`).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'css_test_support.dart';

void main() {
  group('navigation matches the upstream reference', () {
    for (final Map<String, dynamic> fixture in referenceNavigationCases()) {
      final String name = fixture['name'] as String;
      final String text = fixture['text'] as String;
      final List<dynamic> cases = fixture['cases'] as List<dynamic>;
      final CssParseResult parseResult = CssParser(text).parse();
      final CssNavigation navigation = CssNavigation(parseResult);

      test(name, () {
        expect(
          cases,
          hasLength((fixture['positions'] as List<dynamic>).length),
          reason: '$name captured cases must cover every captured position',
        );
        for (final dynamic rawCase in cases) {
          final Map<String, dynamic> expected =
              rawCase as Map<String, dynamic>;
          final List<int> position = (expected['position'] as List<dynamic>)
              .cast<int>();
          final Map<String, dynamic> actual = navigationResultToJson(
            navigation,
            Position(position[0], position[1]),
          );
          expectJsonEquals(actual, expected, reason: '$name@$position');
        }
      });
    }
  });

  group('navigation semantics (upstream quirks)', () {
    final CssLanguageService service = CssLanguageService();

    test('rule symbols are named with the full single-compound selector', () {
      const String text = '.foo { color: red; }\n.foo { color: blue; }\n';
      // The selector node itself resolves the `.foo` Rule symbol; the name
      // identifier (`foo`) does not (upstream keeps the `.` in the symbol).
      final CssLocation? onSelector = service.definition(text, const Position(1, 1));
      expect(onSelector, isNotNull);
      expect(onSelector!.range, Range(1, 1, 1, 5));
      expect(service.definition(text, const Position(1, 3)), isNull);
      final List<CssDocumentHighlight> highlights = service.documentHighlights(
        text,
        const Position(1, 3),
      );
      expect(highlights, hasLength(2));
      expect(highlights.every((CssDocumentHighlight h) => h.kind == CssDocumentHighlightKind.write), isTrue);
    });

    test('tag selectors resolve definitions, hash selectors keep the #', () {
      const String text = 'body { color: red; }\nbody { color: blue; }\n';
      expect(
        service.definition(text, const Position(2, 2))?.range,
        Range(1, 1, 1, 5),
      );
      const String ids = '#bar { color: red; }\n#bar { color: blue; }\n';
      expect(
        service.definition(ids, const Position(2, 2))?.range,
        Range(1, 1, 1, 5),
      );
    });

    test('custom property declarations are variables across the document', () {
      const String text = ':root { --main: #fff; }\na { color: var(--main); }\n';
      expect(
        service.definition(text, const Position(2, 19))?.range,
        Range(1, 9, 1, 15),
      );
      final List<CssDocumentHighlight> highlights = service.documentHighlights(
        text,
        const Position(1, 10),
      );
      expect(highlights, hasLength(2));
      expect(highlights.first.kind, CssDocumentHighlightKind.write);
      expect(highlights.last.kind, CssDocumentHighlightKind.read);
    });

    test('animation values reference @keyframes names', () {
      const String text =
          '@keyframes fade { from { opacity: 0; } }\na { animation: fade 1s; }\n';
      expect(
        service.definition(text, const Position(2, 16))?.range,
        Range(1, 1, 1, 41),
      );
      expect(
        service.prepareRename(text, const Position(1, 13)),
        Range(1, 12, 1, 16),
      );
    });

    test('declarations without a symbol fall back to text + type matches', () {
      const String text = 'a { color: red; }\nb { color: blue; }\n';
      final List<CssDocumentHighlight> highlights = service.documentHighlights(
        text,
        const Position(1, 6),
      );
      expect(highlights, hasLength(2));
      expect(highlights.first.range, Range(1, 5, 1, 10));
      expect(highlights.last.range, Range(2, 5, 2, 10));
      expect(service.definition(text, const Position(1, 10)), isNull);
    });

    test('no result outside the AST and inside comments', () {
      const String text = '/* c */ a { color: red; }\n';
      expect(service.definition(text, const Position(1, 2)), isNull);
      expect(service.documentHighlights(text, const Position(1, 2)), isEmpty);
      expect(service.prepareRename(text, const Position(1, 2)), isNull);
      expect(service.rename(text, const Position(1, 2), 'x'), isEmpty);
      expect(service.definition('', const Position(1, 1)), isNull);
      expect(service.documentHighlights('', const Position(1, 1)), isEmpty);
      expect(service.definition(text, const Position(1, 30)), isNull);
    });

    test('references are the highlights and never exclude the declaration', () {
      const String text = '.foo { color: red; }\n.foo { color: blue; }\n';
      final List<CssLocation> references = service.references(
        text,
        const Position(2, 3),
      );
      final List<CssDocumentHighlight> highlights = service.documentHighlights(
        text,
        const Position(2, 3),
      );
      expect(references, hasLength(highlights.length));
      for (int i = 0; i < references.length; i++) {
        expect(references[i].range, highlights[i].range);
        expect(references[i].uri, isNull);
      }
    });

    test('rename edits replace every highlight range', () {
      const String text = '.foo { color: red; }\n.foo { color: blue; }\n';
      final Range range = service.prepareRename(text, const Position(2, 3))!;
      final List<CssTextEdit> edits = service.rename(
        text,
        const Position(2, 3),
        'renamed',
      );
      expect(edits, hasLength(2));
      expect(edits.first.range, Range(1, 1, 1, 5));
      expect(edits.last.range, range);
      for (final CssTextEdit edit in edits) {
        expect(edit.newText, 'renamed');
      }
    });
  });

  group('navigation API surface', () {
    final CssLanguageService service = CssLanguageService();

    test('facade accepts a pre-parsed result', () {
      final CssParseResult parseResult = service.parse('a { color: red; }');
      expect(
        service.definition(
          'a { color: red; }',
          const Position(1, 1),
          parsed: parseResult,
        )?.range,
        Range(1, 1, 1, 2),
      );
      expect(
        service.documentHighlights(
          'a { color: red; }',
          const Position(1, 6),
          parsed: parseResult,
        ),
        isNotEmpty,
      );
    });

    test('CssNavigation exposes the same results as the facade', () {
      const String text = 'body { color: red; }\nbody { color: blue; }\n';
      final CssNavigation navigation = CssNavigation(
        CssParser(text).parse(),
      );
      expect(
        navigation.findDefinition(const Position(2, 2))?.range,
        Range(1, 1, 1, 5),
      );
      expect(
        navigation.findDocumentHighlights(const Position(2, 2)),
        hasLength(2),
      );
      expect(
        navigation.findReferences(const Position(2, 2)),
        hasLength(2),
      );
      expect(
        navigation.prepareRename(const Position(2, 2)),
        Range(2, 1, 2, 5),
      );
      expect(
        navigation.doRename(const Position(2, 2), 'x'),
        hasLength(2),
      );
    });

    test('highlight kinds carry the upstream LSP numbers', () {
      expect(CssDocumentHighlightKind.text.lspValue, 1);
      expect(CssDocumentHighlightKind.read.lspValue, 2);
      expect(CssDocumentHighlightKind.write.lspValue, 3);
    });
  });
}
