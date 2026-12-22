// Upstream-derived tests for the remaining built-in snippet variables the
// controller derives from its model/document/workspace/host inputs (wave131,
// MON-F-54).
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//
//   * `contrib/snippet/browser/snippetVariables.ts:161-206`
//     `ModelBasedVariableResolver`: `TM_DIRECTORY`/`TM_DIRECTORY_BASE` use
//     `path.dirname(model.uri.fsPath)` (returning '' when it is '.'),
//     `TM_FILEPATH` is the URI label (fsPath), and `RELATIVE_FILEPATH` is
//     `getUriLabel(uri, {relative: true, noPrefix: true})`;
//   * `snippetVariables.ts:212-244` `ClipboardBasedVariableResolver`:
//     undefined/empty clipboard stays unresolved, `multiCursorPaste` spread
//     assigns one non-blank line per cursor when the line count equals the
//     cursor/edit count;
//   * `snippetVariables.ts:245-269` `CommentBasedVariableResolver`:
//     `LINE_COMMENT`, `BLOCK_COMMENT_START`, `BLOCK_COMMENT_END` from the
//     resolved language configuration's `comments` (empty tokens undefined);
//   * `snippetVariables.ts:270-327` `TimeBasedVariableResolver`: every
//     `CURRENT_*` value from one `new Date()` snapshot, zero-padded
//     month/date/hour/minute/second/millisecond, English day/month names,
//     unix seconds/milliseconds, `±HH:MM` timezone offset and the host IANA
//     name;
//   * `snippetVariables.ts:329-377` `WorkspaceBasedVariableResolver`:
//     `WORKSPACE_NAME` is the single-folder basename (or the
//     `.code-workspace` basename without extension) and `WORKSPACE_FOLDER`
//     its fs path (or the config directory), both undefined for an empty
//     workspace;
//   * `snippetVariables.ts:379-393` `RandomBasedVariableResolver`:
//     `RANDOM` six decimal digits, `RANDOM_HEX` six base-16 digits, `UUID` a
//     v4 UUID (`base/common/uuid.ts:40-76` sets version 4 and variant bits);
//   * `snippetVariables.ts:62-77` `CompositeSnippetVariableResolver` order:
//     `snippetSession.ts:567-575,642-650` composes model, clipboard,
//     selection, comment, time, workspace and random resolvers per edit /
//     selection; explicit `variables` still win (parser snapshot).
//   * `contrib/snippet/test/browser/snippetVariables.test.ts`: "editor
//     variables, file/dir", "Add variable to insert value from clipboard",
//     "Add time variables for snippets", "Time-based snippet variables
//     resolve to the same values even as time progresses", "Add workspace
//     name and folder variables", "Add RELATIVE_FILEPATH snippet variable".
//
// Port seams: the controller takes the host inputs upstream reads from
// `model.uri`, `IWorkspaceContextService`, `Intl` and the clipboard
// (`documentUri`/`documentName`, `workspaceFolder`/`workspaceName`,
// `timezoneName`, `readClipboardText`), plus injectable `clock`/`random` for
// deterministic tests. `CLIPBOARD` is synchronous upstream because
// `ISnippetSessionInsertOptions.clipboardText` is awaited before insertion;
// the port's synchronous pipeline takes an already-read snapshot.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

final RegExp _randomDigits = RegExp(r'^\d{6}$');
final RegExp _randomHex = RegExp(r'^[0-9a-f]{6}$');
final RegExp _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

/// Builds the per-context built-in resolver the controller's
/// `snippetVariableResolverFactory` builds for one selection/edit.
SnippetVariableResolver _resolverFor(
  MonacoEditorController controller, {
  SnippetVariableResolver? hostResolver,
  DateTime? now,
  DateTime Function()? clock,
  math.Random? random,
  String? timezoneName,
  String? Function()? readClipboardText,
  int index = 0,
  int count = 1,
  Selection? selection,
}) {
  final SnippetVariableContext context = SnippetVariableContext(
    controller: controller,
    index: index,
    count: count,
    template: '',
    selection: selection ?? controller.selections.first,
  );
  return snippetVariableResolverForContext(
    context,
    hostResolver: hostResolver,
    now: now,
    clock: clock,
    random: random,
    timezoneName: timezoneName,
    readClipboardText: readClipboardText,
  );
}

void main() {
  group('time variables (TimeBasedVariableResolver)', () {
    test('insertSnippet resolves every CURRENT_* variable with upstream '
        'formats from the injected clock and host IANA zone', () {
      // `snippetVariables.test.ts` "Add time variables for snippets
      // #41631, #43140": every CURRENT_* name resolves. 2024-03-05
      // 07:09:11.042 UTC is a Tuesday in March; the IANA name is the host
      // value (Dart has no IANA lookup), the offset comes from the clock.
      final DateTime now = DateTime.utc(2024, 3, 5, 7, 9, 11, 42);
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        clock: () => now,
        timezoneName: 'Europe/Berlin',
      );
      addTearDown(controller.dispose);

      controller.insertSnippet(
        r'$CURRENT_YEAR|$CURRENT_YEAR_SHORT|$CURRENT_MONTH|'
        r'$CURRENT_DATE|$CURRENT_HOUR|$CURRENT_MINUTE|$CURRENT_SECOND|'
        r'$CURRENT_MILLISECOND|$CURRENT_DAY_NAME|$CURRENT_DAY_NAME_SHORT|'
        r'$CURRENT_MONTH_NAME|$CURRENT_MONTH_NAME_SHORT|'
        r'$CURRENT_SECONDS_UNIX|$CURRENT_MILLISECONDS_UNIX|'
        r'$CURRENT_TIMEZONE_OFFSET|$CURRENT_TIMEZONE_NAME',
      );

      expect(
        controller.value,
        '2024|24|03|05|07|09|11|042|Tuesday|Tue|March|Mar|'
        '1709622551|1709622551042|+00:00|Europe/Berlin',
      );
    });

    test(
      'all CURRENT_* values of one insertion come from a single clock read',
      () {
        // `snippetVariables.test.ts` "Time-based snippet variables resolve to
        // the same values even as time progresses": a TimeBasedVariableResolver
        // captures its date at construction. A clock that advances on every
        // read must therefore be read once per resolver/insertion.
        int reads = 0;
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
          clock: () {
            reads++;
            return DateTime.utc(2024, 1, 1, 0, 0, reads);
          },
        );
        addTearDown(controller.dispose);

        controller.insertSnippet(
          r'$CURRENT_HOUR:$CURRENT_MINUTE:$CURRENT_SECOND|'
          r'$CURRENT_SECONDS_UNIX',
        );

        expect(controller.value, '00:00:01|1704067201');
        expect(reads, 1);
      },
    );

    test(
      'a resolver keeps its captured instant across separate parses and falls '
      'back to a host resolver / default for CURRENT_TIMEZONE_NAME',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
        );
        addTearDown(controller.dispose);

        DateTime now = DateTime.utc(2024, 1, 1, 0, 0, 1);
        final SnippetVariableResolver resolver = _resolverFor(
          controller,
          clock: () => now,
        );
        expect(
          SnippetParser.parse(r'$CURRENT_SECOND', resolver: resolver).text,
          '01',
        );
        // The clock moves on, but the resolver's snapshot does not.
        now = DateTime.utc(2024, 1, 1, 0, 0, 2);
        expect(
          SnippetParser.parse(r'$CURRENT_SECOND', resolver: resolver).text,
          '01',
        );

        // Without a host IANA zone the variable is undefined, so a default is
        // kept; a host resolver can supply it.
        expect(
          SnippetParser.parse(
            r'${CURRENT_TIMEZONE_NAME:local}',
            resolver: _resolverFor(controller),
          ).text,
          'local',
        );
        expect(
          SnippetParser.parse(
            r'$CURRENT_TIMEZONE_NAME',
            resolver: _resolverFor(
              controller,
              hostResolver: const MapSnippetVariableResolver(<String, String>{
                'CURRENT_TIMEZONE_NAME': 'Host/Zone',
              }),
            ),
          ).text,
          'Host/Zone',
        );
      },
    );

    test(
      'the default factory reads the clock once for every edit of a batch',
      () {
        // Upstream `createEditsAndSnippetsFromEdits` constructs one
        // TimeBasedVariableResolver for the whole edit batch
        // (`snippetSession.ts:602`); the factory snapshots the clock on its
        // first context so both edits see the same instant.
        int reads = 0;
        final MonacoEditorController controller = MonacoEditorController(
          text: 'a\nb',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
        ]);

        final SnippetSession? session = SnippetSession.applyEdits(
          controller,
          <SnippetEdit>[
            SnippetEdit(
              range: Range(2, 1, 2, 1),
              template: r'$CURRENT_SECOND/$CURSOR_INDEX',
            ),
            SnippetEdit(
              range: Range(1, 1, 1, 1),
              template: r'$CURRENT_SECOND/$CURSOR_INDEX',
            ),
          ],
          resolverFactory: snippetVariableResolverFactory(
            clock: () {
              reads++;
              return DateTime.utc(2025, 1, 1, 0, 0, reads);
            },
          ),
        );

        expect(session, isNotNull);
        // Caller-supplied edit order: line 2 was supplied first (index 0),
        // line 1 second (index 1). Both CURRENT_SECOND values are from the
        // single clock read ('01', not '01' and '02').
        expect(controller.value, '01/1a\n01/0b');
        expect(reads, 1);
      },
    );
  });

  group('random variables (RandomBasedVariableResolver)', () {
    test('RANDOM is 6 decimal digits, RANDOM_HEX 6 lowercase hex, UUID v4', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        random: math.Random(1234),
      );
      addTearDown(controller.dispose);

      controller.insertSnippet(r'$RANDOM|$RANDOM_HEX|$UUID');

      final List<String> parts = controller.value.split('|');
      expect(parts, hasLength(3));
      expect(parts[0], matches(_randomDigits));
      expect(parts[1], matches(_randomHex));
      // version nibble 4, variant nibble 8/9/a/b, lowercase 8-4-4-4-12.
      expect(parts[2], matches(_uuidV4));
    });

    test(
      'samples are unique, stay in format and a seeded source is reproducible',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
        );
        addTearDown(controller.dispose);
        final SnippetVariableResolver resolver = _resolverFor(
          controller,
          random: math.Random(77),
        );
        final Set<String> randoms = <String>{};
        final Set<String> hexes = <String>{};
        final Set<String> uuids = <String>{};
        for (int i = 0; i < 40; i++) {
          final List<String> parts = SnippetParser.parse(
            r'$RANDOM,$RANDOM_HEX,$UUID',
            resolver: resolver,
          ).text.split(',');
          expect(parts[0], matches(_randomDigits));
          expect(parts[1], matches(_randomHex));
          expect(parts[2], matches(_uuidV4));
          randoms.add(parts[0]);
          hexes.add(parts[1]);
          uuids.add(parts[2]);
        }
        expect(randoms, hasLength(40));
        expect(hexes, hasLength(40));
        expect(uuids, hasLength(40));

        // The injected Random drives the values: equal seeds give equal output.
        String sample() {
          final MonacoEditorController seeded = MonacoEditorController(
            text: '',
            random: math.Random(99),
          );
          seeded.insertSnippet(r'$RANDOM|$RANDOM_HEX|$UUID');
          final String value = seeded.value;
          seeded.dispose();
          return value;
        }

        expect(sample(), sample());
      },
    );
  });

  group('comment variables (CommentBasedVariableResolver)', () {
    test('LINE_COMMENT/BLOCK_COMMENT_START/BLOCK_COMMENT_END use the '
        'resolved language comments', () {
      final MonacoEditorController dart = MonacoEditorController(
        text: '',
        languageId: 'dart',
      );
      addTearDown(dart.dispose);
      dart.insertSnippet(
        r'$LINE_COMMENT|$BLOCK_COMMENT_START|$BLOCK_COMMENT_END',
      );
      expect(dart.value, '//|/*|*/');

      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register(
              'hashlang',
              const LanguageConfiguration(
                comments: CommentRule(lineComment: '#'),
              ),
            )
            ..register(
              'blocklang',
              const LanguageConfiguration(
                comments: CommentRule(
                  lineComment: ';;',
                  blockComment: BlockCommentConfig(start: '{-', end: '-}'),
                ),
              ),
            );
      final MonacoEditorController hash = MonacoEditorController(
        text: '',
        languageId: 'hashlang',
        languageConfigurations: registry,
      );
      addTearDown(hash.dispose);
      // A language without a block comment leaves those two unresolved, so
      // their defaults are kept (upstream `|| undefined`).
      hash.insertSnippet(
        r'$LINE_COMMENT|${BLOCK_COMMENT_START:no-start}|'
        r'${BLOCK_COMMENT_END:no-end}',
      );
      expect(hash.value, '#|no-start|no-end');

      final MonacoEditorController block = MonacoEditorController(
        text: '',
        languageId: 'blocklang',
        languageConfigurations: registry,
      );
      addTearDown(block.dispose);
      block.insertSnippet(
        r'$LINE_COMMENT|$BLOCK_COMMENT_START|$BLOCK_COMMENT_END',
      );
      expect(block.value, ';;|{-|-}');
    });

    test('a language without comments and empty tokens leave variables '
        'unresolved', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register(
            'emptylang',
            const LanguageConfiguration(
              comments: CommentRule(
                lineComment: '',
                blockComment: BlockCommentConfig(start: '', end: ''),
              ),
            ),
          );
      final MonacoEditorController json = MonacoEditorController(
        text: '',
        languageId: 'json',
      );
      addTearDown(json.dispose);
      json.insertSnippet(
        r'${LINE_COMMENT:fallback}|${BLOCK_COMMENT_START:fallback}|'
        r'${BLOCK_COMMENT_END:fallback}',
      );
      expect(json.value, 'fallback|fallback|fallback');

      final MonacoEditorController empty = MonacoEditorController(
        text: '',
        languageId: 'emptylang',
        languageConfigurations: registry,
      );
      addTearDown(empty.dispose);
      // Upstream `config.lineCommentToken || undefined`: an empty token is
      // undefined, so the default stays.
      empty.insertSnippet(
        r'${LINE_COMMENT:fallback}|${BLOCK_COMMENT_START:fallback}|'
        r'${BLOCK_COMMENT_END:fallback}',
      );
      expect(empty.value, 'fallback|fallback|fallback');
    });

    test('comments follow a language configuration registered after the '
        'controller was built', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        languageId: 'late',
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);
      expect(_resolverFor(controller).resolve('LINE_COMMENT'), isNull);

      registry.register(
        'late',
        const LanguageConfiguration(comments: CommentRule(lineComment: '--')),
      );
      expect(_resolverFor(controller).resolve('LINE_COMMENT'), '--');
    });
  });

  group('model/path variables (ModelBasedVariableResolver)', () {
    test('a file URI yields filename/directory/path variables', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        documentUri: 'file:///foo/files/text.txt',
      );
      addTearDown(controller.dispose);
      expect(controller.documentUri, 'file:///foo/files/text.txt');
      expect(controller.documentPath, '/foo/files/text.txt');

      controller.insertSnippet(
        r'[$TM_FILENAME][$TM_FILENAME_BASE][$TM_DIRECTORY]'
        r'[$TM_DIRECTORY_BASE][$TM_FILEPATH][$RELATIVE_FILEPATH]',
      );
      // Upstream "editor variables, file/dir": TM_DIRECTORY '/foo/files',
      // TM_DIRECTORY_BASE 'files', TM_FILEPATH '/foo/files/text.txt'; with no
      // workspace the relative label is the full path.
      expect(
        controller.value,
        '[text.txt][text][/foo/files][files][/foo/files/text.txt]'
        '[/foo/files/text.txt]',
      );
    });

    test(
      'non-file URIs, bare names and extension edge cases match upstream',
      () {
        final MonacoEditorController http = MonacoEditorController(
          text: '',
          documentUri: 'http://www.pb.o/abc/def/ghi',
        );
        addTearDown(http.dispose);
        http.insertSnippet(
          r'[$TM_FILENAME][$TM_FILENAME_BASE][$TM_DIRECTORY]'
          r'[$TM_DIRECTORY_BASE][$TM_FILEPATH]',
        );
        expect(http.value, '[ghi][ghi][/abc/def][def][/abc/def/ghi]');

        final MonacoEditorController mem = MonacoEditorController(
          text: '',
          documentUri: 'mem:fff.ts',
        );
        addTearDown(mem.dispose);
        mem.insertSnippet(
          r'[$TM_FILENAME][$TM_FILENAME_BASE][$TM_DIRECTORY]'
          r'[$TM_DIRECTORY_BASE][$TM_FILEPATH][$RELATIVE_FILEPATH]',
        );
        expect(mem.value, '[fff.ts][fff][][][fff.ts][fff.ts]');

        // Upstream "More useful environment variables for snippets, #32737":
        // a leading dot or a trailing dot keeps/strips as basename does.
        final MonacoEditorController dotFile = MonacoEditorController(
          text: '',
          documentName: '.git',
        );
        addTearDown(dotFile.dispose);
        dotFile.insertSnippet(r'[$TM_FILENAME][$TM_FILENAME_BASE]');
        expect(dotFile.value, '[.git][.git]');

        final MonacoEditorController trailingDot = MonacoEditorController(
          text: '',
          documentName: 'foo.',
        );
        addTearDown(trailingDot.dispose);
        trailingDot.insertSnippet(r'[$TM_FILENAME][$TM_FILENAME_BASE]');
        expect(trailingDot.value, '[foo.][foo]');
      },
    );

    test(
      'documentName is the file-path fallback and documentUri wins over it',
      () {
        // The port's existing `documentName: 'lib/main.dart'` stand-in for
        // `model.uri.fsPath` now also feeds the directory/path variables.
        final MonacoEditorController named = MonacoEditorController(
          text: '',
          documentName: 'lib/main.dart',
        );
        addTearDown(named.dispose);
        named.insertSnippet(
          r'[$TM_FILENAME][$TM_FILENAME_BASE][$TM_DIRECTORY]'
          r'[$TM_DIRECTORY_BASE][$TM_FILEPATH][$RELATIVE_FILEPATH]',
        );
        expect(
          named.value,
          '[main.dart][main][lib][lib][lib/main.dart][lib/main.dart]',
        );

        final MonacoEditorController both = MonacoEditorController(
          text: '',
          documentName: 'old/name.dart',
          documentUri: 'file:///new/path/target.txt',
        );
        addTearDown(both.dispose);
        expect(both.documentPath, '/new/path/target.txt');
        both.insertSnippet(
          r'[$TM_FILENAME][$TM_FILENAME_BASE][$TM_DIRECTORY]'
          r'[$TM_DIRECTORY_BASE][$TM_FILEPATH]',
        );
        expect(
          both.value,
          '[target.txt][target][/new/path][path][/new/path/target.txt]',
        );
      },
    );

    test('percent-encoded paths decode and a drive-letter URI becomes c:/... '
        'like uriToFsPath', () {
      final MonacoEditorController encoded = MonacoEditorController(
        text: '',
        documentUri: 'file:///work/my%20dir/a.txt',
      );
      addTearDown(encoded.dispose);
      expect(encoded.documentPath, '/work/my dir/a.txt');
      encoded.insertSnippet(
        r'[$TM_FILENAME][$TM_DIRECTORY][$TM_DIRECTORY_BASE][$TM_FILEPATH]',
      );
      expect(
        encoded.value,
        '[a.txt][/work/my dir][my dir][/work/my dir/a.txt]',
      );

      final MonacoEditorController drive = MonacoEditorController(
        text: '',
        documentUri: 'file:///C:/Work/Proj/lib/main.dart',
      );
      addTearDown(drive.dispose);
      expect(drive.documentPath, 'c:/Work/Proj/lib/main.dart');
      drive.insertSnippet(r'[$TM_FILENAME][$TM_DIRECTORY][$TM_DIRECTORY_BASE]');
      expect(drive.value, '[main.dart][c:/Work/Proj/lib][lib]');
    });

    test('no document identity keeps Untitled but leaves path variables '
        'unresolved', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      expect(controller.documentUri, isNull);
      expect(controller.documentPath, isNull);
      controller.insertSnippet(
        r'[$TM_FILENAME][${TM_FILEPATH:no-file}][${TM_DIRECTORY:no-dir}]'
        r'[${RELATIVE_FILEPATH:no-rel}]',
      );
      expect(controller.value, '[Untitled][no-file][no-dir][no-rel]');
    });
  });

  group('workspace variables and RELATIVE_FILEPATH '
      '(WorkspaceBasedVariableResolver)', () {
    test('single-folder workspace supplies name, folder and relative path', () {
      // Upstream "Add workspace name and folder variables for snippets
      // #68261": single-folder workspace `/folderName` -> WORKSPACE_NAME
      // 'folderName', WORKSPACE_FOLDER '/folderName'. "Add RELATIVE_FILEPATH
      // snippet variable #114208": `/foo/files/text.txt` in workspace `/foo`
      // -> 'files/text.txt'.
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        documentUri: 'file:///foo/files/text.txt',
        workspaceFolder: '/foo',
      );
      addTearDown(controller.dispose);
      controller.insertSnippet(
        r'$WORKSPACE_NAME|$WORKSPACE_FOLDER|$RELATIVE_FILEPATH|'
        r'$TM_FILEPATH|$TM_DIRECTORY',
      );
      expect(
        controller.value,
        'foo|/foo|files/text.txt|/foo/files/text.txt|/foo/files',
      );
    });

    test(
      'workspaceFolder may be a file URI and trailing separators are trimmed',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
          documentUri: 'file:///folderName/lib/a.dart',
          workspaceFolder: 'file:///folderName/',
        );
        addTearDown(controller.dispose);
        controller.insertSnippet(
          r'$WORKSPACE_NAME|$WORKSPACE_FOLDER|$RELATIVE_FILEPATH',
        );
        expect(controller.value, 'folderName|/folderName|lib/a.dart');
      },
    );

    test('multi-root config passes workspaceName and the config directory', () {
      // Upstream "workspace with config": config `testWorkspace.code-workspace`
      // at the filesystem root -> WORKSPACE_NAME 'testWorkspace',
      // WORKSPACE_FOLDER '/'.
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        documentUri: 'file:///folderName/a.dart',
        workspaceFolder: '/',
        workspaceName: 'testWorkspace',
      );
      addTearDown(controller.dispose);
      controller.insertSnippet(
        r'$WORKSPACE_NAME|$WORKSPACE_FOLDER|$RELATIVE_FILEPATH',
      );
      expect(controller.value, 'testWorkspace|/|folderName/a.dart');
    });

    test('a file outside the workspace keeps its full path; the root itself '
        'has an empty relative label', () {
      final MonacoEditorController outside = MonacoEditorController(
        text: '',
        documentUri: 'file:///other/place/a.dart',
        workspaceFolder: '/work',
      );
      addTearDown(outside.dispose);
      outside.insertSnippet(
        r'$WORKSPACE_NAME|$WORKSPACE_FOLDER|$RELATIVE_FILEPATH',
      );
      expect(outside.value, 'work|/work|/other/place/a.dart');

      final MonacoEditorController root = MonacoEditorController(
        text: '',
        documentUri: 'file:///work',
        workspaceFolder: '/work',
      );
      addTearDown(root.dispose);
      root.insertSnippet(r'[$RELATIVE_FILEPATH][$TM_FILENAME]');
      expect(root.value, '[][work]');
    });

    test('an empty workspace leaves WORKSPACE_* unresolved', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        documentUri: 'file:///foo/files/text.txt',
      );
      addTearDown(controller.dispose);
      controller.insertSnippet(
        r'${WORKSPACE_NAME:no-name}|${WORKSPACE_FOLDER:no-folder}|'
        r'$RELATIVE_FILEPATH',
      );
      expect(controller.value, 'no-name|no-folder|/foo/files/text.txt');
    });

    test('Windows-separator documentName/workspaceFolder keep backslashes', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        documentName: r'C:\Work\Proj\lib\main.dart',
        workspaceFolder: r'C:\Work\Proj',
      );
      addTearDown(controller.dispose);
      controller.insertSnippet(
        r'$TM_FILENAME|$TM_DIRECTORY|$TM_DIRECTORY_BASE|$TM_FILEPATH|'
        r'$RELATIVE_FILEPATH|$WORKSPACE_NAME|$WORKSPACE_FOLDER',
      );
      expect(
        controller.value,
        r'main.dart|C:\Work\Proj\lib|lib|C:\Work\Proj\lib\main.dart|'
        r'lib\main.dart|Proj|C:\Work\Proj',
      );
    });

    test(
      'drive-letter URI fsPath matches a Windows workspace case-insensitively',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
          documentUri: 'file:///C:/Work/Proj/lib/main.dart',
          workspaceFolder: r'C:\Work\Proj',
        );
        addTearDown(controller.dispose);
        controller.insertSnippet(
          r'$TM_FILENAME|$TM_DIRECTORY|$RELATIVE_FILEPATH|$WORKSPACE_NAME|'
          r'$WORKSPACE_FOLDER',
        );
        expect(
          controller.value,
          r'main.dart|c:/Work/Proj/lib|lib\main.dart|Proj|C:\Work\Proj',
        );
      },
    );
  });

  group('CLIPBOARD (ClipboardBasedVariableResolver)', () {
    test(
      'uses the synchronous snapshot and treats null/empty as unresolved',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
        );
        addTearDown(controller.dispose);

        final SnippetVariableResolver resolver = _resolverFor(
          controller,
          readClipboardText: () => 'foo',
        );
        expect(resolver.resolve('CLIPBOARD'), 'foo');
        expect(resolver.resolve('foo'), isNull);
        // Upstream name matching is case-sensitive.
        expect(resolver.resolve('cLIPBOARD'), isNull);

        expect(
          SnippetParser.parse(
            r'${CLIPBOARD:fallback}',
            resolver: _resolverFor(controller, readClipboardText: () => null),
          ).text,
          'fallback',
        );
        expect(
          SnippetParser.parse(
            r'${CLIPBOARD:fallback}',
            resolver: _resolverFor(controller, readClipboardText: () => ''),
          ).text,
          'fallback',
        );
      },
    );

    test('insertSnippet reads the controller-level snapshot; a host resolver '
        'fills the gap when it is absent', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        readClipboardText: () => 'clip text',
      );
      addTearDown(controller.dispose);
      controller.insertSnippet(r'$CLIPBOARD');
      expect(controller.value, 'clip text');

      final MonacoEditorController bare = MonacoEditorController(text: '');
      addTearDown(bare.dispose);
      expect(
        SnippetParser.parse(
          r'${CLIPBOARD:fallback}',
          resolver: _resolverFor(bare),
        ).text,
        'fallback',
      );
      expect(
        SnippetParser.parse(
          r'$CLIPBOARD',
          resolver: _resolverFor(
            bare,
            hostResolver: const MapSnippetVariableResolver(<String, String>{
              'CLIPBOARD': 'host-clip',
            }),
          ),
        ).text,
        'host-clip',
      );
    });

    test('spread distributes non-blank clipboard lines per cursor when counts '
        'match', () {
      // Upstream "Add variable to insert value from clipboard to a snippet
      // #40153, 2": count 2 with two lines -> line[idx]; with count 2 and
      // three lines, or count 0, the full text is used.
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);

      SnippetVariableResolver spread(String? text, int index, int count) =>
          _resolverFor(
            controller,
            readClipboardText: () => text,
            index: index,
            count: count,
          );

      expect(spread('line1\nline2', 0, 2).resolve('CLIPBOARD'), 'line1');
      expect(spread('line1\nline2', 1, 2).resolve('CLIPBOARD'), 'line2');
      expect(spread('line1\r\nline2', 1, 2).resolve('CLIPBOARD'), 'line2');
      expect(
        spread('line1\nline2\nline3', 1, 2).resolve('CLIPBOARD'),
        'line1\nline2\nline3',
      );
      expect(spread('line1', 1, 2).resolve('CLIPBOARD'), 'line1');
      // Blank / whitespace-only lines are filtered before counting.
      expect(spread('line1\n   \nline2', 0, 2).resolve('CLIPBOARD'), 'line1');
      expect(spread('line1\n   \nline2', 1, 2).resolve('CLIPBOARD'), 'line2');
    });

    test('multiCursorPaste=full keeps the whole clipboard text even when the '
        'line count matches the cursor count', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        options: MonacoEditorOptions(
          multiCursorPaste: MonacoMultiCursorPaste.full,
        ),
      );
      addTearDown(controller.dispose);
      expect(
        _resolverFor(
          controller,
          readClipboardText: () => 'line1\nline2',
          index: 1,
          count: 2,
        ).resolve('CLIPBOARD'),
        'line1\nline2',
      );
    });

    test('insertSnippet merge uses the per-selection context for spread', () {
      // Upstream `merge` -> `createEditsAndSnippetsFromSelections` builds one
      // ClipboardBasedVariableResolver per selection with the caller-supplied
      // index and the selection count (`snippetSession.ts:567-575`). The
      // default `multiCursorPaste` is `spread`.
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        readClipboardText: () => 'one\ntwo',
      );
      addTearDown(controller.dispose);

      final SnippetSession first = controller.insertSnippet(
        r'${1:a}'
        '\n'
        r'${1:a}',
      );
      expect(controller.value, 'a\na');
      expect(first.modeState.inSnippetMode, isTrue);

      final SnippetSession merged = controller.insertSnippet(r'$CLIPBOARD');
      expect(merged, same(first));
      expect(controller.value, 'one\ntwo');
    });
  });

  group('precedence and wiring', () {
    test('every upstream KnownSnippetVariableNames entry resolves once the '
        'controller has document, workspace, comments and host inputs', () {
      // `snippetVariables.ts:20-60` KnownSnippetVariableNames: the wave126
      // controller resolver covered selection/model filenames only; the
      // extension must resolve the remaining names from auto-derived state
      // (document URI, language comments, time, workspace, random, clipboard).
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        languageId: 'dart',
        documentUri: 'file:///work/lib/main.dart',
        workspaceFolder: '/work',
        timezoneName: 'Europe/Berlin',
        clock: () => DateTime.utc(2024, 3, 5, 7, 9, 11, 42),
        random: math.Random(1),
        readClipboardText: () => 'clip',
      );
      addTearDown(controller.dispose);
      // Non-empty selection over `ab` so SELECTION / TM_SELECTED_TEXT and
      // TM_CURRENT_WORD (active end column 3 of `abc`) resolve.
      controller.setSelections(<Selection>[Selection(1, 1, 1, 3)]);

      final SnippetVariableResolver resolver = _resolverFor(controller);
      for (final String name in knownSnippetVariableNames) {
        expect(resolver.resolve(name), isNotNull, reason: name);
      }
      // None of the names is treated as unknown.
      expect(resolver.resolve('NOT_A_SNIPPET_VARIABLE'), isNull);
    });

    test('explicit variables win, built-ins beat a host resolver, and the host '
        'resolver fills only what the built-ins cannot derive', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        languageId: 'dart',
        // No timezoneName: CURRENT_TIMEZONE_NAME stays unresolved and the
        // host resolver supplies it.
        documentUri: 'file:///work/lib/main.dart',
        workspaceFolder: '/work',
        clock: () => DateTime.utc(2024, 3, 5, 7, 9, 11, 42),
        random: math.Random(5),
        readClipboardText: () => 'clip',
      );
      addTearDown(controller.dispose);
      const MapSnippetVariableResolver host = MapSnippetVariableResolver(
        <String, String>{
          'CURRENT_YEAR': 'host-year',
          'CURRENT_MONTH': 'host-month',
          'RANDOM': 'host-random',
          'CLIPBOARD': 'host-clip',
          'WORKSPACE_NAME': 'host-ws',
          'TM_FILENAME': 'host-file',
          'TM_FILENAME_BASE': 'host-base',
          'LINE_COMMENT': 'host-comment',
          'CURRENT_TIMEZONE_NAME': 'Host/Zone',
          'HOST_ONLY': 'host-only',
        },
      );

      controller.insertSnippet(
        r'$CURRENT_YEAR|$CURRENT_MONTH|$TM_FILENAME|$TM_FILENAME_BASE|'
        r'$LINE_COMMENT|$WORKSPACE_NAME|$CLIPBOARD|'
        r'$CURRENT_TIMEZONE_NAME|$HOST_ONLY|$RANDOM',
        variables: const <String, String>{
          'CURRENT_YEAR': 'map-year',
          'RANDOM': 'map-random',
          'CLIPBOARD': 'map-clip',
          'WORKSPACE_NAME': 'map-ws',
          'TM_FILENAME': 'map.txt',
          'HOST_ONLY': 'map-only',
        },
        resolver: host,
      );
      expect(
        controller.value,
        'map-year|03|map.txt|main|//|map-ws|map-clip|'
        'Host/Zone|map-only|map-random',
      );

      // Without the map the built-ins resolve first (month/year/filename/
      // comment/workspace/clipboard/random), the host resolver still fills
      // HOST_ONLY and CURRENT_TIMEZONE_NAME.
      final MonacoEditorController bare = MonacoEditorController(
        text: '',
        languageId: 'dart',
        documentUri: 'file:///work/lib/main.dart',
        workspaceFolder: '/work',
        clock: () => DateTime.utc(2024, 3, 5, 7, 9, 11, 42),
        random: math.Random(5),
        readClipboardText: () => 'clip',
      );
      addTearDown(bare.dispose);
      bare.insertSnippet(
        r'$CURRENT_YEAR|$CURRENT_MONTH|$TM_FILENAME|$TM_FILENAME_BASE|'
        r'$LINE_COMMENT|$WORKSPACE_NAME|$CLIPBOARD|'
        r'$CURRENT_TIMEZONE_NAME|$HOST_ONLY|$RANDOM',
        resolver: host,
      );
      final List<String> parts = bare.value.split('|');
      expect(parts.sublist(0, 9), <String>[
        '2024',
        '03',
        'main.dart',
        'main',
        '//',
        'work',
        'clip',
        'Host/Zone',
        'host-only',
      ]);
      expect(parts[9], matches(_randomDigits));
    });

    test('SnippetSession.applyEdits with the default factory resolves the new '
        'built-ins per edit', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb',
        languageId: 'dart',
        documentUri: 'file:///work/lib/main.dart',
        workspaceFolder: '/work',
        clock: () => DateTime.utc(2024, 3, 5, 7, 9, 11, 42),
        random: math.Random(3),
        readClipboardText: () => 'clip',
        timezoneName: 'Europe/Berlin',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);

      final SnippetSession? session = SnippetSession.applyEdits(
        controller,
        <SnippetEdit>[
          SnippetEdit(
            range: Range(2, 2, 2, 2),
            template:
                r'$TM_FILENAME|$CURRENT_YEAR|$WORKSPACE_NAME|'
                r'$CLIPBOARD|$CURRENT_TIMEZONE_NAME',
          ),
          SnippetEdit(
            range: Range(1, 2, 1, 2),
            template:
                r'$CURSOR_INDEX|$TM_DIRECTORY|$RELATIVE_FILEPATH|'
                r'$LINE_COMMENT|$RANDOM',
          ),
        ],
        resolverFactory: snippetVariableResolverFactory(),
      );

      expect(session, isNotNull);
      // Caller-supplied edit order: line 2 was supplied first (index 0),
      // line 1 second (index 1); `$RANDOM` is the only non-deterministic
      // value and is asserted by format.
      expect(
        controller.value,
        matches(
          RegExp(
            r'^a1\|/work/lib\|lib/main\.dart\|//\|\d{6}\n'
            r'bmain\.dart\|2024\|work\|clip\|Europe/Berlin$',
          ),
        ),
      );
    });
  });
}
