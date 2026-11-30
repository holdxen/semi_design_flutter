// Generated 1:1 from linesLayout.test.ts with replay recorders.
import 'dart:convert' show jsonEncode;
import '../../../common/view_layout/line_heights.dart' show CustomLineHeightData;
import '../../../common/view_layout/lines_layout.dart'
    show
        EditorWhitespace,
        IWhitespaceChangeAccessor,
        LinesLayout,
        PartialViewLinesViewportData,
        ViewWhitespaceViewportData;

String currentCase = '';
final Map<String, List<Object?>> records = <String, List<Object?>>{};
void _add(List<Object?> entry) =>
    (records[currentCase] ??= <Object?>[]).add(entry);
void _check(Object? a, Object? b) =>
    _add(<Object?>['eq', a.toString(), b.toString()]);
// ignore: unused_element
void _checkNeq(Object? a, Object? b) =>
    _add(<Object?>['neq', a.toString(), b.toString()]);
// ignore: unused_element
void _checkOk(Object? a) => _add(<Object?>['ok', 'true', 'true']);

Object? _norm(Object? v) {
  if (v is List) return <Object?>[
    '@list',
    ...v.map(_norm),
  ];
  if (v is Map) {
    final List<String> keys = v.keys.map((Object? k) => k.toString()).toList()
      ..sort();
    return <Object?>[
      '@obj',
      ...keys.map((String k) => <Object?>[k, _norm(v[k])]),
    ];
  }
  if (v is PartialViewLinesViewportData) {
    return _norm(<String, Object?>{
      'bigNumbersDelta': v.bigNumbersDelta,
      'startLineNumber': v.startLineNumber,
      'endLineNumber': v.endLineNumber,
      'relativeVerticalOffset': v.relativeVerticalOffset,
      'centeredLineNumber': v.centeredLineNumber,
      'completelyVisibleStartLineNumber': v.completelyVisibleStartLineNumber,
      'completelyVisibleEndLineNumber': v.completelyVisibleEndLineNumber,
      'lineHeight': v.lineHeight,
    });
  }
  if (v is ViewWhitespaceViewportData) {
    return _norm(<String, Object?>{
      'id': v.id,
      'afterLineNumber': v.afterLineNumber,
      'verticalOffset': v.verticalOffset,
      'height': v.height,
    });
  }
  if (v is EditorWhitespace) {
    return _norm(<String, Object?>{
      'id': v.id,
      'afterLineNumber': v.afterLineNumber,
      'ordinal': v.ordinal,
      'height': v.height,
      'minWidth': v.minWidth,
      'prefixSum': v.prefixSum,
    });
  }
  return v;
}

void _checkJson(Object? a, Object? b) =>
    _add(<Object?>['json', jsonEncode(_norm(a)), jsonEncode(_norm(b))]);

String insertWhitespace(LinesLayout linesLayout, int afterLineNumber,
    int ordinal, num heightInPx, num minWidth) {
  late String id;
  linesLayout.changeWhitespace((IWhitespaceChangeAccessor accessor) {
    id = accessor.insertWhitespace(afterLineNumber, ordinal, heightInPx, minWidth);
  });
  return id;
}

void changeOneWhitespace(LinesLayout linesLayout, String id,
    int newAfterLineNumber, num newHeight) {
  linesLayout.changeWhitespace((IWhitespaceChangeAccessor accessor) {
    accessor.changeOneWhitespace(id, newAfterLineNumber, newHeight);
  });
}

void removeWhitespace(LinesLayout linesLayout, String id) {
  linesLayout.changeWhitespace((IWhitespaceChangeAccessor accessor) {
    accessor.removeWhitespace(id);
  });
}

// ignore: unused_element
List<EditorWhitespace> _makeInternalWhitespace(List<int> afterLineNumbers,
    [int ordinal = 0]) {
  return afterLineNumbers
      .map((int afterLineNumber) =>
          EditorWhitespace('', afterLineNumber, ordinal, 0, 0))
      .toList();
}

void test_00() {
  currentCase = 'Editor ViewLayout - LinesLayout :: LinesLayout 1';
  final LinesLayout linesLayout = LinesLayout(10, 10, 0, 0, <CustomLineHeightData>[]);
  _check(linesLayout.getLinesTotalHeight(), 100);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 0);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 10);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 20);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 30);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 40);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 50);
  _check(linesLayout.getVerticalOffsetForLineNumber(7), 60);
  _check(linesLayout.getVerticalOffsetForLineNumber(8), 70);
  _check(linesLayout.getVerticalOffsetForLineNumber(9), 80);
  _check(linesLayout.getVerticalOffsetForLineNumber(10), 90);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(1), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(5), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(9), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(10), 2);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(11), 2);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(15), 2);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(19), 2);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(20), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(21), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(29), 3);
  insertWhitespace(linesLayout, 2, 0, 5, 0);
  _check(linesLayout.getLinesTotalHeight(), 105);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 0);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 10);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 25);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 35);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 45);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(1), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(9), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(10), 2);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(20), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(21), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(24), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(25), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(35), 4);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(45), 5);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(104), 10);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(105), 10);
  insertWhitespace(linesLayout, 3, 0, 5, 0);
  insertWhitespace(linesLayout, 4, 0, 5, 0);
  _check(linesLayout.getLinesTotalHeight(), 115);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 0);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 10);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 25);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 40);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 55);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 65);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(1), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(9), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(10), 2);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(19), 2);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(20), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(34), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(35), 4);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(49), 4);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(50), 5);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(64), 5);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(65), 6);
  _check(linesLayout.getVerticalOffsetForWhitespaceIndex(0), 20);
  _check(linesLayout.getVerticalOffsetForWhitespaceIndex(1), 35);
  _check(linesLayout.getVerticalOffsetForWhitespaceIndex(2), 50);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(0), 0);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(19), 0);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(20), 0);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(21), 0);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(22), 0);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(23), 0);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(24), 0);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(25), 1);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(26), 1);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(34), 1);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(35), 1);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(36), 1);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(39), 1);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(40), 2);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(41), 2);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(49), 2);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(50), 2);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(51), 2);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(54), 2);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(55), -1);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(1000), -1);
}

void test_01() {
  currentCase = 'Editor ViewLayout - LinesLayout :: LinesLayout 2';
  final LinesLayout linesLayout = LinesLayout(10, 1, 0, 0, <CustomLineHeightData>[]);
  final String a = insertWhitespace(linesLayout, 2, 0, 5, 0);
  _check(linesLayout.getLinesTotalHeight(), 15);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 0);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 1);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 7);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 8);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 9);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 10);
  _check(linesLayout.getVerticalOffsetForLineNumber(7), 11);
  _check(linesLayout.getVerticalOffsetForLineNumber(8), 12);
  _check(linesLayout.getVerticalOffsetForLineNumber(9), 13);
  _check(linesLayout.getVerticalOffsetForLineNumber(10), 14);
  changeOneWhitespace(linesLayout, a, 2, 10);
  _check(linesLayout.getLinesTotalHeight(), 20);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 0);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 1);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 12);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 13);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 14);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 15);
  _check(linesLayout.getVerticalOffsetForLineNumber(7), 16);
  _check(linesLayout.getVerticalOffsetForLineNumber(8), 17);
  _check(linesLayout.getVerticalOffsetForLineNumber(9), 18);
  _check(linesLayout.getVerticalOffsetForLineNumber(10), 19);
  changeOneWhitespace(linesLayout, a, 5, 10);
  _check(linesLayout.getLinesTotalHeight(), 20);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 0);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 1);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 2);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 3);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 4);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 15);
  _check(linesLayout.getVerticalOffsetForLineNumber(7), 16);
  _check(linesLayout.getVerticalOffsetForLineNumber(8), 17);
  _check(linesLayout.getVerticalOffsetForLineNumber(9), 18);
  _check(linesLayout.getVerticalOffsetForLineNumber(10), 19);
  linesLayout.onLinesDeleted(5, 6);
  _check(linesLayout.getLinesTotalHeight(), 18);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 0);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 1);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 2);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 3);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 14);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 15);
  _check(linesLayout.getVerticalOffsetForLineNumber(7), 16);
  _check(linesLayout.getVerticalOffsetForLineNumber(8), 17);
  linesLayout.onLinesInserted(1, 2);
  _check(linesLayout.getLinesTotalHeight(), 20);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 0);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 1);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 2);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 3);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 4);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 5);
  _check(linesLayout.getVerticalOffsetForLineNumber(7), 16);
  _check(linesLayout.getVerticalOffsetForLineNumber(8), 17);
  _check(linesLayout.getVerticalOffsetForLineNumber(9), 18);
  _check(linesLayout.getVerticalOffsetForLineNumber(10), 19);
  removeWhitespace(linesLayout, a);
  _check(linesLayout.getLinesTotalHeight(), 10);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 0);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 1);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 2);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 3);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 4);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 5);
  _check(linesLayout.getVerticalOffsetForLineNumber(7), 6);
  _check(linesLayout.getVerticalOffsetForLineNumber(8), 7);
  _check(linesLayout.getVerticalOffsetForLineNumber(9), 8);
  _check(linesLayout.getVerticalOffsetForLineNumber(10), 9);
}

void test_02() {
  currentCase = 'Editor ViewLayout - LinesLayout :: LinesLayout Padding';
  final LinesLayout linesLayout = LinesLayout(10, 10, 15, 20, <CustomLineHeightData>[]);
  _check(linesLayout.getLinesTotalHeight(), 135);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 15);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 25);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 35);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 45);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 55);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 65);
  _check(linesLayout.getVerticalOffsetForLineNumber(7), 75);
  _check(linesLayout.getVerticalOffsetForLineNumber(8), 85);
  _check(linesLayout.getVerticalOffsetForLineNumber(9), 95);
  _check(linesLayout.getVerticalOffsetForLineNumber(10), 105);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(10), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(15), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(24), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(25), 2);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(34), 2);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(35), 3);
  insertWhitespace(linesLayout, 2, 0, 5, 0);
  _check(linesLayout.getLinesTotalHeight(), 140);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 15);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 25);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 40);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 50);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(10), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(25), 2);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(34), 2);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(35), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(39), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(40), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(41), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(49), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(50), 4);
  insertWhitespace(linesLayout, 3, 0, 5, 0);
  insertWhitespace(linesLayout, 4, 0, 5, 0);
  _check(linesLayout.getLinesTotalHeight(), 150);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 15);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 25);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 40);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 55);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 70);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 80);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(15), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(24), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(30), 2);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(35), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(39), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(40), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(49), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(50), 4);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(54), 4);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(55), 4);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(64), 4);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(65), 5);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(69), 5);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(70), 5);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(80), 6);
  _check(linesLayout.getVerticalOffsetForWhitespaceIndex(0), 35);
  _check(linesLayout.getVerticalOffsetForWhitespaceIndex(1), 50);
  _check(linesLayout.getVerticalOffsetForWhitespaceIndex(2), 65);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(0), 0);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(34), 0);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(35), 0);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(39), 0);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(40), 1);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(49), 1);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(50), 1);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(54), 1);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(55), 2);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(64), 2);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(65), 2);
  _check(linesLayout.getWhitespaceIndexAtOrAfterVerticallOffset(70), -1);
}

void test_03() {
  currentCase = 'Editor ViewLayout - LinesLayout :: LinesLayout getLineNumberAtOrAfterVerticalOffset';
  final LinesLayout linesLayout = LinesLayout(10, 1, 0, 0, <CustomLineHeightData>[]);
  insertWhitespace(linesLayout, 6, 0, 10, 0);
  _check(linesLayout.getLinesTotalHeight(), 20);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 0);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 1);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 2);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 3);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 4);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 5);
  _check(linesLayout.getVerticalOffsetForLineNumber(7), 16);
  _check(linesLayout.getVerticalOffsetForLineNumber(8), 17);
  _check(linesLayout.getVerticalOffsetForLineNumber(9), 18);
  _check(linesLayout.getVerticalOffsetForLineNumber(10), 19);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(-100), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(-1), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(0), 1);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(1), 2);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(2), 3);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(3), 4);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(4), 5);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(5), 6);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(6), 7);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(7), 7);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(8), 7);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(9), 7);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(10), 7);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(11), 7);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(12), 7);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(13), 7);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(14), 7);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(15), 7);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(16), 7);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(17), 8);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(18), 9);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(19), 10);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(20), 10);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(21), 10);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(22), 10);
  _check(linesLayout.getLineNumberAtOrAfterVerticalOffset(23), 10);
}

void test_04() {
  currentCase = 'Editor ViewLayout - LinesLayout :: LinesLayout getCenteredLineInViewport';
  final LinesLayout linesLayout = LinesLayout(10, 1, 0, 0, <CustomLineHeightData>[]);
  insertWhitespace(linesLayout, 6, 0, 10, 0);
  _check(linesLayout.getLinesTotalHeight(), 20);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 0);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 1);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 2);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 3);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 4);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 5);
  _check(linesLayout.getVerticalOffsetForLineNumber(7), 16);
  _check(linesLayout.getVerticalOffsetForLineNumber(8), 17);
  _check(linesLayout.getVerticalOffsetForLineNumber(9), 18);
  _check(linesLayout.getVerticalOffsetForLineNumber(10), 19);
  _check(linesLayout.getLinesViewportData(0, 1).centeredLineNumber, 1);
  _check(linesLayout.getLinesViewportData(0, 2).centeredLineNumber, 2);
  _check(linesLayout.getLinesViewportData(0, 3).centeredLineNumber, 2);
  _check(linesLayout.getLinesViewportData(0, 4).centeredLineNumber, 3);
  _check(linesLayout.getLinesViewportData(0, 5).centeredLineNumber, 3);
  _check(linesLayout.getLinesViewportData(0, 6).centeredLineNumber, 4);
  _check(linesLayout.getLinesViewportData(0, 7).centeredLineNumber, 4);
  _check(linesLayout.getLinesViewportData(0, 8).centeredLineNumber, 5);
  _check(linesLayout.getLinesViewportData(0, 9).centeredLineNumber, 5);
  _check(linesLayout.getLinesViewportData(0, 10).centeredLineNumber, 6);
  _check(linesLayout.getLinesViewportData(0, 11).centeredLineNumber, 6);
  _check(linesLayout.getLinesViewportData(0, 12).centeredLineNumber, 6);
  _check(linesLayout.getLinesViewportData(0, 13).centeredLineNumber, 6);
  _check(linesLayout.getLinesViewportData(0, 14).centeredLineNumber, 6);
  _check(linesLayout.getLinesViewportData(0, 15).centeredLineNumber, 6);
  _check(linesLayout.getLinesViewportData(0, 16).centeredLineNumber, 6);
  _check(linesLayout.getLinesViewportData(0, 17).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 18).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 19).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 21).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 22).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 23).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 24).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 25).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 26).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 27).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 28).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 29).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 30).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 31).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 32).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 33).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(0, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(1, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(2, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(3, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(4, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(5, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(6, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(7, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(8, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(9, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(10, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(11, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(12, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(13, 20).centeredLineNumber, 7);
  _check(linesLayout.getLinesViewportData(14, 20).centeredLineNumber, 8);
  _check(linesLayout.getLinesViewportData(15, 20).centeredLineNumber, 8);
  _check(linesLayout.getLinesViewportData(16, 20).centeredLineNumber, 9);
  _check(linesLayout.getLinesViewportData(17, 20).centeredLineNumber, 9);
  _check(linesLayout.getLinesViewportData(18, 20).centeredLineNumber, 10);
  _check(linesLayout.getLinesViewportData(19, 20).centeredLineNumber, 10);
  _check(linesLayout.getLinesViewportData(20, 23).centeredLineNumber, 10);
  _check(linesLayout.getLinesViewportData(21, 23).centeredLineNumber, 10);
  _check(linesLayout.getLinesViewportData(22, 23).centeredLineNumber, 10);
}

void test_05() {
  currentCase = 'Editor ViewLayout - LinesLayout :: LinesLayout getLinesViewportData 1';
  final LinesLayout linesLayout = LinesLayout(10, 10, 0, 0, <CustomLineHeightData>[]);
  insertWhitespace(linesLayout, 6, 0, 100, 0);
  _check(linesLayout.getLinesTotalHeight(), 200);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 0);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 10);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 20);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 30);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 40);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 50);
  _check(linesLayout.getVerticalOffsetForLineNumber(7), 160);
  _check(linesLayout.getVerticalOffsetForLineNumber(8), 170);
  _check(linesLayout.getVerticalOffsetForLineNumber(9), 180);
  _check(linesLayout.getVerticalOffsetForLineNumber(10), 190);
  PartialViewLinesViewportData viewportData = linesLayout.getLinesViewportData(0, 50);
  _check(viewportData.startLineNumber, 1);
  _check(viewportData.endLineNumber, 5);
  _check(viewportData.completelyVisibleStartLineNumber, 1);
  _check(viewportData.completelyVisibleEndLineNumber, 5);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[0, 10, 20, 30, 40]);
  viewportData = linesLayout.getLinesViewportData(1, 51);
  _check(viewportData.startLineNumber, 1);
  _check(viewportData.endLineNumber, 6);
  _check(viewportData.completelyVisibleStartLineNumber, 2);
  _check(viewportData.completelyVisibleEndLineNumber, 5);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[0, 10, 20, 30, 40, 50]);
  viewportData = linesLayout.getLinesViewportData(5, 55);
  _check(viewportData.startLineNumber, 1);
  _check(viewportData.endLineNumber, 6);
  _check(viewportData.completelyVisibleStartLineNumber, 2);
  _check(viewportData.completelyVisibleEndLineNumber, 5);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[0, 10, 20, 30, 40, 50]);
  viewportData = linesLayout.getLinesViewportData(10, 60);
  _check(viewportData.startLineNumber, 2);
  _check(viewportData.endLineNumber, 6);
  _check(viewportData.completelyVisibleStartLineNumber, 2);
  _check(viewportData.completelyVisibleEndLineNumber, 6);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[10, 20, 30, 40, 50]);
  viewportData = linesLayout.getLinesViewportData(50, 100);
  _check(viewportData.startLineNumber, 6);
  _check(viewportData.endLineNumber, 6);
  _check(viewportData.completelyVisibleStartLineNumber, 6);
  _check(viewportData.completelyVisibleEndLineNumber, 6);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[50]);
  viewportData = linesLayout.getLinesViewportData(60, 110);
  _check(viewportData.startLineNumber, 7);
  _check(viewportData.endLineNumber, 7);
  _check(viewportData.completelyVisibleStartLineNumber, 7);
  _check(viewportData.completelyVisibleEndLineNumber, 7);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[160]);
  viewportData = linesLayout.getLinesViewportData(65, 115);
  _check(viewportData.startLineNumber, 7);
  _check(viewportData.endLineNumber, 7);
  _check(viewportData.completelyVisibleStartLineNumber, 7);
  _check(viewportData.completelyVisibleEndLineNumber, 7);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[160]);
  viewportData = linesLayout.getLinesViewportData(50, 159);
  _check(viewportData.startLineNumber, 6);
  _check(viewportData.endLineNumber, 6);
  _check(viewportData.completelyVisibleStartLineNumber, 6);
  _check(viewportData.completelyVisibleEndLineNumber, 6);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[50]);
  viewportData = linesLayout.getLinesViewportData(50, 160);
  _check(viewportData.startLineNumber, 6);
  _check(viewportData.endLineNumber, 6);
  _check(viewportData.completelyVisibleStartLineNumber, 6);
  _check(viewportData.completelyVisibleEndLineNumber, 6);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[50]);
  viewportData = linesLayout.getLinesViewportData(51, 161);
  _check(viewportData.startLineNumber, 6);
  _check(viewportData.endLineNumber, 7);
  _check(viewportData.completelyVisibleStartLineNumber, 7);
  _check(viewportData.completelyVisibleEndLineNumber, 7);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[50, 160]);
  viewportData = linesLayout.getLinesViewportData(150, 169);
  _check(viewportData.startLineNumber, 7);
  _check(viewportData.endLineNumber, 7);
  _check(viewportData.completelyVisibleStartLineNumber, 7);
  _check(viewportData.completelyVisibleEndLineNumber, 7);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[160]);
  viewportData = linesLayout.getLinesViewportData(159, 169);
  _check(viewportData.startLineNumber, 7);
  _check(viewportData.endLineNumber, 7);
  _check(viewportData.completelyVisibleStartLineNumber, 7);
  _check(viewportData.completelyVisibleEndLineNumber, 7);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[160]);
  viewportData = linesLayout.getLinesViewportData(160, 169);
  _check(viewportData.startLineNumber, 7);
  _check(viewportData.endLineNumber, 7);
  _check(viewportData.completelyVisibleStartLineNumber, 7);
  _check(viewportData.completelyVisibleEndLineNumber, 7);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[160]);
  viewportData = linesLayout.getLinesViewportData(160, 1000);
  _check(viewportData.startLineNumber, 7);
  _check(viewportData.endLineNumber, 10);
  _check(viewportData.completelyVisibleStartLineNumber, 7);
  _check(viewportData.completelyVisibleEndLineNumber, 10);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[160, 170, 180, 190]);
}

void test_06() {
  currentCase = 'Editor ViewLayout - LinesLayout :: LinesLayout getLinesViewportData 2 & getWhitespaceViewportData';
  final LinesLayout linesLayout = LinesLayout(10, 10, 0, 0, <CustomLineHeightData>[]);
  final String a = insertWhitespace(linesLayout, 6, 0, 100, 0);
  final String b = insertWhitespace(linesLayout, 7, 0, 50, 0);
  _check(linesLayout.getLinesTotalHeight(), 250);
  _check(linesLayout.getVerticalOffsetForLineNumber(1), 0);
  _check(linesLayout.getVerticalOffsetForLineNumber(2), 10);
  _check(linesLayout.getVerticalOffsetForLineNumber(3), 20);
  _check(linesLayout.getVerticalOffsetForLineNumber(4), 30);
  _check(linesLayout.getVerticalOffsetForLineNumber(5), 40);
  _check(linesLayout.getVerticalOffsetForLineNumber(6), 50);
  _check(linesLayout.getVerticalOffsetForLineNumber(7), 160);
  _check(linesLayout.getVerticalOffsetForLineNumber(8), 220);
  _check(linesLayout.getVerticalOffsetForLineNumber(9), 230);
  _check(linesLayout.getVerticalOffsetForLineNumber(10), 240);
  PartialViewLinesViewportData viewportData = linesLayout.getLinesViewportData(50, 160);
  _check(viewportData.startLineNumber, 6);
  _check(viewportData.endLineNumber, 6);
  _check(viewportData.completelyVisibleStartLineNumber, 6);
  _check(viewportData.completelyVisibleEndLineNumber, 6);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[50]);
  List<ViewWhitespaceViewportData> whitespaceData = linesLayout.getWhitespaceViewportData(50, 160);
  _checkJson(whitespaceData, <Object?>[{ 'id': a, 'afterLineNumber': 6, 'verticalOffset': 60, 'height': 100
		}]);
  viewportData = linesLayout.getLinesViewportData(50, 219);
  _check(viewportData.startLineNumber, 6);
  _check(viewportData.endLineNumber, 7);
  _check(viewportData.completelyVisibleStartLineNumber, 6);
  _check(viewportData.completelyVisibleEndLineNumber, 7);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[50, 160]);
  whitespaceData = linesLayout.getWhitespaceViewportData(50, 219);
  _checkJson(whitespaceData, <Object?>[{ 'id': a, 'afterLineNumber': 6, 'verticalOffset': 60, 'height': 100
		}, { 'id': b, 'afterLineNumber': 7, 'verticalOffset': 170, 'height': 50
		}]);
  viewportData = linesLayout.getLinesViewportData(50, 220);
  _check(viewportData.startLineNumber, 6);
  _check(viewportData.endLineNumber, 7);
  _check(viewportData.completelyVisibleStartLineNumber, 6);
  _check(viewportData.completelyVisibleEndLineNumber, 7);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[50, 160]);
  viewportData = linesLayout.getLinesViewportData(50, 250);
  _check(viewportData.startLineNumber, 6);
  _check(viewportData.endLineNumber, 10);
  _check(viewportData.completelyVisibleStartLineNumber, 6);
  _check(viewportData.completelyVisibleEndLineNumber, 10);
  _checkJson(viewportData.relativeVerticalOffset, <Object?>[50, 160, 220, 230, 240]);
}

void test_07() {
  currentCase = 'Editor ViewLayout - LinesLayout :: LinesLayout getWhitespaceAtVerticalOffset';
  final LinesLayout linesLayout = LinesLayout(10, 10, 0, 0, <CustomLineHeightData>[]);
  final String a = insertWhitespace(linesLayout, 6, 0, 100, 0);
  final String b = insertWhitespace(linesLayout, 7, 0, 50, 0);
  ViewWhitespaceViewportData? whitespace = linesLayout.getWhitespaceAtVerticalOffset(0);
  _check(whitespace, null);
  whitespace = linesLayout.getWhitespaceAtVerticalOffset(59);
  _check(whitespace, null);
  whitespace = linesLayout.getWhitespaceAtVerticalOffset(60);
  _check(whitespace!.id, a);
  whitespace = linesLayout.getWhitespaceAtVerticalOffset(61);
  _check(whitespace!.id, a);
  whitespace = linesLayout.getWhitespaceAtVerticalOffset(159);
  _check(whitespace!.id, a);
  whitespace = linesLayout.getWhitespaceAtVerticalOffset(160);
  _check(whitespace, null);
  whitespace = linesLayout.getWhitespaceAtVerticalOffset(161);
  _check(whitespace, null);
  whitespace = linesLayout.getWhitespaceAtVerticalOffset(169);
  _check(whitespace, null);
  whitespace = linesLayout.getWhitespaceAtVerticalOffset(170);
  _check(whitespace!.id, b);
  whitespace = linesLayout.getWhitespaceAtVerticalOffset(171);
  _check(whitespace!.id, b);
  whitespace = linesLayout.getWhitespaceAtVerticalOffset(219);
  _check(whitespace!.id, b);
  whitespace = linesLayout.getWhitespaceAtVerticalOffset(220);
  _check(whitespace, null);
}

void test_08() {
  currentCase = 'Editor ViewLayout - LinesLayout :: LinesLayout';
  final LinesLayout linesLayout = LinesLayout(100, 20, 0, 0, <CustomLineHeightData>[]);
  final String a = insertWhitespace(linesLayout, 2, 0, 10, 0);
  _check(linesLayout.getWhitespacesCount(), 1);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 2);
  _check(linesLayout.getHeightForWhitespaceIndex(0), 10);
  _check(linesLayout.getWhitespacesAccumulatedHeight(0), 10);
  _check(linesLayout.getWhitespacesTotalHeight(), 10);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 10);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 10);
  String b = insertWhitespace(linesLayout, 2, 0, 20, 0);
  _check(linesLayout.getWhitespacesCount(), 2);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 2);
  _check(linesLayout.getHeightForWhitespaceIndex(0), 10);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 2);
  _check(linesLayout.getHeightForWhitespaceIndex(1), 20);
  _check(linesLayout.getWhitespacesAccumulatedHeight(0), 10);
  _check(linesLayout.getWhitespacesAccumulatedHeight(1), 30);
  _check(linesLayout.getWhitespacesTotalHeight(), 30);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 30);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 30);
  changeOneWhitespace(linesLayout, b, 2, 30);
  _check(linesLayout.getWhitespacesCount(), 2);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 2);
  _check(linesLayout.getHeightForWhitespaceIndex(0), 10);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 2);
  _check(linesLayout.getHeightForWhitespaceIndex(1), 30);
  _check(linesLayout.getWhitespacesAccumulatedHeight(0), 10);
  _check(linesLayout.getWhitespacesAccumulatedHeight(1), 40);
  _check(linesLayout.getWhitespacesTotalHeight(), 40);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 40);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 40);
  removeWhitespace(linesLayout, b);
  _check(linesLayout.getWhitespacesCount(), 1);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 2);
  _check(linesLayout.getHeightForWhitespaceIndex(0), 10);
  _check(linesLayout.getWhitespacesAccumulatedHeight(0), 10);
  _check(linesLayout.getWhitespacesTotalHeight(), 10);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 10);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 10);
  b = insertWhitespace(linesLayout, 0, 0, 50, 0);
  _check(linesLayout.getWhitespacesCount(), 2);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 0);
  _check(linesLayout.getHeightForWhitespaceIndex(0), 50);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 2);
  _check(linesLayout.getHeightForWhitespaceIndex(1), 10);
  _check(linesLayout.getWhitespacesAccumulatedHeight(0), 50);
  _check(linesLayout.getWhitespacesAccumulatedHeight(1), 60);
  _check(linesLayout.getWhitespacesTotalHeight(), 60);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 60);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 60);
  insertWhitespace(linesLayout, 4, 0, 20, 0);
  _check(linesLayout.getWhitespacesCount(), 3);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 0);
  _check(linesLayout.getHeightForWhitespaceIndex(0), 50);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 2);
  _check(linesLayout.getHeightForWhitespaceIndex(1), 10);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(2), 4);
  _check(linesLayout.getHeightForWhitespaceIndex(2), 20);
  _check(linesLayout.getWhitespacesAccumulatedHeight(0), 50);
  _check(linesLayout.getWhitespacesAccumulatedHeight(1), 60);
  _check(linesLayout.getWhitespacesAccumulatedHeight(2), 80);
  _check(linesLayout.getWhitespacesTotalHeight(), 80);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 60);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 60);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5), 80);
  insertWhitespace(linesLayout, 3, 0, 30, 0);
  _check(linesLayout.getWhitespacesCount(), 4);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 0);
  _check(linesLayout.getHeightForWhitespaceIndex(0), 50);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 2);
  _check(linesLayout.getHeightForWhitespaceIndex(1), 10);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(2), 3);
  _check(linesLayout.getHeightForWhitespaceIndex(2), 30);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(3), 4);
  _check(linesLayout.getHeightForWhitespaceIndex(3), 20);
  _check(linesLayout.getWhitespacesAccumulatedHeight(0), 50);
  _check(linesLayout.getWhitespacesAccumulatedHeight(1), 60);
  _check(linesLayout.getWhitespacesAccumulatedHeight(2), 90);
  _check(linesLayout.getWhitespacesAccumulatedHeight(3), 110);
  _check(linesLayout.getWhitespacesTotalHeight(), 110);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 60);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 90);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5), 110);
  changeOneWhitespace(linesLayout, a, 2, 100);
  _check(linesLayout.getWhitespacesCount(), 4);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 0);
  _check(linesLayout.getHeightForWhitespaceIndex(0), 50);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 2);
  _check(linesLayout.getHeightForWhitespaceIndex(1), 100);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(2), 3);
  _check(linesLayout.getHeightForWhitespaceIndex(2), 30);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(3), 4);
  _check(linesLayout.getHeightForWhitespaceIndex(3), 20);
  _check(linesLayout.getWhitespacesAccumulatedHeight(0), 50);
  _check(linesLayout.getWhitespacesAccumulatedHeight(1), 150);
  _check(linesLayout.getWhitespacesAccumulatedHeight(2), 180);
  _check(linesLayout.getWhitespacesAccumulatedHeight(3), 200);
  _check(linesLayout.getWhitespacesTotalHeight(), 200);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 150);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 180);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5), 200);
  removeWhitespace(linesLayout, a);
  _check(linesLayout.getWhitespacesCount(), 3);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 0);
  _check(linesLayout.getHeightForWhitespaceIndex(0), 50);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 3);
  _check(linesLayout.getHeightForWhitespaceIndex(1), 30);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(2), 4);
  _check(linesLayout.getHeightForWhitespaceIndex(2), 20);
  _check(linesLayout.getWhitespacesAccumulatedHeight(0), 50);
  _check(linesLayout.getWhitespacesAccumulatedHeight(1), 80);
  _check(linesLayout.getWhitespacesAccumulatedHeight(2), 100);
  _check(linesLayout.getWhitespacesTotalHeight(), 100);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 80);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5), 100);
  removeWhitespace(linesLayout, b);
  _check(linesLayout.getWhitespacesCount(), 2);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 3);
  _check(linesLayout.getHeightForWhitespaceIndex(0), 30);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 4);
  _check(linesLayout.getHeightForWhitespaceIndex(1), 20);
  _check(linesLayout.getWhitespacesAccumulatedHeight(0), 30);
  _check(linesLayout.getWhitespacesAccumulatedHeight(1), 50);
  _check(linesLayout.getWhitespacesTotalHeight(), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 30);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5), 50);
  linesLayout.onLinesDeleted(1, 1);
  _check(linesLayout.getWhitespacesCount(), 2);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 2);
  _check(linesLayout.getHeightForWhitespaceIndex(0), 30);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 3);
  _check(linesLayout.getHeightForWhitespaceIndex(1), 20);
  _check(linesLayout.getWhitespacesAccumulatedHeight(0), 30);
  _check(linesLayout.getWhitespacesAccumulatedHeight(1), 50);
  _check(linesLayout.getWhitespacesTotalHeight(), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 30);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5), 50);
  linesLayout.onLinesInserted(1, 1);
  _check(linesLayout.getWhitespacesCount(), 2);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 3);
  _check(linesLayout.getHeightForWhitespaceIndex(0), 30);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 4);
  _check(linesLayout.getHeightForWhitespaceIndex(1), 20);
  _check(linesLayout.getWhitespacesAccumulatedHeight(0), 30);
  _check(linesLayout.getWhitespacesAccumulatedHeight(1), 50);
  _check(linesLayout.getWhitespacesTotalHeight(), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 30);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5), 50);
  linesLayout.onLinesDeleted(4, 4);
  _check(linesLayout.getWhitespacesCount(), 2);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 3);
  _check(linesLayout.getHeightForWhitespaceIndex(0), 30);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 3);
  _check(linesLayout.getHeightForWhitespaceIndex(1), 20);
  _check(linesLayout.getWhitespacesAccumulatedHeight(0), 30);
  _check(linesLayout.getWhitespacesAccumulatedHeight(1), 50);
  _check(linesLayout.getWhitespacesTotalHeight(), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(1), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(2), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(3), 0);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(4), 50);
  _check(linesLayout.getWhitespaceAccumulatedHeightBeforeLineNumber(5), 50);
}

void test_09() {
  currentCase = 'Editor ViewLayout - LinesLayout :: LinesLayout findInsertionIndex';
  List<EditorWhitespace> arr;
  arr = _makeInternalWhitespace(<int>[]);
  _check(LinesLayout.findInsertionIndex(arr, 0, 0), 0);
  _check(LinesLayout.findInsertionIndex(arr, 1, 0), 0);
  _check(LinesLayout.findInsertionIndex(arr, 2, 0), 0);
  arr = _makeInternalWhitespace(<int>[1]);
  _check(LinesLayout.findInsertionIndex(arr, 0, 0), 0);
  _check(LinesLayout.findInsertionIndex(arr, 1, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 2, 0), 1);
  arr = _makeInternalWhitespace(<int>[1, 3]);
  _check(LinesLayout.findInsertionIndex(arr, 0, 0), 0);
  _check(LinesLayout.findInsertionIndex(arr, 1, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 2, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 3, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 4, 0), 2);
  arr = _makeInternalWhitespace(<int>[1, 3, 5]);
  _check(LinesLayout.findInsertionIndex(arr, 0, 0), 0);
  _check(LinesLayout.findInsertionIndex(arr, 1, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 2, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 3, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 4, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 5, 0), 3);
  _check(LinesLayout.findInsertionIndex(arr, 6, 0), 3);
  arr = _makeInternalWhitespace(<int>[1, 3, 5], 3);
  _check(LinesLayout.findInsertionIndex(arr, 0, 0), 0);
  _check(LinesLayout.findInsertionIndex(arr, 1, 0), 0);
  _check(LinesLayout.findInsertionIndex(arr, 2, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 3, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 4, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 5, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 6, 0), 3);
  arr = _makeInternalWhitespace(<int>[1, 3, 5, 7]);
  _check(LinesLayout.findInsertionIndex(arr, 0, 0), 0);
  _check(LinesLayout.findInsertionIndex(arr, 1, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 2, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 3, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 4, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 5, 0), 3);
  _check(LinesLayout.findInsertionIndex(arr, 6, 0), 3);
  _check(LinesLayout.findInsertionIndex(arr, 7, 0), 4);
  _check(LinesLayout.findInsertionIndex(arr, 8, 0), 4);
  arr = _makeInternalWhitespace(<int>[1, 3, 5, 7, 9]);
  _check(LinesLayout.findInsertionIndex(arr, 0, 0), 0);
  _check(LinesLayout.findInsertionIndex(arr, 1, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 2, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 3, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 4, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 5, 0), 3);
  _check(LinesLayout.findInsertionIndex(arr, 6, 0), 3);
  _check(LinesLayout.findInsertionIndex(arr, 7, 0), 4);
  _check(LinesLayout.findInsertionIndex(arr, 8, 0), 4);
  _check(LinesLayout.findInsertionIndex(arr, 9, 0), 5);
  _check(LinesLayout.findInsertionIndex(arr, 10, 0), 5);
  arr = _makeInternalWhitespace(<int>[1, 3, 5, 7, 9, 11]);
  _check(LinesLayout.findInsertionIndex(arr, 0, 0), 0);
  _check(LinesLayout.findInsertionIndex(arr, 1, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 2, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 3, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 4, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 5, 0), 3);
  _check(LinesLayout.findInsertionIndex(arr, 6, 0), 3);
  _check(LinesLayout.findInsertionIndex(arr, 7, 0), 4);
  _check(LinesLayout.findInsertionIndex(arr, 8, 0), 4);
  _check(LinesLayout.findInsertionIndex(arr, 9, 0), 5);
  _check(LinesLayout.findInsertionIndex(arr, 10, 0), 5);
  _check(LinesLayout.findInsertionIndex(arr, 11, 0), 6);
  _check(LinesLayout.findInsertionIndex(arr, 12, 0), 6);
  arr = _makeInternalWhitespace(<int>[1, 3, 5, 7, 9, 11, 13]);
  _check(LinesLayout.findInsertionIndex(arr, 0, 0), 0);
  _check(LinesLayout.findInsertionIndex(arr, 1, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 2, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 3, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 4, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 5, 0), 3);
  _check(LinesLayout.findInsertionIndex(arr, 6, 0), 3);
  _check(LinesLayout.findInsertionIndex(arr, 7, 0), 4);
  _check(LinesLayout.findInsertionIndex(arr, 8, 0), 4);
  _check(LinesLayout.findInsertionIndex(arr, 9, 0), 5);
  _check(LinesLayout.findInsertionIndex(arr, 10, 0), 5);
  _check(LinesLayout.findInsertionIndex(arr, 11, 0), 6);
  _check(LinesLayout.findInsertionIndex(arr, 12, 0), 6);
  _check(LinesLayout.findInsertionIndex(arr, 13, 0), 7);
  _check(LinesLayout.findInsertionIndex(arr, 14, 0), 7);
  arr = _makeInternalWhitespace(<int>[1, 3, 5, 7, 9, 11, 13, 15]);
  _check(LinesLayout.findInsertionIndex(arr, 0, 0), 0);
  _check(LinesLayout.findInsertionIndex(arr, 1, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 2, 0), 1);
  _check(LinesLayout.findInsertionIndex(arr, 3, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 4, 0), 2);
  _check(LinesLayout.findInsertionIndex(arr, 5, 0), 3);
  _check(LinesLayout.findInsertionIndex(arr, 6, 0), 3);
  _check(LinesLayout.findInsertionIndex(arr, 7, 0), 4);
  _check(LinesLayout.findInsertionIndex(arr, 8, 0), 4);
  _check(LinesLayout.findInsertionIndex(arr, 9, 0), 5);
  _check(LinesLayout.findInsertionIndex(arr, 10, 0), 5);
  _check(LinesLayout.findInsertionIndex(arr, 11, 0), 6);
  _check(LinesLayout.findInsertionIndex(arr, 12, 0), 6);
  _check(LinesLayout.findInsertionIndex(arr, 13, 0), 7);
  _check(LinesLayout.findInsertionIndex(arr, 14, 0), 7);
  _check(LinesLayout.findInsertionIndex(arr, 15, 0), 8);
  _check(LinesLayout.findInsertionIndex(arr, 16, 0), 8);
}

void test_10() {
  currentCase = 'Editor ViewLayout - LinesLayout :: LinesLayout changeWhitespaceAfterLineNumber & getFirstWhitespaceIndexAfterLineNumber';
  final LinesLayout linesLayout = LinesLayout(100, 20, 0, 0, <CustomLineHeightData>[]);
  final String a = insertWhitespace(linesLayout, 0, 0, 1, 0);
  final String b = insertWhitespace(linesLayout, 7, 0, 1, 0);
  final String c = insertWhitespace(linesLayout, 3, 0, 1, 0);
  _check(linesLayout.getIdForWhitespaceIndex(0), a);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 0);
  _check(linesLayout.getIdForWhitespaceIndex(1), c);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 3);
  _check(linesLayout.getIdForWhitespaceIndex(2), b);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(2), 7);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(1), 1);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(2), 1);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(3), 1);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(4), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(5), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(6), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(7), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(8), -1);
  changeOneWhitespace(linesLayout, a, 1, 1);
  _check(linesLayout.getIdForWhitespaceIndex(0), a);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 1);
  _check(linesLayout.getIdForWhitespaceIndex(1), c);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 3);
  _check(linesLayout.getIdForWhitespaceIndex(2), b);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(2), 7);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(1), 0);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(2), 1);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(3), 1);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(4), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(5), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(6), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(7), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(8), -1);
  changeOneWhitespace(linesLayout, a, 2, 1);
  _check(linesLayout.getIdForWhitespaceIndex(0), a);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 2);
  _check(linesLayout.getIdForWhitespaceIndex(1), c);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 3);
  _check(linesLayout.getIdForWhitespaceIndex(2), b);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(2), 7);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(1), 0);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(2), 0);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(3), 1);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(4), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(5), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(6), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(7), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(8), -1);
  changeOneWhitespace(linesLayout, a, 3, 1);
  _check(linesLayout.getIdForWhitespaceIndex(0), c);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 3);
  _check(linesLayout.getIdForWhitespaceIndex(1), a);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 3);
  _check(linesLayout.getIdForWhitespaceIndex(2), b);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(2), 7);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(1), 0);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(2), 0);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(3), 0);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(4), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(5), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(6), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(7), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(8), -1);
  changeOneWhitespace(linesLayout, c, 3, 1);
  _check(linesLayout.getIdForWhitespaceIndex(0), c);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 3);
  _check(linesLayout.getIdForWhitespaceIndex(1), a);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 3);
  _check(linesLayout.getIdForWhitespaceIndex(2), b);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(2), 7);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(1), 0);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(2), 0);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(3), 0);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(4), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(5), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(6), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(7), 2);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(8), -1);
  changeOneWhitespace(linesLayout, c, 7, 1);
  _check(linesLayout.getIdForWhitespaceIndex(0), a);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(0), 3);
  _check(linesLayout.getIdForWhitespaceIndex(1), b);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(1), 7);
  _check(linesLayout.getIdForWhitespaceIndex(2), c);
  _check(linesLayout.getAfterLineNumberForWhitespaceIndex(2), 7);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(1), 0);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(2), 0);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(3), 0);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(4), 1);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(5), 1);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(6), 1);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(7), 1);
  _check(linesLayout.getFirstWhitespaceIndexAfterLineNumber(8), -1);
}

void test_11() {
  currentCase = 'Editor ViewLayout - LinesLayout :: LinesLayout Bug';
  final LinesLayout linesLayout = LinesLayout(100, 20, 0, 0, <CustomLineHeightData>[]);
  final String a = insertWhitespace(linesLayout, 0, 0, 1, 0);
  final String b = insertWhitespace(linesLayout, 7, 0, 1, 0);
  _check(linesLayout.getIdForWhitespaceIndex(0), a);
  _check(linesLayout.getIdForWhitespaceIndex(1), b);
  final String c = insertWhitespace(linesLayout, 3, 0, 1, 0);
  _check(linesLayout.getIdForWhitespaceIndex(0), a);
  _check(linesLayout.getIdForWhitespaceIndex(1), c);
  _check(linesLayout.getIdForWhitespaceIndex(2), b);
  final String d = insertWhitespace(linesLayout, 2, 0, 1, 0);
  _check(linesLayout.getIdForWhitespaceIndex(0), a);
  _check(linesLayout.getIdForWhitespaceIndex(1), d);
  _check(linesLayout.getIdForWhitespaceIndex(2), c);
  _check(linesLayout.getIdForWhitespaceIndex(3), b);
  final String e = insertWhitespace(linesLayout, 8, 0, 1, 0);
  _check(linesLayout.getIdForWhitespaceIndex(0), a);
  _check(linesLayout.getIdForWhitespaceIndex(1), d);
  _check(linesLayout.getIdForWhitespaceIndex(2), c);
  _check(linesLayout.getIdForWhitespaceIndex(3), b);
  _check(linesLayout.getIdForWhitespaceIndex(4), e);
  final String f = insertWhitespace(linesLayout, 11, 0, 1, 0);
  _check(linesLayout.getIdForWhitespaceIndex(0), a);
  _check(linesLayout.getIdForWhitespaceIndex(1), d);
  _check(linesLayout.getIdForWhitespaceIndex(2), c);
  _check(linesLayout.getIdForWhitespaceIndex(3), b);
  _check(linesLayout.getIdForWhitespaceIndex(4), e);
  _check(linesLayout.getIdForWhitespaceIndex(5), f);
  final String g = insertWhitespace(linesLayout, 10, 0, 1, 0);
  _check(linesLayout.getIdForWhitespaceIndex(0), a);
  _check(linesLayout.getIdForWhitespaceIndex(1), d);
  _check(linesLayout.getIdForWhitespaceIndex(2), c);
  _check(linesLayout.getIdForWhitespaceIndex(3), b);
  _check(linesLayout.getIdForWhitespaceIndex(4), e);
  _check(linesLayout.getIdForWhitespaceIndex(5), g);
  _check(linesLayout.getIdForWhitespaceIndex(6), f);
  final String h = insertWhitespace(linesLayout, 0, 0, 1, 0);
  _check(linesLayout.getIdForWhitespaceIndex(0), a);
  _check(linesLayout.getIdForWhitespaceIndex(1), h);
  _check(linesLayout.getIdForWhitespaceIndex(2), d);
  _check(linesLayout.getIdForWhitespaceIndex(3), c);
  _check(linesLayout.getIdForWhitespaceIndex(4), b);
  _check(linesLayout.getIdForWhitespaceIndex(5), e);
  _check(linesLayout.getIdForWhitespaceIndex(6), g);
  _check(linesLayout.getIdForWhitespaceIndex(7), f);
}

void runAll() {
  test_00();
  test_01();
  test_02();
  test_03();
  test_04();
  test_05();
  test_06();
  test_07();
  test_08();
  test_09();
  test_10();
  test_11();
}
