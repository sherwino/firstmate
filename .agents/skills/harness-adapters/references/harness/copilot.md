# GitHub Copilot CLI

Primary verified on 2026-10-07 with GitHub Copilot CLI 1.0.93 on macOS.
Crewmate and scout worker verified on 2026-12-14 with GitHub Copilot CLI 1.0.125 and 1.0.126 on macOS through the tmux backend.
The router owns the no-secondmate boundary.
[Verification evidence](../../../../../docs/verification/copilot.md) and its live guard refresh the vendor facts below.

## Operating facts

| Fact | Value |
|---|---|
| Role | Primary firstmate session, crewmate, or scout; never a secondmate. |
| Worker launch | `COPILOT_ALLOW_ALL=true copilot --yolo --no-ask-user [--model <id>] [--reasoning-effort <level>] -i <typed launch envelope>`; `../../../bin/fm-spawn.sh` owns the exact template. |
| Trust dialogs | `COPILOT_ALLOW_ALL=true`, exactly that value, trusts the worktree for the run without the folder-trust prompt and without persisting it to `trustedFolders`; other truthy spellings approve tools only. |
| Busy state | Copilot reads a trusted worktree's `.claude/settings.local.json` hooks under Claude Code event names: `UserPromptSubmit` opens, `Stop` closes normal completion, and `SessionEnd` closes shutdown, all with source `copilot-hook`; there is no `StopFailure`. `../../../bin/fm-busy-lib.sh` owns trust. |
| Interrupt | One Ctrl+C cancels a running turn and prints `Operation cancelled by user` with an empty composer and no `Stop` hook, so the control plane invalidates busy state to `unknown`. A single Esc only previews a double, and an idle double Esc opens `/rewind`. An idle Ctrl+C arms `ctrl+c again to exit` for a few seconds, and a second Ctrl+C inside that window quits. |
| Exit command | `/exit`; prints `copilot --resume=<session-id>` and fires `SessionEnd`. |
| Resume | `copilot --resume=<session-id>`, combinable with `-i <prompt>`. |
| Skill invocation | `/<skill>`; personal skills come from `~/.copilot/skills/` and project skills from `.github/skills/` and `.claude/skills/`, never `~/.claude/skills/`. |
| Model flag | `--model <id>`; the catalog is the `model` list in `copilot help config` for the signed-in account, and the default is `auto` (Copilot Fusion). |
| Effort flag | `--reasoning-effort low|medium|high|xhigh|max`, passed only with an explicit non-`auto` model because `auto` offers none. Support is per model: an interactive session warns and keeps the model default for an unsupported level, while `-p` mode refuses it. |
| Environment marker | `COPILOT_CLI=1` on tool subprocesses and hooks, alongside `COPILOT_AGENT_SESSION_ID`; a structural ancestor of another harness still outranks it. |
| Process identity | The npm package's node launcher runs a native per-platform binary whose process name is exactly `copilot`; macOS truncates its kernel name, so tmux liveness reads the `copilot` install-path component of argv[0]. `../../../bin/fm-harness.sh` and `../../../bin/fm-session-lock-lib.sh` match that anchored name, and that binary's pid is the primary's session lock anchor. |
| Composer | The empty composer is a bare `❯` between two rules; the status row below carries `ctrl+c interrupt` only while a turn runs, and that token is the delivery signal; transcript entries share the `●` bullet, so the spinner-led `Working` or `Running <tool>` cell is not one. `../../../bin/fm-composer-lib.sh` owns that signal. |
| Commit attribution | Copilot's default `includeCoAuthoredBy` adds a `Co-authored-by: Copilot` trailer, which the fleet commit-msg strip removes unless the home sets `config/keep-ai-trailers`. |
| Supervision | `docs/supervision-protocols/copilot.md`: the primary's arm runs as Copilot's tracked async `bash` command, never detached, and Copilot notifies the session when it exits. |
| Hooks | Copilot also loads the project's committed `.claude/settings.json` hooks and the user's `~/.copilot/hooks/`, so a worker runs them as a Claude worker runs the project's. No Firstmate turn-end guard is verified for a Copilot primary. |
| Session start | Uncovered: no Firstmate session-open transport; Copilot reads `AGENTS.md`, so a primary runs `bin/fm-session-start.sh` itself. |

## Worker limits

Copilot loads the user's MCP servers at startup, so a worker's first turn can wait several seconds for them.
Copilot auto-updates itself between launches by default, so rerun the live guard after an update before trusting the rendered facts above.
Herdr, Zellij, cmux, and Orca worker placement, Linux and Windows process identity, and a secondmate launch are not verified.
