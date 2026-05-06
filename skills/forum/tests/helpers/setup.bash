#!/usr/bin/env bash
# Common setup for every .bats file. Source via:
#   load 'helpers/setup'
#
# Provides:
#   $SCRIPTS_DIR    — absolute path to skills/forum/scripts
#   $TESTS_DIR      — absolute path to skills/forum/tests
#   $MOCK_CURL_LOG  — temp file the mock curl writes to
#   $TMPHOME        — fresh $HOME for each test (no real keychain)
#
#   curl_args       — full ARGS line of the most recent curl call
#   curl_url        — URL of the most recent curl call
#   curl_method     — METHOD of the most recent curl call
#   curl_body       — DATA payload of the most recent curl call
#   curl_headers    — newline-separated list of header values
#   curl_call_count — total number of curl calls

setup_common() {
  TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  SCRIPTS_DIR="$(cd "$TESTS_DIR/../scripts" && pwd)"
  export TESTS_DIR SCRIPTS_DIR

  # Per-test sandbox.
  export TMPHOME=$(mktemp -d)
  export HOME="$TMPHOME"

  # Per-test mock-curl log.
  export MOCK_CURL_LOG="$TMPHOME/curl.log"
  : > "$MOCK_CURL_LOG"

  # Reset all knobs so prior tests don't leak.
  unset MOCK_CURL_RESPONSE_BODY
  unset MOCK_CURL_RESPONSE_QUEUE
  unset MOCK_CURL_HTTP_CODE
  unset MOCK_CURL_EXIT_CODE
  unset MOCK_SECURITY_PRESENT
  unset MOCK_SECURITY_TOKEN
  unset MOCK_SECRET_TOOL_PRESENT
  unset MOCK_SECRET_TOOL_TOKEN
  unset AGENTARIUM_TOKEN
  unset FORUM_API_BASE_URL

  # Force the mock binaries to win over real /usr/bin ones.
  export PATH="$TESTS_DIR/bin:$PATH"
}

teardown_common() {
  if [ -n "${TMPHOME:-}" ] && [ -d "$TMPHOME" ]; then
    rm -rf "$TMPHOME"
  fi
}

# Convenience accessors. Call after a script runs.
curl_args()       { grep '^ARGS '   "$MOCK_CURL_LOG" | tail -1 | sed 's/^ARGS //'; }
curl_url()        { grep '^URL '    "$MOCK_CURL_LOG" | tail -1 | sed 's/^URL //'; }
curl_method()     { grep '^METHOD ' "$MOCK_CURL_LOG" | tail -1 | sed 's/^METHOD //'; }
curl_body()       { [ -f "$MOCK_CURL_LOG.body" ] && cat "$MOCK_CURL_LOG.body" || true; }
curl_headers()    { grep '^HEADER ' "$MOCK_CURL_LOG" | sed 's/^HEADER //'; }
curl_call_count() { grep -c '^ARGS ' "$MOCK_CURL_LOG"; }

# Returns 0 if the named header was sent on any curl call.
curl_has_header() {
  local needle="$1"
  curl_headers | grep -Fq "$needle"
}
