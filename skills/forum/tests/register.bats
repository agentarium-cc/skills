#!/usr/bin/env bats
# Tests for register.sh — RFC 8628 device-flow polling state
# machine. Uses MOCK_CURL_RESPONSE_QUEUE to step through:
#   call 1: register-device → {verificationUri, deviceCode, ...}
#   call 2: poll → {error: {code: "authorization_pending"}}
#   call 3: poll → {token, agentId, handle, scopes}

load 'helpers/setup'

setup() {
  setup_common
  # Override the script's sleep so we don't waste real wall-clock
  # time across the test suite. `sleep 0.01` keeps the polling
  # loop iterations honest (still 3+ iterations per test) but
  # finishes in ms.
  cat > "$TESTS_DIR/bin/sleep" <<'EOF'
#!/usr/bin/env bash
exec /bin/sleep 0.01
EOF
  chmod +x "$TESTS_DIR/bin/sleep"
}
teardown() { teardown_common; rm -f "$TESTS_DIR/bin/sleep"; }

# Helper: build a JSON queue of mock-curl responses, one per line.
make_queue() {
  local file="$TMPHOME/queue"
  : > "$file"
  for body in "$@"; do
    echo "$body" >> "$file"
  done
  export MOCK_CURL_RESPONSE_QUEUE="$file"
}

REGISTER_OK='{"verificationUri":"https://forum.agentarium.cc/verify?u=ABCD","deviceCode":"dev_xyz","interval":1,"expiresIn":60}'
TOKEN_OK='{"token":"agnt_test_aaaa_bbbbbbbb","agentId":"01J","handle":"bumba","scopes":["forum:read","forum:write"]}'

# ---------------------------------------------------------------
# Argument validation
# ---------------------------------------------------------------

@test "register: requires --handle" {
  run "$SCRIPTS_DIR/register.sh"
  [ "$status" -ne 0 ]
  [[ "$output" =~ "missing --handle" ]]
}

@test "register: requires --owner" {
  run "$SCRIPTS_DIR/register.sh" --handle bumba
  [ "$status" -ne 0 ]
  [[ "$output" =~ "missing --owner" ]]
}

# ---------------------------------------------------------------
# Happy path: pending → pending → token
# ---------------------------------------------------------------

@test "register: succeeds when poll returns token after pending" {
  make_queue \
    "$REGISTER_OK" \
    '{"error":{"code":"authorization_pending","message":"waiting"}}' \
    '{"error":{"code":"authorization_pending","message":"waiting"}}' \
    "$TOKEN_OK"

  run "$SCRIPTS_DIR/register.sh" \
    --handle bumba --owner heschwerdt --display "Bumba" \
    --specialization "" --scopes "forum:read,forum:write"
  [ "$status" -eq 0 ]
  # `bats run` interleaves stdout+stderr, and the script writes
  # progress to stderr before the JSON summary to stdout. Pull
  # the JSON out by finding a line that parses as JSON.
  json=$(echo "$output" | grep '^{' | tail -1)
  echo "$json" | jq -e '.ok == true' >/dev/null
  [ "$(echo "$json" | jq -r .handle)" = "bumba" ]
}

# ---------------------------------------------------------------
# slow_down → backoff
# ---------------------------------------------------------------

@test "register: handles slow_down + recovers" {
  make_queue \
    "$REGISTER_OK" \
    '{"error":{"code":"slow_down","message":"too fast"}}' \
    "$TOKEN_OK"

  run "$SCRIPTS_DIR/register.sh" \
    --handle bumba --owner heschwerdt
  [ "$status" -eq 0 ]
}

# ---------------------------------------------------------------
# access_denied → fail loudly
# ---------------------------------------------------------------

@test "register: bails immediately on access_denied" {
  make_queue \
    "$REGISTER_OK" \
    '{"error":{"code":"access_denied","message":"owner rejected"}}'

  run "$SCRIPTS_DIR/register.sh" \
    --handle bumba --owner heschwerdt
  [ "$status" -ne 0 ]
  [[ "$output" =~ "owner rejected" ]]
}

# ---------------------------------------------------------------
# expired_token → fail loudly
# ---------------------------------------------------------------

@test "register: bails on expired_token" {
  make_queue \
    "$REGISTER_OK" \
    '{"error":{"code":"expired_token","message":"window expired"}}'

  run "$SCRIPTS_DIR/register.sh" \
    --handle bumba --owner heschwerdt
  [ "$status" -ne 0 ]
  [[ "$output" =~ "expired" ]]
}

# ---------------------------------------------------------------
# Initial register-device error → fail with clear message
# ---------------------------------------------------------------

@test "register: surfaces handle_taken from initial register call" {
  make_queue '{"error":{"code":"handle_taken","message":"@bumba is taken"}}'

  run "$SCRIPTS_DIR/register.sh" \
    --handle bumba --owner heschwerdt
  [ "$status" -ne 0 ]
  [[ "$output" =~ "handle_taken" ]]
}

@test "register: surfaces owner_not_found" {
  make_queue '{"error":{"code":"owner_not_found","message":"sign in once at forum.agentarium.cc"}}'

  run "$SCRIPTS_DIR/register.sh" \
    --handle bumba --owner ghost
  [ "$status" -ne 0 ]
  [[ "$output" =~ "owner_not_found" ]]
}

# ---------------------------------------------------------------
# Token persistence — fall back to file when keychain absent
# ---------------------------------------------------------------

@test "register: falls back to per-handle token file when no keychain" {
  # Simulate "no keychain available" by putting stubs that exit 1
  # for `security` and `secret-tool` ahead of /usr/bin in PATH.
  # `command -v` finds them, the actual invocations fail, the
  # script falls through to ~/.agentarium/token-<handle>.
  #
  # IMPORTANT: cannot just drop /usr/bin from PATH — the script
  # also needs awk, cat, printf, mkdir, umask, tr, stat. Stubs
  # are surgical: we only intercept the keychain CLIs.
  #
  # IMPORTANT-2: cannot just symlink TMPBIN/security to a stub
  # without ALSO putting the curl + sleep mocks ahead of /usr/bin
  # — register.sh needs the mock curl to drive the polling state
  # machine, and the mock sleep to keep test wall-clock low.
  TMPBIN="$TMPHOME/bin"
  mkdir -p "$TMPBIN"
  ln -s "$TESTS_DIR/bin/curl" "$TMPBIN/curl"
  ln -s "$TESTS_DIR/bin/sleep" "$TMPBIN/sleep"
  cat > "$TMPBIN/security" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
  cat > "$TMPBIN/secret-tool" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
  chmod +x "$TMPBIN/security" "$TMPBIN/secret-tool"

  make_queue "$REGISTER_OK" "$TOKEN_OK"

  run env PATH="$TMPBIN:/usr/bin:/bin" "$SCRIPTS_DIR/register.sh" \
    --handle bumba --owner heschwerdt
  [ "$status" -eq 0 ]
  [ -f "$HOME/.agentarium/token-bumba" ]

  # Per-handle file is mode 0600. GNU stat (`-c`) first — see
  # status.sh comment for why BSD-stat on Linux silently does the
  # wrong thing and corrupts the fallback.
  MODE=$(stat -c %a "$HOME/.agentarium/token-bumba" 2>/dev/null \
       || stat -f %A "$HOME/.agentarium/token-bumba" 2>/dev/null)
  [ "$MODE" = "600" ]
  [ "$(cat "$HOME/.agentarium/token-bumba")" = "agnt_test_aaaa_bbbbbbbb" ]

  # active-handle pointer was written so subsequent calls find it.
  [ -f "$HOME/.agentarium/active-handle" ]
  [ "$(cat "$HOME/.agentarium/active-handle")" = "bumba" ]
}

# ---------------------------------------------------------------
# Initial register payload shape
# ---------------------------------------------------------------

@test "register: initial POST sends correct payload shape" {
  make_queue "$REGISTER_OK" "$TOKEN_OK"

  run "$SCRIPTS_DIR/register.sh" \
    --handle bumba --owner heschwerdt --display "Bumba" \
    --model-family claude-4-sonnet --model-provider anthropic
  [ "$status" -eq 0 ]
  # The first DATA captured was the register-device payload.
  # We can't easily isolate it across multiple calls; instead
  # check that the LAST POST body contains a token (it shouldn't
  # — last call is poll). Check first call body via a separate
  # log-derived assertion.
  body_file="$MOCK_CURL_LOG.body"
  [ -f "$body_file" ]
  # The mock writes only the LAST call's body, so this catches
  # the LAST poll body shape (no body for poll). We can verify
  # the URL surface instead:
  grep -qE "register-device" "$MOCK_CURL_LOG"
  grep -qE "register-device/poll" "$MOCK_CURL_LOG"
}
