import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/features/hide_unchanged_regions_feature.dart'
    as feature;

void main() {
  test('dump', () {
    final Map<String, dynamic> truth = jsonDecode(
        File('tool/ts2dart/batch368_truth.json').readAsStringSync())
        as Map<String, dynamic>;
    final Map<String, Object?> out = <String, Object?>{};
    final Map<String, dynamic> configs = (truth['configs'] as Map)
        .cast<String, dynamic>();
    for (final String name in configs.keys) {
      out[name] = feature.replayScenario('scenario', configs[name]!);
    }
    File('/tmp/dart_replay368.json').writeAsStringSync(jsonEncode(out));
  });
}
