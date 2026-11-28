# Hackathon web demo: pay with your face

A working payment **simulation** for the BOC Hackathon 2026, drawn in the MatiaPay brand (`design/brand/README.md`) and following the screens in `design/exports/`. The shop types an amount, a camera sees a face, the server finds who it is and takes the amount from a demo balance. No real money moves and no bank or gateway is connected.

It is a demo to show the idea on stage, not the MVP. See "How it differs from the plan" below.

![Enrolment welcome screen](docs/enrol-welcome.png)

## What is in it

One phone-size web page (`server/static/app.html`, `mp.css`, `mp.js`). On a laptop or projector it sits inside a phone frame.

| Screen | What it does | Design reference |
|---|---|---|
| Charge | Keypad, note, Charge button | m01 |
| Waiting popup | Shown until the camera sees a face | m02 |
| Camera check | Live picture in the oval and a true checklist: face found, close enough, matching | m03, m04 |
| Paid | Full green screen, name, new balance, sound, returns by itself | m05 |
| Not confirmed | "We couldn't confirm it's you", or "Not enough balance", with Try again | m07 |
| Transactions | Today's total and the list with Paid, Declined, Cancelled | m08 |
| Enrolment | Welcome, consent switch, selfie with three head turns saved automatically, "Face pay is ready" | c01, c02, c05, c07 |
| People | What is stored per person: one row per angle, delete one angle, delete all face data | c10 |

The camera can be the one on the screen you hold, a USB webcam, or an M5Stack AtomS3R-CAM on an Atomic Echo Base that sends pictures over Wi-Fi and plays the paid and declined sounds (`firmware/`).

## Run it

```bash
cd app/hackathon-web-demo
python3 -m venv venv && venv/bin/pip install -r requirements.txt
# download the two models, see models/README.md
venv/bin/uvicorn server.app:app --host 127.0.0.1 --port 8675
```

Open http://127.0.0.1:8675/. The first start writes `data/config.json` with a demo PIN (`pin`), a device token and a cookie secret. A browser only gives camera access on `localhost` or over HTTPS, so put it behind HTTPS to use a phone.

Settings (environment): `FACEPAY_DATA` (data folder), `FACEPAY_MERCHANT` (shop name, default Café Lemon), `FACEPAY_THRESHOLD` (match line, default 0.42).

To test without a camera, `test/feed_device.py` plays the part of the M5 camera with a picture you supply.

## How matching works

`server/app.py` (FastAPI). OpenCV YuNet finds the largest face. SFace turns it into a template of 128 numbers. The cosine score against the enrolled templates decides. A payment is approved when the score is at least 0.42, 0.06 clear of the next person, the face fills at least 16% of the frame width, and the same person wins on two pictures in a row. A payment waits up to 40 seconds.

Enrolment asks for front, one side, the other side. Head pose comes from where the nose sits between the eyes. Three angles are recommended; eight is the limit per person.

Pictures are never written to disk. `data/` (SQLite) holds names, demo balances, templates and the payment list.

## How it differs from the plan

Read this before reusing anything. It was built for a demo and has not been checked against `product/compliance/biometric-privacy-and-risk.md`.

- **No liveness check and no gesture.** A photo of an enrolled person would pass. The plan (decision 0001) has MiniFAS and MediaPipe gestures.
- **Models:** YuNet and SFace, chosen because they run on a plain CPU with OpenCV alone. Decision 0001 picks SCRFD and ArcFace.
- **Storage:** SQLite and a brute-force compare, fine for a handful of people. The plan uses MongoDB vector search.
- **No enrolment photo is kept**, so a model change means everybody enrols again. Decision 0001 keeps the photo.
- **A web page, not the iPhone app** of decision 0002. No government ID step (0003), no payment evidence (0004), no gateway (0005).
- **Access is one shared PIN.** There are no accounts.
- Consent is one switch and a name. It is not the consent text the compliance file asks for.

## Not tested

- The firmware compiles but has never run on the real device.
- Head-turn detection was tested with sample pictures through a simulated camera, not yet with many real faces.
- Match quality and false accepts were not measured.

## Firmware (`firmware/facepay-cam/`)

The full guide to the camera, how to set it up and what to improve is in [`firmware/README.md`](firmware/README.md).

PlatformIO, Arduino core 2.0.17, ESP32-S3 with 8 MB flash and 8 MB PSRAM. Pins come from M5's own sources (`m5stack/AtomS3R-CAM-UserDemo` for the camera, `m5stack/M5Atomic-EchoBase` for the speaker). The GC0308 sensor has no JPEG output, so the device captures RGB565 VGA and makes the JPEG itself.

```bash
cd firmware/facepay-cam
./gen_config.sh https://your-demo-host isrg-root-x1.pem isrg-root-x2.pem   # writes include/config.h, secret, not committed
pio run
```

Merge bootloader, partitions, boot_app0 and firmware into `firmware/release/facepay-cam-0.1.0.bin` (esptool `merge_bin`, offsets 0x0, 0x8000, 0xe000, 0x10000). The camera set-up page (`/device`) then installs it from Chrome over USB. With no known Wi-Fi in reach the device opens its own network, `FacePay-Setup`, with a setup page.

The fonts in `server/static/fonts/` are Latin subsets of the Poppins files in `design/fonts/`.
