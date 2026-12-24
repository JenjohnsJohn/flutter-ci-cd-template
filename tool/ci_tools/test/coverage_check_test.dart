import 'package:ci_tools/coverage.dart';
import 'package:test/test.dart';

void main() {
  const a = FileCoverage('lib/a.dart', found: 10, hit: 10);
  const b = FileCoverage('lib/b.dart', found: 10, hit: 5);
  const generated = FileCoverage('lib/b.g.dart', found: 80, hit: 0);

  group('checkCoverage', () {
    test('adds up the lines of all files', () {
      final result = checkCoverage([a, b], minimum: 75);

      expect(result.found, 20);
      expect(result.hit, 15);
      expect(result.percent, 75);
      expect(result.passed, isTrue);
    });

    test('fails below the minimum', () {
      expect(checkCoverage([a, b], minimum: 75.1).passed, isFalse);
    });

    test('leaves out excluded files', () {
      final all = checkCoverage([a, b, generated], minimum: 75);
      final withoutGenerated = checkCoverage(
        [a, b, generated],
        minimum: 75,
        exclude: [Glob('**/*.g.dart')],
      );

      expect(all.passed, isFalse);
      expect(all.excluded, 0);
      expect(withoutGenerated.passed, isTrue);
      expect(withoutGenerated.excluded, 1);
      expect(withoutGenerated.files.map((file) => file.path), [
        'lib/b.dart',
        'lib/a.dart',
      ]);
    });

    test('does not pass because of rounding', () {
      // 1999 of 2500 lines = 79.96 %, shown as 80.0 %.
      const file = FileCoverage('lib/a.dart', found: 2500, hit: 1999);
      final result = checkCoverage([file], minimum: 80);

      expect(result.passed, isFalse);
      expect(result.toMarkdown(), contains('Failed: 80.0 %'));
    });

    test('passes when nothing counts', () {
      final result = checkCoverage([], minimum: 100);

      expect(result.percent, 100);
      expect(result.passed, isTrue);
    });

    test('sorts the least covered file first, then by path', () {
      const c = FileCoverage('lib/c.dart', found: 4, hit: 2);
      final result = checkCoverage([a, c, b], minimum: 0);

      expect(result.files.map((file) => file.path), [
        'lib/b.dart',
        'lib/c.dart',
        'lib/a.dart',
      ]);
    });

    test('rejects a minimum outside 0 to 100', () {
      expect(() => checkCoverage([a], minimum: -1), throwsArgumentError);
      expect(() => checkCoverage([a], minimum: 100.5), throwsArgumentError);
    });
  });

  group('a minimum for a single file', () {
    const c = FileCoverage('lib/c.dart', found: 10, hit: 4);

    test('fails for a file below it although the total passes', () {
      final result = checkCoverage([a, b], minimum: 75, fileMinimum: 60);

      expect(result.totalPassed, isTrue);
      expect(result.belowFileMinimum, [b]);
      expect(result.passed, isFalse);
    });

    test('passes when every file reaches it', () {
      final result = checkCoverage([a, b], minimum: 75, fileMinimum: 50);

      expect(result.belowFileMinimum, isEmpty);
      expect(result.passed, isTrue);
    });

    test('does not rescue a total that is too low', () {
      final result = checkCoverage([a, b], minimum: 80, fileMinimum: 50);

      expect(result.totalPassed, isFalse);
      expect(result.belowFileMinimum, isEmpty);
      expect(result.passed, isFalse);
    });

    test('without it no file is judged by itself', () {
      const untested = FileCoverage('lib/d.dart', found: 1, hit: 0);
      final result = checkCoverage([a, a, a, untested], minimum: 90);

      expect(result.fileMinimum, isNull);
      expect(result.belowFileMinimum, isEmpty);
      expect(result.passed, isTrue);
    });

    test('lists the files below it least covered first', () {
      final result = checkCoverage([b, a, c], minimum: 0, fileMinimum: 60);

      expect(result.belowFileMinimum, [c, b]);
      expect(() => result.belowFileMinimum.add(a), throwsUnsupportedError);
    });

    test('compares line counts, not a rounded percentage', () {
      // 1999 of 2500 lines = 79.96 %, shown as 80.0 %.
      const file = FileCoverage('lib/a.dart', found: 2500, hit: 1999);
      const exact = FileCoverage('lib/b.dart', found: 2500, hit: 2000);
      final result = checkCoverage([file, exact], minimum: 0, fileMinimum: 80);

      expect(result.belowFileMinimum, [file]);
    });

    test('leaves a file without executable lines alone', () {
      const empty = FileCoverage('lib/types.dart', found: 0, hit: 0);
      final result = checkCoverage([empty], minimum: 0, fileMinimum: 100);

      expect(result.belowFileMinimum, isEmpty);
      expect(result.passed, isTrue);
    });

    test('does not judge an excluded file', () {
      final result = checkCoverage(
        [a, generated],
        minimum: 0,
        fileMinimum: 50,
        exclude: [Glob('**/*.g.dart')],
      );

      expect(result.belowFileMinimum, isEmpty);
      expect(result.passed, isTrue);
    });

    test('zero is below nothing, 100 asks for every line', () {
      const untested = FileCoverage('lib/d.dart', found: 3, hit: 0);
      const almost = FileCoverage('lib/e.dart', found: 100, hit: 99);

      expect(
        checkCoverage([untested], minimum: 0, fileMinimum: 0).passed,
        isTrue,
      );
      expect(
        checkCoverage(
          [a, almost],
          minimum: 0,
          fileMinimum: 100,
        ).belowFileMinimum,
        [almost],
      );
    });

    test('rejects a value outside 0 to 100', () {
      expect(
        () => checkCoverage([a], minimum: 0, fileMinimum: -1),
        throwsArgumentError,
      );
      expect(
        () => checkCoverage([a], minimum: 0, fileMinimum: 100.5),
        throwsArgumentError,
      );
    });
  });

  group('toMarkdown with a minimum for a single file', () {
    const c = FileCoverage('lib/c.dart', found: 10, hit: 4);
    const line = 'the minimum for a single file';

    test('has no line about single files without it', () {
      final markdown = checkCoverage([a, b], minimum: 0).toMarkdown();

      expect(markdown, isNot(contains('single file')));
    });

    test('says that no file is below it', () {
      final markdown = checkCoverage(
        [a, b],
        minimum: 70,
        fileMinimum: 50,
      ).toMarkdown();

      expect(markdown, contains('Passed: 75.0 % of 20 lines ran'));
      expect(
        markdown,
        contains('\n\nPassed: no file is below 50.0 %, $line.\n'),
      );
      expect(markdown, isNot(contains('Failed')));
    });

    test('keeps the verdict for the total and names one file', () {
      final markdown = checkCoverage(
        [a, b],
        minimum: 70,
        fileMinimum: 60,
      ).toMarkdown();

      expect(markdown, contains('Passed: 75.0 % of 20 lines ran'));
      expect(
        markdown,
        contains('\n\nFailed: 1 file is below 60.0 %, $line: the first row.\n'),
      );
      expect(markdown, contains('| `lib/b.dart` | 50.0 % | 5 |'));
    });

    test('counts several files, which are the first rows of the table', () {
      final markdown = checkCoverage(
        [a, b, c],
        minimum: 0,
        fileMinimum: 60,
      ).toMarkdown();

      expect(
        markdown,
        contains('Failed: 2 files are below 60.0 %, $line: the first 2 rows.'),
      );
      expect(
        markdown.indexOf('lib/c.dart'),
        lessThan(markdown.indexOf('lib/b.dart')),
      );
    });

    test('says how many are not shown when the table is cut', () {
      final files = [
        for (var i = 0; i < 5; i++)
          FileCoverage('lib/f$i.dart', found: 2, hit: 1),
      ];
      final result = checkCoverage(files, minimum: 0, fileMinimum: 60);

      expect(
        result.toMarkdown(maxFiles: 3),
        contains(
          'Failed: 5 files are below 60.0 %, $line: '
          'the 3 rows shown and 2 more.',
        ),
      );
      expect(
        result.toMarkdown(maxFiles: 5),
        contains('$line: the first 5 rows.'),
      );
    });

    test('both verdicts can fail', () {
      final markdown = checkCoverage(
        [a, b],
        minimum: 80,
        fileMinimum: 60,
      ).toMarkdown();

      expect(markdown, contains('Failed: 75.0 % of 20 lines ran'));
      expect(markdown, contains('Failed: 1 file is below 60.0 %'));
    });
  });

  group('toMarkdown', () {
    test('states the verdict and lists files with lines that never ran', () {
      final markdown = checkCoverage(
        [a, b, generated],
        minimum: 70,
        exclude: [Glob('**/*.g.dart')],
      ).toMarkdown();

      expect(
        markdown,
        contains(
          'Passed: 75.0 % of 20 lines ran (minimum 70.0 %). '
          '2 files counted, 1 excluded.',
        ),
      );
      expect(markdown, contains('| `lib/b.dart` | 50.0 % | 5 |'));
      expect(markdown, isNot(contains('lib/a.dart')));
    });

    test('has no table when every line ran', () {
      final markdown = checkCoverage([a], minimum: 100).toMarkdown();

      expect(markdown, isNot(contains('| File |')));
    });

    test('cuts a long table', () {
      final files = [
        for (var i = 0; i < 5; i++)
          FileCoverage('lib/f$i.dart', found: 2, hit: 1),
      ];
      final markdown = checkCoverage(files, minimum: 0).toMarkdown(maxFiles: 3);

      expect(markdown, contains('lib/f2.dart'));
      expect(markdown, isNot(contains('lib/f3.dart')));
      expect(markdown, contains('| ... 2 more | | |'));
    });
  });
}
