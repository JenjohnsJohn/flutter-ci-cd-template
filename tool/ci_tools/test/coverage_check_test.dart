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
