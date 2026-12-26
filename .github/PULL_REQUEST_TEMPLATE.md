<!--
Thanks for the pull request. Short answers are fine, and anything that does
not apply can go. CONTRIBUTING.md has the background for the list below.
-->

## What changes

<!-- What a check or a workflow does differently, seen from a repository that copied it. -->

## Why

<!-- The project where it went wrong or was awkward before. A linked issue is enough. -->

## Checked

- [ ] In `tool/ci_tools`: `dart format .`, `dart analyze --fatal-infos` and `dart test` are clean
- [ ] A change in behaviour has a test that fails without it
- [ ] A new option has a test that runs the command (`*_cli_test.dart`)
- [ ] Exit codes are as before: `0` passed, `1` did not pass, `2` could not run
- [ ] The output shows no value of a define and no text of a message
- [ ] A new workflow input has a default that keeps today's behaviour, reaches its script
      through `env:`, and is used by the `example` job in `ci.yml` where that is possible
- [ ] `tool/ci_tools` still has no dependencies at run time
- [ ] The README says what the code does now, with a "Decisions" entry for a choice that could
      have gone the other way

## Not checked

<!-- Anything you could not run or are unsure about. "Nothing" is a fine answer. -->
