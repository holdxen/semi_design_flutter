// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlay_hints/browser/inlayHintsLocations.ts
// (115 lines). Translated 1:1. Do not refactor.
// Adaptations: services, menu registry and action factories are injectable.
// ---------------------------------------------------------------------------

import '../../../../base/common/cancellation.dart' show CancellationToken;

/// Injectable menu items for `MenuId.EditorContext`.
List<Object?> inlayEditorContextMenuItems = <Object?>[];

bool Function(Object? item) inlayIsMenuItem =
    (Object? item) => item is Map && item.containsKey('command');

String Function(Object desc) inlayMenuItemLabel =
    (Object desc) => 'label:${_field(desc, 'id')}';

/// Injectable symbol navigation delegates.
List<Object> Function() inlaySymbolNavigationDelegates = () => <Object>[];

/// Injectable action factories.
Object Function(String id, String label, Future<void> Function() run)
    inlayCreateAction = (String id, String label, Future<void> Function() run) =>
    <String, Object?>{'id': id, 'label': label, 'run': run};

Object Function() inlayCreateSeparator =
    () => <String, Object?>{'separator': true};

Object Function(Map<String, Object?> options, Map<String, Object?> desc)
    inlayCreateDefinitionAction =
    (Map<String, Object?> options, Map<String, Object?> desc) =>
        <String, Object?>{'options': options, 'desc': desc};

Map<String, Object?> Function(Object anchor) inlayGetDomNodePagePosition =
    (Object anchor) => <String, Object?>{'left': 0, 'top': 0, 'height': 0};

bool Function(Object contextKeyService) inlayIsInPeek =
    (Object contextKeyService) => false;

Object? _field(Object? obj, String key) =>
    obj is Map ? obj[key] : obj == null ? null : (obj as dynamic).toString();

Object? _call(Object? obj, String key, List<Object?> args) {
  if (obj is Map && obj[key] is Function) {
    return Function.apply(obj[key] as Function, args);
  }
  if (obj == null) return null;
  return Function.apply((obj as dynamic).noSuchMethod, args);
}

/// 1:1: `showGoToContextMenu`.
Future<void> showGoToContextMenu(
  Object accessor,
  Object editor,
  Object anchor,
  Object part,
) async {
  final dynamic services = accessor;
  final dynamic resolverService = services.get('ITextModelService');
  final dynamic contextMenuService = services.get('IContextMenuService');
  final dynamic commandService = services.get('ICommandService');
  final dynamic instaService = services.get('IInstantiationService');
  final dynamic notificationService = services.get('INotificationService');

  final dynamic p = part;
  final dynamic item = _field(p, 'item');
  final dynamic ppart = _field(p, 'part');
  await _call(item, 'resolve', <Object?>[CancellationToken.none]);
  final Object? locationValue = _field(ppart, 'location');
  if (locationValue == null) return;

  final Object location = locationValue;
  final List<Object?> menuActions = <Object?>[];
  final Set<String> filter = <String>{
    for (final Object? item in inlayEditorContextMenuItems)
      inlayIsMenuItem(item)
          ? ((item as Map)['command'] as Map)['id'] as String
          : 'uuid',
  };

  for (final Object delegate in inlaySymbolNavigationDelegates()) {
    final Object? desc = _field(delegate, 'desc');
    if (!filter.contains(_field(desc, 'id') as String)) continue;
    menuActions.add(inlayCreateAction(
      _field(desc, 'id') as String,
      inlayMenuItemLabel(desc as Object),
      () async {
        final Object ref = await resolverService.createModelReference(
            (location as dynamic).uri);
        try {
          final Object symbolAnchor = <String, Object?>{
            'model': _field(_field(ref, 'object'), 'textEditorModel'),
            'pos': <String, Object?>{'range': _field(location, 'range')},
          };
          final Object range = _field(_field(item, 'anchor'), 'range') as Object;
          await instaService.invokeFunction((Object a) =>
              _call(delegate, 'runEditorCommand', <Object?>[a, editor, symbolAnchor, range]));
        } finally {
          _call(ref, 'dispose', const <Object?>[]);
        }
      },
    ));
  }

  final Object? command = _field(ppart, 'command');
  if (command != null) {
    menuActions.add(inlayCreateSeparator());
    menuActions.add(inlayCreateAction(
      _field(command, 'id') as String,
      _field(command, 'title') as String,
      () async {
        try {
          final List<Object?> args =
              ((command as dynamic).arguments ?? <Object?>[]) as List<Object?>;
          await Function.apply(
            commandService.executeCommand as Function,
            <Object?>[_field(command, 'id'), ...args],
          ) as Object?;
        } catch (err) {
          notificationService.notify(<String, Object?>{
            'severity': 3,
            'source': _field(_field(item, 'provider'), 'displayName'),
            'message': err,
          });
        }
      },
    ));
  }

  final dynamic ed = editor;
  final Object? useShadowDOM = ed.getOption('useShadowDOM');
  contextMenuService.showContextMenu(<String, Object?>{
    'domForShadowRoot': useShadowDOM == true ? ed.getDomNode() : null,
    'getAnchor': () {
      final Map<String, Object?> box = inlayGetDomNodePagePosition(anchor);
      return <String, Object?>{
        'x': box['left'],
        'y': (box['top'] as num) + (box['height'] as num) + 8,
      };
    },
    'getActions': () => menuActions,
    'onHide': () => ed.focus(),
    'autoSelectItem': true,
  });
}

/// 1:1: `goToDefinitionWithLocation`.
Future<void> goToDefinitionWithLocation(
  Object accessor,
  Object event,
  Object editor,
  Object location,
) async {
  final dynamic services = accessor;
  final dynamic resolverService = services.get('ITextModelService');
  final Object? refValue = await resolverService.createModelReference(
      _field(location, 'uri') as Object);
  if (refValue == null) return;
  final Object ref = refValue;
  final dynamic ed = editor;
  await ed.invokeWithinContext((Object innerAccessor) async {
    final Object contextKeyService = (innerAccessor as dynamic).get('IContextKeyService');
    final bool openToSide = _field(event, 'hasSideBySideModifier') as bool;
    final bool isInPeek = inlayIsInPeek(contextKeyService);
    final bool canPeek = !openToSide &&
        (ed.getOption('peek') as bool) &&
        !isInPeek;
    final Object action = inlayCreateDefinitionAction(
      <String, Object?>{
        'openToSide': openToSide,
        'openInPeek': canPeek,
        'muteMessage': true,
      },
      <String, Object?>{'title': <String, Object?>{'value': '', 'original': ''}, 'id': ''},
    );
    await _call(action, 'run', <Object?>[
      innerAccessor,
      <String, Object?>{
        'model': _field(_field(ref, 'object'), 'textEditorModel'),
        'pos': <String, Object?>{'range': _field(location, 'range')},
      },
      <String, Object?>{'lifted': _field(location, 'range')},
    ]);
  });
  _call(ref, 'dispose', const <Object?>[]);
}
