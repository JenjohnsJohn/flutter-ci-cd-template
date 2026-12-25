import 'package:ci_tools/arb.dart';
import 'package:test/test.dart';

ArbFile file(String path, String text) => parseArbFile(text, path: path);

void main() {
  group('parseArbFile reads @@locale', () {
    test('the text of the entry', () {
      expect(file('app_de.arb', '{"@@locale": "de"}').locale, 'de');
      expect(file('app_pt_BR.arb', '{"@@locale": "pt_BR"}').locale, 'pt_BR');
    });

    test('a file without the entry has none, and no problem', () {
      final parsed = file('app_de.arb', '{"title": "Buchungen"}');

      expect(parsed.locale, isNull);
      expect(parsed.problems, isEmpty);
    });

    test('an entry that is not text is a problem of the file', () {
      for (final value in ['3', 'null', '{"x": 1}', '["de"]', 'true']) {
        final parsed = file('l10n/app_de.arb', '{"@@locale": $value}');

        expect(parsed.locale, isNull, reason: value);
        expect(parsed.problems, [
          '"@@locale" in l10n/app_de.arb must be the locale of the file as '
              'a text, for example "de".',
        ], reason: value);
      }
    });

    test('an empty text and a text of spaces are problems as well', () {
      for (final value in ['""', '"  "']) {
        final parsed = file('app_de.arb', '{"@@locale": $value}');

        expect(parsed.locale, isNull, reason: value);
        expect(parsed.problems, hasLength(1), reason: value);
      }
    });

    test('it is not a message and not an entry without one', () {
      final parsed = file('app_de.arb', '{"@@locale": "de", "title": "A"}');

      expect(parsed.messages.keys, ['title']);
      expect(parsed.withoutMessage, isEmpty);
    });

    test('the other entries of the file are still passed over', () {
      final parsed = file(
        'app_de.arb',
        '{"@@last_modified": 3, "@@x": {}, "@@locale": "de"}',
      );

      expect(parsed.problems, isEmpty);
      expect(parsed.locale, 'de');
    });
  });

  group('@@locale and the name of the file', () {
    final template = file('l10n/app_en.arb', '{"@@locale": "en", "t": "A"}');

    List<String> problemsOf(String path, String locale) => checkArbFiles(
      template,
      [file(path, '{"@@locale": "$locale", "t": "B"}')],
    ).problems;

    test('an entry the name ends with passes', () {
      expect(problemsOf('l10n/app_de.arb', 'de'), isEmpty);
      expect(problemsOf('l10n/app_pt_BR.arb', 'pt_BR'), isEmpty);
      expect(problemsOf('l10n/my_app_de.arb', 'de'), isEmpty);
      expect(problemsOf('l10n/my_app_zh_Hant_TW.arb', 'zh_Hant_TW'), isEmpty);
    });

    test('an entry of another locale is a problem that names both', () {
      expect(problemsOf('l10n/app_fr.arb', 'de'), [
        '"@@locale" in l10n/app_fr.arb is `de`, and the name of the file '
            'does not end with `_de`. flutter gen-l10n stops when the two '
            'disagree; a copied file often keeps the line of the file it '
            'was copied from.',
        // The copy says it is German, and so does nothing else: no second
        // problem about two files of one locale.
      ]);
    });

    test('the language alone does not pass for a file of a region', () {
      expect(problemsOf('l10n/app_pt_BR.arb', 'pt'), hasLength(1));
      expect(problemsOf('l10n/app_pt.arb', 'pt_BR'), hasLength(1));
    });

    test('the end of the name counts, not a part in the middle', () {
      expect(problemsOf('l10n/de_app_fr.arb', 'de'), hasLength(1));
      expect(problemsOf('l10n/app_de_fr.arb', 'de'), hasLength(1));
    });

    test('a hyphen is not an underscore', () {
      expect(problemsOf('l10n/app_pt_BR.arb', 'pt-BR'), hasLength(1));
    });

    test('capital and small letters do not count', () {
      expect(problemsOf('l10n/app_DE.arb', 'de'), isEmpty);
      expect(problemsOf('l10n/app_pt_br.arb', 'pt_BR'), isEmpty);
    });

    test('a name without an underscore says nothing, so nothing is wrong', () {
      expect(problemsOf('l10n/german.arb', 'de'), isEmpty);
      expect(problemsOf('l10n/de.arb', 'fr'), isEmpty);
    });

    test('a file without the entry is judged by nothing', () {
      final result = checkArbFiles(template, [
        file('l10n/app_de.arb', '{"t": "B"}'),
      ]);

      expect(result.problems, isEmpty);
    });

    test('the template is checked as well', () {
      final result = checkArbFiles(
        file('l10n/app_en.arb', '{"@@locale": "de", "t": "A"}'),
        [],
      );

      expect(result.problems.single, contains('l10n/app_en.arb is `de`'));
      expect(result.passed, isFalse);
    });

    test('a directory with an underscore is not part of the name', () {
      expect(problemsOf('lib/l10n_de/app_fr.arb', 'de'), hasLength(1));
      expect(problemsOf('lib/l10n_x/german.arb', 'de'), isEmpty);
    });

    test('a path with backslashes is read by its last part', () {
      expect(problemsOf(r'lib\l10n_de\app_fr.arb', 'de'), hasLength(1));
      expect(problemsOf(r'lib\l10n_x\german.arb', 'de'), isEmpty);
    });

    test('an entry that is not text is reported once, by the file', () {
      final result = checkArbFiles(template, [
        file('l10n/app_de.arb', '{"@@locale": 3, "t": "B"}'),
      ]);

      expect(result.problems, hasLength(1));
      expect(result.problems.single, contains('must be the locale'));
    });
  });

  group('two files of one locale', () {
    final template = file('l10n/app_en.arb', '{"@@locale": "en", "t": "A"}');

    test('the same entry in two files is one problem with both paths', () {
      final result = checkArbFiles(template, [
        file('l10n/app_de.arb', '{"@@locale": "de", "t": "B"}'),
        file('l10n/german.arb', '{"@@locale": "de", "t": "C"}'),
      ]);

      expect(result.problems, [
        'The locale `de` has 2 files: l10n/app_de.arb, l10n/german.arb. '
            'flutter gen-l10n takes one file for a locale.',
      ]);
    });

    test('an entry and the name of a file without one', () {
      final result = checkArbFiles(template, [
        file('l10n/app_de.arb', '{"t": "B"}'),
        file('l10n/german.arb', '{"@@locale": "de", "t": "C"}'),
      ]);

      expect(
        result.problems.single,
        contains('2 files: l10n/app_de.arb, l10n/german.arb.'),
      );
    });

    test('the template counts as a file', () {
      final result = checkArbFiles(template, [
        file('l10n/english.arb', '{"@@locale": "en", "t": "B"}'),
      ]);

      expect(
        result.problems.single,
        contains('`en` has 2 files: l10n/app_en.arb, l10n/english.arb.'),
      );
    });

    test('three files are named in one problem', () {
      final result = checkArbFiles(template, [
        file('l10n/a.arb', '{"@@locale": "de", "t": "B"}'),
        file('l10n/b.arb', '{"@@locale": "de", "t": "B"}'),
        file('l10n/c.arb', '{"@@locale": "DE", "t": "B"}'),
      ]);

      expect(
        result.problems.single,
        contains('`de` has 3 files: l10n/a.arb, l10n/b.arb, l10n/c.arb.'),
      );
    });

    test('a language and one of its regions are two locales', () {
      final result = checkArbFiles(template, [
        file('l10n/app_pt.arb', '{"@@locale": "pt", "t": "B"}'),
        file('l10n/app_pt_BR.arb', '{"@@locale": "pt_BR", "t": "B"}'),
        file('l10n/app_en_GB.arb', '{"t": "B"}'),
      ]);

      expect(result.problems, isEmpty);
    });

    test('files without an entry and without an underscore are left out', () {
      final result = checkArbFiles(file('l10n/en.arb', '{"t": "A"}'), [
        file('l10n/de.arb', '{"t": "B"}'),
        file('l10n/fr.arb', '{"t": "B"}'),
      ]);

      expect(result.problems, isEmpty);
    });

    test('a copied file gives the mismatch first, then the two files', () {
      final result = checkArbFiles(template, [
        file('l10n/app_de.arb', '{"@@locale": "de", "t": "B"}'),
        file('l10n/app_fr.arb', '{"@@locale": "de", "t": "B"}'),
      ]);

      expect(result.problems, hasLength(2));
      expect(result.problems.first, contains('l10n/app_fr.arb is `de`'));
      expect(
        result.problems.last,
        contains('2 files: l10n/app_de.arb, l10n/app_fr.arb.'),
      );
    });

    test('the problems stand in the report and fail the check', () {
      final result = checkArbFiles(template, [
        file('l10n/app_de.arb', '{"@@locale": "de", "t": "B"}'),
        file('l10n/app_fr.arb', '{"@@locale": "de", "t": "B"}'),
      ]);

      expect(result.passed, isFalse);
      expect(result.toMarkdown(), contains('Failed: 2 problems.'));
      expect(
        result.toMarkdown(),
        contains('- "@@locale" in l10n/app_fr.arb is `de`'),
      );
    });

    test('they come after the problems of the files themselves', () {
      final result = checkArbFiles(template, [
        file('l10n/app_fr.arb', '{"@@locale": "de", "t": 3}'),
      ]);

      expect(result.problems.first, startsWith('"t" in l10n/app_fr.arb'));
      expect(result.problems[1], startsWith('"@@locale" in '));
    });
  });
}
