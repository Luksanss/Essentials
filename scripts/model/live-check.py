#!/usr/bin/env python3
"""Plays the design's scenarios on a simulated Debug build of Essentials and checks what it does.

It launches the Debug build with `--simulate` (stand-ins for Úschovna, the Compressor, BetterTab's
engine and the old apps; settings of its own, started fresh), drives it through Debug control
(`scripts/debug-control.swift`, addressed to that one copy by its pid) and reads back `state`: the
model's state, what each surface shows and where every window is. So it covers what the model's
scenarios can't: the windows hanging from the real menu-bar item, the zone's targets found through
the windows' own geometry, drops, the keyboard, and quitting.

    scripts/model/live-check.py                      every scenario
    scripts/model/live-check.py chain_ring finder    only the named ones
    scripts/model/live-check.py --app <Essentials.app> …   another build than build/DerivedData.noindex's Debug

What to know before running it:
- It sends nothing: every copy it launches has `--simulate`, and it never runs one without.
- The clipboard, the browser and Finder are only written down (`--simulate-desktop`), except in the
  last scenario, which needs Quit to really quit and lets nothing finish.
- Its windows are real: for about two minutes surfaces come and go under the menu bar, and for
  some of it (the keyboard scenarios) one of them takes the keyboard and is typed into, and Quick
  Look opens. Clicks
  elsewhere don't disturb it (`--ignore-outside-clicks`). A file drag near the menu bar would open
  its zone too.
- It stops only the copies it started, by pid, and removes the files it made (build/live-check).
- A real drag can only be made by hand: this plays the model's side of one.
"""
import json, os, pathlib, shutil, subprocess, sys, time

ROOT = pathlib.Path(__file__).resolve().parent.parent.parent
WORK = ROOT / "build" / "live-check"
FILES = WORK / "files"
STATE = WORK / "state.json"
DC = str(WORK / "debug-control")

arguments = sys.argv[1:]
APP = str(ROOT / "build" / "DerivedData.noindex" / "Build" / "Products" / "Debug" / "Essentials.app")
if arguments[:1] == ["--app"] and len(arguments) >= 2:
    APP = str(pathlib.Path(arguments[1]).resolve())
    arguments = arguments[2:]
ONLY = set(arguments)
BINARY = APP + "/Contents/MacOS/Essentials"
if not os.path.exists(BINARY):
    raise SystemExit(f"No Debug build at {APP}: build the Essentials scheme first.")

pid = None
failures = []
checks = 0
current = ""

def prepare():
    """A folder of its own, the command sender built once, and the prototype's sample files."""
    shutil.rmtree(WORK, ignore_errors=True)
    WORK.mkdir(parents=True)
    subprocess.run(["xcrun", "swiftc", "-O", str(ROOT / "scripts" / "debug-control.swift"), "-o", DC], check=True)
    return make_files()

def make_files():
    """The big ones are sparse: they have their size but take no room, and nothing reads them."""
    (FILES / "Raw footage").mkdir(parents=True)
    def sparse(name, size):
        p = FILES / name
        with open(p, "wb") as f:
            f.truncate(size)
        return str(p)
    f = {}
    f["report"] = sparse("report.mov", 2_400_000_000)
    f["recording"] = sparse("Screen Recording 2026-10-03 at 14.12.mov", 480_000_000)
    f["photos"] = [sparse(f"IMG_{2041+i}.heic", s) for i, s in enumerate([3_100_000, 2_800_000, 3_400_000, 2_900_000, 3_300_000, 3_100_000])]
    f["invoice"] = sparse("invoice-september.pdf", 212_000)
    f["wedding"] = sparse("wedding-4k-master.mov", 45_000_000_000)
    f["talk"] = sparse("talk.mov", 7_000_000_000)
    f["clip"] = sparse("clip.mp4", 8_400_000)
    (FILES / "Raw footage" / "A001.mov").write_bytes(b"A" * 300_000)
    f["folder"] = str(FILES / "Raw footage")
    return f

def launch(*extra):
    """Starts a simulated copy in the background and waits until it answers. Always with
    `--simulate`: without it the build would be the real app, with the real Úschovna behind it."""
    global pid
    speed = [] if "--simulate-compress" in extra else ["--simulate-compress", "400"]
    args = ["--simulate", "300", *speed, "--simulate-fresh",
            "--ignore-outside-clicks", *extra, "-AppleLocale", "en_US", "-AppleLanguages", "(en)"]
    before = set(pids())
    subprocess.run(["open", "-n", "-g", APP, "--args", *args], check=True)
    for _ in range(100):
        new = [p for p in pids() if p not in before]
        if new:
            pid = new[0]
            break
        time.sleep(0.1)
    else:
        raise SystemExit("the app didn't start")
    # Until it answers, and macOS has slid its item into the menu bar: surfaces wait for that too.
    wait(lambda s: s.get("anchor") is not None, "the app answers, with its item in the menu bar", 15)

def pids():
    """The simulated copies of this build that are running."""
    out = subprocess.run(["pgrep", "-f", BINARY + " --simulate"], capture_output=True, text=True).stdout.split()
    return [int(p) for p in out]

def quit_app():
    """Stops the copy this script started, and no other."""
    global pid
    if pid is not None:
        subprocess.run(["kill", str(pid)])
        for _ in range(50):
            if pid not in pids(): break
            time.sleep(0.1)
        pid = None

def dc(*args):
    """Sends one Debug control command to this script's copy of the app."""
    subprocess.run([DC, "--pid", str(pid), *[str(a) for a in args]], check=True)

def state():
    """The app's state, as `state <file>` writes it."""
    try: os.remove(STATE)
    except FileNotFoundError: pass
    # Asked again every half second: a copy that has only just launched isn't listening yet.
    for attempt in range(40):
        dc("state", STATE)
        for _ in range(25):
            try:
                with open(STATE) as f: return json.load(f)
            except (FileNotFoundError, json.JSONDecodeError):
                time.sleep(0.02)
    raise SystemExit("no state came back")

def wait(cond, what, timeout=12):
    """Asks for the state until `cond` holds for it; a failure if it never does."""
    end = time.time() + timeout
    last = None
    while time.time() < end:
        last = state()
        try:
            if cond(last): return last
        except (KeyError, IndexError, TypeError):
            pass
        time.sleep(0.05)
    fail(f"timed out waiting until {what}")
    return last

def check(cond, what):
    global checks
    checks += 1
    if not cond: fail(what)

def eq(actual, expected, what):
    global checks
    checks += 1
    if actual != expected: fail(f"{what}: expected {expected!r}, got {actual!r}")

def near(a, b, what, tol=0.01):
    global checks
    checks += 1
    if abs(a - b) > tol: fail(f"{what}: expected {b}, got {a}")

def fail(what):
    failures.append(f"[{current}] {what}")
    print(f"   FAIL: {what}")

def rect(r): return (r["x"], r["y"], r["width"], r["height"])

INSETS = dict(top=24, leading=36, bottom=48, trailing=36)

def check_window(s, name, surface_height, what):
    """The window hangs from the icon: the surface's top-left corner at the anchor, 6 under the menu
    bar, with the shadow's room around it. Only the zone's height is fixed (by `ZoneLayout`); the
    other surfaces size themselves, so `surface_height` is None for them."""
    w = s["windows"][name]
    a = s["anchor"]
    check(w["visible"], f"{what}: the {name} window is out")
    fx, fy, fw, fh = rect(w["frame"])
    if abs(fw - 300) < 0.5:
        # The placeholder views of an unfinished tree draw no shadow room: nothing to measure.
        note("the views here are placeholders, so the windows' geometry isn't checked")
        return
    near(fw, 300 + INSETS["leading"] + INSETS["trailing"], f"{what}: window width")
    near(fx, a["left"] - INSETS["leading"], f"{what}: window left")
    near(fy + fh, a["top"] + INSETS["top"], f"{what}: window top")
    sx, sy, sw, sh = rect(w["surface"])
    near(sx, a["left"], f"{what}: surface left")
    near(sy + sh, a["top"], f"{what}: surface top, 6 under the menu bar")
    near(sw, 300, f"{what}: surface width")
    if surface_height is None:
        check(sh > 30, f"{what}: the {name} has a height: {sh}")
    else:
        # A window is a whole number of points tall: the shelf's 199.5 comes out as 200.
        near(fh, surface_height + INSETS["top"] + INSETS["bottom"], f"{what}: window height", tol=0.5)
        near(sh, surface_height, f"{what}: surface height", tol=0.5)

notes = set()
def note(text):
    if text not in notes:
        notes.add(text)
        print(f"   note: {text}")

def zone_is(s, height):
    """The zone's window has taken a height: with the shadow's room, or for placeholders without."""
    tall = s["windows"]["zone"]["frame"]["height"]
    return abs(tall - (height + INSETS["top"] + INSETS["bottom"])) <= 0.5 or abs(tall - height) <= 0.5

def hidden(s, *names):
    for n in names:
        check(not s["windows"][n]["visible"], f"the {n} window is hidden")

scenarios = []
def scenario(fn):
    scenarios.append(fn)
    return fn

F = prepare()

@scenario
def launch_and_place():
    """At rest: no surface is out, and the place they hang from follows the menu-bar item."""
    s = state()
    hidden(s, "zone", "bubble", "panel", "custom")
    item = s["statusItem"]
    near(item["width"], 32, "the item is 32 wide")
    a = s["anchor"]
    screen = a["screen"]
    expected_left = min(max(item["x"] - 8, screen["x"] + 8), screen["x"] + screen["width"] - 8 - 300)
    near(a["left"], expected_left, "surfaces start 8 left of the item, 8 inside the screen")
    # The item sits inside the menu bar, which on a notched display is taller than the item.
    check(item["y"] - 6 - 14 <= a["top"] <= item["y"] - 6, f"and 6 under the menu bar: top {a['top']}, item at {item['y']}")
    ap = s["approach"]
    near(ap["x"], a["left"] - 80, "the approach area's left")
    near(ap["width"], 460, "its width")
    near(ap["y"], a["top"] - 199.5 - 80, "its bottom: the tallest zone and 80 more")
    eq(s["icon"], "idle", "the icon at rest")

@scenario
def drag_across_the_zone():
    """A video dragged near the icon: the zone opens, and every target, gap and corner answers to its point; ⌥ shrinks the zone to adding, and the icon stands for the first target."""
    dc("drag", F["report"])
    s = wait(lambda s: s["drag"] and s["drag"]["bytes"] and len(s["drag"]["estimates"]) == 3, "the drag is measured")
    hidden(s, "zone")
    eq(s["drag"]["targets"], ["send", "cz:discord", "czs:discord", "cz:instagram", "czs:instagram", "cz:email", "czs:email", "custom", "to:mp4"], "what's offered")
    dc("near")
    s = wait(lambda s: s["windows"]["zone"]["visible"], "the zone opens")
    check_window(s, "zone", 235.5, "the shelf")
    hidden(s, "bubble", "panel", "custom")
    z = s["zone"]
    eq(z["title"], "Drop here to send", "the zone's title")
    eq(z["detail"]["head"] + z["detail"]["tail"], "report.mov · 2.4 GB", "the zone's line")
    eq(z["shape"], "shelf", "the zone's shape")
    eq(len(z["frames"]), 9, "the zone's targets")
    # Move over every target through the window's real geometry.
    for f in z["frames"]:
        dc("at", f["x"] + f["width"] / 2, f["y"] + f["height"] / 2)
        s = state()
        eq(s["zone"]["over"], f["target"], f"over the middle of {f['target']}")
        eq(s["icon"], "target", "the icon while over a target")
        check(s["zone"]["isSpeaking"], "the zone speaks")
    eq(s["zone"]["title"], "Release to convert to MP4", "over the format, the last of them")
    # Corners and gaps.
    for (x, y, target) in [(1, 1, "send"), (299, 195, "custom"), (299, 234, "to:mp4"), (100, 120, "cz:discord"), (102.5, 120, "cz:instagram"),
                           (50, 71, "send"), (50, 75, "czs:discord"), (250, 100, "czs:email"), (250, 103, "cz:email")]:
        dc("at", x, y)
        eq(state()["zone"]["over"], target, f"at {x},{y}")
    dc("at", 50, 120)
    s = state()
    eq(s["zone"]["title"], "Release to compress for Discord", "over Discord")
    eq(s["zone"]["detail"]["head"] + s["zone"]["detail"]["tail"], "report (Discord).mp4 · about 19.2 MB", "Discord's line")
    # ⌥ down: the zone shrinks to the send area; up: the shelf is back.
    dc("option")
    s = wait(lambda s: zone_is(s, 88), "the zone shrinks with ⌥")
    check_window(s, "zone", 88, "with ⌥")
    eq(s["zone"]["title"], "Drop here to add", "with ⌥")
    eq(s["zone"]["over"], None, "nothing under the drag until it moves")
    dc("at", 150, 44)
    eq(state()["zone"]["over"], "add", "over the send area with ⌥")
    dc("unoption")
    s = wait(lambda s: zone_is(s, 235.5), "the shelf is back")
    check_window(s, "zone", 235.5, "after ⌥")
    # Over the icon: the first target.
    dc("over", "icon")
    s = state()
    eq(s["drag"]["over"], "icon", "over the icon")
    eq(s["zone"]["over"], "send", "the icon stands for sending")
    eq(s["zone"]["title"], "Release to send", "over the icon")
    dc("over", "none")
    eq(state()["icon"], "idle", "the icon once nothing is under the drag")
    dc("enddrag")
    s = wait(lambda s: not s["windows"]["zone"]["visible"], "the zone closes with the drag")
    eq(s["drag"], None, "no drag")

@scenario
def drag_from_the_dock():
    """A file pulled out of the Dock's Downloads stack, which only shows itself to a window it comes over: the invisible catcher sees it where the zone opens, and the icon does too; neither stays out."""
    s = state()
    check(not s["catcher"]["visible"], "no catcher without a drag")
    # Near the icon: the catcher covers exactly the area where any other drag opens the zone.
    dc("dockdrag")
    s = wait(lambda s: s["catcher"]["visible"], "the catcher is out")
    for side in ["x", "y", "width", "height"]:
        near(s["catcher"]["frame"][side], s["approach"][side], f"it covers the approach area: {side}", tol=1)
    eq(s["catcher"]["ignoresMouse"], False, "it takes the drag")
    eq(s["drag"], None, "nothing is known of the drag yet")
    hidden(s, "zone")
    dc("arrive", "catcher", F["report"])
    s = wait(lambda s: zone_is(s, 235.5) and s["windows"]["zone"]["visible"], "the zone opens")
    check_window(s, "zone", 235.5, "the shelf")
    eq(s["drag"]["items"], ["report.mov"], "what's dragged")
    eq(s["drag"]["targets"], ["send", "cz:discord", "czs:discord", "cz:instagram", "czs:instagram", "cz:email", "czs:email", "custom", "to:mp4"], "what's offered")
    wait(lambda s: not s["catcher"]["visible"], "the catcher is out of the zone's way")
    dc("at", 50, 120)
    eq(state()["zone"]["over"], "cz:discord", "the tiles answer")
    dc("dockup")
    s = wait(lambda s: not s["windows"]["zone"]["visible"], "the zone closes when the button goes up")
    eq(s["drag"], None, "no drag")
    # Straight onto the icon.
    dc("dockdrag")
    dc("arrive", "icon", F["report"])
    s = wait(lambda s: zone_is(s, 235.5) and s["windows"]["zone"]["visible"], "the zone opens from the icon")
    eq(s["drag"]["over"], "icon", "over the icon")
    dc("dockup")
    s = wait(lambda s: not s["windows"]["zone"]["visible"] and not s["catcher"]["visible"], "nothing stays out")
    eq(s["drag"], None, "no drag")
    # Let go without coming near, and a drop that arrives once the button is up.
    dc("dockdrag")
    wait(lambda s: s["catcher"]["visible"], "the catcher is out")
    dc("dockup")
    wait(lambda s: not s["catcher"]["visible"], "it goes with the button")
    dc("arrive", "icon", F["report"])
    time.sleep(0.5)
    s = state()
    eq(s["drag"], None, "a late arrival starts no drag")
    hidden(s, "zone")

@scenario
def drop_on_a_tile():
    """A drop on a preset tile compresses: the row, the ring, the bubble, the clipboard and Recent."""
    dc("drag", F["report"]); dc("near")
    s = wait(lambda s: s["zone"] and len(s["drag"]["estimates"]) == 3, "the zone is ready")
    f = next(f for f in s["zone"]["frames"] if f["target"] == "cz:discord")
    dc("dropat", f["x"] + f["width"] / 2, f["y"] + f["height"] / 2)
    s = wait(lambda s: len(s["jobs"]) == 1, "the job starts")
    eq(s["jobs"][0]["kind"], "compress", "a drop on the tile compresses")
    hidden(s, "zone")
    s = wait(lambda s: s["jobs"] and s["jobs"][0]["phase"] == "compressing", "it compresses")
    check(isinstance(s["icon"], dict) and "progress" in s["icon"] and s["icon"]["progress"][1] == "squeeze", f"the icon's ring: {s['icon']}")
    check(s["jobs"][0]["status"].startswith("Compressing for Discord"), f"the row: {s['jobs'][0]['status']}")
    s = wait(lambda s: not s["jobs"] and s["bubble"], "it finishes")
    b = s["bubble"]["fileCopied"]
    eq(b["title"], "File copied", "the bubble's title")
    eq(b["name"]["head"] + b["name"]["tail"], "report (Discord).mp4", "its name")
    eq(b["size"], "19.2 MB", "its size")
    eq(b["line"], "−99 % · from 2.4 GB", "its line")
    eq(b["place"], "Show in Finder, next to the original", "where it is, in the tooltip")
    check(s["bubbleVisible"], "the bubble is out")
    check_window(s, "bubble", None, "the bubble")
    hidden(s, "zone", "panel", "custom")
    eq(s["icon"], "done", "the icon after the job")
    files = s["lastClipboard"]["files"]["_0"] if isinstance(s["lastClipboard"]["files"], dict) else s["lastClipboard"]["files"]
    check(len(files) == 1 and files[0].endswith("/report (Discord).mp4") and os.path.exists(files[0]), f"the clipboard has the file: {files}")
    eq(s["simulation"]["desktop"]["copiedFiles"], [files], "what went to the clipboard")
    eq(s["panel"]["recent"]["rows"][0]["meta"], "19.2 MB · Discord · today", "Recent's row")
    dc("click")
    s = wait(lambda s: not s["bubble"], "a click closes the bubble")
    eq(s["simulation"]["desktop"]["shownInFinder"], [files], "and shows the file in Finder")
    wait(lambda s: s["icon"] == "idle", "the check goes")

@scenario
def panel():
    """The panel opens and closes on the icon, goes down to the presets, and a click on a row copies again."""
    if not state()["panel"]["recent"]["rows"]:
        # Run on its own: something for Recent first.
        dc("compress", "discord", F["report"])
        wait(lambda s: s["panel"]["recent"]["rows"] and not s["jobs"], "a file is compressed")
    dc("panel")
    s = wait(lambda s: s["panelOpen"] and s["windows"]["panel"]["visible"], "the panel opens")
    check_window(s, "panel", None, "the panel")
    hidden(s, "zone", "bubble", "custom")
    eq([t["tool"] for t in s["panel"]["tools"]], ["send", "compress", "windows"], "the tools")
    eq(s["panel"]["tools"][1]["status"], "3 presets  ›", "Compressor's status")
    eq(s["panel"]["tools"][2]["status"], "⌘§ is on", "BetterTab's status")
    dc("presets")
    eq(state()["panel"]["level"], "presets", "the presets level")
    dc("copy", 0)
    s = wait(lambda s: s["panel"]["recent"]["rows"][0]["meta"] == "✓ File copied", "the row confirms the copy")
    s = wait(lambda s: s["panel"]["recent"]["rows"][0]["meta"] != "✓ File copied", "and goes back")
    dc("panel")
    s = wait(lambda s: not s["windows"]["panel"]["visible"], "the panel closes")
    eq(s["panelOpen"], False, "closed")

@scenario
def send_through_the_zone():
    """A drop on the send area uploads; with the panel open the finished link is confirmed in its row."""
    dc("speed", 600, 400)
    dc("drag", F["report"]); dc("near")
    s = wait(lambda s: s["zone"] and s["drag"]["bytes"], "the zone is ready")
    f = next(f for f in s["zone"]["frames"] if f["target"] == "send")
    dc("at", f["x"] + 10, f["y"] + 10)
    eq(state()["zone"]["title"], "Release to send", "over the send area")
    dc("dropat", f["x"] + 10, f["y"] + 10)
    s = wait(lambda s: s["jobs"] and s["jobs"][0]["phase"] == "uploading", "it uploads")
    eq(s["jobs"][0]["kind"], "send", "a drop on the send area sends")
    check(isinstance(s["icon"], dict) and "progress" in s["icon"] and s["icon"]["progress"][1] == "up", f"the icon's ring: {s['icon']}")
    # The panel while it uploads, then the confirmation in its row.
    dc("panel")
    s = wait(lambda s: s["panel"]["activity"], "Activity shows it")
    row = s["panel"]["activity"][0]
    check(" of 2.4 GB" in row["status"], f"the row: {row['status']}")
    s = wait(lambda s: not s["jobs"], "it finishes")
    eq(s["bubbleVisible"], False, "no bubble while the panel is open")
    eq(s["panel"]["recent"]["rows"][0]["meta"], "✓ Link copied", "the row confirms it")
    check(s["lastClipboard"]["link"]["_0"].startswith("https://www.uschovna.cz/zasilka/SIMULATED-") if isinstance(s["lastClipboard"]["link"], dict) else s["lastClipboard"]["link"].startswith("https://www.uschovna.cz/zasilka/SIMULATED-"), f"the link is simulated: {s['lastClipboard']}")
    eq(s["simulation"]["desktop"]["copiedLinks"], 1, "one link went to the clipboard")
    dc("open", 0)
    s = state()
    eq(len(s["simulation"]["desktop"]["openedLinks"]), 1, "the row's button opens the link")
    dc("panel")
    wait(lambda s: not s["panelOpen"], "the panel closes")

@scenario
def custom_compression():
    """A drop on Custom… opens the settings; the estimate follows them, the icon cancels, and Compress compresses."""
    dc("drag", F["recording"]); dc("near")
    s = wait(lambda s: s["zone"], "the zone is ready")
    f = next(f for f in s["zone"]["frames"] if f["target"] == "custom")
    dc("dropat", f["x"] + f["width"] / 2, f["y"] + f["height"] / 2)
    s = wait(lambda s: s["windows"]["custom"]["visible"], "Custom compression opens")
    check_window(s, "custom", None, "Custom compression")
    hidden(s, "zone", "bubble", "panel")
    eq(s["jobs"], [], "nothing compresses yet")
    c = s["custom"]
    eq(c["name"]["head"] + c["name"]["tail"] + c["size"], "Screen Recording 2026-10-03 at 14.12.mov · 480 MB", "its header")
    s = wait(lambda s: s["custom"]["estimate"] == "About 86.3 MB", "the estimate, once the file is read")
    eq(s["custom"]["saving"], "−82 %", "the saving")
    dc("set", "resolution", "720"); dc("set", "quality", "2"); dc("set", "codec", "hevc")
    s = wait(lambda s: s["custom"]["estimate"] == "About 19.9 MB", "the estimate follows the settings")
    dc("set", "thensend", "on")
    eq(state()["custom"]["actionLabel"], "Compress & Send", "the button with Then send")
    dc("set", "thensend", "off")
    # The icon cancels it; nothing is made.
    dc("panel")
    s = wait(lambda s: not s["windows"]["custom"]["visible"], "a click on the icon cancels it")
    eq(s["panelOpen"], False, "and opens no panel")
    eq(s["jobs"], [], "nothing was made")
    # Again, and Compress.
    dc("custom", F["recording"])
    s = wait(lambda s: s["windows"]["custom"]["visible"] and s["custom"]["estimate"] == "About 19.9 MB", "the settings are remembered")
    dc("go")
    s = wait(lambda s: s["jobs"], "it compresses")
    hidden(s, "custom")
    s = wait(lambda s: not s["jobs"] and s["bubble"], "it finishes")
    eq(s["bubble"]["fileCopied"]["name"]["head"] + s["bubble"]["fileCopied"]["name"]["tail"], "Screen Recording 2026-10-03 at 14.12 (Custom).mp4", "the result's name")
    eq(s["panel"]["recent"]["rows"][0]["meta"], "19.9 MB · Custom · today", "Recent's row")
    dc("set", "resolution", "1080"); dc("set", "quality", "3"); dc("set", "codec", "h264")
    wait(lambda s: not s["bubble"], "the bubble goes by itself")

@scenario
def chain_ring():
    """Compress, then send: one ring across both steps, never backwards, its centre changing once."""
    dc("speed", 20, 300)
    dc("chain", "email", F["recording"])
    seen = []
    marks = []
    end = time.time() + 30
    started = False
    while time.time() < end:
        s = state()
        if s["jobs"]: started = True
        if started and not s["jobs"]: break
        if isinstance(s["icon"], dict) and "progress" in s["icon"]:
            seen.append(s["icon"]["progress"][0]); marks.append(s["icon"]["progress"][1])
        time.sleep(0.03)
    check(len(seen) >= 8, f"the ring was seen: {len(seen)} samples")
    check(all(b >= a - 1e-9 for a, b in zip(seen, seen[1:])), f"the ring never runs backwards: {seen}")
    check("squeeze" in marks and "up" in marks and marks.index("up") > 0 and "squeeze" not in marks[marks.index("up"):], f"the centre changes once: {marks}")
    s = wait(lambda s: s["bubble"] and "linkCopied" in s["bubble"], "the link is copied")
    eq(s["bubble"]["linkCopied"]["name"]["head"] + s["bubble"]["linkCopied"]["name"]["tail"], "Screen Recording 2026-10-03 at 14.12 (Email).mp4", "the link's name")
    dc("speed", 600, 400)
    wait(lambda s: not s["bubble"] and s["icon"] == "idle", "everything settles")

def middle(s, target):
    """The middle of a zone target, as `at` and `dropat` take it."""
    f = next(f for f in s["zone"]["frames"] if f["target"] == target)
    return f["x"] + f["width"] / 2, f["y"] + f["height"] / 2

@scenario
def a_video_that_wont_fit():
    """A long video: its tiles say so, a drop there gets the bubble, and Send as Link uploads the original."""
    dc("drag", F["talk"]); dc("near")
    s = wait(lambda s: s["zone"] and len(s["drag"]["estimates"]) == 3, "the zone is ready")
    eq([t["hint"] for t in s["zone"]["tiles"]], ["Won’t fit", "1080p", "Won’t fit"], "the tiles")
    ticks = s["simulation"]["desktop"]["ticks"]
    dc("at", *middle(s, "cz:discord"))
    s = state()
    eq(s["zone"]["title"], "Won’t fit in 20 MB", "over Discord")
    eq(s["zone"]["detail"]["tail"], "26.3 MB at best · send a link instead", "and what there is instead")
    check(s["zone"]["isWarning"], "in orange")
    dc("at", *middle(s, "cz:discord"))
    dc("at", *middle(s, "czs:discord"))
    eq(state()["simulation"]["desktop"]["ticks"], ticks + 2, "a tick for each new target, and none for staying")
    dc("dropat", *middle(s, "cz:discord"))
    s = wait(lambda s: s["bubble"] and "wontFit" in s["bubble"], "the bubble says why")
    eq(s["bubble"]["wontFit"]["title"], "talk.mov won’t fit in 20 MB", "its title")
    check_window(s, "bubble", None, "the bubble with two buttons")
    dc("sendinstead")
    s = wait(lambda s: s["jobs"], "Send as Link starts a job")
    eq(s["jobs"][0]["kind"], "send", "it sends")
    eq(s["jobs"][0]["label"], "talk.mov", "the original")
    dc("cancelall")
    wait(lambda s: not s["jobs"] and not s["bubble"], "everything settles")

@scenario
def an_original_that_fits_and_dragging_it():
    """A small MP4 is copied as it is; while it's dragged out of the bubble, the bubble stays and no zone opens."""
    before = len(state()["simulation"]["desktop"]["copiedFiles"])
    dc("compress", "discord", F["clip"])
    s = wait(lambda s: s["bubble"] and "fileCopied" in s["bubble"], "it's copied")
    eq(s["bubble"]["fileCopied"]["title"], "Already fits", "the bubble's title")
    eq(s["simulation"]["desktop"]["copiedFiles"][before:], [[F["clip"]]], "the original is on the clipboard")
    dc("dragout", "on")
    dc("drag", F["clip"]); dc("near")
    time.sleep(3.6)
    s = state()
    check(s["windows"]["bubble"]["visible"], "the bubble waits for the drag")
    hidden(s, "zone")
    eq(s["drag"], None, "the app's own drag isn't one to catch")
    dc("dragout", "off")
    wait(lambda s: not s["windows"]["bubble"]["visible"], "it goes a moment after")
    dc("drag", F["report"]); dc("near")
    wait(lambda s: s["windows"]["zone"]["visible"], "another app's drag opens the zone again")
    dc("enddrag")

@scenario
def presets_of_your_own():
    """Keep as Preset: the tile beside Custom…, a row more for a fifth, the panel's list, and deleting."""
    dc("custom", F["report"])
    wait(lambda s: s["windows"]["custom"]["visible"], "Custom compression opens")
    dc("set", "limit", "50")
    s = wait(lambda s: s["custom"]["estimate"].startswith("About"), "it's ready")
    tall = s["windows"]["custom"]["frame"]["height"]
    dc("namepreset")
    s = wait(lambda s: isinstance(s["custom"]["keeping"], dict) and "naming" in s["custom"]["keeping"], "the name is asked for")
    near(s["windows"]["custom"]["frame"]["height"], tall, "in the buttons' place, so nothing moves")
    dc("keeppreset", "Client")
    s = wait(lambda s: len(s["presets"]) == 4, "it's kept")
    kept = s["presets"][3]["id"]
    eq(s["presets"][3], {"id": kept, "name": "Client", "kept": True}, "at the end of the list")
    eq(s["custom"]["keeping"], {"kept": {"name": "Client"}} if isinstance(s["custom"]["keeping"]["kept"], dict) else {"kept": "Client"}, "Custom… says so")
    dc("cancelcustom")
    dc("drag", F["report"]); dc("near")
    s = wait(lambda s: s["zone"] and len(s["drag"]["estimates"]) == 4, "the zone is ready")
    check_window(s, "zone", 235.5, "four presets, as tall as three")
    for target in [f"cz:{kept}", f"czs:{kept}", "custom"]:
        dc("at", *middle(s, target))
        eq(state()["zone"]["over"], target, f"over the middle of {target}")
    dc("dropat", *middle(s, f"cz:{kept}"))
    s = wait(lambda s: s["bubble"] and "fileCopied" in s["bubble"], "a drop on it compresses")
    eq(s["bubble"]["fileCopied"]["name"]["head"] + s["bubble"]["fileCopied"]["name"]["tail"], "report (Client).mp4", "under its name")
    # A fifth adds a row, and the area a drag has to reach grows with it.
    approach = s["approach"]["height"]
    dc("custom", F["report"]); dc("keeppreset", "Archive"); dc("cancelcustom")
    s = wait(lambda s: len(s["presets"]) == 5, "a fifth is kept")
    near(s["approach"]["height"], approach + 36, "the approach area is a row taller")
    dc("drag", F["report"]); dc("near")
    s = wait(lambda s: s["zone"] and len(s["drag"]["estimates"]) == 5, "the zone is ready")
    check_window(s, "zone", 271.5, "five presets")
    dc("at", *middle(s, "custom"))
    eq(state()["zone"]["over"], "custom", "over Custom… in its own row")
    dc("enddrag")
    # The panel's list.
    dc("panel"); dc("presets")
    s = wait(lambda s: s["panel"]["level"] == "presets" and s["windows"]["panel"]["visible"], "the presets level")
    check_window(s, "panel", None, "the presets level")
    dc("movepreset", kept, "up")
    eq([p["name"] for p in state()["panel"]["presets"]], ["Discord", "Instagram", "Client", "Email", "Archive"], "one up")
    for preset in [p for p in state()["presets"] if p["kept"]]:
        dc("askdelete", preset["id"])
        check(any(p["isAsking"] for p in state()["panel"]["presets"]), "the row asks first")
        dc("deletepreset", preset["id"])
    eq([p["name"] for p in state()["presets"]], ["Discord", "Instagram", "Email"], "both are gone")
    dc("panel")
    wait(lambda s: not s["panelOpen"] and not s["bubble"], "everything settles")

@scenario
def a_links_code():
    """The QR button of a link in Recent goes a level down, to its code."""
    dc("send", F["invoice"])
    wait(lambda s: not s["jobs"] and s["bubble"] and "linkCopied" in s["bubble"], "a link is made")
    dc("panel")
    s = wait(lambda s: s["windows"]["panel"]["visible"], "the panel opens")
    dc("code", 0)
    s = wait(lambda s: s["panel"]["level"] == "code", "the code level")
    check(s["panel"]["code"]["text"].startswith("https://www.uschovna.cz/zasilka/SIMULATED-"), f"the link: {s['panel']['code']['text']}")
    check_window(s, "panel", None, "the code level")
    dc("mainpanel")
    eq(state()["panel"]["level"], "main", "back")
    dc("panel")
    wait(lambda s: not s["windows"]["panel"]["visible"], "the panel closes")

@scenario
def drop_on_a_format():
    """Photos dropped on a format become it, at full size: the row, the names, the bubble's line and Recent."""
    dc("drag", *F["photos"][:2]); dc("near")
    s = wait(lambda s: s["zone"] and len(s["drag"]["estimates"]) == 3, "the zone is ready")
    check_window(s, "zone", 235.5, "two photos")
    for target in ["to:jpg", "to:png", "custom"]:
        dc("at", *middle(s, target))
        eq(state()["zone"]["over"], target, f"over the middle of {target}")
    dc("dropat", *middle(s, "to:jpg"))
    s = wait(lambda s: not s["jobs"] and s["bubble"] and "fileCopied" in s["bubble"], "they're converted")
    b = s["bubble"]["fileCopied"]
    eq(b["title"], "Files copied", "the bubble's title")
    eq(b["line"], "Converted from HEIC", "its line")
    check_window(s, "bubble", None, "the bubble")
    files = s["simulation"]["desktop"]["copiedFiles"][-1]
    eq([os.path.basename(f) for f in files], ["IMG_2041.jpg", "IMG_2042.jpg"], "their names")
    check("· Converted · today" in s["panel"]["recent"]["rows"][0]["meta"], "Recent's row")

@scenario
def photos_and_folder():
    """Photos get their own hints, a folder is only offered sending, and over 30 GB the send area refuses."""
    dc("drag", *F["photos"]); dc("near")
    s = wait(lambda s: s["zone"] and s["drag"]["bytes"] and len(s["drag"]["estimates"]) == 3, "the zone is ready")
    eq(s["zone"]["detail"]["head"] + s["zone"]["detail"]["tail"], "6 files · 18.6 MB", "six photos")
    eq([t["hint"] for t in s["zone"]["tiles"]], ["Up to 20 MB", "1080 px wide", "Up to 15 MB"], "the photo hints")
    dc("enddrag")
    dc("drag", F["folder"]); dc("near")
    s = wait(lambda s: s["zone"], "the zone opens for a folder")
    check_window(s, "zone", 88, "a folder's zone")
    eq(s["zone"]["detail"]["head"] + s["zone"]["detail"]["tail"], "Raw footage.zip", "a folder shows no size")
    eq(s["drag"]["targets"], ["send"], "a folder is only offered sending")
    dc("at", 290, 80)
    eq(state()["zone"]["over"], "send", "anywhere on it is the send area")
    dc("enddrag")
    dc("drag", F["wedding"]); dc("near")
    s = wait(lambda s: s["zone"] and s["drag"]["bytes"], "the zone opens for a huge video")
    eq(s["zone"]["detail"]["head"] + s["zone"]["detail"]["tail"], "45 GB, over the 30 GB limit", "over the limit")
    check(s["zone"]["isWarning"], "in orange")
    dc("dropat", 150, 30)
    s = wait(lambda s: s["bubble"] and "tooBig" in s["bubble"], "the drop is refused")
    eq(s["bubble"]["tooBig"]["title"], "45 GB is too big", "the bubble")
    eq(s["jobs"], [], "nothing uploads")
    wait(lambda s: not s["bubble"], "the bubble goes after 5 s", 8)

@scenario
def tools_off():
    """Switching tools off takes their targets out of the zone, down to no zone at all."""
    dc("panel"); dc("tool", "send", "off"); dc("panel")
    dc("drag", F["report"]); dc("near")
    s = wait(lambda s: s["zone"] and len(s["drag"]["estimates"]) == 3, "the zone opens without quickUschovna")
    check_window(s, "zone", 191, "Compressor alone")
    eq(s["zone"]["shape"], "compressOnly", "its shape")
    eq(s["zone"]["title"], "Drop on a preset to compress", "its header")
    eq(s["drag"]["targets"], ["cz:discord", "cz:instagram", "cz:email", "custom", "to:mp4"], "what's offered")
    dc("at", 150, 20)
    eq(state()["zone"]["over"], "cz:instagram", "the header belongs to the nearest tile")
    dc("over", "icon")
    eq(state()["zone"]["title"], "Release to compress for Discord", "the icon is the first preset")
    dc("enddrag")
    dc("drag", F["folder"]); dc("near")
    s = state()
    eq(s["zone"], None, "no zone for a folder without quickUschovna")
    hidden(s, "zone")
    dc("enddrag")
    dc("tool", "compress", "off")
    dc("drag", F["report"]); dc("near"); dc("over", "icon")
    s = state()
    eq(s["zone"], None, "only BetterTab on: no zone")
    hidden(s, "zone")
    dc("enddrag")
    dc("panel")
    s = wait(lambda s: s["panelOpen"], "the panel opens")
    eq(s["panel"]["recent"], None, "no Recent with both off")
    eq([t["status"] for t in s["panel"]["tools"]], ["Off", "Off", "⌘§ is on"], "the tools' statuses")
    dc("tool", "send", "on"); dc("tool", "compress", "on"); dc("panel")
    s = wait(lambda s: not s["panelOpen"], "the panel closes")
    eq(s["simulation"]["desktop"].get("loginItemsOpened"), 0, "nothing opened Login Items")

@scenario
def finder():
    """What the two Quick Actions hand over: Compress compresses, Send sends, and no other link does anything."""
    dc("finder-compress", F["recording"], F["invoice"], "/nowhere/missing.mov")
    s = wait(lambda s: s["jobs"], "Finder's Compress starts a job")
    eq(s["jobs"][0]["kind"], "compress", "it compresses")
    eq(s["jobs"][0]["label"], "Screen Recording 2026-10-03 at 14.12.mov", "only the video")
    s = wait(lambda s: not s["jobs"], "it finishes")
    sessions = s["simulation"]["uploadSessions"]
    dc("openurl", "essentials://send?p=" + F["report"])
    dc("openurl", "essentials://compress")
    dc("openurl", "https://example.com/")
    time.sleep(0.4)
    s = state()
    eq(s["jobs"], [], "no other link does anything")
    eq(s["simulation"]["uploadSessions"], sessions, "and no link sends")
    dc("finder-send", F["invoice"])
    s = wait(lambda s: s["simulation"]["uploadSessions"] == sessions + 1, "Finder's Send sends")
    wait(lambda s: not s["jobs"] and not s["bubble"], "everything settles")

@scenario
def failure_and_dump():
    """Úschovna down: the bubble and the badge; `dump` pictures what's out; Try Again finishes it."""
    dc("service", "down")
    dc("send", F["invoice"])
    s = wait(lambda s: s["jobs"] and s["jobs"][0]["phase"] == "failed", "the upload fails")
    eq(s["icon"], "error", "the icon's badge")
    eq(s["bubble"]["notAnswering"]["name"]["head"] + s["bubble"]["notAnswering"]["name"]["tail"], "invoice-september.pdf", "the bubble")
    check_window(s, "bubble", None, "the failure bubble")
    out = WORK / "dump"
    shutil.rmtree(out, ignore_errors=True)
    dc("dump", out)
    for _ in range(100):
        if (out / "state.json").exists(): break
        time.sleep(0.05)
    check((out / "bubble.png").exists() and (out / "bubble.png").stat().st_size > 500, "the dump has a picture of the bubble")
    check(not (out / "panel.png").exists(), "and none of what's hidden")
    eq(json.load(open(out / "state.json"))["pictures"], ["bubble.png"], "the dump says which pictures it wrote")
    dc("service", "up"); dc("retry")
    s = wait(lambda s: not s["jobs"], "Try Again finishes it")
    wait(lambda s: not s["bubble"], "the bubble goes")

first_launch = []
def first(fn):
    first_launch.append(fn)
    return fn

@first
def old_apps_and_accessibility():
    """A first launch with both old apps running and no grant: the bubble, Quit Both, then the Accessibility prompt and badge."""
    s = state()
    eq(s["askingAboutOldApps"], True, "the first launch asks about the old apps")
    b = s["bubble"]["oldApps"]
    eq(b["title"], "quickUschovna and BetterTab are still running", "the bubble's title")
    eq(b["quitLabel"], "Quit Both", "its button")
    check(s["bubbleVisible"], "the bubble is out")
    check_window(s, "bubble", None, "the first-launch bubble")
    eq([t["status"] for t in s["panel"]["tools"]], ["Paused", "3 presets  ›", "Paused"], "the tools while the old apps run")
    eq(s["simulation"]["engineRunning"], False, "BetterTab's engine waits")
    eq(s["simulation"]["promptsShown"], 0, "macOS isn't asked yet")
    eq(s["icon"], "idle", "no badge yet")
    # Paused: a video is only offered compressing.
    dc("drag", F["report"]); dc("near")
    s = wait(lambda s: s["zone"], "the zone opens")
    eq(s["zone"]["shape"], "compressOnly", "the zone while quickUschovna is paused")
    eq(s["bubbleVisible"], False, "the zone takes the bubble's place")
    dc("enddrag")
    s = wait(lambda s: s["bubbleVisible"], "the bubble is back")
    dc("quitold")
    s = wait(lambda s: not s["simulation"]["oldAppsRunning"], "the old apps quit")
    eq(sorted(s["simulation"]["quitRequests"]), ["send", "windows"], "both were asked to")
    eq(s["simulation"]["desktop"]["loginItemsOpened"], 1, "Login Items opened")
    s = wait(lambda s: s["simulation"]["promptsShown"] == 1, "macOS asks about Accessibility")
    eq(s["simulation"]["engineRunning"], True, "BetterTab's engine runs")
    eq(s["icon"], "error", "the badge, while it's missing")
    eq([t["status"] for t in s["panel"]["tools"]], ["", "3 presets  ›", "Needs Accessibility"], "the tools afterwards")
    eq(s["bubble"], None, "no bubble left")
    dc("panel")
    s = wait(lambda s: s["panelOpen"], "the panel opens")
    eq(s["icon"], "idle", "the badge goes when the panel opens")
    dc("accessibility", "on")
    s = wait(lambda s: s["panel"]["tools"][2]["status"] == "⌘§ is on", "the grant is noticed")
    dc("panel")

keyboard = []
def keys(fn):
    keyboard.append(fn)
    return fn

@keys
def keyboard_focus():
    """The panel and Custom compression take the keyboard: Esc closes them, Return compresses."""
    dc("panel")
    s = wait(lambda s: s["windows"]["panel"]["visible"] and s["windows"]["panel"]["key"], "the panel takes the keyboard")
    dc("key", "esc")
    s = wait(lambda s: not s["panelOpen"], "Esc closes the panel")
    dc("custom", F["recording"])
    s = wait(lambda s: s["windows"]["custom"]["visible"] and s["windows"]["custom"]["key"], "Custom compression takes the keyboard")
    dc("key", "esc")
    s = wait(lambda s: s["custom"] is None, "Esc cancels Custom compression")
    eq(s["jobs"], [], "and nothing is made")
    dc("custom", F["recording"])
    wait(lambda s: s["windows"]["custom"]["key"], "Custom compression is open again")
    dc("key", "return")
    s = wait(lambda s: s["custom"] is None and (s["jobs"] or s["panel"]["recent"]["rows"]), "Return compresses")
    wait(lambda s: not s["jobs"], "it finishes")
    # The bubble's field takes the keyboard only for the first-run email.
    s = wait(lambda s: s["bubbleVisible"], "the result's bubble is out")
    eq(s["windows"]["bubble"]["key"], False, "an ordinary bubble doesn't take the keyboard")

@keys
def naming_a_preset():
    """The preset's name takes real typing; Return keeps it, and doesn't compress."""
    dc("custom", F["recording"])
    wait(lambda s: s["windows"]["custom"]["key"], "Custom compression takes the keyboard")
    dc("namepreset")
    time.sleep(0.5)
    dc("type", "discord")
    dc("key", "return")
    s = wait(lambda s: "taken" in json.dumps(s["custom"]["keeping"]) or "already" in json.dumps(s["custom"]["keeping"]), "a name that's taken is refused")
    eq(s["jobs"], [], "and nothing compresses")
    dc("key", "esc")
    s = wait(lambda s: s["custom"] and s["custom"]["keeping"] == "offered", "Esc leaves the name, not Custom compression")
    dc("namepreset")
    time.sleep(0.5)
    dc("type", "Talks hd")
    dc("key", "return")
    s = wait(lambda s: len(s["presets"]) == 4, "Return keeps it")
    eq(s["presets"][3]["name"], "Talks hd", "under the name that was typed")
    check(s["custom"] is not None and not s["jobs"], "Custom compression is still open")
    dc("deletepreset", s["presets"][3]["id"])
    dc("key", "esc")
    wait(lambda s: s["custom"] is None, "Esc closes it")

@keys
def quick_look():
    """Space on a Recent row opens the real Quick Look over the panel, which keeps the keyboard: Space closes it, Esc closes it before the panel."""
    if state()["panel"]["recent"]["rows"] == [] or state()["panel"]["recent"]["rows"][0]["isLink"]:
        dc("compress", "discord", F["clip"])
        wait(lambda s: s["panel"]["recent"]["rows"] and not s["jobs"], "a file is in Recent")
    wait(lambda s: not s["bubble"], "its bubble goes")
    dc("panel")
    wait(lambda s: s["windows"]["panel"]["key"], "the panel takes the keyboard")
    dc("key", "space")
    time.sleep(0.2)
    eq(state()["preview"]["open"], False, "nothing without a row under the pointer")
    dc("hoverrecent", 0)
    dc("key", "space")
    wait(lambda s: s["preview"]["open"] and "window" in s["preview"], "Quick Look opens")
    # It says what it shows a moment after it opens.
    s = wait(lambda s: s["preview"]["window"]["shows"] == s["preview"]["files"][0], "it shows the row's first file")
    w = s["preview"]["window"]
    eq(w["items"], len(s["preview"]["files"]), "it has all the row's files")
    check(w["frame"]["width"] > 100 and w["frame"]["height"] > 100, f"its window is there: {w['frame']}")
    check(w["level"] >= 25, f"as high as the panel: {w['level']}")
    check(s["windows"]["panel"]["visible"], "the panel stays")
    eq(s["windows"]["panel"]["key"], True, "and keeps the keyboard")
    dc("key", "space")
    wait(lambda s: not s["preview"]["open"], "Space closes it")
    dc("key", "space")
    wait(lambda s: s["preview"]["open"], "and opens it again")
    dc("key", "esc")
    s = wait(lambda s: not s["preview"]["open"], "Esc closes it")
    check(s["panelOpen"], "and leaves the panel")
    dc("key", "space")
    wait(lambda s: s["preview"]["open"], "once more")
    dc("panel")
    s = wait(lambda s: not s["panelOpen"], "the panel closes")
    wait(lambda s: not s["preview"]["open"], "and takes Quick Look along")

@keys
def typing_the_sender():
    """The panel's email field takes real typing: Return saves an address and refuses what isn't
    one, in place; Esc leaves the field with the address as it was."""
    dc("panel")
    wait(lambda s: s["windows"]["panel"]["key"], "the panel takes the keyboard")
    dc("editemail")
    wait(lambda s: s["panel"]["tools"][0]["sender"]["isEditing"], "the sender's field opens")
    time.sleep(0.5)
    dc("type", "-not-an-address")
    dc("key", "return")
    s = wait(lambda s: s["panel"]["tools"][0]["sender"]["error"] is not None, "an address that isn't one is refused")
    eq(s["panel"]["tools"][0]["sender"]["isEditing"], True, "and the field stays open")
    dc("key", "esc")
    s = wait(lambda s: not s["panel"]["tools"][0]["sender"]["isEditing"], "Esc leaves the field")
    eq(s["panel"]["tools"][0]["sender"]["email"], "name@example.com", "with the address as it was")
    if s["panelOpen"]:
        dc("panel")
    wait(lambda s: not s["panelOpen"], "the panel closes")
    # The field opens with the address selected, so typing replaces it.
    dc("panel")
    wait(lambda s: s["windows"]["panel"]["key"], "the panel takes the keyboard again")
    dc("editemail")
    wait(lambda s: s["panel"]["tools"][0]["sender"]["isEditing"], "the field opens again")
    time.sleep(0.5)
    dc("type", "typed@example.org")
    dc("key", "return")
    s = wait(lambda s: not s["panel"]["tools"][0]["sender"]["isEditing"], "Return saves")
    eq(s["panel"]["tools"][0]["sender"]["email"], "typed@example.org", "the typed address is the sender")
    dc("panel")
    wait(lambda s: not s["panelOpen"], "the panel closes")

@keys
def typing_the_first_sender():
    """A copy with no sender: the first send asks for it in the bubble, and Return sends."""
    quit_app()
    launch("--simulate-desktop")
    eq(state()["senderSet"], False, "a fresh simulated run has no sender")
    dc("send", F["invoice"])
    s = wait(lambda s: s["bubble"] is not None and "email" in s["bubble"] and s["windows"]["bubble"]["key"],
             "the first-run bubble is out, with the keyboard")
    eq(s["jobs"], [], "nothing is sent before there's a sender")
    time.sleep(0.4)
    dc("type", "nobody")
    dc("key", "return")
    s = wait(lambda s: s["bubble"] is not None and s["bubble"].get("email", {}).get("isError"), "half an address is refused")
    eq(s["senderSet"], False, "and not saved")
    # Return leaves the field's text selected, as any Mac text field does, so typing replaces it.
    dc("type", "nobody@example.org")
    dc("key", "return")
    s = wait(lambda s: s["senderSet"], "the typed address is saved")
    s = wait(lambda s: s["bubble"] is not None and "linkCopied" in s["bubble"], "and what was waiting is sent")
    eq(s["panel"]["tools"][0]["sender"]["email"], "nobody@example.org", "the address is what was typed")
    eq(s["windows"]["bubble"]["key"], False, "the link's bubble gives the keyboard back")

quitting = []
def quits(fn):
    quitting.append(fn)
    return fn

@quits
def quit_while_compressing():
    """Quit with a compression running: the app cancels it, waits for it to clear up, and goes,
    leaving nothing half-made. Debug control carries its commands out from the run loop, as a
    click's action is, so this is the road a real Quit takes."""
    global pid
    dc("compress", "discord", F["report"])
    s = wait(lambda s: s["jobs"] and s["jobs"][0]["phase"] == "compressing", "it compresses")
    root = pathlib.Path(subprocess.run(["getconf", "DARWIN_USER_TEMP_DIR"], capture_output=True, text=True).stdout.strip()) / "Essentials-simulated-compress"
    check(root.exists() and any(root.iterdir()), "the compression has its folder while it runs")
    asked = time.time()
    dc("quit")
    s = wait(lambda s: s["panel"]["quitConfirmation"], "Quit asks first")
    eq(s["panel"]["quitConfirmation"], "report.mov hasn’t finished compressing.", "what it asks")
    dc("quitnow")
    gone = False
    for _ in range(80):
        if pid not in pids():
            gone = True
            break
        time.sleep(0.1)
    check(gone, "the app quits")
    check(time.time() - asked < 7, f"within a few seconds: {time.time() - asked:.1f}")
    left = [p.name for p in root.iterdir()] if root.exists() else []
    eq(left, [], "and the cancelled compression left nothing behind")
    if gone: pid = None

def tidy():
    """Removes what the run made: its files, and the simulated copies' settings, Recent and
    placeholder "compressed" files. The simulated settings are the stand-ins' own, never the app's."""
    shutil.rmtree(WORK, ignore_errors=True)
    temp = pathlib.Path(subprocess.run(["getconf", "DARWIN_USER_TEMP_DIR"], capture_output=True, text=True).stdout.strip())
    (temp / "Essentials-simulated-history.json").unlink(missing_ok=True)
    shutil.rmtree(temp / "Essentials-simulated-compress", ignore_errors=True)
    subprocess.run(["defaults", "delete", "com.luksanss.Essentials.simulated"], capture_output=True)
    # `defaults delete` empties the domain but leaves its file.
    (pathlib.Path.home() / "Library" / "Preferences" / "com.luksanss.Essentials.simulated.plist").unlink(missing_ok=True)

def group(fns, *launch_args, desktop=True, sender=True):
    """Launches one copy of the app with these arguments and plays the group's scenarios on it.
    Each scenario stands on its own, so any of them can be run alone. With `sender`, the copy is
    given a sender's address first: a fresh run has none, and the first send would ask for it."""
    global current
    wanted = [fn for fn in fns if not ONLY or fn.__name__ in ONLY]
    if not wanted: return
    try:
        launch(*launch_args, *(["--simulate-desktop"] if desktop else []))
        current = "setting up"
        if sender:
            eq(state()["senderSet"], False, "a fresh simulated run has no sender")
            dc("email", "name@example.com")
            wait(lambda s: s["senderSet"], "the sender is set")
        for fn in wanted:
            current = fn.__name__
            print(f"-- {current}")
            fn()
    finally:
        quit_app()

try:
    group(scenarios, "--no-keyboard")
    group(first_launch, "--no-keyboard", "--simulate-old-apps", "both", "--simulate-no-accessibility", sender=False)
    group(keyboard, "--real-quick-look")
    # Without the written-down desktop, so Quit really quits. Nothing finishes here, so the
    # clipboard, the browser and Finder aren't touched.
    group(quitting, "--no-keyboard", "--simulate-compress", "20", desktop=False)
finally:
    tidy()

known = {fn.__name__ for fn in scenarios + first_launch + keyboard + quitting}
if ONLY - known:
    print("No scenario is called " + ", ".join(sorted(ONLY - known)) + ". They are: " + ", ".join(sorted(known)))
    sys.exit(2)
print(f"\n{checks} checks, {len(failures)} failed")
for f in failures: print("  " + f)
sys.exit(1 if failures else 0)
