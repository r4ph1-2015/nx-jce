import Foundation
import Network
import CryptoKit

public final class LocalServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.nxjce.local-server")
    private let engine: ControllerEngine
    private let appState: AppStateStore
    private let root: URL
    private let syncController: () -> String
    private var listener: NWListener?
    private var clients: [ObjectIdentifier: NWConnection] = [:]
    private var webSocketBuffers: [ObjectIdentifier: Data] = [:]
    public let sessionToken: String
    public let port: UInt16 = 8765

    public init(engine: ControllerEngine, appState: AppStateStore, root: URL, syncController: @escaping () -> String) {
        self.engine = engine
        self.appState = appState
        self.root = root
        self.syncController = syncController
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
        NSLog("NX-JCE local server starting on 127.0.0.1:%d", port)
    }

    public func stop() {
        listener?.cancel(); listener = nil
        clients.values.forEach { $0.cancel() }
        clients.removeAll()
        webSocketBuffers.removeAll()
        appState.updateDiagnostics { $0.websocketClients = 0 }
    }

    public var url: URL { URL(string: "http://127.0.0.1:\(port)/?token=\(sessionToken)")! }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHTTP(on: connection)
    }

    private func receiveHTTP(on connection: NWConnection, buffer: Data = Data()) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, let data, !data.isEmpty, error == nil else { connection.cancel(); return }
            var accumulated = buffer
            accumulated.append(data)
            let delimiter = Data([13, 10, 13, 10])
            guard let headerEnd = accumulated.range(of: delimiter), let request = String(data: accumulated[..<headerEnd.lowerBound], encoding: .utf8) else {
                if !isComplete { self.receiveHTTP(on: connection, buffer: accumulated) } else { connection.cancel() }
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
            let upgradeHeader = headers["upgrade"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isUpgrade = upgradeHeader == "websocket"
            let validOrigin = self.validWebSocketOrigin(headers["origin"])
            if isUpgrade && queryToken == self.sessionToken && validOrigin {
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
        guard let key = headers["sec-websocket-key"] else {
            connection.cancel()
            return
        }
        let accept = WebSocketHandshake.accept(for: key)
        let response = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] result in
            if result != nil { NSLog("NX-JCE WebSocket upgrade failed: %@", String(describing: result)) }
            guard let self else { return }
            self.clients[ObjectIdentifier(connection)] = connection
            self.webSocketBuffers[ObjectIdentifier(connection)] = Data()
            self.appState.updateDiagnostics { $0.websocketClients = self.clients.count }
            NSLog("NX-JCE WebSocket connected")
            self.sendState(to: connection)
            self.receiveWebSocket(on: connection)
        })
    }

    private func receiveWebSocket(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, let data, error == nil, !data.isEmpty else {
                self?.remove(connection); return
            }
            let id = ObjectIdentifier(connection)
            var buffer = self.webSocketBuffers[id, default: Data()]
            buffer.append(data)
            while let frame = WebSocketFrame.decodeTextFrame(buffer) {
                buffer.removeFirst(frame.consumed)
                if let message = frame.text { self.handle(message) }
            }
            self.webSocketBuffers[id] = buffer
            if !isComplete { self.receiveWebSocket(on: connection) } else { self.remove(connection) }
        }
    }

    private func handle(_ message: String) {
        guard let data = message.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let type = object["type"] as? String else { return }
        switch type {
        case "setCapture": engine.setCapture(object["enabled"] as? Bool ?? false)
        case "setMouseMode": engine.setMouseMode(object["enabled"] as? Bool ?? false)
        case "emergencyStop": engine.emergencyStop()
        case "sync": _ = syncController(); broadcast()
        case "profile": engine.setProfile(object["name"] as? String ?? "Default")
        case "button": engine.apply(InputEvent(type: "button", name: object["name"] as? String, value: (object["pressed"] as? Bool ?? false) ? 1 : 0))
        case "dpad": engine.apply(InputEvent(type: "dpad", name: object["direction"] as? String ?? "center"))
        case "stick": engine.apply(InputEvent(type: "stick", name: object["stick"] as? String, x: object["x"] as? Double, y: object["y"] as? Double))
        default: break
        }
    }

    private func serve(path: String, headers: [String: String], on connection: NWConnection) {
        let requestPath = path.split(separator: "?").first.map(String.init) ?? "/"
        if requestPath == "/api/session" {
            let body = Data("{\"token\":\"\(sessionToken)\",\"url\":\"\(url.absoluteString)\"}".utf8)
            sendHTTP(status: "200 OK", contentType: "application/json", body: body, on: connection)
            return
        }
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
        let id = ObjectIdentifier(connection)
        let removed = clients.removeValue(forKey: id) != nil
        webSocketBuffers.removeValue(forKey: id)
        if removed { appState.updateDiagnostics { $0.websocketClients = clients.count } }
        connection.cancel()
    }

    private func mimeType(for ext: String) -> String {
        switch ext.lowercased() { case "html": return "text/html; charset=utf-8"; case "js": return "text/javascript; charset=utf-8"; case "css": return "text/css; charset=utf-8"; case "svg": return "image/svg+xml"; case "json": return "application/json"; default: return "application/octet-stream" }
    }
}

private enum WebSocketHandshake {
    static func accept(for key: String) -> String {
        let input = Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8)
        return Data(Insecure.SHA1.hash(data: input)).base64EncodedString()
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

    struct DecodedFrame { let text: String?; let consumed: Int }

    static func decodeTextFrame(_ data: Data) -> DecodedFrame? {
        guard data.count >= 2 else { return nil }
        let opcode = data[0] & 0x0f
        if opcode == 8 { return DecodedFrame(text: nil, consumed: data.count) }
        guard opcode == 1 else { return nil }
        var index = 2
        var length = Int(data[1] & 0x7f)
        if length == 126 { guard data.count >= 4 else { return nil }; length = Int(data[2]) << 8 | Int(data[3]); index = 4 }
        if length == 127 { return nil }
        guard data[1] & 0x80 != 0, data.count >= index + 4 + length else { return nil }
        let mask = Array(data[index..<index + 4]); index += 4
        let payload = data[index..<index + length].enumerated().map { $0.element ^ mask[$0.offset % 4] }
        return DecodedFrame(text: String(data: Data(payload), encoding: .utf8), consumed: index + length)
    }
}

