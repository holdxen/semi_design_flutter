// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/view_layout/lineHeights.test.ts
// Translated 1:1. The 37 mocha cases become Dart functions with `assert`.
// `ensureNoDisposablesAreLeakedInTestSuite()` is a suite-level harness hook and
// is intentionally omitted here (the outer runner performs that check).
// ---------------------------------------------------------------------------

import '../../../common/view_layout/line_heights.dart'
    show CustomLineHeightData, LineHeightsManager;

/// Replay recorder: keeps every asserted (actual, expected) pair per case.
String currentCase = '';
final Map<String, List<List<Object?>>> records = <String, List<List<Object?>>>{};

void _check(Object? actual, Object? expected) {
  assert(actual == expected);
  (records[currentCase] ??= <List<Object?>>[]).add(<Object?>[
    actual.toString(),
    expected.toString(),
  ]);
}


/// 1:1: `test('default line height is used when no custom heights exist')`.
void test_default_line_height_is_used_when_no_custom_heights_exist() {
  currentCase = 'default line height is used when no custom heights exist';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  // Check individual line heights
  _check(manager.heightForLineNumber(1), 10);
  _check(manager.heightForLineNumber(5), 10);
  _check(manager.heightForLineNumber(100), 10);
  // Check accumulated heights
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 10);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 50);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(10), 100);
}

/// 1:1: `test('can change default line height')`.
void test_can_change_default_line_height() {
  currentCase = 'can change default line height';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.defaultLineHeight = 20;
  // Check individual line heights
  _check(manager.heightForLineNumber(1), 20);
  _check(manager.heightForLineNumber(5), 20);
  // Check accumulated heights
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 20);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 100);
}

/// 1:1: `test('can add single custom line height')`.
void test_can_add_single_custom_line_height() {
  currentCase = 'can add single custom line height';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 20);
  // Check individual line heights
  _check(manager.heightForLineNumber(1), 10);
  _check(manager.heightForLineNumber(2), 10);
  _check(manager.heightForLineNumber(3), 20);
  _check(manager.heightForLineNumber(4), 10);
  // Check accumulated heights
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 10);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(2), 20);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 40);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 50);
}

/// 1:1: `test('can add multiple custom line heights')`.
void test_can_add_multiple_custom_line_heights() {
  currentCase = 'can add multiple custom line heights';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 2, 2, 15);
  manager.insertOrChangeCustomLineHeight('dec2', 4, 4, 25);
  // Check individual line heights
  _check(manager.heightForLineNumber(1), 10);
  _check(manager.heightForLineNumber(2), 15);
  _check(manager.heightForLineNumber(3), 10);
  _check(manager.heightForLineNumber(4), 25);
  _check(manager.heightForLineNumber(5), 10);
  // Check accumulated heights
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 10);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(2), 25);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 35);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 60);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 70);
}

/// 1:1: `test('can add range of custom line heights')`.
void test_can_add_range_of_custom_line_heights() {
  currentCase = 'can add range of custom line heights';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 2, 4, 15);
  // Check individual line heights
  _check(manager.heightForLineNumber(1), 10);
  _check(manager.heightForLineNumber(2), 15);
  _check(manager.heightForLineNumber(3), 15);
  _check(manager.heightForLineNumber(4), 15);
  _check(manager.heightForLineNumber(5), 10);
  // Check accumulated heights
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 10);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(2), 25);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 40);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 55);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 65);
}

/// 1:1: `test('can change existing custom line height')`.
void test_can_change_existing_custom_line_height() {
  currentCase = 'can change existing custom line height';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 20);
  _check(manager.heightForLineNumber(3), 20);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 30);
  _check(manager.heightForLineNumber(3), 30);
  // Check accumulated heights after change
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 50);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 60);
}

/// 1:1: `test('can remove custom line height')`.
void test_can_remove_custom_line_height() {
  currentCase = 'can remove custom line height';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 20);
  _check(manager.heightForLineNumber(3), 20);
  manager.removeCustomLineHeight('dec1');
  _check(manager.heightForLineNumber(3), 10);
  // Check accumulated heights after removal
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 30);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 40);
}

/// 1:1: `test('handles overlapping custom line heights (last one wins)')`.
void test_handles_overlapping_custom_line_heights_last_one_wins() {
  currentCase = 'handles overlapping custom line heights (last one wins)';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 5, 20);
  manager.insertOrChangeCustomLineHeight('dec2', 4, 6, 30);
  _check(manager.heightForLineNumber(2), 10);
  _check(manager.heightForLineNumber(3), 20);
  _check(manager.heightForLineNumber(4), 30);
  _check(manager.heightForLineNumber(5), 30);
  _check(manager.heightForLineNumber(6), 30);
  _check(manager.heightForLineNumber(7), 10);
}

/// 1:1: `test('handles deleting lines before custom line heights')`.
void test_handles_deleting_lines_before_custom_line_heights() {
  currentCase = 'handles deleting lines before custom line heights';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 10, 12, 20);
  manager.onLinesDeleted(5, 7); // Delete lines 5-7
  _check(manager.heightForLineNumber(7), 20); // Was line 10
  _check(manager.heightForLineNumber(8), 20); // Was line 11
  _check(manager.heightForLineNumber(9), 20); // Was line 12
  _check(manager.heightForLineNumber(10), 10);
}

/// 1:1: `test('handles deleting lines overlapping with custom line heights')`.
void test_handles_deleting_lines_overlapping_with_custom_line_heights() {
  currentCase = 'handles deleting lines overlapping with custom line heights';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 5, 10, 20);
  manager.onLinesDeleted(7, 12); // Delete lines 7-12, including part of decoration
  _check(manager.heightForLineNumber(5), 20);
  _check(manager.heightForLineNumber(6), 20);
  _check(manager.heightForLineNumber(7), 10);
}

/// 1:1: `test('handles deleting lines containing custom line heights completely')`.
void test_handles_deleting_lines_containing_custom_line_heights_completely() {
  currentCase = 'handles deleting lines containing custom line heights completely';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 5, 7, 20);
  manager.onLinesDeleted(4, 8); // Delete lines 4-8, completely contains decoration
  // The decoration collapses to a single line which matches the behavior in the text buffer
  _check(manager.heightForLineNumber(3), 10);
  _check(manager.heightForLineNumber(4), 20);
  _check(manager.heightForLineNumber(5), 10);
}

/// 1:1: `test('handles deleting lines at the very beginning')`.
void test_handles_deleting_lines_at_the_very_beginning() {
  currentCase = 'handles deleting lines at the very beginning';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('decA', 1, 1, 40);
  manager.onLinesDeleted(2, 4); // Delete lines 2-4 after the variable line height
  // Check individual line heights
  _check(manager.heightForLineNumber(1), 40);
}

/// 1:1: `test('handles inserting lines before custom line heights')`.
void test_handles_inserting_lines_before_custom_line_heights() {
  currentCase = 'handles inserting lines before custom line heights';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 5, 7, 20);
  manager.onLinesInserted(3, 4); // Insert 2 lines at line 3
  _check(manager.heightForLineNumber(5), 10);
  _check(manager.heightForLineNumber(6), 10);
  _check(manager.heightForLineNumber(7), 20); // Was line 5
  _check(manager.heightForLineNumber(8), 20); // Was line 6
  _check(manager.heightForLineNumber(9), 20); // Was line 7
}

/// 1:1: `test('handles inserting lines inside custom line heights range')`.
void test_handles_inserting_lines_inside_custom_line_heights_range() {
  currentCase = 'handles inserting lines inside custom line heights range';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 5, 7, 20);
  manager.onLinesInserted(6, 7); // Insert 2 lines at line 6
  _check(manager.heightForLineNumber(5), 20);
  _check(manager.heightForLineNumber(6), 20);
  _check(manager.heightForLineNumber(7), 20);
  _check(manager.heightForLineNumber(8), 20);
  _check(manager.heightForLineNumber(9), 20);
}

/// 1:1: `test('changing decoration id maintains custom line height')`.
void test_changing_decoration_id_maintains_custom_line_height() {
  currentCase = 'changing decoration id maintains custom line height';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 5, 7, 20);
  manager.removeCustomLineHeight('dec1');
  manager.insertOrChangeCustomLineHeight('dec2', 5, 7, 20);
  _check(manager.heightForLineNumber(5), 20);
  _check(manager.heightForLineNumber(6), 20);
  _check(manager.heightForLineNumber(7), 20);
}

/// 1:1: `test('accumulates heights correctly with complex setup')`.
void test_accumulates_heights_correctly_with_complex_setup() {
  currentCase = 'accumulates heights correctly with complex setup';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 15);
  manager.insertOrChangeCustomLineHeight('dec2', 5, 7, 20);
  manager.insertOrChangeCustomLineHeight('dec3', 10, 10, 30);
  // Check accumulated heights
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 10);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(2), 20);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 35);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 45);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 65);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(7), 105);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(9), 125);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(10), 155);
}

/// 1:1: `test('partial deletion with multiple lines for the same decoration ID')`.
void test_partial_deletion_with_multiple_lines_for_the_same_decoration_ID() {
  currentCase = 'partial deletion with multiple lines for the same decoration ID';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('decSame', 5, 5, 20);
  manager.insertOrChangeCustomLineHeight('decSame', 6, 6, 25);
  // Delete one line that partially intersects the same decoration
  manager.onLinesDeleted(6, 6);
  // Check individual line heights
  _check(manager.heightForLineNumber(5), 10);
  _check(manager.heightForLineNumber(6), 25);
}

/// 1:1: `test('overlapping decorations use maximum line height')`.
void test_overlapping_decorations_use_maximum_line_height() {
  currentCase = 'overlapping decorations use maximum line height';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('decA', 3, 5, 40);
  manager.insertOrChangeCustomLineHeight('decB', 4, 6, 30);
  // Check individual line heights
  _check(manager.heightForLineNumber(3), 40);
  _check(manager.heightForLineNumber(4), 40);
  _check(manager.heightForLineNumber(5), 40);
  _check(manager.heightForLineNumber(6), 30);
}

/// 1:1: `test('onLinesInserted with same decoration ID extending to inserted line')`.
void test_onLinesInserted_with_same_decoration_ID_extending_to_inserted_line() {
  currentCase = 'onLinesInserted with same decoration ID extending to inserted line';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  // Set up a special line at line 1 with decoration 'decA'
  manager.insertOrChangeCustomLineHeight('decA', 1, 1, 30);
  _check(manager.heightForLineNumber(1), 30);
  _check(manager.heightForLineNumber(2), 10);
  // Insert line 2 to line 2, with the same decoration ID 'decA' covering line 2
  manager.onLinesInserted(2, 2);
  manager.insertOrChangeCustomLineHeight('decA', 2, 2, 30);
  // After insertion, the decoration 'decA' now covers line 2
  // Since insertOrChangeCustomLineHeight removes the old decoration first,
  // line 1 no longer has the custom height, and line 2 gets it
  _check(manager.heightForLineNumber(1), 10);
  _check(manager.heightForLineNumber(2), 30);
  _check(manager.heightForLineNumber(3), 10);
}

/// 1:1: `test('read after single insert without commit')`.
void test_read_after_single_insert_without_commit() {
  currentCase = 'read after single insert without commit';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 20);
  // No commit() call — read should still work
  _check(manager.heightForLineNumber(1), 10);
  _check(manager.heightForLineNumber(3), 20);
  _check(manager.heightForLineNumber(4), 10);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 40);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 50);
}

/// 1:1: `test('read after multiple inserts without commit')`.
void test_read_after_multiple_inserts_without_commit() {
  currentCase = 'read after multiple inserts without commit';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 2, 2, 15);
  manager.insertOrChangeCustomLineHeight('dec2', 4, 4, 25);
  // No commit() call
  _check(manager.heightForLineNumber(2), 15);
  _check(manager.heightForLineNumber(3), 10);
  _check(manager.heightForLineNumber(4), 25);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 60);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 70);
}

/// 1:1: `test('read after remove without commit')`.
void test_read_after_remove_without_commit() {
  currentCase = 'read after remove without commit';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 20);
  _check(manager.heightForLineNumber(3), 20);
  manager.removeCustomLineHeight('dec1');
  // No commit() call
  _check(manager.heightForLineNumber(3), 10);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 30);
}

/// 1:1: `test('insert then remove same decoration without commit')`.
void test_insert_then_remove_same_decoration_without_commit() {
  currentCase = 'insert then remove same decoration without commit';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 20);
  manager.removeCustomLineHeight('dec1');
  // No commit() call — should see default height
  _check(manager.heightForLineNumber(3), 10);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 30);
}

/// 1:1: `test('insert same decoration ID twice without commit replaces first')`.
void test_insert_same_decoration_ID_twice_without_commit_replaces_first() {
  currentCase = 'insert same decoration ID twice without commit replaces first';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 20);
  manager.insertOrChangeCustomLineHeight('dec1', 5, 5, 30);
  // No commit() — second call should replace first
  _check(manager.heightForLineNumber(3), 10);
  _check(manager.heightForLineNumber(5), 30);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 70);
}

/// 1:1: `test('interleaved callers: remove must cancel queued inserts before first flush')`.
void test_interleaved_callers_remove_must_cancel_queued_inserts_before_first_flush() {
  currentCase = 'interleaved callers: remove must cancel queued inserts before first flush';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  // Caller A queues decoration insert.
  manager.insertOrChangeCustomLineHeight('decA', 3, 3, 20);
  // Caller B queues independent insert.
  manager.insertOrChangeCustomLineHeight('decB', 4, 4, 30);
  // Caller A removes its decoration before any flush occurs.
  manager.removeCustomLineHeight('decA');
  // Caller B triggers a structural change that causes queue flush in the middle of commit.
  manager.onLinesInserted(1, 1);
  // decA must stay removed. If queued inserts are not canceled on remove, decA incorrectly survives.
  _check(manager.heightForLineNumber(4), 10);
  _check(manager.heightForLineNumber(5), 30);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 70);
}

/// 1:1: `test('interleaved callers: remove must cancel queued inserts before delete flush')`.
void test_interleaved_callers_remove_must_cancel_queued_inserts_before_delete_flush() {
  currentCase = 'interleaved callers: remove must cancel queued inserts before delete flush';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('decA', 3, 3, 20);
  manager.insertOrChangeCustomLineHeight('decB', 5, 5, 30);
  manager.removeCustomLineHeight('decA');
  manager.onLinesDeleted(1, 1);
  // After deleting line 1, decB shifts from line 5 to line 4.
  // decA must remain removed even though its insert was queued before the remove.
  _check(manager.heightForLineNumber(2), 10);
  _check(manager.heightForLineNumber(3), 10);
  _check(manager.heightForLineNumber(4), 30);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 60);
}

/// 1:1: `test('interleaved: insert, insert, onLinesInserted, onLinesDeleted, remove, remove, insert, insert, read')`.
void test_interleaved_insert_insert_onLinesInserted_onLinesDeleted_remove_remove_insert_insert_read() {
  currentCase = 'interleaved: insert, insert, onLinesInserted, onLinesDeleted, remove, remove, insert, insert, read';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  // Step 1-2: two inserts
  manager.insertOrChangeCustomLineHeight('dec1', 2, 2, 20);
  manager.insertOrChangeCustomLineHeight('dec2', 5, 5, 30);
  // Step 3: insert 2 lines at line 3 (shifts dec2 from line 5 → 7)
  manager.onLinesInserted(3, 4);
  // Step 4: delete line 1 (shifts dec1 from line 2 → 1, dec2 from line 7 → 6)
  manager.onLinesDeleted(1, 1);
  // Step 5-6: remove the two decorations
  manager.removeCustomLineHeight('dec1');
  manager.removeCustomLineHeight('dec2');
  // Step 7-8: two new inserts
  manager.insertOrChangeCustomLineHeight('dec3', 3, 3, 40);
  manager.insertOrChangeCustomLineHeight('dec4', 5, 5, 50);
  // Read — no explicit commit
  _check(manager.heightForLineNumber(1), 10);
  _check(manager.heightForLineNumber(3), 40);
  _check(manager.heightForLineNumber(4), 10);
  _check(manager.heightForLineNumber(5), 50);
  _check(manager.heightForLineNumber(6), 10);
}

/// 1:1: `test('interleaved: insert, onLinesInserted, remove, read')`.
void test_interleaved_insert_onLinesInserted_remove_read() {
  currentCase = 'interleaved: insert, onLinesInserted, remove, read';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 20);
  // Insert 1 line at line 1 → dec1 shifts from 3 → 4
  manager.onLinesInserted(1, 1);
  manager.removeCustomLineHeight('dec1');
  // Read — no explicit commit
  _check(manager.heightForLineNumber(3), 10);
  _check(manager.heightForLineNumber(4), 10);
}

/// 1:1: `test('interleaved: onLinesDeleted, insert, read')`.
void test_interleaved_onLinesDeleted_insert_read() {
  currentCase = 'interleaved: onLinesDeleted, insert, read';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 5, 5, 20);
  // Delete lines 1-2 → dec1 shifts from 5 → 3
  manager.onLinesDeleted(1, 2);
  // Insert a new decoration
  manager.insertOrChangeCustomLineHeight('dec2', 1, 1, 30);
  // Read — no explicit commit
  _check(manager.heightForLineNumber(1), 30);
  _check(manager.heightForLineNumber(2), 10);
  _check(manager.heightForLineNumber(3), 20);
}

/// 1:1: `test('interleaved: insert, onLinesDeleted, insert, read')`.
void test_interleaved_insert_onLinesDeleted_insert_read() {
  currentCase = 'interleaved: insert, onLinesDeleted, insert, read';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 20);
  // Delete line 1 → dec1 should shift from 3 → 2
  manager.onLinesDeleted(1, 1);
  // Add another decoration
  manager.insertOrChangeCustomLineHeight('dec2', 5, 5, 30);
  // Read — no explicit commit
  _check(manager.heightForLineNumber(1), 10);
  _check(manager.heightForLineNumber(2), 20);
  _check(manager.heightForLineNumber(5), 30);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 80);
}

/// 1:1: `test('onLinesInserted then onLinesDeleted without reads between')`.
void test_onLinesInserted_then_onLinesDeleted_without_reads_between() {
  currentCase = 'onLinesInserted then onLinesDeleted without reads between';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 20);
  // Insert 2 lines at line 1 → dec1 moves from 3 → 5
  manager.onLinesInserted(1, 2);
  // Delete line 1 → dec1 moves from 5 → 4
  manager.onLinesDeleted(1, 1);
  // Read
  _check(manager.heightForLineNumber(4), 20);
  _check(manager.heightForLineNumber(3), 10);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 50);
}

/// 1:1: `test('multiple onLinesInserted without reads between')`.
void test_multiple_onLinesInserted_without_reads_between() {
  currentCase = 'multiple onLinesInserted without reads between';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 20);
  // Insert 1 line at line 1 → dec1 at 3 → 4
  manager.onLinesInserted(1, 1);
  // Insert 1 line at line 1 → dec1 at 4 → 5
  manager.onLinesInserted(1, 1);
  // Read
  _check(manager.heightForLineNumber(5), 20);
  _check(manager.heightForLineNumber(3), 10);
  _check(manager.heightForLineNumber(4), 10);
}

/// 1:1: `test('multiple onLinesDeleted without reads between')`.
void test_multiple_onLinesDeleted_without_reads_between() {
  currentCase = 'multiple onLinesDeleted without reads between';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 10, 10, 20);
  // Delete lines 1-2 → dec1 at 10 → 8
  manager.onLinesDeleted(1, 2);
  // Delete lines 1-2 → dec1 at 8 → 6
  manager.onLinesDeleted(1, 2);
  // Read
  _check(manager.heightForLineNumber(6), 20);
  _check(manager.heightForLineNumber(7), 10);
}

/// 1:1: `test('pending insert then onLinesDeleted affecting that line')`.
void test_pending_insert_then_onLinesDeleted_affecting_that_line() {
  currentCase = 'pending insert then onLinesDeleted affecting that line';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  // Insert a decoration at line 3 (pending, not committed)
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 20);
  // Delete line 3 — should remove/collapse the pending decoration
  manager.onLinesDeleted(3, 3);
  // Read — the decoration was on the deleted line
  // The decoration collapses to line 3 (fromLineNumber) per onLinesDeleted behavior
  _check(manager.heightForLineNumber(3), 20);
}

/// 1:1: `test('pending insert then onLinesInserted shifting that line')`.
void test_pending_insert_then_onLinesInserted_shifting_that_line() {
  currentCase = 'pending insert then onLinesInserted shifting that line';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  // Insert a decoration at line 3 (pending, not committed)
  manager.insertOrChangeCustomLineHeight('dec1', 3, 3, 20);
  // Insert 2 lines before it at line 1 → should shift dec1 from 3 → 5
  manager.onLinesInserted(1, 2);
  // Read
  _check(manager.heightForLineNumber(3), 10);
  _check(manager.heightForLineNumber(5), 20);
}

/// 1:1: `test('accumulated heights correct after interleaved ops without commit')`.
void test_accumulated_heights_correct_after_interleaved_ops_without_commit() {
  currentCase = 'accumulated heights correct after interleaved ops without commit';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 2, 2, 15);
  manager.insertOrChangeCustomLineHeight('dec2', 4, 4, 25);
  // No commit — verify accumulated heights
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(1), 10);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(2), 25);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(3), 35);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(4), 60);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(5), 70);
}

/// 1:1: `test('constructor with initial data works without explicit commit')`.
void test_constructor_with_initial_data_works_without_explicit_commit() {
  currentCase = 'constructor with initial data works without explicit commit';
  final List<CustomLineHeightData> data = <CustomLineHeightData>[
    CustomLineHeightData('dec1', 2, 4, 20),
    CustomLineHeightData('dec2', 6, 6, 30),
  ];
  final LineHeightsManager manager = LineHeightsManager(10, data);
  _check(manager.heightForLineNumber(1), 10);
  _check(manager.heightForLineNumber(2), 20);
  _check(manager.heightForLineNumber(3), 20);
  _check(manager.heightForLineNumber(4), 20);
  _check(manager.heightForLineNumber(5), 10);
  _check(manager.heightForLineNumber(6), 30);
  _check(manager.getAccumulatedLineHeightsIncludingLineNumber(6), 110);
}

/// 1:1: `test('deleting line 2 with lineHeightsRemoved re-adding at line 1 moves special line to line 1')`.
void test_deleting_line_2_with_lineHeightsRemoved_re_adding_at_line_1_moves_special_line_to_line_1() {
  currentCase = 'deleting line 2 with lineHeightsRemoved re-adding at line 1 moves special line to line 1';
  final LineHeightsManager manager = LineHeightsManager(10, []);
  manager.insertOrChangeCustomLineHeight('dec1', 2, 2, 20);
  _check(manager.heightForLineNumber(2), 20);
  manager.onLinesDeleted(2, 2);
  manager.insertOrChangeCustomLineHeight('dec1', 1, 1, 20);
  _check(manager.heightForLineNumber(1), 20);
}

void runAll() {
  test_default_line_height_is_used_when_no_custom_heights_exist();
  test_can_change_default_line_height();
  test_can_add_single_custom_line_height();
  test_can_add_multiple_custom_line_heights();
  test_can_add_range_of_custom_line_heights();
  test_can_change_existing_custom_line_height();
  test_can_remove_custom_line_height();
  test_handles_overlapping_custom_line_heights_last_one_wins();
  test_handles_deleting_lines_before_custom_line_heights();
  test_handles_deleting_lines_overlapping_with_custom_line_heights();
  test_handles_deleting_lines_containing_custom_line_heights_completely();
  test_handles_deleting_lines_at_the_very_beginning();
  test_handles_inserting_lines_before_custom_line_heights();
  test_handles_inserting_lines_inside_custom_line_heights_range();
  test_changing_decoration_id_maintains_custom_line_height();
  test_accumulates_heights_correctly_with_complex_setup();
  test_partial_deletion_with_multiple_lines_for_the_same_decoration_ID();
  test_overlapping_decorations_use_maximum_line_height();
  test_onLinesInserted_with_same_decoration_ID_extending_to_inserted_line();
  test_read_after_single_insert_without_commit();
  test_read_after_multiple_inserts_without_commit();
  test_read_after_remove_without_commit();
  test_insert_then_remove_same_decoration_without_commit();
  test_insert_same_decoration_ID_twice_without_commit_replaces_first();
  test_interleaved_callers_remove_must_cancel_queued_inserts_before_first_flush();
  test_interleaved_callers_remove_must_cancel_queued_inserts_before_delete_flush();
  test_interleaved_insert_insert_onLinesInserted_onLinesDeleted_remove_remove_insert_insert_read();
  test_interleaved_insert_onLinesInserted_remove_read();
  test_interleaved_onLinesDeleted_insert_read();
  test_interleaved_insert_onLinesDeleted_insert_read();
  test_onLinesInserted_then_onLinesDeleted_without_reads_between();
  test_multiple_onLinesInserted_without_reads_between();
  test_multiple_onLinesDeleted_without_reads_between();
  test_pending_insert_then_onLinesDeleted_affecting_that_line();
  test_pending_insert_then_onLinesInserted_shifting_that_line();
  test_accumulated_heights_correct_after_interleaved_ops_without_commit();
  test_constructor_with_initial_data_works_without_explicit_commit();
  test_deleting_line_2_with_lineHeightsRemoved_re_adding_at_line_1_moves_special_line_to_line_1();
}
