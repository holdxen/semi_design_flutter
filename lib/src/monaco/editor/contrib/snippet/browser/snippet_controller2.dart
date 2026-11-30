// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/snippet/browser/snippetController2.ts
// @bfbf12b (401 lines). Translated 1:1. Do not refactor.
//
// Adaptations (minimal, no algorithm/control-flow change):
//   - `ICodeEditor` is an erased carrier: the editor surface is read through a
//     `dynamic _editor` exactly like messageController.dart / linkedEditing.dart.
//   - `ILogService` / `ILanguageFeaturesService` / `ILanguageConfigurationService`
//     are `Object?` carriers (the test instantiation service leaves the last two
//     undefined, matching the upstream run).
//   - TS `Partial<ISnippetInsertOptions>` -> [ISnippetInsertOptionsPartial]; the
//     controller merges it over [_defaultOptions] as `{..._defaultOptions, ...opts}`.
//   - The plain `ISnippetInsertOptions` struct is converted to the ported
//     `ISnippetSessionInsertOptions` when handoff to SnippetSession happens
//     (the two ports keep separate struct classes).
//   - `CompletionItem` / `CompletionItemProvider` from `editor/common/languages.ts`
//     are not ported yet; the choice completion provider is a local carrier and
//     its items are maps (repo convention: TS object literals become maps).
//     `showSimpleSuggestions` (suggest.ts) is a host-injectable no-op hook.
//   - TS `'a'.repeat(i + 1)` -> `List<String>.filled(...).join()` (Dart strings
//     do not support `*`).
//   - TS `queueMicrotask` -> `Future<void>.microtask`.
//   - `Event.runAndSubscribe` is not used here. `editor.onDidChangeModelContent`
//     / `onDidChangeModel` / `onDidChangeCursorSelection` are dynamic event
//     subscriptions added to [_snippetListener] (IDisposable), like the source.
//   - `EditorCommand.bindToContribution(...)` has no Dart counterpart (same
//     convention as linkedEditing.dart): [_SnippetControllerCommand] carries the
//     controller getter + handler directly.
//   - Module-load registrations become [registerSnippetController2]; the command
//     / keybinding registrations mirror the source order.
//   - The source `SnippetController2._session._logInfo()` error path uses the
//     public forwarder `SnippetSession.logInfo()` (Dart privacy is library-scoped).
// ---------------------------------------------------------------------------

import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable;
import '../../../../base/common/observable.dart'
    show IObservable, observableValue;
import '../../../../base/common/types.dart' show assertType;
import '../../../../nls.dart' show localize;
import '../../../../platform/contextkey/common/contextkey.dart'
    show
        ContextKeyExpr,
        ContextKeyExpression,
        IContextKey,
        RawContextKey;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show IKeybindingRule, KeybindingWeight, KeybindingsRegistry;
import '../../../browser/editor_extensions.dart'
    show
        EditorCommand,
        EditorContributionInstantiation,
        ICommandKeybindingsOptions,
        ICommandOptions,
        ServicesAccessor,
        registerEditorCommand,
        registerEditorContribution;
import '../../../common/core/position.dart' show IPosition, Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/core/selection.dart' show Selection;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../common/languages.dart' show CompletionItemKind;
import '../../../common/language_selector.dart' show LanguageFilter;
import '../../../common/text_model_edit_source.dart' show TextModelEditSource;
import './snippet_parser.dart' show Choice, Text;
import './snippet_session.dart'
    show ISnippetEdit, ISnippetSessionInsertOptions, SnippetSession;
import './snippet_variables.dart' as sv;

// ---------------------------------------------------------------------------
// 1:1: `export interface ISnippetInsertOptions`.
// ---------------------------------------------------------------------------

/// 1:1: `export interface ISnippetInsertOptions`.
class ISnippetInsertOptions {
  ISnippetInsertOptions({
    required this.overwriteBefore,
    required this.overwriteAfter,
    required this.adjustWhitespace,
    required this.undoStopBefore,
    required this.undoStopAfter,
    required this.clipboardText,
    required this.overtypingCapturer,
    this.reason,
  });

  final int overwriteBefore;
  final int overwriteAfter;
  final bool adjustWhitespace;
  final bool undoStopBefore;
  final bool undoStopAfter;
  final String? clipboardText;
  final sv.OvertypingCapturer? overtypingCapturer;
  final TextModelEditSource? reason;
}

/// 1:1: `Partial<ISnippetInsertOptions>` (test callers only override a few
/// fields).
class ISnippetInsertOptionsPartial {
  ISnippetInsertOptionsPartial({
    this.overwriteBefore,
    this.overwriteAfter,
    this.adjustWhitespace,
    this.undoStopBefore,
    this.undoStopAfter,
    this.clipboardText,
    this.overtypingCapturer,
    this.reason,
  });

  final int? overwriteBefore;
  final int? overwriteAfter;
  final bool? adjustWhitespace;
  final bool? undoStopBefore;
  final bool? undoStopAfter;
  final String? clipboardText;
  final sv.OvertypingCapturer? overtypingCapturer;
  final TextModelEditSource? reason;
}

final ISnippetInsertOptions _defaultOptions = ISnippetInsertOptions(
  overwriteBefore: 0,
  overwriteAfter: 0,
  undoStopBefore: true,
  undoStopAfter: true,
  adjustWhitespace: true,
  clipboardText: null,
  overtypingCapturer: null,
);

ISnippetInsertOptions _mergeOptions(ISnippetInsertOptionsPartial? opts) {
  if (opts == null) {
    return _defaultOptions;
  }
  return ISnippetInsertOptions(
    overwriteBefore: opts.overwriteBefore ?? _defaultOptions.overwriteBefore,
    overwriteAfter: opts.overwriteAfter ?? _defaultOptions.overwriteAfter,
    adjustWhitespace:
        opts.adjustWhitespace ?? _defaultOptions.adjustWhitespace,
    undoStopBefore: opts.undoStopBefore ?? _defaultOptions.undoStopBefore,
    undoStopAfter: opts.undoStopAfter ?? _defaultOptions.undoStopAfter,
    clipboardText: opts.clipboardText ?? _defaultOptions.clipboardText,
    overtypingCapturer:
        opts.overtypingCapturer ?? _defaultOptions.overtypingCapturer,
    reason: opts.reason ?? _defaultOptions.reason,
  );
}

ISnippetSessionInsertOptions _toSessionOptions(ISnippetInsertOptions o) =>
    ISnippetSessionInsertOptions(
      overwriteBefore: o.overwriteBefore,
      overwriteAfter: o.overwriteAfter,
      adjustWhitespace: o.adjustWhitespace,
      clipboardText: o.clipboardText,
      overtypingCapturer: o.overtypingCapturer,
    );

// ---------------------------------------------------------------------------
// SnippetController2
// ---------------------------------------------------------------------------

/// 1:1: `export class SnippetController2 implements IEditorContribution`.
class SnippetController2 {
  static const String ID = 'snippetController2';

  static SnippetController2? get(Object editor) =>
      (editor as dynamic).getContribution(ID) as SnippetController2?;

  static final RawContextKey<bool> InSnippetMode = RawContextKey<bool>(
      'inSnippetMode',
      false,
      localize('inSnippetMode',
          'Whether the editor in current in snippet mode'));
  static final RawContextKey<bool> HasNextTabstop = RawContextKey<bool>(
      'hasNextTabstop',
      false,
      localize('hasNextTabstop',
          'Whether there is a next tab stop when in snippet mode'));
  static final RawContextKey<bool> HasPrevTabstop = RawContextKey<bool>(
      'hasPrevTabstop',
      false,
      localize('hasPrevTabstop',
          'Whether there is a previous tab stop when in snippet mode'));
  static final RawContextKey<bool> InSnippetChoice = RawContextKey<bool>(
      'inSnippetChoice',
      false,
      localize('inSnippetChoice',
          'Whether the current snippet tab stop is a choice'));

  SnippetController2(
    Object editor,
    Object? logService,
    Object? languageFeaturesService,
    Object contextKeyService,
    Object? languageConfigurationService,
  )  : _editor = editor,
        _logService = logService,
        _languageFeaturesService = languageFeaturesService,
        _languageConfigurationService = languageConfigurationService {
    _inSnippetObservable = observableValue<bool, Object?>(this, false);
    _inSnippet =
        SnippetController2.InSnippetMode.bindTo(contextKeyService as dynamic);
    _hasNextTabstop =
        SnippetController2.HasNextTabstop.bindTo(contextKeyService as dynamic);
    _hasPrevTabstop =
        SnippetController2.HasPrevTabstop.bindTo(contextKeyService as dynamic);
    _inSnippetChoice =
        SnippetController2.InSnippetChoice.bindTo(contextKeyService as dynamic);
  }

  final Object _editor;
  final Object? _logService;
  final Object? _languageFeaturesService;
  final Object? _languageConfigurationService;

  late final IContextKey<bool> _inSnippet;
  late final IObservable<bool> _inSnippetObservable;
  late final IContextKey<bool> _hasNextTabstop;
  late final IContextKey<bool> _hasPrevTabstop;
  late final IContextKey<bool> _inSnippetChoice;

  SnippetSession? _session;
  final DisposableStore _snippetListener = DisposableStore();
  int _modelVersionId = -1;
  Choice? _currentChoice;

  ({Object provider, void Function() enable, void Function() disable})?
      _choiceCompletions;

  void dispose() {
    _inSnippet.reset();
    (_inSnippetObservable as dynamic).set(false, null, null);
    _hasPrevTabstop.reset();
    _hasNextTabstop.reset();
    _inSnippetChoice.reset();
    _session?.dispose();
    _snippetListener.dispose();
  }

  void apply(List<ISnippetEdit> edits,
      [ISnippetInsertOptionsPartial? opts]) {
    try {
      _doInsert(edits, _mergeOptions(opts));
    } catch (e) {
      cancel();
      (_logService as dynamic).error(e);
      (_logService as dynamic).error('snippet_error');
      (_logService as dynamic).error('insert_edits=', <Object?>[edits]);
      (_logService as dynamic).error('existing_template=',
          <Object?>[_session != null ? _session!.logInfo() : '<no_session>']);
    }
  }

  void insert(String template, [ISnippetInsertOptionsPartial? opts]) {
    // this is here to find out more about the yet-not-understood
    // error that sometimes happens when we fail to inserted a nested
    // snippet
    try {
      _doInsert(template, _mergeOptions(opts));
    } catch (e) {
      cancel();
      (_logService as dynamic).error(e);
      (_logService as dynamic).error('snippet_error');
      (_logService as dynamic).error('insert_template=', <Object?>[template]);
      (_logService as dynamic).error('existing_template=',
          <Object?>[_session != null ? _session!.logInfo() : '<no_session>']);
    }
  }

  void _doInsert(Object template, ISnippetInsertOptions opts) {
    if (!((_editor as dynamic).hasModel() as bool)) {
      return;
    }

    // don't listen while inserting the snippet
    // as that is the inflight state causing cancelation
    _snippetListener.clear();

    if (opts.undoStopBefore) {
      ((_editor as dynamic).getModel() as dynamic).pushStackElement();
    }

    // don't merge
    if (_session != null && template is! String) {
      cancel();
    }

    if (_session == null) {
      _modelVersionId = ((_editor as dynamic).getModel() as dynamic)
          .getAlternativeVersionId() as int;
      _session = SnippetSession(
        _editor,
        template,
        _toSessionOptions(opts),
        _languageConfigurationService as sv.ILanguageConfigurationService?,
      );
      _session!.insert(opts.reason);
    } else {
      assertType(template is String);
      _session!.merge(template as String, _toSessionOptions(opts));
    }

    if (opts.undoStopAfter) {
      ((_editor as dynamic).getModel() as dynamic).pushStackElement();
    }

    // regster completion item provider when there is any choice element
    if (_session!.hasChoice) {
      final Object provider = _SnippetChoiceCompletionItemProvider(this);

      final Object model = (_editor as dynamic).getModel() as Object;

      IDisposable? registration;
      bool isRegistered = false;
      void disable() {
        registration?.dispose();
        isRegistered = false;
      }

      void enable() {
        if (!isRegistered) {
          registration = (((_languageFeaturesService as dynamic)
                      .completionProvider) as dynamic)
              .register(
            LanguageFilter(
              language: (model as dynamic).getLanguageId() as String,
              pattern: ((model as dynamic).uri as dynamic).fsPath,
              scheme: ((model as dynamic).uri as dynamic).scheme,
              exclusive: true,
            ),
            provider,
          ) as IDisposable;
          _snippetListener.add(registration!);
          isRegistered = true;
        }
      }

      _choiceCompletions =
          (provider: provider, enable: enable, disable: disable);
    }

    _updateState();

    // 1:1: `e.isFlush` — Dart carries `IModelContentChangedEvent` as a
    // structural Map (see textModelEvents.dart).
    _snippetListener.add(((_editor as dynamic).onDidChangeModelContent(
        (Object e) => ((e as Map<String, dynamic>)['isFlush'] == true)
            ? cancel()
            : null)) as IDisposable);
    _snippetListener.add(
        ((_editor as dynamic).onDidChangeModel(() => cancel())) as IDisposable);
    _snippetListener.add(((_editor as dynamic)
            .onDidChangeCursorSelection(() => _updateState())) as IDisposable);
  }

  void _updateState() {
    if (_session == null || !((_editor as dynamic).hasModel() as bool)) {
      // canceled in the meanwhile
      return;
    }

    if (_modelVersionId ==
        ((_editor as dynamic).getModel() as dynamic).getAlternativeVersionId() as int) {
      // undo until the 'before' state happened
      // and makes use cancel snippet mode
      return cancel();
    }

    if (!_session!.hasPlaceholder) {
      // don't listen for selection changes and don't
      // update context keys when the snippet is plain text
      return cancel();
    }

    if (_session!.isAtLastPlaceholder ||
        !_session!.isSelectionWithinPlaceholders()) {
      ((_editor as dynamic).getModel() as dynamic).pushStackElement();
      return cancel();
    }

    _inSnippet.set(true);
    (_inSnippetObservable as dynamic).set(true, null, null);
    _hasPrevTabstop.set(!_session!.isAtFirstPlaceholder);
    _hasNextTabstop.set(!_session!.isAtLastPlaceholder);

    _handleChoice();
  }

  void _handleChoice() {
    if (_session == null || !((_editor as dynamic).hasModel() as bool)) {
      _currentChoice = null;
      _inSnippetChoice.reset();
      return;
    }

    final ({Choice choice, Range range})? activeChoice =
        _session!.activeChoice;
    if (activeChoice == null || _choiceCompletions == null) {
      _choiceCompletions?.disable();
      _currentChoice = null;
      _inSnippetChoice.reset();
      return;
    }

    _inSnippetChoice.set(true);

    if (_currentChoice != activeChoice.choice) {
      _currentChoice = activeChoice.choice;

      _choiceCompletions!.enable();

      // trigger suggest with the special choice completion provider
      Future<void>.microtask(() {
        showSimpleSuggestions(_editor, _choiceCompletions!.provider);
      });
    }
  }

  void finish() {
    while (_inSnippet.get_() == true) {
      next();
    }
  }

  void cancel([bool resetSelection = false]) {
    _inSnippet.reset();
    (_inSnippetObservable as dynamic).set(false, null, null);
    _hasPrevTabstop.reset();
    _hasNextTabstop.reset();
    _inSnippetChoice.reset();
    _snippetListener.clear();

    _currentChoice = null;

    _session?.dispose();
    _session = null;
    _modelVersionId = -1;
    if (resetSelection) {
      // reset selection to the primary cursor when being asked
      // for. this happens when explicitly cancelling snippet mode,
      // e.g. when pressing ESC
      (_editor as dynamic).setSelections(<Selection>[
        (_editor as dynamic).getSelection() as Selection,
      ]);
    }
  }

  void prev() {
    _session?.prev();
    _updateState();
  }

  void next() {
    _session?.next();
    _updateState();
  }

  bool isInSnippet() {
    return _inSnippet.get_() == true;
  }

  IObservable<bool> get isInSnippetObservable => _inSnippetObservable;

  Range? getSessionEnclosingRange() {
    if (_session != null) {
      return _session!.getEnclosingRange();
    }
    return null;
  }

  /// 1:1: TS `_session` is a runtime-visible private field (`private` is TS-only);
  /// Dart privacy is library-scoped, so this read-only accessor keeps the field
  /// observable for the record-replay harness (the controller itself never
  /// needs it).
  SnippetSession? get session => _session;
}

// ---------------------------------------------------------------------------
// Snippet choice completion items
// ---------------------------------------------------------------------------

/// 1:1: the anonymous `CompletionItemProvider` from `_doInsert`
/// (`_debugDisplayName: 'snippetChoiceCompletions'`).
class _SnippetChoiceCompletionItemProvider {
  _SnippetChoiceCompletionItemProvider(this._controller);

  final SnippetController2 _controller;

  // 1:1: `_debugDisplayName`
  // ignore: unused_field
  final String _debugDisplayName = 'snippetChoiceCompletions';

  Object? provideCompletionItems(Object model, Position position) {
    final SnippetSession? session = _controller._session;
    if (session == null ||
        !identical(model, (_controller._editor as dynamic).getModel()) ||
        !Position.equalsStatic(
            ((_controller._editor as dynamic).getPosition()) as IPosition,
            position)) {
      return null;
    }
    final ({Choice choice, Range range})? activeChoice = session.activeChoice;
    if (activeChoice == null || activeChoice.choice.options.isEmpty) {
      return null;
    }

    final String word =
        (model as dynamic).getValueInRange(activeChoice.range) as String;
    final bool isAnyOfOptions = activeChoice.choice.options
        .any((Text o) => o.value == word);
    final List<Object?> suggestions = <Object?>[];
    for (int i = 0; i < activeChoice.choice.options.length; i++) {
      final Text option = activeChoice.choice.options[i];
      suggestions.add(<String, Object?>{
        'kind': CompletionItemKind.Value,
        'label': option.value,
        'insertText': option.value,
        'sortText': List<String>.filled(i + 1, 'a').join(),
        'range': activeChoice.range,
        'filterText': isAnyOfOptions ? '${word}_${option.value}' : null,
        'command': <String, Object?>{
          'id': 'jumpToNextSnippetPlaceholder',
          'title': localize('next', 'Go to next placeholder...'),
        },
      });
    }
    return <String, Object?>{'suggestions': suggestions};
  }
}

/// 1:1: `showSimpleSuggestions(editor, provider)` from
/// `editor/contrib/suggest/browser/suggest.ts`. The suggest widget is not
/// ported; hosts may inject the real implementation.
void Function(Object editor, Object provider) showSimpleSuggestions =
    (Object editor, Object provider) {};

// ---------------------------------------------------------------------------
// Command + module registrations
// ---------------------------------------------------------------------------

/// 1:1: `EditorCommand.bindToContribution<SnippetController2>(SnippetController2.get)`.
class _SnippetControllerCommand extends EditorCommand {
  _SnippetControllerCommand(
    ICommandOptions opts,
    this._controllerGetter,
    this._handler,
  ) : super(opts);

  final SnippetController2? Function(Object editor) _controllerGetter;
  final void Function(SnippetController2 ctrl) _handler;

  @override
  Object? runEditorCommand(
      ServicesAccessor accessor, Object editor, Object? args) {
    final SnippetController2? ctrl = _controllerGetter(editor);
    if (ctrl != null) {
      _handler(ctrl);
    }
    return null;
  }
}

_SnippetControllerCommand _command(
        ICommandOptions opts, void Function(SnippetController2 ctrl) handler) =>
    _SnippetControllerCommand(
        opts, SnippetController2.get, handler);

bool _snippetController2Registered = false;

/// 1:1: module-load `registerEditorContribution` / `registerEditorCommand` /
/// `KeybindingsRegistry.registerKeybindingRule`.
void registerSnippetController2() {
  if (_snippetController2Registered) {
    return;
  }
  _snippetController2Registered = true;

  registerEditorContribution(SnippetController2.ID, SnippetController2,
      EditorContributionInstantiation.Lazy);

  registerEditorCommand(_command(
    ICommandOptions(
      id: 'jumpToNextSnippetPlaceholder',
      precondition: ContextKeyExpr.and(<ContextKeyExpression?>[
        SnippetController2.InSnippetMode,
        SnippetController2.HasNextTabstop,
      ]),
      kbOpts: ICommandKeybindingsOptions(
        weight: KeybindingWeight.EditorContrib + 30,
        kbExpr: EditorContextKeys.textInputFocus,
        primary: KeyCode.Tab,
      ),
    ),
    (SnippetController2 ctrl) => ctrl.next(),
  ));

  registerEditorCommand(_command(
    ICommandOptions(
      id: 'jumpToPrevSnippetPlaceholder',
      precondition: ContextKeyExpr.and(<ContextKeyExpression?>[
        SnippetController2.InSnippetMode,
        SnippetController2.HasPrevTabstop,
      ]),
      kbOpts: ICommandKeybindingsOptions(
        weight: KeybindingWeight.EditorContrib + 30,
        kbExpr: EditorContextKeys.textInputFocus,
        primary: KeyMod.Shift | KeyCode.Tab,
      ),
    ),
    (SnippetController2 ctrl) => ctrl.prev(),
  ));

  // When a snippet choice is active, the suggest widget is shown and would
  // normally claim Shift+Tab for `acceptAlternativeSelectedSuggestion`.
  // Register a higher-weight rule so Shift+Tab navigates to the previous
  // snippet placeholder instead. See #236489.
  KeybindingsRegistry.registerKeybindingRule(IKeybindingRule(
    id: 'jumpToPrevSnippetPlaceholder',
    weight: KeybindingWeight.EditorContrib + 91,
    when: ContextKeyExpr.and(<ContextKeyExpression?>[
      SnippetController2.InSnippetMode,
      SnippetController2.HasPrevTabstop,
      SnippetController2.InSnippetChoice,
      EditorContextKeys.textInputFocus,
    ]),
    primary: KeyMod.Shift | KeyCode.Tab,
  ));

  registerEditorCommand(_command(
    ICommandOptions(
      id: 'leaveSnippet',
      precondition: SnippetController2.InSnippetMode,
      kbOpts: ICommandKeybindingsOptions(
        weight: KeybindingWeight.EditorContrib + 30,
        kbExpr: EditorContextKeys.textInputFocus,
        primary: KeyCode.Escape,
        secondary: <int>[KeyMod.Shift | KeyCode.Escape],
      ),
    ),
    (SnippetController2 ctrl) => ctrl.cancel(true),
  ));

  registerEditorCommand(_command(
    ICommandOptions(
      id: 'acceptSnippet',
      precondition: SnippetController2.InSnippetMode,
      // kbOpts: {
      // 	weight: KeybindingWeight.EditorContrib + 30,
      // 	kbExpr: EditorContextKeys.textFocus,
      // 	primary: KeyCode.Enter,
      // }
    ),
    (SnippetController2 ctrl) => ctrl.finish(),
  ));
}
