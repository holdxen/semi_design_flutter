// 1:1 port of monaco-editor/src/deprecated/language/html/monaco.contribution.ts.
export '../../../languages/features/html/register.dart';

/// Re-exported module path (for replay parity with the TS side-effect import).
String deprecatedRegisterPath() =>
    '../../../languages/features/html/register';
