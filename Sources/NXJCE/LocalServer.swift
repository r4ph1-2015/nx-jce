import Foundation
import Network

public final class LocalServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.nxjce.local-server")
    private let engine: ControllerEngine
    private let appState: AppStateStore
    private let root: URL
    private var listener: NWListener?
    private var clients: [ObjectIdentifier: NWConnection] = [:]
    public let sessionToken: String
    public let port: UInt16 = 8765

    public init(engine: ControllerEngine, appState: AppStateStore, root: URL) {
        self.engine = engine
        self.appState = appState
        self.root = root
        self.sessionToken = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        engine.observe { [weak self] _ in self?.broadcast() }
    }

    public func start() throws {
        let listener = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: port)!)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.stateUpdateHandler = { state in
            if case .failed(let error) = state { NSLog("NX-JCE local server failed: %@", error.localizedDescription) }
        }
        listener.start(queue: queue)
    }

    public func stop() {
        listener?.cancel(); listener = nil
        clients.values.forEach { $0.cancel() }
        clients.removeAll()
    }

    public var url: URL { URL(string: "http://127.0.0.1:\(port)/?token=\(sessionToken)")! }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHTTP(on: connection)
    }

    private func receiveHTTP(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, let data, !data.isEmpty, error == nil else { connection.cancel(); return }
            guard let request = String(data: data, encoding: .utf8), request.contains("\r\n\r\n") else {
                if !isComplete { self.receiveHTTP(on: connection) } else { connection.cancel() }
                return
            }
            let lines = request.components(separatedBy: "\r\n")
            let first = lines.first ?? ""
            let headers = Dictionary(uniqueKeysWithValues: lines.dropFirst().compactMap { line -> (String, String)? in
                let pair = line.split(separator: ":", maxSplits: 1).map(String.init)
                guard pair.count == 2 else { return nil }
                return (pair[0].lowercased(), pair[1].trimmingCharacters(in: .whitespaces))
            })
            let parts = first.split(separator: " ").map(String.init)
            guard parts.count >= 2 else { connection.cancel(); return }
            let path = parts[1]
            let queryToken = URLComponents(string: "http://127.0.0.1\(path)")?.queryItems?.first(where: { $0.name == "token" })?.value
            if headers["upgrade"]?.lowercased() == "websocket" && queryToken == self.sessionToken && self.validWebSocketOrigin(headers["origin"]) {
                self.upgrade(connection, headers: headers)
            } else {
                self.serve(path: path, headers: headers, on: connection)
            }
        }
    }

    private func validWebSocketOrigin(_ origin: String?) -> Bool {
        guard let origin else { return true }
        return origin == "http://127.0.0.1:\(port)" || origin == "http://localhost:\(port)"
    }

    private func upgrade(_ connection: NWConnection, headers: [String: String]) {
        guard let key = headers["sec-websocket-key"] else { connection.cancel(); return }
        let accept = WebSocketHandshake.accept(for: key)
        let response = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] _ in
            guard let self else { return }
            self.clients[ObjectIdentifier(connection)] = connection
            self.sendState(to: connection)
            self.receiveWebSocket(on: connection)
        })
    }

    private func receiveWebSocket(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 2, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, let data, error == nil, !data.isEmpty else {
                self?.remove(connection); return
            }
            if let message = WebSocketFrame.decodeText(data) { self.handle(message) }
            if !isComplete { self.receiveWebSocket(on: connection) } else { self.remove(connection) }
        }
    }

    private func handle(_ message: String) {
        guard let data = message.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let type = object["type"] as? String else { return }
        switch type {
        case "setCapture": engine.setCapture(object["enabled"] as? Bool ?? false)
        case "setMouseMode": engine.setMouseMode(object["enabled"] as? Bool ?? false)
        case "emergencyStop": engine.emergencyStop()
        case "profile": engine.setProfile(object["name"] as? String ?? "Default")
        case "button": engine.apply(InputEvent(type: "button", name: object["name"] as? String, value: (object["pressed"] as? Bool ?? false) ? 1 : 0))
        case "dpad": engine.apply(InputEvent(type: "dpad", name: object["direction"] as? String ?? "center"))
        case "stick": engine.apply(InputEvent(type: "stick", name: object["stick"] as? String, x: object["x"] as? Double, y: object["y"] as? Double))
        default: break
        }
    }

    private func serve(path: String, headers: [String: String], on connection: NWConnection) {
        let requestPath = path.split(separator: "?").first.map(String.init) ?? "/"
        if requestPath == "/api/state" {
            let body = StateSerialization.encode(engine: engine, store: appState)
            sendHTTP(status: "200 OK", contentType: "application/json", body: body, on: connection)
            return
        }
        if let token = URLComponents(string: "http://127.0.0.1\(path)")?.queryItems?.first(where: { $0.name == "token" })?.value, token != sessionToken {
            sendHTTP(status: "403 Forbidden", contentType: "text/plain", body: Data("Invalid session token".utf8), on: connection); return
        }
        let resource = requestPath == "/" ? "index.html" : String(requestPath.dropFirst())
        let safe = resource.components(separatedBy: "/").filter { $0 != ".." && !$0.isEmpty }.joined(separator: "/")
        let file = root.appendingPathComponent(safe)
        guard let body = try? Data(contentsOf: file) else {
            sendHTTP(status: "404 Not Found", contentType: "text/plain", body: Data("Not found".utf8), on: connection); return
        }
        sendHTTP(status: "200 OK", contentType: mimeType(for: file.pathExtension), body: body, on: connection)
    }

    private func sendHTTP(status: String, contentType: String, body: Data, on connection: NWConnection) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(header.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func sendState(to connection: NWConnection) {
        connection.send(content: WebSocketFrame.text(StateSerialization.encode(engine: engine, store: appState)), completion: .contentProcessed { _ in })
    }

    private func broadcast() {
        let frame = WebSocketFrame.text(StateSerialization.encode(engine: engine, store: appState))
        clients.values.forEach { connection in connection.send(content: frame, completion: .contentProcessed { _ in }) }
    }

    private func remove(_ connection: NWConnection) {
        clients.removeValue(forKey: ObjectIdentifier(connection)); connection.cancel()
    }

    private func mimeType(for ext: String) -> String {
        switch ext.lowercased() { case "html": return "text/html; charset=utf-8"; case "js": return "text/javascript; charset=utf-8"; case "css": return "text/css; charset=utf-8"; case "svg": return "image/svg+xml"; case "json": return "application/json"; default: return "application/octet-stream" }
    }
}

private enum WebSocketHandshake {
    static func accept(for key: String) -> String {
        // RFC 6455 uses SHA-1 here. CryptoKit is unnecessary for the tiny server;
        // the pure Swift implementation keeps the Command Line Tools build self-contained.
        SHA1.digest(Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8)).base64EncodedString()
    }
}

private enum WebSocketFrame {
    static func text(_ data: Data) -> Data {
        var frame = Data([0x81])
        if data.count < 126 {
            frame.append(UInt8(data.count))
        } else if data.count <= 65_535 {
            frame.append(126)
            frame.append(UInt8(data.count >> 8)); frame.append(UInt8(data.count & 0xff))
        } else {
            frame.append(127)
            let length = UInt64(data.count)
            for shift in stride(from: 56, through: 0, by: -8) { frame.append(UInt8((length >> UInt64(shift)) & 0xff)) }
        }
        return frame + data
    }

    static func decodeText(_ data: Data) -> String? {
        guard data.count >= 2, data[0] & 0x0f == 1 else { return nil }
        var index = 2
        var length = Int(data[1] & 0x7f)
        if length == 126 { guard data.count >= 4 else { return nil }; length = Int(data[2]) << 8 | Int(data[3]); index = 4 }
        if length == 127 { return nil }
        guard data[1] & 0x80 != 0, data.count >= index + 4 + length else { return nil }
        let mask = Array(data[index..<index + 4]); index += 4
        let payload = data[index..<index + length].enumerated().map { $0.element ^ mask[$0.offset % 4] }
        return String(data: Data(payload), encoding: .utf8)
    }
}

private enum SHA1 {
    static func digest(_ data: Data) -> Data {
        var bytes = Array(data) + [0x80]
        while bytes.count % 64 != 56 { bytes.append(0) }
        let bitLength = UInt64(data.count) * 8
        bytes += (0..<8).reversed().map { UInt8((bitLength >> (UInt64($0) * 8)) & 0xff) }
        var h: [UInt32] = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0]
        for chunkStart in stride(from: 0, to: bytes.count, by: 64) {
            var w = Array(repeating: UInt32(0), count: 80)
            for i in 0..<16 { let j = chunkStart + i * 4; w[i] = UInt32(bytes[j]) << 24 | UInt32(bytes[j+1]) << 16 | UInt32(bytes[j+2]) << 8 | UInt32(bytes[j+3]) }
            for i in 16..<80 { w[i] = (w[i-3] ^ w[i-8] ^ w[i-14] ^ w[i-16]).rotatedLeft(1) }
            var (a,b,c,d,e) = (h[0],h[1],h[2],h[3],h[4])
            for i in 0..<80 {
                let f: UInt32, k: UInt32
                switch i { case 0..<20: f = (b & c) | ((~b) & d); k = 0x5A827999; case 20..<40: f = b ^ c ^ d; k = 0x6ED9EBA1; case 40..<60: f = (b & c) | (b & d) | (c & d); k = 0x8F1BBCDC; default: f = b ^ c ^ d; k = 0xCA62C1D6 }
                let temp = a.rotatedLeft(5) &+ f &+ e &+ k &+ w[i]
                e = d; d = c; c = b.rotatedLeft(30); b = a; a = temp
            }
            h[0] &+= a; h[1] &+= b; h[2] &+= c; h[3] &+= d; h[4] &+= e
        }
        var output = Data(); h.forEach { value in output.append(contentsOf: [UInt8(value >> 24), UInt8(value >> 16), UInt8(value >> 8), UInt8(value)]) }; return output
    }
}

private extension UInt32 { func rotatedLeft(_ n: UInt32) -> UInt32 { (self << n) | (self >> (32 - n)) } }
