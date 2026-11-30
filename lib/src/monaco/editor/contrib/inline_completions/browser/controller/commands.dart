// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/controller/commands.ts @bfbf12b (425 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - The controller / editor / platform services are `dynamic` carriers
//     reached through injectable hooks (InlineCompletionsController and a few
//     features are not ported yet in this tree).
//   - The TS module-level `KeybindingsRegistry.registerKeybindingRule` side
//     effect is exposed through the explicit lazy `ensureRegistered()` gate.

import 'dart:convert' show JsonEncoder;

import '../../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../../base/common/observable.dart'
    show asyncTransaction, transaction;
import '../../../../../base/common/strings.dart' show splitLines;
import '../../../../../base/common/validation.dart'
    show
        IValidator,
        ValidatorBase,
        vBoolean,
        vObj,
        vOptionalProp,
        vString,
        vUnchecked,
        vUndefined,
        vUnion,
        vWithJsonSchemaRef;
import '../../../../../nls.dart' show localize, localize2;
import '../../../../../platform/accessibility/common/accessibility.dart'
    show CONTEXT_ACCESSIBILITY_MODE_ENABLED;
import '../../../../../platform/actions/common/actions.dart'
    show Action2, MenuId;
import '../../../../../platform/clipboard/common/clipboard_service.dart'
    show IClipboardService;
import '../../../../../platform/commands/common/commands.dart'
    show ICommandMetadata, ICommandMetadataArg;
import '../../../../../platform/configuration/common/configuration.dart'
    show IConfigurationService;
import '../../../../../platform/contextkey/common/contextkey.dart'
    show ContextKeyExpr, ContextKeyExpression;
import '../../../../../platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../../../../../platform/keybinding/common/keybindings_registry.dart'
    show IKeybindingRule, KeybindingsRegistry, KeybindingWeight;
import '../../../../../base/common/severity.dart' show Severity;
import '../../../../../platform/notification/common/notification.dart'
    show INotificationService;
import '../../../../browser/editor_extensions.dart'
    show
        EditorAction,
        IActionOptions,
        ICommandKeybindingsOptions,
        ICommandMenuOptions;
import '../../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../../common/services/language_features.dart'
    show ILanguageFeaturesService;
import '../../../inlineCompletions/browser/controller/command_ids.dart'
    show
        hideInlineCompletionId,
        inlineSuggestCommitAlternativeActionId,
        inlineSuggestCommitId,
        jumpToNextInlineEditId,
        showNextInlineSuggestionActionId,
        showPreviousInlineSuggestionActionId,
        toggleShowCollapsedId;
import '../../../inlineCompletions/browser/controller/inline_completion_context_keys.dart' show InlineCompletionContextKeys;

/// 1:1: `InlineCompletionsController.get(editor)` carrier hook.
Object? Function(Object editor) inlineCompletionsGetController =
    (Object editor) => null;

/// 1:1: `InlineCompletionsController.getInFocusedEditorOrParent(accessor)` hook.
Object? Function(Object accessor) inlineCompletionsGetControllerInFocusedEditorOrParent =
    (Object accessor) => null;

/// 1:1: `transaction` / `asyncTransaction` hooks (defaults are the real
/// observable implementation; callers may inject recording carriers).
void Function(void Function(Object tx) fn) inlineCompletionsTransaction =
    (void Function(Object tx) fn) =>
        transaction((Object tx) => fn(tx));

Future<void> Function(Future<void> Function(Object tx) fn)
    inlineCompletionsAsyncTransaction =
    (Future<void> Function(Object tx) fn) =>
        asyncTransaction((Object tx) => fn(tx));

/// 1:1: `SuggestContext.Visible` (the suggest contribution is not ported yet).
final ContextKeyExpression inlineCompletionsSuggestVisible =
    ContextKeyExpr.has('suggestWidgetVisible');

bool _truthy(Object? value) =>
    value != null && value != false && value != '' && value != 0;

dynamic _get(Object? target, String name) {
  if (target == null) return null;
  if (target is Map) return target[name];
  return Function.apply((target as dynamic).noSuchMethod, <Object?>[
    Invocation.getter(Symbol(name)),
  ]);
}

dynamic _call(Object? target, String name, [List<Object?> args = const <Object?>[]]) {
  if (target == null) return null;
  if (target is Map) {
    final Object? fn = target[name];
    if (fn is Function) return Function.apply(fn, args);
    return fn;
  }
  return Function.apply((target as dynamic).noSuchMethod, <Object?>[
    Invocation.method(Symbol(name), args),
  ]);
}

Object? _modelOf(Object? controller) {
  final Object? model = _get(controller, 'model');
  if (model == null) return null;
  return _call(model, 'get');
}

/// 1:1: `export class ShowNextInlineSuggestionAction extends EditorAction`.
class ShowNextInlineSuggestionAction extends EditorAction {
  ShowNextInlineSuggestionAction()
      : super(IActionOptions(
          id: ID,
          label: localize2('action.inlineSuggest.showNext',
              'Show Next Inline Suggestion'),
          precondition: ContextKeyExpr.and(<ContextKeyExpression?>[
            EditorContextKeys.writable,
            InlineCompletionContextKeys.inlineSuggestionVisible,
          ]),
          kbOpts: ICommandKeybindingsOptions(
            weight: 100,
            primary: KeyMod.Alt | KeyCode.BracketRight,
          ),
        ));

  /// 1:1: `public static ID = showNextInlineSuggestionActionId`.
  static const String ID = showNextInlineSuggestionActionId;

  @override
  Future<void> run(ServicesAccessor accessor, Object editor, Object? args) async {
    final Object? controller = inlineCompletionsGetController(editor);
    _call(_modelOf(controller), 'next');
  }
}

/// 1:1: `export class ShowPreviousInlineSuggestionAction extends EditorAction`.
class ShowPreviousInlineSuggestionAction extends EditorAction {
  ShowPreviousInlineSuggestionAction()
      : super(IActionOptions(
          id: ID,
          label: localize2('action.inlineSuggest.showPrevious',
              'Show Previous Inline Suggestion'),
          precondition: ContextKeyExpr.and(<ContextKeyExpression?>[
            EditorContextKeys.writable,
            InlineCompletionContextKeys.inlineSuggestionVisible,
          ]),
          kbOpts: ICommandKeybindingsOptions(
            weight: 100,
            primary: KeyMod.Alt | KeyCode.BracketLeft,
          ),
        ));

  /// 1:1: `public static ID = showPreviousInlineSuggestionActionId`.
  static const String ID = showPreviousInlineSuggestionActionId;

  @override
  Future<void> run(ServicesAccessor accessor, Object editor, Object? args) async {
    final Object? controller = inlineCompletionsGetController(editor);
    _call(_modelOf(controller), 'previous');
  }
}

/// 1:1: `export const providerIdSchemaUri`.
const String providerIdSchemaUri = 'vscode://schemas/inlineCompletionProviderIdArgs';

/// 1:1: `export function inlineCompletionProviderGetMatcher`.
List<String> inlineCompletionProviderGetMatcher(Object provider) {
  final List<String> result = <String>[];
  final Object? providerId = _get(provider, 'providerId');
  if (_truthy(providerId)) {
    result.add(_call(providerId, 'toStringWithoutVersion') as String);
    result.add('${_get(providerId, 'extensionId')}:*');
  }
  return result;
}

/// 1:1: module-level `argsValidator`.
final ValidatorBase<Object?> argsValidator =
    vUnion<Object?>(<IValidator<dynamic>>[
  vObj(<String, Object?>{
    'showNoResultNotification': vOptionalProp(vBoolean()),
    'providerId': vOptionalProp(
        vWithJsonSchemaRef(providerIdSchemaUri, vString())),
    'explicit': vOptionalProp(vBoolean()),
    'changeHintData': vOptionalProp(vUnchecked()),
  }),
  vUndefined(),
]);

/// 1:1: `export class TriggerInlineSuggestionAction extends EditorAction`.
class TriggerInlineSuggestionAction extends EditorAction {
  TriggerInlineSuggestionAction()
      : super(IActionOptions(
          id: 'editor.action.inlineSuggest.trigger',
          label: localize2(
              'action.inlineSuggest.trigger', 'Trigger Inline Suggestion'),
          precondition: EditorContextKeys.writable,
          metadata: ICommandMetadata(
            description: localize('inlineSuggest.trigger.description',
                'Triggers an inline suggestion in the editor.'),
            args: <ICommandMetadataArg>[
              ICommandMetadataArg(
                name: 'args',
                isOptional: true,
                description: localize('inlineSuggest.trigger.args',
                    'Options for triggering inline suggestions.'),
                schema: argsValidator.getJSONSchema(),
              ),
            ],
          ),
        ));

  @override
  Future<void> run(ServicesAccessor accessor, Object editor, Object? args) async {
    final dynamic notificationService = accessor.get(INotificationService);
    final dynamic languageFeaturesService =
        accessor.get(ILanguageFeaturesService);
    final Object? controller = inlineCompletionsGetController(editor);

    final Object? validated = argsValidator.validateOrThrow(args);
    final Map<String, dynamic>? validatedArgs =
        validated as Map<String, dynamic>?;

    final Object? providerId = validatedArgs?['providerId'];
    Object? provider;
    if (_truthy(providerId)) {
      final List<Object?> all = (languageFeaturesService.inlineCompletionsProvider
              .all((editor as dynamic).getModel()) as List<Object?>?) ??
          <Object?>[];
      for (final Object? p in all) {
        if (inlineCompletionProviderGetMatcher(p!).contains(providerId)) {
          provider = p;
          break;
        }
      }
    }

    await inlineCompletionsAsyncTransaction((Object tx) async {
      final Object? changeHintData = validatedArgs?['changeHintData'];
      final Object? changeHint = _truthy(changeHintData)
          ? <String, Object?>{'data': changeHintData}
          : null;
      await _call(_modelOf(controller), 'trigger', <Object?>[
        tx,
        <String, Object?>{
          'provider': provider,
          'explicit': validatedArgs?['explicit'] ?? true,
          'changeHint': changeHint,
        },
      ]);
      _call(controller, 'playAccessibilitySignal', <Object?>[tx]);
    });

    if (_truthy(validatedArgs?['showNoResultNotification'])) {
      final Object? state = _call(_call(_modelOf(controller), 'state'), 'get');
      if (state == null) {
        notificationService.notify(<String, Object?>{
          'severity': Severity.Info,
          'message': localize('noInlineSuggestionAvailable',
              'No inline suggestion is available.'),
        });
      }
    }
  }
}

/// 1:1: `export class AcceptNextWordOfInlineCompletion extends EditorAction`.
class AcceptNextWordOfInlineCompletion extends EditorAction {
  AcceptNextWordOfInlineCompletion()
      : super(IActionOptions(
          id: 'editor.action.inlineSuggest.acceptNextWord',
          label: localize2('action.inlineSuggest.acceptNextWord',
              'Accept Next Word Of Inline Suggestion'),
          precondition: ContextKeyExpr.and(<ContextKeyExpression?>[
            EditorContextKeys.writable,
            InlineCompletionContextKeys.inlineSuggestionVisible,
          ]),
          kbOpts: ICommandKeybindingsOptions(
            weight: KeybindingWeight.EditorContrib + 1,
            primary: KeyMod.CtrlCmd | KeyCode.RightArrow,
            kbExpr: ContextKeyExpr.and(<ContextKeyExpression?>[
              EditorContextKeys.writable,
              InlineCompletionContextKeys.inlineSuggestionVisible,
              InlineCompletionContextKeys.cursorBeforeGhostText,
              CONTEXT_ACCESSIBILITY_MODE_ENABLED.negate(),
            ]),
          ),
          menuOpts: <ICommandMenuOptions>[
            ICommandMenuOptions(
              menuId: MenuId.InlineSuggestionToolbar,
              title: localize('acceptWord', 'Accept Word'),
              group: 'primary',
              order: 2,
            ),
          ],
        ));

  @override
  Future<void> run(ServicesAccessor accessor, Object editor, Object? args) async {
    final Object? controller = inlineCompletionsGetController(editor);
    await _call(_modelOf(controller), 'acceptNextWord');
  }
}

/// 1:1: `export class AcceptNextLineOfInlineCompletion extends EditorAction`.
class AcceptNextLineOfInlineCompletion extends EditorAction {
  AcceptNextLineOfInlineCompletion()
      : super(IActionOptions(
          id: 'editor.action.inlineSuggest.acceptNextLine',
          label: localize2('action.inlineSuggest.acceptNextLine',
              'Accept Next Line Of Inline Suggestion'),
          precondition: ContextKeyExpr.and(<ContextKeyExpression?>[
            EditorContextKeys.writable,
            InlineCompletionContextKeys.inlineSuggestionVisible,
          ]),
          kbOpts: ICommandKeybindingsOptions(
            weight: KeybindingWeight.EditorContrib + 1,
          ),
          menuOpts: <ICommandMenuOptions>[
            ICommandMenuOptions(
              menuId: MenuId.InlineSuggestionToolbar,
              title: localize('acceptLine', 'Accept Line'),
              group: 'secondary',
              order: 2,
            ),
          ],
        ));

  @override
  Future<void> run(ServicesAccessor accessor, Object editor, Object? args) async {
    final Object? controller = inlineCompletionsGetController(editor);
    await _call(_modelOf(controller), 'acceptNextLine');
  }
}

/// 1:1: `export class AcceptInlineCompletion extends EditorAction`.
class AcceptInlineCompletion extends EditorAction {
  AcceptInlineCompletion()
      : super(IActionOptions(
          id: inlineSuggestCommitId,
          label: localize2(
              'action.inlineSuggest.accept', 'Accept Inline Suggestion'),
          precondition: ContextKeyExpr.or(<ContextKeyExpression?>[
            InlineCompletionContextKeys.inlineSuggestionVisible,
            InlineCompletionContextKeys.inlineEditVisible,
          ]),
          menuOpts: <ICommandMenuOptions>[
            ICommandMenuOptions(
              menuId: MenuId.InlineSuggestionToolbar,
              title: localize('accept', 'Accept'),
              group: 'primary',
              order: 2,
            ),
            ICommandMenuOptions(
              menuId: MenuId.InlineEditsActions,
              title: localize('accept', 'Accept'),
              group: 'primary',
              order: 2,
            ),
          ],
          kbOpts: <ICommandKeybindingsOptions>[
            ICommandKeybindingsOptions(
              primary: KeyCode.Tab,
              weight: 200,
              kbExpr: ContextKeyExpr.or(<ContextKeyExpression?>[
                ContextKeyExpr.and(<ContextKeyExpression?>[
                  InlineCompletionContextKeys.inlineSuggestionVisible,
                  EditorContextKeys.tabMovesFocus.toNegated(),
                  inlineCompletionsSuggestVisible.negate(),
                  EditorContextKeys.hoverFocused.toNegated(),
                  InlineCompletionContextKeys.hasSelection.toNegated(),
                  InlineCompletionContextKeys
                      .inlineSuggestionHasIndentationLessThanTabSize,
                ]),
                ContextKeyExpr.and(<ContextKeyExpression?>[
                  InlineCompletionContextKeys.inlineEditVisible,
                  EditorContextKeys.tabMovesFocus.toNegated(),
                  inlineCompletionsSuggestVisible.negate(),
                  EditorContextKeys.hoverFocused.toNegated(),
                  InlineCompletionContextKeys.tabShouldAcceptInlineEdit,
                ]),
              ]),
            ),
          ],
        ));

  @override
  Future<void> run(ServicesAccessor accessor, Object editor, Object? args) async {
    final Object? controller =
        inlineCompletionsGetControllerInFocusedEditorOrParent(accessor);
    if (controller != null) {
      _call(_modelOf(controller), 'accept', <Object?>[_get(controller, 'editor')]);
      _call(_get(controller, 'editor'), 'focus');
    }
  }
}

/// 1:1: `export class AcceptInlineCompletionAlternativeAction extends EditorAction`.
class AcceptInlineCompletionAlternativeAction extends EditorAction {
  AcceptInlineCompletionAlternativeAction()
      : super(IActionOptions(
          id: inlineSuggestCommitAlternativeActionId,
          label: localize2('action.inlineSuggest.acceptAlternativeAction',
              'Accept Inline Suggestion Alternative Action'),
          precondition: ContextKeyExpr.and(<ContextKeyExpression?>[
            InlineCompletionContextKeys.inlineSuggestionAlternativeActionVisible,
            InlineCompletionContextKeys.inlineEditVisible,
          ]),
          menuOpts: const <ICommandMenuOptions>[],
          kbOpts: <ICommandKeybindingsOptions>[
            ICommandKeybindingsOptions(
              primary: KeyMod.Shift | KeyCode.Tab,
              weight: 203,
            ),
          ],
        ));

  @override
  Future<void> run(ServicesAccessor accessor, Object editor, Object? args) async {
    final Object? controller =
        inlineCompletionsGetControllerInFocusedEditorOrParent(accessor);
    if (controller != null) {
      _call(_modelOf(controller), 'accept', <Object?>[
        _get(controller, 'editor'),
        true,
      ]);
      _call(_get(controller, 'editor'), 'focus');
    }
  }
}

/// 1:1: `export class JumpToNextInlineEdit extends EditorAction`.
class JumpToNextInlineEdit extends EditorAction {
  JumpToNextInlineEdit()
      : super(IActionOptions(
          id: jumpToNextInlineEditId,
          label: localize2(
              'action.inlineSuggest.jump', 'Jump to next inline edit'),
          precondition: InlineCompletionContextKeys.inlineEditVisible,
          menuOpts: <ICommandMenuOptions>[
            ICommandMenuOptions(
              menuId: MenuId.InlineEditsActions,
              title: localize('jump', 'Jump'),
              group: 'primary',
              order: 1,
              when: InlineCompletionContextKeys.cursorAtInlineEdit.toNegated(),
            ),
          ],
          kbOpts: ICommandKeybindingsOptions(
            primary: KeyCode.Tab,
            weight: 201,
            kbExpr: ContextKeyExpr.and(<ContextKeyExpression?>[
              InlineCompletionContextKeys.inlineEditVisible,
              EditorContextKeys.tabMovesFocus.toNegated(),
              inlineCompletionsSuggestVisible.negate(),
              EditorContextKeys.hoverFocused.toNegated(),
              InlineCompletionContextKeys.tabShouldJumpToInlineEdit,
            ]),
          ),
        ));

  @override
  Future<void> run(ServicesAccessor accessor, Object editor, Object? args) async {
    final Object? controller = inlineCompletionsGetController(editor);
    if (controller != null) {
      _call(controller, 'jump');
    }
  }
}

/// 1:1: `export class HideInlineCompletion extends EditorAction`.
class HideInlineCompletion extends EditorAction {
  HideInlineCompletion()
      : super(IActionOptions(
          id: ID,
          label: localize2(
              'action.inlineSuggest.hide', 'Hide Inline Suggestion'),
          precondition: ContextKeyExpr.or(<ContextKeyExpression?>[
            InlineCompletionContextKeys.inlineSuggestionVisible,
            InlineCompletionContextKeys.inlineEditVisible,
          ]),
          kbOpts: ICommandKeybindingsOptions(
            kbExpr: EditorContextKeys.editorTextFocus,
            weight: KeybindingWeight.EditorContrib + 90,
            primary: KeyCode.Escape,
          ),
          menuOpts: <ICommandMenuOptions>[
            ICommandMenuOptions(
              menuId: MenuId.InlineEditsActions,
              title: localize('reject', 'Reject'),
              group: 'primary',
              order: 3,
            ),
          ],
        ));

  /// 1:1: `public static ID = hideInlineCompletionId`.
  static const String ID = hideInlineCompletionId;

  @override
  Future<void> run(ServicesAccessor accessor, Object editor, Object? args) async {
    final Object? controller =
        inlineCompletionsGetControllerInFocusedEditorOrParent(accessor);
    inlineCompletionsTransaction((Object tx) {
      _call(_modelOf(controller), 'stop', <Object?>['explicitCancel', tx]);
    });
    _call(_get(controller, 'editor'), 'focus');
  }
}

/// 1:1: `export class ToggleInlineCompletionShowCollapsed extends EditorAction`.
class ToggleInlineCompletionShowCollapsed extends EditorAction {
  ToggleInlineCompletionShowCollapsed()
      : super(IActionOptions(
          id: ID,
          label: localize2('action.inlineSuggest.toggleShowCollapsed',
              'Toggle Inline Suggestions Show Collapsed'),
          precondition: ContextKeyExpr.true_(),
        ));

  /// 1:1: `public static ID = toggleShowCollapsedId`.
  static const String ID = toggleShowCollapsedId;

  @override
  Future<void> run(ServicesAccessor accessor, Object editor, Object? args) async {
    final dynamic configurationService = accessor.get(IConfigurationService);
    final Object? value = configurationService
        .getValue<bool>('editor.inlineSuggest.edits.showCollapsed');
    final bool showCollapsed = value == true;
    configurationService.updateValue(
        'editor.inlineSuggest.edits.showCollapsed', !showCollapsed);
  }
}

/// 1:1: descriptor for `ToggleAlwaysShowInlineSuggestionToolbar` (`Action2`).
class _ToggleAlwaysShowToolbarDesc {
  final String id = 'editor.action.inlineSuggest.toggleAlwaysShowToolbar';
  final Object title = localize(
      'action.inlineSuggest.alwaysShowToolbar', 'Always Show Toolbar');
  final bool f1 = false;
  final Object? precondition = null;
  final List<Object> menu = <Object>[
    <String, Object?>{
      'id': MenuId.InlineSuggestionToolbar,
      'group': 'secondary',
      'order': 10,
    },
  ];
  final ContextKeyExpression toggled = ContextKeyExpr.equals(
      'config.editor.inlineSuggest.showToolbar', 'always');
}

/// 1:1: `export class ToggleAlwaysShowInlineSuggestionToolbar extends Action2`.
class ToggleAlwaysShowInlineSuggestionToolbar extends Action2 {
  ToggleAlwaysShowInlineSuggestionToolbar() : super(_ToggleAlwaysShowToolbarDesc());

  /// 1:1: `public static ID`.
  static const String ID = 'editor.action.inlineSuggest.toggleAlwaysShowToolbar';

  @override
  Future<void> run(ServicesAccessor accessor, [List<Object?> args = const <Object?>[]]) async {
    final dynamic configService = accessor.get(IConfigurationService);
    final Object? currentValue = configService
        .getValue<Object?>('editor.inlineSuggest.showToolbar');
    final String newValue = currentValue == 'always' ? 'onHover' : 'always';
    configService.updateValue('editor.inlineSuggest.showToolbar', newValue);
  }
}

/// 1:1: `export class DevExtractReproSample extends EditorAction`.
class DevExtractReproSample extends EditorAction {
  DevExtractReproSample()
      : super(IActionOptions(
          id: 'editor.action.inlineSuggest.dev.extractRepro',
          label: localize('action.inlineSuggest.dev.extractRepro',
              'Developer: Extract Inline Suggest State'),
          alias: 'Developer: Inline Suggest Extract Repro',
          precondition: ContextKeyExpr.or(<ContextKeyExpression?>[
            InlineCompletionContextKeys.inlineEditVisible,
            InlineCompletionContextKeys.inlineSuggestionVisible,
          ]),
        ));

  @override
  Future<Map<String, Object?>?> run(
      ServicesAccessor accessor, Object editor, Object? args) async {
    final dynamic clipboardService = accessor.get(IClipboardService);
    final Object? controller = inlineCompletionsGetController(editor);
    final Object? m = _modelOf(controller);
    if (m == null) return null;
    final Object? repro = _call(m, 'extractReproSample');
    if (repro == null) return null;

    final Object? inlineCompletion = _get(repro, 'inlineCompletion');
    final String json = const JsonEncoder.withIndent('    ').convert(
        <String, Object?>{'inlineCompletion': inlineCompletion});
    final String jsonComment =
        splitLines(json).map((String l) => '// $l').join('\n');
    final String reproStr = '${_get(repro, 'documentValue')}\n\n'
        '// <json>\n$jsonComment\n// </json>\n';

    await clipboardService.writeText(reproStr);
    return <String, Object?>{'reproCase': reproStr};
  }
}

bool _registered = false;

/// Mirrors the three TS module-level `KeybindingsRegistry.registerKeybindingRule`
/// calls. Dart top-level initializers are lazy, so registration is explicit.
void ensureRegistered() {
  if (_registered) return;
  _registered = true;

  KeybindingsRegistry.registerKeybindingRule(IKeybindingRule(
    id: inlineSuggestCommitId,
    weight: 202, // greater than jump
    primary: KeyCode.Tab,
    when: ContextKeyExpr.and(<ContextKeyExpression?>[
      InlineCompletionContextKeys.inInlineEditsPreviewEditor,
    ]),
  ));

  KeybindingsRegistry.registerKeybindingRule(IKeybindingRule(
    id: inlineSuggestCommitAlternativeActionId,
    weight: 203,
    primary: KeyMod.Shift | KeyCode.Tab,
    when: ContextKeyExpr.and(<ContextKeyExpression?>[
      InlineCompletionContextKeys.inInlineEditsPreviewEditor,
    ]),
  ));

  KeybindingsRegistry.registerKeybindingRule(IKeybindingRule(
    id: HideInlineCompletion.ID,
    weight: -1, // very weak
    primary: KeyCode.Escape,
    secondary: <int>[KeyMod.Shift | KeyCode.Escape],
    when: ContextKeyExpr.and(<ContextKeyExpression?>[
      InlineCompletionContextKeys.inInlineEditsPreviewEditor,
    ]),
  ));
}
