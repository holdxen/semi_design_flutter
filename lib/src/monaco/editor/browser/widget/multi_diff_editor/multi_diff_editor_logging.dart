// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/widget/multi_diff_editor/multiDiffEditorLogging.ts
// (185 lines). Translated 1:1. Do not refactor.
// Adaptations: the pending MultiDiffEditorViewModel is erased to dynamic;
// `undefined` maps to Dart `null` and JS numbers to `num`.
// ---------------------------------------------------------------------------

import 'dart:convert' show jsonEncode, jsonDecode;

import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, toDisposable;
import '../../../../base/common/observable.dart'
    show IObservable, autorun, autorunWithStore, observableFromEvent;
import '../../../../base/common/resources.dart' show basename;
import '../../../../base/common/uri.dart' show URI;
import '../../../../platform/log/common/log.dart' show ILogServiceType, LogLevel;

/// 1:1: `ILoggedDiffItem`.
abstract class ILoggedDiffItem {
  String getKey();
  String getLabel();
  IObservable<bool> get collapsed;
  IObservable<num> get contentHeight;
}

/// 1:1: `ILoggedEditorState`. The view model type is a pending port, so it is
/// carried as `dynamic` here.
class ILoggedEditorState {
  ILoggedEditorState({
    required this.viewModel,
    required this.items,
    required this.spaceBetweenPx,
    required this.getScrollTop,
    required this.isPreserveFocusOnLoad,
  });

  final IObservable<dynamic> viewModel;
  final IObservable<List<ILoggedDiffItem>> items;
  final num spaceBetweenPx;
  final num Function() getScrollTop;
  final bool Function() isPreserveFocusOnLoad;
}

/// 1:1: `MultiDiffEditorLogger`.
class MultiDiffEditorLogger extends Disposable {
  final Map<String, bool> _lastLoggedCollapsed = <String, bool>{};
  final Map<String, num> _lastLoggedContentHeight = <String, num>{};
  final ILogServiceType _logService;
  late final IObservable<bool> _isEnabled;

  MultiDiffEditorLogger(this._logService) {
    _isEnabled = observableFromEvent<bool, Object?>(
      this,
      _logService.onDidChangeLogLevel as Function,
      (Object? _) => _logService.getLevel() <= LogLevel.Trace,
    );
  }

  /// 1:1: `get isEnabled`.
  bool get isEnabled => _isEnabled.get();

  /// 1:1: `log(message, data?)`.
  void log(String message, [Map<String, Object?>? data]) {
    if (!isEnabled) return;
    final String? formattedData = data == null
        ? null
        : data.entries
            .map((MapEntry<String, Object?> e) =>
                '${e.key}: ${_formatValue(e.value)}')
            .join(', ');
    _logService.trace(
      '[MultiDiffEditor] $message${formattedData == null ? '' : ' ($formattedData)'}',
    );
  }

  /// 1:1: `logStateChanges(state)`.
  void logStateChanges(ILoggedEditorState state) {
    register(autorunWithStore((dynamic reader, DisposableStore store) {
      if (!_isEnabled.read(reader as dynamic)) return;

      store.add(toDisposable(() {
        _lastLoggedCollapsed.clear();
        _lastLoggedContentHeight.clear();
      }));

      store.add(autorun((dynamic innerReader) {
        final dynamic viewModel = state.viewModel.read(innerReader as dynamic);
        log('view model changed', <String, Object?>{
          'hasViewModel': viewModel != null,
          'isLoading': viewModel == null
              ? null
              : (viewModel as dynamic).isLoading.read(innerReader as dynamic),
          'preserveFocusOnLoad': state.isPreserveFocusOnLoad(),
        });
      }));

      store.add(autorun((dynamic innerReader) {
        final List<String> changed = <String>[];
        for (final ILoggedDiffItem item in state.items.read(innerReader as dynamic)) {
          final bool collapsed = item.collapsed.read(innerReader as dynamic);
          final String key = item.getKey();
          if (_lastLoggedCollapsed[key] != collapsed) {
            _lastLoggedCollapsed[key] = collapsed;
            changed.add('${item.getLabel()}=$collapsed');
          }
        }
        if (changed.isNotEmpty) {
          log('collapsed state changed', <String, Object?>{'changed': changed});
        }
      }));

      store.add(autorun((dynamic innerReader) {
        final num scrollTop = state.getScrollTop();
        final List<String> changed = <String>[];
        num totalHeight = 0;
        for (final ILoggedDiffItem item in state.items.read(innerReader as dynamic)) {
          final num contentHeight = item.contentHeight.read(innerReader as dynamic);
          final String key = item.getKey();
          final num? lastContentHeight = _lastLoggedContentHeight[key];
          if (lastContentHeight != contentHeight) {
            final String abovePosition =
                totalHeight < scrollTop ? ' (above scroll offset)' : '';
            changed.add(
              '${item.getLabel()}: ${lastContentHeight ?? '?'} -> '
              '${_formatValue(contentHeight)}$abovePosition',
            );
            _lastLoggedContentHeight[key] = contentHeight;
          }
          totalHeight += contentHeight + state.spaceBetweenPx;
        }
        if (changed.isNotEmpty) {
          log('content height changed', <String, Object?>{
            'changed': changed,
            'totalHeight': totalHeight,
            'scrollTop': scrollTop,
          });
        }
      }));
    }));
  }
}

/// 1:1: `formatUri`.
String formatUri(URI? uri) {
  if (uri == null) return '<none>';
  final String base = basename(uri);
  if (base.isNotEmpty) return base;
  if (uri.authority.isNotEmpty) return uri.authority;
  return uri.scheme;
}

/// 1:1: `formatDiffItemKey`.
String formatDiffItemKey(String? key) {
  if (key == null) return '<none>';
  try {
    final Object? decoded = jsonDecode(key);
    if (decoded is! List) return key;
    final Object? original = decoded.isNotEmpty ? decoded[0] : null;
    final Object? modified = decoded.length > 1 ? decoded[1] : null;
    final Object? uri = modified ?? original;
    if (uri is! String) return '<none>';
    return formatUri(URI.parse(uri));
  } catch (_) {
    return key;
  }
}

String _formatValue(Object? value) {
  if (value == null) return '<undefined>';
  if (URI.isUri(value)) return formatUri(value as URI?);
  if (value is List) {
    return '[${value.map(_formatValue).join(', ')}]';
  }
  if (value is num) {
    final num rounded = (value * 100).round() / 100;
    if (rounded == rounded.roundToDouble()) {
      return rounded.toInt().toString();
    }
    return rounded.toString();
  }
  if (value is Map) return jsonEncode(value);
  return value.toString();
}
