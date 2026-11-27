// 1:1 port of monaco-editor/src/deprecated/language/typescript/monaco.contribution.ts.
export '../../../languages/features/typescript/register.dart';

/// Re-exported module path (for replay parity with the TS side-effect import).
String deprecatedRegisterPath() =>
    '../../../languages/features/typescript/register';
