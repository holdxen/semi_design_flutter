// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/view_model/glyphLanesModel.ts
// (70 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import 'dart:typed_data' show Uint8List;

import '../core/range.dart' show IRange;
import '../model.dart' show GlyphMarginLane;

/// 1:1: `IGlyphMarginLanesModel` subset used here.
abstract class IGlyphMarginLanesModel {
  int get requiredLanes;
  void push(int lane, IRange range, [bool? persist]);
  List<int> getLanesAtLine(int lineNumber);
}

const int _MAX_LANE = GlyphMarginLane.Right;

/// 1:1: `export class GlyphMarginLanesModel`.
class GlyphMarginLanesModel implements IGlyphMarginLanesModel {
  GlyphMarginLanesModel(int maxLine) {
    lanes = Uint8List(((maxLine + 1) * _MAX_LANE / 8).ceil());
  }

  late Uint8List lanes;
  int persist = 0;
  int _requiredLanes = 1; // always render at least one lane

  @override
  int get requiredLanes => _requiredLanes;

  void reset(int maxLine) {
    final int bytes = ((maxLine + 1) * _MAX_LANE / 8).ceil();
    if (lanes.length < bytes) {
      lanes = Uint8List(bytes);
    } else {
      lanes.fillRange(0, lanes.length, 0);
    }
    _requiredLanes = 1;
  }

  @override
  void push(int lane, IRange range, [bool? persist]) {
    if (persist == true) {
      this.persist |= 1 << (lane - 1);
    }
    for (int i = range.startLineNumber; i <= range.endLineNumber; i++) {
      final int bit = (_MAX_LANE * i) + (lane - 1);
      lanes[bit >>> 3] |= 1 << (bit % 8);
      final int count = _countAtLine(i);
      if (count > _requiredLanes) _requiredLanes = count;
    }
  }

  @override
  List<int> getLanesAtLine(int lineNumber) {
    final List<int> lanes = <int>[];
    int bit = _MAX_LANE * lineNumber;
    for (int i = 0; i < _MAX_LANE; i++) {
      if ((persist & (1 << i)) != 0 ||
          (this.lanes[bit >>> 3] & (1 << (bit % 8))) != 0) {
        lanes.add(i + 1);
      }
      bit++;
    }
    return lanes.isNotEmpty ? lanes : <int>[GlyphMarginLane.Center];
  }

  int _countAtLine(int lineNumber) {
    int bit = _MAX_LANE * lineNumber;
    int count = 0;
    for (int i = 0; i < _MAX_LANE; i++) {
      if ((persist & (1 << i)) != 0 ||
          (lanes[bit >>> 3] & (1 << (bit % 8))) != 0) {
        count++;
      }
      bit++;
    }
    return count;
  }
}
