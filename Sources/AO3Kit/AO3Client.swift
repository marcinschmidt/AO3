import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Sends HTTP requests. Abstracted so tests can replace the network.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
    /// Removes stored cookies for the host (used for logout).
    func clearCookies(for url: URL)
}

/// `URLSession`-based transport. Cookies (AO3 login session) are kept in
/// `HTTPCookieStorage.shared`, so a "remember me" login survives app restarts.
public final class URLSessionTransport: HTTPTransport, @unchecked Sendable {
    private let session: URLSession

    public init(configuration: URLSessionConfiguration = .default) {
        configuration.httpCookieStorage = HTTPCookieStorage.shared
        configuration.httpCookieAcceptPolicy = .always
        configuration.httpShouldSetCookies = true
        configuration.timeoutIntervalForRequest = 60
        self.session = URLSession(configuration: configuration)
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: AO3Error.network(error.localizedDescription))
                } else if let http = response as? HTTPURLResponse {
                    continuation.resume(returning: (data ?? Data(), http))
                } else {
                    continuation.resume(throwing: AO3Error.network("Brak odpowiedzi"))
                }
            }
            task.resume()
        }
    }

    public func clearCookies(for url: URL) {
        let storage = HTTPCookieStorage.shared
        for cookie in storage.cookies(for: url) ?? [] {
            storage.deleteCookie(cookie)
        }
    }
}

/// Client for the public AO3 website.
///
/// Every request goes through a throttle (one request per `minimumInterval`)
/// and retries after "429 Too Many Requests" / "503", honouring `Retry-After`.
/// Logging in is optional: it only adds access to works their authors
/// restricted to logged-in users.
public actor AO3Client {
    public static let defaultBaseURL = URL(string: "https://archiveofourown.org")!

    public struct Configuration: Sendable {
        public var baseURL: URL
        public var userAgent: String
        public var minimumInterval: TimeInterval
        public var maxRetries: Int
        /// Upper bound for a single wait after a 429; longer waits fail with `.rateLimited`.
        public var maxRetryWait: TimeInterval

        public init(baseURL: URL = AO3Client.defaultBaseURL,
                    userAgent: String = "AO3Reader/0.1 (personal reading app; iOS)",
                    minimumInterval: TimeInterval = 3,
                    maxRetries: Int = 2,
                    maxRetryWait: TimeInterval = 60) {
            self.baseURL = baseURL
            self.userAgent = userAgent
            self.minimumInterval = minimumInterval
            self.maxRetries = maxRetries
            self.maxRetryWait = maxRetryWait
        }
    }

    public let configuration: Configuration
    private let transport: HTTPTransport
    private var nextSlot = Date.distantPast
    public private(set) var currentUser: String?

    public init(configuration: Configuration = Configuration(), transport: HTTPTransport = URLSessionTransport()) {
        self.configuration = configuration
        self.transport = transport
    }

    // MARK: - Public API

    /// Searches works. `page` is 1-based.
    public func search(_ query: SearchQuery, page: Int = 1) async throws -> SearchPage {
        let html = try await get(query.url(page: page, baseURL: configuration.baseURL))
        return try AO3Parser.parseWorkList(html: html, page: page)
    }

    /// Lists works with a tag (fandom, relationship, character, freeform).
    public func works(tagged tag: String, page: Int = 1) async throws -> SearchPage {
        let html = try await get(AO3Tag.worksURL(for: tag, page: page, baseURL: configuration.baseURL))
        return try AO3Parser.parseWorkList(html: html, page: page)
    }

    /// Metadata of a work (one request, first chapter only).
    public func workInfo(id: Int) async throws -> WorkSummary {
        try await work(id: id, fullWork: false).info
    }

    /// A work with all its chapters (one request thanks to `view_full_work`).
    public func work(id: Int, fullWork: Bool = true) async throws -> WorkDetail {
        var components = URLComponents(url: configuration.baseURL.appendingPathComponent("works/\(id)"),
                                       resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "view_adult", value: "true")]
        if fullWork { components.queryItems?.append(URLQueryItem(name: "view_full_work", value: "true")) }
        let html = try await get(components.url!)
        return try AO3Parser.parseWork(html: html, workID: id)
    }

    /// Chapters `range` of a work (1-based, inclusive). Downloads the full work
    /// once and keeps only the requested chapters, which is kinder to AO3 than
    /// one request per chapter.
    public func work(id: Int, chapters range: ClosedRange<Int>) async throws -> WorkDetail {
        var detail = try await work(id: id, fullWork: true)
        detail.chapters = detail.chapters(in: range)
        return detail
    }

    public func chapterIndex(workID: Int) async throws -> [ChapterRef] {
        let html = try await get(configuration.baseURL.appendingPathComponent("works/\(workID)/navigate"))
        return try AO3Parser.parseChapterIndex(html: html)
    }

    // MARK: - Optional login

    /// Logs into AO3. Credentials are sent to AO3 only.
    @discardableResult
    public func login(username: String, password: String) async throws -> String {
        let loginURL = configuration.baseURL.appendingPathComponent("users/login")
        let page = try await get(loginURL)
        if let user = try AO3Parser.loggedInUser(html: page) {
            currentUser = user
            return user
        }
        guard let token = try AO3Parser.authenticityToken(html: page) else {
            throw AO3Error.parse("Brak tokenu logowania")
        }
        let response = try await post(loginURL, form: [
            ("authenticity_token", token),
            ("user[login]", username),
            ("user[password]", password),
            ("user[remember_me]", "1"),
            ("commit", "Log In"),
        ])
        guard let user = try AO3Parser.loggedInUser(html: response) else {
            throw AO3Error.loginFailed
        }
        currentUser = user
        return user
    }

    /// Checks whether the stored session cookie is still valid.
    public func refreshLoginState() async throws -> String? {
        let html = try await get(configuration.baseURL)
        currentUser = try AO3Parser.loggedInUser(html: html)
        return currentUser
    }

    public func logout() {
        transport.clearCookies(for: configuration.baseURL)
        currentUser = nil
    }

    // MARK: - HTTP

    func get(_ url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        return try await perform(request)
    }

    func post(_ url: URL, form: [(String, String)]) async throws -> String {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formEncode(form).data(using: .utf8)
        return try await perform(request)
    }

    private func perform(_ request: URLRequest) async throws -> String {
        var request = request
        request.setValue(configuration.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        var attempt = 0
        while true {
            try await throttle()
            let (data, response) = try await transport.send(request)
            let finalURL = response.url?.absoluteString ?? ""
            switch response.statusCode {
            case 200..<300:
                // AO3 redirects logged-out visitors of restricted works to the login page.
                if finalURL.contains("restricted=true") { throw AO3Error.restricted }
                return String(decoding: data, as: UTF8.self)
            case 404:
                throw AO3Error.notFound
            case 429, 503:
                let retryAfter = response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
                let wait = retryAfter ?? Double(10 * (attempt + 1))
                guard attempt < configuration.maxRetries, wait <= configuration.maxRetryWait else {
                    throw AO3Error.rateLimited(retryAfter: retryAfter)
                }
                attempt += 1
                try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            default:
                throw AO3Error.http(response.statusCode)
            }
        }
    }

    /// Reserves the next request slot before suspending, so concurrent callers queue up.
    private func throttle() async throws {
        let now = Date()
        let slot = max(now, nextSlot)
        nextSlot = slot.addingTimeInterval(configuration.minimumInterval)
        let delay = slot.timeIntervalSince(now)
        if delay > 0 {
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
    }

    static func formEncode(_ form: [(String, String)]) -> String {
        // ASCII only: CharacterSet.alphanumerics would let "ą" through unencoded.
        let allowed = CharacterSet(charactersIn:
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._*")
        func encode(_ string: String) -> String {
            (string.addingPercentEncoding(withAllowedCharacters: allowed) ?? string)
                .replacingOccurrences(of: "%20", with: "+")
        }
        return form.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&")
    }
}
