import Foundation

public struct HTTPResponse: Sendable {
    public var statusCode: Int
    public var headers: [String: String]
    public var body: Data

    public init(statusCode: Int, headers: [String: String], body: Data) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }

    public func header(_ name: String) -> String? {
        headers.first { $0.key.lowercased() == name.lowercased() }?.value
    }
}

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponse
}

/// HTTPS transport that talks only to App Store Connect and never follows a redirect to another host.
public final class AppleConnectTransport: NSObject, HTTPTransport, URLSessionTaskDelegate, @unchecked Sendable {
    public static let allowedHost = "api.appstoreconnect.apple.com"
    private let session: URLSession

    public override init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        self.session = URLSession(configuration: configuration)
        super.init()
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        guard let url = request.url, url.scheme == "https", url.host == Self.allowedHost else {
            throw StarboardError.disconnected
        }
        do {
            let (data, response) = try await session.data(for: request, delegate: self)
            guard let http = response as? HTTPURLResponse else {
                throw StarboardError.offline
            }
            var headers: [String: String] = [:]
            for (key, value) in http.allHeaderFields {
                if let key = key as? String, let value = value as? String {
                    headers[key] = value
                }
            }
            return HTTPResponse(statusCode: http.statusCode, headers: headers, body: data)
        } catch let error as StarboardError {
            throw error
        } catch {
            throw StarboardError.offline
        }
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let host = request.url?.host, host == Self.allowedHost, request.url?.scheme == "https" else {
            return nil
        }
        return request
    }
}

public actor ScriptedTransport: HTTPTransport {
    public struct Exchange: Sendable {
        public var matcher: @Sendable (URLRequest) -> Bool
        public var response: HTTPResponse

        public init(matcher: @escaping @Sendable (URLRequest) -> Bool, response: HTTPResponse) {
            self.matcher = matcher
            self.response = response
        }
    }

    private var exchanges: [Exchange]
    public private(set) var requests: [URLRequest] = []

    public init(exchanges: [Exchange] = []) {
        self.exchanges = exchanges
    }

    public func enqueue(_ exchange: Exchange) {
        exchanges.append(exchange)
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        requests.append(request)
        guard let index = exchanges.firstIndex(where: { $0.matcher(request) }) else {
            throw StarboardError.offline
        }
        return exchanges.remove(at: index).response
    }
}
