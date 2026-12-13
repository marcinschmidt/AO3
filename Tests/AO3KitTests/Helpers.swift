import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AO3Kit

func fixture(_ name: String) throws -> String {
    guard let url = Bundle.module.url(forResource: name, withExtension: "html", subdirectory: "Fixtures") else {
        throw AO3Error.parse("missing fixture \(name)")
    }
    return try String(contentsOf: url, encoding: .utf8)
}

/// Transport returning canned responses, recording requests.
final class MockTransport: HTTPTransport, @unchecked Sendable {
    struct Response {
        var status: Int
        var body: String
        var url: URL?
        var headers: [String: String] = [:]
    }

    private let lock = NSLock()
    private var queue: [Response]
    private(set) var requests: [URLRequest] = []
    private(set) var clearedCookies = false

    init(_ responses: [Response]) {
        self.queue = responses
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let response: Response = lock.withLock {
            requests.append(request)
            return queue.isEmpty ? Response(status: 500, body: "") : queue.removeFirst()
        }
        let http = HTTPURLResponse(url: response.url ?? request.url!, statusCode: response.status,
                                   httpVersion: "HTTP/1.1", headerFields: response.headers)!
        return (Data(response.body.utf8), http)
    }

    func clearCookies(for url: URL) {
        lock.withLock { clearedCookies = true }
    }
}

func fastClient(_ transport: MockTransport) -> AO3Client {
    AO3Client(configuration: .init(minimumInterval: 0, maxRetries: 2, maxRetryWait: 1), transport: transport)
}
