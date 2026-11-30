// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/long_lines_helper/browser/longLinesHelper.ts
// @bfbf12b
// Translated 1:1. `EditorAction`/contribution registration carrier from
// editorExtensionsContracts.dart (editorExtensions.ts pending); ICodeEditor
// is an erased interface carried structurally.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../browser/editor_extensions_contracts.dart'
    show
        EditorContributionInstantiation,
        registerEditorContribution;
import '../../../common/config/editor_options.dart' show EditorOption;

/// 1:1: `MouseTargetType` const enum subset (source: browser/editorBrowser.ts)
class MouseTargetTypeForLongLines {
  static const int CONTENT_TEXT = 7;
}

/// Minimal `ICodeEditor` surface used here.
abstract class ICodeEditorForLongLines {
  Object? getContribution(String id);
  void Function(void Function(Object e) handler)? get onMouseDown;
  Object getOption(Object option);
  void updateOptions(Map<String, Object?> options);
}

/// 1:1: `class LongLinesHelper extends Disposable implements IEditorContribution`
class LongLinesHelper extends Disposable {
  LongLinesHelper(this._editor) {
    register(_registerMouseDown(_editor.onMouseDown!, (Object e) {
      final num stopRenderingLineAfter =
          (_editor.getOption(EditorOption.stopRenderingLineAfter) as num?) ?? -1;
      final int targetType = _readTargetType(e);
      final int column = _readTargetColumn(e);
      if (stopRenderingLineAfter >= 0 &&
          targetType == MouseTargetTypeForLongLines.CONTENT_TEXT &&
          column >= stopRenderingLineAfter) {
        _editor.updateOptions(<String, Object?>{'stopRenderingLineAfter': -1});
      }
    }));
  }

  static const String ID = 'editor.contrib.longLinesHelper';

  /// 1:1: `public static get(editor)`
  static LongLinesHelper? get(ICodeEditorForLongLines editor) =>
      editor.getContribution(ID) as LongLinesHelper?;

  final ICodeEditorForLongLines _editor;
}

int _readTargetType(Object e) {
  if (e is Map && e['target'] is Map) return (e['target'] as Map)['type'] as int;
  if (e is Map && e['type'] is int) return e['type'] as int;
  return 0;
}

int _readTargetColumn(Object e) {
  final Object? target = e is Map ? e['target'] : null;
  final Object? position = target is Map ? target['position'] : null;
  if (position is Map && position['column'] is num) {
    return (position['column'] as num).toInt();
  }
  return 0;
}

/// 1:1: `registerEditorContribution(LongLinesHelper.ID, LongLinesHelper, BeforeFirstInteraction)`
void registerLongLinesHelper() => registerEditorContribution(
      LongLinesHelper.ID,
      LongLinesHelper,
      EditorContributionInstantiation.BeforeFirstInteraction,
    );


/// Wrap an Event-style registration into an IDisposable (no-op dispose on the
/// Flutter side; the source's onMouseDown returns a disposable).
class _MouseDownRegistration implements IDisposable {
  _MouseDownRegistration(this.handler);
  final void Function(Object e) handler;
  @override
  void dispose() {}
}

IDisposable _registerMouseDown(
        void Function(void Function(Object e)) register,
        void Function(Object e) handler) {
  register(handler);
  return _MouseDownRegistration(handler);
}
