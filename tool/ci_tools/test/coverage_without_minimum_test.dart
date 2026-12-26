import 'dart:io';

import 'package:ci_tools/coverage.dart';
import 'package:test/test.dart';

/// A check without a minimum for the total: the numbers are shown and
/// nothing is said about them.
void main() {
  const full = FileCoverage('lib/a.dart', found: 10, hit: 10);
  const half = FileCoverage('lib/b.dart', found: 10, hit: 5);
  const none = FileCoverage('lib/c.dart', found: 4, hit: 0);

  group('checkCoverage without a minimum', () {
    test('has no minimum and still adds up the lines', () {
      final result = checkCoverage([full, half]);

      expect(result.minimum, isNull);
      expect(result.found, 20);
      expect(result.hit, 15);
      expect(result.percent, 75);
    });

    test('passes whatever the total is', () {
      expect(checkCoverage([none]).totalPassed, isTrue);
      expect(checkCoverage([none]).passed, isTrue);
      expect(checkCoverage(const []).passed, isTrue);
    });

    test('a file below the minimum for a single file still fails', () {
      final result = checkCoverage([full, half], fileMinimum: 60);

      expect(result.totalPassed, isTrue);
      expect(result.belowFileMinimum, [half]);
      expect(result.passed, isFalse);
    });

    test('no file below the minimum for a single file passes', () {
      expect(checkCoverage([full, half], fileMinimum: 50).passed, isTrue);
    });

    test('a file that is not in the report fails with failUnreported', () {
      final listed = checkCoverage(
        [full],
        sourceFiles: ['lib/a.dart', 'lib/new.dart'],
      );
      final failing = checkCoverage(
        [full],
        sourceFiles: ['lib/a.dart', 'lib/new.dart'],
        failUnreported: true,
      );

      expect(listed.unreported, ['lib/new.dart']);
      expect(listed.passed, isTrue);
      expect(failing.passed, isFalse);
    });

    test('leaves out excluded files', () {
      final result = checkCoverage([full, none], exclude: [Glob('lib/c.dart')]);

      expect(result.percent, 100);
      expect(result.excluded, 1);
    });

    test('a minimum of 0 is a minimum', () {
      final result = checkCoverage([none], minimum: 0);

      expect(result.minimum, 0);
      expect(result.passed, isTrue);
    });

    test('a minimum outside 0 to 100 is still refused', () {
      expect(() => checkCoverage([full], minimum: -1), throwsArgumentError);
      expect(() => checkCoverage([full], minimum: 100.1), throwsArgumentError);
      expect(
        () => checkCoverage([full], fileMinimum: 101),
        throwsArgumentError,
      );
    });
  });

  group('toMarkdown without a minimum', () {
    test('the first line has the numbers and no verdict', () {
      final lines = checkCoverage([full, half]).toMarkdown().split('\n');

      expect(lines[0], '### Coverage');
      expect(lines[1], isEmpty);
      expect(lines[2], '75.0 % of 20 lines ran. 2 files counted, 0 excluded.');
    });

    test('says neither Passed nor Failed nor minimum', () {
      final text = checkCoverage([none]).toMarkdown();

      expect(text, isNot(contains('Passed')));
      expect(text, isNot(contains('Failed')));
      expect(text, isNot(contains('minimum')));
    });

    test('the table of files is still there', () {
      final text = checkCoverage([full, half]).toMarkdown();

      expect(text, contains('| `lib/b.dart` | 50.0 % | 5 |'));
      expect(text, isNot(contains('lib/a.dart')));
    });

    test('the line for single files keeps its verdict', () {
      final failed = checkCoverage([full, half], fileMinimum: 60).toMarkdown();
      final passed = checkCoverage([full, half], fileMinimum: 50).toMarkdown();

      expect(failed, contains('\n75.0 % of 20 lines ran. 2 files'));
      expect(failed, contains('Failed: 1 file is below 60.0 %'));
      expect(passed, contains('Passed: no file is below 50.0 %'));
    });

    test('the list of files that are not in the report is still there', () {
      final text = checkCoverage(
        [full],
        sourceFiles: ['lib/a.dart', 'lib/new.dart'],
        sources: ['lib'],
      ).toMarkdown();

      expect(text, contains('\n100.0 % of 10 lines ran. 1 files counted'));
      expect(text, contains('Not in the report: 1 file of `lib`.'));
      expect(text, contains('- `lib/new.dart`'));
    });

    test('with a minimum the line is the one it was', () {
      final text = checkCoverage([full, half], minimum: 75).toMarkdown();

      expect(
        text,
        contains(
          'Passed: 75.0 % of 20 lines ran (minimum 75.0 %). '
          '2 files counted, 0 excluded.',
        ),
      );
    });

    test('a minimum of 0 keeps its verdict', () {
      final text = checkCoverage([none], minimum: 0).toMarkdown();

      expect(text, contains('Passed: 0.0 % of 4 lines ran (minimum 0.0 %).'));
    });

    test('an empty report without a minimum', () {
      final text = checkCoverage(const []).toMarkdown();

      expect(text, contains('100.0 % of 0 lines ran. 0 files counted'));
    });
  });

  group('the command without --min', () {
    late Directory temp;

    setUp(() => temp = Directory.systemTemp.createTempSync('check_coverage_'));
    tearDown(() => temp.deleteSync(recursive: true));

    const lcov =
        'SF:lib/a.dart\nDA:1,1\nDA:2,0\nend_of_record\n'
        'SF:lib/b.dart\nDA:1,1\nDA:2,1\nDA:3,1\nDA:4,1\nend_of_record\n';

    String report() {
      final file = File('${temp.path}/lcov.info')..writeAsStringSync(lcov);
      return file.path;
    }

    String source(List<String> names) {
      final directory = Directory('${temp.path}/lib')..createSync();
      for (final name in names) {
        File('${directory.path}/$name').writeAsStringSync('int x = 1;\n');
      }
      return directory.path;
    }

    ProcessResult run(List<String> arguments, {String? summary}) {
      return Process.runSync(
        Platform.resolvedExecutable,
        ['run', 'bin/check_coverage.dart', ...arguments],
        environment: {'GITHUB_STEP_SUMMARY': summary ?? ''},
      );
    }

    test('--source alone lists and exits with 0', () {
      final lib = source(['a.dart', 'b.dart', 'new.dart']);
      final result = run(['--source', lib, report()]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
        result.stdout,
        contains('83.3 % of 6 lines ran. 2 files counted, 0 excluded.'),
      );
      expect(result.stdout, isNot(contains('Passed')));
      expect(result.stdout, isNot(contains('minimum')));
      expect(result.stdout, contains('Not in the report: 1 file'));
      expect(result.stdout, contains('new.dart'));
    });

    test('--source with --fail-unreported exits with 1 for a new file', () {
      final lib = source(['a.dart', 'b.dart', 'new.dart']);
      final result = run(['--source', lib, '--fail-unreported', report()]);

      expect(result.exitCode, 1);
      expect(result.stdout, contains('Failed, not in the report: 1 file'));
      expect(result.stdout, contains('\n83.3 % of 6 lines ran.'));
    });

    test('--source with --fail-unreported exits with 0 when all are in', () {
      final lib = source(['a.dart', 'b.dart']);
      final result = run(['--source', lib, '--fail-unreported', report()]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('Passed: every file of'));
    });

    test('--min-file alone exits with 1 for a file below it', () {
      final result = run(['--min-file', '60', report()]);

      expect(result.exitCode, 1);
      expect(result.stdout, contains('\n83.3 % of 6 lines ran. 2 files'));
      expect(result.stdout, contains('Failed: 1 file is below 60.0 %'));
      expect(result.stdout, isNot(contains('Passed')));
    });

    test('--min-file alone exits with 0 when no file is below it', () {
      final result = run(['--min-file', '50', report()]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('Passed: no file is below 50.0 %'));
      expect(result.stdout, isNot(contains('(minimum')));
    });

    test('--min 0 is still a minimum with a verdict', () {
      final result = run(['--min', '0', report()]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('Passed: 83.3 % of 6 lines ran'));
      expect(result.stdout, contains('(minimum 0.0 %)'));
    });

    test('exit code 2 when there is nothing to check', () {
      final result = run([report()]);

      expect(result.exitCode, 2);
      expect(result.stdout, isEmpty);
      expect(
        result.stderr,
        contains('nothing to check: give --min, --min-file or --source'),
      );
    });

    test('--exclude alone is nothing to check', () {
      final result = run(['--exclude', '**/*.g.dart', report()]);

      expect(result.exitCode, 2);
      expect(result.stderr, contains('nothing to check'));
    });

    test('--fail-unreported alone is nothing to check', () {
      final result = run(['--fail-unreported', report()]);

      expect(result.exitCode, 2);
      expect(result.stderr, contains('nothing to check'));
    });

    test('the summary gets the line without a verdict', () {
      final summary = File('${temp.path}/summary.md')..writeAsStringSync('');
      final lib = source(['a.dart', 'b.dart']);

      run(['--source', lib, report()], summary: summary.path);

      final text = summary.readAsStringSync();
      expect(text, contains('### Coverage\n\n83.3 % of 6 lines ran.'));
      expect(text, isNot(contains('minimum')));
    });

    test('the help says that --min is optional', () {
      final result = run(['--help']);

      expect(result.exitCode, 0);
      expect(result.stdout, contains('[--min <percent>]'));
      expect(result.stdout, contains('shown\n'));
      expect(result.stdout, contains('At least one of --min, --min-file'));
    });
  });
}
