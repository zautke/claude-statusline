#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.9"
# ///
"""The status dot (grey, red while an action is pending, green when done), against either renderer and toggle.

Runs the bash pair on macOS and Linux and the PowerShell pair on Windows.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MARGIN, FULL_GAP, NEAR_GAP = 4, 10, 4
DOT = "\u2b24"
GREY, RED, GREEN = "38;5;237", "38;5;196", "38;5;40"
SGR = re.compile(r"\x1b\[[0-9;]*m|\x1b\]8;[^;\x07\x1b]*;[^\x07\x1b]*(?:\x1b\\|\x07)")
PAYLOAD = {"session_id": "s1", "model": {"display_name": "Claude"},
           "context_window": {"used_percentage": 25, "total_input_tokens": 50400, "context_window_size": 200000},
           "rate_limits": {"five_hour": {"used_percentage": 20}, "seven_day": {"used_percentage": 30}}}


class Rig:
    def __init__(self, shell, tmp):
        self.shell = shell
        self.home = Path(tmp)
        self.config, self.cache = self.home / "config", self.home / "cache"
        self.ind = self.cache / "claude-statusline/indicator"
        (self.home / "work").mkdir(parents=True)
        self.config.mkdir()
        self.env = {k: v for k, v in os.environ.items() if k not in ("NO_COLOR", "CLAUDE_STATUSLINE_NO_INDICATOR", "CLAUDE_STATUSLINE_NOW")}
        self.env.update(HOME=str(self.home), USERPROFILE=str(self.home), CLAUDE_CONFIG_DIR=str(self.config),
                        XDG_CACHE_HOME=str(self.cache), CLAUDE_STATUSLINE_NO_LIVE_COLS="1", CLAUDE_STATUSLINE_DISABLE_REFRESH="1")
        self.configure({})

    def configure(self, cfg):
        (self.config / "statusline.json").write_text(json.dumps(cfg), encoding="utf-8")

    def command(self, name):
        script = str(ROOT / "scripts" / f"{name}.{self.shell}")
        return ["bash", script] if self.shell == "sh" else ["pwsh", "-NoProfile", "-File", script]

    def render(self, cols=300, session="s1"):
        """(row 1 without escapes, the SGR parameters in front of the dot)."""
        data = dict(PAYLOAD, session_id=session, workspace={"current_dir": str(self.home / "work")})
        out = subprocess.run(self.command("statusline-command"), input=json.dumps(data), capture_output=True, encoding="utf-8",
                             cwd=self.home / "work", env=dict(self.env, COLUMNS=str(cols)), timeout=60)
        assert out.returncode == 0, out.stderr
        row = out.stdout.split("\n")[0]
        colour = re.search(r"\x1b\[([0-9;]*)m" + DOT, row)
        return SGR.sub("", row), colour.group(1) if colour else None

    def toggle(self, *args):
        return subprocess.run(self.command("resets-toggle") + list(args), capture_output=True, encoding="utf-8", env=self.env, timeout=60,
                              stdin=subprocess.DEVNULL)

    def state(self, name, line):
        self.ind.mkdir(parents=True, exist_ok=True)
        (self.ind / name).write_text(line + "\n", encoding="utf-8")


def cells(text):
    return sum(2 if unicodedata.east_asian_width(c) in "WF" else 1 for c in text)


def gap(row):
    before = row[:row.index(DOT)]
    return len(before) - len(before.rstrip(" "))


def wait_for(check, seconds=20):
    end = time.time() + seconds
    while time.time() < end:
        if check():
            return True
        time.sleep(0.1)
    return False


def case_rest(rig):
    row, colour = rig.render()
    assert row.count(DOT) == 1 and row.rstrip().endswith(DOT), row
    assert colour == GREY and gap(row) == FULL_GAP, (colour, gap(row), row)


def case_states(rig):
    now = int(time.time())
    for name in ("action", "s1"):
        for line, want in ((f"pending {now}", RED), (f"done {now + 60}", GREEN), (f"done {now - 1}", GREY),
                           (f"pending {now - 3600}", GREY), ("junk", GREY)):
            rig.state(name, line)
            assert rig.render()[1] == want, (name, line)
            (rig.ind / name).unlink()
    rig.state("action", f"done {now + 60}")
    rig.state("s1", f"pending {now}")
    assert rig.render()[1] == RED, "red wins over green"


def case_fit(rig):
    """Never dropped, never past the budget, never more than the full gap."""
    for cols in list(range(300, 20, -3)) + [16, 12]:
        row, _ = rig.render(cols, session="")
        assert row.count(DOT) == 1, (cols, row)
        assert cells(row.rstrip()) <= cols - MARGIN, (cols, cells(row), row)
        assert 0 <= gap(row) <= FULL_GAP, (cols, gap(row), row)


def case_gap_gives_first(rig):
    """The gap alone pays from 10 down to 4; only then do bars shrink, and the gap stays noticeable."""
    wide = rig.render(400, session="")[0].rstrip()
    segments = wide[:wide.index(DOT)].rstrip()
    base = cells(segments) + MARGIN + 2
    for g in range(FULL_GAP, NEAR_GAP - 1, -1):
        row = rig.render(base + g, session="")[0]
        assert gap(row) == g and row.startswith(segments), (g, gap(row), row)
    row = rig.render(base + NEAR_GAP - 1, session="")[0]
    assert gap(row) >= NEAR_GAP and not row.startswith(segments) and "7d" in row, (gap(row), row)


def case_disabled(rig):
    rig.configure({"indicator": {"enabled": False}})
    row, colour = rig.render()
    assert DOT not in row and colour is None, row


def case_invalid_config(rig):
    """A bad value rejects the whole file, like every other key: the defaults draw the dot."""
    rig.configure({"indicator": {"enabled": False, "done_seconds": 0}})
    assert DOT in rig.render()[0]


def case_toggle(rig):
    rig.configure({"indicator": {"done_seconds": 2}})
    settings = rig.config / "settings.json"
    settings.write_text(json.dumps({"statusLine": {"type": "command", "command": "bash ~/.claude/claude-statusline/scripts/statusline-launch.sh"}}), encoding="utf-8")
    command = lambda: json.loads(settings.read_text(encoding="utf-8"))["statusLine"]["command"]
    before = command()
    started = time.time()
    out = rig.toggle("--set", "toggle")
    assert out.returncode == 0 and "Reset times" in out.stdout and not out.stderr, (out.returncode, out.stdout, out.stderr)
    assert time.time() - started < 15, "the grey timer must not hold the caller"
    assert (rig.ind / "action").read_text(encoding="utf-8").startswith("done ") and rig.render()[1] == GREEN
    done = command()
    assert done != before and "bsl-cols=" in done, done
    assert wait_for(lambda: command() != done), "no redraw for the return to grey"
    assert not (rig.ind / "action").exists(), "the timer clears the green state"
    assert rig.render()[1] == GREY


def case_refused(rig):
    (rig.config / "statusline.json").write_text("[]", encoding="utf-8")
    out = rig.toggle("--set", "on")
    assert out.returncode == 1, (out.returncode, out.stderr)
    assert not (rig.ind / "action").exists(), "a refused action leaves no dot state"


def case_resize(rig):
    rig.configure({"indicator": {"done_seconds": 30}})
    assert rig.render(300)[1] == GREY, "the first render is not a resize"
    assert rig.render(300)[1] == GREY
    assert rig.render(200)[1] == RED, "a new width is pending"
    assert wait_for(lambda: (rig.ind / "s1").read_text(encoding="utf-8").startswith("done")), "never settled"
    assert rig.render(200)[1] == GREEN


def case_usage(rig):
    out = rig.toggle("--redraw")
    assert (out.returncode, out.stdout, out.stderr) == (0, "", ""), out
    for bad in (["--settle", "../x:1"], ["--settle"], ["--redraw", "--sync"]):
        assert rig.toggle(*bad).returncode == 2, bad


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-s", "--shell", choices=("sh", "ps1"), default="ps1" if os.name == "nt" else "sh")
    args = ap.parse_args()
    failed = 0
    cases = [(n, f) for n, f in globals().items() if n.startswith("case_")]
    for name, case in cases:
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) if sys.version_info >= (3, 10) else tempfile.TemporaryDirectory() as tmp:
            try:
                case(Rig(args.shell, tmp))
                print(f"ok   {name}")
            except Exception as e:  # report every failing case, not just the first
                failed += 1
                print(f"FAIL {name}: {e!r}")
            time.sleep(0.2)
    print(f"{len(cases) - failed}/{len(cases)} passed ({args.shell})")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
