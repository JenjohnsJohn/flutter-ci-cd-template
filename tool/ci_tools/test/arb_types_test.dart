import 'package:ci_tools/arb.dart';
import 'package:test/test.dart';

ArbFile file(String path, String text) => parseArbFile(text, path: path);

/// A template with the one message `m` and the type [type] for `{n}`.
ArbFile template(String message, String? type, {String name = 'n'}) => file(
  'app_en.arb',
  '{"m": "$message", "@m": {"placeholders": '
      '{"$name": {${type == null ? '' : '"type": "$type"'}}}}}',
);

const plural = '{n, plural, one{One} other{{n} seats}}';
const select = '{n, select, a{A} other{B}}';

void main() {
  group('parseArbFile reads the types of the placeholders', () {
    test('by message and placeholder', () {
      final parsed = file(
        'app_en.arb',
        '{"m": "{a} {b}", "@m": {"placeholders": '
            '{"a": {"type": "int"}, "b": {"type": "DateTime"}}}}',
      );

      expect(parsed.types, {
        'm': {'a': 'int', 'b': 'DateTime'},
      });
    });

    test('a placeholder without a type is not in the map', () {
      final parsed = file(
        'app_en.arb',
        '{"m": "{a} {b}", "@m": {"placeholders": '
            '{"a": {}, "b": {"type": "int"}}}, '
            '"k": "{c}", "@k": {"placeholders": {"c": {"example": "x"}}}}',
      );

      expect(parsed.types, {
        'm': {'b': 'int'},
      });
    });

    test('a type that is not a text is left out', () {
      for (final value in ['3', 'null', 'true', '["int"]', '{"x": 1}']) {
        final parsed = file(
          'app_en.arb',
          '{"m": "{a}", "@m": {"placeholders": {"a": {"type": $value}}}}',
        );

        expect(parsed.types, isEmpty, reason: value);
        expect(parsed.problems, isEmpty, reason: value);
      }
    });

    test('a placeholder that is not described by an object is left out', () {
      final parsed = file(
        'app_en.arb',
        '{"m": "{a}", "@m": {"placeholders": {"a": "int"}}}',
      );

      expect(parsed.types, isEmpty);
      expect(parsed.described, {
        'm': {'a'},
      });
    });

    test('an entry without a message gives no types', () {
      final parsed = file(
        'app_en.arb',
        '{"@gone": {"placeholders": {"a": {"type": "int"}}}}',
      );

      expect(parsed.types, isEmpty);
    });

    test('a file without entries has none', () {
      expect(file('app_en.arb', '{"m": "A"}').types, isEmpty);
    });
  });

  group('readPlaceholders says how a placeholder is used', () {
    test('a plural, a select, a date and a time', () {
      expect(readPlaceholders(plural).uses, {
        'n': {'plural'},
      });
      expect(readPlaceholders(select).uses, {
        'n': {'select'},
      });
      expect(readPlaceholders('On {day, date, ::yMd}').uses, {
        'day': {'date'},
      });
      expect(readPlaceholders('At {t, time, ::Hm}').uses, {
        't': {'date'},
      });
    });

    test('a placeholder that is only shown has no use', () {
      final read = readPlaceholders('{a} and {b, number} and {c, number, x}');

      expect(read.names, {'a', 'b', 'c'});
      expect(read.uses, isEmpty);
    });

    test('a selectordinal is not a use', () {
      final read = readPlaceholders('{n, selectordinal, one{#st} other{#th}}');

      expect(read.uses, isEmpty);
    });

    test('inside the case of another one', () {
      final read = readPlaceholders(
        '{who, select, me{{n, plural, one{I have one} other{I have {n}}}} '
        'other{{day, date, ::yMd}}}',
      );

      expect(read.uses, {
        'who': {'select'},
        'n': {'plural'},
        'day': {'date'},
      });
    });

    test('two uses of one name are both there', () {
      final read = readPlaceholders('$plural $select {n}');

      expect(read.uses, {
        'n': {'plural', 'select'},
      });
    });

    test('space around the word does not matter', () {
      expect(readPlaceholders('{n ,  plural  , other{x}}').uses, {
        'n': {'plural'},
      });
    });

    test('the word is taken as written, in lower case only', () {
      expect(readPlaceholders('{n, Plural, other{x}}').uses, isEmpty);
    });

    test('a message that cannot be read has none', () {
      expect(readPlaceholders('{n, plural, other{x}').uses, isEmpty);
    });

    test('with escaping, a quoted plural is text', () {
      final read = readPlaceholders(
        "'{n, plural, other{x}}' {m, select, other{y}}",
        useEscaping: true,
      );

      expect(read.uses, {
        'm': {'select'},
      });
    });
  });

  group('a type that does not fit the use, in the template', () {
    test('a plural on a String', () {
      final result = checkArbFiles(template(plural, 'String'), []);

      expect(result.passed, isFalse);
      expect(result.problems, [
        '"m" in app_en.arb has a plural on {n}, and "@m" in app_en.arb gives '
            '{n} the type `String`. flutter gen-l10n stops for a plural on '
            'anything but `num` or `int`.',
      ]);
    });

    test('a plural on num and on int passes', () {
      for (final type in ['num', 'int']) {
        final result = checkArbFiles(template(plural, type), []);

        expect(result.problems, isEmpty, reason: type);
      }
    });

    test('a plural on double, Object, dynamic and int? fails', () {
      for (final type in ['double', 'Object', 'dynamic', 'int?', 'Num']) {
        final result = checkArbFiles(template(plural, type), []);

        expect(result.problems, hasLength(1), reason: type);
        expect(result.problems.single, contains('the type `$type`'));
      }
    });

    test('a select on an int', () {
      final result = checkArbFiles(template(select, 'int'), []);

      expect(result.problems, [
        '"m" in app_en.arb has a select on {n}, and "@m" in app_en.arb gives '
            '{n} the type `int`. flutter gen-l10n stops for a select on '
            'anything but `String`.',
      ]);
    });

    test('a select on a String passes, on an enum type it fails', () {
      expect(checkArbFiles(template(select, 'String'), []).passed, isTrue);
      expect(checkArbFiles(template(select, 'Gender'), []).passed, isFalse);
    });

    test('a date on a String', () {
      final result = checkArbFiles(
        template('On {n, date, ::yMd}', 'String'),
        [],
      );

      expect(result.problems, [
        '"m" in app_en.arb formats a date or a time with {n}, and "@m" in '
            'app_en.arb gives {n} the type `String`. flutter gen-l10n stops '
            'for a date or a time on anything but `DateTime`.',
      ]);
    });

    test('a time on an int fails, a date and a time on DateTime pass', () {
      expect(
        checkArbFiles(template('{n, time, ::Hm}', 'int'), []).passed,
        isFalse,
      );
      expect(
        checkArbFiles(template('{n, time, ::Hm}', 'DateTime'), []).passed,
        isTrue,
      );
      expect(
        checkArbFiles(template('{n, date, ::yMd}', 'DateTime'), []).passed,
        isTrue,
      );
    });

    test('no type passes: gen-l10n picks the one that fits', () {
      for (final message in [plural, select, 'On {n, date, ::yMd}']) {
        final result = checkArbFiles(template(message, null), []);

        expect(result.problems, isEmpty, reason: message);
      }
    });

    test('no entry at all passes', () {
      final result = checkArbFiles(file('app_en.arb', '{"m": "$plural"}'), []);

      expect(result.problems, isEmpty);
    });

    test('a placeholder that is only shown may have any type', () {
      for (final type in ['String', 'int', 'double', 'DateTime', 'Object']) {
        final result = checkArbFiles(template('Hello {n}', type), []);

        expect(result.problems, isEmpty, reason: type);
      }
    });

    test('a number format is not a plural', () {
      final result = checkArbFiles(template('{n, number}', 'double'), []);

      expect(result.problems, isEmpty);
    });

    test('a selectordinal is not judged', () {
      final result = checkArbFiles(
        template('{n, selectordinal, one{#st} other{#th}}', 'String'),
        [],
      );

      expect(result.problems, isEmpty);
    });

    test('the type of another placeholder does not count', () {
      final result = checkArbFiles(
        file(
          'app_en.arb',
          '{"m": "{who}: $plural", "@m": {"placeholders": '
              '{"who": {"type": "String"}, "n": {"type": "int"}}}}',
        ),
        [],
      );

      expect(result.problems, isEmpty);
    });

    test('the type of the same name in another message does not count', () {
      final result = checkArbFiles(
        file(
          'app_en.arb',
          '{"m": "$plural", "k": "Hello {n}", '
              '"@k": {"placeholders": {"n": {"type": "String"}}}}',
        ),
        [],
      );

      expect(result.problems, isEmpty);
    });

    test('one problem for a plural that stands twice in a message', () {
      final result = checkArbFiles(template('$plural / $plural', 'String'), []);

      expect(result.problems, hasLength(1));
    });

    test('a plural inside a select: each placeholder with its own type', () {
      final result = checkArbFiles(
        file(
          'app_en.arb',
          '{"m": "{who, select, me{{n, plural, other{x}}} other{y}}", '
              '"@m": {"placeholders": '
              '{"who": {"type": "int"}, "n": {"type": "String"}}}}',
        ),
        [],
      );

      expect(result.problems, hasLength(2));
      expect(result.problems[0], contains('has a select on {who}'));
      expect(result.problems[1], contains('has a plural on {n}'));
    });

    test('messages are reported in the order of the template', () {
      final result = checkArbFiles(
        file(
          'app_en.arb',
          '{"b": "$plural", "@b": {"placeholders": {"n": {"type": "String"}}}, '
              '"a": "$select", "@a": {"placeholders": {"n": {"type": "int"}}}}',
        ),
        [],
      );

      expect(result.problems.map((problem) => problem.split(' ').first), [
        '"b"',
        '"a"',
      ]);
    });

    test('a message that cannot be read is reported once, for its braces', () {
      final result = checkArbFiles(
        template('{n, plural, other{x}', 'String'),
        [],
      );

      expect(result.problems, hasLength(1));
      expect(result.problems.single, contains('never closed'));
    });

    test('with escaping, a quoted plural is not judged', () {
      final quoted = template("'{n, plural, other{x}}' {n}", 'String');

      expect(checkArbFiles(quoted, [], useEscaping: true).problems, isEmpty);
    });
  });

  group('a type that does not fit the use, in a translation', () {
    final shown = template('{n} seats', 'String');

    test('the translation has the plural, the template gives the type', () {
      final result = checkArbFiles(shown, [
        file('app_de.arb', '{"m": "{n, plural, other{{n} Plätze}}"}'),
      ]);

      expect(result.problems, [
        '"m" in app_de.arb has a plural on {n}, and "@m" in app_en.arb gives '
            '{n} the type `String`. flutter gen-l10n stops for a plural on '
            'anything but `num` or `int`.',
      ]);
    });

    test('one problem when template and translation both have it', () {
      final result = checkArbFiles(template(plural, 'String'), [
        file('app_de.arb', '{"m": "{n, plural, other{{n} Plätze}}"}'),
        file('app_fr.arb', '{"m": "{n, plural, other{{n} places}}"}'),
      ]);

      expect(result.problems, hasLength(1));
      expect(result.problems.single, startsWith('"m" in app_en.arb has'));
    });

    test('one problem for two translations, with the first of them', () {
      final result = checkArbFiles(shown, [
        file('app_de.arb', '{"m": "{n, plural, other{{n} Plätze}}"}'),
        file('app_fr.arb', '{"m": "{n, plural, other{{n} places}}"}'),
      ]);

      expect(result.problems, hasLength(1));
      expect(result.problems.single, startsWith('"m" in app_de.arb has'));
    });

    test('a translation that describes the placeholder is judged by its '
        'own entry', () {
      final result = checkArbFiles(template('{n} seats', 'int'), [
        file(
          'app_de.arb',
          '{"m": "{n, plural, other{{n} Plätze}}", '
              '"@m": {"placeholders": {"n": {"type": "String"}}}}',
        ),
      ]);

      expect(result.problems, [
        '"m" in app_de.arb has a plural on {n}, and "@m" in app_de.arb gives '
            '{n} the type `String`. flutter gen-l10n stops for a plural on '
            'anything but `num` or `int`.',
      ]);
    });

    test('the entry of the template comes before the one of a '
        'translation', () {
      final result = checkArbFiles(template(plural, 'String'), [
        file(
          'app_de.arb',
          '{"m": "{n, plural, other{{n} Plätze}}", '
              '"@m": {"placeholders": {"n": {"type": "double"}}}}',
        ),
      ]);

      expect(result.problems, hasLength(2));
      expect(result.problems[0], contains('"@m" in app_en.arb gives'));
      expect(result.problems[1], contains('"@m" in app_de.arb gives'));
    });

    test('its own entry without a type passes, whatever the template '
        'says', () {
      final result = checkArbFiles(shown, [
        file(
          'app_de.arb',
          '{"m": "{n, plural, other{{n} Plätze}}", '
              '"@m": {"placeholders": {"n": {}}}}',
        ),
      ]);

      expect(result.problems, isEmpty);
    });

    test('its own entry about another placeholder does not count', () {
      final result = checkArbFiles(
        file(
          'app_en.arb',
          '{"m": "{who} {n}", "@m": {"placeholders": '
              '{"who": {}, "n": {"type": "String"}}}}',
        ),
        [
          file(
            'app_de.arb',
            '{"m": "{who} {n, plural, other{x}}", '
                '"@m": {"placeholders": {"who": {"type": "String"}}}}',
          ),
        ],
      );

      expect(result.problems, hasLength(1));
      expect(result.problems.single, contains('"@m" in app_en.arb gives'));
    });

    test('a message the template does not have is not judged', () {
      final result = checkArbFiles(file('app_en.arb', '{"t": "A"}'), [
        file(
          'app_de.arb',
          '{"t": "A", "old": "$plural", '
              '"@old": {"placeholders": {"n": {"type": "String"}}}}',
        ),
      ]);

      expect(result.problems, hasLength(1));
      expect(result.problems.single, contains('does not have: `old`'));
    });

    test('an empty translation is not judged', () {
      final result = checkArbFiles(shown, [
        file('app_de.arb', '{"m": ""}'),
      ], allowUntranslated: true);

      expect(result.problems, isEmpty);
    });

    test('the problem comes after the other problems', () {
      final result = checkArbFiles(shown, [
        file('app_de.arb', '{"m": "{n, plural, other{x}}", "old": "A"}'),
      ]);

      expect(result.problems, hasLength(2));
      expect(result.problems.first, contains('does not have: `old`'));
      expect(result.problems.last, contains('has a plural on {n}'));
    });
  });

  group('a placeholder with two uses', () {
    test('a plural and a select in one message', () {
      final result = checkArbFiles(
        file('app_en.arb', '{"m": "$plural $select"}'),
        [],
      );

      expect(result.problems, [
        '{n} of "m" is used in a plural (app_en.arb) and in a select '
            '(app_en.arb). flutter gen-l10n stops for a placeholder with '
            'more than one of these uses.',
      ]);
    });

    test('a plural in the template and a select in a translation', () {
      final result = checkArbFiles(file('app_en.arb', '{"m": "$plural"}'), [
        file('app_de.arb', '{"m": "$select"}'),
      ]);

      expect(result.problems, [
        '{n} of "m" is used in a plural (app_en.arb) and in a select '
            '(app_de.arb). flutter gen-l10n stops for a placeholder with '
            'more than one of these uses.',
      ]);
    });

    test('a select and a date', () {
      final result = checkArbFiles(
        file('app_en.arb', '{"m": "$select {n, date, ::yMd}"}'),
        [],
      );

      expect(result.problems, hasLength(1));
      expect(
        result.problems.single,
        contains('in a select (app_en.arb) and in a date or a time'),
      );
    });

    test('it is one problem, and the type is not judged on top', () {
      final result = checkArbFiles(template('$plural $select', 'DateTime'), []);

      expect(result.problems, hasLength(1));
      expect(result.problems.single, startsWith('{n} of "m" is used in'));
    });

    test('a date and a time are one use', () {
      final result = checkArbFiles(
        template('{n, date, ::yMd} {n, time, ::Hm}', 'DateTime'),
        [],
      );

      expect(result.problems, isEmpty);
    });

    test('a plural and the plain placeholder are one use', () {
      final result = checkArbFiles(template('$plural {n}', 'int'), []);

      expect(result.problems, isEmpty);
    });

    test('two translations that agree with each other and not with the '
        'template', () {
      final result = checkArbFiles(file('app_en.arb', '{"m": "$plural"}'), [
        file('app_de.arb', '{"m": "$select"}'),
        file('app_fr.arb', '{"m": "$select"}'),
      ]);

      expect(result.problems, hasLength(1));
      expect(result.problems.single, contains('a select (app_de.arb)'));
    });

    test('a translation with its own entry is on its own', () {
      final result = checkArbFiles(file('app_en.arb', '{"m": "$plural"}'), [
        file(
          'app_de.arb',
          '{"m": "$select", "@m": {"placeholders": {"n": {}}}}',
        ),
      ]);

      expect(result.problems, isEmpty);
    });

    test('the same name in two messages is two placeholders', () {
      final result = checkArbFiles(
        file('app_en.arb', '{"m": "$plural", "k": "$select"}'),
        [],
      );

      expect(result.problems, isEmpty);
    });
  });

  test('the report puts the problem into the list', () {
    final report = checkArbFiles(template(plural, 'String'), []).toMarkdown();

    expect(report, contains('Failed: 1 problem.'));
    expect(report, contains('- "m" in app_en.arb has a plural on {n}, and'));
  });
}
