import 'dart:convert';

import 'package:ci_tools/flutter.dart';
import 'package:test/test.dart';

Map<String, Object?> release(
  String version, {
  String channel = 'stable',
  String? hash,
  String dart = '3.14.4',
  String date = '2026-12-15T08:00:34.000000Z',
}) => {
  'hash': hash ?? 'hash-$channel-$version',
  'channel': channel,
  'version': version,
  'dart_sdk_version': dart,
  'release_date': date,
};

String releases(List<Map<String, Object?>> entries, {String? stable}) =>
    jsonEncode({
      'base_url': 'https://example.com/releases',
      'current_release': {'stable': ?stable},
      'releases': entries,
    });

final _list = releases([
  release(
    '3.52.0-0.2.pre',
    channel: 'beta',
    dart: '3.15.0 (build 3.15.0-235.1.beta)',
  ),
  release('3.50.3'),
  release('3.50.2', date: '2026-12-01T10:00:00.000000Z'),
  release('3.47.9', dart: '3.13.2'),
], stable: 'hash-stable-3.50.3');

void main() {
  group('versionNumbers', () {
    test('reads three numbers', () {
      expect(versionNumbers('3.50.2'), [3, 50, 2]);
      expect(versionNumbers(' 3.50.2\n'), [3, 50, 2]);
    });

    test('ignores a leading v and what follows the third number', () {
      expect(versionNumbers('v1.12.13+hotfix.8'), [1, 12, 13]);
      expect(versionNumbers('3.52.0-0.2.pre'), [3, 52, 0]);
    });

    test('is null for anything else', () {
      expect(versionNumbers('stable'), isNull);
      expect(versionNumbers('3.50'), isNull);
      expect(versionNumbers(''), isNull);
    });
  });

  group('latestStable', () {
    test('is the release the file names as the current stable', () {
      final latest = latestStable(_list);
      expect(latest.version, '3.50.3');
      expect(latest.dartVersion, '3.14.4');
      expect(latest.date, '2026-12-15');
    });

    test('follows the hash even when a higher version is listed', () {
      // A hotfix for the previous stable can be published after the new one.
      final list = releases([
        release('3.47.10'),
        release('3.50.0', hash: 'current'),
      ], stable: 'current');
      expect(latestStable(list).version, '3.50.0');
    });

    test('falls back to the highest stable version without a hash', () {
      final list = releases([
        release('3.47.9'),
        release('3.50.10'),
        release('3.50.9'),
        release('3.60.0-1.0.pre', channel: 'beta'),
      ]);
      expect(latestStable(list).version, '3.50.10');
    });

    test('falls back when the hash is not in the list', () {
      final list = releases([release('3.50.2')], stable: 'gone');
      expect(latestStable(list).version, '3.50.2');
    });

    test('drops the v of old versions and the build of the Dart version', () {
      final list = releases([
        release('v1.12.13+hotfix.8', dart: '2.7.0 (build 2.7.0-dev)'),
      ]);
      final latest = latestStable(list);
      expect(latest.version, '1.12.13+hotfix.8');
      expect(latest.dartVersion, '2.7.0');
    });

    test('leaves out what an entry does not have', () {
      final list = jsonEncode({
        'releases': [
          {'channel': 'stable', 'version': '3.50.2'},
        ],
      });
      final latest = latestStable(list);
      expect(latest.dartVersion, '');
      expect(latest.date, '');
    });

    test('throws for a file that is not a list of releases', () {
      expect(() => latestStable('<html>'), throwsFormatException);
      expect(() => latestStable('[]'), throwsFormatException);
      expect(() => latestStable('{"releases": 3}'), throwsFormatException);
    });

    test('throws when there is no stable release', () {
      final list = releases([release('3.52.0-0.2.pre', channel: 'beta')]);
      expect(() => latestStable(list), throwsFormatException);
    });
  });

  group('checkFlutter', () {
    FlutterCheck check(String pinned) =>
        checkFlutter(pinned: pinned, releasesJson: _list);

    test('up to date when the pinned version is the newest stable', () {
      final result = check('3.50.3');
      expect(result.upToDate, isTrue);
      expect(result.gap, FlutterGap.none);
      expect(result.summary, 'Flutter 3.50.3 is the newest stable.');
      expect(result.report, 'Flutter 3.50.3 is the newest stable.\n');
    });

    test('a newer last number is a patch', () {
      final result = check('3.50.2');
      expect(result.upToDate, isFalse);
      expect(result.gap, FlutterGap.patch);
      expect(result.summary, 'Flutter 3.50.3 is out (pinned: 3.50.2)');
    });

    test('a newer middle number is a new stable release', () {
      expect(check('3.47.9').gap, FlutterGap.minor);
      // Not a patch, although 9 is more than 3.
      expect(check('3.47.12').gap, FlutterGap.minor);
    });

    test('a newer first number is a major version', () {
      expect(check('2.10.5').gap, FlutterGap.major);
    });

    test('a pinned version ahead of stable is up to date', () {
      expect(check('3.52.0-0.2.pre').upToDate, isTrue);
      expect(check('3.50.4').upToDate, isTrue);
      expect(check('4.0.0').upToDate, isTrue);
    });

    test('ahead says whether the numbers are higher than the stable', () {
      const ahead = {
        '3.52.0-0.2.pre': true,
        '3.50.4': true,
        '3.51.0': true,
        '4.0.0': true,
        'v3.50.4': true,
        '3.50.3': false,
        'v3.50.3': false,
        '3.50.3-0.1.pre': false,
        '3.50.3+hotfix.1': false,
        '3.50.2': false,
        '3.47.9': false,
        '2.99.99': false,
      };
      for (final entry in ahead.entries) {
        expect(check(entry.key).ahead, entry.value, reason: entry.key);
      }
    });

    test('a pin ahead of the stable is not called the newest stable', () {
      const lines = {
        '3.52.0-0.2.pre':
            'Flutter 3.52.0-0.2.pre is newer than the newest stable, 3.50.3.',
        '3.50.4': 'Flutter 3.50.4 is newer than the newest stable, 3.50.3.',
        'v4.0.0': 'Flutter v4.0.0 is newer than the newest stable, 3.50.3.',
      };
      for (final entry in lines.entries) {
        final result = check(entry.key);
        expect(result.upToDate, isTrue, reason: entry.key);
        expect(result.summary, entry.value);
        expect(result.report, '${entry.value}\n');
      }
    });

    test('the same numbers with a part after them are named as that', () {
      const lines = {
        '3.50.3-0.1.pre':
            'Flutter 3.50.3-0.1.pre has the numbers of the newest stable, '
            '3.50.3.',
        '3.50.3+hotfix.1':
            'Flutter 3.50.3+hotfix.1 has the numbers of the newest stable, '
            '3.50.3.',
        'v3.50.3-rc.1+build.5':
            'Flutter v3.50.3-rc.1+build.5 has the numbers of the newest '
            'stable, 3.50.3.',
      };
      for (final entry in lines.entries) {
        final result = check(entry.key);
        expect(result.upToDate, isTrue, reason: entry.key);
        expect(result.summary, entry.value);
        expect(result.report, '${entry.value}\n');
      }
    });

    test('a v in front does not change what the line says', () {
      expect(check('v3.50.3').summary, 'Flutter v3.50.3 is the newest stable.');
      expect(
        check(' 3.50.3\n').summary,
        'Flutter 3.50.3 is the newest stable.',
      );
    });

    test('a list whose stable is written with a v is compared without it', () {
      final list = releases([release('v3.50.3')]);
      final same = checkFlutter(pinned: '3.50.3', releasesJson: list);
      expect(same.summary, 'Flutter 3.50.3 is the newest stable.');
      final ahead = checkFlutter(pinned: '3.50.4', releasesJson: list);
      expect(
        ahead.summary,
        'Flutter 3.50.4 is newer than the newest stable, 3.50.3.',
      );
    });

    test('a pin the list does not have yet is ahead, not the newest', () {
      // The list of the day before a release: its stable is still 3.50.2.
      final list = releases([
        release('3.50.2'),
        release('3.47.9'),
      ], stable: 'hash-stable-3.50.2');
      final result = checkFlutter(
        pinned: '3.50.3',
        releasesJson: list,
        versionFile: '.flutter-version',
      );
      expect(result.gap, FlutterGap.none);
      expect(result.ahead, isTrue);
      expect(
        result.summary,
        'Flutter 3.50.3 is newer than the newest stable, 3.50.2.',
      );
    });

    test('behind is never ahead', () {
      for (final pinned in const ['3.50.2', '3.47.9', '2.10.5']) {
        final result = check(pinned);
        expect(result.upToDate, isFalse, reason: pinned);
        expect(result.ahead, isFalse, reason: pinned);
        expect(result.summary, 'Flutter 3.50.3 is out (pinned: $pinned)');
      }
    });

    test('accepts a v and surrounding space', () {
      final result = check(' v3.50.2\n');
      expect(result.gap, FlutterGap.patch);
      expect(result.pinned, 'v3.50.2');
    });

    test('the report names both versions, the date and the Dart version', () {
      final report = check('3.47.9').report;
      expect(
        report,
        startsWith(
          'Flutter **3.50.3** is the newest stable '
          '(released on 2026-12-15, ships Dart 3.14.4). '
          'This project pins **3.47.9**.\n\n'
          'That is a new stable release.\n\n'
          '- [ ] Read the release notes',
        ),
      );
      expect(report, endsWith('on a branch\n'));
      expect(check('3.50.2').report, contains('That is a patch release'));
      expect(check('2.10.5').report, contains('That is a new major version'));
    });

    test('the report says where the pinned version is changed', () {
      expect(
        check('3.50.2').report,
        contains(
          '- [ ] Change the pinned version where the workflows are called\n',
        ),
      );

      final fromFile = checkFlutter(
        pinned: '3.50.2',
        releasesJson: _list,
        versionFile: '.flutter-version',
      );
      expect(fromFile.versionFile, '.flutter-version');
      expect(
        fromFile.report,
        contains(
          '- [ ] Change the version in `.flutter-version`, '
          'the one line of that file\n',
        ),
      );
      expect(fromFile.report, isNot(contains('where the workflows')));
    });

    test('the report has no empty brackets without date and Dart version', () {
      final list = jsonEncode({
        'releases': [
          {'channel': 'stable', 'version': '3.50.3'},
        ],
      });
      final report = checkFlutter(pinned: '3.50.2', releasesJson: list).report;
      expect(report, startsWith('Flutter **3.50.3** is the newest stable. '));
    });

    test('throws when the pinned version is not a version', () {
      expect(() => check('stable'), throwsFormatException);
      expect(() => check(''), throwsFormatException);
    });

    test('throws for a pinned version of only spaces', () {
      for (final pinned in const [' ', '\t ', '\n', '\r\n']) {
        expect(
          () => check(pinned),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              'The pinned version is nothing but spaces. '
                  'Give a version such as 3.50.3',
            ),
          ),
        );
      }
    });

    test('throws for space or a line end inside the pinned version', () {
      for (final pinned in const [
        '3.50.2 3.50.3',
        '3.50.2\tbeta',
        '3.50.2\nup-to-date=true',
        ' 3.50.2\r\n3.50.3 ',
      ]) {
        expect(
          () => check(pinned),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              'The pinned version must be one version such as 3.50.3, '
                  'without a space or a line end inside it',
            ),
          ),
        );
      }
    });

    test('throws for text stuck to the pinned version', () {
      const after = {
        '3.50.2beta': '3.50.2',
        '3.50.2.1': '3.50.2',
        'v3.50.2rc1': '3.50.2',
        '3.50.2-': '3.50.2',
        '3.50.2+': '3.50.2',
        '3.50.2_1': '3.50.2',
        '3.50.2-0.2.pre!': '3.50.2',
        '3.50.2+a+b': '3.50.2',
        '3.50.2:[skip-ci]': '3.50.2',
        '03.050.2x': '3.50.2',
        '3.50.2"><b>': '3.50.2',
      };
      for (final entry in after.entries) {
        expect(
          () => check(entry.key),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              '"${entry.key}" is not a Flutter version: after ${entry.value} '
                  'only a part that starts with - or + can follow, as in '
                  '3.52.0-0.2.pre',
            ),
          ),
          reason: entry.key,
        );
      }
    });

    test('the message names the version without the space around it', () {
      expect(
        () => check(' 3.50.2beta\n'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            startsWith('"3.50.2beta" is not a Flutter version: after 3.50.2 '),
          ),
        ),
      );
    });

    test('takes a v in front and a part that starts with - or +', () {
      const gaps = {
        '3.50.2': FlutterGap.patch,
        'v3.50.2': FlutterGap.patch,
        '3.50.2-0.2.pre': FlutterGap.patch,
        '1.12.13+hotfix.8': FlutterGap.major,
        'v1.12.13+hotfix.8': FlutterGap.major,
        '3.50.3-rc.1+build.5': FlutterGap.none,
        '3.52.0-0.2.pre': FlutterGap.none,
      };
      for (final entry in gaps.entries) {
        final result = check(entry.key);
        expect(result.gap, entry.value, reason: entry.key);
        expect(result.pinned, entry.key);
      }
    });

    test('the summary is one line for every pinned version it takes', () {
      for (final pinned in const [
        '3.50.2',
        ' v3.50.2\n',
        '3.52.0-0.2.pre',
        '3.50.3-0.1.pre',
      ]) {
        expect(check(pinned).summary, isNot(contains('\n')));
      }
    });

    test('a release whose version has a line end inside is passed over', () {
      final list = jsonEncode({
        'current_release': {'stable': 'bad'},
        'releases': [
          {
            'hash': 'bad',
            'channel': 'stable',
            'version': '3.60.0\nup-to-date=true',
          },
          {'hash': 'good', 'channel': 'stable', 'version': '3.50.3'},
        ],
      });

      final result = checkFlutter(pinned: '3.50.2', releasesJson: list);

      expect(result.latest.version, '3.50.3');
      expect(result.summary, 'Flutter 3.50.3 is out (pinned: 3.50.2)');
    });
  });
}
