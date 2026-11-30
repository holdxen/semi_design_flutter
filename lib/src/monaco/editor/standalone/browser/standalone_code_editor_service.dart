// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/standalone/browser/standaloneCodeEditorService.ts
// (107 lines). Translated 1:1. Do not refactor.
//
// Adaptation: `AbstractCodeEditorService` is untranslated, so a local carrier
// base declares only the members this class uses (same approach as
// editor/test/browser/editorTestServices.dart).
// ---------------------------------------------------------------------------

import '../../../base/browser/dom.dart' show windowOpenNoOpener;
import '../../../base/common/event.dart' show Emitter, Event;
import '../../../base/common/lifecycle.dart' show IDisposable;
import '../../../base/common/network.dart' show Schemas;
import '../../../base/common/uri.dart' show URI;
import '../../common/editor_common.dart' show ScrollType;

/// Local carrier for the untranslated `AbstractCodeEditorService`.
abstract class AbstractCodeEditorService {
  AbstractCodeEditorService();

  final Emitter<void> _added = Emitter<void>();
  Event<void> get onCodeEditorAdd => _added.event;
  final Emitter<void> _removed = Emitter<void>();
  Event<void> get onCodeEditorRemove => _removed.event;

  List<Object> listCodeEditors() => <Object>[];

  IDisposable registerCodeEditorOpenHandler(
      Future<Object?> Function(Object input, Object? source, bool? sideBySide) fn) {
    _handlers.add(fn);
    return _Disposable();
  }

  List<Future<Object?> Function(Object, Object?, bool?)> get handlers => _handlers;
  void fireEditorAdded() => _added.fire(null);
  void fireEditorRemoved() => _removed.fire(null);
  final List<Future<Object?> Function(Object, Object?, bool?)> _handlers =
      <Future<Object?> Function(Object, Object?, bool?)>[];
}

class _Disposable implements IDisposable {
  const _Disposable();
  @override
  void dispose() {}
}

/// 1:1: `export class StandaloneCodeEditorService`.
class StandaloneCodeEditorService extends AbstractCodeEditorService {
  StandaloneCodeEditorService(Object contextKeyService, Object themeService)
      : super() {
    onCodeEditorAdd((void e) => _checkContextKey());
    onCodeEditorRemove((void e) => _checkContextKey());
    _editorIsOpen = (contextKeyService as dynamic).createKey('editorIsOpen', false);
    _activeCodeEditor = null;
    registerCodeEditorOpenHandler((Object input, Object? source, bool? sideBySide) async {
      if (source == null) return null;
      return doOpenEditor(source, input);
    });
  }

  static const String ID = 'editor.contrib.standaloneCodeEditorService';

  late final dynamic _editorIsOpen;
  Object? _activeCodeEditor;

  void _checkContextKey() {
    bool hasCodeEditor = false;
    for (final Object editor in listCodeEditors()) {
      if ((editor as dynamic).isSimpleWidget != true) {
        hasCodeEditor = true;
        break;
      }
    }
    _editorIsOpen.set(hasCodeEditor);
  }

  void setActiveCodeEditor(Object? activeCodeEditor) =>
      _activeCodeEditor = activeCodeEditor;

  Object? getActiveCodeEditor() => _activeCodeEditor;

  Future<Object?> doOpenEditor(Object editor, Object input) async {
    final Object? model = findModel(editor, (input as dynamic).resource as URI);
    if (model == null) {
      final Object? resource = (input as dynamic).resource;
      if (resource != null) {
        final String schema = (resource as URI).scheme;
        if (schema == Schemas.http || schema == Schemas.https) {
          windowOpenNoOpener(resource.toString());
          return editor;
        }
      }
      return null;
    }

    final Object? selection = (input as dynamic).options?.selection;
    if (selection != null) {
      final dynamic s = selection;
      if (s.endLineNumber is int && s.endColumn is int) {
        (editor as dynamic).setSelection(selection);
        (editor as dynamic).revealRangeInCenter(selection, ScrollType.Immediate);
      } else {
        final Object pos = <String, Object?>{
          'lineNumber': s.startLineNumber,
          'column': s.startColumn,
        };
        (editor as dynamic).setPosition(pos);
        (editor as dynamic).revealPositionInCenter(pos, ScrollType.Immediate);
      }
    }
    return editor;
  }

  Object? findModel(Object editor, URI resource) {
    final Object? model = (editor as dynamic).getModel();
    if (model != null && (model as dynamic).uri.toString() != resource.toString()) {
      return null;
    }
    return model;
  }
}
