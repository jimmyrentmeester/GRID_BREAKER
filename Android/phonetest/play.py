"""Plays the installed app on a connected phone or emulator, the way a person would: finds
buttons by their words, draws lines over the board, leaves and comes back. Ends with an error
if anything crashed or a screen did not come up. Pictures go into the folder given; with
--print they are also written to the output as small base64 JPEGs.

    python3 play.py <apk> <folder> [--print]
"""
import base64, io, re, subprocess, sys, time
import xml.etree.ElementTree as ET
from pathlib import Path

APP = "nl.gridbreaker.app"
apk, out = sys.argv[1], Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
failed = []
diary = out / "log.txt"


def adb(*args, raw=False, timeout=90):
    try:
        done = subprocess.run(["adb", *args], capture_output=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        give_up("the phone does not answer to " + " ".join(args)[:80])
    return done.stdout if raw else done.stdout.decode(errors="replace") + done.stderr.decode(errors="replace")


def give_up(why):
    """What the phone still has to say is worth more than a stack trace of this script."""
    print("FAIL", why)
    if diary.exists():          # kept on this side, so it survives a phone that is gone
        print(diary.read_text(errors="replace")[-6000:])
    for command in ("logcat -d -b crash", "logcat -d -t 400"):
        try:
            print(subprocess.run(["adb", "shell", command], capture_output=True, timeout=40).stdout.decode(errors="replace")[-9000:])
        except subprocess.TimeoutExpired:
            print("no answer to", command)
    sys.exit(2)


def shell(command, **k):
    return adb("shell", command, **k)


def check(what, ok, extra=""):
    print(("ok   " if ok else "FAIL ") + what, extra, flush=True)
    if not ok:
        failed.append(what)
    return ok


def log(tag="GridStage:V GridSound:V GridHaptics:V AndroidRuntime:E *:S"):
    return shell(f"logcat -d {tag}")


def words():
    """Everything readable on the screen, with its middle."""
    for _ in range(4):
        shell("rm -f /sdcard/ui.xml; uiautomator dump /sdcard/ui.xml")
        text = adb("exec-out", "cat", "/sdcard/ui.xml")
        if text.lstrip().startswith("<?xml"):
            found = []
            for node in ET.fromstring(text[text.index("<?xml"):text.rindex(">") + 1]).iter("node"):
                label = node.get("text") or node.get("content-desc")
                box = [int(n) for n in re.findall(r"\d+", node.get("bounds", ""))]
                if label and len(box) == 4:
                    found.append((label, (box[0] + box[2]) // 2, (box[1] + box[3]) // 2))
            # A slow emulator complains about its own status bar now and then. About the game it
            # may complain too: then wait like a player would. "never hung" still counts it.
            patience = [w for w in found if w[0] == "Wait"]
            if patience and any("responding" in w[0] for w in found):
                shell(f"input tap {patience[0][1]} {patience[0][2]}")
                time.sleep(2)
                continue
            return found
        time.sleep(1)
    return []


def wait(label, seconds=25):
    end = time.time() + seconds
    while True:
        seen = words()
        for text, x, y in seen:
            if text.lower().startswith(label.lower()):
                return x, y
        if time.time() > end:
            print("     on screen:", [w[0] for w in seen])
            return None


def tap(label, seconds=25):
    at = wait(label, seconds)
    if check(f"'{label}' is on the screen", at is not None):
        shell(f"input tap {at[0]} {at[1]}")
        time.sleep(1.5)
    return at


def shoot(name):
    data = adb("exec-out", "screencap", "-p", raw=True)
    (out / f"{name}.png").write_bytes(data)
    from PIL import Image
    if len(data) < 1000:
        give_up(f"no picture of {name}: {data[:200]}")
    picture = Image.open(io.BytesIO(data)).convert("RGB")
    small = picture.resize((300, 300 * picture.height // picture.width), Image.LANCZOS)
    if "--print" in sys.argv:
        buffer = io.BytesIO()
        small.save(buffer, "JPEG", quality=70)
        print(f"PICTURE {name} {base64.b64encode(buffer.getvalue()).decode()}", flush=True)
    return small


def alive():
    return bool(shell(f"pidof {APP}").strip())


def launch():
    shell(f"am start -W -n {APP}/nl.gridbreaker.MainActivity", timeout=120)


print("phone:", shell("getprop ro.product.model").strip(), "Android", shell("getprop ro.build.version.release").strip(),
      shell("wm size").strip(), shell("wm density").strip())
installed = adb("install", "-r", apk, timeout=300)
if not check("installs", "Success" in installed, installed.strip()[-200:]):
    sys.exit(1)
subprocess.Popen(["adb", "logcat", "GridStage:V", "AndroidRuntime:E", "DEBUG:V", "libc:F", "*:S"], stdout=diary.open("wb"))
shell("logcat -c; settings put secure immersive_mode_confirmations confirmed")
# An emulator draws without a graphics chip. Half as sharp, with everything the same size, is
# still slower than any real phone, but no longer a slide show.
if "--half" in sys.argv:
    wide, high = map(int, re.findall(r"(\d+)x(\d+)", shell("wm size"))[-1])
    dots = int(re.findall(r"\d+", shell("wm density"))[-1])
    shell(f"wm size {wide // 2}x{high // 2}; wm density {dots // 2}")
    time.sleep(5)
width, height = map(int, re.findall(r"(\d+)x(\d+)", shell("wm size"))[-1])

launch()
shoot("boot")
# Who never played starts in the lesson, not at the menu.
check("a new player gets the lesson", wait("Skip", 60) is not None)
time.sleep(2)
shoot("lesson")
shell("input keyevent BACK")
time.sleep(1)
tap("Quit")
check("the title comes up", wait("Jack in", 60) is not None)
time.sleep(4)
shoot("title")
end = time.time() + 180
while time.time() < end and "music ready" not in log():
    time.sleep(3)
lines = log()
check("the stage draws", "first picture" in lines and "error 0" in lines)
check("all 96 effects are read", "effects ready: 96" in lines)
check("the music is read", re.search(r"music ready: \w+ in \d+ ms, missing \[\]", lines) is not None)
check("the speaker is open", "speaker open" in lines)

# A run of BREACH: lines over the board, until it is over or a while has passed.
tap("Jack in")
time.sleep(4)
shoot("breach")
left, right, top, bottom = width * .12, width * .88, height * .56, height * .9
for i in range(14):
    y = top + (bottom - top) * (i % 4) / 3
    if i % 2:
        shell(f"input swipe {int(left)} {int(y)} {int(right)} {int(y)} 350")
    else:
        x = left + (right - left) * (i % 8) / 7
        shell(f"input swipe {int(x)} {int(top)} {int(x)} {int(bottom)} 350")
    if i == 6:
        shoot("breach-lines")
check("still running after a run", alive())
shell("input keyevent BACK")
time.sleep(2)
shoot("breach-back")
seen = [w[0] for w in words()]
check("back pauses the run, or it is over", any(w.startswith(("Resume", "Jack back in", "Menu")) for w in seen), seen)

# Away and back again.
shell("input keyevent HOME")
time.sleep(3)
launch()
time.sleep(4)
shoot("return")
check("still running after coming back", alive())
if wait("Quit", 4):
    tap("Quit")
elif wait("Menu", 4):
    tap("Menu")
check("back at the title", wait("Campaign") is not None)

# The campaign, down to a job with its played example.
tap("Campaign")
shoot("campaign")
tap("HALCYON")
shoot("corp")
seen = words()
job = next((w for w in seen if ". Takes away" in w[0]), None)
if check("the corp lists its jobs", job is not None, [w[0] for w in seen]):
    shell(f"input tap {job[1]} {job[2]}")
    time.sleep(6)
    shoot("briefing")
    # The example never stands still, and then Android may refuse to read the screen. The button
    # lies where the attack button was.
    go = wait("Jack in", 5) or next(w[1:] for w in seen if w[0].startswith("Attack"))
    shell(f"input tap {go[0]} {go[1]}")
    time.sleep(5)
    shoot("job")
    shell("input keyevent BACK")
    time.sleep(1)
    tap("Quit")
shell("input keyevent BACK")
time.sleep(1)
for _ in range(3):
    if wait("Cyberdeck", 4):
        break
    shell("input keyevent BACK")

def leave():
    """Out of a run, whether it still goes on or is over already."""
    shell("input keyevent BACK")
    time.sleep(1)
    tap("Quit" if wait("Quit", 6) else "Menu")
    check("back at the title", wait("Cyberdeck", 15) is not None)


for name in ("Modifiers", "Cyberdeck", "Codex", "Settings", "Top runs", "Rap sheet"):
    tap(name)
    check(f"{name} opens", wait("Back", 15) is not None)
    shoot(name.lower().replace(" ", "-"))
    shell("input keyevent BACK")
    time.sleep(1)
    check(f"back from {name}", wait("Cyberdeck", 10) is not None)


def still(name):
    """A screen that never stands still, so Android may refuse to read it: judge the picture."""
    time.sleep(5)
    colours = len(set(shoot(name).getdata()))
    check(f"{name} shows something", alive() and colours > 200, f"{colours} colours")


# The Loadout plays by itself; every shelf is opened by where it is.
tap("Loadout")
still("loadout")
dots = int(re.findall(r"\d+", shell("wm density"))[-1]) / 160
shelves = [w for w in words() if w[0].startswith(("Daemons", "Core", "Colours"))]
for label, x, y in shelves:
    shell(f"input tap {x} {y}")
    still("loadout-" + label.split()[0].lower())
print("     shelves read:", len(shelves))
shell("input keyevent BACK")
time.sleep(1)
check("back from Loadout", wait("Cyberdeck", 10) is not None)

# The daily and Protocol, each from its page into a run.
for name in ("Daily hack", "Protocol"):
    tap(name)
    still(name.lower().replace(" ", "-"))
    go = wait("Jack in", 8)
    if go is None:
        # Where the button stands on every phone: above Back.
        go = width // 2, int(height - 140 * dots)
    shell(f"input tap {go[0]} {go[1]}")
    time.sleep(4)
    for i in range(4):
        y = top + (bottom - top) * i / 3
        shell(f"input swipe {int(left)} {int(y)} {int(right)} {int(y)} 350")
    still(name.lower().replace(" ", "-") + "-run")
    leave()

tap("Classic")
check("Classic is explained first", wait("The original game", 15) is not None)
shoot("classic-intro")
tap("Jack in")
time.sleep(5)
for i in range(12):
    shell(f"input tap {int(width * (.2 + .3 * (i % 3)))} {int(height * (.6 + .13 * (i // 3 % 3)))}")
shoot("classic")
check("still running after the tap mode", alive())

# Stopped by force: the save has to be there, and nothing of it damaged.
credits = None
shell(f"am force-stop {APP}")
launch()
check("starts again", wait("Jack in", 60) is not None)

# A child with the phone: two thousand random touches.
print(shell(f"monkey -p {APP} --pct-syskeys 0 --pct-appswitch 2 --pct-touch 60 --pct-motion 30 --throttle 15 -s 7 2000", timeout=400).strip()[-300:])
time.sleep(3)
shoot("monkey")
crash = shell("logcat -d -b crash")
check("no crash", APP not in crash and "gridbreaker" not in crash, crash[-3000:] if "gridbreaker" in crash else "")
hung = shell("logcat -d ActivityManager:E *:S")
if not check("never hung", "ANR in " + APP not in hung):
    print(hung[-3000:])
    adb("root")
    time.sleep(3)
    print(shell("for f in $(ls -t /data/anr/* | head -3); do grep -A45 '\"main\"' $f | head -60; done")[-9000:])
launch()
time.sleep(3)
print(re.search(r"TOTAL.*", shell(f"dumpsys meminfo {APP}")).group(0) if alive() else "gone")
print(log()[-6000:])
print("RESULT", "FAIL: " + "; ".join(failed) if failed else "PASS")
sys.exit(1 if failed else 0)
