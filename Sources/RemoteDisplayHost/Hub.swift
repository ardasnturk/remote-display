#if os(macOS)
import AppKit
import Foundation
import Network
import RemoteDisplayKit

/// Remote Display's local API for Remote Code (docs/HUB_API.md): 127.0.0.1 only, with a token in
/// `control.json` (mode 0600). Remote Code forwards a paired phone's requests here.
public final class Hub: @unchecked Sendable {
    public static let api = 1

    struct Control: Codable {
        var version: Int
        var port: Int
        var token: String
        var pid: Int32
    }

    struct Status: Codable {
        var api: Int
        var version: String
        var macName: String
        var macId: String
        var port: Int?
        var screenRecording: Bool
        var accessibility: Bool
        var devices: Int
    }

    private let host: DisplayHost
    private let token: String
    private let queue = DispatchQueue(label: "remotedisplay.hub")
    private var listener: NWListener?
    private var port: Int?
    private var claimTimer: DispatchSourceTimer?
    private let controlFile = DisplayHost.supportFolder.appendingPathComponent("control.json")

    @MainActor public init(host: DisplayHost) {
        self.host = host
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        token = bytes.map { String(format: "%02x", $0) }.joined()
    }

    public func start() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            self.receive(connection, buffer: Data())
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard let self, case .ready = state, let port = listener.port?.rawValue else { return }
            self.port = Int(port)
            self.claimControl()
        }
        listener.start(queue: queue)
        self.listener = listener
        // Another copy of Remote Display (a second install, or the old one while an update
        // relaunches) may own control.json; take it over once that copy has quit.
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 5, repeating: 5)
        timer.setEventHandler { [weak self] in self?.claimControl() }
        timer.resume()
        claimTimer = timer
    }

    public func stop() {
        claimTimer?.cancel()
        claimTimer = nil
        listener?.cancel()
        listener = nil
        if controlOwner() == getpid() { try? FileManager.default.removeItem(at: controlFile) }
    }

    /// The process that wrote control.json, if the file is there.
    private func controlOwner() -> Int32? {
        guard let data = try? Data(contentsOf: controlFile),
              let control = try? JSONDecoder().decode(Control.self, from: data) else { return nil }
        return control.pid
    }

    /// Writes control.json, unless it is already ours or another running copy owns it.
    private func claimControl() {
        guard let port else { return }
        if let owner = controlOwner(), owner == getpid() || Self.isRemoteDisplay(owner) { return }
        writeControl(port: port)
    }

    /// True while `pid` is a running copy of Remote Display (not a later process with its number).
    private static func isRemoteDisplay(_ pid: Int32) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else { return false }
        return app.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    private func writeControl(port: Int) {
        let control = Control(version: Self.api, port: port, token: token, pid: getpid())
        guard let data = try? JSONEncoder().encode(control) else { return }
        try? FileManager.default.createDirectory(at: DisplayHost.supportFolder, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: controlFile)
        FileManager.default.createFile(atPath: controlFile.path, contents: data, attributes: [.posixPermissions: 0o600])
    }

    struct Request {
        var method: String
        var path: String
        var authorization: String?
        var body: Data
    }

    static func parse(_ data: Data) -> Request? {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        guard first.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        let body = data[end.upperBound...]
        guard body.count >= length else { return nil }
        return Request(method: String(first[0]), path: String(first[1]), authorization: headers["authorization"], body: Data(body.prefix(length)))
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, done, error in
            guard let self, error == nil else { connection.cancel(); return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let request = Self.parse(buffer) {
                Task { await self.handle(request, on: connection) }
            } else if done || buffer.count > 1_000_000 {
                connection.cancel()
            } else {
                self.receive(connection, buffer: buffer)
            }
        }
    }

    private func respond(_ connection: NWConnection, status: Int = 200, json: Data) {
        var data = Data("HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")\r\nContent-Type: application/json\r\nContent-Length: \(json.count)\r\nConnection: close\r\n\r\n".utf8)
        data.append(json)
        connection.send(content: data, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func handle(_ request: Request, on connection: NWConnection) async {
        guard request.authorization == "Bearer \(token)" else {
            respond(connection, status: 401, json: Data(#"{"error":"unauthorized"}"#.utf8))
            return
        }
        let path = request.path.split(separator: "?").first.map(String.init) ?? request.path
        switch (request.method, path) {
        case ("GET", "/v1/status"):
            let status = await MainActor.run {
                host.refreshPermissions()
                return Status(api: Self.api, version: host.version, macName: host.macName, macId: host.macId, port: host.port.map(Int.init),
                              screenRecording: host.screenRecording, accessibility: host.accessibility, devices: host.devices.count)
            }
            respond(connection, json: (try? JSONEncoder().encode(status)) ?? Data())
        case ("POST", "/v1/pair"):
            let pairing = await MainActor.run { host.makePairing() }
            respond(connection, json: (try? JSONEncoder().encode(pairing)) ?? Data())
        case ("POST", "/v1/permissions"):
            await MainActor.run {
                if !host.screenRecording { host.requestScreenRecording() } else if !host.accessibility { host.requestAccessibility() }
            }
            respond(connection, json: Data(#"{"ok":true}"#.utf8))
        default:
            respond(connection, status: 404, json: Data(#"{"error":"not found"}"#.utf8))
        }
    }
}
#endif
