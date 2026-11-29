# MatiaPay — Demo video

[`matiapay-demo.mp4`](matiapay-demo.mp4) is a 49-second video of the real app for the stage, cut from one iPhone screen recording. No music and no sound: the captions carry it. 1920 × 1080, 30 fps, H.264.

The older [`../promo`](../promo) video is built from the design exports; this one shows the app running.

## Layout

```
demo/
├── README.md           this file
├── render.swift        makes the video: the cut points, the captions and the look are all in it
├── matiapay-demo.mp4   the video
└── footage/            the raw iPhone screen recording (git-ignored)
    └── full-take.mp4   one 67 s take of the whole flow, iPhone 13, 1170 × 2532
```

`footage/` is git-ignored on purpose: the recording shows a real face and a real ID document. Never commit it.

## What it shows

| Time | Scene | On the phone |
|---|---|---|
| 0:00–0:04 | Title | wordmark, "Pay with your face. No card. No phone. No PIN." |
| 0:04–0:18 | 1. Sign up once | welcome → consent → ID scan → selfie → card → "Face pay is ready" |
| 0:18–0:28 | 2. Coffee | the shop types €3.50, turns the phone, the customer shows the sign, Paid |
| 0:28–0:32 | 3. The shop's side | the merchant's transactions, with the rows enlarged beside the phone |
| 0:32–0:39 | 4. Parking | a second payment, €6.00 |
| 0:39–0:44 | 5. Your side | the customer's Payments list with both rows, enlarged beside the phone |
| 0:44–0:49 | End card | wordmark, "Pay with your face." |

The captions and the exact cut points live in `render.swift`, in the `segments` list.

## What is edited, and what is not

- **Both payments run uncut at real speed** from the Charge tap to the Paid screen. The stopwatch beside them is measured on the recording: 3.7 s for the coffee, 2.7 s for the parking. The backend ran locally with the JCC stand-in, so these are the times of this demo set-up, not of a real bank.
- **Enrolment is shortened.** Consent plays at 1.25×, the selfie at 1.4×, and the pauses between screens are cut.
- **The test-card picker is cut.** After "Add card" the recording shows the JCC stand-in's page with three test cards; the video goes straight to "Face pay is ready". No real card and no real money are involved.
- **The ID document is blurred.** In the ID-scan scene everything the camera sees is blurred; only the app's own labels and the outline of the scan box stay sharp.
- **The mode chooser is kept**, briefly, each time the phone switches between the customer's side and the shop's side: it is one app.

## Decisions

- **The name is written ΜάτιαPay in the video only**: title, end card and the mark in the corner. The app, the designs and the docs keep MatiaPay, so the recorded screens show the Latin spelling.
- **Wordmark: Avenir Next Bold**, "Μάτια" in ink `#121416`, "Pay" in accent `#FF5000`. Poppins, the brand font, has no Greek letters; Avenir Next is a macOS system font and has them up to Bold. The captions are in Poppins.
- **No shop names in the customer's list.** The backend does not send a merchant name yet, so both rows read "Payment"; the caption names the coffee and the parking.

## Rendering it again

It needs only macOS and the Xcode command line tools, about 40 seconds:

```
swiftc -O design/demo/render.swift -o /tmp/matiapay-demo-render
/tmp/matiapay-demo-render design/demo/footage/full-take.mp4 design/fonts design/demo/matiapay-demo.mp4
```

To look at single frames instead of rendering everything, give a folder and the seconds:

```
/tmp/matiapay-demo-render design/demo/footage/full-take.mp4 design/fonts /tmp 9.2,25.5,42.5
```

The render stops if the video would run over one minute.

## Recording a new take

The cut points in `render.swift` are seconds of `full-take.mp4`. A new recording needs new cut points, the two stopwatch times, and a check that the ID-scan blur still covers the document.

- Start from empty data so both lists show only the two payments: `task down`, then `task up:phone`. **This deletes all local data**, the current enrolment included.
- Do Not Disturb on, so no notification lands in the take.
- Use the test card that pays (4111…1111).
- Good light on the face, plain background.
