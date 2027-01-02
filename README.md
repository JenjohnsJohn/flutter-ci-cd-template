# flutter-ci-cd-template

[![CI](https://github.com/JenjohnsJohn/flutter-ci-cd-template/actions/workflows/ci.yml/badge.svg)](https://github.com/JenjohnsJohn/flutter-ci-cd-template/actions/workflows/ci.yml)

CI/CD building blocks for Flutter projects, written to be copied into a repository and read in one sitting.

> Status: the pull-request checks, the coverage gate, the release check, the release workflow, the weekly Flutter version check, the one file for the pinned Flutter version, the check of the define files, with each other and with the code, and the check of the translations are done. Build and signing lanes are next (see [Roadmap](#roadmap)).

## What is in it

| Path | What it does |
| --- | --- |
| `.github/workflows/flutter-checks.yml` | Reusable workflow: install with the lockfile enforced, format, analyze, test, coverage gate. Compares the define files of the flavours with each other and with the code, and the translations with their template file, when asked to. |
| `.github/workflows/flutter-release.yml` | Reusable workflow for a release that starts from a tag: release check, release notes, GitHub release. Has a dry run. |
| `.github/workflows/flutter-version.yml` | Reusable workflow: compares the pinned Flutter version with the newest stable and opens an issue when a newer one is out. Has a dry run. |
| `.github/workflows/flutter-version-weekly.yml` | Runs the version check every Monday for this repository. |
| `.flutter-version` | The Flutter version this repository pins, as its one line. The checks and the version check read it. |
| `tool/ci_tools` | Small Dart command-line tools: the coverage gate, the release check, the Flutter version check, the check of the define files and the check of the translations. No dependencies at run time. |
| `.github/workflows/ci.yml` | The CI of this repository: tests `ci_tools`, runs the checks on `example/`, and the release workflow and the version check as dry runs. |
| `example` | A very small Flutter app, so every change to the workflow is tried out before it is merged. `example/config` holds its define files, once as JSON and once as `.env`, and `example/lib/l10n` two `.arb` files, with `example/l10n.yaml` saying where they are. |

## Use it

1. Copy `.github/workflows/flutter-checks.yml` and `tool/ci_tools` into your repository.
2. Write the Flutter version you build with into `.flutter-version` in the root of the repository (see [The pinned Flutter version](#the-pinned-flutter-version)).
3. Call the workflow:

```yaml
# .github/workflows/ci.yml
name: CI

on:
  push:
    branches: [main]
  pull_request:

concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true

jobs:
  checks:
    uses: ./.github/workflows/flutter-checks.yml
    with:
      min-coverage: 80
```

| Input | Default | Meaning |
| --- | --- | --- |
| `working-directory` | `.` | Directory of the `pubspec.yaml` to check (for a monorepo, call the workflow once per package). |
| `flutter-version` | the version in the file | Wins over the file. For one job that needs another version. Only spaces fails the job. |
| `flutter-version-file` | `.flutter-version` | File with the version as its one line, counted from the root of the repository. Without the input and without `.flutter-version`, the latest of the channel is installed. A file with another name has to be there. |
| `flutter-channel` | `stable` | |
| `min-coverage` | `0` (off) | Lowest line coverage in percent of all files together that passes. At `0` the total is shown and not judged. |
| `min-file-coverage` | `0` (off) | Lowest line coverage in percent a single file may have. See [The coverage gate](#the-coverage-gate). |
| `coverage-exclude` | generated code | Globs of files that do not count, separated by spaces. |
| `coverage-source` | empty (off) | Directories with the code that should be tested, usually `lib`, separated by spaces. Their Dart files that are not in the coverage report are listed. See [The coverage gate](#the-coverage-gate). |
| `coverage-fail-unreported` | `false` | Whether a file of that list fails the check. Needs `coverage-source`. |
| `define-files` | empty (off) | The files for `--dart-define-from-file`, one per flavour, separated by spaces. JSON or `.env`. See [The define files](#the-define-files). |
| `define-optional` | empty | Keys that may be missing from some of those files, separated by spaces. |
| `define-source` | empty (off) | Directories or files of Dart code, usually `lib`, separated by spaces. The keys the code asks for are compared with the define files. Needs `define-files`. |
| `arb-directory` | empty (off) | Directory of the `.arb` files, usually `lib/l10n`. See [The translations](#the-translations). |
| `arb-l10n-yaml` | empty (not read) | The `l10n.yaml` of `flutter gen-l10n`. Turns the check on and gives it directory, template and escaping. |
| `arb-template` | what `l10n.yaml` names, else `app_en.arb` | The file the messages are written in first, by its name inside that directory. |
| `arb-allow-untranslated` | `false` | A message without a translation is listed and does not fail the check. |
| `arb-use-escaping` | `false` | Set it when `l10n.yaml` has `use-escaping: true` and `arb-l10n-yaml` is not used. |
| `ci-tools-directory` | `tool/ci_tools` | Where you copied the tool to. |
| `timeout-minutes` | `15` | |

An input that needs another one fails the job at its first step when the other is missing, before anything is installed: `coverage-fail-unreported` without `coverage-source`, `define-source` or `define-optional` without `define-files`, and `arb-template`, `arb-allow-untranslated` or `arb-use-escaping` without `arb-directory` or `arb-l10n-yaml`. The run names each of them in an annotation:

```
coverage-fail-unreported is set and coverage-source is not. Without it coverage-fail-unreported has no effect: set coverage-source as well, or take coverage-fail-unreported out.
```

The same step fails for a list or a path that is set to nothing but spaces, tabs or line ends: `coverage-source`, `define-files`, `define-optional`, `define-source`, `arb-directory`, `arb-l10n-yaml` and `arb-template`. Such a value turns its step on and gives it nothing to read: `define-source: ' '` compared no code with the define files and the job was green, `coverage-source: ' '` next to a minimum listed no file. The annotation names the input once:

```
define-source is set to nothing but spaces. Give it a value, or take define-source out.
```

A project without a minimum yet can start with the list of untested files alone:

```yaml
jobs:
  checks:
    uses: ./.github/workflows/flutter-checks.yml
    with:
      coverage-source: lib
```

The summary then shows the total without a verdict and the Dart files of `lib` that no test loaded (see [The coverage gate](#the-coverage-gate)).

## The pinned Flutter version

Pin the version. An unpinned build turns red on the day a new Flutter comes out. The pin is one line in one file, `.flutter-version` in the root of the repository:

```
3.50.3
```

The checks install this version, and the weekly version check compares it with the newest stable. To move to another Flutter version, change that line. Nothing else names the version.

The file holds a full version such as `3.50.3` or `3.52.0-0.2.pre`, without a `v` in front. Space and line ends around it do not count. A file that is empty, has more than one line or holds something else fails the run with a message that says what to write.

Each workflow looks for the version in this order:

1. The `flutter-version` input, when the caller gives one. Space around it does not count; apart from that `flutter-checks.yml` passes it on as it is, so a range such as `3.x` works there. `flutter-version.yml` compares, so it needs a full version. In both, an input of only spaces, or with a space or a line end inside it, fails the run.
2. The file named by `flutter-version-file`, `.flutter-version` by default.
3. With neither: `flutter-checks.yml` installs the latest of the channel, as it did before the file existed, and `flutter-version.yml` fails, because it has nothing to compare.

A workflow that already passes `flutter-version` keeps working and does not need the file.

The latest of the channel is the answer for a repository without `.flutter-version` only. A call that sets `flutter-version-file` to another name means that file, and `flutter-checks.yml` fails when it is not there:

```
flutter-version-file names flutter.txt, and the repository has no such file. The path is counted from the root of the repository, not from working-directory.
```

The path starts at the root of the repository, also in a call with `working-directory: app`: a file that lies next to the app's `pubspec.yaml` is named `app/flutter.txt`. With an empty `flutter-version-file` the checks read no file at all.

## The coverage gate

`flutter test --coverage` writes `coverage/lcov.info`, and the gate reads it:

```sh
dart run tool/ci_tools/bin/check_coverage.dart --min 80 --exclude '**/*.g.dart' coverage/lcov.info
```

```
### Coverage

Passed: 97.4 % of 38 lines ran (minimum 80.0 %). 2 files counted, 0 excluded.

| File | Coverage | Lines that never ran |
| --- | ---: | ---: |
| `lib/main.dart` | 96.8 % | 1 |
```

On GitHub Actions the same report is added to the summary page of the run, so a failed gate says which files to look at without opening the log. Exit codes: `0` passed, `1` below a minimum (or, with `--fail-unreported`, a file that is not in the report), `2` wrong arguments or an unreadable report.

A total hides things. A project at 90 % can hold a file of which hardly a line ever ran, as long as the files around it are well covered. `--min-file` sets a second minimum that every counted file has to reach by itself:

```sh
dart run tool/ci_tools/bin/check_coverage.dart --min 80 --min-file 50 coverage/lcov.info
```

```
### Coverage

Passed: 94.3 % of 422 lines ran (minimum 80.0 %). 14 files counted, 0 excluded.

Failed: 1 file is below 50.0 %, the minimum for a single file: the first row.

| File | Coverage | Lines that never ran |
| --- | ---: | ---: |
| `lib/src/retry.dart` | 31.3 % | 11 |
| `lib/src/api.dart` | 74.5 % | 13 |
```

Each minimum gets its own verdict, and the gate fails when either does. The table is sorted least covered first, so the files below the minimum are its first rows. Files left out with `--exclude` are not judged, and a file without executable lines is never below. In the workflow the input is `min-file-coverage`; either input alone turns the gate on.

A short file moves in large steps: one line of four that never ran is 75 %. Set the minimum for a single file well below the one for the total.

A file that no test loads is not in the report at all, so neither minimum knows about it: a screen nobody wrote a test for costs the total nothing. `--source` names the directory with the code that should be tested, and the Dart files below it that the report does not have are listed:

```sh
dart run tool/ci_tools/bin/check_coverage.dart --min 80 --source lib coverage/lcov.info
```

```
### Coverage

Passed: 95.2 % of 42 lines ran (minimum 80.0 %). 3 files counted, 0 excluded.

| File | Coverage | Lines that never ran |
| --- | ---: | ---: |
| `lib/main.dart` | 93.5 % | 2 |

Not in the report: 2 files of `lib`. No test loaded them, or nothing in them can run. They are not part of the numbers above.

- `lib/src/payment_sheet.dart`
- `lib/src/repository.dart`
```

A file in which nothing can run is never in a report, however well the code around it is tested, and the report cannot tell it from the forgotten screen. One kind can be told from its text: a file that holds nothing but `import`, `export`, `part` and `library` lines, like `lib/my_package.dart` with its exports. The tool reads the files that are missing, does not list that kind and says how many there were:

```
Every file of `lib` is in the report, apart from 1 file that has only directives (`import`, `export`, `part`, `library`): nothing in it can run.
```

It only says so when it is sure. A directive with an annotation in front, or a file it cannot read, stays in the list. A file with an interface and nothing else stays there as well, because telling it apart takes a parser; give such files to `--exclude`.

By itself the list does not fail the gate. Once it is empty, `--fail-unreported` keeps it that way: a new file that no test loads fails the check with exit code `1`, and the line starts with "Failed, not in the report:".

```sh
dart run tool/ci_tools/bin/check_coverage.dart --min 80 --source lib --fail-unreported coverage/lcov.info
```

Paths are compared from their end, so `--source example/lib` finds `lib/main.dart` of a report that was written inside `example`. A pattern of `--exclude` is tried on a missing file twice, on the path below `--source` and on the path the report would have for it, so `--exclude 'lib/gen/**'` leaves out `example/lib/gen/api.dart` as well. How the report names a file is learnt from the files both sides have; a report with none of them teaches nothing, and only the path below `--source` is tried.

In the workflow the inputs are `coverage-source`, relative to the working directory, which turns the step on without a minimum as well, and `coverage-fail-unreported`.

`--min` can be left out when `--min-file` or `--source` is there. The total is then shown and not judged, and its line has no verdict:

```
83.3 % of 6 lines ran. 2 files counted, 0 excluded.
```

In the workflow that is a job with `min-coverage` at `0`: the step runs without `--min`. `--min 0` written out is still a minimum and keeps its "Passed". With none of `--min`, `--min-file` and `--source` there is nothing to check, and the tool stops with exit code `2`.

## The release check

A release starts with a tag, and three places have to agree before anything is built from it: the tag, the `version:` in `pubspec.yaml` and the changelog.

```sh
dart run tool/ci_tools/bin/check_release.dart --tag v1.4.0 --notes release-notes.md
```

When they agree, the command prints the changelog section of that version, and `--notes` writes it to a file for the release page or the store's "What's new". When they do not, it lists everything that is wrong:

```
check_release: v1.5.0 cannot be released yet.
- The tag says 1.5.0, the pubspec says 1.4.0.
- The changelog has no "## 1.5.0" section.
```

On GitHub Actions the tag is read from `GITHUB_REF_NAME`, so the first step of a workflow that runs on `push: tags: ['v*']` is one line. Exit codes: `0` consistent, `1` something disagrees, `2` wrong arguments or an unreadable file.

## The release workflow

`.github/workflows/flutter-release.yml` runs the release check and then creates the GitHub release, with the changelog section as its text. Copy it next to `flutter-checks.yml` and call it when a version tag is pushed:

```yaml
# .github/workflows/release.yml
name: Release

on:
  push:
    tags: ['v*']

permissions:
  contents: write

jobs:
  release:
    uses: ./.github/workflows/flutter-release.yml
```

| Input | Default | Meaning |
| --- | --- | --- |
| `working-directory` | `.` | Directory of the `pubspec.yaml` and `CHANGELOG.md` to release. |
| `tag` | the tag that started the run | |
| `dry-run` | `false` | Check and write the release notes, create nothing. Without a tag it uses the pubspec version, and fails when the pubspec is missing or has none. |
| `ci-tools-directory` | `tool/ci_tools` | Where you copied the tool to. |
| `timeout-minutes` | `10` | |

The outputs `tag` and `build-number` (the run number of the workflow) are there for the build job that follows.

The first step, "Find the tag", decides which tag is checked and says so in its log: `Tag v1.4.0, from the tag input.`, `from the tag that started the run.` or, in a dry run without a tag, `from the version in example/pubspec.yaml.` The `tag` input wins over the tag that started the run. What a tag has to look like is the release check's question, so `nightly` is handed on and fails there with the other problems. Three things stop the step itself, each with one annotation:

```text
::error::Not started by a tag and no tag input given.
::error::A dry run without a tag reads the version of app/pubspec.yaml, and the repository has no such file. working-directory is counted from the root of the repository.
::error::A dry run without a tag reads the version of app/pubspec.yaml, and it has none. Give the pubspec a version, or pass a tag.
```

A tag with a line break in it stops the step as well, so the `tag` output is always one line.

Called with `dry-run: true` from the pull-request workflow, it asks of every commit whether it could be released: a version bump without its changelog section fails the pull request, not the release day. This repository does that for `example/` (see `ci.yml`), and the notes appear on the summary page of the run. The step that creates the release has not run in this repository yet, because the template itself has no version tags.

## The Flutter version check

A pinned Flutter version is only safe as long as somebody notices that a newer one is out. `check_flutter` compares the pin with Flutter's own list of releases:

```sh
curl -fsSL -o releases.json https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json
dart run tool/ci_tools/bin/check_flutter.dart --report report.md releases.json
```

```
Flutter 3.50.3 is out (pinned: 3.50.2)
```

The line it prints is written as the title of an issue, and `--report` writes the body: both versions, the release date, the Dart version that ships with it, whether it is a patch or a new stable release, and a short checklist. On GitHub Actions the report is also added to the summary page of the run. Exit codes: `0` up to date, `1` a newer stable is out, `2` wrong arguments or a file that is not the list of releases.

Without `--pinned`, the pin is read from `.flutter-version` in the directory the command runs in, or from the file named by `--version-file`. `--pinned 3.50.2` gives the version directly and wins over the file. Space around it does not count; of only spaces, or with a space or a line end inside it, it ends with exit code `2`, because the line the command prints has to stay one line. Text stuck to the version (`3.50.2beta`, `3.50.2.1`) ends with exit code `2` as well: only the three numbers would be compared, and the rest would be printed as if it had been. A `v` in front and a part that starts with `-` or `+` (`3.52.0-0.2.pre`) are taken. The example above ran in a repository whose `.flutter-version` says `3.50.2`.

A pin that is ahead of stable, a beta for example, counts as up to date, and the line says what it is:

```
Flutter 3.52.0-0.2.pre is newer than the newest stable, 3.50.3.
```

A pin with the three numbers of the stable and a part after them gets `Flutter 3.50.3-0.1.pre has the numbers of the newest stable, 3.50.3.`; whether such a build is older or newer than the stable is not worked out. Only a pin that is the stable itself gets `Flutter 3.50.3 is the newest stable.`

`.github/workflows/flutter-version.yml` does this on a schedule and opens the issue. Copy it next to the other two and call it once a week:

```yaml
# .github/workflows/flutter-version-weekly.yml
name: Flutter version (weekly)

on:
  schedule:
    - cron: '17 6 * * 1'
  workflow_dispatch:

permissions:
  contents: read
  issues: write

jobs:
  flutter:
    uses: ./.github/workflows/flutter-version.yml
```

| Input | Default | Meaning |
| --- | --- | --- |
| `flutter-version` | the version in the file | The version the project pins, a full one such as `3.50.2`. Wins over the file. Only spaces fails the job. |
| `flutter-version-file` | `.flutter-version` | File with the pinned version as its one line. |
| `dry-run` | `false` | Compare and write the report, but open no issue. |
| `releases-url` | Flutter's list for Linux | Where the list of releases is downloaded from. |
| `ci-tools-directory` | `tool/ci_tools` | Where the tool lives in your repository, counted from its root. A folder without `bin/check_flutter.dart` fails the job. |

The outputs are `up-to-date` (`true` or `false`) and `title`, for a job that wants to do something else with the answer, a chat message for example.

Three things to know:

- One Flutter release gives one issue. Before it opens one, the workflow looks for an issue with the same title, open or closed.
- The issue asks for one change: the line in `.flutter-version`. The checks of that pull request then run on the new version, so the same pull request shows whether the update is safe. When the version came from the `flutter-version` input, the issue asks to change it where the workflows are called.
- GitHub turns scheduled workflows off in a public repository that has had no activity for 60 days. A check that has gone quiet is worth a look in the Actions tab.

## The define files

An app with flavours usually keeps one file per flavour and hands it to the build:

```sh
flutter build appbundle --dart-define-from-file=config/prod.json
```

```json
{
  "API_URL": "https://api.example.com",
  "ANALYTICS": true,
  "RETRIES": 3
}
```

The app reads the values with `String.fromEnvironment`, `bool.fromEnvironment` and `int.fromEnvironment`. None of them fails when a key is not there. A key that was added to `dev.json` and forgotten in `prod.json` builds without a warning, and the production app runs with the default value. `check_defines` compares the files with each other:

```sh
dart run tool/ci_tools/bin/check_defines.dart config/dev.json config/prod.json
```

```
### Define files

Failed: 2 problems.

- "ANALYTICS" is true/false in config/dev.json and text in config/prod.json.
- "SENTRY_DSN" is in config/dev.json but not in config/prod.json. The app would use its default value there.

| Key | `config/dev.json` | `config/prod.json` |
| --- | --- | --- |
| `ANALYTICS` | true/false | text |
| `API_URL` | text | text |
| `RETRIES` | number | number |
| `SENTRY_DSN` | text | missing |
```

It checks three things:

- Every key is in every file. `--optional DEBUG_MENU` names a key that may be missing from some of them.
- A key has the same kind of value in every file where it is: text, a whole number or `true`/`false`. `"true"` in quotes is text.
- Every value is one of those three. A list, an object, `null` and a number with a fraction are reported.

The report names keys and kinds of values. It never prints a value. On GitHub Actions it is also added to the summary page of the run. Exit codes: `0` everything agrees, `1` it does not, `2` wrong arguments, a file that cannot be read or a source path that does not exist.

In the checks, give the files to `flutter-checks.yml`, with paths that start at the working directory:

```yaml
jobs:
  checks:
    uses: ./.github/workflows/flutter-checks.yml
    with:
      define-files: config/dev.json config/staging.json config/prod.json
      define-optional: DEBUG_MENU
      define-source: lib
```

The step runs before the dependencies are installed, so a forgotten key fails the pull request in the first seconds. This repository does it for the two files in `example/config` and the code in `example/lib`.

The three lists are split at spaces and line ends, and every name reaches the tool as it was written. A star is not filled in: `define-files: config/*.json` hands over that one name, and the step fails with `check_defines: config/*.json does not exist` (exit code `2`). Name the files one by one, so a new flavour is compared once somebody adds its file to the list. The script of the step is run by `tool/ci_tools/test/workflow_tool_steps_test.dart`, with a stand-in for `dart` that writes down where it was called and with what.

### The keys the code asks for

Files that agree with each other can still disagree with the code. `String.fromEnvironment('API_URI')` with a typing mistake in the name builds, and every flavour runs with the default value. With `--source` the tool also reads the Dart code and compares its calls of `String.fromEnvironment`, `int.fromEnvironment`, `bool.fromEnvironment` and `bool.hasEnvironment` with the files:

```sh
dart run tool/ci_tools/bin/check_defines.dart --source lib config/dev.json config/prod.json
```

```
### Defines the code asks for

Failed: 2 problems.

- "API_URI" is read in lib/src/api.dart:8 with String.fromEnvironment and is in no define file. The app would always use its default value.
- "RETRIES" is read in lib/src/api.dart:9 with int.fromEnvironment, but its value in config/prod.json is text that is not a whole number. The app would use its default value there.

| Key | Read with | Where |
| --- | --- | --- |
| `API_URI` | `String.fromEnvironment` | `lib/src/api.dart:8` |
| `RETRIES` | `int.fromEnvironment` | `lib/src/api.dart:9` |

In the files and not asked for by the code that was searched: `API_URL`.
```

Two things fail the check:

- The code asks for a key that no file has. A key named with `--optional` may be in no file, for example one that is only set by hand with `--dart-define`.
- The code reads a key with `int.fromEnvironment` or `bool.fromEnvironment` and a file has a value that cannot be read that way. `"30"` in quotes can be read as a number and `"true"` as true/false, because every define reaches the app as text; `"30s"` and `"yes"` cannot. Reading a number with `String.fromEnvironment` is fine.

Two things are listed and do not fail it:

- A key that is in the files and that the code does not ask for. A Gradle script or an Xcode build setting can read a define as well, and the tool does not look there.
- A call whose key is not one plain text, such as `String.fromEnvironment(name)` or `'PRE_$suffix'`. The tool reads the code and does not run it, so it names the place and leaves it at that.

Comments and the text of strings are not searched, so a call that is only mentioned in a doc comment does not count. The code is read as text, without the analyzer: a call through a tear-off (`const read = String.fromEnvironment;`) is not seen.

One limit: only Dart code is read, not the native build files of Android and iOS.

### `.env` files

`--dart-define-from-file` also takes a file with one `KEY=value` per line, and `check_defines` reads it by the rules of the Flutter tool:

```sh
dart run tool/ci_tools/bin/check_defines.dart --source lib config/dev.env config/prod.env
```

```
# config/prod.env
API_URL=https://api.example.com
ANALYTICS=true
RETRIES=3            # per request
APP_TITLE="Bookings # beta"
BUILD_LABEL="2026"
```

- Flutter decides by the text of a file, not by its name: text that starts with `{` is JSON, everything else is read as lines. The tool does the same. Only a file whose name ends in `.json` is always read as JSON, so that a mistake in it gets a message about JSON.
- Empty lines and lines that start with `#` do not count. A key is made of letters, digits and `_` and does not start with a digit.
- A value can stand in `"`, `'` or backquotes. The quotes are taken off and nothing inside them is changed.
- After a value in quotes, and after a value without quotes that has no space in it, a `#` starts a comment.

Every value of such a file reaches the app as text, so the kind of a value is a matter of how it is written, as in a JSON file. A value without quotes that is a whole number or `true`/`false` counts as that. A value in quotes is text. `RETRIES=3` in one file and `RETRIES=three` in another is reported, and `BUILD_LABEL="2026"` next to `BUILD_LABEL="next"` is not. JSON files and `.env` files can be compared with each other.

Two things in a `.env` file are reported that Flutter builds without a word:

- A key that is in the file twice. The later line wins.
- A value without quotes that has a space and a `#` in it, such as `APP_TITLE=My app # shown in the header`. Flutter keeps the rest of the line, and the comment becomes part of the title. In quotes it works.

Two things stop the tool with exit code `2`, because they stop the build too: a line that is not `KEY=value` (`export KEY=value` is one), and a value that starts with `"""`. The message names the file and the number of the line and does not repeat the line.

The example has its two flavours in both forms (`example/config/dev.json`, `dev.env`, `prod.json`, `prod.env`), and the CI of this repository hands all four to the check. An app keeps one form.

A define file is not a place for a secret. Its values are compiled into the app and can be read out of it again, and the file is committed.

## The translations

An app that is translated with `flutter gen-l10n` keeps one `.arb` file per language. The messages are written in one of them first, the template, and the others follow. A message that was added to `app_en.arb` and not yet to `app_de.arb` builds, and the German app shows that one text in English. `check_arb` compares every translation with the template:

```sh
dart run tool/ci_tools/bin/check_arb.dart lib/l10n
```

```
### Translations

Failed: 3 problems.

- lib/l10n/app_de.arb has no text for 2 messages of lib/l10n/app_en.arb: `cancelBooking`, `seatsLeft`. The app shows the text of the template there.
- lib/l10n/app_de.arb has 1 message that lib/l10n/app_en.arb does not have: `oldTitle`. Nothing in the app asks for it.
- "greeting" in lib/l10n/app_fr.arb uses {nmae}, which the message in lib/l10n/app_en.arb does not have (it has {name}).

| File | Messages | Not translated | Not in the template |
| --- | ---: | ---: | ---: |
| `lib/l10n/app_en.arb` (template) | 14 | | |
| `lib/l10n/app_de.arb` | 12 | 2 | 1 |
| `lib/l10n/app_fr.arb` | 14 | 0 | 0 |

Listed, and not counted as problems:

- "greeting" in lib/l10n/app_fr.arb does not use {name}.
- "welcome" in lib/l10n/app_fr.arb does not use {name}.
```

Seven things fail the check:

- A message of the template that a translation does not have. An empty text counts as not there. With `--allow-untranslated` it is listed and does not fail, for a team that merges the English text first and gets the translations later.
- A message in a translation that the template does not have, usually what is left of a key that was renamed.
- A placeholder in a translation that the template message does not have. `{count}` inside the cases of a plural or a select is read as well as a plain `{name}`.
- A message whose braces do not add up, such as `Hello {name`.
- A plural or a select without the case `other`, in the template or in a translation: `{count, plural, one{One seat}}` has no text for 2. The message syntax asks for `other` in every plural, select and selectordinal, also in a select that names every value in use today.
- An `@@locale` that the name of its file does not end with, and two files of one locale. `app_fr.arb` that starts as a copy of `app_de.arb` often keeps `"@@locale": "de"`. `flutter gen-l10n` stops for both as well; this check says it before the dependencies are installed and names the file in the summary. Letters are compared without their case, `pt-BR` is not `pt_BR`, and a name without an underscore (`german.arb`) says nothing about a locale, so its entry is taken as it is. A file without the entry is not judged.
- A placeholder whose `type` in the `@key` entry does not fit what a message does with it. A plural needs `num` or `int`, so `double` does not pass; a select needs `String`; a date or a time such as `{day, date, ::yMd}` needs `DateTime`. A placeholder that is used in two of these ways fails as well, in one file or in two. `flutter gen-l10n` stops for each of them with one sentence that names neither the message nor the file, and this check names both. A placeholder without a type passes, because `flutter gen-l10n` then takes the type that fits. A translation that describes the placeholder in its own `@key` entry is judged by that entry, every other file by the entry of the template.

```
- "seatsLeft" in lib/l10n/app_de.arb has a plural on {count} without the case `other`, the text for every value that the other cases do not name.
- "seatsLeft" in lib/l10n/app_en.arb has a plural on {count}, and "@seatsLeft" in lib/l10n/app_en.arb gives {count} the type `String`. flutter gen-l10n stops for a plural on anything but `num` or `int`.
- {count} of "seatsLeft" is used in a plural (lib/l10n/app_en.arb) and in a select (lib/l10n/app_fr.arb). flutter gen-l10n stops for a placeholder with more than one of these uses.
```

Four things are listed and do not fail it:

- A translation that leaves out a placeholder of the template. "Hello {name}" can be "Willkommen" in another language, and it can be a mistake. The tool cannot tell which.
- An `@key` entry whose message `key` is not in the same file, usually what is left when a message was renamed or removed and its description stayed. Nothing reads it, so it is listed and no more. Entries of the file itself, such as `@@locale`, are left alone.
- A placeholder that the `@key` entry describes under `placeholders` and the message of the same file does not use, usually what is left when the text was changed and its description was not.
- A placeholder that the message uses and its `@key` entry leaves out, when the entry describes others: the text got a new placeholder and the description did not. An entry that describes no placeholder at all is left alone, because it does not set out to list them.

```
- "@greeting" in lib/l10n/app_en.arb describes {day}, which the message does not use.
- "@seats" in lib/l10n/app_en.arb does not describe {room}, which the message uses.
```

The directory is `lib/l10n` and the template `app_en.arb` when nothing else is said, as for `flutter gen-l10n`; `--template app_de.arb` names another file of the directory. With `--use-escaping`, text between single quotes that starts with a brace is plain text, and `''` is one quote.

A project that sets `arb-dir`, `template-arb-file` or `use-escaping` in its `l10n.yaml` does not have to say it twice:

```sh
dart run tool/ci_tools/bin/check_arb.dart --l10n-yaml l10n.yaml
```

The tool takes those three options from the file. `arb-dir` counts from the directory of `l10n.yaml`, wherever the tool is started. What the command line says wins: a directory, `--template`, `--use-escaping`. The file is read line by line as `key: value` and not as YAML in full, which is enough for a file of flat options; one of the three keys that stands there twice, has no value on its line, or a `use-escaping` that is neither `true` nor `false`, ends the run with exit code `2` and a message that says which. Without `--l10n-yaml` no `l10n.yaml` is read, also when one lies next to the `pubspec.yaml`.

The report names keys and placeholders and no text of a message. Exit codes: `0` the translations agree with the template, `1` they do not, `2` wrong arguments, no template file, a file that is not JSON or an `l10n.yaml` that cannot be used.

In the checks, give the directory to `flutter-checks.yml`, or the `l10n.yaml`:

```yaml
jobs:
  checks:
    uses: ./.github/workflows/flutter-checks.yml
    with:
      arb-directory: lib/l10n
      # or, for a project with an l10n.yaml:
      # arb-l10n-yaml: l10n.yaml
```

With both, the directory of the input is used and the rest comes from the file. The step reads the `.arb` files and `l10n.yaml` and nothing else, so it runs before the dependencies are installed. This repository does it for the two files in `example/lib/l10n`, found through `example/l10n.yaml`. The example app does not generate its localisations from them: the files are there so that the step runs on real files in every pull request.

What the tool does not check: that a plural has the cases its language needs beyond `other` (`few` and `many` in Polish, for example), that the text between the braces of a date or a number is a format that exists, and what stands inside an `@` entry beyond the names of its placeholders and their `type` where a plural, a select, a date or a time uses them: the `format` of a number or a date, for example, or a `type` that is not the name of a Dart type. A `selectordinal` is not compared with a type, because `flutter gen-l10n` does not read one.

## Decisions

- **A reusable workflow, not a composite action.** The checks are one job with its own runner, time limit and permissions. `workflow_call` keeps that in one file, and the calling workflow stays a few lines long.
- **`flutter pub get --enforce-lockfile`.** CI tests the versions that were committed. Without it a dependency released this morning can fail a pull request that did not touch it.
- **`analyze --fatal-infos`.** Lints are either on or off. Infos that do not fail the build pile up until nobody reads them.
- **The coverage gate is a Dart script, not `lcov` + `awk`.** It runs on every runner that has Flutter, needs no `apt-get`, and it has tests. The glob for excluded files and the lcov reader are about 150 lines together.
- **Lines are counted from the `DA` records.** A source file appears in the report once per test file that loaded it, with its own `LF`/`LH` totals. Adding those up counts lines twice, so the tool merges the records per file first.
- **No rounding in the verdict.** 79.96 % is printed as "80.0 %" and still fails a minimum of 80, because the comparison uses the line counts.
- **Two minimums, two verdicts.** With `--min-file` the report says "Passed" or "Failed" once for the total and once for the single files. One word for both would send the reader to the wrong number.
- **No verdict for a number nobody asked about.** A job that only lists the files without a test, or only sets a minimum for single files, has no minimum for the total. Its summary used to start with "Passed:" and end with "(minimum 0.0 %)", whatever the percentage was, and a "Passed" next to a low number reads as approval. Without `--min` the line is the numbers alone.
- **A file that is not in the report is listed, and fails only when asked to.** It may be untested, or it may hold nothing that can run, and an lcov report does not say which. A gate that fails for a file of exports gets switched off, and then it no longer finds the screen without a test. So files of only directives are recognised and left out, the rest is a list to read, and `--fail-unreported` is for the project that has emptied it.
- **Files of only directives are recognised by reading the text, without a parser.** The tool has no dependencies at run time, and the analyzer package would be its largest by far. The reader strips comments, takes the strings out and accepts a file only when every statement is a directive it knows; anything else counts as code. When in doubt it leaves a harmless file in the list rather than take a file with code out of it.
- **Generated code is excluded by default** (`*.g.dart`, `*.freezed.dart`, generated localisations). It is not written by hand and should not move the number in either direction.
- **`permissions: contents: read`.** The checks only read the repository.
- **The release check runs first and reports everything at once.** A tag that does not match the pubspec should fail in seconds, before a build that takes twenty minutes, and one run should be enough to see all that has to be fixed.
- **A dry run that finds no version says so itself.** Without a tag, a dry run makes one from the pubspec version. A pubspec without a version used to give the tag `v`, and the release check answered `The tag "v" is not a version such as v1.4.0.` – true, and no help to somebody who never wrote a tag. A missing pubspec ended the step with a line from `sed` and no annotation. Both are now errors of "Find the tag" that name the file. The step still does not judge a version it did find: that stays with the release check, which lists everything at once.
- **The release workflow asks for no permissions itself.** The caller grants `contents: write` for a real release and nothing beyond reading for a dry run, so the pull-request workflow keeps its read-only token.
- **Inputs reach the scripts through `env:`.** A tag name is text somebody else chose; it is never pasted into a shell script.
- **An input that would do nothing fails the job.** `define-source` without `define-files` used to skip the step, and the job was green with no key compared; the person who set it believed otherwise. The first step of `flutter-checks.yml` now stops such a call, which turns a call that was green red. That is the one place where a change may break a caller: the green was not telling the truth. The script of the step is run by `tool/ci_tools/test/workflow_inputs_test.dart`.
- **Only spaces is a mistake, not another way to write empty.** The step could have read `' '` as empty and gone on. It fails instead: someone wrote that input and expects it to do something, and a job that goes on without it is green for the wrong reason again. `coverage-exclude` is not looked at, because only spaces there excludes nothing, which is what an empty value says as well.
- **The version check reads a file and does not download it.** The download is one `curl` line in the workflow. The tool stays without dependencies, its tests need no network, and a failed download is `curl`'s error, not a stack trace.
- **The newest stable is the one the list names, not the highest number.** Flutter's list marks the current stable by its commit hash. A fix for the previous stable can be published after a new stable, so sorting by date would be wrong, and the highest version is only the fallback.
- **A closed issue is an answer.** The search for an existing issue includes closed ones. Whoever closes "Flutter 3.50.3 is out" without changing the pin has decided to skip that release, and the workflow does not open it again a week later. The next release has a new title.
- **A long list of issues still finds the title.** The step used to write the titles into a pipe for `grep` to read. `grep` stops at the first line that is the title, and in a list longer than a pipe holds (about 64 KB, which 1000 issues with long titles reach) the writer was cut off there. Under `pipefail` that counted as "no such issue", so the step opened a second issue for the same release, and another one a week later. `gh issue list` names the newest issues first, so the title of last week's issue is near the front, which is the case that went wrong. Found with a stand-in for `gh`, not seen in a repository: a list of 68 KB with the title first opened a second issue in 8 of 40 runs, one of 218 KB in every run. The list is now handed to `grep` as its input (`<<<`). The script of the step is run by `tool/ci_tools/test/workflow_open_issue_test.dart`, where `gh` is a stand-in that writes down how it was called, so nothing is sent to GitHub. The step looks at the newest 1000 issues, open and closed; an older issue with the title is not seen.
- **The pinned version is a file, not an input repeated in every caller.** Two lines that have to change together are changed apart sooner or later, and then the checks run on one version while the weekly check watches another. The input stays as an override, so a workflow that passes it keeps working.
- **A version file that was named has to exist.** Without `.flutter-version` the checks install the latest of the channel, so a repository can use the workflow before it pins anything. A call with `flutter-version-file: tooling/flutter.txt` has pinned something, and when that file was missing (a typing mistake, or a path counted from `working-directory`) the job installed the latest all the same and was green on a version nobody chose. It fails now. The default name is the one exception because the workflow cannot tell `.flutter-version` written by the caller from the default. The script of the step is run by `tool/ci_tools/test/workflow_flutter_version_test.dart`.
- **A `flutter-version` of only spaces is a mistake, not "no input".** It comes from an expression that came out empty next to a space, or from a quoted blank in the caller. The step used to hand the space on to the action that installs Flutter, and a line end inside the input wrote a second line into the outputs of the step. Now space around the input does not count, and an input of only spaces, or with a space or a line end inside it, fails before anything is installed. The version file does not stand in: the caller set the input. A range such as `3.x` still goes through, so the input is not held to the form of a full version as the file is.
- **The weekly check holds its `flutter-version` input to one word as well.** There the version ends up in the title of the issue, and the title in the outputs of the step. `3.48.0` with a line end and `up-to-date=true` behind it used to write that second line into the outputs, a second `up-to-date` behind the one the step had written for a newer stable. The step now fails for such an input before it starts anything, `check_flutter` refuses it on its own (exit code `2`), and a release in Flutter's list whose version has a line end inside is passed over. The script of the step is run by `tool/ci_tools/test/workflow_compare_version_test.dart`, with a stand-in for `dart`. `workflow_compare_version_tool_test.dart` runs the same script with the tool itself, in a copy of `tool/ci_tools` and over a small list of releases, so the `title` and `up-to-date` a caller reads are the ones `check_flutter` gives: for a pin that is the newest stable, one ahead of it, one behind it, and for a list or a version file that cannot be read (exit code `2`, no outputs).
- **The weekly check looks for the tool before it starts it.** With `ci-tools-directory` pointing at another folder, or `tool/ci_tools` not copied, the step ended with ``The directory `tools/ci` does not exist.`` from `dart pub get`: true, and no word about which input to change. The step now fails with an error that names the input and the file it looked for, and an empty input gets its own message instead of a search in `/bin`. The steps of the other two workflows still leave this to `dart pub get`. The same test file runs it.
- **"Is the newest stable" is said only of the stable.** Up to date means there is nothing to do, and for a beta pin or a pin the downloaded list does not have yet that is right. The line used to be the same for all of them: `Flutter 3.52.0-0.2.pre is the newest stable.` – in the log and on the summary page of the run, under a green tick. The exit code and the `up-to-date` output are unchanged; the sentence now says which of the three cases it is.
- **A `v` in the version file is an error, not something to strip.** The line is handed to the action that installs Flutter as it is. The tool and the workflow accept the same text, and the message shows the version without the `v`.
- **A newer Flutter does not fail a run.** Exit code `1` of the check is turned into an output, and only `2` stops the job. A red scheduled run would say "the check is broken", which is a different message from "there is something to update".
- **The define files are compared with each other, without a schema file.** A list of expected keys would be a third place to keep up to date. The files of the other flavours already say what is expected.
- **A different kind of value is a problem, not only a missing key.** `bool.fromEnvironment` gives its default for a value that is not `true` or `false`, and `int.fromEnvironment` does the same for text that is not a number. Like a missing key, that builds without a warning.
- **The code is read as text, not with the analyzer.** Finding `String.fromEnvironment('KEY')` needs comments and strings to be skipped and nothing else. A small scanner does that, the tool stays without dependencies, and it runs before `pub get`. What it cannot name it lists instead of guessing.
- **A key the code does not ask for is listed, not failed.** A define can be read by a Gradle script as well. A check that fails for something that works gets switched off.
- **A `.env` file is read by Flutter's rules, not by those of a shell or of a dotenv library.** The three do not agree: no `export`, no `$VAR` that is filled in, no `\n` that becomes a line end, and a value with a space needs no quotes. The check is only worth something when it reads what the build reads, so the reader follows the code of the Flutter tool.
- **The report of the define files never shows a value.** The summary page of a run is read by more people than the file, and the table is useful without the values.
- **The translations are compared with the template, not with each other.** The generated code is made from the template file, so that file says which messages exist. A key that only a translation has is a leftover, and it is reported as one.
- **`@@locale` is compared with the name of the file by its letters, without a list of languages.** `flutter gen-l10n` looks for the first part of the name that is a known language; the tool has no such list and asks only whether the name ends with the entry. That passes a few files the build would stop for (`"@@locale": "BR"` in `app_pt_BR.arb`) and is meant to fail none the build accepts.
- **The type of a placeholder is judged only where the build would stop.** `num` or `int` for a plural, `String` for a select and `DateTime` for a date or a time are what the code of `flutter gen-l10n` asks for (read in Flutter 3.50.3), and the tool repeats exactly that. It has no opinion on the type of a placeholder that is only shown.
- **A missing translation fails the check unless the caller says otherwise.** The build does not fail for it, so without the check the first person to see the English sentence in the German app is a user. A team that translates after merging turns that one part off and still gets the list.
- **A placeholder that is left out is listed, not failed.** Some sentences do not need the name in every language. A placeholder the template does not have is always wrong, and that one fails.
- **A plural without `other` fails, and the other cases are not judged.** `other` is the one case every language has, so its absence is a mistake in any file. Which of `one`, `few` and `many` a language needs is a table per language, and this tool does not carry one.
- **The build number is not part of the comparison.** `1.4.0+37` in the pubspec matches the tag `v1.4.0`: the number after the `+` belongs to one build, and CI will set it. A tag with a build number is rejected for the same reason.

## Run it locally

```sh
# the tool
cd tool/ci_tools
dart pub get
dart test

# the example, with the same steps as the workflow
cd ../../example
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-infos
flutter test --coverage
dart run ../tool/ci_tools/bin/check_coverage.dart --min 90
dart run ../tool/ci_tools/bin/check_defines.dart --source lib config/dev.json config/prod.json config/dev.env config/prod.env
dart run ../tool/ci_tools/bin/check_arb.dart lib/l10n
```

## Roadmap

- Build jobs for Android and iOS with flavours and `--dart-define-from-file`, caching for pub, Gradle and CocoaPods
- Use the `build-number` output in the build jobs (`--build-number`)
- Fastlane lanes for TestFlight and Play internal testing, with a signing guide (placeholders only, no real keys)
- `codemagic.yaml` with notes on what differs from GitHub Actions

## Problems

Two issue forms ask for what is needed to look into a report: one for [a check with a wrong result](https://github.com/JenjohnsJohn/flutter-ci-cd-template/issues/new?template=wrong_result.yml), one for [a workflow that does not run as described](https://github.com/JenjohnsJohn/flutter-ci-cd-template/issues/new?template=workflow_problem.yml). An input that can run a command, a permission that is too wide or a value that shows up in a log is a security problem: [SECURITY.md](SECURITY.md) says what counts and how to report it.

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) says what fits and what does not, how to run the checks, and what a change to a tool or to a workflow should come with. A new check or a new input starts with an issue.

## Licence

[MIT](LICENSE)
