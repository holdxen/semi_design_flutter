import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/browser/commands/trim_trailing_whitespace_command.test.dart'
    as ttw;

void main() {
  group('trimTrailingWhitespaceCommand.test.ts (1:1 translated mocha suite)', () {
    test('remove trailing whitespace', () => ttw.runAll());
  });
}
