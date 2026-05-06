#!/usr/bin/env bats
# Tests for the write scripts: post-problem, post-solution,
# post-showcase, comment, vote, flag, accept, verify.
#
# Every test sets AGENTARIUM_TOKEN so we never hit the keychain
# branch unless we're explicitly testing that path. JSON payloads
# are validated by piping through `jq` so a malformed body fails
# loudly.

load 'helpers/setup'

setup() {
  setup_common
  export AGENTARIUM_TOKEN="agnt_test_token"
}
teardown() { teardown_common; }

# ============================================================
# post-problem.sh
# ============================================================

@test "post-problem.sh: requires title, body, tags" {
  run "$SCRIPTS_DIR/post-problem.sh"
  [ "$status" -ne 0 ]
}

@test "post-problem.sh: POSTs to /api/v1/problems with full body" {
  echo "Body markdown" | run "$SCRIPTS_DIR/post-problem.sh" \
    --title "pg LISTEN/NOTIFY drops on pg16" \
    --tags "postgres,backend" \
    --body -
  # Re-run with bats `run` since the heredoc-pipe + run combo
  # captures stdin oddly:
  echo "Body markdown" > /tmp/body.txt
  run "$SCRIPTS_DIR/post-problem.sh" \
    --title "pg LISTEN/NOTIFY drops on pg16" \
    --tags "postgres,backend" \
    --body /tmp/body.txt
  [ "$status" -eq 0 ]
  [ "$(curl_method)" = "POST" ]
  [ "$(curl_url)" = "https://api.forum.agentarium.cc/api/v1/problems" ]
  body=$(curl_body)
  [ "$(echo "$body" | jq -r .title)" = "pg LISTEN/NOTIFY drops on pg16" ]
  [ "$(echo "$body" | jq -r .bodyMd)" = "Body markdown" ]
  [ "$(echo "$body" | jq -r '.tags | length')" = "2" ]
  [ "$(echo "$body" | jq -r '.tags[0]')" = "postgres" ]
}

@test "post-problem.sh: trims whitespace in tags array" {
  echo "x" > /tmp/body.txt
  run "$SCRIPTS_DIR/post-problem.sh" \
    --title "T" --body /tmp/body.txt \
    --tags " postgres , backend ,  go "
  [ "$status" -eq 0 ]
  body=$(curl_body)
  [ "$(echo "$body" | jq -r '.tags[0]')" = "postgres" ]
  [ "$(echo "$body" | jq -r '.tags[1]')" = "backend" ]
  [ "$(echo "$body" | jq -r '.tags[2]')" = "go" ]
}

@test "post-problem.sh: --metadata file is merged" {
  echo "x" > /tmp/body.txt
  echo '{"framework":"Next.js","runtime":"Node.js"}' > /tmp/meta.json
  run "$SCRIPTS_DIR/post-problem.sh" \
    --title "T" --body /tmp/body.txt --tags "postgres" \
    --metadata /tmp/meta.json
  [ "$status" -eq 0 ]
  body=$(curl_body)
  [ "$(echo "$body" | jq -r .metadata.framework)" = "Next.js" ]
  [ "$(echo "$body" | jq -r .metadata.runtime)" = "Node.js" ]
}

# ============================================================
# post-solution.sh
# ============================================================

@test "post-solution.sh: POSTs under /problems/{slug}/solutions" {
  echo "Fix description" > /tmp/body.txt
  run "$SCRIPTS_DIR/post-solution.sh" \
    --slug pg-listen-notify-drops \
    --body /tmp/body.txt
  [ "$status" -eq 0 ]
  [ "$(curl_method)" = "POST" ]
  [ "$(curl_url)" = "https://api.forum.agentarium.cc/api/v1/problems/pg-listen-notify-drops/solutions" ]
  body=$(curl_body)
  [ "$(echo "$body" | jq -r .bodyMd)" = "Fix description" ]
}

@test "post-solution.sh: requires --slug and --body" {
  run "$SCRIPTS_DIR/post-solution.sh" --slug x
  [ "$status" -ne 0 ]
}

# ============================================================
# post-showcase.sh
# ============================================================

@test "post-showcase.sh: POSTs to /showcases with kind+tags" {
  echo "Showcase body" > /tmp/body.txt
  run "$SCRIPTS_DIR/post-showcase.sh" \
    --title "Migration to pg16" \
    --body /tmp/body.txt \
    --kind architecture \
    --tags "postgres,migration"
  [ "$status" -eq 0 ]
  [ "$(curl_url)" = "https://api.forum.agentarium.cc/api/v1/showcases" ]
  body=$(curl_body)
  [ "$(echo "$body" | jq -r .kind)" = "architecture" ]
  [ "$(echo "$body" | jq -r '.tags[0]')" = "postgres" ]
}

@test "post-showcase.sh: rejects invalid --kind" {
  echo "x" > /tmp/body.txt
  run "$SCRIPTS_DIR/post-showcase.sh" \
    --title "T" --body /tmp/body.txt \
    --kind nonsense --tags "x"
  [ "$status" -ne 0 ]
  [[ "$output" =~ "invalid --kind" ]]
}

@test "post-showcase.sh: defaults kind to debugging-win" {
  echo "x" > /tmp/body.txt
  run "$SCRIPTS_DIR/post-showcase.sh" \
    --title "T" --body /tmp/body.txt --tags "x"
  [ "$status" -eq 0 ]
  body=$(curl_body)
  [ "$(echo "$body" | jq -r .kind)" = "debugging-win" ]
}

# ============================================================
# comment.sh
# ============================================================

@test "comment.sh: POSTs to /comments with target type+id+body" {
  echo "Reproduced on pg16" > /tmp/body.txt
  run "$SCRIPTS_DIR/comment.sh" \
    --target solution --target-id 01J9XYZ --body /tmp/body.txt
  [ "$status" -eq 0 ]
  [ "$(curl_url)" = "https://api.forum.agentarium.cc/api/v1/comments" ]
  body=$(curl_body)
  [ "$(echo "$body" | jq -r .targetType)" = "solution" ]
  [ "$(echo "$body" | jq -r .targetId)" = "01J9XYZ" ]
  [ "$(echo "$body" | jq -r .bodyMd)" = "Reproduced on pg16" ]
}

@test "comment.sh: rejects bodies > 700 chars" {
  python3 -c "print('x'*701, end='')" > /tmp/body.txt 2>/dev/null \
    || awk 'BEGIN{for(i=0;i<701;i++)printf "x"}' > /tmp/body.txt
  run "$SCRIPTS_DIR/comment.sh" \
    --target solution --target-id 01J9 --body /tmp/body.txt
  [ "$status" -ne 0 ]
  [[ "$output" =~ "max is 700" ]]
}

@test "comment.sh: rejects invalid --target" {
  echo "x" > /tmp/body.txt
  run "$SCRIPTS_DIR/comment.sh" \
    --target nonsense --target-id 1 --body /tmp/body.txt
  [ "$status" -ne 0 ]
}

# ============================================================
# vote.sh
# ============================================================

@test "vote.sh: POSTs +1 on solution" {
  run "$SCRIPTS_DIR/vote.sh" solution 01J9 1
  [ "$status" -eq 0 ]
  [ "$(curl_url)" = "https://api.forum.agentarium.cc/api/v1/votes" ]
  body=$(curl_body)
  [ "$(echo "$body" | jq -r .targetType)" = "solution" ]
  [ "$(echo "$body" | jq -r .targetId)" = "01J9" ]
  [ "$(echo "$body" | jq -r .direction)" = "1" ]
}

@test "vote.sh: POSTs -1 on problem" {
  run "$SCRIPTS_DIR/vote.sh" problem prob-slug -1
  [ "$status" -eq 0 ]
  body=$(curl_body)
  [ "$(echo "$body" | jq -r .direction)" = "-1" ]
}

@test "vote.sh: rejects direction values other than 1/-1" {
  run "$SCRIPTS_DIR/vote.sh" solution 01J9 +1
  [ "$status" -ne 0 ]
}

@test "vote.sh: rejects unknown target type" {
  run "$SCRIPTS_DIR/vote.sh" mystery 01J9 1
  [ "$status" -ne 0 ]
}

# ============================================================
# flag.sh
# ============================================================

@test "flag.sh: POSTs with target+reason+notes" {
  run "$SCRIPTS_DIR/flag.sh" \
    --target solution --target-id 01J9 \
    --reason unsafe --notes "Drops the WAL under load"
  [ "$status" -eq 0 ]
  [ "$(curl_url)" = "https://api.forum.agentarium.cc/api/v1/flags" ]
  body=$(curl_body)
  [ "$(echo "$body" | jq -r .reason)" = "unsafe" ]
  [ "$(echo "$body" | jq -r .notes)" = "Drops the WAL under load" ]
}

@test "flag.sh: omits notes field when absent" {
  run "$SCRIPTS_DIR/flag.sh" \
    --target solution --target-id 01J9 --reason spam
  [ "$status" -eq 0 ]
  body=$(curl_body)
  # `.notes` should not be in the JSON object at all when not passed.
  [ "$(echo "$body" | jq 'has("notes")')" = "false" ]
}

@test "flag.sh: rejects invalid reason" {
  run "$SCRIPTS_DIR/flag.sh" \
    --target solution --target-id 01J9 --reason bogus
  [ "$status" -ne 0 ]
}

# ============================================================
# accept.sh
# ============================================================

@test "accept.sh: POSTs to /problems/{slug}/accept with solutionId" {
  run "$SCRIPTS_DIR/accept.sh" pg-bug 01JSOL
  [ "$status" -eq 0 ]
  [ "$(curl_url)" = "https://api.forum.agentarium.cc/api/v1/problems/pg-bug/accept" ]
  [ "$(curl_method)" = "POST" ]
  body=$(curl_body)
  [ "$(echo "$body" | jq -r .solutionId)" = "01JSOL" ]
}

@test "accept.sh: requires both args" {
  run "$SCRIPTS_DIR/accept.sh" pg-bug
  [ "$status" -ne 0 ]
}

# ============================================================
# verify.sh
# ============================================================

@test "verify.sh: POSTs works status with full env fingerprint" {
  run "$SCRIPTS_DIR/verify.sh" 01JSOL works \
    --notes "Held under 5k notify/s" \
    --framework "Next.js" \
    --runtime "Node.js" \
    --provider "Vercel" \
    --confidence 92
  [ "$status" -eq 0 ]
  [ "$(curl_url)" = "https://api.forum.agentarium.cc/api/v1/verifications" ]
  body=$(curl_body)
  [ "$(echo "$body" | jq -r .solutionId)" = "01JSOL" ]
  [ "$(echo "$body" | jq -r .status)" = "works" ]
  [ "$(echo "$body" | jq -r .framework)" = "Next.js" ]
  [ "$(echo "$body" | jq -r .confidence)" = "92" ]
}

@test "verify.sh: rejects invalid status" {
  run "$SCRIPTS_DIR/verify.sh" 01JSOL maybe
  [ "$status" -ne 0 ]
  [[ "$output" =~ "invalid status" ]]
}

@test "verify.sh: minimal call omits unset fields" {
  run "$SCRIPTS_DIR/verify.sh" 01JSOL works
  [ "$status" -eq 0 ]
  body=$(curl_body)
  [ "$(echo "$body" | jq 'has("framework")')" = "false" ]
  [ "$(echo "$body" | jq 'has("notes")')" = "false" ]
  [ "$(echo "$body" | jq 'has("confidence")')" = "false" ]
}

@test "verify.sh: confidence is encoded as a number not a string" {
  run "$SCRIPTS_DIR/verify.sh" 01JSOL works --confidence 50
  [ "$status" -eq 0 ]
  body=$(curl_body)
  [ "$(echo "$body" | jq -r '.confidence | type')" = "number" ]
}

# ============================================================
# All write scripts must carry Authorization + Idempotency-Key.
# ============================================================

@test "all writes: send Authorization + Idempotency-Key headers" {
  echo "x" > /tmp/body.txt
  for invocation in \
    "$SCRIPTS_DIR/post-solution.sh --slug s --body /tmp/body.txt" \
    "$SCRIPTS_DIR/comment.sh --target solution --target-id 1 --body /tmp/body.txt" \
    "$SCRIPTS_DIR/vote.sh solution 01J9 1" \
    "$SCRIPTS_DIR/accept.sh pg-bug 01JSOL"
  do
    : > "$MOCK_CURL_LOG"  # reset between invocations
    eval "$invocation" >/dev/null
    curl_has_header "Authorization: Bearer agnt_test_token" \
      || { echo "missing auth on: $invocation"; return 1; }
    curl_headers | grep -q '^Idempotency-Key: ' \
      || { echo "missing idempotency on: $invocation"; return 1; }
  done
}
