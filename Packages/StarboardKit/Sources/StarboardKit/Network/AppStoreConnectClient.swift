import Foundation

public protocol CredentialProviding: Sendable {
    func credentials() async throws -> APICredentials
}

public struct StaticCredentials: CredentialProviding {
    public var value: APICredentials
    public init(_ value: APICredentials) { self.value = value }
    public func credentials() async throws -> APICredentials { value }
}

public actor AppStoreConnectClient {
    public static let host = "https://api.appstoreconnect.apple.com"

    private let transport: any HTTPTransport
    private let credentials: any CredentialProviding
    private let clock: any Clock
    private let tokens = TokenCache()

    public init(transport: any HTTPTransport, credentials: any CredentialProviding, clock: any Clock) {
        self.transport = transport
        self.credentials = credentials
        self.clock = clock
    }

    public func listApps() async throws -> [StoreApp] {
        var apps: [StoreApp] = []
        var url: URL? = URL(string: "\(Self.host)/v1/apps?fields[apps]=name,bundleId,sku&limit=200")
        var pages = 0
        while let current = url, pages < 50 {
            pages += 1
            let payload = try await getJSON(current)
            let decoded = try decode(AppsResponse.self, from: payload)
            apps.append(contentsOf: decoded.data.map {
                StoreApp(
                    id: AppID($0.id),
                    name: $0.attributes.name ?? $0.id,
                    bundleID: $0.attributes.bundleId ?? "",
                    sku: $0.attributes.sku ?? ""
                )
            })
            url = nextURL(decoded.links?.next)
        }
        return apps
    }

    public func listReviews(appID: AppID, accountID: AccountID) async throws -> [Review] {
        var reviews: [Review] = []
        var url: URL? = URL(
            string: "\(Self.host)/v1/apps/\(appID.rawValue)/customerReviews?sort=-createdDate&limit=200&include=response"
        )
        var pages = 0
        while let current = url, pages < 50 {
            pages += 1
            let payload = try await getJSON(current)
            let decoded = try decode(ReviewsResponse.self, from: payload)
            let responded = Set((decoded.included ?? []).filter { $0.type == "customerReviewResponses" }.compactMap(\.id))
            for item in decoded.data {
                let created = parseDate(item.attributes.createdDate) ?? clock.now
                let responseID = item.relationships?.response?.data?.id
                reviews.append(
                    Review(
                        id: ReviewID(item.id),
                        accountID: accountID,
                        appID: appID,
                        rating: item.attributes.rating ?? 0,
                        title: item.attributes.title ?? "",
                        body: item.attributes.body ?? "",
                        territory: item.attributes.territory ?? "",
                        createdAt: created,
                        updatedAt: created,
                        reviewerNickname: item.attributes.reviewerNickname ?? "",
                        hasResponse: responseID != nil || responded.contains(responseID ?? "")
                    )
                )
            }
            url = nextURL(decoded.links?.next)
        }
        return reviews
    }

    public func createOngoingAnalyticsRequest(appID: AppID) async throws {
        let url = URL(string: "\(Self.host)/v1/analyticsReportRequests")!
        let body = AnalyticsRequestCreate(
            data: .init(
                type: "analyticsReportRequests",
                attributes: .init(accessType: "ONGOING"),
                relationships: .init(app: .init(data: .init(type: "apps", id: appID.rawValue)))
            )
        )
        let response = try await send(url, method: "POST", body: try JSONEncoder().encode(body))
        switch response.statusCode {
        case 201, 409:
            return
        default:
            throw mapStatus(response)
        }
    }

    public func listAnalyticsRequests(appID: AppID) async throws -> [AnalyticsReportRequestInfo] {
        let url = URL(string: "\(Self.host)/v1/apps/\(appID.rawValue)/analyticsReportRequests?limit=200")!
        let payload = try await getJSONAllowingEmpty(url)
        guard let payload else { return [] }
        let decoded = try decode(AnalyticsRequestsResponse.self, from: payload)
        return decoded.data.map {
            AnalyticsReportRequestInfo(
                id: $0.id,
                accessType: $0.attributes.accessType ?? "",
                stoppedDueToInactivity: $0.attributes.stoppedDueToInactivity ?? false
            )
        }
    }

    public func listAnalyticsReports(requestID: String) async throws -> [AnalyticsReportInfo] {
        var reports: [AnalyticsReportInfo] = []
        var url: URL? = URL(string: "\(Self.host)/v1/analyticsReportRequests/\(requestID)/reports?limit=200")
        var pages = 0
        while let current = url, pages < 20 {
            pages += 1
            let decoded = try decode(AnalyticsReportsResponse.self, from: try await getJSON(current))
            reports.append(contentsOf: decoded.data.map {
                AnalyticsReportInfo(id: $0.id, name: $0.attributes.name ?? "", category: $0.attributes.category ?? "")
            })
            url = nextURL(decoded.links?.next)
        }
        return reports
    }

    public func listAnalyticsInstances(reportID: String) async throws -> [AnalyticsInstanceInfo] {
        var instances: [AnalyticsInstanceInfo] = []
        var url: URL? = URL(
            string: "\(Self.host)/v1/analyticsReports/\(reportID)/instances?filter[granularity]=DAILY&limit=200"
        )
        var pages = 0
        while let current = url, pages < 10 {
            pages += 1
            let decoded = try decode(AnalyticsInstancesResponse.self, from: try await getJSON(current))
            instances.append(contentsOf: decoded.data.map {
                AnalyticsInstanceInfo(id: $0.id, processingDate: $0.attributes.processingDate ?? "")
            })
            url = nextURL(decoded.links?.next)
        }
        return instances
    }

    public func listAnalyticsSegmentURLs(instanceID: String) async throws -> [URL] {
        let url = URL(string: "\(Self.host)/v1/analyticsReportInstances/\(instanceID)/segments?limit=200")!
        let decoded = try decode(AnalyticsSegmentsResponse.self, from: try await getJSON(url))
        return decoded.data.compactMap { item in
            guard let raw = item.attributes.url else { return nil }
            return URL(string: raw)
        }
    }

    public func downloadDailySales(vendorNumber: String, day: CalendarDay) async throws -> Data? {
        var components = URLComponents(string: "\(Self.host)/v1/salesReports")!
        components.queryItems = [
            URLQueryItem(name: "filter[frequency]", value: "DAILY"),
            URLQueryItem(name: "filter[reportType]", value: "SALES"),
            URLQueryItem(name: "filter[reportSubType]", value: "SUMMARY"),
            URLQueryItem(name: "filter[vendorNumber]", value: vendorNumber),
            URLQueryItem(name: "filter[version]", value: "1_0"),
            URLQueryItem(name: "filter[reportDate]", value: day.description),
        ]
        let response = try await send(components.url!)
        switch response.statusCode {
        case 200:
            return response.body
        case 404:
            return nil
        default:
            throw mapStatus(response)
        }
    }

    private func getJSON(_ url: URL) async throws -> Data {
        let response = try await send(url)
        guard response.statusCode == 200 else { throw mapStatus(response) }
        return response.body
    }

    private func getJSONAllowingEmpty(_ url: URL) async throws -> Data? {
        let response = try await send(url)
        if response.statusCode == 404 { return nil }
        guard response.statusCode == 200 else { throw mapStatus(response) }
        return response.body
    }

    private func send(
        _ url: URL,
        method: String = "GET",
        body: Data? = nil,
        retriedAfterUnauthorized: Bool = false
    ) async throws -> HTTPResponse {
        let creds = try await credentials.credentials()
        let token = try await tokens.currentToken(credentials: creds, clock: clock)
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if url.path.contains("salesReports") {
            request.setValue("application/a-gzip", forHTTPHeaderField: "Accept")
        } else {
            request.setValue("application/json", forHTTPHeaderField: "Accept")
        }
        let response = try await transport.send(request)
        if response.statusCode == 401, !retriedAfterUnauthorized {
            await tokens.invalidate()
            return try await send(url, method: method, body: body, retriedAfterUnauthorized: true)
        }
        return response
    }

    private func mapStatus(_ response: HTTPResponse) -> StarboardError {
        switch response.statusCode {
        case 401:
            .unauthorized
        case 403:
            .permissionDenied
        case 429:
            .rateLimited(retryAfter: response.header("Retry-After").flatMap(TimeInterval.init))
        default:
            .offline
        }
    }

    private func nextURL(_ raw: String?) -> URL? {
        guard let raw, let url = URL(string: raw), url.host == AppleConnectTransport.allowedHost else {
            return nil
        }
        return url
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw StarboardError.decodingFailed
        }
    }

    private func parseDate(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: raw) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }
}

private struct AppsResponse: Decodable {
    var data: [AppResource]
    var links: PageLinks?
}

private struct AppResource: Decodable {
    var id: String
    var attributes: AppAttributes
}

private struct AppAttributes: Decodable {
    var name: String?
    var bundleId: String?
    var sku: String?
}

private struct ReviewsResponse: Decodable {
    var data: [ReviewResource]
    var included: [IncludedResource]?
    var links: PageLinks?
}

private struct ReviewResource: Decodable {
    var id: String
    var attributes: ReviewAttributes
    var relationships: ReviewRelationships?
}

private struct ReviewAttributes: Decodable {
    var rating: Int?
    var title: String?
    var body: String?
    var reviewerNickname: String?
    var createdDate: String?
    var territory: String?
}

private struct ReviewRelationships: Decodable {
    var response: RelationshipData?
}

private struct RelationshipData: Decodable {
    var data: ResourceIdentifier?
}

private struct ResourceIdentifier: Decodable {
    var id: String
    var type: String?
}

private struct IncludedResource: Decodable {
    var id: String
    var type: String
}

private struct PageLinks: Decodable {
    var next: String?
}

public struct AnalyticsReportRequestInfo: Sendable {
    public var id: String
    public var accessType: String
    public var stoppedDueToInactivity: Bool
}

public struct AnalyticsReportInfo: Sendable {
    public var id: String
    public var name: String
    public var category: String
}

public struct AnalyticsInstanceInfo: Sendable {
    public var id: String
    public var processingDate: String
}

private struct AnalyticsRequestCreate: Encodable {
    var data: AnalyticsRequestCreateData
}

private struct AnalyticsRequestCreateData: Encodable {
    var type: String
    var attributes: AnalyticsRequestCreateAttributes
    var relationships: AnalyticsRequestCreateRelationships
}

private struct AnalyticsRequestCreateAttributes: Encodable {
    var accessType: String
}

private struct AnalyticsRequestCreateRelationships: Encodable {
    var app: AnalyticsRequestCreateApp
}

private struct AnalyticsRequestCreateApp: Encodable {
    var data: AnalyticsRequestCreateAppData
}

private struct AnalyticsRequestCreateAppData: Encodable {
    var type: String
    var id: String
}

private struct AnalyticsRequestsResponse: Decodable {
    var data: [AnalyticsRequestResource]
}

private struct AnalyticsRequestResource: Decodable {
    var id: String
    var attributes: AnalyticsRequestAttributes
}

private struct AnalyticsRequestAttributes: Decodable {
    var accessType: String?
    var stoppedDueToInactivity: Bool?
}

private struct AnalyticsReportsResponse: Decodable {
    var data: [AnalyticsReportResource]
    var links: PageLinks?
}

private struct AnalyticsReportResource: Decodable {
    var id: String
    var attributes: AnalyticsReportAttributes
}

private struct AnalyticsReportAttributes: Decodable {
    var name: String?
    var category: String?
}

private struct AnalyticsInstancesResponse: Decodable {
    var data: [AnalyticsInstanceResource]
    var links: PageLinks?
}

private struct AnalyticsInstanceResource: Decodable {
    var id: String
    var attributes: AnalyticsInstanceAttributes
}

private struct AnalyticsInstanceAttributes: Decodable {
    var processingDate: String?
}

private struct AnalyticsSegmentsResponse: Decodable {
    var data: [AnalyticsSegmentResource]
}

private struct AnalyticsSegmentResource: Decodable {
    var attributes: AnalyticsSegmentAttributes
}

private struct AnalyticsSegmentAttributes: Decodable {
    var url: String?
}
