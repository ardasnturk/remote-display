#if os(macOS)
import AppKit
import ScreenCaptureKit
import ImageIO
import UniformTypeIdentifiers
import os
import RemoteDisplayKit

/// Whether macOS refused screen capture although Screen Recording is on. The Mac menu offers a
/// restart while it does.
public enum CaptureHealth {
    public static let changed = Notification.Name("RemoteDisplayCaptureHealthChanged")
    nonisolated(unsafe) private static var refused = false
    private static let lock = NSLock()

    public static var isRefused: Bool { lock.withLock { refused } }

    static func report(refused value: Bool) {
        let changed = lock.withLock { () -> Bool in
            defer { refused = value }
            return refused != value
        }
        if changed { NotificationCenter.default.post(name: Self.changed, object: nil) }
    }
}

/// The Mac's windows, displays and apps.
enum Catalog {
    static let ownBundle = Bundle.main.bundleIdentifier
    /// System processes whose windows aren't apps a person would want to use.
    static let hiddenApps: Set<String> = [
        "com.apple.dock", "com.apple.controlcenter", "com.apple.notificationcenterui", "com.apple.WindowManager",
        "com.apple.Spotlight", "com.apple.systemuiserver", "com.apple.wallpaper.agent", "com.apple.TextInputMenuAgent",
    ]

    static let log = Logger(subsystem: "com.ardasenturk.RemoteDisplay", category: "capture")

    static func content() async throws -> SCShareableContent {
        var failure: (any Error)?
        for attempt in 0..<2 {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                CaptureHealth.report(refused: false)
                return content
            } catch {
                failure = error
                if attempt == 0 { try? await Task.sleep(for: .milliseconds(300)) }
            }
        }
        let error = failure.map { $0 as NSError }
        log.error("ScreenCaptureKit refused the window list: \(error?.domain ?? "", privacy: .public) \(error?.code ?? 0) \(error?.localizedDescription ?? "", privacy: .public)")
        guard Permissions.screenRecording else {
            throw DisplayError(.screenRecordingRequired, "Turn on Screen Recording for Remote Display on the Mac: System Settings → Privacy & Security → Screen & System Audio Recording.")
        }
        // Screen Recording is on, yet macOS refuses: this running copy is no longer the one macOS
        // trusts, which happens when the app is updated or replaced while it runs.
        CaptureHealth.report(refused: true)
        throw DisplayError(.captureRefused, "macOS isn't letting Remote Display see the screen. Quit Remote Display on the Mac and open it again.")
    }

    static func isListed(_ window: SCWindow) -> Bool {
        guard window.windowLayer == 0, window.frame.width >= 80, window.frame.height >= 60,
              let app = window.owningApplication, app.bundleIdentifier != ownBundle,
              !hiddenApps.contains(app.bundleIdentifier) else { return false }
        return window.isOnScreen || !(window.title ?? "").isEmpty
    }

    static func windows() async throws -> WindowList {
        let content = try await content()
        // Front-to-back order of the windows on screen.
        let order = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [])
            .compactMap { $0[kCGWindowNumber as String] as? UInt32 }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let windows = content.windows.filter(isListed).map { window in
            MacWindow(
                id: window.windowID, pid: window.owningApplication?.processID ?? 0,
                appName: window.owningApplication?.applicationName ?? "", bundleId: window.owningApplication?.bundleIdentifier,
                title: window.title ?? "", frame: Rect(window.frame), isOnScreen: window.isOnScreen
            )
        }.sorted { (rank[$0.id] ?? Int.max, $0.appName) < (rank[$1.id] ?? Int.max, $1.appName) }
        let displays = content.displays.enumerated().map { index, display in
            let name = NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display.displayID }?.localizedName
            return MacDisplay(id: display.displayID, name: name ?? "Display \(index + 1)", frame: Rect(display.frame))
        }
        return WindowList(windows: windows, displays: displays)
    }

    static func apps() -> [MacApp] {
        let running = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier))
        var seen = Set<String>()
        var apps: [MacApp] = []
        let home = FileManager.default.homeDirectoryForCurrentUser
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", home.appendingPathComponent("Applications").path]
        for folder in folders {
            let items = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            for item in items where item.hasSuffix(".app") {
                let url = URL(fileURLWithPath: folder).appendingPathComponent(item)
                guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, id != ownBundle, seen.insert(id).inserted else { continue }
                let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
                apps.append(MacApp(bundleId: id, name: name, isRunning: running.contains(id)))
            }
        }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, id != ownBundle, seen.insert(id).inserted else { continue }
            apps.append(MacApp(bundleId: id, name: app.localizedName ?? id, isRunning: true))
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func icon(bundleId: String) -> Data? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        let size = 96
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:])
    }

    static func launch(bundleId: String) async throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else {
            throw DisplayError(.notFound, "This app isn't on the Mac.")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    static func thumbnail(windowId: UInt32, maxPixels: Int) async throws -> Data {
        let content = try await content()
        guard let window = content.windows.first(where: { $0.windowID == windowId }) else {
            throw DisplayError(.notFound, "The window is gone.")
        }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = SCStreamConfiguration()
        let scale = min(1, Double(maxPixels) / max(window.frame.width, window.frame.height))
        configuration.width = max(16, Int(window.frame.width * scale))
        configuration.height = max(16, Int(window.frame.height * scale))
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return jpeg(image, quality: 0.6) ?? Data()
    }

    static func jpeg(_ image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
#endif
