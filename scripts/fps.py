"""Measures how smoothly the front app draws. Usage: python3 scripts/fps.py [seconds]
Asks Android's screen compositor (SurfaceFlinger) when each frame was really shown."""
import os, re, subprocess, sys, time
ROOT = os.environ.get("OCTOTHUMB_HOME") or os.path.expanduser("~/Library/Application Support/Octothumb")
ADB = os.path.join(ROOT, ".sdk/platform-tools/adb")
def sh(cmd): return subprocess.run([ADB, "-s", "emulator-5554", "shell", cmd], capture_output=True, text=True, timeout=20).stdout
secs = int(sys.argv[1]) if len(sys.argv) > 1 else 45
pkg = re.search(r" ([\w.]+)/", sh("dumpsys window | grep -m1 mCurrentFocus"))
pkg = pkg.group(1) if pkg else sys.exit("no app in front")
layers = [l.strip() for l in sh("dumpsys SurfaceFlinger --list").splitlines() if pkg in l]
layers = [re.sub(r"^RequestedLayerState\{(.*?) parentId.*$", r"\1", l) for l in layers]
def stamps(layer):
    out = sh(f"dumpsys SurfaceFlinger --latency '{layer}'").split("\n")[1:]
    rows = [r.split() for r in out if len(r.split()) == 3]
    return {int(r[1]) for r in rows if 0 < int(r[1]) < 2**62}
# The layer with the newest frames is the one being drawn.
best = max(layers, key=lambda l: (max(stamps(l), default=0), len(stamps(l))), default=None) or sys.exit("no layer")
seen, end = set(), time.time() + secs
while time.time() < end:          # Android keeps about 128 frames, so ask every second
    seen |= stamps(best); time.sleep(1)
t = sorted(seen)
if len(t) < 10: sys.exit(f"only {len(t)} frames on {best}")
gaps = sorted((b - a) / 1e6 for a, b in zip(t, t[1:]))
p = lambda q: gaps[min(int(len(gaps) * q), len(gaps) - 1)]
print(f"app {pkg}\nlayer {best}\nframes {len(t)} over {(t[-1]-t[0])/1e9:.1f} s\n"
      f"FPS {(len(t)-1)/((t[-1]-t[0])/1e9):.1f}\nframe gap ms: median {p(.5):.1f}  p95 {p(.95):.1f}  p99 {p(.99):.1f}  worst {gaps[-1]:.1f}\n"
      f"slower than 20 ms: {100*sum(g>20 for g in gaps)/len(gaps):.1f}%")
