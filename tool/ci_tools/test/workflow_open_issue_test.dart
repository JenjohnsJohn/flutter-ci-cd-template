@TestOn('!windows')
library;

import 'dart:io';

import 'package:test/test.dart';

import 'workflow_step.dart';

/// Runs the "Open the issue" step of flutter-version.yml the way GitHub
/// Actions does: its script, with bash, the title in the environment.
///
/// `gh` is a stand-in on the PATH that writes down how it was called. Asked
/// for the list of issues it prints the titles the test gave it, one a line,
/// as `--jq '.[].title'` does. So the test sees when the step opens an issue
/// and with what; nothing is sent to GitHub.
///
/// The script is taken out of the workflow file, so the test runs what a
/// caller gets. It is skipped where the workflow is not two folders up, as
/// in a repository that keeps `ci_tools` somewhere else.
void main() {
  const workflow = '../../.github/workflows/flutter-version.yml';
  const name = '      - name: Open the issue';
  final file = File(workflow);
  final found = file.existsSync();
  final script = found ? stepScript(file.readAsLinesSync(), name) : '';

  const title = 'Flutter 3.50.3 is out (pinned: 3.50.2)';
  const exists = 'An issue with this title exists already, nothing to open.\n';

  late Directory temp;
  late File calls;
  late File titles;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('open_issue_step_');
    calls = File('${temp.path}/calls');
    titles = File('${temp.path}/titles')..createSync();
    Directory('${temp.path}/bin').createSync();
    final gh = File('${temp.path}/bin/gh')
      ..writeAsStringSync(r'''
#!/bin/bash
# One line per call: the arguments in brackets.
printf '[%s]' "$@" >> "$STAND_IN_CALLS"
echo >> "$STAND_IN_CALLS"
if [ "$2" = list ]; then
  cat "$STAND_IN_TITLES"
  exit "$STAND_IN_LIST_STATUS"
fi
echo "https://github.com/owner/repository/issues/7"
exit "$STAND_IN_CREATE_STATUS"
''');
    Process.runSync('chmod', ['+x', gh.path]);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  ProcessResult run({
    String title = title,
    List<String> issues = const [],
    int listStatus = 0,
    int createStatus = 0,
  }) {
    titles.writeAsStringSync([for (final issue in issues) '$issue\n'].join());
    return Process.runSync(
      'bash',
      ['--noprofile', '--norc', '-eo', 'pipefail', '-c', script],
      workingDirectory: temp.path,
      environment: {
        'PATH': '${temp.path}/bin:/usr/bin:/bin',
        'TITLE': title,
        'RUNNER_TEMP': '/runner',
        'STAND_IN_CALLS': calls.path,
        'STAND_IN_TITLES': titles.path,
        'STAND_IN_LIST_STATUS': '$listStatus',
        'STAND_IN_CREATE_STATUS': '$createStatus',
      },
      includeParentEnvironment: false,
    );
  }

  /// How `gh` was called, one line per call.
  List<String> called() =>
      calls.existsSync() ? calls.readAsLinesSync() : const [];

  const list =
      '[issue][list][--state][all][--limit][1000][--json][title]'
      '[--jq][.[].title]';

  String create(String title) =>
      '[issue][create][--title][$title]'
      '[--body-file][/runner/flutter-report.md]';

  /// [count] titles of other issues, each [length] characters long.
  List<String> others(int count, {int length = 60}) => [
    for (var i = 0; i < count; i++) 'Issue $i '.padRight(length, 'x'),
  ];

  group('Open the issue', () {
    test('the step is the last one and runs for a newer stable only', () {
      final lines = file.readAsLinesSync();
      final step = stepLines(lines, name);

      expect(script, contains('gh issue create'));
      expect(lines.sublist(lines.indexOf(name) + 1), step);
      expect(
        step,
        contains(
          "        if: \${{ steps.check.outputs.up-to-date == 'false' "
          '&& !inputs.dry-run }}',
        ),
      );
    });

    test('the title reaches the script through the environment', () {
      final step = stepLines(file.readAsLinesSync(), name);

      expect(
        step,
        contains(r'          TITLE: ${{ steps.check.outputs.title }}'),
      );
      expect(script, isNot(contains(r'${{')));
    });

    group('no issue has the title', () {
      test('a repository without issues gets one', () {
        final result = run();

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(called(), [list, create(title)]);
      });

      test('closed issues are asked for as well', () {
        run();

        expect(called().first, contains('[--state][all]'));
      });

      test('the body is the report the step before wrote', () {
        run();

        expect(
          called().last,
          endsWith('[--body-file][/runner/flutter-report.md]'),
        );
      });

      test('the address of the new issue is in the log', () {
        final result = run(issues: others(3));

        expect(result.stdout, 'https://github.com/owner/repository/issues/7\n');
      });

      test('other issues do not count', () {
        final result = run(issues: others(40));

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(called(), [list, create(title)]);
      });
    });

    group('an issue has the title', () {
      test('nothing is opened', () {
        final result = run(issues: [title]);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(result.stdout, exists);
        expect(called(), [list]);
      });

      for (final entry in {
        'first': [title, ...others(5)],
        'in the middle': [...others(3), title, ...others(2)],
        'last': [...others(5), title],
      }.entries) {
        test('${entry.key} in the list', () {
          final result = run(issues: entry.value);

          expect(result.exitCode, 0, reason: '${result.stderr}');
          expect(called(), [list]);
        });
      }

      // 1000 titles of 250 characters are more than a pipe holds. grep
      // stops at the first line that is the title; a writer on the other
      // end of a pipe was cut off there, and `pipefail` turned "found"
      // into "not found".
      for (final entry in {
        'first': [title, ...others(999, length: 250)],
        'last': [...others(999, length: 250), title],
      }.entries) {
        test('${entry.key} in a list of 1000 long titles', () {
          final result = run(issues: entry.value);

          expect(result.exitCode, 0, reason: '${result.stderr}');
          expect(result.stdout, exists);
          expect(called(), [list]);
        });
      }

      test('twice, as after an issue opened by hand', () {
        final result = run(issues: [title, ...others(2), title]);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(called(), [list]);
      });
    });

    group('the title is compared as a whole line', () {
      for (final entry in const {
        'a longer title that starts with it':
            'Flutter 3.50.3 is out (pinned: 3.50.2), again',
        'a longer title that ends with it':
            'Re: Flutter 3.50.3 is out (pinned: 3.50.2)',
        'the title for another pin': 'Flutter 3.50.3 is out (pinned: 3.48.0)',
        'the title in other letters': 'FLUTTER 3.50.3 IS OUT (PINNED: 3.50.2)',
        'the title with a space behind it':
            'Flutter 3.50.3 is out (pinned: 3.50.2) ',
      }.entries) {
        test('${entry.key} is another issue', () {
          final result = run(issues: [entry.value]);

          expect(result.exitCode, 0, reason: '${result.stderr}');
          expect(called(), [list, create(title)]);
        });
      }

      test('a dot in the title stands for a dot only', () {
        final result = run(issues: ['Flutter 3x50y3 is out (pinned: 3z50w2)']);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(called(), [list, create(title)]);
      });

      test('a title of signs a pattern would read', () {
        const odd = r'Flutter [3.50.*] is out \(pinned: ^3.50.2$\)';

        expect(run(title: odd, issues: [odd]).exitCode, 0);
        expect(called(), [list]);
      });
    });

    group('a title with a dash in front', () {
      const dashed = '--help is out (pinned: -1)';

      test('is looked for as a title, not read as an option', () {
        final result = run(title: dashed, issues: [...others(2), dashed]);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(result.stdout, exists);
        expect(called(), [list]);
      });

      test('is handed to gh behind --title', () {
        final result = run(title: dashed, issues: others(2));

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(called(), [list, create(dashed)]);
      });
    });

    group('gh fails', () {
      for (final status in const [1, 4]) {
        test('a list that ends with $status opens nothing', () {
          final result = run(listStatus: status);

          expect(result.exitCode, status);
          expect(called(), [list]);
        });
      }

      test('half a list with the title in it opens nothing either', () {
        final result = run(issues: [title], listStatus: 1);

        expect(result.exitCode, 1);
        expect(result.stdout, isEmpty);
        expect(called(), [list]);
      });

      test('an issue that cannot be opened fails the step', () {
        final result = run(createStatus: 1);

        expect(result.exitCode, 1);
        expect(called(), [list, create(title)]);
      });
    });
  }, skip: found ? null : 'no $workflow next to this package');
}
