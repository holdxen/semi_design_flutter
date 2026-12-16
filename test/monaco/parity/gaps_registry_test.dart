import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('gaps.md covers every numbered finding in the audit', () {
    final String audit =
        File('docs/monaco_upstream_appearance_behavior_diff.md').readAsStringSync();
    final RegExp heading = RegExp(
      r'^### (\d+\.\d+) \[P[012]\]\[[^\]]+\]',
      multiLine: true,
    );
    final Set<String> auditIds = heading
        .allMatches(audit)
        .map((Match m) => m.group(1)!)
        .where((String id) => !id.startsWith('0.'))
        .toSet();

    final String gaps =
        File('docs/monaco_parity/gaps.md').readAsStringSync();
    final RegExp row = RegExp(
      r'^\| G-(\d+\.\d+) \| (P[012]) \| ([^|]+) \| ([^|]+) \| (M\d) \| '
      r'(open|in_progress|verified|partial|wontfix) \|',
      multiLine: true,
    );
    final Set<String> gapIds = <String>{};
    for (final Match m in row.allMatches(gaps)) {
      gapIds.add(m.group(1)!);
    }

    expect(auditIds.length, 78);
    expect(gapIds, auditIds);
  });
}
