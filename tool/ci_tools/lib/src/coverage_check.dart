import 'glob.dart';
import 'lcov.dart';

/// The outcome of comparing a coverage report with a minimum.
class CoverageResult {
  CoverageResult({
    required this.minimum,
    this.fileMinimum,
    required List<FileCoverage> files,
    required this.excluded,
  }) : files = List.unmodifiable(files.toList()..sort(_leastCoveredFirst));

  static int _leastCoveredFirst(FileCoverage a, FileCoverage b) {
    final byPercent = a.percent.compareTo(b.percent);
    return byPercent != 0 ? byPercent : a.path.compareTo(b.path);
  }

  /// Lowest percentage of all counted lines together that passes.
  final double minimum;

  /// Lowest percentage a single counted file may have, or null when files
  /// are not judged one by one.
  final double? fileMinimum;

  /// The files that count, least covered first.
  final List<FileCoverage> files;

  /// Number of files left out by an exclude pattern.
  final int excluded;

  int get found => files.fold(0, (sum, file) => sum + file.found);

  int get hit => files.fold(0, (sum, file) => sum + file.hit);

  /// Line coverage of all counted files in percent; 100 when nothing counts.
  double get percent => found == 0 ? 100 : hit * 100 / found;

  /// Whether all counted lines together reach [minimum].
  ///
  /// The comparison uses the line counts, not a rounded percentage: 79.96 %
  /// is shown as "80.0 %" but does not pass a minimum of 80.
  bool get totalPassed => hit * 100 >= minimum * found;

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

  /// Whether the gate passes: the total reaches [minimum] and no file is
  /// below [fileMinimum].
  bool get passed => totalPassed && belowFileMinimum.isEmpty;

  /// A Markdown report: one line with the verdict for the total, one for
  /// the single files when there is a [fileMinimum], and a table of the
  /// files that have lines which never ran, at most [maxFiles] of them.
  ///
  /// The table is sorted least covered first, so the files below the
  /// minimum for a single file are its first rows.
  String toMarkdown({int maxFiles = 10}) {
    final out = StringBuffer()
      ..writeln('### Coverage')
      ..writeln()
      ..writeln(
        '${totalPassed ? 'Passed' : 'Failed'}: ${_format(percent)} % of '
        '$found lines ran (minimum ${_format(minimum)} %). '
        '${files.length} files counted, $excluded excluded.',
      );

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
    return out.toString();
  }

  static String _format(double value) => value.toStringAsFixed(1);
}

/// Compares the [files] of a report with [minimum] percent, leaving out every
/// file whose path matches one of [exclude].
///
/// With [fileMinimum], every counted file has to reach that percentage by
/// itself as well.
CoverageResult checkCoverage(
  List<FileCoverage> files, {
  required double minimum,
  double? fileMinimum,
  List<Glob> exclude = const [],
}) {
  if (minimum < 0 || minimum > 100) {
    throw ArgumentError.value(minimum, 'minimum', 'must be between 0 and 100');
  }
  if (fileMinimum != null && (fileMinimum < 0 || fileMinimum > 100)) {
    throw ArgumentError.value(
      fileMinimum,
      'fileMinimum',
      'must be between 0 and 100',
    );
  }
  final counted = [
    for (final file in files)
      if (!exclude.any((glob) => glob.matches(file.path))) file,
  ];
  return CoverageResult(
    minimum: minimum,
    fileMinimum: fileMinimum,
    files: counted,
    excluded: files.length - counted.length,
  );
}
