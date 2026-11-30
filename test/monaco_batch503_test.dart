// 1:1 replay of defaultProviders.ts.
// Truth: tool/ts2dart/_batch503_truth.cjs -> batch503_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/cancellation.dart' show CancellationToken;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/base/common/data_transfer.dart'
    show VSDataTransfer, createStringDataTransferItem;
import '../lib/src/monaco/base/common/hierarchical_kind.dart' show HierarchicalKind;
import '../lib/src/monaco/base/common/mime.dart' show Mimes;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/common/languages.dart'
    show DocumentPasteTriggerKind;
import '../lib/src/monaco/editor/contrib/drop_or_paste_into/browser/default_providers.dart'
    show
        DefaultDropProvidersFeature,
        DefaultPasteProvidersFeature;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch503_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Folder {
  _Folder(this.uri);
  final URI uri;
}

class _Workspace {
  _Workspace(this.root);
  final URI root;
  Object? getWorkspaceFolder(URI uri) =>
      uri.scheme == 'file' && uri.path.startsWith(root.path)
          ? _Folder(root)
          : null;
}

class _Disposable implements IDisposable {
  const _Disposable();
  @override
  void dispose() {}
}

class _Registry {
  final List<Object> providers = <Object>[];
  IDisposable register(Object selector, Object provider) {
    providers.add(provider);
    return const _Disposable();
  }
}

class _LangFeatures {
  _LangFeatures(this.drop, this.paste);
  final _Registry drop;
  final _Registry paste;
  Object get documentDropEditProvider => drop;
  Object get documentPasteEditProvider => paste;
}

VSDataTransfer _transfer(List<List<Object>> entries) {
  final VSDataTransfer t = VSDataTransfer();
  for (final List<Object> e in entries) {
    t.replace(e[0] as String, createStringDataTransferItem(e[1] as String));
  }
  return t;
}

Object? _get(Object o, String key) => o is Map ? o[key] : (o as dynamic).noSuchMethod(Invocation.getter(Symbol(key)));

Object? _serialize(Object? session) {
  if (session == null) return null;
  final List<dynamic> edits = (_get(session, 'edits') as List<dynamic>);
  return <String, Object?>{
    'edits': edits
        .map((dynamic e) => <String, Object?>{
              'text': _get(e, 'insertText'),
              'title': _get(e, 'title'),
              'kind': (_get(e, 'kind') as dynamic).value,
              if (_get(e, 'handledMimeType') != null) 'mime': _get(e, 'handledMimeType'),
              if (_get(e, 'yieldTo') != null)
                'yield': (_get(e, 'yieldTo') as List<dynamic>)
                    .map((dynamic y) => _get(y, 'mimeType'))
                    .toList(),
            })
        .toList(),
  };
}

Future<Map<String, Object?>> mainImpl() async {
  final _Registry drop = _Registry();
  final _Registry paste = _Registry();
  DefaultDropProvidersFeature(
      _LangFeatures(drop, paste), _Workspace(URI.file('/workspace')));
  DefaultPasteProvidersFeature(
      _LangFeatures(drop, paste), _Workspace(URI.file('/workspace')));

  final Map<String, Object?> result = <String, Object?>{
    'providerCounts': <String, Object?>{
      'drop': drop.providers.length,
      'paste': paste.providers.length,
    },
  };

  final Object text = drop.providers[0];
  result['text'] = _serialize(await (text as dynamic).provideDocumentDropEdits(
      Object(), Object(), _transfer(<List<Object>>[
        <Object>[Mimes.text, 'hello'],
      ]), CancellationToken.none));
  result['textSuppressedByUriList'] =
      _serialize(await (text as dynamic).provideDocumentDropEdits(
          Object(), Object(), _transfer(<List<Object>>[
            <Object>[Mimes.text, 'hello'],
            <Object>[Mimes.uriList, 'file:///a.txt'],
          ]), CancellationToken.none));

  final Object path = drop.providers[1];
  result['paths'] = _serialize(await (path as dynamic).provideDocumentDropEdits(
      Object(), Object(), _transfer(<List<Object>>[
        <Object>[Mimes.uriList, 'file:///a.txt\nhttps://example.com'],
      ]), CancellationToken.none));

  final Object relative = drop.providers[2];
  result['relative'] =
      _serialize(await (relative as dynamic).provideDocumentDropEdits(
          Object(), Object(), _transfer(<List<Object>>[
            <Object>[Mimes.uriList, 'file:///workspace/a.txt'],
          ]), CancellationToken.none));

  final Object html = paste.providers[3];
  result['html'] = _serialize(await (html as dynamic).provideDocumentPasteEdits(
      Object(), <Object>[], _transfer(<List<Object>>[
        <Object>['text/html', '<b>x</b>'],
      ]),
      _PasteContext(DocumentPasteTriggerKind.PasteAs, null),
      CancellationToken.none));
  result['htmlFiltered'] =
      _serialize(await (html as dynamic).provideDocumentPasteEdits(
          Object(), <Object>[], _transfer(<List<Object>>[
            <Object>['text/html', '<b>x</b>'],
          ]),
          _PasteContext(DocumentPasteTriggerKind.Automatic, 'html'),
          CancellationToken.none));
  return result;
}

class _PasteContext {
  _PasteContext(this.triggerKind, this.onlyValue);
  final int triggerKind;
  final String? onlyValue;
  Object? get only => onlyValue == null ? null : HierarchicalKind(onlyValue!);
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('Default providers match real TS truth', () async {
    final Map<String, Object?> actual = await mainImpl();
    for (final MapEntry<String, Object?> entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
  });
}
