# Compact guard and computed compact label: design (approved 2026-12-21)

**Why.** Auto-compact replaces the conversation with a summary. The owner wants to see where it will fire, and wants
work frozen just before it, as the usage guard freezes it before the 5-hour limit.

## Approaches

1. **Extend the existing mod (chosen).** It already holds the freeze, and Claude Code gives it the exact figure
   (`$.session.usage({ breakdown: 'summary' }).context.breakdown.autoCompactThreshold`).
2. Let the renderer trigger the guard. It can neither stop tools nor reach subagents.
3. Settings hooks. They receive no context figures, and would need a script per OS.

## Label

`left before compact @ 367.0K`, `left before compact @ 367K`, `left before compact`, `compact`, `cpt`. New ladder steps `compact_int`,
`compact_no_count` and `compact_word` run first of all, so the longer label never costs another slot anything;
`compact_short` keeps its place. A label set in `labels.compact` replaces the first four. `(OFF)` reads `compact (OFF)`.

The mod writes the threshold to `<cache>/claude-statusline/compact/<session id>`; the renderers use it for the count and
the percentage. Without it (older Claude Code, no response yet) they work it out as before.

## Guard

`"compact_guard": {"enabled": true, "rules": [{"at": 7, "action": "pause"}]}`; `at` is the percentage left. An absent or
unreadable key means the default, never off. A rule fires once, and is armed again when the context has room again.

- `pause`: the usage guard's freeze and resume, shared code and shared `resume_*` settings. `/compact`, `/clear` and
  `/autocompact` pass. An automatic compaction that arrives before the rule fired is skipped and freezes instead.
  The freeze also ends when the context has room again (after `/compact`, `/clear` or a larger window).
- `directive` (`message`): reaches the main agent after its next tool call, or with the next prompt.
- `script` (`run`: a path or an argument list, no shell): gets the figures as JSON on stdin; failure is a toast.

Non-goals: subagents' own context windows; acting when auto-compact is off.
