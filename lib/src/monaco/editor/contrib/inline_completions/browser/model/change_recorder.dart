// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inline_completions/browser/model/changeRecorder.ts
// (79 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import 'dart:async' show Timer;

import '../../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../../../base/common/observable.dart' show autorun, observableFromEvent;
import '../../../../../platform/log/common/log.dart' show LogLevel, canLog;
import '../../../../browser/widget/code_editor/code_editor_widget.dart'
    show CodeEditorWidget;

/// 1:1: `export class TextModelChangeRecorder`.
class TextModelChangeRecorder extends Disposable {
  TextModelChangeRecorder(
    this._editor,
    Object instantiationService,
    Object loggerService,
  ) : super() {
    _structuredLogger = register((instantiationService as dynamic).createInstance(
            'StructuredLogger',
            'editor.inlineSuggest.logChangeReason.commandId')
        as IDisposable);

    final Object? logger = (loggerService as dynamic).createLogger(
        'textModelChanges',
        <String, Object?>{'hidden': false, 'name': 'Text Model Changes Reason'});
    final Object loggingLevel = observableFromEvent<int, Object>(
      this,
      (logger as dynamic).onDidChangeLogLevel,
      (Object? _) => (logger as dynamic).getLevel() as int,
    );

    register(autorun((dynamic reader) {
      if (!canLog((loggingLevel as dynamic).read(reader) as int, LogLevel.Trace)) {
        return;
      }
      (reader.store as dynamic).add((_editor as dynamic)
          .onDidChangeModelContent((Object e) {
        final Object model = (_editor as dynamic).getModel();
        if ((model as dynamic).uri.scheme == 'output') return;
        final List<dynamic> reasons =
            (e as dynamic).detailedReasons as List<dynamic>;
        (logger as dynamic).trace('onDidChangeModelContent: ' +
            reasons.map((dynamic r) => r.toKey(0x7fffffffffffffff) as String).join(', '));
      }));
    }));

    register(autorun((dynamic reader) {
      if (_editor is! CodeEditorWidget) return;
      if (!((_structuredLogger as dynamic).isEnabled.read(reader) as bool)) return;

      (reader.store as dynamic).add((_editor as dynamic)
          .onDidChangeModelContent((Object e) {
        final Object? tm = (_editor as dynamic).getModel();
        if (tm == null) return;
        final List<dynamic> reasons =
            (e as dynamic).detailedReasons as List<dynamic>;
        final dynamic reason = reasons.isNotEmpty ? reasons[0] : null;
        final Map<String, Object?> data = <String, Object?>{
          ...(reason?.metadata as Map<String, Object?>? ?? <String, Object?>{}),
          'sourceId': 'TextModel.setChangeReason',
          'source': reason?.metadata?.source,
          'time': DateTime.now().millisecondsSinceEpoch,
          'modelUri': (tm as dynamic).uri,
          'modelVersion': (tm as dynamic).getVersionId(),
        };
        Timer(Duration.zero, () {
          (_structuredLogger as dynamic).log(data);
        });
      }));
    }));
  }

  final Object _editor;
  late final IDisposable _structuredLogger;
}
