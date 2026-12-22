// claude-statusline compact guard: pure rule logic, no engine calls. The wiring, and the freeze it shares with the
// usage guard, live in register.js.

export const DEFAULTS = Object.freeze({ enabled: true, rules: [{ at: 7, action: 'pause' }] })
export const PASSING_COMMANDS = ['compact', 'clear', 'autocompact'] // what answers this freeze is never held back by it

const text = (v) => typeof v === 'string' && v.trim() !== ''

// A usable rule, or undefined. `at` is the percentage left until auto-compact.
function readRule(r) {
  if (!r || !Number.isFinite(r.at) || r.at <= 0 || r.at > 100) return undefined
  if (r.action === 'pause') return { at: r.at, action: 'pause' }
  if (r.action === 'directive' && text(r.message)) return { at: r.at, action: 'directive', message: r.message }
  const run = typeof r.run === 'string' ? [r.run] : r.run
  if (r.action === 'script' && Array.isArray(run) && run.length && run.every(text)) return { at: r.at, action: 'script', run }
  return undefined
}

// Reads `compact_guard` from statusline.json text. Absent or invalid falls back to DEFAULTS, never to off.
export function loadConfig(raw) {
  let g
  try { g = JSON.parse((raw || '{}').replace(/^\uFEFF/, '')).compact_guard } catch { return DEFAULTS } // BOM: Windows editors
  if (!g || typeof g !== 'object') return DEFAULTS
  let rules = DEFAULTS.rules
  if (Array.isArray(g.rules)) {
    const ok = g.rules.map(readRule).filter(Boolean)
    if (ok.length || !g.rules.length) rules = ok // an explicit [] is honoured
  }
  return { enabled: g.enabled !== false, rules }
}

// What a context usage with its breakdown says: { threshold, tokens, left }, or { isOff } when auto-compact is off. No
// tokens: no response yet in this window (a fresh or just compacted conversation). Output tokens count towards
// compaction, and the rounding is Claude Code's own ("N% until auto-compact").
export function reading(context) {
  if (context?.breakdown?.isAutoCompactEnabled === false) return { isOff: true }
  const threshold = context?.breakdown?.autoCompactThreshold
  if (!(threshold > 0)) return {}
  if (context.tokens === undefined) return { threshold }
  const u = context.breakdown.apiUsage
  const tokens = u ? (u.input_tokens || 0) + (u.cache_creation_input_tokens || 0) + (u.cache_read_input_tokens || 0) + (u.output_tokens || 0)
    : context.tokens
  return { threshold, tokens, left: Math.max(0, Math.min(100, Math.round((threshold - tokens) * 100 / threshold))) }
}

// Which rules have fired. Each remembers the level it fired at, and is armed again once more than that is left.
export function ledger() {
  const fired = new Map()
  const key = (r) => JSON.stringify(r)
  return {
    mark: (r, left) => { fired.set(key(r), Math.max(r.at, left ?? 0)) },
    rearm: (left) => { for (const [k, level] of fired) if (left === undefined || left > level) fired.delete(k) },
    due: (left, rules) => rules.filter((r) => left <= r.at && !fired.has(key(r))),
    waiting: (rules) => rules.filter((r) => !fired.has(key(r))),
  }
}
