<p align="center">
  <img src="assets/logo.svg" alt="Psmith logo" width="160">
</p>

<h1 align="center">Leave it to Psmith</h1>

<p align="center">
  A Claude Code skill that plans a piece of work, hands each task to a Claude
  worker on another machine, then tests and merges the results to main.
</p>

---

## What it does

You run `/psmith` in Claude Code with a task description or a plan file. That
session becomes the orchestrator:

1. **Plan.** It reads the code, writes a short spec if needed, and splits the
   work into tasks grouped in waves. Tasks in a wave don't touch the same files.
2. **Delegate.** Each task goes to a worker machine. The worker gets a fresh git
   worktree on branch `task/<id>` and runs headless Claude Code in a
   Rex tab, which you can watch live.
3. **Gate.** When a worker reports done, the orchestrator reads the diff, rebases
   the branch on main in a separate worktree, runs the tests and fast-forwards
   main on the remote.
4. **Fix.** A conflict, failing test or out-of-scope diff becomes a fix round:
   the task file gets a note and the same worker carries on from where it was.

The orchestrator never writes feature code itself, never force-pushes, and
nothing reaches main except through the merge gate.

```
            you
             │  /psmith "add rate limiting to the API"
             ▼
   ┌───────────────────┐   rex tab   ┌──────────────────────┐
   │   orchestrator    │ ──────────▶ │ worker: devbox       │
   │   (this machine)  │             │ task/ratelimit-01    │
   │                   │ ──────────▶ │ worker: macmini      │
   │  plan → dispatch  │   rex tab   │ task/ratelimit-02    │
   │  → gate → merge   │             └──────────┬───────────┘
   └─────────┬─────────┘                        │ git push task/<id>
             │ fast-forward main                ▼
             └────────────────────────────▶  origin
```

## Requirements

On the machine you orchestrate from:

- Claude Code
- Rex, with each worker added as a host (`rex hosts check`
  should list it as reachable)
- `git`, `bash` and `jq`

On each worker:

- A Rex server, registered as a host on the orchestrating machine
- A clone of the repo, by default at the same path under the home directory
  as on the orchestrating machine (set `REPO_DIR` otherwise)
- Git credentials that can fetch and push to the remote
- Claude Code, logged in, and `jq`

Workers run inside Rex tabs rather than over ssh. A Rex tab runs in the
worker's desktop login, so Claude Code can read its credentials from the macOS
keychain, which a plain ssh session usually cannot.

> **Heads up:** workers run with `--dangerously-skip-permissions` by default, so
> they can run any command without asking. Use machines and repos you trust, or
> change `CLAUDE_FLAGS`.

## Install

Clone the skill into your Claude Code skills folder:

```sh
git clone git@github.com:rnjn/psmith.git ~/.claude/skills/psmith
```

## Configure

Defaults live in `config.env` in the skill folder. Override any of them for one
repo by creating `.psmith.env` in that repo's root.

| Setting | Default | Meaning |
| --- | --- | --- |
| `HOSTS` | | Worker machines, as Rex host labels (see `rex hosts`), space-separated |
| `REPO_DIR` | same path under `~` | Path of the repo on the workers |
| `REMOTE` / `MAIN` | `origin` / `main` | Git remote and trunk branch |
| `WORKER_MODEL` | `opus` | Model for the workers |
| `CLAUDE_FLAGS` | `--dangerously-skip-permissions` | Extra flags for the worker's `claude` |
| `TEST_CMD` | | Default test command for the merge gate |
| `POLL_SECONDS` | `20` | How often to check on a worker |
| `WORKER_TIMEOUT_MIN` | `180` | When to give up waiting for a worker |
| `MAX_FIX_ROUNDS` | `2` | Fix rounds per task before it is marked blocked |

Example `.psmith.env`:

```sh
HOSTS="devbox macmini"
TEST_CMD="make test"
```

Add `.psmith/` and `.psmith.env` to `.git/info/exclude` so they stay out of
the repo. The orchestrator does this on its first run.

## Use

From inside the repo you want to work on, check the workers first:

```sh
~/.claude/skills/psmith/scripts/preflight.sh
```

```
devbox               ok
macmini              FAIL headless claude: Failed to authenticate ...
```

Then start Claude Code in the repo and hand over the work:

```
/psmith add rate limiting to the public API, 100 requests a minute per key
/psmith docs/plans/rate-limiting.md
```

- **A task description:** Psmith writes `.psmith/spec.md` and
  `.psmith/plan.md`, shows you the plan, and waits for your go-ahead.
- **A detailed plan or spec:** Psmith turns it into task files and starts
  straight away, without rewriting your decisions.

### Watching the workers

Each worker host gets a Rex session called `psmith`. A running task has its own
tab there, named after its task file's heading, such as
`ratelimit-01: Token bucket middleware`. The tab shows the agent's text, each
tool call and the start of each tool result as they happen, much like a Claude
Code session:

```
● Bash(go test ./internal/ratelimit/...)
  ⎿ ok   example.com/api/internal/ratelimit  0.412s

All tests pass. Committing and pushing task/ratelimit-01.

── success after 312s, cost $1.84
```

The tab stays open after the worker finishes, until the task is cleaned up.
Don't type into it.

### What you get

- Merged tasks land on `main` on the remote. Your local `main` isn't updated;
  pull it yourself.
- `.psmith/plan.md` records where each task went and its state: dispatched,
  done, merged or blocked.
- `.psmith/results/<id>.md` holds each worker's final report, and
  `<id>.test.log` the merge gate's test output.
- Blocked tasks are listed at the end with the reason, so you can decide what
  to do.

## Scripts

The orchestrator calls these; you can run them by hand too, from inside the
repo.

| Script | What it does |
| --- | --- |
| `preflight.sh [host...]` | Checks each worker: Rex host, repo, fetch, `jq`, headless `claude` login |
| `dispatch.sh <host> <task-id> [--no-wait]` | Creates the worktree and branch on the host, starts the worker tab, then waits |
| `wait.sh <host> <task-id>` | Waits for a running worker and prints its report |
| `merge-gate.sh <task-id> [test command]` | Rebases the task on main, runs the tests, fast-forwards main |
| `cleanup.sh <host> <task-id>` | Removes the worker's worktree, branch, run files and tab |

`merge-gate.sh` prints one of these as its first line:

| Output | Exit | Meaning |
| --- | --- | --- |
| `MERGED` | 0 | The task is on main |
| `CONFLICT` | 2 | The branch doesn't rebase cleanly; files are listed |
| `TESTS_FAILED` | 3 | Tests failed after the rebase; the log is saved |
| `PUSH_REJECTED` | 4 | Main moved during the gate; run it again |
| `NO_BRANCH` | 5 | The worker never pushed |
| `EMPTY` | 6 | The branch has no commits |

### On the worker

| Path | Contents |
| --- | --- |
| `~/.psmith/remote/` | The worker-side scripts, copied on every call |
| `~/.psmith/<id>/` | Prompt, raw event stream (`stream.jsonl`), report, stderr and exit code |
| `<repo>/../wt/<repo>-<id>` | The task's git worktree |

## Troubleshooting

| Preflight says | Fix |
| --- | --- |
| `FAIL rex host X not reachable` | Check `rex hosts check`; the label must match `HOSTS` exactly |
| `FAIL no repo at ...` | Clone the repo on the worker, or set `REPO_DIR` |
| `FAIL git fetch ...` | Set up git credentials on the worker |
| `FAIL claude not on PATH` | Install Claude Code on the worker |
| `FAIL jq not on PATH` | Install `jq` on the worker |
| `FAIL headless claude: ...` | Log in to Claude Code on the worker, at the machine itself |

If `dispatch.sh` was interrupted, the worker is still running in its tab. Run
`wait.sh <host> <task-id>` to pick it up again.

## Development

The tests run every script against a fake `rex`, with fake hosts as local
folders, a fake `claude` and a local git remote. They run under macOS's
`/bin/bash` 3.2:

```sh
tests/run.sh
shellcheck scripts/*.sh scripts/remote/*.sh tests/run.sh tests/bin/*
```

## Name

Named after Psmith, P. G. Wodehouse's unflappable organiser, who always has a
plan and lets other people do the running about. The P is silent, "as in
phthisis, psychic, and ptarmigan."
