// 1:1 port of monaco-editor/src/deprecated/language/json/monaco.contribution.ts.
export '../../../languages/features/json/register.dart';

/// Re-exported module path (for replay parity with the TS side-effect import).
String deprecatedRegisterPath() =>
    '../../../languages/features/json/register';
