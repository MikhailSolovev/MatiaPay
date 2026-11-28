"""Pretend to be the M5 camera: post one picture again and again to a running demo for N seconds.

    python test/feed_device.py http://127.0.0.1:8675 some-face.jpg 30

Bring your own picture. Do not commit pictures of real people.
"""
import json, os, sys, time, urllib.request
from pathlib import Path

base, img, secs = sys.argv[1], open(sys.argv[2], "rb").read(), float(sys.argv[3])
cfg = os.environ.get("FACEPAY_CFG", Path(__file__).resolve().parent.parent / "data" / "config.json")
tok = json.load(open(cfg))["device_token"]
end = time.time() + secs
n = 0
while time.time() < end:
    r = urllib.request.Request(base + "/api/device/frame", data=img, headers={"X-Device-Token": tok, "X-FW": "sim", "X-RSSI": "-55", "Content-Type": "image/jpeg"})
    try:
        d = json.loads(urllib.request.urlopen(r, timeout=10).read()); n += 1
        time.sleep(d["interval_ms"] / 1000)
    except Exception as e:
        print("err", e); time.sleep(1)
print("frames sent", n)
