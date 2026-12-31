# ADR 0001: Run the mutation gate after the merge

**Status:** Accepted
**Date:** 2026-12-31
**Ticket:** DEMO-24
**Author:** Craig Hunt

## Context

`verify.yml` ran four jobs on every pull request, and one of them ran Stryker
over Domain and Application. On the DEMO-11 pull request the other three jobs
took 34, 44, and 53 seconds. Mutation took 21 minutes 47 seconds. Every push to
a pull request waited on it.

## Decision

`mutation.yml` runs the mutation gate on every push to `main` and on demand
through `workflow_dispatch`. `verify.yml` keeps the other three jobs on the pull
request. The break threshold of 70 in `stryker-config.json` and the
`mutation-report` artifact stay as they were.

## Consequences

- The gate's earlier scores carry no information. See the next section.
- A pull request waits on three jobs that each take under a minute.
- A score below 70 turns the run on `main` red after the merge instead of
  blocking it. The run belongs to the commit that caused it, so the cause needs
  no search.
- A change to the rules or their tests can run the gate before merging, by
  starting the workflow against its branch.
- A merge that touches only documentation still pays for a run. Nobody waits on
  it, and standard runners cost nothing on a public repository.

## The gate could not fail

Proving that the moved job still failed below 70 showed that it never could. Two
faults hid each other:

- Stryker compiles its own types into the assembly it mutates.
  `DomainNamespacesStayInsideTheDomainAssembly` rejected them, so that one test
  killed all 132 mutants in the last pull request run and the score read 100%.
- With that test out of the way, the VSTest runner killed nothing. `TaskTitle`
  mutants survived while the `TaskTitle` tests ran. The same tests killed the
  same mutants under the Microsoft.Testing.Platform runner.

The architecture test now skips the namespace Stryker generates, `Stryker` plus
fifteen random letters and digits, and `stryker-config.json` selects the
Microsoft.Testing.Platform runner, which Stryker 5.0.0 labels a preview. The
first real measurement: 113 of 132 mutants killed, 85.6%, in under six minutes
on a developer machine. A method added with no test survived every mutation,
where the old configuration reported it killed.

Stryker runs every suite in the solution, whatever `test-projects` lists, so the
web and integration suites count toward the score and the run needs Docker.

## Alternatives considered

- **Keep it on the pull request.** Blocks a bad score before it lands, but makes
  every push wait on the slowest job.
- **A nightly schedule.** `react-standards` and `master-agenda` do this. GitHub
  disables scheduled workflows in a public repository that goes quiet, and it
  disabled the one in `react-standards` on 2026-11-20. This repository is public
  and can sit unchanged for weeks, so the gate would switch itself off. While
  running, it would also score the same unchanged commit every night.
- **On demand only.** Enforces nothing unless somebody remembers to start it.
- **A pull request filtered to the Domain and Application paths.** The pull
  requests that change the rules would still wait on it, and the filter would
  need every other input to the score listed too: package versions, the SDK pin,
  the tool manifest, and the Stryker configuration.
- **Limit the suites with `test-case-filter` or a smaller solution file.** The
  Microsoft.Testing.Platform runner ignored the filter, and Stryker 5.0.0
  crashed when run against a nested solution.
