// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/gotoSymbol/browser/peek/
//   referencesController.ts @bfbf12b (430 lines, **no DOM references**).
//   Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ReferenceWidget` (`referencesWidget.ts`, still pending) and the editor/DI
//     services are dynamic handles; the widget is only reached through
//     [ReferencesController]'s hooks.
//   * `ReferencesModel` / `OneReference` / `Location` come from the ported
//     `referencesModel.dart`.
//   * `CancelablePromise` / `createCancelablePromise` / `DisposableStore` are
//     the ported base classes.
// ---------------------------------------------------------------------------

import '../../../../../base/common/async.dart' show CancelablePromise;
import '../../../../../base/common/errors.dart' show onUnexpectedError;
import '../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import '../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show IRange, Range;
import '../../../../../base/common/uri.dart' show URI;
import '../../../gotoSymbol/browser/references_model.dart' show OneReference, ReferencesModel;

/// 1:1: `ctxReferenceSearchVisible` (RawContextKey<boolean>).
class CtxReferenceSearchVisible {
  const CtxReferenceSearchVisible();

  static const String key = 'referenceSearchVisible';

  Object bindTo(dynamic contextKeyService) =>
      _ReferenceSearchVisibleBinding(contextKeyService);
}

class _ReferenceSearchVisibleBinding {
  _ReferenceSearchVisibleBinding(this._service);

  final dynamic _service;
  bool _value = false;

  void set(bool value) {
    _value = value;
    (_service as dynamic)?.setValue?.call(CtxReferenceSearchVisible.key, value);
  }

  void reset() {
    _value = false;
    (_service as dynamic)?.reset?.call(CtxReferenceSearchVisible.key);
  }
}

/// 1:1: `LayoutData` (peek view layout persistence; `referencesWidget.ts`).
class LayoutData {
  const LayoutData({this.ratio = 0.7, this.heightInLines = 18});

  final num ratio;
  final num heightInLines;

  /// 1:1: `LayoutData.fromJSON(raw)`.
  ///
  /// JSON parse failures are swallowed and the defaults apply; `||` (not `??`)
  /// semantics mean a `0` value also falls back.
  static LayoutData fromJSON(String raw) {
    num? ratio;
    num? heightInLines;
    try {
      final Object? decoded = jsonDecodeSafe(raw);
      if (decoded is Map) {
        ratio = decoded['ratio'] as num?;
        heightInLines = decoded['heightInLines'] as num?;
      }
    } catch (_) {
      //
    }
    return LayoutData(
      ratio: (ratio != null && ratio != 0) ? ratio : 0.7,
      heightInLines:
          (heightInLines != null && heightInLines != 0) ? heightInLines : 18,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'ratio': ratio,
        'heightInLines': heightInLines,
      };

  String toJSONString() => jsonEncodeSafe(toJson());
}

Object? jsonDecodeSafe(String value) {
  final Object? Function(String)? decode = _jsonDecode;
  if (decode == null) {
    return null;
  }
  try {
    return decode(value);
  } catch (_) {
    return null;
  }
}

String jsonEncodeSafe(Object? value) {
  final String Function(Object?)? encode = _jsonEncode;
  if (encode == null) {
    return '{}';
  }
  try {
    return encode(value);
  } catch (_) {
    return '{}';
  }
}

// Injectable JSON hooks so the module stays dependency-free for replay.
Object? Function(String)? _jsonDecode;
String Function(Object?)? _jsonEncode;

/// Installs the JSON codec used by [LayoutData].
void setReferencesControllerJsonCodec(
    Object? Function(String) decode, String Function(Object?) encode) {
  _jsonDecode = decode;
  _jsonEncode = encode;
}

/// 1:1: `ReferencesController` (abstract; concrete subclasses provide the
/// widget factory through [createWidget]).
class ReferencesController extends Disposable {
  ReferencesController({
    required this.defaultTreeKeyboardSupport,
    dynamic editor,
    dynamic contextKeyService,
    dynamic editorService,
    dynamic notificationService,
    dynamic instantiationService,
    dynamic storageService,
    dynamic configurationService,
  }) : super() {
    _editor = editor;
    _editorService = editorService;
    _notificationService = notificationService;
    _instantiationService = instantiationService;
    _storageService = storageService;
    _configurationService = configurationService;
    referenceSearchVisible = CtxReferenceSearchVisible()
        .bindTo(contextKeyService) as _ReferenceSearchVisibleBinding;
  }

  /// 1:1: `static readonly ID`.
  static const String ID = 'editor.contrib.referencesController';

  final bool defaultTreeKeyboardSupport;

  late final dynamic _editor;
  late final dynamic _editorService;
  late final dynamic _notificationService;
  /// 1:1: `@IInstantiationService` — used by subclasses to build the widget.
  dynamic get instantiationService => _instantiationService;

  late final dynamic _instantiationService;
  late final dynamic _storageService;
  late final dynamic _configurationService;
  late final _ReferenceSearchVisibleBinding referenceSearchVisible;

  final DisposableStore _disposables = DisposableStore();
  dynamic _widget;
  ReferencesModel? _model;
  bool? _peekMode;
  int _requestIdPool = 0;
  bool _ignoreModelChangeEvent = false;

  /// 1:1: `static get(editor)`.
  static ReferencesController? get(dynamic editor) =>
      (editor as dynamic).getContribution(ReferencesController.ID)
          as ReferencesController?;

  @override
  void dispose() {
    referenceSearchVisible.reset();
    _disposables.dispose();
    (_widget as dynamic)?.dispose?.call();
    _model?.dispose();
    _widget = null;
    _model = null;
    super.dispose();
  }

  /// 1:1: `toggleWidget(range, modelPromise, peekMode)`.
  Future<void> toggleWidget(Range range,
      CancelablePromise<ReferencesModel> modelPromise, bool peekMode) async {
    // close current widget and return early is position didn't change
    Position? widgetPosition;
    final dynamic widget = _widget;
    if (widget != null) {
      widgetPosition = (widget as dynamic).position as Position?;
    }
    closeWidget();
    if (widgetPosition != null && range.containsPosition(widgetPosition)) {
      return;
    }

    _peekMode = peekMode;
    referenceSearchVisible.set(true);

    // close the widget on model/mode changes
    _disposables.add((( _editor as dynamic).onDidChangeModelLanguage(() {
      closeWidget();
    })) as IDisposable);
    _disposables.add((( _editor as dynamic).onDidChangeModel(() {
      if (!_ignoreModelChangeEvent) {
        closeWidget();
      }
    })) as IDisposable);

    const String storageKey = 'peekViewLayout';
    final LayoutData data = LayoutData.fromJSON(
        (_storageService as dynamic).get(storageKey, 'profile', '{}')
            as String);
    _widget = createWidget(_editor, defaultTreeKeyboardSupport, data);
    ((_widget as dynamic).setTitle('Loading...'));
    (_widget as dynamic).show(range);

    _disposables.add(((_widget as dynamic).onDidClose(() {
      modelPromise.cancel();
      final dynamic currentWidget = _widget;
      if (currentWidget != null) {
        (_storageService as dynamic).store(
            storageKey,
            jsonEncodeSafe((currentWidget as dynamic).layoutData),
            'profile',
            'machine');
        if (!((currentWidget as dynamic).isClosing as bool)) {
          // to prevent calling this too many times, check whether it was
          // already closing.
          closeWidget();
        }
        _widget = null;
      } else {
        closeWidget();
      }
    })) as IDisposable);

    _disposables.add(((_widget as dynamic).onDidSelectReference((dynamic event) {
      final dynamic element = (event as dynamic).element;
      final String kind = (event as dynamic).kind as String;
      if (element == null) {
        return;
      }
      switch (kind) {
        case 'open':
          if ((event as dynamic).source != 'editor' ||
              ((_configurationService as dynamic)
                      .getValue('editor.stablePeek') as bool?) !=
                  true) {
            // when stable peek is configured we don't close
            // the peek window on selecting the editor
            openReference(element as OneReference, false, false);
          }
          break;
        case 'side':
          openReference(element as OneReference, true, false);
          break;
        case 'goto':
          if (peekMode) {
            _gotoReference(element as OneReference, true);
          } else {
            openReference(element, false, true);
          }
          break;
      }
    })) as IDisposable);

    final int requestId = ++_requestIdPool;

    try {
      final ReferencesModel model = await modelPromise;

      // still current request? widget still open?
      if (requestId != _requestIdPool || _widget == null) {
        model.dispose();
        return;
      }

      _model?.dispose();
      _model = model;

      // show widget
      await ((_widget as dynamic).setModel(_model!) as Future<void>);
      final dynamic widgetAfterSet = _widget;
      final ReferencesModel? modelAfterSet = _model;
      if (widgetAfterSet != null &&
          modelAfterSet != null &&
          ((_editor as dynamic).hasModel() as bool)) {
        // might have been closed

        // set title
        if (!modelAfterSet.isEmpty) {
          (widgetAfterSet as dynamic).setMetaTitle(
              '${modelAfterSet.title} (${modelAfterSet.references.length})');
        } else {
          (widgetAfterSet as dynamic).setMetaTitle('');
        }

        // set 'best' selection
        final dynamic uri = ((_editor as dynamic).getModel() as dynamic).uri;
        final Position pos =
            Position(range.startLineNumber, range.startColumn);
        final OneReference? selection =
            modelAfterSet.nearestReference(uri, pos);
        if (selection != null) {
          await ((widgetAfterSet as dynamic).setSelection(selection)
              as Future<void>);
          if (_widget != null &&
              ((_editor as dynamic).getOption(
                          EditorOption.peekWidgetDefaultFocus) ==
                      'editor')) {
            ((_widget as dynamic).focusOnPreviewEditor());
          }
        }
      }
    } catch (error) {
      (_notificationService as dynamic).error(error);
    }
  }

  /// 1:1: `changeFocusBetweenPreviewAndReferences()`.
  void changeFocusBetweenPreviewAndReferences() {
    final dynamic widget = _widget;
    if (widget == null) {
      // can be called while still resolving...
      return;
    }
    if ((widget as dynamic).isPreviewEditorFocused() as bool) {
      (widget as dynamic).focusOnReferenceTree();
    } else {
      (widget as dynamic).focusOnPreviewEditor();
    }
  }

  /// 1:1: `async goToNextOrPreviousReference(fwd)`.
  Future<void> goToNextOrPreviousReference(bool fwd) async {
    if (!((_editor as dynamic).hasModel() as bool) ||
        _model == null ||
        _widget == null) {
      // can be called while still resolving...
      return;
    }
    final dynamic currentPosition = (_widget as dynamic).position;
    if (currentPosition == null) {
      return;
    }
    final OneReference? source = _model!.nearestReference(
        ((_editor as dynamic).getModel() as dynamic).uri as URI,
        currentPosition as Position);
    if (source == null) {
      return;
    }
    final OneReference target = _model!.nextOrPreviousReference(source, fwd);
    final bool editorFocus =
        (_editor as dynamic).hasTextFocus() as bool;
    final bool previewEditorFocus =
        (_widget as dynamic).isPreviewEditorFocused() as bool;
    await ((_widget as dynamic).setSelection(target) as Future<void>);
    await _gotoReference(target, false);
    if (editorFocus) {
      (_editor as dynamic).focus();
    } else if (_widget != null && previewEditorFocus) {
      (_widget as dynamic).focusOnPreviewEditor();
    }
  }

  /// 1:1: `async revealReference(reference)`.
  Future<void> revealReference(OneReference reference) async {
    if (!((_editor as dynamic).hasModel() as bool) ||
        _model == null ||
        _widget == null) {
      // can be called while still resolving...
      return;
    }

    await ((_widget as dynamic).revealReference(reference) as Future<void>);
  }

  /// 1:1: `closeWidget(focusEditor = true)`.
  void closeWidget([bool focusEditor = true]) {
    (_widget as dynamic)?.dispose?.call();
    _model?.dispose();
    referenceSearchVisible.reset();
    _disposables.clear();
    _widget = null;
    _model = null;
    if (focusEditor) {
      (_editor as dynamic).focus();
    }
    _requestIdPool += 1; // Cancel pending requests
  }

  /// 1:1: `_gotoReference(ref, pinned)`.
  Future<void> _gotoReference(OneReference ref, bool pinned) async {
    (_widget as dynamic)?.hide?.call();

    _ignoreModelChangeEvent = true;
    final Range range = Range.lift((ref as dynamic).range as IRange?)!
        .collapseToStart();

    try {
      final dynamic openedEditor = await ((_editorService as dynamic)
          .openCodeEditor(<String, Object?>{
        'resource': (ref as dynamic).uri,
        'options': <String, Object?>{
          'selection': range,
          'selectionSource': 'jump',
          'pinned': pinned,
        },
      }, _editor) as Future<Object?>);
      _ignoreModelChangeEvent = false;

      final dynamic widget = _widget;
      if (openedEditor == null || widget == null) {
        // might have been closed
        return;
      }
      (widget as dynamic).focus();
    } catch (error) {
      _ignoreModelChangeEvent = false;
      onUnexpectedError(error);
    }
  }

  /// 1:1: `openReference(ref, sideBySide, pinned)` — provided by subclasses in
  /// the source; the port keeps it abstract via [createWidget].
  Future<void> openReference(OneReference ref, bool sideBySide, bool pinned) {
    throw UnimplementedError(
        'openReference is implemented by the concrete contribution');
  }

  /// 1:1: `instantiationService.createInstance(ReferenceWidget, ...)` —
  /// the widget factory (host-provided).
  dynamic Function(dynamic editor, bool defaultTreeKeyboardSupport,
      LayoutData data) createWidget = (_, __, ___) =>
      throw UnimplementedError('createWidget must be provided by the host');

  /// Test/replay seams.
  dynamic get widgetNow => _widget;
  ReferencesModel? get modelNow => _model;
  int get requestIdPoolNow => _requestIdPool;
  bool get ignoreModelChangeEventNow => _ignoreModelChangeEvent;
  bool get searchVisibleNow => referenceSearchVisible._value;

  /// Test/replay seam: `_peekMode`.
  bool? get peekModeNow => _peekMode;
}
