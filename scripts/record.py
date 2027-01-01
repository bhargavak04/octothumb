"""Records a whole play session. Usage: python3 scripts/record.py [minutes]
Every 5 seconds: FPS, late frames, memory, CPU. Written to logs/session-<time>.csv; stops when the game closes."""
import os, re, subprocess, sys, time
ROOT = os.environ.get("OCTOTHUMB_HOME") or os.path.expanduser("~/Library/Application Support/Octothumb")
ADB = os.path.join(ROOT, ".sdk/platform-tools/adb")
GAME = "com.dts.freefiremax"
def run(*c):
    try: return subprocess.run(c, capture_output=True, text=True, timeout=10).stdout
    except subprocess.TimeoutExpired: return ""
sh = lambda c: run(ADB, "-s", "emulator-5554", "shell", c)
minutes = float(sys.argv[1]) if len(sys.argv) > 1 else 30
def layer():
    ls = [re.sub(r"^RequestedLayerState\{(.*?) parentId.*$", r"\1", l.strip()) for l in sh("dumpsys SurfaceFlinger --list").splitlines()]
    return next((l for l in ls if GAME in l and "(BLAST)" in l), None)
def stamps(l):
    rows = [r.split() for r in sh(f"dumpsys SurfaceFlinger --latency '{l}'").split("\n")[1:]]
    return {int(r[1]) for r in rows if len(r) == 3 and 0 < int(r[1]) < 2**62}
end = time.time() + minutes * 60; L = None
while time.time() < end and not (L := layer()): time.sleep(2)
if not L: sys.exit("the game never opened")
path = os.path.join(ROOT, "logs", time.strftime("session-%H%M%S.csv"))
last = max(stamps(L), default=0); missing = 0
with open(path, "w") as f:
    f.write("time,fps,median_ms,p95_ms,worst_ms,over_100ms,cpu,mem_mb\n"); print(path, flush=True)
    while time.time() < end:
        t0, seen = time.time(), set()
        while time.time() - t0 < 5: seen |= {s for s in stamps(L) if s > last}; time.sleep(1)
        if len(seen) < 3:
            missing += 1; L = layer() or L
            if missing > 5 and not sh(f"pidof {GAME}").strip(): break
            continue
        missing = 0; t = [last] * (last > 0) + sorted(seen); last = t[-1]
        g = sorted((b - a) / 1e6 for a, b in zip(t, t[1:]))
        q = run("pgrep", "-f", "qemu-system-aarch64").split()[:1]
        cpu = run("ps", "-o", "%cpu=", "-p", q[0]).strip() if q else ""
        m = re.search(r"Footprint: (\d+) MB", run("footprint", q[0])) if q else None
        f.write(f"{time.strftime('%H:%M:%S')},{1000*len(g)/sum(g):.1f},{g[len(g)//2]:.1f},{g[int(len(g)*.95)]:.1f},{g[-1]:.1f},{sum(x>100 for x in g)},{cpu},{m.group(1) if m else ''}\n"); f.flush()
