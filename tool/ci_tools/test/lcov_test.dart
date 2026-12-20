import 'package:ci_tools/coverage.dart';
import 'package:test/test.dart';

void main() {
  group('parseLcov', () {
    test('counts the lines of each file', () {
      final files = parseLcov('''
SF:lib/a.dart
DA:1,1
DA:2,0
DA:3,4
LF:3
LH:2
end_of_record
SF:lib/b.dart
DA:10,0
end_of_record
''');

      expect(files, hasLength(2));
      expect(files[0].path, 'lib/a.dart');
      expect(files[0].found, 3);
      expect(files[0].hit, 2);
      expect(files[0].missed, 1);
      expect(files[0].percent, closeTo(66.67, 0.01));
      expect(files[1].found, 1);
      expect(files[1].hit, 0);
    });

    test('counts a file once when it appears in several records', () {
      final files = parseLcov('''
SF:lib/a.dart
DA:1,1
DA:2,0
end_of_record
SF:lib/a.dart
DA:1,0
DA:2,3
DA:3,0
end_of_record
''');

      expect(files, hasLength(1));
      expect(files.single.found, 3);
      expect(files.single.hit, 2);
    });

    test('does not trust LF and LH', () {
      final files = parseLcov('SF:a.dart\nDA:1,1\nLF:50\nLH:0\nend_of_record');

      expect(files.single.found, 1);
      expect(files.single.hit, 1);
    });

    test('reads Windows line ends, backslashes and checksums', () {
      final files = parseLcov(
        'SF:lib\\src\\a.dart\r\nDA:1,2,abc123\r\nend_of_record\r\n',
      );

      expect(files.single.path, 'lib/src/a.dart');
      expect(files.single.hit, 1);
    });

    test('ignores the record types it does not use', () {
      final files = parseLcov('''
TN:
SF:a.dart
FN:1,main
FNDA:1,main
BRDA:1,0,0,1
DA:1,1
end_of_record
''');

      expect(files.single.found, 1);
    });

    test('an empty report has no files', () {
      expect(parseLcov(''), isEmpty);
    });

    test('a file without lines is fully covered', () {
      final file = parseLcov('SF:a.dart\nend_of_record').single;

      expect(file.found, 0);
      expect(file.percent, 100);
    });

    test('rejects DA before SF', () {
      expect(() => parseLcov('DA:1,1'), throwsFormatException);
    });

    test('rejects DA after the record has ended', () {
      expect(
        () => parseLcov('SF:a.dart\nend_of_record\nDA:1,1'),
        throwsFormatException,
      );
    });

    test('rejects a DA line that cannot be read', () {
      for (final line in [
        'DA:',
        'DA:1',
        'DA:x,1',
        'DA:1,y',
        'DA:0,1',
        'DA:1,-1',
      ]) {
        expect(
          () => parseLcov('SF:a.dart\n$line'),
          throwsFormatException,
          reason: line,
        );
      }
    });

    test('rejects SF without a path', () {
      expect(() => parseLcov('SF:'), throwsFormatException);
    });
  });
}
