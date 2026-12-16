import XCTest
@testable import Transport

final class WebSocketTransportTests: XCTestCase {
    func testAcceptsTLSWebSocketForAnyHost() throws {
        let url = URL(string: "wss://codex.example.com/ws")!
        XCTAssertEqual(try TransportSecurity.validatedWebSocketURL(url), url)
    }

    func testAcceptsPlainWebSocketOnLoopbackOnly() throws {
        for host in ["localhost", "127.0.0.1", "[::1]"] {
            let url = URL(string: "ws://\(host):45123")!
            XCTAssertEqual(try TransportSecurity.validatedWebSocketURL(url), url, "Expected loopback host \(host) to be allowed")
        }
    }

    func testRejectsPlainWebSocketOnRemoteHost() {
        let url = URL(string: "ws://codex.example.com/ws")!
        XCTAssertThrowsError(try TransportSecurity.validatedWebSocketURL(url)) { error in
            XCTAssertEqual(error as? WebSocketTransportError, .insecureURL)
        }
    }

    func testRejectsNonWebSocketSchemes() {
        for raw in ["https://codex.example.com", "http://localhost:45123", "file:///tmp/socket"] {
            let url = URL(string: raw)!
            XCTAssertThrowsError(try TransportSecurity.validatedWebSocketURL(url)) { error in
                XCTAssertEqual(error as? WebSocketTransportError, .invalidURL)
            }
        }
    }

    func testRequestCarriesBearerTokenAndDoesNotLeakItInQuery() throws {
        let url = URL(string: "wss://codex.example.com/ws")!
        let request = try WebSocketTransport.makeRequest(url: url, bearerToken: "secret-token")
        XCTAssertEqual(request.url, url)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
        XCTAssertNil(request.url?.query)
    }

    func testRejectsEmptyBearerToken() {
        let url = URL(string: "wss://codex.example.com/ws")!
        XCTAssertThrowsError(try WebSocketTransport.makeRequest(url: url, bearerToken: "  ")) { error in
            XCTAssertEqual(error as? WebSocketTransportError, .invalidToken)
        }
    }
}
