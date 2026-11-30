// 1:1 replay of `editor/test/browser/services/openerService.test.ts`.
// Truth: tool/ts2dart/_batch460_truth.cjs -> batch460_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/cancellation.dart' show CancellationToken;
import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/browser/services/opener_service.dart'
    show OpenerService;
import '../lib/src/monaco/platform/opener/common/opener.dart'
    show
        IExternalOpener,
        IValidator,
        OpenOptions,
        ResolveExternalUriOptions;

class _NoopDisposable implements IDisposable {
  const _NoopDisposable();
  @override
  void dispose() {}
}

class _Log {
  final List<Object?> editor = <Object?>[];
  final List<Object?> commands = <Object?>[];
  final List<Object?> external = <Object?>[];
}

class _EditorService {
  _EditorService(this.log);
  final _Log log;

  Future<void> openCodeEditor(Object input, Object? source, Object? side) async {
    final Map<dynamic, dynamic> map = input as Map<dynamic, dynamic>;
    final URI resource = map['resource'] as URI;
    final Map<dynamic, dynamic> options = map['options'] as Map<dynamic, dynamic>;
    final Object? selection = options['selection'];
    Map<String, Object?>? sel;
    if (selection != null) {
      final dynamic s = selection;
      sel = <String, Object?>{
        'startLineNumber': s.startLineNumber,
        'startColumn': s.startColumn,
      };
      // JSON.stringify drops `undefined` fields in the truth harness.
      if (s.endLineNumber != null) sel['endLineNumber'] = s.endLineNumber;
      if (s.endColumn != null) sel['endColumn'] = s.endColumn;
    }
    log.editor.add(<String, Object?>{
      'scheme': resource.scheme,
      'path': resource.path,
      'fragment': resource.fragment,
      'selection': sel,
      'source': options['source'],
      'side': side,
    });
  }

  Object? getFocusedCodeEditor() => null;
}

class _CommandService {
  _CommandService(this.log);
  final _Log log;

  Future<void> executeCommand(String id, List<Object?> args) async {
    log.commands.add(<Object?>[id, args]);
  }
}

class _DefaultExternal implements IExternalOpener {
  _DefaultExternal(this.log);
  final _Log log;

  @override
  Future<bool> openExternal(String href, Object context,
          CancellationToken token) async {
    final dynamic c = context;
    log.external.add(<Object?>[
      href,
      (c.sourceUri as URI?)?.toString(),
      c.sourceHref,
    ]);
    return true;
  }

  @override
  void dispose() {}
}

class _RejectValidator implements IValidator {
  @override
  Future<bool> shouldOpen(Object resource, [Object? openOptions]) async => false;
}

class _ContributedExternal implements IExternalOpener {
  _ContributedExternal(this.log);
  final _Log log;

  @override
  Future<bool> openExternal(String href, Object context,
          CancellationToken token) async {
    final dynamic c = context;
    log.external.add(<Object?>['contributed', href, c.preferredOpenerId]);
    return true;
  }

  @override
  void dispose() {}
}

Future<Map<String, Object?>> _run(String target,
    [OpenOptions? options,
    void Function(OpenerService service, _Log log)? setup]) async {
  final log = _Log();
  final service = OpenerService(
      _EditorService(log), _CommandService(log));
  service.setDefaultExternalOpener(_DefaultExternal(log));
  setup?.call(service, log);
  Object? result;
  try {
    result = await service.open(URI.parse(target), options);
  } catch (e) {
    result = 'ERR:$e';
  }
  return <String, Object?>{
    'result': result,
    'log': <String, Object?>{
      'editor': log.editor,
      'commands': log.commands,
      'external': log.external,
    },
  };
}

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch460_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };
  final Map<String, dynamic> actual = <String, dynamic>{};
  void add(String name, Object? value) => actual[name] = value;

  test('OpenerService matches the real TS results', () async {
    add('editorScheme', await _run('another:///somepath'));
    add('fileSelection', await _run('file:///somepath#L23,45'));
    add('anotherSelection', await _run('another:///somepath#L23'));
    add('commandDisabled', await _run('command:someid'));
    add('commandAllowed',
        await _run('command:someid?%22123%22', OpenOptions(allowCommands: true)));
    add('commandAllowedArray', await _run('command:someid?[12,true]',
        OpenOptions(allowCommands: true)));
    add('internalScheme', await _run('private://x/y'));
    add('validatorReject', await _run('another:///somepath', null,
        (service, log) => service.registerValidator(_RejectValidator())));
    add('externalHttps', await _run('https://example.com/a'));
    add('contributedExternal', await _run('https://example.com/a',
        OpenOptions(allowContributedOpeners: 'custom'), (service, log) {
      service.registerExternalOpener(_ContributedExternal(log));
    }));

    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
