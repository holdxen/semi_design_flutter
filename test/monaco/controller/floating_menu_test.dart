// Pure configuration/visibility rules for the floating editor toolbar
// (`contrib/floatingMenu`, MON-F-19).
//
// Reference (VS Code @ bfbf12b35b9): `contrib/floatingMenu/browser/
// floatingMenu.ts` renders the `MenuId.EditorContent` primary actions whenever
// the menu has any; exactly one primary action selects the `single-button`
// presentation and the first primary action is highlighted. This port replaces
// the workbench menu service with `FloatingMenuConfig` + `FloatingMenuAction`
// (see `lib/src/monaco/controller/floating_menu.dart` for the difference list),
// and these tests pin the context-key visibility, primary-action and
// single-button rules.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/controller/floating_menu.dart';

ContextKeyService _context({
  bool writable = true,
  bool hasSelection = false,
  bool focused = true,
}) => ContextKeyService(<String, Object?>{
  'editorTextFocus': focused,
  'textInputFocus': focused,
  'editorReadOnly': !writable,
  'editorReadonly': !writable,
  'writable': writable,
  'editorHasSelection': hasSelection,
});

FloatingMenuAction _action(
  String id, {
  String? when,
  String? enablement,
  bool Function()? isVisible,
  bool Function()? isEnabled,
}) => FloatingMenuAction(
  id: id,
  label: 'Action $id',
  when: when,
  enablement: enablement,
  isVisible: isVisible,
  isEnabled: isEnabled,
);

void main() {
  group('FloatingMenuAction availability', () {
    test('actions without conditions are always available and enabled', () {
      final FloatingMenuAction action = _action('a');
      expect(action.isAvailable(_context()), isTrue);
      expect(action.isActionEnabled(_context()), isTrue);
      expect(action.isAvailable(_context(writable: false)), isTrue);
    });

    test('when controls visibility against the context keys', () {
      final FloatingMenuAction action = _action(
        'a',
        when: 'editorHasSelection',
      );
      expect(action.isAvailable(_context(hasSelection: false)), isFalse);
      expect(action.isAvailable(_context(hasSelection: true)), isTrue);
    });

    test('enablement controls enabled state independently of visibility', () {
      final FloatingMenuAction action = _action(
        'a',
        when: 'editorHasSelection',
        enablement: 'writable',
      );
      expect(
        action.isAvailable(_context(writable: false, hasSelection: true)),
        isTrue,
      );
      expect(
        action.isActionEnabled(_context(writable: false, hasSelection: true)),
        isFalse,
      );
      expect(
        action.isActionEnabled(_context(writable: true, hasSelection: true)),
        isTrue,
      );
    });

    test('host predicates are ANDed with the context expressions', () {
      bool visible = false;
      bool enabled = false;
      final FloatingMenuAction action = _action(
        'a',
        when: 'editorTextFocus',
        enablement: 'writable',
        isVisible: () => visible,
        isEnabled: () => enabled,
      );
      expect(action.isAvailable(_context()), isFalse);
      visible = true;
      expect(action.isAvailable(_context()), isTrue);
      expect(action.isActionEnabled(_context()), isFalse);
      enabled = true;
      expect(action.isActionEnabled(_context()), isTrue);
    });

    test('malformed when/enablement expressions hide/disable the action', () {
      final FloatingMenuAction badWhen = _action('a', when: 'a &&');
      expect(badWhen.isAvailable(_context()), isFalse);
      final FloatingMenuAction badEnablement = _action('b', enablement: '||');
      expect(badEnablement.isAvailable(_context()), isTrue);
      expect(badEnablement.isActionEnabled(_context()), isFalse);
    });

    test('blank expressions are ignored', () {
      final FloatingMenuAction action = _action(
        'a',
        when: '   ',
        enablement: '',
      );
      expect(action.isAvailable(_context()), isTrue);
      expect(action.isActionEnabled(_context()), isTrue);
    });
  });

  group('FloatingMenuConfig visibility', () {
    test('defaults to visible', () {
      const FloatingMenuConfig config = FloatingMenuConfig();
      expect(config.isVisible(_context()), isTrue);
      expect(
        config.actions,
        isNull,
        reason: 'null selects the editor defaults',
      );
      expect(config.showKeybindings, isTrue);
    });

    test('visible: false hides the toolbar regardless of actions', () {
      const FloatingMenuConfig config = FloatingMenuConfig(
        visible: false,
        actions: <FloatingMenuAction>[FloatingMenuAction(id: 'a', label: 'A')],
      );
      expect(config.isVisible(_context()), isFalse);
    });

    test('visibleWhen evaluates against the context keys', () {
      const FloatingMenuConfig config = FloatingMenuConfig(
        visibleWhen: 'editorHasSelection',
      );
      expect(config.isVisible(_context(hasSelection: false)), isFalse);
      expect(config.isVisible(_context(hasSelection: true)), isTrue);
    });

    test('a malformed visibleWhen hides the toolbar', () {
      const FloatingMenuConfig config = FloatingMenuConfig(
        visibleWhen: 'editorHasSelection &&',
      );
      expect(config.isVisible(_context(hasSelection: true)), isFalse);
    });

    test('disabled is a config with no actions', () {
      expect(FloatingMenuConfig.disabled.actions, isEmpty);
      expect(FloatingMenuConfig.disabled.isVisible(_context()), isTrue);
      expect(
        resolveFloatingMenu(
          const <FloatingMenuAction>[],
          _context(),
        ).hasActions,
        isFalse,
      );
    });
  });

  group('resolveFloatingMenu', () {
    test('filters unavailable actions and keeps the configured order', () {
      final List<FloatingMenuAction> actions = <FloatingMenuAction>[
        _action('first', when: 'editorHasSelection'),
        _action('second'),
        _action('third', when: 'writable'),
        _action('fourth', when: 'editorHasSelection'),
      ];
      final ResolvedFloatingMenu withoutSelection = resolveFloatingMenu(
        actions,
        _context(hasSelection: false),
      );
      expect(
        withoutSelection.actions.map((FloatingMenuAction a) => a.id),
        <String>['second', 'third'],
      );
      expect(withoutSelection.primaryId, 'second');
      expect(withoutSelection.isSingleButton, isFalse);
      expect(withoutSelection.hasActions, isTrue);
      expect(withoutSelection.isPrimary(actions[1]), isTrue);
      expect(withoutSelection.isPrimary(actions[2]), isFalse);

      final ResolvedFloatingMenu withSelection = resolveFloatingMenu(
        actions,
        _context(hasSelection: true),
      );
      expect(
        withSelection.actions.map((FloatingMenuAction a) => a.id),
        <String>['first', 'second', 'third', 'fourth'],
      );
      expect(withSelection.primaryId, 'first');
    });

    test('exactly one visible action is the single-button case', () {
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[
          _action('hidden', when: 'editorHasSelection'),
          _action('only'),
        ],
        _context(hasSelection: false),
      );
      expect(resolved.actions, hasLength(1));
      expect(resolved.isSingleButton, isTrue);
      expect(resolved.hasActions, isTrue);
      expect(resolved.primaryId, 'only');
    });

    test('no visible actions means no toolbar', () {
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[_action('hidden', when: 'editorHasSelection')],
        _context(hasSelection: false),
      );
      expect(resolved.actions, isEmpty);
      expect(resolved.hasActions, isFalse);
      expect(resolved.isSingleButton, isFalse);
      expect(resolved.primaryId, isNull);
    });

    test('the resolved action list is unmodifiable', () {
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[_action('a')],
        _context(),
      );
      expect(() => resolved.actions.add(_action('b')), throwsUnsupportedError);
    });
  });

  // Upstream `MenuEntryActionViewItem` renders the menu item icon, and
  // `MenuItemAction` derives its class from it
  // (`this.class = icon && ThemeIcon.asClassName(icon)`); the icon is a
  // `ThemeIcon` whose `id` is a codicon name. `FloatingMenuAction.codicon`
  // models that reference as a name or a code point; these tests pin the
  // pass-through and the unknown-name policy.
  group('FloatingMenuAction codicon', () {
    test('null by default: the action is text-only', () {
      const FloatingMenuAction action = FloatingMenuAction(
        id: 'a',
        label: 'Alpha',
      );
      expect(action.codicon, isNull);
      expect(action.codiconName, isNull);
      expect(action.codiconCodePoint, isNull);
      expect(action.codiconIcon, isNull);
      expect(action.hasUnresolvedCodicon, isFalse);
    });

    test('a codicon name resolves through Codicon.byName', () {
      const FloatingMenuAction action = FloatingMenuAction(
        id: 'a',
        label: 'Alpha',
        codicon: 'symbol-method',
      );
      expect(action.codiconName, 'symbol-method');
      expect(action.codiconCodePoint, isNull);
      expect(action.codiconIcon, Codicon.byName('symbol-method'));
      expect(action.codiconIcon, isNotNull);
      expect(action.hasUnresolvedCodicon, isFalse);
    });

    test('a codicon code point resolves through Codicon.byCodepoint', () {
      final int codePoint = Codicon.codepointOf('symbol-method')!;
      final FloatingMenuAction action = FloatingMenuAction(
        id: 'a',
        label: 'Alpha',
        codicon: codePoint,
      );
      expect(action.codiconName, isNull);
      expect(action.codiconCodePoint, codePoint);
      expect(action.codiconIcon, Codicon.byCodepoint(codePoint));
      expect(action.codiconIcon, Codicon.byName('symbol-method'));
      expect(action.hasUnresolvedCodicon, isFalse);
    });

    test('surrounding whitespace and blank names are normalised', () {
      const FloatingMenuAction padded = FloatingMenuAction(
        id: 'a',
        label: 'Alpha',
        codicon: '  symbol-method  ',
      );
      expect(padded.codiconName, 'symbol-method');
      expect(padded.codiconIcon, Codicon.byName('symbol-method'));

      const FloatingMenuAction blank = FloatingMenuAction(
        id: 'b',
        label: 'Beta',
        codicon: '   ',
      );
      expect(blank.codiconName, isNull);
      expect(blank.codiconIcon, isNull);
      expect(blank.hasUnresolvedCodicon, isTrue);
    });

    test('an unknown name resolves to null and keeps the action', () {
      const FloatingMenuAction action = FloatingMenuAction(
        id: 'a',
        label: 'Alpha',
        codicon: 'not-a-real-codicon',
      );
      expect(action.codiconName, 'not-a-real-codicon');
      expect(action.codiconIcon, isNull);
      expect(action.hasUnresolvedCodicon, isTrue);

      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        const <FloatingMenuAction>[
          action,
          FloatingMenuAction(id: 'b', label: 'Beta'),
        ],
        _context(),
      );
      // Upstream only loses the icon class, never the action.
      expect(resolved.actions.map((FloatingMenuAction a) => a.id), <String>[
        'a',
        'b',
      ]);
      expect(resolved.primaryId, 'a');
      expect(resolved.codiconFor(action), isNull);
      expect(resolved.unresolvedCodiconIds, <String>['a']);
    });

    test('an unknown code point is unresolved', () {
      // U+E000 is outside the bundled codicon cmap (`U+EA60..U+ECFB`).
      const FloatingMenuAction action = FloatingMenuAction(
        id: 'a',
        label: 'Alpha',
        codicon: 0xE000,
      );
      expect(action.codiconIcon, isNull);
      expect(action.hasUnresolvedCodicon, isTrue);
    });

    test('a value that is neither a name nor a code point is unresolved', () {
      const FloatingMenuAction action = FloatingMenuAction(
        id: 'a',
        label: 'Alpha',
        codicon: 3.5,
      );
      expect(action.codiconName, isNull);
      expect(action.codiconCodePoint, isNull);
      expect(action.hasUnresolvedCodicon, isTrue);
    });

    test('resolveFloatingMenu passes a known codicon through', () {
      const FloatingMenuAction action = FloatingMenuAction(
        id: 'a',
        label: 'Alpha',
        codicon: 'chat-sparkle',
      );
      final ResolvedFloatingMenu resolved = resolveFloatingMenu(
        <FloatingMenuAction>[action],
        _context(),
      );
      expect(resolved.actions.single, same(action));
      expect(resolved.actions.single.codicon, 'chat-sparkle');
      expect(resolved.codiconFor(action), Codicon.byName('chat-sparkle'));
      expect(resolved.unresolvedCodiconIds, isEmpty);
    });
  });
}
