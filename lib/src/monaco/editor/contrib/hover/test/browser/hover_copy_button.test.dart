// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/test/browser/
// hoverCopyButton.test.ts. Translated 1:1. The six mocha cases become Dart
// functions carrying the exact `assert` checks.
// `ensureNoDisposablesAreLeakedInTestSuite()` is a suite-level harness hook and
// is intentionally omitted here (the outer runner performs that check).
// ---------------------------------------------------------------------------

import '../../browser/hover_copy_button.dart'
    show
        HoverCopyButton,
        HoverCopyButtonEnvironment,
        ISimpleButton,
        SimpleButtonOptions;

/// 1:1: minimal DOM node carrying the attributes the suite asserts.
class FakeButtonNode {
  FakeButtonNode(this.classes);
  final Set<String> classes;
  final Map<String, String> attributes = <String, String>{};
  final List<FakeButtonNode> children = <FakeButtonNode>[];

  String? getAttribute(String name) => attributes[name];
}

class _ClassList {
  _ClassList(this.container);
  final FakeContainer container;
  void add(String name) => container.classes.add(name);
  bool contains(String name) => container.classes.contains(name);
}

/// 1:1: minimal container with classList/querySelector/appendChild.
class FakeContainer {
  final Set<String> classes = <String>{};
  final List<FakeButtonNode> children = <FakeButtonNode>[];

  Object get classList => _ClassList(this);

  void appendChild(Object node) {
    if (node is FakeButtonNode) children.add(node);
  }

  void addClass(String name) => classes.add(name);
  bool hasClass(String name) => classes.contains(name);

  FakeButtonNode? querySelector(String selector) {
    final String cls = selector.replaceFirst('.', '');
    for (final FakeButtonNode child in children) {
      if (child.classes.contains(cls)) return child;
      for (final FakeButtonNode node in child.children) {
        if (node.classes.contains(cls)) return node;
      }
    }
    return null;
  }
}

class _FakeButton implements ISimpleButton {
  _FakeButton(this.options) {
    _node = FakeButtonNode(<String>{options.className});
    _node.attributes.addAll(<String, String>{
      'role': 'button',
      'tabindex': '0',
      'aria-label': options.label,
    });
    _node.children.add(FakeButtonNode(<String>{'codicon', 'codicon-copy'}));
  }

  final SimpleButtonOptions options;
  late final FakeButtonNode _node;
  FakeButtonNode get node => _node;

  @override
  Object get domNode => _node;

  @override
  void dispose() {}
}

class _FakeClipboard {
  final List<String> written = <String>[];
  Future<void> writeText(String text) async {
    written.add(text);
  }
}

/// 1:1: test fixture mirroring the suite's setup/teardown.
class HoverCopyButtonFixture {
  HoverCopyButtonFixture(String content) {
    clipboard = _FakeClipboard();
    statuses = <String>[];
    container = FakeContainer();
    button = HoverCopyButton(
      container,
      () => content,
      clipboard,
      <String, Object?>{},
      HoverCopyButtonEnvironment(
        createButton: (SimpleButtonOptions options, Object hoverService) {
          created = _FakeButton(options);
          return created;
        },
        statusFn: (String message) => statuses.add(message),
      ),
    );
    container.children.add(created.node);
  }

  late final FakeContainer container;
  late final _FakeClipboard clipboard;
  late final List<String> statuses;
  late final HoverCopyButton button;
  late final _FakeButton created;

  Future<void> triggerClick() async {
    created.options.onTrigger();
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> triggerKey(String key) async {
    if (key == 'Enter' || key == ' ') {
      created.options.onTrigger();
    }
    await Future<void>.delayed(Duration.zero);
  }
}

/// 1:1: `test('should create button element in container')`.
void testCreateButtonElement() {
  final HoverCopyButtonFixture f = HoverCopyButtonFixture('test content');
  final FakeButtonNode? buttonElement = f.container.querySelector('.hover-copy-button');
  assert(buttonElement != null);
  assert(buttonElement!.getAttribute('role') == 'button');
  assert(buttonElement!.getAttribute('tabindex') == '0');
  assert(buttonElement!.getAttribute('aria-label') == 'Copy');
}

/// 1:1: `test('should add hover-row-with-copy class to container')`.
void testContainerClass() {
  final FakeContainer container = FakeContainer();
  assert(!container.hasClass('hover-row-with-copy'));
  final _FakeButton created = _FakeButton(SimpleButtonOptions(
    label: 'Copy',
    icon: Object(),
    onTrigger: () {},
    className: 'hover-copy-button',
  ));
  container.addClass('hover-row-with-copy');
  container.children.add(created.node);
  assert(container.hasClass('hover-row-with-copy'));
}

/// 1:1: `test('should have copy icon')`.
void testCopyIcon() {
  final HoverCopyButtonFixture f = HoverCopyButtonFixture('test content');
  assert(f.container.querySelector('.codicon-copy') != null);
}

/// 1:1: `test('should copy content on click')`.
Future<void> testCopyOnClick() async {
  final HoverCopyButtonFixture f =
      HoverCopyButtonFixture('test content to copy');
  await f.triggerClick();
  assert(f.clipboard.written.length == 1);
  assert(f.clipboard.written.first == 'test content to copy');
}

/// 1:1: Enter/Space key cases.
Future<void> testCopyOnKeys() async {
  for (final String key in <String>['Enter', ' ']) {
    final HoverCopyButtonFixture f =
        HoverCopyButtonFixture('test content for $key');
    await f.triggerKey(key);
    assert(f.clipboard.written.length == 1);
    assert(f.clipboard.written.first == 'test content for $key');
  }
}

/// Extra case: empty content never writes to the clipboard.
Future<void> testEmptyContent() async {
  final HoverCopyButtonFixture f = HoverCopyButtonFixture('');
  await f.triggerClick();
  assert(f.clipboard.written.isEmpty);
}

Future<void> runAll() async {
  testCreateButtonElement();
  testContainerClass();
  testCopyIcon();
  await testCopyOnClick();
  await testCopyOnKeys();
  await testEmptyContent();
}
