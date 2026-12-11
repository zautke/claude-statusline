// claude-statusline usage guard: pure rule logic, no engine calls, so tests drive it directly.
// The engine wiring (events, deny, notices) lives in register.js.

export const DEFAULTS = Object.freeze({ enabled: true, inject: true, rules: [{ at: 85, action: 'pause' }] })
const ACTIONS = ['note', 'pause']

// Reads `usage_guard` from statusline.json text. Absent or invalid falls back to DEFAULTS,
// so a broken config never disables the pause the user relies on.
export function loadConfig(raw) {
  let g
  try { g = JSON.parse((raw || '{}').replace(/^\uFEFF/, '')).usage_guard } catch { return DEFAULTS } // BOM: Windows editors
  if (!g || typeof g !== 'object') return DEFAULTS
  let rules = DEFAULTS.rules
  if (Array.isArray(g.rules)) {
    const ok = g.rules.filter((r) => r && Number.isFinite(r.at) && r.at > 0 && r.at <= 100 && ACTIONS.includes(r.action))
    if (ok.length || !g.rules.length) rules = ok // every rule invalid: keep the default pause; an explicit [] is honoured
  }
  return { enabled: g.enabled !== false, inject: g.inject !== false, rules: [...rules].sort((a, b) => a.at - b.at) }
}

export const fiveHour = (rateLimits) => (rateLimits || []).find((w) => w.kind === 'five_hour')

// The usage figures are what the last response reported; after a long idle the window may already have reset.
const isDead = (win, now) => Date.parse((win && win.resetsAt) || '') <= now

// What the user's reply to a pause grants: pause rules up to `at` stay quiet until that window resets.
// A time bound, not a resetsAt string match, so a reset time that differs by a second cannot re-arm the rule.
export const resume = (rule, win, now) => ({ at: rule.at, until: Date.parse((win && win.resetsAt) || '') || now + 5 * 3600e3 })

// The highest pause rule the 5h window has crossed, above what the user already resumed past in this window.
export function duePause(win, rules, resumed, now) {
  if (!win || isDead(win, now)) return undefined
  const floor = resumed && now < resumed.until ? resumed.at : 0
  const due = rules.filter((r) => r.action === 'pause' && win.percentUsed >= r.at && r.at > floor)
  return due[due.length - 1]
}

// Note rules the 5h window has crossed, highest last.
export const dueNotes = (win, rules) => (win ? rules.filter((r) => r.action === 'note' && win.percentUsed >= r.at) : [])

export function resetText(resetsAt, now) {
  const t = Date.parse(resetsAt || '')
  if (!Number.isFinite(t)) return 'reset time unknown'
  const d = new Date(t)
  const clock = `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`
  const mins = Math.max(0, Math.round((t - now) / 60000))
  return `resets ${clock}, ${Math.floor(mins / 60)}h${String(mins % 60).padStart(2, '0')}m left`
}

// One line for the model: `5h 62% (resets 18:40, 2h05m left) · 7d 41%`.
export function usageLine(rateLimits, now) {
  const parts = []
  for (const w of rateLimits || []) {
    if (w.kind === 'five_hour') { if (!isDead(w, now)) parts.push(`5h ${w.percentUsed}% (${resetText(w.resetsAt, now)})`) }
    else if (w.kind === 'seven_day') parts.push(`7d ${w.percentUsed}%`)
    else if (w.kind === 'spend_limit') parts.push(`spend ${w.percentUsed}%`)
  }
  return parts.join(' · ')
}
