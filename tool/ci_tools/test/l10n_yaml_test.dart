import 'package:ci_tools/arb.dart';
import 'package:test/test.dart';

void main() {
  L10nOptions read(String text) => readL10nYaml(text, path: 'l10n.yaml');

  Matcher fails(String message) => throwsA(
    isA<FormatException>().having((e) => e.message, 'message', message),
  );

  test('reads the three options', () {
    final options = read(
      'arb-dir: assets/l10n\n'
      'template-arb-file: app_de.arb\n'
      'output-localization-file: app_localizations.dart\n'
      'use-escaping: true\n',
    );

    expect(options.arbDir, 'assets/l10n');
    expect(options.templateArbFile, 'app_de.arb');
    expect(options.useEscaping, isTrue);
  });

  test('an option that is not there is null', () {
    final options = read('output-class: L10n\n');

    expect(options.arbDir, isNull);
    expect(options.templateArbFile, isNull);
    expect(options.useEscaping, isNull);
  });

  test('an empty file sets nothing', () {
    expect(read('').arbDir, isNull);
    expect(read('\n\n').useEscaping, isNull);
  });

  test('use-escaping: false is false and not null', () {
    expect(read('use-escaping: false').useEscaping, isFalse);
  });

  test('quotes around a value are taken off', () {
    expect(read('arb-dir: "lib/my l10n"').arbDir, 'lib/my l10n');
    expect(
      read("template-arb-file: 'app_en.arb'").templateArbFile,
      'app_en.arb',
    );
    expect(read('arb-dir: "lib/l10n" # where they are').arbDir, 'lib/l10n');
  });

  test('a # inside quotes is part of the value', () {
    expect(read('arb-dir: "lib/#l10n"').arbDir, 'lib/#l10n');
  });

  test('a comment after a value is not part of it', () {
    expect(read('arb-dir: lib/l10n   # the files').arbDir, 'lib/l10n');
    expect(read('use-escaping: true # quotes').useEscaping, isTrue);
  });

  test('a # without a space before it is part of the value', () {
    expect(read('arb-dir: lib/l10n#2').arbDir, 'lib/l10n#2');
  });

  test('comment lines and Windows line ends are passed over', () {
    final options = read(
      '# arb-dir: old\r\n'
      'arb-dir: lib/l10n\r\n'
      '#use-escaping: true\r\n',
    );

    expect(options.arbDir, 'lib/l10n');
    expect(options.useEscaping, isNull);
  });

  test('space around the key and the value does not count', () {
    expect(read('arb-dir :   lib/l10n  ').arbDir, 'lib/l10n');
  });

  test('an indented line is the value of another key', () {
    final options = read(
      'header: |\n'
      '  arb-dir: not/this\n'
      'preferred-supported-locales:\n'
      '  - en\n'
      '\tuse-escaping: true\n'
      'arb-dir: lib/l10n\n',
    );

    expect(options.arbDir, 'lib/l10n');
    expect(options.useEscaping, isNull);
  });

  test('a key that only starts like one of the three is another key', () {
    final options = read('arb-dir-old: x\nmy-use-escaping: true\n');

    expect(options.arbDir, isNull);
    expect(options.useEscaping, isNull);
  });

  test('a key twice is refused', () {
    expect(
      () => read('arb-dir: a\narb-dir: b\n'),
      fails('l10n.yaml has arb-dir twice'),
    );
  });

  test('a key without a value on its line is refused', () {
    const message = 'l10n.yaml: arb-dir needs its value on the same line';
    expect(() => read('arb-dir:\n  lib/l10n\n'), fails(message));
    expect(() => read('arb-dir: # later\n'), fails(message));
    expect(() => read('arb-dir: ""\n'), fails(message));
    expect(() => read('arb-dir: |\n  lib\n'), fails(message));
    expect(() => read('arb-dir: [lib]\n'), fails(message));
    expect(() => read('arb-dir: "lib\n'), fails(message));
    expect(() => read('arb-dir: "lib" l10n\n'), fails(message));
  });

  test('use-escaping that is not true or false is refused', () {
    expect(
      () => read('use-escaping: yes\n'),
      fails('l10n.yaml: use-escaping must be true or false, not "yes"'),
    );
    expect(() => read('use-escaping: tRue\n'), throwsFormatException);
    expect(() => read('use-escaping: ""\n'), throwsFormatException);
  });

  test('True and FALSE are read as YAML reads them', () {
    expect(read('use-escaping: True').useEscaping, isTrue);
    expect(read('use-escaping: TRUE').useEscaping, isTrue);
    expect(read('use-escaping: False').useEscaping, isFalse);
    expect(read('use-escaping: FALSE').useEscaping, isFalse);
  });

  test('the message names the path that was given', () {
    expect(
      () => readL10nYaml('use-escaping: 1', path: 'app/l10n.yaml'),
      fails('app/l10n.yaml: use-escaping must be true or false, not "1"'),
    );
  });
}
