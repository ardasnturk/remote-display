# Changelog

All notable changes to Remote Display are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [0.5.0] — 2026-12-30

### Changed
- Video and controls use separate encrypted connections when both devices run 0.5.0. Video can continue over the original connection if the second one drops.
- The Mac keeps the newest waiting frame and adapts bitrate, resolution and frame rate to delivery delays, encoder load and the number of open streams.
- Pointer input no longer waits for video encoding or window thumbnails.

### Fixed
- Closing a window or losing a connection stops the associated streams and releases the display wake assertion.
- The viewer tries to reconnect once after an unexpected disconnect with an open stream.
- Local-only mode filters Tailscale addresses supplied as pairing hints.

## [0.4.0] — 2026-12-28

### Added
- How busy a Mac is: processor, memory and network, live with their last moments, in its panel on iPhone and iPad and on its page on the Mac. The Mac measures only while a device shows it. This needs the new Mac app on that Mac.

## [0.3.0] — 2026-12-28

### Added
- Trackpad on iPhone and iPad: a pad under the picture moves the Mac's pointer, for small buttons on a whole screen. In full screen the whole picture is the trackpad. Tap, hold and move, two fingers and pinch click, drag, scroll and zoom.
- Quick Open: type a few letters of a window or app and press Return.
- Unlock a locked Mac from the iPhone or iPad with its password, and with Face ID or Touch ID from then on. The password is saved only on that device and goes only to that Mac. This needs the new Mac app.
- Keep This Mac Awake in the Mac's menu, while it's plugged in.

### Changed
- A Mac doesn't fall asleep on its own while a device is connected, and its screen stays on while it's being shown.

## [0.2.0] — 2026-12-27

### Added
- My Macs shows which Macs can be reached, over the local network or Tailscale and how quickly, and when the others were last seen.
- Each Mac shows its size and year, battery and free disk space. This needs the new Mac app on that Mac.
- Lock Screen and Sleep for a Mac, each after a question. These need the new Mac app too.
- Connection Info over a window or display: the way, delay, data rate and frame rate.
- Four backgrounds: Sky, Dusk, Forest and Graphite.

### Changed
- Connect to a Mac on the Mac opens on the same shelf, and each Mac has a page with its connection, displays and windows.
- A connection no longer waits for addresses that don't answer once another one has.

## [0.1.8] — 2026-12-27

iPhone and iPad only; the Mac app stays at 0.1.7.

### Added
- The iPhone and iPad app opens on My Macs: every paired Mac as a glass card with a drawing of it. A card grows into that Mac's panel, with Whole Screen, Windows and Apps.
- Choose how to reach each Mac: Automatic (the local network first, then Tailscale), only the local network, or only Tailscale.
- The drawing follows the Mac's name for now. The next Mac version tells paired devices its model, so they can draw the right one whatever it's called.

### Changed
- A new look in light and dark: waves behind the Macs and windows, Liquid Glass on iOS 26 and later.
- Pairing, settings and forgetting a Mac moved from the menu in the overview to My Macs. The app no longer connects to the last Mac by itself.

### Fixed
- Choosing another Mac while one was still connecting could end up on the first one.

## [0.1.7] — 2026-12-14

Mac only; the iPhone and iPad app stays at 0.1.6.

### Added
- Use another Mac: one Mac can show and control another Mac's windows and displays, for example a MacBook using a Mac mini. Choose **Connect to a Mac…** in the menu and paste the link from **Copy Link** in the other Mac's pairing window. Each window opens in its own window, with mouse, trackpad and keyboard going to the other Mac.
- The welcome window offers **Only Connect to Another Mac** for a Mac that doesn't share its own screen.

## [0.1.6] — 2026-12-11

### Fixed
- When Remote Display was updated or replaced on the Mac while it was running, macOS stopped letting the old copy see the screen while still reporting Screen Recording as on, so iPhone and iPad showed no windows and no displays. The Mac app now notices when its file is replaced and restarts itself. If macOS still refuses, the Mac menu offers a restart and the iPhone or iPad says what to do instead of showing an empty list.
- "No windows" sits in the list above the apps instead of on top of them.

## [0.1.5] — 2026-12-11

iPhone and iPad only; the Mac app stays at 0.1.4.

### Added
- Try It Without a Mac: a demo with a pretend Mac and six sample windows (code, a poster, a budget, notes, a terminal and photos). Every part of the app works in it: the overview, whole screen, several windows, the hold menu, typing into the notes. Nothing leaves the phone and the demo Mac is never saved. Leave it from the Mac menu at the top of the overview.

## [0.1.4] — 2026-12-11

### Added
- Hold a finger on the picture to open a ring of actions around it: Clicks (right, double and triple click), Edit (copy, paste, cut, select all, undo, redo), Spaces, View (zoom in where you hold, fit, keyboard, full screen) and Windows. Slide onto an action and lift, or lift and tap. Holding and moving right away still drags on the Mac. Each step has its own haptic feedback.
- Several windows at once: Add Window shows up to four windows or displays side by side, stacked on a tall screen. The one touched last takes the keyboard and the title menu; each has its own close button. Replace Window and Close Pane are in the hold menu and the More menu.
- The Mac's desktops and full-screen apps: drag three or four fingers left or right to move between them, or up for Mission Control. The same moves are in the More menu and the full-screen menu.
- A keyboard button at the start of the edit bar shows and hides the keyboard; swiping the bar down hides it too.

### Changed
- The window's name is the screen's title, with the list of windows and displays under it, so it no longer slides under the buttons.

### Fixed
- A second copy of Remote Display on the Mac no longer takes over the file that Remote Code uses to reach it.

## [0.1.3] — 2026-12-11

### Added
- When Accessibility is on in System Settings but macOS still doesn't trust Remote Display, which happens when the switch belongs to an older copy, the setup guide and the menu explain how to remove it and turn it on again, with a button that opens the right settings.

### Fixed
- The note about restarting after Screen Recording is no longer cut short in the menu, and it shows only while Screen Recording is off.

## [0.1.2] — 2026-12-11

### Added
- A setup guide on the Mac's first launch: what Remote Display does and how, the two permissions with their live state, and pairing an iPhone or iPad, with a QR code for the iOS app on TestFlight. When macOS quits and reopens the app after a permission is turned on, the guide comes back where it was. The menu opens it again with Setup Guide….
- A Restart Remote Display button, since macOS turns Screen Recording on only after a restart.
- A first launch on iPhone and iPad that explains the app, how to get the Mac ready, and how to pair, with a button that sends the download link to the Mac.

## [0.1.1] — 2026-12-11

### Added
- The whole screen: the overview starts with each of the Mac's displays, and the window menu lists them too.
- Full screen: hides the bars so the Mac fills the device. Turning an iPhone on its side turns it on; a small button that you can drag anywhere brings the controls back.
- Pinch to zoom, with two fingers to move around; a whole screen keeps enough detail to stay sharp when zoomed.
- With a hardware keyboard connected, the edit bar steps aside.

### Changed
- With the software keyboard up, the picture moves so the place you tapped stays above the keyboard.
- The local network always comes first. Tailscale is tried only when the Mac can't be reached locally, so a Mac on the same network is never reached through Tailscale's relays on the internet.
- One finger scrolls; two fingers zoom.

### Fixed
- The QR scanner's picture turns with the device.
- The Mac's pairing window no longer redraws the QR code every second, and its text is no longer cut short.

## [0.1.0] — 2026-12-11

### Added
- Mac menu bar app: permissions, pairing with a QR code, paired devices, open at login, updates from GitHub.
- iPhone and iPad app: an overview of the Mac's windows, displays and apps, with search.
- One window at a time, resized on the Mac to fit the device, in hardware H.264 at up to 60 fps with automatic quality.
- Touch, trackpad, mouse, hardware and software keyboards, an edit bar with sticky modifiers, and a shared clipboard.
- ⌘1–⌘9 and ⌃Tab to switch windows; on iPad, each Mac window in its own window.
- End-to-end encryption with Noise IK; no account and no server.
- A local hub, so Remote Code can add Remote Display as a tab.
- Ten languages.
