// LSP ↔ Monaco coordinate/severity conversions and the shared LSP position
// types used by diagnostics and document sync.
//
// LSP positions are 0-based `(line, character)` with UTF-16 code units for
// characters (the default `positionEncoding`); Monaco positions/ranges are
// 1-based with the same UTF-16 column units. The conversion is therefore a
// pure +1 / -1 shift on both axes, including for emoji/surrogate pairs.
//
// Upstream monaco-lsp-client keeps these helpers in
// `languageFeatures/common.ts` + `TextDocumentSynchronizer.ts`; this Dart core
// keeps them under `lsp/` so the core has no dependency on the language layer.

import '../language/marker_service.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';

/// A 0-based LSP position (`line`, `character`).
class LspPosition {
  const LspPosition({required this.line, required this.character});

  final int line;
  final int character;

  factory LspPosition.fromJson(Object? json) {
    if (json is! Map) {
      throw const FormatException('LSP position must be a JSON object');
    }
    return LspPosition(
      line: _readNonNegativeInt(json['line'], 'line'),
      character: _readNonNegativeInt(json['character'], 'character'),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'line': line,
    'character': character,
  };

  @override
  String toString() => 'LspPosition($line, $character)';

  @override
  bool operator ==(Object other) =>
      other is LspPosition &&
      other.line == line &&
      other.character == character;

  @override
  int get hashCode => Object.hash(line, character);
}

/// A 0-based LSP range with an inclusive [start] and exclusive [end].
class LspRange {
  const LspRange({required this.start, required this.end});

  final LspPosition start;
  final LspPosition end;

  factory LspRange.fromJson(Object? json) {
    if (json is! Map) {
      throw const FormatException('LSP range must be a JSON object');
    }
    return LspRange(
      start: LspPosition.fromJson(json['start']),
      end: LspPosition.fromJson(json['end']),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'start': start.toJson(),
    'end': end.toJson(),
  };

  /// Converts to Monaco's 1-based [Range].
  Range toMonacoRange() => lspRangeToMonacoRange(this);

  /// Converts a Monaco 1-based [Range]. Out-of-range values are not clamped.
  static LspRange fromMonacoRange(Range range) => monacoRangeToLspRange(range);

  @override
  String toString() => 'LspRange($start -> $end)';

  @override
  bool operator ==(Object other) =>
      other is LspRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// LSP 0-based position → Monaco 1-based [Position].
Position lspPositionToMonacoPosition(LspPosition position) =>
    Position(position.line + 1, position.character + 1);

/// Monaco 1-based [Position] → LSP 0-based position.
LspPosition monacoPositionToLspPosition(Position position) =>
    LspPosition(line: position.lineNumber - 1, character: position.column - 1);

/// LSP 0-based range → Monaco 1-based [Range].
Range lspRangeToMonacoRange(LspRange range) => Range(
  range.start.line + 1,
  range.start.character + 1,
  range.end.line + 1,
  range.end.character + 1,
);

/// Monaco 1-based [Range] → LSP 0-based range.
LspRange monacoRangeToLspRange(Range range) => LspRange(
  start: LspPosition(
    line: range.startLineNumber - 1,
    character: range.startColumn - 1,
  ),
  end: LspPosition(
    line: range.endLineNumber - 1,
    character: range.endColumn - 1,
  ),
);

/// LSP `DiagnosticSeverity` (1 error … 4 hint) → [MarkerSeverity].
///
/// Omitted/unknown severities default to [MarkerSeverity.error], matching
/// upstream `toMonacoDiagnosticSeverity`.
MarkerSeverity lspSeverityToMarkerSeverity(int? severity) {
  switch (severity) {
    case 2:
      return MarkerSeverity.warning;
    case 3:
      return MarkerSeverity.info;
    case 4:
      return MarkerSeverity.hint;
    default:
      return MarkerSeverity.error;
  }
}

/// [MarkerSeverity] → LSP `DiagnosticSeverity` (1 error … 4 hint).
int markerSeverityToLspSeverity(MarkerSeverity severity) {
  switch (severity) {
    case MarkerSeverity.error:
      return 1;
    case MarkerSeverity.warning:
      return 2;
    case MarkerSeverity.info:
      return 3;
    case MarkerSeverity.hint:
      return 4;
  }
}

int _readNonNegativeInt(Object? value, String name) {
  if (value is int) {
    if (value < 0) {
      throw FormatException('LSP $name must be non-negative, got $value');
    }
    return value;
  }
  if (value is num && value == value.truncate()) {
    final int integer = value.toInt();
    if (integer < 0) {
      throw FormatException('LSP $name must be non-negative, got $value');
    }
    return integer;
  }
  throw FormatException('LSP $name must be an integer, got $value');
}
