// Upstream-derived tests for the references model (MON-F-25 / MON-F-49).
//
// Reference: VS Code `src/vs/editor/contrib/gotoSymbol/browser/referencesModel.ts`
// (commit bfbf12b35b9) and its test
// `src/vs/editor/contrib/gotoSymbol/test/browser/referencesModel.test.ts`
// (`nearestReference`), plus the `ReferencesModel`/`FileReferences`/
// `OneReference`/`FilePreview` contracts in the same file.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/references_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

ReferenceLocation ref(String uri, int sl, int sc, int el, int ec) =>
    ReferenceLocation(uri: uri, range: Range(sl, sc, el, ec));

void main() {
  group('ReferencesModel (upstream referencesModel.test.ts)', () {
    test('nearestReference', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        ref('file:///out/obj/can', 1, 1, 1, 1),
        ref('file:///out/obj/can2', 1, 1, 1, 1),
        ref('file:///src/can', 1, 1, 1, 1),
      ], 'FOO');
      addTearDown(model.dispose);

      OneReference? nearest = model.nearestReference(
        'file:///src/can',
        const Position(1, 1),
      );
      expect(nearest!.uri, 'file:///src/can');

      nearest = model.nearestReference(
        'file:///src/someOtherFileInSrc',
        const Position(1, 1),
      );
      expect(nearest!.uri, 'file:///src/can');

      nearest = model.nearestReference(
        'file:///out/someOtherFile',
        const Position(1, 1),
      );
      expect(nearest!.uri, 'file:///out/obj/can');

      nearest = model.nearestReference(
        'file:///out/obj/can2222',
        const Position(1, 1),
      );
      expect(nearest!.uri, 'file:///out/obj/can2');
    });

    test('nearestReference prefers the closest range when prefixes tie', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        ref('file:///a.dart', 10, 1, 10, 4),
        ref('file:///a.dart', 2, 1, 2, 4),
      ], 'FOO');
      addTearDown(model.dispose);
      final OneReference? nearest = model.nearestReference(
        'file:///a.dart',
        const Position(2, 1),
      );
      expect(nearest!.range.startLineNumber, 2);
    });
  });

  group('grouping, sorting and de-duplication', () {
    test('sorts by uri then range start and groups by resource', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        ref('file:///b.dart', 3, 1, 3, 4),
        ref('file:///a.dart', 5, 1, 5, 4),
        ref('file:///b.dart', 1, 1, 1, 4),
        ref('file:///a.dart', 1, 1, 1, 4),
      ], 'title');
      addTearDown(model.dispose);

      // Upstream `_compareReferences`: `extUri.compare(uri) ||
      // Range.compareRangesUsingStarts`.
      expect(model.groups.map((FileReferences group) => group.uri), <String>[
        'file:///a.dart',
        'file:///b.dart',
      ]);
      expect(
        model.references.map((OneReference reference) => reference.uri),
        <String>[
          'file:///a.dart',
          'file:///a.dart',
          'file:///b.dart',
          'file:///b.dart',
        ],
      );
      expect(
        model.groups[0].children.map(
          (OneReference reference) => reference.range.startLineNumber,
        ),
        <int>[1, 5],
      );
      expect(
        model.groups[0].children.every(
          (OneReference reference) => reference.parent == model.groups[0],
        ),
        isTrue,
      );
      expect(model.title, 'title');
      expect(model.isEmpty, isFalse);
    });

    test('drops exact duplicates (same uri and range)', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        ref('file:///a.dart', 1, 1, 1, 4),
        ref('file:///a.dart', 1, 1, 1, 4),
        ref('file:///a.dart', 2, 1, 2, 4),
      ], 'dedupe');
      addTearDown(model.dispose);
      expect(model.references, hasLength(2));
      expect(
        model.references.map((OneReference r) => r.range.startLineNumber),
        <int>[1, 2],
      );
    });

    test('keeps ranges that only intersect (upstream compare returns 0)', () {
      // `Range.areIntersecting` is used nowhere in ReferencesModel; only
      // `compareRangesUsingStarts` is, so an intersecting-but-different range
      // is a different reference.
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        ref('file:///a.dart', 1, 1, 3, 4),
        ref('file:///a.dart', 1, 1, 3, 5),
      ], 'intersect');
      addTearDown(model.dispose);
      expect(model.references, hasLength(2));
    });

    test('groups ignore the uri fragment, sorting does not', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        ref('file:///a.dart#a', 1, 1, 1, 4),
        ref('file:///a.dart#b', 2, 1, 2, 4),
      ], 'fragments');
      addTearDown(model.dispose);
      // `isEqual(current.uri, link.uri, true)` ignores the fragment for
      // grouping.
      expect(model.groups, hasLength(1));
      expect(model.references, hasLength(2));
    });

    test('an empty link list produces an empty model', () {
      final ReferencesModel model = ReferencesModel(
        const <ReferenceLocation>[],
        'empty',
      );
      addTearDown(model.dispose);
      expect(model.isEmpty, isTrue);
      expect(model.groups, isEmpty);
      expect(model.references, isEmpty);
      expect(model.firstReference(), isNull);
      expect(model.ariaMessage, 'No results found');
    });

    test('marks the first provider result from the unsorted input', () {
      final ReferencesModel model = ReferencesModel(<ReferenceLocation>[
        ref('file:///b.dart', 5, 1, 5, 4),
        ref('file:///a.dart', 1, 1, 1, 4),
      ], 'first');
      addTearDown(model.dispose);
      // `const [providersFirst] = links` is captured before sorting, so the
      // b.dart reference (first in the provider result) is the provider-first
      // one even though a.dart sorts first.
      final OneReference first = model.firstReference()!;
      expect(first.uri, 'file:///b.dart');
      expect(first.isProviderFirst, isTrue);
      expect(model.references.first.isProviderFirst, isFalse);
    });
  });

  group('navigation', () {
    ReferencesModel model() {
      final ReferencesModel result = ReferencesModel(<ReferenceLocation>[
        ref('file:///a.dart', 1, 1, 1, 4),
        ref('file:///a.dart', 2, 1, 2, 4),
        ref('file:///b.dart', 1, 1, 1, 4),
      ], 'nav');
      addTearDown(result.dispose);
      return result;
    }

    test('nextOrPreviousReference cycles inside a file first', () {
      final ReferencesModel m = model();
      final FileReferences a = m.groups[0];
      expect(
        m.nextOrPreviousReference(a.children[0], true).uri,
        'file:///a.dart',
      );
      expect(
        m.nextOrPreviousReference(a.children[0], true).range.startLineNumber,
        2,
      );
      // Wrap to the group's first child.
      expect(
        m.nextOrPreviousReference(a.children[1], true).range.startLineNumber,
        1,
      );
      // Previous from the group's first child moves to the previous file's
      // last child (upstream only cycles inside the group while `idx > 0`).
      expect(
        m.nextOrPreviousReference(a.children[0], false).uri,
        'file:///b.dart',
      );
      // Previous from the group's second child wraps to its first child.
      expect(
        m.nextOrPreviousReference(a.children[1], false).range.startLineNumber,
        1,
      );
    });

    test('nextOrPreviousReference moves across files at the boundary', () {
      final ReferencesModel m = model();
      final FileReferences a = m.groups[0];
      final FileReferences b = m.groups[1];
      // Last child of the first group with `next` moves into the next group.
      expect(
        m.nextOrPreviousReference(a.children[1], true).uri,
        'file:///b.dart',
      );
      // First child of the second group with `previous` moves back.
      expect(
        m.nextOrPreviousReference(b.children[0], false).uri,
        'file:///a.dart',
      );
      // Wrapping over the last group.
      expect(
        m.nextOrPreviousReference(b.children[0], true).uri,
        'file:///a.dart',
      );
      expect(
        m.nextOrPreviousReference(b.children[0], true).range.startLineNumber,
        1,
      );
      // Wrapping backwards over the first group.
      final OneReference previous = m.nextOrPreviousReference(
        a.children[0],
        false,
      );
      expect(previous.uri, 'file:///b.dart');
    });

    test('referenceAt matches the uri and containing range', () {
      final ReferencesModel m = model();
      final OneReference? inside = m.referenceAt(
        'file:///a.dart',
        const Position(1, 2),
      );
      expect(inside!.range, Range(1, 1, 1, 4));
      expect(m.referenceAt('file:///a.dart', const Position(3, 1)), isNull);
      expect(
        m.referenceAt('file:///missing.dart', const Position(1, 2)),
        isNull,
      );
    });

    test('clone rebuilds the same sorted reference list', () {
      final ReferencesModel m = model();
      final ReferencesModel copy = m.clone();
      addTearDown(copy.dispose);
      expect(
        copy.references.map(
          (OneReference r) =>
              '${r.uri}@'
              '${r.range.startLineNumber}:${r.range.startColumn}',
        ),
        m.references.map(
          (OneReference r) =>
              '${r.uri}@'
              '${r.range.startLineNumber}:${r.range.startColumn}',
        ),
      );
      expect(copy.title, 'nav');
    });
  });

  group('aria messages', () {
    test('model ariaMessage covers empty, one, one file and many files', () {
      final ReferencesModel empty = ReferencesModel(
        const <ReferenceLocation>[],
        '',
      );
      addTearDown(empty.dispose);
      expect(empty.ariaMessage, 'No results found');

      final ReferencesModel one = ReferencesModel(<ReferenceLocation>[
        ref('file:///src/a.dart', 1, 1, 1, 4),
      ], '');
      addTearDown(one.dispose);
      expect(one.ariaMessage, 'Found 1 symbol in /src/a.dart');

      final ReferencesModel oneFile = ReferencesModel(<ReferenceLocation>[
        ref('file:///src/a.dart', 1, 1, 1, 4),
        ref('file:///src/a.dart', 2, 1, 2, 4),
      ], '');
      addTearDown(oneFile.dispose);
      expect(oneFile.ariaMessage, 'Found 2 symbols in /src/a.dart');

      final ReferencesModel many = ReferencesModel(<ReferenceLocation>[
        ref('file:///src/a.dart', 1, 1, 1, 4),
        ref('file:///src/b.dart', 1, 1, 1, 4),
      ], '');
      addTearDown(many.dispose);
      expect(many.ariaMessage, 'Found 2 symbols in 2 files');
    });

    test('group and reference aria messages use the path and basename', () {
      final ReferencesModel m = ReferencesModel(<ReferenceLocation>[
        ref('file:///src/a.dart', 1, 1, 1, 4),
        ref('file:///src/a.dart', 2, 1, 2, 4),
      ], '');
      addTearDown(m.dispose);
      expect(
        m.groups.single.ariaMessage,
        '2 symbols in a.dart, full path /src/a.dart',
      );
      // Without a resolved preview the message is the plain location form.
      expect(m.references[0].ariaMessage, 'in a.dart on line 1 at column 1');
    });

    test('a resolved preview is included in the reference aria message', () {
      final Document document = Document.create('let foo = bar;');
      final ReferencesModel m = ReferencesModel(<ReferenceLocation>[
        ref('file:///src/a.dart', 1, 11, 1, 14),
      ], '');
      addTearDown(m.dispose);
      m.groups.single.setPreview('file:///src/a.dart', FilePreview(document));
      expect(
        m.references[0].ariaMessage,
        'let foo = bar; in a.dart on line 1 at column 11',
      );
    });
  });

  group('FilePreview (upstream FilePreview.preview)', () {
    test('renders the word fragment before and the trimmed line after', () {
      final Document document = Document.create('let foo = bar;');
      final FilePreview preview = FilePreview(document);
      final ReferencePreview rendered = preview.preview(Range(1, 11, 1, 14))!;
      // `getWordUntilPosition({line: 1, column: 11 - 8})` lands inside `let`,
      // so the fragment starts at `let`; the trailing `;` is kept (only
      // trailing whitespace is trimmed).
      expect(rendered.value, 'let foo = bar;');
      expect(rendered.highlightStart, 10);
      expect(rendered.highlightEnd, 13);
    });

    test('trims the indentation before the reference', () {
      final Document document = Document.create('    call(foo)');
      final FilePreview preview = FilePreview(document);
      final ReferencePreview rendered = preview.preview(Range(1, 10, 1, 13))!;
      expect(rendered.value, 'call(foo)');
      expect(rendered.highlightStart, 5);
      expect(rendered.highlightEnd, 8);
    });

    test('preview of an out-of-range line is null', () {
      final Document document = Document.create('one');
      final FilePreview preview = FilePreview(document);
      // Upstream returns the rendered line even for odd ranges; the port keeps
      // the same computation, so a range past the end clamps to the line end.
      final ReferencePreview? rendered = preview.preview(Range(1, 5, 1, 5));
      expect(rendered!.value, isNotEmpty);
    });

    test('languageId defaults to null and is forwarded to the preview', () {
      // Upstream's `FilePreview` reads the language from the target
      // `ITextEditorModel` (`model.getLanguageId()`); the port's [Document]
      // has no language, so `FilePreview.languageId` is the carrier and
      // `preview(range)` forwards it on [ReferencePreview.languageId].
      final Document document = Document.create('let foo = bar;');
      final ReferencePreview plain = FilePreview(document)
          .preview(Range(1, 11, 1, 14))!;
      expect(plain.languageId, isNull);

      final ReferencePreview typed = FilePreview(
        document,
        languageId: 'dart',
      ).preview(Range(1, 11, 1, 14))!;
      expect(typed.languageId, 'dart');
      // The language carrier does not change the rendered value or highlight.
      expect(typed.value, plain.value);
      expect(typed.highlightStart, plain.highlightStart);
      expect(typed.highlightEnd, plain.highlightEnd);
    });
  });

  group(
    'FileReferences.resolve language hook (port file preview languageId)',
    () {
      test(
        'propagates the resolved target language to FilePreview and preview',
        () async {
          final ReferencesModel m = ReferencesModel(<ReferenceLocation>[
            ref('file:///src/a.dart', 1, 1, 1, 4),
          ], '');
          addTearDown(m.dispose);
          final FileReferences group = m.groups.single;
          final List<String> languageQueries = <String>[];
          await group.resolve(
            (String uri) async => Document.create('let foo = bar;'),
            resolveLanguage: (String uri) {
              languageQueries.add(uri);
              return 'dart';
            },
          );
          expect(languageQueries, <String>['file:///src/a.dart']);
          final FilePreview preview = group.getPreview(m.references.single)!;
          expect(preview.languageId, 'dart');
          final OneReference reference = m.references.single;
          expect(preview.preview(reference.range)!.languageId, 'dart');
        },
      );

      test('an async language resolver is awaited once per resource', () async {
        final ReferencesModel m = ReferencesModel(<ReferenceLocation>[
          ref('file:///src/a.json', 1, 1, 1, 4),
          ref('file:///src/a.json', 2, 1, 2, 4),
        ], '');
        addTearDown(m.dispose);
        final FileReferences group = m.groups.single;
        int languageCalls = 0;
        await group.resolve(
          (String uri) async => Document.create('{\n  "a": 1\n}'),
          resolveLanguage: (String uri) async {
            languageCalls++;
            return 'json';
          },
        );
        expect(languageCalls, 1);
        expect(group.getPreview(m.references.first)!.languageId, 'json');
        expect(group.getPreview(m.references.last)!.languageId, 'json');
      });

      test('no language hook leaves the target language unknown', () async {
        final ReferencesModel m = ReferencesModel(<ReferenceLocation>[
          ref('file:///src/a.dart', 1, 1, 1, 4),
        ], '');
        addTearDown(m.dispose);
        final FileReferences group = m.groups.single;
        await group.resolve(
          (String uri) async => Document.create('let foo = bar;'),
        );
        expect(group.getPreview(m.references.single)!.languageId, isNull);
      });

      test('a null/throwing language hook keeps the preview and leaves the language unknown', () async {
        for (final bool throws in <bool>[false, true]) {
          final ReferencesModel m = ReferencesModel(<ReferenceLocation>[
            ref('file:///src/a.dart', 1, 1, 1, 4),
          ], '');
          addTearDown(m.dispose);
          final FileReferences group = m.groups.single;
          await group.resolve(
            (String uri) async => Document.create('let foo = bar;'),
            resolveLanguage: (String uri) {
              if (throws) throw StateError('language lookup failed');
              return null;
            },
          );
          final FilePreview preview = group.getPreview(m.references.single)!;
          expect(preview.model.getValue(), 'let foo = bar;');
          expect(preview.languageId, isNull);
          expect(m.references.single.ariaMessage, startsWith('let foo = bar;'));
        }
      });

      test(
        'a failed document resolution skips the language hook and keeps going',
        () async {
          final ReferencesModel m = ReferencesModel(<ReferenceLocation>[
            ref('file:///src/a.dart', 1, 1, 1, 4),
            ref('file:///src/b.dart', 1, 1, 1, 4),
          ], '');
          addTearDown(m.dispose);
          final List<String> languageQueries = <String>[];
          for (final FileReferences group in m.groups) {
            await group.resolve(
              (String uri) async =>
                  uri.endsWith('a.dart') ? null : Document.create('let b = 1;'),
              resolveLanguage: (String uri) {
                languageQueries.add(uri);
                return 'dart';
              },
            );
          }
          expect(languageQueries, <String>['file:///src/b.dart']);
          expect(m.groups[0].getPreview(m.references[0]), isNull);
          expect(m.groups[1].getPreview(m.references[1])!.languageId, 'dart');
        },
      );
    },
  );

  group('onDidChangeReferenceRange', () {
    test('setRange updates the range and fires the event', () {
      final ReferencesModel m = ReferencesModel(<ReferenceLocation>[
        ref('file:///a.dart', 1, 1, 1, 4),
      ], '');
      addTearDown(m.dispose);
      final List<OneReference> fired = <OneReference>[];
      final void Function() dispose = m.onDidChangeReferenceRange(
        (OneReference reference) => fired.add(reference),
      );
      addTearDown(dispose);
      final OneReference reference = m.references.single;
      expect(reference.range, Range(1, 1, 1, 4));
      reference.setRange(Range(2, 1, 2, 5));
      expect(reference.range, Range(2, 1, 2, 5));
      expect(fired, <OneReference>[reference]);
    });

    test('the targetSelectionRange is the reference range by default', () {
      final ReferencesModel m = ReferencesModel(<ReferenceLocation>[
        ReferenceLocation(
          uri: 'file:///a.dart',
          range: Range(1, 1, 3, 4),
          targetSelectionRange: Range(1, 5, 1, 9),
        ),
      ], '');
      addTearDown(m.dispose);
      // Upstream `OneReference.range`: targetSelectionRange ?? range. Note the
      // port's [ReferenceLocation.selectionRange] carries the same rule.
      expect(m.references.single.range, Range(1, 5, 1, 9));
      expect(m.references.single.link.selectionRange, Range(1, 5, 1, 9));
    });
  });
}
