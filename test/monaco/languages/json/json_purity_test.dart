// Purity guard for the JSON language core.
//
// The parser/formatter/symbols/folding/selection/color files must not depend on
// Flutter, the editor controller, or `Document`, so the core can run inside an
// isolate (or a pure Dart VM test) and be reused by a future worker. Only
// `json_provider_bindings.dart`, `json_executor.dart`, `json_language_mode.dart`
// and `json_bindings.dart` form the integration seam and may import the existing
// provider types / `Document`; the pure barrel `json.dart` does not export them.
// `dart:async` (`Future`) is pure and isolate-safe, so it is allowed for the
// async host-schema-loading seam (`json_schema_request.dart`).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const Set<String> _bindingFiles = <String>{
  'json_provider_bindings.dart',
  'json_executor.dart',
  'json_language_mode.dart',
  'json_bindings.dart',
};

const String _coreDirectory = 'lib/src/monaco/languages/json';

/// Allowed imports for pure core files (plus local files in the same dir).
const Set<String> _allowedExternalImports = <String>{
  'dart:async',
  'dart:convert',
  '../../textbuffer/position.dart',
  '../../textbuffer/range.dart',
  '../../language/marker_service.dart',
  '../../language/language_configuration.dart',
};

void main() {
  group('JSON core purity', () {
    final Directory dir = Directory(_coreDirectory);
    final List<File> files = dir
        .listSync()
        .whereType<File>()
        .where((File f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((File a, File b) => a.path.compareTo(b.path));

    test('core files exist', () {
      expect(files, isNotEmpty);
      expect(
        files.map((File f) => f.uri.pathSegments.last),
        containsAll(<String>[
          'json.dart',
          'json_scanner.dart',
          'json_parser.dart',
          'json_formatter.dart',
          'json_document_symbols.dart',
          'json_folding.dart',
          'json_selection_ranges.dart',
          'json_colors.dart',
          'json_completion.dart',
          'json_hover.dart',
          'json_schema.dart',
          'json_schema_request.dart',
          'json_schema_refs.dart',
          'json_schema_validation.dart',
          'json_utils.dart',
          'json_language_service.dart',
          'json_language_metadata.dart',
          'json_diagnostics.dart',
          'json_text_document.dart',
          'json_provider_bindings.dart',
          'json_bindings.dart',
        ]),
      );
    });

    test('pure core files never import Flutter, dart:ui, controller or Document',
        () {
      final RegExp importPattern = RegExp(
        r"^\s*(?:import|export)\s+'([^']+)'",
        multiLine: true,
      );
      final List<String> violations = <String>[];
      for (final File file in files) {
        final String name = file.uri.pathSegments.last;
        if (_bindingFiles.contains(name)) continue;
        final String content = file.readAsStringSync();
        for (final RegExpMatch match in importPattern.allMatches(content)) {
          final String uri = match.group(1)!;
          if (uri.startsWith('dart:')) {
            if (!_allowedExternalImports.contains(uri)) {
              violations.add('$name imports $uri');
            }
            continue;
          }
          if (uri.startsWith('package:flutter') || uri.startsWith('package:semi_design_flutter/')) {
            violations.add('$name imports $uri');
            continue;
          }
          if (uri.contains('controller/') ||
              uri.contains('textbuffer/document.dart') ||
              uri.contains('editor_view/')) {
            violations.add('$name imports $uri');
            continue;
          }
          // Relative imports must stay inside the JSON directory or use an
          // explicitly allowed pure type.
          final bool local = !uri.contains('/');
          if (!local && !_allowedExternalImports.contains(uri)) {
            violations.add('$name imports $uri');
          }
        }
      }
      expect(violations, isEmpty);
    });

    test('pure barrel does not re-export the bindings seam', () {
      final String barrel =
          File('$_coreDirectory/json.dart').readAsStringSync();
      expect(barrel, isNot(contains("export 'json_provider_bindings.dart'")));
      expect(barrel, contains("export 'json_language_service.dart'"));
      expect(barrel, contains("export 'json_parser.dart'"));
      // json_bindings.dart is the explicit integration import.
      final String bindings =
          File('$_coreDirectory/json_bindings.dart').readAsStringSync();
      expect(bindings, contains("export 'json_provider_bindings.dart'"));
    });

    test('pure entrypoint closure contains no Flutter import string', () {
      // Follow local imports/exports transitively from json.dart (excluding the
      // bindings files) and assert none mention Flutter or the controller.
      final RegExp referencePattern = RegExp(
        r"^\s*(?:import|export)\s+'([^']+)'",
        multiLine: true,
      );
      final Set<String> visited = <String>{};
      final List<String> queue = <String>['json.dart'];
      final List<String> offenders = <String>[];
      while (queue.isNotEmpty) {
        final String name = queue.removeLast();
        if (!visited.add(name)) continue;
        final File file = File('$_coreDirectory/$name');
        expect(file.existsSync(), isTrue, reason: name);
        final String content = file.readAsStringSync();
        for (final RegExpMatch match in referencePattern.allMatches(content)) {
          final String uri = match.group(1)!;
          if (uri.startsWith('dart:')) {
            if (!_allowedExternalImports.contains(uri)) {
              offenders.add('$name -> $uri');
            }
            continue;
          }
          if (uri.startsWith('package:flutter') ||
              uri.startsWith('package:semi_design_flutter/')) {
            offenders.add('$name -> $uri');
            continue;
          }
          if (!uri.contains('/')) {
            queue.add(uri);
          } else if (_allowedExternalImports.contains(uri)) {
            // Allowed pure external type; it is verified separately below.
            continue;
          } else {
            offenders.add('$name -> $uri');
          }
        }
      }
      expect(offenders, isEmpty);
      expect(visited, isNot(contains('json_provider_bindings.dart')));
      expect(visited, isNot(contains('json_bindings.dart')));
    });

    test('allowed external pure types really are Flutter-free', () {
      for (final String path in <String>[
        'lib/src/monaco/textbuffer/position.dart',
        'lib/src/monaco/textbuffer/range.dart',
        'lib/src/monaco/language/marker_service.dart',
        'lib/src/monaco/language/language_configuration.dart',
      ]) {
        final String content = File(path).readAsStringSync();
        expect(
          content.contains('package:flutter'),
          isFalse,
          reason: '$path must stay Flutter-free for the JSON core',
        );
      }
    });
  });
}
