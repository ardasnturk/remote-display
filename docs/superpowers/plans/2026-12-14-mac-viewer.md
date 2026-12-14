# Mac Viewer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let one Mac show and control another Mac's windows (for example, a MacBook using a Mac mini) with the same Remote Display Mac app that already shares windows.

**Architecture:** The protocol, pairing, encryption and `DisplayClient` in `RemoteDisplayKit` already build for macOS. The viewer model (`DisplayModel`, `StreamController`, `VideoRenderer`) in `RemoteDisplayClient` is iOS-only only because of a few UIKit calls. Those get a small platform shim, so the model builds on both platforms. The Mac app gains its own native screens on top: a viewer window that lists the remote Mac's windows and displays, and one stream window per remote window, which take mouse, trackpad and keyboard input through AppKit. The touch screens (`Screens.swift`, `StreamView.swift`, `HoldMenu.swift`, demo) stay iOS-only.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI + AppKit (macOS 15), AVFoundation (`AVSampleBufferDisplayLayer`), Network, XcodeGen, Swift Testing / XCTest (follow whichever `Tests/RemoteDisplayKitTests` uses).

**Spec:** No separate spec. The decisions below are the spec; they come from the conversation of 2026-12-14 (the user wants to connect from a MacBook to a Mac mini that runs Remote Display; the "proper" native viewer was chosen over the "Designed for iPad" switch).

## Decisions

1. **One app.** The viewer lives in the existing `RemoteDisplayMac` app (same DMG, cask and updater). There is no second Mac app.
2. **The host keeps running.** On a Mac that only views, the host listener still starts, but nothing asks for Screen Recording or Accessibility. The welcome window offers "Only connect to another Mac", which skips the permission pages.
3. **Its own identity.** The viewer uses keychain service `com.ardasenturk.RemoteDisplay.viewer` and defaults key `remoteDisplay.viewer.macs`. It never uses the host's identity (`com.ardasenturk.RemoteDisplay`) or the iOS one (`com.ardasenturk.RemoteDisplay.device`).
4. **Pairing by link.** A Mac has no camera flow for QR codes. The host's pairing window gets a **Copy Link** button for the same `remotedisplay://pair?d=…` URL the QR code holds. The viewer accepts that link pasted into a field (Universal Clipboard carries it between the user's Macs). It also accepts the link opened as a URL: the Mac app registers the `remotedisplay` scheme.
5. **Never pair with itself.** A link whose `macId` equals this Mac's own host ID is refused, unless the app was launched with `--allow-own-mac` in a Debug build (needed to test on one Mac).
6. **The device platform is `"macOS"`.** The device name comes from `Host.current().localizedName`. The host's device list shows `laptopcomputer` for it.
7. **All keys go to the remote Mac.** While a stream window's view is first responder, every key goes to the remote Mac, ⌘ shortcuts included (`performKeyEquivalent` returns true). Because AppKit sends no keyUp for ⌘ combinations, a key equivalent is sent as down and up together. Shortcuts macOS keeps for itself (⌘Tab, ⌘Space, Mission Control) stay on the local Mac. ⌘V first sends the local clipboard (the existing `DisplayModel.paste()`).
8. **The remote cursor.** The stream already draws the remote cursor (`showsCursor = true` in `Stream.swift`), so the local cursor is invisible over the picture and visible over the letterbox bars.
9. **Windows follow the viewer.** `fitWindows` stays on by default: resizing a stream window resizes the remote window, as on the iPad.
10. **Dock icon.** The app is `LSUIElement`. While any viewer or stream window is open, the activation policy is `.regular` (Dock, ⌘Tab); when the last one closes, it goes back to `.accessory`.
11. **Out of scope:** apps list and launching apps, the demo Mac, pinch zoom, hold menu, sticky modifiers UI, Remote Code embedding on the Mac, and releasing (the release stays the user's call).

## Global Constraints

- iOS 18 / macOS 15 deployment targets, Swift 6 language mode, `SWIFT_STRICT_CONCURRENCY: complete`.
- No new dependencies.
- The public API that Remote Code uses on iOS must not change: `DisplayModel`, `PairingStore`, `StreamController` and `DisplayPreferences` keep their names and signatures; `thumbnails`/`icons` stay `UIImage` on iOS (through a typealias).
- Every user-facing string goes through `scripts/l10n/source.py` with all 9 languages, then `python3 scripts/l10n/source.py && python3 scripts/l10n.py`; `python3 scripts/l10n.py --check` must pass.
- Code, comments, commits and docs in English; commit trailer `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Don't push or release without the user's go-ahead.
- Build checks: `swift test` (macOS); `xcodegen generate`; `xcodebuild -scheme RemoteDisplayMac -destination 'platform=macOS' build`; `xcodebuild -scheme RemoteDisplayiOS -destination 'generic/platform=iOS Simulator' build`.

## Review Focus

1. **Stuck keys or buttons on the remote Mac:** a ⌘ shortcut, or a drag released outside the picture, must never leave a key or button held down there. Pinned in Task 2 (key-equivalent pair) and Task 4 (`.up` uses the nearest point).
2. **Moving a stream window between a Retina and a non-Retina screen:** the stream must follow the new scale (`viewDidChangeBackingProperties` → `viewSizeChanged`). Pinned in Task 4's manual check.
3. **Pairing a Mac with itself:** this would open a feedback loop. Pinned in Task 3's tests.
4. **The remote Mac asleep, unreachable or having removed this Mac:** the viewer shows the existing messages, and a stream window shows its ended state with Reconnect. Pinned in Task 5's manual check.
5. **The iPhone/iPad app and Remote Code still building and behaving the same:** pinned in Task 1 (iOS build, unchanged public API) and Task 6 (simulator run).

---

### Task 1: Viewer core builds on macOS

**Files:**
- Create: `Sources/RemoteDisplayClient/Platform.swift`
- Create: `Sources/RemoteDisplayClient/StreamGeometry.swift`
- Modify: `Sources/RemoteDisplayClient/Model.swift`, `Sources/RemoteDisplayClient/StreamController.swift`, `Sources/RemoteDisplayClient/StreamView.swift` (use `StreamGeometry`), `Package.swift`
- Test: `Tests/RemoteDisplayClientTests/StreamGeometryTests.swift`

**Interfaces:**
- Produces:
  - `public typealias PlatformImage = UIImage` (iOS) or `NSImage` (macOS), in `Platform.swift`
  - `enum SystemClipboard { static var string: String? { get set } }`
  - `DisplayModel.defaultDevice(appVersion:)`, which on macOS returns `DeviceInfo(name: Host.current().localizedName ?? "Mac", platform: "macOS", appVersion:)`
  - `enum StreamGeometry`:
    - `static func fittedRect(videoSize: CGSize, in bounds: CGRect) -> CGRect` (same result as `AVMakeRect`)
    - `static func normalized(_ point: CGPoint, in videoRect: CGRect) -> (Double, Double)?` (the existing ±0.02 tolerance, clamped to 0…1)
    - `static func nearest(_ point: CGPoint, in videoRect: CGRect) -> (Double, Double)?`
    - `static func macPointsPerViewPoint(macWidth: Double?, videoRect: CGRect) -> Double`
  - `StreamController.infoChanged: (@MainActor () -> Void)?` (`@ObservationIgnored`), called from `info`'s `didSet`. `view: StreamUIView?` stays, under `#if os(iOS)`.
  - Made `public` because the Mac app is another module: `StreamGeometry`, `PlatformImage`, `SystemClipboard`, `StreamController.streamId`, `StreamController.viewSizeChanged(_:scale:)`, `DisplayModel.send(_:)`, and a new `public var videoLayer: CALayer { renderer.layer }` on `StreamController`.

- [ ] **Step 1: Add the `RemoteDisplayClientTests` test target in `Package.swift` (depends on `RemoteDisplayClient`) and write `StreamGeometryTests`:**

```swift
// fittedRect: a 1600×1000 video in a 800×800 view is letterboxed top and bottom.
#expect(StreamGeometry.fittedRect(videoSize: CGSize(width: 1600, height: 1000), in: CGRect(x: 0, y: 0, width: 800, height: 800))
        == CGRect(x: 0, y: 150, width: 800, height: 500))
let rect = CGRect(x: 0, y: 150, width: 800, height: 500)
#expect(StreamGeometry.normalized(CGPoint(x: 400, y: 400), in: rect)! == (0.5, 0.5))
#expect(StreamGeometry.normalized(CGPoint(x: 400, y: 100), in: rect) == nil)          // in the bar
#expect(StreamGeometry.normalized(CGPoint(x: -10, y: 400), in: rect)! == (0.0, 0.5))  // inside the tolerance
#expect(StreamGeometry.nearest(CGPoint(x: 900, y: 50), in: rect)! == (1.0, 0.0))
#expect(StreamGeometry.macPointsPerViewPoint(macWidth: 1600, videoRect: rect) == 2)
#expect(StreamGeometry.macPointsPerViewPoint(macWidth: nil, videoRect: rect) == 1)
```

- [ ] **Step 2: Run `swift test --filter StreamGeometryTests`.** Expected: it fails to build because `StreamGeometry` is missing (the target is still iOS-only).

- [ ] **Step 3: Make the code build on macOS.**
  - Add `Platform.swift` and `StreamGeometry.swift`.
  - In `Model.swift` and `StreamController.swift`, replace `#if os(iOS)` with `#if canImport(UIKit) || canImport(AppKit)`. Use `PlatformImage` and `SystemClipboard`.
  - Keep `startDemo`, `leaveDemo`, `isDemo` and every `DemoConnection` reference under `#if os(iOS)`. On macOS, `isDemo` returns false.
  - `VideoRenderer` uses `CGColor(gray: 0, alpha: 1)`.
  - Change `StreamView.swift`'s private `fittedRect`, `normalized`, `nearest` and `macPointsPerPoint` to call `StreamGeometry`, keeping their behaviour.

- [ ] **Step 4: Run `swift test`.** Expected: every test passes, the existing Kit tests included.

- [ ] **Step 5: Build both apps** (the iOS and Mac `xcodebuild` commands in Global Constraints). Expected: `BUILD SUCCEEDED` twice.

- [ ] **Step 6: Commit** with the message "Viewer core builds on macOS".

### Task 2: Mac input mapping

**Files:**
- Create: `Sources/RemoteDisplayClient/MacInput.swift` (`#if os(macOS)`)
- Test: `Tests/RemoteDisplayClientTests/MacInputTests.swift`

**Interfaces:**
- Consumes: `Modifiers`, `ScrollInput.Phase`, `ScrollInput.Momentum` and `KeyInput` from RemoteDisplayKit.
- Produces: `public enum MacInput` with:
  - `static func modifiers(_ flags: NSEvent.ModifierFlags) -> Modifiers` (command, option, control, shift, function, capsLock)
  - `static func phase(_ phase: NSEvent.Phase) -> ScrollInput.Phase`, mapping `.began`→began, `.changed`/`.stationary`→changed, `.ended`→ended, `.cancelled`→cancelled, empty→none
  - `static func momentum(_ phase: NSEvent.Phase) -> ScrollInput.Momentum`
  - `static func scrollDelta(dx: Double, dy: Double, precise: Bool, ratio: Double) -> (dx: Double, dy: Double)`. Precise deltas are multiplied by `ratio`; wheel lines by `wheelLinePoints`.
  - `static let wheelLinePoints = 10.0`
  - `static func keyEquivalent(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> [KeyInput]`, which returns the down and up pair.

- [ ] **Step 1: Write the tests:**

```swift
#expect(MacInput.modifiers([.command, .shift]) == [.command, .shift])
#expect(MacInput.phase(.stationary) == .changed)
#expect(MacInput.phase([]) == .none)
#expect(MacInput.momentum(.ended) == .ended)
// Positive scrollingDeltaY is content moving down, the same sign the protocol uses.
#expect(MacInput.scrollDelta(dx: 0, dy: 3, precise: true, ratio: 2) == (0, 6))
#expect(MacInput.scrollDelta(dx: 0, dy: -1, precise: false, ratio: 2) == (0, -10))
let pair = MacInput.keyEquivalent(keyCode: MacKey.c, flags: .command)
#expect(pair == [KeyInput(keyCode: MacKey.c, down: true, modifiers: .command), KeyInput(keyCode: MacKey.c, down: false, modifiers: .command)])
```

- [ ] **Step 2: Run `swift test --filter MacInputTests`.** Expected: FAIL (`MacInput` is not defined).
- [ ] **Step 3: Implement `MacInput.swift`.**
- [ ] **Step 4: Run `swift test --filter MacInputTests`.** Expected: PASS.
- [ ] **Step 5: Commit** with the message "Map AppKit input to Remote Display input".

### Task 3: Pairing a Mac with a Mac

**Files:**
- Create: `Sources/RemoteDisplayClient/PairingLink.swift`
- Modify: `RemoteDisplayMac/App/RemoteDisplayApp.swift` (the `PairingWindow` Copy Link button; `DevicesList` icon), `RemoteDisplayMac/Resources/Info.plist` (`CFBundleURLTypes`: name `com.ardasenturk.RemoteDisplay.pair`, scheme `remotedisplay`)
- Test: `Tests/RemoteDisplayClientTests/PairingLinkTests.swift`

**Interfaces:**
- Consumes: `PairingPayload.parse(_:)`, `PairingPayload.macId` and `PairingPayload.isExpired(at:)`.
- Produces:
  - `enum PairingLink { static func payload(from text: String, ownMacId: String?, allowOwnMac: Bool = false, now: Date = Date()) throws(PairingLink.Problem) -> PairingPayload }`
  - `enum Problem: Error, Equatable { case notALink, expired, ownMac }`
  - `extension PairingStore { public static let macViewer = PairingStore(defaultsKey: "remoteDisplay.viewer.macs", keychainService: "com.ardasenturk.RemoteDisplay.viewer") }`

- [ ] **Step 1: Write the tests.** Build payloads with `PairingPayload(name:publicKey:…)` and take their `url!.absoluteString`.
  - A link with surrounding spaces and newlines parses.
  - `"hello"` throws `.notALink`.
  - `now` past `expiresAt` throws `.expired`.
  - `ownMacId == payload.macId` throws `.ownMac`, and parses when `allowOwnMac: true`.
- [ ] **Step 2: Run `swift test --filter PairingLinkTests`.** Expected: FAIL (`PairingLink` is not defined).
- [ ] **Step 3: Implement `PairingLink` and `PairingStore.macViewer`.**
  - `PairingWindow` gets `Button("Copy Link")`, which copies `PairingCode`'s current payload URL. Lift the payload out of `PairingCode` into a binding, so the QR code and the button share one token.
  - `DevicesList` shows `"laptopcomputer"` when `device.platform == "macOS"`.
- [ ] **Step 4: Run `swift test`.** Expected: PASS.
- [ ] **Step 5: Commit** with the message "Pair a Mac with a pairing link".

### Task 4: The stream window

**Files:**
- Create: `RemoteDisplayMac/Viewer/MacStreamView.swift` (an `NSView` plus its `NSViewRepresentable`)
- Create: `RemoteDisplayMac/Viewer/StreamWindow.swift` (SwiftUI content for one remote window or display)

**Interfaces:**
- Consumes: `StreamController(target:model:)`, `.videoLayer`, `.info`, `.infoChanged`, `.streamId`, `.viewSizeChanged(_:scale:)`, `.open()`, `.close()`, `.state`, `.title`, `.window`; `DisplayModel.send(_:)`, `paste()`, `displays`; `StreamGeometry`; `MacInput` (all public after Tasks 1–2).
- Produces: `struct StreamWindow: View { init(target: StreamTarget) }`, which reads `DisplayModel` from the environment.

- [ ] **Step 1: Implement `MacStreamView`.**
  - The view is flipped and layer-backed. `controller.videoLayer` is a sublayer whose frame is `bounds`, with gravity `.resizeAspect`.
  - `layout()` and `viewDidChangeBackingProperties()` call `viewSizeChanged(bounds.size, scale: window?.backingScaleFactor ?? 2)`.
  - The tracking area uses `[.mouseMoved, .activeInKeyWindow, .inVisibleRect, .cursorUpdate]`. `acceptsFirstMouse` and `acceptsFirstResponder` return true.
  - Mouse:
    - left and right `down`/`dragged`/`up` become `PointerInput` with `event.clickCount` and `MacInput.modifiers`;
    - `mouseMoved` becomes `.move`;
    - points come from `StreamGeometry.normalized`, except `.up`, which uses `nearest` so a release outside the picture still lets go.
  - `scrollWheel` sends `ScrollInput` with `MacInput.scrollDelta(… precise: event.hasPreciseScrollingDeltas, ratio: macPointsPerViewPoint(macWidth: controller.window?.frame.width ?? the streamed display's frame width, …))`, `phase` and `momentum`.
  - Keys:
    - `keyDown`/`keyUp` send `KeyInput(keyCode: event.keyCode, …)`;
    - `performKeyEquivalent` sends `MacInput.keyEquivalent` and returns true;
    - ⌘V (`MacKey.v` with only `.command`) calls `model.paste()` instead;
    - `flagsChanged` sends nothing.
  - The cursor over `fittedRect` is a transparent 1×1 `NSCursor`; over the bars it is the arrow.
- [ ] **Step 2: Implement `StreamWindow`.**
  - It owns `@State var controller` and shows `MacStreamView`.
  - While `.opening`, it shows a progress view. For `.ended(message)`, it shows the message and a **Reconnect** button: `await model.reconnect()` if needed, then `controller.open()`.
  - `.navigationTitle(controller.title)`. `onDisappear` calls `controller.close()`.
  - Minimum size: 320×200.
- [ ] **Step 3: Build the Mac app.** Expected: `BUILD SUCCEEDED` (the scene is wired in Task 5).
- [ ] **Step 4: Commit** with the message "Mac stream window with mouse, trackpad and keyboard".

### Task 5: Viewer window, menu and onboarding

**Files:**
- Create: `RemoteDisplayMac/Viewer/ViewerWindow.swift`, `RemoteDisplayMac/Viewer/DockPresence.swift`
- Modify: `RemoteDisplayMac/App/RemoteDisplayApp.swift` (scenes, `AppModel.viewer`, menu item, `onOpenURL`), `RemoteDisplayMac/App/Onboarding.swift` (welcome page link)
- Test: `Tests/RemoteDisplayClientTests/DockPresenceTests.swift`. Put `DockPresence`'s counter in `Sources/RemoteDisplayClient/DockPresence.swift` (`#if os(macOS)`) so it can be tested; the app calls it.

**Interfaces:**
- Consumes: `PairingStore.macViewer`, `PairingLink.payload(from:ownMacId:allowOwnMac:)`, `DisplayModel` (`pair`, `connect`, `disconnect`, `forget`, `windows`, `displays`, `thumbnails`, `loadThumbnail`, `icon`, `captureRefused`, `status`, `state`, `preferences`), `StreamWindow(target:)`.
- Produces:
  - `AppModel.viewer: DisplayModel`, made with `DisplayModel(store: .macViewer, device: .defaultDevice(appVersion:))`.
  - `@MainActor final class DockPresence { init(apply: @escaping (NSApplication.ActivationPolicy) -> Void); func opened(); func closed() }`. The first `opened()` applies `.regular`; the `closed()` that brings the count to zero applies `.accessory`; the count never goes below zero.
  - Scenes:
    - `Window("Connect to a Mac", id: "viewer") { ViewerWindow() }`
    - `WindowGroup("Remote Display", id: "stream", for: StreamTarget.self) { $target in StreamWindow(target: target!) }`

- [ ] **Step 1: Write `DockPresenceTests`.**
  - Open, open, close, close applies `[.regular, .accessory]`.
  - An extra `closed()` applies nothing more.
- [ ] **Step 2: Run `swift test --filter DockPresenceTests`.** Expected: FAIL (`DockPresence` is not defined).
- [ ] **Step 3: Implement `DockPresence`.** Expected: `swift test --filter DockPresenceTests` passes.
- [ ] **Step 4: Implement `ViewerWindow`.**
  - Use a `NavigationSplitView`. The sidebar lists `store.macs()` and has a **Pair a Mac…** button, which opens a sheet with a link field. The sheet runs `PairingLink.payload(from:ownMacId: appModel.host?.macId, allowOwnMac: debugAllowOwnMac)` and shows each `Problem` as a sentence.
  - The detail pane shows the connection state.
  - When connected, it shows `.searchable` sections **Windows** and **Displays** as thumbnail cards. Double-click or Return calls `openWindow(id: "stream", value: target)`.
  - It shows banners for `captureRefused`, `status.screenRecording == false` and `status.accessibility == false`, using the existing client strings.
  - The toolbar has Disconnect and a Quality/FPS menu bound to `preferences`.
  - Both windows call `DockPresence.opened()`/`closed()` on appear and disappear.
- [ ] **Step 5: Wire the app.**
  - The menu panel gets **Connect to a Mac…**.
  - `.onOpenURL` on the viewer scene, plus `handlesExternalEvents` so a `remotedisplay://pair` link opens the viewer with the pair sheet filled in.
  - The welcome page gets **Only connect to another Mac**. It sets `Onboarding.doneKey`, closes the welcome window and opens `"viewer"`, without the permission pages.
  - `debugAllowOwnMac` is `ProcessInfo.processInfo.arguments.contains("--allow-own-mac")` in `#if DEBUG`, and false otherwise.
- [ ] **Step 6: Manual check on this Mac.**
  - Run the Debug build with `--allow-own-mac`, paste the link from **Copy Link** and open a TextEdit window's stream.
  - Expected: the picture shows; clicking, typing, ⌘A/⌘C/⌘V, trackpad and wheel scrolling, and dragging out of the picture all work; nothing stays held.
  - Moving the window to a non-Retina screen keeps the picture sharp.
  - Quitting the host's network side, or removing the device in the host menu, ends the stream with Reconnect and the existing messages.
  - Closing the last viewer window removes the Dock icon.
- [ ] **Step 7: Commit** with the message "Viewer window: connect to another Mac".

### Task 6: Strings, docs and the full check

**Files:**
- Modify: `scripts/l10n/source.py` (a new section, "# Mac viewer: connecting to another Mac", holding every new string from Tasks 3–5 in 9 languages), the regenerated catalogs, `README.md` (a "Use another Mac" section), `docs/PROTOCOL.md` (platform value `"macOS"`), `CHANGELOG.md` (Unreleased)

- [ ] **Step 1: Add the strings.** Run `python3 scripts/l10n/source.py && python3 scripts/l10n.py`, then `python3 scripts/l10n.py --check`. Expected: no missing keys.
- [ ] **Step 2: Run `swift test`, the Mac build and the iOS build.** Expected: all pass.
- [ ] **Step 3: Run the iOS app in the simulator against this Mac.** Check that pairing, the overview, a stream, the demo and the hold menu behave as before.
- [ ] **Step 4: Ask the user to try MacBook → Mac mini on their two Macs**, with a Debug or locally signed build, before any release.
- [ ] **Step 5: Commit** with the message "Mac viewer: strings and docs".
