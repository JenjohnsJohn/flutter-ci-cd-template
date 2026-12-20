import 'package:ci_tools/release.dart';
import 'package:test/test.dart';

void main() {
  group('versionOfTag', () {
    test('accepts a version with or without the v', () {
      expect(versionOfTag('v1.4.0'), '1.4.0');
      expect(versionOfTag('1.4.0'), '1.4.0');
      expect(versionOfTag('v2.0.0-beta.1'), '2.0.0-beta.1');
    });

    test('rejects everything else', () {
      expect(versionOfTag('nightly'), isNull);
      expect(versionOfTag('v1.4'), isNull);
      expect(versionOfTag('v1.4.0.1'), isNull);
      expect(versionOfTag('release-1.4.0'), isNull);
      expect(versionOfTag(''), isNull);
    });

    test('rejects a build number, which belongs to one build', () {
      expect(versionOfTag('v1.4.0+37'), isNull);
    });
  });

  group('versionOfPubspec', () {
    test('reads the top-level version as written', () {
      expect(versionOfPubspec('name: app\nversion: 1.4.0+37\n'), '1.4.0+37');
      expect(versionOfPubspec('version: "1.4.0"\n'), '1.4.0');
      expect(versionOfPubspec("version: '1.4.0'\r\nname: app\r\n"), '1.4.0');
      expect(versionOfPubspec('version: 1.4.0 # bumped by hand\n'), '1.4.0');
    });

    test('ignores the version of a dependency', () {
      const pubspec = '''
name: app
dependencies:
  some_package:
    version: ^2.0.0
''';
      expect(versionOfPubspec(pubspec), isNull);
    });

    test('null without a version', () {
      expect(versionOfPubspec('name: app\n'), isNull);
      expect(versionOfPubspec('version:\n'), isNull);
    });
  });

  test('withoutBuildNumber', () {
    expect(withoutBuildNumber('1.4.0+37'), '1.4.0');
    expect(withoutBuildNumber('1.4.0'), '1.4.0');
  });

  group('changelogSection', () {
    const changelog = '''
# Changelog

## 1.4.0

- Bookings can be cancelled without a connection.

### Fixed

- The list no longer jumps after a refresh.

## 1.3.0

- First public version.
''';

    test('returns the text up to the next version', () {
      expect(
        changelogSection(changelog, '1.4.0'),
        '- Bookings can be cancelled without a connection.\n'
        '\n'
        '### Fixed\n'
        '\n'
        '- The list no longer jumps after a refresh.',
      );
    });

    test('the last section runs to the end of the file', () {
      expect(changelogSection(changelog, '1.3.0'), '- First public version.');
    });

    test('null for a version that is not there', () {
      expect(changelogSection(changelog, '1.5.0'), isNull);
    });

    test('does not take 1.4.0 for 1.4.00 or for 11.4.0', () {
      expect(changelogSection('## 1.4.00\n\ntext\n', '1.4.0'), isNull);
      expect(changelogSection('## 11.4.0\n\ntext\n', '1.4.0'), isNull);
    });

    test('the dots of the version are not wildcards', () {
      expect(changelogSection('## 1x4x0\n\ntext\n', '1.4.0'), isNull);
    });

    test('accepts the usual spellings of the heading', () {
      for (final heading in [
        '## v1.4.0',
        '## [1.4.0]',
        '## [1.4.0] - 2026-01-31',
        '## 1.4.0 (2026-01-31)',
      ]) {
        expect(
          changelogSection('$heading\n\ntext\n', '1.4.0'),
          'text',
          reason: heading,
        );
      }
    });

    test('reads a file with Windows line endings', () {
      expect(
        changelogSection('## 1.4.0\r\n\r\n- a\r\n- b\r\n', '1.4.0'),
        '- a\n- b',
      );
    });

    test('an empty section is empty, not missing', () {
      expect(changelogSection('## 1.4.0\n\n## 1.3.0\n\ntext\n', '1.4.0'), '');
    });
  });

  group('checkRelease', () {
    const pubspec = 'name: app\nversion: 1.4.0+37\n';
    const changelog = '## 1.4.0\n\n- Something new.\n';

    test('passes when tag, pubspec and changelog agree', () {
      final result = checkRelease(
        tag: 'v1.4.0',
        pubspec: pubspec,
        changelog: changelog,
      );

      expect(result.passed, isTrue);
      expect(result.version, '1.4.0');
      expect(result.notes, '- Something new.');
    });

    test('a tag that is not a version is the only problem reported', () {
      final result = checkRelease(
        tag: 'nightly',
        pubspec: 'name: app\n',
        changelog: '',
      );

      expect(result.problems, [
        'The tag "nightly" is not a version such as v1.4.0.',
      ]);
      expect(result.version, isNull);
    });

    test('reports a pubspec that was not bumped', () {
      final result = checkRelease(
        tag: 'v1.5.0',
        pubspec: pubspec,
        changelog: '## 1.5.0\n\n- Something new.\n',
      );

      expect(result.problems, ['The tag says 1.5.0, the pubspec says 1.4.0.']);
    });

    test('reports every problem at once', () {
      final result = checkRelease(
        tag: 'v1.5.0',
        pubspec: pubspec,
        changelog: changelog,
      );

      expect(result.passed, isFalse);
      expect(result.problems, [
        'The tag says 1.5.0, the pubspec says 1.4.0.',
        'The changelog has no "## 1.5.0" section.',
      ]);
      expect(result.notes, isNull);
    });

    test('reports a pubspec without a version and an empty section', () {
      final result = checkRelease(
        tag: 'v1.4.0',
        pubspec: 'name: app\n',
        changelog: '## 1.4.0\n\n## 1.3.0\n\n- Older.\n',
      );

      expect(result.problems, [
        'The pubspec has no version.',
        'The changelog section of 1.4.0 is empty.',
      ]);
    });
  });
}
