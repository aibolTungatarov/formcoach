import Foundation
import Synchronization
@testable import CoachAI

/// Answers requests from a script instead of the network. Each session gets its own script,
/// found by a header, so tests can run in parallel.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    struct Reply: Sendable {
        var status = 200
        var chunks: [Data] = []
        /// Sent after the chunks instead of a normal end.
        var failure: URLError.Code?
        /// Never ends: for cancellation.
        var hangs = false

        static func json(_ text: String, status: Int = 200) -> Reply {
            Reply(status: status, chunks: [Data(text.utf8)])
        }

        static func error(_ code: String, status: Int) -> Reply {
            json(#"{"error":{"code":"\#(code)"}}"#, status: status)
        }

        static func failing(_ code: URLError.Code) -> Reply { Reply(failure: code) }
    }

    struct Request: Sendable {
        var url: String
        var method: String
        var token: String?
        var body: Data

        func json() throws -> NSDictionary {
            try JSONSerialization.jsonObject(with: body) as? NSDictionary ?? [:]
        }
    }

    final class Server: Sendable {
        let id = UUID().uuidString
        private let state: Mutex<(replies: [Reply], requests: [Request])>
        let stopped = Gate()

        init(_ replies: [Reply]) {
            state = Mutex((replies, []))
            StubURLProtocol.servers.withLock { $0[id] = self }
        }

        var requests: [Request] { state.withLock { $0.requests } }

        fileprivate func reply(to request: Request) -> Reply {
            state.withLock {
                $0.requests.append(request)
                return $0.replies.isEmpty ? .error("no_more_replies", status: 500) : $0.replies.removeFirst()
            }
        }

        var model: CloudCoachModel {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [StubURLProtocol.self]
            configuration.httpAdditionalHeaders = [StubURLProtocol.idHeader: id]
            return CloudCoachModel(
                configuration: CloudCoachConfiguration(baseURL: "https://coach.test", appToken: "test-token")!,
                session: URLSession(configuration: configuration),
                retryDelay: .zero
            )
        }
    }

    private static let idHeader = "X-Stub-Server"
    fileprivate static let servers = Mutex<[String: Server]>([:])

    private var server: Server?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let id = request.value(forHTTPHeaderField: Self.idHeader),
              let server = Self.servers.withLock({ $0[id] }), let url = request.url
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        self.server = server
        let reply = server.reply(to: Request(
            url: url.absoluteString,
            method: request.httpMethod ?? "",
            token: request.value(forHTTPHeaderField: CloudCoachModel.tokenHeader),
            body: request.httpBodyStream.map(Self.read) ?? request.httpBody ?? Data()
        ))
        if reply.chunks.isEmpty, let failure = reply.failure {
            client?.urlProtocol(self, didFailWithError: URLError(failure))
            return
        }
        // Without a content type URLSession holds back the first bytes to guess it.
        let isStream = url.path().hasSuffix("chat") && reply.status == 200
        let response = HTTPURLResponse(
            url: url, statusCode: reply.status, httpVersion: nil,
            headerFields: ["Content-Type": isStream ? "text/event-stream" : "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for chunk in reply.chunks { client?.urlProtocol(self, didLoad: chunk) }
        if let failure = reply.failure {
            client?.urlProtocol(self, didFailWithError: URLError(failure))
        } else if !reply.hangs {
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() { server?.stopped.open() }

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            data.append(contentsOf: buffer[..<count])
        }
        return data
    }
}
