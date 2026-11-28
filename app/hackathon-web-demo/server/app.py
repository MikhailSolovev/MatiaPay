"""MatiaPay demo (first built as FacePay): pay by face, for the BOC Hackathon 2026.

A payment SIMULATION. No real money, no bank connection.
Camera frames come from the M5Stack AtomS3R-CAM over Wi-Fi (device token)
or from a browser camera (PIN cookie). Frames are never written to disk:
only a 128-number face template per enrolled person is stored.
"""
import hashlib
import hmac
import json
import os
import secrets
import sqlite3
import threading
import time
from pathlib import Path

import cv2
import numpy as np
from fastapi import FastAPI, HTTPException, Request, Response
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse, RedirectResponse

BASE = Path(__file__).resolve().parent.parent
DATA = Path(os.environ.get("FACEPAY_DATA", BASE / "data"))
MODELS = BASE / "models"
STATIC = Path(__file__).resolve().parent / "static"
FIRMWARE = Path(os.environ.get("FACEPAY_FIRMWARE", BASE / "firmware" / "release"))
DATA.mkdir(parents=True, exist_ok=True)

MATCH_THRESHOLD = float(os.environ.get("FACEPAY_THRESHOLD", "0.42"))  # SFace cosine; OpenCV's own line is 0.363
MATCH_MARGIN = 0.06        # the best person must beat the next person by this much
MIN_FACE_FRACTION = 0.16   # face width as a share of the frame width: the payer must stand close
STREAK_NEEDED = 2          # same person on this many frames in a row
PAY_TIMEOUT_S = 40
CURRENCY = "EUR"
MERCHANT = os.environ.get("FACEPAY_MERCHANT", "Café Lemon")

# Pages and data change while the demo runs, so the browser must not keep them.
# The camera picture is served under a numbered name and may be kept (docs/serving-media.md).
FRESH = {"Cache-Control": "no-" + "store"}
KEEP = {"Cache-Control": "private, max-age=86400"}

# ---------------------------------------------------------------- config
CFG_PATH = DATA / "config.json"
if CFG_PATH.exists():
    CFG = json.loads(CFG_PATH.read_text())
else:
    CFG = {
        "pin": f"{secrets.randbelow(10**6):06d}",
        "device_token": secrets.token_urlsafe(24),
        "cookie_secret": secrets.token_hex(32),
    }
    CFG_PATH.write_text(json.dumps(CFG, indent=1))
    os.chmod(CFG_PATH, 0o600)
COOKIE = "facepay"
COOKIE_VALUE = hmac.new(CFG["cookie_secret"].encode(), b"ok", hashlib.sha256).hexdigest()

# ---------------------------------------------------------------- database
DB_LOCK = threading.Lock()
DB = sqlite3.connect(DATA / "facepay.db", check_same_thread=False)
DB.row_factory = sqlite3.Row
DB.executescript(
    """
    CREATE TABLE IF NOT EXISTS customers(
        id INTEGER PRIMARY KEY, name TEXT NOT NULL, balance_cents INTEGER NOT NULL,
        created REAL NOT NULL, consent INTEGER NOT NULL DEFAULT 0);
    CREATE TABLE IF NOT EXISTS faces(
        id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL, embedding BLOB NOT NULL, created REAL NOT NULL);
    CREATE TABLE IF NOT EXISTS transactions(
        id INTEGER PRIMARY KEY, ts REAL NOT NULL, customer_id INTEGER, name TEXT, item TEXT,
        amount_cents INTEGER NOT NULL, score REAL, status TEXT NOT NULL, detail TEXT, source TEXT);
    """
)
DB.commit()
# Added 2026-11-28: what we know about each stored template, so the People page can show it (never a photo).
for col in ("pose TEXT", "yaw REAL", "size REAL", "source TEXT"):
    try:
        DB.execute("ALTER TABLE faces ADD COLUMN " + col)
    except sqlite3.OperationalError:
        pass
DB.commit()
MAX_TEMPLATES = 8          # per person
RECOMMENDED = ["front", "left", "right"]


def q(sql, args=(), commit=False):
    with DB_LOCK:
        cur = DB.execute(sql, args)
        rows = cur.fetchall()
        if commit:
            DB.commit()
        return rows, cur.lastrowid


GALLERY = []  # [(customer_id, name, unit embedding)]


def load_gallery():
    rows, _ = q("SELECT f.customer_id, c.name, f.embedding FROM faces f JOIN customers c ON c.id=f.customer_id")
    GALLERY[:] = [(r["customer_id"], r["name"], np.frombuffer(r["embedding"], dtype=np.float32)) for r in rows]


load_gallery()

# ---------------------------------------------------------------- face engine
CV_LOCK = threading.Lock()
DETECTOR = cv2.FaceDetectorYN.create(str(MODELS / "face_detection_yunet_2023mar.onnx"), "", (320, 240), 0.75, 0.3, 50)
RECOGNIZER = cv2.FaceRecognizerSF.create(str(MODELS / "face_recognition_sface_2021dec.onnx"), "")


def analyse(jpg: bytes):
    """Decode a JPEG, find the largest face, return (image, face dict or None)."""
    img = cv2.imdecode(np.frombuffer(jpg, dtype=np.uint8), cv2.IMREAD_COLOR)
    if img is None:
        raise HTTPException(400, "not a readable image")
    h, w = img.shape[:2]
    if w > 960:
        s = 960.0 / w
        img = cv2.resize(img, (960, int(h * s)))
        h, w = img.shape[:2]
    with CV_LOCK:
        DETECTOR.setInputSize((w, h))
        _, faces = DETECTOR.detect(img)
        if faces is None or len(faces) == 0:
            return img, None
        f = max(faces, key=lambda r: r[2] * r[3])
        emb = RECOGNIZER.feature(RECOGNIZER.alignCrop(img, f)).flatten().astype(np.float32)
    emb /= (np.linalg.norm(emb) + 1e-9)
    x, y, fw, fh = [int(v) for v in f[:4]]
    yaw, pose = head_pose(f)
    return img, {
        "box": [x, y, fw, fh], "fraction": fw / float(w), "det": float(f[14]),
        "emb": emb, "count": int(len(faces)), "yaw": yaw, "pose": pose,
    }


def head_pose(f):
    """Rough head turn from YuNet's five points: where the nose sits between the eyes.
    0 = facing the camera; about 0.5 = turned well to one side. Left and right are as seen in the picture."""
    ex1, ey1, ex2, ey2, nx, ny = [float(v) for v in f[4:10]]
    dx, dy = ex2 - ex1, ey2 - ey1
    dist = max(1.0, (dx * dx + dy * dy) ** 0.5)
    # measured along the line through the eyes, so a tilted head does not read as a turned one
    yaw = ((nx - (ex1 + ex2) / 2.0) * dx + (ny - (ey1 + ey2) / 2.0) * dy) / (dist * dist)
    if dx < 0:
        yaw = -yaw
    pose = "front" if abs(yaw) < 0.13 else ("left" if yaw < 0 else "right")
    return round(yaw, 3), pose


def identify(emb):
    """Best person, their score, and the best score of anybody else."""
    best = {}
    for cid, name, e in GALLERY:
        s = float(np.dot(emb, e))
        if cid not in best or s > best[cid][0]:
            best[cid] = (s, name)
    if not best:
        return None, None, 0.0, 0.0
    ranked = sorted(best.items(), key=lambda kv: -kv[1][0])
    cid, (score, name) = ranked[0]
    runner = ranked[1][1][0] if len(ranked) > 1 else 0.0
    return cid, name, score, runner


# ---------------------------------------------------------------- live state
S_LOCK = threading.RLock()
S = {
    "payment": None,        # the payment on the terminal now (waiting or finished)
    "pay_seq": 0,
    "event_seq": 0,         # the device plays one sound per new event
    "event": None,
    "frame_jpg": None, "frame_seq": 0, "frame_ts": 0.0, "frame_source": None,
    "last_face": None,      # the last good face, for enrolment
    "last_face_ts": 0.0,
    "view": {"label": "", "level": "idle", "face": False, "close": False, "known": False, "pose": None},
    "device_seen": 0.0, "device_info": {},
    "viewer_seen": 0.0,
    "streak": (None, 0),
}


def finish(p, status, detail, cid=None, name=None, score=None, balance=None):
    """Close the payment (lock held by caller)."""
    p.update(status=status, detail=detail, customer_id=cid, name=name, score=score,
             balance_cents=balance, finished=time.time())
    S["event_seq"] += 1
    S["event"] = {"id": S["event_seq"], "kind": "approved" if status == "approved" else "declined"}
    S["streak"] = (None, 0)
    q("INSERT INTO transactions(ts,customer_id,name,item,amount_cents,score,status,detail,source) VALUES(?,?,?,?,?,?,?,?,?)",
      (time.time(), cid, name, p["item"], p["amount_cents"], score, status, detail, p.get("source")), commit=True)


def expire():
    p = S["payment"]
    if p and p["status"] == "waiting" and time.time() - p["created"] > PAY_TIMEOUT_S:
        finish(p, "declined", "No enrolled face recognised in time")


def handle_frame(jpg: bytes, source: str):
    if len(jpg) > 3_000_000:
        raise HTTPException(413, "image too large")
    img, face = analyse(jpg)
    label, level = "No face in view", "idle"
    with S_LOCK:
        expire()
        p = S["payment"]
        waiting = bool(p and p["status"] == "waiting")
        if face:
            close = face["fraction"] >= MIN_FACE_FRACTION
            cid, name, score, runner = identify(face["emb"])
            known = cid is not None and score >= MATCH_THRESHOLD and (score - runner) >= MATCH_MARGIN
            if close:
                S["last_face"], S["last_face_ts"] = face, time.time()
            if not close:
                label, level = "Step closer to the camera", "warn"
            elif known:
                label, level = f"{name}  {score:.2f}", "ok"
            else:
                label, level = "Face not enrolled", "warn"
            if waiting:
                p["source"] = source
                if close and known:
                    prev, n = S["streak"]
                    n = n + 1 if prev == cid else 1
                    S["streak"] = (cid, n)
                    if n >= STREAK_NEEDED:
                        rows, _ = q("SELECT balance_cents FROM customers WHERE id=?", (cid,))
                        bal = rows[0]["balance_cents"] if rows else 0
                        if bal >= p["amount_cents"]:
                            bal -= p["amount_cents"]
                            q("UPDATE customers SET balance_cents=? WHERE id=?", (bal, cid), commit=True)
                            finish(p, "approved", "Paid by face", cid, name, score, bal)
                        else:
                            finish(p, "declined", "Insufficient funds", cid, name, score, bal)
                else:
                    S["streak"] = (None, 0)
            x, y, fw, fh = face["box"]
            colour = {"ok": (74, 163, 22), "warn": (51, 122, 255), "idle": (200, 200, 200)}[level]  # BGR: MatiaPay success green, accent on dark
            cv2.rectangle(img, (x, y), (x + fw, y + fh), colour, 2)
        elif waiting:
            S["streak"] = (None, 0)
        ok, enc = cv2.imencode(".jpg", img, [cv2.IMWRITE_JPEG_QUALITY, 72])
        if ok:
            S["frame_jpg"] = enc.tobytes()
            S["frame_seq"] += 1
            S["frame_ts"] = time.time()
            S["frame_source"] = source
        is_close = bool(face and face["fraction"] >= MIN_FACE_FRACTION)
        S["view"] = {"label": label, "level": level, "face": bool(face), "close": is_close,
                     "known": level == "ok", "pose": face["pose"] if is_close else None,
                     "many": bool(face and face["count"] > 1)}
        return public_state()


def public_state():
    """Lock held by caller."""
    now = time.time()
    p = S["payment"]
    pay = None
    if p:
        pay = {k: p.get(k) for k in ("id", "item", "amount_cents", "status", "detail", "name", "score", "balance_cents")}
        pay["seconds_left"] = max(0, int(PAY_TIMEOUT_S - (now - p["created"]))) if p["status"] == "waiting" else 0
    return {
        "payment": pay,
        "view": S["view"] if now - S["frame_ts"] < 3 else {"label": "Camera idle", "level": "idle", "face": False, "close": False, "known": False, "pose": None},
        "merchant": MERCHANT,
        "frame_seq": S["frame_seq"], "frame_age": round(now - S["frame_ts"], 1) if S["frame_ts"] else None,
        "frame_source": S["frame_source"],
        "device_online": now - S["device_seen"] < 6,
        "device_info": S["device_info"],
        "enrolled": len({g[0] for g in GALLERY}),
        "event": S["event"],
        "currency": CURRENCY,
    }


# ---------------------------------------------------------------- web app
app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
LOGIN_FAILS = {}


def authed(request: Request) -> bool:
    return hmac.compare_digest(request.cookies.get(COOKIE, ""), COOKIE_VALUE)


def need_user(request: Request):
    if not authed(request):
        raise HTTPException(401, "sign in first")


def need_device(request: Request):
    tok = request.headers.get("x-device-token", "")
    if not hmac.compare_digest(tok, CFG["device_token"]):
        raise HTTPException(401, "bad device token")


def page(name: str, request: Request):
    if not authed(request):
        return RedirectResponse("/login", 302)
    return HTMLResponse((STATIC / name).read_text(), headers=FRESH)


@app.get("/login")
def login_page():
    return HTMLResponse((STATIC / "login.html").read_text(), headers=FRESH)


@app.post("/api/login")
async def login(request: Request):
    ip = request.headers.get("x-real-ip", "?")
    n, since = LOGIN_FAILS.get(ip, (0, time.time()))
    if time.time() - since > 600:
        n, since = 0, time.time()
    if n >= 8:
        raise HTTPException(429, "too many tries, wait ten minutes")
    body = await request.json()
    if not hmac.compare_digest(str(body.get("pin", "")).strip(), CFG["pin"]):
        LOGIN_FAILS[ip] = (n + 1, since)
        raise HTTPException(401, "wrong PIN")
    LOGIN_FAILS.pop(ip, None)
    r = JSONResponse({"ok": True})
    r.set_cookie(COOKIE, COOKIE_VALUE, max_age=14 * 86400, httponly=True, secure=True, samesite="lax")
    return r


@app.get("/")
def app_page(request: Request):
    return page("app.html", request)


@app.get("/enroll")
def enroll_page(request: Request):
    return RedirectResponse("/#people", 302)


@app.get("/device")
def device_page(request: Request):
    return page("device.html", request)


@app.get("/static/{name}")
def static_file(name: str):
    path = STATIC / name
    if "/" in name or not path.is_file() or path.suffix not in (".css", ".js", ".svg"):
        raise HTTPException(404)
    return FileResponse(path, headers={"Cache-Control": "no-cache"})


@app.get("/static/fonts/{name}")
def font_file(name: str):
    path = STATIC / "fonts" / name
    if "/" in name or not path.is_file() or path.suffix != ".woff2":
        raise HTTPException(404)
    return FileResponse(path, media_type="font/woff2", headers={"Cache-Control": "public, max-age=31536000, immutable"})


@app.get("/api/state")
def state(request: Request, watch: int = 0):
    need_user(request)
    with S_LOCK:
        if watch:
            S["viewer_seen"] = time.time()
        expire()
        return public_state()


@app.get("/api/frame/{seq}.jpg")
def frame(seq: int, request: Request):
    """The newest camera picture. The page asks for it by its number, so each name is one picture."""
    need_user(request)
    jpg = S["frame_jpg"]
    if not jpg:
        raise HTTPException(404)
    return Response(jpg, media_type="image/jpeg", headers=KEEP)


@app.post("/api/frame")
async def browser_frame(request: Request):
    need_user(request)
    with S_LOCK:
        S["viewer_seen"] = time.time()
    return handle_frame(await request.body(), "browser")


@app.post("/api/charge")
async def charge(request: Request):
    need_user(request)
    b = await request.json()
    try:
        cents = int(round(float(b.get("amount", 0)) * 100))
    except (TypeError, ValueError):
        raise HTTPException(400, "bad amount")
    if cents <= 0 or cents > 500_000:
        raise HTTPException(400, "amount must be between 0.01 and 5,000")
    item = str(b.get("item") or b.get("note") or "Purchase").strip()[:60] or "Purchase"
    with S_LOCK:
        S["pay_seq"] += 1
        S["payment"] = {"id": S["pay_seq"], "item": item, "amount_cents": cents, "status": "waiting",
                        "detail": "", "created": time.time(), "source": None}
        S["streak"] = (None, 0)
        return public_state()


@app.post("/api/cancel")
def cancel(request: Request):
    need_user(request)
    with S_LOCK:
        p = S["payment"]
        if p and p["status"] == "waiting":
            finish(p, "declined", "Cancelled at the till")
        return public_state()


@app.post("/api/clear")
def clear(request: Request):
    need_user(request)
    with S_LOCK:
        if S["payment"] and S["payment"]["status"] != "waiting":
            S["payment"] = None
        return public_state()


# ---- customers
@app.get("/api/customers")
def customers(request: Request):
    need_user(request)
    rows, _ = q("SELECT c.id,c.name,c.balance_cents,(SELECT COUNT(*) FROM faces f WHERE f.customer_id=c.id) n FROM customers c ORDER BY c.id")
    out = []
    for r in rows:
        st = stored(r["id"])
        out.append({"id": r["id"], "name": r["name"], "balance_cents": r["balance_cents"], "templates": r["n"],
                    "poses": [t["pose"] for t in st["templates"]], "missing": st["missing"]})
    return out


@app.post("/api/enroll")
async def enroll(request: Request):
    """Add the face now in front of the camera to a person (new or existing)."""
    need_user(request)
    b = await request.json()
    with S_LOCK:
        face, ts = S["last_face"], S["last_face_ts"]
    if not face or time.time() - ts > 2.5:
        raise HTTPException(409, "No clear face in view. Look at the camera from close up and try again.")
    if face["count"] > 1:
        raise HTTPException(409, "More than one face in view. Only the person enrolling should be in the picture.")
    cid = b.get("customer_id")
    if cid:
        rows, _ = q("SELECT id,name FROM customers WHERE id=?", (int(cid),))
        if not rows:
            raise HTTPException(404, "no such person")
        name = rows[0]["name"]
        ocid, oname, score, _ = identify(face["emb"])
        if ocid is not None and ocid != int(cid) and score >= MATCH_THRESHOLD:
            raise HTTPException(409, f"This face is enrolled as {oname}, not {name}")
    else:
        name = str(b.get("name") or "").strip()[:40]
        if not name:
            raise HTTPException(400, "A name is needed")
        if not b.get("consent"):
            raise HTTPException(400, "The person must agree before their face is enrolled")
        ocid, oname, score, _ = identify(face["emb"])
        if ocid is not None and score >= MATCH_THRESHOLD:
            raise HTTPException(409, f"This face is already enrolled as {oname}")
        try:
            bal = int(round(float(b.get("balance", 100)) * 100))
        except (TypeError, ValueError):
            raise HTTPException(400, "bad balance")
        bal = max(0, min(bal, 10_000_000))
        _, cid = q("INSERT INTO customers(name,balance_cents,created,consent) VALUES(?,?,?,1)", (name, bal, time.time()), commit=True)
    rows, _ = q("SELECT COUNT(*) n FROM faces WHERE customer_id=?", (cid,))
    if rows[0]["n"] >= MAX_TEMPLATES:
        raise HTTPException(409, f"{name} already has {MAX_TEMPLATES} templates, the most we keep. Delete one first.")
    q("INSERT INTO faces(customer_id,embedding,created,pose,yaw,size,source) VALUES(?,?,?,?,?,?,?)",
      (cid, face["emb"].tobytes(), time.time(), face["pose"], face["yaw"], round(face["fraction"], 3), S["frame_source"]), commit=True)
    load_gallery()
    return {"ok": True, "customer_id": cid, "name": name, "pose": face["pose"], "stored": stored(cid)}


def stored(cid: int):
    """What is kept for one person: one row per face template. The 128 numbers themselves are not sent to the page."""
    rows, _ = q("SELECT id,created,pose,yaw,size,source FROM faces WHERE customer_id=? ORDER BY id", (cid,))
    items = [{"id": r["id"], "created": r["created"], "pose": r["pose"], "yaw": r["yaw"], "size": r["size"], "source": r["source"]} for r in rows]
    have = {i["pose"] for i in items}
    return {"templates": items, "missing": [p for p in RECOMMENDED if p not in have],
            "recommended": RECOMMENDED, "max": MAX_TEMPLATES}


@app.get("/api/customers/{cid}/faces")
def customer_faces(cid: int, request: Request):
    need_user(request)
    return stored(cid)


@app.delete("/api/faces/{fid}")
def delete_face(fid: int, request: Request):
    need_user(request)
    q("DELETE FROM faces WHERE id=?", (fid,), commit=True)
    load_gallery()
    return {"ok": True}


@app.post("/api/customers/{cid}/topup")
async def topup(cid: int, request: Request):
    need_user(request)
    b = await request.json()
    try:
        cents = int(round(float(b.get("amount", 0)) * 100))
    except (TypeError, ValueError):
        raise HTTPException(400, "bad amount")
    if cents <= 0 or cents > 1_000_000:
        raise HTTPException(400, "bad amount")
    q("UPDATE customers SET balance_cents=balance_cents+? WHERE id=?", (cents, cid), commit=True)
    return {"ok": True}


@app.delete("/api/customers/{cid}")
def delete_customer(cid: int, request: Request):
    """Removes the person and every face template of theirs."""
    need_user(request)
    q("DELETE FROM faces WHERE customer_id=?", (cid,), commit=True)
    q("DELETE FROM customers WHERE id=?", (cid,), commit=True)
    load_gallery()
    return {"ok": True}


@app.get("/api/transactions")
def transactions(request: Request):
    need_user(request)
    rows, _ = q("SELECT * FROM transactions ORDER BY id DESC LIMIT 40")
    lt = time.localtime()
    midnight = time.mktime((lt.tm_year, lt.tm_mon, lt.tm_mday, 0, 0, 0, 0, 0, -1))
    tot, _ = q("SELECT COALESCE(SUM(amount_cents),0) t, COUNT(*) n FROM transactions WHERE status='approved' AND ts>=?", (midnight,))
    return {"rows": [dict(r) for r in rows], "today_cents": tot[0]["t"], "today_count": tot[0]["n"]}


# ---- the M5 camera device
def device_reply():
    """Lock held by caller. What the device should do next."""
    now = time.time()
    p = S["payment"]
    waiting = bool(p and p["status"] == "waiting")
    watching = now - S["viewer_seen"] < 5
    return {
        "capture": waiting or watching,
        "interval_ms": 150 if waiting else 700,
        "waiting": waiting,
        "event": S["event"],
    }


def device_seen(request: Request):
    S["device_seen"] = time.time()
    S["device_info"] = {"fw": request.headers.get("x-fw", "")[:20], "rssi": request.headers.get("x-rssi", "")[:6]}


@app.get("/api/device/poll")
def device_poll(request: Request):
    need_device(request)
    with S_LOCK:
        device_seen(request)
        expire()
        return device_reply()


@app.post("/api/device/frame")
async def device_frame(request: Request):
    need_device(request)
    handle_frame(await request.body(), "device")
    with S_LOCK:
        device_seen(request)
        return device_reply()


# ---- firmware for the browser flasher (behind the PIN: the image holds the device token)
@app.get("/firmware/{name}")
def firmware(name: str, request: Request):
    need_user(request)
    path = FIRMWARE / name
    if "/" in name or not path.is_file() or path.suffix not in (".bin", ".json"):
        raise HTTPException(404)
    return FileResponse(path, headers=FRESH)


@app.get("/healthz")
def health():
    return {"ok": True}
