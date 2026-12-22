#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.9"
# ///
"""The compact slot (percentage left until auto-compact fires), against either renderer.

Runs the bash renderer on macOS and Linux and the PowerShell one on Windows; cases run in parallel.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MARGIN = 4  # STATUS_LINE_AREA_HORIZONTAL_MARGIN_CELLS
DISABLERS = ("DISABLE_COMPACT", "DISABLE_AUTO_COMPACT", "CLAUDE_AUTOCOMPACT_PCT_OVERRIDE")
LADDER = ("compact_int compact_word compact_no_count resets disk_label compact_short ctx_int no_parens disk_int ctx_no_total no_free fable_short disk_value "
          "ctx_no_used fable_label fable_segment seven_label five_label ctx_label compact_label compact_segment "
          "seven_segment five_segment").split()
PIN = ["model", "cwd", "context", "compact", "disk", "five_hour", "seven_day", "fable"]


def payload(total_in=50400, out=700, pct=25, size=200000, limits=True):
    data = {"model": {"display_name": "Claude"},
            "context_window": {"used_percentage": pct, "total_input_tokens": total_in,
                               "total_output_tokens": out, "context_window_size": size}}
    if limits:
        data["rate_limits"] = {"five_hour": {"used_percentage": 20}, "seven_day": {"used_percentage": 30}}
    return data


class Renderer:
    def __init__(self, command, tmp):
        self.command, self.tmp, self.count = command, Path(tmp), 0

    def __call__(self, cfg=None, data=None, cols=400, env=None, user=None, project=None, local=None, color=False, reported=None):
        """One render in its own home, config dir and project; returns the drawn text with the disk size masked."""
        self.count += 1
        home = Path(tempfile.mkdtemp(dir=self.tmp))
        config, work = home / "config", home / "work"
        (work / ".claude").mkdir(parents=True)
        config.mkdir()
        for path, content in ((config / "statusline.json", cfg), (config / "settings.json", user),
                              (work / ".claude/settings.json", project), (work / ".claude/settings.local.json", local)):
            if content is not None:
                path.write_text(json.dumps(content), encoding="utf-8")
        data = dict(data or payload(), session_id="0d-test")
        if reported is not None:  # what the plugin's mod hands over: Claude Code's own threshold
            handed = home / "cache/claude-statusline/compact"
            handed.mkdir(parents=True)
            (handed / "0d-test").write_text(reported, encoding="utf-8")
        data["workspace"] = {"project_dir": str(work), "current_dir": str(home)}
        full = {k: v for k, v in os.environ.items() if k not in DISABLERS and k not in ("NO_COLOR", "CLAUDE_PROFILE")}
        full.update(HOME=str(home), USERPROFILE=str(home), CLAUDE_CONFIG_DIR=str(config), XDG_CACHE_HOME=str(home / "cache"),
                    CLAUDE_STATUSLINE_NO_LIVE_COLS="1", CLAUDE_STATUSLINE_DISABLE_REFRESH="1", CLAUDE_STATUSLINE_NO_INDICATOR="1", COLUMNS=str(cols))
        if not color:
            full["NO_COLOR"] = "1"
        full.update(env or {})
        done = subprocess.run(self.command, input=json.dumps(data).encode(), capture_output=True, env=full, cwd=home, timeout=60)
        assert done.returncode == 0, done.stderr.decode(errors="replace")
        text = done.stdout.decode("utf-8").replace("\r\n", "\n").rstrip()
        return re.sub(r"\d+(\.\d)?[GMK](?=$| free| ●)", lambda m: "N" * len(m[0]), text.replace(home.name, "H" * len(home.name)))


def slot(line):
    """The compact slot's text, or None."""
    return next((s for s in line.split(" ● ") if s.startswith(("compact", "cpt"))), None)


def cases(run):
    only = {"segments": ["model", "compact"]}
    bar = {"segments": ["compact"]}

    def value(want, tokens, pct, **kw):
        got = slot(run(only, payload(*tokens, pct, 1000000, False), **kw))
        assert got and got.endswith(f"({want}%)"), f"want {want}%, got {got}"

    # Live readings from Claude Code 2.1.354: (input, output), used_percentage -> its "N% until auto-compact".
    live = {"100k": (3, (64703, 4), 65), "120k": (4, (83430, 4), 70), "200k": (6, (157710, 4), 79),
            "200k, output counts": (3, (157773, 3549), 79), "200k at 98": (2, (163492, 4), 82), "200k at 99": (1, (165656, 4), 83)}
    for name, (want, tokens, pct) in live.items():
        yield f"live {name}", lambda w=want, t=tokens, p=pct: value(w, t, p)
    yield "live 40% override", lambda: value(10, (64710, 4), 32, env={"CLAUDE_AUTOCOMPACT_PCT_OVERRIDE": "40"})
    yield "override above the default trigger is ignored", lambda: value(3, (64703, 4), 65, env={"CLAUDE_AUTOCOMPACT_PCT_OVERRIDE": "100"})
    yield "invalid override is ignored", lambda: value(3, (64703, 4), 65, env={"CLAUDE_AUTOCOMPACT_PCT_OVERRIDE": "40%"})
    yield "past the trigger", lambda: value(0, (190000, 0), 95)
    yield "after /compact", lambda: value(100, (0, 0), 0)
    yield "window below the reserve", lambda: value(50, (10000, 0), 50)

    def text(want, *args, **kw):
        got = slot(run(*args, **kw))
        assert got == want, f"want {want!r}, got {got!r}"

    yield "output counts when the input rounds to 0%", lambda: text("compact █████████▋░░ (80%)", data=payload(999, 32000, 0))
    yield "window capped at the context size", lambda: text("compact █████████▌░░ (79%)", data=payload(2999, 32000, 1))
    on, off = "compact ████████▎░░░ (69%)", "compact (OFF)"
    true, false = {"autoCompactEnabled": True}, {"autoCompactEnabled": False}
    yield "on by default, in the default slots", lambda: text(on)
    yield "no response yet", lambda: text("compact ░░░░░░░░░░░░", data=payload(0, 0, None))
    yield "no response yet, threshold reported", lambda: text("compact @ 367.0K ░░░░░░░░░░░░", data=payload(0, 0, None), reported="367000")
    yield "a worked-out threshold is never printed", lambda: text("compact ███████████▊ (98%)", data=payload(9000, 0, 2, 1000000))
    yield "reported threshold", lambda: text("compact @ 366.6K ███████████▊ (98%)", data=payload(8000, 0, 2, 1000000), reported="366550")
    yield "a million and more stays in K", lambda: text("compact @ 1167.0K ███████████▉ (99%)", data=payload(8000, 0, 1, 2000000), reported="1167000")
    for bad in ("", "0", "x", "-5"):
        yield f"reported {bad!r} is ignored", lambda b=bad: text(on, reported=b)
    # The mod hands over the session's live state, which beats every settings file and variable.
    yield "live on beats the settings", lambda: text("compact @ 366.6K ███████████▊ (98%)", data=payload(8000, 0, 2, 1000000), user=false, reported="366550")
    yield "live off beats the settings", lambda: text(off, reported="off")
    yield "live off hides the slot too", lambda: text(None, dict(bar, displayCompactionWhenAutoIsOff=False, segments=["model", "compact"]), reported="off")
    for name in DISABLERS[:2]:
        yield f"off: {name}", lambda n=name: text(off, env={n: "1"})
        yield f"on: {name}=0", lambda n=name: text(on, env={n: "0"})
    yield "variable beats the setting", lambda: text(off, env={"DISABLE_AUTO_COMPACT": "1"}, local=true)
    for scope in ("user", "project", "local"):
        yield f"off: {scope} settings", lambda s=scope: text(off, **{s: false})
    yield "local true beats user false", lambda: text(on, local=true, user=false)
    yield "local false beats user true", lambda: text(off, local=false, user=true)
    yield "a file without the key is passed over", lambda: text(off, local={"model": "x"}, user=false)
    yield "a non-boolean setting is passed over", lambda: text(off, local={"autoCompactEnabled": "yes"}, user=false)

    key = "displayCompactionWhenAutoIsOff"
    yield f"{key} true", lambda: text(off, {key: True}, user=false)
    yield f"{key} false, off", lambda: text(None, {key: False}, user=false)
    yield f"{key} false, on", lambda: text(on, {key: False})
    yield f"{key} must be a boolean", lambda: text(off, {key: "no", "labels": {"compact": "custom"}}, user=false)

    def nothing_left():
        got = run({**bar, key: False}, user=false)
        assert got == "", repr(got)
    yield "hidden as the only slot", nothing_left

    def bypass(cols):
        kw = dict(cols=cols, user=false)
        without = run({"segments": [s for s in PIN if s != "compact"]}, **kw)
        got = run({"segments": PIN, key: False}, **kw)
        assert got == without, f"\n{got}\n{without}"
    for cols in (400, 130, 110, 95, 80, 65, 50, 35, 20):
        yield f"hidden leaves no trace at {cols} columns", lambda c=cols: bypass(c)

    def shrinks():
        full = run(only)
        got = run(only, cols=len(full) - 4 + MARGIN)
        cells = re.search(r"([█▉▊▋▌▍▎▏░]{2,})", got)
        assert cells and len(cells[1]) == 8, got
    yield "its bar shrinks", shrinks

    def colours():
        got = run(only, color=True)
        # What is left is one colour, the number's; the used part keeps the grey track.
        assert "\x1b[38;5;240mcompact\x1b[0m \x1b[48;2;76;76;76m" + "\x1b[38;2;151;164;23m█" * 8 + "\x1b[38;2;151;164;23m▎   \x1b[0m" in got, repr(got)
        assert "(\x1b[38;2;151;164;23m69%" in got, repr(got)
    yield "colours", colours

    def ends(tokens, pct, want):
        got = run(only, payload(*tokens, pct), color=True)
        assert want in got, f"want {want!r} in {got!r}"
    yield "100% left is full green", lambda: ends((0, 0), 0, "\x1b[38;2;40;170;60m100%")
    yield "100% left fills the bar with green", lambda: ends((0, 0), 0, "\x1b[48;2;76;76;76m" + "\x1b[38;2;40;170;60m█" * 12 + "\x1b[0m")
    yield "0% left is full red", lambda: ends((190000, 0), 95, "\x1b[38;2;180;0;0m0%")
    yield "0% left empties the bar", lambda: ends((190000, 0), 95, "\x1b[48;2;76;76;76m" + " " * 12 + "\x1b[0m")

    def ring(tokens, pct, left, rgb):
        """Ring glyphs: U+FF080+n is an n% arc clockwise from the top, U+FF000+n the rest of the ring. The arc is what
        has been used, in grey; the rest is what is left, in colour."""
        got = run({**only, "style": "ring"}, payload(*tokens, pct), color=True)
        used = 100 - left
        assert f"\x1b[38;2;{rgb}m{chr(0xFF000 + used)}\x1b[38;2;76;76;76m{chr(0xFF080 + used)}\x1b[0m" in got, repr(got)
    if os.name != "nt":  # the PowerShell renderer has no rings
        yield "ring at 100% left is all green", lambda: ring((0, 0), 0, 100, "40;170;60")
        yield "ring at 69% left", lambda: ring((50400, 700), 25, 69, "151;164;23")
        yield "ring at 0% left is all grey", lambda: ring((190000, 0), 95, 0, "180;0;0")

    # ---- bars: eighths of a cell on a solid track ----
    def eighths(used, width, want):
        got = run({"segments": ["context"], "widths": {"context": width}}, payload(used * 10000, 0, used, 1000000))
        assert got.startswith(f"ctx {want} "), f"{used}% in {width}: want {want!r}, got {got!r}"
    for used, width, want in ((0, 3, "░░░"), (1, 3, "▏░░"), (13, 3, "▍░░"), (50, 3, "█▌░"), (73, 3, "██▎"), (99, 3, "██▉"),
                              (100, 3, "███"), (27, 6, "█▋░░░░"), (37, 12, "████▌░░░░░░░")):
        yield f"bar: {used}% in {width} cells", lambda u=used, w=width, x=want: eighths(u, w, x)

    def track():
        got = run({"segments": ["context"], "widths": {"context": 3}}, payload(500000, 0, 50, 1000000), color=True)
        want = ("\x1b[48;2;76;76;76m\x1b[38;2;40;170;60m█\x1b[38;2;158;164;21m▌ \x1b[0m")
        assert want in got, f"want {want!r} in {got!r}"
    yield "bar: the rest of the partial cell and the track are one background", track

    def survives(cols, cells, label):
        """The line that lost every bar on adagio: six gauges, default bar style, Claude Code's threshold reported."""
        data = payload(130400, 0, 33, 1000000)
        got = run({"segments": [s for s in PIN if s != "cwd"]}, data, cols=cols, reported="367000")
        bars = re.findall(r"[█▉▊▋▌▍▎▏░]{2,}", got)
        assert len(bars) == 6 and {len(b) for b in bars} == {cells} and label in got, f"{cols}: {got!r}"
    # Widths of a line without the folder, whose length differs between hosts.
    for cols, cells, label in ((152, 5, "compact @ 367.0K "), (135, 3, "compact @ 367.0K "), (133, 3, "compact @ 367K "),
                               (129, 3, "cpt @ 367K "), (126, 3, "compact ")):
        yield f"bars at {cols} columns", lambda c=cols, n=cells, l=label: survives(c, n, l)

    def same_hue(used):
        """The gauge that drains uses the scale of those that fill, reversed: N% left has the hue of (100 - N)% used."""
        styles = (["bar"] if used % 10 == 0 else []) + (["ring"] if os.name != "nt" else [])
        for style in styles:
            got = run({"segments": ["context", "compact"], "style": style}, payload(used * 10000, 0, used, 1000000), color=True, reported="1000000")
            ctx, room = got.split(" ● ")
            number = lambda part, n: re.search(rf"38;2;([\d;]+)m{n}%", part)[1]
            assert number(ctx, used) == number(room, 100 - used), f"{used}% used, {style}: {got!r}"
            if style == "ring":
                drawn = lambda part: set(re.findall(r"38;2;([\d;]+)m[\U000ff000-\U000ff0ff]", part)) - {"76;76;76"}
                assert drawn(ctx) == drawn(room) == {number(ctx, used)}, f"{used}% used, ring: {got!r}"
    for used in range(0, 101, 10 if os.name == "nt" else 1):
        yield f"hue of {used}% used equals {100 - used}% left", lambda u=used: same_hue(u)

    def step(name, want, **kw):
        cfg = {"segments": ["compact"], "fit": {"ladder": [name]}, **kw.pop("cfg", {})}
        got = run(cfg, cols=6, **kw)
        assert got == want, f"{name}: want {want!r}, got {got!r}"
    yield "step compact_int", lambda: step("compact_int", "compact @ 167K (69%)", reported="167000")
    yield "step compact_word", lambda: step("compact_word", "cpt @ 167.0K (69%)", reported="167000")
    yield "step compact_no_count", lambda: step("compact_no_count", "compact (69%)", reported="167000")
    yield "a custom label replaces the text", lambda: step("resets", "room (69%)", cfg={"labels": {"compact": "room"}})
    yield "step compact_short", lambda: step("compact_short", "cpt (69%)")
    yield "step compact_short keeps a short label", lambda: step("compact_short", "ac (69%)", cfg={"labels": {"compact": "ac"}})
    yield "step no_parens", lambda: step("no_parens", "compact 69%")
    yield "step compact_label", lambda: step("compact_label", "(69%)")
    yield "step compact_segment", lambda: step("compact_segment", "")
    yield "off: step compact_short", lambda: step("compact_short", "cpt (OFF)", user=false)
    yield "off: step compact_label drops the slot", lambda: step("compact_label", "", user=false)
    yield "off: step no_parens", lambda: step("no_parens", "compact OFF", user=false)

    def progression(user):
        """At the exact width of the k-step line the default ladder shows k steps; one column less shows the next."""
        live = "off" if user else "167000"
        def floor(k):
            return run({"segments": PIN, "fit": {"ladder": LADDER[:k]}}, cols=6, user=user, reported=live)
        with ThreadPoolExecutor(4) as pool:
            floors = list(pool.map(floor, range(len(LADDER) + 1)))
        # A step with nothing to give (compact_segment once OFF has left, resets with no reset times) is walked past.
        lines = [line for k, line in enumerate(floors) if not k or line != floors[k - 1]]
        idle = {LADDER[k - 1] for k in range(1, len(floors)) if floors[k] == floors[k - 1]}
        assert idle == {"resets"} | ({"compact_int", "compact_no_count", "compact_word", "compact_segment"} if user else set()), idle
        def check(k):
            at = run({"segments": PIN}, cols=len(lines[k]) + MARGIN, user=user, reported=live)
            assert at == lines[k], f"width {len(lines[k])}: want {lines[k]!r}, got {at!r}"
            if k + 1 < len(lines):
                assert len(lines[k + 1]) < len(lines[k]), lines[k + 1]
                below = run({"segments": PIN}, cols=len(lines[k]) + MARGIN - 1, user=user, reported=live)
                assert below == lines[k + 1], f"below {len(lines[k])}: want {lines[k + 1]!r}, got {below!r}"
        with ThreadPoolExecutor(4) as pool:
            list(pool.map(check, range(len(lines))))
    yield "ladder progression", lambda: progression(None)
    yield "ladder progression, off", lambda: progression(false)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("-b", "--bash", default="bash", help="bash to run the bash renderer with (default: bash)")
    parser.add_argument("-j", "--jobs", type=int, default=6, help="cases to run at once (default: 6)")
    parser.add_argument("-k", "--keyword", default="", help="run only the cases whose name contains this")
    args = parser.parse_args()
    if os.name == "nt":
        command = ["pwsh", "-NoProfile", "-NonInteractive", "-File", str(ROOT / "scripts/statusline-command.ps1")]
    else:
        command = [args.bash, str(ROOT / "scripts/statusline-command.sh")]
    failed = 0
    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor(args.jobs) as pool:
        run = Renderer(command, tmp)
        jobs = [(name, pool.submit(case)) for name, case in cases(run) if args.keyword in name]
        for name, job in jobs:
            error = job.exception()
            if error:
                failed += 1
                print(f"FAIL {name}: {type(error).__name__}: {error}", file=sys.stderr)
    print(f"{len(jobs) - failed}/{len(jobs)} cases passed ({run.count} renders)")
    return bool(failed) or not jobs


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    sys.exit(main())
