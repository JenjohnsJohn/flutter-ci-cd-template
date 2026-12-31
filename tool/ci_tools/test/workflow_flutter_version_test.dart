@TestOn('!windows')
library;

import 'dart:io';

import 'package:test/test.dart';

import 'workflow_step.dart';

/// Runs the "Find the Flutter version" step of flutter-checks.yml the way
/// GitHub Actions does: its script, with bash, in a folder that stands for
/// the checked-out repository, the two inputs in the environment.
///
/// The script is taken out of the workflow file, so the test runs what a
/// caller gets. It is skipped where the workflow is not two folders up, as
/// in a repository that keeps `ci_tools` somewhere else.
void main() {
  const workflow = '../../.github/workflows/flutter-checks.yml';
  const name = '      - name: Find the Flutter version';
  final file = File(workflow);
  final found = file.existsSync();
  final script = found ? stepScript(file.readAsLinesSync(), name) : '';

  late Directory repository;
  late File output;

  setUp(() {
    repository = Directory.systemTemp.createTempSync('flutter_version_step_');
    output = File('${repository.path}/.github_output')..createSync();
  });
  tearDown(() => repository.deleteSync(recursive: true));

  void write(String path, String text) {
    File('${repository.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  ProcessResult run({String version = '', String versionFile = pinFile}) {
    return Process.runSync(
      'bash',
      ['--noprofile', '--norc', '-eo', 'pipefail', '-c', script],
      workingDirectory: repository.path,
      environment: {
        'VERSION': version,
        'VERSION_FILE': versionFile,
        'GITHUB_OUTPUT': output.path,
      },
    );
  }

  /// What the step hands to the action that installs Flutter.
  String handedOn() => output.readAsStringSync();

  String missing(String path) =>
      '::error::flutter-version-file names $path, and the repository has no '
      'such file. The path is counted from the root of the repository, not '
      'from working-directory.\n';

  const onlySpaces =
      '::error::flutter-version is set to nothing but spaces. Give it a '
      'version, or take flutter-version out and the version file is read.\n';

  const notOneWord =
      '::error::flutter-version must be one version such as 3.50.3 or 3.x, '
      'without a space or a line end inside it.\n';

  group('Find the Flutter version', () {
    test('the step is in the workflow, between checkout and install', () {
      final lines = file.readAsLinesSync();
      final checkout = lines.indexOf('      - uses: actions/checkout@v4');
      final step = lines.indexOf(name);
      final install = lines.indexOf('      - uses: subosito/flutter-action@v2');

      expect(checkout, greaterThan(0));
      expect(step, greaterThan(checkout));
      expect(install, greaterThan(step));
      expect(script, contains('GITHUB_OUTPUT'));
    });

    test('the step reads the two inputs and nothing else', () {
      expect(stepInputs(file.readAsLinesSync(), name), [
        'flutter-version',
        'flutter-version-file',
      ]);
    });

    group('the input', () {
      test('wins over the file', () {
        write(pinFile, '3.50.3\n');
        final result = run(version: '3.48.0');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'version=3.48.0\n');
        expect(
          result.stdout,
          'Flutter 3.48.0, from the flutter-version input.\n',
        );
      });

      test('is passed on as it is, so 3.x stays possible', () {
        final result = run(version: '3.x');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'version=3.x\n');
      });

      for (final entry in const {
        'spaces around it': '  3.48.0 ',
        'a line end behind it': '3.48.0\n',
        'a Windows line end behind it': '3.48.0\r\n',
        'a tab in front': '\t3.48.0',
        'empty lines around it': '\n3.48.0\n\n',
      }.entries) {
        test('with ${entry.key} is handed on without them', () {
          final result = run(version: entry.value);

          expect(result.exitCode, 0, reason: '${result.stderr}');
          expect(handedOn(), 'version=3.48.0\n');
          expect(
            result.stdout,
            'Flutter 3.48.0, from the flutter-version input.\n',
          );
        });
      }

      for (final entry in const {
        'one space': ' ',
        'spaces and a tab': '  \t ',
        'a line end': '\n',
        'a Windows line end': '\r\n',
      }.entries) {
        test('of only ${entry.key} fails and hands nothing on', () {
          final result = run(version: entry.value);

          expect(result.exitCode, 1);
          expect(result.stdout, onlySpaces);
          expect(result.stderr, isEmpty);
          expect(handedOn(), isEmpty);
        });
      }

      test('of only spaces is not replaced by the file', () {
        write(pinFile, '3.50.3\n');
        final result = run(version: ' ');

        expect(result.exitCode, 1);
        expect(result.stdout, onlySpaces);
        expect(handedOn(), isEmpty);
      });

      for (final entry in const {
        'a space inside': '3.48.0 3.50.3',
        'a tab inside': '3.48.0\tbeta',
        'a second line': '3.48.0\n3.50.3',
        'a second line after a Windows line end': '3.48.0\r\n3.50.3',
        'a line that names another output': '3.48.0\nchannel=beta',
      }.entries) {
        test('with ${entry.key} fails without printing its text', () {
          final result = run(version: entry.value);

          expect(result.exitCode, 1);
          expect(result.stdout, notOneWord);
          expect(result.stderr, isEmpty);
          expect(handedOn(), isEmpty);
        });
      }

      test('with a command in it is never run', () {
        final marker = File('${repository.path}/marker');
        final result = run(version: '\$(touch marker) `touch marker`');

        expect(result.exitCode, 1);
        expect(marker.existsSync(), isFalse);
        expect(result.stdout, isNot(contains('touch')));
      });

      test('with a command in one word is handed on as text', () {
        final marker = File('${repository.path}/marker');
        final result = run(version: '\$(touch\${IFS}marker)');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(marker.existsSync(), isFalse);
        expect(handedOn(), 'version=\$(touch\${IFS}marker)\n');
      });

      test('wins over a named file that is not there', () {
        final result = run(version: '3.48.0', versionFile: 'no/such/file');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'version=3.48.0\n');
      });

      test('wins over a file that holds no version', () {
        write(pinFile, 'latest\n');
        final result = run(version: '3.48.0');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'version=3.48.0\n');
      });
    });

    group('the file', () {
      test('gives its one line', () {
        write(pinFile, '3.50.3\n');
        final result = run();

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'version=3.50.3\n');
        expect(result.stdout, 'Flutter 3.50.3, from .flutter-version.\n');
      });

      for (final entry in const {
        'no line end': '3.50.3',
        'a Windows line end': '3.50.3\r\n',
        'spaces around it': '  3.50.3 \n',
        'empty lines around it': '\n3.50.3\n\n',
        'a tab in front': '\t3.50.3\n',
      }.entries) {
        test('with ${entry.key} gives the same', () {
          write(pinFile, entry.value);
          final result = run();

          expect(result.exitCode, 0, reason: '${result.stderr}');
          expect(handedOn(), 'version=3.50.3\n');
        });
      }

      test('may hold a pre-release', () {
        write(pinFile, '3.52.0-0.2.pre\n');
        final result = run();

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'version=3.52.0-0.2.pre\n');
      });

      test('with another name is read from the root of the repository', () {
        write('tooling/flutter.txt', '3.48.0\n');
        write(pinFile, '3.50.3\n');
        final result = run(versionFile: 'tooling/flutter.txt');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'version=3.48.0\n');
        expect(result.stdout, 'Flutter 3.48.0, from tooling/flutter.txt.\n');
      });

      test('that is empty fails and hands nothing on', () {
        write(pinFile, '');
        final result = run();

        expect(result.exitCode, 1);
        expect(
          result.stdout,
          '::error::.flutter-version is empty. Write one line with the '
          'Flutter version, for example 3.50.3\n',
        );
        expect(handedOn(), isEmpty);
      });

      test('of only spaces and line ends fails as an empty one', () {
        write(pinFile, ' \n\t\n');
        final result = run();

        expect(result.exitCode, 1);
        expect(result.stdout, contains('.flutter-version is empty.'));
        expect(handedOn(), isEmpty);
      });

      for (final entry in const {
        'a v in front': 'v3.50.3\n',
        'two lines': '3.50.3\n3.48.0\n',
        'two numbers': '3.50\n',
        'a channel': 'stable\n',
        'a range': '3.x\n',
        'a comment': '3.50.3 # pinned\n',
      }.entries) {
        test('with ${entry.key} fails without printing its text', () {
          write(pinFile, entry.value);
          final result = run();

          expect(result.exitCode, 1);
          expect(
            result.stdout,
            '::error::.flutter-version must hold one line with a Flutter '
            'version such as 3.50.3, without a v in front.\n',
          );
          expect(handedOn(), isEmpty);
        });
      }

      test('with a command in it is never run', () {
        final marker = File('${repository.path}/marker');
        write(pinFile, '\$(touch marker) `touch marker`\n');
        final result = run();

        expect(result.exitCode, 1);
        expect(marker.existsSync(), isFalse);
        expect(result.stdout, isNot(contains('touch')));
      });
    });

    group('no input and no file', () {
      test('with the default name: the latest of the channel', () {
        final result = run();

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'version=\n');
        expect(
          result.stdout,
          'No flutter-version input and no .flutter-version: the latest of '
          'the channel.\n',
        );
      });

      test('with an empty name: the latest, and no file is read', () {
        write(pinFile, '3.50.3\n');
        final result = run(versionFile: '');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'version=\n');
        expect(
          result.stdout,
          'No flutter-version input and no version file: the latest of the '
          'channel.\n',
        );
      });

      test('with another name fails and hands nothing on', () {
        final result = run(versionFile: '.fluter-version');

        expect(result.exitCode, 1);
        expect(result.stdout, missing('.fluter-version'));
        expect(result.stderr, isEmpty);
        expect(handedOn(), isEmpty);
      });

      test('the pin next to it does not stand in for the named file', () {
        write(pinFile, '3.50.3\n');
        final result = run(versionFile: '.fluter-version');

        expect(result.exitCode, 1);
        expect(result.stdout, missing('.fluter-version'));
        expect(handedOn(), isEmpty);
      });

      test('a file in the working directory is not found from the root', () {
        // The caller has `working-directory: app` and wrote the name as it
        // is seen from there.
        write('app/.flutter-version', '3.50.3\n');
        write('app/flutter.txt', '3.50.3\n');
        final result = run(versionFile: 'flutter.txt');

        expect(result.exitCode, 1);
        expect(result.stdout, missing('flutter.txt'));
      });

      test('a folder is not a file', () {
        Directory('${repository.path}/tooling').createSync();
        final result = run(versionFile: 'tooling');

        expect(result.exitCode, 1);
        expect(result.stdout, missing('tooling'));
      });

      test('a name of only spaces fails as a missing file', () {
        final result = run(versionFile: ' ');

        expect(result.exitCode, 1);
        expect(result.stdout, missing(' '));
        expect(handedOn(), isEmpty);
      });

      test('the default name written with ./ counts as another name', () {
        final result = run(versionFile: './.flutter-version');

        expect(result.exitCode, 1);
        expect(result.stdout, missing('./.flutter-version'));
      });

      test('a name with a command in it is never run', () {
        final marker = File('${repository.path}/marker');
        final result = run(versionFile: '\$(touch marker)');

        expect(result.exitCode, 1);
        expect(result.stdout, missing('\$(touch marker)'));
        expect(marker.existsSync(), isFalse);
      });
    });
  }, skip: found ? null : 'no $workflow from here');
}

/// The default of the `flutter-version-file` input.
const pinFile = '.flutter-version';
