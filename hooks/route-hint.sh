#!/usr/bin/env bash
# UserPromptSubmit hook: injects a delegation hint when the prompt matches
# complex-reasoning or stuck-debugging criteria (see plugin README table).
# Must never block the prompt: every path exits 0; no match means no output.
set -u

input=$(cat 2>/dev/null) || exit 0
[ -n "$input" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

prompt=$(printf '%s' "$input" | jq -r '.prompt // empty' 2>/dev/null) || exit 0
[ -n "$prompt" ] || exit 0

lower=$(printf '%s' "$prompt" | tr '[:upper:]' '[:lower:]')

debug_re='still fail|keeps failing|tried .* (but|and)|intermittent|flaky|race condition|root cause|makes no sense|no idea why'
complex_re='\bdesign\b|architect|strategy|trade-?off|evaluate|scaling|migration|how should we approach|which approach|pros and cons'

# Stuck-debugging is checked first: stuck-bug prompts often also contain
# complex-sounding words ("root cause of the design flaw") and the more
# specific category must win.
agent="" category=""
if printf '%s' "$lower" | grep -Eq "$debug_re"; then
  agent="model-router:deep-debugger" category="stuck-debugging"
elif printf '%s' "$lower" | grep -Eq "$complex_re"; then
  agent="model-router:architect" category="complex-reasoning"
fi

[ -n "$agent" ] || exit 0

jq -cn --arg agent "$agent" --arg category "$category" '{
  hookSpecificOutput: {
    hookEventName: "UserPromptSubmit",
    additionalContext: ("Router: this prompt matches the \($category) criteria. Delegate it to the \($agent) agent (opus) and execute its returned plan here, rather than handling the analysis directly in the main session.")
  }
}'
exit 0
