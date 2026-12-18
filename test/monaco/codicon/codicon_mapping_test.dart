import 'dart:io';

import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';

import 'head_codicons_reference.dart';

/// Parses `.codicon-<name>:before { content: "\xxxx" }` rules from the legacy
/// `@vscode/codicons@0.0.22` CSS fixture. It is used only for backwards
/// compatibility checks: the current mapping is generated from the VS Code
/// HEAD snapshots in `fixtures/vscode-head/`.
Map<String, int> parseCodiconCss(String css) {
  final RegExp rule = RegExp(
    r'\.codicon-([a-zA-Z0-9-]+):before\s*\{\s*content:\s*"\\([0-9a-fA-F]+)"\s*\}',
  );
  final Map<String, int> result = <String, int>{};
  for (final RegExpMatch match in rule.allMatches(css)) {
    final String name = match.group(1)!;
    final int codePoint = int.parse(match.group(2)!, radix: 16);
    if (result.containsKey(name)) {
      throw StateError('CSS fixture contains duplicate rule for $name');
    }
    result[name] = codePoint;
  }
  return result;
}

void main() {
  final HeadCodiconReference head = HeadCodiconReference.load();
  final CodiconFontReference font = CodiconFontReference.load(
    'assets/fonts/codicon.ttf',
  );
  final Set<int> fontCodePoints = font.codePoints;
  final Set<String> availableNames = head.namesInFont(fontCodePoints);
  final Map<String, int> expectedAvailable = <String, int>{
    for (final String name in availableNames) name: head.headCodePoints[name]!,
  };
  final Map<String, int> expectedUnavailable = <String, int>{
    for (final MapEntry<String, int> entry in head.headCodePoints.entries)
      if (!availableNames.contains(entry.key)) entry.key: entry.value,
  };
  final Map<int, List<String>> expectedGroups = <int, List<String>>{};
  expectedAvailable.forEach((String name, int codePoint) {
    expectedGroups.putIfAbsent(codePoint, () => <String>[]).add(name);
  });
  for (final List<String> names in expectedGroups.values) {
    names.sort();
  }
  final int expectedAliasGroups = expectedGroups.values
      .where((List<String> names) => names.length > 1)
      .length;
  final int expectedAliasNames =
      expectedAvailable.length - expectedGroups.length;

  group('independent HEAD reference', () {
    test('fixtures are the expected VS Code HEAD codicon snapshots', () {
      // codiconsLibrary.ts: 764 identifiers / 764 names / 657 code points.
      expect(head.libraryEntries.length, 764);
      expect(head.libraryCodePoints.length, 764);
      expect(head.libraryCodePoints.values.toSet().length, 657);
      // codicons.ts: codiconsDerived has 32 entries.
      expect(head.derivedEntries.length, 32);
      // Effective Codicon = { ...library, ...derived }: 789 names / 793 ids.
      expect(head.headCodePoints.length, 789);
      expect(head.identifiersByName.length, 789);
      expect(head.identifierCount, 793);
      expect(head.headCodePoints.values.toSet().length, 658);
      // Three identifiers are re-registered by derived, seven names collide.
      expect(head.overriddenIdentifiers, <String>{
        'gitFetch',
        'chatImport',
        'chatExport',
      });
      expect(head.nameCollisions, <String>{
        'chat-export',
        'chat-import',
        'export',
        'git-fetch',
        'newline',
        'thumbsdown-filled',
        'thumbsup-filled',
      });
      // Only `git-fetch` changes code point when derived overrides the library;
      // the other collisions keep the same code point under a second id.
      expect(head.libraryCodePoints['git-fetch'], 0xecb2);
      expect(head.headCodePoints['git-fetch'], 0xec1d);
      for (final String name in head.nameCollisions) {
        if (name == 'git-fetch') {
          continue;
        }
        expect(
          head.libraryCodePoints[name],
          head.headCodePoints[name],
          reason: 'derived collision changed the code point of $name',
        );
      }
      // HEAD adds UTF-16 compare / git-branch-checkout and drops the old
      // git-fetch code point U+ECB2 from the effective name mapping.
      expect(head.headCodePoints['compare'], 0xecfa);
      expect(head.headCodePoints['git-branch-checkout'], 0xecfb);
      expect(head.headCodePoints.values.contains(0xecb2), isFalse);
    });

    test('font reference has 659 cmap code points and 651 glyphs', () {
      expect(font.codePoints.length, 659);
      expect(font.numGlyphs, 651);
      expect(font.distinctGlyphCount, 650);
      expect(font.codePoints.reduce((int a, int b) => a < b ? a : b), 0xea60);
      expect(font.codePoints.reduce((int a, int b) => a > b ? a : b), 0xecfb);
    });

    test('font coverage: all 658 HEAD code points render, none are missing', () {
      final Set<int> headCodePoints = head.headCodePoints.values.toSet();
      final Set<int> missing = headCodePoints.difference(fontCodePoints);
      final Set<int> fontOnly = fontCodePoints.difference(headCodePoints);

      expect(expectedAvailable.length, 789);
      expect(expectedAvailable.values.toSet().length, 658);
      expect(expectedUnavailable.length, 0);
      expect(expectedUnavailable.values.toSet().length, 0);
      expect(missing, expectedUnavailable.values.toSet());
      // The 0.0.46-51 upgrade covers the formerly missing U+ECCD..U+ECFB range.
      expect(missing, isEmpty);
      expect(
        fontCodePoints,
        containsAll(<int>{for (int cp = 0xeccd; cp <= 0xecfb; cp++) cp}),
      );
      expect(fontOnly, <int>{0xecb2});
    });
  });

  group('Dart mapping matches the independent HEAD reference', () {
    test('head, renderable and unavailable maps are exact', () {
      expect(codiconHeadCodepoints, equals(head.headCodePoints));
      expect(codiconCodepoints, equals(expectedAvailable));
      expect(codiconUnavailableCodepoints, equals(expectedUnavailable));
      expect(
        codiconUnavailableNames,
        expectedUnavailable.keys.toList()..sort(),
      );
      expect(codiconFontOnlyCodepoints, <int>[0xecb2]);
      expect(Codicon.headCodepoints, same(codiconHeadCodepoints));
      expect(Codicon.codepoints, same(codiconCodepoints));
      expect(Codicon.unavailableCodepoints, same(codiconUnavailableCodepoints));
      expect(Codicon.unavailableNames, same(codiconUnavailableNames));
      expect(Codicon.fontOnlyCodepoints, same(codiconFontOnlyCodepoints));
    });

    test('every renderable name has a glyph and an IconData', () {
      expect(codiconCodepoints.length, 789);
      expect(codiconIcons.length, codiconCodepoints.length);
      expect(codiconIcons.keys.toSet(), codiconCodepoints.keys.toSet());
      expect(codiconCodepoints.values.toSet().length, 658);
      expect(
        codiconCodepoints.values.toSet().difference(fontCodePoints),
        isEmpty,
      );
      for (final MapEntry<String, int> entry in expectedAvailable.entries) {
        final String name = entry.key;
        final int codePoint = entry.value;
        final IconData? icon = codiconIcons[name];
        expect(icon, isNotNull, reason: 'missing IconData for $name');
        expect(icon!.codePoint, codePoint, reason: 'codePoint for $name');
        expect(icon.fontFamily, codiconFontFamily);
        expect(icon.fontPackage, codiconFontPackage);
        expect(codiconCodepoints[name], codePoint);
        expect(Codicon.headCodepointOf(name), codePoint);
        expect(Codicon.byName(name), same(icon));
        expect(Codicon.codepointOf(name), codePoint);
        expect(Codicon.hasIcon(name), isTrue);
        expect(Codicon.hasCodepoint(codePoint), isTrue);
        expect(Codicon.isUnavailable(name), isFalse);
        expect(Codicon.unavailableCodepointOf(name), isNull);
        expect(Codicon.byCodepoint(codePoint), isNotNull);
        expect(Codicon.byCodepoint(codePoint)!.codePoint, codePoint);
        expect(Codicon.namesForCodepoint(codePoint), contains(name));
      }
    });

    test('every unavailable HEAD name is tracked and never renders', () {
      // The 0.0.46-51 font has no gap, so the diagnostic lists are empty; the
      // loop below stays as the invariant for future font downgrades.
      expect(codiconUnavailableCodepoints.length, 0);
      for (final MapEntry<String, int> entry in expectedUnavailable.entries) {
        final String name = entry.key;
        final int codePoint = entry.value;
        final bool inFont = fontCodePoints.contains(codePoint);
        expect(inFont, isFalse, reason: 'unavailable $name has a font glyph');
        expect(Codicon.byName(name), isNull);
        expect(Codicon.codepointOf(name), isNull);
        expect(Codicon.hasIcon(name), isFalse);
        expect(Codicon.aliasesOf(name), isEmpty);
        expect(Codicon.headCodepointOf(name), codePoint);
        expect(Codicon.isUnavailable(name), isTrue);
        expect(Codicon.unavailableCodepointOf(name), codePoint);
        expect(Codicon.hasCodepoint(codePoint), isFalse);
        expect(Codicon.byCodepoint(codePoint), isNull);
        expect(Codicon.isUnavailableCodepoint(codePoint), isTrue);
        expect(Codicon.namesForCodepoint(codePoint), isEmpty);
        expect(Codicon.unavailableNamesForCodepoint(codePoint), <String>[name]);
      }
      expect(codiconUnavailableCodepoints.length, 0);
      expect(codiconUnavailableNames.length, 0);
      expect(codiconUnavailableNames.toSet(), expectedUnavailable.keys.toSet());
      expect(codiconUnavailableNames, isEmpty);
    });

    test('font-only glyph U+ECB2 is reported but not reachable by name', () {
      expect(Codicon.fontOnlyCodepoints, <int>[0xecb2]);
      expect(Codicon.hasCodepoint(0xecb2), isFalse);
      expect(Codicon.byCodepoint(0xecb2), isNull);
      expect(Codicon.isUnavailableCodepoint(0xecb2), isFalse);
      expect(Codicon.namesForCodepoint(0xecb2), isEmpty);
      expect(Codicon.headCodepointOf('git-fetch'), 0xec1d);
    });

    test('names are sorted and maps mirror the generated data', () {
      final List<String> availableSorted = expectedAvailable.keys.toList()
        ..sort();
      final List<String> headSorted = head.headCodePoints.keys.toList()..sort();
      expect(Codicon.names, availableSorted);
      expect(codiconIcons.keys.toList(), availableSorted);
      expect(codiconCodepoints.keys.toList(), availableSorted);
      expect(Codicon.headNames, headSorted);
      expect(Codicon.headCodepoints.keys.toList(), headSorted);
      expect(Codicon.icons, same(codiconIcons));
      expect(Codicon.iconsByCodepoint, same(codiconIconsByCodepoint));
    });

    test('canonical byCodepoint is the alphabetically first name', () {
      expect(codiconIconsByCodepoint.keys.toSet(), expectedGroups.keys.toSet());
      for (final MapEntry<int, List<String>> entry in expectedGroups.entries) {
        final String first = entry.value.first;
        expect(
          Codicon.byCodepoint(entry.key),
          same(codiconIcons[first]),
          reason: 'canonical icon for U+${entry.key.toRadixString(16)}',
        );
        expect(Codicon.byCodepoint(entry.key)!.codePoint, entry.key);
      }
    });
  });

  group('aliases and shared glyphs', () {
    test('every HEAD alias group is exposed consistently', () {
      expect(expectedAliasGroups, 90);
      expect(expectedAliasNames, 131);
      expectedGroups.forEach((int codePoint, List<String> names) {
        expect(Codicon.namesForCodepoint(codePoint), names);
        expect(codiconNamesByCodepoint[codePoint], names);
        for (final String name in names) {
          expect(Codicon.codepointOf(name), codePoint);
          final List<String> aliases = Codicon.aliasesOf(name);
          expect(aliases, names.where((String n) => n != name).toList());
        }
      });
    });

    test('alias names resolve to the same IconData', () {
      expect(Codicon.byName('plus'), same(Codicon.byName('add')));
      expect(Codicon.byName('gist-new'), same(Codicon.byName('add')));
      expect(Codicon.byName('repo-create'), same(Codicon.byName('add')));
      expect(Codicon.byCodepoint(0xea60), same(Codicon.add));
      expect(Codicon.byCodepoint(0xea76), same(Codicon.close));
      expect(Codicon.byCodepoint(0xea6c), same(Codicon.alert));
      expect(Codicon.byCodepoint(0xea77), same(Codicon.repoSync));
      expect(Codicon.aliasesOf('add'), <String>[
        'gist-new',
        'plus',
        'repo-create',
      ]);
      expect(Codicon.aliasesOf('close'), <String>[
        'dialog-close',
        'remove-close',
        'tree-filter-clear',
        'x',
      ]);
      expect(Codicon.aliasesOf('alert'), <String>['dialog-warning', 'warning']);
      expect(Codicon.aliasesOf('folder-library'), isEmpty);
      expect(Codicon.aliasesOf('sync'), <String>['repo-sync']);
    });
  });

  group('derived icons, overrides and duplicate identifiers', () {
    test('derived aliases resolve to their library icons', () {
      final Map<String, int> derived = <String, int>{
        'dialog-error': 0xea87,
        'dialog-warning': 0xea6c,
        'dialog-info': 0xea74,
        'dialog-close': 0xea76,
        'tree-item-expanded': 0xeab4,
        'tree-filter-on-type-on': 0xeb83,
        'tree-filter-on-type-off': 0xeb85,
        'tree-filter-clear': 0xea76,
        'tree-item-loading': 0xeb19,
        'menu-selection': 0xeab2,
        'menu-submenu': 0xeab6,
        'menubar-more': 0xea7c,
        'scrollbar-button-left': 0xeb6f,
        'scrollbar-button-right': 0xeb70,
        'scrollbar-button-up': 0xeb71,
        'scrollbar-button-down': 0xeb6e,
        'toolbar-more': 0xea7c,
        'quick-input-back': 0xea9b,
        'drop-down-button': 0xeab4,
        'symbol-customcolor': 0xeb5c,
        'newline': 0xebea,
        'thumbsdown-filled': 0xec13,
        'thumbsup-filled': 0xec14,
        'git-fetch': 0xec1d,
        'lightbulb-sparkle-autofix': 0xec1f,
        'debug-breakpoint-pending': 0xebd9,
        'chat-import': 0xec86,
        'chat-export': 0xec87,
      };
      derived.forEach((String name, int codePoint) {
        expect(head.headCodePoints[name], codePoint, reason: name);
        expect(Codicon.headCodepointOf(name), codePoint, reason: name);
        expect(Codicon.codepointOf(name), codePoint, reason: name);
        expect(Codicon.byName(name)!.codePoint, codePoint, reason: name);
      });
      expect(Codicon.dialogError, same(Codicon.error));
      expect(Codicon.treeItemExpanded, same(Codicon.chevronDown));
      expect(Codicon.dropDownButton, same(Codicon.chevronDown));
      expect(Codicon.treeItemLoading, same(Codicon.loading));
      expect(Codicon.menuSelection, same(Codicon.check));
      expect(Codicon.quickInputBack, same(Codicon.arrowLeft));
      expect(Codicon.gitFetch, same(Codicon.repoFetch));
      expect(Codicon.compareChanges, same(Codicon.gitCompare));
      expect(Codicon.aliasesOf('git-fetch'), <String>['repo-fetch']);
      expect(Codicon.aliasesOf('dialog-error'), <String>['error', 'stop']);
      expect(Codicon.aliasesOf('tree-item-loading'), <String>['loading']);
    });

    test('derived overrides use HEAD identity/code point, not the old font', () {
      // `git-fetch` was U+ECB2 in @vscode/codicons@0.0.46-22's library; HEAD's
      // derived entry re-registers it at U+EC1D (same glyph as `repo-fetch`).
      expect(head.libraryCodePoints['git-fetch'], 0xecb2);
      expect(Codicon.gitFetch.codePoint, 0xec1d);
      expect(Codicon.gitFetch, same(Codicon.repoFetch));
      expect(Codicon.aliasesOf('git-fetch'), <String>['repo-fetch']);
      // The other colliding names keep their library code point.
      expect(Codicon.export.codePoint, 0xebac);
      expect(Codicon.newline.codePoint, 0xebea);
      expect(Codicon.thumbsdownFilled.codePoint, 0xec13);
      expect(Codicon.thumbsupFilled.codePoint, 0xec14);
      expect(Codicon.chatImport.codePoint, 0xec86);
      expect(Codicon.chatExport.codePoint, 0xec87);
    });

    test('identifiers that differ from camelCase(name) are still fields', () {
      // Extra identifiers in codiconsDerived for colliding names.
      expect(Codicon.exportIcon, same(Codicon.export));
      expect(Codicon.newLine, same(Codicon.newline));
      expect(Codicon.thumbsDownFilled, same(Codicon.thumbsdownFilled));
      expect(Codicon.thumbsUpFilled, same(Codicon.thumbsupFilled));
      // Derived identifiers whose spelling differs from camelCase(name).
      expect(Codicon.menuBarMore.codePoint, 0xea7c);
      expect(Codicon.toolBarMore.codePoint, 0xea7c);
      expect(Codicon.symbolCustomColor.codePoint, 0xeb5c);
      expect(Codicon.menuBarMore, same(codiconIcons['menubar-more']));
      expect(Codicon.toolBarMore, same(codiconIcons['toolbar-more']));
      expect(
        Codicon.symbolCustomColor,
        same(codiconIcons['symbol-customcolor']),
      );
    });

    test(
      'new HEAD-only derived icons are renderable after the font upgrade',
      () {
        expect(Codicon.isUnavailable('compare'), isFalse);
        expect(Codicon.isUnavailable('git-branch-checkout'), isFalse);
        expect(Codicon.headCodepointOf('compare'), 0xecfa);
        expect(Codicon.headCodepointOf('git-branch-checkout'), 0xecfb);
        expect(Codicon.unavailableCodepointOf('compare'), isNull);
        expect(Codicon.unavailableCodepointOf('git-branch-checkout'), isNull);
        expect(Codicon.byName('compare'), isNotNull);
        expect(Codicon.byName('compare')!.codePoint, 0xecfa);
        expect(Codicon.byName('git-branch-checkout'), isNotNull);
        expect(Codicon.byName('git-branch-checkout')!.codePoint, 0xecfb);
        expect(Codicon.codepointOf('compare'), 0xecfa);
        expect(Codicon.codepointOf('git-branch-checkout'), 0xecfb);
        expect(Codicon.namesForCodepoint(0xecfa), <String>['compare']);
        expect(Codicon.namesForCodepoint(0xecfb), <String>[
          'git-branch-checkout',
        ]);
        expect(Codicon.aliasesOf('compare'), isEmpty);
        expect(codiconUnavailableNames, isEmpty);
      },
    );
  });

  group('spot checks', () {
    test('well-known icon names and code points', () {
      final Map<String, int> spots = <String, int>{
        'account': 0xeb99,
        'activate-breakpoints': 0xea97,
        'add': 0xea60,
        'plus': 0xea60,
        'alert': 0xea6c,
        'warning': 0xea6c,
        'arrow-left': 0xea9b,
        'check': 0xeab2,
        'chevron-down': 0xeab4,
        'chevron-right': 0xeab6,
        'close': 0xea76,
        'x': 0xea76,
        'copy': 0xebcc,
        'debug-all': 0xebdc,
        'error': 0xea87,
        'export': 0xebac,
        'filter-filled': 0xebce,
        'folder-library': 0xebdf,
        'gear': 0xeaf8,
        'git-pull-request': 0xea64,
        'info': 0xea74,
        'library': 0xeb9c,
        'light-bulb': 0xea61,
        'lightbulb': 0xea61,
        'list-filter': 0xeb83,
        'list-selection': 0xeb85,
        'loading': 0xeb19,
        'more': 0xea7c,
        'package': 0xeb29,
        'run-errors': 0xebde,
        'sync': 0xea77,
        'compass-active': 0xebd7,
      };
      for (final MapEntry<String, int> spot in spots.entries) {
        expect(
          head.headCodePoints[spot.key],
          spot.value,
          reason: 'HEAD reference changed for ${spot.key}',
        );
        expect(Codicon.codepointOf(spot.key), spot.value);
        expect(Codicon.byName(spot.key)!.codePoint, spot.value);
      }
    });

    test('new 1.15 font icons added after codicon 0.0.22', () {
      final Map<String, int> newIcons = <String, int>{
        'ask': 0xec80,
        'ask-compact': 0xecc1,
        'agent': 0xec67,
        'claude': 0xec82,
        'copilot': 0xec1e,
        'developer-tools': 0xecbe,
        'git-pull-request-comment': 0xecc5,
        'newline': 0xebea,
        'robot': 0xec20,
        'voice-mode': 0xeccb,
        'voice-mode-compact': 0xeccc,
        'chat-import': 0xec86,
        'chat-export': 0xec87,
        'lightbulb-sparkle-autofix': 0xec1f,
        'debug-breakpoint-pending': 0xebd9,
        'scrollbar-button-left': 0xeb6f,
        'tree-item-expanded': 0xeab4,
        'tree-item-loading': 0xeb19,
        'compare-changes': 0xeafd,
        'git-compare': 0xeafd,
      };
      for (final MapEntry<String, int> spot in newIcons.entries) {
        expect(
          head.headCodePoints[spot.key],
          spot.value,
          reason: 'HEAD reference for new icon ${spot.key}',
        );
        expect(Codicon.codepointOf(spot.key), spot.value);
        expect(Codicon.byName(spot.key)!.codePoint, spot.value);
        expect(
          fontCodePoints.contains(spot.value),
          isTrue,
          reason: '${spot.key} must have a glyph in the 1.15 font',
        );
      }
    });

    test('HEAD icons added by the 0.0.46-51 font are renderable', () {
      final Map<String, int> upgraded = <String, int>{
        'mic-download': 0xeccd,
        'google-gemini': 0xecd1,
        'person-voice': 0xece4,
        'trophy': 0xecf9,
        'compare': 0xecfa,
        'git-branch-checkout': 0xecfb,
        'close-small': 0xecee,
        'copilot-dot': 0xecf2,
        'layout-density-compact': 0xecf4,
      };
      for (final MapEntry<String, int> entry in upgraded.entries) {
        expect(Codicon.isUnavailable(entry.key), isFalse, reason: entry.key);
        expect(Codicon.headCodepointOf(entry.key), entry.value);
        expect(Codicon.byName(entry.key), isNotNull, reason: entry.key);
        expect(Codicon.byName(entry.key)!.codePoint, entry.value);
        expect(Codicon.codepointOf(entry.key), entry.value);
        expect(Codicon.namesForCodepoint(entry.value), contains(entry.key));
        expect(Codicon.unavailableNamesForCodepoint(entry.value), isEmpty);
        expect(
          fontCodePoints.contains(entry.value),
          isTrue,
          reason: '${entry.key} must have a glyph in the 0.0.46-51 font',
        );
      }
      expect(codiconUnavailableNames, isEmpty);
      expect(codiconUnavailableCodepoints, isEmpty);
    });

    test('generated static constants exist, including camelCase and keywords', () {
      expect(Codicon.add, same(codiconIcons['add']));
      expect(Codicon.add.codePoint, 0xea60);
      expect(Codicon.gitPullRequest.codePoint, 0xea64);
      expect(Codicon.gitPullRequestAbandoned.codePoint, 0xea64);
      expect(Codicon.lightBulb.codePoint, 0xea61);
      expect(Codicon.folderLibrary.codePoint, 0xebdf);
      expect(Codicon.chevronDown.codePoint, 0xeab4);
      // `export`, `library` and `sync` are Dart built-in identifiers and plain
      // upstream icon names; they must still be usable as fields.
      expect(Codicon.export.codePoint, codiconCodepoints['export']);
      expect(Codicon.library.codePoint, codiconCodepoints['library']);
      expect(Codicon.sync.codePoint, 0xea77);
      expect(Codicon.package.codePoint, codiconCodepoints['package']);
      expect(Codicon.runErrors.codePoint, 0xebde);
      // New fields for HEAD names / derived identifiers.
      expect(Codicon.voiceMode, same(codiconIcons['voice-mode']));
      expect(
        Codicon.voiceModeCompact,
        same(codiconIcons['voice-mode-compact']),
      );
      expect(Codicon.developerTools, same(codiconIcons['developer-tools']));
      expect(Codicon.gitFetch, same(codiconIcons['git-fetch']));
      expect(Codicon.repoFetch, same(codiconIcons['repo-fetch']));
      expect(Codicon.newline, same(codiconIcons['newline']));
      expect(Codicon.newLine, same(Codicon.newline));
    });
  });

  group('legacy @vscode/codicons@0.0.22 compatibility', () {
    final Map<String, int> legacy = parseCodiconCss(
      File('test/monaco/codicon/fixtures/codicon-0.0.22.css')
          .readAsStringSync(),
    );

    test('legacy fixture is the 0.0.22 rule set', () {
      expect(legacy.length, 465);
      expect(legacy.values.toSet().length, 376);
      expect(
        legacy.values.toSet().reduce((int a, int b) => a < b ? a : b),
        0xea60,
      );
      expect(
        legacy.values.toSet().reduce((int a, int b) => a > b ? a : b),
        0xebdf,
      );
    });

    test('all 465 legacy names remain renderable', () {
      for (final String name in legacy.keys) {
        expect(
          Codicon.hasIcon(name),
          isTrue,
          reason: 'legacy 0.0.22 name $name disappeared from the mapping',
        );
        expect(Codicon.byName(name), isNotNull, reason: name);
        expect(Codicon.byName(name)!.codePoint, codiconCodepoints[name]);
      }
      expect(
        legacy.values.toSet().difference(codiconCodepoints.values.toSet()),
        isEmpty,
        reason: 'legacy glyph code points should still be reachable in HEAD',
      );
    });

    test('legacy names follow HEAD remaps and keep all other code points', () {
      // Four legacy names now point at newer HEAD glyphs:
      //   git-branch*: EA68 -> EC6F (EA68 is now source-control)
      //   file-text:   EA7B -> EC5E (EA7B is now file)
      final Map<String, int> remapped = <String, int>{
        'git-branch': 0xec6f,
        'git-branch-create': 0xec6f,
        'git-branch-delete': 0xec6f,
        'file-text': 0xec5e,
      };
      int remapCount = 0;
      for (final MapEntry<String, int> entry in legacy.entries) {
        final int expected = remapped[entry.key] ?? entry.value;
        if (remapped.containsKey(entry.key)) {
          remapCount++;
          expect(entry.value, isNot(expected), reason: '${entry.key} remap');
        }
        expect(
          Codicon.codepointOf(entry.key),
          expected,
          reason: 'code point for legacy ${entry.key}',
        );
      }
      expect(remapCount, remapped.length);
      expect(Codicon.sourceControl.codePoint, 0xea68);
      expect(Codicon.file.codePoint, 0xea7b);
      expect(Codicon.gitBranch.codePoint, 0xec6f);
      expect(Codicon.gitBranchCreate, same(Codicon.gitBranch));
      expect(Codicon.gitBranchDelete, same(Codicon.gitBranch));
      expect(Codicon.fileText.codePoint, 0xec5e);
    });
  });

  group('unknown names and code points', () {
    test('unknown lookups return null / empty without throwing', () {
      expect(Codicon.byName('not-a-real-codicon'), isNull);
      expect(Codicon.byName(''), isNull);
      expect(Codicon.byName('ADD'), isNull, reason: 'names are case-sensitive');
      expect(Codicon.codepointOf('not-a-real-codicon'), isNull);
      expect(Codicon.headCodepointOf('not-a-real-codicon'), isNull);
      expect(Codicon.unavailableCodepointOf('not-a-real-codicon'), isNull);
      expect(Codicon.isUnavailable('not-a-real-codicon'), isFalse);
      expect(Codicon.hasIcon('not-a-real-codicon'), isFalse);
      expect(Codicon.aliasesOf('not-a-real-codicon'), isEmpty);
      expect(Codicon.byCodepoint(0x1234), isNull);
      expect(Codicon.byCodepoint(0), isNull);
      expect(Codicon.hasCodepoint(0x1234), isFalse);
      expect(Codicon.isUnavailableCodepoint(0x1234), isFalse);
      expect(Codicon.namesForCodepoint(0x1234), isEmpty);
      expect(Codicon.unavailableNamesForCodepoint(0x1234), isEmpty);
      // Unknown to HEAD, even though it is in the font-only range.
      expect(Codicon.hasCodepoint(0xecb2), isFalse);
      expect(Codicon.byCodepoint(0xecb2), isNull);
      expect(Codicon.headCodepointOf('git-fetch-legacy'), isNull);
    });
  });
}
