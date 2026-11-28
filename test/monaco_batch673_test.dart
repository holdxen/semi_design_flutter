// 1:1 replay of contrib/format/browser/format.ts: formatter ordering with
// range-to-document wrappers and extension dedup, conflict selectors,
// range/document edit pipelines with external-error recovery, and on-type
// formatting. Truth: _batch673_truth.cjs -> batch673_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/cancellation.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/base/common/errors.dart'
    show setUnexpectedErrorHandler;
import 'package:semi_design_flutter/src/monaco/platform/extensions/common/extensions.dart'
    show ExtensionIdentifier;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange, Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/format/browser/format.dart'
    show
        FormattingConflicts,
        FormattingKind,
        FormattingMode,
        getDocumentFormattingEditsUntilResult,
        getDocumentRangeFormattingEditsUntilResult,
        getOnTypeFormattingEdits,
        getRealAndSyntheticDocumentFormattersOrdered;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch673_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = _loadTruth();

Map<String, Object?> _loadTruth() {
  final Map<String, Object?> t = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    t[entry[0] as String] = entry[1];
  }
  return t;
}

Object? norm(Object? v) {
  if (v is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> e in v.entries)
        if (e.value != null) e.key as String: norm(e.value),
    };
  }
  if (v is List) return v.map(norm).toList();
  return v;
}

void expectTruth(String name, Object? actual) {
  expect(norm(actual), equals(norm(_t[name])), reason: name);
}

Map<String, Object?> rangeJson(IRange r) => <String, Object?>{
      'startLineNumber': r.startLineNumber,
      'startColumn': r.startColumn,
      'endLineNumber': r.endLineNumber,
      'endColumn': r.endColumn,
    };

class _Edit {
  _Edit(this.text) : range = Range(1, 1, 1, 5);
  final Range range;
  final String text;
}

Object? editsJson(Object? edits) => edits == null
    ? null
    : (edits as List<dynamic>)
        .map((dynamic e) => <String, Object?>{
              'range': rangeJson(e.range as IRange),
              'text': e.text as String,
            })
        .toList();

class _FakeModel {
  final String uri = 'file:/a.ts';
  Range getFullModelRange() => Range(1, 1, 3, 1);
  Map<String, Object?> getOptions() => <String, Object?>{
        'tabSize': 4,
        'insertSpaces': true,
      };
  Map<String, Object?> getFormattingOptions() => <String, Object?>{
        'tabSize': 2,
        'insertSpaces': false,
      };
}

final _FakeModel model = _FakeModel();
final CancellationToken token = CancellationToken.none;

class _Registry {
  _Registry(this.providers);
  final List<dynamic> providers;
  List<dynamic> ordered(dynamic model) => providers;
}

class _Features {
  _Features([this.doc = const <dynamic>[], this.range = const <dynamic>[],
    this.onType = const <dynamic>[]]);
  final List<dynamic> doc;
  final List<dynamic> range;
  final List<dynamic> onType;

  dynamic get documentFormattingEditProvider => _Registry(doc);
  dynamic get documentRangeFormattingEditProvider => _Registry(range);
  dynamic get onTypeFormattingEditProvider => _Registry(onType);
}

class _Worker {
  final List<Map<String, Object?>> calls = <Map<String, Object?>>[];

  Future<List<dynamic>?> computeMoreMinimalEdits(
      Object? uri, List<dynamic>? raw) async {
    calls.add(<String, Object?>{
      'uri': uri,
      'raw': raw == null
          ? null
          : raw.map((dynamic e) => (e as dynamic).text as String).toList(),
    });
    return raw;
  }
}

class _Provider {
  _Provider(this.displayName,
      {this.extensionId,
      this.format,
      this.formatRange,
      this.onType,
      this.triggers});
  final String displayName;
  final Object? extensionId;
  final Future<List<dynamic>> Function(dynamic model, dynamic options,
      CancellationToken token)? format;
  final Future<List<dynamic>> Function(dynamic model, Range range,
      dynamic options, CancellationToken token)? formatRange;
  final Future<List<dynamic>> Function(dynamic model, Position position,
      String ch, dynamic options, CancellationToken token)? onType;
  final List<String>? triggers;

  Future<List<dynamic>> provideDocumentFormattingEdits(
          dynamic model, dynamic options, CancellationToken token) =>
      format!(model, options, token);

  Future<List<dynamic>> provideDocumentRangeFormattingEdits(
          dynamic model, Range range, dynamic options, CancellationToken token) =>
      formatRange!(model, range, options, token);

  List<String> get autoFormatTriggerCharacters => triggers ?? <String>[];

  Future<List<dynamic>> provideOnTypeFormattingEdits(dynamic model,
          Position position, String ch, dynamic options, CancellationToken token) =>
      onType!(model, position, ch, options, token);
}

final List<Object?> _errors = <Object?>[];

void main() {
  // The TS source reports provider errors through an async rethrow;
  // capture the synchronous Dart equivalent so replay can observe them.
  setUnexpectedErrorHandler((Object? error) {
    if (error == null) {
      _errors.add(null);
      return;
    }
    try {
      _errors.add((error as dynamic).message ?? error.toString());
    } catch (_) {
      _errors.add(error.toString());
    }
  });

  test('formatter ordering and extension dedup', () async {
    final List<Object?> calls = <Object?>[];
    final dynamic d1 = _Provider('doc1',
        extensionId: ExtensionIdentifier('A'),
        format: (m, o, t) async {
          calls.add(<Object?>[
            'doc1',
            identical(m, model),
            (o as Map<String, Object?>)['tabSize'],
          ]);
          return <dynamic>[_Edit('d1')];
        });
    final dynamic d2 = _Provider('doc2', format: (m, o, t) async {
      calls.add(<Object?>['doc2']);
      return <dynamic>[];
    });
    final dynamic r1 = _Provider('range1',
        extensionId: ExtensionIdentifier('A'),
        formatRange: (m, r, o, t) async {
          calls.add(<Object?>['range1']);
          return <dynamic>[_Edit('r1')];
        });
    final dynamic r2 = _Provider('range2',
        extensionId: ExtensionIdentifier('B'),
        formatRange: (m, r, o, t) async {
          calls.add(<Object?>['range2', r.startLineNumber, r.endLineNumber]);
          return <dynamic>[_Edit('r2')];
        });
    final dynamic r3 = _Provider('range3', formatRange: (m, r, o, t) async {
      calls.add(<Object?>['range3']);
      return <dynamic>[_Edit('r3')];
    });
    final List<dynamic> result = getRealAndSyntheticDocumentFormattersOrdered(
        _Registry(<dynamic>[d1, d2]), _Registry(<dynamic>[r1, r2, r3]), model);
    final List<Object?> summary = <Object?>[];
    for (final dynamic p in result) {
      final Object? ext = p.extensionId;
      summary.add(<String, Object?>{
        'displayName': p.displayName,
        if (ext != null) 'extensionId': (ext as dynamic).value,
      });
      await p.provideDocumentFormattingEdits(
          model, <String, Object?>{'tabSize': 7, 'insertSpaces': false}, token) as Object?;
    }
    expectTruth('ordering', <String, Object?>{'summary': summary, 'calls': calls});
  });

  test('conflict selectors', () async {
    final List<dynamic> providers = <dynamic>[
      _Provider('a'),
      _Provider('b'),
    ];
    expectTruth('conflictNone',
        await FormattingConflicts.select(providers, model, 1, 1));
    final Object d1 = FormattingConflicts.setFormatterSelector(
        (List<dynamic> list, dynamic doc, int mode, int kind) async => list[1]);
    final dynamic one =
        await FormattingConflicts.select(providers, model, 1, 1);
    expectTruth('conflictOne', <String, Object?>{'displayName': one.displayName});
    final Object d2 = FormattingConflicts.setFormatterSelector(
        (List<dynamic> list, dynamic doc, int mode, int kind) async =>
            <String, Object?>{
              'displayName': 'chosen',
              'mode': mode,
              'kind': kind,
              'count': list.length,
            });
    expectTruth('conflictLastWins',
        await FormattingConflicts.select(providers, model, 2, 3));
    (d2 as dynamic)['dispose']!();
    final dynamic afterDispose =
        await FormattingConflicts.select(providers, model, 1, 1);
    expectTruth('conflictAfterDispose',
        <String, Object?>{'displayName': afterDispose.displayName});
    (d1 as dynamic)['dispose']!();
    expectTruth('conflictEmpty',
        await FormattingConflicts.select(<dynamic>[], model, 1, 1));
  });

  test('range edit pipeline', () async {
    final _Worker worker = _Worker();
    final _Features f1 = _Features(<dynamic>[], <dynamic>[
      _Provider('empty', formatRange: (m, r, o, t) async => <dynamic>[]),
      _Provider('ok', formatRange: (m, r, o, t) async => <dynamic>[_Edit('r')]),
    ]);
    expectTruth('rangeEdits', <String, Object?>{
      'result': editsJson(await getDocumentRangeFormattingEditsUntilResult(
          worker,
          f1,
          model,
          Range(1, 1, 1, 9),
          <String, Object?>{'tabSize': 4, 'insertSpaces': true},
          token)),
      'worker': worker.calls,
    });
    final _Worker worker2 = _Worker();
    expectTruth('rangeEditsNone',
        editsJson(await getDocumentRangeFormattingEditsUntilResult(
            worker2,
            _Features(<dynamic>[], <dynamic>[
              _Provider('empty', formatRange: (m, r, o, t) async => <dynamic>[]),
            ]),
            model,
            Range(1, 1, 1, 9),
            <String, Object?>{},
            token)));
    final _Worker worker3 = _Worker();
    final Object? result = await getDocumentRangeFormattingEditsUntilResult(
      worker3,
      _Features(<dynamic>[], <dynamic>[
        _Provider('throw', formatRange: (m, r, o, t) async {
          throw StateError('boom');
        }),
        _Provider('after', formatRange: (m, r, o, t) async => <dynamic>[_Edit('after')]),
      ]),
      model,
      Range(1, 1, 1, 9),
      <String, Object?>{},
      token,
    );
    expectTruth('rangeEditsError', <String, Object?>{
      'result': editsJson(result),
      'errors': _errors.toList(),
    });
  });

  test('document edit pipeline', () async {
    final _Worker worker = _Worker();
    expectTruth(
        'documentEdits',
        editsJson(await getDocumentFormattingEditsUntilResult(
          worker,
          _Features(<dynamic>[
            _Provider('empty', format: (m, o, t) async => <dynamic>[]),
            _Provider('ok', format: (m, o, t) async => <dynamic>[_Edit('doc')]),
          ]),
          model,
          <String, Object?>{'tabSize': 4, 'insertSpaces': true},
          token,
        )));
    final _Worker worker2 = _Worker();
    final Object? synthResult = await getDocumentFormattingEditsUntilResult(
        worker2,
        _Features(<dynamic>[], <dynamic>[
          _Provider('synthetic',
              formatRange: (m, r, o, t) async => <dynamic>[_Edit('synth')]),
        ]),
        model,
        <String, Object?>{},
        token);
    expectTruth('documentEditsSynthetic', editsJson(synthResult));
  });

  test('on-type formatting', () async {
    final _Worker w0 = _Worker();
    expectTruth('onTypeNone',
        editsJson(await getOnTypeFormattingEdits(w0, _Features(), model,
            Position(1, 1), '}', <String, Object?>{}, token)));
    final _Worker w1 = _Worker();
    expectTruth(
        'onTypeNoTrigger',
        editsJson(await getOnTypeFormattingEdits(
          w1,
          _Features(<dynamic>[], <dynamic>[], <dynamic>[
            _Provider('p', triggers: <String>['}'],
                onType: (m, p, ch, o, t) async => <dynamic>[_Edit('x')]),
          ]),
          model,
          Position(1, 1),
          'x',
          <String, Object?>{},
          token,
        )));
    final _Worker w2 = _Worker();
    expectTruth(
        'onTypeMatch',
        editsJson(await getOnTypeFormattingEdits(
          w2,
          _Features(<dynamic>[], <dynamic>[], <dynamic>[
            _Provider('p', triggers: <String>['}'],
                onType: (m, p, ch, o, t) async => <dynamic>[_Edit('ot:$ch')]),
          ]),
          model,
          Position(1, 1),
          '}',
          <String, Object?>{},
          token,
        )));
    final _Worker w3 = _Worker();
    expectTruth(
        'onTypeError',
        editsJson(await getOnTypeFormattingEdits(
          w3,
          _Features(<dynamic>[], <dynamic>[], <dynamic>[
            _Provider('p', triggers: <String>['}'],
                onType: (m, p, ch, o, t) async {
              throw StateError('onType boom');
            }),
          ]),
          model,
          Position(1, 1),
          '}',
          <String, Object?>{},
          token,
        )));
  });

  test('formatting enums stay aligned with source', () {
    expect(FormattingKind.File, equals(1));
    expect(FormattingKind.Selection, equals(2));
    expect(FormattingMode.Explicit, equals(1));
    expect(FormattingMode.Silent, equals(2));
  });
}
