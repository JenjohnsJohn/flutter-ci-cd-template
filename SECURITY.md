# Security

This repository is copied, not installed: the workflows and `tool/ci_tools` end up in other
repositories and run there with that repository's token. A mistake here is repeated in every copy.

## Supported versions

Fixes go to `main`. There are no releases and no version branches. Whoever copied a file gets a fix
by copying it again, and the commit that fixes a security problem says so in its message.

## What counts

- **An input that is run as a command.** Branch names, tag names, paths, keys and the lines of
  `.flutter-version` are text somebody else can choose. The workflows hand them to their scripts
  through `env:` and quote them there. A value that reaches a shell, an expression or the arguments
  of `gh` in a way that lets it run something is a security problem.
- **A workflow that asks for more than it uses.** The checks need `contents: read`. The release
  workflow and the Flutter version check leave the permissions to their caller: `contents: write`
  for a real release, `issues: write` for the weekly check, nothing beyond reading for a dry run.
  A step that works with less than its job has is worth a report, and so is a permission that a
  pull request from a fork could make use of.
- **A value in a log.** `check_defines` reports keys and kinds of values and never a value, and its
  messages about a `.env` file name a line by its number. Output that shows the value of a define,
  a line of a define file or the content of a file it was not asked to read is a security problem.
- **Input that makes a tool run without end** or use memory out of proportion to its size: a
  coverage report, a changelog, a define file, a Dart file, Flutter's list of releases.

## What does not count

- A check with a wrong result: a key that was not found, a release that should have passed, a
  coverage number that is off. That is a bug, and there is an issue form for it.
- Secrets in a define file. The values of `--dart-define-from-file` are compiled into the app and
  the file is committed, so a secret does not belong there. The README says so; the tool cannot
  know which value is one.
- The actions the workflows call (`actions/checkout`, `subosito/flutter-action`,
  `dart-lang/setup-dart`). They are named by their major version tag, which their maintainers can
  move. A repository whose rules ask for it can pin each one to a commit instead. A problem inside
  one of them belongs to its own repository.

## Reporting

Please do not put the details in a public issue.

1. If the repository shows **Report a vulnerability** under the *Security* tab, use it. The report
   is private.
2. Otherwise open an issue titled "Security report" with no details. You get an answer there with a
   private way to send them.

Please include the file and the commit you copied, how the workflow is called (the `with:` block
is enough) and the input that causes the problem. You can expect a first answer within a week.
