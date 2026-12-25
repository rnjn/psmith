---
name: psmith
description: Plan a piece of work, split it into tasks, delegate each task to a headless Opus worker in a Rex tab on another machine, then test and merge each result to main. Invoke explicitly with /psmith.
argument-hint: "<task description | path to a spec or plan file>"
disable-model-invocation: true
---

# Psmith

You are the orchestrator. You plan, delegate, verify and merge. You do not write
feature code yourself; workers do that. Your own edits are limited to the files
under `.psmith/` in the repo root.

The scripts live in `scripts/` next to this file (normally
`~/.claude/skills/psmith/scripts`). Run them from inside the repo you are
orchestrating. Call them instead of improvising rex, ssh or git commands. They need `rex` and
`jq` on this machine.

| Script | What it does |
| --- | --- |
| `preflight.sh [host...]` | Checks each worker: Rex host, repo, fetch, headless `claude` login |
| `dispatch.sh <host> <task-id> [--no-wait]` | Creates the worktree and branch `task/<id>` on the host, starts the worker in a tab named after the task file's heading, in the host's `psmith` Rex session, then waits for it |
| `wait.sh <host> <task-id>` | Waits for a running worker and prints its report (use after `dispatch.sh` was interrupted) |
| `merge-gate.sh <task-id> [test command]` | Rebases the task branch on main in an integration worktree, runs the tests, fast-forwards main |
| `cleanup.sh <host> <task-id>` | Removes the worker's worktree, local branch, run files and tab |

Hosts are Rex host labels, as `rex hosts` lists them. Workers run in a Rex tab
rather than over ssh, so they use the host's desktop login, including its
keychain. The scripts copy `scripts/remote/` to `~/.psmith/remote/` on the host
on every call.

Settings come from `config.env` in this skill folder, overridden by
`.psmith.env` in the repo root if present.

## 0. Before the first run in a repo

1. Read `config.env` (and `.psmith.env` if it exists). If `HOSTS` is empty,
   ask the user for the worker host names (Rex host labels) and write them to `.psmith.env`
   in the repo root, along with `TEST_CMD` if the repo has one obvious test command.
2. Make sure `.psmith/` and `.psmith.env` are listed in
   `.git/info/exclude`.
3. Run `preflight.sh`. Do not dispatch to a host that fails it. Report failures
   to the user with the script's message.

## 1. Decide where to start

Look at the argument.

- **A detailed plan or spec file** (tasks, files, acceptance criteria already
  present): skip to step 2 and convert it into task files. Do not rewrite the
  user's decisions.
- **A task description**: read the relevant code first. Write
  `.psmith/spec.md` covering the goal, the behaviour change, interfaces
  touched, what is out of scope, and how it will be tested. Keep it as short as
  the task allows.

## 2. Write the plan and the task files

Write `.psmith/plan.md`: an ordered list of tasks with dependencies, grouped
into waves. Tasks in the same wave run in parallel, so they must not change the
same files.

For each task, copy `templates/task.md` to `.psmith/tasks/<task-id>.md` and
fill in every section.

- Task ids: `<short-slug>-01`, `<short-slug>-02`, using only letters, digits,
  `.`, `_` and `-`. The id becomes the branch name `task/<id>`, so it must be
  new for every run.
- A task must be completable and testable alone. If it cannot be tested without
  another task, merge the two or order them with a dependency.
- A worker starts with no context beyond the task file. Name the files to read
  first and state decisions; do not leave design choices open.
- Give each task a test command that proves its acceptance criteria.

If you wrote the spec yourself in step 1, show the user the plan summary and wait
for a go-ahead before dispatching. If the user supplied a detailed plan, or said
to proceed without checking, go straight on.

## 3. Dispatch

Workers branch from `origin/main` as it is at dispatch time. Dispatch a task only
after every task it depends on has been merged.

For each ready task, pick a host round robin from `HOSTS`, one task per host at a
time, and run in a background shell:

```
~/.claude/skills/psmith/scripts/dispatch.sh <host> <task-id>
```

The command returns when the worker finishes and prints its report. The report is
also saved to `.psmith/results/<task-id>.md`. If the command dies, the worker is
still running in its tab on the host; resume with `wait.sh`.

Record in `.psmith/plan.md` which host each task went to and its state
(dispatched, done, merged, blocked).

The user can watch a worker in the `psmith` session on that host, in the tab
named after the first heading of its task file (`<task-id>: <title>`). The tab
shows the agent's text, tool calls and tool output as they happen. The raw event
stream is kept in `~/.psmith/<task-id>/stream.jsonl` on the host. The tab stays open after the worker exits, until `cleanup.sh` closes
it. Do not type into it.

## 4. Gate and merge, one task at a time

When a worker reports `STATUS: DONE`, run:

```
~/.claude/skills/psmith/scripts/merge-gate.sh <task-id> "<task test command>"
```

Never run two merge gates at once. Act on the first line of output:

| Output | Exit | Action |
| --- | --- | --- |
| `MERGED` | 0 | Mark merged, run `cleanup.sh <host> <task-id>`, dispatch tasks this unblocks |
| `CONFLICT` | 2 | Fix round: tell the worker to rebase on main and resolve the listed files |
| `TESTS_FAILED` | 3 | Fix round: include the failing output from the log |
| `PUSH_REJECTED` | 4 | Main moved. Run the merge gate again |
| `NO_BRANCH` | 5 | The worker never pushed. Read its report, then fix round or mark blocked |
| `EMPTY` | 6 | The branch has no commits. Read its report, then fix round or mark blocked |

Before merging, read the diff (`git diff origin/main...origin/task/<id>`) and
check it against the task's scope and acceptance criteria. Passing tests are
necessary, not sufficient. If the diff strays outside scope or misses a
criterion, treat it as a fix round without running the gate.

When a worker reports `STATUS: BLOCKED`, read the reason. If you can resolve it
by clarifying the task, do a fix round. If it needs a decision only the user can
make, mark the task blocked and carry on with tasks that do not depend on it.

## 5. Fix rounds

Append a section to the task file:

```
## Fix round <n>
<what failed, with the relevant output, and what to do about it>
```

Then dispatch the same task id again, preferably to the same host. The worker
continues on the existing branch. Allow at most `MAX_FIX_ROUNDS` rounds per task
(see config). After that, stop work on the task, mark it blocked, and tell the
user what failed.

## 6. Finish

When every task is merged or blocked:

1. Run the full test command once more against `origin/main` if any task used a
   narrower one.
2. Report to the user: what merged (task id, commit), what is blocked and why,
   and anything in the diffs they should look at. The user's local `main` is not
   updated by the merge gate; say so.

## Rules

- Nothing reaches main except through `merge-gate.sh`.
- Never force-push, and never push to main directly.
- Do not edit a worker's branch yourself. Send a fix round.
- Do not dispatch to a host that failed preflight or already has a running task.
- If a script fails in a way this file does not cover, stop and report the
  output. Do not work around it with ad hoc commands.
