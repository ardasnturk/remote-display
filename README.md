<p align="center"><img src="docs/icon.png" width="128" height="128" alt="Remote Display icon"></p>

<h1 align="center">Remote Display</h1>

<p align="center">Your Mac's windows on your iPhone and iPad, one window at a time, sized to the screen you're holding.</p>

<p align="center"><a href="https://remote-display.ardasnturk.com">Website</a> · <a href="README.tr.md">Türkçe</a></p>

Screen sharing sends the whole desktop, so on an iPhone or iPad you squint at a
tiny Mac. Remote Display sends one window. It resizes that window on the Mac to
fit your device, so text stays readable and there are no black bars. You switch
between windows the way you switch between apps.

Remote Display is free and open source. There is no account and no server: your
devices talk to your Mac directly, end-to-end encrypted, on your local network or
through Tailscale.

## Features

**See every window**
* An overview of the Mac's open windows as live thumbnails, with search
* The Mac's displays, and its apps: tap one to open it on the Mac

**Use it like the Mac**
* Touch: tap to click, two-finger tap for right click, scroll with momentum, long-press and move to drag
* Trackpad and mouse on iPad, with the pointer
* A hardware keyboard with every shortcut, or the software keyboard
* An edit bar with Undo, Cut, Copy, Paste, Select All, Esc, Tab, the arrows and sticky ⌘ ⌥ ⌃ ⇧
* The clipboard works both ways

**Switch like apps**
* ⌘1 to ⌘9 jump to a window, ⌃Tab and ⌃⇧Tab go to the next and previous one
* On iPad, each Mac window can be an iPad window of its own, next to your iPad apps

**A sharp picture**
* Hardware H.264 at up to 60 fps, with the bitrate following your network
* When a window stops changing, it is sent once more at full quality
* Automatic, High, Balanced and Data Saver

## Install

**Mac.** Download the DMG from the [latest release](https://github.com/ardasnturk/remote-display/releases/latest), or use Homebrew:

```sh
brew tap ardasnturk/remote-display https://github.com/ardasnturk/remote-display
brew install --cask remote-display
```

Remote Display for Mac needs macOS 15 or newer. It lives in the menu bar.

**iPhone and iPad.** Remote Display is on TestFlight; the link is on the
[website](https://remote-display.ardasnturk.com). It needs iOS or iPadOS 18 or newer.

## Setup

1. Open Remote Display on the Mac and allow the two permissions it asks for:
   * **Screen Recording,** so it can show your windows
   * **Accessibility,** so your taps and keys reach the Mac
2. Choose **Pair iPhone or iPad…** in its menu. A QR code appears.
3. Open Remote Display on the iPhone or iPad and scan the code.

The code is valid for five minutes and works once. After pairing, the device
finds the Mac by itself.

## Remote Code

[Remote Code](https://github.com/ardasnturk/remote-code) controls coding agents on
your Mac from your phone. Add Remote Display from its Extensions screen and it
becomes a Display tab there. Remote Code pairs it through its own encrypted
connection, so there is no QR code to scan. Remote Code opens the Mac app when
needed, because macOS grants Screen Recording and Accessibility to the app.

## Privacy and security

* Devices pair once with a one-time token. After that, the Mac accepts only the keys it paired with.
* Every connection uses the Noise protocol (`Noise_IK_25519_ChaChaPoly_SHA256`); the Mac's key comes from the QR code, so nobody in between can pretend to be your Mac.
* Keys stay in the Keychain on each device.
* No analytics, no account, no server. The Mac app checks GitHub for updates, and that's the only request it makes on its own.

The details are in [docs/PROTOCOL.md](docs/PROTOCOL.md). Please report
vulnerabilities as described in [SECURITY.md](SECURITY.md).

## Building from source

```sh
brew install xcodegen
xcodegen generate
open RemoteDisplay.xcodeproj
```

The Swift package at the root holds everything except the two app shells:

| Target | Platform | What it does |
|---|---|---|
| `RemoteDisplayKit` | both | Noise IK, pairing, framed TCP, messages, video packets, key map |
| `RemoteDisplayHost` | macOS | windows, capture, encoder, input, clipboard, server, the hub for Remote Code |
| `RemoteDisplayClient` | iOS | connection model, decoder, overview, stream view, edit bar |

Tests: `swift test`. With the Mac app running, `scripts/live-test.sh` pairs with
it and streams a window for two seconds. Translations live in
`scripts/l10n/source.py`; see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE).
