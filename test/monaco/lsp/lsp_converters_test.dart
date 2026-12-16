import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  group('positions and ranges', () {
    test('LSP 0-based → Monaco 1-based', () {
      expect(
        lspPositionToMonacoPosition(const LspPosition(line: 0, character: 0)),
        const Position(1, 1),
      );
      expect(
        lspPositionToMonacoPosition(const LspPosition(line: 2, character: 5)),
        const Position(3, 6),
      );
      expect(
        lspRangeToMonacoRange(
          const LspRange(
            start: LspPosition(line: 0, character: 2),
            end: LspPosition(line: 1, character: 4),
          ),
        ),
        isA<Range>()
            .having((Range r) => r.startLineNumber, 'startLine', 1)
            .having((Range r) => r.startColumn, 'startColumn', 3)
            .having((Range r) => r.endLineNumber, 'endLine', 2)
            .having((Range r) => r.endColumn, 'endColumn', 5),
      );
    });

    test('Monaco 1-based → LSP 0-based (round trip)', () {
      final Range monacoRange = Range(2, 3, 4, 7);
      final LspRange lspRange = monacoRangeToLspRange(monacoRange);
      expect(lspRange.start, const LspPosition(line: 1, character: 2));
      expect(lspRange.end, const LspPosition(line: 3, character: 6));
      expect(lspRange.toMonacoRange(), monacoRange);
      expect(lspRange.toJson(), <String, Object?>{
        'start': <String, Object?>{'line': 1, 'character': 2},
        'end': <String, Object?>{'line': 3, 'character': 6},
      });
      expect(LspRange.fromJson(lspRange.toJson()), lspRange);
    });

    test('JSON positions require non-negative integers', () {
      expect(
        () =>
            LspPosition.fromJson(<String, Object?>{'line': -1, 'character': 0}),
        throwsFormatException,
      );
      expect(
        () => LspPosition.fromJson(<String, Object?>{
          'line': 0,
          'character': 1.5,
        }),
        throwsFormatException,
      );
      expect(
        () => LspPosition.fromJson(<String, Object?>{
          'line': '0',
          'character': 0,
        }),
        throwsFormatException,
      );
      expect(() => LspRange.fromJson(null), throwsFormatException);
    });
  });

  group('severity mapping', () {
    test('LSP diagnostic severity → MarkerSeverity', () {
      expect(lspSeverityToMarkerSeverity(1), MarkerSeverity.error);
      expect(lspSeverityToMarkerSeverity(2), MarkerSeverity.warning);
      expect(lspSeverityToMarkerSeverity(3), MarkerSeverity.info);
      expect(lspSeverityToMarkerSeverity(4), MarkerSeverity.hint);
      // Omitted or unknown severities are errors, as in upstream Monaco.
      expect(lspSeverityToMarkerSeverity(null), MarkerSeverity.error);
      expect(lspSeverityToMarkerSeverity(99), MarkerSeverity.error);
    });

    test('MarkerSeverity → LSP diagnostic severity', () {
      expect(markerSeverityToLspSeverity(MarkerSeverity.error), 1);
      expect(markerSeverityToLspSeverity(MarkerSeverity.warning), 2);
      expect(markerSeverityToLspSeverity(MarkerSeverity.info), 3);
      expect(markerSeverityToLspSeverity(MarkerSeverity.hint), 4);
    });
  });

  group('LspDiagnostic', () {
    Map<String, Object?> diagnosticJson({
      Object? severity = 2,
      Object? code = 'no-unused',
      Object? source = 'dart',
    }) => <String, Object?>{
      'range': <String, Object?>{
        'start': <String, Object?>{'line': 0, 'character': 2},
        'end': <String, Object?>{'line': 0, 'character': 5},
      },
      'severity': severity,
      'code': code,
      'source': source,
      'message': 'Unused variable',
    };

    test('maps to MarkerData with a 1-based range and preserved fields', () {
      final LspDiagnostic diagnostic = LspDiagnostic.fromJson(diagnosticJson());
      final MarkerData marker = diagnostic.toMarkerData();
      expect(marker.range.startLineNumber, 1);
      expect(marker.range.startColumn, 3);
      expect(marker.range.endLineNumber, 1);
      expect(marker.range.endColumn, 6);
      expect(marker.severity, MarkerSeverity.warning);
      expect(marker.message, 'Unused variable');
      expect(marker.source, 'dart');
      expect(marker.code, 'no-unused');
    });

    test('preserves numeric codes instead of stringifying them', () {
      final LspDiagnostic diagnostic = LspDiagnostic.fromJson(
        diagnosticJson(code: 2322),
      );
      expect(diagnostic.code, 2322);
      expect(diagnostic.toMarkerData().code, 2322);
    });

    test('omitted severity defaults to error', () {
      final LspDiagnostic diagnostic = LspDiagnostic.fromJson(
        diagnosticJson(severity: null),
      );
      expect(diagnostic.severity, LspDiagnosticSeverity.error);
      expect(diagnostic.toMarkerData().severity, MarkerSeverity.error);
    });

    test('preserves tags, relatedInformation and data on the LSP model', () {
      final LspDiagnostic diagnostic = LspDiagnostic.fromJson(<String, Object?>{
        ...diagnosticJson(severity: 3),
        'tags': <Object?>[1, 2],
        'relatedInformation': <Object?>[
          <String, Object?>{
            'location': <String, Object?>{
              'uri': 'file:///b.dart',
              'range': <String, Object?>{
                'start': <String, Object?>{'line': 1, 'character': 0},
                'end': <String, Object?>{'line': 1, 'character': 1},
              },
            },
            'message': 'declared here',
          },
        ],
        'data': <String, Object?>{'id': 9},
      });
      expect(diagnostic.tags, <int>[1, 2]);
      expect(diagnostic.relatedInformation, hasLength(1));
      expect(diagnostic.data, <String, Object?>{'id': 9});
      expect(diagnostic.severity, LspDiagnosticSeverity.information);
      expect(diagnostic.toMarkerData().severity, MarkerSeverity.info);
      // MarkerData cannot represent tags/relatedInformation; it still maps.
      expect(diagnostic.toMarkerData().message, 'Unused variable');
    });

    test('rejects malformed diagnostics', () {
      expect(() => LspDiagnostic.fromJson(null), throwsFormatException);
      expect(
        () => LspDiagnostic.fromJson(<String, Object?>{
          ...diagnosticJson(),
          'message': 42,
        }),
        throwsFormatException,
      );
      expect(
        () => LspDiagnostic.fromJson(<String, Object?>{
          ...diagnosticJson(),
          'range': null,
        }),
        throwsFormatException,
      );
      expect(
        () => LspDiagnostic.fromJson(<String, Object?>{
          ...diagnosticJson(),
          'code': 1.5,
        }),
        throwsFormatException,
      );
      expect(
        () => LspDiagnostic.fromJson(<String, Object?>{
          ...diagnosticJson(),
          'tags': 'unnecessary',
        }),
        throwsFormatException,
      );
    });

    test('LspDocumentDiagnostics exposes markers and ranges in order', () {
      final LspDocumentDiagnostics diagnostics = LspDocumentDiagnostics(
        uri: 'file:///a.dart',
        version: 4,
        diagnostics: <LspDiagnostic>[
          LspDiagnostic.fromJson(diagnosticJson(severity: 1)),
          LspDiagnostic.fromJson(diagnosticJson(severity: 4)),
        ],
      );
      expect(diagnostics.markers, hasLength(2));
      expect(
        diagnostics.markers.map((MarkerData m) => m.severity),
        <MarkerSeverity>[MarkerSeverity.error, MarkerSeverity.hint],
      );
      expect(diagnostics.ranges, hasLength(2));
      expect(diagnostics.ranges.first, Range(1, 3, 1, 6));
    });
  });
}
