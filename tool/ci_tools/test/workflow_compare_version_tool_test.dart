@TestOn('!windows')
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:test/test.dart';

import 'workflow_step.dart';

/// Runs the "Compare the pinned version with the newest stable" step of
/// flutter-version.yml with the tool itself: the step's script, with bash,
/// and the `dart` that runs this test.
///
/// workflow_compare_version_test.dart puts a stand-in for `dart` on the
/// PATH and looks at what the step hands to it. Here nothing stands in, so
/// the test sees what a caller gets: the line `check_flutter` prints as the
/// `title` output, its exit code as `up-to-date`, its report in the file the
/// next step gives to the issue.
///
/// A temporary folder stands for the calling repository. `tool/ci_tools`
/// there is a copy of this package without its tests, and the step fetches
/// its packages with `dart pub get`, as it does in a run. A second folder
/// stands for `RUNNER_TEMP` and holds a list of releases with 3.50.3 as the
/// newest stable.
///
/// The script is taken out of the workflow file. The tests are skipped where
/// the workflow is not two folders up, as in a repository that keeps
/// `ci_tools` somewhere else.
void main() {
  const workflow = '../../.github/workflows/flutter-version.yml';
  const name =
      '      - name: Compare the pinned version with the newest stable';
  final file = File(workflow);
  final found = file.existsSync();
  final script = found ? stepScript(file.readAsLinesSync(), name) : '';

  const releases = '''
{
  "current_release": {"beta": "b1", "stable": "s3"},
  "releases": [
    {"hash": "b1", "channel": "beta", "version": "3.52.0-0.2.pre",
     "dart_sdk_version": "3.15.0 (build 3.15.0-235.1.beta)",
     "release_date": "2026-12-17T18:02:11.000000Z"},
    {"hash": "s3", "channel": "stable", "version": "3.50.3",
     "dart_sdk_version": "3.14.4",
     "release_date": "2026-12-15T17:21:40.000000Z"},
    {"hash": "s2", "channel": "stable", "version": "3.50.2",
     "dart_sdk_version": "3.14.3",
     "release_date": "2026-12-03T09:10:00.000000Z"}
  ]
}
''';

  late Directory repository;
  late Directory runner;
  late File output;
  late File summary;

  void copy(String path) {
    File(path).copySync(
      (File(
        '${repository.path}/tool/ci_tools/$path',
      )..createSync(recursive: true)).path,
    );
  }

  setUpAll(() {
    if (!found) return;
    repository = Directory.systemTemp.createTempSync('compare_version_repo_');
    runner = Directory.systemTemp.createTempSync('compare_version_runner_');
    output = File('${runner.path}/github_output');
    summary = File('${runner.path}/step_summary');

    copy('pubspec.yaml');
    copy('pubspec.lock');
    for (final folder in const ['bin', 'lib']) {
      for (final entry in Directory(folder).listSync(recursive: true)) {
        if (entry is File) copy(entry.path);
      }
    }
  });

  setUp(() {
    output.writeAsStringSync('');
    summary.writeAsStringSync('');
    File('${runner.path}/flutter-releases.json').writeAsStringSync(releases);
    final report = File('${runner.path}/flutter-report.md');
    if (report.existsSync()) report.deleteSync();
    final pin = File('${repository.path}/.flutter-version');
    if (pin.existsSync()) pin.deleteSync();
  });

  tearDownAll(() {
    if (!found) return;
    repository.deleteSync(recursive: true);
    runner.deleteSync(recursive: true);
  });

  void pinInFile(String version) {
    File('${repository.path}/.flutter-version').writeAsStringSync('$version\n');
  }

  ProcessResult run({String pinned = ''}) {
    final dart = File(Platform.resolvedExecutable).parent.path;
    return Process.runSync(
      'bash',
      ['--noprofile', '--norc', '-eo', 'pipefail', '-c', script],
      workingDirectory: repository.path,
      environment: {
        'PATH': '$dart:${Platform.environment['PATH']}',
        'PINNED': pinned,
        'VERSION_FILE': '.flutter-version',
        'CI_TOOLS': 'tool/ci_tools',
        'RUNNER_TEMP': runner.path,
        'GITHUB_OUTPUT': output.path,
        'GITHUB_STEP_SUMMARY': summary.path,
      },
    );
  }

  /// The last line of what the step printed: the packages come first.
  String lastLine(ProcessResult result) =>
      (result.stdout as String).trimRight().split('\n').last;

  String outputs() => output.readAsStringSync();

  String report() =>
      File('${runner.path}/flutter-report.md').readAsStringSync();

  group('Compare the pinned version, with the tool itself', () {
    test('the copy in the repository is the tool and not its tests', () {
      final tool = Directory('${repository.path}/tool/ci_tools');

      expect(File('${tool.path}/bin/check_flutter.dart').existsSync(), isTrue);
      expect(
        File('${tool.path}/lib/src/flutter_releases.dart').existsSync(),
        isTrue,
      );
      expect(Directory('${tool.path}/test').existsSync(), isFalse);
    });

    group('nothing to do', () {
      test('the pin of the file is the newest stable', () {
        pinInFile('3.50.3');
        final result = run();

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(lastLine(result), 'Flutter 3.50.3 is the newest stable.');
        expect(
          outputs(),
          'up-to-date=true\ntitle=Flutter 3.50.3 is the newest stable.\n',
        );
        expect(report(), 'Flutter 3.50.3 is the newest stable.\n');
      });

      test('a pin ahead of the list is up to date and says so', () {
        final result = run(pinned: '3.52.0-0.2.pre');

        const title =
            'Flutter 3.52.0-0.2.pre is newer than the newest stable, 3.50.3.';
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(lastLine(result), title);
        expect(outputs(), 'up-to-date=true\ntitle=$title\n');
      });

      test('a stable the list does not have yet is ahead as well', () {
        pinInFile('3.51.0');
        final result = run();

        const title = 'Flutter 3.51.0 is newer than the newest stable, 3.50.3.';
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(outputs(), 'up-to-date=true\ntitle=$title\n');
      });

      test('the numbers of the stable with a part behind them', () {
        final result = run(pinned: '3.50.3-0.1.pre');

        const title =
            'Flutter 3.50.3-0.1.pre has the numbers of the newest stable, '
            '3.50.3.';
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(outputs(), 'up-to-date=true\ntitle=$title\n');
      });

      test('spaces around the input are not in the title', () {
        final result = run(pinned: ' 3.50.3\n');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(
          outputs(),
          'up-to-date=true\ntitle=Flutter 3.50.3 is the newest stable.\n',
        );
      });
    });

    group('a newer stable is out', () {
      const title = 'Flutter 3.50.3 is out (pinned: 3.50.2)';

      test('the step is green and hands on the title of the issue', () {
        pinInFile('3.50.2');
        final result = run();

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(lastLine(result), title);
        expect(outputs(), 'up-to-date=false\ntitle=$title\n');
      });

      test('the report for the issue names the file to change', () {
        pinInFile('3.50.2');
        run();

        expect(
          report(),
          startsWith(
            'Flutter **3.50.3** is the newest stable (released on '
            '2026-12-15, ships Dart 3.14.4). This project pins **3.50.2**.\n',
          ),
        );
        expect(report(), contains('That is a patch release'));
        expect(
          report(),
          contains('- [ ] Change the version in `.flutter-version`'),
        );
      });

      test('with the input the report names the call, not the file', () {
        pinInFile('3.50.3');
        final result = run(pinned: '3.48.0');

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(
          outputs(),
          'up-to-date=false\ntitle=Flutter 3.50.3 is out (pinned: 3.48.0)\n',
        );
        expect(report(), contains('That is a new stable release.'));
        expect(
          report(),
          contains('Change the pinned version where the workflows are called'),
        );
        expect(report(), isNot(contains('.flutter-version')));
      });

      test('the summary of the run gets the report under a heading', () {
        pinInFile('3.50.2');
        run();

        expect(
          summary.readAsStringSync(),
          '### Flutter version\n\n${report()}',
        );
      });
    });

    group('no answer', () {
      void expectNoOutputs(ProcessResult result, String message) {
        expect(result.exitCode, 2);
        expect(
          (result.stderr as String).split('\n'),
          contains('check_flutter: $message'),
        );
        expect(outputs(), isEmpty);
        expect(File('${runner.path}/flutter-report.md').existsSync(), isFalse);
        expect(summary.readAsStringSync(), isEmpty);
      }

      test('without the input and without the file: code 2, no outputs', () {
        expectNoOutputs(
          run(),
          '.flutter-version does not exist. Create it with one line, the '
          'Flutter version, for example 3.50.3',
        );
      });

      test('a file that holds no version', () {
        pinInFile('stable');

        expectNoOutputs(
          run(),
          '.flutter-version says "stable", which is not a Flutter version '
          'such as 3.50.3',
        );
      });

      test('an input with text stuck to the version', () {
        expectNoOutputs(
          run(pinned: '3.50.2beta'),
          '"3.50.2beta" is not a Flutter version: after 3.50.2 only a part '
          'that starts with - or + can follow, as in 3.52.0-0.2.pre',
        );
      });

      test('a download that is a page and not the list', () {
        pinInFile('3.50.3');
        File(
          '${runner.path}/flutter-releases.json',
        ).writeAsStringSync('<html>Service unavailable</html>\n');

        expectNoOutputs(run(), 'The releases file is not JSON');
      });

      test('a list without a stable release', () {
        pinInFile('3.50.3');
        File('${runner.path}/flutter-releases.json').writeAsStringSync(
          '{"releases": [{"channel": "beta", "version": "3.52.0-0.2.pre"}]}',
        );

        expectNoOutputs(run(), 'The releases file has no stable release');
      });
    });
  }, skip: found ? null : 'no $workflow next to this package');
}
