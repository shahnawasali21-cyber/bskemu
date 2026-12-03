#!/usr/bin/env python3
"""Bluesky login / session check over adb.

Usage: bsky_ui.py login [outdir]
Env:   BSKY_USER, BSKY_PASS (required), BSKY_SHOT (screenshot name, default logged_in.png)
Writes into outdir: login_status.txt ("logged in" or "failed"), login_reason.txt, a screenshot,
and redacted UI dumps in outdir/ui_dumps for debugging. Never prints the password.
If the app is already logged in (restored session) it does NOT type anything.
"""
import os
import re
import shlex
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

PKG = "xyz.blueskyweb.app"
USER = os.environ.get("BSKY_USER", "")
PASS = os.environ.get("BSKY_PASS", "")
SHOT = os.environ.get("BSKY_SHOT", "logged_in.png")
OUT = sys.argv[2] if len(sys.argv) > 2 else "screenshots"
DUMPS = os.path.join(OUT, "ui_dumps")
os.makedirs(DUMPS, exist_ok=True)

FIELDS3 = ("text", "content-desc", "resource-id")
TWOFA = r"2FA|two-factor|confirmation code|verification code|sign-in code"
ERR = r"invalid identifier or password|incorrect (username|password)|invalid (username|password)|wrong password|account not found"
DISMISS = r"^(Skip|Not now|Maybe later|Close|Dismiss|Done|Got it|OK|Continue|Later|No thanks)$"
TABS = ["Home", "Search", "Notifications", "Profile", "Messages|Chat"]


def log(msg):
    print(f"[ui {time.strftime('%H:%M:%S')}] {msg}", flush=True)


def sh(cmd, timeout=60):
    try:
        r = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=timeout)
        return r.stdout
    except subprocess.TimeoutExpired:
        return ""  # deliberately no traceback: it would print the command line


def screenshot(name):
    try:
        r = subprocess.run(["adb", "exec-out", "screencap", "-p"], capture_output=True, timeout=60)
        with open(os.path.join(OUT, name), "wb") as f:
            f.write(r.stdout)
    except Exception as e:
        log(f"screenshot failed: {type(e).__name__}")


_dump_n = 0


def dump():
    global _dump_n
    for _ in range(3):
        sh("adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1", 40)
        xml = sh("adb exec-out cat /sdcard/ui.xml", 40)
        if "<hierarchy" in xml:
            try:
                root = ET.fromstring(xml)
            except ET.ParseError:
                time.sleep(1)
                continue
            _dump_n += 1
            if _dump_n <= 40:
                safe = xml.replace(PASS, "***") if PASS else xml
                with open(os.path.join(DUMPS, f"dump_{_dump_n:02d}.xml"), "w", encoding="utf-8") as f:
                    f.write(safe)
            return [dict(n.attrib) for n in root.iter("node")]
        time.sleep(1)
    return []


def find(nodes, pattern, fields=FIELDS3):
    rx = re.compile(pattern, re.I)
    return [n for n in nodes if any(rx.search(n.get(f, "") or "") for f in fields)]


def best(lst):
    clickable = [n for n in lst if n.get("clickable") == "true"]
    return (clickable or lst or [None])[0]


def center(n):
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds", ""))
    if not m:
        return None
    x1, y1, x2, y2 = map(int, m.groups())
    return (x1 + x2) // 2, (y1 + y2) // 2


def tap(n):
    c = center(n)
    if c:
        sh(f"adb shell input tap {c[0]} {c[1]}")


def clear_field():
    sh("adb shell input keyevent KEYCODE_MOVE_END")
    sh("adb shell input keyevent " + " ".join(["67"] * 80))


def type_text(s):
    payload = s.replace(" ", "%s")
    sh("adb shell " + shlex.quote("input text " + shlex.quote(payload)))


def launch():
    sh(f"adb shell monkey -p {PKG} -c android.intent.category.LAUNCHER 1")


def packages(nodes):
    return {n.get("package", "") for n in nodes}


def is_logged_in(nodes):
    hits = sum(1 for t in TABS if find(nodes, rf"^(?:{t})(?:,|\s|$)", ("content-desc", "text")))
    ids = find(nodes, r"bottomBar(Home|Search|Notifications|Profile|Messages)Btn", ("resource-id",))
    return hits >= 3 or len(ids) >= 2


def press_next(nodes):
    btns = [n for n in find(nodes, r"^Next$|loginNextButton|^Sign in$|^Log in$|^Login$")
            if n.get("clickable") == "true" and not n.get("class", "").endswith("EditText")]
    if btns:
        tap(btns[-1])
    else:
        sh("adb shell input keyevent 66")


def finish(ok, reason):
    screenshot(SHOT if ok else "login_failed.png")
    with open(os.path.join(OUT, "login_status.txt"), "w") as f:
        f.write("logged in" if ok else "failed")
    with open(os.path.join(OUT, "login_reason.txt"), "w") as f:
        f.write(reason)
    log(("OK: " if ok else "FAILED: ") + reason)
    sys.exit(0 if ok else 1)


def login():
    if not USER or not PASS:
        finish(False, "BSKY_USER / BSKY_PASS not set")
    sh("adb shell input keyevent KEYCODE_WAKEUP")
    sh("adb shell input keyevent 82")
    launch()
    time.sleep(6)

    deadline = time.time() + 420
    typed_user = typed_pass = submitted = next_tapped = retried = False
    submit_t = 0.0
    stable = relaunches = dismissed = welcome_taps = 0

    while time.time() < deadline:
        nodes = dump()
        if not nodes:
            time.sleep(2)
            continue

        # something other than Bluesky is on screen
        if PKG not in packages(nodes):
            btn = best(find(nodes, r"permission_allow_button|^Allow$|^While using the app$"))
            if btn:
                tap(btn); time.sleep(2); continue
            btn = best(find(nodes, r"^Wait$|aerr_wait"))
            if btn:
                tap(btn); time.sleep(2); continue
            if relaunches < 4:
                relaunches += 1
                log("Bluesky not in foreground, relaunching")
                launch(); time.sleep(6); continue
            finish(False, "Bluesky is not staying in the foreground (crashed?)")

        if is_logged_in(nodes):
            stable += 1
            if stable >= 2:
                finish(True, "fresh login" if typed_pass else "already logged in (session restored)")
            time.sleep(2)
            continue
        stable = 0

        if find(nodes, TWOFA):
            finish(False, "2FA / confirmation code required")
        if submitted and find(nodes, ERR):
            finish(False, "invalid username or password")

        fields = [n for n in nodes if n.get("class", "").endswith("EditText")]
        if fields:
            pw = [n for n in fields if n.get("password") == "true"]
            plain = [n for n in fields if n.get("password") != "true"]
            if plain and not typed_user:
                tap(plain[0]); time.sleep(0.8); clear_field(); type_text(USER)
                typed_user = True; log("typed username"); time.sleep(1); continue
            if pw and not typed_pass:
                tap(pw[0]); time.sleep(0.8); clear_field(); type_text(PASS)
                typed_pass = True; log("typed password"); time.sleep(1); continue
            if typed_user and not pw and not next_tapped:
                press_next(nodes); next_tapped = True; log("tapped Next (username step)"); time.sleep(2); continue
            if typed_user and typed_pass and not submitted:
                press_next(nodes); submitted = True; submit_t = time.time()
                log("submitted credentials"); time.sleep(4); continue
            if submitted and not retried and time.time() - submit_t > 25:
                sh("adb shell input keyevent 66"); retried = True; log("pressed Enter again")
            if submitted and time.time() - submit_t > 90:
                finish(False, "no home screen 90s after submitting credentials")
            time.sleep(3)
            continue

        # no text fields: welcome screen or a dialog
        sign = best(find(nodes, r"^Sign in$|signInButton"))
        if sign and welcome_taps < 6 and not submitted:
            welcome_taps += 1; tap(sign); log("tapped Sign in"); time.sleep(3); continue
        btn = best(find(nodes, DISMISS, ("text", "content-desc")))
        if btn and dismissed < 12:
            dismissed += 1; tap(btn); log("dismissed a dialog"); time.sleep(2); continue
        if submitted and time.time() - submit_t > 90:
            finish(False, "no home screen 90s after submitting credentials")
        time.sleep(3)

    finish(False, "timed out waiting for the home screen")


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "login":
        login()
    else:
        sys.exit(__doc__)
