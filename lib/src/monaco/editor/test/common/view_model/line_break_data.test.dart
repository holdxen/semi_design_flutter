// Generated 1:1 from lineBreakData.test.ts with replay recorders.
import 'dart:convert' show jsonEncode;
import '../../../common/model_line_projection_data.dart' show ModelLineProjectionData;
import '../../../common/model.dart' show PositionAffinity;



void _check(Object? a, Object? b) {
  (records[currentCase] ??= <Object?>[]).add(<Object?>['eq', a.toString(), b.toString()]);
}
void _checkJson(Object? a, Object? b) {
  if (a is Iterable) a = a.toList();
  if (b is Iterable) b = b.toList();
  (records[currentCase] ??= <Object?>[]).add(<Object?>['json', jsonEncode(a), jsonEncode(b)]);
}
List<int> sequence(int length, [int start = 0]) =>
    List<int>.generate(length, (i) => i + start);
void testInverse(ModelLineProjectionData data) {
  for (int i = 0; i < 100; i++) {
    final dynamic output = data.translateToOutputPosition(i);
    _check(data.translateToInputOffset(output.outputLineIndex, output.outputOffset), i);
  }
}
List<int> getInputOffsets(ModelLineProjectionData data, int outputLineIdx) =>
    sequence(20).map((i) => data.translateToInputOffset(outputLineIdx, i)).toList();
List<String> getOutputOffsets(ModelLineProjectionData data, int affinity) =>
    sequence(25).map((i) => data.translateToOutputPosition(i, affinity).toString()).toList();
List<Map<String, dynamic>> mapTextToInjectedTextOptions(List<String> arr) =>
    arr.map((e) => <String, dynamic>{'content': e}).toList();

String currentCase = '';
final Map<String, List<Object?>> records = <String, List<Object?>>{};

/// 1:1: `test('Basic')`.
void test_Basic_0() {
  currentCase = 'Basic#0';
  final dynamic data = ModelLineProjectionData([], [], [100], [0], 10);
  _check(data.translateToInputOffset(0, 50), 50);
  _check(data.translateToInputOffset(1, 60), 150);
}

/// 1:1: `test('getInputOffsetOfOutputPosition')`.
void test_getInputOffsetOfOutputPosition_1() {
  currentCase = 'getInputOffsetOfOutputPosition#1';
  final dynamic data = ModelLineProjectionData([2, 3, 10], mapTextToInjectedTextOptions(['1', '22', '333']), [10, 100], [], 10);
  // For every view model position, what is the model position?
  _checkJson(getInputOffsets(data, 0), ([0, 1, 2, 2, 3, 3, 3, 4, 5, 6, 7, 8, 9, 10, 10, 10, 10, 11, 12, 13]));
  _checkJson(getInputOffsets(data, 1), ([7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 8, 9, 10, 10, 10, 10, 11, 12, 13]));
}

/// 1:1: `test('getOutputPositionOfInputOffset')`.
void test_getOutputPositionOfInputOffset_2() {
  currentCase = 'getOutputPositionOfInputOffset#2';
  final dynamic data = ModelLineProjectionData([2, 3, 10], mapTextToInjectedTextOptions(['1', '22', '333']), [10, 100], [], 10);
  data.translateToOutputPosition(20);
  _checkJson(getOutputOffsets(data, PositionAffinity.None), [
  '0:0',
  '0:1',
  '0:2',
  '0:4',
  '0:7',
  '0:8',
  '0:9',
  '1:10',
  '1:11',
  '1:12',
  '1:13',
  '1:17',
  '1:18',
  '1:19',
  '1:20',
  '1:21',
  '1:22',
  '1:23',
  '1:24',
  '1:25',
  '1:26',
  '1:27',
  '1:28',
  '1:29',
  '1:30',
  ]);
  _checkJson(getOutputOffsets(data, PositionAffinity.Left), [
  '0:0',
  '0:1',
  '0:2',
  '0:4',
  '0:7',
  '0:8',
  '0:9',
  '0:10',
  '1:11',
  '1:12',
  '1:13',
  '1:17',
  '1:18',
  '1:19',
  '1:20',
  '1:21',
  '1:22',
  '1:23',
  '1:24',
  '1:25',
  '1:26',
  '1:27',
  '1:28',
  '1:29',
  '1:30',
  ]);
  _checkJson(getOutputOffsets(data, PositionAffinity.Right), [
  '0:0',
  '0:1',
  '0:3',
  '0:6',
  '0:7',
  '0:8',
  '0:9',
  '1:10',
  '1:11',
  '1:12',
  '1:16',
  '1:17',
  '1:18',
  '1:19',
  '1:20',
  '1:21',
  '1:22',
  '1:23',
  '1:24',
  '1:25',
  '1:26',
  '1:27',
  '1:28',
  '1:29',
  '1:30',
  ]);
}

/// 1:1: `test('getInputOffsetOfOutputPosition is inverse of getOutputPositionOfInputOffset')`.
void test_getInputOffsetOfOutputPosition_is_inverse_of_getOutputPositionOfInputOffset_3() {
  currentCase = 'getInputOffsetOfOutputPosition is inverse of getOutputPositionOfInputOffset#3';
  final dynamic data = ModelLineProjectionData([2, 3, 10], mapTextToInjectedTextOptions(['1', '22', '333']), [10, 100], [], 10);
  testInverse(data);
}

/// 1:1: `test('normalization')`.
void test_normalization_4() {
  currentCase = 'normalization#4';
  final dynamic data = ModelLineProjectionData([2, 3, 10], mapTextToInjectedTextOptions(['1', '22', '333']), [10, 100], [], 10);
  _checkJson(
  sequence(25)
  .map((v) =>
  data.normalizeOutputPosition(1, v, PositionAffinity.Right)
  )
  .map((s) => s.toString()),
  [
  '1:0',
  '1:1',
  '1:2',
  '1:3',
  '1:4',
  '1:5',
  '1:6',
  '1:7',
  '1:8',
  '1:9',
  '1:10',
  '1:11',
  '1:12',
  '1:16',
  '1:16',
  '1:16',
  '1:16',
  '1:17',
  '1:18',
  '1:19',
  '1:20',
  '1:21',
  '1:22',
  '1:23',
  '1:24',
  ]
  );
}

/// 1:1: `test('getInputOffsetOfOutputPosition')`.
void test_getInputOffsetOfOutputPosition_5() {
  currentCase = 'getInputOffsetOfOutputPosition#5';
  final dynamic data = ModelLineProjectionData([2, 2, 6], mapTextToInjectedTextOptions(['1', '22', '333']), [10, 100], [], 0);
  _checkJson(
  getInputOffsets(data, 0),
  [0, 1, 2, 2, 2, 2, 3, 4, 5, 6, 6, 6, 6, 7, 8, 9, 10, 11, 12, 13]
  );
  _checkJson(
  getInputOffsets(data, 1),
  [
  6, 6, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22,
  23,
  ]
  );
}

/// 1:1: `test('getInputOffsetOfOutputPosition is inverse of getOutputPositionOfInputOffset')`.
void test_getInputOffsetOfOutputPosition_is_inverse_of_getOutputPositionOfInputOffset_6() {
  currentCase = 'getInputOffsetOfOutputPosition is inverse of getOutputPositionOfInputOffset#6';
  final dynamic data = ModelLineProjectionData([2, 2, 6], mapTextToInjectedTextOptions(['1', '22', '333']), [10, 100], [], 0);
  testInverse(data);
}

/// 1:1: `test('getInputOffsetOfOutputPosition')`.
void test_getInputOffsetOfOutputPosition_7() {
  currentCase = 'getInputOffsetOfOutputPosition#7';
  final dynamic data = ModelLineProjectionData([2, 2, 7], mapTextToInjectedTextOptions(['1', '22', '333']), [10, 100], [], 0);
  _checkJson(
  getInputOffsets(data, 0),
  [0, 1, 2, 2, 2, 2, 3, 4, 5, 6, 7, 7, 7, 7, 8, 9, 10, 11, 12, 13]
  );
  _checkJson(
  getInputOffsets(data, 1),
  [
  7, 7, 7, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22,
  23,
  ]
  );
}

/// 1:1: `test('getInputOffsetOfOutputPosition is inverse of getOutputPositionOfInputOffset')`.
void test_getInputOffsetOfOutputPosition_is_inverse_of_getOutputPositionOfInputOffset_8() {
  currentCase = 'getInputOffsetOfOutputPosition is inverse of getOutputPositionOfInputOffset#8';
  final dynamic data = ModelLineProjectionData([2, 2, 7], mapTextToInjectedTextOptions(['1', '22', '333']), [10, 100], [], 0);
  testInverse(data);
}

void runAll() {
  test_Basic_0();
  test_getInputOffsetOfOutputPosition_1();
  test_getOutputPositionOfInputOffset_2();
  test_getInputOffsetOfOutputPosition_is_inverse_of_getOutputPositionOfInputOffset_3();
  test_normalization_4();
  test_getInputOffsetOfOutputPosition_5();
  test_getInputOffsetOfOutputPosition_is_inverse_of_getOutputPositionOfInputOffset_6();
  test_getInputOffsetOfOutputPosition_7();
  test_getInputOffsetOfOutputPosition_is_inverse_of_getOutputPositionOfInputOffset_8();
}
