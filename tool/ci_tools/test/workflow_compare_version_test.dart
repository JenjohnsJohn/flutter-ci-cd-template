@TestOn('!windows')
library;

import 'dart:io';

import 'package:test/test.dart';

import 'workflow_step.dart';

/// Runs the "Compare the pinned version with the newest stable" step of
/// flutter-version.yml the way GitHub Actions does: its script, with bash,
/// the three inputs in the environment.
///
/// `dart` is a stand-in on the PATH that writes down how it was called and
/// answers what the test tells it to. So the test sees what the step hands
/// to `check_flutter` and what it makes of the answer; the tool itself has
/// its own tests in check_flutter_cli_test.dart.
///
/// The temporary folder stands for the calling repository. It has an empty
/// `tool/ci_tools/bin/check_flutter.dart`, because the step looks for that
/// file before it starts anything.
///
/// The script is taken out of the workflow file, so the test runs what a
/// caller gets. It is skipped where the workflow is not two folders up, as
/// in a repository that keeps `ci_tools` somewhere else.
void main() {
  const workflow = '../../.github/workflows/flutter-version.yml';
  const name =
      '      - name: Compare the pinned version with the newest stable';
  final file = File(workflow);
  final found = file.existsSync();
  final script = found ? stepScript(file.readAsLinesSync(), name) : '';

  late Directory temp;
  late File output;
  late File calls;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('compare_version_step_');
    output = File('${temp.path}/github_output')..createSync();
    calls = File('${temp.path}/calls');
    Directory('${temp.path}/bin').createSync();
    File(
      '${temp.path}/tool/ci_tools/bin/check_flutter.dart',
    ).createSync(recursive: true);
    final dart = File('${temp.path}/bin/dart')
      ..writeAsStringSync(r'''
#!/bin/bash
# One line per call: the arguments in brackets.
printf '[%s]' "$@" >> "$STAND_IN_CALLS"
echo >> "$STAND_IN_CALLS"
if [ "$1" = pub ]; then
  exit "$STAND_IN_PUB_STATUS"
fi
printf '%s\n' "$STAND_IN_TITLE"
exit "$STAND_IN_STATUS"
''');
    Process.runSync('chmod', ['+x', dart.path]);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  ProcessResult run({
    String pinned = '',
    String versionFile = '.flutter-version',
    String ciTools = 'tool/ci_tools',
    String title = 'Flutter 3.50.3 is the newest stable.',
    int status = 0,
    int pubStatus = 0,
  }) {
    return Process.runSync(
      'bash',
      ['--noprofile', '--norc', '-eo', 'pipefail', '-c', script],
      workingDirectory: temp.path,
      environment: {
        'PATH': '${temp.path}/bin:/usr/bin:/bin',
        'PINNED': pinned,
        'VERSION_FILE': versionFile,
        'CI_TOOLS': ciTools,
        'RUNNER_TEMP': '/runner',
        'GITHUB_OUTPUT': output.path,
        'STAND_IN_CALLS': calls.path,
        'STAND_IN_TITLE': title,
        'STAND_IN_STATUS': '$status',
        'STAND_IN_PUB_STATUS': '$pubStatus',
      },
      includeParentEnvironment: false,
    );
  }

  /// How `dart` was called, one line per call.
  List<String> called() =>
      calls.existsSync() ? calls.readAsLinesSync() : const [];

  String outputs() => output.readAsStringSync();

  const getPackages = '[pub][get][--directory][tool/ci_tools]';

  String tool(String how) =>
      '[run][tool/ci_tools/bin/check_flutter.dart]$how'
      '[--report][/runner/flutter-report.md][/runner/flutter-releases.json]';

  const onlySpaces =
      '::error::flutter-version is set to nothing but spaces. Give it a '
      'version, or take flutter-version out and the version file is read.\n';

  const notOneWord =
      '::error::flutter-version must be one version such as 3.50.3, '
      'without a space or a line end inside it.\n';

  const noFolder =
      '::error::ci-tools-directory is empty or nothing but spaces. Give it '
      'the folder that holds the tool, or take the input out and '
      'tool/ci_tools is read.\n';

  const lineEnd =
      '::error::ci-tools-directory has a line end in it. Give it one path, '
      'such as tool/ci_tools.\n';

  String noTool(String folder) =>
      '::error::ci-tools-directory names $folder, and the repository has no '
      'bin/check_flutter.dart there. Copy tool/ci_tools of the template into '
      'the repository, or give the input the folder it is in. The path is '
      'counted from the root of the repository.\n';

  group('Compare the pinned version with the newest stable', () {
    test('the step is in the workflow, after the download', () {
      final lines = file.readAsLinesSync();
      final download = lines.indexOf(
        "      - name: Download Flutter's list of releases",
      );
      final step = lines.indexOf(name);

      expect(download, greaterThan(0));
      expect(step, greaterThan(download));
      expect(script, contains('GITHUB_OUTPUT'));
    });

    test('the step reads three inputs and nothing else', () {
      expect(stepInputs(file.readAsLinesSync(), name), [
        'flutter-version',
        'flutter-version-file',
        'ci-tools-directory',
      ]);
    });

    group('without the input', () {
      test('the tool is given the version file', () {
        final result = run();

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(called(), [
          getPackages,
          tool('[--version-file][.flutter-version]'),
        ]);
      });

      test('the tool is given the file the caller named', () {
        final result = run(versionFile: 'tooling/flutter.txt');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(called().last, tool('[--version-file][tooling/flutter.txt]'));
      });
    });

    group('the input', () {
      test('wins over the file', () {
        final result = run(pinned: '3.48.0');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(called(), [getPackages, tool('[--pinned][3.48.0]')]);
      });

      for (final entry in const {
        'spaces around it': '  3.48.0 ',
        'a line end behind it': '3.48.0\n',
        'a Windows line end behind it': '3.48.0\r\n',
        'a tab in front': '\t3.48.0',
        'empty lines around it': '\n3.48.0\n\n',
      }.entries) {
        test('with ${entry.key} is handed on without them', () {
          final result = run(pinned: entry.value);

          expect(result.exitCode, 0, reason: '${result.stderr}');
          expect(called().last, tool('[--pinned][3.48.0]'));
        });
      }

      for (final entry in const {
        'one space': ' ',
        'spaces and a tab': '  \t ',
        'a line end': '\n',
        'a Windows line end': '\r\n',
      }.entries) {
        test('of only ${entry.key} fails before anything is started', () {
          final result = run(pinned: entry.value);

          expect(result.exitCode, 1);
          expect(result.stdout, onlySpaces);
          expect(result.stderr, isEmpty);
          expect(called(), isEmpty);
          expect(outputs(), isEmpty);
        });
      }

      for (final entry in const {
        'a space inside': '3.48.0 3.50.3',
        'a tab inside': '3.48.0\tbeta',
        'a second line': '3.48.0\n3.50.3',
        'a second line after a Windows line end': '3.48.0\r\n3.50.3',
        'a line that names an output': '3.48.0\nup-to-date=true',
      }.entries) {
        test('with ${entry.key} fails without printing its text', () {
          final result = run(pinned: entry.value);

          expect(result.exitCode, 1);
          expect(result.stdout, notOneWord);
          expect(result.stderr, isEmpty);
          expect(called(), isEmpty);
          expect(outputs(), isEmpty);
        });
      }

      test('with a command in it is never run', () {
        final marker = File('${temp.path}/marker');
        final result = run(pinned: '\$(touch marker) `touch marker`');

        expect(result.exitCode, 1);
        expect(marker.existsSync(), isFalse);
        expect(result.stdout, isNot(contains('touch')));
      });

      test('with a command in one word reaches the tool as text', () {
        final marker = File('${temp.path}/marker');
        final result = run(pinned: '\$(touch\${IFS}marker)');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(marker.existsSync(), isFalse);
        expect(called().last, tool('[--pinned][\$(touch\${IFS}marker)]'));
      });
    });

    group('the folder of the tool', () {
      void expectNothingStarted(ProcessResult result, String message) {
        expect(result.exitCode, 1);
        expect(result.stdout, message);
        expect(result.stderr, isEmpty);
        expect(called(), isEmpty);
        expect(outputs(), isEmpty);
      }

      test('that the caller named is where the tool is run from', () {
        File(
          '${temp.path}/tooling/ci/bin/check_flutter.dart',
        ).createSync(recursive: true);
        final result = run(ciTools: 'tooling/ci');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(called(), [
          '[pub][get][--directory][tooling/ci]',
          '[run][tooling/ci/bin/check_flutter.dart]'
              '[--version-file][.flutter-version]'
              '[--report][/runner/flutter-report.md]'
              '[/runner/flutter-releases.json]',
        ]);
      });

      test('may have a slash behind it', () {
        final result = run(ciTools: 'tool/ci_tools/');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(called().first, '[pub][get][--directory][tool/ci_tools/]');
      });

      test('may have a space in its name', () {
        File(
          '${temp.path}/ci tools/bin/check_flutter.dart',
        ).createSync(recursive: true);
        final result = run(ciTools: 'ci tools');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(called().first, '[pub][get][--directory][ci tools]');
      });

      test('that is not in the repository fails and names the input', () {
        expectNothingStarted(run(ciTools: 'tools/ci'), noTool('tools/ci'));
      });

      test('that is there without the tool fails the same way', () {
        Directory('${temp.path}/scripts/bin').createSync(recursive: true);
        File('${temp.path}/scripts/pubspec.yaml').createSync();
        File('${temp.path}/scripts/bin/check_coverage.dart').createSync();

        expectNothingStarted(run(ciTools: 'scripts'), noTool('scripts'));
      });

      test('that is the root of a repository without the tool fails', () {
        expectNothingStarted(run(ciTools: '.'), noTool('.'));
      });

      test('where check_flutter.dart is a folder fails', () {
        Directory(
          '${temp.path}/odd/bin/check_flutter.dart',
        ).createSync(recursive: true);

        expectNothingStarted(run(ciTools: 'odd'), noTool('odd'));
      });

      for (final entry in const {
        'nothing': '',
        'one space': ' ',
        'spaces and a tab': '  \t ',
        'a line end': '\n',
        'a Windows line end': '\r\n',
      }.entries) {
        test('of ${entry.key} fails and does not look in the root', () {
          // An empty folder would make the path /bin/check_flutter.dart.
          expectNothingStarted(run(ciTools: entry.value), noFolder);
        });
      }

      for (final entry in const {
        'a second line': 'tools/ci\n::error::made up',
        'a line that names an output': 'tools/ci\nup-to-date=true',
        'a Windows line end inside': 'tools\r\nci',
        'a line end behind it': 'tools/ci\n',
      }.entries) {
        test('with ${entry.key} fails without printing its text', () {
          expectNothingStarted(run(ciTools: entry.value), lineEnd);
        });
      }

      test('with a command in it is never run', () {
        final marker = File('${temp.path}/marker');
        final result = run(ciTools: '\$(touch marker)`touch marker`');

        expect(result.exitCode, 1);
        expect(marker.existsSync(), isFalse);
        expect(result.stdout, noTool('\$(touch marker)`touch marker`'));
        expect(called(), isEmpty);
      });

      test('is looked at after the flutter-version input', () {
        final result = run(pinned: ' ', ciTools: 'tools/ci');

        expect(result.exitCode, 1);
        expect(result.stdout, onlySpaces);
        expect(called(), isEmpty);
      });
    });

    group('the answer of the tool', () {
      test('0 is up to date', () {
        final result = run();

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(result.stdout, 'Flutter 3.50.3 is the newest stable.\n');
        expect(
          outputs(),
          'up-to-date=true\ntitle=Flutter 3.50.3 is the newest stable.\n',
        );
      });

      test('1 is an answer, not a failure', () {
        const title = 'Flutter 3.50.3 is out (pinned: 3.48.0)';
        final result = run(pinned: '3.48.0', title: title, status: 1);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(result.stdout, '$title\n');
        expect(outputs(), 'up-to-date=false\ntitle=$title\n');
      });

      for (final status in const [2, 64, 255]) {
        test('$status fails the step with that code and no outputs', () {
          final result = run(title: '', status: status);

          expect(result.exitCode, status);
          expect(outputs(), isEmpty);
        });
      }
    });

    test('packages that cannot be fetched stop the step before the tool', () {
      final result = run(pubStatus: 69);

      expect(result.exitCode, 69);
      expect(called(), [getPackages]);
      expect(outputs(), isEmpty);
    });
  }, skip: found ? null : 'no $workflow next to this package');
}
