# GitHub Copilot CLI verification

Primary verified on 2026-10-07 with GitHub Copilot CLI 1.0.93 on macOS (darwin-arm64), from a live interactive Copilot session in a Firstmate home.
Crewmate and scout worker verified on 2026-12-14 with GitHub Copilot CLI 1.0.125 and 1.0.126 on macOS (darwin-arm64) through the tmux backend, as recorded under [Worker](#worker).

## Identity and session lock

Observed ancestry from a Copilot tool subprocess: `bash` -> `copilot` (the native `@github/copilot-darwin-arm64/copilot` binary) -> `node` (the npm launcher) -> login shell.
The tool subprocess environment carried `COPILOT_CLI=1`, `COPILOT_AGENT_SESSION_ID`, and `COPILOT_CLI_BINARY_VERSION=1.0.93`.

```text
$ bash bin/fm-harness.sh
copilot
$ bash bin/fm-harness.sh ancestry
comm copilot
$ env -u COPILOT_CLI bash bin/fm-harness.sh
copilot
$ bash -c '. bin/fm-session-lock-lib.sh; fm_harness_ancestry_pids'
<pid of the copilot binary>
```

Before this change the same session printed `unknown` and session start refused the fleet lock with `cannot locate harness process in ancestry`.

## Supervision wake

A watcher was armed in a throwaway lab home through Copilot's `bash` tool in `mode: "async"`, without `detach`.
The arm printed `watcher: started pid=<N> (beacon fresh)` and stayed alive across later tool calls.
Appending a status line in the lab home made the arm exit 0 with `signal: <lab>/state/labtask.status`, which Copilot surfaced as a completed async command.
The rendered arm command passes `bin/fm-arm-pretool-check.sh`, and Copilot loads the repository's `.claude/settings.json` PreToolUse hooks, so the arm and cd seatbelts run.

## Worker

The credentialed guard drives a real Copilot scout through the real `bin/fm-spawn.sh` launch command in a private tmux server, signed in with the account already on the machine:

```text
$ FM_COPILOT_SIGNALS_LIVE=1 bash tests/fm-copilot-signals-live-e2e.test.sh
ok - GitHub Copilot CLI 1.0.126: spawn brief, model, effort, autonomy, trust, identity and Stop hook
ok - GitHub Copilot CLI 1.0.126: worker commit carries no attribution and folder trust was not persisted
ok - GitHub Copilot CLI 1.0.126: real fm-send doorbell read and acknowledged
ok - GitHub Copilot CLI 1.0.126: idle interrupt sends one Ctrl+C and leaves Copilot running
ok - GitHub Copilot CLI 1.0.126: one Ctrl+C cancels, preserves the agent, and invalidates busy state
ok - GitHub Copilot CLI 1.0.126: /exit and native --resume session resume
```

That run used `--model claude-sonnet-5.5 --effort low`; the worker's own `bin/fm-harness.sh` printed `copilot`, the tmux liveness probe read `alive`, and the styled idle screen classified `empty`.

Hand probes on 1.0.125 and 1.0.126 in a scratch repository established the vendor facts the guard relies on:

- With `COPILOT_ALLOW_ALL=true` no folder-trust prompt rendered, and the repository's `.claude/settings.local.json` hooks fired with Claude Code field names: `SessionStart` (`source: "new"`), `UserPromptSubmit`, `Stop` (`stop_reason: "end_turn"`), and on `/exit` `SessionEnd` (`reason: "user_exit"`).
- Without that variable a `-p` run printed `Skipped repository hooks (repository settings) because the folder ... is not trusted`.
- A running turn's status row read `● Working · 94 B ctrl+c interrupt`, `◉ Working · 323 B ctrl+c interrupt`, or `● Running bash · 15s · 323 B ctrl+c interrupt`; the idle row read `Interactive · Allow All · / commands`.
- One Ctrl+C on a running `sleep 60` printed `Wait for 60 seconds · 8s · cancelled` and `Operation cancelled by user`, left an empty `❯` composer, and fired no `Stop` hook.
- One Ctrl+C on an idle composer showed `ctrl+c again to exit` in the status row for about three seconds, then restored the idle row.
- `/exit` printed `Resume     copilot --resume=<session-id>` in the exit summary.
- A 21236-byte `-i` launch prompt reached the `UserPromptSubmit` hook as 21235 bytes, losing only the trailing newline the shell's `$(...)` strips, and the model answered its final instruction.
- `copilot --model=claude-haiku-4.5 --reasoning-effort=xhigh -p ...` failed with `Model "claude-haiku-4.5" does not support reasoning effort configuration (requested: "xhigh")`, and `--reasoning-effort=high` without a model failed the same way for `auto`, while the same interactive `-i` launch on `claude-haiku-4.5` started and answered.
- `claude-sonnet-5.5`, `claude-opus-5.5`, and `gpt-5.6-sol` accepted both `xhigh` and `max` in `-p` mode.

`tests/fm-copilot-harness.test.sh` pins the launch, hook lifecycle, control tables, liveness, and composer logic portably.

## Not verified

- Copilot as a secondmate; `bin/fm-spawn.sh` refuses it.
- Copilot worker placement on Herdr, Zellij, cmux, or Orca.
- A Firstmate turn-end guard for a Copilot primary.
- A Copilot session-open hook; [`sessionstart-nudge.md`](../sessionstart-nudge.md#copilot-cli) records the surface as uncovered.
- Process identity on Linux or Windows builds of Copilot CLI.

`tests/fm-copilot-harness.test.sh` pins the identity, lock, rendering, and worker logic portably.
Run it outside a live Copilot session, because a real `copilot` ancestor correctly outranks the decoy processes it builds.
