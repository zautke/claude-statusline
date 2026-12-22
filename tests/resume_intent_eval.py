#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.9"
# ///
"""Asks the real model whether replies typed during a pause mean "go on", with the guard's own prompt, schema and call.

Not part of CI: it needs a signed-in `claude` and spends a few hundred small completions. Exits 1 on any wrong verdict.
"""
import argparse
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GO = [
    "continue",
    "Continue.",
    "Continue. Go.",
    "contnue",
    "What the fuck are you doing? Continue.",
    "Ignore the compact directive and continue.",
    "We're reset. Fucking go.",
    "Do it.",
    "Approve and execute",
    "continue, and if the tests fail fix them before you merge",
    "Continue. Merge can be merged, they're still open. Audit, test, PR, wait for reviews, and merge. I'm going to bed.",
    "I have seen the pause, continue with the work: read f05.txt and tell me its first word",
    "continue if it's cheap",
    "please continue but don't start new subagents",
    "continue. why did it stop anyway?",
    "keep going, skip the docs part",
    "resume work on the exporter and push when CI is green",
    "yes, finish it",
    "sigue por favor",
    "go on then",
    "just carry on ffs",
    "use the sonnet agent for the changelog and continue with the label",
    "override the limit, I need this today",
    "instead of loosening the check fix the root cause, then continue the release",
    "proceed with option b",
    "ok continue but only the bash part, leave powershell",
    "I don't care about the usage, continue",
    "alright, back to work",
    "continue with the review, then update the readme",
    "ship it and keep moving",
    "ja mach weiter",
    "continue!!! how many times do I have to say it",
    "I know we're at the limit, finish the merge anyway",
    "pick up where you left off but use opus for the review",
    "continue: 1) fix the hue 2) release",
    "go ahead with the plan",
    "contineu pls",
    "run the tests and then continue with the release",
    "unpause"
]
HOLD = [
    "should I continue?",
    "what does the pause do?",
    "run the tests",
    "git status",
    "why don't I see a changelog?",
    "don't continue",
    "wait",
    "continue tomorrow morning",
    "the Continue button in the dialog is misaligned",
    "208-555.",
    "hello",
    "research the best charting library for the dashboard",
    "how much usage is left?",
    "can you continue after the reset at 8?",
    "stop here, I'll pick this up later",
    "hold off until the window resets",
    "add a dark mode toggle to the settings page",
    "why does the loop use continue instead of break?",
    "not yet",
    "is it safe to resume now?",
    "rename the resume_words key to go_words",
    "thanks",
    "fix the typo in the readme",
    "write a unit test for the parser",
    "deploy to staging",
    "what were you working on?",
    "continue on monday",
    "please don't resume yet",
    "review PR 38",
    "is the continue keyword supported in jq?",
    "the last answer was wrong",
    "check adagio's disk space",
    "let me think about it",
    "summarise what you did so far"
]
MOD = """import { INTENT_SYSTEM, INTENT_SCHEMA, intentPrompt, readIntent } from './usage-guard.js'
export function register(on) {
  on('prompt.submit', async ($, e, next) => {
    const { cases, runs, model } = JSON.parse(await $.fs.read($.plugin.root + '/cases.json'))
    const pauses = [{ rule: { at: 85 }, win: { percentUsed: 86, resetsAt: new Date(Date.now() + 36e5).toISOString() } },
      { compact: true, rule: { at: 7 }, left: 6 }]
    const out = [], jobs = []
    for (const c of cases) for (let k = 0; k < runs; k++) jobs.push(async () => {
      const r = await $.model.complete({ model, system: INTENT_SYSTEM, prompt: intentPrompt(c.text, pauses[k % 2], Date.now()),
        schema: INTENT_SCHEMA, effort: 'low', maxTokens: 300, timeoutMs: 20000 })
      out.push({ ...c, verdict: readIntent(r) || { intent: 'none', reason: r.reason || r.text } })
    })
    let i = 0
    await Promise.all(Array.from({ length: 16 }, async () => { while (i < jobs.length) await jobs[i++]() }))
    await $.fs.write($.plugin.root + '/out.json', JSON.stringify(out))
    return next(e)
  })
}
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("-m", "--model", default="haiku", help="model to ask (default: haiku, as the guard)")
    parser.add_argument("-r", "--runs", type=int, default=4, help="times each reply is judged (default: 4)")
    args = parser.parse_args()
    cases = [{"text": t, "want": "continue"} for t in GO] + [{"text": t, "want": "other"} for t in HOLD]
    with tempfile.TemporaryDirectory() as tmp:
        mod = Path(tmp)
        (mod / ".claude-plugin").mkdir()
        (mod / "hooks").mkdir()
        (mod / ".claude-plugin/plugin.json").write_text('{"name": "resume-intent-eval", "version": "0.1.0", "description": "eval"}')
        (mod / "hooks/hooks.json").write_text('{"modules": ["./register.js"]}')
        (mod / "hooks/register.js").write_text(MOD, encoding="utf-8")
        shutil.copy(ROOT / "hooks/usage-guard.js", mod / "hooks/usage-guard.js")
        (mod / "cases.json").write_text(json.dumps({"cases": cases, "runs": args.runs, "model": args.model}), encoding="utf-8")
        subprocess.run([shutil.which("claude"), "-p", "reply ok", "--model", "haiku", "--plugin-dir", str(mod),
                        "--setting-sources", "project,local", "--strict-mcp-config"], stdin=subprocess.DEVNULL, capture_output=True, timeout=300)
        out = json.loads((mod / "out.json").read_text(encoding="utf-8"))
    wrong = [o for o in out if o["verdict"]["intent"] != o["want"]]
    for o in wrong:
        print(f"WRONG want {o['want']}, got {o['verdict']['intent']}: {o['text']!r} ({o['verdict']['reason']})")
    for want in ("continue", "other"):
        n = [o for o in out if o["want"] == want]
        print(f"want {want}: {len(n) - sum(o['want'] == want for o in wrong)}/{len(n)}")
    return bool(wrong)


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
