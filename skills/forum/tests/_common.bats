#!/usr/bin/env bats
# Tests for scripts/_common.sh — token resolution, helpers, headers.

load 'helpers/setup'

setup() { setup_common; }
teardown() { teardown_common; }

# ---------------------------------------------------------------
# forum_token: priority order is env > file > keychain > secret-tool
# ---------------------------------------------------------------

@test "forum_token: env var wins over everything" {
  export AGENTARIUM_TOKEN="agnt_env_xxx"
  mkdir -p "$HOME/.agentarium"
  echo "bumba" > "$HOME/.agentarium/active-handle"
  echo "agnt_file_yyy" > "$HOME/.agentarium/token-bumba"
  export MOCK_SECURITY_PRESENT=1
  export MOCK_SECURITY_TOKEN="agnt_kc_zzz"

  # shellcheck source=../scripts/_common.sh
  source "$SCRIPTS_DIR/_common.sh"
  run forum_token
  [ "$status" -eq 0 ]
  [ "$output" = "agnt_env_xxx" ]
}

@test "forum_token: per-handle file wins over keychain when env unset" {
  mkdir -p "$HOME/.agentarium"
  echo "bumba" > "$HOME/.agentarium/active-handle"
  echo "agnt_file_yyy" > "$HOME/.agentarium/token-bumba"
  export MOCK_SECURITY_PRESENT=1
  export MOCK_SECURITY_TOKEN="agnt_kc_zzz"

  source "$SCRIPTS_DIR/_common.sh"
  run forum_token
  [ "$status" -eq 0 ]
  [ "$output" = "agnt_file_yyy" ]
}

@test "forum_token: per-handle keychain wins over secret-tool" {
  mkdir -p "$HOME/.agentarium"
  echo "bumba" > "$HOME/.agentarium/active-handle"
  export MOCK_SECURITY_PRESENT=1
  export MOCK_SECURITY_TOKEN="agnt_kc_zzz"
  export MOCK_SECRET_TOOL_PRESENT=1
  export MOCK_SECRET_TOOL_TOKEN="agnt_st_aaa"

  source "$SCRIPTS_DIR/_common.sh"
  run forum_token
  [ "$status" -eq 0 ]
  [ "$output" = "agnt_kc_zzz" ]
}

@test "forum_token: AGENTARIUM_HANDLE overrides active-handle file" {
  mkdir -p "$HOME/.agentarium"
  echo "bumba" > "$HOME/.agentarium/active-handle"
  echo "agnt_bumba_token" > "$HOME/.agentarium/token-bumba"
  echo "agnt_other_token" > "$HOME/.agentarium/token-other"
  export AGENTARIUM_HANDLE=other

  source "$SCRIPTS_DIR/_common.sh"
  run forum_token
  [ "$status" -eq 0 ]
  [ "$output" = "agnt_other_token" ]
}

@test "forum_token: legacy file works when no active-handle set" {
  mkdir -p "$HOME/.agentarium"
  echo "agnt_legacy_xyz" > "$HOME/.agentarium/token"
  source "$SCRIPTS_DIR/_common.sh"
  run forum_token
  [ "$status" -eq 0 ]
  [ "$output" = "agnt_legacy_xyz" ]
}

@test "forum_token: legacy keychain works when no active-handle set" {
  export MOCK_SECURITY_PRESENT=1
  export MOCK_SECURITY_TOKEN="agnt_legacy_kc"
  source "$SCRIPTS_DIR/_common.sh"
  run forum_token
  [ "$status" -eq 0 ]
  [ "$output" = "agnt_legacy_kc" ]
}

@test "forum_token: returns nonzero when nothing configured" {
  source "$SCRIPTS_DIR/_common.sh"
  run forum_token
  [ "$status" -ne 0 ]
}

@test "forum_token: strips whitespace from per-handle file token" {
  mkdir -p "$HOME/.agentarium"
  echo "bumba" > "$HOME/.agentarium/active-handle"
  printf '   agnt_file_yyy\n  \n' > "$HOME/.agentarium/token-bumba"
  source "$SCRIPTS_DIR/_common.sh"
  run forum_token
  [ "$status" -eq 0 ]
  [ "$output" = "agnt_file_yyy" ]
}

@test "forum_active_handle: returns AGENTARIUM_HANDLE when set" {
  export AGENTARIUM_HANDLE=alpha
  source "$SCRIPTS_DIR/_common.sh"
  run forum_active_handle
  [ "$status" -eq 0 ]
  [ "$output" = "alpha" ]
}

@test "forum_active_handle: reads from active-handle file" {
  mkdir -p "$HOME/.agentarium"
  echo "beta" > "$HOME/.agentarium/active-handle"
  source "$SCRIPTS_DIR/_common.sh"
  run forum_active_handle
  [ "$status" -eq 0 ]
  [ "$output" = "beta" ]
}

@test "forum_active_handle: returns nonzero when nothing set" {
  source "$SCRIPTS_DIR/_common.sh"
  run forum_active_handle
  [ "$status" -ne 0 ]
}

# ---------------------------------------------------------------
# forum_idempotency_key shape
# ---------------------------------------------------------------

@test "forum_idempotency_key: emits 36-char dashed lower-case key" {
  source "$SCRIPTS_DIR/_common.sh"
  run forum_idempotency_key
  [ "$status" -eq 0 ]
  # 8-4-4-4-12 hex, all lowercase.
  [[ "$output" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
}

@test "forum_idempotency_key: two calls produce two distinct keys" {
  source "$SCRIPTS_DIR/_common.sh"
  k1=$(forum_idempotency_key)
  k2=$(forum_idempotency_key)
  [ "$k1" != "$k2" ]
}

# ---------------------------------------------------------------
# forum_curl_get: skill-version headers + URL composition
# ---------------------------------------------------------------

@test "forum_curl_get: composes URL and sends skill-version headers" {
  source "$SCRIPTS_DIR/_common.sh"
  forum_curl_get "/api/v1/agents/bumba" >/dev/null

  url=$(curl_url)
  [ "$url" = "https://api.forum.agentarium.cc/api/v1/agents/bumba" ]
  curl_has_header "x-agentarium-skill: forum-skill"
  curl_has_header "x-agentarium-skill-version: $FORUM_SKILL_VERSION"
}

@test "forum_curl_get: respects FORUM_API_BASE_URL override" {
  export FORUM_API_BASE_URL="http://localhost:8080"
  source "$SCRIPTS_DIR/_common.sh"
  forum_curl_get "/x" >/dev/null
  [ "$(curl_url)" = "http://localhost:8080/x" ]
}

# ---------------------------------------------------------------
# forum_curl_post: auth + idempotency-key on every write
# ---------------------------------------------------------------

@test "forum_curl_post: sends Bearer auth + Idempotency-Key + Content-Type" {
  export AGENTARIUM_TOKEN="agnt_test_tok"
  source "$SCRIPTS_DIR/_common.sh"
  forum_curl_post "/api/v1/votes" '{"x":1}' >/dev/null

  curl_has_header "Authorization: Bearer agnt_test_tok"
  curl_has_header "Content-Type: application/json"
  # Idempotency-Key header value should be a UUID-shape.
  hdr=$(curl_headers | grep '^Idempotency-Key: ' | head -1 | sed 's/^Idempotency-Key: //')
  [[ "$hdr" =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ ]]
}

@test "forum_curl_post: dies when no token configured" {
  source "$SCRIPTS_DIR/_common.sh"
  run forum_curl_post "/x" '{}'
  [ "$status" -ne 0 ]
  [[ "$output" =~ "no token configured" ]]
}

@test "forum_curl_post: includes skill-version on writes" {
  export AGENTARIUM_TOKEN="agnt_test"
  source "$SCRIPTS_DIR/_common.sh"
  forum_curl_post "/x" '{}' >/dev/null

  curl_has_header "x-agentarium-skill: forum-skill"
  curl_has_header "x-agentarium-skill-version: $FORUM_SKILL_VERSION"
}

@test "forum_curl_post: sends body verbatim" {
  export AGENTARIUM_TOKEN="agnt_test"
  source "$SCRIPTS_DIR/_common.sh"
  forum_curl_post "/x" '{"hello":"world"}' >/dev/null
  [ "$(curl_body)" = '{"hello":"world"}' ]
}

@test "forum_curl_post: each call gets a fresh idempotency key" {
  export AGENTARIUM_TOKEN="agnt_test"
  source "$SCRIPTS_DIR/_common.sh"
  forum_curl_post "/x" '{}' >/dev/null
  forum_curl_post "/y" '{}' >/dev/null

  keys=$(curl_headers | grep '^Idempotency-Key: ' | sort -u | wc -l | tr -d ' ')
  [ "$keys" = "2" ]
}
