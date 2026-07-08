import Foundation
@testable import CloudflareKit

final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    struct Response {
        let statusCode: Int
        let headers: [String: String]
        let body: Data
    }

    nonisolated(unsafe) static var handler: ((URLRequest) throws -> Response)?

    static func reset() {
        handler = nil
    }

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = MockURLProtocol.handler else {
            let error = NSError(domain: "MockURLProtocol", code: -1, userInfo: [NSLocalizedDescriptionKey: "No handler set"])
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        do {
            let response = try handler(request)
            let httpResponse = HTTPURLResponse(
                url: request.url!,
                statusCode: response.statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: response.headers
            )!
            client?.urlProtocol(self, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: response.body)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

extension MockURLProtocol.Response {
    static func json(_ data: Data, status: Int = 200, headers: [String: String] = [:]) -> MockURLProtocol.Response {
        var merged = headers
        merged["Content-Type"] = "application/json"
        return MockURLProtocol.Response(statusCode: status, headers: merged, body: data)
    }

    static func fixture(_ name: String, status: Int = 200) throws -> MockURLProtocol.Response {
        let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
            ?? Bundle.module.url(forResource: name, withExtension: "json")
        guard let url else {
            throw NSError(domain: "Fixture", code: -1, userInfo: [NSLocalizedDescriptionKey: "Fixture \(name) not found"])
        }
        let data = try Data(contentsOf: url)
        return .json(data, status: status)
    }
}
