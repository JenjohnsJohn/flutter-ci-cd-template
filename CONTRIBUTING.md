# Contributing

Thanks for looking. This repository is meant to be copied: a few workflows and a folder of small
Dart tools that end up in other people's repositories and are read there. Fixes, tests for cases
that are not covered and clearer sentences in the README are welcome.

## Before you write code

- **A check with a wrong result** - a file that was judged wrongly, a number that is off, a
  release that should have passed. Please use the
  [form for it](https://github.com/JenjohnsJohn/flutter-ci-cd-template/issues/new?template=wrong_result.yml).
  The smallest input that shows it is usually all it takes to turn the report into a failing test.
- **A workflow that does not run as described** - there is a
  [second form](https://github.com/JenjohnsJohn/flutter-ci-cd-template/issues/new?template=workflow_problem.yml)
  that asks for the `with:` block and the step that failed.
- **A security problem** - see [SECURITY.md](SECURITY.md), not a public issue.
- **A new check or a new input** - open an issue first and describe the project that needs it:
  what went wrong there, and which build or review would have caught it. A short talk before the
  code saves a pull request that cannot be merged.

## What does not fit

The README explains these under "Decisions". A pull request that changes one of them needs a
reason that is stronger than the one given there.

- **Dependencies at run time.** `tool/ci_tools` has none, so it runs before `pub get` has fetched
  anything for the app and is copied as one folder. `lints` and `test` are its only packages, and
  both are for development.
- **A check that fails for something that works.** A gate that is wrong once a week gets switched
  off. Where the tool cannot know, it lists and leaves the verdict to an option the caller sets.
- **Rules the build does not have.** `check_defines` reads a `.env` file the way the Flutter tool
  does, and `check_arb` stops where `flutter gen-l10n` would stop. A stricter rule of our own
  would fail projects that build.
- **A value in the output.** The reports name keys, files, lines and placeholders. They do not
  print the value of a define or the text of a message.
- **More permissions.** The checks read the repository and nothing else. The release workflow and
  the version check take what their caller grants.

## Setting up

The tools need Dart 3.10 or newer and no Flutter:

```sh
cd tool/ci_tools
dart pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart test
```

The example needs the Flutter version in [`.flutter-version`](.flutter-version). The README has
its commands under "Run it locally"; they are the steps of the workflow, in the same order.

CI runs both on every pull request, and it runs the release workflow and the Flutter version check
as dry runs, so a change to a reusable workflow is tried on the example before it is merged.

## The tools

- **The work is in `lib/src`, the command in `bin`.** A file in `bin` reads the arguments and the
  files, calls the library and prints. What decides pass or fail is a function that takes text
  and gives back a result, so most of its tests need no files and no process.
- **Every change in behaviour comes with a test that fails without it.** For a reader (lcov,
  `.env`, `.arb`, `l10n.yaml`, the Dart scanner) the useful tests are the odd inputs: an empty
  file, a line without an end, the same key twice, a comment inside a string.
- **A command has a test that runs it.** The `*_cli_test.dart` files start the tool with
  `Process.runSync` in a temporary folder and look at the exit code and the output. A new option
  gets one there.
- **Exit codes mean the same in every tool.** `0` passed, `1` the check did not pass (for the
  version check: a newer Flutter is out), `2` the tool could not do its work: wrong arguments, a
  file that is missing or cannot be read. The message for `2` goes to stderr.
- **No network.** The version check reads a file that the workflow downloaded, so the tests run
  without a connection.
- **The report is written for the summary page of a run.** It is what most people will see of a
  failed check, so it says which file and which key, and what would make it pass.

## The workflows

- **Inputs reach a script through `env:`** and are quoted there. A branch name, a tag or a path is
  never pasted into a `run:` block with `${{ }}`.
- **A new input has a default that keeps today's behaviour.** Callers copied the file at some
  commit and call it with the inputs of that day.
- **Try it in `ci.yml`.** A new input is set in the `example` job where that is possible, so the
  path through the workflow runs in every pull request. If the example needs a file for it, add
  the file.
- **An input that needs another one gets a line in "Check the inputs".** That first step of
  `flutter-checks.yml` fails a call that sets it alone. The script of the step is taken out of
  the workflow file and run with bash by `tool/ci_tools/test/workflow_inputs_test.dart`, so the
  line gets a test there as well.
- **A list or a path the step reads gets a `spaces` line there too**, so a value of only spaces
  fails the call instead of turning a step on with nothing to read. The test file has the list of
  these inputs and fails when the step reads one that has no such line.
- **A step whose script decides something gets a test that runs the script.** "Find the Flutter
  version" has `tool/ci_tools/test/workflow_flutter_version_test.dart`, "Find the tag" of the
  release workflow has `workflow_find_tag_test.dart`: the script is taken out of the workflow
  file and run with bash in a temporary folder that stands for the repository. The helpers that
  cut a step out of a workflow are in `tool/ci_tools/test/workflow_step.dart`; they count on the
  layout the workflows have (a step starts with six spaces and a dash, the script stands below
  `run: |`). A step that only calls a tool is tested through the tool.
  "Check define files" and "Check translations" of `flutter-checks.yml` build the arguments of
  their tool from the inputs and change the folder before they start it. They have
  `workflow_tool_steps_test.dart`: a stand-in for `dart` on the PATH writes down the folder it
  was called in and its arguments, so a test there says what a new input hands to the tool.
  "Compare the pinned version with the newest stable" of `flutter-version.yml` has two files:
  `workflow_compare_version_test.dart` puts a stand-in for `dart` on the PATH and looks at what
  the step hands to it, `workflow_compare_version_tool_test.dart` runs the step with the tool
  itself. A change to what `check_flutter` prints or to its exit codes shows in the second one.
  "Open the issue" has `workflow_open_issue_test.dart`, with a stand-in for `gh` that writes
  down how it was called and prints the titles the test gives it: nothing is sent to GitHub.
- **Actions are named by their major version tag**, as the ones in use are. SECURITY.md says why
  that is the choice here and what a stricter repository does instead.

## The README

The README is the documentation; there is no other. A new option gets its paragraph in the
section of its tool, with an example of the output, and a choice that could have gone the other
way gets one entry under "Decisions": what was chosen and the reason, in two or three sentences.

## Pull requests

- One change per pull request, on a branch, with
  [Conventional Commits](https://www.conventionalcommits.org/) messages (`feat:`, `fix:`,
  `docs:`, `test:`, `ci:`, `chore:`).
- Say in the description what you ran and anything you could not check. "Not run next to
  `flutter gen-l10n`" is a useful sentence.
- There are no releases and no changelog for the repository itself. `example/CHANGELOG.md` belongs
  to the example and is there for the release check to read.

## Licence

By contributing you agree that your contribution is licensed under the [MIT licence](LICENSE).
