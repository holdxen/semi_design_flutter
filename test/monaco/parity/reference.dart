import 'dart:convert';
import 'dart:io';

/// Loads a committed upstream snapshot from docs/monaco_parity/reference.
Map<String, Object?> loadReference(String fileName) {
  final File file = File('docs/monaco_parity/reference/$fileName');
  if (!file.existsSync()) {
    throw StateError(
      'Missing ${file.path}. Run `node tool/monaco_reference/capture.mjs` first.',
    );
  }
  return jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
}

/// Reads a nested value from a reference map using a dotted path.
Object? referenceValue(Map<String, Object?> root, String path) {
  Object? value = root;
  for (final String part in path.split('.')) {
    if (value is Map) {
      value = value[part];
    } else {
      return null;
    }
  }
  return value;
}
