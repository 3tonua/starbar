import Foundation

/// Downloads a short-lived analytics segment URL without sending App Store Connect credentials.
public final class AnalyticsSegmentTransport: Sendable {
    private let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        self.session = URLSession(configuration: configuration)
    }

    public func download(_ url: URL) async throws -> Data {
        guard url.scheme == "https", url.host != nil else {
            throw StarboardError.disconnected
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw StarboardError.offline
            }
            return data
        } catch let error as StarboardError {
            throw error
        } catch {
            throw StarboardError.offline
        }
    }
}
