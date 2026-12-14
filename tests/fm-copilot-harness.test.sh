#!/usr/bin/env bash
# tests/fm-copilot-harness.test.sh - the portable regression for GitHub Copilot
# CLI as a PRIMARY harness and as a crewmate/scout WORKER: detection,
# session-lock identity, the rendered supervision protocol, the worker launch,
# its busy hooks, its lifecycle control, and the refusal of a copilot secondmate.
#
# Copilot's identity checks are HARNESS-DEPENDENT: the verdicts come from what
# the vendor emits (a process name and a tool-subprocess marker). This suite
# pins the LOGIC with real named processes so CI enforces it with no copilot
# installed; docs/verification/copilot.md records the live evidence and
# tests/fm-copilot-signals-live-e2e.test.sh refreshes the worker facts.
#
# The load-bearing contracts:
#   1. COPILOT_CLI=1 names copilot, and the anchored process name `copilot` is
#      the ancestry evidence; copilotd and github-copilot never identify.
#   2. A structural claude ancestor still outranks a retained COPILOT_CLI, so a
#      claude worker spawned from a copilot primary stays claude.
#   3. The session lock accepts the exact copilot name and rejects decoys.
#   4. The supervision renderer emits the copilot async-bash protocol.
#   5. fm-spawn launches a copilot crewmate or scout with autonomy, folder
#      trust, the typed brief, model, and model-scoped effort, writes its busy
#      hooks, and refuses a copilot secondmate.
#   6. A worker launched from a copilot primary has the inherited COPILOT_CLI
#      cleared by the launch command fm-spawn types into its pane.
#   7. The written hooks open and close the busy record and reject a stale
#      generation; the control tables interrupt with one Ctrl+C and exit with
#      /exit; the composer and delivery signals read Copilot's screen.
set -u

# shellcheck source=tests/fixtures.sh
. "$(dirname "${BASH_SOURCE[0]}")/fixtures.sh"
# shellcheck source=bin/fm-session-lock-lib.sh
. "$ROOT/bin/fm-session-lock-lib.sh"
# shellcheck source=bin/fm-control-lib.sh
. "$ROOT/bin/fm-control-lib.sh"
# shellcheck source=bin/fm-busy-lib.sh
. "$ROOT/bin/fm-busy-lib.sh"
# shellcheck source=bin/fm-composer-lib.sh
. "$ROOT/bin/fm-composer-lib.sh"
# shellcheck source=bin/fm-agent-process-lib.sh
. "$ROOT/bin/fm-agent-process-lib.sh"

HARNESS="$ROOT/bin/fm-harness.sh"
TMP_ROOT=$(fm_test_tmproot fm-copilot-harness)

# Symlinks to the system shell, so `ps -o comm=` reports the link name on macOS
# and the exec name on Linux. Each -c body ends in a no-op so bash does not
# exec-optimize the command away and replace the named process.
make_named_shells() {  # <dir> -> echoes <dir>
  local dir=$1 name
  mkdir -p "$dir"
  for name in copilot copilotd github-copilot claude; do
    ln -sf /bin/bash "$dir/$name"
  done
  printf '%s' "$dir"
}

clean_env() {
  env -u CLAUDECODE -u COPILOT_CLI -u FM_OMP_HARNESS -u PI_CODING_AGENT \
    -u CURSOR_AGENT -u CURSOR_INVOKED_AS -u GEMINI_CLI -u GROK_AGENT \
    -u ATLASSIAN_AGENT_TYPE -u ROVODEV_CLI "$@"
}

test_detection() {
  local bin out decoy
  bin=$(make_named_shells "$TMP_ROOT/named")
  # shellcheck disable=SC2016 # the quoted body expands inside the named shell
  out=$(clean_env "$bin/copilot" -c '"$1"; :' _ "$HARNESS")
  [ "$out" = copilot ] || fail "a process named copilot must detect as copilot, got '$out'"
  for decoy in copilotd github-copilot; do
    # shellcheck disable=SC2016 # the quoted body expands inside the named shell
    out=$(clean_env "$bin/$decoy" -c '"$1"; :' _ "$HARNESS")
    [ "$out" != copilot ] || fail "'$decoy' merely contains copilot and must not detect as copilot"
  done
  # shellcheck disable=SC2016 # the quoted body expands inside the named shell
  out=$(clean_env CLAUDECODE=1 "$bin/copilot" -c '"$1"; :' _ "$HARNESS")
  [ "$out" = copilot ] || fail "a copilot ancestor must outrank an inherited CLAUDECODE, got '$out'"
  # shellcheck disable=SC2016 # the quoted body expands inside the named shell
  out=$(clean_env COPILOT_CLI=1 CLAUDECODE=1 "$bin/claude" -c '"$1"; :' _ "$HARNESS")
  [ "$out" = claude ] || fail "a retained COPILOT_CLI must not relabel a claude worker, got '$out'"
  pass "fm-harness: copilot detects by marker and anchored name; a claude ancestor still wins"
}

test_lock_identity() {
  fm_harness_process_matches copilot '' || fail "session-lock identity must accept the exact copilot name"
  fm_harness_process_matches \
    /usr/lib/node_modules/@github/copilot/node_modules/@github/copilot-linux-x64/copilot '' \
    || fail "session-lock identity must accept the copilot native binary path"
  ! fm_harness_process_matches copilotd '' || fail "session-lock identity must not accept copilotd"
  ! fm_harness_process_matches github-copilot '' || fail "session-lock identity must not accept github-copilot"
  pass "session lock: copilot is anchored, decoys stay out"
}

test_supervision_render() {
  local home out
  home="$TMP_ROOT/render-home"
  mkdir -p "$home/state" "$home/config" "$home/data"
  out=$(FM_HOME="$home" FM_STATE_OVERRIDE="$home/state" FM_CONFIG_OVERRIDE="$home/config" \
    FM_DATA_OVERRIDE="$home/data" "$ROOT/bin/fm-supervision-instructions.sh" --harness copilot 2>&1)
  assert_contains "$out" "primary harness: copilot" "renderer did not keep the copilot harness"
  assert_contains "$out" "GitHub Copilot CLI async-bash supervision" "renderer did not emit the copilot protocol"
  assert_contains "$out" 'exec bin/fm-watch-arm.sh' "copilot protocol did not name the arm"
  pass "supervision instructions: copilot renders its async-bash protocol"
}

test_spawn_copilot_worker() {
  local case_dir home proj wt fakebin id out status launch hooks
  case_dir="$TMP_ROOT/spawn"
  home="$case_dir/home"
  proj="$case_dir/project"
  wt="$case_dir/wt"
  id="copilot-worker-x1"
  fakebin=$(make_spawn_fakebin "$case_dir/fake" gh-axi gh)
  fm_fake_exit0 "$fakebin" copilot
  fm_test_spawn_home "$home" copilot
  fm_test_spawn_brief "$home" "$id" brief
  fm_git_worktree "$proj" "$wt" "fm/$id"
  out=$(FM_FAKE_LAUNCH_LOG="$case_dir/launch.log" fm_test_run_spawn "$home" "$wt" "$fakebin" "$id" "$proj" \
    --scout --harness copilot --model claude-opus-5.5 --effort xhigh 2>&1)
  status=$?
  [ "$status" -eq 0 ] || fail "copilot scout spawn should succeed: $out"
  launch=$(cat "$case_dir/launch.log")
  assert_contains "$launch" "COPILOT_ALLOW_ALL=true '$fakebin/copilot' --yolo --no-ask-user" "autonomy and folder trust missing: $launch"
  assert_contains "$launch" "--model 'claude-opus-5.5' --reasoning-effort 'xhigh' -i " "model or effort lost: $launch"
  assert_contains "$launch" 'encode launch-brief' "typed launch envelope lost: $launch"
  assert_contains "$launch" '-u NO_COLOR' "styling must survive for the composer guard: $launch"
  hooks="$wt/.claude/settings.local.json"
  assert_present "$hooks" "spawn did not write the copilot busy hooks"
  jq -e '.hooks | (keys | sort) == ["SessionEnd","Stop","UserPromptSubmit"]' "$hooks" >/dev/null \
    || fail "copilot hooks must be exactly UserPromptSubmit, Stop, and SessionEnd: $(cat "$hooks")"
  assert_contains "$(cat "$hooks")" '--source copilot-hook' "hooks must write the copilot source"
  assert_grep '.claude/settings.local.json' "$(git -C "$wt" rev-parse --git-path info/exclude)" "hook file must stay out of git"
  [ "$(fm_busy_classify tmux fake:w copilot "$id" "$home/state")" = 'busy fm-spawn' ] || fail 'copilot launch not armed'
  pass "fm-spawn: a copilot scout launches with trust, autonomy, model, effort, typed brief, and busy hooks"

  # The default model offers no effort levels, so effort rides only an explicit model.
  id="copilot-worker-x2"
  fm_test_spawn_brief "$home" "$id" brief
  git -C "$proj" worktree add --quiet -b "fm/$id" "$case_dir/wt2"
  out=$(FM_FAKE_LAUNCH_LOG="$case_dir/launch2.log" fm_test_run_spawn "$home" "$case_dir/wt2" "$fakebin" "$id" "$proj" \
    --harness copilot --effort high --mode no-mistakes --yolo off 2>&1) || fail "copilot crewmate spawn should succeed: $out"
  launch=$(cat "$case_dir/launch2.log")
  case "$launch" in *--reasoning-effort*|*--model*) fail "effort without a model must stay in metadata only: $launch" ;; esac
  assert_grep 'effort=high' "$home/state/$id.meta" 'effort not recorded'

  out=$(fm_test_run_spawn "$home" "$wt" "$fakebin" copilot-sm "$proj" --secondmate --harness copilot 2>&1)
  status=$?
  [ "$status" -ne 0 ] || fail "spawn must refuse a copilot secondmate"
  assert_contains "$out" 'crewmate/scout adapter only' "secondmate refusal was not actionable: $out"
  pass "fm-spawn: copilot effort needs an explicit model; a copilot secondmate is refused"
}

test_busy_hooks() {
  # Runs the exact hook commands the spawn above wrote, against its own state.
  local state wt hooks id=copilot-worker-x1
  state="$TMP_ROOT/spawn/home/state"
  wt="$TMP_ROOT/spawn/wt"
  hooks="$wt/.claude/settings.local.json"
  assert_present "$hooks" "spawned hook file missing for the lifecycle test"
  run_hook() { bash -c "$(jq -r --arg event "$1" '.hooks[$event][0].hooks[0].command' "$hooks")" </dev/null; }
  rm -f "$state/$id.turn-ended"
  run_hook UserPromptSubmit
  [ "$(fm_busy_classify tmux fake:w copilot "$id" "$state")" = 'busy copilot-hook' ] || fail 'UserPromptSubmit did not open busy'
  run_hook Stop
  [ "$(fm_busy_classify tmux fake:w copilot "$id" "$state")" = 'idle copilot-hook' ] || fail 'Stop did not settle'
  assert_present "$state/$id.turn-ended" 'Stop notification absent'
  run_hook UserPromptSubmit
  run_hook SessionEnd
  [ "$(fm_busy_classify tmux fake:w copilot "$id" "$state")" = 'idle copilot-hook' ] || fail 'SessionEnd did not settle'
  [ "$(fm_busy_classify tmux fake:w claude "$id" "$state")" = 'unknown source-mismatch' ] \
    || fail 'a claude task must not trust the copilot source'
  "$ROOT/bin/fm-busy-event.sh" arm "$state" "$id" >/dev/null
  rm -f "$state/$id.turn-ended"
  run_hook Stop
  [ "$(fm_busy_classify tmux fake:w copilot "$id" "$state")" = 'busy fm-spawn' ] || fail 'a stale Stop cleared the replacement'
  assert_absent "$state/$id.turn-ended" 'a stale Stop woke the replacement'
  [ "$(fm_control_harness_wiring_paths copilot "$wt" "$state" "$id")" = "$hooks" ] \
    || fail 'relaunch must retire the copilot hook file'
  pass "copilot hooks open and close the busy record and reject a stale generation"
}

test_control_and_composer() {
  local signal
  [ "$(fm_control_harness_family copilot)" = copilot ] || fail 'copilot family missing'
  fm_control_harness_supported copilot || fail 'copilot control unsupported'
  [ "$(fm_control_interrupt_key copilot)" = C-c ] || fail 'copilot interrupts with Ctrl+C'
  [ "$(fm_control_interrupt_repeat copilot)" = 1 ] || fail 'a second Ctrl+C on an idle copilot quits it'
  [ -z "$(fm_control_interrupt_clear_key copilot)" ] || fail 'copilot must not erase a draft after interrupt'
  [ -z "$(fm_control_interrupt_arm_signal copilot)" ] || fail 'copilot sends its single press without an arm gate'
  [ "$(fm_control_exit_command copilot)" = /exit ] || fail 'copilot exits with /exit'
  fm_control_harness_supports_kind copilot ship || fail 'ship refused'
  fm_control_harness_supports_kind copilot scout || fail 'scout refused'
  ! fm_control_harness_supports_kind copilot secondmate || fail 'secondmate accepted'
  [ "$(fm_agent_process_classify_name '' /usr/lib/node_modules/@github/copilot/node_modules/@github/copilot-darwin-arm64/copilot)" = agent ] \
    || fail 'liveness lost the copilot native binary path'
  for signal in ' ● Working · 94 B ctrl+c interrupt' ' ○ Working ctrl+c interrupt' \
    ' ◉ Working · 323 B ctrl+c interrupt' ' ● Running bash · 15s · 323 B ctrl+c interrupt'; do
    printf '%s\n' "$signal" | fm_busy_lines_match copilot || fail "copilot busy row not recognized: $signal"
    printf '%s\n' "$signal" | fm_busy_lines_match || fail "default union lost copilot: $signal"
  done
  # Each signal carries the verdict alone, so losing one keeps the other.
  printf ' ◎ Working · 12 B\n' | fm_busy_lines_match copilot || fail 'spinner-led Working row alone must read busy'
  printf ' ● Running bash · 15s\n' | fm_busy_lines_match copilot || fail 'spinner-led Running row alone must read busy'
  ! printf ' ◉ Loading: 1 plugin, 7 hooks, 17 skills\n' | fm_busy_lines_match copilot || fail 'startup loading row read busy'
  printf ' ctrl+c interrupt\n' | fm_busy_lines_match copilot || fail 'interrupt token alone must read busy'
  ! printf ' Interactive · Allow All · / commands   Claude Haiku 4.5\n' | fm_busy_lines_match copilot \
    || fail 'idle footer read busy'
  ! printf ' ctrl+c again to exit\n' | fm_busy_lines_match copilot || fail 'idle exit hint read busy'
  ! printf 'esc to cancel\n' | fm_busy_lines_match copilot || fail 'copilot borrowed another harness signal'
  [ "$(fm_composer_classify_content 0 '❯')" = empty ] || fail 'copilot empty composer not recognized'
  [ "$(fm_composer_classify_content 0 '❯ unsubmitted draft')" = pending ] || fail 'copilot draft not preserved'
  pass "copilot control tables, liveness, composer, and delivery signals"
}

test_spawn_clears_copilot_marker() {
  local case_dir home proj wt fakebin id out status launch
  case_dir="$TMP_ROOT/spawn-clear"
  home="$case_dir/home"
  proj="$case_dir/project"
  wt="$case_dir/wt"
  id="copilot-clear-x2"
  fakebin=$(make_spawn_fakebin "$case_dir/fake" gh-axi gh claude)
  fm_test_spawn_home "$home" claude
  fm_test_spawn_brief "$home" "$id" brief
  fm_git_worktree "$proj" "$wt" "fm/$id"
  out=$(COPILOT_CLI=1 FM_FAKE_LAUNCH_LOG="$case_dir/launch.log" \
    fm_test_run_spawn "$home" "$wt" "$fakebin" "$id" "$proj" --mode no-mistakes --yolo off)
  status=$?
  [ "$status" -eq 0 ] || fail "claude spawn under a copilot primary should succeed: $out"
  launch=$(cat "$case_dir/launch.log")
  assert_contains "$launch" "-u COPILOT_CLI" "worker launch must clear the inherited copilot marker: $launch"
  pass "fm-spawn: a worker launch clears the inherited COPILOT_CLI marker"
}

test_detection
test_lock_identity
test_supervision_render
test_spawn_copilot_worker
test_busy_hooks
test_control_and_composer
test_spawn_clears_copilot_marker
