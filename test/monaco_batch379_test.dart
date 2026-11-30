import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/modes/supports/rich_edit_brackets.test.dart'
    as reb;
import 'package:semi_design_flutter/src/monaco/editor/test/common/modes/supports/electric_character.test.dart'
    as ec;

void main() {
  group('richEditBrackets.test.ts (1:1 translated mocha suite)', () {
    test('all 10 cases', () => reb.runAll());
  });
  group('electricCharacter.test.ts (1:1 translated mocha suite)', () {
    test('both cases', () => ec.runAll());
  });
}
