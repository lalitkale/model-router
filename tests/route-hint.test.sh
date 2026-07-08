#!/usr/bin/env bash
# Tests for route-hint.sh. Run: bash model-router/tests/route-hint.test.sh
set -u

HOOK="$(cd "$(dirname "$0")/.." && pwd)/hooks/route-hint.sh"
fails=0

check() {
  local desc="$1" input="$2" expect="$3"  # expect: substring, or EMPTY
  local out rc
  out=$(printf '%s' "$input" | bash "$HOOK" 2>/dev/null)
  rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "FAIL: $desc — exit code $rc (want 0)"
    fails=$((fails + 1))
    return
  fi
  if [ "$expect" = "EMPTY" ]; then
    if [ -n "$out" ]; then
      echo "FAIL: $desc — expected no output, got: $out"
      fails=$((fails + 1))
      return
    fi
  else
    if ! printf '%s' "$out" | grep -q "$expect"; then
      echo "FAIL: $desc — output missing '$expect', got: $out"
      fails=$((fails + 1))
      return
    fi
  fi
  echo "PASS: $desc"
}

check "complex-reasoning prompt routes to architect" \
  '{"prompt":"How should we approach the move to microservices? Evaluate the trade-offs."}' \
  "model-router:architect"

check "stuck-debugging prompt routes to deep-debugger" \
  '{"prompt":"This test is still failing intermittently and I have no idea why"}' \
  "model-router:deep-debugger"

check "plain coding prompt produces no output" \
  '{"prompt":"Fix the off-by-one in the pagination helper and add a unit test"}' \
  "EMPTY"

check "malformed JSON produces no output" \
  'this is not json' \
  "EMPTY"

check "empty input produces no output" \
  '' \
  "EMPTY"

# The hint must be machine-readable JSON with the documented field.
hint=$(printf '%s' '{"prompt":"Help me design a sharding strategy"}' | bash "$HOOK" 2>/dev/null)
if printf '%s' "$hint" | jq -e '.hookSpecificOutput.additionalContext' >/dev/null 2>&1; then
  echo "PASS: hint is valid JSON with hookSpecificOutput.additionalContext"
else
  echo "FAIL: hint is not valid hook JSON, got: $hint"
  fails=$((fails + 1))
fi

if [ "$fails" -gt 0 ]; then
  echo "$fails test(s) failed"
  exit 1
fi
echo "All tests passed"
