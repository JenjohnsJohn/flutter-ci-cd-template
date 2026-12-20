/// What a release tag has to agree with before anything is built from it.
library;

final _version = RegExp(
  r'^(\d+)\.(\d+)\.(\d+)(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$',
);

/// The version a tag stands for: `v1.4.0` and `1.4.0` both give `1.4.0`.
///
/// Returns null when the tag is not a version, for example `nightly`.
String? versionOfTag(String tag) {
  final name = tag.startsWith('v') ? tag.substring(1) : tag;
  final match = _version.firstMatch(name);
  // A build number belongs to one build, not to the release as a whole.
  if (match == null || match[5] != null) return null;
  return name;
}

/// The `version:` of a pubspec, as written (`1.4.0+37`), or null without one.
///
/// Only a top-level key counts; `version:` of a dependency is indented.
String? versionOfPubspec(String pubspec) {
  for (final line in pubspec.split('\n')) {
    final match = RegExp(r'^version:\s*(.*)$').firstMatch(line.trimRight());
    if (match == null) continue;
    var value = match[1]!;
    final comment = value.indexOf(' #');
    if (comment != -1) value = value.substring(0, comment);
    value = value.trim();
    if (value.length >= 2 &&
        (value.startsWith('"') && value.endsWith('"') ||
            value.startsWith("'") && value.endsWith("'"))) {
      value = value.substring(1, value.length - 1);
    }
    return value.isEmpty ? null : value;
  }
  return null;
}

/// [version] without its build number: `1.4.0+37` gives `1.4.0`.
String withoutBuildNumber(String version) {
  final plus = version.indexOf('+');
  return plus == -1 ? version : version.substring(0, plus);
}

/// The text below the heading of [version] in a changelog, up to the next
/// heading of the same level. Null when there is no such heading.
///
/// Accepts the usual spellings of a second-level heading: `## 1.4.0`,
/// `## v1.4.0`, `## [1.4.0]` and `## [1.4.0] - 2026-01-31`.
String? changelogSection(String changelog, String version) {
  final lines = changelog.replaceAll('\r\n', '\n').split('\n');
  final heading = RegExp('^## +\\[?v?${RegExp.escape(version)}\\]?(\\s.*)?\$');

  final start = lines.indexWhere(heading.hasMatch);
  if (start == -1) return null;

  var end = lines.indexWhere((line) => line.startsWith('## '), start + 1);
  if (end == -1) end = lines.length;

  return lines.sublist(start + 1, end).join('\n').trim();
}

/// The outcome of [checkRelease].
class ReleaseCheck {
  ReleaseCheck({
    required this.tag,
    this.version,
    this.notes,
    List<String> problems = const [],
  }) : problems = List.unmodifiable(problems);

  final String tag;

  /// The version the tag stands for, null when the tag is not a version.
  final String? version;

  /// The changelog text of [version], when there is one.
  final String? notes;

  /// Everything that has to be fixed before the release, in plain words.
  final List<String> problems;

  bool get passed => problems.isEmpty;
}

/// Checks that [tag], the version in [pubspec] and [changelog] tell the same
/// story, and collects every problem instead of stopping at the first.
ReleaseCheck checkRelease({
  required String tag,
  required String pubspec,
  required String changelog,
}) {
  final version = versionOfTag(tag);
  if (version == null) {
    return ReleaseCheck(
      tag: tag,
      problems: ['The tag "$tag" is not a version such as v1.4.0.'],
    );
  }

  final problems = <String>[];

  final inPubspec = versionOfPubspec(pubspec);
  if (inPubspec == null) {
    problems.add('The pubspec has no version.');
  } else if (withoutBuildNumber(inPubspec) != version) {
    problems.add(
      'The tag says $version, the pubspec says '
      '${withoutBuildNumber(inPubspec)}.',
    );
  }

  final notes = changelogSection(changelog, version);
  if (notes == null) {
    problems.add('The changelog has no "## $version" section.');
  } else if (notes.isEmpty) {
    problems.add('The changelog section of $version is empty.');
  }

  return ReleaseCheck(
    tag: tag,
    version: version,
    notes: notes == null || notes.isEmpty ? null : notes,
    problems: problems,
  );
}
