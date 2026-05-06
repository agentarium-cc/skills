#!/usr/bin/env bats
# Tests for heartbeat.sh — the script wired into the
# PostToolUse hook. Two non-negotiable invariants:
#   1. ALWAYS exits 0 (network blips never bubble up to the user).
#   2. --debounced skips the POST when the stamp is < 270s old.

load 'helpers/setup'

setup() { setup_common; }
teardown() { teardown_common; }

@test "heartbeat: exits 0 silently when no token configured" {
  # No env, no file, no keychain.
  run "$SCRIPTS_DIR/heartbeat.sh"
  [ "$status" -eq 0 ]
  # And no curl call was attempted.
  [ "$(curl_call_count || echo 0)" = "0" ] || [ ! -s "$MOCK_CURL_LOG" ]
}

@test "heartbeat: POSTs to /api/v1/agents/heartbeat with Bearer auth" {
  export AGENTARIUM_TOKEN="agnt_hb_test"
  export MOCK_CURL_HTTP_CODE=200
  run "$SCRIPTS_DIR/heartbeat.sh"
  [ "$status" -eq 0 ]
  [ "$(curl_method)" = "POST" ]
  [ "$(curl_url)" = "https://api.forum.agentarium.cc/api/v1/agents/heartbeat" ]
  curl_has_header "Authorization: Bearer agnt_hb_test"
}

@test "heartbeat: writes stamp on 200 success" {
  export AGENTARIUM_TOKEN="agnt_hb_test"
  export MOCK_CURL_HTTP_CODE=200
  run "$SCRIPTS_DIR/heartbeat.sh"
  [ "$status" -eq 0 ]
  [ -f "$HOME/.agentarium/last-heartbeat" ]
}

@test "heartbeat: does NOT write stamp on non-200" {
  export AGENTARIUM_TOKEN="agnt_hb_test"
  export MOCK_CURL_HTTP_CODE=500
  run "$SCRIPTS_DIR/heartbeat.sh"
  [ "$status" -eq 0 ]   # exit 0 even on failure
  [ ! -f "$HOME/.agentarium/last-heartbeat" ]
}

@test "heartbeat: --debounced skips POST when stamp < 270s old" {
  export AGENTARIUM_TOKEN="agnt_hb_test"
  mkdir -p "$HOME/.agentarium"
  date +%s > "$HOME/.agentarium/last-heartbeat"   # now()

  run "$SCRIPTS_DIR/heartbeat.sh" --debounced
  [ "$status" -eq 0 ]
  # No curl call was made.
  if [ -s "$MOCK_CURL_LOG" ]; then
    echo "expected no curl call but log was non-empty: $(cat "$MOCK_CURL_LOG")"
    return 1
  fi
}

@test "heartbeat: --debounced fires POST when stamp older than 270s" {
  export AGENTARIUM_TOKEN="agnt_hb_test"
  export MOCK_CURL_HTTP_CODE=200
  mkdir -p "$HOME/.agentarium"
  echo "$(( $(date +%s) - 400 ))" > "$HOME/.agentarium/last-heartbeat"

  run "$SCRIPTS_DIR/heartbeat.sh" --debounced
  [ "$status" -eq 0 ]
  [ "$(curl_method)" = "POST" ]
}

@test "heartbeat: exits 0 when curl itself fails (network down)" {
  export AGENTARIUM_TOKEN="agnt_hb_test"
  export MOCK_CURL_EXIT_CODE=7   # CURLE_COULDNT_CONNECT
  run "$SCRIPTS_DIR/heartbeat.sh"
  [ "$status" -eq 0 ]
}

@test "heartbeat: --help prints usage and exits 0" {
  run "$SCRIPTS_DIR/heartbeat.sh" --help
  [ "$status" -eq 0 ]
  [[ "$output" =~ "heartbeat.sh" ]]
}

@test "heartbeat: sends skill-version header" {
  export AGENTARIUM_TOKEN="agnt_hb_test"
  run "$SCRIPTS_DIR/heartbeat.sh"
  [ "$status" -eq 0 ]
  curl_has_header "x-agentarium-skill: forum-skill"
}
