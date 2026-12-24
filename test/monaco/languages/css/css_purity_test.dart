// Purity guard for the CSS language core.
//
// The parser/formatter/symbols/folding/selection/color/validation files must
// not depend on Flutter, the editor controller, or `Document`, so the core can
// run inside an isolate (or a pure Dart VM test) and be reused by a future
// worker. Only `css_provider_bindings.dart` and `css_bindings.dart` form the
// integration seam and may import the existing provider types / `Document`;
// the pure barrel `css.dart` does not export them.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const Set<String> _bindingFiles = <String>{
  'css_provider_bindings.dart',
  'css_bindings.dart',
};

const String _coreDirectory = 'lib/src/monaco/languages/css';

/// Allowed imports for pure core files (plus local files in the same dir).
const Set<String> _allowedExternalImports = <String>{
  '../../textbuffer/position.dart',
  '../../textbuffer/range.dart',
  '../../language/marker_service.dart',
  '../../language/language_configuration.dart',
};

const List<String> _expectedFiles = <String>[
  'css.dart',
  'css_bindings.dart',
  'css_colors.dart',
  'css_completion.dart',
  'css_completion_data.dart',
  'css_data.dart',
  'css_diagnostics.dart',
  'css_document_links.dart',
  'css_document_symbols.dart',
  'css_entry_description.dart',
  'css_folding.dart',
  'css_formatter.dart',
  'css_hover.dart',
  'css_language_metadata.dart',
  'css_language_service.dart',
  'css_navigation.dart',
  'css_navigation_ast.dart',
  'css_parser.dart',
  'css_provider_bindings.dart',
  'css_scanner.dart',
  'css_selection_ranges.dart',
  'css_selector_printing.dart',
  'css_text_document.dart',
  'css_uri.dart',
  'css_validator.dart',
];

void main() {
  group('CSS core purity', () {
    final Directory dir = Directory(_coreDirectory);
    final List<File> files = dir
        .listSync()
        .whereType<File>()
        .where((File f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((File a, File b) => a.path.compareTo(b.path));

    test('core files exist', () {
      expect(
        files.map((File f) => f.uri.pathSegments.last),
        containsAll(_expectedFiles),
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
            violations.add('$name imports $uri');
            continue;
          }
          if (uri.startsWith('package:flutter') ||
              uri.startsWith('package:semi_design_flutter/')) {
            violations.add('$name imports $uri');
            continue;
          }
          if (uri.contains('controller/') ||
              uri.contains('textbuffer/document.dart') ||
              uri.contains('editor_view/') ||
              uri.contains('language/formatting.dart') ||
              uri.contains('language/color.dart') ||
              uri.contains('language/document_symbol.dart') ||
              uri.contains('language/folding_range.dart') ||
              uri.contains('language/selection_range.dart')) {
            violations.add('$name imports $uri');
            continue;
          }
          // Relative imports must stay inside the CSS directory or use an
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
          File('$_coreDirectory/css.dart').readAsStringSync();
      expect(barrel, isNot(contains("export 'css_provider_bindings.dart'")));
      expect(barrel, isNot(contains("export 'css_bindings.dart'")));
      expect(barrel, contains("export 'css_language_service.dart'"));
      expect(barrel, contains("export 'css_parser.dart'"));
      final String bindings =
          File('$_coreDirectory/css_bindings.dart').readAsStringSync();
      expect(bindings, contains("export 'css_provider_bindings.dart'"));
    });

    test('pure entrypoint closure contains no Flutter import string', () {
      final RegExp referencePattern = RegExp(
        r"^\s*(?:import|export)\s+'([^']+)'",
        multiLine: true,
      );
      final Set<String> visited = <String>{};
      final List<String> queue = <String>['css.dart'];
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
            offenders.add('$name -> $uri');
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
            continue;
          } else {
            offenders.add('$name -> $uri');
          }
        }
      }
      expect(offenders, isEmpty);
      expect(visited, isNot(contains('css_provider_bindings.dart')));
      expect(visited, isNot(contains('css_bindings.dart')));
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
          reason: '$path must stay Flutter-free for the CSS core',
        );
      }
    });
  });
}
