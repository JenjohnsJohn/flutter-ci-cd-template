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

  group('@ entries without a message', () {
    test('an @key entry whose message is not in the file is listed', () {
      final parsed = file(
        'app_en.arb',
        '{"@oldTitle": {"description": "Above the list"}, '
            '"title": "Bookings", "@title": {}, "@gone": {}}',
      );

      expect(parsed.withoutMessage, ['@oldTitle', '@gone']);
      expect(parsed.problems, isEmpty);
      expect(parsed.messages.keys, ['title']);
    });

    test('the entry may stand before its message', () {
      final parsed = file('app_en.arb', '{"@title": {}, "title": "Bookings"}');

      expect(parsed.withoutMessage, isEmpty);
    });

    test('entries of the file itself are not listed', () {
      final parsed = file(
        'app_en.arb',
        '{"@@locale": "en", "@@last_modified": "2026-12-01", "@@x": {}}',
      );

      expect(parsed.withoutMessage, isEmpty);
    });

    test('a message that is not text still has its entry', () {
      final parsed = file('app_en.arb', '{"count": 3, "@count": {}}');

      expect(parsed.withoutMessage, isEmpty);
      expect(parsed.problems, hasLength(1));
    });

    test('they are one note per file and do not fail the check', () {
      final result = checkArbFiles(
        file('l10n/app_en.arb', '{"title": "Bookings", "@oldTitle": {}}'),
        [
          file(
            'l10n/app_de.arb',
            '{"title": "Buchungen", "@a": {}, "@b": {}, "@title": {}}',
          ),
          file('l10n/app_fr.arb', '{"title": "Réservations"}'),
        ],
      );

      expect(result.passed, isTrue);
      expect(result.notes, [
        'l10n/app_en.arb describes 1 message it does not have: `@oldTitle`. '
            'It is usually what is left of a key that was renamed or removed.',
        'l10n/app_de.arb describes 2 messages it does not have: `@a`, `@b`. '
            'They are usually what is left of a key that was renamed or '
            'removed.',
      ]);
      expect(result.toMarkdown(), contains('Passed: 1 message in 3 files.'));
      expect(result.toMarkdown(), contains('- l10n/app_en.arb describes 1'));
    });

    test('an entry of a message that is not translated yet is listed', () {
      final result = checkArbFiles(
        file('app_en.arb', '{"title": "Bookings"}'),
        [file('app_de.arb', '{"@title": {}}')],
        allowUntranslated: true,
      );

      expect(result.passed, isTrue);
      expect(result.notes, hasLength(2));
      expect(result.notes.last, startsWith('app_de.arb describes 1 message'));
    });
  });

  group('a plural or a select without other', () {
    Map<String, String> withoutOther(
      String message, {
      bool useEscaping = false,
    }) {
      final read = readPlaceholders(message, useEscaping: useEscaping);
      expect(read.error, isNull, reason: message);
      return read.withoutOther;
    }

    test('with other there is nothing to report', () {
      expect(
        withoutOther('{count, plural, =0{None} one{One} other{{count}}}'),
        isEmpty,
      );
      expect(withoutOther('{kind, select, a{A} other{B}}'), isEmpty);
      expect(withoutOther('{n, selectordinal, one{#st} other{#th}}'), isEmpty);
      expect(withoutOther('Hello {name}, {total, number, compact}'), isEmpty);
      expect(withoutOther('Bookings'), isEmpty);
    });

    test('a plural, a select and an ordinal without it, by name', () {
      expect(withoutOther('{count, plural, =0{None} one{One seat}}'), {
        'count': 'plural',
      });
      expect(withoutOther('{kind, select, a{A} b{B}}'), {'kind': 'select'});
      expect(withoutOther('{n, selectordinal, one{#st} two{#nd}}'), {
        'n': 'selectordinal',
      });
    });

    test('other is found wherever it stands, and across lines', () {
      expect(withoutOther('{count, plural, other{{count}} one{One}}'), isEmpty);
      expect(
        withoutOther('{count, plural,\n  one{One seat}\n  other{{count}}\n}'),
        isEmpty,
      );
      expect(withoutOther('{count,plural,one{One}other{Many}}'), isEmpty);
      expect(withoutOther('{count,plural,other{Many}}'), isEmpty);
    });

    test('an offset before the first case is not a case', () {
      expect(
        withoutOther('{count, plural, offset:1 one{One more} other{More}}'),
        isEmpty,
      );
      expect(withoutOther('{count, plural, offset:1 other{More}}'), isEmpty);
      expect(withoutOther('{count, plural, offset:1 one{One more}}'), {
        'count': 'plural',
      });
    });

    test('the word other in the text of a case does not count', () {
      expect(withoutOther('{count, plural, one{One other seat}}'), {
        'count': 'plural',
      });
      expect(withoutOther('{count, plural, one{One} another{Many}}'), {
        'count': 'plural',
      });
    });

    test('a plural without any case', () {
      expect(withoutOther('{count, plural}'), {'count': 'plural'});
      expect(withoutOther('{count, plural, }'), {'count': 'plural'});
    });

    test('inside another plural: each one is judged alone', () {
      expect(
        withoutOther(
          '{count, plural, one{{kind, select, a{A}}} other{{count}}}',
        ),
        {'kind': 'select'},
      );
      expect(
        withoutOther('{count, plural, one{{kind, select, a{A} other{B}}}}'),
        {'count': 'plural'},
      );
      expect(
        withoutOther('{count, plural, one{{kind, select, a{A}}}}').keys,
        unorderedEquals(['count', 'kind']),
      );
    });

    test('a type without cases is left alone', () {
      expect(withoutOther('{day, date, yMMMd}'), isEmpty);
      expect(withoutOther('{total, number}'), isEmpty);
    });

    test('the names are still read', () {
      final read = readPlaceholders('{count, plural, one{{name} has one}}');

      expect(read.names, {'count', 'name'});
      expect(read.withoutOther, {'count': 'plural'});
    });

    test('with escaping, a quoted brace does not open a case', () {
      expect(
        withoutOther(
          "{count, plural, one{One '{'other'}'}}",
          useEscaping: true,
        ),
        {'count': 'plural'},
      );
    });

    test('a message that cannot be read reports its braces only', () {
      final read = readPlaceholders('{count, plural, one{One}');

      expect(read.error, isNotNull);
      expect(read.withoutOther, isEmpty);
    });

    test('in a translation it fails the check', () {
      final result = checkArbFiles(
        file(
          'l10n/app_en.arb',
          '{"seats": "{count, plural, one{One seat} other{{count} seats}}"}',
        ),
        [
          file(
            'l10n/app_de.arb',
            '{"seats": "{count, plural, one{Ein Platz} few{{count} Plätze}}"}',
          ),
        ],
      );

      expect(result.passed, isFalse);
      expect(result.problems, [
        '"seats" in l10n/app_de.arb has a plural on {count} without the case '
            '`other`, the text for every value that the other cases do not '
            'name.',
      ]);
      expect(result.notes, isEmpty);
      expect(result.translations.single.messages, 1);
    });

    test('in the template it fails the check, once', () {
      final result = checkArbFiles(
        file('l10n/app_en.arb', '{"who": "{kind, select, guest{Guest}}"}'),
        [
          file(
            'l10n/app_de.arb',
            '{"who": "{kind, select, guest{Gast} other{Mitglied}}"}',
          ),
        ],
      );

      expect(result.problems, [
        '"who" in l10n/app_en.arb has a select on {kind} without the case '
            '`other`, the text for every value that the other cases do not '
            'name.',
      ]);
    });

    test('the placeholders of such a message are compared all the same', () {
      final result = checkArbFiles(
        file(
          'app_en.arb',
          '{"seats": "{count, plural, one{One} other{{count}}}"}',
        ),
        [file('app_de.arb', '{"seats": "{anzahl, plural, one{Einer}}"}')],
      );

      expect(result.problems, hasLength(2));
      expect(result.problems.first, contains('plural on {anzahl} without'));
      expect(result.problems.last, contains('uses {anzahl}'));
      expect(result.notes.single, contains('does not use {count}'));
    });

    test('a message the template does not have is not read for it', () {
      final result =
          checkArbFiles(file('app_en.arb', '{"title": "Bookings"}'), [
            file(
              'app_de.arb',
              '{"title": "Buchungen", "old": "{n, plural, one{Eins}}"}',
            ),
          ]);

      expect(result.problems.single, contains('does not have: `old`'));
    });
  });

  group('placeholders an @ entry describes', () {
    const entry =
        '"@greeting": {"placeholders": {"name": {"type": "String"}, '
        '"day": {}}}';

    test('they are read by the key of the message', () {
      final parsed = file(
        'app_en.arb',
        '{"greeting": "Hello {name}", $entry, "title": "Bookings", '
            '"@title": {"description": "Above the list"}}',
      );

      expect(parsed.described, {
        'greeting': {'name', 'day'},
      });
    });

    test('an entry without placeholders, or with none, is not in the map', () {
      final parsed = file(
        'app_en.arb',
        '{"a": "A", "@a": {"placeholders": {}}, "b": "B", "@b": {}, '
            '"c": "C", "@c": "text", "d": "D", "@d": {"placeholders": 3}}',
      );

      expect(parsed.described, isEmpty);
      expect(parsed.problems, isEmpty);
    });

    test('an entry without its message describes nothing', () {
      final parsed = file('app_en.arb', '{$entry}');

      expect(parsed.described, isEmpty);
      expect(parsed.withoutMessage, ['@greeting']);
    });

    test('one the message does not use is a note, in the template', () {
      final result = checkArbFiles(
        file('l10n/app_en.arb', '{"greeting": "Hello {name}", $entry}'),
        [file('l10n/app_de.arb', '{"greeting": "Hallo {name}"}')],
      );

      expect(result.passed, isTrue);
      expect(result.notes, [
        '"@greeting" in l10n/app_en.arb describes {day}, which the message '
            'does not use.',
      ]);
    });

    test('several are named in the order of the alphabet', () {
      final result = checkArbFiles(
        file(
          'app_en.arb',
          '{"hi": "Hello", "@hi": {"placeholders": {"b": {}, "a": {}}}}',
        ),
        [],
      );

      expect(result.notes.single, contains('describes {a}, {b}, which'));
    });

    test('all of them used: nothing to say', () {
      final result = checkArbFiles(
        file(
          'app_en.arb',
          '{"greeting": "{day, select, mon{Hi {name}} other{Hello}}", $entry}',
        ),
        [],
      );

      expect(result.notes, isEmpty);
    });

    test('a translation is judged by its own entry and its own text', () {
      final result = checkArbFiles(
        file('app_en.arb', '{"greeting": "Hello {name} on {day}", $entry}'),
        [
          file('app_de.arb', '{"greeting": "Hallo {name}", $entry}'),
          file('app_fr.arb', '{"greeting": "Bonjour {name}"}'),
        ],
      );

      expect(result.passed, isTrue);
      expect(result.notes, [
        '"@greeting" in app_de.arb describes {day}, which the message does '
            'not use.',
        '"greeting" in app_de.arb does not use {day}.',
        '"greeting" in app_fr.arb does not use {day}.',
      ]);
    });

    test('a message that cannot be read reports its braces only', () {
      final result = checkArbFiles(
        file('app_en.arb', '{"greeting": "Hello {name", $entry}'),
        [],
      );

      expect(result.problems, hasLength(1));
      expect(result.notes, isEmpty);
    });

    test('with escaping, a quoted placeholder is not used', () {
      const files = '{"greeting": "Hello \'{day}\' {name}", $entry}';

      expect(checkArbFiles(file('app_en.arb', files), []).notes, isEmpty);
      expect(
        checkArbFiles(file('app_en.arb', files), [], useEscaping: true).notes,
        hasLength(1),
      );
    });
  });

  group('placeholders an @ entry leaves out', () {
    const entry = '"@seats": {"placeholders": {"count": {"type": "int"}}}';

    test('one the message uses and the entry does not describe is a note', () {
      final result = checkArbFiles(
        file('l10n/app_en.arb', '{"seats": "{count} seats in {room}", $entry}'),
        [],
      );

      expect(result.passed, isTrue);
      expect(result.notes, [
        '"@seats" in l10n/app_en.arb does not describe {room}, which the '
            'message uses.',
      ]);
    });

    test('several are named in the order of the alphabet', () {
      final result = checkArbFiles(
        file('app_en.arb', '{"seats": "{room}: {count} of {all}", $entry}'),
        [],
      );

      expect(
        result.notes.single,
        contains('not describe {all}, {room}, which'),
      );
    });

    test('one inside the case of a plural counts as used', () {
      final result = checkArbFiles(
        file(
          'app_en.arb',
          '{"seats": "{count, plural, one{One seat in {room}} '
              'other{{count} seats}}", $entry}',
        ),
        [],
      );

      expect(result.notes.single, contains('does not describe {room}'));
    });

    test('an entry that describes no placeholder is left alone', () {
      final result = checkArbFiles(
        file(
          'app_en.arb',
          '{"a": "{x}", "@a": {"description": "A"}, '
              '"b": "{x}", "@b": {"placeholders": {}}, "c": "{x}"}',
        ),
        [],
      );

      expect(result.notes, isEmpty);
    });

    test('an entry can do both: the unused one is named first', () {
      final result = checkArbFiles(
        file('app_en.arb', '{"seats": "Seats in {room}", $entry}'),
        [],
      );

      expect(result.notes, [
        '"@seats" in app_en.arb describes {count}, which the message does '
            'not use.',
        '"@seats" in app_en.arb does not describe {room}, which the message '
            'uses.',
      ]);
    });

    test('a translation is judged by its own entry', () {
      final result = checkArbFiles(
        file(
          'app_en.arb',
          '{"seats": "{count} seats in {room}", "@seats": {"placeholders": '
              '{"count": {}, "room": {}}}}',
        ),
        [
          file('app_de.arb', '{"seats": "{count} Plätze in {room}", $entry}'),
          file('app_fr.arb', '{"seats": "{count} places, {room}"}'),
        ],
      );

      expect(result.passed, isTrue);
      expect(result.notes, [
        '"@seats" in app_de.arb does not describe {room}, which the message '
            'uses.',
      ]);
    });

    test('it does not fail the check and stands in the report', () {
      final result = checkArbFiles(
        file('app_en.arb', '{"seats": "{count} seats in {room}", $entry}'),
        [file('app_de.arb', '{"seats": "{count} Plätze in {room}"}')],
      );

      expect(result.passed, isTrue);
      expect(
        result.toMarkdown(),
        contains('- "@seats" in app_en.arb does not describe {room}, which'),
      );
    });

    test('a message that cannot be read reports its braces only', () {
      final result = checkArbFiles(
        file('app_en.arb', '{"seats": "{count} seats in {room", $entry}'),
        [],
      );

      expect(result.problems, hasLength(1));
      expect(result.notes, isEmpty);
    });

    test('with escaping, a quoted placeholder is not one the message uses', () {
      const files = '{"seats": "{count} seats in \'{room}\'", $entry}';

      expect(checkArbFiles(file('app_en.arb', files), []).notes, hasLength(1));
      expect(
        checkArbFiles(file('app_en.arb', files), [], useEscaping: true).notes,
        isEmpty,
      );
    });
  });
}
