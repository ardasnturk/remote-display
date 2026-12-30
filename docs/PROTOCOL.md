# Remote Display protocol, version 1

The iPhone or iPad (the *device*) connects to the Mac over TCP. Everything after
the handshake is encrypted. `DisplayProtocol.version` is 1.

## Finding the Mac

* The Mac listens on port 47900, or the next free port up to 47919.
* It advertises Bonjour `_remotedisplay._tcp` with TXT `id=<macId>` and `v=1`.
  `macId` is the first bytes of SHA-256 of the Mac's public key (`KeyFingerprint.identifier`).
* Automatic tries local addresses and Bonjour first. Tailscale addresses
  follow after 1.5 seconds. Attempts within each group start 120 ms apart.
  The first ready TCP connection wins. A chosen route excludes the other group.

## Framing

Every frame on the TCP stream is `length (UInt32, big-endian) ‖ type (1 byte) ‖ body`.
A frame is at most 16 MiB.

| type | body |
|---|---|
| `0x01` | Noise handshake message 1 (device → Mac) |
| `0x02` | Noise handshake message 2 (Mac → device) |
| `0x03` | `counter (UInt64, big-endian) ‖ ChaCha20-Poly1305 ciphertext` |

Counters start at 0 in each direction and go up by one. A frame with any other
counter, or one that fails to decrypt, closes the connection.

## Handshake

`Noise_IK_25519_ChaChaPoly_SHA256`, prologue `Remote Display handshake v1`.
The device is the initiator and knows the Mac's static key from pairing.

Message 1 carries a JSON `ClientHello`:

```json
{ "protocolVersion": 1, "mode": "pair" | "connect", "pairingToken": "…", "deviceName": "Arda's iPad",
  "platform": "iPadOS", "appVersion": "0.1.0", "timestamp": "2026-12-11T09:00:00Z" }
```

* `pair` needs the one-time token from the pairing code; the Mac then saves the
  device's static key.
* `connect` needs a static key the Mac has saved.
* The clocks may differ by at most 300 seconds.
* `platform` is `iOS`, `iPadOS` or `macOS` (a Mac using another Mac).

Message 2 carries a JSON `ServerHello`: `{ "protocolVersion", "accepted", "macName", "macId",
"serverTime", "supportsVideoChannel"?, "error"? }`. When `accepted` is false, `error` says why and the Mac closes
the connection.

### Optional video connection

When the Mac advertises `supportsVideoChannel: true`, the viewer can open another
TCP connection to the same endpoint before requesting a stream. This connection
uses its own handshake and counters. Its `connect` hello includes `videoSession`,
the base64 handshake hash of the active control connection. The host matches
both the authenticated device key and the hash. The video connection cannot
execute control messages.

The Mac sends normal video packets on this connection. In the reverse direction
each encrypted frame contains only a UTF-8 JSON receipt with `streamId` and the
original `timestamp`. Delivery time uses the Mac's monotonic clock. The control
connection stays available for input and requests. If the video connection
fails or receipts stop for three seconds with frames outstanding, the Mac sends
a new keyframe and continues on the control connection. Older peers use one
connection throughout.

## Pairing code

`remotedisplay://pair?d=<base64url(JSON)>`:

```json
{ "v": 1, "name": "Arda's MacBook Pro", "pk": "<X25519 public key, base64url>",
  "lan": ["192.168.1.20"], "ts": ["100.101.102.103"], "dns": "mac.tailnet.ts.net",
  "port": 47900, "token": "<one-time, base64url>", "exp": 1765443900 }
```

The token is valid until `exp` (five minutes) and works once.
A Mac reads the same link pasted into its pair sheet or opened as a URL; it refuses
a link whose key is its own.

## Messages

Except for video receipts, each decrypted frame starts with a kind byte:

* `0x01`: a control message, UTF-8 JSON
* `0x02`: a video packet

### Control messages

```json
{ "type": "openStream", "id": 7, "payload": { … } }
```

A message with `id` expects one answer, which carries the same number as `re`:
the result message, `ok`, or `error` (`{ "code", "message" }`). Messages without
`id` get no answer.

Device → Mac:

| type | payload | answer |
|---|---|---|
| `listWindows` | | `windows` `{ windows: [MacWindow], displays: [MacDisplay] }` |
| `listApps` | | `apps` `[MacApp]` |
| `thumbnail` | `{ windowId, maxPixels }` | `thumbnail` `{ windowId, jpeg }` |
| `appIcon` | `{ bundleId }` | `appIcon` `{ bundleId, png }` |
| `openStream` | `StreamRequest` | `streamStarted` `StreamInfo` |
| `updateStream` | `StreamUpdate` | `streamUpdated` `StreamInfo` |
| `closeStream` | `{ streamId }` | `ok` |
| `requestKeyframe` | `{ streamId }` | |
| `focus` | `{ windowId }` | `ok` |
| `launchApp` | `{ bundleId }` | `ok` |
| `pointer` | `{ streamId, action: move\|down\|up\|drag, button: left\|right, x, y, clickCount, modifiers }` | |
| `scroll` | `{ streamId, x, y, dx, dy, phase, momentum }` (points; phase and momentum follow the trackpad's gesture phases) | |
| `key` | `{ keyCode, down, modifiers }` (Mac virtual key codes) | |
| `text` | `{ value }` | |
| `clipboard` | `{ value }` | |
| `ping` | `{ value }` | `pong` |
| `system` | `{ value: lock\|sleep }`, only when `status.actions` lists it | `ok` |
| `unlock` | `{ value: password }`, only when `status.locked` is present. The Mac types it only while it is at its lock screen, once, and doesn't keep it | `ok` once the Mac is unlocked, or `error` with `unlockFailed` |
| `load` | none, only when `status.reportsLoad` is true. The Mac measures only when asked | `load` with `{ cpu, memory, received, sent }`: shares `0…1` and bytes per second |

Pointer and scroll positions are `0…1` inside the streamed picture. The Mac
works out the screen point from the window's current frame.

`StreamRequest` is `{ target: { kind: "window"|"display", id }, viewWidth,
viewHeight, scale, fit, fps, quality }`; the view size is in points. With `fit`
the Mac resizes the window to the view's shape. `quality` is `automatic`,
`high`, `balanced` or `saver`.

Mac → device, without being asked:

| type | payload |
|---|---|
| `status` | `{ macName, version, screenRecording, accessibility, model?, health?, actions?, locked?, reportsLoad? }`, after the handshake and when any of it changes; `health` is `{ battery?, onPower?, freeDisk? }` (percent, bytes); `actions` lists the `system` actions the Mac takes; `locked` says whether the Mac is at its lock screen; `model` is the product name, e.g. "Mac mini (2024)" |
| `windowsChanged` | windows opened, closed or moved; ask again |
| `clipboard` | `{ value }`, when the Mac's clipboard changes |
| `streamEnded` | `{ streamId, reason: closed\|windowClosed\|failed, message? }` |

Error codes: `unauthorized`, `protocolMismatch`, `clockSkew`, `invalidRequest`,
`pairingTokenInvalid`, `deviceRevoked`, `notFound`, `screenRecordingRequired`,
`accessibilityRequired`, `captureFailed`, `internal`. The message is English;
apps show their own text for the codes they know.

### Video packets

```
streamId (UInt32) ‖ codec (1: 0 = H.264, 1 = HEVC) ‖ flags (1) ‖ timestamp (Int64, µs)
‖ [count (1) ‖ (length (UInt16) ‖ parameter set) × count]   if flags & 2
‖ access unit, AVCC (4-byte NAL lengths)
```

`flags & 1` marks a keyframe. Keyframes carry the SPS and PPS. All integers are
big-endian. The device shows each frame as soon as it decodes it.

The Mac keeps only the newest waiting image before encoding. It skips capture
frames when the socket backlog exceeds about 50 ms of target bitrate (minimum
16 KiB) or too many frames await receipts. Persistent congestion or encoder
overload reduces resolution first and then frame rate. Stable motion allows
gradual recovery. Concurrent streams share a session budget.
