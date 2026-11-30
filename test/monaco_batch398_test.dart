import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/services/find_section_headers.test.dart'
    as fsh;

void main() {
  group('findSectionHeaders.test.ts (1:1 translated mark-header cases)', () {
    test('6 core cases', () => fsh.runAll());
  });
}
