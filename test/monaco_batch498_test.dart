// 1:1 replay of contentHoverComputer.ts.
// Truth: tool/ts2dart/_batch498_truth.cjs -> batch498_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/async.dart' show AsyncIterableProducer;
import '../lib/src/monaco/base/common/cancellation.dart' show CancellationToken;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/contrib/hover/browser/content_hover_computer.dart'
    show ContentHoverComputer, ContentHoverComputerOptions;
import '../lib/src/monaco/editor/contrib/hover/browser/hover_types.dart'
    show HoverAnchor;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch498_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Anchor implements HoverAnchor {
  _Anchor(this.type, this.range, [this.supportsMarkerHover = false]);

  @override
  final int type;
  @override
  final Range range;
  final bool supportsMarkerHover;
  @override
  int get priority => 0;

  @override
  bool equals(HoverAnchor other) => identical(this, other);

  @override
  bool canAdoptVisibleHover(HoverAnchor lastAnchor, Position showAtPosition) => false;
}

class _Part {
  _Part(this.name);
  final String name;
}

class _DecOptions {
  _DecOptions(this.isWholeLine, this.showIfCollapsed);
  final bool isWholeLine;
  final bool showIfCollapsed;
}

class _Decoration {
  _Decoration(this.range, bool isWholeLine, bool showIfCollapsed)
      : options = _DecOptions(isWholeLine, showIfCollapsed);

  final Range range;
  final _DecOptions options;
}

class _Model {
  _Model(this.lineCount, this.maxColumn);

  final int lineCount;
  final int maxColumn;

  int getLineCount() => lineCount;
  int getLineMaxColumn(int lineNumber) => maxColumn;
}

class _Editor {
  _Editor(this.model, this.decorations, this.hasModelFlag);

  final _Model model;
  final List<_Decoration> decorations;
  final bool hasModelFlag;

  bool hasModel() => hasModelFlag;
  _Model getModel() => model;
  List<_Decoration> getLineDecorations(int lineNumber) => decorations;
}

class _Participant {
  _Participant(this.sync, [this.asyncParts]);

  final List<Object?> Function(List<_Decoration> decs) sync;
  final List<Object?>? asyncParts;

  List<Object?> computeSync(
          HoverAnchor anchor, List<Object> lineDecorations, Object source) =>
      sync(lineDecorations.cast<_Decoration>());

  Object computeAsync(HoverAnchor anchor, List<Object> lineDecorations,
      Object source, CancellationToken token) {
    if (asyncParts == null) {
      return AsyncIterableProducer.fromArray<Object>(<Object>[]);
    }
    return AsyncIterableProducer.fromArray<Object>(asyncParts!.cast<Object>());
  }
}

List<dynamic> _dec(List<int> r, bool w, bool c) => <dynamic>[r, w, c];

Range _r(List<dynamic> a) =>
    Range(a[0] as int, a[1] as int, a[2] as int, a[3] as int);

Future<List<Object?>> _drain(AsyncIterableProducer<Object> producer) async {
  final List<Object?> result = <Object?>[];
  final _SyncIterator it = _SyncIterator(producer.asyncIterator());
  while (true) {
    final Object? value = await it.nextValue();
    if (value == _done) break;
    result.add(value);
  }
  return result;
}

const Object _done = Object();

class _SyncIterator {
  _SyncIterator(this.inner);
  final dynamic inner;

  Future<Object?> nextValue() async {
    final dynamic result = await inner.next();
    return (result.done as bool) ? _done : result.value;
  }
}

Future<Map<String, Object?>> _scenario(Map<String, dynamic> opts) async {
  final List<_Decoration> decorations = ((opts['decorations'] as List<dynamic>?) ?? <dynamic>[])
      .map((dynamic d) => _Decoration(
          _r(d[0] as List<dynamic>), d[1] as bool, d[2] as bool))
      .toList();
  final _Editor editor = _Editor(
      _Model((opts['lineCount'] as int?) ?? 10, 20),
      decorations,
      opts['hasModel'] as bool? ?? true);
  final List<_Participant> participants =
      ((opts['participants'] as List<dynamic>?) ?? <dynamic>[])
          .map((dynamic p) => _Participant(
                (List<_Decoration> decs) => (p['sync'] as List<dynamic>)
                    .map((dynamic x) => x == null ? null : _Part(x as String))
                    .toList(),
                p['async'] == null
                    ? null
                    : (p['async'] as List<dynamic>)
                        .map((dynamic x) => _Part(x as String))
                        .toList(),
              ))
          .toList();
  final ContentHoverComputer computer =
      ContentHoverComputer(editor, participants.cast<Object>());
  final _Anchor anchor = _Anchor(
    (opts['anchorType'] as int?) ?? 1,
    _r((opts['anchorRange'] as List<dynamic>?) ?? <dynamic>[1, 5, 1, 10]),
    opts['supportsMarkerHover'] as bool? ?? false,
  );
  final ContentHoverComputerOptions options = ContentHoverComputerOptions(
    shouldFocus: false,
    anchor: anchor,
    source: 0,
    insistOnKeepingHoverVisible: false,
  );
  final List<Object?> sync = computer.computeSync(options);
  final List<Object?> asyncItems =
      await _drain(computer.computeAsync(options, CancellationToken.none));
  return <String, Object?>{
    'sync': sync.map((Object? p) => (p as dynamic).name).toList(),
    'async': asyncItems.map((Object? p) => (p as dynamic).name).toList(),
  };
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      (raw as List<dynamic>)[0] as String: raw[1],
  };

  Future<void> check(String name, Map<String, dynamic> opts) async {
    expect(await _scenario(opts), expected[name], reason: name);
  }

  test('ContentHoverComputer matches real TS truth', () async {
    await check('foreignNoMarker', <String, dynamic>{
      'anchorType': 2,
      'supportsMarkerHover': false,
      'decorations': <dynamic>[_dec(<int>[1, 1, 1, 20], true, false)],
      'participants': <dynamic>[
        <String, dynamic>{'sync': <dynamic>['p:0']},
      ],
    });
    await check('rangeFilter', <String, dynamic>{
      'anchorRange': <dynamic>[1, 5, 1, 10],
      'decorations': <dynamic>[
        _dec(<int>[1, 1, 1, 20], true, false),
        _dec(<int>[1, 6, 1, 9], false, false),
        _dec(<int>[1, 4, 1, 11], false, false),
        _dec(<int>[1, 4, 1, 11], false, true),
      ],
      'participants': <dynamic>[
        <String, dynamic>{'sync': <dynamic>['p:0w,1n,2c']},
      ],
    });
    await check('invalidLine', <String, dynamic>{
      'anchorRange': <dynamic>[99, 1, 99, 5],
      'decorations': <dynamic>[_dec(<int>[99, 1, 99, 20], true, false)],
      'participants': <dynamic>[
        <String, dynamic>{'sync': <dynamic>['p:0']},
      ],
    });
    await check('noModel', <String, dynamic>{
      'hasModel': false,
      'participants': <dynamic>[
        <String, dynamic>{'sync': <dynamic>['should-not-appear']},
      ],
    });
    await check('coalesceNull', <String, dynamic>{
      'participants': <dynamic>[
        <String, dynamic>{'sync': <dynamic>['a', null, 'b']},
      ],
    });
    await check('asyncMerge', <String, dynamic>{
      'participants': <dynamic>[
        <String, dynamic>{'sync': <dynamic>[], 'async': <dynamic>['x']},
        <String, dynamic>{'sync': <dynamic>[]},
      ],
    });
  });
}
