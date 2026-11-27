# Face Payment: Market, MVP Stack and Flow

Research date: 2026-11-27. Not legal advice. Licences were checked from public pages; check each project's own LICENSE file before relying on it.

## 1. Who already does this

| Player | Where | What | Note |
|---|---|---|---|
| Alipay "Smile to Pay" | China | Face payment at POS since 2017 (first in a KFC in Hangzhou) | The most mature deployment at scale |
| PopID | US, Middle East | Pay-by-face at restaurants and stores; J.P. Morgan Payments pilot with US merchants (2024); Visa partnership in the Middle East | Closest Western analogue to MatiaPay |
| Mastercard Biometric Checkout | Several markets | Card-scheme programme setting rules for face/palm checkout | Current status and merchant count not confirmed |
| SmilePay | Azerbaijan | Face payments since 2022, with Mastercard | Small-market example |

Takeaway: the idea is proven, but in the West it runs through card schemes or big acquirers. A partner acquirer is likely needed (see H4 in [hypotheses](hypotheses.md)).

## 2. MVP stack

For the MVP we take the **most accurate open models, including research-only ones**, and swap to commercially licensed models before charging real customers. See [decision 0001](../decisions/0001-research-models-for-mvp.md).

| Step | MVP pick | Runs on | Licence | Commercial swap before launch |
|---|---|---|---|---|
| Face detection + 5-point alignment | **InsightFace SCRFD** (`det_10g` from `buffalo_l`) | Server | Research only | YuNet (OpenCV Zoo, permissive) |
| Face embedding (512-d) | **InsightFace ArcFace** (`w600k_r50` from `buffalo_l`) | Server | Research only | AuraFace v1 (Apache 2.0, a few points less accurate) or a paid InsightFace licence |
| Passive liveness | **Silent-Face-Anti-Spoofing / MiniFAS** (Minivision) | Server | Apache 2.0 (confirm upstream) | Certified liveness vendor, if the acquirer requires ISO/IEC 30107-3 |
| Gesture + face landmarks (live feedback) | **MediaPipe** Gesture Recognizer, Hand Landmarker, Face Landmarker (iOS SDK) | Merchant iPhone | Apache 2.0 SDK (check model bundle terms) | Keep |
| Depth liveness (extra signal) | **TrueDepth front camera** depth map (`AVCaptureDepthDataOutput`) | Merchant iPhone | Apple platform API | Keep |
| Device integrity | **App Attest** (DeviceCheck framework) | Merchant iPhone + server | Apple platform API | Keep |
| ID document reading (enrolment) | **Apple Vision** text recognition for the MRZ / printed fields; **NFCPassportReader** for the chip of e-passports and chip IDs | Customer iPhone | Apple platform API; NFCPassportReader MIT (confirm) | Paid KYC vendor (Onfido, Veriff, Sumsub…) if the regulator or acquirer requires it |
| Template store + 1:N search | **MongoDB `$vectorSearch`** | Atlas, or self-managed Community/Enterprise 8.2+ with `mongot` (GA June 2026) | Server/Atlas terms; `mongot` is SSPL | Keep |

Why this split: the iPhone only does what needs instant on-screen feedback (gesture, face in frame) and what only the device can give (depth map, App Attest). Matching and liveness decisions run on the server, so a model swap means one server deploy, not an App Store release.

### MVP device: the merchant's iPhone instead of a POS terminal

For the MVP the "terminal" is a MatiaPay app on the merchant's own iPhone ([decision 0002](../decisions/0002-iphone-app-as-mvp-terminal.md)). The merchant enters the amount, then turns the phone to the customer, the same way Tap to Pay on iPhone works for cards. An iPad on a stand works with the same app.

| | Merchant iPhone app | Cheap dedicated POS |
|---|---|---|
| Hardware cost for an SME | **Zero**, they already own the phone | Device + shipping + support |
| Camera / liveness | **Better:** TrueDepth gives a depth map, a flat photo or screen has no depth | Plain RGB camera unless we pay for depth |
| Who controls the device | **The merchant**, not us. A dishonest merchant or a jailbroken phone could try to feed a recorded video | We lock it down |
| Rollout | App Store review, updates through the store | We ship firmware |
| Checkout ergonomics | Merchant hands / turns the phone to the customer | Fixed, customer-facing |

What changes because we no longer own the device:
- **The server, not the phone, picks the random gesture** and sends it with a one-time nonce and a short expiry. The phone cannot pre-record an answer to a challenge it hasn't seen.
- **Every request carries an App Attest assertion** over the nonce, proving it comes from our genuine app on a genuine Apple device. No valid assertion → decline.
- **Face ID cannot be used.** It only unlocks the phone for its owner (the merchant), never identifies the customer. We use the TrueDepth camera directly.
- **Merchant fraud controls:** per-merchant daily limits, payout delay for new merchants, and alerts when one merchant has many step-ups or declines.
- **App Store:** face and depth data may be used only for the payment, never for ads or analytics, and must be declared in the app's privacy details.

### MongoDB template store

```js
// collection: face_templates
{
  _id: ObjectId,
  userId: ObjectId,
  embedding: [/* 512 floats, L2-normalised */],
  model: "buffalo_l/w600k_r50",   // templates from different models are NOT comparable
  status: "active",               // active | revoked
  createdAt: ISODate
}

// vector index
{
  fields: [
    { type: "vector", path: "embedding", numDimensions: 512, similarity: "cosine" },
    { type: "filter", path: "model" },
    { type: "filter", path: "status" }
  ]
}

// 1:N search at checkout: take top 2 to check the gap between best and runner-up
db.face_templates.aggregate([
  { $vectorSearch: {
      index: "face_vector",
      path: "embedding",
      queryVector: probe,
      numCandidates: 200,
      limit: 2,
      filter: { model: "buffalo_l/w600k_r50", status: "active" }
  } },
  { $project: { userId: 1, score: { $meta: "vectorSearchScore" } } }
])
```

```js
// collection: identities — one government ID = one account
{
  _id: ObjectId,
  userId: ObjectId,
  idKey: "hex",          // HMAC-SHA256(secret in KMS, country|docType|docNumber), normalised
  country: "MX",
  docType: "passport",   // passport | national_id | ...
  chipVerified: true,    // data signed by the issuing state (NFC passive authentication)
  idPhotoKey: "s3://…",  // ID images in S3, like the selfie
  createdAt: ISODate
}
db.identities.createIndex({ idKey: 1 }, { unique: true })
```

Things to know:
- **Two duplicate checks, each catches what the other misses.** The unique `idKey` stops the same document from opening a second account. The face `$vectorSearch` at enrolment stops one person with two documents (e.g. passport and national ID) from enrolling twice. Same face with a different ID, or same ID with a different face, goes to manual review.
- **`idKey` is an HMAC with a secret key, not a plain hash.** ID numbers are short and guessable, so a plain SHA-256 can be reversed by trying every number. The key lives in KMS; the plain document number is stored only if KYC rules require it, encrypted.
- **Selfie vs ID photo (1:1) proves the person is the document holder.** It uses the same ArcFace model. This also closes the "attacker enrols their face on a victim's account" risk in [compliance](../compliance/biometric-privacy-and-risk.md).
- **Templates are tied to the model, so we keep the enrolment photos in S3.** On a model switch, a batch job reads each photo, computes the new embedding and inserts it with the new `model` value. Checkout keeps filtering on the old `model` until the batch is done, then flips the filter, so there is no downtime. The S3 bucket is private, encrypted with SSE-KMS, and a photo is deleted together with the user's face data. Consent must say that we store the photo, not only the template.
- **`mongot` must read vectors in plain form**, so client-side field encryption cannot cover `embedding`. Protect it with encryption at rest, a private network and tight DB access. Templates sit in their own collection, away from payment data.
- **Thresholds are not universal.** `T_accept`, `T_reject` and the minimum margin between best and runner-up are calibrated on our own camera and lighting (H3), not copied from papers.

## 3. Payment flow, stage by stage

### 3.0 Overview

```mermaid
flowchart LR
    subgraph Once["Once per user"]
        E1[Sign up in app] --> E0[Scan government ID] --> E2[Selfie + liveness, match to ID photo] --> E3[Link payment method] --> E4[(Face template in MongoDB)]
    end
    subgraph Every["Every payment at the till"]
        P1[Cashier enters amount] --> P2[Random gesture prompt]
        P2 --> P3[Capture face + gesture]
        P3 --> P4[Liveness check]
        P4 --> P5[1:N face match]
        P5 --> P6{Decision}
        P6 -->|approve| P7[Charge via acquirer]
        P6 -->|step-up| P8[PIN / phone confirm] --> P7
        P6 -->|decline| P9[Pay another way]
    end
    E4 -. searched by .-> P5
```

### 3.1 Components

```mermaid
flowchart LR
    subgraph POS["Merchant iPhone app"]
        CAM[TrueDepth front camera: RGB + depth] --> MP[MediaPipe: hand + face landmarks, gesture]
        MP --> UI[Screen: amount, gesture prompt, result]
        AA[App Attest key]
    end
    subgraph Backend["MatiaPay backend"]
        API[Payment API]
        DET[SCRFD detect + align]
        LIV[MiniFAS liveness]
        EMB[ArcFace embedding]
        DEC[Decision engine]
    end
    subgraph Data["Data"]
        MDB[(MongoDB: face_templates + $vectorSearch)]
        USR[(Users, payment methods)]
        S3[(S3: enrolment photos + payment evidence, SSE-KMS)]
    end
    APP[Customer app]
    ACQ[JCC payment gateway]

    API -- "challenge: gesture + nonce" --> UI
    MP -- "face frames + depth + gesture result (TLS)" --> API
    AA -- "assertion over nonce" --> API
    API --> DET --> LIV --> EMB --> MDB
    MDB --> DEC
    USR --> DEC
    DEC --> ACQ
    DEC -- "approve / step-up / decline" --> UI
    APP -- enrolment --> API
    API -- "enrolment photo" --> S3
    S3 -. "re-embed on model switch" .-> EMB
    DEC -- "audit evidence frames" --> S3
```

### 3.2 Enrolment

```mermaid
sequenceDiagram
    actor U as User
    participant App as Customer app
    participant API as Backend
    participant M as Models (SCRFD, MiniFAS, ArcFace)
    participant DB as MongoDB
    participant S3 as S3 (photos)

    U->>App: Sign up, give explicit consent (biometrics, ID data, photo storage)
    U->>App: Scan ID: MRZ / printed fields, NFC chip if the document has one
    App->>API: ID data + ID photo (+ chip signature)
    API->>API: Verify chip signature, normalise, idKey = HMAC(country, type, number)
    API->>DB: Find identities by idKey
    alt ID already used by another account
        API-->>App: Reject, flag for review
    end
    U->>App: Take selfie (with active challenge: turn head / blink)
    App->>API: Frames
    API->>M: Detect, liveness, embed selfie and ID photo
    M-->>API: Embeddings (512-d)
    API->>API: 1:1 selfie vs ID photo, score ≥ T_id?
    alt Selfie does not match the ID
        API-->>App: Reject, retry or manual review
    end
    API->>DB: $vectorSearch for an existing face
    alt Face already enrolled on another account
        API-->>App: Reject, flag for review
    else New face and new ID
        API->>S3: Store selfie + ID images (encrypted)
        API->>DB: Insert identity (unique idKey) + template (model, status=active)
        U->>App: Link payment method
        API-->>App: Face pay enabled
    end
```

The ID check and the face check together stop one person from holding two accounts, which would break 1:N matching and enable fraud. Which documents we accept depends on the launch region.

### 3.2a Model switch (re-embedding)

```mermaid
flowchart LR
    A[Deploy new model next to old] --> B[Batch job: read each photo from S3]
    B --> C[Detect + embed with new model]
    C --> D[(Insert template with model = new)]
    D --> E{All active users done?}
    E -- no --> B
    E -- yes --> F[Checkout filter: model = new]
    F --> G[Delete old templates]
```

### 3.3 Payment at the till

```mermaid
sequenceDiagram
    actor C as Merchant
    actor P as Payer
    participant T as Merchant iPhone app
    participant API as Backend
    participant DB as MongoDB
    participant S3 as S3 (evidence)
    participant A as JCC gateway

    C->>T: Enter amount
    T->>API: Start payment (amount)
    API-->>T: Challenge: random gesture (e.g. Victory) + nonce, expires in ~10 s
    C->>P: Turns phone to the payer
    T->>P: Show "Pay 12.50? Show ✌️"
    P->>T: Looks at camera, shows gesture
    T->>T: MediaPipe: gesture correct, hand + face same person, within time window
    T->>API: Face frames + depth + gesture result + nonce + App Attest assertion
    API->>API: Verify assertion and nonce, depth check, MiniFAS liveness, detect, ArcFace embed
    API->>DB: $vectorSearch top 2
    DB-->>API: Candidates + scores
    API->>API: Decision (score, margin, amount)
    alt Approve
        API->>A: register.do + paymentOrderBinding.do (bindingId, tii = F)
        A-->>API: Approved (or 3DS, see JCC doc)
        API-->>T: Paid ✓
    else Step-up
        API-->>T: Ask PIN / phone confirmation
        P->>T: Enter PIN
        T->>API: PIN
        API->>A: register.do + paymentOrderBinding.do (bindingId, tii = F)
        A-->>API: Approved (or 3DS, see JCC doc)
        API-->>T: Paid ✓
    else Decline
        API-->>T: Not recognised, pay another way
    end
    API->>DB: Save payment attempt record (scores, model, nonce, result)
    API->>S3: Save evidence frames (approved / step-up only)
```

### 3.4 Gesture check on the terminal

```mermaid
flowchart TD
    S[Amount shown] --> R[Get challenge from server: random gesture from Thumb_Up, Victory, Open_Palm, Pointing_Up + nonce]
    R --> W[Show prompt, start ~3 s window]
    W --> F{Exactly one face in frame?}
    F -- no --> X[Ask payer to step closer / alone] --> W
    F -- yes --> G{Gesture recognised = prompted?}
    G -- wrong gesture --> FAIL[Abort: show prompt again, max 2 retries]
    G -- yes --> H{Hand belongs to the same person? hand near face, tracked across frames}
    H -- no --> FAIL
    H -- yes --> T{Done within time window?}
    T -- no --> FAIL
    T -- yes --> OK[Send best face frames to backend]
```

Why random, not a fixed secret gesture: a fixed gesture is seen by people in the queue and recorded by CCTV, and a video of it can be replayed. A random prompt cannot be prepared in advance, so it proves both **intent** (the payer wants to pay this amount now) and **active liveness** (a live person reacts).

What it does **not** stop: a real-time deepfake injected into the camera feed can act out gestures. On the merchant's iPhone the defence is App Attest (genuine app on a genuine device), the TrueDepth depth check (an injected video has no matching depth) and merchant limits, not the gesture.

### 3.5 Decision on the backend

```mermaid
flowchart TD
    IN[Frames + depth + gesture result] --> AT{App Attest valid, nonce fresh and unused?}
    AT -- no --> D[Decline]
    AT -- yes --> L{Depth + passive liveness passed?}
    L -- no --> D
    L -- yes --> M[$vectorSearch top 2]
    M --> S{Best score ≥ T_accept and margin to runner-up ≥ M_min?}
    S -- no --> B{Best score ≥ T_reject?}
    B -- no --> D
    B -- yes --> UP[Step-up: PIN / phone confirm]
    S -- yes --> AMT{Amount ≤ face-only limit?}
    AMT -- no --> UP
    AMT -- yes --> OK[Approve, charge via acquirer]
    UP -- passed --> OK
    UP -- failed --> D
```

`T_accept`, `T_reject`, `M_min` and the face-only amount limit are calibrated during the prototype (H3), not guessed.

### 3.6 Audit evidence

Every attempt leaves a record, so a disputed payment ("that wasn't me") or a suspicious merchant can be investigated ([decision 0004](../decisions/0004-store-payment-evidence.md)).

| What | Approved / step-up | Declined | Where |
|---|---|---|---|
| Decision record: amount, merchant, device, App Attest result, nonce, gesture asked/seen, liveness and depth results, top-2 user ids, scores, margin, model, outcome | ✓ | ✓ | MongoDB `payment_attempts` |
| Best face frame + gesture frame (a few JPEGs, not video) | ✓ | ✗ | S3, prefix `evidence/`, SSE-KMS |

- **No frames for declined attempts.** The person may not be our customer at all (a passer-by, a fraud victim in a replayed video) and never consented. The decision record is enough to spot fraud patterns.
- **Retention:** frames are deleted by an S3 lifecycle rule after the dispute window (e.g. 120 days, the longest common card chargeback window — *confirm*); the decision record without images can stay longer.
- **Use is limited to disputes and fraud review.** Frames are never used for matching or model training. Access is limited to the disputes / fraud role and every read is logged.
- **Tamper-proof (optional):** S3 Object Lock in governance mode keeps evidence from being edited, while still letting us delete it when the law requires.

## 4. Before charging real customers

- Swap SCRFD + ArcFace for YuNet + AuraFace, or buy an InsightFace commercial licence (see [decision 0001](../decisions/0001-research-models-for-mvp.md)).
- Ask the acquirer which liveness certification it requires (ISO/IEC 30107-3 test by a lab such as iBeta). The open liveness model has none.
- Pick the launch region and run [`prompts/compliance-research.md`](../../prompts/compliance-research.md). Biometric consent and whether a face counts as an authentication factor depend on it.
- Measure per demographic group (bias row in [compliance](../compliance/biometric-privacy-and-risk.md)).

## 5. Other free options considered

| Option | Why not first choice for the MVP |
|---|---|
| AuraFace v1 (Apache 2.0) | Commercially clean but less accurate (CFP-FP 95.2 vs 98.9 for ArcFace). Planned swap target |
| SFace, YuNet (OpenCV Zoo) | Permissive, but less accurate than SCRFD + ArcFace |
| dlib ResNet / `face_recognition` | Older, 99.38% on LFW, licence of weights unclear |
| DeepFace | A wrapper; each downloaded model has its own licence |
| CompreFace (Exadel) | Ready REST server, but adds a service we don't need next to MongoDB |
| pgvector, FAISS | Replaced by MongoDB `$vectorSearch` |

## Sources

- [J.P. Morgan — in-store biometric payments (PopID)](https://www.jpmorgan.com/insights/payments/merchant-services/in-store-biometric-payments)
- [CNBC — JPMorgan, Mastercard and pay-by-face (2024)](https://www.cnbc.com/2024/05/20/this-may-be-the-year-you-pay-with-your-face-as-biometrics-hit-tipping-point.html)
- [Parola Analytics — facial recognition payment patents](https://parolaanalytics.com/parolanews/facial-recognition-payment-patents/)
- [InsightFace model zoo licence](https://github.com/deepinsight/insightface/blob/e68b8b076fb11e9f75c87244d234385f0f318181/model_zoo/README.md) · [InsightFace commercial licensing](https://www.insightface.ai/solutions/face-recognition-licensing)
- [AuraFace announcement](https://huggingface.co/blog/isidentical/auraface) · [AuraFace model card](https://huggingface.co/fal/AuraFace-v1/blob/main/README.md)
- [ZenTrainer — YuNet + AuraFace pipeline](https://huggingface.co/nynxz/Zentrainer)
- [OpenCV Zoo SFace](https://github.com/opencv/opencv_zoo/blob/main/models/face_recognition_sface) · [FullStackCV face playbook](https://fullstackcv.github.io/playbook/face/)
- [CompreFace on SourceForge](https://www.sourceforge.net/projects/compreface/) · [DeepFace](https://github.com/lasau/deepface)
- [dlib-models](https://github.com/davisking/dlib-models) · [face_recognition](https://github.com/ageitgey/face_recognition)
- [face-antispoof-onnx (MiniFAS)](https://github.com/suriAI/face-antispoof-onnx) · [CelebA-Spoof licence](https://github.com/Davidzhangyuanhan/CelebA-Spoof)
- [MediaPipe Gesture Recognizer](https://developers.google.com/edge/mediapipe/solutions/vision/gesture_recognizer)
- [MongoDB Search and Vector Search GA for Community Edition](https://www.mongodb.com/products/updates/now-ga-mongodb-search-and-vector-search-for-community-edition/) · [MongoDB self-managed search release notes](https://www.mongodb.com/docs/search/self-managed/current/release-notes/)
- [Liveness in 2026: active, passive, injection](https://www.signzy.com/blogs/liveness-detection-deepfake-injection-attacks) · [ROC — deepfake and injection attacks](https://roc.ai/2025/05/13/next-gen-liveness-detection-for-deepfake-and-injection-attacks/) · [iBeta Level 3](https://unidata.pro/blog/ibeta-level-3-new-standards/)
