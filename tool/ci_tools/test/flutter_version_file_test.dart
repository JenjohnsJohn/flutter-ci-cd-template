import 'dart:io';

import 'package:ci_tools/flutter.dart';
import 'package:test/test.dart';

Matcher throwsFormat(Object message) => throwsA(
  isA<FormatException>().having((error) => error.message, 'message', message),
);

void main() {
  group('parseFlutterVersionFile', () {
    test('reads the one line of the file', () {
      expect(parseFlutterVersionFile('3.50.3\n'), '3.50.3');
      expect(parseFlutterVersionFile('3.50.3'), '3.50.3');
    });

    test('ignores space and line ends around the version', () {
      expect(parseFlutterVersionFile('3.50.3\r\n'), '3.50.3');
      expect(parseFlutterVersionFile('  3.50.3 \t\n\n'), '3.50.3');
    });

    test('accepts a prerelease and a build suffix', () {
      expect(parseFlutterVersionFile('3.52.0-0.2.pre\n'), '3.52.0-0.2.pre');
      expect(parseFlutterVersionFile('1.12.13+hotfix.8'), '1.12.13+hotfix.8');
    });

    test('throws for an empty file and says what to write', () {
      const message =
          '.flutter-version is empty. Write one line with the Flutter '
          'version, for example 3.50.3';
      expect(() => parseFlutterVersionFile(''), throwsFormat(message));
      expect(() => parseFlutterVersionFile(' \n\n'), throwsFormat(message));
    });

    test('throws for a leading v and shows the version without it', () {
      expect(
        () => parseFlutterVersionFile('v3.50.3\n'),
        throwsFormat(
          '.flutter-version says "v3.50.3". '
          'Write the version without the v: 3.50.3',
        ),
      );
      expect(
        () => parseFlutterVersionFile('V3.50.3'),
        throwsFormat(endsWith('without the v: 3.50.3')),
      );
    });

    test('throws for more than one line', () {
      for (final contents in ['3.50.3\n3.50.2\n', '3.50.3\r3.50.2', 'a\n\nb']) {
        expect(
          () => parseFlutterVersionFile(contents),
          throwsFormat(startsWith('.flutter-version has more than one line.')),
        );
      }
    });

    test('throws for anything that is not a version', () {
      for (final contents in [
        'stable',
        '3.50',
        '3.50.3.1',
        '3.x',
        '3.50.3 # pinned',
        'version: 3.50.3',
        'v',
        '3.50.3-',
      ]) {
        expect(
          () => parseFlutterVersionFile(contents),
          throwsFormat(
            '.flutter-version says "$contents", '
            'which is not a Flutter version such as 3.50.3',
          ),
          reason: contents,
        );
      }
    });

    test('names the file it was given', () {
      expect(
        () => parseFlutterVersionFile('', path: 'app/.flutter-version'),
        throwsFormat(startsWith('app/.flutter-version is empty.')),
      );
    });
  });

  group('readFlutterVersionFile', () {
    late Directory temp;

    setUp(() => temp = Directory.systemTemp.createTempSync('version_file_'));
    tearDown(() => temp.deleteSync(recursive: true));

    test('reads the version from a file', () {
      final path = '${temp.path}/.flutter-version';
      File(path).writeAsStringSync('3.50.3\n');

      expect(readFlutterVersionFile(path), '3.50.3');
    });

    test('throws for a missing file and says how to create it', () {
      final path = '${temp.path}/.flutter-version';

      expect(
        () => readFlutterVersionFile(path),
        throwsFormat(
          '$path does not exist. Create it with one line, '
          'the Flutter version, for example 3.50.3',
        ),
      );
    });

    test('throws for a directory', () {
      expect(() => readFlutterVersionFile(temp.path), throwsFormatException);
    });

    test('names the file in the message of a wrong version', () {
      final path = '${temp.path}/pinned.txt';
      File(path).writeAsStringSync('v3.50.3\n');

      expect(
        () => readFlutterVersionFile(path),
        throwsFormat(startsWith('$path says "v3.50.3".')),
      );
    });

    test('the default is .flutter-version in the current directory', () {
      expect(defaultFlutterVersionFile, '.flutter-version');
    });
  });
}
