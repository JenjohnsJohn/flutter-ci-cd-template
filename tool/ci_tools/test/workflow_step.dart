/// Takes one step out of a workflow file of this template, for the tests
/// that run a step's script the way GitHub Actions does.
///
/// The workflows are read as lines, not as YAML: `ci_tools` has no
/// dependency for that, and the files keep one layout – a step starts with
/// six spaces and a dash, its script stands below `run: |`.
library;

/// The lines of the step whose first line is [name], for example
/// `      - name: Find the tag`, up to the next step.
List<String> stepLines(List<String> lines, String name) {
  final start = lines.indexOf(name);
  if (start < 0) return const [];
  final rest = lines.sublist(start + 1);
  final end = rest.indexWhere((line) => line.startsWith('      - '));
  return end < 0 ? rest : rest.sublist(0, end);
}

/// The text below `run: |` of the step, without its indentation.
String stepScript(List<String> lines, String name) {
  final step = stepLines(lines, name);
  final run = step.indexOf('        run: |');
  if (run < 0) return '';
  return [
    for (final line in step.sublist(run + 1))
      if (line.startsWith('          ')) line.substring(10) else '',
  ].join('\n');
}

/// The names in `${{ inputs.<name> }}` of the step's `env:`.
List<String> stepInputs(List<String> lines, String name) {
  final input = RegExp(r'\$\{\{ inputs\.([a-z0-9-]+) \}\}');
  return [
    for (final line in stepLines(lines, name))
      for (final match in input.allMatches(line)) match.group(1)!,
  ];
}
