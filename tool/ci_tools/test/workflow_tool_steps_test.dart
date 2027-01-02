@TestOn('!windows')
library;

import 'dart:io';

import 'package:test/test.dart';

import 'workflow_step.dart';

/// Runs the "Check define files" and "Check translations" steps of
/// flutter-checks.yml the way GitHub Actions does: the script, with bash,
/// the inputs in the environment.
///
/// `dart` is a stand-in on the PATH that writes down the folder it was
/// called in and its arguments. So the test sees what the step hands to
/// `check_defines` and `check_arb`, and from where; the tools have their own
/// tests in check_defines_cli_test.dart and check_arb_cli_test.dart.
///
/// The temporary folder stands for the calling repository, with `ci_tools`
/// and an app folder in it.
///
/// The scripts are taken out of the workflow file, so the test runs what a
/// caller gets. It is skipped where the workflow is not two folders up, as
/// in a repository that keeps `ci_tools` somewhere else.
void main() {
  const workflow = '../../.github/workflows/flutter-checks.yml';
  const defines = '      - name: Check define files';
  const translations = '      - name: Check translations';
  final file = File(workflow);
  final found = file.existsSync();
  final lines = found ? file.readAsLinesSync() : const <String>[];

  late Directory temp;
  late String root;
  late File calls;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('tool_steps_');
    // The stand-in writes folders down without links in them.
    root = temp.resolveSymbolicLinksSync();
    calls = File('$root/calls');
    for (final folder in const [
      'bin',
      'tool/ci_tools',
      'my tools/ci_tools',
      'app/config',
      'app/lib/l10n',
      'my app',
    ]) {
      Directory('$root/$folder').createSync(recursive: true);
    }
    File('$root/app/config/dev.json').createSync();
    File('$root/app/config/prod.json').createSync();
    File('$root/app/lib/l10n/app_en.arb').createSync();
    final dart = File('$root/bin/dart')
      ..writeAsStringSync(r'''
#!/bin/bash
# One line per call: the folder, then the arguments in brackets.
printf '%s ' "$(pwd -P)" >> "$STAND_IN_CALLS"
printf '[%s]' "$@" >> "$STAND_IN_CALLS"
echo >> "$STAND_IN_CALLS"
if [ "$1" = pub ]; then
  exit "$STAND_IN_PUB_STATUS"
fi
echo "the tool's answer"
exit "$STAND_IN_STATUS"
''');
    Process.runSync('chmod', ['+x', dart.path]);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  ProcessResult run(
    String step,
    Map<String, String> environment, {
    String tools = 'tool/ci_tools',
    String directory = 'app',
    int pubStatus = 0,
    int status = 0,
  }) => Process.runSync(
    'bash',
    ['--noprofile', '--norc', '-eo', 'pipefail', '-c', stepScript(lines, step)],
    workingDirectory: root,
    environment: {
      'PATH': '$root/bin:/usr/bin:/bin',
      'CI_TOOLS': tools,
      'WORKING_DIRECTORY': directory,
      'STAND_IN_CALLS': calls.path,
      'STAND_IN_PUB_STATUS': '$pubStatus',
      'STAND_IN_STATUS': '$status',
      ...environment,
    },
    includeParentEnvironment: false,
  );

  /// How `dart` was called, one line per call.
  List<String> called() =>
      calls.existsSync() ? calls.readAsLinesSync() : const [];

  String pubGet([String tools = 'tool/ci_tools']) =>
      '$root [pub][get][--directory][$tools]';

  group('Check define files', () {
    ProcessResult check({
      String files = 'config/dev.json config/prod.json',
      String optional = '',
      String source = '',
      String tools = 'tool/ci_tools',
      String directory = 'app',
      int pubStatus = 0,
      int status = 0,
    }) => run(
      defines,
      {
        'DEFINE_FILES': files,
        'DEFINE_OPTIONAL': optional,
        'DEFINE_SOURCE': source,
      },
      tools: tools,
      directory: directory,
      pubStatus: pubStatus,
      status: status,
    );

    String tool(String arguments, {String directory = 'app'}) =>
        '$root/$directory '
        '[run][$root/tool/ci_tools/bin/check_defines.dart]$arguments';

    test('the step runs when define-files is set', () {
      expect(
        stepLines(lines, defines),
        contains("        if: inputs.define-files != ''"),
      );
    });

    test('the inputs reach the script through the environment', () {
      expect(stepInputs(lines, defines), [
        'define-files',
        'define-optional',
        'define-source',
        'ci-tools-directory',
        'working-directory',
      ]);
      expect(stepScript(lines, defines), isNot(contains(r'${{')));
    });

    test('the packages of the tool are fetched from the root, the tool '
        'runs in the working directory', () {
      final result = check();

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(called(), [pubGet(), tool('[config/dev.json][config/prod.json]')]);
    });

    test('what the tool prints is in the log', () {
      expect(check().stdout, "the tool's answer\n");
    });

    test('optional keys, then sources, then the files', () {
      check(optional: 'SENTRY_DSN DEBUG_MENU', source: 'lib bin/main.dart');

      expect(
        called().last,
        tool(
          '[--optional][SENTRY_DSN][--optional][DEBUG_MENU]'
          '[--source][lib][--source][bin/main.dart]'
          '[config/dev.json][config/prod.json]',
        ),
      );
    });

    test('names are separated by any run of spaces, tabs and line ends', () {
      check(
        files: '  config/dev.json\n\tconfig/prod.json \n',
        optional: 'A  B\nC',
      );

      expect(
        called().last,
        tool(
          '[--optional][A][--optional][B][--optional][C]'
          '[config/dev.json][config/prod.json]',
        ),
      );
    });

    test('a star in a path reaches the tool as it was written', () {
      // The loops run in the root, where both files and `app` are there: a
      // shell that filled the signs in would hand over other names.
      check(directory: '.', files: 'app/config/*.json', source: 'ap?');

      expect(
        called().last,
        '$root [run][$root/tool/ci_tools/bin/check_defines.dart]'
        '[--source][ap?][app/config/*.json]',
      );
    });

    test('a star in an optional key is not filled in from the root', () {
      check(optional: '*');

      expect(
        called().last,
        tool('[--optional][*][config/dev.json][config/prod.json]'),
      );
    });

    test('a working directory with a space in its name', () {
      final result = check(directory: 'my app', files: 'a.json b.json');

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(called().last, tool('[a.json][b.json]', directory: 'my app'));
    });

    test('the root as working directory', () {
      check(directory: '.', files: 'app/config/dev.json');

      expect(
        called().last,
        '$root [run][$root/tool/ci_tools/bin/check_defines.dart]'
        '[app/config/dev.json]',
      );
    });

    test('ci_tools in a folder with a space in its name', () {
      final result = check(tools: 'my tools/ci_tools');

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(called(), [
        pubGet('my tools/ci_tools'),
        '$root/app [run][$root/my tools/ci_tools/bin/check_defines.dart]'
            '[config/dev.json][config/prod.json]',
      ]);
    });

    test('ci_tools named from the root is found from the working '
        'directory', () {
      // `../tool/ci_tools` would be the way from `app`; the input counts
      // from the root, and the step makes a full path of it before it
      // changes the folder.
      check(tools: './tool/ci_tools/');

      expect(called().last, tool('[config/dev.json][config/prod.json]'));
    });

    group('fails without starting the tool', () {
      test('when the packages cannot be fetched', () {
        final result = check(pubStatus: 69);

        expect(result.exitCode, 69);
        expect(called(), [pubGet()]);
      });

      test('when ci-tools-directory is no folder', () {
        final result = check(tools: 'tools/ci_tools');

        expect(result.exitCode, isNot(0));
        expect(result.stderr, contains('tools/ci_tools'));
        expect(called(), [pubGet('tools/ci_tools')]);
      });

      test('when working-directory is no folder', () {
        final result = check(directory: 'apps');

        expect(result.exitCode, isNot(0));
        expect(result.stderr, contains('apps'));
        expect(called(), [pubGet()]);
      });
    });

    for (final status in const [1, 2]) {
      test('the step ends with the $status of the tool', () {
        final result = check(status: status);

        expect(result.exitCode, status);
        expect(called(), hasLength(2));
      });
    }
  }, skip: found ? null : 'no $workflow next to this package');

  group('Check translations', () {
    ProcessResult check({
      String directory = '',
      String l10nYaml = '',
      String template = '',
      String allowUntranslated = 'false',
      String useEscaping = 'false',
      String workingDirectory = 'app',
      int pubStatus = 0,
      int status = 0,
    }) => run(
      translations,
      {
        'ARB_DIRECTORY': directory,
        'ARB_L10N_YAML': l10nYaml,
        'ARB_TEMPLATE': template,
        'ARB_ALLOW_UNTRANSLATED': allowUntranslated,
        'ARB_USE_ESCAPING': useEscaping,
      },
      directory: workingDirectory,
      pubStatus: pubStatus,
      status: status,
    );

    String tool(String arguments, {String directory = 'app'}) =>
        '$root/$directory '
        '[run][$root/tool/ci_tools/bin/check_arb.dart]$arguments';

    test('the step runs when one of its two switches is set', () {
      expect(
        stepLines(lines, translations),
        contains(
          "        if: inputs.arb-directory != '' || "
          "inputs.arb-l10n-yaml != ''",
        ),
      );
    });

    test('the inputs reach the script through the environment', () {
      expect(stepInputs(lines, translations), [
        'arb-directory',
        'arb-l10n-yaml',
        'arb-template',
        'arb-allow-untranslated',
        'arb-use-escaping',
        'ci-tools-directory',
        'working-directory',
      ]);
      expect(stepScript(lines, translations), isNot(contains(r'${{')));
    });

    test('the directory alone is the one argument', () {
      final result = check(directory: 'lib/l10n');

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(called(), [pubGet(), tool('[lib/l10n]')]);
    });

    test('l10n.yaml alone: no directory is handed over', () {
      check(l10nYaml: 'l10n.yaml');

      expect(called().last, tool('[--l10n-yaml][l10n.yaml]'));
    });

    test('everything set: the options, then the directory', () {
      check(
        directory: 'lib/l10n',
        l10nYaml: 'l10n.yaml',
        template: 'app_de.arb',
        allowUntranslated: 'true',
        useEscaping: 'true',
      );

      expect(
        called().last,
        tool(
          '[--l10n-yaml][l10n.yaml][--template][app_de.arb]'
          '[--allow-untranslated][--use-escaping][lib/l10n]',
        ),
      );
    });

    test('a switch that is false adds nothing', () {
      check(directory: 'lib/l10n', allowUntranslated: 'false');

      expect(called().last, tool('[lib/l10n]'));
    });

    test('each switch on its own', () {
      check(directory: 'lib/l10n', allowUntranslated: 'true');
      check(directory: 'lib/l10n', useEscaping: 'true');

      expect(called()[1], tool('[--allow-untranslated][lib/l10n]'));
      expect(called()[3], tool('[--use-escaping][lib/l10n]'));
    });

    test('a path with a space in it stays one argument', () {
      // One path per input here, not a list: nothing is split.
      check(
        directory: 'lib/my l10n',
        l10nYaml: 'my l10n.yaml',
        template: 'app en.arb',
      );

      expect(
        called().last,
        tool(
          '[--l10n-yaml][my l10n.yaml][--template][app en.arb][lib/my l10n]',
        ),
      );
    });

    test('a star in the directory reaches the tool as it was written', () {
      check(directory: 'lib/*');

      expect(called().last, tool('[lib/*]'));
    });

    test('a working directory with a space in its name', () {
      final result = check(directory: 'l10n', workingDirectory: 'my app');

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(called().last, tool('[l10n]', directory: 'my app'));
    });

    group('fails without starting the tool', () {
      test('when the packages cannot be fetched', () {
        final result = check(directory: 'lib/l10n', pubStatus: 69);

        expect(result.exitCode, 69);
        expect(called(), [pubGet()]);
      });

      test('when working-directory is no folder', () {
        final result = check(directory: 'lib/l10n', workingDirectory: 'apps');

        expect(result.exitCode, isNot(0));
        expect(result.stderr, contains('apps'));
        expect(called(), [pubGet()]);
      });
    });

    for (final status in const [1, 2]) {
      test('the step ends with the $status of the tool', () {
        final result = check(directory: 'lib/l10n', status: status);

        expect(result.exitCode, status);
        expect(called(), hasLength(2));
      });
    }
  }, skip: found ? null : 'no $workflow next to this package');
}
