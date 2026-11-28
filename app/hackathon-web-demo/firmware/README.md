# The MatiaPay camera: M5Stack AtomS3R-CAM on an Atomic Echo Base

This folder holds the firmware that turns a small M5Stack camera into the MatiaPay camera at the till: it sends pictures to the demo server while a payment waits and plays a sound when the server approves or declines.

**Read this first: the firmware compiles, but it has never run on the real device.** Everything below is what the code does on paper. The first job for whoever picks this up is to flash it, watch the serial log and fix what breaks. The list at the end says where we expect problems and what is worth improving.

## The parts

| Part | What it is | What we use it for |
|---|---|---|
| M5Stack AtomS3R-CAM | ESP32-S3-PICO-1-N8R8 (8 MB flash, 8 MB PSRAM), GC0308 camera (640x480), USB-C | Wi-Fi, camera, all the logic |
| M5Stack Atomic Echo Base | ES8311 audio codec with a small speaker and a microphone | The paid and declined sounds. The microphone is not used |
| USB-C data cable | Must carry data, not only power | Flashing and power |

The Atom plugs onto the Echo Base. Power comes over USB-C. Without the Echo Base the firmware still runs, with no sound.

No face data is kept on the device. It only takes pictures and sends them. All matching happens on the server (`../server/app.py`).

## How it works

```
        every second                       while a payment waits
camera ---- GET /api/device/poll ---> server
camera ---- POST /api/device/frame (JPEG) ---> server   (about every 150 ms)
camera <--- { capture, interval_ms, waiting, event } --- server
```

1. On start it switches the camera on, joins Wi-Fi and plays a short "ready" sound.
2. It asks the server what to do (`GET /api/device/poll`) once a second.
3. When the reply says `capture: true`, it takes a picture, makes a JPEG and sends it (`POST /api/device/frame`), then waits `interval_ms` before the next one. The server asks for 150 ms while a payment waits and 700 ms when someone is only watching the camera view.
4. When `waiting` turns true it plays one short beep: "look at the camera".
5. When the reply carries a new `event`, it plays the approved sound (two rising tones) or the declined sound (two low tones). An event that was already there at start-up is not played.
6. If the server does not answer for about a minute, or Wi-Fi stays away, it restarts itself.

Every request carries three headers: `X-Device-Token` (the secret that proves it is our camera), `X-FW` (firmware version) and `X-RSSI` (Wi-Fi signal). The server shows the last two on its camera page (`/device`).

The GC0308 sensor cannot produce JPEG itself. The firmware captures RGB565 at 640x480 and makes the JPEG in software (`frame2jpg`, quality 80).

### Pins

Taken from M5's own sources, not measured by us.

| Use | Pins | Source |
|---|---|---|
| Camera power | GPIO 18, low = on | `m5stack/AtomS3R-CAM-UserDemo` |
| Camera data D0 to D7 | 3, 42, 46, 48, 4, 17, 11, 13 | same |
| Camera XCLK, PCLK, VSYNC, HREF | 21, 40, 10, 14 | same |
| Camera control (SCCB) SDA, SCL | 12, 9 | same |
| Speaker codec I2C SDA, SCL | 38, 39 | `m5stack/M5Atomic-EchoBase`, RecordPlay example |
| Speaker I2S DIN, WS, DOUT, BCK | 7, 6, 5, 8 | same |

## Set it up

### 1. Start the server

Follow `../README.md`. The first start writes `data/config.json`, which holds the device token. The camera must reach the server over **HTTPS** with a certificate from a public authority: the firmware checks the certificate. A plain `http://127.0.0.1` server will not work for the camera.

### 2. Build the firmware

You need [PlatformIO](https://platformio.org/install/cli).

```bash
cd app/hackathon-web-demo/firmware/facepay-cam
./gen_config.sh https://your-demo-host isrg-root-x1.pem isrg-root-x2.pem
pio run
```

`gen_config.sh` writes `include/config.h` with the server address, the device token and the trusted root certificates. The two `.pem` files here are the Let's Encrypt roots. If your host uses another authority, pass its root instead.

`include/config.h` and every built `.bin` contain the device token. They are secret and are in `.gitignore`. Never commit or share them.

### 3. Put it on the camera

Two ways.

**From the terminal:** plug the camera in, hold the reset button on the side for about two seconds until the green light comes on (download mode), then:

```bash
pio run -t upload
pio device monitor      # 115200 baud
```

**From the browser, for people without PlatformIO:** merge the four build files into one image and let the server's camera page install it.

```bash
B=.pio/build/atoms3r-cam
F=~/.platformio/packages/framework-arduinoespressif32
esptool.py --chip esp32s3 merge_bin -o ../release/facepay-cam-0.1.0.bin \
  --flash_mode keep --flash_size 8MB \
  0x0 $B/bootloader.bin 0x8000 $B/partitions.bin \
  0xe000 $F/tools/partitions/boot_app0.bin 0x10000 $B/firmware.bin
```

Then open `/device` on the server in Chrome or Edge on a laptop and press Install. The page serves the image only to a signed-in user, because the image holds the token.

### 4. Give it Wi-Fi

1. Press reset once. With no known network in reach, the camera opens its own network, `FacePay-Setup`.
2. Join it with a phone. A page opens (or go to `192.168.4.1`).
3. Pick the network, type the password, save. The camera restarts and joins it.

Use a phone hotspot at an event. Wi-Fi with a sign-in page does not work for a small device.

### 5. Check it

- You hear the "ready" sound (two short rising tones).
- `/device` on the server shows the camera as Online, with its firmware version and signal.
- Start a payment in the till: one beep, then the approved or declined sound.

The serial log prints the PSRAM size at start (expect about 8 MB), the Wi-Fi address, and any error the server returns.

### No firmware? It still works as a webcam

With its factory firmware the AtomS3R-CAM is a plain USB webcam. Plug it into the laptop, open the till, tap the camera button and pick it in the list. The sounds then come from the laptop. This is the safe fallback for a live demo.

## Test without the device

`../test/feed_device.py` plays the part of the camera with a picture you supply. It speaks the same two endpoints, so the server side can be developed with no hardware.

## What to check and improve

In rough order of value. None of this has been measured.

**First run on real hardware**

1. **Does the camera start?** The pin map and the power pin come from M5's demo, and the board is declared as a generic `esp32-s3-devkitc-1` with OPI PSRAM. If `esp_camera_init` fails, start here.
2. **Does the speaker play?** Check the I2S pin order against the Echo Base example. Volume is fixed at 75.
3. **Is the picture the right way up and not mirrored?** The server matches faces either way, but the oval in the app assumes a normal view.

**Speed, which decides how the payment feels**

4. **Measure the real frame rate.** The server asks for a picture every 150 ms. Each picture is a 640x480 software JPEG plus an HTTPS POST, so the real pace is likely slower. Print the time for capture, JPEG and upload separately.
5. **Try 320x240.** The server needs the face to fill at least 16% of the picture width and resizes for the detector anyway. A quarter of the pixels means a faster JPEG and a smaller upload. Test that match scores hold.
6. **Keep one connection open.** `HTTPClient` is set to reuse the connection, but check on the wire that the TLS handshake does not repeat for every picture. If it does, that is the biggest cost.
7. **Cut the one-second wait.** When idle the camera asks once a second, so a payment can wait up to a second before the first picture. A WebSocket, or a request the server holds open until a payment starts, removes that.
8. **Sound stops the loop.** Playing a tone blocks until it ends (up to about half a second), so no picture is sent meanwhile. Play sound from its own task.

**The picture**

9. **Distance and angle.** Find the distance at which a face fills 16% of the width with this lens, and tell people where to stand. Test in bright sun and in a dim bar: the GC0308 is a simple sensor.
10. **No light, no screen.** The customer gets only sounds. A light that turns on when the camera wants a face would help.

**Security and privacy**

11. **One token for every camera, baked into the firmware.** Fine for a demo. A real device needs its own key, set at pairing, and a way to revoke it.
12. **The set-up network is open.** Anyone near `FacePay-Setup` can point the camera at another Wi-Fi. Give it a password or a pairing code.
13. **No liveness check.** A photo of an enrolled person may pass. This is the server's job, but the camera could help (two pictures, a blink, a second light).
14. **No update over the air.** A new version needs the USB cable.
15. **Pinned roots expire and hosts change.** Decide how a deployed camera learns a new certificate root.

**Housekeeping**

16. **Names.** The code, the set-up network and the folder still say "FacePay", the working name. Rename to MatiaPay in one pass (`main.cpp`, `platformio.ini`, `gen_config.sh`, `../server/static/device.html`, `release/manifest.json`).
17. **Power.** Wi-Fi sleep is off and the camera asks every second. Measure the draw before thinking about a battery.
18. **The microphone is unused.** Leave it off unless there is a reason and consent for it.
