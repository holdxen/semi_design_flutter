// 1:1 replay of editor/browser/services/bulkEditService.ts runtime surface.
// Truth: tool/ts2dart/_batch473_truth.cjs -> batch473_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/browser/services/bulk_edit_service.dart'
    show ResourceEdit, ResourceFileEdit, ResourceTextEdit;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch473_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _PlainTextEdit {
  _PlainTextEdit(this.resource, this.textEdit, [this.versionId]);

  final URI resource;
  final Object textEdit;
  final int? versionId;
}

class _BadTextEdit {
  _BadTextEdit(this.resource, this.textEdit);
  final String resource;
  final Object textEdit;
}

class _PlainFileEdit {
  _PlainFileEdit({this.oldResource, this.newResource});

  final URI? oldResource;
  final URI? newResource;
}

class _WorkspaceEditFake {
  _WorkspaceEditFake(this.edits);
  final List<Object?> edits;
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  final URI uri = URI.parse('file:///a');
  final Object textEdit = Object();

  test('bulk edit resource classes match the real TS results', () {
    final Map<String, Object?> actual = <String, Object?>{
      'textIs_plain': ResourceTextEdit.isCandidate(_PlainTextEdit(uri, textEdit)),
      'textIs_noUri':
          ResourceTextEdit.isCandidate(_BadTextEdit('file:///a', textEdit)),
      'textIs_instance':
          ResourceTextEdit.isCandidate(ResourceTextEdit(uri, textEdit)),
      'fileIs_new': ResourceFileEdit.isCandidate(_PlainFileEdit(newResource: uri)),
      'fileIs_old': ResourceFileEdit.isCandidate(_PlainFileEdit(oldResource: uri)),
      'fileIs_none': ResourceFileEdit.isCandidate(_PlainFileEdit()),
    };

    final ResourceTextEdit t1 =
        ResourceTextEdit.lift(_PlainTextEdit(uri, textEdit, 3));
    actual['textLift'] = <String, Object?>{
      'kind': t1.runtimeType.toString(),
      'versionId': t1.versionId,
      'uri': t1.resource.toString(),
    };
    actual['textLift_same'] = identical(t1, ResourceTextEdit.lift(t1));

    final ResourceFileEdit f1 =
        ResourceFileEdit.lift(_PlainFileEdit(oldResource: uri));
    actual['fileLift'] = <String, Object?>{
      'kind': f1.runtimeType.toString(),
      'old': f1.oldResource?.toString(),
      'new': f1.newResource?.toString(),
    };

    actual['convert'] = ResourceEdit.convert(_WorkspaceEditFake(<Object?>[
      _PlainTextEdit(uri, textEdit),
      _PlainFileEdit(oldResource: URI.parse('file:///b')),
    ])).map((ResourceEdit e) => e.runtimeType.toString()).toList();

    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
