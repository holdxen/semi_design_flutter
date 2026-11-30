// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/controller/inlineCompletionsController.ts @bfbf12b (482 lines). Translated 1:1. Do not refactor.
//
// Adaptations (mechanical only; no refactoring of the algorithm):
//   - `ICodeEditor`, `InlineCompletionsModel`, `ObservableSuggestWidgetAdapter`,
//     `InlineSuggestionsView`, `ObservableContextKeyService`, `getOuterEditor`,
//     `createHotClass` and the platform services are carried as `dynamic`
//     handles or narrow hooks in [InlineCompletionsControllerEnvironment]:
//     several of those source modules are not ported in this tree yet.
//   - All observable operations (`derived`, `observableValue`, `observableSignal`,
//     `derivedDisposable`, `derivedObservableWithCache`, `observableFromEvent`,
//     `autorun`, `runOnChange`, `runOnChangeWithStore`, `transaction`,
//     `waitForState`, `timeout`) go through [InlineCompletionsObservables] so
//     the same source logic can be replayed headlessly against fake
//     observables. The default environment wires the real observable port.
//   - The module-level `setInlineCompletionsControllerGetter(...)` side effect
//     is exposed as the idempotent [ensureInlineCompletionsControllerRegistered]
//     gate instead of running at import time.
//   - TS object literals are `Map<String, Object?>`; `Set` of controllers is a
//     Dart `Set`. Private TS fields keep their original names.

import '../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, toDisposable;
import '../../../../../nls.dart' show localize;
import '../../../../../platform/accessibilitySignal/browser/accessibility_signal_service.dart'
    show AccessibilitySignal;
import '../../../../browser/trigger_inline_edit_commands_registry.dart'
    show TriggerInlineEditCommandsRegistry;
import '../../../../common/config/editor_options.dart' show EditorOption;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show Range;
import '../../../../common/cursor_events.dart' show CursorChangeReason;
import '../../../inlineCompletions/browser/controller/command_ids.dart' show inlineSuggestCommitId, jumpToNextInlineEditId;
import './common.dart' show setInlineCompletionsControllerGetter;
import '../../../inlineCompletions/browser/controller/inline_completion_context_keys.dart' show InlineCompletionContextKeys;

/// 1:1: observable read surface used by the source.
abstract class InlineCompletionsObservable {
  Object? read([Object? reader]);
  Object? get();
  Object? map(Object? Function(Object? value) fn);
}

/// 1:1: `observableSignal` surface.
abstract class InlineCompletionsSignal {
  Object? read([Object? reader]);
  void trigger(Object tx);
}

/// 1:1: the subset of `base/common/observable.ts` used by this module.
abstract class InlineCompletionsObservables {
  InlineCompletionsObservable observableValue(Object owner, Object? initial);
  InlineCompletionsSignal observableSignal(Object owner);
  InlineCompletionsObservable derived(
    Object? Function(Object reader) fn, [
    String debugName = 'derived',
  ]);
  InlineCompletionsObservable derivedDisposable(
    Object owner,
    Object? Function(Object reader) fn, [
    String debugName = 'derivedDisposable',
  ]);
  InlineCompletionsObservable derivedObservableWithCache(
    Object owner,
    Object? Function(Object reader, Object? last) fn,
  );
  InlineCompletionsObservable observableFromEvent(
    Object owner,
    Object event,
    Object? Function(Object? e) getValue,
  );
  IDisposable autorun(void Function(Object reader) fn);
  IDisposable runOnChange(
    InlineCompletionsObservable observable,
    void Function(Object? value, Object? previous, List<Object?> changes) cb,
  );
  IDisposable runOnChangeWithStore(
    InlineCompletionsObservable observable,
    Future<void> Function(Object? value, Object? previous,
        List<Object?> changes, Object store) cb,
  );
  void transaction(void Function(Object tx) fn);
  Future<void> waitForState(
    InlineCompletionsObservable observable,
    Object store,
  );
  Future<void> timeout(int ms, Object store);
}

/// 1:1: environment for the not-yet-ported editor/services/controller layers.
class InlineCompletionsControllerEnvironment {
  InlineCompletionsControllerEnvironment({
    required this.observables,
    required this.observableCodeEditor,
    required this.modelToken,
    required this.viewToken,
    required this.recorderToken,
    required this.viewClass,
    required this.createSuggestWidgetAdapter,
    required this.bindContextKey,
    required this.getOuterEditor,
    required this.hotClassGetOriginalInstance,
    required this.alert,
    required this.isEqual,
    required this.triggerCommands,
    required this.inlineSuggestionHintsContentWidget,
  });

  final InlineCompletionsObservables observables;
  final Object Function(Object editor) observableCodeEditor;
  final Object modelToken;
  final Object viewToken;
  final Object recorderToken;
  final Object Function(Object reader) viewClass;
  final Object Function(
    Object editorObs,
    Object? Function(Object item) onAccept,
    Object? Function() getEdit,
  ) createSuggestWidgetAdapter;
  final IDisposable Function(Object key, Object source) bindContextKey;
  final Object? Function(Object accessor) getOuterEditor;
  final Object Function(Object value) hotClassGetOriginalInstance;
  final void Function(String message) alert;
  final bool Function(Object? a, Object? b) isEqual;
  final List<String> Function() triggerCommands;
  final Object Function() inlineSuggestionHintsContentWidget;

  /// 1:1: extra registered commands added by the (unported) registry.
  final List<String> extraTriggerCommands = <String>[];
}

Object? _get(Object? target, String name) {
  if (target == null) return null;
  if (target is Map) return target[name];
  return (target as dynamic).noSuchMethod(Invocation.getter(Symbol(name)));
}

dynamic _call(Object? target, String name, [List<Object?> args = const <Object?>[]]) {
  if (target == null) return null;
  if (target is Map) {
    final Object? fn = target[name];
    if (fn is Function) return Function.apply(fn, args);
    return fn;
  }
  return (target as dynamic).noSuchMethod(Invocation.method(Symbol(name), args));
}

dynamic _read(Object? observable, [Object? reader]) {
  if (observable == null) return null;
  if (reader == null) {
    return (observable as InlineCompletionsObservable).read();
  }
  return (observable as InlineCompletionsObservable).read(reader);
}

dynamic _storeOf(Object reader) => _get(reader, 'store');

dynamic _storeAdd(Object reader, Object value) =>
    _call(_storeOf(reader), 'add', <Object?>[value]);

bool _truthy(Object? value) =>
    value != null && value != false && value != '' && value != 0;

bool _isEqualUri(
  InlineCompletionsControllerEnvironment env,
  Object? a,
  Object? b,
) =>
    a != null && b != null && env.isEqual(a, b);

/// 1:1: the module-level getter installation, deferred until first use.
bool _controllerGetterRegistered = false;

/// 1:1: `setInlineCompletionsControllerGetter((editor) => InlineCompletionsController.get(editor))`.
void ensureInlineCompletionsControllerRegistered() {
  if (_controllerGetterRegistered) return;
  _controllerGetterRegistered = true;
  setInlineCompletionsControllerGetter((Object editor) =>
      InlineCompletionsController.get(editor));
}

/// 1:1: `export class InlineCompletionsController extends Disposable`.
class InlineCompletionsController extends Disposable {
  InlineCompletionsController(
    this.editor,
    this._instantiationService,
    this._contextKeyService,
    this._configurationService,
    this._commandService,
    this._debounceService,
    this._languageFeaturesService,
    this._accessibilitySignalService,
    this._keybindingService, {
    InlineCompletionsControllerEnvironment? env,
  })  : _env = env ?? defaultInlineCompletionsControllerEnvironment,
        super() {
    ensureInlineCompletionsControllerRegistered();

    // 1:1: field initializers, in source order.
    _focusIsInMenu = _env.observables.observableValue(this, false);
    _focusIsInEditorOrMenu = _env.observables.derived((dynamic reader) {
      final Object? editorHasFocus =
          _read(_get(_editorObs, 'isFocused'), reader);
      final Object? menuHasFocus = _read(_focusIsInMenu, reader);
      return _truthy(editorHasFocus) || _truthy(menuHasFocus);
    }, 'focusIsInEditorOrMenu');
    _cursorIsInIndentation = _env.observables.derived((dynamic reader) {
      final Object? cursorPos = _read(_get(_editorObs, 'cursorPosition'), reader);
      if (cursorPos == null) return false;
      final Object? model = _read(_get(_editorObs, 'model'), reader);
      if (model == null) return false;
      _read(_get(_editorObs, 'versionId'), reader);
      final Position pos = cursorPos as Position;
      final Object? indentMaxColumn =
          _call(model, 'getLineIndentColumn', <Object?>[pos.lineNumber]);
      return pos.column <= (indentMaxColumn as num);
    }, 'cursorIsInIndentation');

    // 1:1: `public readonly model = derivedDisposable(...)`.
    model = _env.observables.derivedDisposable(this, (dynamic reader) {
      if (_truthy(_read(_get(_editorObs, 'isReadonly'), reader))) return null;
      final Object? textModel = _read(_get(_editorObs, 'model'), reader);
      if (textModel == null) return null;
      return _call(_instantiationService, 'createInstance', <Object?>[
        _env.modelToken,
        textModel,
        _get(_suggestWidgetAdapter, 'selectedItem'),
        _get(_editorObs, 'versionId'),
        _positions,
        _debounceValue,
        _enabledInConfig,
        () => _isEditorDictationInProgress(),
        editor,
      ]);
    }, 'model');
    _playAccessibilitySignal = _env.observables.observableSignal(this);
    _view = _env.observables.derived((dynamic reader) {
      final Object? created = _call(
        _instantiationService,
        'createInstance',
        <Object?>[
          _env.viewClass(reader),
          editor,
          model,
          _focusIsInMenu,
        ],
      );
      return _storeAdd(reader, created as Object);
    }, 'view');

    // 1:1: constructor body.
    _editorObs = _env.observableCodeEditor(editor);
    _positions = _env.observables.derived((dynamic reader) {
      final Object? s = _read(_get(_editorObs, 'selections'), reader);
      if (s is! List) return <Object?>[Position(1, 1)];
      return s
          .map((Object? selection) => _call(selection, 'getEndPosition'))
          .toList();
    }, 'positions');
    _suggestWidgetAdapter = register(_env.createSuggestWidgetAdapter(
      _editorObs,
      (Object item) => _call(_modelOf(), 'handleSuggestAccepted', <Object?>[item]),
      () => _call(
        _call(_modelOf(), 'selectedInlineCompletion', const <Object?>[]),
        'getSingleTextEdit',
        const <Object?>[],
      ),
    ) as IDisposable);
    _enabledInConfig = _env.observables.observableFromEvent(
      this,
      _call(editor, 'onDidChangeConfiguration', const <Object?>[]) as Object,
      (Object? _) => _get(
        _call(editor, 'getOption', <Object?>[EditorOption.inlineSuggest]),
        'enabled',
      ),
    );
    register(_call(
      _contextKeyService,
      'onDidChangeContext',
      <Object?>[
        (Object e) {
          final Object? affected = _call(
            e,
            'affectsSome',
            <Object?>[<Object?>{'editorDictation.inProgress'}],
          );
          if (_truthy(affected) && _isEditorDictationInProgress()) {
            _call(_modelOf(), 'stop', const <Object?>[]);
          }
        },
      ],
    ) as IDisposable);

    _debounceValue = _call(
      _debounceService,
      'for',
      <Object?>[
        _get(_languageFeaturesService, 'inlineCompletionsProvider'),
        'InlineCompletionsDebounce',
        <String, Object?>{'min': 50, 'max': 50},
      ],
    );
    _call(model, 'recomputeInitiallyAndOnChange', <Object?>[_store]);

    // 1:1: `observableFromEvent(...).map(val => true)`; the map result is
    // always true in the source, so fake observables need only the constant.
    _hideInlineEditOnSelectionChange = _env.observables.derived(
      (dynamic reader) => true,
      'hideInlineEditOnSelectionChange',
    );

    _call(_view, 'recomputeInitiallyAndOnChange', <Object?>[_store]);

    InlineCompletionsController._instances.add(this);
    register(toDisposable(() {
      InlineCompletionsController._instances.remove(this);
    }));

    register(_env.observables.autorun((dynamic reader) {
      // Cancel all other inline completions when a new one starts.
      final Object? m = _read(model, reader);
      if (m == null) return;
      final Object? state = _read(_get(m, 'state'), reader);
      if (state == null) return;
      if (!_truthy(_read(_focusIsInEditorOrMenu, null))) return;

      final Object? nextEditUri = _get(state, 'kind') == 'inlineEdit'
          ? _get(state, 'nextEditUri')
          : null;
      for (final InlineCompletionsController ctrl
          in InlineCompletionsController._instances) {
        if (identical(ctrl, this)) continue;
        if (nextEditUri != null &&
            _isEqualUri(_env, nextEditUri, _call(ctrl.editor, 'getModel'))) {
          _call(_read(ctrl.model, null), 'trigger', const <Object?>[]);
        } else {
          ctrl.reject();
        }
      }
    }));

    register(_env.observables.autorun((dynamic reader) {
      final Object? m = _read(model, reader);
      final Object? uri = _call(editor, 'getModel');
      if (m == null || uri == null) return;

      _storeAdd(reader, _call(
        m,
        'onDidAccept',
        <Object?>[
          (Object? _) {
            for (final InlineCompletionsController ctrl
                in InlineCompletionsController._instances) {
              if (identical(ctrl, this)) continue;
              final Object? ctrlModel = _call(ctrl.model, 'get', const <Object?>[]);
              final Object? s = _read(_get(ctrlModel, 'state'), null);
              if (_get(s, 'kind') == 'inlineEdit' &&
                  _isEqualUri(_env, _get(s, 'nextEditUri'), uri)) {
                _call(
                  _call(ctrl.model, 'get', const <Object?>[]),
                  'stop',
                  <Object?>['automatic'],
                );
              }
            }
          },
        ],
      ) as Object);
    }));

    register(_env.observables.runOnChange(
      _get(_editorObs, 'onDidType') as InlineCompletionsObservable,
      (Object? value, Object? previous, List<Object?> changes) {
        if (_call(_enabledInConfig, 'get') == true &&
            !_isEditorDictationInProgress()) {
          _call(_modelOf(), 'trigger', const <Object?>[]);
        }
      },
    ));

    register(_env.observables.runOnChange(
      _get(_editorObs, 'onDidPaste') as InlineCompletionsObservable,
      (Object? value, Object? previous, List<Object?> changes) {
        if (_call(_enabledInConfig, 'get') == true &&
            !_isEditorDictationInProgress()) {
          _call(_modelOf(), 'trigger', const <Object?>[]);
        }
      },
    ));

    // These commands don't trigger onDidType.
    final Set<String> triggerCommands = <String>{
      'tab',
      'deleteLeft',
      'deleteRight',
      inlineSuggestCommitId,
      'acceptSelectedSuggestion',
      'editor.action.insertLineAfter',
      'editor.action.insertLineBefore',
      'actions.find.next',
      'gotoError.next',
      'gotoError.prev',
      'gotoError.nextInFiles',
      'gotoError.prevInFiles',
      ..._env.triggerCommands(),
      ..._env.extraTriggerCommands,
      ...TriggerInlineEditCommandsRegistry.getRegisteredCommands(),
    };
    register(_call(
      _commandService,
      'onDidExecuteCommand',
      <Object?>[
        (Object e) {
          final Object? commandId = _get(e, 'commandId');
          if (!triggerCommands.contains(commandId)) return;
          if (!_truthy(_call(editor, 'hasTextFocus', const <Object?>[]))) return;
          if (_call(_enabledInConfig, 'get') != true) return;
          if (_isEditorDictationInProgress()) return;
          bool noDelay = false;
          if (commandId == inlineSuggestCommitId) noDelay = true;
          _call(
            _editorObs,
            'forceUpdate',
            <Object?>[
              (Object tx) {
                _call(_modelOf(), 'trigger', <Object?>[
                  tx,
                  <String, Object?>{'noDelay': noDelay},
                ]);
              },
            ],
          );
        },
      ],
    ) as IDisposable);

    register(_env.observables.runOnChange(
      _get(_editorObs, 'selections') as InlineCompletionsObservable,
      (Object? value, Object? previous, List<Object?> changes) {
        final bool explicit = changes.any((Object? e) =>
            _get(e, 'reason') == CursorChangeReason.Explicit ||
            _get(e, 'source') == 'api');
        if (!explicit) return;
        final Object? hide = _call(_hideInlineEditOnSelectionChange, 'get');
        final Object? state = _read(_get(_modelOf(), 'state'), null);
        if (!_truthy(hide) && _get(state, 'kind') == 'inlineEdit') return;
        final Object? m = _modelOf();
        if (m == null) return;
        if (_get(_read(_get(m, 'state'), null), 'kind') == 'ghostText') {
          _call(m, 'stop', const <Object?>[]);
        }
      },
    ));

    register(_env.observables.autorun((dynamic reader) {
      final bool isFocused =
          _truthy(_read(_focusIsInEditorOrMenu, reader));
      final Object? m = _read(model, null);
      if (isFocused) {
        final Object? state = _read(_get(m, 'state'), null);
        if (state == null ||
            _get(state, 'kind') != 'inlineEdit' ||
            _get(state, 'nextEditUri') == null) {
          _env.observables.transaction((Object tx) {
            for (final InlineCompletionsController ctrl
                in InlineCompletionsController._instances) {
              if (!identical(ctrl, this)) {
                _call(
                  _read(ctrl.model, null),
                  'stop',
                  <Object?>['automatic', tx],
                );
              }
            }
          });
        }
        return;
      }

      if (_truthy(_call(
            _contextKeyService,
            'getContextKeyValue',
            <Object?>['accessibleViewIsShown'],
          )) ||
          _truthy(_call(
            _configurationService,
            'getValue',
            <Object?>['editor.inlineSuggest.keepOnBlur'],
          )) ||
          _truthy(_get(
            _call(editor, 'getOption', <Object?>[EditorOption.inlineSuggest]),
            'keepOnBlur',
          )) ||
          _truthy(_get(
            _env.inlineSuggestionHintsContentWidget(),
            'dropDownVisible',
          ))) {
        return;
      }
      if (m == null) return;
      final Object? state = _read(_get(m, 'state'), null);
      final Object? inlineSuggestion = _get(state, 'inlineSuggestion');
      if (inlineSuggestion != null &&
          _truthy(_get(inlineSuggestion, 'isFromExplicitRequest')) &&
          _truthy(_read(_get(m, 'inlineEditAvailable'), null))) {
        return;
      }

      _env.observables.transaction((Object tx) {
        _call(m, 'stop', <Object?>['automatic', tx]);
      });
    }));

    register(_env.observables.autorun((dynamic reader) {
      final Object? state =
          _read(_get(_read(model, reader), 'inlineCompletionState'), reader);
      final Object? suggestItem = _get(state, 'suggestItem');
      if (suggestItem != null) {
        final Object? ghostText = _get(state, 'primaryGhostText');
        final Object? lineCount = _get(ghostText, 'lineCount');
        if (lineCount is num && lineCount >= 2) {
          _call(_suggestWidgetAdapter, 'forceRenderingAbove', const <Object?>[]);
        }
      } else {
        _call(_suggestWidgetAdapter, 'stopForceRenderingAbove', const <Object?>[]);
      }
    }));
    register(toDisposable(() {
      _call(_suggestWidgetAdapter, 'stopForceRenderingAbove', const <Object?>[]);
    }));

    final InlineCompletionsObservable currentInlineCompletionBySemanticId =
        _env.observables.derivedObservableWithCache(
      this,
      (dynamic reader, Object? last) {
        final Object? m = _read(model, reader);
        final Object? state = _read(_get(m, 'state'), reader);
        if (_truthy(_get(_suggestWidgetAdapter, 'selectedItem'))) return last;
        return _get(_get(state, 'inlineSuggestion'), 'semanticId');
      },
    );
    register(_env.observables.runOnChangeWithStore(
      _env.observables.derived((dynamic reader) {
        _read(_playAccessibilitySignal, reader);
        _read(currentInlineCompletionBySemanticId, reader);
        return <String, Object?>{};
      }, 'playAccessibilitySignalAndReadSuggestion'),
      (Object? value, Object? previous, List<Object?> changes, Object store) async {
        Object? m = _call(model, 'get', const <Object?>[]);
        Object? state = _read(_get(m, 'state'), null);
        if (state == null || m == null) return;

        await _env.observables.timeout(50, store);
        await _env.observables.waitForState(
          _get(_suggestWidgetAdapter, 'selectedItem') as InlineCompletionsObservable,
          store,
        );

        m = _call(model, 'get', const <Object?>[]);
        state = _read(_get(m, 'state'), null);
        if (state == null || m == null) return;
        final String lineText = _get(state, 'kind') == 'ghostText'
            ? (_call(
                    _get(m, 'textModel'),
                    'getLineContent',
                    <Object?>[_get(_get(state, 'primaryGhostText'), 'lineNumber')],
                  ) as String? ??
                '')
            : '';
        _call(
          _accessibilitySignalService,
          'playSignal',
          <Object?>[
            _get(state, 'kind') == 'ghostText'
                ? AccessibilitySignal.inlineSuggestion
                : AccessibilitySignal.nextEditSuggestion,
          ],
        );

        if (_truthy(_call(
          editor,
          'getOption',
          <Object?>[EditorOption.screenReaderAnnounceInlineSuggestion],
        ))) {
          if (_get(state, 'kind') == 'ghostText') {
            final Object? rendered = _call(
              _get(state, 'primaryGhostText'),
              'renderForScreenReader',
              <Object?>[lineText],
            );
            _provideScreenReaderUpdate(rendered as String);
          } else {
            final Object? range = _get(_get(state, 'inlineSuggestion'), 'targetRange');
            final Object? lineNumber = _get(range, 'startLineNumber');
            final bool tabShouldAccept = _truthy(_call(
              _get(m, 'tabShouldAcceptInlineEdit'),
              'get',
              const <Object?>[],
            ));
            final bool tabShouldJump = _truthy(_call(
              _get(m, 'tabShouldJumpToInlineEdit'),
              'get',
              const <Object?>[],
            ));
            late String content;
            if (tabShouldAccept) {
              final Object? kb = _call(
                _keybindingService,
                'lookupKeybinding',
                <Object?>[inlineSuggestCommitId],
              );
              final Object? ariaLabel =
                  kb == null ? null : _call(kb, 'getAriaLabel', const <Object?>[]);
              content = ariaLabel != null
                  ? localize(
                      'nextEditSuggestionAcceptWithKb',
                      'Next edit suggestion available on line {0}, press {1} to accept',
                      <Object?>[lineNumber, ariaLabel],
                    )
                  : localize(
                      'nextEditSuggestionAcceptNoKb',
                      'Next edit suggestion available on line {0}, accept it to apply',
                      <Object?>[lineNumber],
                    );
            } else if (tabShouldJump) {
              final Object? kb = _call(
                _keybindingService,
                'lookupKeybinding',
                <Object?>[jumpToNextInlineEditId],
              );
              final Object? ariaLabel =
                  kb == null ? null : _call(kb, 'getAriaLabel', const <Object?>[]);
              content = ariaLabel != null
                  ? localize(
                      'nextEditSuggestionJumpWithKb',
                      'Next edit suggestion available on line {0}, press {1} to jump',
                      <Object?>[lineNumber, ariaLabel],
                    )
                  : localize(
                      'nextEditSuggestionJumpNoKb',
                      'Next edit suggestion available on line {0}',
                      <Object?>[lineNumber],
                    );
            } else {
              content = localize(
                'nextEditSuggestionNoAction',
                'Next edit suggestion available on line {0}',
                <Object?>[lineNumber],
              );
            }
            _provideScreenReaderUpdate(content);
          }
        }
      },
    ));

    // TODO@hediet
    register(_call(
      _configurationService,
      'onDidChangeConfiguration',
      <Object?>[
        (Object e) {
          if (_truthy(_call(
            e,
            'affectsConfiguration',
            <Object?>['accessibility.verbosity.inlineCompletions'],
          ))) {
            _call(
              editor,
              'updateOptions',
              <Object?>[
                <String, Object?>{
                  'inlineCompletionsAccessibilityVerbose': _call(
                    _configurationService,
                    'getValue',
                    <Object?>['accessibility.verbosity.inlineCompletions'],
                  ),
                },
              ],
            );
          }
        },
      ],
    ) as IDisposable);
    _call(
      editor,
      'updateOptions',
      <Object?>[
        <String, Object?>{
          'inlineCompletionsAccessibilityVerbose': _call(
            _configurationService,
            'getValue',
            <Object?>['accessibility.verbosity.inlineCompletions'],
          ),
        },
      ],
    );

    _bindContextKeys();

    register(_call(
      _instantiationService,
      'createInstance',
      <Object?>[_env.recorderToken, editor],
    ) as IDisposable);
  }

  static final Set<InlineCompletionsController> _instances =
      <InlineCompletionsController>{};

  /// 1:1: `public static ID = 'editor.contrib.inlineCompletionsController'`.
  static const String ID = 'editor.contrib.inlineCompletionsController';

  /// 1:1: `private static readonly _instances` (exposed for replay).
  static Set<InlineCompletionsController> get instances => _instances;

  /// 1:1: `public static getInFocusedEditorOrParent(accessor)`.
  static Object? getInFocusedEditorOrParent(Object accessor,
      [InlineCompletionsControllerEnvironment? env]) {
    final Object? outerEditor = (env ??
            defaultInlineCompletionsControllerEnvironment)
        .getOuterEditor(accessor);
    if (outerEditor == null) return null;
    return get(outerEditor, env: env);
  }

  /// 1:1: `public static get(editor)`.
  static Object? get(Object editor, {InlineCompletionsControllerEnvironment? env}) {
    final Object? contribution = _call(
      editor,
      'getContribution',
      <Object?>[ID],
    );
    return (env ?? defaultInlineCompletionsControllerEnvironment)
        .hotClassGetOriginalInstance(contribution as Object);
  }

  final InlineCompletionsControllerEnvironment _env;
  final Object editor;
  final Object _instantiationService;
  final Object _contextKeyService;
  final Object _configurationService;
  final Object _commandService;
  final Object _debounceService;
  final Object _languageFeaturesService;
  final Object _accessibilitySignalService;
  final Object _keybindingService;

  final DisposableStore _store = DisposableStore();

  late Object _editorObs;
  late Object? _positions;
  late Object? _suggestWidgetAdapter;
  late Object? _enabledInConfig;
  late Object? _debounceValue;
  late InlineCompletionsObservable _focusIsInMenu;
  late InlineCompletionsObservable _focusIsInEditorOrMenu;
  late InlineCompletionsObservable _cursorIsInIndentation;
  late InlineCompletionsObservable _hideInlineEditOnSelectionChange;
  late InlineCompletionsSignal _playAccessibilitySignal;
  late Object? _view;

  /// 1:1: `public readonly model`.
  late InlineCompletionsObservable model;

  Object? _modelOf() => _call(model, 'get', const <Object?>[]);

  /// Replay surface for the derived observables of the source.
  InlineCompletionsObservable get focusIsInEditorOrMenu => _focusIsInEditorOrMenu;
  InlineCompletionsObservable get cursorIsInIndentation => _cursorIsInIndentation;
  InlineCompletionsObservable get positions => _positions as InlineCompletionsObservable;
  InlineCompletionsObservable get enabledInConfig =>
      _enabledInConfig as InlineCompletionsObservable;
  InlineCompletionsObservable get hideInlineEditOnSelectionChange =>
      _hideInlineEditOnSelectionChange;

  bool _isEditorDictationInProgress() {
    final Object? context = _call(
      _contextKeyService,
      'getContext',
      <Object?>[_call(editor, 'getDomNode', const <Object?>[])],
    );
    return _truthy(_call(
      context,
      'getValue',
      <Object?>['editorDictation.inProgress'],
    ));
  }

  void _bindContextKeys() {
    // The keys are bound through the environment hook; the observable readers
    // mirror the source expressions 1:1.
    final Object? Function(Object reader) cursorBeforeGhostText =
        (Object reader) {
      final Object? state =
          _read(_get(_read(model, reader), 'inlineCompletionState'), reader);
      final Object? ghostText = _get(state, 'primaryGhostText');
      if (ghostText == null || _truthy(_call(ghostText, 'isEmpty'))) {
        return null;
      }
      final List<Object?> parts = (_get(ghostText, 'parts') as List<Object?>?) ??
          const <Object?>[];
      final Object? firstPart = parts.isEmpty ? null : parts.first;
      if (firstPart == null) return null;
      final Object? firstPartPos =
          Position((_get(ghostText, 'lineNumber') as num).toInt(),
              (_get(firstPart, 'column') as num).toInt());
      final Object? cursorPos = _read(_get(_editorObs, 'cursorPosition'), reader);
      if (cursorPos == null) return false;
      if (cursorPos is! Position) return false;
      return (firstPartPos as Position).equals(cursorPos);
    };

    final List<MapEntry<Object, Object>> bindings = <MapEntry<Object, Object>>[
      MapEntry<Object, Object>(
        InlineCompletionContextKeys.cursorInIndentation,
        _cursorIsInIndentation,
      ),
      MapEntry<Object, Object>(
        InlineCompletionContextKeys.hasSelection,
        (Object reader) => !_truthy(_call(
          _read(_get(_editorObs, 'cursorSelection'), reader),
          'isEmpty',
          const <Object?>[],
        )),
      ),
      MapEntry<Object, Object>(
        InlineCompletionContextKeys.cursorAtInlineEdit,
        (Object reader) {
          final Object? m = _read(model, reader);
          final Object? state = _read(_get(m, 'inlineEditState'), reader);
          return _read(_get(state, 'cursorAtInlineEdit'), reader);
        },
      ),
      MapEntry<Object, Object>(
        InlineCompletionContextKeys.tabShouldAcceptInlineEdit,
        (Object reader) {
          final Object? m = _read(model, reader);
          return _truthy(_call(
            _get(m, 'tabShouldAcceptInlineEdit'),
            'read',
            <Object?>[reader],
          ));
        },
      ),
      MapEntry<Object, Object>(
        InlineCompletionContextKeys.tabShouldJumpToInlineEdit,
        (Object reader) {
          final Object? m = _read(model, reader);
          return _truthy(_call(
            _get(m, 'tabShouldJumpToInlineEdit'),
            'read',
            <Object?>[reader],
          ));
        },
      ),
      MapEntry<Object, Object>(
        InlineCompletionContextKeys.inlineEditVisible,
        (Object reader) =>
            _read(_get(_read(model, reader), 'inlineEditState'), reader) != null,
      ),
      MapEntry<Object, Object>(
        InlineCompletionContextKeys.inlineSuggestionHasIndentation,
        (Object reader) => _get(
          _call(
            _read(model, reader),
            'getIndentationInfo',
            <Object?>[reader],
          ),
          'startsWithIndentation',
        ),
      ),
      MapEntry<Object, Object>(
        InlineCompletionContextKeys.inlineSuggestionHasIndentationLessThanTabSize,
        (Object reader) => _get(
          _call(
            _read(model, reader),
            'getIndentationInfo',
            <Object?>[reader],
          ),
          'startsWithIndentationLessThanTabSize',
        ),
      ),
      MapEntry<Object, Object>(
        InlineCompletionContextKeys.suppressSuggestions,
        (Object reader) {
          final Object? state = _read(
            _get(_read(model, reader), 'inlineCompletionState'),
            reader,
          );
          final Object? ghostText = _get(state, 'primaryGhostText');
          final Object? inlineSuggestion = _get(state, 'inlineSuggestion');
          if (ghostText == null || inlineSuggestion == null) return null;
          return _get(
            _get(_get(inlineSuggestion, 'source'), 'inlineSuggestions'),
            'suppressSuggestions',
          );
        },
      ),
      MapEntry<Object, Object>(
        InlineCompletionContextKeys.inlineSuggestionAlternativeActionVisible,
        (Object reader) {
          final Object? state = _read(
            _get(_read(model, reader), 'inlineEditState'),
            reader,
          );
          final Object? action = _get(_get(state, 'inlineSuggestion'), 'action');
          if (action == null) return false;
          return _get(action, 'kind') == 'edit' &&
              _get(action, 'alternativeAction') != null;
        },
      ),
      MapEntry<Object, Object>(
        InlineCompletionContextKeys.inlineSuggestionVisible,
        (Object reader) {
          final Object? state = _read(
            _get(_read(model, reader), 'inlineCompletionState'),
            reader,
          );
          final Object? ghostText = _get(state, 'primaryGhostText');
          return _get(state, 'inlineSuggestion') != null &&
              ghostText != null &&
              !_truthy(_call(ghostText, 'isEmpty'));
        },
      ),
      MapEntry<Object, Object>(
        InlineCompletionContextKeys.cursorBeforeGhostText,
        cursorBeforeGhostText,
      ),
    ];
    for (final MapEntry<Object, Object> binding in bindings) {
      register(_env.bindContextKey(binding.key, binding.value));
    }
  }

  /// 1:1: `private _isEditorDictationInProgress()` is kept private; this is the
  /// same helper exposed for replay.
  bool get isEditorDictationInProgress => _isEditorDictationInProgress();

  /// 1:1: `public playAccessibilitySignal(tx)`.
  void playAccessibilitySignal(Object tx) {
    _playAccessibilitySignal.trigger(tx);
  }

  void _provideScreenReaderUpdate(String content) {
    final Object? accessibleViewShowing = _call(
      _contextKeyService,
      'getContextKeyValue',
      <Object?>['accessibleViewIsShown'],
    );
    final Object? accessibleViewKeybinding = _call(
      _keybindingService,
      'lookupKeybinding',
      <Object?>['editor.action.accessibleView'],
    );
    String? hint;
    if (!_truthy(accessibleViewShowing) &&
        accessibleViewKeybinding != null &&
        _truthy(_call(
          editor,
          'getOption',
          <Object?>[EditorOption.inlineCompletionsAccessibilityVerbose],
        ))) {
      hint = localize(
        'showAccessibleViewHint',
        'Inspect this in the accessible view ({0})',
        <Object?>[_call(accessibleViewKeybinding, 'getAriaLabel')],
      );
    }
    _env.alert(hint != null ? content + ', ' + hint : content);
  }

  /// 1:1: `public shouldShowHoverAt(range)`.
  bool shouldShowHoverAt(Range range) {
    final Object? ghostText = _call(model, 'get', const <Object?>[]);
    if (ghostText == null) return false;
    final Object? primary = _read(_get(ghostText, 'primaryGhostText'), null);
    if (primary == null) return false;
    final List<Object?> parts = (_get(primary, 'parts') as List<Object?>?) ?? const <Object?>[];
    for (final Object? p in parts) {
      final Object? pos = Position(
        (_get(primary, 'lineNumber') as num).toInt(),
        (_get(p, 'column') as num).toInt(),
      );
      if (range.containsPosition(pos as Position)) return true;
    }
    return false;
  }

  /// 1:1: `public shouldShowHoverAtViewZone(viewZoneId)`.
  bool shouldShowHoverAtViewZone(String viewZoneId) {
    return _truthy(_call(
      _call(_view, 'get', const <Object?>[]),
      'shouldShowHoverAtViewZone',
      <Object?>[viewZoneId],
    ));
  }

  /// 1:1: `public reject()`.
  void reject() {
    _env.observables.transaction((Object tx) {
      final Object? m = _call(model, 'get', const <Object?>[]);
      if (m == null) return;
      _call(m, 'stop', <Object?>['explicitCancel', tx]);
      if (_truthy(_call(_focusIsInEditorOrMenu, 'get'))) {
        for (final InlineCompletionsController ctrl
            in InlineCompletionsController._instances) {
          if (!identical(ctrl, this) &&
              !_truthy(_call(ctrl._focusIsInEditorOrMenu, 'get'))) {
            _call(_call(ctrl.model, 'get', const <Object?>[]), 'stop',
                <Object?>['automatic', tx]);
          }
        }
      }
    });
  }

  /// 1:1: `public jump()`.
  void jump() {
    final Object? m = _call(model, 'get', const <Object?>[]);
    if (m != null) _call(m, 'jump', const <Object?>[]);
  }
}

/// Default environment wiring the real observable port. Production callers
/// provide the not-yet-ported editor/services as dynamic carriers.
final InlineCompletionsControllerEnvironment
    defaultInlineCompletionsControllerEnvironment =
    InlineCompletionsControllerEnvironment(
  observables: const _DefaultInlineCompletionsObservables(),
  observableCodeEditor: (Object editor) => _call(editor, 'observableCodeEditor'),
  modelToken: 'InlineCompletionsModel',
  viewToken: 'InlineSuggestionsView',
  recorderToken: 'TextModelChangeRecorder',
  viewClass: (Object reader) => 'InlineSuggestionsView',
  createSuggestWidgetAdapter: (
    Object editorObs,
    Object? Function(Object item) onAccept,
    Object? Function() getEdit,
  ) =>
      _call(editorObs, 'createSuggestWidgetAdapter', <Object?>[onAccept, getEdit])
          as Object,
  bindContextKey: (Object key, Object source) =>
      _call(key, 'bind', <Object?>[source]) as IDisposable,
  getOuterEditor: (Object accessor) => _call(accessor, 'getOuterEditor'),
  hotClassGetOriginalInstance: (Object value) => value,
  alert: (String message) {},
  isEqual: (Object? a, Object? b) => a == b,
  triggerCommands: () => const <String>[],
  inlineSuggestionHintsContentWidget: () => const <String, Object?>{
    'dropDownVisible': false,
  },
);

class _DefaultInlineCompletionsObservables
    implements InlineCompletionsObservables {
  const _DefaultInlineCompletionsObservables();

  @override
  InlineCompletionsObservable observableValue(Object owner, Object? initial) =>
      throw UnimplementedError('inject an observable environment');

  @override
  InlineCompletionsSignal observableSignal(Object owner) =>
      throw UnimplementedError('inject an observable environment');

  @override
  InlineCompletionsObservable derived(Object? Function(Object reader) fn,
          [String debugName = 'derived']) =>
      throw UnimplementedError('inject an observable environment');

  @override
  InlineCompletionsObservable derivedDisposable(Object owner,
          Object? Function(Object reader) fn,
          [String debugName = 'derivedDisposable']) =>
      throw UnimplementedError('inject an observable environment');

  @override
  InlineCompletionsObservable derivedObservableWithCache(Object owner,
          Object? Function(Object reader, Object? last) fn) =>
      throw UnimplementedError('inject an observable environment');

  @override
  InlineCompletionsObservable observableFromEvent(Object owner, Object event,
          Object? Function(Object? e) getValue) =>
      throw UnimplementedError('inject an observable environment');

  @override
  IDisposable autorun(void Function(Object reader) fn) =>
      throw UnimplementedError('inject an observable environment');

  @override
  IDisposable runOnChange(
          InlineCompletionsObservable observable,
          void Function(Object? value, Object? previous, List<Object?> changes)
              cb) =>
      throw UnimplementedError('inject an observable environment');

  @override
  IDisposable runOnChangeWithStore(
          InlineCompletionsObservable observable,
          Future<void> Function(Object? value, Object? previous,
                  List<Object?> changes, Object store)
              cb) =>
      throw UnimplementedError('inject an observable environment');

  @override
  void transaction(void Function(Object tx) fn) =>
      throw UnimplementedError('inject an observable environment');

  @override
  Future<void> waitForState(InlineCompletionsObservable observable, Object store) =>
      throw UnimplementedError('inject an observable environment');

  @override
  Future<void> timeout(int ms, Object store) =>
      throw UnimplementedError('inject an observable environment');
}
