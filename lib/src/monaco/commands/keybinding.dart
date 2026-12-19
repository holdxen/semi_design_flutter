// Key chords and the resolver that maps them to command ids.
//
// Pure Dart: the Flutter keyboard layer translates `LogicalKeyboardKey` and
// `HardwareKeyboard` modifiers into an `EditorKeyChord`, then asks the resolver
// which command to run. The resolver only knows command ids; the controller
// decides what those ids do and whether they are allowed (read-only, focus).
//
// This is the small core of Monaco's KeybindingService. The registry is a
// priority-ordered list rather than an injected service; platform-specific
// defaults are produced by `defaultMonacoKeybindings(os)`.

import 'context_key_service.dart';

/// Logical editor keys used by built-in keybindings.
///
/// Names follow Monaco's `KeyCode` members where practical. The Flutter
/// `LogicalKeyboardKey` → `EditorKey` mapping lives in the widget/input layer.
enum EditorKey {
  arrowLeft,
  arrowRight,
  arrowUp,
  arrowDown,
  home,
  end,
  pageUp,
  pageDown,
  backspace,
  delete,
  enter,
  tab,
  escape,
  keyA,
  keyB,
  keyC,
  keyD,
  keyE,
  keyF,
  keyG,
  keyH,
  keyI,
  keyJ,
  keyK,
  keyL,
  keyM,
  keyN,
  keyO,
  keyP,
  keyR,
  keyT,
  keyV,
  keyX,
  slash,
  comma,
  period,
  keyU,
  keyY,
  keyZ,
  bracketLeft,
  bracketRight,
  backslash,
  f1,
  f2,
  f3,
  f4,
  f7,
  f8,
  f10,
  f12,
  digit0,
  digit1,
  digit2,
  digit3,
  digit4,
  digit5,
  digit6,
  digit7,
  digit8,
  digit9,
  minus,
  equal,
  space,
}

/// Supported desktop platforms for default keybindings.
enum MonacoOperatingSystem { mac, windows, linux }

/// A key plus the exact modifier state it requires.
class EditorKeyChord {
  const EditorKeyChord(
    this.key, {
    this.ctrl = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  });

  final EditorKey key;
  final bool ctrl;
  final bool shift;
  final bool alt;
  final bool meta;

  @override
  bool operator ==(Object other) =>
      other is EditorKeyChord &&
      other.key == key &&
      other.ctrl == ctrl &&
      other.shift == shift &&
      other.alt == alt &&
      other.meta == meta;

  @override
  int get hashCode => Object.hash(key, ctrl, shift, alt, meta);

  @override
  String toString() {
    final List<String> parts = <String>[
      if (ctrl) 'ctrl',
      if (shift) 'shift',
      if (alt) 'alt',
      if (meta) 'meta',
      key.name,
    ];
    return parts.join('+');
  }
}

/// A binding from a chord to a command id, optionally guarded by a `when`
/// expression.
class KeybindingRule {
  const KeybindingRule(
    this.chord,
    this.commandId, {
    this.when,
    this.weight = 0,
    this.nextChord,
  });

  final EditorKeyChord chord;
  final String commandId;

  /// Monaco-style `when` expression; null means "always".
  final String? when;

  /// Higher weights win. Defaults from core commands use 0.
  final int weight;

  /// Second chord of a two-step binding (e.g. `Ctrl+K Ctrl+C`).
  final EditorKeyChord? nextChord;
}

/// Maps chords to command ids, honouring `when` expressions.
class KeybindingResolver {
  KeybindingResolver(Iterable<KeybindingRule> rules) : _entries = _index(rules);

  final List<_IndexedRule> _entries;

  static List<_IndexedRule> _index(Iterable<KeybindingRule> rules) {
    final List<_IndexedRule> indexed = <_IndexedRule>[];
    int order = 0;
    for (final KeybindingRule rule in rules) {
      indexed.add(_IndexedRule(rule, order++));
    }
    indexed.sort((_IndexedRule a, _IndexedRule b) {
      final int weight = b.rule.weight.compareTo(a.rule.weight);
      if (weight != 0) return weight;
      return a.order.compareTo(b.order);
    });
    return indexed;
  }

  /// Returns the command id for [chord], or null when no enabled rule matches.
  String? resolve(EditorKeyChord chord, [ContextKeyService? context]) {
    final ContextKeyService effective = context ?? _defaultContext();
    for (final _IndexedRule entry in _entries) {
      final KeybindingRule rule = entry.rule;
      if (rule.chord != chord) continue;
      if (rule.nextChord != null) continue;
      if (_matches(rule, effective)) return rule.commandId;
    }
    return null;
  }

  /// Whether [chord] is the first step of a multi-chord binding.
  bool startsSequence(EditorKeyChord chord, [ContextKeyService? context]) {
    final ContextKeyService effective = context ?? _defaultContext();
    int sequenceWeight = -1 << 30;
    int sequenceOrder = 1 << 30;
    bool hasSequence = false;
    for (final _IndexedRule entry in _entries) {
      final KeybindingRule rule = entry.rule;
      if (rule.chord != chord || rule.nextChord == null) continue;
      if (!_matches(rule, effective)) continue;
      hasSequence = true;
      if (rule.weight > sequenceWeight ||
          (rule.weight == sequenceWeight && entry.order < sequenceOrder)) {
        sequenceWeight = rule.weight;
        sequenceOrder = entry.order;
      }
    }
    if (!hasSequence) return false;
    // A single-chord rule that outranks the sequence wins immediately.
    for (final _IndexedRule entry in _entries) {
      final KeybindingRule rule = entry.rule;
      if (rule.chord != chord || rule.nextChord != null) continue;
      if (!_matches(rule, effective)) continue;
      if (rule.weight > sequenceWeight ||
          (rule.weight == sequenceWeight && entry.order < sequenceOrder)) {
        return false;
      }
    }
    return true;
  }

  /// Resolves a two-chord sequence, or null when no rule matches.
  String? resolveSequence(
    List<EditorKeyChord> chords, [
    ContextKeyService? context,
  ]) {
    if (chords.length != 2) return null;
    final ContextKeyService effective = context ?? _defaultContext();
    for (final _IndexedRule entry in _entries) {
      final KeybindingRule rule = entry.rule;
      if (rule.chord != chords[0] || rule.nextChord != chords[1]) continue;
      if (_matches(rule, effective)) return rule.commandId;
    }
    return null;
  }

  bool _matches(KeybindingRule rule, ContextKeyService context) {
    if (rule.when == null || rule.when!.trim().isEmpty) return true;
    try {
      return context.evaluate(rule.when);
    } on FormatException {
      // A malformed user expression must not take down keyboard handling.
      return false;
    }
  }

  static ContextKeyService _defaultContext() =>
      ContextKeyService(<String, Object?>{
        'editorTextFocus': true,
        'textInputFocus': true,
        'editorFocus': true,
        'editorReadOnly': false,
        'editorReadonly': false,
        'writable': true,
        'editorTabMovesFocus': false,
        'tabDoesNotMoveFocus': true,
        'editorColumnSelection': false,
      });

  /// All rules, for diagnostics and tests.
  List<KeybindingRule> get rules =>
      List<KeybindingRule>.unmodifiable(_entries.map((e) => e.rule));
}

class _IndexedRule {
  const _IndexedRule(this.rule, this.order);
  final KeybindingRule rule;
  final int order;
}
