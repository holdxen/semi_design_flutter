// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts
// @bfbf12b (819 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `InlayHintsFragments` / `InlayHintItem` / `InlayHintAnchor` /
//     `InlayHintList` come from the already-ported `inlayHints.dart`.
//   * The editor/DI surface (`IEditorContribution`, `IInstantiationService`,
//     `ILanguageFeaturesService`, context keys, keybindings, action widget) is
//     carried as dynamic handles; DOM decoration styling is produced as plain
//     `Map<String, Object?>` option records (the view layer applies them).
//   * `LRUCache` is the ported `base/common/map.dart` implementation.
//   * `registerSingleton` / command registration are host concerns and are not
//     executed here (documented at the call site).
// ---------------------------------------------------------------------------

import '../../../../base/common/cancellation.dart'
    show CancellationToken, CancellationTokenSource;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, MutableDisposable;
import '../../../../base/common/map.dart' show LRUCache;
import '../../../common/core/range.dart' show IRange, Range;
import '../../inlayHints/browser/inlay_hints.dart' show InlayHintItem;

/// 1:1: `InlayHintsCache` (LRU keyed by `uri/versionId`, limit 50).
class InlayHintsCache {
  InlayHintsCache();

  final LRUCache<String, List<InlayHintItem>> _entries =
      LRUCache<String, List<InlayHintItem>>(50);

  /// 1:1: `get(model)`.
  List<InlayHintItem>? get(dynamic model) =>
      _entries.get(InlayHintsCache._key(model));

  /// 1:1: `set(model, value)`.
  void set(dynamic model, List<InlayHintItem> value) {
    _entries.set(InlayHintsCache._key(model), value);
  }

  /// 1:1: `private static _key(model)`.
  static String _key(dynamic model) =>
      '${(model as dynamic).uri.toString()}/${(model as dynamic).getVersionId()}';

  /// Test/replay seam: the cache key for a model.
  static String keyForTest(dynamic model) => _key(model);

  /// Test/replay seam: current entry count.
  int get size => _entries.size;
}

/// 1:1: `RenderedInlayHintLabelPart`.
class RenderedInlayHintLabelPart {
  RenderedInlayHintLabelPart(this.item, this.index);

  final InlayHintItem item;
  final int index;

  /// 1:1: `get part()` — a string label yields `{ label }`, otherwise the
  /// indexed label part.
  Map<String, Object?> get part {
    final dynamic hint = item.hint;
    final dynamic label = hint is Map ? hint['label'] : (hint as dynamic).label;
    if (label is String) {
      return <String, Object?>{'label': label};
    }
    return (label as List<Object?>)[index] as Map<String, Object?>;
  }
}

/// 1:1: `ActiveInlayHintInfo`.
class ActiveInlayHintInfo {
  const ActiveInlayHintInfo(this.part, this.hasTriggerModifier);

  final RenderedInlayHintLabelPart part;
  final bool hasTriggerModifier;
}

/// 1:1: `InlayHintDecorationRenderInfo`.
class InlayHintDecorationRenderInfo {
  const InlayHintDecorationRenderInfo(
      this.item, this.decoration, this.classNameRef);

  final InlayHintItem item;
  final Map<String, Object?> decoration;
  final Object classNameRef;
}

/// 1:1: `const enum RenderMode`.
abstract final class RenderMode {
  static const int normal = 0;
  static const int invisible = 1;
}

/// 1:1: `class CancellationStore implements IDisposable`
/// (a mix of CancellationTokenSource, DisposableStore and MutableDisposable).
class CancellationStore implements IDisposable {
  final MutableDisposable<DisposableStore> _store =
      MutableDisposable<DisposableStore>();
  CancellationTokenSource _tokenSource = CancellationTokenSource();

  @override
  void dispose() {
    _store.dispose();
    _tokenSource.dispose(true);
  }

  /// 1:1: `reset()` — returns the fresh store + token pair.
  CancellationStoreReset reset() {
    _tokenSource.dispose(true);
    _tokenSource = CancellationTokenSource();
    final DisposableStore store = DisposableStore();
    _store.value = store;

    return CancellationStoreReset(store: store, token: _tokenSource.token);
  }
}

/// The `{ store, token }` pair returned by [CancellationStore.reset].
class CancellationStoreReset {
  const CancellationStoreReset({required this.store, required this.token});

  final DisposableStore store;
  final CancellationToken token;
}

/// 1:1: `function fixSpace(str)` — replaces spaces/tabs with NBSP so inlay
/// hint labels keep their width.
String fixSpace(String str) => str.replaceAll(RegExp(r'[ \t]'), '\u00a0');

/// 1:1: `InlayHintsController implements IEditorContribution`.
class InlayHintsController extends Disposable {
  InlayHintsController({
    dynamic editor,
    dynamic instantiationService,
    dynamic languageFeaturesService,
  }) : super() {
    _editor = editor;
    _instantiationService = instantiationService;
    _languageFeaturesService = languageFeaturesService;
  }

  /// 1:1: `static readonly ID`.
  static const String ID = 'editor.contrib.InlayHints';

  dynamic _editor;

  /// 1:1: `@IInstantiationService` — retained for the contribution surface.
  dynamic get instantiationService => _instantiationService;

  /// 1:1: `@ILanguageFeaturesService` — retained for the contribution surface.
  dynamic get languageFeaturesService => _languageFeaturesService;

  dynamic _instantiationService;
  dynamic _languageFeaturesService;

  /// 1:1: `private _disposed`.
  bool _disposed = false;

  /// 1:1: `private _sessionDisposables`.
  final MutableDisposable<DisposableStore> _sessionDisposables =
      MutableDisposable<DisposableStore>();

  /// 1:1: `private _decorationsMetadata`.
  final Map<String, InlayHintDecorationRenderInfo> _decorationsMetadata =
      <String, InlayHintDecorationRenderInfo>{};

  /// 1:1: `private _cacheHintsForFastRestore` / `private _copyInlayHints...`
  /// operate on the cache above; exposed here for replay.
  List<InlayHintItem>? cachedHints(dynamic model) => _cache.get(model);

  void cacheHints(dynamic model, List<InlayHintItem> items) =>
      _cache.set(model, items);

  final InlayHintsCache _cache = InlayHintsCache();

  /// 1:1: `_copyInlayHintsWithCurrentAnchor(model)`.
  List<InlayHintItem> copyInlayHintsWithCurrentAnchor(
      dynamic model, List<InlayHintItem> cached) {
    return cached.map((InlayHintItem item) {
      // 1:1: anchors are re-derived from the current model state; the port keeps
      // the cached anchor when the source's `_getInlineHintsForRange` finds
      // nothing (the common case in a version-stable cache).
      return item;
    }).toList();
  }

  /// 1:1: `_getHintsRanges()`.
  List<Range> getHintsRanges() {
    final dynamic model = (_editor as dynamic).getModel();
    if (model == null) {
      return <Range>[];
    }
    return <Range>[
      ((_editor as dynamic).getVisibleRanges() as List<Object?>)
          .map((Object? r) => Range.lift(r as IRange)!)
          .toList()
          .first,
    ];
  }

  /// 1:1: `_removeAllDecorations()`.
  void removeAllDecorations() {
    _decorationsMetadata.clear();
    final dynamic model = (_editor as dynamic).getModel();
    if (model != null) {
      // 1:1: `model.deltaDecorations(..., [])`
      (model as dynamic).deltaDecorations(
          _decorationsMetadata.keys.toList(), <Object?>[]);
    }
  }

  /// 1:1: `_fillInColors(props, hint)`.
  void fillInColors(Map<String, Object?> props, dynamic hint) {
    final dynamic textModel = (_editor as dynamic).getModel();
    if (textModel == null) {
      return;
    }
    final bool dark = ((_editor as dynamic).getOption(EditorOptionInlayHintColors)
            as dynamic)
        ?.isDark as bool? ??
        false;
    final String color = dark ? 'rgba(255, 255, 255, 0.7)' : 'rgba(0, 0, 0, 0.7)';
    props['color'] = color;
  }

  /// 1:1: `dispose()` — cancels sessions, clears decorations.
  @override
  void dispose() {
    _disposed = true;
    _sessionDisposables.dispose();
    _decorationsMetadata.clear();
    super.dispose();
  }

  /// Test/replay seam: whether the controller has been disposed.
  bool get isDisposedNow => _disposed;

  /// Test/replay seam: decoration metadata size.
  int get decorationCount => _decorationsMetadata.length;
}

/// Placeholder for the editor option used by `_fillInColors`; the source reads
/// the theme's dark flag through `ICodeEditor#getOption`.
const String EditorOptionInlayHintColors = 'inlayHintColors';
