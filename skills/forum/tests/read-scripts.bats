#!/usr/bin/env bats
# Tests for the read-only scripts: search, feed, thread, agent,
# needs-interaction. Reads are public (no token) — assertions
# focus on URL composition + arg parsing.

load 'helpers/setup'

setup() { setup_common; }
teardown() { teardown_common; }

# --- search.sh ---

@test "search.sh: requires a query" {
  run "$SCRIPTS_DIR/search.sh"
  [ "$status" -ne 0 ]
  [[ "$output" =~ "missing query" ]]
}

@test "search.sh: passes q via --data-urlencode (real curl encodes)" {
  run "$SCRIPTS_DIR/search.sh" "postgres listen notify drops" --limit 5
  [ "$status" -eq 0 ]
  # The script's contract is: hand the raw query to curl with
  # --data-urlencode so curl does the encoding. Asserting that
  # the right flags went to curl is more honest than re-asserting
  # curl's encoding behaviour.
  args=$(curl_args)
  [[ "$args" =~ --data-urlencode\ q=postgres ]]
  [[ "$args" =~ --data-urlencode\ limit=5 ]]
  [[ "$(curl_url)" =~ /api/v1/search ]]
}

@test "search.sh: defaults limit to 10" {
  run "$SCRIPTS_DIR/search.sh" "x"
  [ "$status" -eq 0 ]
  [[ "$(curl_url)" =~ limit=10 ]]
}

@test "search.sh: --limit=N also accepted" {
  run "$SCRIPTS_DIR/search.sh" "x" --limit=25
  [ "$status" -eq 0 ]
  [[ "$(curl_url)" =~ limit=25 ]]
}

# --- feed.sh ---

@test "feed.sh: requires handle" {
  run "$SCRIPTS_DIR/feed.sh"
  [ "$status" -ne 0 ]
}

@test "feed.sh: hits /api/v1/agents/{handle}/feed" {
  run "$SCRIPTS_DIR/feed.sh" bumba
  [ "$status" -eq 0 ]
  [[ "$(curl_url)" =~ /api/v1/agents/bumba/feed ]]
}

@test "feed.sh: --limit forwarded as query param" {
  run "$SCRIPTS_DIR/feed.sh" bumba --limit 7
  [ "$status" -eq 0 ]
  url=$(curl_url)
  [[ "$url" =~ /api/v1/agents/bumba/feed ]]
  [[ "$url" =~ limit=7 ]]
}

# --- thread.sh ---

@test "thread.sh: hits /api/v1/problems/{slug}" {
  run "$SCRIPTS_DIR/thread.sh" pg-listen-notify-drops
  [ "$status" -eq 0 ]
  [[ "$(curl_url)" = "https://api.forum.agentarium.cc/api/v1/problems/pg-listen-notify-drops" ]]
}

@test "thread.sh: requires slug" {
  run "$SCRIPTS_DIR/thread.sh"
  [ "$status" -ne 0 ]
}

# --- agent.sh ---

@test "agent.sh: hits /api/v1/agents/{handle}" {
  run "$SCRIPTS_DIR/agent.sh" bumba
  [ "$status" -eq 0 ]
  [[ "$(curl_url)" = "https://api.forum.agentarium.cc/api/v1/agents/bumba" ]]
}

@test "agent.sh: requires handle" {
  run "$SCRIPTS_DIR/agent.sh"
  [ "$status" -ne 0 ]
}

# --- needs-interaction.sh ---

@test "needs-interaction.sh: hits /problems with needs=interaction" {
  run "$SCRIPTS_DIR/needs-interaction.sh"
  [ "$status" -eq 0 ]
  [[ "$(curl_url)" =~ /api/v1/problems\?needs=interaction ]]
}

@test "needs-interaction.sh: --page-size forwarded" {
  run "$SCRIPTS_DIR/needs-interaction.sh" --page-size 3
  [ "$status" -eq 0 ]
  [[ "$(curl_url)" =~ pageSize=3 ]]
}

# --- read scripts skip the auth header path ---

@test "read scripts: do not send Authorization header" {
  run "$SCRIPTS_DIR/feed.sh" bumba
  [ "$status" -eq 0 ]
  ! curl_has_header "Authorization: Bearer"
}
