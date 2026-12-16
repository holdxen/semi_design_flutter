import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

void main() {
  group('TextDocumentRegistry', () {
    test('tracks documents, keeps the original URI and looks up case-insensitively', () {
      final TextDocumentRegistry registry = TextDocumentRegistry();
      final Document document = Document.create('a');
      final TextDocumentEntry entry = registry.track(
        'file:///Project/Main.dart',
        'dart',
        document,
      );

      expect(registry.length, 1);
      expect(registry.isEmpty, isFalse);
      expect(entry.uri, 'file:///Project/Main.dart');
      expect(entry.languageId, 'dart');
      expect(identical(entry.document, document), isTrue);
      expect(entry.key, 'file:///project/main.dart');

      expect(registry.entryForUri('file:///Project/Main.dart'), same(entry));
      expect(registry.entryForUri('FILE:///PROJECT/MAIN.DART'), same(entry));
      expect(registry.containsUri('FILE:///PROJECT/MAIN.DART'), isTrue);
      expect(registry.entryForUri('file:///other.dart'), isNull);
      expect(registry.entries, <TextDocumentEntry>[entry]);
    });

    test('notifies open listeners and supports disposers', () {
      final TextDocumentRegistry registry = TextDocumentRegistry();
      final List<TextDocumentEntry> opened = <TextDocumentEntry>[];
      final LspDisposable dispose = registry.addOpenListener(opened.add);
      final Document first = Document.create('a');
      final TextDocumentEntry entry = registry.track(
        'file:///a.dart',
        'dart',
        first,
      );
      expect(opened, <TextDocumentEntry>[entry]);

      dispose();
      dispose(); // idempotent
      registry.track('file:///b.dart', 'dart', Document.create('b'));
      expect(opened, hasLength(1));
    });

    test(
      'notifies close listeners on untrack and reports whether it existed',
      () {
        final TextDocumentRegistry registry = TextDocumentRegistry();
        final List<TextDocumentEntry> closed = <TextDocumentEntry>[];
        registry.addCloseListener(closed.add);
        final TextDocumentEntry entry = registry.track(
          'file:///a.dart',
          'dart',
          Document.create('a'),
        );

        expect(registry.untrack('FILE:///A.DART'), isTrue);
        expect(closed, <TextDocumentEntry>[entry]);
        expect(registry.isEmpty, isTrue);
        expect(registry.untrack('file:///a.dart'), isFalse);
        expect(closed, hasLength(1));
      },
    );

    test('re-tracking the same document only updates the language', () {
      final TextDocumentRegistry registry = TextDocumentRegistry();
      final Document document = Document.create('a');
      final List<TextDocumentEntry> opened = <TextDocumentEntry>[];
      final List<TextDocumentEntry> closed = <TextDocumentEntry>[];
      final List<List<Object?>> languageChanges = <List<Object?>>[];
      registry.addOpenListener(opened.add);
      registry.addCloseListener(closed.add);
      registry.addLanguageChangeListener((
        TextDocumentEntry entry,
        String oldLanguageId,
        String newLanguageId,
      ) {
        languageChanges.add(<Object?>[entry, oldLanguageId, newLanguageId]);
      });

      final TextDocumentEntry entry = registry.track(
        'file:///a.dart',
        'dart',
        document,
      );
      // Same document, same language: no events.
      expect(registry.track('FILE:///A.DART', 'dart', document), same(entry));
      expect(opened, hasLength(1));
      expect(languageChanges, isEmpty);

      // Same document, new language: language-change event only.
      registry.track('file:///a.dart', 'json', document);
      expect(entry.languageId, 'json');
      expect(opened, hasLength(1));
      expect(closed, isEmpty);
      expect(languageChanges, hasLength(1));
      expect(languageChanges.single[1], 'dart');
      expect(languageChanges.single[2], 'json');
    });

    test(
      're-tracking the same URI with a different document closes then opens',
      () {
        final TextDocumentRegistry registry = TextDocumentRegistry();
        final List<TextDocumentEntry> opened = <TextDocumentEntry>[];
        final List<TextDocumentEntry> closed = <TextDocumentEntry>[];
        registry.addOpenListener(opened.add);
        registry.addCloseListener(closed.add);

        final Document first = Document.create('first');
        final Document second = Document.create('second');
        final TextDocumentEntry firstEntry = registry.track(
          'file:///a.dart',
          'dart',
          first,
        );
        final TextDocumentEntry secondEntry = registry.track(
          'file:///a.dart',
          'dart',
          second,
        );

        expect(identical(firstEntry.document, first), isTrue);
        expect(identical(secondEntry.document, second), isTrue);
        expect(closed, <TextDocumentEntry>[firstEntry]);
        expect(opened, <TextDocumentEntry>[firstEntry, secondEntry]);
        expect(registry.length, 1);
        expect(registry.entryForUri('file:///a.dart'), same(secondEntry));
      },
    );

    test('setLanguageId validates the document and the change', () {
      final TextDocumentRegistry registry = TextDocumentRegistry();
      final Document document = Document.create('a');
      final TextDocumentEntry entry = registry.track(
        'file:///a.dart',
        'dart',
        document,
      );
      expect(registry.setLanguageId('file:///missing.dart', 'json'), isFalse);
      expect(registry.setLanguageId('file:///a.dart', 'dart'), isFalse);
      expect(registry.setLanguageId('FILE:///A.DART', 'json'), isTrue);
      expect(entry.languageId, 'json');
    });

    test('dispose drops entries and listeners', () {
      final TextDocumentRegistry registry = TextDocumentRegistry();
      final List<TextDocumentEntry> opened = <TextDocumentEntry>[];
      registry.addOpenListener(opened.add);
      registry.track('file:///a.dart', 'dart', Document.create('a'));
      registry.dispose();
      expect(registry.isEmpty, isTrue);
      registry.track('file:///b.dart', 'dart', Document.create('b'));
      expect(opened, hasLength(1));
    });
  });
}
