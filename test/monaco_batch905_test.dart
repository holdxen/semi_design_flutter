// batch905: focused verification of inlineCompletionsModel.ts pure logic.
//
// Truth source: tool/ts2dart/_batch905_truth.cjs, which executes the real
// TypeScript `getSecondaryEdits` (extracted verbatim from
// editor/contrib/inline_completions/browser/model/inlineCompletionsModel.ts)
// against the real TextModelText / TextEdit / StringReplacement / OffsetRange /
// Range modules. The cases and expected results below are byte-for-byte the
// harness output (`_batch905_truth.json`).
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/default_account.dart'
    show IDefaultAccount, IDefaultAccountAuthenticationProvider, IEntitlementsData;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show DisposableStore;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edits/text_edit.dart'
    show TextReplacement;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/inline_completions_model.dart'
    show
        DisposableCallback,
        VersionIdChangeReason,
        createDisposableCb,
        getSecondaryEdits,
        skuFromAccount;

/// Minimal ITextModel surface read by TextModelText.
class _FakeModel {
  _FakeModel(this.text) : lines = text.split('\n');

  final String text;
  final List<String> lines;

  String getValueInRange(Range range) {
    if (range.startLineNumber == range.endLineNumber) {
      return lines[range.startLineNumber - 1]
          .substring(range.startColumn - 1, range.endColumn - 1);
    }
    final List<String> out = <String>[
      lines[range.startLineNumber - 1].substring(range.startColumn - 1),
    ];
    for (int l = range.startLineNumber + 1; l < range.endLineNumber; l++) {
      out.add(lines[l - 1]);
    }
    out.add(lines[range.endLineNumber - 1].substring(0, range.endColumn - 1));
    return out.join('\n');
  }

  int getLineLength(int lineNumber) =>
      lineNumber - 1 < lines.length ? lines[lineNumber - 1].length : 0;

  int getLineCount() => lines.length;
}

Map<String, Object?>? _normalize(TextReplacement? r) {
  if (r == null) return null;
  return <String, Object?>{
    'startLineNumber': r.range.startLineNumber,
    'startColumn': r.range.startColumn,
    'endLineNumber': r.range.endLineNumber,
    'endColumn': r.range.endColumn,
    'text': r.text,
  };
}

TextReplacement _primary(Map<String, Object?> p) => TextReplacement(
      Range(
        p['startLineNumber']! as int,
        p['startColumn']! as int,
        p['endLineNumber']! as int,
        p['endColumn']! as int,
      ),
      p['text']! as String,
    );

IDefaultAccount _account({
  String? sku,
  String? plan,
}) =>
    IDefaultAccount(
      authenticationProvider:
          IDefaultAccountAuthenticationProvider('github', 'GitHub', false),
      accountName: 'octocat',
      sessionId: 'session',
      enterprise: false,
      entitlementsData: IEntitlementsData(
        access_type_sku: sku ?? '',
        chat_enabled: true,
        assigned_date: '2024-01-01',
        can_signup_for_limited: false,
        copilot_plan: plan ?? '',
        organization_login_list: const <String>[],
        analytics_tracking_id: 'tracking',
      ),
    );

void main() {
  test('VersionIdChangeReason matches the TS enum', () {
    expect(VersionIdChangeReason.Undo, 0);
    expect(VersionIdChangeReason.Redo, 1);
    expect(VersionIdChangeReason.AcceptWord, 2);
    expect(VersionIdChangeReason.Other, 3);
  });

  test('skuFromAccount reads entitlementsData access_type_sku / copilot_plan', () {
    final sku = skuFromAccount(_account(sku: 'free_limited', plan: 'copilot_free'));
    expect(sku, isNotNull);
    expect(sku!.type, 'free_limited');
    expect(sku.plan, 'copilot_free');

    expect(skuFromAccount(null), isNull);
    expect(skuFromAccount(_account()), isNull);
  });

  // -------------------------------------------------------------------------
  // getSecondaryEdits — truth: tool/ts2dart/_batch905_truth.json
  // -------------------------------------------------------------------------
  final List<Map<String, Object?>> cases = <Map<String, Object?>>[
    <String, Object?>{
      'name': 'single cursor returns no secondary edits',
      'text': 'foo foo\nfoo foo\nzzz',
      'positions': <List<int>>[
        <int>[1, 1],
      ],
      'primary': <String, Object?>{
        'startLineNumber': 1,
        'startColumn': 1,
        'endLineNumber': 1,
        'endColumn': 4,
        'text': 'BAR',
      },
      'result': <Object?>[],
    },
    <String, Object?>{
      'name': 'identical context at second cursor yields replacement',
      'text': 'foo foo\nfoo foo\nzzz',
      'positions': <List<int>>[
        <int>[1, 1],
        <int>[2, 1],
      ],
      'primary': <String, Object?>{
        'startLineNumber': 1,
        'startColumn': 1,
        'endLineNumber': 1,
        'endColumn': 4,
        'text': 'BAR',
      },
      'result': <Object?>[
        <String, Object?>{
          'startLineNumber': 2,
          'startColumn': 1,
          'endLineNumber': 2,
          'endColumn': 4,
          'text': 'BAR',
        },
      ],
    },
    <String, Object?>{
      'name': 'differing context filters the secondary edit',
      'text': 'foo foo\nqux foo',
      'positions': <List<int>>[
        <int>[1, 1],
        <int>[2, 1],
      ],
      'primary': <String, Object?>{
        'startLineNumber': 1,
        'startColumn': 1,
        'endLineNumber': 1,
        'endColumn': 4,
        'text': 'BAR',
      },
      'result': <Object?>[],
    },
    <String, Object?>{
      'name': 'three cursors: two matching one differing',
      'text': 'ab ab\nab ab\nxx ab',
      'positions': <List<int>>[
        <int>[1, 1],
        <int>[2, 1],
        <int>[3, 4],
      ],
      'primary': <String, Object?>{
        'startLineNumber': 1,
        'startColumn': 1,
        'endLineNumber': 1,
        'endColumn': 3,
        'text': 'ZZ',
      },
      'result': <Object?>[
        <String, Object?>{
          'startLineNumber': 2,
          'startColumn': 1,
          'endLineNumber': 2,
          'endColumn': 3,
          'text': 'ZZ',
        },
        <String, Object?>{
          'startLineNumber': 3,
          'startColumn': 4,
          'endLineNumber': 3,
          'endColumn': 6,
          'text': 'ZZ',
        },
      ],
    },
    <String, Object?>{
      'name': 'common prefix is stripped before matching',
      'text': 'preX post\npreX post',
      'positions': <List<int>>[
        <int>[1, 1],
        <int>[2, 1],
      ],
      'primary': <String, Object?>{
        'startLineNumber': 1,
        'startColumn': 1,
        'endLineNumber': 1,
        'endColumn': 5,
        'text': 'preY',
      },
      'result': <Object?>[
        <String, Object?>{
          'startLineNumber': 2,
          'startColumn': 4,
          'endLineNumber': 2,
          'endColumn': 5,
          'text': 'Y',
        },
      ],
    },
  ];

  for (final Map<String, Object?> c in cases) {
    test('getSecondaryEdits: ${c['name']}', () {
      final _FakeModel model = _FakeModel(c['text']! as String);
      final List<Position> positions = (c['positions']! as List<List<int>>)
          .map((List<int> p) => Position(p[0], p[1]))
          .toList();
      final List<TextReplacement?> actual =
          getSecondaryEdits(model, positions, _primary(c['primary']! as Map<String, Object?>));
      final List<Map<String, Object?>?> normalized =
          actual.map(_normalize).toList();

      expect(normalized, c['result']! as List<Object?>);
    });
  }

  test('DisposableCallback handler forwards until disposed', () {
    final DisposableCallback<int> cb = DisposableCallback<int>((int v) {});
    final List<int> seen = <int>[];
    final DisposableCallback<int> recording =
        DisposableCallback<int>((int v) => seen.add(v));
    recording.handler(1);
    expect(seen, <int>[1]);
    recording.dispose();
    recording.handler(2);
    expect(seen, <int>[1]);
    cb.dispose();
  });

  test('createDisposableCb forwards and is cut off by store disposal', () {
    final DisposableStore store = DisposableStore();
    final List<int> seen = <int>[];
    final void Function(int) handler =
        createDisposableCb<int>((int v) => seen.add(v), store);
    handler(3);
    expect(seen, <int>[3]);
    store.dispose();
    handler(4);
    expect(seen, <int>[3]);
  });
}