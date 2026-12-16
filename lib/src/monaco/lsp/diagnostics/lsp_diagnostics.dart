// LSP diagnostic model and its conversion to the repo's existing MarkerData.
//
// `MarkerService` (lib/src/monaco/language/marker_service.dart) is not
// modified: its `MarkerData` carries range/severity/message/source/code and is
// keyed by the `Document` object. `LspDiagnostic` keeps the full LSP payload
// (tags, relatedInformation, data) for hosts that can use it; `toMarkerData`
// maps only the fields `MarkerData` can represent.
//
// Upstream monaco-lsp-client stringifies numeric diagnostic codes
// (`typeof code === 'string' ? code : code?.toString()`). `MarkerData.code` is
// `Object?`, so this conversion preserves the original int/string instead of
// losing the type; the marker code therefore compares equal to the LSP code.

import '../../language/marker_service.dart';
import '../../textbuffer/range.dart';
import '../lsp_converters.dart';

/// LSP `DiagnosticSeverity` with its wire code.
enum LspDiagnosticSeverity {
  error(1),
  warning(2),
  information(3),
  hint(4);

  const LspDiagnosticSeverity(this.code);

  final int code;

  /// Maps a wire severity. Omitted or unknown values become [error], matching
  /// upstream `toMonacoDiagnosticSeverity`.
  static LspDiagnosticSeverity fromCode(Object? code) {
    if (code is num) {
      switch (code.toInt()) {
        case 2:
          return warning;
        case 3:
          return information;
        case 4:
          return hint;
      }
    }
    return error;
  }

  /// Converts to the repo's existing [MarkerSeverity].
  MarkerSeverity toMarkerSeverity() => switch (this) {
    error => MarkerSeverity.error,
    warning => MarkerSeverity.warning,
    information => MarkerSeverity.info,
    hint => MarkerSeverity.hint,
  };
}

/// One LSP `Diagnostic` (0-based range).
class LspDiagnostic {
  const LspDiagnostic({
    required this.range,
    required this.severity,
    required this.message,
    this.code,
    this.source,
    this.tags,
    this.relatedInformation,
    this.data,
  });

  final LspRange range;
  final LspDiagnosticSeverity severity;
  final String message;

  /// `int` or `String`; preserved as-is in [MarkerData.code].
  final Object? code;
  final String? source;

  /// LSP `DiagnosticTag` values (`1` unnecessary, `2` deprecated).
  ///
  /// Kept on the model; [MarkerData] has no tag field in this repo version.
  final List<int>? tags;

  /// LSP `DiagnosticRelatedInformation` entries, preserved verbatim.
  final List<Object?>? relatedInformation;

  /// Opaque server data (`data`), preserved for later resolve calls.
  final Object? data;

  /// Parses one diagnostic. Throws [FormatException] for a malformed entry.
  factory LspDiagnostic.fromJson(Object? json) {
    if (json is! Map) {
      throw const FormatException('LSP diagnostic must be a JSON object');
    }
    final Object? message = json['message'];
    if (message is! String) {
      throw const FormatException('LSP diagnostic "message" must be a string');
    }
    final Object? rawCode = json['code'];
    if (rawCode != null && rawCode is! int && rawCode is! String) {
      throw const FormatException(
        'LSP diagnostic "code" must be an int or string',
      );
    }
    final Object? rawSource = json['source'];
    if (rawSource != null && rawSource is! String) {
      throw const FormatException('LSP diagnostic "source" must be a string');
    }
    final String? source = rawSource is String ? rawSource : null;
    final Object? rawTags = json['tags'];
    List<int>? tags;
    if (rawTags is List) {
      tags = <int>[
        for (final Object? tag in rawTags)
          if (tag is num) tag.toInt(),
      ];
    } else if (rawTags != null) {
      throw const FormatException('LSP diagnostic "tags" must be a list');
    }
    final Object? rawRelated = json['relatedInformation'];
    if (rawRelated != null && rawRelated is! List) {
      throw const FormatException(
        'LSP diagnostic "relatedInformation" must be a list',
      );
    }

    return LspDiagnostic(
      range: LspRange.fromJson(json['range']),
      severity: LspDiagnosticSeverity.fromCode(json['severity']),
      message: message,
      code: rawCode,
      source: source,
      tags: tags,
      relatedInformation: rawRelated == null
          ? null
          : List<Object?>.unmodifiable(rawRelated as List),
      data: json['data'],
    );
  }

  /// Converts to a [MarkerData] (Monaco 1-based range).
  ///
  /// [tags] and [relatedInformation] have no `MarkerData` counterpart and are
  /// not represented; [code] is passed through unchanged.
  MarkerData toMarkerData() => MarkerData(
    range: lspRangeToMonacoRange(range),
    severity: severity.toMarkerSeverity(),
    message: message,
    source: source,
    code: code,
  );
}

/// All diagnostics published for one document by one notification.
class LspDocumentDiagnostics {
  const LspDocumentDiagnostics({
    required this.uri,
    required this.diagnostics,
    this.version,
  });

  /// URI as sent by the server.
  final String uri;

  /// Document version the diagnostics were computed for, when provided.
  final int? version;

  final List<LspDiagnostic> diagnostics;

  /// Marker representations in the same order as [diagnostics].
  List<MarkerData> get markers => <MarkerData>[
    for (final LspDiagnostic d in diagnostics) d.toMarkerData(),
  ];

  /// The Monaco ranges of the diagnostics (1-based), for host convenience.
  List<Range> get ranges => <Range>[
    for (final LspDiagnostic d in diagnostics) d.range.toMonacoRange(),
  ];
}
