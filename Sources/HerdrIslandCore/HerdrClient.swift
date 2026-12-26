import Foundation

public struct Snapshot: Decodable, Sendable {
    public struct Agent: Decodable, Sendable {
        public struct Session: Decodable, Sendable {
            public var value: String
        }

        public var terminalId: String
        public var paneId: String
        public var workspaceId: String
        public var agentStatus: String
        public var agent: String?
        public var name: String?
        public var terminalTitleStripped: String?
        public var foregroundCwd: String?
        public var cwd: String?
        public var agentSession: Session?
        public var completionSeq: UInt64?
    }

    public struct Workspace: Decodable, Sendable {
        public var workspaceId: String
        public var label: String
    }

    public var agents: [Agent]
    public var workspaces: [Workspace]

    public static func decode(response: Data) throws -> Snapshot {
        struct Response: Decodable {
            struct Result: Decodable { var snapshot: Snapshot }
            var result: Result
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Response.self, from: response).result.snapshot
    }
}

public struct HerdrError: Error {
    public var code: String
}

public struct HerdrClient: Sendable {
    public let socketPath: String

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        socketPath = environment["HERDR_SOCKET_PATH"]
            ?? NSHomeDirectory() + "/.config/herdr/herdr.sock"
    }

    // These block, so call them off the main thread.

    public func snapshot() throws -> Snapshot {
        try Snapshot.decode(response: request("session.snapshot"))
    }

    public func focus(paneId: String) throws {
        struct Response: Decodable {
            struct Failure: Decodable { var code: String }
            var error: Failure?
        }
        let response = try request("agent.focus", params: ["target": paneId])
        if let error = try JSONDecoder().decode(Response.self, from: response).error {
            throw HerdrError(code: error.code)
        }
    }

    /// Herdr answers one request per connection with one line of JSON.
    private func request(_ method: String, params: [String: String] = [:]) throws -> Data {
        struct Request: Encodable {
            var id = "herdr-island"
            var method: String
            var params: [String: String]
        }
        let request = try JSONEncoder().encode(Request(method: method, params: params)) + [UInt8(ascii: "\n")]

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw posixError() }
        defer { close(fd) }

        var timeout = timeval(tv_sec: 2, tv_usec: 0)
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(socketPath.utf8)
        guard path.count < MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { throw posixError() }

        let sent = request.withUnsafeBytes { send(fd, $0.baseAddress, $0.count, 0) }
        guard sent == request.count else { throw posixError() }

        var response = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while response.last != UInt8(ascii: "\n") {
            let count = recv(fd, &buffer, buffer.count, 0)
            guard count >= 0 else { throw posixError() }
            if count == 0 { break }
            response.append(contentsOf: buffer[..<count])
        }
        return response
    }

    private func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
