// GENERATED FILE - DO NOT EDIT BY HAND.
//
// Generated from:
//   test/monaco/codicon/fixtures/vscode-head/codiconsLibrary.ts
//   test/monaco/codicon/fixtures/vscode-head/codicons.ts
//   test/monaco/codicon/fixtures/codicon-modifiers.css
//   assets/fonts/codicon.ttf (cmap)
// by test/monaco/codicon/tools/generate_codicon_data.dart.
//
// Name/code point source: VS Code HEAD bfbf12b35b9
// (`codiconsLibrary` + `codiconsDerived`, derived overrides applied).
// Font source: @vscode/codicons@0.0.46-51, the build VS Code HEAD copies
// into src/vs/base/browser/ui/codicons/codicon/codicon.ttf.
// Provenance and licensing: assets/fonts/README.md.
//
// HEAD: 793 identifiers, 789 names, 658 code points
// (library: 764 identifiers, derived: 32).
// Font: 659 cmap code points; 1 font-only glyph (U+ECB2).
// Renderable mapping: 789 names / 658 code points
// (90 alias groups sharing a glyph, 131 alias names).
// Unavailable in font: none (every HEAD code point has a glyph).
// Derived overrides: gitFetch, chatImport, chatExport; name collisions: chat-export, chat-import, export, git-fetch, newline, thumbsdown-filled, thumbsup-filled.

import 'package:flutter/widgets.dart' show IconData;

/// Font family registered for codicons in `pubspec.yaml`.
const String codiconFontFamily = 'codicon';

/// Package that ships the codicon font.
///
/// Flutter registers fonts declared by a dependency under
/// `packages/<package>/<family>`, so `IconData.fontPackage` must be set for
/// consuming applications (and for the package's own example app) to
/// resolve [codiconFontFamily].
const String codiconFontPackage = 'semi_design_flutter';

/// Runtime family name Flutter resolves for this package's font:
/// `packages/semi_design_flutter/codicon`.
const String codiconPackagedFontFamily = 'packages/semi_design_flutter/codicon';

/// Default codicon font size in logical pixels (upstream CSS uses 16px/1).
const double codiconDefaultSize = 16.0;

/// Complete VS Code HEAD name -> code point mapping.
///
/// Derived entries from `codiconsDerived` override library entries by
/// identifier, exactly like the upstream `Codicon` object spread. This map
/// contains all 789 HEAD names / 658 code points.
/// Every entry has a glyph in the bundled font; [codiconCodepoints]
/// mirrors this map for the renderable subset.
const Map<String, int> codiconHeadCodepoints = <String, int>{
  'account': 0xeb99,
  'activate-breakpoints': 0xea97,
  'add': 0xea60,
  'add-compact': 0xec9f,
  'add-small': 0xec7b,
  'agent': 0xec67,
  'agent-compact': 0xecc0,
  'alert': 0xea6c,
  'archive': 0xea98,
  'array': 0xea8a,
  'arrow-both': 0xea99,
  'arrow-circle-down': 0xebfc,
  'arrow-circle-left': 0xebfd,
  'arrow-circle-right': 0xebfe,
  'arrow-circle-up': 0xebff,
  'arrow-circle-up-sparkle': 0xeced,
  'arrow-down': 0xea9a,
  'arrow-left': 0xea9b,
  'arrow-right': 0xea9c,
  'arrow-small-down': 0xea9d,
  'arrow-small-left': 0xea9e,
  'arrow-small-right': 0xea9f,
  'arrow-small-up': 0xeaa0,
  'arrow-swap': 0xebcb,
  'arrow-up': 0xeaa1,
  'arrow-up-compact': 0xeceb,
  'ask': 0xec80,
  'ask-compact': 0xecc1,
  'attach': 0xec34,
  'attach-compact': 0xeca0,
  'azure': 0xebd8,
  'azure-devops': 0xebe8,
  'beaker': 0xea79,
  'beaker-compact': 0xeca1,
  'beaker-stop': 0xebe1,
  'bell': 0xeaa2,
  'bell-dot': 0xeb9a,
  'bell-slash': 0xec08,
  'bell-slash-dot': 0xec09,
  'blank': 0xec03,
  'bold': 0xeaa3,
  'book': 0xeaa4,
  'book-compact': 0xecef,
  'bookmark': 0xeaa5,
  'bracket': 0xeb0f,
  'bracket-dot': 0xebe5,
  'bracket-error': 0xebe6,
  'briefcase': 0xeaac,
  'broadcast': 0xeaad,
  'browser': 0xeaae,
  'bug': 0xeaaf,
  'build': 0xec5a,
  'calendar': 0xeab0,
  'call-incoming': 0xeb92,
  'call-outgoing': 0xeb93,
  'case-sensitive': 0xeab1,
  'chat-export': 0xec87,
  'chat-import': 0xec86,
  'chat-sparkle': 0xec4f,
  'chat-sparkle-error': 0xec56,
  'chat-sparkle-warning': 0xec55,
  'check': 0xeab2,
  'check-all': 0xebb1,
  'check-compact': 0xeca2,
  'checklist': 0xeab3,
  'checklist-compact': 0xeca3,
  'chevron-down': 0xeab4,
  'chevron-down-compact': 0xeca4,
  'chevron-left': 0xeab5,
  'chevron-left-compact': 0xeca5,
  'chevron-right': 0xeab6,
  'chevron-right-compact': 0xeca6,
  'chevron-up': 0xeab7,
  'chevron-up-compact': 0xeca7,
  'chip': 0xec19,
  'chrome-close': 0xeab8,
  'chrome-maximize': 0xeab9,
  'chrome-minimize': 0xeaba,
  'chrome-restore': 0xeabb,
  'circle': 0xeabc,
  'circle-filled': 0xea71,
  'circle-filled-compact': 0xeca8,
  'circle-large': 0xebb5,
  'circle-large-filled': 0xebb4,
  'circle-large-outline': 0xebb5,
  'circle-outline': 0xeabc,
  'circle-slash': 0xeabd,
  'circle-slash-compact': 0xec89,
  'circle-small': 0xec07,
  'circle-small-filled': 0xeb8a,
  'circle-small-filled-compact': 0xeca9,
  'circuit-board': 0xeabe,
  'claude': 0xec82,
  'clear-all': 0xeabf,
  'clippy': 0xeac0,
  'clock': 0xea82,
  'clockface': 0xec75,
  'clone': 0xea78,
  'close': 0xea76,
  'close-all': 0xeac1,
  'close-compact': 0xecaa,
  'close-dirty': 0xea71,
  'close-small': 0xecee,
  'cloud': 0xebaa,
  'cloud-compact': 0xecbf,
  'cloud-download': 0xeac2,
  'cloud-download-compact': 0xece8,
  'cloud-small': 0xec7a,
  'cloud-upload': 0xeac3,
  'cloud-upload-compact': 0xece9,
  'code': 0xeac4,
  'code-oss': 0xec2b,
  'code-review': 0xec37,
  'coffee': 0xec15,
  'collapse-all': 0xeac5,
  'collapse-all-compact': 0xecab,
  'collection': 0xec57,
  'collection-small': 0xec78,
  'color-mode': 0xeac6,
  'combine': 0xebb6,
  'comment': 0xea6b,
  'comment-add': 0xea6b,
  'comment-compact': 0xecac,
  'comment-discussion': 0xeac7,
  'comment-discussion-quote': 0xec5b,
  'comment-discussion-sparkle': 0xec54,
  'comment-draft': 0xec0e,
  'comment-unresolved': 0xec0a,
  'comment-unresolved-compact': 0xecad,
  'compare': 0xecfa,
  'compare-changes': 0xeafd,
  'compass': 0xebd5,
  'compass-active': 0xebd7,
  'compass-dot': 0xebd6,
  'console': 0xea85,
  'copilot': 0xec1e,
  'copilot-blocked': 0xec3d,
  'copilot-compact': 0xec8a,
  'copilot-dot': 0xecf2,
  'copilot-dot-compact': 0xecf3,
  'copilot-error': 0xec4d,
  'copilot-in-progress': 0xec4c,
  'copilot-large': 0xec3a,
  'copilot-not-connected': 0xec3e,
  'copilot-snooze': 0xec52,
  'copilot-success': 0xec4e,
  'copilot-unavailable': 0xec42,
  'copilot-warning': 0xec38,
  'copilot-warning-large': 0xec3b,
  'copy': 0xebcc,
  'coverage': 0xec2e,
  'credit-card': 0xeac9,
  'cursor': 0xec5c,
  'dash': 0xeacc,
  'dashboard': 0xeacd,
  'database': 0xeace,
  'debug': 0xead8,
  'debug-all': 0xebdc,
  'debug-alt': 0xeb91,
  'debug-alt-small': 0xeba8,
  'debug-breakpoint': 0xea71,
  'debug-breakpoint-conditional': 0xeaa7,
  'debug-breakpoint-conditional-disabled': 0xeaa7,
  'debug-breakpoint-conditional-unverified': 0xeaa6,
  'debug-breakpoint-data': 0xeaa9,
  'debug-breakpoint-data-disabled': 0xeaa9,
  'debug-breakpoint-data-unverified': 0xeaa8,
  'debug-breakpoint-disabled': 0xea71,
  'debug-breakpoint-function': 0xeb88,
  'debug-breakpoint-function-disabled': 0xeb88,
  'debug-breakpoint-function-unverified': 0xeb87,
  'debug-breakpoint-log': 0xeaab,
  'debug-breakpoint-log-disabled': 0xeaab,
  'debug-breakpoint-log-unverified': 0xeaaa,
  'debug-breakpoint-pending': 0xebd9,
  'debug-breakpoint-unsupported': 0xeb8c,
  'debug-breakpoint-unverified': 0xeabc,
  'debug-connected': 0xec63,
  'debug-connected-compact': 0xecae,
  'debug-console': 0xeb9b,
  'debug-continue': 0xeacf,
  'debug-continue-small': 0xebe0,
  'debug-coverage': 0xebdd,
  'debug-disconnect': 0xead0,
  'debug-disconnect-compact': 0xecaf,
  'debug-hint': 0xea71,
  'debug-line-by-line': 0xebd0,
  'debug-pause': 0xead1,
  'debug-rerun': 0xebc0,
  'debug-restart': 0xead2,
  'debug-restart-frame': 0xeb90,
  'debug-reverse-continue': 0xeb8e,
  'debug-stackframe': 0xeb8b,
  'debug-stackframe-active': 0xeb89,
  'debug-stackframe-dot': 0xeb8a,
  'debug-stackframe-focused': 0xeb8b,
  'debug-start': 0xead3,
  'debug-step-back': 0xeb8f,
  'debug-step-into': 0xead4,
  'debug-step-out': 0xead5,
  'debug-step-over': 0xead6,
  'debug-stop': 0xead7,
  'desktop-download': 0xea78,
  'developer-tools': 0xecbe,
  'device-camera': 0xeada,
  'device-camera-video': 0xead9,
  'device-desktop': 0xea7a,
  'device-mobile': 0xeadb,
  'dialog-close': 0xea76,
  'dialog-error': 0xea87,
  'dialog-info': 0xea74,
  'dialog-warning': 0xea6c,
  'diff': 0xeae1,
  'diff-added': 0xeadc,
  'diff-ignored': 0xeadd,
  'diff-modified': 0xeade,
  'diff-multiple': 0xec23,
  'diff-removed': 0xeadf,
  'diff-renamed': 0xeae0,
  'diff-sidebyside': 0xeae1,
  'diff-single': 0xec22,
  'discard': 0xeae2,
  'download': 0xec74,
  'drop-down-button': 0xeab4,
  'edit': 0xea73,
  'edit-code': 0xec68,
  'edit-compact': 0xecb0,
  'edit-session': 0xec36,
  'edit-sparkle': 0xec51,
  'editor-layout': 0xeae3,
  'ellipsis': 0xea7c,
  'empty-window': 0xeae4,
  'eraser': 0xec5d,
  'error': 0xea87,
  'error-compact': 0xec98,
  'error-small': 0xebfb,
  'exclude': 0xeae5,
  'expand-all': 0xeb95,
  'export': 0xebac,
  'extensions': 0xeae6,
  'extensions-large': 0xec48,
  'eye': 0xea70,
  'eye-closed': 0xeae7,
  'eye-unwatch': 0xea70,
  'eye-watch': 0xea70,
  'feedback': 0xeb96,
  'file': 0xea7b,
  'file-add': 0xea7f,
  'file-binary': 0xeae8,
  'file-code': 0xeae9,
  'file-directory': 0xea83,
  'file-directory-create': 0xea80,
  'file-media': 0xeaea,
  'file-media-compact': 0xecb1,
  'file-pdf': 0xeaeb,
  'file-submodule': 0xeaec,
  'file-symlink-directory': 0xeaed,
  'file-symlink-file': 0xeaee,
  'file-text': 0xec5e,
  'file-zip': 0xeaef,
  'files': 0xeaf0,
  'filter': 0xeaf1,
  'filter-filled': 0xebce,
  'fish1-happy': 0xecd4,
  'fish1-neutral': 0xecd5,
  'fish1-sad': 0xecd6,
  'fish1-very-sad': 0xecd7,
  'fish2-happy': 0xecd8,
  'fish2-neutral': 0xecd9,
  'fish2-sad': 0xecda,
  'fish2-very-sad': 0xecdb,
  'fish3-happy': 0xecdc,
  'fish3-neutral': 0xecdd,
  'fish3-sad': 0xecde,
  'fish3-very-sad': 0xecdf,
  'fish4-happy': 0xece0,
  'fish4-neutral': 0xece1,
  'fish4-sad': 0xece2,
  'fish4-very-sad': 0xece3,
  'flag': 0xec3f,
  'flame': 0xeaf2,
  'fold': 0xeaf5,
  'fold-down': 0xeaf3,
  'fold-horizontal': 0xec05,
  'fold-horizontal-filled': 0xec06,
  'fold-up': 0xeaf4,
  'fold-vertical': 0xec30,
  'fold-vertical-filled': 0xec31,
  'folder': 0xea83,
  'folder-active': 0xeaf6,
  'folder-compact': 0xec8c,
  'folder-library': 0xebdf,
  'folder-opened': 0xeaf7,
  'folder-opened-compact': 0xec8b,
  'forward': 0xec73,
  'game': 0xec17,
  'gather': 0xebb6,
  'gear': 0xeaf8,
  'gear-compact': 0xec8d,
  'gift': 0xeaf9,
  'gist': 0xeafb,
  'gist-fork': 0xea63,
  'gist-new': 0xea60,
  'gist-private': 0xea75,
  'gist-secret': 0xeafa,
  'git-branch': 0xec6f,
  'git-branch-changes': 0xec6c,
  'git-branch-checkout': 0xecfb,
  'git-branch-compact': 0xec8e,
  'git-branch-conflicts': 0xec6e,
  'git-branch-create': 0xec6f,
  'git-branch-delete': 0xec6f,
  'git-branch-staged-changes': 0xec6d,
  'git-commit': 0xeafc,
  'git-compare': 0xeafd,
  'git-fetch': 0xec1d,
  'git-fork-private': 0xea75,
  'git-merge': 0xeafe,
  'git-pull-request': 0xea64,
  'git-pull-request-abandoned': 0xea64,
  'git-pull-request-assignee': 0xeb99,
  'git-pull-request-closed': 0xebda,
  'git-pull-request-comment': 0xecc5,
  'git-pull-request-create': 0xebbc,
  'git-pull-request-done': 0xec46,
  'git-pull-request-draft': 0xebdb,
  'git-pull-request-error': 0xecc6,
  'git-pull-request-go-to-changes': 0xec0b,
  'git-pull-request-label': 0xea66,
  'git-pull-request-milestone': 0xeb20,
  'git-pull-request-new-changes': 0xec0c,
  'git-pull-request-reviewer': 0xeb96,
  'git-stash': 0xec26,
  'git-stash-apply': 0xec27,
  'git-stash-pop': 0xec28,
  'github': 0xea84,
  'github-action': 0xeaff,
  'github-alt': 0xeb00,
  'github-inverted': 0xeba1,
  'github-project': 0xec2f,
  'globe': 0xeb01,
  'go-to-editing-session': 0xec35,
  'go-to-file': 0xea94,
  'go-to-search': 0xec32,
  'google-gemini': 0xecd1,
  'grabber': 0xeb02,
  'graph': 0xeb03,
  'graph-left': 0xebad,
  'graph-line': 0xebe2,
  'graph-scatter': 0xebe3,
  'gripper': 0xeb04,
  'gripper-corner': 0xecf6,
  'group-by-ref-type': 0xeb97,
  'heart': 0xeb05,
  'heart-filled': 0xec04,
  'history': 0xea82,
  'home': 0xeb06,
  'horizontal-rule': 0xeb07,
  'hubot': 0xeb08,
  'important': 0xec9b,
  'important-compact': 0xec9c,
  'inbox': 0xeb09,
  'indent': 0xebf9,
  'index-zero': 0xec66,
  'info': 0xea74,
  'insert': 0xec11,
  'inspect': 0xebd1,
  'issue-closed': 0xeba4,
  'issue-draft': 0xebd9,
  'issue-opened': 0xea74,
  'issue-reopened': 0xeb0b,
  'issues': 0xeb0c,
  'italic': 0xeb0d,
  'jersey': 0xeb0e,
  'json': 0xeb0f,
  'kebab-horizontal': 0xea7c,
  'kebab-vertical': 0xeb10,
  'key': 0xeb11,
  'keyboard': 0xea65,
  'keyboard-tab': 0xec3c,
  'keyboard-tab-above': 0xec44,
  'keyboard-tab-below': 0xec45,
  'kimi': 0xecd2,
  'law': 0xeb12,
  'layers': 0xebd2,
  'layers-active': 0xebd4,
  'layers-dot': 0xebd3,
  'layout': 0xebeb,
  'layout-activitybar-left': 0xebec,
  'layout-activitybar-right': 0xebed,
  'layout-centered': 0xebf7,
  'layout-density-compact': 0xecf4,
  'layout-density-default': 0xecf5,
  'layout-menubar': 0xebf6,
  'layout-panel': 0xebf2,
  'layout-panel-center': 0xebef,
  'layout-panel-dock': 0xec49,
  'layout-panel-justify': 0xebf0,
  'layout-panel-left': 0xebee,
  'layout-panel-off': 0xec01,
  'layout-panel-right': 0xebf1,
  'layout-sidebar-left': 0xebf3,
  'layout-sidebar-left-dock': 0xec4a,
  'layout-sidebar-left-off': 0xec02,
  'layout-sidebar-right': 0xebf4,
  'layout-sidebar-right-dock': 0xec4b,
  'layout-sidebar-right-off': 0xec00,
  'layout-statusbar': 0xebf5,
  'library': 0xeb9c,
  'library-compact': 0xec8f,
  'light-bulb': 0xea61,
  'lightbulb': 0xea61,
  'lightbulb-autofix': 0xeb13,
  'lightbulb-compact': 0xecb3,
  'lightbulb-empty': 0xec40,
  'lightbulb-sparkle': 0xec1f,
  'lightbulb-sparkle-autofix': 0xec1f,
  'link': 0xeb15,
  'link-external': 0xeb14,
  'list-filter': 0xeb83,
  'list-flat': 0xeb84,
  'list-ordered': 0xeb16,
  'list-selection': 0xeb85,
  'list-tree': 0xeb86,
  'list-unordered': 0xeb17,
  'live-share': 0xeb18,
  'loading': 0xeb19,
  'loading-compact': 0xecb4,
  'location': 0xeb1a,
  'lock': 0xea75,
  'lock-small': 0xebe7,
  'log-in': 0xea6f,
  'log-out': 0xea6e,
  'logo-github': 0xea84,
  'magnet': 0xebae,
  'mail': 0xeb1c,
  'mail-read': 0xeb1b,
  'mail-reply': 0xea7d,
  'map': 0xec05,
  'map-filled': 0xec06,
  'map-horizontal': 0xec05,
  'map-horizontal-filled': 0xec06,
  'map-vertical': 0xec30,
  'map-vertical-filled': 0xec31,
  'mark-github': 0xea84,
  'markdown': 0xeb1d,
  'mcp': 0xec47,
  'megaphone': 0xeb1e,
  'mention': 0xeb1f,
  'menu': 0xeb94,
  'menu-selection': 0xeab2,
  'menu-submenu': 0xeab6,
  'menubar-more': 0xea7c,
  'merge': 0xebab,
  'merge-into': 0xec6b,
  'metered-connection': 0xecf7,
  'mic': 0xec12,
  'mic-compact': 0xecea,
  'mic-download': 0xeccd,
  'mic-download-compact': 0xecce,
  'mic-filled': 0xec1c,
  'mic-off': 0xecf0,
  'mic-off-compact': 0xecf1,
  'microscope': 0xea79,
  'microsoft': 0xecd3,
  'milestone': 0xeb20,
  'mirror': 0xea69,
  'mirror-private': 0xea75,
  'mirror-public': 0xea69,
  'more': 0xea7c,
  'mortar-board': 0xeb21,
  'move': 0xeb22,
  'multiple-windows': 0xeb23,
  'music': 0xec1b,
  'mute': 0xeb24,
  'new-collection': 0xec58,
  'new-file': 0xea7f,
  'new-folder': 0xea80,
  'new-session': 0xec84,
  'newline': 0xebea,
  'no-newline': 0xeb25,
  'note': 0xeb26,
  'notebook': 0xebaf,
  'notebook-template': 0xebbf,
  'octoface': 0xeb27,
  'open-in-product': 0xec65,
  'open-in-window': 0xec83,
  'open-preview': 0xeb28,
  'openai': 0xec81,
  'organization': 0xea7e,
  'organization-filled': 0xea7e,
  'organization-outline': 0xea7e,
  'output': 0xeb9d,
  'package': 0xeb29,
  'paintcan': 0xeb2a,
  'pass': 0xeba4,
  'pass-compact': 0xec9a,
  'pass-filled': 0xebb3,
  'pass-filled-compact': 0xecb5,
  'pencil': 0xea73,
  'percentage': 0xec33,
  'person': 0xea67,
  'person-add': 0xebcd,
  'person-filled': 0xea67,
  'person-follow': 0xea67,
  'person-outline': 0xea67,
  'person-voice': 0xece4,
  'person-voice-compact': 0xece5,
  'person-voice-filled': 0xece6,
  'person-voice-filled-compact': 0xece7,
  'piano': 0xec1a,
  'pie-chart': 0xebe4,
  'pin': 0xeb2b,
  'pinned': 0xeba0,
  'pinned-dirty': 0xebb2,
  'play': 0xeb2c,
  'play-circle': 0xeba6,
  'plug': 0xeb2d,
  'plus': 0xea60,
  'preserve-case': 0xeb2e,
  'preview': 0xeb2f,
  'primitive-dot': 0xea71,
  'primitive-square': 0xea72,
  'project': 0xeb30,
  'project-compact': 0xecb6,
  'pulse': 0xeb31,
  'python': 0xec39,
  'question': 0xeb32,
  'quick-input-back': 0xea9b,
  'quote': 0xeb33,
  'quotes': 0xec60,
  'radio-tower': 0xeb34,
  'reactions': 0xeb35,
  'record': 0xeba7,
  'record-keys': 0xea65,
  'record-keys-compact': 0xec90,
  'record-small': 0xebfa,
  'redo': 0xebb0,
  'references': 0xeb36,
  'refresh': 0xeb37,
  'refresh-compact': 0xecb7,
  'regex': 0xeb38,
  'remote': 0xeb3a,
  'remote-compact': 0xec91,
  'remote-explorer': 0xeb39,
  'remove': 0xeb3b,
  'remove-close': 0xea76,
  'remove-small': 0xec7c,
  'rename': 0xec61,
  'repl': 0xea85,
  'replace': 0xeb3d,
  'replace-all': 0xeb3c,
  'reply': 0xea7d,
  'repo': 0xea62,
  'repo-clone': 0xeb3e,
  'repo-compact': 0xec93,
  'repo-create': 0xea60,
  'repo-delete': 0xea62,
  'repo-fetch': 0xec1d,
  'repo-force-push': 0xeb3f,
  'repo-forked': 0xea63,
  'repo-forked-compact': 0xec92,
  'repo-pinned': 0xec43,
  'repo-pull': 0xeb40,
  'repo-push': 0xeb41,
  'repo-selected': 0xec69,
  'repo-sync': 0xea77,
  'report': 0xeb42,
  'report-question': 0xecf8,
  'request-changes': 0xeb43,
  'right-panel-hide': 0xecc7,
  'right-panel-show': 0xecc8,
  'robot': 0xec20,
  'rocket': 0xeb44,
  'rocket-compact': 0xec9d,
  'root-folder': 0xeb46,
  'root-folder-opened': 0xeb45,
  'rss': 0xeb47,
  'ruby': 0xeb48,
  'run': 0xeb2c,
  'run-above': 0xebbd,
  'run-all': 0xeb9e,
  'run-all-coverage': 0xec2d,
  'run-below': 0xebbe,
  'run-compact': 0xecc4,
  'run-coverage': 0xec2c,
  'run-errors': 0xebde,
  'run-with-deps': 0xec62,
  'save': 0xeb4b,
  'save-all': 0xeb49,
  'save-as': 0xeb4a,
  'screen-cut': 0xec7f,
  'screen-full': 0xeb4c,
  'screen-normal': 0xeb4d,
  'scrollbar-button-down': 0xeb6e,
  'scrollbar-button-left': 0xeb6f,
  'scrollbar-button-right': 0xeb70,
  'scrollbar-button-up': 0xeb71,
  'search': 0xea6d,
  'search-compact': 0xecb8,
  'search-fuzzy': 0xec0d,
  'search-large': 0xec70,
  'search-save': 0xea6d,
  'search-sparkle': 0xec50,
  'search-stop': 0xeb4e,
  'selection': 0xeb85,
  'send': 0xec0f,
  'send-to-remote-agent': 0xec53,
  'server': 0xeb50,
  'server-environment': 0xeba3,
  'server-process': 0xeba2,
  'session-in-progress': 0xec77,
  'session-in-progress-compact': 0xecb9,
  'settings': 0xeb52,
  'settings-compact': 0xecc2,
  'settings-gear': 0xeb51,
  'share': 0xec25,
  'share-window': 0xec88,
  'shield': 0xeb53,
  'shield-compact': 0xec94,
  'sign-in': 0xea6f,
  'sign-out': 0xea6e,
  'skip': 0xec6a,
  'smiley': 0xeb54,
  'snake': 0xec16,
  'sort-percentage': 0xec33,
  'sort-precedence': 0xeb55,
  'source-control': 0xea68,
  'sparkle': 0xec10,
  'sparkle-compact': 0xec95,
  'sparkle-filled': 0xec21,
  'split-horizontal': 0xeb56,
  'split-vertical': 0xeb57,
  'squirrel': 0xeb58,
  'star': 0xea6a,
  'star-add': 0xea6a,
  'star-delete': 0xea6a,
  'star-empty': 0xea6a,
  'star-full': 0xeb59,
  'star-half': 0xeb5a,
  'stop': 0xea87,
  'stop-circle': 0xeba5,
  'strikethrough': 0xec64,
  'surround-with': 0xec24,
  'symbol-array': 0xea8a,
  'symbol-boolean': 0xea8f,
  'symbol-class': 0xeb5b,
  'symbol-color': 0xeb5c,
  'symbol-color-compact': 0xec96,
  'symbol-constant': 0xeb5d,
  'symbol-constructor': 0xea8c,
  'symbol-customcolor': 0xeb5c,
  'symbol-enum': 0xea95,
  'symbol-enum-member': 0xeb5e,
  'symbol-event': 0xea86,
  'symbol-field': 0xeb5f,
  'symbol-file': 0xeb60,
  'symbol-folder': 0xea83,
  'symbol-function': 0xea8c,
  'symbol-interface': 0xeb61,
  'symbol-key': 0xea93,
  'symbol-keyword': 0xeb62,
  'symbol-method': 0xea8c,
  'symbol-method-arrow': 0xec41,
  'symbol-misc': 0xeb63,
  'symbol-module': 0xea8b,
  'symbol-namespace': 0xea8b,
  'symbol-null': 0xea8f,
  'symbol-number': 0xea90,
  'symbol-numeric': 0xea90,
  'symbol-object': 0xea8b,
  'symbol-operator': 0xeb64,
  'symbol-package': 0xea8b,
  'symbol-parameter': 0xea92,
  'symbol-property': 0xeb65,
  'symbol-reference': 0xea94,
  'symbol-ruler': 0xea96,
  'symbol-snippet': 0xeb66,
  'symbol-string': 0xeb8d,
  'symbol-struct': 0xea91,
  'symbol-structure': 0xea91,
  'symbol-text': 0xea93,
  'symbol-type-parameter': 0xea92,
  'symbol-unit': 0xea96,
  'symbol-value': 0xea95,
  'symbol-variable': 0xea88,
  'sync': 0xea77,
  'sync-compact': 0xecba,
  'sync-ignored': 0xeb9f,
  'table': 0xebb7,
  'tag': 0xea66,
  'tag-add': 0xea66,
  'tag-remove': 0xea66,
  'target': 0xebf8,
  'tasklist': 0xeb67,
  'telescope': 0xeb68,
  'terminal': 0xea85,
  'terminal-bash': 0xebca,
  'terminal-cmd': 0xebc4,
  'terminal-compact': 0xecbb,
  'terminal-debian': 0xebc5,
  'terminal-decoration-error': 0xebfb,
  'terminal-decoration-incomplete': 0xeabc,
  'terminal-decoration-mark': 0xeb8a,
  'terminal-decoration-success': 0xea71,
  'terminal-git-bash': 0xec71,
  'terminal-linux': 0xebc6,
  'terminal-powershell': 0xebc7,
  'terminal-secure': 0xec85,
  'terminal-tmux': 0xebc8,
  'terminal-ubuntu': 0xebc9,
  'text-size': 0xeb69,
  'thinking': 0xec59,
  'three-bars': 0xeb6a,
  'thumbsdown': 0xeb6b,
  'thumbsdown-filled': 0xec13,
  'thumbsup': 0xeb6c,
  'thumbsup-filled': 0xec14,
  'toolbar-more': 0xea7c,
  'tools': 0xeb6d,
  'trash': 0xea81,
  'trashcan': 0xea81,
  'tree-filter-clear': 0xea76,
  'tree-filter-on-type-off': 0xeb85,
  'tree-filter-on-type-on': 0xeb83,
  'tree-item-expanded': 0xeab4,
  'tree-item-loading': 0xeb19,
  'triangle-down': 0xeb6e,
  'triangle-left': 0xeb6f,
  'triangle-right': 0xeb70,
  'triangle-up': 0xeb71,
  'trophy': 0xecf9,
  'twitter': 0xeb72,
  'type-hierarchy': 0xebb9,
  'type-hierarchy-sub': 0xebba,
  'type-hierarchy-super': 0xebbb,
  'unarchive': 0xec76,
  'unfold': 0xeb73,
  'ungroup-by-ref-type': 0xeb98,
  'unlock': 0xeb74,
  'unmute': 0xeb75,
  'unpin': 0xec9e,
  'unverified': 0xeb76,
  'variable': 0xea88,
  'variable-group': 0xebb8,
  'verified': 0xeb77,
  'verified-filled': 0xebe9,
  'versions': 0xeb78,
  'vm': 0xea7a,
  'vm-active': 0xeb79,
  'vm-compact': 0xecc3,
  'vm-connect': 0xeba9,
  'vm-outline': 0xeb7a,
  'vm-pending': 0xecbc,
  'vm-running': 0xeb7b,
  'vm-small': 0xec79,
  'voice-mode': 0xeccb,
  'voice-mode-compact': 0xeccc,
  'voice-mode-download': 0xeccf,
  'voice-mode-download-compact': 0xecd0,
  'vr': 0xec18,
  'vscode': 0xec29,
  'vscode-insiders': 0xec2a,
  'vscode-insiders-outline': 0xecc9,
  'vscode-outline': 0xecca,
  'wand': 0xebcf,
  'warning': 0xea6c,
  'warning-compact': 0xec99,
  'watch': 0xeb7c,
  'whitespace': 0xeb7d,
  'whole-word': 0xeb7e,
  'window': 0xeb7f,
  'window-active': 0xec72,
  'window-compact': 0xec97,
  'word-wrap': 0xeb80,
  'workspace-trusted': 0xebc1,
  'workspace-unknown': 0xebc3,
  'workspace-unspecified': 0xebc3,
  'workspace-untrusted': 0xebc2,
  'worktree': 0xec7e,
  'worktree-compact': 0xecbd,
  'worktree-small': 0xec7d,
  'wrench': 0xeb65,
  'wrench-subaction': 0xeb65,
  'x': 0xea76,
  'xai': 0xecec,
  'zap': 0xea86,
  'zoom-in': 0xeb81,
  'zoom-out': 0xeb82,
};

/// Renderable icon name -> code point for the bundled font, in alphabetical
/// order.
///
/// Only VS Code HEAD names whose code point has a real glyph in
/// `assets/fonts/codicon.ttf` are included (789 names / 658 unique
/// code points), so no value in this map can render as tofu.
///
/// Alias names that share a glyph appear as separate entries with the same
/// code point (for example `add`, `plus`, `gist-new` and `repo-create`).
/// Every VS Code HEAD name is present here (nothing is omitted).
const Map<String, int> codiconCodepoints = <String, int>{
  'account': 0xeb99,
  'activate-breakpoints': 0xea97,
  'add': 0xea60,
  'add-compact': 0xec9f,
  'add-small': 0xec7b,
  'agent': 0xec67,
  'agent-compact': 0xecc0,
  'alert': 0xea6c,
  'archive': 0xea98,
  'array': 0xea8a,
  'arrow-both': 0xea99,
  'arrow-circle-down': 0xebfc,
  'arrow-circle-left': 0xebfd,
  'arrow-circle-right': 0xebfe,
  'arrow-circle-up': 0xebff,
  'arrow-circle-up-sparkle': 0xeced,
  'arrow-down': 0xea9a,
  'arrow-left': 0xea9b,
  'arrow-right': 0xea9c,
  'arrow-small-down': 0xea9d,
  'arrow-small-left': 0xea9e,
  'arrow-small-right': 0xea9f,
  'arrow-small-up': 0xeaa0,
  'arrow-swap': 0xebcb,
  'arrow-up': 0xeaa1,
  'arrow-up-compact': 0xeceb,
  'ask': 0xec80,
  'ask-compact': 0xecc1,
  'attach': 0xec34,
  'attach-compact': 0xeca0,
  'azure': 0xebd8,
  'azure-devops': 0xebe8,
  'beaker': 0xea79,
  'beaker-compact': 0xeca1,
  'beaker-stop': 0xebe1,
  'bell': 0xeaa2,
  'bell-dot': 0xeb9a,
  'bell-slash': 0xec08,
  'bell-slash-dot': 0xec09,
  'blank': 0xec03,
  'bold': 0xeaa3,
  'book': 0xeaa4,
  'book-compact': 0xecef,
  'bookmark': 0xeaa5,
  'bracket': 0xeb0f,
  'bracket-dot': 0xebe5,
  'bracket-error': 0xebe6,
  'briefcase': 0xeaac,
  'broadcast': 0xeaad,
  'browser': 0xeaae,
  'bug': 0xeaaf,
  'build': 0xec5a,
  'calendar': 0xeab0,
  'call-incoming': 0xeb92,
  'call-outgoing': 0xeb93,
  'case-sensitive': 0xeab1,
  'chat-export': 0xec87,
  'chat-import': 0xec86,
  'chat-sparkle': 0xec4f,
  'chat-sparkle-error': 0xec56,
  'chat-sparkle-warning': 0xec55,
  'check': 0xeab2,
  'check-all': 0xebb1,
  'check-compact': 0xeca2,
  'checklist': 0xeab3,
  'checklist-compact': 0xeca3,
  'chevron-down': 0xeab4,
  'chevron-down-compact': 0xeca4,
  'chevron-left': 0xeab5,
  'chevron-left-compact': 0xeca5,
  'chevron-right': 0xeab6,
  'chevron-right-compact': 0xeca6,
  'chevron-up': 0xeab7,
  'chevron-up-compact': 0xeca7,
  'chip': 0xec19,
  'chrome-close': 0xeab8,
  'chrome-maximize': 0xeab9,
  'chrome-minimize': 0xeaba,
  'chrome-restore': 0xeabb,
  'circle': 0xeabc,
  'circle-filled': 0xea71,
  'circle-filled-compact': 0xeca8,
  'circle-large': 0xebb5,
  'circle-large-filled': 0xebb4,
  'circle-large-outline': 0xebb5,
  'circle-outline': 0xeabc,
  'circle-slash': 0xeabd,
  'circle-slash-compact': 0xec89,
  'circle-small': 0xec07,
  'circle-small-filled': 0xeb8a,
  'circle-small-filled-compact': 0xeca9,
  'circuit-board': 0xeabe,
  'claude': 0xec82,
  'clear-all': 0xeabf,
  'clippy': 0xeac0,
  'clock': 0xea82,
  'clockface': 0xec75,
  'clone': 0xea78,
  'close': 0xea76,
  'close-all': 0xeac1,
  'close-compact': 0xecaa,
  'close-dirty': 0xea71,
  'close-small': 0xecee,
  'cloud': 0xebaa,
  'cloud-compact': 0xecbf,
  'cloud-download': 0xeac2,
  'cloud-download-compact': 0xece8,
  'cloud-small': 0xec7a,
  'cloud-upload': 0xeac3,
  'cloud-upload-compact': 0xece9,
  'code': 0xeac4,
  'code-oss': 0xec2b,
  'code-review': 0xec37,
  'coffee': 0xec15,
  'collapse-all': 0xeac5,
  'collapse-all-compact': 0xecab,
  'collection': 0xec57,
  'collection-small': 0xec78,
  'color-mode': 0xeac6,
  'combine': 0xebb6,
  'comment': 0xea6b,
  'comment-add': 0xea6b,
  'comment-compact': 0xecac,
  'comment-discussion': 0xeac7,
  'comment-discussion-quote': 0xec5b,
  'comment-discussion-sparkle': 0xec54,
  'comment-draft': 0xec0e,
  'comment-unresolved': 0xec0a,
  'comment-unresolved-compact': 0xecad,
  'compare': 0xecfa,
  'compare-changes': 0xeafd,
  'compass': 0xebd5,
  'compass-active': 0xebd7,
  'compass-dot': 0xebd6,
  'console': 0xea85,
  'copilot': 0xec1e,
  'copilot-blocked': 0xec3d,
  'copilot-compact': 0xec8a,
  'copilot-dot': 0xecf2,
  'copilot-dot-compact': 0xecf3,
  'copilot-error': 0xec4d,
  'copilot-in-progress': 0xec4c,
  'copilot-large': 0xec3a,
  'copilot-not-connected': 0xec3e,
  'copilot-snooze': 0xec52,
  'copilot-success': 0xec4e,
  'copilot-unavailable': 0xec42,
  'copilot-warning': 0xec38,
  'copilot-warning-large': 0xec3b,
  'copy': 0xebcc,
  'coverage': 0xec2e,
  'credit-card': 0xeac9,
  'cursor': 0xec5c,
  'dash': 0xeacc,
  'dashboard': 0xeacd,
  'database': 0xeace,
  'debug': 0xead8,
  'debug-all': 0xebdc,
  'debug-alt': 0xeb91,
  'debug-alt-small': 0xeba8,
  'debug-breakpoint': 0xea71,
  'debug-breakpoint-conditional': 0xeaa7,
  'debug-breakpoint-conditional-disabled': 0xeaa7,
  'debug-breakpoint-conditional-unverified': 0xeaa6,
  'debug-breakpoint-data': 0xeaa9,
  'debug-breakpoint-data-disabled': 0xeaa9,
  'debug-breakpoint-data-unverified': 0xeaa8,
  'debug-breakpoint-disabled': 0xea71,
  'debug-breakpoint-function': 0xeb88,
  'debug-breakpoint-function-disabled': 0xeb88,
  'debug-breakpoint-function-unverified': 0xeb87,
  'debug-breakpoint-log': 0xeaab,
  'debug-breakpoint-log-disabled': 0xeaab,
  'debug-breakpoint-log-unverified': 0xeaaa,
  'debug-breakpoint-pending': 0xebd9,
  'debug-breakpoint-unsupported': 0xeb8c,
  'debug-breakpoint-unverified': 0xeabc,
  'debug-connected': 0xec63,
  'debug-connected-compact': 0xecae,
  'debug-console': 0xeb9b,
  'debug-continue': 0xeacf,
  'debug-continue-small': 0xebe0,
  'debug-coverage': 0xebdd,
  'debug-disconnect': 0xead0,
  'debug-disconnect-compact': 0xecaf,
  'debug-hint': 0xea71,
  'debug-line-by-line': 0xebd0,
  'debug-pause': 0xead1,
  'debug-rerun': 0xebc0,
  'debug-restart': 0xead2,
  'debug-restart-frame': 0xeb90,
  'debug-reverse-continue': 0xeb8e,
  'debug-stackframe': 0xeb8b,
  'debug-stackframe-active': 0xeb89,
  'debug-stackframe-dot': 0xeb8a,
  'debug-stackframe-focused': 0xeb8b,
  'debug-start': 0xead3,
  'debug-step-back': 0xeb8f,
  'debug-step-into': 0xead4,
  'debug-step-out': 0xead5,
  'debug-step-over': 0xead6,
  'debug-stop': 0xead7,
  'desktop-download': 0xea78,
  'developer-tools': 0xecbe,
  'device-camera': 0xeada,
  'device-camera-video': 0xead9,
  'device-desktop': 0xea7a,
  'device-mobile': 0xeadb,
  'dialog-close': 0xea76,
  'dialog-error': 0xea87,
  'dialog-info': 0xea74,
  'dialog-warning': 0xea6c,
  'diff': 0xeae1,
  'diff-added': 0xeadc,
  'diff-ignored': 0xeadd,
  'diff-modified': 0xeade,
  'diff-multiple': 0xec23,
  'diff-removed': 0xeadf,
  'diff-renamed': 0xeae0,
  'diff-sidebyside': 0xeae1,
  'diff-single': 0xec22,
  'discard': 0xeae2,
  'download': 0xec74,
  'drop-down-button': 0xeab4,
  'edit': 0xea73,
  'edit-code': 0xec68,
  'edit-compact': 0xecb0,
  'edit-session': 0xec36,
  'edit-sparkle': 0xec51,
  'editor-layout': 0xeae3,
  'ellipsis': 0xea7c,
  'empty-window': 0xeae4,
  'eraser': 0xec5d,
  'error': 0xea87,
  'error-compact': 0xec98,
  'error-small': 0xebfb,
  'exclude': 0xeae5,
  'expand-all': 0xeb95,
  'export': 0xebac,
  'extensions': 0xeae6,
  'extensions-large': 0xec48,
  'eye': 0xea70,
  'eye-closed': 0xeae7,
  'eye-unwatch': 0xea70,
  'eye-watch': 0xea70,
  'feedback': 0xeb96,
  'file': 0xea7b,
  'file-add': 0xea7f,
  'file-binary': 0xeae8,
  'file-code': 0xeae9,
  'file-directory': 0xea83,
  'file-directory-create': 0xea80,
  'file-media': 0xeaea,
  'file-media-compact': 0xecb1,
  'file-pdf': 0xeaeb,
  'file-submodule': 0xeaec,
  'file-symlink-directory': 0xeaed,
  'file-symlink-file': 0xeaee,
  'file-text': 0xec5e,
  'file-zip': 0xeaef,
  'files': 0xeaf0,
  'filter': 0xeaf1,
  'filter-filled': 0xebce,
  'fish1-happy': 0xecd4,
  'fish1-neutral': 0xecd5,
  'fish1-sad': 0xecd6,
  'fish1-very-sad': 0xecd7,
  'fish2-happy': 0xecd8,
  'fish2-neutral': 0xecd9,
  'fish2-sad': 0xecda,
  'fish2-very-sad': 0xecdb,
  'fish3-happy': 0xecdc,
  'fish3-neutral': 0xecdd,
  'fish3-sad': 0xecde,
  'fish3-very-sad': 0xecdf,
  'fish4-happy': 0xece0,
  'fish4-neutral': 0xece1,
  'fish4-sad': 0xece2,
  'fish4-very-sad': 0xece3,
  'flag': 0xec3f,
  'flame': 0xeaf2,
  'fold': 0xeaf5,
  'fold-down': 0xeaf3,
  'fold-horizontal': 0xec05,
  'fold-horizontal-filled': 0xec06,
  'fold-up': 0xeaf4,
  'fold-vertical': 0xec30,
  'fold-vertical-filled': 0xec31,
  'folder': 0xea83,
  'folder-active': 0xeaf6,
  'folder-compact': 0xec8c,
  'folder-library': 0xebdf,
  'folder-opened': 0xeaf7,
  'folder-opened-compact': 0xec8b,
  'forward': 0xec73,
  'game': 0xec17,
  'gather': 0xebb6,
  'gear': 0xeaf8,
  'gear-compact': 0xec8d,
  'gift': 0xeaf9,
  'gist': 0xeafb,
  'gist-fork': 0xea63,
  'gist-new': 0xea60,
  'gist-private': 0xea75,
  'gist-secret': 0xeafa,
  'git-branch': 0xec6f,
  'git-branch-changes': 0xec6c,
  'git-branch-checkout': 0xecfb,
  'git-branch-compact': 0xec8e,
  'git-branch-conflicts': 0xec6e,
  'git-branch-create': 0xec6f,
  'git-branch-delete': 0xec6f,
  'git-branch-staged-changes': 0xec6d,
  'git-commit': 0xeafc,
  'git-compare': 0xeafd,
  'git-fetch': 0xec1d,
  'git-fork-private': 0xea75,
  'git-merge': 0xeafe,
  'git-pull-request': 0xea64,
  'git-pull-request-abandoned': 0xea64,
  'git-pull-request-assignee': 0xeb99,
  'git-pull-request-closed': 0xebda,
  'git-pull-request-comment': 0xecc5,
  'git-pull-request-create': 0xebbc,
  'git-pull-request-done': 0xec46,
  'git-pull-request-draft': 0xebdb,
  'git-pull-request-error': 0xecc6,
  'git-pull-request-go-to-changes': 0xec0b,
  'git-pull-request-label': 0xea66,
  'git-pull-request-milestone': 0xeb20,
  'git-pull-request-new-changes': 0xec0c,
  'git-pull-request-reviewer': 0xeb96,
  'git-stash': 0xec26,
  'git-stash-apply': 0xec27,
  'git-stash-pop': 0xec28,
  'github': 0xea84,
  'github-action': 0xeaff,
  'github-alt': 0xeb00,
  'github-inverted': 0xeba1,
  'github-project': 0xec2f,
  'globe': 0xeb01,
  'go-to-editing-session': 0xec35,
  'go-to-file': 0xea94,
  'go-to-search': 0xec32,
  'google-gemini': 0xecd1,
  'grabber': 0xeb02,
  'graph': 0xeb03,
  'graph-left': 0xebad,
  'graph-line': 0xebe2,
  'graph-scatter': 0xebe3,
  'gripper': 0xeb04,
  'gripper-corner': 0xecf6,
  'group-by-ref-type': 0xeb97,
  'heart': 0xeb05,
  'heart-filled': 0xec04,
  'history': 0xea82,
  'home': 0xeb06,
  'horizontal-rule': 0xeb07,
  'hubot': 0xeb08,
  'important': 0xec9b,
  'important-compact': 0xec9c,
  'inbox': 0xeb09,
  'indent': 0xebf9,
  'index-zero': 0xec66,
  'info': 0xea74,
  'insert': 0xec11,
  'inspect': 0xebd1,
  'issue-closed': 0xeba4,
  'issue-draft': 0xebd9,
  'issue-opened': 0xea74,
  'issue-reopened': 0xeb0b,
  'issues': 0xeb0c,
  'italic': 0xeb0d,
  'jersey': 0xeb0e,
  'json': 0xeb0f,
  'kebab-horizontal': 0xea7c,
  'kebab-vertical': 0xeb10,
  'key': 0xeb11,
  'keyboard': 0xea65,
  'keyboard-tab': 0xec3c,
  'keyboard-tab-above': 0xec44,
  'keyboard-tab-below': 0xec45,
  'kimi': 0xecd2,
  'law': 0xeb12,
  'layers': 0xebd2,
  'layers-active': 0xebd4,
  'layers-dot': 0xebd3,
  'layout': 0xebeb,
  'layout-activitybar-left': 0xebec,
  'layout-activitybar-right': 0xebed,
  'layout-centered': 0xebf7,
  'layout-density-compact': 0xecf4,
  'layout-density-default': 0xecf5,
  'layout-menubar': 0xebf6,
  'layout-panel': 0xebf2,
  'layout-panel-center': 0xebef,
  'layout-panel-dock': 0xec49,
  'layout-panel-justify': 0xebf0,
  'layout-panel-left': 0xebee,
  'layout-panel-off': 0xec01,
  'layout-panel-right': 0xebf1,
  'layout-sidebar-left': 0xebf3,
  'layout-sidebar-left-dock': 0xec4a,
  'layout-sidebar-left-off': 0xec02,
  'layout-sidebar-right': 0xebf4,
  'layout-sidebar-right-dock': 0xec4b,
  'layout-sidebar-right-off': 0xec00,
  'layout-statusbar': 0xebf5,
  'library': 0xeb9c,
  'library-compact': 0xec8f,
  'light-bulb': 0xea61,
  'lightbulb': 0xea61,
  'lightbulb-autofix': 0xeb13,
  'lightbulb-compact': 0xecb3,
  'lightbulb-empty': 0xec40,
  'lightbulb-sparkle': 0xec1f,
  'lightbulb-sparkle-autofix': 0xec1f,
  'link': 0xeb15,
  'link-external': 0xeb14,
  'list-filter': 0xeb83,
  'list-flat': 0xeb84,
  'list-ordered': 0xeb16,
  'list-selection': 0xeb85,
  'list-tree': 0xeb86,
  'list-unordered': 0xeb17,
  'live-share': 0xeb18,
  'loading': 0xeb19,
  'loading-compact': 0xecb4,
  'location': 0xeb1a,
  'lock': 0xea75,
  'lock-small': 0xebe7,
  'log-in': 0xea6f,
  'log-out': 0xea6e,
  'logo-github': 0xea84,
  'magnet': 0xebae,
  'mail': 0xeb1c,
  'mail-read': 0xeb1b,
  'mail-reply': 0xea7d,
  'map': 0xec05,
  'map-filled': 0xec06,
  'map-horizontal': 0xec05,
  'map-horizontal-filled': 0xec06,
  'map-vertical': 0xec30,
  'map-vertical-filled': 0xec31,
  'mark-github': 0xea84,
  'markdown': 0xeb1d,
  'mcp': 0xec47,
  'megaphone': 0xeb1e,
  'mention': 0xeb1f,
  'menu': 0xeb94,
  'menu-selection': 0xeab2,
  'menu-submenu': 0xeab6,
  'menubar-more': 0xea7c,
  'merge': 0xebab,
  'merge-into': 0xec6b,
  'metered-connection': 0xecf7,
  'mic': 0xec12,
  'mic-compact': 0xecea,
  'mic-download': 0xeccd,
  'mic-download-compact': 0xecce,
  'mic-filled': 0xec1c,
  'mic-off': 0xecf0,
  'mic-off-compact': 0xecf1,
  'microscope': 0xea79,
  'microsoft': 0xecd3,
  'milestone': 0xeb20,
  'mirror': 0xea69,
  'mirror-private': 0xea75,
  'mirror-public': 0xea69,
  'more': 0xea7c,
  'mortar-board': 0xeb21,
  'move': 0xeb22,
  'multiple-windows': 0xeb23,
  'music': 0xec1b,
  'mute': 0xeb24,
  'new-collection': 0xec58,
  'new-file': 0xea7f,
  'new-folder': 0xea80,
  'new-session': 0xec84,
  'newline': 0xebea,
  'no-newline': 0xeb25,
  'note': 0xeb26,
  'notebook': 0xebaf,
  'notebook-template': 0xebbf,
  'octoface': 0xeb27,
  'open-in-product': 0xec65,
  'open-in-window': 0xec83,
  'open-preview': 0xeb28,
  'openai': 0xec81,
  'organization': 0xea7e,
  'organization-filled': 0xea7e,
  'organization-outline': 0xea7e,
  'output': 0xeb9d,
  'package': 0xeb29,
  'paintcan': 0xeb2a,
  'pass': 0xeba4,
  'pass-compact': 0xec9a,
  'pass-filled': 0xebb3,
  'pass-filled-compact': 0xecb5,
  'pencil': 0xea73,
  'percentage': 0xec33,
  'person': 0xea67,
  'person-add': 0xebcd,
  'person-filled': 0xea67,
  'person-follow': 0xea67,
  'person-outline': 0xea67,
  'person-voice': 0xece4,
  'person-voice-compact': 0xece5,
  'person-voice-filled': 0xece6,
  'person-voice-filled-compact': 0xece7,
  'piano': 0xec1a,
  'pie-chart': 0xebe4,
  'pin': 0xeb2b,
  'pinned': 0xeba0,
  'pinned-dirty': 0xebb2,
  'play': 0xeb2c,
  'play-circle': 0xeba6,
  'plug': 0xeb2d,
  'plus': 0xea60,
  'preserve-case': 0xeb2e,
  'preview': 0xeb2f,
  'primitive-dot': 0xea71,
  'primitive-square': 0xea72,
  'project': 0xeb30,
  'project-compact': 0xecb6,
  'pulse': 0xeb31,
  'python': 0xec39,
  'question': 0xeb32,
  'quick-input-back': 0xea9b,
  'quote': 0xeb33,
  'quotes': 0xec60,
  'radio-tower': 0xeb34,
  'reactions': 0xeb35,
  'record': 0xeba7,
  'record-keys': 0xea65,
  'record-keys-compact': 0xec90,
  'record-small': 0xebfa,
  'redo': 0xebb0,
  'references': 0xeb36,
  'refresh': 0xeb37,
  'refresh-compact': 0xecb7,
  'regex': 0xeb38,
  'remote': 0xeb3a,
  'remote-compact': 0xec91,
  'remote-explorer': 0xeb39,
  'remove': 0xeb3b,
  'remove-close': 0xea76,
  'remove-small': 0xec7c,
  'rename': 0xec61,
  'repl': 0xea85,
  'replace': 0xeb3d,
  'replace-all': 0xeb3c,
  'reply': 0xea7d,
  'repo': 0xea62,
  'repo-clone': 0xeb3e,
  'repo-compact': 0xec93,
  'repo-create': 0xea60,
  'repo-delete': 0xea62,
  'repo-fetch': 0xec1d,
  'repo-force-push': 0xeb3f,
  'repo-forked': 0xea63,
  'repo-forked-compact': 0xec92,
  'repo-pinned': 0xec43,
  'repo-pull': 0xeb40,
  'repo-push': 0xeb41,
  'repo-selected': 0xec69,
  'repo-sync': 0xea77,
  'report': 0xeb42,
  'report-question': 0xecf8,
  'request-changes': 0xeb43,
  'right-panel-hide': 0xecc7,
  'right-panel-show': 0xecc8,
  'robot': 0xec20,
  'rocket': 0xeb44,
  'rocket-compact': 0xec9d,
  'root-folder': 0xeb46,
  'root-folder-opened': 0xeb45,
  'rss': 0xeb47,
  'ruby': 0xeb48,
  'run': 0xeb2c,
  'run-above': 0xebbd,
  'run-all': 0xeb9e,
  'run-all-coverage': 0xec2d,
  'run-below': 0xebbe,
  'run-compact': 0xecc4,
  'run-coverage': 0xec2c,
  'run-errors': 0xebde,
  'run-with-deps': 0xec62,
  'save': 0xeb4b,
  'save-all': 0xeb49,
  'save-as': 0xeb4a,
  'screen-cut': 0xec7f,
  'screen-full': 0xeb4c,
  'screen-normal': 0xeb4d,
  'scrollbar-button-down': 0xeb6e,
  'scrollbar-button-left': 0xeb6f,
  'scrollbar-button-right': 0xeb70,
  'scrollbar-button-up': 0xeb71,
  'search': 0xea6d,
  'search-compact': 0xecb8,
  'search-fuzzy': 0xec0d,
  'search-large': 0xec70,
  'search-save': 0xea6d,
  'search-sparkle': 0xec50,
  'search-stop': 0xeb4e,
  'selection': 0xeb85,
  'send': 0xec0f,
  'send-to-remote-agent': 0xec53,
  'server': 0xeb50,
  'server-environment': 0xeba3,
  'server-process': 0xeba2,
  'session-in-progress': 0xec77,
  'session-in-progress-compact': 0xecb9,
  'settings': 0xeb52,
  'settings-compact': 0xecc2,
  'settings-gear': 0xeb51,
  'share': 0xec25,
  'share-window': 0xec88,
  'shield': 0xeb53,
  'shield-compact': 0xec94,
  'sign-in': 0xea6f,
  'sign-out': 0xea6e,
  'skip': 0xec6a,
  'smiley': 0xeb54,
  'snake': 0xec16,
  'sort-percentage': 0xec33,
  'sort-precedence': 0xeb55,
  'source-control': 0xea68,
  'sparkle': 0xec10,
  'sparkle-compact': 0xec95,
  'sparkle-filled': 0xec21,
  'split-horizontal': 0xeb56,
  'split-vertical': 0xeb57,
  'squirrel': 0xeb58,
  'star': 0xea6a,
  'star-add': 0xea6a,
  'star-delete': 0xea6a,
  'star-empty': 0xea6a,
  'star-full': 0xeb59,
  'star-half': 0xeb5a,
  'stop': 0xea87,
  'stop-circle': 0xeba5,
  'strikethrough': 0xec64,
  'surround-with': 0xec24,
  'symbol-array': 0xea8a,
  'symbol-boolean': 0xea8f,
  'symbol-class': 0xeb5b,
  'symbol-color': 0xeb5c,
  'symbol-color-compact': 0xec96,
  'symbol-constant': 0xeb5d,
  'symbol-constructor': 0xea8c,
  'symbol-customcolor': 0xeb5c,
  'symbol-enum': 0xea95,
  'symbol-enum-member': 0xeb5e,
  'symbol-event': 0xea86,
  'symbol-field': 0xeb5f,
  'symbol-file': 0xeb60,
  'symbol-folder': 0xea83,
  'symbol-function': 0xea8c,
  'symbol-interface': 0xeb61,
  'symbol-key': 0xea93,
  'symbol-keyword': 0xeb62,
  'symbol-method': 0xea8c,
  'symbol-method-arrow': 0xec41,
  'symbol-misc': 0xeb63,
  'symbol-module': 0xea8b,
  'symbol-namespace': 0xea8b,
  'symbol-null': 0xea8f,
  'symbol-number': 0xea90,
  'symbol-numeric': 0xea90,
  'symbol-object': 0xea8b,
  'symbol-operator': 0xeb64,
  'symbol-package': 0xea8b,
  'symbol-parameter': 0xea92,
  'symbol-property': 0xeb65,
  'symbol-reference': 0xea94,
  'symbol-ruler': 0xea96,
  'symbol-snippet': 0xeb66,
  'symbol-string': 0xeb8d,
  'symbol-struct': 0xea91,
  'symbol-structure': 0xea91,
  'symbol-text': 0xea93,
  'symbol-type-parameter': 0xea92,
  'symbol-unit': 0xea96,
  'symbol-value': 0xea95,
  'symbol-variable': 0xea88,
  'sync': 0xea77,
  'sync-compact': 0xecba,
  'sync-ignored': 0xeb9f,
  'table': 0xebb7,
  'tag': 0xea66,
  'tag-add': 0xea66,
  'tag-remove': 0xea66,
  'target': 0xebf8,
  'tasklist': 0xeb67,
  'telescope': 0xeb68,
  'terminal': 0xea85,
  'terminal-bash': 0xebca,
  'terminal-cmd': 0xebc4,
  'terminal-compact': 0xecbb,
  'terminal-debian': 0xebc5,
  'terminal-decoration-error': 0xebfb,
  'terminal-decoration-incomplete': 0xeabc,
  'terminal-decoration-mark': 0xeb8a,
  'terminal-decoration-success': 0xea71,
  'terminal-git-bash': 0xec71,
  'terminal-linux': 0xebc6,
  'terminal-powershell': 0xebc7,
  'terminal-secure': 0xec85,
  'terminal-tmux': 0xebc8,
  'terminal-ubuntu': 0xebc9,
  'text-size': 0xeb69,
  'thinking': 0xec59,
  'three-bars': 0xeb6a,
  'thumbsdown': 0xeb6b,
  'thumbsdown-filled': 0xec13,
  'thumbsup': 0xeb6c,
  'thumbsup-filled': 0xec14,
  'toolbar-more': 0xea7c,
  'tools': 0xeb6d,
  'trash': 0xea81,
  'trashcan': 0xea81,
  'tree-filter-clear': 0xea76,
  'tree-filter-on-type-off': 0xeb85,
  'tree-filter-on-type-on': 0xeb83,
  'tree-item-expanded': 0xeab4,
  'tree-item-loading': 0xeb19,
  'triangle-down': 0xeb6e,
  'triangle-left': 0xeb6f,
  'triangle-right': 0xeb70,
  'triangle-up': 0xeb71,
  'trophy': 0xecf9,
  'twitter': 0xeb72,
  'type-hierarchy': 0xebb9,
  'type-hierarchy-sub': 0xebba,
  'type-hierarchy-super': 0xebbb,
  'unarchive': 0xec76,
  'unfold': 0xeb73,
  'ungroup-by-ref-type': 0xeb98,
  'unlock': 0xeb74,
  'unmute': 0xeb75,
  'unpin': 0xec9e,
  'unverified': 0xeb76,
  'variable': 0xea88,
  'variable-group': 0xebb8,
  'verified': 0xeb77,
  'verified-filled': 0xebe9,
  'versions': 0xeb78,
  'vm': 0xea7a,
  'vm-active': 0xeb79,
  'vm-compact': 0xecc3,
  'vm-connect': 0xeba9,
  'vm-outline': 0xeb7a,
  'vm-pending': 0xecbc,
  'vm-running': 0xeb7b,
  'vm-small': 0xec79,
  'voice-mode': 0xeccb,
  'voice-mode-compact': 0xeccc,
  'voice-mode-download': 0xeccf,
  'voice-mode-download-compact': 0xecd0,
  'vr': 0xec18,
  'vscode': 0xec29,
  'vscode-insiders': 0xec2a,
  'vscode-insiders-outline': 0xecc9,
  'vscode-outline': 0xecca,
  'wand': 0xebcf,
  'warning': 0xea6c,
  'warning-compact': 0xec99,
  'watch': 0xeb7c,
  'whitespace': 0xeb7d,
  'whole-word': 0xeb7e,
  'window': 0xeb7f,
  'window-active': 0xec72,
  'window-compact': 0xec97,
  'word-wrap': 0xeb80,
  'workspace-trusted': 0xebc1,
  'workspace-unknown': 0xebc3,
  'workspace-unspecified': 0xebc3,
  'workspace-untrusted': 0xebc2,
  'worktree': 0xec7e,
  'worktree-compact': 0xecbd,
  'worktree-small': 0xec7d,
  'wrench': 0xeb65,
  'wrench-subaction': 0xeb65,
  'x': 0xea76,
  'xai': 0xecec,
  'zap': 0xea86,
  'zoom-in': 0xeb81,
  'zoom-out': 0xeb82,
};

/// VS Code HEAD names that have no glyph in the bundled font.
///
/// Empty for the bundled `@vscode/codicons@0.0.46-51` font: every HEAD
/// name has a glyph, so nothing is excluded from [codiconCodepoints] /
/// [codiconIcons]. The API is kept for diagnostics and for
/// font downgrades.
const Map<String, int> codiconUnavailableCodepoints = <String, int>{};

/// VS Code HEAD names missing from the bundled font (empty).
const List<String> codiconUnavailableNames = <String>[];

/// Code points present in the bundled font but not reachable from the HEAD
/// name mapping.
///
/// The single entry `U+ECB2` is the old `git-fetch` glyph from
/// `@vscode/codicons@0.0.46-22`; VS Code HEAD re-registers `git-fetch`
/// at `U+EC1D` (`repo-fetch`) in `codiconsDerived`.
const List<int> codiconFontOnlyCodepoints = <int>[0xecb2];

/// Upstream icon name -> [IconData] using the `codicon` font family.
///
/// Only renderable names are present (see [codiconCodepoints]). Values are
/// the same const instances exposed as `Codicon.<identifier>`.
const Map<String, IconData> codiconIcons = <String, IconData>{
  'account': Codicon.account,
  'activate-breakpoints': Codicon.activateBreakpoints,
  'add': Codicon.add,
  'add-compact': Codicon.addCompact,
  'add-small': Codicon.addSmall,
  'agent': Codicon.agent,
  'agent-compact': Codicon.agentCompact,
  'alert': Codicon.alert,
  'archive': Codicon.archive,
  'array': Codicon.array,
  'arrow-both': Codicon.arrowBoth,
  'arrow-circle-down': Codicon.arrowCircleDown,
  'arrow-circle-left': Codicon.arrowCircleLeft,
  'arrow-circle-right': Codicon.arrowCircleRight,
  'arrow-circle-up': Codicon.arrowCircleUp,
  'arrow-circle-up-sparkle': Codicon.arrowCircleUpSparkle,
  'arrow-down': Codicon.arrowDown,
  'arrow-left': Codicon.arrowLeft,
  'arrow-right': Codicon.arrowRight,
  'arrow-small-down': Codicon.arrowSmallDown,
  'arrow-small-left': Codicon.arrowSmallLeft,
  'arrow-small-right': Codicon.arrowSmallRight,
  'arrow-small-up': Codicon.arrowSmallUp,
  'arrow-swap': Codicon.arrowSwap,
  'arrow-up': Codicon.arrowUp,
  'arrow-up-compact': Codicon.arrowUpCompact,
  'ask': Codicon.ask,
  'ask-compact': Codicon.askCompact,
  'attach': Codicon.attach,
  'attach-compact': Codicon.attachCompact,
  'azure': Codicon.azure,
  'azure-devops': Codicon.azureDevops,
  'beaker': Codicon.beaker,
  'beaker-compact': Codicon.beakerCompact,
  'beaker-stop': Codicon.beakerStop,
  'bell': Codicon.bell,
  'bell-dot': Codicon.bellDot,
  'bell-slash': Codicon.bellSlash,
  'bell-slash-dot': Codicon.bellSlashDot,
  'blank': Codicon.blank,
  'bold': Codicon.bold,
  'book': Codicon.book,
  'book-compact': Codicon.bookCompact,
  'bookmark': Codicon.bookmark,
  'bracket': Codicon.bracket,
  'bracket-dot': Codicon.bracketDot,
  'bracket-error': Codicon.bracketError,
  'briefcase': Codicon.briefcase,
  'broadcast': Codicon.broadcast,
  'browser': Codicon.browser,
  'bug': Codicon.bug,
  'build': Codicon.build,
  'calendar': Codicon.calendar,
  'call-incoming': Codicon.callIncoming,
  'call-outgoing': Codicon.callOutgoing,
  'case-sensitive': Codicon.caseSensitive,
  'chat-export': Codicon.chatExport,
  'chat-import': Codicon.chatImport,
  'chat-sparkle': Codicon.chatSparkle,
  'chat-sparkle-error': Codicon.chatSparkleError,
  'chat-sparkle-warning': Codicon.chatSparkleWarning,
  'check': Codicon.check,
  'check-all': Codicon.checkAll,
  'check-compact': Codicon.checkCompact,
  'checklist': Codicon.checklist,
  'checklist-compact': Codicon.checklistCompact,
  'chevron-down': Codicon.chevronDown,
  'chevron-down-compact': Codicon.chevronDownCompact,
  'chevron-left': Codicon.chevronLeft,
  'chevron-left-compact': Codicon.chevronLeftCompact,
  'chevron-right': Codicon.chevronRight,
  'chevron-right-compact': Codicon.chevronRightCompact,
  'chevron-up': Codicon.chevronUp,
  'chevron-up-compact': Codicon.chevronUpCompact,
  'chip': Codicon.chip,
  'chrome-close': Codicon.chromeClose,
  'chrome-maximize': Codicon.chromeMaximize,
  'chrome-minimize': Codicon.chromeMinimize,
  'chrome-restore': Codicon.chromeRestore,
  'circle': Codicon.circle,
  'circle-filled': Codicon.circleFilled,
  'circle-filled-compact': Codicon.circleFilledCompact,
  'circle-large': Codicon.circleLarge,
  'circle-large-filled': Codicon.circleLargeFilled,
  'circle-large-outline': Codicon.circleLargeOutline,
  'circle-outline': Codicon.circleOutline,
  'circle-slash': Codicon.circleSlash,
  'circle-slash-compact': Codicon.circleSlashCompact,
  'circle-small': Codicon.circleSmall,
  'circle-small-filled': Codicon.circleSmallFilled,
  'circle-small-filled-compact': Codicon.circleSmallFilledCompact,
  'circuit-board': Codicon.circuitBoard,
  'claude': Codicon.claude,
  'clear-all': Codicon.clearAll,
  'clippy': Codicon.clippy,
  'clock': Codicon.clock,
  'clockface': Codicon.clockface,
  'clone': Codicon.clone,
  'close': Codicon.close,
  'close-all': Codicon.closeAll,
  'close-compact': Codicon.closeCompact,
  'close-dirty': Codicon.closeDirty,
  'close-small': Codicon.closeSmall,
  'cloud': Codicon.cloud,
  'cloud-compact': Codicon.cloudCompact,
  'cloud-download': Codicon.cloudDownload,
  'cloud-download-compact': Codicon.cloudDownloadCompact,
  'cloud-small': Codicon.cloudSmall,
  'cloud-upload': Codicon.cloudUpload,
  'cloud-upload-compact': Codicon.cloudUploadCompact,
  'code': Codicon.code,
  'code-oss': Codicon.codeOss,
  'code-review': Codicon.codeReview,
  'coffee': Codicon.coffee,
  'collapse-all': Codicon.collapseAll,
  'collapse-all-compact': Codicon.collapseAllCompact,
  'collection': Codicon.collection,
  'collection-small': Codicon.collectionSmall,
  'color-mode': Codicon.colorMode,
  'combine': Codicon.combine,
  'comment': Codicon.comment,
  'comment-add': Codicon.commentAdd,
  'comment-compact': Codicon.commentCompact,
  'comment-discussion': Codicon.commentDiscussion,
  'comment-discussion-quote': Codicon.commentDiscussionQuote,
  'comment-discussion-sparkle': Codicon.commentDiscussionSparkle,
  'comment-draft': Codicon.commentDraft,
  'comment-unresolved': Codicon.commentUnresolved,
  'comment-unresolved-compact': Codicon.commentUnresolvedCompact,
  'compare': Codicon.compare,
  'compare-changes': Codicon.compareChanges,
  'compass': Codicon.compass,
  'compass-active': Codicon.compassActive,
  'compass-dot': Codicon.compassDot,
  'console': Codicon.console,
  'copilot': Codicon.copilot,
  'copilot-blocked': Codicon.copilotBlocked,
  'copilot-compact': Codicon.copilotCompact,
  'copilot-dot': Codicon.copilotDot,
  'copilot-dot-compact': Codicon.copilotDotCompact,
  'copilot-error': Codicon.copilotError,
  'copilot-in-progress': Codicon.copilotInProgress,
  'copilot-large': Codicon.copilotLarge,
  'copilot-not-connected': Codicon.copilotNotConnected,
  'copilot-snooze': Codicon.copilotSnooze,
  'copilot-success': Codicon.copilotSuccess,
  'copilot-unavailable': Codicon.copilotUnavailable,
  'copilot-warning': Codicon.copilotWarning,
  'copilot-warning-large': Codicon.copilotWarningLarge,
  'copy': Codicon.copy,
  'coverage': Codicon.coverage,
  'credit-card': Codicon.creditCard,
  'cursor': Codicon.cursor,
  'dash': Codicon.dash,
  'dashboard': Codicon.dashboard,
  'database': Codicon.database,
  'debug': Codicon.debug,
  'debug-all': Codicon.debugAll,
  'debug-alt': Codicon.debugAlt,
  'debug-alt-small': Codicon.debugAltSmall,
  'debug-breakpoint': Codicon.debugBreakpoint,
  'debug-breakpoint-conditional': Codicon.debugBreakpointConditional,
  'debug-breakpoint-conditional-disabled':
      Codicon.debugBreakpointConditionalDisabled,
  'debug-breakpoint-conditional-unverified':
      Codicon.debugBreakpointConditionalUnverified,
  'debug-breakpoint-data': Codicon.debugBreakpointData,
  'debug-breakpoint-data-disabled': Codicon.debugBreakpointDataDisabled,
  'debug-breakpoint-data-unverified': Codicon.debugBreakpointDataUnverified,
  'debug-breakpoint-disabled': Codicon.debugBreakpointDisabled,
  'debug-breakpoint-function': Codicon.debugBreakpointFunction,
  'debug-breakpoint-function-disabled': Codicon.debugBreakpointFunctionDisabled,
  'debug-breakpoint-function-unverified':
      Codicon.debugBreakpointFunctionUnverified,
  'debug-breakpoint-log': Codicon.debugBreakpointLog,
  'debug-breakpoint-log-disabled': Codicon.debugBreakpointLogDisabled,
  'debug-breakpoint-log-unverified': Codicon.debugBreakpointLogUnverified,
  'debug-breakpoint-pending': Codicon.debugBreakpointPending,
  'debug-breakpoint-unsupported': Codicon.debugBreakpointUnsupported,
  'debug-breakpoint-unverified': Codicon.debugBreakpointUnverified,
  'debug-connected': Codicon.debugConnected,
  'debug-connected-compact': Codicon.debugConnectedCompact,
  'debug-console': Codicon.debugConsole,
  'debug-continue': Codicon.debugContinue,
  'debug-continue-small': Codicon.debugContinueSmall,
  'debug-coverage': Codicon.debugCoverage,
  'debug-disconnect': Codicon.debugDisconnect,
  'debug-disconnect-compact': Codicon.debugDisconnectCompact,
  'debug-hint': Codicon.debugHint,
  'debug-line-by-line': Codicon.debugLineByLine,
  'debug-pause': Codicon.debugPause,
  'debug-rerun': Codicon.debugRerun,
  'debug-restart': Codicon.debugRestart,
  'debug-restart-frame': Codicon.debugRestartFrame,
  'debug-reverse-continue': Codicon.debugReverseContinue,
  'debug-stackframe': Codicon.debugStackframe,
  'debug-stackframe-active': Codicon.debugStackframeActive,
  'debug-stackframe-dot': Codicon.debugStackframeDot,
  'debug-stackframe-focused': Codicon.debugStackframeFocused,
  'debug-start': Codicon.debugStart,
  'debug-step-back': Codicon.debugStepBack,
  'debug-step-into': Codicon.debugStepInto,
  'debug-step-out': Codicon.debugStepOut,
  'debug-step-over': Codicon.debugStepOver,
  'debug-stop': Codicon.debugStop,
  'desktop-download': Codicon.desktopDownload,
  'developer-tools': Codicon.developerTools,
  'device-camera': Codicon.deviceCamera,
  'device-camera-video': Codicon.deviceCameraVideo,
  'device-desktop': Codicon.deviceDesktop,
  'device-mobile': Codicon.deviceMobile,
  'dialog-close': Codicon.dialogClose,
  'dialog-error': Codicon.dialogError,
  'dialog-info': Codicon.dialogInfo,
  'dialog-warning': Codicon.dialogWarning,
  'diff': Codicon.diff,
  'diff-added': Codicon.diffAdded,
  'diff-ignored': Codicon.diffIgnored,
  'diff-modified': Codicon.diffModified,
  'diff-multiple': Codicon.diffMultiple,
  'diff-removed': Codicon.diffRemoved,
  'diff-renamed': Codicon.diffRenamed,
  'diff-sidebyside': Codicon.diffSidebyside,
  'diff-single': Codicon.diffSingle,
  'discard': Codicon.discard,
  'download': Codicon.download,
  'drop-down-button': Codicon.dropDownButton,
  'edit': Codicon.edit,
  'edit-code': Codicon.editCode,
  'edit-compact': Codicon.editCompact,
  'edit-session': Codicon.editSession,
  'edit-sparkle': Codicon.editSparkle,
  'editor-layout': Codicon.editorLayout,
  'ellipsis': Codicon.ellipsis,
  'empty-window': Codicon.emptyWindow,
  'eraser': Codicon.eraser,
  'error': Codicon.error,
  'error-compact': Codicon.errorCompact,
  'error-small': Codicon.errorSmall,
  'exclude': Codicon.exclude,
  'expand-all': Codicon.expandAll,
  'export': Codicon.export,
  'extensions': Codicon.extensions,
  'extensions-large': Codicon.extensionsLarge,
  'eye': Codicon.eye,
  'eye-closed': Codicon.eyeClosed,
  'eye-unwatch': Codicon.eyeUnwatch,
  'eye-watch': Codicon.eyeWatch,
  'feedback': Codicon.feedback,
  'file': Codicon.file,
  'file-add': Codicon.fileAdd,
  'file-binary': Codicon.fileBinary,
  'file-code': Codicon.fileCode,
  'file-directory': Codicon.fileDirectory,
  'file-directory-create': Codicon.fileDirectoryCreate,
  'file-media': Codicon.fileMedia,
  'file-media-compact': Codicon.fileMediaCompact,
  'file-pdf': Codicon.filePdf,
  'file-submodule': Codicon.fileSubmodule,
  'file-symlink-directory': Codicon.fileSymlinkDirectory,
  'file-symlink-file': Codicon.fileSymlinkFile,
  'file-text': Codicon.fileText,
  'file-zip': Codicon.fileZip,
  'files': Codicon.files,
  'filter': Codicon.filter,
  'filter-filled': Codicon.filterFilled,
  'fish1-happy': Codicon.fish1Happy,
  'fish1-neutral': Codicon.fish1Neutral,
  'fish1-sad': Codicon.fish1Sad,
  'fish1-very-sad': Codicon.fish1VerySad,
  'fish2-happy': Codicon.fish2Happy,
  'fish2-neutral': Codicon.fish2Neutral,
  'fish2-sad': Codicon.fish2Sad,
  'fish2-very-sad': Codicon.fish2VerySad,
  'fish3-happy': Codicon.fish3Happy,
  'fish3-neutral': Codicon.fish3Neutral,
  'fish3-sad': Codicon.fish3Sad,
  'fish3-very-sad': Codicon.fish3VerySad,
  'fish4-happy': Codicon.fish4Happy,
  'fish4-neutral': Codicon.fish4Neutral,
  'fish4-sad': Codicon.fish4Sad,
  'fish4-very-sad': Codicon.fish4VerySad,
  'flag': Codicon.flag,
  'flame': Codicon.flame,
  'fold': Codicon.fold,
  'fold-down': Codicon.foldDown,
  'fold-horizontal': Codicon.foldHorizontal,
  'fold-horizontal-filled': Codicon.foldHorizontalFilled,
  'fold-up': Codicon.foldUp,
  'fold-vertical': Codicon.foldVertical,
  'fold-vertical-filled': Codicon.foldVerticalFilled,
  'folder': Codicon.folder,
  'folder-active': Codicon.folderActive,
  'folder-compact': Codicon.folderCompact,
  'folder-library': Codicon.folderLibrary,
  'folder-opened': Codicon.folderOpened,
  'folder-opened-compact': Codicon.folderOpenedCompact,
  'forward': Codicon.forward,
  'game': Codicon.game,
  'gather': Codicon.gather,
  'gear': Codicon.gear,
  'gear-compact': Codicon.gearCompact,
  'gift': Codicon.gift,
  'gist': Codicon.gist,
  'gist-fork': Codicon.gistFork,
  'gist-new': Codicon.gistNew,
  'gist-private': Codicon.gistPrivate,
  'gist-secret': Codicon.gistSecret,
  'git-branch': Codicon.gitBranch,
  'git-branch-changes': Codicon.gitBranchChanges,
  'git-branch-checkout': Codicon.gitBranchCheckout,
  'git-branch-compact': Codicon.gitBranchCompact,
  'git-branch-conflicts': Codicon.gitBranchConflicts,
  'git-branch-create': Codicon.gitBranchCreate,
  'git-branch-delete': Codicon.gitBranchDelete,
  'git-branch-staged-changes': Codicon.gitBranchStagedChanges,
  'git-commit': Codicon.gitCommit,
  'git-compare': Codicon.gitCompare,
  'git-fetch': Codicon.gitFetch,
  'git-fork-private': Codicon.gitForkPrivate,
  'git-merge': Codicon.gitMerge,
  'git-pull-request': Codicon.gitPullRequest,
  'git-pull-request-abandoned': Codicon.gitPullRequestAbandoned,
  'git-pull-request-assignee': Codicon.gitPullRequestAssignee,
  'git-pull-request-closed': Codicon.gitPullRequestClosed,
  'git-pull-request-comment': Codicon.gitPullRequestComment,
  'git-pull-request-create': Codicon.gitPullRequestCreate,
  'git-pull-request-done': Codicon.gitPullRequestDone,
  'git-pull-request-draft': Codicon.gitPullRequestDraft,
  'git-pull-request-error': Codicon.gitPullRequestError,
  'git-pull-request-go-to-changes': Codicon.gitPullRequestGoToChanges,
  'git-pull-request-label': Codicon.gitPullRequestLabel,
  'git-pull-request-milestone': Codicon.gitPullRequestMilestone,
  'git-pull-request-new-changes': Codicon.gitPullRequestNewChanges,
  'git-pull-request-reviewer': Codicon.gitPullRequestReviewer,
  'git-stash': Codicon.gitStash,
  'git-stash-apply': Codicon.gitStashApply,
  'git-stash-pop': Codicon.gitStashPop,
  'github': Codicon.github,
  'github-action': Codicon.githubAction,
  'github-alt': Codicon.githubAlt,
  'github-inverted': Codicon.githubInverted,
  'github-project': Codicon.githubProject,
  'globe': Codicon.globe,
  'go-to-editing-session': Codicon.goToEditingSession,
  'go-to-file': Codicon.goToFile,
  'go-to-search': Codicon.goToSearch,
  'google-gemini': Codicon.googleGemini,
  'grabber': Codicon.grabber,
  'graph': Codicon.graph,
  'graph-left': Codicon.graphLeft,
  'graph-line': Codicon.graphLine,
  'graph-scatter': Codicon.graphScatter,
  'gripper': Codicon.gripper,
  'gripper-corner': Codicon.gripperCorner,
  'group-by-ref-type': Codicon.groupByRefType,
  'heart': Codicon.heart,
  'heart-filled': Codicon.heartFilled,
  'history': Codicon.history,
  'home': Codicon.home,
  'horizontal-rule': Codicon.horizontalRule,
  'hubot': Codicon.hubot,
  'important': Codicon.important,
  'important-compact': Codicon.importantCompact,
  'inbox': Codicon.inbox,
  'indent': Codicon.indent,
  'index-zero': Codicon.indexZero,
  'info': Codicon.info,
  'insert': Codicon.insert,
  'inspect': Codicon.inspect,
  'issue-closed': Codicon.issueClosed,
  'issue-draft': Codicon.issueDraft,
  'issue-opened': Codicon.issueOpened,
  'issue-reopened': Codicon.issueReopened,
  'issues': Codicon.issues,
  'italic': Codicon.italic,
  'jersey': Codicon.jersey,
  'json': Codicon.json,
  'kebab-horizontal': Codicon.kebabHorizontal,
  'kebab-vertical': Codicon.kebabVertical,
  'key': Codicon.key,
  'keyboard': Codicon.keyboard,
  'keyboard-tab': Codicon.keyboardTab,
  'keyboard-tab-above': Codicon.keyboardTabAbove,
  'keyboard-tab-below': Codicon.keyboardTabBelow,
  'kimi': Codicon.kimi,
  'law': Codicon.law,
  'layers': Codicon.layers,
  'layers-active': Codicon.layersActive,
  'layers-dot': Codicon.layersDot,
  'layout': Codicon.layout,
  'layout-activitybar-left': Codicon.layoutActivitybarLeft,
  'layout-activitybar-right': Codicon.layoutActivitybarRight,
  'layout-centered': Codicon.layoutCentered,
  'layout-density-compact': Codicon.layoutDensityCompact,
  'layout-density-default': Codicon.layoutDensityDefault,
  'layout-menubar': Codicon.layoutMenubar,
  'layout-panel': Codicon.layoutPanel,
  'layout-panel-center': Codicon.layoutPanelCenter,
  'layout-panel-dock': Codicon.layoutPanelDock,
  'layout-panel-justify': Codicon.layoutPanelJustify,
  'layout-panel-left': Codicon.layoutPanelLeft,
  'layout-panel-off': Codicon.layoutPanelOff,
  'layout-panel-right': Codicon.layoutPanelRight,
  'layout-sidebar-left': Codicon.layoutSidebarLeft,
  'layout-sidebar-left-dock': Codicon.layoutSidebarLeftDock,
  'layout-sidebar-left-off': Codicon.layoutSidebarLeftOff,
  'layout-sidebar-right': Codicon.layoutSidebarRight,
  'layout-sidebar-right-dock': Codicon.layoutSidebarRightDock,
  'layout-sidebar-right-off': Codicon.layoutSidebarRightOff,
  'layout-statusbar': Codicon.layoutStatusbar,
  'library': Codicon.library,
  'library-compact': Codicon.libraryCompact,
  'light-bulb': Codicon.lightBulb,
  'lightbulb': Codicon.lightbulb,
  'lightbulb-autofix': Codicon.lightbulbAutofix,
  'lightbulb-compact': Codicon.lightbulbCompact,
  'lightbulb-empty': Codicon.lightbulbEmpty,
  'lightbulb-sparkle': Codicon.lightbulbSparkle,
  'lightbulb-sparkle-autofix': Codicon.lightbulbSparkleAutofix,
  'link': Codicon.link,
  'link-external': Codicon.linkExternal,
  'list-filter': Codicon.listFilter,
  'list-flat': Codicon.listFlat,
  'list-ordered': Codicon.listOrdered,
  'list-selection': Codicon.listSelection,
  'list-tree': Codicon.listTree,
  'list-unordered': Codicon.listUnordered,
  'live-share': Codicon.liveShare,
  'loading': Codicon.loading,
  'loading-compact': Codicon.loadingCompact,
  'location': Codicon.location,
  'lock': Codicon.lock,
  'lock-small': Codicon.lockSmall,
  'log-in': Codicon.logIn,
  'log-out': Codicon.logOut,
  'logo-github': Codicon.logoGithub,
  'magnet': Codicon.magnet,
  'mail': Codicon.mail,
  'mail-read': Codicon.mailRead,
  'mail-reply': Codicon.mailReply,
  'map': Codicon.map,
  'map-filled': Codicon.mapFilled,
  'map-horizontal': Codicon.mapHorizontal,
  'map-horizontal-filled': Codicon.mapHorizontalFilled,
  'map-vertical': Codicon.mapVertical,
  'map-vertical-filled': Codicon.mapVerticalFilled,
  'mark-github': Codicon.markGithub,
  'markdown': Codicon.markdown,
  'mcp': Codicon.mcp,
  'megaphone': Codicon.megaphone,
  'mention': Codicon.mention,
  'menu': Codicon.menu,
  'menu-selection': Codicon.menuSelection,
  'menu-submenu': Codicon.menuSubmenu,
  'menubar-more': Codicon.menuBarMore,
  'merge': Codicon.merge,
  'merge-into': Codicon.mergeInto,
  'metered-connection': Codicon.meteredConnection,
  'mic': Codicon.mic,
  'mic-compact': Codicon.micCompact,
  'mic-download': Codicon.micDownload,
  'mic-download-compact': Codicon.micDownloadCompact,
  'mic-filled': Codicon.micFilled,
  'mic-off': Codicon.micOff,
  'mic-off-compact': Codicon.micOffCompact,
  'microscope': Codicon.microscope,
  'microsoft': Codicon.microsoft,
  'milestone': Codicon.milestone,
  'mirror': Codicon.mirror,
  'mirror-private': Codicon.mirrorPrivate,
  'mirror-public': Codicon.mirrorPublic,
  'more': Codicon.more,
  'mortar-board': Codicon.mortarBoard,
  'move': Codicon.move,
  'multiple-windows': Codicon.multipleWindows,
  'music': Codicon.music,
  'mute': Codicon.mute,
  'new-collection': Codicon.newCollection,
  'new-file': Codicon.newFile,
  'new-folder': Codicon.newFolder,
  'new-session': Codicon.newSession,
  'newline': Codicon.newline,
  'no-newline': Codicon.noNewline,
  'note': Codicon.note,
  'notebook': Codicon.notebook,
  'notebook-template': Codicon.notebookTemplate,
  'octoface': Codicon.octoface,
  'open-in-product': Codicon.openInProduct,
  'open-in-window': Codicon.openInWindow,
  'open-preview': Codicon.openPreview,
  'openai': Codicon.openai,
  'organization': Codicon.organization,
  'organization-filled': Codicon.organizationFilled,
  'organization-outline': Codicon.organizationOutline,
  'output': Codicon.output,
  'package': Codicon.package,
  'paintcan': Codicon.paintcan,
  'pass': Codicon.pass,
  'pass-compact': Codicon.passCompact,
  'pass-filled': Codicon.passFilled,
  'pass-filled-compact': Codicon.passFilledCompact,
  'pencil': Codicon.pencil,
  'percentage': Codicon.percentage,
  'person': Codicon.person,
  'person-add': Codicon.personAdd,
  'person-filled': Codicon.personFilled,
  'person-follow': Codicon.personFollow,
  'person-outline': Codicon.personOutline,
  'person-voice': Codicon.personVoice,
  'person-voice-compact': Codicon.personVoiceCompact,
  'person-voice-filled': Codicon.personVoiceFilled,
  'person-voice-filled-compact': Codicon.personVoiceFilledCompact,
  'piano': Codicon.piano,
  'pie-chart': Codicon.pieChart,
  'pin': Codicon.pin,
  'pinned': Codicon.pinned,
  'pinned-dirty': Codicon.pinnedDirty,
  'play': Codicon.play,
  'play-circle': Codicon.playCircle,
  'plug': Codicon.plug,
  'plus': Codicon.plus,
  'preserve-case': Codicon.preserveCase,
  'preview': Codicon.preview,
  'primitive-dot': Codicon.primitiveDot,
  'primitive-square': Codicon.primitiveSquare,
  'project': Codicon.project,
  'project-compact': Codicon.projectCompact,
  'pulse': Codicon.pulse,
  'python': Codicon.python,
  'question': Codicon.question,
  'quick-input-back': Codicon.quickInputBack,
  'quote': Codicon.quote,
  'quotes': Codicon.quotes,
  'radio-tower': Codicon.radioTower,
  'reactions': Codicon.reactions,
  'record': Codicon.record,
  'record-keys': Codicon.recordKeys,
  'record-keys-compact': Codicon.recordKeysCompact,
  'record-small': Codicon.recordSmall,
  'redo': Codicon.redo,
  'references': Codicon.references,
  'refresh': Codicon.refresh,
  'refresh-compact': Codicon.refreshCompact,
  'regex': Codicon.regex,
  'remote': Codicon.remote,
  'remote-compact': Codicon.remoteCompact,
  'remote-explorer': Codicon.remoteExplorer,
  'remove': Codicon.remove,
  'remove-close': Codicon.removeClose,
  'remove-small': Codicon.removeSmall,
  'rename': Codicon.rename,
  'repl': Codicon.repl,
  'replace': Codicon.replace,
  'replace-all': Codicon.replaceAll,
  'reply': Codicon.reply,
  'repo': Codicon.repo,
  'repo-clone': Codicon.repoClone,
  'repo-compact': Codicon.repoCompact,
  'repo-create': Codicon.repoCreate,
  'repo-delete': Codicon.repoDelete,
  'repo-fetch': Codicon.repoFetch,
  'repo-force-push': Codicon.repoForcePush,
  'repo-forked': Codicon.repoForked,
  'repo-forked-compact': Codicon.repoForkedCompact,
  'repo-pinned': Codicon.repoPinned,
  'repo-pull': Codicon.repoPull,
  'repo-push': Codicon.repoPush,
  'repo-selected': Codicon.repoSelected,
  'repo-sync': Codicon.repoSync,
  'report': Codicon.report,
  'report-question': Codicon.reportQuestion,
  'request-changes': Codicon.requestChanges,
  'right-panel-hide': Codicon.rightPanelHide,
  'right-panel-show': Codicon.rightPanelShow,
  'robot': Codicon.robot,
  'rocket': Codicon.rocket,
  'rocket-compact': Codicon.rocketCompact,
  'root-folder': Codicon.rootFolder,
  'root-folder-opened': Codicon.rootFolderOpened,
  'rss': Codicon.rss,
  'ruby': Codicon.ruby,
  'run': Codicon.run,
  'run-above': Codicon.runAbove,
  'run-all': Codicon.runAll,
  'run-all-coverage': Codicon.runAllCoverage,
  'run-below': Codicon.runBelow,
  'run-compact': Codicon.runCompact,
  'run-coverage': Codicon.runCoverage,
  'run-errors': Codicon.runErrors,
  'run-with-deps': Codicon.runWithDeps,
  'save': Codicon.save,
  'save-all': Codicon.saveAll,
  'save-as': Codicon.saveAs,
  'screen-cut': Codicon.screenCut,
  'screen-full': Codicon.screenFull,
  'screen-normal': Codicon.screenNormal,
  'scrollbar-button-down': Codicon.scrollbarButtonDown,
  'scrollbar-button-left': Codicon.scrollbarButtonLeft,
  'scrollbar-button-right': Codicon.scrollbarButtonRight,
  'scrollbar-button-up': Codicon.scrollbarButtonUp,
  'search': Codicon.search,
  'search-compact': Codicon.searchCompact,
  'search-fuzzy': Codicon.searchFuzzy,
  'search-large': Codicon.searchLarge,
  'search-save': Codicon.searchSave,
  'search-sparkle': Codicon.searchSparkle,
  'search-stop': Codicon.searchStop,
  'selection': Codicon.selection,
  'send': Codicon.send,
  'send-to-remote-agent': Codicon.sendToRemoteAgent,
  'server': Codicon.server,
  'server-environment': Codicon.serverEnvironment,
  'server-process': Codicon.serverProcess,
  'session-in-progress': Codicon.sessionInProgress,
  'session-in-progress-compact': Codicon.sessionInProgressCompact,
  'settings': Codicon.settings,
  'settings-compact': Codicon.settingsCompact,
  'settings-gear': Codicon.settingsGear,
  'share': Codicon.share,
  'share-window': Codicon.shareWindow,
  'shield': Codicon.shield,
  'shield-compact': Codicon.shieldCompact,
  'sign-in': Codicon.signIn,
  'sign-out': Codicon.signOut,
  'skip': Codicon.skip,
  'smiley': Codicon.smiley,
  'snake': Codicon.snake,
  'sort-percentage': Codicon.sortPercentage,
  'sort-precedence': Codicon.sortPrecedence,
  'source-control': Codicon.sourceControl,
  'sparkle': Codicon.sparkle,
  'sparkle-compact': Codicon.sparkleCompact,
  'sparkle-filled': Codicon.sparkleFilled,
  'split-horizontal': Codicon.splitHorizontal,
  'split-vertical': Codicon.splitVertical,
  'squirrel': Codicon.squirrel,
  'star': Codicon.star,
  'star-add': Codicon.starAdd,
  'star-delete': Codicon.starDelete,
  'star-empty': Codicon.starEmpty,
  'star-full': Codicon.starFull,
  'star-half': Codicon.starHalf,
  'stop': Codicon.stop,
  'stop-circle': Codicon.stopCircle,
  'strikethrough': Codicon.strikethrough,
  'surround-with': Codicon.surroundWith,
  'symbol-array': Codicon.symbolArray,
  'symbol-boolean': Codicon.symbolBoolean,
  'symbol-class': Codicon.symbolClass,
  'symbol-color': Codicon.symbolColor,
  'symbol-color-compact': Codicon.symbolColorCompact,
  'symbol-constant': Codicon.symbolConstant,
  'symbol-constructor': Codicon.symbolConstructor,
  'symbol-customcolor': Codicon.symbolCustomColor,
  'symbol-enum': Codicon.symbolEnum,
  'symbol-enum-member': Codicon.symbolEnumMember,
  'symbol-event': Codicon.symbolEvent,
  'symbol-field': Codicon.symbolField,
  'symbol-file': Codicon.symbolFile,
  'symbol-folder': Codicon.symbolFolder,
  'symbol-function': Codicon.symbolFunction,
  'symbol-interface': Codicon.symbolInterface,
  'symbol-key': Codicon.symbolKey,
  'symbol-keyword': Codicon.symbolKeyword,
  'symbol-method': Codicon.symbolMethod,
  'symbol-method-arrow': Codicon.symbolMethodArrow,
  'symbol-misc': Codicon.symbolMisc,
  'symbol-module': Codicon.symbolModule,
  'symbol-namespace': Codicon.symbolNamespace,
  'symbol-null': Codicon.symbolNull,
  'symbol-number': Codicon.symbolNumber,
  'symbol-numeric': Codicon.symbolNumeric,
  'symbol-object': Codicon.symbolObject,
  'symbol-operator': Codicon.symbolOperator,
  'symbol-package': Codicon.symbolPackage,
  'symbol-parameter': Codicon.symbolParameter,
  'symbol-property': Codicon.symbolProperty,
  'symbol-reference': Codicon.symbolReference,
  'symbol-ruler': Codicon.symbolRuler,
  'symbol-snippet': Codicon.symbolSnippet,
  'symbol-string': Codicon.symbolString,
  'symbol-struct': Codicon.symbolStruct,
  'symbol-structure': Codicon.symbolStructure,
  'symbol-text': Codicon.symbolText,
  'symbol-type-parameter': Codicon.symbolTypeParameter,
  'symbol-unit': Codicon.symbolUnit,
  'symbol-value': Codicon.symbolValue,
  'symbol-variable': Codicon.symbolVariable,
  'sync': Codicon.sync,
  'sync-compact': Codicon.syncCompact,
  'sync-ignored': Codicon.syncIgnored,
  'table': Codicon.table,
  'tag': Codicon.tag,
  'tag-add': Codicon.tagAdd,
  'tag-remove': Codicon.tagRemove,
  'target': Codicon.target,
  'tasklist': Codicon.tasklist,
  'telescope': Codicon.telescope,
  'terminal': Codicon.terminal,
  'terminal-bash': Codicon.terminalBash,
  'terminal-cmd': Codicon.terminalCmd,
  'terminal-compact': Codicon.terminalCompact,
  'terminal-debian': Codicon.terminalDebian,
  'terminal-decoration-error': Codicon.terminalDecorationError,
  'terminal-decoration-incomplete': Codicon.terminalDecorationIncomplete,
  'terminal-decoration-mark': Codicon.terminalDecorationMark,
  'terminal-decoration-success': Codicon.terminalDecorationSuccess,
  'terminal-git-bash': Codicon.terminalGitBash,
  'terminal-linux': Codicon.terminalLinux,
  'terminal-powershell': Codicon.terminalPowershell,
  'terminal-secure': Codicon.terminalSecure,
  'terminal-tmux': Codicon.terminalTmux,
  'terminal-ubuntu': Codicon.terminalUbuntu,
  'text-size': Codicon.textSize,
  'thinking': Codicon.thinking,
  'three-bars': Codicon.threeBars,
  'thumbsdown': Codicon.thumbsdown,
  'thumbsdown-filled': Codicon.thumbsdownFilled,
  'thumbsup': Codicon.thumbsup,
  'thumbsup-filled': Codicon.thumbsupFilled,
  'toolbar-more': Codicon.toolBarMore,
  'tools': Codicon.tools,
  'trash': Codicon.trash,
  'trashcan': Codicon.trashcan,
  'tree-filter-clear': Codicon.treeFilterClear,
  'tree-filter-on-type-off': Codicon.treeFilterOnTypeOff,
  'tree-filter-on-type-on': Codicon.treeFilterOnTypeOn,
  'tree-item-expanded': Codicon.treeItemExpanded,
  'tree-item-loading': Codicon.treeItemLoading,
  'triangle-down': Codicon.triangleDown,
  'triangle-left': Codicon.triangleLeft,
  'triangle-right': Codicon.triangleRight,
  'triangle-up': Codicon.triangleUp,
  'trophy': Codicon.trophy,
  'twitter': Codicon.twitter,
  'type-hierarchy': Codicon.typeHierarchy,
  'type-hierarchy-sub': Codicon.typeHierarchySub,
  'type-hierarchy-super': Codicon.typeHierarchySuper,
  'unarchive': Codicon.unarchive,
  'unfold': Codicon.unfold,
  'ungroup-by-ref-type': Codicon.ungroupByRefType,
  'unlock': Codicon.unlock,
  'unmute': Codicon.unmute,
  'unpin': Codicon.unpin,
  'unverified': Codicon.unverified,
  'variable': Codicon.variable,
  'variable-group': Codicon.variableGroup,
  'verified': Codicon.verified,
  'verified-filled': Codicon.verifiedFilled,
  'versions': Codicon.versions,
  'vm': Codicon.vm,
  'vm-active': Codicon.vmActive,
  'vm-compact': Codicon.vmCompact,
  'vm-connect': Codicon.vmConnect,
  'vm-outline': Codicon.vmOutline,
  'vm-pending': Codicon.vmPending,
  'vm-running': Codicon.vmRunning,
  'vm-small': Codicon.vmSmall,
  'voice-mode': Codicon.voiceMode,
  'voice-mode-compact': Codicon.voiceModeCompact,
  'voice-mode-download': Codicon.voiceModeDownload,
  'voice-mode-download-compact': Codicon.voiceModeDownloadCompact,
  'vr': Codicon.vr,
  'vscode': Codicon.vscode,
  'vscode-insiders': Codicon.vscodeInsiders,
  'vscode-insiders-outline': Codicon.vscodeInsidersOutline,
  'vscode-outline': Codicon.vscodeOutline,
  'wand': Codicon.wand,
  'warning': Codicon.warning,
  'warning-compact': Codicon.warningCompact,
  'watch': Codicon.watch,
  'whitespace': Codicon.whitespace,
  'whole-word': Codicon.wholeWord,
  'window': Codicon.window,
  'window-active': Codicon.windowActive,
  'window-compact': Codicon.windowCompact,
  'word-wrap': Codicon.wordWrap,
  'workspace-trusted': Codicon.workspaceTrusted,
  'workspace-unknown': Codicon.workspaceUnknown,
  'workspace-unspecified': Codicon.workspaceUnspecified,
  'workspace-untrusted': Codicon.workspaceUntrusted,
  'worktree': Codicon.worktree,
  'worktree-compact': Codicon.worktreeCompact,
  'worktree-small': Codicon.worktreeSmall,
  'wrench': Codicon.wrench,
  'wrench-subaction': Codicon.wrenchSubaction,
  'x': Codicon.x,
  'xai': Codicon.xai,
  'zap': Codicon.zap,
  'zoom-in': Codicon.zoomIn,
  'zoom-out': Codicon.zoomOut,
};

/// Code point -> all renderable icon names that map to it, in alphabetical
/// order.
const Map<int, List<String>> codiconNamesByCodepoint = <int, List<String>>{
  0xea60: <String>['add', 'gist-new', 'plus', 'repo-create'],
  0xea61: <String>['light-bulb', 'lightbulb'],
  0xea62: <String>['repo', 'repo-delete'],
  0xea63: <String>['gist-fork', 'repo-forked'],
  0xea64: <String>['git-pull-request', 'git-pull-request-abandoned'],
  0xea65: <String>['keyboard', 'record-keys'],
  0xea66: <String>['git-pull-request-label', 'tag', 'tag-add', 'tag-remove'],
  0xea67: <String>[
    'person',
    'person-filled',
    'person-follow',
    'person-outline',
  ],
  0xea68: <String>['source-control'],
  0xea69: <String>['mirror', 'mirror-public'],
  0xea6a: <String>['star', 'star-add', 'star-delete', 'star-empty'],
  0xea6b: <String>['comment', 'comment-add'],
  0xea6c: <String>['alert', 'dialog-warning', 'warning'],
  0xea6d: <String>['search', 'search-save'],
  0xea6e: <String>['log-out', 'sign-out'],
  0xea6f: <String>['log-in', 'sign-in'],
  0xea70: <String>['eye', 'eye-unwatch', 'eye-watch'],
  0xea71: <String>[
    'circle-filled',
    'close-dirty',
    'debug-breakpoint',
    'debug-breakpoint-disabled',
    'debug-hint',
    'primitive-dot',
    'terminal-decoration-success',
  ],
  0xea72: <String>['primitive-square'],
  0xea73: <String>['edit', 'pencil'],
  0xea74: <String>['dialog-info', 'info', 'issue-opened'],
  0xea75: <String>[
    'gist-private',
    'git-fork-private',
    'lock',
    'mirror-private',
  ],
  0xea76: <String>[
    'close',
    'dialog-close',
    'remove-close',
    'tree-filter-clear',
    'x',
  ],
  0xea77: <String>['repo-sync', 'sync'],
  0xea78: <String>['clone', 'desktop-download'],
  0xea79: <String>['beaker', 'microscope'],
  0xea7a: <String>['device-desktop', 'vm'],
  0xea7b: <String>['file'],
  0xea7c: <String>[
    'ellipsis',
    'kebab-horizontal',
    'menubar-more',
    'more',
    'toolbar-more',
  ],
  0xea7d: <String>['mail-reply', 'reply'],
  0xea7e: <String>[
    'organization',
    'organization-filled',
    'organization-outline',
  ],
  0xea7f: <String>['file-add', 'new-file'],
  0xea80: <String>['file-directory-create', 'new-folder'],
  0xea81: <String>['trash', 'trashcan'],
  0xea82: <String>['clock', 'history'],
  0xea83: <String>['file-directory', 'folder', 'symbol-folder'],
  0xea84: <String>['github', 'logo-github', 'mark-github'],
  0xea85: <String>['console', 'repl', 'terminal'],
  0xea86: <String>['symbol-event', 'zap'],
  0xea87: <String>['dialog-error', 'error', 'stop'],
  0xea88: <String>['symbol-variable', 'variable'],
  0xea8a: <String>['array', 'symbol-array'],
  0xea8b: <String>[
    'symbol-module',
    'symbol-namespace',
    'symbol-object',
    'symbol-package',
  ],
  0xea8c: <String>['symbol-constructor', 'symbol-function', 'symbol-method'],
  0xea8f: <String>['symbol-boolean', 'symbol-null'],
  0xea90: <String>['symbol-number', 'symbol-numeric'],
  0xea91: <String>['symbol-struct', 'symbol-structure'],
  0xea92: <String>['symbol-parameter', 'symbol-type-parameter'],
  0xea93: <String>['symbol-key', 'symbol-text'],
  0xea94: <String>['go-to-file', 'symbol-reference'],
  0xea95: <String>['symbol-enum', 'symbol-value'],
  0xea96: <String>['symbol-ruler', 'symbol-unit'],
  0xea97: <String>['activate-breakpoints'],
  0xea98: <String>['archive'],
  0xea99: <String>['arrow-both'],
  0xea9a: <String>['arrow-down'],
  0xea9b: <String>['arrow-left', 'quick-input-back'],
  0xea9c: <String>['arrow-right'],
  0xea9d: <String>['arrow-small-down'],
  0xea9e: <String>['arrow-small-left'],
  0xea9f: <String>['arrow-small-right'],
  0xeaa0: <String>['arrow-small-up'],
  0xeaa1: <String>['arrow-up'],
  0xeaa2: <String>['bell'],
  0xeaa3: <String>['bold'],
  0xeaa4: <String>['book'],
  0xeaa5: <String>['bookmark'],
  0xeaa6: <String>['debug-breakpoint-conditional-unverified'],
  0xeaa7: <String>[
    'debug-breakpoint-conditional',
    'debug-breakpoint-conditional-disabled',
  ],
  0xeaa8: <String>['debug-breakpoint-data-unverified'],
  0xeaa9: <String>['debug-breakpoint-data', 'debug-breakpoint-data-disabled'],
  0xeaaa: <String>['debug-breakpoint-log-unverified'],
  0xeaab: <String>['debug-breakpoint-log', 'debug-breakpoint-log-disabled'],
  0xeaac: <String>['briefcase'],
  0xeaad: <String>['broadcast'],
  0xeaae: <String>['browser'],
  0xeaaf: <String>['bug'],
  0xeab0: <String>['calendar'],
  0xeab1: <String>['case-sensitive'],
  0xeab2: <String>['check', 'menu-selection'],
  0xeab3: <String>['checklist'],
  0xeab4: <String>['chevron-down', 'drop-down-button', 'tree-item-expanded'],
  0xeab5: <String>['chevron-left'],
  0xeab6: <String>['chevron-right', 'menu-submenu'],
  0xeab7: <String>['chevron-up'],
  0xeab8: <String>['chrome-close'],
  0xeab9: <String>['chrome-maximize'],
  0xeaba: <String>['chrome-minimize'],
  0xeabb: <String>['chrome-restore'],
  0xeabc: <String>[
    'circle',
    'circle-outline',
    'debug-breakpoint-unverified',
    'terminal-decoration-incomplete',
  ],
  0xeabd: <String>['circle-slash'],
  0xeabe: <String>['circuit-board'],
  0xeabf: <String>['clear-all'],
  0xeac0: <String>['clippy'],
  0xeac1: <String>['close-all'],
  0xeac2: <String>['cloud-download'],
  0xeac3: <String>['cloud-upload'],
  0xeac4: <String>['code'],
  0xeac5: <String>['collapse-all'],
  0xeac6: <String>['color-mode'],
  0xeac7: <String>['comment-discussion'],
  0xeac9: <String>['credit-card'],
  0xeacc: <String>['dash'],
  0xeacd: <String>['dashboard'],
  0xeace: <String>['database'],
  0xeacf: <String>['debug-continue'],
  0xead0: <String>['debug-disconnect'],
  0xead1: <String>['debug-pause'],
  0xead2: <String>['debug-restart'],
  0xead3: <String>['debug-start'],
  0xead4: <String>['debug-step-into'],
  0xead5: <String>['debug-step-out'],
  0xead6: <String>['debug-step-over'],
  0xead7: <String>['debug-stop'],
  0xead8: <String>['debug'],
  0xead9: <String>['device-camera-video'],
  0xeada: <String>['device-camera'],
  0xeadb: <String>['device-mobile'],
  0xeadc: <String>['diff-added'],
  0xeadd: <String>['diff-ignored'],
  0xeade: <String>['diff-modified'],
  0xeadf: <String>['diff-removed'],
  0xeae0: <String>['diff-renamed'],
  0xeae1: <String>['diff', 'diff-sidebyside'],
  0xeae2: <String>['discard'],
  0xeae3: <String>['editor-layout'],
  0xeae4: <String>['empty-window'],
  0xeae5: <String>['exclude'],
  0xeae6: <String>['extensions'],
  0xeae7: <String>['eye-closed'],
  0xeae8: <String>['file-binary'],
  0xeae9: <String>['file-code'],
  0xeaea: <String>['file-media'],
  0xeaeb: <String>['file-pdf'],
  0xeaec: <String>['file-submodule'],
  0xeaed: <String>['file-symlink-directory'],
  0xeaee: <String>['file-symlink-file'],
  0xeaef: <String>['file-zip'],
  0xeaf0: <String>['files'],
  0xeaf1: <String>['filter'],
  0xeaf2: <String>['flame'],
  0xeaf3: <String>['fold-down'],
  0xeaf4: <String>['fold-up'],
  0xeaf5: <String>['fold'],
  0xeaf6: <String>['folder-active'],
  0xeaf7: <String>['folder-opened'],
  0xeaf8: <String>['gear'],
  0xeaf9: <String>['gift'],
  0xeafa: <String>['gist-secret'],
  0xeafb: <String>['gist'],
  0xeafc: <String>['git-commit'],
  0xeafd: <String>['compare-changes', 'git-compare'],
  0xeafe: <String>['git-merge'],
  0xeaff: <String>['github-action'],
  0xeb00: <String>['github-alt'],
  0xeb01: <String>['globe'],
  0xeb02: <String>['grabber'],
  0xeb03: <String>['graph'],
  0xeb04: <String>['gripper'],
  0xeb05: <String>['heart'],
  0xeb06: <String>['home'],
  0xeb07: <String>['horizontal-rule'],
  0xeb08: <String>['hubot'],
  0xeb09: <String>['inbox'],
  0xeb0b: <String>['issue-reopened'],
  0xeb0c: <String>['issues'],
  0xeb0d: <String>['italic'],
  0xeb0e: <String>['jersey'],
  0xeb0f: <String>['bracket', 'json'],
  0xeb10: <String>['kebab-vertical'],
  0xeb11: <String>['key'],
  0xeb12: <String>['law'],
  0xeb13: <String>['lightbulb-autofix'],
  0xeb14: <String>['link-external'],
  0xeb15: <String>['link'],
  0xeb16: <String>['list-ordered'],
  0xeb17: <String>['list-unordered'],
  0xeb18: <String>['live-share'],
  0xeb19: <String>['loading', 'tree-item-loading'],
  0xeb1a: <String>['location'],
  0xeb1b: <String>['mail-read'],
  0xeb1c: <String>['mail'],
  0xeb1d: <String>['markdown'],
  0xeb1e: <String>['megaphone'],
  0xeb1f: <String>['mention'],
  0xeb20: <String>['git-pull-request-milestone', 'milestone'],
  0xeb21: <String>['mortar-board'],
  0xeb22: <String>['move'],
  0xeb23: <String>['multiple-windows'],
  0xeb24: <String>['mute'],
  0xeb25: <String>['no-newline'],
  0xeb26: <String>['note'],
  0xeb27: <String>['octoface'],
  0xeb28: <String>['open-preview'],
  0xeb29: <String>['package'],
  0xeb2a: <String>['paintcan'],
  0xeb2b: <String>['pin'],
  0xeb2c: <String>['play', 'run'],
  0xeb2d: <String>['plug'],
  0xeb2e: <String>['preserve-case'],
  0xeb2f: <String>['preview'],
  0xeb30: <String>['project'],
  0xeb31: <String>['pulse'],
  0xeb32: <String>['question'],
  0xeb33: <String>['quote'],
  0xeb34: <String>['radio-tower'],
  0xeb35: <String>['reactions'],
  0xeb36: <String>['references'],
  0xeb37: <String>['refresh'],
  0xeb38: <String>['regex'],
  0xeb39: <String>['remote-explorer'],
  0xeb3a: <String>['remote'],
  0xeb3b: <String>['remove'],
  0xeb3c: <String>['replace-all'],
  0xeb3d: <String>['replace'],
  0xeb3e: <String>['repo-clone'],
  0xeb3f: <String>['repo-force-push'],
  0xeb40: <String>['repo-pull'],
  0xeb41: <String>['repo-push'],
  0xeb42: <String>['report'],
  0xeb43: <String>['request-changes'],
  0xeb44: <String>['rocket'],
  0xeb45: <String>['root-folder-opened'],
  0xeb46: <String>['root-folder'],
  0xeb47: <String>['rss'],
  0xeb48: <String>['ruby'],
  0xeb49: <String>['save-all'],
  0xeb4a: <String>['save-as'],
  0xeb4b: <String>['save'],
  0xeb4c: <String>['screen-full'],
  0xeb4d: <String>['screen-normal'],
  0xeb4e: <String>['search-stop'],
  0xeb50: <String>['server'],
  0xeb51: <String>['settings-gear'],
  0xeb52: <String>['settings'],
  0xeb53: <String>['shield'],
  0xeb54: <String>['smiley'],
  0xeb55: <String>['sort-precedence'],
  0xeb56: <String>['split-horizontal'],
  0xeb57: <String>['split-vertical'],
  0xeb58: <String>['squirrel'],
  0xeb59: <String>['star-full'],
  0xeb5a: <String>['star-half'],
  0xeb5b: <String>['symbol-class'],
  0xeb5c: <String>['symbol-color', 'symbol-customcolor'],
  0xeb5d: <String>['symbol-constant'],
  0xeb5e: <String>['symbol-enum-member'],
  0xeb5f: <String>['symbol-field'],
  0xeb60: <String>['symbol-file'],
  0xeb61: <String>['symbol-interface'],
  0xeb62: <String>['symbol-keyword'],
  0xeb63: <String>['symbol-misc'],
  0xeb64: <String>['symbol-operator'],
  0xeb65: <String>['symbol-property', 'wrench', 'wrench-subaction'],
  0xeb66: <String>['symbol-snippet'],
  0xeb67: <String>['tasklist'],
  0xeb68: <String>['telescope'],
  0xeb69: <String>['text-size'],
  0xeb6a: <String>['three-bars'],
  0xeb6b: <String>['thumbsdown'],
  0xeb6c: <String>['thumbsup'],
  0xeb6d: <String>['tools'],
  0xeb6e: <String>['scrollbar-button-down', 'triangle-down'],
  0xeb6f: <String>['scrollbar-button-left', 'triangle-left'],
  0xeb70: <String>['scrollbar-button-right', 'triangle-right'],
  0xeb71: <String>['scrollbar-button-up', 'triangle-up'],
  0xeb72: <String>['twitter'],
  0xeb73: <String>['unfold'],
  0xeb74: <String>['unlock'],
  0xeb75: <String>['unmute'],
  0xeb76: <String>['unverified'],
  0xeb77: <String>['verified'],
  0xeb78: <String>['versions'],
  0xeb79: <String>['vm-active'],
  0xeb7a: <String>['vm-outline'],
  0xeb7b: <String>['vm-running'],
  0xeb7c: <String>['watch'],
  0xeb7d: <String>['whitespace'],
  0xeb7e: <String>['whole-word'],
  0xeb7f: <String>['window'],
  0xeb80: <String>['word-wrap'],
  0xeb81: <String>['zoom-in'],
  0xeb82: <String>['zoom-out'],
  0xeb83: <String>['list-filter', 'tree-filter-on-type-on'],
  0xeb84: <String>['list-flat'],
  0xeb85: <String>['list-selection', 'selection', 'tree-filter-on-type-off'],
  0xeb86: <String>['list-tree'],
  0xeb87: <String>['debug-breakpoint-function-unverified'],
  0xeb88: <String>[
    'debug-breakpoint-function',
    'debug-breakpoint-function-disabled',
  ],
  0xeb89: <String>['debug-stackframe-active'],
  0xeb8a: <String>[
    'circle-small-filled',
    'debug-stackframe-dot',
    'terminal-decoration-mark',
  ],
  0xeb8b: <String>['debug-stackframe', 'debug-stackframe-focused'],
  0xeb8c: <String>['debug-breakpoint-unsupported'],
  0xeb8d: <String>['symbol-string'],
  0xeb8e: <String>['debug-reverse-continue'],
  0xeb8f: <String>['debug-step-back'],
  0xeb90: <String>['debug-restart-frame'],
  0xeb91: <String>['debug-alt'],
  0xeb92: <String>['call-incoming'],
  0xeb93: <String>['call-outgoing'],
  0xeb94: <String>['menu'],
  0xeb95: <String>['expand-all'],
  0xeb96: <String>['feedback', 'git-pull-request-reviewer'],
  0xeb97: <String>['group-by-ref-type'],
  0xeb98: <String>['ungroup-by-ref-type'],
  0xeb99: <String>['account', 'git-pull-request-assignee'],
  0xeb9a: <String>['bell-dot'],
  0xeb9b: <String>['debug-console'],
  0xeb9c: <String>['library'],
  0xeb9d: <String>['output'],
  0xeb9e: <String>['run-all'],
  0xeb9f: <String>['sync-ignored'],
  0xeba0: <String>['pinned'],
  0xeba1: <String>['github-inverted'],
  0xeba2: <String>['server-process'],
  0xeba3: <String>['server-environment'],
  0xeba4: <String>['issue-closed', 'pass'],
  0xeba5: <String>['stop-circle'],
  0xeba6: <String>['play-circle'],
  0xeba7: <String>['record'],
  0xeba8: <String>['debug-alt-small'],
  0xeba9: <String>['vm-connect'],
  0xebaa: <String>['cloud'],
  0xebab: <String>['merge'],
  0xebac: <String>['export'],
  0xebad: <String>['graph-left'],
  0xebae: <String>['magnet'],
  0xebaf: <String>['notebook'],
  0xebb0: <String>['redo'],
  0xebb1: <String>['check-all'],
  0xebb2: <String>['pinned-dirty'],
  0xebb3: <String>['pass-filled'],
  0xebb4: <String>['circle-large-filled'],
  0xebb5: <String>['circle-large', 'circle-large-outline'],
  0xebb6: <String>['combine', 'gather'],
  0xebb7: <String>['table'],
  0xebb8: <String>['variable-group'],
  0xebb9: <String>['type-hierarchy'],
  0xebba: <String>['type-hierarchy-sub'],
  0xebbb: <String>['type-hierarchy-super'],
  0xebbc: <String>['git-pull-request-create'],
  0xebbd: <String>['run-above'],
  0xebbe: <String>['run-below'],
  0xebbf: <String>['notebook-template'],
  0xebc0: <String>['debug-rerun'],
  0xebc1: <String>['workspace-trusted'],
  0xebc2: <String>['workspace-untrusted'],
  0xebc3: <String>['workspace-unknown', 'workspace-unspecified'],
  0xebc4: <String>['terminal-cmd'],
  0xebc5: <String>['terminal-debian'],
  0xebc6: <String>['terminal-linux'],
  0xebc7: <String>['terminal-powershell'],
  0xebc8: <String>['terminal-tmux'],
  0xebc9: <String>['terminal-ubuntu'],
  0xebca: <String>['terminal-bash'],
  0xebcb: <String>['arrow-swap'],
  0xebcc: <String>['copy'],
  0xebcd: <String>['person-add'],
  0xebce: <String>['filter-filled'],
  0xebcf: <String>['wand'],
  0xebd0: <String>['debug-line-by-line'],
  0xebd1: <String>['inspect'],
  0xebd2: <String>['layers'],
  0xebd3: <String>['layers-dot'],
  0xebd4: <String>['layers-active'],
  0xebd5: <String>['compass'],
  0xebd6: <String>['compass-dot'],
  0xebd7: <String>['compass-active'],
  0xebd8: <String>['azure'],
  0xebd9: <String>['debug-breakpoint-pending', 'issue-draft'],
  0xebda: <String>['git-pull-request-closed'],
  0xebdb: <String>['git-pull-request-draft'],
  0xebdc: <String>['debug-all'],
  0xebdd: <String>['debug-coverage'],
  0xebde: <String>['run-errors'],
  0xebdf: <String>['folder-library'],
  0xebe0: <String>['debug-continue-small'],
  0xebe1: <String>['beaker-stop'],
  0xebe2: <String>['graph-line'],
  0xebe3: <String>['graph-scatter'],
  0xebe4: <String>['pie-chart'],
  0xebe5: <String>['bracket-dot'],
  0xebe6: <String>['bracket-error'],
  0xebe7: <String>['lock-small'],
  0xebe8: <String>['azure-devops'],
  0xebe9: <String>['verified-filled'],
  0xebea: <String>['newline'],
  0xebeb: <String>['layout'],
  0xebec: <String>['layout-activitybar-left'],
  0xebed: <String>['layout-activitybar-right'],
  0xebee: <String>['layout-panel-left'],
  0xebef: <String>['layout-panel-center'],
  0xebf0: <String>['layout-panel-justify'],
  0xebf1: <String>['layout-panel-right'],
  0xebf2: <String>['layout-panel'],
  0xebf3: <String>['layout-sidebar-left'],
  0xebf4: <String>['layout-sidebar-right'],
  0xebf5: <String>['layout-statusbar'],
  0xebf6: <String>['layout-menubar'],
  0xebf7: <String>['layout-centered'],
  0xebf8: <String>['target'],
  0xebf9: <String>['indent'],
  0xebfa: <String>['record-small'],
  0xebfb: <String>['error-small', 'terminal-decoration-error'],
  0xebfc: <String>['arrow-circle-down'],
  0xebfd: <String>['arrow-circle-left'],
  0xebfe: <String>['arrow-circle-right'],
  0xebff: <String>['arrow-circle-up'],
  0xec00: <String>['layout-sidebar-right-off'],
  0xec01: <String>['layout-panel-off'],
  0xec02: <String>['layout-sidebar-left-off'],
  0xec03: <String>['blank'],
  0xec04: <String>['heart-filled'],
  0xec05: <String>['fold-horizontal', 'map', 'map-horizontal'],
  0xec06: <String>[
    'fold-horizontal-filled',
    'map-filled',
    'map-horizontal-filled',
  ],
  0xec07: <String>['circle-small'],
  0xec08: <String>['bell-slash'],
  0xec09: <String>['bell-slash-dot'],
  0xec0a: <String>['comment-unresolved'],
  0xec0b: <String>['git-pull-request-go-to-changes'],
  0xec0c: <String>['git-pull-request-new-changes'],
  0xec0d: <String>['search-fuzzy'],
  0xec0e: <String>['comment-draft'],
  0xec0f: <String>['send'],
  0xec10: <String>['sparkle'],
  0xec11: <String>['insert'],
  0xec12: <String>['mic'],
  0xec13: <String>['thumbsdown-filled'],
  0xec14: <String>['thumbsup-filled'],
  0xec15: <String>['coffee'],
  0xec16: <String>['snake'],
  0xec17: <String>['game'],
  0xec18: <String>['vr'],
  0xec19: <String>['chip'],
  0xec1a: <String>['piano'],
  0xec1b: <String>['music'],
  0xec1c: <String>['mic-filled'],
  0xec1d: <String>['git-fetch', 'repo-fetch'],
  0xec1e: <String>['copilot'],
  0xec1f: <String>['lightbulb-sparkle', 'lightbulb-sparkle-autofix'],
  0xec20: <String>['robot'],
  0xec21: <String>['sparkle-filled'],
  0xec22: <String>['diff-single'],
  0xec23: <String>['diff-multiple'],
  0xec24: <String>['surround-with'],
  0xec25: <String>['share'],
  0xec26: <String>['git-stash'],
  0xec27: <String>['git-stash-apply'],
  0xec28: <String>['git-stash-pop'],
  0xec29: <String>['vscode'],
  0xec2a: <String>['vscode-insiders'],
  0xec2b: <String>['code-oss'],
  0xec2c: <String>['run-coverage'],
  0xec2d: <String>['run-all-coverage'],
  0xec2e: <String>['coverage'],
  0xec2f: <String>['github-project'],
  0xec30: <String>['fold-vertical', 'map-vertical'],
  0xec31: <String>['fold-vertical-filled', 'map-vertical-filled'],
  0xec32: <String>['go-to-search'],
  0xec33: <String>['percentage', 'sort-percentage'],
  0xec34: <String>['attach'],
  0xec35: <String>['go-to-editing-session'],
  0xec36: <String>['edit-session'],
  0xec37: <String>['code-review'],
  0xec38: <String>['copilot-warning'],
  0xec39: <String>['python'],
  0xec3a: <String>['copilot-large'],
  0xec3b: <String>['copilot-warning-large'],
  0xec3c: <String>['keyboard-tab'],
  0xec3d: <String>['copilot-blocked'],
  0xec3e: <String>['copilot-not-connected'],
  0xec3f: <String>['flag'],
  0xec40: <String>['lightbulb-empty'],
  0xec41: <String>['symbol-method-arrow'],
  0xec42: <String>['copilot-unavailable'],
  0xec43: <String>['repo-pinned'],
  0xec44: <String>['keyboard-tab-above'],
  0xec45: <String>['keyboard-tab-below'],
  0xec46: <String>['git-pull-request-done'],
  0xec47: <String>['mcp'],
  0xec48: <String>['extensions-large'],
  0xec49: <String>['layout-panel-dock'],
  0xec4a: <String>['layout-sidebar-left-dock'],
  0xec4b: <String>['layout-sidebar-right-dock'],
  0xec4c: <String>['copilot-in-progress'],
  0xec4d: <String>['copilot-error'],
  0xec4e: <String>['copilot-success'],
  0xec4f: <String>['chat-sparkle'],
  0xec50: <String>['search-sparkle'],
  0xec51: <String>['edit-sparkle'],
  0xec52: <String>['copilot-snooze'],
  0xec53: <String>['send-to-remote-agent'],
  0xec54: <String>['comment-discussion-sparkle'],
  0xec55: <String>['chat-sparkle-warning'],
  0xec56: <String>['chat-sparkle-error'],
  0xec57: <String>['collection'],
  0xec58: <String>['new-collection'],
  0xec59: <String>['thinking'],
  0xec5a: <String>['build'],
  0xec5b: <String>['comment-discussion-quote'],
  0xec5c: <String>['cursor'],
  0xec5d: <String>['eraser'],
  0xec5e: <String>['file-text'],
  0xec60: <String>['quotes'],
  0xec61: <String>['rename'],
  0xec62: <String>['run-with-deps'],
  0xec63: <String>['debug-connected'],
  0xec64: <String>['strikethrough'],
  0xec65: <String>['open-in-product'],
  0xec66: <String>['index-zero'],
  0xec67: <String>['agent'],
  0xec68: <String>['edit-code'],
  0xec69: <String>['repo-selected'],
  0xec6a: <String>['skip'],
  0xec6b: <String>['merge-into'],
  0xec6c: <String>['git-branch-changes'],
  0xec6d: <String>['git-branch-staged-changes'],
  0xec6e: <String>['git-branch-conflicts'],
  0xec6f: <String>['git-branch', 'git-branch-create', 'git-branch-delete'],
  0xec70: <String>['search-large'],
  0xec71: <String>['terminal-git-bash'],
  0xec72: <String>['window-active'],
  0xec73: <String>['forward'],
  0xec74: <String>['download'],
  0xec75: <String>['clockface'],
  0xec76: <String>['unarchive'],
  0xec77: <String>['session-in-progress'],
  0xec78: <String>['collection-small'],
  0xec79: <String>['vm-small'],
  0xec7a: <String>['cloud-small'],
  0xec7b: <String>['add-small'],
  0xec7c: <String>['remove-small'],
  0xec7d: <String>['worktree-small'],
  0xec7e: <String>['worktree'],
  0xec7f: <String>['screen-cut'],
  0xec80: <String>['ask'],
  0xec81: <String>['openai'],
  0xec82: <String>['claude'],
  0xec83: <String>['open-in-window'],
  0xec84: <String>['new-session'],
  0xec85: <String>['terminal-secure'],
  0xec86: <String>['chat-import'],
  0xec87: <String>['chat-export'],
  0xec88: <String>['share-window'],
  0xec89: <String>['circle-slash-compact'],
  0xec8a: <String>['copilot-compact'],
  0xec8b: <String>['folder-opened-compact'],
  0xec8c: <String>['folder-compact'],
  0xec8d: <String>['gear-compact'],
  0xec8e: <String>['git-branch-compact'],
  0xec8f: <String>['library-compact'],
  0xec90: <String>['record-keys-compact'],
  0xec91: <String>['remote-compact'],
  0xec92: <String>['repo-forked-compact'],
  0xec93: <String>['repo-compact'],
  0xec94: <String>['shield-compact'],
  0xec95: <String>['sparkle-compact'],
  0xec96: <String>['symbol-color-compact'],
  0xec97: <String>['window-compact'],
  0xec98: <String>['error-compact'],
  0xec99: <String>['warning-compact'],
  0xec9a: <String>['pass-compact'],
  0xec9b: <String>['important'],
  0xec9c: <String>['important-compact'],
  0xec9d: <String>['rocket-compact'],
  0xec9e: <String>['unpin'],
  0xec9f: <String>['add-compact'],
  0xeca0: <String>['attach-compact'],
  0xeca1: <String>['beaker-compact'],
  0xeca2: <String>['check-compact'],
  0xeca3: <String>['checklist-compact'],
  0xeca4: <String>['chevron-down-compact'],
  0xeca5: <String>['chevron-left-compact'],
  0xeca6: <String>['chevron-right-compact'],
  0xeca7: <String>['chevron-up-compact'],
  0xeca8: <String>['circle-filled-compact'],
  0xeca9: <String>['circle-small-filled-compact'],
  0xecaa: <String>['close-compact'],
  0xecab: <String>['collapse-all-compact'],
  0xecac: <String>['comment-compact'],
  0xecad: <String>['comment-unresolved-compact'],
  0xecae: <String>['debug-connected-compact'],
  0xecaf: <String>['debug-disconnect-compact'],
  0xecb0: <String>['edit-compact'],
  0xecb1: <String>['file-media-compact'],
  0xecb3: <String>['lightbulb-compact'],
  0xecb4: <String>['loading-compact'],
  0xecb5: <String>['pass-filled-compact'],
  0xecb6: <String>['project-compact'],
  0xecb7: <String>['refresh-compact'],
  0xecb8: <String>['search-compact'],
  0xecb9: <String>['session-in-progress-compact'],
  0xecba: <String>['sync-compact'],
  0xecbb: <String>['terminal-compact'],
  0xecbc: <String>['vm-pending'],
  0xecbd: <String>['worktree-compact'],
  0xecbe: <String>['developer-tools'],
  0xecbf: <String>['cloud-compact'],
  0xecc0: <String>['agent-compact'],
  0xecc1: <String>['ask-compact'],
  0xecc2: <String>['settings-compact'],
  0xecc3: <String>['vm-compact'],
  0xecc4: <String>['run-compact'],
  0xecc5: <String>['git-pull-request-comment'],
  0xecc6: <String>['git-pull-request-error'],
  0xecc7: <String>['right-panel-hide'],
  0xecc8: <String>['right-panel-show'],
  0xecc9: <String>['vscode-insiders-outline'],
  0xecca: <String>['vscode-outline'],
  0xeccb: <String>['voice-mode'],
  0xeccc: <String>['voice-mode-compact'],
  0xeccd: <String>['mic-download'],
  0xecce: <String>['mic-download-compact'],
  0xeccf: <String>['voice-mode-download'],
  0xecd0: <String>['voice-mode-download-compact'],
  0xecd1: <String>['google-gemini'],
  0xecd2: <String>['kimi'],
  0xecd3: <String>['microsoft'],
  0xecd4: <String>['fish1-happy'],
  0xecd5: <String>['fish1-neutral'],
  0xecd6: <String>['fish1-sad'],
  0xecd7: <String>['fish1-very-sad'],
  0xecd8: <String>['fish2-happy'],
  0xecd9: <String>['fish2-neutral'],
  0xecda: <String>['fish2-sad'],
  0xecdb: <String>['fish2-very-sad'],
  0xecdc: <String>['fish3-happy'],
  0xecdd: <String>['fish3-neutral'],
  0xecde: <String>['fish3-sad'],
  0xecdf: <String>['fish3-very-sad'],
  0xece0: <String>['fish4-happy'],
  0xece1: <String>['fish4-neutral'],
  0xece2: <String>['fish4-sad'],
  0xece3: <String>['fish4-very-sad'],
  0xece4: <String>['person-voice'],
  0xece5: <String>['person-voice-compact'],
  0xece6: <String>['person-voice-filled'],
  0xece7: <String>['person-voice-filled-compact'],
  0xece8: <String>['cloud-download-compact'],
  0xece9: <String>['cloud-upload-compact'],
  0xecea: <String>['mic-compact'],
  0xeceb: <String>['arrow-up-compact'],
  0xecec: <String>['xai'],
  0xeced: <String>['arrow-circle-up-sparkle'],
  0xecee: <String>['close-small'],
  0xecef: <String>['book-compact'],
  0xecf0: <String>['mic-off'],
  0xecf1: <String>['mic-off-compact'],
  0xecf2: <String>['copilot-dot'],
  0xecf3: <String>['copilot-dot-compact'],
  0xecf4: <String>['layout-density-compact'],
  0xecf5: <String>['layout-density-default'],
  0xecf6: <String>['gripper-corner'],
  0xecf7: <String>['metered-connection'],
  0xecf8: <String>['report-question'],
  0xecf9: <String>['trophy'],
  0xecfa: <String>['compare'],
  0xecfb: <String>['git-branch-checkout'],
};

/// Code point -> canonical [IconData] (the alphabetically first name).
const Map<int, IconData> codiconIconsByCodepoint = <int, IconData>{
  0xea60: Codicon.add,
  0xea61: Codicon.lightBulb,
  0xea62: Codicon.repo,
  0xea63: Codicon.gistFork,
  0xea64: Codicon.gitPullRequest,
  0xea65: Codicon.keyboard,
  0xea66: Codicon.gitPullRequestLabel,
  0xea67: Codicon.person,
  0xea68: Codicon.sourceControl,
  0xea69: Codicon.mirror,
  0xea6a: Codicon.star,
  0xea6b: Codicon.comment,
  0xea6c: Codicon.alert,
  0xea6d: Codicon.search,
  0xea6e: Codicon.logOut,
  0xea6f: Codicon.logIn,
  0xea70: Codicon.eye,
  0xea71: Codicon.circleFilled,
  0xea72: Codicon.primitiveSquare,
  0xea73: Codicon.edit,
  0xea74: Codicon.dialogInfo,
  0xea75: Codicon.gistPrivate,
  0xea76: Codicon.close,
  0xea77: Codicon.repoSync,
  0xea78: Codicon.clone,
  0xea79: Codicon.beaker,
  0xea7a: Codicon.deviceDesktop,
  0xea7b: Codicon.file,
  0xea7c: Codicon.ellipsis,
  0xea7d: Codicon.mailReply,
  0xea7e: Codicon.organization,
  0xea7f: Codicon.fileAdd,
  0xea80: Codicon.fileDirectoryCreate,
  0xea81: Codicon.trash,
  0xea82: Codicon.clock,
  0xea83: Codicon.fileDirectory,
  0xea84: Codicon.github,
  0xea85: Codicon.console,
  0xea86: Codicon.symbolEvent,
  0xea87: Codicon.dialogError,
  0xea88: Codicon.symbolVariable,
  0xea8a: Codicon.array,
  0xea8b: Codicon.symbolModule,
  0xea8c: Codicon.symbolConstructor,
  0xea8f: Codicon.symbolBoolean,
  0xea90: Codicon.symbolNumber,
  0xea91: Codicon.symbolStruct,
  0xea92: Codicon.symbolParameter,
  0xea93: Codicon.symbolKey,
  0xea94: Codicon.goToFile,
  0xea95: Codicon.symbolEnum,
  0xea96: Codicon.symbolRuler,
  0xea97: Codicon.activateBreakpoints,
  0xea98: Codicon.archive,
  0xea99: Codicon.arrowBoth,
  0xea9a: Codicon.arrowDown,
  0xea9b: Codicon.arrowLeft,
  0xea9c: Codicon.arrowRight,
  0xea9d: Codicon.arrowSmallDown,
  0xea9e: Codicon.arrowSmallLeft,
  0xea9f: Codicon.arrowSmallRight,
  0xeaa0: Codicon.arrowSmallUp,
  0xeaa1: Codicon.arrowUp,
  0xeaa2: Codicon.bell,
  0xeaa3: Codicon.bold,
  0xeaa4: Codicon.book,
  0xeaa5: Codicon.bookmark,
  0xeaa6: Codicon.debugBreakpointConditionalUnverified,
  0xeaa7: Codicon.debugBreakpointConditional,
  0xeaa8: Codicon.debugBreakpointDataUnverified,
  0xeaa9: Codicon.debugBreakpointData,
  0xeaaa: Codicon.debugBreakpointLogUnverified,
  0xeaab: Codicon.debugBreakpointLog,
  0xeaac: Codicon.briefcase,
  0xeaad: Codicon.broadcast,
  0xeaae: Codicon.browser,
  0xeaaf: Codicon.bug,
  0xeab0: Codicon.calendar,
  0xeab1: Codicon.caseSensitive,
  0xeab2: Codicon.check,
  0xeab3: Codicon.checklist,
  0xeab4: Codicon.chevronDown,
  0xeab5: Codicon.chevronLeft,
  0xeab6: Codicon.chevronRight,
  0xeab7: Codicon.chevronUp,
  0xeab8: Codicon.chromeClose,
  0xeab9: Codicon.chromeMaximize,
  0xeaba: Codicon.chromeMinimize,
  0xeabb: Codicon.chromeRestore,
  0xeabc: Codicon.circle,
  0xeabd: Codicon.circleSlash,
  0xeabe: Codicon.circuitBoard,
  0xeabf: Codicon.clearAll,
  0xeac0: Codicon.clippy,
  0xeac1: Codicon.closeAll,
  0xeac2: Codicon.cloudDownload,
  0xeac3: Codicon.cloudUpload,
  0xeac4: Codicon.code,
  0xeac5: Codicon.collapseAll,
  0xeac6: Codicon.colorMode,
  0xeac7: Codicon.commentDiscussion,
  0xeac9: Codicon.creditCard,
  0xeacc: Codicon.dash,
  0xeacd: Codicon.dashboard,
  0xeace: Codicon.database,
  0xeacf: Codicon.debugContinue,
  0xead0: Codicon.debugDisconnect,
  0xead1: Codicon.debugPause,
  0xead2: Codicon.debugRestart,
  0xead3: Codicon.debugStart,
  0xead4: Codicon.debugStepInto,
  0xead5: Codicon.debugStepOut,
  0xead6: Codicon.debugStepOver,
  0xead7: Codicon.debugStop,
  0xead8: Codicon.debug,
  0xead9: Codicon.deviceCameraVideo,
  0xeada: Codicon.deviceCamera,
  0xeadb: Codicon.deviceMobile,
  0xeadc: Codicon.diffAdded,
  0xeadd: Codicon.diffIgnored,
  0xeade: Codicon.diffModified,
  0xeadf: Codicon.diffRemoved,
  0xeae0: Codicon.diffRenamed,
  0xeae1: Codicon.diff,
  0xeae2: Codicon.discard,
  0xeae3: Codicon.editorLayout,
  0xeae4: Codicon.emptyWindow,
  0xeae5: Codicon.exclude,
  0xeae6: Codicon.extensions,
  0xeae7: Codicon.eyeClosed,
  0xeae8: Codicon.fileBinary,
  0xeae9: Codicon.fileCode,
  0xeaea: Codicon.fileMedia,
  0xeaeb: Codicon.filePdf,
  0xeaec: Codicon.fileSubmodule,
  0xeaed: Codicon.fileSymlinkDirectory,
  0xeaee: Codicon.fileSymlinkFile,
  0xeaef: Codicon.fileZip,
  0xeaf0: Codicon.files,
  0xeaf1: Codicon.filter,
  0xeaf2: Codicon.flame,
  0xeaf3: Codicon.foldDown,
  0xeaf4: Codicon.foldUp,
  0xeaf5: Codicon.fold,
  0xeaf6: Codicon.folderActive,
  0xeaf7: Codicon.folderOpened,
  0xeaf8: Codicon.gear,
  0xeaf9: Codicon.gift,
  0xeafa: Codicon.gistSecret,
  0xeafb: Codicon.gist,
  0xeafc: Codicon.gitCommit,
  0xeafd: Codicon.compareChanges,
  0xeafe: Codicon.gitMerge,
  0xeaff: Codicon.githubAction,
  0xeb00: Codicon.githubAlt,
  0xeb01: Codicon.globe,
  0xeb02: Codicon.grabber,
  0xeb03: Codicon.graph,
  0xeb04: Codicon.gripper,
  0xeb05: Codicon.heart,
  0xeb06: Codicon.home,
  0xeb07: Codicon.horizontalRule,
  0xeb08: Codicon.hubot,
  0xeb09: Codicon.inbox,
  0xeb0b: Codicon.issueReopened,
  0xeb0c: Codicon.issues,
  0xeb0d: Codicon.italic,
  0xeb0e: Codicon.jersey,
  0xeb0f: Codicon.bracket,
  0xeb10: Codicon.kebabVertical,
  0xeb11: Codicon.key,
  0xeb12: Codicon.law,
  0xeb13: Codicon.lightbulbAutofix,
  0xeb14: Codicon.linkExternal,
  0xeb15: Codicon.link,
  0xeb16: Codicon.listOrdered,
  0xeb17: Codicon.listUnordered,
  0xeb18: Codicon.liveShare,
  0xeb19: Codicon.loading,
  0xeb1a: Codicon.location,
  0xeb1b: Codicon.mailRead,
  0xeb1c: Codicon.mail,
  0xeb1d: Codicon.markdown,
  0xeb1e: Codicon.megaphone,
  0xeb1f: Codicon.mention,
  0xeb20: Codicon.gitPullRequestMilestone,
  0xeb21: Codicon.mortarBoard,
  0xeb22: Codicon.move,
  0xeb23: Codicon.multipleWindows,
  0xeb24: Codicon.mute,
  0xeb25: Codicon.noNewline,
  0xeb26: Codicon.note,
  0xeb27: Codicon.octoface,
  0xeb28: Codicon.openPreview,
  0xeb29: Codicon.package,
  0xeb2a: Codicon.paintcan,
  0xeb2b: Codicon.pin,
  0xeb2c: Codicon.play,
  0xeb2d: Codicon.plug,
  0xeb2e: Codicon.preserveCase,
  0xeb2f: Codicon.preview,
  0xeb30: Codicon.project,
  0xeb31: Codicon.pulse,
  0xeb32: Codicon.question,
  0xeb33: Codicon.quote,
  0xeb34: Codicon.radioTower,
  0xeb35: Codicon.reactions,
  0xeb36: Codicon.references,
  0xeb37: Codicon.refresh,
  0xeb38: Codicon.regex,
  0xeb39: Codicon.remoteExplorer,
  0xeb3a: Codicon.remote,
  0xeb3b: Codicon.remove,
  0xeb3c: Codicon.replaceAll,
  0xeb3d: Codicon.replace,
  0xeb3e: Codicon.repoClone,
  0xeb3f: Codicon.repoForcePush,
  0xeb40: Codicon.repoPull,
  0xeb41: Codicon.repoPush,
  0xeb42: Codicon.report,
  0xeb43: Codicon.requestChanges,
  0xeb44: Codicon.rocket,
  0xeb45: Codicon.rootFolderOpened,
  0xeb46: Codicon.rootFolder,
  0xeb47: Codicon.rss,
  0xeb48: Codicon.ruby,
  0xeb49: Codicon.saveAll,
  0xeb4a: Codicon.saveAs,
  0xeb4b: Codicon.save,
  0xeb4c: Codicon.screenFull,
  0xeb4d: Codicon.screenNormal,
  0xeb4e: Codicon.searchStop,
  0xeb50: Codicon.server,
  0xeb51: Codicon.settingsGear,
  0xeb52: Codicon.settings,
  0xeb53: Codicon.shield,
  0xeb54: Codicon.smiley,
  0xeb55: Codicon.sortPrecedence,
  0xeb56: Codicon.splitHorizontal,
  0xeb57: Codicon.splitVertical,
  0xeb58: Codicon.squirrel,
  0xeb59: Codicon.starFull,
  0xeb5a: Codicon.starHalf,
  0xeb5b: Codicon.symbolClass,
  0xeb5c: Codicon.symbolColor,
  0xeb5d: Codicon.symbolConstant,
  0xeb5e: Codicon.symbolEnumMember,
  0xeb5f: Codicon.symbolField,
  0xeb60: Codicon.symbolFile,
  0xeb61: Codicon.symbolInterface,
  0xeb62: Codicon.symbolKeyword,
  0xeb63: Codicon.symbolMisc,
  0xeb64: Codicon.symbolOperator,
  0xeb65: Codicon.symbolProperty,
  0xeb66: Codicon.symbolSnippet,
  0xeb67: Codicon.tasklist,
  0xeb68: Codicon.telescope,
  0xeb69: Codicon.textSize,
  0xeb6a: Codicon.threeBars,
  0xeb6b: Codicon.thumbsdown,
  0xeb6c: Codicon.thumbsup,
  0xeb6d: Codicon.tools,
  0xeb6e: Codicon.scrollbarButtonDown,
  0xeb6f: Codicon.scrollbarButtonLeft,
  0xeb70: Codicon.scrollbarButtonRight,
  0xeb71: Codicon.scrollbarButtonUp,
  0xeb72: Codicon.twitter,
  0xeb73: Codicon.unfold,
  0xeb74: Codicon.unlock,
  0xeb75: Codicon.unmute,
  0xeb76: Codicon.unverified,
  0xeb77: Codicon.verified,
  0xeb78: Codicon.versions,
  0xeb79: Codicon.vmActive,
  0xeb7a: Codicon.vmOutline,
  0xeb7b: Codicon.vmRunning,
  0xeb7c: Codicon.watch,
  0xeb7d: Codicon.whitespace,
  0xeb7e: Codicon.wholeWord,
  0xeb7f: Codicon.window,
  0xeb80: Codicon.wordWrap,
  0xeb81: Codicon.zoomIn,
  0xeb82: Codicon.zoomOut,
  0xeb83: Codicon.listFilter,
  0xeb84: Codicon.listFlat,
  0xeb85: Codicon.listSelection,
  0xeb86: Codicon.listTree,
  0xeb87: Codicon.debugBreakpointFunctionUnverified,
  0xeb88: Codicon.debugBreakpointFunction,
  0xeb89: Codicon.debugStackframeActive,
  0xeb8a: Codicon.circleSmallFilled,
  0xeb8b: Codicon.debugStackframe,
  0xeb8c: Codicon.debugBreakpointUnsupported,
  0xeb8d: Codicon.symbolString,
  0xeb8e: Codicon.debugReverseContinue,
  0xeb8f: Codicon.debugStepBack,
  0xeb90: Codicon.debugRestartFrame,
  0xeb91: Codicon.debugAlt,
  0xeb92: Codicon.callIncoming,
  0xeb93: Codicon.callOutgoing,
  0xeb94: Codicon.menu,
  0xeb95: Codicon.expandAll,
  0xeb96: Codicon.feedback,
  0xeb97: Codicon.groupByRefType,
  0xeb98: Codicon.ungroupByRefType,
  0xeb99: Codicon.account,
  0xeb9a: Codicon.bellDot,
  0xeb9b: Codicon.debugConsole,
  0xeb9c: Codicon.library,
  0xeb9d: Codicon.output,
  0xeb9e: Codicon.runAll,
  0xeb9f: Codicon.syncIgnored,
  0xeba0: Codicon.pinned,
  0xeba1: Codicon.githubInverted,
  0xeba2: Codicon.serverProcess,
  0xeba3: Codicon.serverEnvironment,
  0xeba4: Codicon.issueClosed,
  0xeba5: Codicon.stopCircle,
  0xeba6: Codicon.playCircle,
  0xeba7: Codicon.record,
  0xeba8: Codicon.debugAltSmall,
  0xeba9: Codicon.vmConnect,
  0xebaa: Codicon.cloud,
  0xebab: Codicon.merge,
  0xebac: Codicon.export,
  0xebad: Codicon.graphLeft,
  0xebae: Codicon.magnet,
  0xebaf: Codicon.notebook,
  0xebb0: Codicon.redo,
  0xebb1: Codicon.checkAll,
  0xebb2: Codicon.pinnedDirty,
  0xebb3: Codicon.passFilled,
  0xebb4: Codicon.circleLargeFilled,
  0xebb5: Codicon.circleLarge,
  0xebb6: Codicon.combine,
  0xebb7: Codicon.table,
  0xebb8: Codicon.variableGroup,
  0xebb9: Codicon.typeHierarchy,
  0xebba: Codicon.typeHierarchySub,
  0xebbb: Codicon.typeHierarchySuper,
  0xebbc: Codicon.gitPullRequestCreate,
  0xebbd: Codicon.runAbove,
  0xebbe: Codicon.runBelow,
  0xebbf: Codicon.notebookTemplate,
  0xebc0: Codicon.debugRerun,
  0xebc1: Codicon.workspaceTrusted,
  0xebc2: Codicon.workspaceUntrusted,
  0xebc3: Codicon.workspaceUnknown,
  0xebc4: Codicon.terminalCmd,
  0xebc5: Codicon.terminalDebian,
  0xebc6: Codicon.terminalLinux,
  0xebc7: Codicon.terminalPowershell,
  0xebc8: Codicon.terminalTmux,
  0xebc9: Codicon.terminalUbuntu,
  0xebca: Codicon.terminalBash,
  0xebcb: Codicon.arrowSwap,
  0xebcc: Codicon.copy,
  0xebcd: Codicon.personAdd,
  0xebce: Codicon.filterFilled,
  0xebcf: Codicon.wand,
  0xebd0: Codicon.debugLineByLine,
  0xebd1: Codicon.inspect,
  0xebd2: Codicon.layers,
  0xebd3: Codicon.layersDot,
  0xebd4: Codicon.layersActive,
  0xebd5: Codicon.compass,
  0xebd6: Codicon.compassDot,
  0xebd7: Codicon.compassActive,
  0xebd8: Codicon.azure,
  0xebd9: Codicon.debugBreakpointPending,
  0xebda: Codicon.gitPullRequestClosed,
  0xebdb: Codicon.gitPullRequestDraft,
  0xebdc: Codicon.debugAll,
  0xebdd: Codicon.debugCoverage,
  0xebde: Codicon.runErrors,
  0xebdf: Codicon.folderLibrary,
  0xebe0: Codicon.debugContinueSmall,
  0xebe1: Codicon.beakerStop,
  0xebe2: Codicon.graphLine,
  0xebe3: Codicon.graphScatter,
  0xebe4: Codicon.pieChart,
  0xebe5: Codicon.bracketDot,
  0xebe6: Codicon.bracketError,
  0xebe7: Codicon.lockSmall,
  0xebe8: Codicon.azureDevops,
  0xebe9: Codicon.verifiedFilled,
  0xebea: Codicon.newline,
  0xebeb: Codicon.layout,
  0xebec: Codicon.layoutActivitybarLeft,
  0xebed: Codicon.layoutActivitybarRight,
  0xebee: Codicon.layoutPanelLeft,
  0xebef: Codicon.layoutPanelCenter,
  0xebf0: Codicon.layoutPanelJustify,
  0xebf1: Codicon.layoutPanelRight,
  0xebf2: Codicon.layoutPanel,
  0xebf3: Codicon.layoutSidebarLeft,
  0xebf4: Codicon.layoutSidebarRight,
  0xebf5: Codicon.layoutStatusbar,
  0xebf6: Codicon.layoutMenubar,
  0xebf7: Codicon.layoutCentered,
  0xebf8: Codicon.target,
  0xebf9: Codicon.indent,
  0xebfa: Codicon.recordSmall,
  0xebfb: Codicon.errorSmall,
  0xebfc: Codicon.arrowCircleDown,
  0xebfd: Codicon.arrowCircleLeft,
  0xebfe: Codicon.arrowCircleRight,
  0xebff: Codicon.arrowCircleUp,
  0xec00: Codicon.layoutSidebarRightOff,
  0xec01: Codicon.layoutPanelOff,
  0xec02: Codicon.layoutSidebarLeftOff,
  0xec03: Codicon.blank,
  0xec04: Codicon.heartFilled,
  0xec05: Codicon.foldHorizontal,
  0xec06: Codicon.foldHorizontalFilled,
  0xec07: Codicon.circleSmall,
  0xec08: Codicon.bellSlash,
  0xec09: Codicon.bellSlashDot,
  0xec0a: Codicon.commentUnresolved,
  0xec0b: Codicon.gitPullRequestGoToChanges,
  0xec0c: Codicon.gitPullRequestNewChanges,
  0xec0d: Codicon.searchFuzzy,
  0xec0e: Codicon.commentDraft,
  0xec0f: Codicon.send,
  0xec10: Codicon.sparkle,
  0xec11: Codicon.insert,
  0xec12: Codicon.mic,
  0xec13: Codicon.thumbsdownFilled,
  0xec14: Codicon.thumbsupFilled,
  0xec15: Codicon.coffee,
  0xec16: Codicon.snake,
  0xec17: Codicon.game,
  0xec18: Codicon.vr,
  0xec19: Codicon.chip,
  0xec1a: Codicon.piano,
  0xec1b: Codicon.music,
  0xec1c: Codicon.micFilled,
  0xec1d: Codicon.gitFetch,
  0xec1e: Codicon.copilot,
  0xec1f: Codicon.lightbulbSparkle,
  0xec20: Codicon.robot,
  0xec21: Codicon.sparkleFilled,
  0xec22: Codicon.diffSingle,
  0xec23: Codicon.diffMultiple,
  0xec24: Codicon.surroundWith,
  0xec25: Codicon.share,
  0xec26: Codicon.gitStash,
  0xec27: Codicon.gitStashApply,
  0xec28: Codicon.gitStashPop,
  0xec29: Codicon.vscode,
  0xec2a: Codicon.vscodeInsiders,
  0xec2b: Codicon.codeOss,
  0xec2c: Codicon.runCoverage,
  0xec2d: Codicon.runAllCoverage,
  0xec2e: Codicon.coverage,
  0xec2f: Codicon.githubProject,
  0xec30: Codicon.foldVertical,
  0xec31: Codicon.foldVerticalFilled,
  0xec32: Codicon.goToSearch,
  0xec33: Codicon.percentage,
  0xec34: Codicon.attach,
  0xec35: Codicon.goToEditingSession,
  0xec36: Codicon.editSession,
  0xec37: Codicon.codeReview,
  0xec38: Codicon.copilotWarning,
  0xec39: Codicon.python,
  0xec3a: Codicon.copilotLarge,
  0xec3b: Codicon.copilotWarningLarge,
  0xec3c: Codicon.keyboardTab,
  0xec3d: Codicon.copilotBlocked,
  0xec3e: Codicon.copilotNotConnected,
  0xec3f: Codicon.flag,
  0xec40: Codicon.lightbulbEmpty,
  0xec41: Codicon.symbolMethodArrow,
  0xec42: Codicon.copilotUnavailable,
  0xec43: Codicon.repoPinned,
  0xec44: Codicon.keyboardTabAbove,
  0xec45: Codicon.keyboardTabBelow,
  0xec46: Codicon.gitPullRequestDone,
  0xec47: Codicon.mcp,
  0xec48: Codicon.extensionsLarge,
  0xec49: Codicon.layoutPanelDock,
  0xec4a: Codicon.layoutSidebarLeftDock,
  0xec4b: Codicon.layoutSidebarRightDock,
  0xec4c: Codicon.copilotInProgress,
  0xec4d: Codicon.copilotError,
  0xec4e: Codicon.copilotSuccess,
  0xec4f: Codicon.chatSparkle,
  0xec50: Codicon.searchSparkle,
  0xec51: Codicon.editSparkle,
  0xec52: Codicon.copilotSnooze,
  0xec53: Codicon.sendToRemoteAgent,
  0xec54: Codicon.commentDiscussionSparkle,
  0xec55: Codicon.chatSparkleWarning,
  0xec56: Codicon.chatSparkleError,
  0xec57: Codicon.collection,
  0xec58: Codicon.newCollection,
  0xec59: Codicon.thinking,
  0xec5a: Codicon.build,
  0xec5b: Codicon.commentDiscussionQuote,
  0xec5c: Codicon.cursor,
  0xec5d: Codicon.eraser,
  0xec5e: Codicon.fileText,
  0xec60: Codicon.quotes,
  0xec61: Codicon.rename,
  0xec62: Codicon.runWithDeps,
  0xec63: Codicon.debugConnected,
  0xec64: Codicon.strikethrough,
  0xec65: Codicon.openInProduct,
  0xec66: Codicon.indexZero,
  0xec67: Codicon.agent,
  0xec68: Codicon.editCode,
  0xec69: Codicon.repoSelected,
  0xec6a: Codicon.skip,
  0xec6b: Codicon.mergeInto,
  0xec6c: Codicon.gitBranchChanges,
  0xec6d: Codicon.gitBranchStagedChanges,
  0xec6e: Codicon.gitBranchConflicts,
  0xec6f: Codicon.gitBranch,
  0xec70: Codicon.searchLarge,
  0xec71: Codicon.terminalGitBash,
  0xec72: Codicon.windowActive,
  0xec73: Codicon.forward,
  0xec74: Codicon.download,
  0xec75: Codicon.clockface,
  0xec76: Codicon.unarchive,
  0xec77: Codicon.sessionInProgress,
  0xec78: Codicon.collectionSmall,
  0xec79: Codicon.vmSmall,
  0xec7a: Codicon.cloudSmall,
  0xec7b: Codicon.addSmall,
  0xec7c: Codicon.removeSmall,
  0xec7d: Codicon.worktreeSmall,
  0xec7e: Codicon.worktree,
  0xec7f: Codicon.screenCut,
  0xec80: Codicon.ask,
  0xec81: Codicon.openai,
  0xec82: Codicon.claude,
  0xec83: Codicon.openInWindow,
  0xec84: Codicon.newSession,
  0xec85: Codicon.terminalSecure,
  0xec86: Codicon.chatImport,
  0xec87: Codicon.chatExport,
  0xec88: Codicon.shareWindow,
  0xec89: Codicon.circleSlashCompact,
  0xec8a: Codicon.copilotCompact,
  0xec8b: Codicon.folderOpenedCompact,
  0xec8c: Codicon.folderCompact,
  0xec8d: Codicon.gearCompact,
  0xec8e: Codicon.gitBranchCompact,
  0xec8f: Codicon.libraryCompact,
  0xec90: Codicon.recordKeysCompact,
  0xec91: Codicon.remoteCompact,
  0xec92: Codicon.repoForkedCompact,
  0xec93: Codicon.repoCompact,
  0xec94: Codicon.shieldCompact,
  0xec95: Codicon.sparkleCompact,
  0xec96: Codicon.symbolColorCompact,
  0xec97: Codicon.windowCompact,
  0xec98: Codicon.errorCompact,
  0xec99: Codicon.warningCompact,
  0xec9a: Codicon.passCompact,
  0xec9b: Codicon.important,
  0xec9c: Codicon.importantCompact,
  0xec9d: Codicon.rocketCompact,
  0xec9e: Codicon.unpin,
  0xec9f: Codicon.addCompact,
  0xeca0: Codicon.attachCompact,
  0xeca1: Codicon.beakerCompact,
  0xeca2: Codicon.checkCompact,
  0xeca3: Codicon.checklistCompact,
  0xeca4: Codicon.chevronDownCompact,
  0xeca5: Codicon.chevronLeftCompact,
  0xeca6: Codicon.chevronRightCompact,
  0xeca7: Codicon.chevronUpCompact,
  0xeca8: Codicon.circleFilledCompact,
  0xeca9: Codicon.circleSmallFilledCompact,
  0xecaa: Codicon.closeCompact,
  0xecab: Codicon.collapseAllCompact,
  0xecac: Codicon.commentCompact,
  0xecad: Codicon.commentUnresolvedCompact,
  0xecae: Codicon.debugConnectedCompact,
  0xecaf: Codicon.debugDisconnectCompact,
  0xecb0: Codicon.editCompact,
  0xecb1: Codicon.fileMediaCompact,
  0xecb3: Codicon.lightbulbCompact,
  0xecb4: Codicon.loadingCompact,
  0xecb5: Codicon.passFilledCompact,
  0xecb6: Codicon.projectCompact,
  0xecb7: Codicon.refreshCompact,
  0xecb8: Codicon.searchCompact,
  0xecb9: Codicon.sessionInProgressCompact,
  0xecba: Codicon.syncCompact,
  0xecbb: Codicon.terminalCompact,
  0xecbc: Codicon.vmPending,
  0xecbd: Codicon.worktreeCompact,
  0xecbe: Codicon.developerTools,
  0xecbf: Codicon.cloudCompact,
  0xecc0: Codicon.agentCompact,
  0xecc1: Codicon.askCompact,
  0xecc2: Codicon.settingsCompact,
  0xecc3: Codicon.vmCompact,
  0xecc4: Codicon.runCompact,
  0xecc5: Codicon.gitPullRequestComment,
  0xecc6: Codicon.gitPullRequestError,
  0xecc7: Codicon.rightPanelHide,
  0xecc8: Codicon.rightPanelShow,
  0xecc9: Codicon.vscodeInsidersOutline,
  0xecca: Codicon.vscodeOutline,
  0xeccb: Codicon.voiceMode,
  0xeccc: Codicon.voiceModeCompact,
  0xeccd: Codicon.micDownload,
  0xecce: Codicon.micDownloadCompact,
  0xeccf: Codicon.voiceModeDownload,
  0xecd0: Codicon.voiceModeDownloadCompact,
  0xecd1: Codicon.googleGemini,
  0xecd2: Codicon.kimi,
  0xecd3: Codicon.microsoft,
  0xecd4: Codicon.fish1Happy,
  0xecd5: Codicon.fish1Neutral,
  0xecd6: Codicon.fish1Sad,
  0xecd7: Codicon.fish1VerySad,
  0xecd8: Codicon.fish2Happy,
  0xecd9: Codicon.fish2Neutral,
  0xecda: Codicon.fish2Sad,
  0xecdb: Codicon.fish2VerySad,
  0xecdc: Codicon.fish3Happy,
  0xecdd: Codicon.fish3Neutral,
  0xecde: Codicon.fish3Sad,
  0xecdf: Codicon.fish3VerySad,
  0xece0: Codicon.fish4Happy,
  0xece1: Codicon.fish4Neutral,
  0xece2: Codicon.fish4Sad,
  0xece3: Codicon.fish4VerySad,
  0xece4: Codicon.personVoice,
  0xece5: Codicon.personVoiceCompact,
  0xece6: Codicon.personVoiceFilled,
  0xece7: Codicon.personVoiceFilledCompact,
  0xece8: Codicon.cloudDownloadCompact,
  0xece9: Codicon.cloudUploadCompact,
  0xecea: Codicon.micCompact,
  0xeceb: Codicon.arrowUpCompact,
  0xecec: Codicon.xai,
  0xeced: Codicon.arrowCircleUpSparkle,
  0xecee: Codicon.closeSmall,
  0xecef: Codicon.bookCompact,
  0xecf0: Codicon.micOff,
  0xecf1: Codicon.micOffCompact,
  0xecf2: Codicon.copilotDot,
  0xecf3: Codicon.copilotDotCompact,
  0xecf4: Codicon.layoutDensityCompact,
  0xecf5: Codicon.layoutDensityDefault,
  0xecf6: Codicon.gripperCorner,
  0xecf7: Codicon.meteredConnection,
  0xecf8: Codicon.reportQuestion,
  0xecf9: Codicon.trophy,
  0xecfa: Codicon.compare,
  0xecfb: Codicon.gitBranchCheckout,
};

/// Code point -> unavailable HEAD names, in alphabetical order.
const Map<int, List<String>> codiconUnavailableNamesByCodepoint =
    <int, List<String>>{};

/// Names whose glyph spins by default, like `.codicon-loading` in upstream
/// `codicon-modifiers.css` (only renderable names).
const Set<String> codiconDefaultSpinNames = <String>{
  'loading',
  'tree-item-loading',
};

/// Names that spin when the upstream `codicon-modifier-spin` class is applied
/// (only renderable names).
const Set<String> codiconModifierSpinNames = <String>{
  'gear',
  'loading',
  'sync',
};

/// Code points of [codiconDefaultSpinNames].
const Set<int> codiconDefaultSpinCodepoints = <int>{0xeb19};

/// Code points of [codiconModifierSpinNames].
const Set<int> codiconModifierSpinCodepoints = <int>{0xea77, 0xeaf8, 0xeb19};

// Upstream codicon-modifiers.css also names `notebook-state-executing`,
// which does not exist in VS Code HEAD and is therefore not mapped.

/// The codicon icon set exposed by this package.
///
/// This is a data/constant class in the same spirit as Flutter's `Icons`:
/// use `Codicon.<name>` (for example `Codicon.add`) or `Codicon.byName`.
/// To render an icon with size, color, semantics and modifiers, use
/// `CodiconIcon` from `codicon_widget.dart`.
///
/// Renderable names follow VS Code HEAD `Codicon` identifiers, and the
/// bundled font covers every one of them. The diagnostic
/// [codiconUnavailableCodepoints] / [codiconUnavailableNames] lists are
/// empty.
abstract final class Codicon {
  const Codicon._();

  /// Font family name: [codiconFontFamily].
  static const String fontFamily = codiconFontFamily;

  /// Font package: [codiconFontPackage].
  static const String fontPackage = codiconFontPackage;

  /// All 789 renderable name -> [IconData] entries
  /// (`codiconIcons`).
  static const Map<String, IconData> icons = codiconIcons;

  /// All 789 renderable name -> code point entries
  /// (`codiconCodepoints`).
  static const Map<String, int> codepoints = codiconCodepoints;

  /// All 789 VS Code HEAD name -> code point entries.
  ///
  /// Unlike [codepoints] this includes names with no glyph in the bundled
  /// font; use it for diagnostics, not for rendering.
  static const Map<String, int> headCodepoints = codiconHeadCodepoints;

  /// All 658 renderable code point -> canonical
  /// [IconData] entries.
  static const Map<int, IconData> iconsByCodepoint = codiconIconsByCodepoint;

  /// VS Code HEAD names that have no glyph in the bundled font
  /// (empty: every HEAD name has a glyph).
  static const Map<String, int> unavailableCodepoints =
      codiconUnavailableCodepoints;

  /// VS Code HEAD names missing from the bundled font (empty).
  static const List<String> unavailableNames = codiconUnavailableNames;

  /// Font code points not reachable through the HEAD name mapping
  /// (`U+ECB2`).
  static const List<int> fontOnlyCodepoints = codiconFontOnlyCodepoints;

  /// All 789 renderable icon names in alphabetical order.
  static List<String> get names => codiconIcons.keys.toList(growable: false);

  /// All 789 VS Code HEAD icon names in alphabetical order.
  static List<String> get headNames =>
      codiconHeadCodepoints.keys.toList(growable: false);

  /// `account` (`U+EB99`).
  static const IconData account = IconData(
    0xeb99,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `activate-breakpoints` (`U+EA97`).
  static const IconData activateBreakpoints = IconData(
    0xea97,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `add` (`U+EA60`).
  static const IconData add = IconData(
    0xea60,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `add-compact` (`U+EC9F`).
  static const IconData addCompact = IconData(
    0xec9f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `add-small` (`U+EC7B`).
  static const IconData addSmall = IconData(
    0xec7b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `agent` (`U+EC67`).
  static const IconData agent = IconData(
    0xec67,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `agent-compact` (`U+ECC0`).
  static const IconData agentCompact = IconData(
    0xecc0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `alert` (`U+EA6C`).
  static const IconData alert = IconData(
    0xea6c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `archive` (`U+EA98`).
  static const IconData archive = IconData(
    0xea98,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `array` (`U+EA8A`).
  static const IconData array = IconData(
    0xea8a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-both` (`U+EA99`).
  static const IconData arrowBoth = IconData(
    0xea99,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-circle-down` (`U+EBFC`).
  static const IconData arrowCircleDown = IconData(
    0xebfc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-circle-left` (`U+EBFD`).
  static const IconData arrowCircleLeft = IconData(
    0xebfd,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-circle-right` (`U+EBFE`).
  static const IconData arrowCircleRight = IconData(
    0xebfe,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-circle-up` (`U+EBFF`).
  static const IconData arrowCircleUp = IconData(
    0xebff,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-circle-up-sparkle` (`U+ECED`).
  static const IconData arrowCircleUpSparkle = IconData(
    0xeced,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-down` (`U+EA9A`).
  static const IconData arrowDown = IconData(
    0xea9a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-left` (`U+EA9B`).
  static const IconData arrowLeft = IconData(
    0xea9b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-right` (`U+EA9C`).
  static const IconData arrowRight = IconData(
    0xea9c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-small-down` (`U+EA9D`).
  static const IconData arrowSmallDown = IconData(
    0xea9d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-small-left` (`U+EA9E`).
  static const IconData arrowSmallLeft = IconData(
    0xea9e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-small-right` (`U+EA9F`).
  static const IconData arrowSmallRight = IconData(
    0xea9f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-small-up` (`U+EAA0`).
  static const IconData arrowSmallUp = IconData(
    0xeaa0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-swap` (`U+EBCB`).
  static const IconData arrowSwap = IconData(
    0xebcb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-up` (`U+EAA1`).
  static const IconData arrowUp = IconData(
    0xeaa1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `arrow-up-compact` (`U+ECEB`).
  static const IconData arrowUpCompact = IconData(
    0xeceb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `ask` (`U+EC80`).
  static const IconData ask = IconData(
    0xec80,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `ask-compact` (`U+ECC1`).
  static const IconData askCompact = IconData(
    0xecc1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `attach` (`U+EC34`).
  static const IconData attach = IconData(
    0xec34,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `attach-compact` (`U+ECA0`).
  static const IconData attachCompact = IconData(
    0xeca0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `azure` (`U+EBD8`).
  static const IconData azure = IconData(
    0xebd8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `azure-devops` (`U+EBE8`).
  static const IconData azureDevops = IconData(
    0xebe8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `beaker` (`U+EA79`).
  static const IconData beaker = IconData(
    0xea79,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `beaker-compact` (`U+ECA1`).
  static const IconData beakerCompact = IconData(
    0xeca1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `beaker-stop` (`U+EBE1`).
  static const IconData beakerStop = IconData(
    0xebe1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `bell` (`U+EAA2`).
  static const IconData bell = IconData(
    0xeaa2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `bell-dot` (`U+EB9A`).
  static const IconData bellDot = IconData(
    0xeb9a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `bell-slash` (`U+EC08`).
  static const IconData bellSlash = IconData(
    0xec08,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `bell-slash-dot` (`U+EC09`).
  static const IconData bellSlashDot = IconData(
    0xec09,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `blank` (`U+EC03`).
  static const IconData blank = IconData(
    0xec03,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `bold` (`U+EAA3`).
  static const IconData bold = IconData(
    0xeaa3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `book` (`U+EAA4`).
  static const IconData book = IconData(
    0xeaa4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `book-compact` (`U+ECEF`).
  static const IconData bookCompact = IconData(
    0xecef,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `bookmark` (`U+EAA5`).
  static const IconData bookmark = IconData(
    0xeaa5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `bracket` (`U+EB0F`).
  static const IconData bracket = IconData(
    0xeb0f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `bracket-dot` (`U+EBE5`).
  static const IconData bracketDot = IconData(
    0xebe5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `bracket-error` (`U+EBE6`).
  static const IconData bracketError = IconData(
    0xebe6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `briefcase` (`U+EAAC`).
  static const IconData briefcase = IconData(
    0xeaac,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `broadcast` (`U+EAAD`).
  static const IconData broadcast = IconData(
    0xeaad,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `browser` (`U+EAAE`).
  static const IconData browser = IconData(
    0xeaae,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `bug` (`U+EAAF`).
  static const IconData bug = IconData(
    0xeaaf,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `build` (`U+EC5A`).
  static const IconData build = IconData(
    0xec5a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `calendar` (`U+EAB0`).
  static const IconData calendar = IconData(
    0xeab0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `call-incoming` (`U+EB92`).
  static const IconData callIncoming = IconData(
    0xeb92,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `call-outgoing` (`U+EB93`).
  static const IconData callOutgoing = IconData(
    0xeb93,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `case-sensitive` (`U+EAB1`).
  static const IconData caseSensitive = IconData(
    0xeab1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chat-export` (`U+EC87`).
  static const IconData chatExport = IconData(
    0xec87,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chat-import` (`U+EC86`).
  static const IconData chatImport = IconData(
    0xec86,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chat-sparkle` (`U+EC4F`).
  static const IconData chatSparkle = IconData(
    0xec4f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chat-sparkle-error` (`U+EC56`).
  static const IconData chatSparkleError = IconData(
    0xec56,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chat-sparkle-warning` (`U+EC55`).
  static const IconData chatSparkleWarning = IconData(
    0xec55,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `check` (`U+EAB2`).
  static const IconData check = IconData(
    0xeab2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `check-all` (`U+EBB1`).
  static const IconData checkAll = IconData(
    0xebb1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `check-compact` (`U+ECA2`).
  static const IconData checkCompact = IconData(
    0xeca2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `checklist` (`U+EAB3`).
  static const IconData checklist = IconData(
    0xeab3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `checklist-compact` (`U+ECA3`).
  static const IconData checklistCompact = IconData(
    0xeca3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chevron-down` (`U+EAB4`).
  static const IconData chevronDown = IconData(
    0xeab4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chevron-down-compact` (`U+ECA4`).
  static const IconData chevronDownCompact = IconData(
    0xeca4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chevron-left` (`U+EAB5`).
  static const IconData chevronLeft = IconData(
    0xeab5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chevron-left-compact` (`U+ECA5`).
  static const IconData chevronLeftCompact = IconData(
    0xeca5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chevron-right` (`U+EAB6`).
  static const IconData chevronRight = IconData(
    0xeab6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chevron-right-compact` (`U+ECA6`).
  static const IconData chevronRightCompact = IconData(
    0xeca6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chevron-up` (`U+EAB7`).
  static const IconData chevronUp = IconData(
    0xeab7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chevron-up-compact` (`U+ECA7`).
  static const IconData chevronUpCompact = IconData(
    0xeca7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chip` (`U+EC19`).
  static const IconData chip = IconData(
    0xec19,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chrome-close` (`U+EAB8`).
  static const IconData chromeClose = IconData(
    0xeab8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chrome-maximize` (`U+EAB9`).
  static const IconData chromeMaximize = IconData(
    0xeab9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chrome-minimize` (`U+EABA`).
  static const IconData chromeMinimize = IconData(
    0xeaba,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `chrome-restore` (`U+EABB`).
  static const IconData chromeRestore = IconData(
    0xeabb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `circle` (`U+EABC`).
  static const IconData circle = IconData(
    0xeabc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `circle-filled` (`U+EA71`).
  static const IconData circleFilled = IconData(
    0xea71,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `circle-filled-compact` (`U+ECA8`).
  static const IconData circleFilledCompact = IconData(
    0xeca8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `circle-large` (`U+EBB5`).
  static const IconData circleLarge = IconData(
    0xebb5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `circle-large-filled` (`U+EBB4`).
  static const IconData circleLargeFilled = IconData(
    0xebb4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `circle-large-outline` (`U+EBB5`). Alias of `circle-large`.
  static const IconData circleLargeOutline = IconData(
    0xebb5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `circle-outline` (`U+EABC`). Alias of `circle`.
  static const IconData circleOutline = IconData(
    0xeabc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `circle-slash` (`U+EABD`).
  static const IconData circleSlash = IconData(
    0xeabd,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `circle-slash-compact` (`U+EC89`).
  static const IconData circleSlashCompact = IconData(
    0xec89,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `circle-small` (`U+EC07`).
  static const IconData circleSmall = IconData(
    0xec07,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `circle-small-filled` (`U+EB8A`).
  static const IconData circleSmallFilled = IconData(
    0xeb8a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `circle-small-filled-compact` (`U+ECA9`).
  static const IconData circleSmallFilledCompact = IconData(
    0xeca9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `circuit-board` (`U+EABE`).
  static const IconData circuitBoard = IconData(
    0xeabe,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `claude` (`U+EC82`).
  static const IconData claude = IconData(
    0xec82,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `clear-all` (`U+EABF`).
  static const IconData clearAll = IconData(
    0xeabf,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `clippy` (`U+EAC0`).
  static const IconData clippy = IconData(
    0xeac0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `clock` (`U+EA82`).
  static const IconData clock = IconData(
    0xea82,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `clockface` (`U+EC75`).
  static const IconData clockface = IconData(
    0xec75,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `clone` (`U+EA78`).
  static const IconData clone = IconData(
    0xea78,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `close` (`U+EA76`).
  static const IconData close = IconData(
    0xea76,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `close-all` (`U+EAC1`).
  static const IconData closeAll = IconData(
    0xeac1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `close-compact` (`U+ECAA`).
  static const IconData closeCompact = IconData(
    0xecaa,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `close-dirty` (`U+EA71`). Alias of `circle-filled`.
  static const IconData closeDirty = IconData(
    0xea71,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `close-small` (`U+ECEE`).
  static const IconData closeSmall = IconData(
    0xecee,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `cloud` (`U+EBAA`).
  static const IconData cloud = IconData(
    0xebaa,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `cloud-compact` (`U+ECBF`).
  static const IconData cloudCompact = IconData(
    0xecbf,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `cloud-download` (`U+EAC2`).
  static const IconData cloudDownload = IconData(
    0xeac2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `cloud-download-compact` (`U+ECE8`).
  static const IconData cloudDownloadCompact = IconData(
    0xece8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `cloud-small` (`U+EC7A`).
  static const IconData cloudSmall = IconData(
    0xec7a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `cloud-upload` (`U+EAC3`).
  static const IconData cloudUpload = IconData(
    0xeac3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `cloud-upload-compact` (`U+ECE9`).
  static const IconData cloudUploadCompact = IconData(
    0xece9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `code` (`U+EAC4`).
  static const IconData code = IconData(
    0xeac4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `code-oss` (`U+EC2B`).
  static const IconData codeOss = IconData(
    0xec2b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `code-review` (`U+EC37`).
  static const IconData codeReview = IconData(
    0xec37,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `coffee` (`U+EC15`).
  static const IconData coffee = IconData(
    0xec15,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `collapse-all` (`U+EAC5`).
  static const IconData collapseAll = IconData(
    0xeac5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `collapse-all-compact` (`U+ECAB`).
  static const IconData collapseAllCompact = IconData(
    0xecab,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `collection` (`U+EC57`).
  static const IconData collection = IconData(
    0xec57,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `collection-small` (`U+EC78`).
  static const IconData collectionSmall = IconData(
    0xec78,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `color-mode` (`U+EAC6`).
  static const IconData colorMode = IconData(
    0xeac6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `combine` (`U+EBB6`).
  static const IconData combine = IconData(
    0xebb6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `comment` (`U+EA6B`).
  static const IconData comment = IconData(
    0xea6b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `comment-add` (`U+EA6B`). Alias of `comment`.
  static const IconData commentAdd = IconData(
    0xea6b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `comment-compact` (`U+ECAC`).
  static const IconData commentCompact = IconData(
    0xecac,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `comment-discussion` (`U+EAC7`).
  static const IconData commentDiscussion = IconData(
    0xeac7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `comment-discussion-quote` (`U+EC5B`).
  static const IconData commentDiscussionQuote = IconData(
    0xec5b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `comment-discussion-sparkle` (`U+EC54`).
  static const IconData commentDiscussionSparkle = IconData(
    0xec54,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `comment-draft` (`U+EC0E`).
  static const IconData commentDraft = IconData(
    0xec0e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `comment-unresolved` (`U+EC0A`).
  static const IconData commentUnresolved = IconData(
    0xec0a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `comment-unresolved-compact` (`U+ECAD`).
  static const IconData commentUnresolvedCompact = IconData(
    0xecad,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `compare` (`U+ECFA`).
  static const IconData compare = IconData(
    0xecfa,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `compare-changes` (`U+EAFD`).
  static const IconData compareChanges = IconData(
    0xeafd,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `compass` (`U+EBD5`).
  static const IconData compass = IconData(
    0xebd5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `compass-active` (`U+EBD7`).
  static const IconData compassActive = IconData(
    0xebd7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `compass-dot` (`U+EBD6`).
  static const IconData compassDot = IconData(
    0xebd6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `console` (`U+EA85`).
  static const IconData console = IconData(
    0xea85,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot` (`U+EC1E`).
  static const IconData copilot = IconData(
    0xec1e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot-blocked` (`U+EC3D`).
  static const IconData copilotBlocked = IconData(
    0xec3d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot-compact` (`U+EC8A`).
  static const IconData copilotCompact = IconData(
    0xec8a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot-dot` (`U+ECF2`).
  static const IconData copilotDot = IconData(
    0xecf2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot-dot-compact` (`U+ECF3`).
  static const IconData copilotDotCompact = IconData(
    0xecf3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot-error` (`U+EC4D`).
  static const IconData copilotError = IconData(
    0xec4d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot-in-progress` (`U+EC4C`).
  static const IconData copilotInProgress = IconData(
    0xec4c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot-large` (`U+EC3A`).
  static const IconData copilotLarge = IconData(
    0xec3a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot-not-connected` (`U+EC3E`).
  static const IconData copilotNotConnected = IconData(
    0xec3e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot-snooze` (`U+EC52`).
  static const IconData copilotSnooze = IconData(
    0xec52,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot-success` (`U+EC4E`).
  static const IconData copilotSuccess = IconData(
    0xec4e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot-unavailable` (`U+EC42`).
  static const IconData copilotUnavailable = IconData(
    0xec42,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot-warning` (`U+EC38`).
  static const IconData copilotWarning = IconData(
    0xec38,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copilot-warning-large` (`U+EC3B`).
  static const IconData copilotWarningLarge = IconData(
    0xec3b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `copy` (`U+EBCC`).
  static const IconData copy = IconData(
    0xebcc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `coverage` (`U+EC2E`).
  static const IconData coverage = IconData(
    0xec2e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `credit-card` (`U+EAC9`).
  static const IconData creditCard = IconData(
    0xeac9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `cursor` (`U+EC5C`).
  static const IconData cursor = IconData(
    0xec5c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `dash` (`U+EACC`).
  static const IconData dash = IconData(
    0xeacc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `dashboard` (`U+EACD`).
  static const IconData dashboard = IconData(
    0xeacd,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `database` (`U+EACE`).
  static const IconData database = IconData(
    0xeace,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug` (`U+EAD8`).
  static const IconData debug = IconData(
    0xead8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-all` (`U+EBDC`).
  static const IconData debugAll = IconData(
    0xebdc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-alt` (`U+EB91`).
  static const IconData debugAlt = IconData(
    0xeb91,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-alt-small` (`U+EBA8`).
  static const IconData debugAltSmall = IconData(
    0xeba8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint` (`U+EA71`). Alias of `circle-filled`.
  static const IconData debugBreakpoint = IconData(
    0xea71,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-conditional` (`U+EAA7`).
  static const IconData debugBreakpointConditional = IconData(
    0xeaa7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-conditional-disabled` (`U+EAA7`). Alias of `debug-breakpoint-conditional`.
  static const IconData debugBreakpointConditionalDisabled = IconData(
    0xeaa7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-conditional-unverified` (`U+EAA6`).
  static const IconData debugBreakpointConditionalUnverified = IconData(
    0xeaa6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-data` (`U+EAA9`).
  static const IconData debugBreakpointData = IconData(
    0xeaa9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-data-disabled` (`U+EAA9`). Alias of `debug-breakpoint-data`.
  static const IconData debugBreakpointDataDisabled = IconData(
    0xeaa9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-data-unverified` (`U+EAA8`).
  static const IconData debugBreakpointDataUnverified = IconData(
    0xeaa8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-disabled` (`U+EA71`). Alias of `circle-filled`.
  static const IconData debugBreakpointDisabled = IconData(
    0xea71,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-function` (`U+EB88`).
  static const IconData debugBreakpointFunction = IconData(
    0xeb88,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-function-disabled` (`U+EB88`). Alias of `debug-breakpoint-function`.
  static const IconData debugBreakpointFunctionDisabled = IconData(
    0xeb88,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-function-unverified` (`U+EB87`).
  static const IconData debugBreakpointFunctionUnverified = IconData(
    0xeb87,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-log` (`U+EAAB`).
  static const IconData debugBreakpointLog = IconData(
    0xeaab,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-log-disabled` (`U+EAAB`). Alias of `debug-breakpoint-log`.
  static const IconData debugBreakpointLogDisabled = IconData(
    0xeaab,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-log-unverified` (`U+EAAA`).
  static const IconData debugBreakpointLogUnverified = IconData(
    0xeaaa,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-pending` (`U+EBD9`).
  static const IconData debugBreakpointPending = IconData(
    0xebd9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-unsupported` (`U+EB8C`).
  static const IconData debugBreakpointUnsupported = IconData(
    0xeb8c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-breakpoint-unverified` (`U+EABC`). Alias of `circle`.
  static const IconData debugBreakpointUnverified = IconData(
    0xeabc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-connected` (`U+EC63`).
  static const IconData debugConnected = IconData(
    0xec63,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-connected-compact` (`U+ECAE`).
  static const IconData debugConnectedCompact = IconData(
    0xecae,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-console` (`U+EB9B`).
  static const IconData debugConsole = IconData(
    0xeb9b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-continue` (`U+EACF`).
  static const IconData debugContinue = IconData(
    0xeacf,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-continue-small` (`U+EBE0`).
  static const IconData debugContinueSmall = IconData(
    0xebe0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-coverage` (`U+EBDD`).
  static const IconData debugCoverage = IconData(
    0xebdd,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-disconnect` (`U+EAD0`).
  static const IconData debugDisconnect = IconData(
    0xead0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-disconnect-compact` (`U+ECAF`).
  static const IconData debugDisconnectCompact = IconData(
    0xecaf,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-hint` (`U+EA71`). Alias of `circle-filled`.
  static const IconData debugHint = IconData(
    0xea71,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-line-by-line` (`U+EBD0`).
  static const IconData debugLineByLine = IconData(
    0xebd0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-pause` (`U+EAD1`).
  static const IconData debugPause = IconData(
    0xead1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-rerun` (`U+EBC0`).
  static const IconData debugRerun = IconData(
    0xebc0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-restart` (`U+EAD2`).
  static const IconData debugRestart = IconData(
    0xead2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-restart-frame` (`U+EB90`).
  static const IconData debugRestartFrame = IconData(
    0xeb90,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-reverse-continue` (`U+EB8E`).
  static const IconData debugReverseContinue = IconData(
    0xeb8e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-stackframe` (`U+EB8B`).
  static const IconData debugStackframe = IconData(
    0xeb8b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-stackframe-active` (`U+EB89`).
  static const IconData debugStackframeActive = IconData(
    0xeb89,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-stackframe-dot` (`U+EB8A`). Alias of `circle-small-filled`.
  static const IconData debugStackframeDot = IconData(
    0xeb8a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-stackframe-focused` (`U+EB8B`). Alias of `debug-stackframe`.
  static const IconData debugStackframeFocused = IconData(
    0xeb8b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-start` (`U+EAD3`).
  static const IconData debugStart = IconData(
    0xead3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-step-back` (`U+EB8F`).
  static const IconData debugStepBack = IconData(
    0xeb8f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-step-into` (`U+EAD4`).
  static const IconData debugStepInto = IconData(
    0xead4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-step-out` (`U+EAD5`).
  static const IconData debugStepOut = IconData(
    0xead5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-step-over` (`U+EAD6`).
  static const IconData debugStepOver = IconData(
    0xead6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `debug-stop` (`U+EAD7`).
  static const IconData debugStop = IconData(
    0xead7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `desktop-download` (`U+EA78`). Alias of `clone`.
  static const IconData desktopDownload = IconData(
    0xea78,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `developer-tools` (`U+ECBE`).
  static const IconData developerTools = IconData(
    0xecbe,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `device-camera` (`U+EADA`).
  static const IconData deviceCamera = IconData(
    0xeada,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `device-camera-video` (`U+EAD9`).
  static const IconData deviceCameraVideo = IconData(
    0xead9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `device-desktop` (`U+EA7A`).
  static const IconData deviceDesktop = IconData(
    0xea7a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `device-mobile` (`U+EADB`).
  static const IconData deviceMobile = IconData(
    0xeadb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `dialog-close` (`U+EA76`). Alias of `close`.
  static const IconData dialogClose = IconData(
    0xea76,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `dialog-error` (`U+EA87`).
  static const IconData dialogError = IconData(
    0xea87,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `dialog-info` (`U+EA74`).
  static const IconData dialogInfo = IconData(
    0xea74,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `dialog-warning` (`U+EA6C`). Alias of `alert`.
  static const IconData dialogWarning = IconData(
    0xea6c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `diff` (`U+EAE1`).
  static const IconData diff = IconData(
    0xeae1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `diff-added` (`U+EADC`).
  static const IconData diffAdded = IconData(
    0xeadc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `diff-ignored` (`U+EADD`).
  static const IconData diffIgnored = IconData(
    0xeadd,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `diff-modified` (`U+EADE`).
  static const IconData diffModified = IconData(
    0xeade,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `diff-multiple` (`U+EC23`).
  static const IconData diffMultiple = IconData(
    0xec23,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `diff-removed` (`U+EADF`).
  static const IconData diffRemoved = IconData(
    0xeadf,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `diff-renamed` (`U+EAE0`).
  static const IconData diffRenamed = IconData(
    0xeae0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `diff-sidebyside` (`U+EAE1`). Alias of `diff`.
  static const IconData diffSidebyside = IconData(
    0xeae1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `diff-single` (`U+EC22`).
  static const IconData diffSingle = IconData(
    0xec22,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `discard` (`U+EAE2`).
  static const IconData discard = IconData(
    0xeae2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `download` (`U+EC74`).
  static const IconData download = IconData(
    0xec74,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `drop-down-button` (`U+EAB4`). Alias of `chevron-down`.
  static const IconData dropDownButton = IconData(
    0xeab4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `edit` (`U+EA73`).
  static const IconData edit = IconData(
    0xea73,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `edit-code` (`U+EC68`).
  static const IconData editCode = IconData(
    0xec68,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `edit-compact` (`U+ECB0`).
  static const IconData editCompact = IconData(
    0xecb0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `edit-session` (`U+EC36`).
  static const IconData editSession = IconData(
    0xec36,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `edit-sparkle` (`U+EC51`).
  static const IconData editSparkle = IconData(
    0xec51,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `editor-layout` (`U+EAE3`).
  static const IconData editorLayout = IconData(
    0xeae3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `ellipsis` (`U+EA7C`).
  static const IconData ellipsis = IconData(
    0xea7c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `empty-window` (`U+EAE4`).
  static const IconData emptyWindow = IconData(
    0xeae4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `eraser` (`U+EC5D`).
  static const IconData eraser = IconData(
    0xec5d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `error` (`U+EA87`). Alias of `dialog-error`.
  static const IconData error = IconData(
    0xea87,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `error-compact` (`U+EC98`).
  static const IconData errorCompact = IconData(
    0xec98,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `error-small` (`U+EBFB`).
  static const IconData errorSmall = IconData(
    0xebfb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `exclude` (`U+EAE5`).
  static const IconData exclude = IconData(
    0xeae5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `expand-all` (`U+EB95`).
  static const IconData expandAll = IconData(
    0xeb95,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `export` (`U+EBAC`).
  static const IconData export = IconData(
    0xebac,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// Upstream identifier `exportIcon` for `export`
  /// (`U+EBAC`).
  static const IconData exportIcon = export;

  /// `extensions` (`U+EAE6`).
  static const IconData extensions = IconData(
    0xeae6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `extensions-large` (`U+EC48`).
  static const IconData extensionsLarge = IconData(
    0xec48,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `eye` (`U+EA70`).
  static const IconData eye = IconData(
    0xea70,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `eye-closed` (`U+EAE7`).
  static const IconData eyeClosed = IconData(
    0xeae7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `eye-unwatch` (`U+EA70`). Alias of `eye`.
  static const IconData eyeUnwatch = IconData(
    0xea70,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `eye-watch` (`U+EA70`). Alias of `eye`.
  static const IconData eyeWatch = IconData(
    0xea70,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `feedback` (`U+EB96`).
  static const IconData feedback = IconData(
    0xeb96,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file` (`U+EA7B`).
  static const IconData file = IconData(
    0xea7b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file-add` (`U+EA7F`).
  static const IconData fileAdd = IconData(
    0xea7f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file-binary` (`U+EAE8`).
  static const IconData fileBinary = IconData(
    0xeae8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file-code` (`U+EAE9`).
  static const IconData fileCode = IconData(
    0xeae9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file-directory` (`U+EA83`).
  static const IconData fileDirectory = IconData(
    0xea83,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file-directory-create` (`U+EA80`).
  static const IconData fileDirectoryCreate = IconData(
    0xea80,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file-media` (`U+EAEA`).
  static const IconData fileMedia = IconData(
    0xeaea,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file-media-compact` (`U+ECB1`).
  static const IconData fileMediaCompact = IconData(
    0xecb1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file-pdf` (`U+EAEB`).
  static const IconData filePdf = IconData(
    0xeaeb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file-submodule` (`U+EAEC`).
  static const IconData fileSubmodule = IconData(
    0xeaec,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file-symlink-directory` (`U+EAED`).
  static const IconData fileSymlinkDirectory = IconData(
    0xeaed,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file-symlink-file` (`U+EAEE`).
  static const IconData fileSymlinkFile = IconData(
    0xeaee,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file-text` (`U+EC5E`).
  static const IconData fileText = IconData(
    0xec5e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `file-zip` (`U+EAEF`).
  static const IconData fileZip = IconData(
    0xeaef,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `files` (`U+EAF0`).
  static const IconData files = IconData(
    0xeaf0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `filter` (`U+EAF1`).
  static const IconData filter = IconData(
    0xeaf1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `filter-filled` (`U+EBCE`).
  static const IconData filterFilled = IconData(
    0xebce,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish1-happy` (`U+ECD4`).
  static const IconData fish1Happy = IconData(
    0xecd4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish1-neutral` (`U+ECD5`).
  static const IconData fish1Neutral = IconData(
    0xecd5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish1-sad` (`U+ECD6`).
  static const IconData fish1Sad = IconData(
    0xecd6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish1-very-sad` (`U+ECD7`).
  static const IconData fish1VerySad = IconData(
    0xecd7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish2-happy` (`U+ECD8`).
  static const IconData fish2Happy = IconData(
    0xecd8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish2-neutral` (`U+ECD9`).
  static const IconData fish2Neutral = IconData(
    0xecd9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish2-sad` (`U+ECDA`).
  static const IconData fish2Sad = IconData(
    0xecda,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish2-very-sad` (`U+ECDB`).
  static const IconData fish2VerySad = IconData(
    0xecdb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish3-happy` (`U+ECDC`).
  static const IconData fish3Happy = IconData(
    0xecdc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish3-neutral` (`U+ECDD`).
  static const IconData fish3Neutral = IconData(
    0xecdd,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish3-sad` (`U+ECDE`).
  static const IconData fish3Sad = IconData(
    0xecde,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish3-very-sad` (`U+ECDF`).
  static const IconData fish3VerySad = IconData(
    0xecdf,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish4-happy` (`U+ECE0`).
  static const IconData fish4Happy = IconData(
    0xece0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish4-neutral` (`U+ECE1`).
  static const IconData fish4Neutral = IconData(
    0xece1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish4-sad` (`U+ECE2`).
  static const IconData fish4Sad = IconData(
    0xece2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fish4-very-sad` (`U+ECE3`).
  static const IconData fish4VerySad = IconData(
    0xece3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `flag` (`U+EC3F`).
  static const IconData flag = IconData(
    0xec3f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `flame` (`U+EAF2`).
  static const IconData flame = IconData(
    0xeaf2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fold` (`U+EAF5`).
  static const IconData fold = IconData(
    0xeaf5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fold-down` (`U+EAF3`).
  static const IconData foldDown = IconData(
    0xeaf3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fold-horizontal` (`U+EC05`).
  static const IconData foldHorizontal = IconData(
    0xec05,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fold-horizontal-filled` (`U+EC06`).
  static const IconData foldHorizontalFilled = IconData(
    0xec06,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fold-up` (`U+EAF4`).
  static const IconData foldUp = IconData(
    0xeaf4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fold-vertical` (`U+EC30`).
  static const IconData foldVertical = IconData(
    0xec30,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `fold-vertical-filled` (`U+EC31`).
  static const IconData foldVerticalFilled = IconData(
    0xec31,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `folder` (`U+EA83`). Alias of `file-directory`.
  static const IconData folder = IconData(
    0xea83,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `folder-active` (`U+EAF6`).
  static const IconData folderActive = IconData(
    0xeaf6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `folder-compact` (`U+EC8C`).
  static const IconData folderCompact = IconData(
    0xec8c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `folder-library` (`U+EBDF`).
  static const IconData folderLibrary = IconData(
    0xebdf,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `folder-opened` (`U+EAF7`).
  static const IconData folderOpened = IconData(
    0xeaf7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `folder-opened-compact` (`U+EC8B`).
  static const IconData folderOpenedCompact = IconData(
    0xec8b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `forward` (`U+EC73`).
  static const IconData forward = IconData(
    0xec73,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `game` (`U+EC17`).
  static const IconData game = IconData(
    0xec17,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `gather` (`U+EBB6`). Alias of `combine`.
  static const IconData gather = IconData(
    0xebb6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `gear` (`U+EAF8`).
  static const IconData gear = IconData(
    0xeaf8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `gear-compact` (`U+EC8D`).
  static const IconData gearCompact = IconData(
    0xec8d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `gift` (`U+EAF9`).
  static const IconData gift = IconData(
    0xeaf9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `gist` (`U+EAFB`).
  static const IconData gist = IconData(
    0xeafb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `gist-fork` (`U+EA63`).
  static const IconData gistFork = IconData(
    0xea63,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `gist-new` (`U+EA60`). Alias of `add`.
  static const IconData gistNew = IconData(
    0xea60,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `gist-private` (`U+EA75`).
  static const IconData gistPrivate = IconData(
    0xea75,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `gist-secret` (`U+EAFA`).
  static const IconData gistSecret = IconData(
    0xeafa,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-branch` (`U+EC6F`).
  static const IconData gitBranch = IconData(
    0xec6f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-branch-changes` (`U+EC6C`).
  static const IconData gitBranchChanges = IconData(
    0xec6c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-branch-checkout` (`U+ECFB`).
  static const IconData gitBranchCheckout = IconData(
    0xecfb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-branch-compact` (`U+EC8E`).
  static const IconData gitBranchCompact = IconData(
    0xec8e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-branch-conflicts` (`U+EC6E`).
  static const IconData gitBranchConflicts = IconData(
    0xec6e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-branch-create` (`U+EC6F`). Alias of `git-branch`.
  static const IconData gitBranchCreate = IconData(
    0xec6f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-branch-delete` (`U+EC6F`). Alias of `git-branch`.
  static const IconData gitBranchDelete = IconData(
    0xec6f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-branch-staged-changes` (`U+EC6D`).
  static const IconData gitBranchStagedChanges = IconData(
    0xec6d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-commit` (`U+EAFC`).
  static const IconData gitCommit = IconData(
    0xeafc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-compare` (`U+EAFD`). Alias of `compare-changes`.
  static const IconData gitCompare = IconData(
    0xeafd,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-fetch` (`U+EC1D`).
  static const IconData gitFetch = IconData(
    0xec1d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-fork-private` (`U+EA75`). Alias of `gist-private`.
  static const IconData gitForkPrivate = IconData(
    0xea75,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-merge` (`U+EAFE`).
  static const IconData gitMerge = IconData(
    0xeafe,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request` (`U+EA64`).
  static const IconData gitPullRequest = IconData(
    0xea64,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request-abandoned` (`U+EA64`). Alias of `git-pull-request`.
  static const IconData gitPullRequestAbandoned = IconData(
    0xea64,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request-assignee` (`U+EB99`). Alias of `account`.
  static const IconData gitPullRequestAssignee = IconData(
    0xeb99,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request-closed` (`U+EBDA`).
  static const IconData gitPullRequestClosed = IconData(
    0xebda,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request-comment` (`U+ECC5`).
  static const IconData gitPullRequestComment = IconData(
    0xecc5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request-create` (`U+EBBC`).
  static const IconData gitPullRequestCreate = IconData(
    0xebbc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request-done` (`U+EC46`).
  static const IconData gitPullRequestDone = IconData(
    0xec46,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request-draft` (`U+EBDB`).
  static const IconData gitPullRequestDraft = IconData(
    0xebdb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request-error` (`U+ECC6`).
  static const IconData gitPullRequestError = IconData(
    0xecc6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request-go-to-changes` (`U+EC0B`).
  static const IconData gitPullRequestGoToChanges = IconData(
    0xec0b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request-label` (`U+EA66`).
  static const IconData gitPullRequestLabel = IconData(
    0xea66,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request-milestone` (`U+EB20`).
  static const IconData gitPullRequestMilestone = IconData(
    0xeb20,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request-new-changes` (`U+EC0C`).
  static const IconData gitPullRequestNewChanges = IconData(
    0xec0c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-pull-request-reviewer` (`U+EB96`). Alias of `feedback`.
  static const IconData gitPullRequestReviewer = IconData(
    0xeb96,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-stash` (`U+EC26`).
  static const IconData gitStash = IconData(
    0xec26,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-stash-apply` (`U+EC27`).
  static const IconData gitStashApply = IconData(
    0xec27,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `git-stash-pop` (`U+EC28`).
  static const IconData gitStashPop = IconData(
    0xec28,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `github` (`U+EA84`).
  static const IconData github = IconData(
    0xea84,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `github-action` (`U+EAFF`).
  static const IconData githubAction = IconData(
    0xeaff,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `github-alt` (`U+EB00`).
  static const IconData githubAlt = IconData(
    0xeb00,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `github-inverted` (`U+EBA1`).
  static const IconData githubInverted = IconData(
    0xeba1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `github-project` (`U+EC2F`).
  static const IconData githubProject = IconData(
    0xec2f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `globe` (`U+EB01`).
  static const IconData globe = IconData(
    0xeb01,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `go-to-editing-session` (`U+EC35`).
  static const IconData goToEditingSession = IconData(
    0xec35,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `go-to-file` (`U+EA94`).
  static const IconData goToFile = IconData(
    0xea94,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `go-to-search` (`U+EC32`).
  static const IconData goToSearch = IconData(
    0xec32,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `google-gemini` (`U+ECD1`).
  static const IconData googleGemini = IconData(
    0xecd1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `grabber` (`U+EB02`).
  static const IconData grabber = IconData(
    0xeb02,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `graph` (`U+EB03`).
  static const IconData graph = IconData(
    0xeb03,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `graph-left` (`U+EBAD`).
  static const IconData graphLeft = IconData(
    0xebad,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `graph-line` (`U+EBE2`).
  static const IconData graphLine = IconData(
    0xebe2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `graph-scatter` (`U+EBE3`).
  static const IconData graphScatter = IconData(
    0xebe3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `gripper` (`U+EB04`).
  static const IconData gripper = IconData(
    0xeb04,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `gripper-corner` (`U+ECF6`).
  static const IconData gripperCorner = IconData(
    0xecf6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `group-by-ref-type` (`U+EB97`).
  static const IconData groupByRefType = IconData(
    0xeb97,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `heart` (`U+EB05`).
  static const IconData heart = IconData(
    0xeb05,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `heart-filled` (`U+EC04`).
  static const IconData heartFilled = IconData(
    0xec04,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `history` (`U+EA82`). Alias of `clock`.
  static const IconData history = IconData(
    0xea82,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `home` (`U+EB06`).
  static const IconData home = IconData(
    0xeb06,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `horizontal-rule` (`U+EB07`).
  static const IconData horizontalRule = IconData(
    0xeb07,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `hubot` (`U+EB08`).
  static const IconData hubot = IconData(
    0xeb08,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `important` (`U+EC9B`).
  static const IconData important = IconData(
    0xec9b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `important-compact` (`U+EC9C`).
  static const IconData importantCompact = IconData(
    0xec9c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `inbox` (`U+EB09`).
  static const IconData inbox = IconData(
    0xeb09,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `indent` (`U+EBF9`).
  static const IconData indent = IconData(
    0xebf9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `index-zero` (`U+EC66`).
  static const IconData indexZero = IconData(
    0xec66,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `info` (`U+EA74`). Alias of `dialog-info`.
  static const IconData info = IconData(
    0xea74,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `insert` (`U+EC11`).
  static const IconData insert = IconData(
    0xec11,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `inspect` (`U+EBD1`).
  static const IconData inspect = IconData(
    0xebd1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `issue-closed` (`U+EBA4`).
  static const IconData issueClosed = IconData(
    0xeba4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `issue-draft` (`U+EBD9`). Alias of `debug-breakpoint-pending`.
  static const IconData issueDraft = IconData(
    0xebd9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `issue-opened` (`U+EA74`). Alias of `dialog-info`.
  static const IconData issueOpened = IconData(
    0xea74,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `issue-reopened` (`U+EB0B`).
  static const IconData issueReopened = IconData(
    0xeb0b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `issues` (`U+EB0C`).
  static const IconData issues = IconData(
    0xeb0c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `italic` (`U+EB0D`).
  static const IconData italic = IconData(
    0xeb0d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `jersey` (`U+EB0E`).
  static const IconData jersey = IconData(
    0xeb0e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `json` (`U+EB0F`). Alias of `bracket`.
  static const IconData json = IconData(
    0xeb0f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `kebab-horizontal` (`U+EA7C`). Alias of `ellipsis`.
  static const IconData kebabHorizontal = IconData(
    0xea7c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `kebab-vertical` (`U+EB10`).
  static const IconData kebabVertical = IconData(
    0xeb10,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `key` (`U+EB11`).
  static const IconData key = IconData(
    0xeb11,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `keyboard` (`U+EA65`).
  static const IconData keyboard = IconData(
    0xea65,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `keyboard-tab` (`U+EC3C`).
  static const IconData keyboardTab = IconData(
    0xec3c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `keyboard-tab-above` (`U+EC44`).
  static const IconData keyboardTabAbove = IconData(
    0xec44,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `keyboard-tab-below` (`U+EC45`).
  static const IconData keyboardTabBelow = IconData(
    0xec45,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `kimi` (`U+ECD2`).
  static const IconData kimi = IconData(
    0xecd2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `law` (`U+EB12`).
  static const IconData law = IconData(
    0xeb12,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layers` (`U+EBD2`).
  static const IconData layers = IconData(
    0xebd2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layers-active` (`U+EBD4`).
  static const IconData layersActive = IconData(
    0xebd4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layers-dot` (`U+EBD3`).
  static const IconData layersDot = IconData(
    0xebd3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout` (`U+EBEB`).
  static const IconData layout = IconData(
    0xebeb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-activitybar-left` (`U+EBEC`).
  static const IconData layoutActivitybarLeft = IconData(
    0xebec,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-activitybar-right` (`U+EBED`).
  static const IconData layoutActivitybarRight = IconData(
    0xebed,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-centered` (`U+EBF7`).
  static const IconData layoutCentered = IconData(
    0xebf7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-density-compact` (`U+ECF4`).
  static const IconData layoutDensityCompact = IconData(
    0xecf4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-density-default` (`U+ECF5`).
  static const IconData layoutDensityDefault = IconData(
    0xecf5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-menubar` (`U+EBF6`).
  static const IconData layoutMenubar = IconData(
    0xebf6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-panel` (`U+EBF2`).
  static const IconData layoutPanel = IconData(
    0xebf2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-panel-center` (`U+EBEF`).
  static const IconData layoutPanelCenter = IconData(
    0xebef,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-panel-dock` (`U+EC49`).
  static const IconData layoutPanelDock = IconData(
    0xec49,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-panel-justify` (`U+EBF0`).
  static const IconData layoutPanelJustify = IconData(
    0xebf0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-panel-left` (`U+EBEE`).
  static const IconData layoutPanelLeft = IconData(
    0xebee,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-panel-off` (`U+EC01`).
  static const IconData layoutPanelOff = IconData(
    0xec01,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-panel-right` (`U+EBF1`).
  static const IconData layoutPanelRight = IconData(
    0xebf1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-sidebar-left` (`U+EBF3`).
  static const IconData layoutSidebarLeft = IconData(
    0xebf3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-sidebar-left-dock` (`U+EC4A`).
  static const IconData layoutSidebarLeftDock = IconData(
    0xec4a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-sidebar-left-off` (`U+EC02`).
  static const IconData layoutSidebarLeftOff = IconData(
    0xec02,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-sidebar-right` (`U+EBF4`).
  static const IconData layoutSidebarRight = IconData(
    0xebf4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-sidebar-right-dock` (`U+EC4B`).
  static const IconData layoutSidebarRightDock = IconData(
    0xec4b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-sidebar-right-off` (`U+EC00`).
  static const IconData layoutSidebarRightOff = IconData(
    0xec00,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `layout-statusbar` (`U+EBF5`).
  static const IconData layoutStatusbar = IconData(
    0xebf5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `library` (`U+EB9C`).
  static const IconData library = IconData(
    0xeb9c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `library-compact` (`U+EC8F`).
  static const IconData libraryCompact = IconData(
    0xec8f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `light-bulb` (`U+EA61`).
  static const IconData lightBulb = IconData(
    0xea61,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `lightbulb` (`U+EA61`). Alias of `light-bulb`.
  static const IconData lightbulb = IconData(
    0xea61,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `lightbulb-autofix` (`U+EB13`).
  static const IconData lightbulbAutofix = IconData(
    0xeb13,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `lightbulb-compact` (`U+ECB3`).
  static const IconData lightbulbCompact = IconData(
    0xecb3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `lightbulb-empty` (`U+EC40`).
  static const IconData lightbulbEmpty = IconData(
    0xec40,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `lightbulb-sparkle` (`U+EC1F`).
  static const IconData lightbulbSparkle = IconData(
    0xec1f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `lightbulb-sparkle-autofix` (`U+EC1F`). Alias of `lightbulb-sparkle`.
  static const IconData lightbulbSparkleAutofix = IconData(
    0xec1f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `link` (`U+EB15`).
  static const IconData link = IconData(
    0xeb15,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `link-external` (`U+EB14`).
  static const IconData linkExternal = IconData(
    0xeb14,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `list-filter` (`U+EB83`).
  static const IconData listFilter = IconData(
    0xeb83,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `list-flat` (`U+EB84`).
  static const IconData listFlat = IconData(
    0xeb84,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `list-ordered` (`U+EB16`).
  static const IconData listOrdered = IconData(
    0xeb16,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `list-selection` (`U+EB85`).
  static const IconData listSelection = IconData(
    0xeb85,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `list-tree` (`U+EB86`).
  static const IconData listTree = IconData(
    0xeb86,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `list-unordered` (`U+EB17`).
  static const IconData listUnordered = IconData(
    0xeb17,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `live-share` (`U+EB18`).
  static const IconData liveShare = IconData(
    0xeb18,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `loading` (`U+EB19`).
  static const IconData loading = IconData(
    0xeb19,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `loading-compact` (`U+ECB4`).
  static const IconData loadingCompact = IconData(
    0xecb4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `location` (`U+EB1A`).
  static const IconData location = IconData(
    0xeb1a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `lock` (`U+EA75`). Alias of `gist-private`.
  static const IconData lock = IconData(
    0xea75,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `lock-small` (`U+EBE7`).
  static const IconData lockSmall = IconData(
    0xebe7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `log-in` (`U+EA6F`).
  static const IconData logIn = IconData(
    0xea6f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `log-out` (`U+EA6E`).
  static const IconData logOut = IconData(
    0xea6e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `logo-github` (`U+EA84`). Alias of `github`.
  static const IconData logoGithub = IconData(
    0xea84,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `magnet` (`U+EBAE`).
  static const IconData magnet = IconData(
    0xebae,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mail` (`U+EB1C`).
  static const IconData mail = IconData(
    0xeb1c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mail-read` (`U+EB1B`).
  static const IconData mailRead = IconData(
    0xeb1b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mail-reply` (`U+EA7D`).
  static const IconData mailReply = IconData(
    0xea7d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `map` (`U+EC05`). Alias of `fold-horizontal`.
  static const IconData map = IconData(
    0xec05,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `map-filled` (`U+EC06`). Alias of `fold-horizontal-filled`.
  static const IconData mapFilled = IconData(
    0xec06,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `map-horizontal` (`U+EC05`). Alias of `fold-horizontal`.
  static const IconData mapHorizontal = IconData(
    0xec05,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `map-horizontal-filled` (`U+EC06`). Alias of `fold-horizontal-filled`.
  static const IconData mapHorizontalFilled = IconData(
    0xec06,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `map-vertical` (`U+EC30`). Alias of `fold-vertical`.
  static const IconData mapVertical = IconData(
    0xec30,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `map-vertical-filled` (`U+EC31`). Alias of `fold-vertical-filled`.
  static const IconData mapVerticalFilled = IconData(
    0xec31,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mark-github` (`U+EA84`). Alias of `github`.
  static const IconData markGithub = IconData(
    0xea84,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `markdown` (`U+EB1D`).
  static const IconData markdown = IconData(
    0xeb1d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mcp` (`U+EC47`).
  static const IconData mcp = IconData(
    0xec47,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `megaphone` (`U+EB1E`).
  static const IconData megaphone = IconData(
    0xeb1e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mention` (`U+EB1F`).
  static const IconData mention = IconData(
    0xeb1f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `menu` (`U+EB94`).
  static const IconData menu = IconData(
    0xeb94,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `menu-selection` (`U+EAB2`). Alias of `check`.
  static const IconData menuSelection = IconData(
    0xeab2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `menu-submenu` (`U+EAB6`). Alias of `chevron-right`.
  static const IconData menuSubmenu = IconData(
    0xeab6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `menubar-more` (`U+EA7C`). Alias of `ellipsis`.
  static const IconData menuBarMore = IconData(
    0xea7c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `merge` (`U+EBAB`).
  static const IconData merge = IconData(
    0xebab,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `merge-into` (`U+EC6B`).
  static const IconData mergeInto = IconData(
    0xec6b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `metered-connection` (`U+ECF7`).
  static const IconData meteredConnection = IconData(
    0xecf7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mic` (`U+EC12`).
  static const IconData mic = IconData(
    0xec12,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mic-compact` (`U+ECEA`).
  static const IconData micCompact = IconData(
    0xecea,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mic-download` (`U+ECCD`).
  static const IconData micDownload = IconData(
    0xeccd,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mic-download-compact` (`U+ECCE`).
  static const IconData micDownloadCompact = IconData(
    0xecce,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mic-filled` (`U+EC1C`).
  static const IconData micFilled = IconData(
    0xec1c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mic-off` (`U+ECF0`).
  static const IconData micOff = IconData(
    0xecf0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mic-off-compact` (`U+ECF1`).
  static const IconData micOffCompact = IconData(
    0xecf1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `microscope` (`U+EA79`). Alias of `beaker`.
  static const IconData microscope = IconData(
    0xea79,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `microsoft` (`U+ECD3`).
  static const IconData microsoft = IconData(
    0xecd3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `milestone` (`U+EB20`). Alias of `git-pull-request-milestone`.
  static const IconData milestone = IconData(
    0xeb20,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mirror` (`U+EA69`).
  static const IconData mirror = IconData(
    0xea69,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mirror-private` (`U+EA75`). Alias of `gist-private`.
  static const IconData mirrorPrivate = IconData(
    0xea75,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mirror-public` (`U+EA69`). Alias of `mirror`.
  static const IconData mirrorPublic = IconData(
    0xea69,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `more` (`U+EA7C`). Alias of `ellipsis`.
  static const IconData more = IconData(
    0xea7c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mortar-board` (`U+EB21`).
  static const IconData mortarBoard = IconData(
    0xeb21,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `move` (`U+EB22`).
  static const IconData move = IconData(
    0xeb22,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `multiple-windows` (`U+EB23`).
  static const IconData multipleWindows = IconData(
    0xeb23,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `music` (`U+EC1B`).
  static const IconData music = IconData(
    0xec1b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `mute` (`U+EB24`).
  static const IconData mute = IconData(
    0xeb24,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `new-collection` (`U+EC58`).
  static const IconData newCollection = IconData(
    0xec58,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `new-file` (`U+EA7F`). Alias of `file-add`.
  static const IconData newFile = IconData(
    0xea7f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `new-folder` (`U+EA80`). Alias of `file-directory-create`.
  static const IconData newFolder = IconData(
    0xea80,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `new-session` (`U+EC84`).
  static const IconData newSession = IconData(
    0xec84,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `newline` (`U+EBEA`).
  static const IconData newline = IconData(
    0xebea,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// Upstream identifier `newLine` for `newline`
  /// (`U+EBEA`).
  static const IconData newLine = newline;

  /// `no-newline` (`U+EB25`).
  static const IconData noNewline = IconData(
    0xeb25,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `note` (`U+EB26`).
  static const IconData note = IconData(
    0xeb26,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `notebook` (`U+EBAF`).
  static const IconData notebook = IconData(
    0xebaf,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `notebook-template` (`U+EBBF`).
  static const IconData notebookTemplate = IconData(
    0xebbf,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `octoface` (`U+EB27`).
  static const IconData octoface = IconData(
    0xeb27,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `open-in-product` (`U+EC65`).
  static const IconData openInProduct = IconData(
    0xec65,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `open-in-window` (`U+EC83`).
  static const IconData openInWindow = IconData(
    0xec83,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `open-preview` (`U+EB28`).
  static const IconData openPreview = IconData(
    0xeb28,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `openai` (`U+EC81`).
  static const IconData openai = IconData(
    0xec81,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `organization` (`U+EA7E`).
  static const IconData organization = IconData(
    0xea7e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `organization-filled` (`U+EA7E`). Alias of `organization`.
  static const IconData organizationFilled = IconData(
    0xea7e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `organization-outline` (`U+EA7E`). Alias of `organization`.
  static const IconData organizationOutline = IconData(
    0xea7e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `output` (`U+EB9D`).
  static const IconData output = IconData(
    0xeb9d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `package` (`U+EB29`).
  static const IconData package = IconData(
    0xeb29,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `paintcan` (`U+EB2A`).
  static const IconData paintcan = IconData(
    0xeb2a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `pass` (`U+EBA4`). Alias of `issue-closed`.
  static const IconData pass = IconData(
    0xeba4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `pass-compact` (`U+EC9A`).
  static const IconData passCompact = IconData(
    0xec9a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `pass-filled` (`U+EBB3`).
  static const IconData passFilled = IconData(
    0xebb3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `pass-filled-compact` (`U+ECB5`).
  static const IconData passFilledCompact = IconData(
    0xecb5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `pencil` (`U+EA73`). Alias of `edit`.
  static const IconData pencil = IconData(
    0xea73,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `percentage` (`U+EC33`).
  static const IconData percentage = IconData(
    0xec33,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `person` (`U+EA67`).
  static const IconData person = IconData(
    0xea67,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `person-add` (`U+EBCD`).
  static const IconData personAdd = IconData(
    0xebcd,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `person-filled` (`U+EA67`). Alias of `person`.
  static const IconData personFilled = IconData(
    0xea67,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `person-follow` (`U+EA67`). Alias of `person`.
  static const IconData personFollow = IconData(
    0xea67,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `person-outline` (`U+EA67`). Alias of `person`.
  static const IconData personOutline = IconData(
    0xea67,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `person-voice` (`U+ECE4`).
  static const IconData personVoice = IconData(
    0xece4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `person-voice-compact` (`U+ECE5`).
  static const IconData personVoiceCompact = IconData(
    0xece5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `person-voice-filled` (`U+ECE6`).
  static const IconData personVoiceFilled = IconData(
    0xece6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `person-voice-filled-compact` (`U+ECE7`).
  static const IconData personVoiceFilledCompact = IconData(
    0xece7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `piano` (`U+EC1A`).
  static const IconData piano = IconData(
    0xec1a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `pie-chart` (`U+EBE4`).
  static const IconData pieChart = IconData(
    0xebe4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `pin` (`U+EB2B`).
  static const IconData pin = IconData(
    0xeb2b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `pinned` (`U+EBA0`).
  static const IconData pinned = IconData(
    0xeba0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `pinned-dirty` (`U+EBB2`).
  static const IconData pinnedDirty = IconData(
    0xebb2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `play` (`U+EB2C`).
  static const IconData play = IconData(
    0xeb2c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `play-circle` (`U+EBA6`).
  static const IconData playCircle = IconData(
    0xeba6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `plug` (`U+EB2D`).
  static const IconData plug = IconData(
    0xeb2d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `plus` (`U+EA60`). Alias of `add`.
  static const IconData plus = IconData(
    0xea60,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `preserve-case` (`U+EB2E`).
  static const IconData preserveCase = IconData(
    0xeb2e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `preview` (`U+EB2F`).
  static const IconData preview = IconData(
    0xeb2f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `primitive-dot` (`U+EA71`). Alias of `circle-filled`.
  static const IconData primitiveDot = IconData(
    0xea71,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `primitive-square` (`U+EA72`).
  static const IconData primitiveSquare = IconData(
    0xea72,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `project` (`U+EB30`).
  static const IconData project = IconData(
    0xeb30,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `project-compact` (`U+ECB6`).
  static const IconData projectCompact = IconData(
    0xecb6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `pulse` (`U+EB31`).
  static const IconData pulse = IconData(
    0xeb31,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `python` (`U+EC39`).
  static const IconData python = IconData(
    0xec39,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `question` (`U+EB32`).
  static const IconData question = IconData(
    0xeb32,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `quick-input-back` (`U+EA9B`). Alias of `arrow-left`.
  static const IconData quickInputBack = IconData(
    0xea9b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `quote` (`U+EB33`).
  static const IconData quote = IconData(
    0xeb33,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `quotes` (`U+EC60`).
  static const IconData quotes = IconData(
    0xec60,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `radio-tower` (`U+EB34`).
  static const IconData radioTower = IconData(
    0xeb34,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `reactions` (`U+EB35`).
  static const IconData reactions = IconData(
    0xeb35,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `record` (`U+EBA7`).
  static const IconData record = IconData(
    0xeba7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `record-keys` (`U+EA65`). Alias of `keyboard`.
  static const IconData recordKeys = IconData(
    0xea65,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `record-keys-compact` (`U+EC90`).
  static const IconData recordKeysCompact = IconData(
    0xec90,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `record-small` (`U+EBFA`).
  static const IconData recordSmall = IconData(
    0xebfa,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `redo` (`U+EBB0`).
  static const IconData redo = IconData(
    0xebb0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `references` (`U+EB36`).
  static const IconData references = IconData(
    0xeb36,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `refresh` (`U+EB37`).
  static const IconData refresh = IconData(
    0xeb37,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `refresh-compact` (`U+ECB7`).
  static const IconData refreshCompact = IconData(
    0xecb7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `regex` (`U+EB38`).
  static const IconData regex = IconData(
    0xeb38,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `remote` (`U+EB3A`).
  static const IconData remote = IconData(
    0xeb3a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `remote-compact` (`U+EC91`).
  static const IconData remoteCompact = IconData(
    0xec91,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `remote-explorer` (`U+EB39`).
  static const IconData remoteExplorer = IconData(
    0xeb39,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `remove` (`U+EB3B`).
  static const IconData remove = IconData(
    0xeb3b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `remove-close` (`U+EA76`). Alias of `close`.
  static const IconData removeClose = IconData(
    0xea76,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `remove-small` (`U+EC7C`).
  static const IconData removeSmall = IconData(
    0xec7c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `rename` (`U+EC61`).
  static const IconData rename = IconData(
    0xec61,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repl` (`U+EA85`). Alias of `console`.
  static const IconData repl = IconData(
    0xea85,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `replace` (`U+EB3D`).
  static const IconData replace = IconData(
    0xeb3d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `replace-all` (`U+EB3C`).
  static const IconData replaceAll = IconData(
    0xeb3c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `reply` (`U+EA7D`). Alias of `mail-reply`.
  static const IconData reply = IconData(
    0xea7d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo` (`U+EA62`).
  static const IconData repo = IconData(
    0xea62,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo-clone` (`U+EB3E`).
  static const IconData repoClone = IconData(
    0xeb3e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo-compact` (`U+EC93`).
  static const IconData repoCompact = IconData(
    0xec93,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo-create` (`U+EA60`). Alias of `add`.
  static const IconData repoCreate = IconData(
    0xea60,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo-delete` (`U+EA62`). Alias of `repo`.
  static const IconData repoDelete = IconData(
    0xea62,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo-fetch` (`U+EC1D`). Alias of `git-fetch`.
  static const IconData repoFetch = IconData(
    0xec1d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo-force-push` (`U+EB3F`).
  static const IconData repoForcePush = IconData(
    0xeb3f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo-forked` (`U+EA63`). Alias of `gist-fork`.
  static const IconData repoForked = IconData(
    0xea63,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo-forked-compact` (`U+EC92`).
  static const IconData repoForkedCompact = IconData(
    0xec92,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo-pinned` (`U+EC43`).
  static const IconData repoPinned = IconData(
    0xec43,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo-pull` (`U+EB40`).
  static const IconData repoPull = IconData(
    0xeb40,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo-push` (`U+EB41`).
  static const IconData repoPush = IconData(
    0xeb41,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo-selected` (`U+EC69`).
  static const IconData repoSelected = IconData(
    0xec69,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `repo-sync` (`U+EA77`).
  static const IconData repoSync = IconData(
    0xea77,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `report` (`U+EB42`).
  static const IconData report = IconData(
    0xeb42,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `report-question` (`U+ECF8`).
  static const IconData reportQuestion = IconData(
    0xecf8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `request-changes` (`U+EB43`).
  static const IconData requestChanges = IconData(
    0xeb43,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `right-panel-hide` (`U+ECC7`).
  static const IconData rightPanelHide = IconData(
    0xecc7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `right-panel-show` (`U+ECC8`).
  static const IconData rightPanelShow = IconData(
    0xecc8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `robot` (`U+EC20`).
  static const IconData robot = IconData(
    0xec20,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `rocket` (`U+EB44`).
  static const IconData rocket = IconData(
    0xeb44,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `rocket-compact` (`U+EC9D`).
  static const IconData rocketCompact = IconData(
    0xec9d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `root-folder` (`U+EB46`).
  static const IconData rootFolder = IconData(
    0xeb46,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `root-folder-opened` (`U+EB45`).
  static const IconData rootFolderOpened = IconData(
    0xeb45,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `rss` (`U+EB47`).
  static const IconData rss = IconData(
    0xeb47,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `ruby` (`U+EB48`).
  static const IconData ruby = IconData(
    0xeb48,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `run` (`U+EB2C`). Alias of `play`.
  static const IconData run = IconData(
    0xeb2c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `run-above` (`U+EBBD`).
  static const IconData runAbove = IconData(
    0xebbd,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `run-all` (`U+EB9E`).
  static const IconData runAll = IconData(
    0xeb9e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `run-all-coverage` (`U+EC2D`).
  static const IconData runAllCoverage = IconData(
    0xec2d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `run-below` (`U+EBBE`).
  static const IconData runBelow = IconData(
    0xebbe,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `run-compact` (`U+ECC4`).
  static const IconData runCompact = IconData(
    0xecc4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `run-coverage` (`U+EC2C`).
  static const IconData runCoverage = IconData(
    0xec2c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `run-errors` (`U+EBDE`).
  static const IconData runErrors = IconData(
    0xebde,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `run-with-deps` (`U+EC62`).
  static const IconData runWithDeps = IconData(
    0xec62,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `save` (`U+EB4B`).
  static const IconData save = IconData(
    0xeb4b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `save-all` (`U+EB49`).
  static const IconData saveAll = IconData(
    0xeb49,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `save-as` (`U+EB4A`).
  static const IconData saveAs = IconData(
    0xeb4a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `screen-cut` (`U+EC7F`).
  static const IconData screenCut = IconData(
    0xec7f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `screen-full` (`U+EB4C`).
  static const IconData screenFull = IconData(
    0xeb4c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `screen-normal` (`U+EB4D`).
  static const IconData screenNormal = IconData(
    0xeb4d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `scrollbar-button-down` (`U+EB6E`).
  static const IconData scrollbarButtonDown = IconData(
    0xeb6e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `scrollbar-button-left` (`U+EB6F`).
  static const IconData scrollbarButtonLeft = IconData(
    0xeb6f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `scrollbar-button-right` (`U+EB70`).
  static const IconData scrollbarButtonRight = IconData(
    0xeb70,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `scrollbar-button-up` (`U+EB71`).
  static const IconData scrollbarButtonUp = IconData(
    0xeb71,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `search` (`U+EA6D`).
  static const IconData search = IconData(
    0xea6d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `search-compact` (`U+ECB8`).
  static const IconData searchCompact = IconData(
    0xecb8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `search-fuzzy` (`U+EC0D`).
  static const IconData searchFuzzy = IconData(
    0xec0d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `search-large` (`U+EC70`).
  static const IconData searchLarge = IconData(
    0xec70,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `search-save` (`U+EA6D`). Alias of `search`.
  static const IconData searchSave = IconData(
    0xea6d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `search-sparkle` (`U+EC50`).
  static const IconData searchSparkle = IconData(
    0xec50,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `search-stop` (`U+EB4E`).
  static const IconData searchStop = IconData(
    0xeb4e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `selection` (`U+EB85`). Alias of `list-selection`.
  static const IconData selection = IconData(
    0xeb85,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `send` (`U+EC0F`).
  static const IconData send = IconData(
    0xec0f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `send-to-remote-agent` (`U+EC53`).
  static const IconData sendToRemoteAgent = IconData(
    0xec53,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `server` (`U+EB50`).
  static const IconData server = IconData(
    0xeb50,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `server-environment` (`U+EBA3`).
  static const IconData serverEnvironment = IconData(
    0xeba3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `server-process` (`U+EBA2`).
  static const IconData serverProcess = IconData(
    0xeba2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `session-in-progress` (`U+EC77`).
  static const IconData sessionInProgress = IconData(
    0xec77,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `session-in-progress-compact` (`U+ECB9`).
  static const IconData sessionInProgressCompact = IconData(
    0xecb9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `settings` (`U+EB52`).
  static const IconData settings = IconData(
    0xeb52,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `settings-compact` (`U+ECC2`).
  static const IconData settingsCompact = IconData(
    0xecc2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `settings-gear` (`U+EB51`).
  static const IconData settingsGear = IconData(
    0xeb51,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `share` (`U+EC25`).
  static const IconData share = IconData(
    0xec25,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `share-window` (`U+EC88`).
  static const IconData shareWindow = IconData(
    0xec88,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `shield` (`U+EB53`).
  static const IconData shield = IconData(
    0xeb53,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `shield-compact` (`U+EC94`).
  static const IconData shieldCompact = IconData(
    0xec94,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `sign-in` (`U+EA6F`). Alias of `log-in`.
  static const IconData signIn = IconData(
    0xea6f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `sign-out` (`U+EA6E`). Alias of `log-out`.
  static const IconData signOut = IconData(
    0xea6e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `skip` (`U+EC6A`).
  static const IconData skip = IconData(
    0xec6a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `smiley` (`U+EB54`).
  static const IconData smiley = IconData(
    0xeb54,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `snake` (`U+EC16`).
  static const IconData snake = IconData(
    0xec16,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `sort-percentage` (`U+EC33`). Alias of `percentage`.
  static const IconData sortPercentage = IconData(
    0xec33,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `sort-precedence` (`U+EB55`).
  static const IconData sortPrecedence = IconData(
    0xeb55,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `source-control` (`U+EA68`).
  static const IconData sourceControl = IconData(
    0xea68,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `sparkle` (`U+EC10`).
  static const IconData sparkle = IconData(
    0xec10,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `sparkle-compact` (`U+EC95`).
  static const IconData sparkleCompact = IconData(
    0xec95,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `sparkle-filled` (`U+EC21`).
  static const IconData sparkleFilled = IconData(
    0xec21,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `split-horizontal` (`U+EB56`).
  static const IconData splitHorizontal = IconData(
    0xeb56,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `split-vertical` (`U+EB57`).
  static const IconData splitVertical = IconData(
    0xeb57,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `squirrel` (`U+EB58`).
  static const IconData squirrel = IconData(
    0xeb58,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `star` (`U+EA6A`).
  static const IconData star = IconData(
    0xea6a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `star-add` (`U+EA6A`). Alias of `star`.
  static const IconData starAdd = IconData(
    0xea6a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `star-delete` (`U+EA6A`). Alias of `star`.
  static const IconData starDelete = IconData(
    0xea6a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `star-empty` (`U+EA6A`). Alias of `star`.
  static const IconData starEmpty = IconData(
    0xea6a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `star-full` (`U+EB59`).
  static const IconData starFull = IconData(
    0xeb59,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `star-half` (`U+EB5A`).
  static const IconData starHalf = IconData(
    0xeb5a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `stop` (`U+EA87`). Alias of `dialog-error`.
  static const IconData stop = IconData(
    0xea87,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `stop-circle` (`U+EBA5`).
  static const IconData stopCircle = IconData(
    0xeba5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `strikethrough` (`U+EC64`).
  static const IconData strikethrough = IconData(
    0xec64,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `surround-with` (`U+EC24`).
  static const IconData surroundWith = IconData(
    0xec24,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-array` (`U+EA8A`). Alias of `array`.
  static const IconData symbolArray = IconData(
    0xea8a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-boolean` (`U+EA8F`).
  static const IconData symbolBoolean = IconData(
    0xea8f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-class` (`U+EB5B`).
  static const IconData symbolClass = IconData(
    0xeb5b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-color` (`U+EB5C`).
  static const IconData symbolColor = IconData(
    0xeb5c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-color-compact` (`U+EC96`).
  static const IconData symbolColorCompact = IconData(
    0xec96,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-constant` (`U+EB5D`).
  static const IconData symbolConstant = IconData(
    0xeb5d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-constructor` (`U+EA8C`).
  static const IconData symbolConstructor = IconData(
    0xea8c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-customcolor` (`U+EB5C`). Alias of `symbol-color`.
  static const IconData symbolCustomColor = IconData(
    0xeb5c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-enum` (`U+EA95`).
  static const IconData symbolEnum = IconData(
    0xea95,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-enum-member` (`U+EB5E`).
  static const IconData symbolEnumMember = IconData(
    0xeb5e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-event` (`U+EA86`).
  static const IconData symbolEvent = IconData(
    0xea86,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-field` (`U+EB5F`).
  static const IconData symbolField = IconData(
    0xeb5f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-file` (`U+EB60`).
  static const IconData symbolFile = IconData(
    0xeb60,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-folder` (`U+EA83`). Alias of `file-directory`.
  static const IconData symbolFolder = IconData(
    0xea83,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-function` (`U+EA8C`). Alias of `symbol-constructor`.
  static const IconData symbolFunction = IconData(
    0xea8c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-interface` (`U+EB61`).
  static const IconData symbolInterface = IconData(
    0xeb61,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-key` (`U+EA93`).
  static const IconData symbolKey = IconData(
    0xea93,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-keyword` (`U+EB62`).
  static const IconData symbolKeyword = IconData(
    0xeb62,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-method` (`U+EA8C`). Alias of `symbol-constructor`.
  static const IconData symbolMethod = IconData(
    0xea8c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-method-arrow` (`U+EC41`).
  static const IconData symbolMethodArrow = IconData(
    0xec41,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-misc` (`U+EB63`).
  static const IconData symbolMisc = IconData(
    0xeb63,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-module` (`U+EA8B`).
  static const IconData symbolModule = IconData(
    0xea8b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-namespace` (`U+EA8B`). Alias of `symbol-module`.
  static const IconData symbolNamespace = IconData(
    0xea8b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-null` (`U+EA8F`). Alias of `symbol-boolean`.
  static const IconData symbolNull = IconData(
    0xea8f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-number` (`U+EA90`).
  static const IconData symbolNumber = IconData(
    0xea90,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-numeric` (`U+EA90`). Alias of `symbol-number`.
  static const IconData symbolNumeric = IconData(
    0xea90,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-object` (`U+EA8B`). Alias of `symbol-module`.
  static const IconData symbolObject = IconData(
    0xea8b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-operator` (`U+EB64`).
  static const IconData symbolOperator = IconData(
    0xeb64,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-package` (`U+EA8B`). Alias of `symbol-module`.
  static const IconData symbolPackage = IconData(
    0xea8b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-parameter` (`U+EA92`).
  static const IconData symbolParameter = IconData(
    0xea92,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-property` (`U+EB65`).
  static const IconData symbolProperty = IconData(
    0xeb65,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-reference` (`U+EA94`). Alias of `go-to-file`.
  static const IconData symbolReference = IconData(
    0xea94,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-ruler` (`U+EA96`).
  static const IconData symbolRuler = IconData(
    0xea96,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-snippet` (`U+EB66`).
  static const IconData symbolSnippet = IconData(
    0xeb66,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-string` (`U+EB8D`).
  static const IconData symbolString = IconData(
    0xeb8d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-struct` (`U+EA91`).
  static const IconData symbolStruct = IconData(
    0xea91,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-structure` (`U+EA91`). Alias of `symbol-struct`.
  static const IconData symbolStructure = IconData(
    0xea91,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-text` (`U+EA93`). Alias of `symbol-key`.
  static const IconData symbolText = IconData(
    0xea93,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-type-parameter` (`U+EA92`). Alias of `symbol-parameter`.
  static const IconData symbolTypeParameter = IconData(
    0xea92,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-unit` (`U+EA96`). Alias of `symbol-ruler`.
  static const IconData symbolUnit = IconData(
    0xea96,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-value` (`U+EA95`). Alias of `symbol-enum`.
  static const IconData symbolValue = IconData(
    0xea95,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `symbol-variable` (`U+EA88`).
  static const IconData symbolVariable = IconData(
    0xea88,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `sync` (`U+EA77`). Alias of `repo-sync`.
  static const IconData sync = IconData(
    0xea77,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `sync-compact` (`U+ECBA`).
  static const IconData syncCompact = IconData(
    0xecba,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `sync-ignored` (`U+EB9F`).
  static const IconData syncIgnored = IconData(
    0xeb9f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `table` (`U+EBB7`).
  static const IconData table = IconData(
    0xebb7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `tag` (`U+EA66`). Alias of `git-pull-request-label`.
  static const IconData tag = IconData(
    0xea66,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `tag-add` (`U+EA66`). Alias of `git-pull-request-label`.
  static const IconData tagAdd = IconData(
    0xea66,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `tag-remove` (`U+EA66`). Alias of `git-pull-request-label`.
  static const IconData tagRemove = IconData(
    0xea66,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `target` (`U+EBF8`).
  static const IconData target = IconData(
    0xebf8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `tasklist` (`U+EB67`).
  static const IconData tasklist = IconData(
    0xeb67,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `telescope` (`U+EB68`).
  static const IconData telescope = IconData(
    0xeb68,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal` (`U+EA85`). Alias of `console`.
  static const IconData terminal = IconData(
    0xea85,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-bash` (`U+EBCA`).
  static const IconData terminalBash = IconData(
    0xebca,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-cmd` (`U+EBC4`).
  static const IconData terminalCmd = IconData(
    0xebc4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-compact` (`U+ECBB`).
  static const IconData terminalCompact = IconData(
    0xecbb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-debian` (`U+EBC5`).
  static const IconData terminalDebian = IconData(
    0xebc5,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-decoration-error` (`U+EBFB`). Alias of `error-small`.
  static const IconData terminalDecorationError = IconData(
    0xebfb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-decoration-incomplete` (`U+EABC`). Alias of `circle`.
  static const IconData terminalDecorationIncomplete = IconData(
    0xeabc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-decoration-mark` (`U+EB8A`). Alias of `circle-small-filled`.
  static const IconData terminalDecorationMark = IconData(
    0xeb8a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-decoration-success` (`U+EA71`). Alias of `circle-filled`.
  static const IconData terminalDecorationSuccess = IconData(
    0xea71,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-git-bash` (`U+EC71`).
  static const IconData terminalGitBash = IconData(
    0xec71,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-linux` (`U+EBC6`).
  static const IconData terminalLinux = IconData(
    0xebc6,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-powershell` (`U+EBC7`).
  static const IconData terminalPowershell = IconData(
    0xebc7,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-secure` (`U+EC85`).
  static const IconData terminalSecure = IconData(
    0xec85,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-tmux` (`U+EBC8`).
  static const IconData terminalTmux = IconData(
    0xebc8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `terminal-ubuntu` (`U+EBC9`).
  static const IconData terminalUbuntu = IconData(
    0xebc9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `text-size` (`U+EB69`).
  static const IconData textSize = IconData(
    0xeb69,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `thinking` (`U+EC59`).
  static const IconData thinking = IconData(
    0xec59,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `three-bars` (`U+EB6A`).
  static const IconData threeBars = IconData(
    0xeb6a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `thumbsdown` (`U+EB6B`).
  static const IconData thumbsdown = IconData(
    0xeb6b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `thumbsdown-filled` (`U+EC13`).
  static const IconData thumbsdownFilled = IconData(
    0xec13,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// Upstream identifier `thumbsDownFilled` for `thumbsdown-filled`
  /// (`U+EC13`).
  static const IconData thumbsDownFilled = thumbsdownFilled;

  /// `thumbsup` (`U+EB6C`).
  static const IconData thumbsup = IconData(
    0xeb6c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `thumbsup-filled` (`U+EC14`).
  static const IconData thumbsupFilled = IconData(
    0xec14,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// Upstream identifier `thumbsUpFilled` for `thumbsup-filled`
  /// (`U+EC14`).
  static const IconData thumbsUpFilled = thumbsupFilled;

  /// `toolbar-more` (`U+EA7C`). Alias of `ellipsis`.
  static const IconData toolBarMore = IconData(
    0xea7c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `tools` (`U+EB6D`).
  static const IconData tools = IconData(
    0xeb6d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `trash` (`U+EA81`).
  static const IconData trash = IconData(
    0xea81,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `trashcan` (`U+EA81`). Alias of `trash`.
  static const IconData trashcan = IconData(
    0xea81,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `tree-filter-clear` (`U+EA76`). Alias of `close`.
  static const IconData treeFilterClear = IconData(
    0xea76,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `tree-filter-on-type-off` (`U+EB85`). Alias of `list-selection`.
  static const IconData treeFilterOnTypeOff = IconData(
    0xeb85,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `tree-filter-on-type-on` (`U+EB83`). Alias of `list-filter`.
  static const IconData treeFilterOnTypeOn = IconData(
    0xeb83,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `tree-item-expanded` (`U+EAB4`). Alias of `chevron-down`.
  static const IconData treeItemExpanded = IconData(
    0xeab4,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `tree-item-loading` (`U+EB19`). Alias of `loading`.
  static const IconData treeItemLoading = IconData(
    0xeb19,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `triangle-down` (`U+EB6E`). Alias of `scrollbar-button-down`.
  static const IconData triangleDown = IconData(
    0xeb6e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `triangle-left` (`U+EB6F`). Alias of `scrollbar-button-left`.
  static const IconData triangleLeft = IconData(
    0xeb6f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `triangle-right` (`U+EB70`). Alias of `scrollbar-button-right`.
  static const IconData triangleRight = IconData(
    0xeb70,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `triangle-up` (`U+EB71`). Alias of `scrollbar-button-up`.
  static const IconData triangleUp = IconData(
    0xeb71,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `trophy` (`U+ECF9`).
  static const IconData trophy = IconData(
    0xecf9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `twitter` (`U+EB72`).
  static const IconData twitter = IconData(
    0xeb72,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `type-hierarchy` (`U+EBB9`).
  static const IconData typeHierarchy = IconData(
    0xebb9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `type-hierarchy-sub` (`U+EBBA`).
  static const IconData typeHierarchySub = IconData(
    0xebba,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `type-hierarchy-super` (`U+EBBB`).
  static const IconData typeHierarchySuper = IconData(
    0xebbb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `unarchive` (`U+EC76`).
  static const IconData unarchive = IconData(
    0xec76,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `unfold` (`U+EB73`).
  static const IconData unfold = IconData(
    0xeb73,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `ungroup-by-ref-type` (`U+EB98`).
  static const IconData ungroupByRefType = IconData(
    0xeb98,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `unlock` (`U+EB74`).
  static const IconData unlock = IconData(
    0xeb74,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `unmute` (`U+EB75`).
  static const IconData unmute = IconData(
    0xeb75,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `unpin` (`U+EC9E`).
  static const IconData unpin = IconData(
    0xec9e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `unverified` (`U+EB76`).
  static const IconData unverified = IconData(
    0xeb76,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `variable` (`U+EA88`). Alias of `symbol-variable`.
  static const IconData variable = IconData(
    0xea88,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `variable-group` (`U+EBB8`).
  static const IconData variableGroup = IconData(
    0xebb8,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `verified` (`U+EB77`).
  static const IconData verified = IconData(
    0xeb77,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `verified-filled` (`U+EBE9`).
  static const IconData verifiedFilled = IconData(
    0xebe9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `versions` (`U+EB78`).
  static const IconData versions = IconData(
    0xeb78,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `vm` (`U+EA7A`). Alias of `device-desktop`.
  static const IconData vm = IconData(
    0xea7a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `vm-active` (`U+EB79`).
  static const IconData vmActive = IconData(
    0xeb79,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `vm-compact` (`U+ECC3`).
  static const IconData vmCompact = IconData(
    0xecc3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `vm-connect` (`U+EBA9`).
  static const IconData vmConnect = IconData(
    0xeba9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `vm-outline` (`U+EB7A`).
  static const IconData vmOutline = IconData(
    0xeb7a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `vm-pending` (`U+ECBC`).
  static const IconData vmPending = IconData(
    0xecbc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `vm-running` (`U+EB7B`).
  static const IconData vmRunning = IconData(
    0xeb7b,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `vm-small` (`U+EC79`).
  static const IconData vmSmall = IconData(
    0xec79,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `voice-mode` (`U+ECCB`).
  static const IconData voiceMode = IconData(
    0xeccb,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `voice-mode-compact` (`U+ECCC`).
  static const IconData voiceModeCompact = IconData(
    0xeccc,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `voice-mode-download` (`U+ECCF`).
  static const IconData voiceModeDownload = IconData(
    0xeccf,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `voice-mode-download-compact` (`U+ECD0`).
  static const IconData voiceModeDownloadCompact = IconData(
    0xecd0,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `vr` (`U+EC18`).
  static const IconData vr = IconData(
    0xec18,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `vscode` (`U+EC29`).
  static const IconData vscode = IconData(
    0xec29,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `vscode-insiders` (`U+EC2A`).
  static const IconData vscodeInsiders = IconData(
    0xec2a,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `vscode-insiders-outline` (`U+ECC9`).
  static const IconData vscodeInsidersOutline = IconData(
    0xecc9,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `vscode-outline` (`U+ECCA`).
  static const IconData vscodeOutline = IconData(
    0xecca,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `wand` (`U+EBCF`).
  static const IconData wand = IconData(
    0xebcf,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `warning` (`U+EA6C`). Alias of `alert`.
  static const IconData warning = IconData(
    0xea6c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `warning-compact` (`U+EC99`).
  static const IconData warningCompact = IconData(
    0xec99,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `watch` (`U+EB7C`).
  static const IconData watch = IconData(
    0xeb7c,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `whitespace` (`U+EB7D`).
  static const IconData whitespace = IconData(
    0xeb7d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `whole-word` (`U+EB7E`).
  static const IconData wholeWord = IconData(
    0xeb7e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `window` (`U+EB7F`).
  static const IconData window = IconData(
    0xeb7f,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `window-active` (`U+EC72`).
  static const IconData windowActive = IconData(
    0xec72,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `window-compact` (`U+EC97`).
  static const IconData windowCompact = IconData(
    0xec97,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `word-wrap` (`U+EB80`).
  static const IconData wordWrap = IconData(
    0xeb80,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `workspace-trusted` (`U+EBC1`).
  static const IconData workspaceTrusted = IconData(
    0xebc1,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `workspace-unknown` (`U+EBC3`).
  static const IconData workspaceUnknown = IconData(
    0xebc3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `workspace-unspecified` (`U+EBC3`). Alias of `workspace-unknown`.
  static const IconData workspaceUnspecified = IconData(
    0xebc3,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `workspace-untrusted` (`U+EBC2`).
  static const IconData workspaceUntrusted = IconData(
    0xebc2,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `worktree` (`U+EC7E`).
  static const IconData worktree = IconData(
    0xec7e,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `worktree-compact` (`U+ECBD`).
  static const IconData worktreeCompact = IconData(
    0xecbd,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `worktree-small` (`U+EC7D`).
  static const IconData worktreeSmall = IconData(
    0xec7d,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `wrench` (`U+EB65`). Alias of `symbol-property`.
  static const IconData wrench = IconData(
    0xeb65,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `wrench-subaction` (`U+EB65`). Alias of `symbol-property`.
  static const IconData wrenchSubaction = IconData(
    0xeb65,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `x` (`U+EA76`). Alias of `close`.
  static const IconData x = IconData(
    0xea76,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `xai` (`U+ECEC`).
  static const IconData xai = IconData(
    0xecec,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `zap` (`U+EA86`). Alias of `symbol-event`.
  static const IconData zap = IconData(
    0xea86,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `zoom-in` (`U+EB81`).
  static const IconData zoomIn = IconData(
    0xeb81,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// `zoom-out` (`U+EB82`).
  static const IconData zoomOut = IconData(
    0xeb82,
    fontFamily: codiconFontFamily,
    fontPackage: codiconFontPackage,
  );

  /// Returns the renderable [IconData] for [name], or `null` when [name] is
  /// unknown or has no glyph in the bundled font.
  ///
  /// Lookup is exact (aliases are separate keys); see [aliasesOf] to find
  /// other names for the same glyph and [headCodepointOf] to inspect
  /// HEAD names that are missing from the font.
  static IconData? byName(String name) => codiconIcons[name];

  /// Returns the renderable code point for [name], or `null` when [name] is
  /// unknown or has no glyph in the bundled font.
  static int? codepointOf(String name) => codiconCodepoints[name];

  /// Returns the VS Code HEAD code point for [name], or `null` when [name]
  /// is not a HEAD codicon (including names missing from the font).
  static int? headCodepointOf(String name) => codiconHeadCodepoints[name];

  /// Whether [name] is a VS Code HEAD codicon with no glyph in the bundled
  /// font.
  static bool isUnavailable(String name) =>
      codiconUnavailableCodepoints.containsKey(name);

  /// Returns the HEAD code point for an unavailable [name], or `null` when
  /// [name] is unknown or renderable.
  static int? unavailableCodepointOf(String name) =>
      codiconUnavailableCodepoints[name];

  /// Returns a canonical [IconData] for [codePoint], or `null` when no
  /// renderable glyph uses it.
  static IconData? byCodepoint(int codePoint) =>
      codiconIconsByCodepoint[codePoint];

  /// Whether [name] is a renderable key of [codiconIcons].
  static bool hasIcon(String name) => codiconIcons.containsKey(name);

  /// Whether [codePoint] belongs to a renderable mapped glyph.
  static bool hasCodepoint(int codePoint) =>
      codiconIconsByCodepoint.containsKey(codePoint);

  /// Whether [codePoint] belongs to a HEAD name missing from the bundled
  /// font.
  static bool isUnavailableCodepoint(int codePoint) =>
      codiconUnavailableNamesByCodepoint.containsKey(codePoint);

  /// All renderable names mapped to [codePoint], in alphabetical order.
  static List<String> namesForCodepoint(int codePoint) =>
      codiconNamesByCodepoint[codePoint] ?? const <String>[];

  /// All unavailable HEAD names for [codePoint], in alphabetical order.
  static List<String> unavailableNamesForCodepoint(int codePoint) =>
      codiconUnavailableNamesByCodepoint[codePoint] ?? const <String>[];

  /// Other renderable names that resolve to the same glyph as [name].
  ///
  /// Returns an empty list for unknown names, names missing from the font,
  /// and names without aliases.
  static List<String> aliasesOf(String name) {
    final int? codePoint = codiconCodepoints[name];
    if (codePoint == null) {
      return const <String>[];
    }
    return codiconNamesByCodepoint[codePoint]!
        .where((String alias) => alias != name)
        .toList(growable: false);
  }

  /// Whether [icon] is a codicon glyph that spins by default (`loading`
  /// and its derived alias `tree-item-loading`).
  static bool isDefaultSpin(IconData icon) =>
      icon.fontFamily == codiconFontFamily &&
      codiconDefaultSpinCodepoints.contains(icon.codePoint);

  /// Whether [icon] is a glyph upstream spins when `codicon-modifier-spin`
  /// is applied (`gear`, `loading`, `sync`).
  static bool isModifierSpin(IconData icon) =>
      icon.fontFamily == codiconFontFamily &&
      codiconModifierSpinCodepoints.contains(icon.codePoint);
}
