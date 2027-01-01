/// Whether the Flutter version a project pins is still the newest stable.
library;

import 'dart:convert';

/// One entry of Flutter's public list of releases.
final class FlutterRelease {
  /// Creates a release.
  const FlutterRelease({
    required this.version,
    required this.dartVersion,
    required this.date,
  });

  /// The Flutter version, for example `3.50.3`.
  final String version;

  /// The Dart version that ships with it, for example `3.14.4`, or an empty
  /// string when the list does not say.
  final String dartVersion;

  /// The day of the release as `2026-12-15`, or an empty string.
  final String date;
}

/// How far a pinned version is behind the newest stable.
enum FlutterGap {
  /// The pinned version is the newest stable, or newer (a beta, say).
  none,

  /// Only the last number differs: fixes.
  patch,

  /// A new minor version, which is a new stable release of Flutter.
  minor,

  /// A new major version.
  major,
}

/// The result of [checkFlutter].
final class FlutterCheck {
  /// Creates a result.
  const FlutterCheck({
    required this.pinned,
    required this.latest,
    required this.gap,
    this.versionFile,
  });

  /// The version the project pins.
  final String pinned;

  /// The file [pinned] was read from, or null when it was given directly.
  final String? versionFile;

  /// The newest stable release.
  final FlutterRelease latest;

  /// How far [pinned] is behind [latest].
  final FlutterGap gap;

  /// Whether there is nothing to do.
  bool get upToDate => gap == FlutterGap.none;

  /// Whether the numbers of [pinned] are higher than those of [latest]: a
  /// beta, or a stable release the list does not have yet.
  bool get ahead => _compare(pinned, latest.version) > 0;

  /// One line for the log and for the title of an issue.
  ///
  /// With nothing to do the line says which of three things is the case:
  /// [pinned] is the newest stable, it is [ahead] of it, or it has the same
  /// three numbers and something after them (`3.50.3-0.1.pre`).
  String get summary {
    if (!upToDate) return 'Flutter ${latest.version} is out (pinned: $pinned)';
    if (ahead) {
      return 'Flutter $pinned is newer than the newest stable, '
          '${latest.version}.';
    }
    if (pinned.replaceFirst(_leadingV, '') != latest.version) {
      return 'Flutter $pinned has the numbers of the newest stable, '
          '${latest.version}.';
    }
    return 'Flutter $pinned is the newest stable.';
  }

  /// A few lines of Markdown for the body of an issue or a run summary.
  String get report {
    if (upToDate) return '$summary\n';
    final kind = switch (gap) {
      FlutterGap.patch => 'a patch release: fixes on top of the same stable',
      FlutterGap.minor => 'a new stable release',
      _ => 'a new major version',
    };
    final details = [
      if (latest.date.isNotEmpty) 'released on ${latest.date}',
      if (latest.dartVersion.isNotEmpty) 'ships Dart ${latest.dartVersion}',
    ].join(', ');
    return [
      'Flutter **${latest.version}** is the newest stable'
          '${details.isEmpty ? '' : ' ($details)'}. '
          'This project pins **$pinned**.',
      '',
      'That is $kind.',
      '',
      '- [ ] Read the release notes and the breaking changes',
      versionFile == null
          ? '- [ ] Change the pinned version where the workflows are called'
          : '- [ ] Change the version in `$versionFile`, the one line of '
                'that file',
      '- [ ] Run the checks and the tests on a branch',
      '',
    ].join('\n');
  }
}

final _numbers = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)');
final _leadingV = RegExp('^v');
final _space = RegExp(r'\s');

// What may follow the three numbers of a pinned version: a part that starts
// with - (`-0.2.pre`), a part that starts with + (`+hotfix.8`), or both.
final _pinned = RegExp(
  r'^v?\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$',
);

/// The three numbers [version] starts with, or null when it has none.
///
/// A leading `v` and anything after the third number (`-0.2.pre`,
/// `+hotfix.1`) are ignored.
List<int>? versionNumbers(String version) {
  final match = _numbers.firstMatch(version.trim());
  if (match == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(match[i]!)];
}

/// The newest stable release in [releasesJson], the text of
/// `releases_linux.json` (or the macOS or Windows file) from Flutter's
/// release storage.
///
/// The file names the current stable by its hash; when that entry is
/// missing, the stable release with the highest version is used.
///
/// Throws a [FormatException] when the text is not such a list or has no
/// stable release.
FlutterRelease latestStable(String releasesJson) {
  final Object? data;
  try {
    data = jsonDecode(releasesJson);
  } on FormatException {
    throw const FormatException('The releases file is not JSON');
  }
  if (data is! Map<String, Object?> || data['releases'] is! List<Object?>) {
    throw const FormatException('The releases file has no "releases" list');
  }

  final stable = [
    for (final entry in data['releases']! as List<Object?>)
      if (entry is Map<String, Object?> &&
          entry['channel'] == 'stable' &&
          entry['version'] is String &&
          versionNumbers(entry['version']! as String) != null &&
          // The version ends up in a one-line title.
          !_space.hasMatch((entry['version']! as String).trim()))
        entry,
  ];
  if (stable.isEmpty) {
    throw const FormatException('The releases file has no stable release');
  }

  final current = data['current_release'];
  final hash = current is Map<String, Object?> ? current['stable'] : null;
  final entry = stable.firstWhere(
    (entry) => hash != null && entry['hash'] == hash,
    orElse: () => stable.reduce(
      (a, b) => _compare(a['version']! as String, b['version']! as String) < 0
          ? b
          : a,
    ),
  );

  final dart = entry['dart_sdk_version'];
  final date = entry['release_date'];
  return FlutterRelease(
    version: (entry['version']! as String).replaceFirst(_leadingV, ''),
    // "3.15.0 (build 3.15.0-235.1.beta)" on prereleases: keep the number.
    dartVersion: dart is String ? dart.split(' ').first : '',
    date: date is String && date.length >= 10 ? date.substring(0, 10) : '',
  );
}

int _compare(String a, String b) {
  final x = versionNumbers(a)!;
  final y = versionNumbers(b)!;
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i].compareTo(y[i]);
  }
  return 0;
}

/// Compares the [pinned] Flutter version with the newest stable release in
/// [releasesJson].
///
/// [versionFile] is the file [pinned] was read from, if any. The report
/// then names it as the place to change.
///
/// Space and line ends around [pinned] do not count. Inside it they are
/// refused: [FlutterCheck.summary] is one line, the title of an issue.
/// Text stuck to the version (`3.50.2beta`, `3.50.2.1`) is refused as well,
/// since only the three numbers would be compared; a `v` in front and a
/// part that starts with `-` or `+` (`3.52.0-0.2.pre`) are taken.
///
/// Throws a [FormatException] when [pinned] is not one version or the
/// releases cannot be read.
FlutterCheck checkFlutter({
  required String pinned,
  required String releasesJson,
  String? versionFile,
}) {
  if (pinned.isNotEmpty && pinned.trim().isEmpty) {
    throw const FormatException(
      'The pinned version is nothing but spaces. Give a version such as '
      '3.50.3',
    );
  }
  if (_space.hasMatch(pinned.trim())) {
    throw const FormatException(
      'The pinned version must be one version such as 3.50.3, without a '
      'space or a line end inside it',
    );
  }
  final mine = versionNumbers(pinned);
  if (mine == null) {
    throw FormatException('"$pinned" is not a Flutter version');
  }
  if (!_pinned.hasMatch(pinned.trim())) {
    // 3.50.2beta, 3.50.2.1: the numbers would be read and the rest shown.
    throw FormatException(
      '"${pinned.trim()}" is not a Flutter version: after '
      '${mine.join('.')} only a part that starts with - or + can follow, '
      'as in 3.52.0-0.2.pre',
    );
  }
  final latest = latestStable(releasesJson);
  final theirs = versionNumbers(latest.version)!;

  var gap = FlutterGap.none;
  const gaps = [FlutterGap.major, FlutterGap.minor, FlutterGap.patch];
  for (var i = 0; i < 3; i++) {
    if (theirs[i] == mine[i]) continue;
    if (theirs[i] > mine[i]) gap = gaps[i];
    break;
  }
  return FlutterCheck(
    pinned: pinned.trim(),
    latest: latest,
    gap: gap,
    versionFile: versionFile,
  );
}
