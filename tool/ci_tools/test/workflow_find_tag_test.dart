@TestOn('!windows')
library;

import 'dart:io';

import 'package:test/test.dart';

import 'workflow_step.dart';

/// Runs the "Find the tag" step of flutter-release.yml the way GitHub
/// Actions does: its script, with bash, in a folder that stands for the
/// checked-out repository, the inputs and what GitHub says about the run in
/// the environment.
///
/// The script is taken out of the workflow file, so the test runs what a
/// caller gets. It is skipped where the workflow is not two folders up, as
/// in a repository that keeps `ci_tools` somewhere else.
void main() {
  const workflow = '../../.github/workflows/flutter-release.yml';
  const name = '      - name: Find the tag';
  final file = File(workflow);
  final found = file.existsSync();
  final script = found ? stepScript(file.readAsLinesSync(), name) : '';

  late Directory repository;
  late File output;

  setUp(() {
    repository = Directory.systemTemp.createTempSync('find_tag_step_');
    output = File('${repository.path}/.github_output')..createSync();
  });
  tearDown(() => repository.deleteSync(recursive: true));

  void write(String path, String text) {
    File('${repository.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  /// [startedBy] is the tag that started the run. Without one the run was
  /// started on [branch], as the run of a pull-request workflow is.
  ProcessResult run({
    String tag = '',
    bool dryRun = false,
    String? startedBy,
    String branch = 'main',
    String directory = '.',
  }) {
    return Process.runSync(
      'bash',
      ['--noprofile', '--norc', '-eo', 'pipefail', '-c', script],
      workingDirectory: repository.path,
      environment: {
        'TAG': tag,
        'DRY_RUN': '$dryRun',
        'PUBSPEC': '$directory/pubspec.yaml',
        'GITHUB_REF_TYPE': startedBy == null ? 'branch' : 'tag',
        'GITHUB_REF_NAME': startedBy ?? branch,
        'GITHUB_OUTPUT': output.path,
      },
    );
  }

  /// What the step hands to the release check.
  String handedOn() => output.readAsStringSync();

  group('Find the tag', () {
    test('the step is in the workflow, before the release check', () {
      final lines = file.readAsLinesSync();
      final step = lines.indexOf(name);
      final check = lines.indexOf(
        '      - name: Check tag, pubspec version and changelog',
      );

      expect(step, greaterThan(0));
      expect(check, greaterThan(step));
      expect(stepLines(lines, name), contains('        id: tag'));
      expect(script, contains('GITHUB_OUTPUT'));
    });

    test('the step reads three inputs and nothing else', () {
      expect(stepInputs(file.readAsLinesSync(), name), [
        'tag',
        'dry-run',
        'working-directory',
      ]);
    });

    group('the tag input', () {
      test('is handed on', () {
        final result = run(tag: 'v1.4.0');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'tag=v1.4.0\n');
        expect(result.stdout, 'Tag v1.4.0, from the tag input.\n');
      });

      test('wins over the tag that started the run', () {
        final result = run(tag: 'v1.4.0', startedBy: 'v1.5.0');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'tag=v1.4.0\n');
        expect(result.stdout, 'Tag v1.4.0, from the tag input.\n');
      });

      test('wins over the pubspec in a dry run, and no file is read', () {
        final result = run(tag: 'v1.4.0', dryRun: true, directory: 'no/such');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'tag=v1.4.0\n');
      });

      test('is not judged here: the release check says what a tag is', () {
        final result = run(tag: 'nightly');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'tag=nightly\n');
      });

      test('of only spaces is handed on as it is', () {
        final result = run(tag: '  ');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'tag=  \n');
      });

      for (final entry in const {
        'a line break': 'v1.4.0\nbuild-number=7',
        'a line break at its end': 'v1.4.0\n',
        'a Windows line end': 'v1.4.0\r\n',
        'a carriage return': 'v1.4.0\rx',
      }.entries) {
        test('with ${entry.key} fails and hands nothing on', () {
          final result = run(tag: entry.value);

          expect(result.exitCode, 1);
          expect(result.stdout, '::error::The tag has a line break in it.\n');
          expect(result.stderr, isEmpty);
          expect(handedOn(), isEmpty);
        });
      }

      test('with a command in it is never run', () {
        final marker = File('${repository.path}/marker');
        final result = run(tag: '\$(touch marker) `touch marker`');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(marker.existsSync(), isFalse);
        expect(handedOn(), 'tag=\$(touch marker) `touch marker`\n');
      });
    });

    group('the tag that started the run', () {
      test('is handed on when there is no input', () {
        final result = run(startedBy: 'v1.5.0');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'tag=v1.5.0\n');
        expect(
          result.stdout,
          'Tag v1.5.0, from the tag that started the run.\n',
        );
      });

      test('wins over the pubspec in a dry run', () {
        write('pubspec.yaml', 'name: app\nversion: 1.4.0\n');
        final result = run(dryRun: true, startedBy: 'v1.5.0');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'tag=v1.5.0\n');
      });

      test('a branch with the name of a version is not a tag', () {
        final result = run(branch: 'v1.5.0');

        expect(result.exitCode, 1);
        expect(handedOn(), isEmpty);
      });
    });

    group('no tag, no dry run', () {
      test('fails and hands nothing on', () {
        write('pubspec.yaml', 'name: app\nversion: 1.4.0\n');
        final result = run();

        expect(result.exitCode, 1);
        expect(
          result.stdout,
          '::error::Not started by a tag and no tag input given.\n',
        );
        expect(result.stderr, isEmpty);
        expect(handedOn(), isEmpty);
      });
    });

    group('a dry run without a tag', () {
      test('takes the version of the pubspec, with a v in front', () {
        write('pubspec.yaml', 'name: app\nversion: 1.4.0\n');
        final result = run(dryRun: true);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'tag=v1.4.0\n');
        expect(
          result.stdout,
          'Tag v1.4.0, from the version in ./pubspec.yaml.\n',
        );
      });

      test('reads the pubspec of the working directory', () {
        write('pubspec.yaml', 'name: root\nversion: 9.9.9\n');
        write('app/pubspec.yaml', 'name: app\nversion: 1.4.0\n');
        final result = run(dryRun: true, directory: 'app');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'tag=v1.4.0\n');
        expect(
          result.stdout,
          'Tag v1.4.0, from the version in app/pubspec.yaml.\n',
        );
      });

      for (final entry in const {
        'a build number': 'version: 1.4.0+37\n',
        'double quotes': 'version: "1.4.0"\n',
        'single quotes and a build number': "version: '1.4.0+37'\n",
        'a comment behind it': 'version: 1.4.0 # the next one\n',
        'a Windows line end': 'name: app\r\nversion: 1.4.0\r\n',
        'no space after the colon': 'version:1.4.0\n',
        'a tab after the colon': 'version:\t1.4.0\n',
        'no line end': 'version: 1.4.0',
        'the version of a dependency below it':
            'version: 1.4.0\ndependencies:\n  path:\n    version: 2.0.0\n',
      }.entries) {
        test('with ${entry.key} gives the same', () {
          write('pubspec.yaml', entry.value);
          final result = run(dryRun: true);

          expect(result.exitCode, 0, reason: '${result.stderr}');
          expect(handedOn(), 'tag=v1.4.0\n');
        });
      }

      test('keeps a pre-release', () {
        write('pubspec.yaml', 'version: 1.5.0-beta.2+40\n');
        final result = run(dryRun: true);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'tag=v1.5.0-beta.2\n');
      });

      test('does not judge the version: the release check does', () {
        write('pubspec.yaml', 'version: next\n');
        final result = run(dryRun: true);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(handedOn(), 'tag=vnext\n');
      });

      String none(String path) =>
          '::error::A dry run without a tag reads the version of $path, and '
          'it has none. Give the pubspec a version, or pass a tag.\n';

      for (final entry in const {
        'without a version': 'name: app\n',
        'with an empty version': 'name: app\nversion:\n',
        'with a version of only spaces': 'name: app\nversion:   \n',
        'with only a build number': 'version: +37\n',
        'with empty quotes': 'version: ""\n',
        'with a version only in a dependency':
            'name: app\ndependencies:\n  path:\n    version: 2.0.0\n',
        'that is empty': '',
      }.entries) {
        test('a pubspec ${entry.key} fails and hands nothing on', () {
          write('pubspec.yaml', entry.value);
          final result = run(dryRun: true);

          expect(result.exitCode, 1);
          expect(result.stdout, none('./pubspec.yaml'));
          expect(result.stderr, isEmpty);
          expect(handedOn(), isEmpty);
        });
      }

      String missing(String path) =>
          '::error::A dry run without a tag reads the version of $path, and '
          'the repository has no such file. working-directory is counted '
          'from the root of the repository.\n';

      test('no pubspec fails and names the file', () {
        final result = run(dryRun: true);

        expect(result.exitCode, 1);
        expect(result.stdout, missing('./pubspec.yaml'));
        expect(result.stderr, isEmpty);
        expect(handedOn(), isEmpty);
      });

      test('the pubspec of the root does not stand in for a missing one', () {
        write('pubspec.yaml', 'name: root\nversion: 9.9.9\n');
        final result = run(dryRun: true, directory: 'app');

        expect(result.exitCode, 1);
        expect(result.stdout, missing('app/pubspec.yaml'));
        expect(handedOn(), isEmpty);
      });

      test('a folder with the name of the pubspec is not a file', () {
        Directory('${repository.path}/pubspec.yaml').createSync();
        final result = run(dryRun: true);

        expect(result.exitCode, 1);
        expect(result.stdout, missing('./pubspec.yaml'));
      });

      test('a version with a command in it is never run', () {
        final marker = File('${repository.path}/marker');
        write('pubspec.yaml', 'version: \$(touch\${IFS}marker)\n');
        final result = run(dryRun: true);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(marker.existsSync(), isFalse);
        expect(handedOn(), 'tag=v\$(touch\${IFS}marker)\n');
      });
    });
  }, skip: found ? null : 'no $workflow from here');
}
