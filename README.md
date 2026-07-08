# model-router

Right model for the right task — automatically.

Claude Code hooks cannot switch the session model, so this plugin routes by
**delegation** instead: your interactive session stays on **sonnet** (fast,
cheap, hands-on for coding), and when a prompt's intent is complex reasoning
or stuck debugging, the session delegates it to an **opus**-pinned advisor
agent that returns a plan or diagnosis for sonnet to execute.

## Why you'd want this

**Example 1 — the expensive model only when it pays off.**
You ask: *"Should we split our monolith into services? How should we
approach the migration?"* The router flags this as complex reasoning; the
session spawns the `architect` agent on opus, which explores your codebase
read-only and returns a migration plan with trade-offs. Sonnet then executes
the plan step by step with you watching. Opus tokens were spent only on the
20-minute analysis, not the 3-hour implementation.

**Example 2 — ordinary coding stays fast and cheap.**
You ask: *"Fix the off-by-one in the pagination helper and add a unit
test."* No hint fires, nothing is delegated — sonnet handles it directly in
the session, fully interactively. Most prompts take this path with zero
added latency or cost.

**Example 3 — a second brain when you're stuck.**
You ask: *"I've tried three fixes for this flaky test and it still fails
intermittently."* The router flags stuck debugging; the `deep-debugger`
agent on opus traces the failure, tests competing hypotheses, and returns a
root-cause diagnosis with the minimal fix. Sonnet applies it. You stopped
burning turns on guess-and-check.

## Decision criteria

| Task intent | Signals | Routed to |
|---|---|---|
| Coding: implement, fix, refactor, test, review | *add, fix, rename, write tests*; names concrete files/functions | Main session (sonnet), no delegation |
| Complex reasoning: architecture, migration strategy, trade-offs, ambiguous multi-system asks | *design, architect, strategy, trade-off, evaluate, how should we approach, scaling, migration* | `model-router:architect` (opus) — returns a plan; sonnet executes |
| Stuck debugging: repeated failed fixes, intermittent/flaky failures, race conditions | *still failing, tried X and Y, intermittent, flaky, race condition, root cause* | `model-router:deep-debugger` (opus) — returns a diagnosis; sonnet fixes |

Routing works two ways, and they compose:

1. **Passive (always on):** the criteria live in each agent's description,
   which Claude Code loads into every session — the main model delegates on
   its own.
2. **Active (hint hook):** a `UserPromptSubmit` hook keyword-scores each
   prompt and, on a match, injects a hint telling the session to delegate.
   On non-matching prompts it emits nothing. It always exits 0 — if `jq` is
   missing or input is malformed, it silently degrades to passive-only
   routing and never blocks your prompt.

## Setup

1. Install the plugin from GitHub:
   `/plugin marketplace add lalitkale/model-router` then
   `/plugin install model-router@model-router` — or clone
   [lalitkale/model-router](https://github.com/lalitkale/model-router) and
   load it locally with `claude --plugin-dir <path>` (or drop it in
   `~/.claude/skills/`).
2. Put your session on sonnet: `/model sonnet`, or `"model": "sonnet"` in
   your `settings.json`. (A plugin cannot set your session model for you.)
3. Requirements: a plan with opus access (the agents pin `model: opus`) and
   `jq` on PATH for the hint hook (optional — routing still works without it).

## Try it locally

To run the plugin from a local checkout without publishing it anywhere:

```bash
# Start a session with the plugin loaded from disk
claude --plugin-dir /path/to/model-router
```

Or from inside a running session, use `/plugin` to add the directory as a
local plugin. Then:

1. Put the session on sonnet: `/model sonnet`.
2. Verify the pieces loaded: the `model-router:architect` and
   `model-router:deep-debugger` agents should appear in the agent list, and
   `/hooks` should show the `route-hint.sh` UserPromptSubmit hook.
3. Paste the probe prompts below and confirm each routes as expected.
4. To tune sensitivity, edit the `debug_re` / `complex_re` regexes in
   `hooks/route-hint.sh` and re-run the test suite:
   `bash tests/route-hint.test.sh`.

## Cost optimization: estimates and forecasts

Model pricing (Claude API, July 2026): Opus is $5 input / $25 output per
million tokens; Sonnet is $3 / $15 — i.e. **Sonnet costs 60% of Opus on
every token**, input and output alike. (Through 2026-08-31, Sonnet 5
introductory pricing of $2 / $10 makes it 40% of Opus.)

That uniform ratio makes the router's economics simple. If a fraction `d`
of your session's tokens end up on Opus (the delegated complex work) and
the rest on Sonnet, your cost relative to running the whole session on
Opus is `d + 0.6 × (1 − d)`:

| Share of tokens on Opus (complex work) | Cost vs. all-Opus | Savings |
|---|---|---|
| 10% | 64% | **36%** |
| 20% | 68% | **32%** |
| 30% | 72% | **28%** |
| 50% | 80% | **20%** |

**Worked example — a heavy agentic coding day.** Say a day of Claude Code
use processes ~5M input and ~200K output tokens (agentic loops re-send
context, so input dominates):

- **All-Opus session:** 5M × $5 + 0.2M × $25 = **$30/day**
- **Routed (15% delegated to Opus advisors):** Opus share $4.50 + Sonnet
  share $15.30 ≈ **$19.80/day** — about **34% saved**, ~$220/month for a
  daily driver
- **All-Sonnet session (the floor):** **$18/day** — the router costs ~10%
  more than never using Opus, which is the price of getting Opus-quality
  plans and diagnoses on the hard 15%

Under Sonnet 5's introductory pricing the same 15%-delegated day costs
~$14.70 — **51% below all-Opus**.

Honest caveats on these forecasts:

- **Delegation overhead.** An advisor agent starts cold and re-reads
  context, adding roughly 5–15% extra tokens on delegated tasks. The table
  ignores this; treat the savings figures as upper bounds.
- **Prompt caching** lowers absolute costs for both configurations
  (cache reads bill at ~10% of input price), so real dollar figures will be
  lower across the board — the *ratios* still hold.
- **On subscription plans** (Pro/Max) the currency is usage-limit headroom
  rather than dollars — the same ratios apply to how fast you burn limits.
- The right comparison depends on your baseline: coming from all-Opus, the
  router saves 20–36%; coming from all-Sonnet, it's a small premium bought
  specifically for quality on complex work.

## Validating routing (probe prompts)

Paste these into a session with the plugin installed:

- "How should we approach sharding the users table? Evaluate the
  trade-offs." → expect delegation to `model-router:architect`.
- "This integration test is still failing intermittently after three
  fixes." → expect delegation to `model-router:deep-debugger`. Note: this
  probe needs a repo with a real failing test — in a clean repo the session
  correctly investigates, finds nothing to diagnose, and asks for specifics
  instead of spending opus tokens on a nonexistent bug.
- "Rename `getUser` to `fetchUser` across the repo." → expect sonnet to
  handle it directly, no delegation.

## Limitations

- A plugin cannot change your session model — step 2 of Setup is manual.
- The hint hook is a heuristic nudge; the main model makes the final call.
  Edit the regexes in `hooks/route-hint.sh` to tune it.

## License

[MIT](LICENSE)
