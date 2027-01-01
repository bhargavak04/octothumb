"""Downloads the Android Emulator, adb and an Android image from Google, and checks them.
Run only after reading and accepting https://developer.android.com/studio/terms"""
import hashlib, os, subprocess, sys, urllib.request
import xml.etree.ElementTree as ET
ROOT = os.environ.get("OCTOTHUMB_HOME") or os.path.expanduser("~/Library/Application Support/Octothumb")
SDK, DL = os.path.join(ROOT, ".sdk"), os.path.join(ROOT, ".downloads")
BASE = "https://dl.google.com/android/repository/"
IMAGE = "system-images;android-36;google_apis_playstore;arm64-v8a"
WANT = [("repository2-3.xml", "", "emulator", "37.3.10", "emulator"),
        ("repository2-3.xml", "", "platform-tools", "37.0.3", "platform-tools"),
        ("sys-img/google_apis_playstore/sys-img2-3.xml", "sys-img/google_apis_playstore/", IMAGE, None, IMAGE.replace(";", "/"))]
def pick(xml, path, version):
    for p in xml.iter("remotePackage"):
        rev = ".".join(x.text for x in p.find("revision"))
        if p.get("path") != path or (version and rev != version): continue
        for a in p.iter("archive"):
            if a.findtext("host-os") in (None, "macosx") and a.findtext("host-arch") in (None, "aarch64"):
                c = a.find("complete"); return rev, c.findtext("url"), int(c.findtext("size")), c.find("checksum")
    sys.exit(f"not offered by Google: {path} {version}")
os.makedirs(SDK, exist_ok=True); os.makedirs(DL, exist_ok=True)
for index, prefix, path, version, dest in WANT:
    xml = ET.fromstring(urllib.request.urlopen(BASE + index).read())
    rev, url, size, check = pick(xml, path, version)
    zipf = os.path.join(DL, os.path.basename(url))
    if not (os.path.exists(zipf) and os.path.getsize(zipf) == size):
        subprocess.run(["curl", "-fL", "--retry", "5", "-C", "-", "-sS", "-o", zipf, BASE + prefix + url], check=True)
    h = hashlib.new(check.get("type") or "sha1")
    with open(zipf, "rb") as f:
        while b := f.read(1 << 20): h.update(b)
    if h.hexdigest() != check.text.strip(): sys.exit(f"checksum mismatch: {zipf}")
    target = os.path.join(SDK, dest)
    if not os.path.exists(target):
        os.makedirs(os.path.dirname(target), exist_ok=True)
        subprocess.run(["ditto", "-x", "-k", zipf, os.path.dirname(target)], check=True)
    print("ok", path, rev, f"{size/1e6:.0f} MB", h.name, "verified", flush=True)
