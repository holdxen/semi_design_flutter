// Port of the upstream test fixture `javascriptOnEnterRules`.
//
// Source: VSCode `bfbf12b35b9`
//   `src/vs/editor/test/common/modes/supports/onEnterRules.ts`
//
// Field mapping (see `OnEnterRule`'s doc comments in
// `lib/src/monaco/language/language_configuration.dart`):
//   upstream `beforeText`       -> `OnEnterRule.afterPattern`
//   upstream `afterText`        -> `OnEnterRule.beforePattern`  (absent = '')
//   upstream `previousLineText` -> `OnEnterRule.previousLineText`
// The `i` flag of the upstream literals becomes `caseSensitive: false`.
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';

/// Upstream `javascriptOnEnterRules` (10 rules).
final List<OnEnterRule> javascriptOnEnterRules = <OnEnterRule>[
  OnEnterRule(
    afterPattern: r'''^\s*\/\*\*(?!\/)([^\*]|\*(?!\/))*$''',
    beforePattern: r'''^\s*\*\/$''',
    action: OnEnterAction.indentOutdent,
    appendText: ' * ',
  ),
  OnEnterRule(
    afterPattern: r'''^\s*\/\*\*(?!\/)([^\*]|\*(?!\/))*$''',
    beforePattern: '',
    action: OnEnterAction.none,
    appendText: ' * ',
  ),
  OnEnterRule(
    afterPattern: r'''^(\t|[ ])*[ ]\*([ ]([^\*]|\*(?!\/))*)?$''',
    beforePattern: '',
    previousLineText: r'''(?=^(\s*(\/\*\*|\*)).*)(?=(?!(\s*\*\/)))''',
    action: OnEnterAction.none,
    appendText: '* ',
  ),
  OnEnterRule(
    afterPattern: r'''^(\t|[ ])*[ ]\*\/\s*$''',
    beforePattern: '',
    action: OnEnterAction.none,
    removeText: 1,
  ),
  OnEnterRule(
    afterPattern: r'''^(\t|[ ])*[ ]\*[^/]*\*\/\s*$''',
    beforePattern: '',
    action: OnEnterAction.none,
    removeText: 1,
  ),
  OnEnterRule(
    afterPattern: r'''^\s*(\bcase\s.+:|\bdefault:)$''',
    beforePattern: r'''^(?!\s*(\bcase\b|\bdefault\b))''',
    action: OnEnterAction.indent,
  ),
  OnEnterRule(
    afterPattern: r'''^\s+([^{i\s]|i(?!f\b))''',
    beforePattern: '',
    previousLineText: r'''^\s*(((else ?)?if|for|while)\s*\(.*\)\s*|else\s*)$''',
    action: OnEnterAction.outdent,
  ),
  OnEnterRule(
    afterPattern: r'''^.*\([^\)]*$''',
    beforePattern: r'''^\s*\).*$''',
    action: OnEnterAction.indentOutdent,
    appendText: '\\t',
  ),
  OnEnterRule(
    afterPattern: r'''^.*\{[^\}]*$''',
    beforePattern: r'''^\s*\}.*$''',
    action: OnEnterAction.indentOutdent,
    appendText: '\\t',
  ),
  OnEnterRule(
    afterPattern: r'''^.*\[[^\]]*$''',
    beforePattern: r'''^\s*\].*$''',
    action: OnEnterAction.indentOutdent,
    appendText: '\\t',
  ),
];
