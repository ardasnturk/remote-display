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
* Every paired Mac on one shelf, reached over the local network or Tailscale as you choose
* See at a glance which Macs can be reached, their battery and free disk space; lock one, put it to sleep, or unlock it with Face ID or Touch ID
* Keep a Mac awake while it's plugged in, so it can always be reached
* An overview of the Mac's open windows as live thumbnails, with search
* The Mac's displays, and its apps: tap one to open it on the Mac

**Use it like the Mac**
* Touch: tap to click, two-finger tap for right click, scroll with momentum, long-press and move to drag
* A trackpad under the picture for small buttons; in full screen the whole picture is the trackpad
* Trackpad and mouse on iPad, with the pointer
* A hardware keyboard with every shortcut, or the software keyboard
* An edit bar with Undo, Cut, Copy, Paste, Select All, Esc, Tab, the arrows and sticky ⌘ ⌥ ⌃ ⇧
* The clipboard works both ways

**Switch like apps**
* Quick Open: type a few letters of a window or app
* See how busy a Mac is: processor, memory and network, live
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

**iPhone and iPad.** Join the [TestFlight beta](https://testflight.apple.com/join/F4h9AK37).
It needs iOS or iPadOS 18 or newer.

## Setup

1. Open Remote Display on the Mac and allow the two permissions it asks for:
   * **Screen Recording,** so it can show your windows
   * **Accessibility,** so your taps and keys reach the Mac
2. Choose **Pair iPhone or iPad…** in its menu. A QR code appears.
3. Open Remote Display on the iPhone or iPad and scan the code.

The code is valid for five minutes and works once. After pairing, the device
finds the Mac by itself.

## Use another Mac

One Mac can show and control another Mac's windows, for example a MacBook using
a Mac mini. Both run the same Remote Display app.

1. On the Mac you want to use (the Mac mini), choose **Pair iPhone or iPad…**
   and click **Copy Link**.
2. On the Mac you sit at (the MacBook), choose **Connect to a Mac…**, then
   **Pair a Mac…**, and paste the link. With Universal Clipboard the link is
   already filled in.
3. Pick a window or display. Each opens in a window of its own; resizing it
   resizes the window on the other Mac.

Mouse, trackpad and keyboard go to the other Mac, ⌘ shortcuts included. ⌘Tab,
⌘Space and Mission Control stay on the Mac you sit at. A Mac that only connects
to other Macs needs neither permission: choose **Only Connect to Another Mac**
in the welcome window.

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
