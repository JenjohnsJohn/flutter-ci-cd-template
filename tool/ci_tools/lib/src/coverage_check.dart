import 'glob.dart';
import 'lcov.dart';

/// The outcome of comparing a coverage report with a minimum.
class CoverageResult {
  CoverageResult({
    this.minimum,
    this.fileMinimum,
    required List<FileCoverage> files,
    required this.excluded,
    List<String>? unreported,
    List<String> onlyDirectives = const [],
    List<String> sources = const [],
    this.failUnreported = false,
  }) : files = List.unmodifiable(files.toList()..sort(_leastCoveredFirst)),
       unreported = unreported == null
           ? null
           : List.unmodifiable(unreported.toList()..sort()),
       onlyDirectives = List.unmodifiable(onlyDirectives.toList()..sort()),
       sources = List.unmodifiable(sources);

  static int _leastCoveredFirst(FileCoverage a, FileCoverage b) {
    final byPercent = a.percent.compareTo(b.percent);
    return byPercent != 0 ? byPercent : a.path.compareTo(b.path);
  }

  /// Lowest percentage of all counted lines together that passes, or null
  /// when the total is not judged.
  final double? minimum;

  /// Lowest percentage a single counted file may have, or null when files
  /// are not judged one by one.
  final double? fileMinimum;

  /// The files that count, least covered first.
  final List<FileCoverage> files;

  /// Number of files left out by an exclude pattern.
  final int excluded;

  /// The source files that are not in the report, sorted by path, or null
  /// when nobody asked (no list of source files was given).
  ///
  /// Such a file was not loaded by any test, or nothing in it can run, and
  /// the report cannot tell the two cases apart. It is listed, and it changes
  /// [passed] only with [failUnreported].
  final List<String>? unreported;

  /// The source files that are not in the report and hold nothing but
  /// directives (`import`, `export`, `part`, `library`), sorted by path.
  ///
  /// Nothing in them can run, so they are not in [unreported].
  final List<String> onlyDirectives;

  /// Whether a file in [unreported] fails the gate.
  final bool failUnreported;

  /// The directories the source files were taken from, as the report
  /// names them.
  final List<String> sources;

  int get found => files.fold(0, (sum, file) => sum + file.found);

  int get hit => files.fold(0, (sum, file) => sum + file.hit);

  /// Line coverage of all counted files in percent; 100 when nothing counts.
  double get percent => found == 0 ? 100 : hit * 100 / found;

  /// Whether all counted lines together reach [minimum]. True when there is
  /// no minimum for the total.
  ///
  /// The comparison uses the line counts, not a rounded percentage: 79.96 %
  /// is shown as "80.0 %" but does not pass a minimum of 80.
  bool get totalPassed {
    final minimum = this.minimum;
    return minimum == null || hit * 100 >= minimum * found;
  }

  /// The files that are below [fileMinimum], least covered first. Empty
  /// when there is no minimum for a single file.
  ///
  /// Compared by line counts like the total. A file without executable
  /// lines is never below.
  late final List<FileCoverage> belowFileMinimum = List.unmodifiable([
    if (fileMinimum case final fileMinimum?)
      for (final file in files)
        if (file.hit * 100 < fileMinimum * file.found) file,
  ]);

  /// Whether every source file is in the report. True when nobody asked
  /// for [unreported], and whatever [failUnreported] says.
  bool get allReported => unreported?.isEmpty ?? true;

  /// Whether the gate passes: the total reaches [minimum], no file is below
  /// [fileMinimum] and, with [failUnreported], every source file is in the
  /// report.
  bool get passed =>
      totalPassed &&
      belowFileMinimum.isEmpty &&
      (!failUnreported || allReported);

  /// A Markdown report: one line with the verdict for the total, one for
  /// the single files when there is a [fileMinimum], a table of the files
  /// that have lines which never ran, at most [maxFiles] of them, and the
  /// list of [unreported] files, cut the same way.
  ///
  /// Without a [minimum] the first line has the numbers and no verdict:
  /// nothing was asked of the total, so it neither passed nor failed.
  ///
  /// The table is sorted least covered first, so the files below the
  /// minimum for a single file are its first rows.
  String toMarkdown({int maxFiles = 10}) {
    final minimum = this.minimum;
    final total = minimum == null
        ? '${_format(percent)} % of $found lines ran.'
        : '${totalPassed ? 'Passed' : 'Failed'}: ${_format(percent)} % of '
              '$found lines ran (minimum ${_format(minimum)} %).';
    final out = StringBuffer()
      ..writeln('### Coverage')
      ..writeln()
      ..writeln('$total ${files.length} files counted, $excluded excluded.');

    if (fileMinimum case final fileMinimum?) {
      final below = belowFileMinimum.length;
      final limit = '${_format(fileMinimum)} %, the minimum for a single file';
      out.writeln();
      if (below == 0) {
        out.writeln('Passed: no file is below $limit.');
      } else if (below == 1) {
        out.writeln('Failed: 1 file is below $limit: the first row.');
      } else {
        final rows = below > maxFiles
            ? 'the $maxFiles rows shown and ${below - maxFiles} more'
            : 'the first $below rows';
        out.writeln('Failed: $below files are below $limit: $rows.');
      }
    }

    final incomplete = files.where((file) => file.missed > 0).toList();
    if (incomplete.isNotEmpty) {
      out
        ..writeln()
        ..writeln('| File | Coverage | Lines that never ran |')
        ..writeln('| --- | ---: | ---: |');
      for (final file in incomplete.take(maxFiles)) {
        out.writeln(
          '| `${file.path}` | ${_format(file.percent)} % | ${file.missed} |',
        );
      }
      if (incomplete.length > maxFiles) {
        out.writeln('| ... ${incomplete.length - maxFiles} more | | |');
      }
    }

    if (unreported case final unreported?) {
      final where = sources.isEmpty ? 'the sources' : _join(sources);
      final skipped = onlyDirectives.length == 1
          ? '1 file that has only directives '
                '(`import`, `export`, `part`, `library`): nothing in it can run'
          : '${onlyDirectives.length} files that have only directives '
                '(`import`, `export`, `part`, `library`): nothing in them can '
                'run';
      out.writeln();
      if (unreported.isEmpty) {
        final every = failUnreported ? 'Passed: every' : 'Every';
        out.writeln(
          onlyDirectives.isEmpty
              ? '$every file of $where is in the report.'
              : '$every file of $where is in the report, apart from $skipped.',
        );
      } else {
        final count = unreported.length == 1
            ? '1 file'
            : '${unreported.length} files';
        final them = unreported.length == 1 ? 'it' : 'them';
        final are = unreported.length == 1 ? 'It is' : 'They are';
        out
          ..writeln(
            '${failUnreported ? 'Failed, not' : 'Not'} in the report: $count '
            'of $where. No test loaded $them, or '
            'nothing in $them can run. $are not part of the numbers above.',
          )
          ..writeln();
        for (final path in unreported.take(maxFiles)) {
          out.writeln('- `$path`');
        }
        if (unreported.length > maxFiles) {
          out.writeln('- ... ${unreported.length - maxFiles} more');
        }
        if (onlyDirectives.isNotEmpty) {
          out
            ..writeln()
            ..writeln('Not listed: $skipped.');
        }
      }
    }
    return out.toString();
  }

  /// "`lib`", "`lib` and `bin`", "`lib`, `bin` and `tool`".
  static String _join(List<String> names) {
    final quoted = [for (final name in names) '`$name`'];
    if (quoted.length == 1) return quoted.single;
    final last = quoted.removeLast();
    return '${quoted.join(', ')} and $last';
  }

  static String _format(double value) => value.toStringAsFixed(1);
}

/// Compares the [files] of a report with [minimum] percent, leaving out every
/// file whose path matches one of [exclude]. Without [minimum] the total is
/// counted and not judged.
///
/// With [fileMinimum], every counted file has to reach that percentage by
/// itself as well.
///
/// With [sourceFiles], the paths of the files that were written by hand, the
/// result lists the ones the report does not have (see [unreportedFiles]).
/// [sources] are the directories they come from, for the text of the report.
/// The ones in [onlyDirectives] (see `hasOnlyDirectives`) are not listed when
/// they are missing, only counted. With [failUnreported] a listed file fails
/// the gate; that needs [sourceFiles].
CoverageResult checkCoverage(
  List<FileCoverage> files, {
  double? minimum,
  double? fileMinimum,
  List<Glob> exclude = const [],
  Iterable<String>? sourceFiles,
  Iterable<String> onlyDirectives = const [],
  List<String> sources = const [],
  bool failUnreported = false,
}) {
  if (minimum != null && (minimum < 0 || minimum > 100)) {
    throw ArgumentError.value(minimum, 'minimum', 'must be between 0 and 100');
  }
  if (fileMinimum != null && (fileMinimum < 0 || fileMinimum > 100)) {
    throw ArgumentError.value(
      fileMinimum,
      'fileMinimum',
      'must be between 0 and 100',
    );
  }
  if (failUnreported && sourceFiles == null) {
    throw ArgumentError.value(
      failUnreported,
      'failUnreported',
      'needs sourceFiles',
    );
  }
  final missing = sourceFiles == null
      ? null
      : unreportedFiles(sourceFiles, files, exclude: exclude);
  final withoutCode = {for (final path in onlyDirectives) _normalised(path)};
  final counted = [
    for (final file in files)
      if (!exclude.any((glob) => glob.matches(file.path))) file,
  ];
  return CoverageResult(
    minimum: minimum,
    fileMinimum: fileMinimum,
    files: counted,
    excluded: files.length - counted.length,
    unreported: missing?.where((path) => !withoutCode.contains(path)).toList(),
    onlyDirectives: [...?missing?.where(withoutCode.contains)],
    sources: sources,
    failUnreported: failUnreported,
  );
}

/// The [sourceFiles] that are not in [report], sorted and each once, without
/// the ones that match a pattern of [exclude].
///
/// A report has a file only when a test loaded it and something in it can
/// run, so a file nobody tests is missing from it and from every percentage.
///
/// Paths are compared from their end, because the two sides seldom start at
/// the same directory: `example/lib/a.dart` is `lib/a.dart` in a report that
/// was written inside `example`, and a report can also hold whole paths
/// (`/home/runner/work/app/lib/a.dart`).
///
/// A pattern of [exclude] is tried on the path as it was given and on the
/// path the report would have for the file. The patterns are written for
/// the report, and `lib/gen/**` has to leave out `example/lib/gen/a.dart`
/// too. How the report names a file is learnt from the files both sides
/// have: the report says `lib/a.dart` for `example/lib/a.dart`, so it would
/// say `lib/gen/a.dart` here. A report that has none of the source files
/// teaches nothing, and only the path as given is tried.
List<String> unreportedFiles(
  Iterable<String> sourceFiles,
  List<FileCoverage> report, {
  List<Glob> exclude = const [],
}) {
  final reported = [for (final file in report) _normalised(file.path)];
  final missing = <String>{};
  final renames = <_Rename>{};
  for (final source in sourceFiles) {
    final path = _normalised(source);
    var found = false;
    for (final other in reported) {
      if (!_samePlace(path, other)) continue;
      found = true;
      if (path.length > other.length) {
        renames.add((path.substring(0, path.length - other.length), ''));
      } else if (other.length > path.length) {
        renames.add(('', other.substring(0, other.length - path.length)));
      }
    }
    if (!found) missing.add(path);
  }
  bool excluded(String path) {
    if (exclude.any((glob) => glob.matches(path))) return true;
    for (final (from, to) in renames) {
      if (!path.startsWith(from)) continue;
      final inReport = '$to${path.substring(from.length)}';
      if (exclude.any((glob) => glob.matches(inReport))) return true;
    }
    return false;
  }

  return [
    for (final path in missing)
      if (!excluded(path)) path,
  ]..sort();
}

/// The start of a source path and what the report has in its place.
typedef _Rename = (String, String);

/// Forward slashes, and no `./` in front.
String _normalised(String path) {
  var result = path.replaceAll(r'\', '/');
  while (result.startsWith('./')) {
    result = result.substring(2);
  }
  return result;
}

/// Whether one path is the other, or its end from a slash on.
bool _samePlace(String a, String b) =>
    a == b || a.endsWith('/$b') || b.endsWith('/$a');
