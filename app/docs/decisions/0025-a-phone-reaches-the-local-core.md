# 0025: A real iPhone reaches the core on the developer's Mac over the local network

- **Status:** accepted
- **Date:** 2026-11-29
- **Deciders:** product owner

## Context

Nothing is deployed ([0024](0024-everything-runs-locally.md)), and the app is tested by hand on a real iPhone against the local backend and the local MongoDB ([0023](0023-local-databases-for-local-runs.md)): the camera screens cannot be tried anywhere else. Both local setups listened on loopback only, because the static tokens are the only check ([0015](0015-merchant-rpcs-before-sign-in-and-acquirer.md), [0018](0018-customer-rpcs-before-sign-in-and-s3.md)). 0024 left opening them to the network for the day a phone is first used.

## Options considered

1. Publish the core's port on every address, always.
2. Keep loopback as the default and open the port only when asked.
3. A tunnel with TLS in front of the core.

## Decision

Option 2. `docker-compose.yml` stays loopback only. `task up:phone` adds `docker-compose.phone.yml`, which publishes the core on every address of the Mac, and reads the ID key secret from `app/backend/core/.env`, as `task core:run` does. The face service and MongoDB stay on loopback.

The app gets the Mac's address, port 8080, no TLS and the two local-run tokens from the git-ignored `app/mobile/iOS/Config/Local.xcconfig`. `Info.plist` has `NSLocalNetworkUsageDescription`: iOS asks for the local network once.

Docker publishes the port, not a binary of `go run`: the macOS firewall asks about every new unsigned binary that listens, and Docker is already allowed.

## Consequences

- While `task up:phone` runs, anyone on the same network who knows a token can call the core: faces, ID data and payments of the local database. Use it on a network you trust and stop it with `task down`. `task up` and `task core:run` are loopback as before.
- The traffic between the phone and the Mac is not encrypted: face frames and the ID photo cross the Wi-Fi in the clear.
- `task down` drops the local data: the MongoDB of Compose has no volume (0023). The next run starts with nobody enrolled.
- The phone and the Mac must be on the same network, and that network must let devices talk to each other.
- The app is signed with the developer's own team from `Local.xcconfig`; with a free team an installed build works for 7 days.
- JCC's sandbox does not store cards ([0018](0018-customer-rpcs-before-sign-in-and-s3.md)), so the same file points the core at a stand-in for JCC: [0026](0026-jcc-stand-in-for-local-runs.md).
