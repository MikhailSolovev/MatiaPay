// FacePay camera: M5Stack AtomS3R-CAM (GC0308) on an Atomic Echo Base (ES8311 speaker).
// It asks the FacePay server what to do, sends camera pictures while a payment waits,
// and plays a sound when the server approves or declines. No face data is kept on the device.
//
// Pins come from M5's own sources:
//   camera  github.com/m5stack/AtomS3R-CAM-UserDemo  main/utils/camera/camera_pin.h, usb_webcam_main.cpp (power on GPIO 18)
//   speaker github.com/m5stack/M5Atomic-EchoBase     example/RecordPlay (ATOMS3 pin map)
#include <Arduino.h>
#include <ArduinoJson.h>
#include <HTTPClient.h>
#include <M5EchoBase.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <WiFiManager.h>
#include <Wire.h>

#include "config.h"
#include "esp_camera.h"
#include "img_converters.h"

#define FW_VERSION "0.1.0"
#define SAMPLE_RATE 16000

static M5EchoBase echobase(I2S_NUM_0);
static bool haveSpeaker = false;
static bool haveCamera = false;
static WiFiClientSecure tls;
static HTTPClient http;

static bool capture = false;
static int intervalMs = 1000;
static bool wasWaiting = false;
static long lastEvent = -1;
static bool haveBaseline = false;
static int failures = 0;

// ---------------------------------------------------------------- sound
static int16_t *pcm = nullptr;  // stereo, 16 bit
static size_t pcmFrames = 0;
static const size_t PCM_MAX_FRAMES = SAMPLE_RATE * 2;  // two seconds

static void toneAdd(float hz, int ms, float volume) {
    size_t n = (size_t)SAMPLE_RATE * ms / 1000;
    for (size_t i = 0; i < n && pcmFrames < PCM_MAX_FRAMES; i++, pcmFrames++) {
        float env = 1.0f;
        size_t edge = SAMPLE_RATE / 100;  // 10 ms fade in and out, no clicks
        if (i < edge) env = (float)i / edge;
        if (n - i < edge) env = (float)(n - i) / edge;
        int16_t v = hz > 0 ? (int16_t)(sinf(2.0f * PI * hz * i / SAMPLE_RATE) * 32000.0f * volume * env) : 0;
        pcm[2 * pcmFrames] = v;
        pcm[2 * pcmFrames + 1] = v;
    }
}

static void playTones() {
    if (haveSpeaker && pcmFrames) echobase.play((const uint8_t *)pcm, pcmFrames * 4);
    pcmFrames = 0;
}

static void soundReady()    { toneAdd(660, 90, 0.5f); toneAdd(0, 40, 0); toneAdd(990, 120, 0.5f); playTones(); }
static void soundPrompt()   { toneAdd(1000, 90, 0.6f); playTones(); }
static void soundApproved() { toneAdd(880, 130, 0.8f); toneAdd(0, 30, 0); toneAdd(1318, 280, 0.8f); playTones(); }
static void soundDeclined() { toneAdd(220, 200, 0.8f); toneAdd(0, 60, 0); toneAdd(196, 340, 0.8f); playTones(); }

// ---------------------------------------------------------------- camera
static bool cameraBegin() {
    pinMode(18, OUTPUT);     // POWER_N: low switches the camera on
    digitalWrite(18, LOW);
    delay(300);

    camera_config_t c = {};
    c.pin_pwdn = -1;
    c.pin_reset = -1;
    c.pin_xclk = 21;
    c.pin_sccb_sda = 12;
    c.pin_sccb_scl = 9;
    c.pin_d7 = 13;
    c.pin_d6 = 11;
    c.pin_d5 = 17;
    c.pin_d4 = 4;
    c.pin_d3 = 48;
    c.pin_d2 = 46;
    c.pin_d1 = 42;
    c.pin_d0 = 3;
    c.pin_vsync = 10;
    c.pin_href = 14;
    c.pin_pclk = 40;
    c.xclk_freq_hz = 20000000;
    c.ledc_timer = LEDC_TIMER_0;
    c.ledc_channel = LEDC_CHANNEL_0;
    c.pixel_format = PIXFORMAT_RGB565;  // the GC0308 has no JPEG output: we make the JPEG here
    c.frame_size = FRAMESIZE_VGA;
    c.jpeg_quality = 12;
    c.fb_count = 2;
    c.grab_mode = CAMERA_GRAB_LATEST;
    c.fb_location = CAMERA_FB_IN_PSRAM;
    esp_err_t err = esp_camera_init(&c);
    if (err != ESP_OK) {
        Serial.printf("camera init failed 0x%x\n", err);
        return false;
    }
    return true;
}

// ---------------------------------------------------------------- server
static void applyReply(const String &body) {
    JsonDocument doc;
    if (deserializeJson(doc, body)) return;
    capture = doc["capture"] | false;
    intervalMs = constrain((int)(doc["interval_ms"] | 1000), 50, 5000);
    bool waiting = doc["waiting"] | false;
    if (waiting && !wasWaiting) soundPrompt();
    wasWaiting = waiting;
    if (!doc["event"].isNull()) {
        long id = doc["event"]["id"] | -1L;
        const char *kind = doc["event"]["kind"] | "";
        if (haveBaseline && id != lastEvent) {
            if (!strcmp(kind, "approved")) soundApproved(); else soundDeclined();
        }
        lastEvent = id;
    }
    haveBaseline = true;  // an event that was already there when we started is not played
}

static bool talk(uint8_t *jpg, size_t len) {
    String url = String(FACEPAY_BASE) + (jpg ? "/api/device/frame" : "/api/device/poll");
    if (!http.begin(tls, url)) return false;
    http.setReuse(true);
    http.setTimeout(8000);
    http.addHeader("X-Device-Token", FACEPAY_TOKEN);
    http.addHeader("X-FW", FW_VERSION);
    http.addHeader("X-RSSI", String(WiFi.RSSI()));
    int code;
    if (jpg) {
        http.addHeader("Content-Type", "image/jpeg");
        code = http.POST(jpg, len);
    } else {
        code = http.GET();
    }
    bool ok = code == 200;
    if (ok) applyReply(http.getString());
    else Serial.printf("server said %d (%s)\n", code, http.errorToString(code).c_str());
    http.end();
    return ok;
}

static void wifiBegin() {
    WiFiManager wm;
    wm.setConnectTimeout(20);
    wm.setConfigPortalTimeout(300);
    wm.setTitle("FacePay camera");
    // No saved network in reach: the device opens its own network "FacePay-Setup" with a setup page.
    if (!wm.autoConnect("FacePay-Setup")) {
        Serial.println("no Wi-Fi, restarting");
        delay(500);
        ESP.restart();
    }
    WiFi.setSleep(false);
    Serial.printf("Wi-Fi ok, %s, %d dBm\n", WiFi.localIP().toString().c_str(), WiFi.RSSI());
}

void setup() {
    Serial.begin(115200);
    delay(300);
    Serial.printf("FacePay camera %s, PSRAM %u bytes\n", FW_VERSION, ESP.getPsramSize());

    pcm = (int16_t *)ps_malloc(PCM_MAX_FRAMES * 4);
    if (pcm && echobase.init(SAMPLE_RATE, 38 /*SDA*/, 39 /*SCL*/, 7 /*DIN*/, 6 /*WS*/, 5 /*DOUT*/, 8 /*BCK*/, Wire)) {
        echobase.setSpeakerVolume(75);
        echobase.setMute(false);
        haveSpeaker = true;
    } else {
        Serial.println("no Echo Base found: running without sound");
    }

    haveCamera = cameraBegin();
    wifiBegin();
    tls.setCACert(FACEPAY_CA);
    soundReady();
}

void loop() {
    if (WiFi.status() != WL_CONNECTED) {
        WiFi.reconnect();
        for (int i = 0; i < 40 && WiFi.status() != WL_CONNECTED; i++) delay(250);
        if (WiFi.status() != WL_CONNECTED) { if (++failures > 8) ESP.restart(); return; }
    }

    bool ok;
    if (capture && haveCamera) {
        camera_fb_t *fb = esp_camera_fb_get();
        uint8_t *jpg = nullptr;
        size_t len = 0;
        bool made = fb && frame2jpg(fb, 80, &jpg, &len);
        if (fb) esp_camera_fb_return(fb);
        ok = made ? talk(jpg, len) : talk(nullptr, 0);
        if (jpg) free(jpg);
    } else {
        ok = talk(nullptr, 0);
    }

    if (ok) {
        failures = 0;
    } else if (++failures > 30) {
        ESP.restart();  // about a minute without the server: start clean
    }
    delay(ok ? (capture ? intervalMs : 1000) : 2000);
}
