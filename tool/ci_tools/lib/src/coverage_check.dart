import 'glob.dart';
import 'lcov.dart';

/// The outcome of comparing a coverage report with a minimum.
class CoverageResult {
  CoverageResult({
    required this.minimum,
    required List<FileCoverage> files,
    required this.excluded,
  }) : files = List.unmodifiable(files.toList()..sort(_leastCoveredFirst));

  static int _leastCoveredFirst(FileCoverage a, FileCoverage b) {
    final byPercent = a.percent.compareTo(b.percent);
    return byPercent != 0 ? byPercent : a.path.compareTo(b.path);
  }

  /// Lowest percentage that passes.
  final double minimum;

  /// The files that count, least covered first.
  final List<FileCoverage> files;

  /// Number of files left out by an exclude pattern.
  final int excluded;

  int get found => files.fold(0, (sum, file) => sum + file.found);

  int get hit => files.fold(0, (sum, file) => sum + file.hit);

  /// Line coverage of all counted files in percent; 100 when nothing counts.
  double get percent => found == 0 ? 100 : hit * 100 / found;

  /// Whether the coverage reaches the minimum.
  ///
  /// The comparison uses the line counts, not a rounded percentage: 79.96 %
  /// is shown as "80.0 %" but does not pass a minimum of 80.
  bool get passed => hit * 100 >= minimum * found;

  /// A Markdown report: one line with the verdict and a table of the files
  /// that have lines which never ran, at most [maxFiles] of them.
  String toMarkdown({int maxFiles = 10}) {
    final out = StringBuffer()
      ..writeln('### Coverage')
      ..writeln()
      ..writeln(
        '${passed ? 'Passed' : 'Failed'}: ${_format(percent)} % of $found '
        'lines ran (minimum ${_format(minimum)} %). '
        '${files.length} files counted, $excluded excluded.',
      );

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
CoverageResult checkCoverage(
  List<FileCoverage> files, {
  required double minimum,
  List<Glob> exclude = const [],
}) {
  if (minimum < 0 || minimum > 100) {
    throw ArgumentError.value(minimum, 'minimum', 'must be between 0 and 100');
  }
  final counted = [
    for (final file in files)
      if (!exclude.any((glob) => glob.matches(file.path))) file,
  ];
  return CoverageResult(
    minimum: minimum,
    files: counted,
    excluded: files.length - counted.length,
  );
}
