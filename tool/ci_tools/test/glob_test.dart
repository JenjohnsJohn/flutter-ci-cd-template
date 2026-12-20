import 'package:ci_tools/coverage.dart';
import 'package:test/test.dart';

void main() {
  // pattern -> paths that match / paths that do not
  const cases = <String, (List<String>, List<String>)>{
    'lib/a.dart': (
      ['lib/a.dart'],
      ['lib/a_dart', 'lib/a.dart.bak', 'x/lib/a.dart'],
    ),
    '*.g.dart': (['a.g.dart'], ['lib/a.g.dart', 'a.dart']),
    '**/*.g.dart': (
      ['a.g.dart', 'lib/a.g.dart', 'lib/src/deep/a.g.dart'],
      ['lib/a.dart', 'lib/a.g.dart.bak'],
    ),
    'lib/l10n/generated/**': (
      ['lib/l10n/generated/app.dart', 'lib/l10n/generated/x/y.dart'],
      ['lib/l10n/app.dart', 'lib/l10n/generated'],
    ),
    '**/generated/**': (
      ['generated/a.dart', 'lib/l10n/generated/a.dart'],
      ['lib/regenerated/a.dart'],
    ),
    'lib/*/model.dart': (
      ['lib/user/model.dart'],
      ['lib/model.dart', 'lib/user/data/model.dart'],
    ),
    'lib/v?.dart': (
      ['lib/v1.dart'],
      ['lib/v.dart', 'lib/v12.dart', 'lib/v/.dart'],
    ),
    'lib/main(dev)+[1].dart': (
      ['lib/main(dev)+[1].dart'],
      ['lib/maindev1.dart'],
    ),
  };

  cases.forEach((pattern, paths) {
    final (matching, others) = paths;
    test('"$pattern"', () {
      final glob = Glob(pattern);
      for (final path in matching) {
        expect(glob.matches(path), isTrue, reason: '$path should match');
      }
      for (final path in others) {
        expect(glob.matches(path), isFalse, reason: '$path should not match');
      }
    });
  });

  test('matches paths written with backslashes', () {
    expect(Glob('**/*.g.dart').matches(r'lib\src\a.g.dart'), isTrue);
  });
}
