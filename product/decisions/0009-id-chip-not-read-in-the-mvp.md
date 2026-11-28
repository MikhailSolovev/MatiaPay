# 0009: The ID document's chip is not read in the MVP

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

[Decision 0003](0003-government-id-at-enrolment.md) had the customer app read the NFC chip of a document that has one, and the enrolment contract carried the chip's data for the server to check the issuing state's signature. That check needs the public certificates of the issuing states. We do not have them, and we do not know yet how to build the check, so the backend took the data and ignored it.

## Options considered

1. Keep the chip data in the contract and go on ignoring it.
2. Remove it until we can check it.
3. Read the chip and use its data and photo without checking the signature.

## Decision

Option 2. Enrolment reads the machine-readable zone and the photo page only. `ChipData` is gone from the contract, and the chip step is not part of the customer app or its design.

Option 3 was built and taken out the same day. Unchecked, the chip is only a better scanner: it proves nothing about the document, and a forger skips it and enrols from a photo.

## Consequences

- One step less in enrolment, which should help completion (H1).
- **A document is trusted on its zone and photo alone.** A forged or altered document passes if the check digits of its zone are right. The selfie match to the ID photo and the two duplicate checks stay.
- [Compliance](../compliance/biometric-privacy-and-risk.md): "account takeover at enrolment" has lost the chip check as a mitigation.
- A regulator or the acquirer may ask for a chip check or a certified document check; decision 0003 already expects a paid KYC vendor for that.
- To check when we come back to it: the issuing states' certificates are collected in ICAO's Public Key Directory and in national master lists, which is where the public keys would come from.
