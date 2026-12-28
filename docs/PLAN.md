# Remote Display — plan

Remote Display shows the windows of your Mac on your iPhone and iPad and lets you
use them there: tap, scroll, drag, type and switch between apps. It is free and
open source, works on its own, and is also a plugin of
[Remote Code](https://github.com/ardasnturk/remote-code), where it becomes a tab.

## What 0.1 does

| Area | 0.1 |
|---|---|
| Streaming | One stream per Mac window (ScreenCaptureKit) or the whole display; H.264 in hardware (VideoToolbox), low-latency rate control, up to 60 fps |
| Picture quality | Automatic: the bitrate follows the connection (up to 40 Mbps); a window that stops changing is sent once more in full detail |
| Fit to window | The Mac window is resized to the iPhone screen or the iPad window (Accessibility) |
| Overview | Every window and app on the Mac, with thumbnails and search; apps that aren't running can be opened |
| Switching | ⌘1…⌘9 jump to the first nine windows, ⌃Tab / ⌃⇧Tab go to the next and previous one |
| Touch | Tap to click, two-finger tap for right click, drag to scroll with momentum, long press and move to drag |
| Trackpad and mouse on iPad | Pointer moves the Mac pointer, clicks, right click, scrolling |
| Keyboard | Hardware keyboards with every shortcut; the software keyboard types text |
| Edit bar | Undo, Cut, Copy, Paste, Select All, arrow keys, and sticky ⌘ ⌥ ⌃ ⇧ for the next key or click |
| Trackpad | A pad under the picture (or the whole picture in full screen) moves the Mac's pointer; slow is fine, fast goes far |
| Quick Open | Type a few letters of a window or app |
| Unlock | The Mac's password, saved behind Face ID or Touch ID, typed by the Mac app at the lock screen only |
| Staying awake | While a device is connected; always while plugged in, if chosen in the menu |
| How busy a Mac is | Processor, memory and network once a second, asked for only while its panel shows |
| Clipboard | Text goes both ways |
| iPad windows | Each Mac window can be its own iPad window, side by side with iPad apps |
| Pairing | QR code (Noise IK, like Remote Code); no account, no server |
| Remote Code | A Display tab on the phone; pairing goes through Remote Code's encrypted channel, so it needs no QR code |

Later: the Mac's sound, Shortcuts / Spotlight actions to open a Mac app,
HEVC, a UDP/QUIC transport.

## Architecture

```
remote-display/
  Package.swift                 Swift package at the root, so Remote Code can depend on it by URL
  Sources/RemoteDisplayKit      both platforms: Noise IK, pairing, framed TCP transport, messages, video packets, key map
  Sources/RemoteDisplayHost     macOS: windows, capture, encoder, input, clipboard, stream server, hub for Remote Code
  Sources/RemoteDisplayClient   iOS: connection model, decoder layer, Overview, stream view, edit bar
  RemoteDisplayMac              menu bar app (LSUIElement): permissions, pairing window, devices, options
  RemoteDisplayiOS              iPhone and iPad app: Macs, QR scanner, settings, one scene per Mac window
  RemoteDisplayShared           compiled into both apps: Mac drawings, cards, themes, quick actions
  site/                         remote-display.ardasnturk.com (GitHub Pages)
```

### Wire protocol

TCP (LAN or Tailscale), port 47900 (or the next free one up to 47919),
Bonjour `_remotedisplay._tcp`. Every frame is `length (4 bytes, big-endian) ‖
type ‖ body`; types `0x01` / `0x02` carry Noise IK
(`Noise_IK_25519_ChaChaPoly_SHA256`, prologue `Remote Display handshake v1`),
`0x03` carries `counter (8) ‖ ChaCha20-Poly1305`. The plaintext starts with a
kind byte: `0x01` a JSON control message, `0x02` a video packet. See
[PROTOCOL.md](PROTOCOL.md).

### Pairing

* **On its own:** the Mac shows `remotedisplay://pair?d=…` as a QR code (Mac key,
  addresses, port, a one-time token valid for five minutes). The phone scans it.
* **In Remote Code:** the phone asks the Mac through Remote Code's plugin channel
  (`POST /v1/pair` on Remote Display's local hub); the answer is the same
  payload, so no QR code is needed.

### Remote Code plugin

The hub listens on `127.0.0.1` only, with a token in
`~/Library/Application Support/RemoteDisplay/control.json` (mode 0600), like
MRRadar and FunnelRadar. Unlike them, Remote Code opens the **app** when the hub
isn't running, because macOS grants Screen Recording and Accessibility to the
app, not to a helper started by Remote Code.

## Steps

1. RemoteDisplayKit with tests (Noise vectors, framing, pairing, packets, key map)
2. Mac host: windows, capture → encoder → stream, input, clipboard, hub; the menu bar app
3. iOS client: decoder, Overview, stream view, gestures, keyboard, edit bar; the app
4. README, site, Homebrew cask, release scripts; the public repo
5. Remote Code: `AppHubPlugin`, the Extensions entry, the Display tab; Remote Code 1.9.0
6. Releases: notarized DMGs and draft GitHub releases, TestFlight builds of both iOS apps
