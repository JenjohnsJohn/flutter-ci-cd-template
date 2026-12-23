import 'package:ci_tools/arb.dart';
import 'package:test/test.dart';

void main() {
  ArbFile file(String path, String json) => parseArbFile(json, path: path);

  group('parseArbFile', () {
    test('reads the messages in the order of the file', () {
      final parsed = file(
        'app_en.arb',
        '{"title": "Bookings", "cancel": "Cancel"}',
      );

      expect(parsed.path, 'app_en.arb');
      expect(parsed.problems, isEmpty);
      expect(parsed.messages.keys, ['title', 'cancel']);
      expect(parsed.messages['title'], 'Bookings');
    });

    test('entries that start with @ are not messages', () {
      final parsed = file(
        'app_en.arb',
        '{"@@locale": "en", "title": "Bookings", '
            '"@title": {"description": "Above the list"}}',
      );

      expect(parsed.messages.keys, ['title']);
      expect(parsed.problems, isEmpty);
    });

    test('a message that is not text is a problem of the file', () {
      final parsed = file(
        'app_de.arb',
        '{"title": 3, "cancel": null, "ok": "OK", "list": ["a"]}',
      );

      expect(parsed.messages.keys, ['ok']);
      expect(parsed.problems, [
        '"title" in app_de.arb is not text. A message is one text.',
        '"cancel" in app_de.arb is not text. A message is one text.',
        '"list" in app_de.arb is not text. A message is one text.',
      ]);
    });

    test('text that is not JSON is a FormatException with the path', () {
      expect(
        () => file('app_de.arb', '{"title": "Buchungen",}'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            startsWith('app_de.arb is not JSON: '),
          ),
        ),
      );
    });

    test('JSON that is not an object is a FormatException', () {
      expect(
        () => file('app_de.arb', '["title"]'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            startsWith('app_de.arb must be one JSON object'),
          ),
        ),
      );
    });
  });

  group('readPlaceholders', () {
    Set<String> names(String message, {bool useEscaping = false}) {
      final read = readPlaceholders(message, useEscaping: useEscaping);
      expect(read.error, isNull, reason: message);
      return read.names;
    }

    String? error(String message, {bool useEscaping = false}) =>
        readPlaceholders(message, useEscaping: useEscaping).error;

    test('text without braces has none', () {
      expect(names('Bookings'), isEmpty);
      expect(names(''), isEmpty);
    });

    test('plain placeholders, with and without spaces', () {
      expect(names('Hello {name}'), {'name'});
      expect(names('{first} and { second }'), {'first', 'second'});
      expect(names('{a}{a}{_b2}'), {'a', '_b2'});
    });

    test('a placeholder with a type, and with a type and a style', () {
      expect(names('Total: {total, number}'), {'total'});
      expect(names('On {day, date, yMMMd} at {time}'), {'day', 'time'});
    });

    test('a plural: its own name and the names inside its cases', () {
      expect(
        names(
          '{count, plural, =0{No seats} =1{One seat} other{{count} seats}}',
        ),
        {'count'},
      );
      expect(
        names('{count, plural, one{{name} has one} other{{name} has {count}}}'),
        {'count', 'name'},
      );
    });

    test('a select inside a plural, over several lines', () {
      expect(
        names('''
{count, plural,
  one{{gender, select, female{her seat} other{their seat}}}
  other{{count} seats for {name}}
}'''),
        {'count', 'gender', 'name'},
      );
    });

    test('text after a plural is read on', () {
      expect(names('{count, plural, other{{count} seats}} until {time}'), {
        'count',
        'time',
      });
    });

    test('a brace that is never closed', () {
      expect(error('Hello {name'), 'has a { that is never closed');
      expect(error('Hello {'), 'has a { that is never closed');
      expect(
        error('{count, plural, other{{count} seats}'),
        'has a { that is never closed',
      );
      expect(
        error('{count, plural, other{seats'),
        'has a { that is never closed',
      );
    });

    test('a closing brace without an opening one', () {
      expect(error('Hello name}'), 'has a } without a { before it');
      expect(
        error('{count, plural, other{seats}}}'),
        'has a } without a { before it',
      );
    });

    test('braces without a name', () {
      expect(error('Hello {}'), 'has a { without a name after it');
      expect(error('Hello { }'), 'has a { without a name after it');
      expect(
        error('Hello {first name}'),
        'has "first name" between braces, which is not a name',
      );
      expect(
        error('Hello {2nd}'),
        'has "2nd" between braces, which is not a name',
      );
      expect(error('{a{b}}'), 'has a { inside the braces of {a}');
    });

    test('without escaping a single quote is a character like any other', () {
      expect(names("It's {name}'s seat"), {'name'});
      expect(names("'{name}'"), {'name'});
    });

    test('with escaping, quoted braces are plain text', () {
      expect(names("Write '{name}' for {name}", useEscaping: true), {'name'});
      expect(names("'{' and '}'", useEscaping: true), isEmpty);
      expect(names("'{not closed", useEscaping: true), isEmpty);
    });

    test("with escaping, '' is one quote and a lone quote is text", () {
      expect(names("It''s {name}", useEscaping: true), {'name'});
      expect(names("It's {name}'s seat", useEscaping: true), {'name'});
      expect(names("''{name}''", useEscaping: true), {'name'});
    });
  });

  group('checkArbFiles', () {
    final template = file(
      'l10n/app_en.arb',
      '{"@@locale": "en", "title": "Bookings", '
          '"greeting": "Hello {name}", '
          '"@greeting": {"placeholders": {"name": {"type": "String"}}}, '
          '"seats": "{count, plural, =1{One seat} other{{count} seats}}"}',
    );

    test('translations with the same keys and placeholders pass', () {
      final result = checkArbFiles(template, [
        file(
          'l10n/app_de.arb',
          '{"@@locale": "de", "title": "Buchungen", '
              '"greeting": "Hallo {name}", '
              '"seats": "{count, plural, =1{Ein Platz} other{{count} Plätze}}"}',
        ),
      ]);

      expect(result.problems, isEmpty);
      expect(result.notes, isEmpty);
      expect(result.passed, isTrue);
      expect(result.template.messages, 3);
      expect(result.translations.single.messages, 3);
      expect(result.translations.single.untranslated, 0);
      expect(result.translations.single.leftOver, 0);
    });

    test('a template alone passes', () {
      final result = checkArbFiles(template, []);

      expect(result.passed, isTrue);
      expect(result.toMarkdown(), contains('Passed: 3 messages in 1 file.'));
    });

    test('messages without a translation are one problem per file', () {
      final result = checkArbFiles(template, [
        file('l10n/app_de.arb', '{"title": "Buchungen"}'),
        file('l10n/app_fr.arb', '{"title": "Réservations", "seats": ""}'),
      ]);

      expect(result.problems, [
        'l10n/app_de.arb has no text for 2 messages of l10n/app_en.arb: '
            '`greeting`, `seats`. The app shows the text of the template '
            'there.',
        'l10n/app_fr.arb has no text for 2 messages of l10n/app_en.arb: '
            '`greeting`, `seats`. The app shows the text of the template '
            'there.',
      ]);
      expect(result.translations[0].messages, 1);
      expect(result.translations[0].untranslated, 2);
      expect(result.translations[1].messages, 1);
      expect(result.translations[1].untranslated, 2);
    });

    test('with allowUntranslated they are notes', () {
      final result = checkArbFiles(template, [
        file(
          'l10n/app_de.arb',
          '{"title": "Buchungen", "greeting": "Hallo {name}"}',
        ),
      ], allowUntranslated: true);

      expect(result.passed, isTrue);
      expect(result.notes, [
        'l10n/app_de.arb has no text for 1 message of l10n/app_en.arb: '
            '`seats`. The app shows the text of the template there.',
      ]);
      expect(result.translations.single.untranslated, 1);
    });

    test('a message the template does not have', () {
      final result = checkArbFiles(template, [
        file(
          'l10n/app_de.arb',
          '{"title": "Buchungen", "greeting": "Hallo {name}", '
              '"seats": "{count} Plätze", "oldTitle": "Termine", '
              '"@oldTitle": {}}',
        ),
      ], allowUntranslated: true);

      expect(result.problems, [
        'l10n/app_de.arb has 1 message that l10n/app_en.arb does not have: '
            '`oldTitle`. Nothing in the app asks for it.',
      ]);
      expect(result.translations.single.leftOver, 1);
      expect(result.translations.single.messages, 3);
    });

    test('a placeholder the template message does not have', () {
      final result = checkArbFiles(template, [
        file(
          'l10n/app_de.arb',
          '{"title": "Buchungen von {user}", "greeting": "Hallo {nmae}", '
              '"seats": "{count, plural, other{{count} Plätze}}"}',
        ),
      ]);

      expect(result.problems, [
        '"title" in l10n/app_de.arb uses {user}, which the message in '
            'l10n/app_en.arb does not have.',
        '"greeting" in l10n/app_de.arb uses {nmae}, which the message in '
            'l10n/app_en.arb does not have (it has {name}).',
      ]);
      expect(result.notes, [
        '"greeting" in l10n/app_de.arb does not use {name}.',
      ]);
    });

    test('a placeholder that is left out is a note, not a problem', () {
      final result = checkArbFiles(template, [
        file(
          'l10n/app_de.arb',
          '{"title": "Buchungen", "greeting": "Willkommen", '
              '"seats": "{count, plural, =1{Ein Platz} other{{count} Plätze}}"}',
        ),
      ]);

      expect(result.passed, isTrue);
      expect(result.notes, [
        '"greeting" in l10n/app_de.arb does not use {name}.',
      ]);
    });

    test('braces that cannot be read, in a translation', () {
      final result = checkArbFiles(template, [
        file(
          'l10n/app_de.arb',
          '{"title": "Buchungen", "greeting": "Hallo {name", '
              '"seats": "{count, plural, other{{count} Plätze}}"}',
        ),
      ]);

      expect(result.problems, [
        '"greeting" in l10n/app_de.arb has a { that is never closed.',
      ]);
      expect(result.notes, isEmpty);
    });

    test('braces that cannot be read, in the template', () {
      final broken = file('l10n/app_en.arb', '{"greeting": "Hello {name"}');
      final result = checkArbFiles(broken, [
        file('l10n/app_de.arb', '{"greeting": "Hallo {name}"}'),
      ]);

      // The translation is not compared with a message that cannot be read.
      expect(result.problems, [
        '"greeting" in l10n/app_en.arb has a { that is never closed.',
      ]);
    });

    test('a message that is not text is reported once', () {
      final result = checkArbFiles(template, [
        file(
          'l10n/app_de.arb',
          '{"title": 1, "greeting": "Hallo {name}", '
              '"seats": "{count, plural, other{{count} Plätze}}"}',
        ),
      ]);

      expect(result.problems, [
        '"title" in l10n/app_de.arb is not text. A message is one text.',
      ]);
      expect(result.translations.single.untranslated, 0);
    });

    test('useEscaping reaches the reading of both sides', () {
      final quoted = file('l10n/app_en.arb', '{"hint": "Write \'{name}\'"}');
      final translation = file(
        'l10n/app_de.arb',
        '{"hint": "Schreibe \'{name}\'"}',
      );

      expect(
        checkArbFiles(quoted, [translation], useEscaping: true).notes,
        isEmpty,
      );
      expect(
        checkArbFiles(quoted, [
          file('l10n/app_de.arb', '{"hint": "Schreibe {name}"}'),
        ], useEscaping: true).problems,
        [
          '"hint" in l10n/app_de.arb uses {name}, which the message in '
              'l10n/app_en.arb does not have.',
        ],
      );
    });

    test('the report: verdict, table and notes, without message texts', () {
      final result = checkArbFiles(template, [
        file(
          'l10n/app_de.arb',
          '{"title": "Buchungen", "greeting": "Willkommen", "old": "Alt"}',
        ),
      ]);

      expect(result.toMarkdown(), '''
### Translations

Failed: 2 problems.

- l10n/app_de.arb has no text for 1 message of l10n/app_en.arb: `seats`. The app shows the text of the template there.
- l10n/app_de.arb has 1 message that l10n/app_en.arb does not have: `old`. Nothing in the app asks for it.

| File | Messages | Not translated | Not in the template |
| --- | ---: | ---: | ---: |
| `l10n/app_en.arb` (template) | 3 | | |
| `l10n/app_de.arb` | 2 | 1 | 1 |

Listed, and not counted as problems:

- "greeting" in l10n/app_de.arb does not use {name}.
''');
      expect(result.toMarkdown(), isNot(contains('Willkommen')));
    });
  });
}
