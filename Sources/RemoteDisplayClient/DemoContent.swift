#if os(iOS)
import UIKit
import RemoteDisplayKit

/// What the demo Mac has: six windows of made-up apps, a desktop and app icons, all drawn here.
/// The pictures adapt to the size they're drawn at, as a Mac window does when it's resized.
enum DemoContent {
    static let macName = "MacBook Pro"
    static let writerId: UInt32 = 104
    static let display = MacDisplay(id: 1, name: "Built-in Retina Display", frame: Rect(x: 0, y: 0, width: 1512, height: 982))

    /// A Mac at work: a steady hum, with a build and a download now and then.
    static func load(at seconds: Double) -> MacLoad {
        func wave(_ period: Double, _ shift: Double = 0) -> Double { (sin((seconds + shift) * 2 * .pi / period) + 1) / 2 }
        let build = pow(wave(23), 4)
        let download = pow(wave(17, 6), 3)
        return MacLoad(cpu: 0.14 + 0.08 * wave(3.1) + 0.05 * wave(1.7) + 0.5 * build, memory: 0.56 + 0.03 * wave(41) + 0.02 * build,
                       received: 180_000 + 240_000 * wave(2.3) + 5_200_000 * download, sent: 90_000 + 420_000 * wave(5.3, 2) + 700_000 * build)
    }

    enum Kind: Sendable { case code, design, sheet, writer, shell, gallery }

    struct Window: Sendable {
        let window: MacWindow
        let kind: Kind
    }

    static let windows: [Window] = [
        make(101, "Codepad", "codepad", "WeatherView.swift — Weather", CGRect(x: 120, y: 90, width: 1100, height: 720), .code),
        make(102, "Sketchpad", "sketchpad", "Summer Poster", CGRect(x: 160, y: 60, width: 1180, height: 780), .design),
        make(103, "Tables", "tables", "Budget 2026", CGRect(x: 240, y: 140, width: 1000, height: 680), .sheet),
        make(104, "Writer", "writer", "Trip Notes", CGRect(x: 320, y: 100, width: 860, height: 740), .writer),
        make(105, "Shell", "shell", "weather — zsh", CGRect(x: 420, y: 380, width: 780, height: 500), .shell),
        make(106, "Gallery", "gallery", "Iceland", CGRect(x: 280, y: 120, width: 1060, height: 720), .gallery),
    ]

    private static func make(_ id: UInt32, _ app: String, _ bundle: String, _ title: String, _ frame: CGRect, _ kind: Kind) -> Window {
        Window(window: MacWindow(id: id, pid: Int32(400 + id), appName: app, bundleId: "app.demo.\(bundle)", title: title,
                                 frame: Rect(frame), isOnScreen: true), kind: kind)
    }

    static func window(_ id: UInt32) -> Window? { windows.first { $0.window.id == id } }

    static let apps: [MacApp] = [
        MacApp(bundleId: "app.demo.codepad", name: "Codepad", isRunning: true),
        MacApp(bundleId: "app.demo.compass", name: "Compass", isRunning: false),
        MacApp(bundleId: "app.demo.gallery", name: "Gallery", isRunning: true),
        MacApp(bundleId: "app.demo.mailbox", name: "Mailbox", isRunning: false),
        MacApp(bundleId: "app.demo.planner", name: "Planner", isRunning: false),
        MacApp(bundleId: "app.demo.shell", name: "Shell", isRunning: true),
        MacApp(bundleId: "app.demo.sketchpad", name: "Sketchpad", isRunning: true),
        MacApp(bundleId: "app.demo.tables", name: "Tables", isRunning: true),
        MacApp(bundleId: "app.demo.waves", name: "Waves", isRunning: false),
        MacApp(bundleId: "app.demo.writer", name: "Writer", isRunning: true),
    ]

    static let document = """
    Day 1 · Reykjavík
    Land at 6:40, pick up the car and drive to the old harbour for breakfast. Swim at the Sky Lagoon before sunset.

    Day 2 · Golden Circle
    Þingvellir in the morning, Geysir at noon, Gullfoss when the light turns gold. Northern lights forecast: 6 of 9.

    Pack
    ☐ Wool layers and a shell jacket
    ☑ Crampons for the glacier walk
    ☐ Car charger and offline maps

    """

    // MARK: Pictures

    /// A stream's picture: `points` of window or desktop, drawn at `pixels`.
    static func picture(_ target: StreamTarget, points: CGSize, pixels: CGSize, document: String) -> UIImage {
        image(points, scale: pixels.width / max(points.width, 1)) { context in
            switch target {
            case .window(let id):
                if let window = window(id) { draw(window.kind, title: window.window.title, size: points, document: document, in: context) }
            case .display:
                desktop(points, document: document, in: context)
            }
        }
    }

    static func thumbnail(_ window: Window, maxPixels: Int, document: String) -> UIImage {
        let size = window.window.frame.cgRect.size
        return image(size, scale: Double(maxPixels) / max(size.width, size.height)) { context in
            draw(window.kind, title: window.window.title, size: size, document: document, in: context)
        }
    }

    static func icon(_ bundleId: String) -> UIImage {
        let style = iconStyle(bundleId)
        let side = 256.0
        return image(CGSize(width: side, height: side), scale: 1, opaque: false) { context in
            drawIcon(style, in: CGRect(x: 0, y: 0, width: side, height: side), context: context)
        }
    }

    private static func image(_ size: CGSize, scale: Double, opaque: Bool = true, _ draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = opaque
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext) }
    }

    private static func draw(_ kind: Kind, title: String, size: CGSize, document: String, in context: CGContext) {
        let painter = Painter(context: context, size: size)
        switch kind {
        case .code: painter.codeEditor(title: title)
        case .design: painter.design(title: title)
        case .sheet: painter.spreadsheet(title: title)
        case .writer: painter.writer(title: title, document: document)
        case .shell: painter.terminal(title: title)
        case .gallery: painter.gallery(title: title)
        }
    }

    /// The whole screen: wallpaper, a few windows, the menu bar and the Dock.
    private static func desktop(_ size: CGSize, document: String, in context: CGContext) {
        let painter = Painter(context: context, size: size)
        painter.wallpaper()
        let placed: [(UInt32, CGRect)] = [
            (106, CGRect(x: size.width * 0.47, y: size.height * 0.11, width: size.width * 0.47, height: 0)),
            (101, CGRect(x: size.width * 0.05, y: size.height * 0.08, width: size.width * 0.52, height: 0)),
            (105, CGRect(x: size.width * 0.33, y: size.height * 0.52, width: size.width * 0.38, height: 0)),
        ]
        for (id, slot) in placed {
            guard let window = window(id) else { continue }
            let natural = window.window.frame.cgRect.size
            let scale = slot.width / natural.width
            let frame = CGRect(x: slot.minX, y: slot.minY, width: slot.width, height: natural.height * scale)
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: 10), blur: 30, color: UIColor.black.withAlphaComponent(0.35).cgColor)
            UIBezierPath(roundedRect: frame, cornerRadius: 10).fill(with: .normal, alpha: 1)
            context.restoreGState()
            context.saveGState()
            UIBezierPath(roundedRect: frame, cornerRadius: 10).addClip()
            context.translateBy(x: frame.minX, y: frame.minY)
            context.scaleBy(x: scale, y: scale)
            draw(window.kind, title: window.window.title, size: natural, document: document, in: context)
            context.restoreGState()
        }
        painter.menuBar()
        painter.dock(apps.map { iconStyle($0.bundleId) }, running: apps.map(\.isRunning))
    }

    // MARK: Icons

    struct IconStyle {
        let symbol: String
        let top: UInt32
        let bottom: UInt32
    }

    static func iconStyle(_ bundleId: String) -> IconStyle {
        switch bundleId {
        case "app.demo.codepad": IconStyle(symbol: "chevron.left.forwardslash.chevron.right", top: 0x4C8DFF, bottom: 0x2340C8)
        case "app.demo.sketchpad": IconStyle(symbol: "paintbrush.pointed.fill", top: 0xFF9A4D, bottom: 0xF2366F)
        case "app.demo.tables": IconStyle(symbol: "tablecells.fill", top: 0x3FD68A, bottom: 0x14915A)
        case "app.demo.writer": IconStyle(symbol: "text.alignleft", top: 0xFFC94D, bottom: 0xF28A0C)
        case "app.demo.shell": IconStyle(symbol: "terminal.fill", top: 0x4A4E5C, bottom: 0x16171D)
        case "app.demo.gallery": IconStyle(symbol: "photo.on.rectangle.angled", top: 0x63D2FF, bottom: 0x8E5BFF)
        case "app.demo.mailbox": IconStyle(symbol: "envelope.fill", top: 0x5EB0FF, bottom: 0x2563EB)
        case "app.demo.planner": IconStyle(symbol: "calendar", top: 0xFF6B6E, bottom: 0xD7263D)
        case "app.demo.waves": IconStyle(symbol: "waveform", top: 0xFF5ED9, bottom: 0x8B5CF6)
        case "app.demo.compass": IconStyle(symbol: "location.north.circle.fill", top: 0x2DD4B4, bottom: 0x0E8F7E)
        default: IconStyle(symbol: "app.fill", top: 0x9AA0AE, bottom: 0x5F6573)
        }
    }

    static func drawIcon(_ style: IconStyle, in rect: CGRect, context: CGContext) {
        context.saveGState()
        UIBezierPath(roundedRect: rect, cornerRadius: rect.width * 0.225).addClip()
        Painter.gradient(context, [UIColor(demo: style.top), UIColor(demo: style.bottom)], from: CGPoint(x: rect.midX, y: rect.minY), to: CGPoint(x: rect.midX, y: rect.maxY))
        context.restoreGState()
        let configuration = UIImage.SymbolConfiguration(pointSize: rect.width * 0.42, weight: .semibold)
        if let symbol = UIImage(systemName: style.symbol, withConfiguration: configuration)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
            let size = symbol.size
            symbol.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
        }
    }
}

extension UIColor {
    convenience init(demo hex: UInt32, alpha: Double = 1) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// Draws one demo picture. Every app lays itself out for the size it gets.
private struct Painter {
    let context: CGContext
    let size: CGSize
    var width: CGFloat { size.width }
    var height: CGFloat { size.height }
    static let titleBar: CGFloat = 28
    static let headings: Set<String> = ["Day 1 · Reykjavík", "Day 2 · Golden Circle", "Pack"]

    // MARK: Pieces

    static func gradient(_ context: CGContext, _ colors: [UIColor], from start: CGPoint, to end: CGPoint) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let gradient = CGGradient(colorsSpace: space, colors: colors.map(\.cgColor) as CFArray, locations: nil) else { return }
        context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    func fill(_ rect: CGRect, _ color: UIColor, radius: CGFloat = 0) {
        color.setFill()
        if radius > 0 { UIBezierPath(roundedRect: rect, cornerRadius: radius).fill() } else { UIRectFill(rect) }
    }

    func stroke(_ rect: CGRect, _ color: UIColor, width: CGFloat = 1, radius: CGFloat = 0) {
        color.setStroke()
        let path = radius > 0 ? UIBezierPath(roundedRect: rect, cornerRadius: radius) : UIBezierPath(rect: rect)
        path.lineWidth = width
        path.stroke()
    }

    func line(_ from: CGPoint, _ to: CGPoint, _ color: UIColor, width: CGFloat = 1) {
        let path = UIBezierPath()
        path.move(to: from)
        path.addLine(to: to)
        path.lineWidth = width
        color.setStroke()
        path.stroke()
    }

    @discardableResult
    func text(_ string: String, at point: CGPoint, _ font: UIFont, _ color: UIColor) -> CGSize {
        let attributed = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
        attributed.draw(at: point)
        return attributed.size()
    }

    func text(_ string: String, in rect: CGRect, _ font: UIFont, _ color: UIColor, align: NSTextAlignment = .left) {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = .byTruncatingTail
        NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
            .draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
    }

    func symbol(_ name: String, center: CGPoint, size: CGFloat, _ color: UIColor, weight: UIImage.SymbolWeight = .regular) {
        let configuration = UIImage.SymbolConfiguration(pointSize: size, weight: weight)
        guard let image = UIImage(systemName: name, withConfiguration: configuration)?.withTintColor(color, renderingMode: .alwaysOriginal) else { return }
        image.draw(at: CGPoint(x: center.x - image.size.width / 2, y: center.y - image.size.height / 2))
    }

    func circle(_ center: CGPoint, _ radius: CGFloat, _ color: UIColor) {
        color.setFill()
        UIBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
    }

    /// The window's title bar with its three buttons.
    func titleBar(_ title: String, background: UIColor, foreground: UIColor, line: UIColor) {
        let bar = Self.titleBar
        fill(CGRect(x: 0, y: 0, width: width, height: bar), background)
        self.line(CGPoint(x: 0, y: bar - 0.5), CGPoint(x: width, y: bar - 0.5), line)
        for (index, color) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
            circle(CGPoint(x: 18 + CGFloat(index) * 20, y: bar / 2), 6, UIColor(demo: UInt32(color)))
        }
        text(title, in: CGRect(x: 80, y: 6.5, width: width - 160, height: 18), .systemFont(ofSize: 13, weight: .semibold), foreground, align: .center)
    }

    // MARK: Codepad

    func codeEditor(title: String) {
        let background = UIColor(demo: 0x1F2026)
        let panel = UIColor(demo: 0x26272E)
        fill(CGRect(origin: .zero, size: size), background)
        titleBar(title, background: UIColor(demo: 0x2B2C33), foreground: UIColor(demo: 0xC9CBD3), line: .black)
        let top = Self.titleBar
        let statusHeight: CGFloat = 24
        var left: CGFloat = 0
        if width >= 760 {
            left = 212
            fill(CGRect(x: 0, y: top, width: left, height: height - top - statusHeight), panel)
            text("WEATHER", at: CGPoint(x: 18, y: top + 14), .systemFont(ofSize: 11, weight: .bold), UIColor(demo: 0x8A8D98))
            let files: [(String, UInt32, Bool)] = [
                ("WeatherApp.swift", 0xF05138, false), ("WeatherView.swift", 0xF05138, true), ("Forecast.swift", 0xF05138, false),
                ("CityList.swift", 0xF05138, false), ("Fetch.swift", 0xF05138, false), ("Assets", 0x5B9BFF, false),
                ("Tests", 0x5B9BFF, false), ("Package.swift", 0xF05138, false),
            ]
            for (index, file) in files.enumerated() {
                let y = top + 40 + CGFloat(index) * 28
                if file.2 { fill(CGRect(x: 8, y: y - 4, width: left - 16, height: 26), UIColor(demo: 0x3A3C47), radius: 6) }
                fill(CGRect(x: 20, y: y + 2, width: 11, height: 13), UIColor(demo: file.1), radius: 2.5)
                text(file.0, at: CGPoint(x: 40, y: y), .systemFont(ofSize: 13, weight: file.2 ? .semibold : .regular), UIColor(demo: file.2 ? 0xFFFFFF : 0xC9CBD3))
            }
        }
        fill(CGRect(x: left, y: top, width: width - left, height: 34), panel)
        fill(CGRect(x: left, y: top, width: min(200, width - left), height: 34), background)
        fill(CGRect(x: left + 14, y: top + 11, width: 10, height: 12), UIColor(demo: 0xF05138), radius: 2)
        text("WeatherView.swift", at: CGPoint(x: left + 32, y: top + 9), .systemFont(ofSize: 12.5, weight: .medium), .white)

        let fontSize: CGFloat = width < 560 ? 11.5 : 13
        let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let lineHeight = fontSize * 1.6
        let gutter: CGFloat = width < 560 ? 34 : 46
        var y = top + 34 + 12
        for (index, line) in SwiftSample.lines.enumerated() {
            guard y < height - statusHeight - lineHeight else { break }
            if index == 13 { fill(CGRect(x: left, y: y - 2, width: width - left, height: lineHeight), UIColor(demo: 0x2A2B34)) }
            text("\(index + 1)", in: CGRect(x: left, y: y, width: gutter - 10, height: lineHeight), font,
                 UIColor(demo: index == 13 ? 0xC9CBD3 : 0x5C5F6A), align: .right)
            var x = left + gutter + 4
            for (piece, color) in SwiftSample.tokens(line) {
                x += text(piece, at: CGPoint(x: x, y: y), font, UIColor(demo: color)).width
            }
            y += lineHeight
        }
        fill(CGRect(x: 0, y: height - statusHeight, width: width, height: statusHeight), UIColor(demo: 0x2B2C33))
        circle(CGPoint(x: 16, y: height - statusHeight / 2), 4, UIColor(demo: 0x3DDC84))
        text("Build Succeeded", at: CGPoint(x: 26, y: height - statusHeight + 5), .systemFont(ofSize: 11.5, weight: .medium), UIColor(demo: 0xC9CBD3))
        if width > 520 {
            text("Ln 14, Col 22    Swift    UTF-8", in: CGRect(x: width - 260, y: height - statusHeight + 5, width: 244, height: 16),
                 .systemFont(ofSize: 11.5), UIColor(demo: 0x8A8D98), align: .right)
        }
    }

    // MARK: Sketchpad

    func design(title: String) {
        fill(CGRect(origin: .zero, size: size), UIColor(demo: 0xE8E9ED))
        titleBar(title, background: UIColor(demo: 0xF6F6F8), foreground: UIColor(demo: 0x3A3B40), line: UIColor(demo: 0xDADBE0))
        let top = Self.titleBar
        let toolbar: CGFloat = 46
        fill(CGRect(x: 0, y: top, width: width, height: toolbar), UIColor(demo: 0xFBFBFC))
        line(CGPoint(x: 0, y: top + toolbar), CGPoint(x: width, y: top + toolbar), UIColor(demo: 0xDCDDE2))
        let tools = ["cursorarrow", "square", "circle", "pencil.tip", "textformat", "photo"]
        for (index, tool) in tools.enumerated() {
            let center = CGPoint(x: 30 + CGFloat(index) * 40, y: top + toolbar / 2)
            if index == 4 { fill(CGRect(x: center.x - 16, y: center.y - 15, width: 32, height: 30), UIColor(demo: 0xDFE7FF), radius: 7) }
            symbol(tool, center: center, size: 15, UIColor(demo: index == 4 ? 0x2F6BFF : 0x4A4C55))
        }
        if width >= 640 {
            fill(CGRect(x: width - 92, y: top + 9, width: 76, height: 28), UIColor(demo: 0x2F6BFF), radius: 8)
            text("Share", in: CGRect(x: width - 92, y: top + 14.5, width: 76, height: 18), .systemFont(ofSize: 13, weight: .semibold), .white, align: .center)
            text("100%", at: CGPoint(x: width - 150, y: top + 15), .systemFont(ofSize: 13, weight: .medium), UIColor(demo: 0x4A4C55))
        }
        var canvas = CGRect(x: 0, y: top + toolbar, width: width, height: height - top - toolbar)
        if width >= 900 {
            let panel = CGRect(x: 0, y: canvas.minY, width: 200, height: canvas.height)
            fill(panel, UIColor(demo: 0xFBFBFC))
            line(CGPoint(x: panel.maxX, y: panel.minY), CGPoint(x: panel.maxX, y: panel.maxY), UIColor(demo: 0xDCDDE2))
            text("Layers", at: CGPoint(x: 16, y: panel.minY + 14), .systemFont(ofSize: 13, weight: .bold), UIColor(demo: 0x2A2B30))
            let layers: [(String, String)] = [("Title", "textformat"), ("Subtitle", "textformat"), ("Sun", "circle.fill"), ("Waves", "water.waves"), ("Background", "square.fill")]
            for (index, layer) in layers.enumerated() {
                let y = panel.minY + 44 + CGFloat(index) * 30
                if index == 0 { fill(CGRect(x: 8, y: y - 4, width: 184, height: 26), UIColor(demo: 0xDFE7FF), radius: 6) }
                symbol(layer.1, center: CGPoint(x: 26, y: y + 9), size: 12, UIColor(demo: 0x5A5C66))
                text(layer.0, at: CGPoint(x: 42, y: y + 1), .systemFont(ofSize: 13), UIColor(demo: 0x2A2B30))
            }
            canvas.origin.x = 201
            canvas.size.width -= 201
        }
        if width >= 1100 {
            let panel = CGRect(x: width - 230, y: canvas.minY, width: 230, height: canvas.height)
            fill(panel, UIColor(demo: 0xFBFBFC))
            line(CGPoint(x: panel.minX, y: panel.minY), CGPoint(x: panel.minX, y: panel.maxY), UIColor(demo: 0xDCDDE2))
            let rows: [(String, String)] = [("Font", "Grotesk Bold"), ("Size", "112"), ("Line height", "96%"), ("Tracking", "−2%"), ("Fill", "#FFFFFF")]
            text("Text", at: CGPoint(x: panel.minX + 16, y: panel.minY + 14), .systemFont(ofSize: 13, weight: .bold), UIColor(demo: 0x2A2B30))
            for (index, row) in rows.enumerated() {
                let y = panel.minY + 46 + CGFloat(index) * 34
                text(row.0, at: CGPoint(x: panel.minX + 16, y: y), .systemFont(ofSize: 12.5), UIColor(demo: 0x7A7C86))
                fill(CGRect(x: panel.minX + 100, y: y - 4, width: 114, height: 24), UIColor(demo: 0xF0F1F4), radius: 6)
                text(row.1, at: CGPoint(x: panel.minX + 108, y: y), .systemFont(ofSize: 12.5, weight: .medium), UIColor(demo: 0x2A2B30))
            }
            canvas.size.width -= 231
        }
        // The artboard, 4:5, as large as the canvas allows.
        let padding: CGFloat = width < 600 ? 20 : 44
        let room = canvas.insetBy(dx: padding, dy: padding + 10)
        let boardWidth = min(room.width, room.height * 0.8)
        let board = CGRect(x: room.midX - boardWidth / 2, y: room.midY - boardWidth / 1.6 + 8, width: boardWidth, height: boardWidth * 1.25)
        text("Poster — 1080 × 1350", at: CGPoint(x: board.minX, y: board.minY - 20), .systemFont(ofSize: 11, weight: .medium), UIColor(demo: 0x7A7C86))
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 8), blur: 24, color: UIColor.black.withAlphaComponent(0.18).cgColor)
        fill(board, .white, radius: 4)
        context.restoreGState()
        context.saveGState()
        UIBezierPath(roundedRect: board, cornerRadius: 4).addClip()
        Self.gradient(context, [UIColor(demo: 0xFF9A3D), UIColor(demo: 0xFF4F79), UIColor(demo: 0x6A45F5)],
                      from: CGPoint(x: board.midX, y: board.minY), to: CGPoint(x: board.midX, y: board.maxY))
        let w = board.width
        let sun = CGPoint(x: board.midX, y: board.minY + board.height * 0.47)
        circle(sun, w * 0.3, UIColor(demo: 0xFFE29A, alpha: 0.18))
        circle(sun, w * 0.22, UIColor(demo: 0xFFE7A8, alpha: 0.95))
        for (index, alpha) in [0.28, 0.45, 1.0].enumerated() {
            let base = board.minY + board.height * (0.62 + Double(index) * 0.09)
            let path = UIBezierPath()
            path.move(to: CGPoint(x: board.minX, y: base))
            let steps = 4
            for step in 0..<steps {
                let x0 = board.minX + w * CGFloat(step) / CGFloat(steps)
                let x1 = board.minX + w * CGFloat(step + 1) / CGFloat(steps)
                let lift: CGFloat = (step + index).isMultiple(of: 2) ? -w * 0.05 : w * 0.05
                path.addQuadCurve(to: CGPoint(x: x1, y: base), controlPoint: CGPoint(x: (x0 + x1) / 2, y: base + lift))
            }
            path.addLine(to: CGPoint(x: board.maxX, y: board.maxY))
            path.addLine(to: CGPoint(x: board.minX, y: board.maxY))
            path.close()
            (index == 2 ? UIColor(demo: 0x3A1D8F) : UIColor(white: 1, alpha: alpha)).setFill()
            path.fill()
        }
        let titleFont = UIFont.systemFont(ofSize: w * 0.135, weight: .black)
        let titleOrigin = CGPoint(x: board.minX + w * 0.08, y: board.minY + w * 0.08)
        text("SUMMER", at: titleOrigin, titleFont, .white)
        let second = text("SOUNDS", at: CGPoint(x: titleOrigin.x, y: titleOrigin.y + w * 0.135), titleFont, .white)
        text("Open-air concerts · July 12–14", at: CGPoint(x: board.minX + w * 0.08, y: board.maxY - w * 0.12),
             .systemFont(ofSize: w * 0.042, weight: .semibold), UIColor(white: 1, alpha: 0.92))
        context.restoreGState()
        // The selected title, with its handles.
        let selection = CGRect(x: titleOrigin.x - 6, y: titleOrigin.y - 2, width: max(second.width, w * 0.6) + 12, height: w * 0.29)
        stroke(selection, UIColor(demo: 0x2F6BFF), width: 1.5)
        for point in [CGPoint(x: selection.minX, y: selection.minY), CGPoint(x: selection.maxX, y: selection.minY),
                      CGPoint(x: selection.minX, y: selection.maxY), CGPoint(x: selection.maxX, y: selection.maxY),
                      CGPoint(x: selection.midX, y: selection.minY), CGPoint(x: selection.midX, y: selection.maxY)] {
            let handle = CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)
            fill(handle, .white)
            stroke(handle, UIColor(demo: 0x2F6BFF), width: 1.5)
        }
    }

    // MARK: Tables

    func spreadsheet(title: String) {
        fill(CGRect(origin: .zero, size: size), .white)
        titleBar(title, background: UIColor(demo: 0xF6F6F8), foreground: UIColor(demo: 0x3A3B40), line: UIColor(demo: 0xDADBE0))
        let top = Self.titleBar
        fill(CGRect(x: 0, y: top, width: width, height: 40), UIColor(demo: 0xFAFAFB))
        fill(CGRect(x: 12, y: top + 8, width: 52, height: 24), .white, radius: 5)
        stroke(CGRect(x: 12, y: top + 8, width: 52, height: 24), UIColor(demo: 0xD8D9DE), radius: 5)
        text("F7", in: CGRect(x: 12, y: top + 12, width: 52, height: 18), .systemFont(ofSize: 12.5, weight: .medium), UIColor(demo: 0x3A3B40), align: .center)
        text("fx", at: CGPoint(x: 76, y: top + 11), .italicSystemFont(ofSize: 14), UIColor(demo: 0x7A7C86))
        text("=SUM(B7:E7)", at: CGPoint(x: 100, y: top + 11), .monospacedSystemFont(ofSize: 13, weight: .regular), UIColor(demo: 0x2A2B30))
        line(CGPoint(x: 0, y: top + 40), CGPoint(x: width, y: top + 40), UIColor(demo: 0xDCDDE2))

        let rows: [[String]] = [
            ["Category", "Jan", "Feb", "Mar", "Apr", "Total"],
            ["Rent", "1,450", "1,450", "1,450", "1,450", "5,800"],
            ["Groceries", "420", "395", "450", "410", "1,675"],
            ["Travel", "120", "860", "90", "240", "1,310"],
            ["Fun", "180", "210", "150", "260", "800"],
            ["Savings", "600", "500", "650", "700", "2,450"],
            ["Total", "2,770", "3,415", "2,790", "3,060", "12,035"],
        ]
        let rowHeader: CGFloat = 34
        let columnWidths: [CGFloat] = [118, 78, 78, 78, 78, 90]
        let headerHeight: CGFloat = 24
        let rowHeight: CGFloat = 30
        let gridTop = top + 41
        let gridWidth = rowHeader + columnWidths.reduce(0, +)
        let shownWidth = min(width, gridWidth)
        fill(CGRect(x: 0, y: gridTop, width: width, height: headerHeight), UIColor(demo: 0xF2F2F5))
        var x = rowHeader
        for (index, column) in columnWidths.enumerated() where x < width {
            text(String(UnicodeScalar(UInt8(65 + index))), in: CGRect(x: x, y: gridTop + 4, width: column, height: 16),
                 .systemFont(ofSize: 11.5, weight: .medium), UIColor(demo: 0x7A7C86), align: .center)
            x += column
        }
        for row in 0..<(rows.count + 3) {
            let y = gridTop + headerHeight + CGFloat(row) * rowHeight
            guard y < height else { break }
            fill(CGRect(x: 0, y: y, width: rowHeader, height: rowHeight), UIColor(demo: 0xF2F2F5))
            text("\(row + 1)", in: CGRect(x: 0, y: y + 7, width: rowHeader, height: 16), .systemFont(ofSize: 11.5), UIColor(demo: 0x7A7C86), align: .center)
            line(CGPoint(x: 0, y: y + rowHeight), CGPoint(x: shownWidth, y: y + rowHeight), UIColor(demo: 0xE6E7EB))
            guard row < rows.count else { continue }
            x = rowHeader
            for (column, value) in rows[row].enumerated() where x < width {
                let bold = row == 0 || row == rows.count - 1
                let isNumber = column > 0 && row > 0
                if row == rows.count - 1 { fill(CGRect(x: x, y: y, width: columnWidths[column], height: rowHeight), UIColor(demo: 0xF4F8FF)) }
                text(value, in: CGRect(x: x + 8, y: y + 7, width: columnWidths[column] - 16, height: 18),
                     .systemFont(ofSize: 13, weight: bold ? .semibold : .regular), UIColor(demo: 0x2A2B30), align: isNumber ? .right : .left)
                x += columnWidths[column]
            }
        }
        x = rowHeader
        for column in columnWidths where x < width {
            x += column
            line(CGPoint(x: x, y: gridTop), CGPoint(x: x, y: gridTop + headerHeight + CGFloat(rows.count + 3) * rowHeight), UIColor(demo: 0xE6E7EB))
        }
        // F7 is selected.
        if gridWidth <= width {
            let selected = CGRect(x: rowHeader + columnWidths.dropLast().reduce(0, +), y: gridTop + headerHeight + 6 * rowHeight, width: columnWidths[5], height: rowHeight)
            stroke(selected, UIColor(demo: 0x2F6BFF), width: 2)
        }
        // The chart beside the grid, or under it.
        let chartTop = gridTop + headerHeight + CGFloat(rows.count + 3) * rowHeight + 20
        let chart: CGRect = gridWidth + 300 < width
            ? CGRect(x: gridWidth + 24, y: gridTop + 16, width: width - gridWidth - 48, height: min(340, height - gridTop - 40))
            : CGRect(x: 16, y: chartTop, width: width - 32, height: min(320, height - chartTop - 16))
        guard chart.height > 120 else { return }
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 4), blur: 14, color: UIColor.black.withAlphaComponent(0.08).cgColor)
        fill(chart, .white, radius: 12)
        context.restoreGState()
        stroke(chart, UIColor(demo: 0xE3E4E8), radius: 12)
        text("Spending by month", at: CGPoint(x: chart.minX + 18, y: chart.minY + 14), .systemFont(ofSize: 15, weight: .bold), UIColor(demo: 0x2A2B30))
        let series: [(String, UInt32, [Double])] = [
            ("Rent", 0x5B8DEF, [1450, 1450, 1450, 1450]), ("Groceries", 0x34C3A0, [420, 395, 450, 410]),
            ("Travel", 0xF5A623, [120, 860, 90, 240]), ("Fun", 0xEF5DA8, [180, 210, 150, 260]),
        ]
        var legendX = chart.minX + 18
        for item in series {
            circle(CGPoint(x: legendX + 5, y: chart.minY + 48), 5, UIColor(demo: item.1))
            legendX += 14 + text(item.0, at: CGPoint(x: legendX + 14, y: chart.minY + 40), .systemFont(ofSize: 12), UIColor(demo: 0x5A5C66)).width + 16
        }
        let plot = CGRect(x: chart.minX + 24, y: chart.minY + 72, width: chart.width - 48, height: chart.height - 110)
        let maximum = 3600.0
        let months = ["Jan", "Feb", "Mar", "Apr"]
        let slot = plot.width / CGFloat(months.count)
        for (month, name) in months.enumerated() {
            var bottom = plot.maxY
            let barWidth = min(56, slot * 0.5)
            let barX = plot.minX + slot * CGFloat(month) + (slot - barWidth) / 2
            for (index, item) in series.enumerated() {
                let barHeight = plot.height * item.2[month] / maximum
                let rect = CGRect(x: barX, y: bottom - barHeight, width: barWidth, height: barHeight)
                fill(rect, UIColor(demo: item.1), radius: index == series.count - 1 ? 4 : 0)
                bottom -= barHeight
            }
            text(name, in: CGRect(x: plot.minX + slot * CGFloat(month), y: plot.maxY + 8, width: slot, height: 16),
                 .systemFont(ofSize: 12, weight: .medium), UIColor(demo: 0x7A7C86), align: .center)
        }
    }

    // MARK: Writer

    func writer(title: String, document: String) {
        fill(CGRect(origin: .zero, size: size), UIColor(demo: 0xECEEF2))
        titleBar(title, background: UIColor(demo: 0xF6F6F8), foreground: UIColor(demo: 0x3A3B40), line: UIColor(demo: 0xDADBE0))
        let top = Self.titleBar
        fill(CGRect(x: 0, y: top, width: width, height: 42), UIColor(demo: 0xFAFAFB))
        line(CGPoint(x: 0, y: top + 42), CGPoint(x: width, y: top + 42), UIColor(demo: 0xDCDDE2))
        fill(CGRect(x: 12, y: top + 9, width: 84, height: 24), UIColor(demo: 0xEFF0F3), radius: 6)
        text("Body", at: CGPoint(x: 22, y: top + 13), .systemFont(ofSize: 12.5, weight: .medium), UIColor(demo: 0x2A2B30))
        symbol("chevron.down", center: CGPoint(x: 84, y: top + 21), size: 9, UIColor(demo: 0x7A7C86), weight: .bold)
        for (index, name) in ["bold", "italic", "underline", "list.bullet", "checklist", "photo"].enumerated() {
            let x = 124 + CGFloat(index) * 36
            guard x < width - 20 else { break }
            symbol(name, center: CGPoint(x: x, y: top + 21), size: 14, UIColor(demo: 0x4A4C55))
        }
        let narrow = width < 600
        let pageWidth = narrow ? width - 24 : min(width - 64, 680)
        let page = CGRect(x: (width - pageWidth) / 2, y: top + 42 + (narrow ? 12 : 22), width: pageWidth, height: height)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 4), blur: 16, color: UIColor.black.withAlphaComponent(0.1).cgColor)
        fill(page, .white, radius: 4)
        context.restoreGState()
        let inset: CGFloat = narrow ? 22 : 48
        let column = page.insetBy(dx: inset, dy: 0)
        var y = page.minY + (narrow ? 26 : 44)
        let heading = UIFont.systemFont(ofSize: narrow ? 24 : 30, weight: .bold)
        text("Iceland in March", in: CGRect(x: column.minX, y: y, width: column.width, height: heading.lineHeight * 1.2), heading, UIColor(demo: 0x1C1D22))
        y += heading.lineHeight * 1.2 + 4
        text("Updated today · 4 min read", at: CGPoint(x: column.minX, y: y), .systemFont(ofSize: 13), UIColor(demo: 0x8A8C96))
        y += 34

        let body = NSMutableAttributedString()
        let bodyFont = UIFont.systemFont(ofSize: narrow ? 15 : 16)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        paragraph.paragraphSpacing = 4
        let lines = document.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            let isHeading = Self.headings.contains(line)
            let font = isHeading ? UIFont.systemFont(ofSize: narrow ? 17 : 18, weight: .bold) : bodyFont
            let color = line.hasPrefix("☑") ? UIColor(demo: 0x8A8C96) : UIColor(demo: 0x2A2D34)
            body.append(NSAttributedString(string: line + (index < lines.count - 1 ? "\n" : ""),
                                           attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]))
        }
        // The caret at the end of the text.
        body.append(NSAttributedString(string: "|", attributes: [.font: UIFont.systemFont(ofSize: narrow ? 17 : 18, weight: .light),
                                                                 .foregroundColor: UIColor(demo: 0x2F6BFF), .paragraphStyle: paragraph]))
        body.draw(with: CGRect(x: column.minX, y: y, width: column.width, height: height - y), options: [.usesLineFragmentOrigin], context: nil)
    }

    // MARK: Shell

    func terminal(title: String) {
        fill(CGRect(origin: .zero, size: size), UIColor(demo: 0x16171C))
        titleBar(title, background: UIColor(demo: 0x24252B), foreground: UIColor(demo: 0xB9BCC6), line: .black)
        let fontSize: CGFloat = width < 560 ? 11.5 : 13
        let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let bold = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
        let lineHeight = fontSize * 1.55
        let prompt: [(String, UInt32, Bool)] = [("~/weather", 0x5CC8FF, true), (" main", 0xC792EA, false), (" ❯ ", 0x7AE582, true)]
        let output: [[(String, UInt32, Bool)]] = [
            prompt + [("swift build", 0xF2F3F5, false)],
            [("Building for debugging...", 0x9EA2AE, false)],
            [("[12/12] Compiling Weather WeatherView.swift", 0x9EA2AE, false)],
            [("Build complete! ", 0x7AE582, true), ("(3.42s)", 0x9EA2AE, false)],
            prompt + [("swift test", 0xF2F3F5, false)],
            [("◇ Test run started.", 0x9EA2AE, false)],
            [("✔ ", 0x7AE582, true), ("Forecast · rain chance", 0xF2F3F5, false), (" (0.004s)", 0x6E7280, false)],
            [("✔ ", 0x7AE582, true), ("Forecast · wind speed", 0xF2F3F5, false), (" (0.002s)", 0x6E7280, false)],
            [("✔ ", 0x7AE582, true), ("City list · search", 0xF2F3F5, false), (" (0.011s)", 0x6E7280, false)],
            [("✔ ", 0x7AE582, true), ("City list · favourites", 0xF2F3F5, false), (" (0.003s)", 0x6E7280, false)],
            [("✔ ", 0x7AE582, true), ("Fetch · offline cache", 0xF2F3F5, false), (" (0.019s)", 0x6E7280, false)],
            [("✔ Test run with 24 tests passed ", 0x7AE582, true), ("after 0.318 seconds.", 0x9EA2AE, false)],
            prompt + [("git push", 0xF2F3F5, false)],
            [("To github.com:me/weather.git", 0x9EA2AE, false)],
            [("   4f2a9c1..b81e07d  main -> main", 0x9EA2AE, false)],
            prompt,
        ]
        var y = Self.titleBar + 12
        for (index, line) in output.enumerated() {
            guard y < height - lineHeight else { break }
            var x: CGFloat = 14
            for (piece, color, isBold) in line {
                x += text(piece, at: CGPoint(x: x, y: y), isBold ? bold : font, UIColor(demo: color)).width
            }
            if index == output.count - 1 {
                fill(CGRect(x: x + 1, y: y + 1, width: fontSize * 0.62, height: lineHeight - 4), UIColor(demo: 0xF2F3F5, alpha: 0.85))
            }
            y += lineHeight
        }
    }

    // MARK: Gallery

    func gallery(title: String) {
        fill(CGRect(origin: .zero, size: size), .white)
        titleBar(title, background: UIColor(demo: 0xF6F6F8), foreground: UIColor(demo: 0x3A3B40), line: UIColor(demo: 0xDADBE0))
        let top = Self.titleBar
        var left: CGFloat = 0
        if width >= 820 {
            left = 196
            fill(CGRect(x: 0, y: top, width: left, height: height - top), UIColor(demo: 0xF4F4F6))
            let sections: [(String, [(String, String)])] = [
                ("Library", [("Photos", "photo.on.rectangle"), ("Favourites", "heart"), ("Recents", "clock")]),
                ("Albums", [("Iceland", "mountain.2"), ("Lisbon", "sun.max"), ("Family", "person.2")]),
            ]
            var y = top + 16
            for (name, items) in sections {
                text(name, at: CGPoint(x: 16, y: y), .systemFont(ofSize: 11.5, weight: .bold), UIColor(demo: 0x8A8C96))
                y += 24
                for item in items {
                    if item.0 == "Iceland" { fill(CGRect(x: 8, y: y - 4, width: left - 16, height: 26), UIColor(demo: 0xDCE5FF), radius: 6) }
                    symbol(item.1, center: CGPoint(x: 26, y: y + 9), size: 13, UIColor(demo: 0x2F6BFF))
                    text(item.0, at: CGPoint(x: 44, y: y + 1), .systemFont(ofSize: 13), UIColor(demo: 0x2A2B30))
                    y += 28
                }
                y += 12
            }
        }
        text("Iceland", at: CGPoint(x: left + 16, y: top + 12), .systemFont(ofSize: 20, weight: .bold), UIColor(demo: 0x1C1D22))
        text("128 photos · March", at: CGPoint(x: left + 16, y: top + 40), .systemFont(ofSize: 12.5), UIColor(demo: 0x8A8C96))
        let gridTop = top + 66
        let columns = width - left < 560 ? 2 : (width - left > 1000 ? 5 : 4)
        let spacing: CGFloat = 3
        let tile = (width - left - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        var index = 0
        var y = gridTop
        while y < height {
            for column in 0..<columns {
                let rect = CGRect(x: left + CGFloat(column) * (tile + spacing), y: y, width: tile, height: tile)
                landscape(index, in: rect)
                index += 1
            }
            y += tile + spacing
        }
    }

    /// A made-up photo: sky, sun or aurora, and two rows of mountains.
    func landscape(_ index: Int, in rect: CGRect) {
        let palettes: [[UInt32]] = [
            [0x0B1E3F, 0x274B7A, 0x1B2C45, 0x0E1726, 0x5CFFB0],
            [0xFF9E6D, 0xFFD6A5, 0x8C5A6E, 0x3E2A47, 0xFFF2C6],
            [0x7FB8E6, 0xDDEFFF, 0x9AAFC4, 0x5D7185, 0xFFFFFF],
            [0x2B1B4E, 0xC2557A, 0x4B2E5E, 0x24173A, 0xFFD27F],
            [0x9ED3E8, 0xF3FAFF, 0xB7C9D6, 0x6F8797, 0xFFFFFF],
            [0x061428, 0x173B5C, 0x14243A, 0x0A1220, 0x7DF9FF],
            [0xF6B26B, 0xFDE3B4, 0x7A6A63, 0x40393A, 0xFFF6D8],
            [0x4D7EA8, 0xB9D7EA, 0x5E7C8F, 0x2F4555, 0xFFFFFF],
        ]
        let colors = palettes[index % palettes.count]
        context.saveGState()
        UIBezierPath(rect: rect).addClip()
        Self.gradient(context, [UIColor(demo: colors[0]), UIColor(demo: colors[1])], from: CGPoint(x: rect.midX, y: rect.minY), to: CGPoint(x: rect.midX, y: rect.maxY))
        var seed = UInt64(index * 7919 + 17)
        func random() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((seed >> 33) % 1000) / 1000
        }
        if index % palettes.count == 0 || index % palettes.count == 5 {
            for band in 0..<3 {
                let path = UIBezierPath()
                let base = rect.minY + rect.height * (0.18 + CGFloat(band) * 0.09)
                path.move(to: CGPoint(x: rect.minX, y: base))
                path.addCurve(to: CGPoint(x: rect.maxX, y: base - rect.height * 0.05),
                              controlPoint1: CGPoint(x: rect.minX + rect.width * 0.3, y: base - rect.height * 0.18),
                              controlPoint2: CGPoint(x: rect.minX + rect.width * 0.7, y: base + rect.height * 0.14))
                path.lineWidth = rect.height * 0.05
                UIColor(demo: colors[4], alpha: 0.35 - Double(band) * 0.08).setStroke()
                path.stroke()
            }
        } else {
            circle(CGPoint(x: rect.minX + rect.width * (0.25 + random() * 0.5), y: rect.minY + rect.height * (0.25 + random() * 0.15)),
                   rect.width * 0.09, UIColor(demo: colors[4], alpha: 0.9))
        }
        for (row, color) in [colors[2], colors[3]].enumerated() {
            let path = UIBezierPath()
            let base = rect.minY + rect.height * (row == 0 ? 0.62 : 0.78)
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: base))
            let peaks = 3 + Int(random() * 3)
            for peak in 0..<peaks {
                let x0 = rect.minX + rect.width * CGFloat(peak) / CGFloat(peaks)
                let x1 = rect.minX + rect.width * CGFloat(peak + 1) / CGFloat(peaks)
                path.addLine(to: CGPoint(x: (x0 + x1) / 2 + (random() - 0.5) * rect.width * 0.08, y: base - rect.height * (0.12 + random() * 0.2)))
                path.addLine(to: CGPoint(x: x1, y: base - rect.height * random() * 0.05))
            }
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.close()
            UIColor(demo: color).setFill()
            path.fill()
        }
        context.restoreGState()
    }

    // MARK: Desktop

    func wallpaper() {
        Self.gradient(context, [UIColor(demo: 0x15235E), UIColor(demo: 0x5B3BB0), UIColor(demo: 0xE0708C)],
                      from: CGPoint(x: 0, y: 0), to: CGPoint(x: width, y: height))
        circle(CGPoint(x: width * 0.78, y: height * 0.22), width * 0.28, UIColor(demo: 0xFF9BB3, alpha: 0.18))
        circle(CGPoint(x: width * 0.15, y: height * 0.85), width * 0.3, UIColor(demo: 0x6FA8FF, alpha: 0.16))
    }

    func menuBar() {
        let bar: CGFloat = 26
        fill(CGRect(x: 0, y: 0, width: width, height: bar), UIColor(white: 1, alpha: 0.22))
        symbol("apple.logo", center: CGPoint(x: 22, y: bar / 2), size: 14, .white, weight: .medium)
        var x: CGFloat = 44
        for (index, item) in ["Codepad", "File", "Edit", "View", "Window", "Help"].enumerated() {
            x += text(item, at: CGPoint(x: x, y: 5), .systemFont(ofSize: 13.5, weight: index == 0 ? .bold : .regular), .white).width + 20
        }
        let clock = "Thu 11 Dec  9:41"
        let clockFont = UIFont.systemFont(ofSize: 13.5, weight: .medium)
        let clockWidth = (clock as NSString).size(withAttributes: [.font: clockFont]).width
        text(clock, at: CGPoint(x: width - clockWidth - 16, y: 5), clockFont, .white)
        symbol("wifi", center: CGPoint(x: width - clockWidth - 40, y: bar / 2), size: 13, .white, weight: .semibold)
        symbol("battery.75percent", center: CGPoint(x: width - clockWidth - 74, y: bar / 2), size: 14, .white)
    }

    func dock(_ icons: [DemoContent.IconStyle], running: [Bool]) {
        let side: CGFloat = 54
        let gap: CGFloat = 10
        let dockWidth = CGFloat(icons.count) * (side + gap) + gap
        let dock = CGRect(x: (width - dockWidth) / 2, y: height - side - 26, width: dockWidth, height: side + 18)
        fill(dock, UIColor(white: 1, alpha: 0.24), radius: 22)
        stroke(dock, UIColor(white: 1, alpha: 0.35), radius: 22)
        for (index, style) in icons.enumerated() {
            let rect = CGRect(x: dock.minX + gap + CGFloat(index) * (side + gap), y: dock.minY + 7, width: side, height: side)
            DemoContent.drawIcon(style, in: rect, context: context)
            if running[index] { circle(CGPoint(x: rect.midX, y: dock.maxY - 4), 2, UIColor(white: 1, alpha: 0.85)) }
        }
    }
}

/// The Swift file Codepad shows, coloured like an editor would.
private enum SwiftSample {
    static let lines = """
    import SwiftUI

    struct WeatherView: View {
        let city: City
        @State private var forecast: [Day] = []

        var body: some View {
            NavigationStack {
                List(forecast) { day in
                    HStack {
                        Image(systemName: day.symbol)
                            .foregroundStyle(.orange)
                        Text(day.name)
                        Spacer()
                        Text("\\(day.high)°")
                            .bold()
                    }
                }
                .navigationTitle(city.name)
                .task { forecast = await city.load() }
            }
        }
    }

    // Seven days, refreshed every hour.
    extension City {
        func load() async -> [Day] {
            let url = URL(string: "https://example.com/\\(id)")!
            return (try? await Fetch.json(url)) ?? []
        }
    }
    """.components(separatedBy: "\n")

    private static let keywords: Set<String> = ["import", "struct", "let", "var", "some", "private", "func", "return", "try", "await", "async", "extension", "in"]

    static func tokens(_ line: String) -> [(String, UInt32)] {
        let plain: UInt32 = 0xDFDFE3
        if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { return [(line, 0x7F8C98)] }
        var result: [(String, UInt32)] = []
        var current = ""
        var inString = false
        var previous: Character = " "
        func flush() {
            guard !current.isEmpty else { return }
            let color: UInt32
            if keywords.contains(current) { color = 0xFF7AB2 }
            else if current.hasPrefix("@") { color = 0xFFA14F }
            else if let first = current.first, first.isUppercase { color = 0x7DD3FC }
            else if let first = current.first, first.isNumber { color = 0xD9C97C }
            else if previous == "." { color = 0x67D4B6 }
            else { color = plain }
            result.append((current, color))
            current = ""
        }
        for character in line {
            if inString {
                current.append(character)
                if character == "\"" {
                    result.append((current, 0xFF8170))
                    current = ""
                    inString = false
                }
            } else if character == "\"" {
                flush()
                current = "\""
                inString = true
            } else if character.isLetter || character.isNumber || character == "_" || character == "@" {
                current.append(character)
            } else {
                flush()
                previous = character
                result.append((String(character), plain))
            }
        }
        if inString { result.append((current, 0xFF8170)) } else { flush() }
        return result
    }
}
#endif
