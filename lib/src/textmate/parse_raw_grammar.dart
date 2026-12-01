// Port of vscode-textmate `src/parseRawGrammar.ts` @faa1ee7b (v9.4.0).
//
// Chooses a parser by file extension: `.json` → JSON, anything else → XML plist.
//
// Divergence from upstream, deliberate: the TS version branches on
// `DebugFlags.InDebugMode` and, in that mode, uses its own hand-written JSON
// reader (`json.ts`, 521 lines) which records `{filename,line,char}` on every
// parsed object. That metadata only ever surfaces in error messages for malformed
// grammars. The port calls `jsonDecode` unconditionally and omits the location
// key, which drops ~520 lines and changes no token output. `plist.ts` *does*
// keep location support, because the plist reader is needed anyway and the
// feature is nearly free there.
//
// The consequence, stated so it is not mistaken for an oversight: when
// `VSCODE_TEXTMATE_DEBUG` is on, plist grammars still carry locations but JSON
// grammars do not.

import 'dart:convert';

import 'debug.dart';
import 'plist.dart';
import 'raw_grammar.dart';

/// 1:1: `parseRawGrammar`.
///
/// [filePath] decides the format; when null (or not `.json`) the plist reader runs.
RawGrammar parseRawGrammar(String content, [String? filePath]) {
  if (filePath != null && _jsonExtension.hasMatch(filePath)) {
    return _parseJSONGrammar(content, filePath);
  }
  return _parsePLISTGrammar(content, filePath);
}

/// 1:1: `/\.json$/`.
final RegExp _jsonExtension = RegExp(r'\.json$');

/// 1:1: `parseJSONGrammar`.
///
/// See the file header for why the debug branch is not reproduced.
RawGrammar _parseJSONGrammar(String contents, String? filename) {
  final Object? decoded = jsonDecode(contents);
  if (decoded is! Map<String, Object?>) {
    throw StateError(
      'Grammar is not a JSON object'
      '${filename == null ? '' : ' ($filename)'}: '
      '${decoded.runtimeType}',
    );
  }
  return decoded;
}

/// 1:1: `parsePLISTGrammar`.
RawGrammar _parsePLISTGrammar(String contents, String? filename) {
  final Object? parsed = DebugFlags.inDebugMode
      ? parseWithLocation(contents, filename, r'$vscodeTextmateLocation')
      : parsePLIST(contents);
  if (parsed is! Map<String, Object?>) {
    throw StateError(
      'Grammar is not a plist dictionary'
      '${filename == null ? '' : ' ($filename)'}: '
      '${parsed.runtimeType}',
    );
  }
  return parsed;
}
