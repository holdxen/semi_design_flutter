import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Map<String, Object?> diag({
  int line = 0,
  int start = 0,
  int end = 1,
  int severity = 1,
  String message = 'problem',
  Object? code,
  String? source,
}) => <String, Object?>{
  'range': <String, Object?>{
    'start': <String, Object?>{'line': line, 'character': start},
    'end': <String, Object?>{'line': line, 'character': end},
  },
  'severity': severity,
  'message': message,
  'code': ?code,
  'source': ?source,
};

void main() {
  group('LspDiagnosticsFeature (parsing)', () {
    test('parses uri, version and diagnostics', () {
      final LspDiagnosticsFeature feature = LspDiagnosticsFeature();
      final LspDocumentDiagnostics? parsed = feature.handlePublishDiagnostics(
        <String, Object?>{
          'uri': 'file:///a.dart',
          'version': 7,
          'diagnostics': <Object?>[diag(message: 'first')],
        },
      );
      expect(parsed, isNotNull);
      expect(parsed!.uri, 'file:///a.dart');
      expect(parsed.version, 7);
      expect(parsed.diagnostics, hasLength(1));
      expect(parsed.diagnostics.single.message, 'first');
    });

    test(
      'an empty diagnostics list is valid and clears markers downstream',
      () {
        final LspDiagnosticsFeature feature = LspDiagnosticsFeature();
        final LspDocumentDiagnostics? parsed = feature.handlePublishDiagnostics(
          <String, Object?>{
            'uri': 'file:///a.dart',
            'diagnostics': <Object?>[],
          },
        );
        expect(parsed, isNotNull);
        expect(parsed!.diagnostics, isEmpty);
        expect(parsed.markers, isEmpty);
      },
    );

    test('an omitted diagnostics list means no diagnostics', () {
      final LspDocumentDiagnostics? parsed =
          LspDiagnosticsFeature.parsePublishDiagnostics(<String, Object?>{
            'uri': 'file:///a.dart',
          });
      expect(parsed, isNotNull);
      expect(parsed!.diagnostics, isEmpty);
    });

    test('skips one malformed diagnostic but keeps its valid siblings', () {
      final LspDocumentDiagnostics? parsed =
          LspDiagnosticsFeature.parsePublishDiagnostics(<String, Object?>{
            'uri': 'file:///a.dart',
            'diagnostics': <Object?>[
              <String, Object?>{'message': 'missing range'},
              diag(message: 'valid'),
            ],
          });
      expect(parsed, isNotNull);
      expect(parsed!.diagnostics, hasLength(1));
      expect(parsed.diagnostics.single.message, 'valid');
    });

    test('rejects malformed notification params without throwing', () {
      expect(LspDiagnosticsFeature.parsePublishDiagnostics(null), isNull);
      expect(LspDiagnosticsFeature.parsePublishDiagnostics('nope'), isNull);
      expect(
        LspDiagnosticsFeature.parsePublishDiagnostics(<String, Object?>{
          'diagnostics': <Object?>[],
        }),
        isNull,
      );
      expect(
        LspDiagnosticsFeature.parsePublishDiagnostics(<String, Object?>{
          'uri': 42,
          'diagnostics': <Object?>[],
        }),
        isNull,
      );
      expect(
        LspDiagnosticsFeature.parsePublishDiagnostics(<String, Object?>{
          'uri': 'file:///a.dart',
          'diagnostics': 'not-a-list',
        }),
        isNull,
      );
    });

    test('invokes onDiagnostics for parsed notifications', () {
      final List<LspDocumentDiagnostics> received = <LspDocumentDiagnostics>[];
      final LspDiagnosticsFeature feature = LspDiagnosticsFeature(
        onDiagnostics: received.add,
      );
      feature.handlePublishDiagnostics(<String, Object?>{
        'uri': 'file:///a.dart',
        'diagnostics': <Object?>[diag()],
      });
      feature.handlePublishDiagnostics('bad');
      expect(received, hasLength(1));
    });
  });

  group('LspDiagnosticsBinding (MarkerService)', () {
    late MarkerService markers;
    late TextDocumentRegistry documents;
    late LspDiagnosticsBinding binding;
    late Document document;

    setUp(() {
      markers = MarkerService();
      documents = TextDocumentRegistry();
      binding = LspDiagnosticsBinding(
        markerService: markers,
        documents: documents,
        owner: 'lsp:test',
      );
      document = Document.create('void main() {}');
      documents.track('file:///Project/Main.dart', 'dart', document);
    });

    tearDown(() {
      markers.dispose();
      documents.dispose();
    });

    test(
      'writes MarkerData under the lsp:<id> owner keyed by the Document',
      () {
        final bool applied = binding.apply(
          LspDocumentDiagnostics(
            uri: 'file:///Project/Main.dart',
            diagnostics: <LspDiagnostic>[
              LspDiagnostic.fromJson(
                diag(
                  line: 1,
                  start: 2,
                  end: 4,
                  severity: 2,
                  message: 'warn',
                  code: 'w1',
                  source: 'dart',
                ),
              ),
            ],
          ),
        );
        expect(applied, isTrue);
        final List<MarkerData> stored = markers.markersFor(
          document,
          owner: 'lsp:test',
        );
        expect(stored, hasLength(1));
        expect(stored.single.range.startLineNumber, 2);
        expect(stored.single.range.startColumn, 3);
        expect(stored.single.range.endColumn, 5);
        expect(stored.single.severity, MarkerSeverity.warning);
        expect(stored.single.message, 'warn');
        expect(stored.single.code, 'w1');
        expect(stored.single.source, 'dart');
        expect(markers.ownersFor(document), contains('lsp:test'));
      },
    );

    test('looks up the document case-insensitively', () {
      final bool applied = binding.apply(
        LspDocumentDiagnostics(
          uri: 'FILE:///PROJECT/MAIN.DART',
          diagnostics: <LspDiagnostic>[
            LspDiagnostic.fromJson(diag(message: 'case')),
          ],
        ),
      );
      expect(applied, isTrue);
      expect(
        markers.markersFor(document, owner: 'lsp:test').single.message,
        'case',
      );
    });

    test('drops diagnostics for untracked/closed documents', () {
      final bool applied = binding.apply(
        LspDocumentDiagnostics(
          uri: 'file:///other.dart',
          diagnostics: <LspDiagnostic>[LspDiagnostic.fromJson(diag())],
        ),
      );
      expect(applied, isFalse);
      expect(markers.markersFor(document), isEmpty);

      documents.untrack('file:///Project/Main.dart');
      expect(
        binding.apply(
          LspDocumentDiagnostics(
            uri: 'file:///Project/Main.dart',
            diagnostics: <LspDiagnostic>[LspDiagnostic.fromJson(diag())],
          ),
        ),
        isFalse,
      );
      expect(markers.markersFor(document), isEmpty);
    });

    test('an empty list clears the owner', () {
      binding.apply(
        LspDocumentDiagnostics(
          uri: 'file:///Project/Main.dart',
          diagnostics: <LspDiagnostic>[LspDiagnostic.fromJson(diag())],
        ),
      );
      expect(markers.markersFor(document, owner: 'lsp:test'), hasLength(1));
      binding.apply(
        const LspDocumentDiagnostics(
          uri: 'file:///Project/Main.dart',
          diagnostics: <LspDiagnostic>[],
        ),
      );
      expect(markers.markersFor(document, owner: 'lsp:test'), isEmpty);
      expect(markers.ownersFor(document), isNot(contains('lsp:test')));
    });

    test('replaces the previous list on a second publish', () {
      binding.apply(
        LspDocumentDiagnostics(
          uri: 'file:///Project/Main.dart',
          diagnostics: <LspDiagnostic>[
            LspDiagnostic.fromJson(diag(message: 'old')),
          ],
        ),
      );
      binding.apply(
        LspDocumentDiagnostics(
          uri: 'file:///Project/Main.dart',
          diagnostics: <LspDiagnostic>[
            LspDiagnostic.fromJson(diag(message: 'new1')),
            LspDiagnostic.fromJson(diag(message: 'new2')),
          ],
        ),
      );
      expect(
        markers
            .markersFor(document, owner: 'lsp:test')
            .map((MarkerData m) => m.message),
        <String>['new1', 'new2'],
      );
    });

    test(
      'drops stale diagnostics whose version is older than the document',
      () {
        final Document edited = Document.create('abc');
        documents.untrack('file:///Project/Main.dart');
        documents.track('file:///Project/Main.dart', 'dart', edited);
        edited.applyEdits(<ValidAnnotatedEditOperation>[
          ValidAnnotatedEditOperation(
            null,
            Range(1, 1, 1, 1),
            'x',
            false,
            false,
            false,
          ),
        ]);
        expect(edited.getVersionId(), 1);

        final LspDocumentDiagnostics stale = LspDocumentDiagnostics(
          uri: 'file:///Project/Main.dart',
          version: 0,
          diagnostics: <LspDiagnostic>[
            LspDiagnostic.fromJson(diag(message: 'stale')),
          ],
        );
        expect(binding.apply(stale), isFalse);
        expect(markers.markersFor(edited, owner: 'lsp:test'), isEmpty);

        final LspDocumentDiagnostics current = LspDocumentDiagnostics(
          uri: 'file:///Project/Main.dart',
          version: 1,
          diagnostics: <LspDiagnostic>[
            LspDiagnostic.fromJson(diag(message: 'current')),
          ],
        );
        expect(binding.apply(current), isTrue);
        expect(
          markers.markersFor(edited, owner: 'lsp:test').single.message,
          'current',
        );
      },
    );

    test('accepts diagnostics without a version (upstream behaviour)', () {
      final bool applied = binding.apply(
        LspDocumentDiagnostics(
          uri: 'file:///Project/Main.dart',
          diagnostics: <LspDiagnostic>[
            LspDiagnostic.fromJson(diag(message: 'versionless')),
          ],
        ),
      );
      expect(applied, isTrue);
    });

    test('clearForDocument and clearAll remove only this owner', () {
      binding.apply(
        LspDocumentDiagnostics(
          uri: 'file:///Project/Main.dart',
          diagnostics: <LspDiagnostic>[LspDiagnostic.fromJson(diag())],
        ),
      );
      markers.setMarkers(document, 'builtin:dart', <MarkerData>[
        MarkerData(
          range: Range(1, 1, 1, 2),
          severity: MarkerSeverity.hint,
          message: 'builtin',
        ),
      ]);
      binding.clearForDocument(document);
      expect(markers.markersFor(document, owner: 'lsp:test'), isEmpty);
      expect(markers.markersFor(document, owner: 'builtin:dart'), hasLength(1));

      final Document second = Document.create('x');
      documents.track('file:///second.dart', 'dart', second);
      binding.apply(
        LspDocumentDiagnostics(
          uri: 'file:///second.dart',
          diagnostics: <LspDiagnostic>[LspDiagnostic.fromJson(diag())],
        ),
      );
      expect(markers.markersFor(second, owner: 'lsp:test'), hasLength(1));
      binding.clearAll();
      expect(markers.markersFor(second, owner: 'lsp:test'), isEmpty);
      expect(markers.markersFor(document, owner: 'lsp:test'), isEmpty);
      expect(markers.markersFor(document, owner: 'builtin:dart'), hasLength(1));
    });
  });
}
