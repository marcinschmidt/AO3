import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AO3Kit

final class ClientTests: XCTestCase {
    func testWorkRequestUsesAdultAndFullViewAndUserAgent() async throws {
        let transport = MockTransport([.init(status: 200, body: try fixture("work_multi"), url: nil)])
        let client = fastClient(transport)
        let work = try await client.work(id: 333, chapters: 2...2)
        XCTAssertEqual(work.chapters.map(\.index), [2])
        let request = try XCTUnwrap(transport.requests.first)
        let query = request.url?.query ?? ""
        XCTAssertTrue(query.contains("view_adult=true"))
        XCTAssertTrue(query.contains("view_full_work=true"))
        XCTAssertTrue(request.value(forHTTPHeaderField: "User-Agent")?.contains("AO3Reader") == true)
    }

    func testRestrictedRedirect() async throws {
        let transport = MockTransport([.init(status: 200, body: try fixture("login"),
                                             url: URL(string: "https://archiveofourown.org/users/login?restricted=true"))])
        do {
            _ = try await fastClient(transport).workInfo(id: 1)
            XCTFail("expected restricted")
        } catch {
            XCTAssertEqual(error as? AO3Error, .restricted)
        }
    }

    func testNotFound() async throws {
        let transport = MockTransport([.init(status: 404, body: "", url: nil)])
        do {
            _ = try await fastClient(transport).workInfo(id: 1)
            XCTFail("expected notFound")
        } catch {
            XCTAssertEqual(error as? AO3Error, .notFound)
        }
    }

    func testRetriesAfter429() async throws {
        let transport = MockTransport([
            .init(status: 429, body: "", url: nil, headers: ["Retry-After": "0"]),
            .init(status: 200, body: try fixture("search"), url: nil),
        ])
        let page = try await fastClient(transport).search(SearchQuery(text: "x"))
        XCTAssertEqual(page.works.count, 2)
        XCTAssertEqual(transport.requests.count, 2)
    }

    func testGivesUpWhenRetryAfterTooLong() async throws {
        let transport = MockTransport([.init(status: 429, body: "", url: nil, headers: ["Retry-After": "300"])])
        do {
            _ = try await fastClient(transport).search(SearchQuery(text: "x"))
            XCTFail("expected rate limit")
        } catch {
            XCTAssertEqual(error as? AO3Error, .rateLimited(retryAfter: 300))
        }
    }

    func testThrottleSpacesRequests() async throws {
        let body = try fixture("work_single")
        let transport = MockTransport(Array(repeating: .init(status: 200, body: body, url: nil), count: 3))
        let client = AO3Client(configuration: .init(minimumInterval: 0.2), transport: transport)
        let start = Date()
        for id in 1...3 { _ = try await client.workInfo(id: id) }
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 0.39)
    }

    func testLogin() async throws {
        let transport = MockTransport([
            .init(status: 200, body: try fixture("login"), url: nil),
            .init(status: 200, body: try fixture("logged_in"), url: nil),
        ])
        let client = fastClient(transport)
        let user = try await client.login(username: "reader42", password: "sekret ą")
        XCTAssertEqual(user, "reader42")
        let currentUser = await client.currentUser
        XCTAssertEqual(currentUser, "reader42")
        let post = transport.requests[1]
        XCTAssertEqual(post.httpMethod, "POST")
        let body = String(decoding: post.httpBody ?? Data(), as: UTF8.self)
        XCTAssertTrue(body.contains("authenticity_token=FORMTOKEN"))
        XCTAssertTrue(body.contains("user%5Bpassword%5D=sekret+%C4%85"))

        await client.logout()
        let afterLogout = await client.currentUser
        XCTAssertNil(afterLogout)
        XCTAssertTrue(transport.clearedCookies)
    }

    func testLoginFailure() async throws {
        let transport = MockTransport([
            .init(status: 200, body: try fixture("login"), url: nil),
            .init(status: 200, body: try fixture("login"), url: nil),
        ])
        do {
            try await fastClient(transport).login(username: "a", password: "b")
            XCTFail("expected failure")
        } catch {
            XCTAssertEqual(error as? AO3Error, .loginFailed)
        }
    }
}
