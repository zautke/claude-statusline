#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.9"
# ///
"""The 5h and 7d slots take the newest reading of all sessions (usage.json, written by the mod), against either renderer.

Runs the bash renderer on macOS and Linux and the PowerShell one on Windows; cases run in parallel.
"""
import argparse
import datetime
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NOW = int(time.time())
FIVE, SEVEN = NOW + 7200, NOW + 400000


def iso(epoch):
    return datetime.datetime.fromtimestamp(epoch, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")


def shared(pct, reset):
    return {"pct": pct, "resetsAt": iso(reset), "at": NOW * 1000}


# name, the shared file's text (None: no file), the percentages expected in the 5h and 7d slots; the session says 7 and 17
CASES = [
    ("no file", None, (7, 17)),
    ("higher, same window", json.dumps({"five_hour": shared(80, FIVE + 3), "seven_day": shared(97, SEVEN)}), (80, 97)),
    ("lower, same window", json.dumps({"five_hour": shared(3, FIVE), "seven_day": shared(4, SEVEN)}), (7, 17)),
    ("a later window", json.dumps({"five_hour": shared(2, FIVE + 18000)}), (2, 17)),
    ("a past window", json.dumps({"five_hour": shared(99, NOW - 60)}), (7, 17)),
    ("wrong types", '{"five_hour":{"pct":"x","resetsAt":5},"seven_day":[]}', (7, 17)),
    ("half written", '{"five_hour":{"pct":8', (7, 17)),
    ("empty", "", (7, 17)),
]


def run(command, case):
    name, text, want = case
    with tempfile.TemporaryDirectory() as tmp:
        if text is not None:
            home = Path(tmp) / "claude-statusline"
            home.mkdir()
            (home / "usage.json").write_text(text, encoding="utf-8")
        payload = {"model": {"display_name": "Claude"}, "context_window": {"used_percentage": 25, "context_window_size": 200000},
                   "rate_limits": {"five_hour": {"used_percentage": 7, "resets_at": FIVE},
                                   "seven_day": {"used_percentage": 17, "resets_at": SEVEN}}}
        env = {**os.environ, "CLAUDE_CONFIG_DIR": tmp, "XDG_CACHE_HOME": tmp, "NO_COLOR": "1", "COLUMNS": "240",
               "CLAUDE_STATUSLINE_DISABLE_REFRESH": "1", "CLAUDE_STATUSLINE_NO_LIVE_COLS": "1"}
        out = subprocess.run(command, input=json.dumps(payload), capture_output=True, encoding="utf-8", env=env, timeout=60)
        got = tuple(int(m.group(1)) if (m := re.search(slot + r" [^(]*\((\d+)%\)", out.stdout)) else None for slot in ("5h", "7d"))
        return None if got == want else f"{name}: want {want}, got {got}\n{out.stdout}{out.stderr}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("-b", "--bash", default="bash", help="bash to run the renderer with (default: bash)")
    args = parser.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")  # a Windows console's own code page has no bar glyphs
    command = [args.bash, str(ROOT / "scripts/statusline-command.sh")]
    if os.name == "nt":
        command = ["pwsh", "-NoProfile", "-NonInteractive", "-File", str(ROOT / "scripts/statusline-command.ps1")]
    with ThreadPoolExecutor(4) as pool:
        failures = [f for f in pool.map(lambda c: run(command, c), CASES) if f]
    print("\n".join(failures) or f"ok: {len(CASES)} cases")
    sys.exit(bool(failures))


if __name__ == "__main__":
    main()
