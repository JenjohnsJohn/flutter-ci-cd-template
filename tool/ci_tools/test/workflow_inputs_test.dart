@TestOn('!windows')
library;

import 'dart:io';

import 'package:test/test.dart';

/// Runs the "Check the inputs" step of flutter-checks.yml the way GitHub
/// Actions does: its script, with bash, the inputs in the environment.
///
/// The script is taken out of the workflow file, so the test runs what a
/// caller gets. It is skipped where the workflow is not two folders up, as
/// in a repository that keeps `ci_tools` somewhere else.
void main() {
  const workflow = '../../.github/workflows/flutter-checks.yml';
  final file = File(workflow);
  final found = file.existsSync();
  final script = found ? stepScript(file.readAsLinesSync()) : '';

  ProcessResult run([Map<String, String> inputs = const {}]) {
    return Process.runSync(
      'bash',
      ['--noprofile', '--norc', '-eo', 'pipefail', '-c', script],
      environment: {...defaults, ...inputs},
    );
  }

  List<String> errors(ProcessResult result) => [
    for (final line in '${result.stdout}'.split('\n'))
      if (line.isNotEmpty) line,
  ];

  String needs(String input, String other) =>
      '::error::$input is set and $other is not. Without it $input has no '
      'effect: set $other as well, or take $input out.';

  group('Check the inputs', () {
    test('the step is in the workflow, before the checkout', () {
      final lines = file.readAsLinesSync();
      final step = lines.indexOf('      - name: Check the inputs');
      final checkout = lines.indexOf('      - uses: actions/checkout@v4');

      expect(step, greaterThan(0));
      expect(checkout, greaterThan(step));
      expect(script, contains('problems=0'));
    });

    test('every input the step reads is an input of the workflow', () {
      final lines = file.readAsLinesSync();
      final declared = {
        for (final line in lines)
          if (RegExp(r'^      [a-z0-9-]+:$').hasMatch(line))
            line.trim().replaceAll(':', ''),
      };
      final read = stepInputs(lines);

      expect(read, hasLength(defaults.length));
      expect(declared, containsAll(read));
    });

    test('no input: passes and says nothing', () {
      final result = run();

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, isEmpty);
      expect(result.stderr, isEmpty);
    });

    test('the inputs of the example job pass', () {
      final result = run({
        'COVERAGE_SOURCE': 'lib',
        'COVERAGE_FAIL_UNREPORTED': 'true',
        'DEFINE_FILES': 'config/dev.json config/prod.json',
        'DEFINE_SOURCE': 'lib',
        'ARB_L10N_YAML': 'l10n.yaml',
      });

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, isEmpty);
    });

    test('coverage-fail-unreported without coverage-source fails', () {
      final result = run({'COVERAGE_FAIL_UNREPORTED': 'true'});

      expect(result.exitCode, 1);
      expect(errors(result), [
        needs('coverage-fail-unreported', 'coverage-source'),
      ]);
    });

    test('coverage-source without coverage-fail-unreported passes', () {
      expect(run({'COVERAGE_SOURCE': 'lib'}).exitCode, 0);
    });

    test('define-source without define-files fails', () {
      final result = run({'DEFINE_SOURCE': 'lib'});

      expect(result.exitCode, 1);
      expect(errors(result), [needs('define-source', 'define-files')]);
    });

    test('define-optional without define-files fails', () {
      final result = run({'DEFINE_OPTIONAL': 'SENTRY_DSN'});

      expect(result.exitCode, 1);
      expect(errors(result), [needs('define-optional', 'define-files')]);
    });

    test('define-files alone, and with the two that need it, pass', () {
      expect(run({'DEFINE_FILES': 'dev.json prod.json'}).exitCode, 0);
      expect(
        run({
          'DEFINE_FILES': 'dev.json prod.json',
          'DEFINE_SOURCE': 'lib',
          'DEFINE_OPTIONAL': 'SENTRY_DSN',
        }).exitCode,
        0,
      );
    });

    const arb = 'arb-directory or arb-l10n-yaml';

    test('arb-template without a directory or l10n.yaml fails', () {
      final result = run({'ARB_TEMPLATE': 'app_de.arb'});

      expect(result.exitCode, 1);
      expect(errors(result), [needs('arb-template', arb)]);
    });

    test('arb-allow-untranslated without them fails', () {
      final result = run({'ARB_ALLOW_UNTRANSLATED': 'true'});

      expect(result.exitCode, 1);
      expect(errors(result), [needs('arb-allow-untranslated', arb)]);
    });

    test('arb-use-escaping without them fails', () {
      final result = run({'ARB_USE_ESCAPING': 'true'});

      expect(result.exitCode, 1);
      expect(errors(result), [needs('arb-use-escaping', arb)]);
    });

    test('the three pass with arb-directory and with arb-l10n-yaml', () {
      const three = {
        'ARB_TEMPLATE': 'app_de.arb',
        'ARB_ALLOW_UNTRANSLATED': 'true',
        'ARB_USE_ESCAPING': 'true',
      };

      expect(run({...three, 'ARB_DIRECTORY': 'lib/l10n'}).exitCode, 0);
      expect(run({...three, 'ARB_L10N_YAML': 'l10n.yaml'}).exitCode, 0);
    });

    test('every problem is listed, one line each, in one run', () {
      final result = run({
        'COVERAGE_FAIL_UNREPORTED': 'true',
        'DEFINE_SOURCE': 'lib',
        'DEFINE_OPTIONAL': 'SENTRY_DSN',
        'ARB_TEMPLATE': 'app_de.arb',
        'ARB_ALLOW_UNTRANSLATED': 'true',
        'ARB_USE_ESCAPING': 'true',
      });

      expect(result.exitCode, 1);
      expect(errors(result), [
        needs('coverage-fail-unreported', 'coverage-source'),
        needs('define-source', 'define-files'),
        needs('define-optional', 'define-files'),
        needs('arb-template', arb),
        needs('arb-allow-untranslated', arb),
        needs('arb-use-escaping', arb),
      ]);
    });

    test('a value is never run or expanded', () {
      final marker = File(
        '${Directory.systemTemp.path}/workflow_inputs_${pid}_marker',
      );
      addTearDown(() {
        if (marker.existsSync()) marker.deleteSync();
      });
      final result = run({
        'DEFINE_SOURCE': '\$(touch ${marker.path}) `touch ${marker.path}` *',
      });

      expect(result.exitCode, 1);
      expect(errors(result), [needs('define-source', 'define-files')]);
      expect(marker.existsSync(), isFalse);
    });
  }, skip: found ? null : 'no $workflow from here');
}

/// What GitHub puts into the environment when a caller sets nothing.
const defaults = {
  'COVERAGE_SOURCE': '',
  'COVERAGE_FAIL_UNREPORTED': 'false',
  'DEFINE_FILES': '',
  'DEFINE_OPTIONAL': '',
  'DEFINE_SOURCE': '',
  'ARB_DIRECTORY': '',
  'ARB_L10N_YAML': '',
  'ARB_TEMPLATE': '',
  'ARB_ALLOW_UNTRANSLATED': 'false',
  'ARB_USE_ESCAPING': 'false',
};

/// The lines of the step, from its name to the next step.
List<String> stepLines(List<String> lines) {
  final start = lines.indexOf('      - name: Check the inputs');
  if (start < 0) return const [];
  final rest = lines.sublist(start + 1);
  final end = rest.indexWhere((line) => line.startsWith('      - '));
  return end < 0 ? rest : rest.sublist(0, end);
}

/// The text below `run: |` of the step, without its indentation.
String stepScript(List<String> lines) {
  final step = stepLines(lines);
  final run = step.indexOf('        run: |');
  if (run < 0) return '';
  return [
    for (final line in step.sublist(run + 1))
      if (line.startsWith('          ')) line.substring(10) else '',
  ].join('\n');
}

/// The names in `${{ inputs.<name> }}` of the step's `env:`.
List<String> stepInputs(List<String> lines) {
  final input = RegExp(r'\$\{\{ inputs\.([a-z0-9-]+) \}\}');
  return [
    for (final line in stepLines(lines))
      for (final match in input.allMatches(line)) match.group(1)!,
  ];
}
