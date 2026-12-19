// Port of VSCode `bfbf12b35b9`
// `src/vs/editor/test/common/model/bracketPairColorizer/smallImmutableSet.test.ts`
// (suite `Bracket Pair Colorizer - ImmutableSet`, 2 `test(...)` cases, 0 skips).
//
// Both cases are copied assertion-for-assertion; only the imports differ
// (`DenseKeyProvider`/`SmallImmutableSet` live in
// `lib/src/monaco/textbuffer/small_immutable_set.dart` in the port).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/small_immutable_set.dart';

void main() {
  group('Bracket Pair Colorizer - ImmutableSet', () {
    test('Basic', () {
      final DenseKeyProvider<String> keyProvider = DenseKeyProvider<String>();

      final SmallImmutableSet<String> empty =
          SmallImmutableSet.getEmpty<String>();
      final SmallImmutableSet<String> items1 = empty.add('item1', keyProvider);
      final SmallImmutableSet<String> items12 = items1.add('item2', keyProvider);
      final SmallImmutableSet<String> items2 = empty.add('item2', keyProvider);
      final SmallImmutableSet<String> items21 = items2.add('item1', keyProvider);

      final SmallImmutableSet<String> items3 = empty.add('item3', keyProvider);

      expect(items12.intersects(items1), isTrue);
      expect(items12.has('item1', keyProvider), isTrue);

      expect(items12.intersects(items3), isFalse);
      expect(items12.has('item3', keyProvider), isFalse);

      expect(items21.equals(items12), isTrue);
      expect(items21.equals(items2), isFalse);
    });

    test('Many Elements', () {
      final DenseKeyProvider<String> keyProvider = DenseKeyProvider<String>();

      SmallImmutableSet<String> set = SmallImmutableSet.getEmpty<String>();

      for (int i = 0; i < 100; i++) {
        keyProvider.getKey('item$i');
        if (i % 2 == 0) {
          set = set.add('item$i', keyProvider);
        }
      }

      for (int i = 0; i < 100; i++) {
        expect(set.has('item$i', keyProvider), i % 2 == 0);
      }
    });
  });
}
