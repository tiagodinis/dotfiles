# pstack models

pstack's skills stay available by name (`/poteto-mode`, `/tdd`, …), but nothing
auto-engages at session start: the plugin's SessionStart hook greps this file for
the exact line below and skips injecting its mandate when it finds it.

`/setup-pstack` writes per-role model rows here; keep the `session hook` line when
you re-run it, and answer "off" if it asks, or it flips back on.

Every role is pinned to the one model this machine runs: DeepSeek Flash. A value
that names a real slug is passed to `task` as `model`, so a pstack dispatch never
inherits a built-in default. Panel roles carry a single entry for that reason —
model diversity is deliberately given up here.

`default effort: session` keeps the parent session's effort, and DeepSeek accepts
`max`. Do not add `@max` to a role and do not add a second model to a panel: the
failure this file prevents is a dispatch landing on a model that rejects the
session's effort.

feature, refactoring: deepseek/deepseek-flash
bug-fix: deepseek/deepseek-flash
perf-issue: deepseek/deepseek-flash
hillclimb: deepseek/deepseek-flash
judgment and prose: deepseek/deepseek-flash
strongest judgment: deepseek/deepseek-flash
how explorer: deepseek/deepseek-flash
how explainer: deepseek/deepseek-flash
why investigators: deepseek/deepseek-flash
why synthesizer: deepseek/deepseek-flash
reflect tooling: deepseek/deepseek-flash
reflect judgment, divergent, synthesizer: deepseek/deepseek-flash
arena runners: deepseek/deepseek-flash
arena cross-judge pool: deepseek/deepseek-flash
swarm workers: deepseek/deepseek-flash
architect runners: deepseek/deepseek-flash
interrogate reviewers: deepseek/deepseek-flash

default effort: session
session hook: off
